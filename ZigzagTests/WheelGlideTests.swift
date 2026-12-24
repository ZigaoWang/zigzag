import AppKit
import WebKit
import Testing
@testable import Zigzag

/// Smooth scrolling with a mouse wheel (#618): a notch moves half WebKit's step over a few frames, whatever is under
/// the pointer scrolls, and a page that handles the wheel itself keeps it.
@MainActor
@Suite(.serialized)
struct WheelGlideTests {
    static let page = """
    <!doctype html><html><head><meta charset="utf-8"><style>
    body { margin: 0; height: 6000px; width: 4000px; font: 14px sans-serif; }
    #box { position: absolute; left: 0; top: 0; width: 300px; height: 300px; overflow: auto; }
    #box div { height: 3000px; width: 3000px; }
    iframe { position: absolute; left: 400px; top: 0; width: 300px; height: 300px; border: 0; }
    </style></head><body><div id="box"><div></div></div>
    <iframe srcdoc="<body style='margin:0;height:5000px'></body>"></iframe><script>
    window.__ys = [];
    addEventListener('scroll', () => __ys.push(scrollY), { passive: true });
    window.__wheels = [];
    window.__keep = false;
    addEventListener('wheel', e => { __wheels.push([e.deltaX, e.deltaY, e.deltaMode]); if (__keep) e.preventDefault(); }, { passive: false });
    </script></body></html>
    """

    private func loaded() async throws -> (NSWindow, BrowserWebView) {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let page = BrowserWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        window.contentView = page
        window.orderFrontRegardless()
        page.loadHTMLString(Self.page, baseURL: URL(string: "https://wheel.example"))
        for _ in 0..<200 where page.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(400))
        return (window, page)
    }

    /// `point` is from the page's top left. Made from a CGEvent, the event has no window: its place reads as in
    /// the window when given as if the window were at the screen's corner.
    private func event(_ cg: CGEvent, at point: NSPoint, in window: NSWindow) throws -> NSEvent {
        cg.location = CGPoint(x: point.x, y: (NSScreen.screens.first?.frame.height ?? 0) - (window.frame.height - point.y))
        let event = try #require(NSEvent(cgEvent: cg))
        #expect(event.locationInWindow == NSPoint(x: point.x, y: window.frame.height - point.y))
        return event
    }

    /// One notch of a wheel that clicks: `lines` down (negative) or up, or sideways.
    private func notch(dy: Int32 = -1, dx: Int32 = 0, at point: NSPoint = NSPoint(x: 600, y: 450), in window: NSWindow) throws -> NSEvent {
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0))
        return try event(cg, at: point, in: window)
    }

    /// A trackpad's step at `phase` (1 began, 2 changed, 4 ended).
    private func trackpad(phase: Int64, dy: Int32, in window: NSWindow) throws -> NSEvent {
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: 0, wheel3: 0))
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(dy))
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(dy))
        return try event(cg, at: NSPoint(x: 600, y: 450), in: window)
    }

    private func value(_ script: String, in page: WKWebView) async throws -> Double {
        let result = try await page.callAsyncJavaScript("return \(script)", arguments: [:], in: nil, contentWorld: .page)
        return (result as? NSNumber)?.doubleValue ?? .nan
    }

    private func list(_ script: String, in page: WKWebView) async throws -> [[Double]] {
        let result = try await page.callAsyncJavaScript("return \(script)", arguments: [:], in: nil, contentWorld: .page) as? [Any] ?? []
        return result.map { ($0 as? [Any] ?? [$0]).compactMap { ($0 as? NSNumber)?.doubleValue } }
    }

    private func with(on: Bool, reduceMotion: Bool? = nil, _ body: () async throws -> Void) async throws {
        let was = WheelGlide.isOn
        WheelGlide.isOn = on
        WheelGlide.debugReducesMotion = reduceMotion
        defer { WheelGlide.isOn = was; WheelGlide.debugReducesMotion = nil }
        try await body()
    }

    // MARK: The path

    @Test func aNotchEasesOutAndArrivesExactly() {
        var path = WheelGlide.Path()
        path.add(20)
        var sent: [CGFloat] = []
        for i in 1...9 { sent.append(path.step(at: Double(i) / 9)) }
        #expect(sent.reduce(0, +) == 20)
        #expect(sent.first! > sent.last!, "faster at first: \(sent)")
        #expect(sent.allSatisfy { $0 >= 0 && $0 == $0.rounded() })
    }

    @Test func notchesInARowAddUpAndTurningBackDropsTheRest() {
        var path = WheelGlide.Path()
        path.add(20)
        _ = path.step(at: 0.3)
        let left = path.remaining
        path.add(20)
        #expect(path.total == left + 20)
        _ = path.step(at: 0.3)
        path.add(-20)
        #expect(path.total == -20)
    }

    // MARK: A real tab

    @Test func offAWheelScrollsAsItAlwaysHas() async throws {
        try await with(on: false) {
            let (window, page) = try await loaded()
            defer { window.orderOut(nil) }
            page.scrollWheel(with: try notch(in: window))
            try await Task.sleep(for: .milliseconds(400))
            do { let v = try await value("scrollY", in: page); #expect(v == 40, "scrollY") }
            let wheels = try await list("__wheels", in: page)
            #expect(wheels.count == 1, "\(wheels)")
        }
    }

    @Test func onANotchGlidesHalfAsFarOverFrames() async throws {
        try await with(on: true) {
            let (window, page) = try await loaded()
            defer { window.orderOut(nil) }
            page.scrollWheel(with: try notch(in: window))
            try await Task.sleep(for: .milliseconds(400))
            do { let v = try await value("scrollY", in: page); #expect(v == 20, "scrollY") }
            let ys = try await list("__ys", in: page).compactMap(\.first)
            #expect(ys.count >= 3, "glided over frames: \(ys)")
            // The page hears every step as pixels.
            let wheels = try await list("__wheels", in: page)
            #expect(wheels.count >= 3, "\(wheels)")
            #expect(wheels.allSatisfy { $0[2] == 0 })
            #expect(wheels.reduce(0) { $0 + $1[1] } == 20, "\(wheels)")
        }
    }

    @Test func notchesInARowMakeOneLongerGlide() async throws {
        try await with(on: true) {
            let (window, page) = try await loaded()
            defer { window.orderOut(nil) }
            for _ in 0..<3 {
                page.scrollWheel(with: try notch(in: window))
                try await Task.sleep(for: .milliseconds(40))
            }
            try await Task.sleep(for: .milliseconds(400))
            do { let v = try await value("scrollY", in: page); #expect(v == 60, "scrollY") }
            let ys = try await list("__ys", in: page).compactMap(\.first)
            #expect(zip(ys, ys.dropFirst()).allSatisfy { $1 >= $0 }, "only down: \(ys)")
        }
    }

    @Test func aFastSpinStillGoesFurther() async throws {
        try await with(on: true) {
            let (window, page) = try await loaded()
            defer { window.orderOut(nil) }
            page.scrollWheel(with: try notch(dy: -4, in: window))
            try await Task.sleep(for: .milliseconds(400))
            do { let v = try await value("scrollY", in: page); #expect(v == 80, "scrollY") }
        }
    }

    @Test func sidewaysToo() async throws {
        try await with(on: true) {
            let (window, page) = try await loaded()
            defer { window.orderOut(nil) }
            page.scrollWheel(with: try notch(dy: 0, dx: -1, in: window))
            try await Task.sleep(for: .milliseconds(400))
            do { let v = try await value("scrollX", in: page); #expect(v == 20, "scrollX") }
            do { let v = try await value("scrollY", in: page); #expect(v == 0, "scrollY") }
        }
    }

    @Test func theScrollerUnderThePointerScrolls() async throws {
        try await with(on: true) {
            let (window, page) = try await loaded()
            defer { window.orderOut(nil) }
            page.scrollWheel(with: try notch(at: NSPoint(x: 150, y: 150), in: window))
            try await Task.sleep(for: .milliseconds(400))
            do { let v = try await value("document.getElementById('box').scrollTop", in: page); #expect(v == 20, "document.getElementById('box').scrollTop") }
            do { let v = try await value("scrollY", in: page); #expect(v == 0, "scrollY") }
            page.scrollWheel(with: try notch(at: NSPoint(x: 550, y: 150), in: window))
            try await Task.sleep(for: .milliseconds(400))
            do { let v = try await value("document.querySelector('iframe').contentWindow.scrollY", in: page); #expect(v == 20, "document.querySelector('iframe').contentWindow.scrollY") }
            do { let v = try await value("scrollY", in: page); #expect(v == 0, "scrollY") }
        }
    }

    @Test func aPageThatKeepsTheWheelGetsItAndNothingScrolls() async throws {
        try await with(on: true) {
            let (window, page) = try await loaded()
            defer { window.orderOut(nil) }
            _ = try await value("(__keep = true, 1)", in: page)
            page.scrollWheel(with: try notch(in: window))
            try await Task.sleep(for: .milliseconds(400))
            do { let v = try await value("scrollY", in: page); #expect(v == 0, "scrollY") }
            let wheels = try await list("__wheels", in: page)
            #expect(wheels.reduce(0) { $0 + $1[1] } == 20, "\(wheels)")
        }
    }

    @Test func reduceMotionTakesTheShorterStepAtOnce() async throws {
        try await with(on: true, reduceMotion: true) {
            let (window, page) = try await loaded()
            defer { window.orderOut(nil) }
            page.scrollWheel(with: try notch(in: window))
            try await Task.sleep(for: .milliseconds(400))
            do { let v = try await value("scrollY", in: page); #expect(v == 20, "scrollY") }
            let wheels = try await list("__wheels", in: page)
            #expect(wheels.count == 1, "\(wheels)")
        }
    }

    /// Settings › Appearance › Reduce motion does the same with the Mac's own off.
    @Test func zigzagsOwnReduceMotionStopsTheGlideToo() async throws {
        let was = Tokens.Motion.reducesMotionHere, mac = Tokens.Motion.debugMacReducesMotion
        defer { Tokens.Motion.reducesMotionHere = was; Tokens.Motion.debugMacReducesMotion = mac }
        Tokens.Motion.debugMacReducesMotion = false
        Tokens.Motion.reducesMotionHere = true
        try await with(on: true) {
            let (window, page) = try await loaded()
            defer { window.orderOut(nil) }
            page.scrollWheel(with: try notch(in: window))
            try await Task.sleep(for: .milliseconds(400))
            let wheels = try await list("__wheels", in: page)
            #expect(wheels.count == 1, "\(wheels)")
        }
    }

    @Test func aTrackpadIsLeftAlone() async throws {
        try await with(on: true) {
            let (window, page) = try await loaded()
            defer { window.orderOut(nil) }
            let steps = [try trackpad(phase: 1, dy: -30, in: window), try trackpad(phase: 2, dy: -30, in: window), try trackpad(phase: 4, dy: 0, in: window)]
            #expect(steps.allSatisfy { !WheelGlide.isWheel($0) })
            for step in steps {
                page.scrollWheel(with: step)
                try await Task.sleep(for: .milliseconds(16))
            }
            try await Task.sleep(for: .milliseconds(400))
            do { let v = try await value("scrollY", in: page); #expect(v == 60, "scrollY") }
        }
    }
}
