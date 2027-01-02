import AppKit
import WebKit

/// A control that handles its own presses in the titlebar band but isn't an `InteractiveView`, `ResizeHandle`, or
/// `NSControl`.
protocol TitlebarBandPressTarget {}
extension TopBarGripView: TitlebarBandPressTarget {}

/// A control whose double-click in the titlebar band belongs to AppKit's window zoom.
protocol TitlebarNativeDoubleClick {}

/// One generic route for pointer events in a browser window's titlebar/toolbar band and drawn top chrome. It resolves
/// the content view under the pointer from live geometry, then forwards only what AppKit's own titlebar/toolbar host
/// would swallow. Empty chrome, floating-panel surfaces, traffic lights, and AppKit-managed controls keep their own
/// paths.
@MainActor
final class TitlebarBandRouter {
    enum TitlebarBandHit {
        case control(NSView)
        case emptyChrome(NSView)
        case page(NSView)
        case panel(NSView)
        case native(NSView)
    }

    weak var window: BrowserWindow?
    private var pressTargets: [Int: NSView] = [:]
    /// Whether the last pointer move was in the titlebar/toolbar band, so leaving it clears hover without refreshing
    /// hover for every move across the page.
    private var pointerInBand = false
    /// When a press last went directly to a top-bar control, so a finger's tap there isn't clicked twice.
    private(set) var lastTitlebarPress: TimeInterval = 0

    init(window: BrowserWindow) { self.window = window }

    /// Resolves the point under the content, AppKit's native controls, and floating panels.
    func resolve(at point: NSPoint) -> TitlebarBandHit {
        guard let window, let content = window.contentView else { return .emptyChrome(NSView()) }
        let frame = content.superview
        let framePoint = frame?.convert(point, from: nil) ?? point
        let frameHit = frame?.hitTest(framePoint)
        if let native = nativeHit(at: point, frameHit: frameHit, content: content, window: window) {
            return .native(native)
        }
        let contentPoint = content.superview?.convert(point, from: nil) ?? point
        let contentHit = content.hitTest(contentPoint)
        if let panel = FloatingPanelView.bareSurfacePanel(frameHit) ?? FloatingPanelView.bareSurfacePanel(contentHit) {
            return .panel(panel)
        }
        guard isInBand(point, contentHit: contentHit, content: content, window: window) else {
            return .page(contentHit ?? content)
        }
        if let target = control(hit: contentHit, at: point, content: content) { return .control(target) }
        if let page = pageView(hit: contentHit) { return .page(page) }
        return .emptyChrome(contentHit ?? content)
    }

    /// Whether `point` lies in AppKit's titlebar/toolbar band or the live visible drawn chrome.
    func isPointInBand(_ point: NSPoint) -> Bool {
        guard let window, let content = window.contentView else { return false }
        let contentPoint = content.superview?.convert(point, from: nil) ?? point
        let contentHit = content.hitTest(contentPoint)
        return isInBand(point, contentHit: contentHit, content: content, window: window)
    }

    /// The control under a point, for touch taps and test/debug hooks; empty chrome and pages return nil.
    func control(at point: NSPoint) -> NSView? {
        if case .control(let target) = resolve(at: point) { return target }
        return nil
    }

    #if DEBUG
    /// What a press under the title bar at `point` (window terms) goes to, if not the title bar itself.
    func debugTarget(at point: NSPoint) -> NSView? { control(at: point) }
    #endif

    /// Routes one event; true means the router dispatched it and `sendEvent` must not pass it to AppKit.
    func route(_ event: NSEvent) -> Bool {
        guard let window else { return false }
        switch event.type {
        case .mouseMoved:
            let inBand = isPointInBand(event.locationInWindow)
            if inBand || pointerInBand { refreshHover(at: event.locationInWindow) }
            pointerInBand = inBand
            if inBand, let content = window.contentView {
                let frame = content.superview
                let frameHit = frame?.hitTest(frame?.convert(event.locationInWindow, from: nil) ?? .zero)
                if frameHit?.isDescendant(of: content) != true {
                    (content as? BrowserRootView)?.mouseMoved(with: event)
                }
            }
            return false
        case .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            guard let target = pressTargets[event.buttonNumber] else { return false }
            switch event.type {
            case .leftMouseDragged: target.mouseDragged(with: event)
            case .rightMouseDragged: target.rightMouseDragged(with: event)
            default: target.otherMouseDragged(with: event)
            }
            return true
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            guard let target = pressTargets.removeValue(forKey: event.buttonNumber) else { return false }
            switch event.type {
            case .leftMouseUp: target.mouseUp(with: event)
            case .rightMouseUp: target.rightMouseUp(with: event)
            default: target.otherMouseUp(with: event)
            }
            return true
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            // A new press: the last one's release never came if its target is still here (a menu's or a drag's loop
            // took it), and this one's isn't that target's (#1028).
            pressTargets.removeValue(forKey: event.buttonNumber)
            switch resolve(at: event.locationInWindow) {
            case .control(let target):
                return dispatchDown(target, event, window, directControl: true)
            case .page(let target):
                return routePagePress(target, event, window)
            case .emptyChrome, .panel, .native:
                return false
            }
        default:
            return false
        }
    }

    // MARK: Resolution

    private func nativeHit(at point: NSPoint, frameHit: NSView?, content: NSView, window: BrowserWindow) -> NSView? {
        if let light = window.trafficLight(at: point) { return light }
        var view = frameHit
        while let current = view {
            if current === content || current.isDescendant(of: content) { break }
            if current is NSControl { return current }
            view = current.superview
        }
        return nil
    }

    private func isInBand(_ point: NSPoint, contentHit: NSView?, content: NSView, window: BrowserWindow) -> Bool {
        if let container = window.standardWindowButton(.closeButton)?.superview?.superview,
           window.titlebarContains(point, container: container) { return true }
        if let root = content as? BrowserRootView {
            let rootPoint = root.convert(point, from: nil)
            if root.bounds.contains(rootPoint), rootPoint.y <= min(root.bounds.maxY, root.titlebarBandMaxY) { return true }
        }
        if let contentHit, Self.isBesideTheLights(contentHit) { return true }
        return false
    }

    private func control(hit: NSView?, at point: NSPoint, content: NSView) -> NSView? {
        var view = hit
        while let current = view, current !== content {
            if current is InteractiveView || current is ResizeHandle || current is TitlebarBandPressTarget { return current }
            if let strip = current as? PaneHeaderView, strip.isInBar, strip.takesPanePress(at: strip.convert(point, from: nil)) { return strip }
            if current is NSControl { return current }
            if let text = current as? NSTextView, text.isEditable { return current }
            view = current.superview
        }
        return nil
    }

    private func pageView(hit: NSView?) -> NSView? {
        var view = hit
        while let current = view {
            if current is TopBarView || current is SidebarView || current is PaneHeaderView { return nil }
            if current is WKWebView || current is ZigzagPDFView || current is PageCardView { return hit ?? current }
            view = current.superview
        }
        return nil
    }

    private static func isBesideTheLights(_ hit: NSView?) -> Bool {
        var view = hit
        while let current = view, !(current is SidebarView) {
            if current is TopBarView { return true }
            view = current.superview
        }
        return hit.map { (view as? SidebarView)?.isBesideTheLights($0) == true } ?? false
    }

    // MARK: Dispatch

    private func routePagePress(_ target: NSView, _ event: NSEvent, _ window: BrowserWindow) -> Bool {
        guard let content = window.contentView, let frame = content.superview else { return false }
        let framePoint = frame.convert(event.locationInWindow, from: nil)
        guard let frameHit = frame.hitTest(framePoint), !frameHit.isDescendant(of: content) else { return false }
        return dispatchDown(target, event, window, directControl: false)
    }

    private func dispatchDown(_ target: NSView, _ event: NSEvent, _ window: BrowserWindow, directControl: Bool) -> Bool {
        if directControl, event.type == .leftMouseDown, event.clickCount >= 2, target is any TitlebarNativeDoubleClick {
            pressTargets.removeValue(forKey: event.buttonNumber)
            return false
        }
        pressTargets[event.buttonNumber] = target
        if directControl { lastTitlebarPress = ProcessInfo.processInfo.systemUptime }
        switch event.type {
        case .leftMouseDown:
            window.makeKeyAndOrderFront(nil)
            if directControl, event.modifierFlags.contains(.control), (target as? InteractiveView)?.drawsMenu != true,
               allowsMenu(target), let menu = target.menu(for: event) {
                NSMenu.popUpContextMenu(menu, with: event, for: target)
            } else {
                target.mouseDown(with: event)
            }
        case .rightMouseDown:
            guard directControl else {
                target.rightMouseDown(with: event)
                return true
            }
            if (target as? InteractiveView)?.drawsMenu == true {
                // Zigzag's own menu, which follows the press from here.
                target.rightMouseDown(with: event)
            } else if let menu = target.menu(for: event) {
                NSMenu.popUpContextMenu(menu, with: event, for: target)
            } else {
                target.rightMouseDown(with: event)
            }
        case .otherMouseDown:
            target.otherMouseDown(with: event)
        default:
            return false
        }
        return true
    }

    /// Whether a control accepts a menu press: `InteractiveView` and `NSControl` both ignore presses while disabled.
    private func allowsMenu(_ target: NSView) -> Bool {
        if let control = target as? InteractiveView { return control.isEnabled }
        if let control = target as? NSControl { return control.isEnabled }
        return true
    }

    private func refreshHover(at point: NSPoint) {
        guard let window else { return }
        for control in InteractiveView.hovered.allObjects where control.window === window {
            control.refreshHover(at: point)
        }
        window.contentView?.refreshHover(under: point)
    }
}
