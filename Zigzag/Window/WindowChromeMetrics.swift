import AppKit

/// The chrome measurements shared by the browser window, Zigzag Mini's strip and an installed app's strip: where
/// the traffic lights start, how wide their measured span is (never a hardcoded guess in a view) and how tall they
/// are. BrowserWindow, its top bar and both slim strips read the same values, so spacing, height or full-screen
/// changes have one place to change.
struct WindowChromeMetrics: Equatable {
    /// Width used when AppKit's traffic-light buttons can't be read, or their frames are bunched up mid-move.
    static let fallbackTrafficLightsWidth: CGFloat = 60
    /// Height used when AppKit's close button can't be read.
    static let fallbackTrafficLightHeight: CGFloat = 14

    /// Where traffic lights start from a surface's leading edge unless a framed bar moves them in.
    static var defaultLightsX: CGFloat { Tokens.Sidebar.lightsX }

    /// Where the traffic lights start from the surface's leading edge.
    var lightsX: CGFloat
    /// The measured span of the three buttons, including their trailing gap.
    var trafficLightsWidth: CGFloat
    /// The measured height of the traffic-light buttons.
    var trafficLightHeight: CGFloat

    init(lightsX: CGFloat = WindowChromeMetrics.defaultLightsX,
         trafficLightsWidth: CGFloat = WindowChromeMetrics.fallbackTrafficLightsWidth,
         trafficLightHeight: CGFloat = WindowChromeMetrics.fallbackTrafficLightHeight) {
        self.lightsX = lightsX
        self.trafficLightsWidth = trafficLightsWidth
        self.trafficLightHeight = trafficLightHeight
    }

    /// Measures the traffic-light span and height from the buttons themselves. `spacing` is AppKit's measured
    /// close-to-minimize distance once known; read mid-move (the buttons bunched up or reversed), the measured frames
    /// are unreliable, so `spacing` wins when given.
    init(close: NSButton?, zoom: NSButton?, spacing: CGFloat? = nil) {
        let width: CGFloat
        if let close, let zoom {
            if let spacing {
                width = spacing * 2 + close.frame.width
            } else {
                let measured = zoom.frame.maxX - close.frame.minX
                width = measured > close.frame.width ? measured : Self.fallbackTrafficLightsWidth
            }
        } else {
            width = Self.fallbackTrafficLightsWidth
        }
        self.init(lightsX: Self.defaultLightsX,
                  trafficLightsWidth: width,
                  trafficLightHeight: close?.frame.height ?? Self.fallbackTrafficLightHeight)
    }

    /// Measures a window's own traffic-light buttons.
    init(window: NSWindow?, spacing: CGFloat? = nil) {
        self.init(close: window?.standardWindowButton(.closeButton),
                  zoom: window?.standardWindowButton(.zoomButton),
                  spacing: spacing)
    }

    /// Where the traffic lights end, from the surface's leading edge.
    var lightsEndX: CGFloat { lightsX + trafficLightsWidth }

    /// Where the first control after the traffic lights starts in a titlebar strip.
    var leadingControlX: CGFloat { lightsEndX + Tokens.Space.x2 }
}
