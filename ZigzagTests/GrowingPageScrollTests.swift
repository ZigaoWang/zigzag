import AppKit
import WebKit
import Testing
@testable import Zigzag

/// Two fingers scrolling a long page that grows as it goes (a shop's results loading more, pictures filling in above):
/// the page only ever moves the way the fingers do, and by as much.
@MainActor
struct GrowingPageScrollTests {
    /// A page like a shop's: rows whose pictures load late and grow, more rows as the end comes near, and a sideways
    /// strip of items under the pointer's row.
    static let page = """
    <!doctype html><html><head><meta charset="utf-8"><style>
    body { margin: 0; font: 14px sans-serif; }
    .row { border-bottom: 1px solid #ddd; padding: 8px; }
    .pic { height: 20px; background: #eee; }
    .strip { display: flex; overflow-x: auto; gap: 8px; }
    .strip div { flex: 0 0 180px; height: 120px; background: #cde; }
    </style></head><body><div id="list"></div><script>
    const list = document.getElementById('list');
    let n = 0;
    window.__ys = [];
    addEventListener('scroll', () => __ys.push(scrollY), { passive: true });
    const more = () => {
      for (let i = 0; i < 20; i++, n++) {
        const row = document.createElement('div');
        row.className = 'row';
        if (n % 7 === 3) {
          const strip = document.createElement('div');
          strip.className = 'strip';
          for (let k = 0; k < 12; k++) strip.appendChild(document.createElement('div'));
          row.appendChild(strip);
        } else {
          row.innerHTML = '<div class="pic"></div><p>Item ' + n + '</p>';
          const pic = row.firstChild;
          setTimeout(() => { pic.style.height = '160px'; }, 60 + (n % 5) * 40);
        }
        list.appendChild(row);
      }
    };
    more();
    addEventListener('scroll', () => { if (scrollY + innerHeight > document.body.scrollHeight - 1500) more(); }, { passive: true });
    </script></body></html>
    """

    /// A two-finger trackpad scroll at `phase` (1 began, 2 changed, 4 ended; `momentum` the same for the glide), `dx`
    /// and `dy` points (negative `dy` scrolls down), at `point` in the window.
    private func scroll(phase: Int64 = 0, momentum: Int64 = 0, dx: Int32 = 0, dy: Int32 = 0, at point: NSPoint, in window: NSWindow) throws -> NSEvent {
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0))
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(dy))
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(dy))
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(dx))
        let screen = window.convertPoint(toScreen: point)
        cg.location = CGPoint(x: screen.x, y: (NSScreen.screens.first?.frame.height ?? 0) - screen.y)
        cg.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(ProcessInfo.processInfo.processIdentifier))
        let event = try #require(NSEvent(cgEvent: cg))
        return event
    }

    private func loaded() async throws -> (NSWindow, BrowserWebView) {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let page = BrowserWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        window.contentView = page
        window.orderFrontRegardless()
        page.loadHTMLString(Self.page, baseURL: URL(string: "https://shop.example"))
        for _ in 0..<200 where page.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(400))
        return (window, page)
    }

    private func ys(_ page: WKWebView) async throws -> [Double] {
        let values = try await page.callAsyncJavaScript("return __ys", arguments: [:], in: nil, contentWorld: .page) as? [Any] ?? []
        return values.compactMap { ($0 as? NSNumber)?.doubleValue }
    }

    /// Every place the page scrolled to, in order, never further up than the one before.
    private func expectOnlyDown(_ ys: [Double], _ comment: Comment) {
        let back = zip(ys, ys.dropFirst()).filter { $1 < $0 - 0.5 }
        #expect(back.isEmpty, comment)
    }

    /// Sends one gesture: `steps` of (`dx`, `dy`) a frame apart, then the fingers lift and the page glides.
    private func gesture(_ steps: [(Int32, Int32)], glide: Int = 20, on page: BrowserWebView, in window: NSWindow) async throws {
        let point = NSPoint(x: 400, y: 300)
        page.scrollWheel(with: try scroll(phase: 128, at: point, in: window))
        for (i, step) in steps.enumerated() {
            page.scrollWheel(with: try scroll(phase: i == 0 ? 1 : 2, dx: step.0, dy: step.1, at: point, in: window))
            try await Task.sleep(for: .milliseconds(16))
        }
        page.scrollWheel(with: try scroll(phase: 4, at: point, in: window))
        let last = steps.last?.1 ?? 0
        for i in 0..<glide {
            let dy = Int32(Double(last) * pow(0.9, Double(i)))
            page.scrollWheel(with: try scroll(momentum: i == 0 ? 1 : 2, dy: dy, at: point, in: window))
            try await Task.sleep(for: .milliseconds(16))
        }
        page.scrollWheel(with: try scroll(momentum: 3, at: point, in: window))
        try await Task.sleep(for: .milliseconds(300))
    }

    @Test func scrollingDownAGrowingPageOnlyGoesDown() async throws {
        let (window, page) = try await loaded()
        defer { window.orderOut(nil) }
        for _ in 0..<4 { try await gesture(Array(repeating: (0, -30), count: 20), on: page, in: window) }
        let ys = try await ys(page)
        try #require(ys.count > 10, "the page scrolled")
        expectOnlyDown(ys, "straight down")
        #expect((ys.last ?? 0) > 1500)
    }

    @Test func aScrollDownThatStartsALittleSidewaysStillScrollsDown() async throws {
        guard NSEvent.isSwipeTrackingFromScrollEventsEnabled, SwipeNavigator.isOn else { return }
        let (window, page) = try await loaded()
        defer { window.orderOut(nil) }
        // There's a page to go back to, so a sideways start may be a swipe.
        page.swipeNavigator.debugCanGo = (true, false)
        var sent: Double = 0
        for _ in 0..<4 {
            let steps: [(Int32, Int32)] = [(6, -2), (5, -3), (2, -12)] + Array(repeating: (1, -30), count: 18)
            sent += steps.reduce(0) { $0 - Double($1.1) }
            try await gesture(steps, glide: 0, on: page, in: window)
            #expect(page.swipeNavigator.isClean)
        }
        let ys = try await ys(page)
        expectOnlyDown(ys, "down after a sideways start")
        // Up and down is the page's: it moves about as far as the fingers did.
        #expect((ys.last ?? 0) > sent * 0.8, "moved \(ys.last ?? 0) of \(sent)")
    }
}
