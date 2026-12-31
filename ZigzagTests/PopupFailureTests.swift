import AppKit
import Testing
import WebKit
@testable import Zigzag

/// A pop-up whose page can't come says why, as a tab does, rather than stay white.
@MainActor @Suite(.serialized) struct PopupFailureTests {
    private func inPopUp(_ path: String, _ body: (PopupWindowController, WKWebView) async throws -> Void) async throws {
        let server = try LocalPageServer { _, path in
            path == "/empty" ? LocalPageServer.Reply(status: "502 Bad Gateway") : .html("<!doctype html><title>page</title>page")
        }
        let site = try await server.start()
        defer { server.stop() }
        let page = PopupWindowController.open(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: nil, opener: nil)
        let popup = try #require(PopupWindowController.all.first { $0.webView === page })
        defer { popup.window?.close() }
        page.load(URLRequest(url: try #require(URL(string: site.absoluteString + path))))
        try await body(popup, page)
    }

    private func says(_ text: String, _ page: WKWebView) async throws -> Bool {
        for _ in 0..<250 {
            if let shown = try? await page.evaluateJavaScript("document.body.innerText") as? String, shown.contains(text) { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    @Test func aServerErrorWithNothingInItIsExplained() async throws {
        try await inPopUp("/empty") { _, page in
            let said = try await says("This site sent a broken page", page)
            #expect(said)
            #expect(page.url?.path() == "/empty")
        }
    }

    @Test func aPageThatStopsAgainSaysSo() async throws {
        try await inPopUp("/") { popup, page in
            let came = try await says("page", page)
            try #require(came)
            // The first document can still be visible when reload() returns.
            _ = try await page.evaluateJavaScript("document.body.textContent = 'original'")
            popup.webViewWebContentProcessDidTerminate(page)
            let reloaded = try await says("page", page)
            try #require(reloaded)
            #expect(page.title == "page", "loaded again the first time")
            popup.webViewWebContentProcessDidTerminate(page)
            let said = try await says("This page keeps stopping", page)
            #expect(said)
        }
    }
}
