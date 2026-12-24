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
        let webView: WKWebView
        let findBarOverlay = NSView()
        init(window: NSWindow, webView: WKWebView) { self.window = window; self.webView = webView }
        var focusedPaneFrame: NSRect { webView.frame }
        var findBarHeaderHeight: CGFloat { 0 }
        var findBarIsCovered: Bool { false }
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
}
