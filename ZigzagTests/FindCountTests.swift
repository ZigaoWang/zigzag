import AppKit
import Testing
import WebKit
@testable import Zigzag

/// The find bar's count is WebKit's own (#180): the matches it goes through and marks, and no others. Checked on a
/// page with hidden text, a word split across inline elements, two blocks side by side and a frame.
@MainActor
@Suite(.serialized)
struct FindCountTests {
    private final class Marker {}

    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    private func page() async throws -> (WKWebView, NSWindow) {
        let url = try #require(Bundle(for: Marker.self).url(forResource: "find-count", withExtension: "html"))
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.inactiveSchedulingPolicy = .none
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        // In a window, as in the browser: find draws its match there.
        let window = NSWindow(contentRect: webView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        // The frame's own page loads on its own.
        let end = Date().addingTimeInterval(5)
        while Date() < end {
            if await PageFind.count("banana", in: webView) == 3 { break }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return (webView, window)
    }

    @Test func webKitsFindIsThere() {
        #expect(PageFind.isAvailable)
    }

    @Test func countsWhatIsShownAndNothingElse() async throws {
        let (webView, window) = try await page()
        defer { window.close() }
        // Two in plain text (one in capitals) and one split across bold and italic; none of the hidden ones.
        #expect(await PageFind.count("apple", in: webView) == 3)
        #expect(await PageFind.count("APPLE", in: webView) == 3)
        // One on the page, two in the frame.
        #expect(await PageFind.count("banana", in: webView) == 3)
        // Blocks side by side don't run together.
        #expect(await PageFind.count("pearplum", in: webView) == 0)
        #expect(await PageFind.count("pear", in: webView) == 1)
        #expect(await PageFind.count("not on the page", in: webView) == 0)
    }

    /// Going through the matches says the same count each time, and where you are, wrapping around.
    @Test func findGoesThroughTheMatchesItCounts() async throws {
        let (webView, window) = try await page()
        defer { window.close() }
        var places: [Int] = []
        for _ in 0..<4 {
            let result = try #require(await PageFind.find("apple", in: webView, backwards: false))
            #expect(result.count == 3)
            places.append(try #require(result.index))
        }
        #expect(places == [0, 1, 2, 0])
        let back = try #require(await PageFind.find("apple", in: webView, backwards: true))
        #expect(back.count == 3)
        #expect(back.index == 2)
        let none = try #require(await PageFind.find("pearplum", in: webView, backwards: false))
        #expect(none.count == 0)
    }

    /// The count follows the page as it changes.
    @Test func countsThePageAsItIsNow() async throws {
        let (webView, window) = try await page()
        defer { window.close() }
        _ = try await webView.evaluateJavaScript("document.body.insertAdjacentHTML('beforeend', '<p>one more apple</p>'); 0")
        #expect(await PageFind.count("apple", in: webView) == 4)
        _ = try await webView.evaluateJavaScript("document.querySelector('.gone').style.display = 'block'; 0")
        // The newly shown text counts once the page has laid it out, which can take a moment under load.
        var count = await PageFind.count("apple", in: webView)
        for _ in 0..<40 where count != 6 {
            try await Task.sleep(for: .milliseconds(50))
            count = await PageFind.count("apple", in: webView)
        }
        #expect(count == 6)
    }

    private final class Host: FindBarHost {
        let window: NSWindow?
        var webView: WKWebView
        let findBarOverlay = NSView()
        init(window: NSWindow, webView: WKWebView) { self.window = window; self.webView = webView; focusedPaneFrame = webView.frame }
        var focusedPaneFrame: NSRect
        var findBarHeaderHeight: CGFloat { 0 }
        var findBarIsCovered = false
        var findableWebView: WKWebView? { webView }
        var findablePDF: PDFViewerView?
    }

    /// ⌘G with the bar closed goes one match on, not two.
    @Test func findNextWithTheBarClosedStepsOnce() async throws {
        let (webView, window) = try await page()
        defer { window.close() }
        let host = Host(window: window, webView: webView)
        let bar = FindBarController(window: host)
        bar.show(query: "apple", focus: false, animated: false)
        for _ in 0..<40 where bar.place != 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(bar.place == 0)
        bar.hide()
        bar.next(backwards: false)
        try await Task.sleep(for: .milliseconds(800))
        #expect(bar.place == 0)
    }

    /// A PDF still on its way: the bar says nothing, then finds in it by itself once it's here.
    @Test func findingInAPDFStillLoadingWaitsForIt() async throws {
        let viewer = PDFViewerView(url: try #require(URL(string: "https://example.com/paper.pdf")), isPrivate: true)
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = viewer
        defer { window.close() }
        let host = Host(window: window, webView: WKWebView(frame: viewer.bounds))
        host.findablePDF = viewer
        let bar = FindBarController(window: host)
        bar.show(query: "hello", focus: false, animated: false)
        try await Task.sleep(for: .milliseconds(400))
        #expect(bar.debugCount.isEmpty && bar.debugArrowsEnabled)
        let (document, info) = try #require(await PDFViewerView.open(SafePDFTests.pdf(pages: 3)))
        viewer.show(document, info: info)
        for _ in 0..<100 where bar.debugCount.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(bar.debugCount.contains("1") && bar.debugCount.contains("3"), "\(bar.debugCount)")
    }

    /// The bar was used on a page, and a PDF comes there: once you find in the PDF, the page under its viewer no longer
    /// writes a count when it finishes loading.
    @Test func thePageUnderAPDFIsntCounted() async throws {
        let (webView, window) = try await page()
        defer { window.close() }
        let host = Host(window: window, webView: webView)
        let bar = FindBarController(window: host)
        bar.show(query: "apple", focus: false, animated: false)
        for _ in 0..<40 where bar.place != 0 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(bar.debugCount.contains("3"), "\(bar.debugCount)")
        host.findablePDF = PDFViewerView(url: try #require(URL(string: "https://example.com/paper.pdf")), isPrivate: true)
        // Nothing found in the PDF yet: the last page's count doesn't stay.
        webView.loadHTMLString("<p>apple and apple</p>", baseURL: nil)
        for _ in 0..<100 where bar.debugCount.contains("3") { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!bar.debugCount.contains("3"), "\(bar.debugCount)")
        bar.show(query: "pear", focus: false, animated: false)
        webView.loadHTMLString("<p>pear and pear</p>", baseURL: nil)
        for _ in 0..<100 where webView.isLoading { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(500))
        #expect(bar.debugCount.isEmpty && bar.debugArrowsEnabled, "\(bar.debugCount)")
    }

    /// A long page saying "apple" twelve times, in a window with room over it for the find bar's field.
    private func longPage(_ word: String = "apple", times: Int = 12) async throws -> (WKWebView, NSWindow, Host) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.preferences.inactiveSchedulingPolicy = .none
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: webView.frame)
        content.addSubview(webView)
        window.contentView = content
        let host = Host(window: window, webView: webView)
        host.findBarOverlay.frame = content.bounds
        content.addSubview(host.findBarOverlay)
        webView.loadHTMLString((0..<times).map { "<p style='height: 400px'>\(word) \($0)</p>" }.joined(), baseURL: URL(string: "https://example.com/long"))
        for _ in 0..<100 {
            if await PageFind.count(word, in: webView) == min(times, PageFind.maxCount + 1) { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        return (webView, window, host)
    }

    private func scrollY(_ webView: WKWebView) async throws -> Double {
        try #require(try await webView.evaluateJavaScript("window.scrollY") as? Double)
    }

    private func until(_ done: () -> Bool) async throws {
        for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(50)) }
    }

    /// ⌘F with the page in front and the bar open: back in its field, on the match you were on.
    @Test func commandFBackIntoTheBarStaysOnTheMatch() async throws {
        let (webView, window, host) = try await longPage()
        defer { window.close() }
        let bar = FindBarController(window: host)
        bar.show(query: "apple", focus: false, animated: false)
        try await until { bar.place == 0 }
        bar.next(backwards: false)
        try await until { bar.place == 1 }
        window.makeFirstResponder(webView)
        let place = try await scrollY(webView)
        bar.toggle()
        try await Task.sleep(for: .milliseconds(600))
        #expect(bar.place == 1 && bar.debugCount.contains("2"), "\(bar.debugCount)")
        #expect(try await scrollY(webView) == place)
        #expect(window.firstResponder is NSTextView, "typing goes to the bar")
    }

    /// Back on a tab you were finding in: the page is where you left it, on the same match, and Next goes on from there.
    @Test func backOnATabThePageAndTheMatchStay() async throws {
        let (webView, window, host) = try await longPage()
        defer { window.close() }
        let other = WKWebView(frame: webView.frame)
        let bar = FindBarController(window: host)
        bar.show(query: "apple", focus: false, animated: false)
        try await until { bar.place == 0 }
        for i in 1...4 {
            bar.next(backwards: false)
            try await until { bar.place == i }
        }
        #expect(bar.place == 4)
        // Read on a little past the match.
        _ = try await webView.evaluateJavaScript("window.scrollBy(0, 150); 0")
        let left = try await scrollY(webView)

        host.webView = other
        webView.isHidden = true
        bar.pageChanged()
        #expect(!bar.isVisible)
        host.webView = webView
        webView.isHidden = false
        bar.pageChanged()
        #expect(bar.isVisible)
        try await until { bar.debugTicks == 12 }
        #expect(bar.place == 4 && bar.debugCount.contains("5") && bar.debugCount.contains("12"), "\(bar.debugCount)")
        #expect(try await scrollY(webView) == left)
        bar.next(backwards: false)
        try await until { bar.place == 5 }
        #expect(bar.place == 5)
    }

    /// ⌘E finds what's selected and stays on it: the third of the words, not the one after.
    @Test func useSelectionForFindStaysOnTheWordYouPicked() async throws {
        let (webView, window, host) = try await longPage()
        defer { window.close() }
        let bar = FindBarController(window: host)
        _ = try await webView.evaluateJavaScript("""
            (() => { const p = document.querySelectorAll('p')[2]; p.scrollIntoView(); const r = document.createRange();
              r.setStart(p.firstChild, 0); r.setEnd(p.firstChild, 5); getSelection().removeAllRanges(); getSelection().addRange(r); return 0; })()
            """)
        bar.findSelection()
        try await until { bar.place != nil }
        #expect(bar.place == 2 && bar.debugCount.contains("3") && bar.debugCount.contains("12"), "\(bar.debugCount)")
    }

    /// The same in a PDF: its pages stay where they are.
    @Test func backOnAPDFThePagesAndTheMatchStay() async throws {
        let viewer = PDFViewerView(url: try #require(URL(string: "https://example.com/paper.pdf")), isPrivate: true)
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = viewer
        defer { window.close() }
        let (document, info) = try #require(await PDFViewerView.open(SafePDFTests.pdf(pages: 3)))
        viewer.show(document, info: info)
        func said(_ found: (place: Int, count: Int)?) -> [Int]? { found.map { [$0.place, $0.count] } }
        let first = said(await viewer.find("hello", backwards: false, fromStart: true))
        #expect(first == [1, 3])
        let second = said(await viewer.find("hello", backwards: false, fromStart: false))
        #expect(second == [2, 3] && viewer.findPlace == 1)
        viewer.clearFind()
        #expect(viewer.findPlace == nil)
        viewer.pdfView.go(toPage: 0, y: nil, animated: false)
        let top = viewer.pdfView.currentPage
        let again = said(await viewer.findAgain("hello", at: 1))
        #expect(again == [2, 3] && viewer.pdfView.currentPage == top)
        let next = said(await viewer.find("hello", backwards: false, fromStart: false))
        #expect(next == [3, 3] && viewer.pdfView.currentPage != top)
        let gone = said(await viewer.findAgain("not there", at: 1))
        #expect(gone == [0, 0])
    }

    /// Half a word in an input method isn't searched, and its Esc is its own; the next Esc closes the bar, with Caps Lock
    /// on too, but never while something is open over it.
    @Test func anInputMethodsWordAndEscAreItsOwn() async throws {
        let (_, window, host) = try await longPage()
        defer { window.close() }
        let bar = FindBarController(window: host)
        bar.show(focus: true, animated: false)
        let editor = try #require(window.firstResponder as? NSTextView)
        let none = NSRange(location: NSNotFound, length: 0)
        editor.setMarkedText("app", selectedRange: NSRange(location: 3, length: 0), replacementRange: none)
        try await Task.sleep(for: .milliseconds(300))
        #expect(!bar.hasQuery && bar.debugCount.isEmpty)
        func esc(_ flags: NSEvent.ModifierFlags = []) throws -> NSEvent { try .key(53, flags, typed: "\u{1b}", in: window) }
        #expect(!bar.debugTakesEsc(try esc()))
        editor.insertText("apple", replacementRange: none)
        try await until { bar.place == 0 }
        #expect(bar.hasQuery && bar.debugCount.contains("12"), "\(bar.debugCount)")
        #expect(bar.debugTakesEsc(try esc()))
        #expect(bar.debugTakesEsc(try esc(.capsLock)))
        #expect(!bar.debugTakesEsc(try esc(.command)))
        host.findBarIsCovered = true
        #expect(!bar.debugTakesEsc(try esc()))
    }

    /// Never wider than the page it's over.
    @Test func theBarFitsANarrowPage() async throws {
        let (_, window, host) = try await longPage()
        defer { window.close() }
        let bar = FindBarController(window: host)
        bar.show(focus: false, animated: false)
        let panel = try #require(host.findBarOverlay.subviews.first { $0 is FloatingPanelView })
        #expect(panel.frame.width == Tokens.Metric.findBarWidth)
        host.focusedPaneFrame = NSRect(x: 100, y: 0, width: 260, height: 600)
        bar.reposition()
        #expect(panel.frame.minX == 100 + Tokens.Space.x3 && panel.frame.maxX == 360 - Tokens.Space.x3)
    }

    /// The sidebar on the right sliding away or back: the bar goes along with the page's edge, and a plain layout puts
    /// it in its place at once.
    @Test func theBarRidesTheSidebarsSlide() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let (_, window, host) = try await longPage()
        defer { window.close() }
        let bar = FindBarController(window: host)
        bar.show(focus: false, animated: false)
        let panel = try #require(host.findBarOverlay.subviews.first { $0 is FloatingPanelView })
        let from = panel.frame.minX, page = host.focusedPaneFrame
        host.focusedPaneFrame = NSRect(x: page.minX, y: page.minY, width: page.width - 80, height: page.height)
        bar.reposition(slide: 0.2)
        #expect(panel.frame.minX == from - 80)
        let ride = panel.layer?.animation(forKey: "follow") as? CABasicAnimation
        #expect((ride?.fromValue as? NSValue)?.caTransform3DValue.m41 == 80 && ride?.duration == 0.2)
        panel.layer?.removeAllAnimations()
        host.focusedPaneFrame = page
        bar.reposition()
        #expect(panel.frame.minX == from && panel.layer?.animation(forKey: "follow") == nil)
    }

    /// Past 1,000 the count is short, so the field keeps its room; pointing at it says it in full.
    @Test func overAThousandMatchesTheCountIsShort() async throws {
        let (_, window, host) = try await longPage("pear", times: 1100)
        defer { window.close() }
        let bar = FindBarController(window: host)
        bar.show(query: "pear", focus: false, animated: false)
        try await until { !bar.debugCount.isEmpty }
        #expect(bar.debugCount == "\(1000.formatted())+")
        #expect(bar.debugCountInFull?.contains("1") == true && bar.debugCountInFull != bar.debugCount)
    }
}
