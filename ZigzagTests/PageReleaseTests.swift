import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// A tab that closes or sleeps lets go of its web view, so WebKit can end the page's process and give its memory
/// back (#500). Closed-tab undo keeps only the address and history, never the page.
@MainActor @Suite(.serialized) struct PageReleaseTests {
    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    private func pages() throws -> (folder: URL, first: URL, second: URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("release-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let first = folder.appendingPathComponent("first.html"), second = folder.appendingPathComponent("second.html")
        try "<title>First</title><p>first".write(to: first, atomically: true, encoding: .utf8)
        try "<title>Second</title><p>second".write(to: second, atomically: true, encoding: .utf8)
        return (folder, first, second)
    }

    @Test func aClosedTabLetsGoOfItsPageAndItself() async throws {
        let (folder, first, second) = try pages()
        defer { try? FileManager.default.removeItem(at: folder) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let other = Tab(url: nil, title: "Other", spaceID: space)
        var closing: Tab? = Tab(url: first, title: "First", spaceID: space)
        manager.adopt([other, closing!], in: space)
        manager.select(closing!)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        #expect(await until { closing?.webView?.url == first && closing?.webView?.isLoading == false })
        closing?.load(second)
        #expect(await until { closing?.webView?.url == second && closing?.webView?.isLoading == false })
        weak var page = closing?.webView
        weak var tab = closing
        let id = try #require(closing?.id)
        manager.close(closing!)
        closing = nil
        #expect(await until { page == nil }, "the closed tab's web view is still held")
        #expect(await until { tab == nil }, "the closed tab is still held")
        // ⇧⌘T still brings it back where it was, with its history.
        let back = try #require(manager.reopenClosedTab(id))
        #expect(await until { back.webView?.url == second && back.canGoBack })
    }

    @Test func aSleepingTabLetsGoOfItsPage() async throws {
        let (folder, first, _) = try pages()
        defer { try? FileManager.default.removeItem(at: folder) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let other = Tab(url: nil, title: "Other", spaceID: space)
        let sleeper = Tab(url: first, title: "First", spaceID: space)
        manager.adopt([other, sleeper], in: space)
        manager.select(sleeper)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        #expect(await until { sleeper.webView?.url == first && sleeper.webView?.isLoading == false })
        weak var page = sleeper.webView
        manager.select(other)
        sleeper.suspend(because: "test", chosen: true)
        #expect(await until { sleeper.isAsleep })
        #expect(await until { page == nil }, "the sleeping tab's web view is still held")
    }

    /// Tabs opened and closed: every page, and the controller holding its scripts and handlers, is freed (#651).
    /// WebKit's handlers hold their controller, so it goes only once they're taken out.
    @Test func closedTabsLetGoOfTheirPagesAndScripts() async throws {
        let (folder, first, _) = try pages()
        defer { try? FileManager.default.removeItem(at: folder) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let home = Tab(url: nil, title: "Home", spaceID: space)
        manager.adopt([home], in: space)
        manager.select(home)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        final class Kept { weak var page: WKWebView?; weak var scripts: WKUserContentController? }
        var kept: [Kept] = []
        for _ in 0..<3 {
            let tabs = (0..<5).map { _ in manager.newTab(url: first, select: false) }
            for tab in tabs {
                manager.select(tab)
                #expect(await until { tab.webView?.isLoading == false && tab.webView?.url != nil })
                let page = Kept()
                page.page = tab.webView
                page.scripts = tab.webView?.configuration.userContentController
                kept.append(page)
            }
            for tab in tabs { manager.close(tab) }
        }
        #expect(await until { kept.allSatisfy { $0.page == nil } }, "closed tabs' web views are still held")
        // WebKit keeps the last page closed a while, its scripts with it, until another page comes.
        #expect(await until { kept.dropLast().allSatisfy { $0.scripts == nil } }, "closed tabs' page scripts are still held")
        let next = manager.newTab(url: first, select: true)
        #expect(await until { next.webView?.isLoading == false && next.webView?.url != nil })
        manager.close(next)
        #expect(await until { kept.last?.scripts == nil }, "the last closed tab's page scripts are still held")
    }

    /// Closed, Reader leaves nothing behind: its web view, and the controller holding its script and handler, are freed.
    @Test func aClosedReaderLetsGoOfItsPageAndScripts() async throws {
        let article = Reader.Article(title: "T", byline: "", site: "S", content: "<p>x</p>", length: 1, lang: "en")
        let url = try #require(URL(string: "https://example.com/story"))
        final class Kept { weak var page: WKWebView?; weak var scripts: WKUserContentController? }
        var kept: [Kept] = []
        for _ in 0..<3 {
            let view = ReaderView(store: .nonPersistent())
            view.show(article, from: url)
            for _ in 0..<500 where view.webView.isLoading { try await Task.sleep(for: .milliseconds(20)) }
            let page = Kept()
            page.page = view.webView
            page.scripts = view.webView.configuration.userContentController
            kept.append(page)
        }
        // WebKit keeps the last page closed a while.
        #expect(await until { kept.dropLast().allSatisfy { $0.page == nil && $0.scripts == nil } }, "closed Readers' scripts are still held")
    }

    /// Opens a page's window.open into a tab, as the browser window does with the configuration WebKit hands over.
    private final class Opener: NSObject, WKUIDelegate {
        let spaceID: UUID
        var opened: Tab?
        init(spaceID: UUID) { self.spaceID = spaceID }
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction,
                     windowFeatures: WKWindowFeatures) -> WKWebView? {
            let tab = Tab(url: nil, spaceID: spaceID, configuration: configuration)
            opened = tab
            return tab.ensureWebView()
        }
    }

    /// A pop-up shares its opener's scripts: closing the opener leaves them working in the pop-up, and they go with
    /// the last of the two.
    @Test func aPopUpKeepsItsOpenersScriptsUntilItCloses() async throws {
        let (folder, first, _) = try pages()
        defer { try? FileManager.default.removeItem(at: folder) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        var opening: Tab? = Tab(url: first, title: "First", spaceID: space)
        let other = Tab(url: nil, title: "Other", spaceID: space)
        manager.adopt([other, opening!], in: space)
        manager.select(opening!)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        #expect(await until { opening?.webView?.url == first && opening?.webView?.isLoading == false })
        let opener = Opener(spaceID: space)
        weak var scripts = opening?.webView?.configuration.userContentController
        if let page = opening?.webView {
            page.configuration.preferences.javaScriptCanOpenWindowsAutomatically = true
            page.uiDelegate = opener
            _ = try? await page.evaluateJavaScript("window.open('about:blank'); 1")
        }
        #expect(await until { opener.opened?.webView != nil })
        var popUp = try #require(opener.opened)
        opener.opened = nil
        manager.adopt([popUp], in: space)
        #expect(scripts != nil && popUp.webView?.configuration.userContentController === scripts)
        manager.close(opening!)
        opening = nil
        try? await Task.sleep(for: .milliseconds(300))
        // Still there: WebKit refuses a second handler of the same name.
        #expect(scripts.map { shared in catchingException { shared.add(PageMessages.shared, contentWorld: .defaultClient, name: "zigzagHover") } != nil } == true)
        manager.close(popUp)
        popUp = Tab(url: nil, spaceID: space)
        #expect(await until { scripts == nil }, "the pop-up's page scripts are still held")
    }

    /// A pop-up window's page goes as a closed tab's does, shown or only asked about, after its opener or with none:
    /// closed first, then let go, its scripts with it.
    @Test(arguments: ["shown", "asked about", "an extension's"]) func aClosedPopUpWindowLetsGoOfItsPageAndScripts(_ kind: String) async throws {
        let opener = Tab(url: nil, title: "Opener", spaceID: Library.shared.spaces[0].id)
        weak var page: WKWebView?
        weak var scripts: WKUserContentController?
        try autoreleasepool {
            let configuration = opener.ensureWebView().configuration, features = WKWindowFeatures()
            var popup: PopupWindowController?
            switch kind {
            case "shown":
                let shown = PopupWindowController.open(configuration: configuration, features: features, parent: nil, opener: opener)
                popup = PopupWindowController.showing(shown)
            case "asked about":
                popup = PopupWindowController.asking(configuration: configuration, features: features, parent: nil, opener: opener)
            default:
                popup = PopupWindowController.openForExtension(url: URL(string: "about:blank")!, configuration: nil, profile: Profiles.shared.default,
                                                               frame: CGRect(x: 0, y: 0, width: 300, height: 300), parent: nil)
            }
            let window = try #require(popup)
            page = window.webView
            scripts = window.webView.configuration.userContentController
            #expect((scripts === configuration.userContentController) == (kind != "an extension's"))
            opener.close()
            if kind == "asked about" { window.discardHeldPage() } else { window.close() }
            // Never freed in the call that closes it, which may be WebKit's own.
            #expect(page != nil && window.webView.navigationDelegate == nil)
        }
        #expect(await until { page == nil }, "the pop-up's page is still held")
        // WebKit keeps the last page closed a while, its scripts with it, until another page comes.
        let (folder, first, _) = try pages()
        defer { try? FileManager.default.removeItem(at: folder) }
        let next = Tab(url: first, spaceID: Library.shared.spaces[0].id)
        next.ensureWebView()
        #expect(await until { next.webView?.isLoading == false && next.webView?.url != nil })
        next.close()
        #expect(await until { scripts == nil }, "the pop-up's scripts are still held")
    }
}
