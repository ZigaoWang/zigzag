import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// A page with changes it may lose (a beforeunload handler, after you've used it) asks "Leave this page?" before a
/// link, ⌘W or its window takes it away, as Safari and Chrome do. Pages without one, and sleeping tabs, never ask.
@MainActor @Suite(.serialized) struct LeavePageTests {
    private var space: UUID { Library.shared.spaces[0].id }

    nonisolated private static func page(asks: Bool) -> String {
        """
        <!doctype html><title>draft</title><style>body { margin: 0 } a, div { display: block; height: 100px }</style>
        <a id="next" href="/next">next</a><div id="blank">blank</div>
        <script>\(asks ? "addEventListener('beforeunload', e => { e.preventDefault(); e.returnValue = ''; });" : "")</script>
        """
    }

    nonisolated private static func respond(method: String, path: String) -> LocalPageServer.Reply? {
        switch path {
        case "/next": return LocalPageServer.Reply.html("<!doctype html><title>next</title>next")
        case "/plain": return LocalPageServer.Reply.html(page(asks: false))
        default: return LocalPageServer.Reply.html(page(asks: true))
        }
    }

    /// A window on the test server's `paths`, the first in front, each loaded.
    private func inWindow(_ paths: [String], _ body: (BrowserWindowController, [Tab]) async throws -> Void) async throws {
        let server = try LocalPageServer(Self.respond)
        let site = try await server.start()
        defer { server.stop() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = paths.map { Tab(url: nil, title: $0, spaceID: space) }
        manager.adopt(tabs, in: space)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        defer {
            PageDialogSheet.debugConfirm()
            controller.window?.close()
        }
        for (tab, path) in zip(tabs, paths).reversed() {
            manager.select(tab)
            _ = tab.load(try #require(URL(string: site.absoluteString + path)))
            _ = tab.ensureWebView()
            #expect(await until { tab.webView?.isLoading == false && tab.webView?.title == "draft" }, "\(path)")
        }
        try await body(controller, tabs)
    }

    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// A real click `y` points from the page's top: WebKit asks only for a page that's been used.
    private func click(_ tab: Tab, y: Double) throws {
        try click(try #require(tab.webView), y: y)
    }

    private func click(_ webView: WKWebView, y: Double) throws {
        let window = try #require(webView.window)
        window.makeFirstResponder(webView)
        let point = webView.convert(NSPoint(x: 50, y: webView.isFlipped ? y : webView.bounds.height - y), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            if type == .leftMouseDown { webView.mouseDown(with: event) } else { webView.mouseUp(with: event) }
        }
    }

    private func asking(_ controller: BrowserWindowController) -> Bool {
        PageDialogSheet.isShowing(in: controller.window)
    }

    @Test func aLinkAsksAndStayKeepsThePageLeaveFollowsIt() async throws {
        try await inWindow(["/draft"]) { controller, tabs in
            let tab = tabs[0]
            try click(tab, y: 150)
            try await Task.sleep(for: .milliseconds(300))
            try click(tab, y: 50)
            #expect(await until { asking(controller) })
            #expect(PageDialogSheet.debugState().first?["title"] as? String == "Leave this page?")
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(500))
            #expect(tab.webView?.url?.path == "/draft")
            #expect(tab.webView?.title == "draft")

            try click(tab, y: 50)
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { tab.webView?.title == "next" })
            #expect(tab.webView?.url?.path == "/next")
        }
    }

    @Test func commandWAsksAndStayKeepsTheTab() async throws {
        try await inWindow(["/draft"]) { controller, tabs in
            let tab = tabs[0]
            try click(tab, y: 150)
            try await Task.sleep(for: .milliseconds(300))
            controller.closeTab(nil)
            #expect(await until { asking(controller) })
            #expect(!tab.isClosed)
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(500))
            #expect(!tab.isClosed)
            #expect(controller.tabManager.selectedTab === tab)
            #expect(tab.webView?.title == "draft")

            controller.closeTab(nil)
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { tab.isClosed })
        }
    }

    @Test func closingTheWindowAsksAndStayKeepsItOpen() async throws {
        try await inWindow(["/draft"]) { controller, tabs in
            let window = try #require(controller.window)
            try click(tabs[0], y: 150)
            try await Task.sleep(for: .milliseconds(300))
            #expect(!controller.windowShouldClose(window))
            #expect(await until { asking(controller) })
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(500))
            #expect(!controller.windowClosed)
            #expect(!tabs[0].isClosed)

            #expect(!controller.windowShouldClose(window))
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { controller.windowClosed })
        }
    }

    /// The overview covers the page, so it goes for one that asks.
    @Test func aPageThatAsksUnderTheOverviewShows() async throws {
        try await inWindow(["/draft", "/plain"]) { controller, tabs in
            let window = try #require(controller.window)
            try click(tabs[0], y: 150)
            try await Task.sleep(for: .milliseconds(300))
            controller.tabManager.select(tabs[1])
            controller.desk.show()
            #expect(controller.desk.isVisible)
            #expect(!controller.windowShouldClose(window))
            #expect(await until { asking(controller) })
            #expect(!controller.desk.isVisible)
            #expect(controller.tabManager.selectedTab === tabs[0])
            PageDialogSheet.debugCancel()
            #expect(await until { !asking(controller) })
            #expect(!tabs[0].isClosed)
        }
    }

    @Test func aPageThatNeverAsksClosesAtOnce() async throws {
        try await inWindow(["/plain"]) { controller, tabs in
            let tab = tabs[0]
            try click(tab, y: 150)
            try await Task.sleep(for: .milliseconds(300))
            controller.closeTab(nil)
            #expect(tab.isClosed)
            #expect(!asking(controller))
        }
    }

    @Test func aPageNotUsedYetClosesWithoutAsking() async throws {
        try await inWindow(["/draft"]) { controller, tabs in
            let tab = tabs[0]
            controller.closeTab(nil)
            #expect(await until { tab.isClosed })
            #expect(!asking(controller))
        }
    }

    @Test func aSleepingTabNeverAsks() async throws {
        try await inWindow(["/draft", "/plain"]) { controller, tabs in
            let draft = tabs[0]
            try click(draft, y: 150)
            try await Task.sleep(for: .milliseconds(300))
            controller.tabManager.select(tabs[1])
            draft.suspend(because: "test", chosen: true)
            #expect(await until { draft.isAsleep && !draft.isLoaded })
            #expect(!asking(controller))
            controller.closeWithUndo(draft)
            #expect(draft.isClosed)
            #expect(!asking(controller))
        }
    }

    // MARK: Quitting (#1057)

    /// A page that goes without asking hasn't answered for you: the Quit key still asks.
    @Test func quittingPastAPageThatDoesntAskLeavesTheQuitKeyToAsk() async throws {
        try await inWindow(["/draft"]) { controller, tabs in
            var keyAsks: Bool?
            let leftAtOnce = AppDelegate.pagesLeave(tabs, fromKey: true) { keyAsks = $0 }
            #expect(!leftAtOnce)
            #expect(await until { keyAsks != nil })
            #expect(keyAsks == true)
            #expect(!asking(controller))
            #expect(!tabs[0].isClosed)
        }
    }

    /// Stay calls the quit off; Leave is the answer to quitting, so the Quit key doesn't ask too.
    @Test func leavingAPageToQuitIsTheAnswerToQuitting() async throws {
        try await inWindow(["/draft"]) { controller, tabs in
            try click(tabs[0], y: 150)
            try await Task.sleep(for: .milliseconds(300))
            var keyAsks: Bool?
            _ = AppDelegate.pagesLeave(tabs, fromKey: true) { keyAsks = $0 }
            #expect(await until { asking(controller) })
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(500))
            #expect(keyAsks == nil)

            _ = AppDelegate.pagesLeave(tabs, fromKey: true) { keyAsks = $0 }
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { keyAsks != nil })
            #expect(keyAsks == false)
        }
    }

    // MARK: Windows of one page (#871)

    /// The test server's draft page, used, in a window `open` makes; `closing` asks that window to close.
    private func expectClosingAsks(open: (URL) -> (window: NSWindow?, webView: () -> WKWebView?), closing: (NSWindow) -> Bool,
                                   isGone: @escaping () -> Bool) async throws {
        let server = try LocalPageServer(Self.respond)
        let site = try await server.start()
        defer { server.stop() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let made = open(try #require(URL(string: site.absoluteString + "/draft")))
        let window = try #require(made.window)
        defer {
            PageDialogSheet.debugConfirm()
            if !isGone() { window.close() }
        }
        #expect(await until { made.webView()?.isLoading == false && made.webView()?.title == "draft" })
        try click(try #require(made.webView()), y: 150)
        try await Task.sleep(for: .milliseconds(300))
        #expect(!closing(window))
        #expect(await until { PageDialogSheet.isShowing(in: window) })
        #expect(PageDialogSheet.debugState().first?["title"] as? String == "Leave this page?")
        PageDialogSheet.debugCancel()
        try await Task.sleep(for: .milliseconds(500))
        #expect(!isGone())
        #expect(made.webView()?.title == "draft")

        #expect(!closing(window))
        #expect(await until { PageDialogSheet.isShowing(in: window) })
        PageDialogSheet.debugConfirm()
        #expect(await until { isGone() })
    }

    @Test func closingAPopUpAsksAndStayKeepsItOpen() async throws {
        var popup: PopupWindowController?
        try await expectClosingAsks(open: { url in
            let webView = PopupWindowController.open(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: nil, opener: nil)
            webView.load(URLRequest(url: url))
            popup = PopupWindowController.all.first { $0.webView === webView }
            return (popup?.window, { popup?.webView })
        }, closing: { popup?.windowShouldClose($0) ?? true }, isGone: { popup?.isClosed ?? true })
    }

    @Test func closingZigzagMiniAsksAndStayKeepsItOpen() async throws {
        var mini: MiniWindowController?
        try await expectClosingAsks(open: { url in
            mini = MiniWindowController.open(url: url)
            return (mini?.window, { mini?.tab.webView })
        }, closing: { mini?.windowShouldClose($0) ?? true }, isGone: { !MiniWindowController.all.contains { $0 === mini } })
    }

    @Test func closingAnInstalledAppAsksAndStayKeepsItOpen() async throws {
        let space = self.space
        let app = WebApp(id: "0000leavepage871", name: "Draft", url: URL(string: "about:blank")!,
                         profileID: Library.shared.profileID(ofSpace: space), spaceID: space, bundlePath: "/nonexistent/Draft.app", created: Date())
        var controller: WebAppWindowController?
        try await expectClosingAsks(open: { url in
            var draft = app
            draft.url = url
            WebAppWindowController.show(draft)
            controller = WebAppWindowController.controller(for: draft.id)
            return (controller?.window, { controller?.tab.webView })
        }, closing: { controller?.windowShouldClose($0) ?? true }, isGone: { WebAppWindowController.controller(for: app.id) == nil })
    }
}
