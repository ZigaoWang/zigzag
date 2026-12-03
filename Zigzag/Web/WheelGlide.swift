import AppKit

/// Smooth scrolling with a mouse wheel (Settings › Tabs, off by default): each notch of a wheel that clicks moves the
/// page half as far as WebKit's step and glides there over a few frames, as in Firefox (#618). The glide reaches the
/// page as pixel scrolls, so whatever is under the pointer scrolls, and a page that handles the wheel itself still gets
/// every step. Trackpads and the Magic Mouse already scroll by pixels and are left alone.
@MainActor
final class WheelGlide: NSObject {
    private static let key = "SmoothWheelScrolling"
    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// Points for each line a notch reports: WebKit moves 40, Firefox about half.
    nonisolated static let pointsPerLine: CGFloat = 20
    /// How long one notch takes to arrive.
    nonisolated static let duration: TimeInterval = 0.14

    /// Where one axis is in its glide: `total` points to cover from when it started, `sent` of them already gone.
    struct Path: Equatable {
        var total: CGFloat = 0
        var sent: CGFloat = 0
        var remaining: CGFloat { total - sent }

        /// A notch of `points` arrives: what's left joins it, unless it turned back the other way.
        mutating func add(_ points: CGFloat) {
            let left = remaining * points >= 0 ? remaining : 0
            total = left + points.rounded()
            sent = 0
        }

        /// Points to send `progress` (0...1) of the way through, ease-out; whole points, the rest carried.
        mutating func step(at progress: Double) -> CGFloat {
            let p = min(max(progress, 0), 1)
            let eased = CGFloat(1 - pow(1 - p, 3))
            let target = p >= 1 ? total : (total * eased).rounded(.towardZero)
            let delta = target - sent
            sent = target
            return delta
        }
    }

    private weak var view: NSView?
    private let send: (NSEvent) -> Void
    private var x = Path()
    private var y = Path()
    private var start: CFTimeInterval = 0
    /// The last notch, kept for where it was and over which window.
    private var notch: CGEvent?
    /// Where the pointer was over the window at the last notch.
    private var point = NSPoint.zero
    private var link: CADisplayLink?
    private var timer: Timer?

    /// `send` hands each step to the page.
    init(view: NSView, send: @escaping (NSEvent) -> Void) {
        self.view = view
        self.send = send
    }

    /// Takes a notched wheel's scroll to glide it; anything else (a trackpad, a Magic Mouse) stops a glide under way
    /// and is the page's as it is.
    func take(_ event: NSEvent) -> Bool {
        guard Self.isWheel(event) else { stop(); return false }
        guard Self.isOn, let cg = event.cgEvent?.copy() else { return false }
        let dx = event.scrollingDeltaX * Self.pointsPerLine, dy = event.scrollingDeltaY * Self.pointsPerLine
        let was = (notch, point)
        notch = cg
        point = event.locationInWindow
        // A step that can't be placed where the pointer is: this notch scrolls as it always has.
        guard step(dx: 0, dy: 1) != nil else { (notch, point) = was; return false }
        if Self.reducesMotion {
            stop()
            var path = (x: Path(), y: Path())
            path.x.add(dx); path.y.add(dy)
            deliver(dx: path.x.step(at: 1), dy: path.y.step(at: 1))
            return true
        }
        x.add(dx)
        y.add(dy)
        start = CACurrentMediaTime()
        if link == nil, timer == nil, let view {
            if view.window?.screen != nil {
                let link = view.displayLink(target: self, selector: #selector(frame(_:)))
                link.add(to: .main, forMode: .common)
                self.link = link
            } else {
                // Off every screen there's no display to follow: a timer at 60 fps instead.
                let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.frame(nil) } }
                RunLoop.main.add(timer, forMode: .common)
                self.timer = timer
            }
        }
        return true
    }

    /// Reduce Motion is on: a notch goes at once, still the shorter step.
    private static var reducesMotion: Bool {
        #if DEBUG
        if let debugReducesMotion { return debugReducesMotion }
        #endif
        return NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    #if DEBUG
    nonisolated(unsafe) static var debugReducesMotion: Bool?
    #endif

    /// A notch from a wheel that clicks, not a gesture's scroll.
    nonisolated static func isWheel(_ event: NSEvent) -> Bool {
        !event.hasPreciseScrollingDeltas && event.phase.isEmpty && event.momentumPhase.isEmpty
    }

    func stop() {
        link?.invalidate()
        link = nil
        timer?.invalidate()
        timer = nil
        x = Path()
        y = Path()
    }

    @objc private func frame(_ link: CADisplayLink?) {
        guard let view, view.window != nil else { stop(); return }
        let progress = (CACurrentMediaTime() - start) / Self.duration
        deliver(dx: x.step(at: progress), dy: y.step(at: progress))
        if progress >= 1 { stop() }
    }

    /// One step to the page: a pixel scroll at the notch's place, like a trackpad's outside a gesture.
    private func deliver(dx: CGFloat, dy: CGFloat) {
        guard dx != 0 || dy != 0, let step = step(dx: dx, dy: dy) else { return }
        send(step)
    }

    /// A step of `dx` and `dy` whole points where the notch was. An event made from a CGEvent has no window, so
    /// its place in the window is given as if the window were at the screen's corner, as WebKit reads it.
    private func step(dx: CGFloat, dy: CGFloat) -> NSEvent? {
        guard let event = notch?.copy(), let height = NSScreen.screens.first?.frame.height else { return nil }
        event.location = CGPoint(x: point.x, y: height - point.y)
        event.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        event.setIntegerValueField(.scrollWheelEventScrollPhase, value: 0)
        event.setIntegerValueField(.scrollWheelEventMomentumPhase, value: 0)
        event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64(dy))
        event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: Int64(dx))
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(dy))
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(dy))
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(dx))
        guard let step = NSEvent(cgEvent: event), step.window == nil,
              abs(step.locationInWindow.x - point.x) < 0.5, abs(step.locationInWindow.y - point.y) < 0.5 else { return nil }
        return step
    }
}
