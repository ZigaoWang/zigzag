import AppKit

/// A slim strip on top of a window, shared by Zigzag Mini and installed apps: the same back, forward and reload
/// buttons laid out after the traffic lights, Site Controls at the trailing end and a title in the middle. The
/// traffic-light width comes from `WindowChromeMetrics`, measured from the window until a controller sets the room
/// the strip should keep (none in full screen's title bar or while docked).
class TitlebarStrip: NSView {
    /// The room a controller gave the strip (0 while the lights are elsewhere or off screen). While unset, the strip
    /// reads the measured width of the window it's in; a strip not in a window keeps no room, since there are no
    /// lights to avoid.
    private var trafficLightsWidthOverride: CGFloat?

    /// The width the traffic lights take at the strip's leading edge.
    var trafficLightsWidth: CGFloat {
        get { trafficLightsWidthOverride ?? windowChromeMetrics?.trafficLightsWidth ?? 0 }
        set {
            trafficLightsWidthOverride = newValue
            needsLayout = true
        }
    }

    /// The chrome metrics of the window this strip is in, measured from its traffic-light buttons.
    var windowChromeMetrics: WindowChromeMetrics? {
        guard let window else { return nil }
        if let browser = window as? BrowserWindow { return browser.chromeMetrics }
        return WindowChromeMetrics(window: window)
    }

    /// Where the strip's leading controls begin: `Tokens.Space.x2` after the traffic lights.
    var leadingControlsX: CGFloat {
        (windowChromeMetrics?.lightsX ?? WindowChromeMetrics.defaultLightsX) + trafficLightsWidth + Tokens.Space.x2
    }

    /// The button both strips use: a pane strip's size and glyph, on the page's color.
    static func button(_ symbol: String, toolTip: String) -> IconButton {
        let button = IconButton(symbol: symbol, size: Tokens.Pane.stripButton, symbolSize: Tokens.Pane.glyph, toolTip: toolTip)
        // On the page's color: the neutral fills, which show on any color.
        button.isOnPage = true
        return button
    }

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    /// Lays out `controls` in a row after the traffic lights, `size` square, `gap` apart, and returns the trailing
    /// edge of the last one. Hidden controls take no room.
    @discardableResult
    func placeLeadingControls(_ controls: [NSView], y: CGFloat, size: CGFloat, gap: CGFloat = Tokens.Pane.stripGap) -> CGFloat {
        var x = leadingControlsX
        for control in controls where !control.isHidden {
            control.frame = NSRect(x: x, y: y, width: size, height: size)
            x += size + gap
        }
        return x - gap
    }

    /// The width centered title ink has in the strip: the room between the leading controls' trailing edge and the
    /// trailing controls' start, less `Tokens.Space.x2` on both sides.
    func centeredTitleRoom(leadingEnd: CGFloat, trailingStart: CGFloat) -> CGFloat {
        max(0, min(bounds.midX - leadingEnd, trailingStart - bounds.midX) - Tokens.Space.x2) * 2
    }
}

/// Keeps a view's key-window look current: observes the window it is in when the view moves, removes the old
/// observations, and runs `changed` at once when attached. Views use this instead of repeating the same
/// NotificationCenter bookkeeping in `viewDidMoveToWindow`.
final class WindowKeyObserver {
    private var tokens: [NSObjectProtocol] = []

    isolated deinit { tokens.forEach(NotificationCenter.default.removeObserver) }

    /// Attaches to `view`'s window, calling `changed` now and whenever the window gains or loses key. Does nothing
    /// when the view isn't in a window.
    func observe(_ view: NSView, changed: @escaping @MainActor () -> Void) {
        tokens.forEach(NotificationCenter.default.removeObserver)
        tokens = []
        guard let window = view.window else { return }
        let centre = NotificationCenter.default
        tokens = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification].map { name in
            centre.addObserver(forName: name, object: window, queue: .main) { [weak view] _ in
                MainActor.assumeIsolated {
                    guard view != nil else { return }
                    changed()
                }
            }
        }
        changed()
    }
}
