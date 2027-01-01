import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// A page with changes it may lose (a beforeunload handler, after you've used it) asks "Leave this page?" before a
/// link, ⌘W or its window takes it away, as Safari and Chrome do. Pages without one, and sleeping tabs, never ask.
/// A page a form led to asks "Send the form again?" before it's loaded again.
@MainActor @Suite(.serialized) struct LeavePageTests {
    private var space: UUID { Library.shared.spaces[0].id }

    /// `busy`: milliseconds the page takes over its answer.
    nonisolated private static func page(asks: Bool, busy: Int = 0) -> String {
        """
        <!doctype html><title>draft</title><style>body { margin: 0 } a, div { display: block; height: 100px }</style>
        <a id="next" href="/next">next</a><div id="blank">blank</div>
        <script>\(busy > 0 ? "addEventListener('beforeunload', () => { const from = performance.now(); while (performance.now() - from < \(busy)); });" : "")
        \(asks ? "addEventListener('beforeunload', e => { e.preventDefault(); e.returnValue = ''; });" : "")</script>
        """
    }

    nonisolated private static func respond(method: String, path: String) -> LocalPageServer.Reply? {
        if let reply = TestLists.sendingOn(path) { return reply }
        switch path {
        case "/next": return LocalPageServer.Reply.html("<!doctype html><title>next</title>next")
        case "/plain": return LocalPageServer.Reply.html(page(asks: false))
        case "/notes.md": return LocalPageServer.Reply(headers: ["Content-Type": "text/markdown"], body: Data("# Notes".utf8))
        case "/slow": return LocalPageServer.Reply.html(page(asks: true, busy: 400))
        case "/slowplain": return LocalPageServer.Reply.html(page(asks: false, busy: 400))
        case "/form": return LocalPageServer.Reply.html("""
            <!doctype html><title>draft</title><form method="post" action="/sent"><input name="word" value="hello"></form>
            """)
        case "/form-draft": return LocalPageServer.Reply.html("""
            <!doctype html><title>draft</title><form method="post" action="/sent"><input id="word" name="word" value=""></form>
            <script>
              const field = document.getElementById('word');
              let dirty = false;
              field.addEventListener('input', () => { dirty = true; });
              addEventListener('beforeunload', event => {
                if (!dirty) return;
                event.preventDefault();
                event.returnValue = '';
              });
            </script>
            """)
        default: return LocalPageServer.Reply.html(page(asks: true))
        }
    }

    /// The test server, counting the forms it's sent.
    private static func server(counting forms: ProfileProxyTests.Counter) throws -> LocalPageServer {
        let pdf = SafePDFTests.pdf(pages: 1)
        return try LocalPageServer { method, path in
            if path == "/versioned-draft" {
                forms.add()
                var reply = LocalPageServer.Reply.html(page(asks: true))
                reply.headers["Cache-Control"] = "max-age=0"
                return reply
            }
            if path == "/paper.pdf" { return LocalPageServer.Reply(headers: ["Content-Type": "application/pdf"], body: pdf) }
            guard method == "POST" else { return Self.respond(method: method, path: path) }
            forms.add()
            return LocalPageServer.Reply.html("<!doctype html><title>sent</title>sent")
        }
    }

    /// A window on the test server's `paths`, the first in front, each loaded.
    private func inWindow(_ paths: [String], counting forms: ProfileProxyTests.Counter = ProfileProxyTests.Counter(),
                          _ body: (BrowserWindowController, [Tab]) async throws -> Void) async throws {
        let server = try Self.server(counting: forms)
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
        // As the app notes each press on its way in.
        PageInput.notePress(in: webView)
    }

    /// Clicks in each page, so WebKit lets it ask, then goes back to the tab in front.
    private func use(_ tabs: [Tab], in manager: TabManager) async throws {
        let front = try #require(manager.selectedTab)
        for tab in tabs {
            manager.select(tab)
            #expect(await until { tab.webView?.window != nil })
            try click(tab, y: 150)
            try await Task.sleep(for: .milliseconds(300))
        }
        manager.select(front)
    }

    private func asking(_ controller: BrowserWindowController) -> Bool {
        PageDialogSheet.isShowing(in: controller.window)
    }

    /// Fills the form field on `/form-draft`, so the page has an unsaved change and its leave handler asks.
    private func fillForm(_ tab: Tab, text: String) async throws {
        let webView = try #require(tab.webView)
        _ = try await webView.callAsyncJavaScript("""
            const field = document.getElementById('word');
            field.focus();
            field.value = text;
            field.dispatchEvent(new Event('input', { bubbles: true }));
            """, arguments: ["text": text], contentWorld: .page)
    }

    /// A page that says nothing closes after `seconds` in `body`, not after two.
    private func withPatience(_ seconds: TimeInterval, _ body: () async throws -> Void) async throws {
        let before = LeaveAsk.patience
        LeaveAsk.patience = seconds
        defer { LeaveAsk.patience = before }
        try await body()
    }

    /// A pop-up on the test server's `path`, used.
    private func inPopUp(_ path: String, _ body: (PopupWindowController, NSWindow) async throws -> Void) async throws {
        let server = try LocalPageServer(Self.respond)
        let site = try await server.start()
        defer { server.stop() }
        let page = PopupWindowController.open(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: nil, opener: nil)
        let popup = try #require(PopupWindowController.all.first { $0.webView === page })
        let window = try #require(popup.window)
        defer {
            PageDialogSheet.debugConfirm()
            if !popup.isClosed { window.close() }
        }
        page.load(URLRequest(url: try #require(URL(string: site.absoluteString + path))))
        #expect(await until { !page.isLoading && page.title == "draft" })
        try click(page, y: 150)
        try await Task.sleep(for: .milliseconds(300))
        try await body(popup, window)
    }

    /// A tab manager's Close, or a script's: the page comes forward and asks, and whoever asked hears once it's decided.
    @Test func anExtensionOrScriptClosingAPageAsksFirst() async throws {
        try await inWindow(["/plain", "/draft"]) { controller, tabs in
            let manager = controller.tabManager
            try await use([tabs[1]], in: manager)
            var told = 0
            tabs[1].closeUnlessItStays { told += 1 }
            #expect(await until { asking(controller) })
            #expect(manager.selectedTab === tabs[1] && told == 0)
            PageDialogSheet.debugCancel()
            #expect(await until { told == 1 })
            #expect(!tabs[1].isClosed)
            // Nothing to lose: gone before the script's next line.
            ScriptTab(tabs[0], in: controller).closeTab()
            #expect(tabs[0].isClosed)
        }
    }

    /// Closed from the sidebar at the screen's edge, where a page asking to be shown on its own account waits: this
    /// question doesn't.
    @Test func aPageClosedFromTheEdgeSidebarAsksInSight() async throws {
        try await inWindow(["/plain", "/draft"]) { controller, tabs in
            let manager = controller.tabManager
            try await use([tabs[1]], in: manager)
            manager.select(tabs[0])
            let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
            EdgeSidebar.debugHoldsOpen = true
            EdgeSidebar.debugPointer = NSPoint(x: -100_000, y: -100_000)
            defer {
                EdgeSidebar.debugHoldsOpen = false
                EdgeSidebar.debugPointer = nil
                EdgeSidebar.shared.hide(animated: false)
            }
            EdgeSidebar.shared.show(on: .init(frame: screen, visibleFrame: screen), for: controller)
            controller.tabWantsToBeShown(tabs[1])
            #expect(manager.selectedTab === tabs[0], "a page comes forward on its own account")
            tabs[1].closeUnlessItStays {}
            #expect(await until { asking(controller) })
            #expect(manager.selectedTab === tabs[1], "it asks out of sight")
            PageDialogSheet.debugCancel()
        }
    }

    /// WebKit gives a page 50 ms and then closes it: one that takes longer over its answer still asks, and Leave still
    /// closes it.
    @Test func aPageThatTakesLongerStillAsks() async throws {
        try await inWindow(["/slow"]) { controller, tabs in
            let tab = tabs[0]
            try click(tab, y: 150)
            try await Task.sleep(for: .milliseconds(300))
            controller.closeTab(nil)
            #expect(await until { asking(controller) || tab.isClosed })
            #expect(!tab.isClosed, "closed unasked")
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(700))
            #expect(!tab.isClosed && !asking(controller), "Stay keeps it")
            controller.closeTab(nil)
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { tab.isClosed })
        }
    }

    /// One that takes longer and has nothing to ask closes by itself.
    @Test func aSlowPageWithNothingToLoseCloses() async throws {
        try await inWindow(["/slowplain"]) { controller, tabs in
            try click(tabs[0], y: 150)
            try await Task.sleep(for: .milliseconds(300))
            controller.closeTab(nil)
            #expect(await until { tabs[0].isClosed })
            #expect(!asking(controller))
        }
    }

    /// WebKit's wait counts from before it asks the page: a close as that runs out is WebKit's, not the page's yes.
    @Test func aCloseAsWebKitsWaitRunsOutIsntTheAnswer() async {
        final class Page: WKWebView {
            var asks: () -> Void = {}
            @objc(_tryClose) func startsWaiting() -> Bool {
                asks()
                return false
            }
        }
        var time: TimeInterval = 100, said: [Bool] = []
        let leaving = LeaveAsk { time }, page = Page()
        page.asks = { time += 0.03 }
        leaving.ask(page, show: {}) { said.append($0) }
        time = 100.05
        #expect(leaving.pageCloses(page))
        #expect(said.isEmpty, "it may still ask")
        #expect(await until { said == [true] }, "nothing to ask")

        // Its own yes, sooner than WebKit gives up, is the answer at once.
        page.asks = {}
        leaving.ask(page, show: {}) { said.append($0) }
        time += 0.01
        #expect(leaving.pageCloses(page))
        #expect(said == [true, true])
    }

    /// WebKit can give up on the close while the question is still being presented.
    @Test(arguments: [false, true])
    func aCloseWhileAskingWaitsForTheAnswer(leave: Bool) {
        let page = WKWebView()
        var time: TimeInterval = 100
        let leaving = LeaveAsk { time }
        var said: [Bool] = []
        leaving.ask { said.append($0) }
        leaving.pageAsks()
        time += 0.1
        #expect(leaving.pageCloses(page))
        #expect(said.isEmpty && leaving.isAsking && leaving.questionShows)
        leaving.answered(leave)
        #expect(said == [leave] && !leaving.isAsking)
    }

    /// After Stay, WebKit closes a page that's slow to hear it: that close isn't the page's own.
    @Test func aCloseRightAfterStayIsWebKitsOwn() {
        let page = WKWebView()
        var said: [Bool] = []
        let leaving = LeaveAsk()
        #expect(!leaving.pageCloses(page), "asked by no one, the page closes itself")
        leaving.ask { said.append($0) }
        leaving.pageAsks()
        leaving.answered(false)
        #expect(said == [false] && !leaving.isAsking)
        #expect(leaving.pageCloses(page), "taken for WebKit's own")
        #expect(said == [false])
        // Asked again, Leave closes it as WebKit says so, once.
        leaving.ask { said.append($0) }
        leaving.pageAsks()
        leaving.answered(true)
        #expect(said == [false])
        #expect(leaving.pageCloses(page))
        #expect(said == [false, true])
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

    /// The test server's `path` under its other name, another site to WebKit and Zigzag.
    private func elsewhere(_ path: String, from page: WKWebView) throws -> URL {
        let port = try #require(page.url?.port)
        return try #require(URL(string: "http://localhost:\(port)\(path)"))
    }

    private func goByScript(_ page: WKWebView, to url: URL) async throws {
        _ = try await page.callAsyncJavaScript("location.href = address", arguments: ["address": url.absoluteString], contentWorld: .page)
    }

    /// An extension's page needs a web view of its own, so WebKit hears of no load: Zigzag asks.
    @Test func goingToAnExtensionsPageAsksAndStayKeepsThePage() async throws {
        try await inWindow(["/draft", "/plain"]) { controller, tabs in
            let tab = tabs[0], page = try #require(tab.webView), draft = try #require(page.url)
            let next = try #require(URL(string: "chrome-extension://\(String(repeating: "a", count: 32))/page.html"))
            try await use([tab], in: controller.tabManager)
            tab.load(next, by: .you)
            #expect(await until { asking(controller) })
            PageDialogSheet.debugCancel()
            #expect(await until { !asking(controller) })
            #expect(tab.webView === page && tab.url == draft && page.title == "draft")
            try await Task.sleep(for: .seconds(1.2))
            tab.load(next, by: .you)
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { tab.webView !== page })
            // The page saying that extension isn't here has no address.
            #expect(tab.url != draft && !asking(controller))
            // One with nothing to lose goes at once.
            let plain = tabs[1], was = plain.webView
            controller.tabManager.select(plain)
            plain.load(next, by: .you)
            #expect(plain.webView !== was && !asking(controller))
        }
    }

    /// WebKit doesn't ask for a load that goes to another site, so Zigzag does: for a link, an address you type and Back.
    @Test(arguments: ["link", "address", "back"]) func goingToAnotherSiteAsksAndStayKeepsThePage(by way: String) async throws {
        try await inWindow(["/draft"]) { controller, tabs in
            let tab = tabs[0], page = try #require(tab.webView), draft = try #require(page.url)
            let next = try elsewhere("/next", from: page)
            if way == "back" {
                tab.load(next, by: .you)
                #expect(await until { page.title == "next" && !page.isLoading })
                tab.load(draft, by: .you)
                #expect(await until { page.title == "draft" && !page.isLoading && page.backForwardList.backItem?.url == next })
            }
            try click(tab, y: 150)
            try await Task.sleep(for: .milliseconds(300))
            @MainActor func go() async throws {
                switch way {
                case "link": try await goByScript(page, to: next)
                case "address": tab.load(next, by: .you)
                default: tab.goBack()
                }
            }
            let asked = PageDialogs.leaveQuestions
            try await go()
            #expect(await until { asking(controller) })
            #expect(PageDialogSheet.debugState().first?["title"] as? String == "Leave this page?")
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(500))
            #expect(!asking(controller) && page.title == "draft" && !page.isLoading)
            #expect(page.backForwardList.currentItem?.url == draft && page.url == draft)
            #expect(tab.url == draft && tab.title == "draft")

            try await go()
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { page.title == "next" && page.url == next })
            #expect(PageDialogs.leaveQuestions == asked + 2)
        }
    }

    /// The document's viewer is a load of Zigzag's in the link's place: the page has agreed to go already.
    @Test func aDocumentOnAnotherSiteAsksOnce() async throws {
        try await inWindow(["/draft"]) { controller, tabs in
            let tab = tabs[0], page = try #require(tab.webView)
            try click(tab, y: 150)
            try await Task.sleep(for: .milliseconds(300))
            let asked = PageDialogs.leaveQuestions, notes = try elsewhere("/notes.md", from: page)
            try await goByScript(page, to: notes)
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { tab.shownURL == notes && !page.isLoading && !asking(controller) })
            try await Task.sleep(for: .milliseconds(500))
            #expect(!asking(controller) && PageDialogs.leaveQuestions == asked + 1)
        }
    }

    /// Never clicked or typed in, or with nothing to lose, it goes at once.
    @Test func goingToAnotherSiteAsksOnlyForAUsedPageWithChanges() async throws {
        try await inWindow(["/draft", "/plain"]) { controller, tabs in
            let asked = PageDialogs.leaveQuestions
            let draft = try #require(tabs[0].webView), plain = try #require(tabs[1].webView)
            tabs[0].load(try elsewhere("/next", from: draft), by: .you)
            #expect(await until { draft.title == "next" })
            controller.tabManager.select(tabs[1])
            #expect(await until { plain.window != nil })
            try click(tabs[1], y: 150)
            try await Task.sleep(for: .milliseconds(300))
            try await goByScript(plain, to: try elsewhere("/next", from: plain))
            #expect(await until { plain.title == "next" })
            #expect(PageDialogs.leaveQuestions == asked)
        }
    }

    /// One answer settles every load that waits on it; a close asked for meanwhile only brings the question forward.
    @Test func loadsWaitForTheQuestionAlreadyUp() {
        let page = WKWebView(), leaving = LeaveAsk()
        var said: [Bool] = [], shown = 0
        // A link in the page's own site: WebKit asks.
        leaving.pageAsks()
        leaving.ask(page, forLoad: true, show: { shown += 1 }) { said.append($0) }
        leaving.ask(page, forLoad: true, show: { shown += 1 }) { said.append($0) }
        #expect(said.isEmpty && shown == 0 && leaving.isAsking && !leaving.isClosing)
        leaving.answered(true)
        #expect(said == [true, true] && !leaving.isAsking && leaving.hasAgreed(page))
        // Used since, it would be asked again.
        PageInput.notePress(in: page)
        #expect(!leaving.hasAgreed(page))
    }

    /// A link that a site without ad blocking sends on to a blocked one is loaded again there, and asks once all the same.
    @Test(arguments: [false, true]) func aLinkSentOnAsksOnce(byItsOwnSite: Bool) async throws {
        try await TestLists.using(allowed: [byItsOwnSite ? "127.0.0.1" : "localhost"]) {
            try await inWindow(["/draft"]) { controller, tabs in
                let tab = tabs[0], page = try #require(tab.webView)
                try click(tab, y: 150)
                try await Task.sleep(for: .milliseconds(300))
                var next = try #require(page.url).deletingLastPathComponent().appending(path: "next")
                if byItsOwnSite { next = try #require(URL(string: next.absoluteString.replacing("127.0.0.1", with: "localhost"))) }
                let asked = PageDialogs.leaveQuestions
                _ = try await page.callAsyncJavaScript("location.href = address", arguments: ["address": TestLists.sending(to: next).absoluteString],
                                                       contentWorld: .page)
                #expect(await until { asking(controller) })
                PageDialogSheet.debugConfirm()
                #expect(await until { page.title == "next" })
                #expect(PageDialogs.leaveQuestions == asked + 1)
            }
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

    /// Back in a tab a link opened closes it. Stay leaves its split as it was, too; the opener takes its pane only once
    /// the page has gone.
    @Test func backToTheOpenerAsksAndStayKeepsTheTab() async throws {
        try await inWindow(["/draft", "/plain", "/plain"]) { controller, tabs in
            let manager = controller.tabManager
            let tab = tabs[0], opener = tabs[1], beside = tabs[2]
            tab.opener = opener
            manager.makeSplit(tab, with: beside)
            manager.select(tab)
            try #require(tab.returnsToOpener)
            try click(tab, y: 150)
            try await Task.sleep(for: .milliseconds(300))
            tab.goBack()
            #expect(await until { asking(controller) })
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(500))
            #expect(!tab.isClosed && manager.selectedTab === tab)
            #expect(manager.partners(of: tab).contains { $0 === beside })
            #expect(manager.partners(of: opener).isEmpty)

            tab.goBack()
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { tab.isClosed })
            #expect(manager.selectedTab === opener)
            #expect(manager.partners(of: opener).contains { $0 === beside })
        }
    }

    @Test func backToTheOpenerFromAPageThatNeverAsksClosesAtOnce() async throws {
        try await inWindow(["/plain", "/plain"]) { controller, tabs in
            tabs[0].opener = tabs[1]
            try click(tabs[0], y: 150)
            try await Task.sleep(for: .milliseconds(300))
            tabs[0].goBack()
            #expect(tabs[0].isClosed)
            #expect(controller.tabManager.selectedTab === tabs[1])
            #expect(!asking(controller))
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
            #expect(await until { asking(controller) && controller.tabManager.selectedTab === tabs[0] })
            #expect(!controller.desk.isVisible)
            PageDialogSheet.debugCancel()
            #expect(await until { !asking(controller) })
            #expect(!tabs[0].isClosed)
        }
    }

    /// ⌫ again on a card before its page has asked is for the same card, not the next one.
    @Test func closingACardAgainBeforeItsPageAsksClosesNothingElse() async throws {
        try await inWindow(["/plain", "/draft", "/plain"]) { controller, tabs in
            let manager = controller.tabManager
            try await use([tabs[1]], in: manager)
            controller.desk.show()
            controller.desk.debugKey("right")
            for _ in 0..<2 { controller.desk.debugKey("delete") }
            #expect(tabs.allSatisfy { !$0.isClosed })
            #expect(await until { asking(controller) && manager.selectedTab === tabs[1] })
            PageDialogSheet.debugCancel()
            #expect(await until { !asking(controller) })
            #expect(tabs.allSatisfy { !$0.isClosed })
        }
    }

    /// Every way to close several tabs asks the page among them that may lose changes; Stay keeps them all.
    @Test func everyWayToCloseSeveralAsksAndStayKeepsThemAll() async throws {
        try await inWindow(["/plain", "/draft", "/plain"]) { controller, tabs in
            let manager = controller.tabManager
            let front = tabs[0], draft = tabs[1], other = tabs[2]
            try await use([draft], in: manager)
            @MainActor func expectAsks(_ way: String, _ close: () throws -> Void) async throws {
                manager.select(front)
                try close()
                #expect(await until { asking(controller) && manager.selectedTab === draft }, "\(way) asks, its page in front")
                PageDialogSheet.debugCancel()
                try await Task.sleep(for: .milliseconds(300))
                #expect(!asking(controller), "\(way): asked once")
                #expect(tabs.allSatisfy { !$0.isClosed }, "\(way): Stay keeps them all")
            }
            let picked: [SidebarItem] = [.tab(draft.id), .tab(other.id)]
            try await expectAsks("⌘W on picked rows") { controller.closeMarked(picked) }
            try await expectAsks("⌘⌫ on picked rows") { controller.listDelete(picked) }
            try await expectAsks("Clear") { controller.listClearTabs() }
            try await expectAsks("Close Other Tabs") { controller.closeOtherTabs(nil) }
            try await expectAsks("Close Tabs Below") { controller.closeTabsBelow(nil) }

            let pickAll = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                                                        characters: "a", charactersIgnoringModifiers: "a", isARepeat: false, keyCode: 0))
            try await expectAsks("Cards in the overview") {
                controller.desk.show()
                #expect(controller.desk.keyDown(pickAll))
                controller.desk.closeFocused()
            }
            #expect(!controller.desk.isVisible, "the overview made way for the page")

            let group = try #require(manager.makeGroup(with: [draft, other], name: "Group"))
            let members = manager.tabs(inGroup: group).map(\.id)
            try await expectAsks("Pin and Close Group") { controller.pinAndCloseGroup(group) }
            #expect(manager.tabs(inGroup: group).map(\.id) == members)
            #expect(draft.bookmarkID == nil && other.bookmarkID == nil)
            #expect(!Library.shared.folders(in: draft.spaceID).contains { $0.groupID == group })
            try await expectAsks("Close Group") { controller.closeGroupWithUndo(group) }
            manager.ungroup(group)

            manager.makeSplit(draft, with: other)
            try await expectAsks("Close Split View") {
                let menu = SidebarMenus.itemMenu(for: .tab(draft.id), controller: controller)
                let item = try #require(menu.items.first { $0.title == "Close Split View" })
                NSApp.sendAction(try #require(item.action), to: item.target, from: item)
            }
            manager.unsplit(draft)

            manager.move(draft, to: 1, nesting: .under(front.id))
            manager.setNestedTabsCollapsed(front, true)
            try await expectAsks("⌘W on a tab with tabs folded under it") { controller.closeTab(nil) }
        }
    }

    @Test func undoingUnpinGroupAsksBeforeClosingAPageItOpened() async throws {
        try await inWindow(["/plain", "/draft", "/plain"]) { controller, tabs in
            let manager = controller.tabManager, undo = controller.sidebarUndo
            let group = try #require(manager.makeGroup(with: Array(tabs.dropFirst()), name: "Writing"))
            let folder = try #require(manager.pinGroup(group))
            manager.close(Array(tabs.dropFirst()))
            undo.removeAllActions()
            controller.unpinGroup(folder.id)
            let pages = manager.tabs(inGroup: group)
            let draft = try #require(pages.first)
            try #require(await until { draft.webView?.isLoading == false && draft.webView?.title == "draft" })
            try await use([draft], in: manager)
            manager.select(tabs[0])
            let turn = undo.turn(redo: false)
            undo.undo()
            try #require(await until { asking(controller) || draft.isClosed })
            try #require(asking(controller))
            PageDialogSheet.debugCancel()
            try #require(await until { !asking(controller) })
            try await use([draft], in: manager)
            manager.select(tabs[0])
            #expect(undo.turn(redo: false) == turn)
            #expect(Library.shared.folder(folder.id) == nil)
            #expect(manager.tabs(inGroup: group).map(\.id) == pages.map(\.id))
            #expect(pages.allSatisfy { !$0.isClosed })

            undo.undo()
            try #require(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            try #require(await until { pages.allSatisfy { $0.isClosed } })
            #expect(Library.shared.folder(folder.id)?.bookmarkIDs == folder.bookmarkIDs)
            #expect(undo.redoActionName == BrowserWindowController.unpinGroupTitle)
            undo.redo()
            #expect(manager.tabs(inGroup: group).count == pages.count)
        }
    }

    @Test func redoingPinAndCloseGroupKeepsRedoWhenAPageStays() async throws {
        try await inWindow(["/plain", "/plain", "/plain"]) { controller, tabs in
            let manager = controller.tabManager, undo = controller.sidebarUndo
            let group = try #require(manager.makeGroup(with: Array(tabs.dropFirst()), name: "Writing"))
            let url = tabs[1].keptURL.deletingLastPathComponent().appendingPathComponent("draft")
            undo.removeAllActions()
            controller.pinAndCloseGroup(group)
            try #require(await until { tabs[1].isClosed })
            undo.undo()
            let pages = manager.tabs(inGroup: group)
            let draft = try #require(pages.first)
            manager.select(draft)
            try #require(await until { draft.webView?.isLoading == false && draft.webView?.title == "draft" })
            _ = draft.load(url)
            try #require(await until { draft.webView?.isLoading == false && draft.webView?.url == url })
            try await use([draft], in: manager)
            manager.select(tabs[0])

            let turn = undo.turn(redo: true)
            undo.redo()
            try #require(await until { asking(controller) })
            PageDialogSheet.debugCancel()
            try #require(await until { !asking(controller) })
            try await use([draft], in: manager)
            manager.select(tabs[0])
            #expect(undo.turn(redo: true) == turn)
            #expect(pages.allSatisfy { !$0.isClosed })
            undo.redo()
            try #require(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            try #require(await until { pages.allSatisfy { $0.isClosed } })
            #expect(undo.undoActionName == BrowserWindowController.pinAndCloseGroupTitle)
            undo.undo()
            #expect(manager.tabs(inGroup: group).count == pages.count)
        }
    }

    @Test func undoingPinAndCloseGroupAfterLeaveRestoresTheDraftPage() async throws {
        let requests = ProfileProxyTests.Counter()
        try await inWindow(["/plain", "/versioned-draft", "/plain"], counting: requests) { controller, tabs in
            let manager = controller.tabManager, undo = controller.sidebarUndo
            let group = try #require(manager.makeGroup(with: Array(tabs.dropFirst()), name: "Writing"))
            let original = tabs[1].keptURL
            try await use([tabs[1]], in: manager)
            undo.removeAllActions()
            controller.pinAndCloseGroup(group)
            try #require(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            try #require(await until { tabs[1].isClosed })
            let served = requests.count
            undo.undo()
            let draft = try #require(manager.tabs(inGroup: group).first)
            manager.select(draft)
            try #require(await until {
                asking(controller) || (requests.count > served && draft.webView?.isLoading == false && draft.webView?.title == "draft")
            })
            try #require(!asking(controller))
            #expect(draft.webView?.url == original)
            try await use([draft], in: manager)
            draft.reload()
            try #require(await until { asking(controller) })
            PageDialogSheet.debugCancel()
        }
    }

    /// Called off as its process ends, a question for a close still brings WebKit's close; one for a link brings none.
    @Test func aCloseAfterAQuestionIsCalledOffIsWebKitsOwn() {
        let page = WKWebView(), leaving = LeaveAsk()
        var said: [Bool] = []
        leaving.pageAsks()
        leaving.answered(false)
        #expect(!leaving.pageCloses(page), "a link's: the page closes itself")
        leaving.ask { said.append($0) }
        leaving.pageAsks()
        leaving.callOff()
        leaving.answered(false)
        #expect(said == [false])
        #expect(leaving.pageCloses(page), "taken for WebKit's own")
        #expect(said == [false])
    }

    private func stop(_ webView: WKWebView?) { webView?.perform(NSSelectorFromString("_killWebContentProcessAndResetState")) }

    @Test func aPageThatStopsWhileItAsksStaysOpen() async throws {
        try await inWindow(["/draft"]) { controller, tabs in
            let tab = tabs[0]
            try click(tab, y: 150)
            try await Task.sleep(for: .milliseconds(300))
            controller.closeTab(nil)
            #expect(await until { asking(controller) })
            stop(tab.webView)
            #expect(await until { !asking(controller) })
            try await Task.sleep(for: .milliseconds(500))
            #expect(!tab.isClosed)
            #expect(await until { tab.pageShows && !tab.isLoading && tab.webView?.title == "draft" }, "loaded again")
        }
        try await inPopUp("/draft") { popup, window in
            #expect(!popup.windowShouldClose(window))
            #expect(await until { PageDialogSheet.isUp(on: popup.webView) })
            stop(popup.webView)
            #expect(await until { !PageDialogSheet.isUp(on: popup.webView) })
            try await Task.sleep(for: .milliseconds(500))
            #expect(!popup.isClosed)
        }
    }

    /// Stopped while a Mini asks before it may: once the Mini goes, the page has nothing left to ask.
    @Test func aPageThatStopsWhileAMiniAsksFirstStaysOpen() async throws {
        try await inWindow(["/plain", "/draft"]) { controller, tabs in
            let draft = tabs[1]
            try await use([draft], in: controller.tabManager)
            let mini = try await openMini(from: tabs[0], in: controller)
            controller.closeWithUndo(draft)
            #expect(await until { asking(mini) })
            stop(draft.webView)
            try await Task.sleep(for: .milliseconds(300))
            PageDialogSheet.debugConfirm()
            #expect(await until { mini.tab.isClosed })
            try await Task.sleep(for: .milliseconds(500))
            #expect(!draft.isClosed && !asking(controller))
            #expect(controller.tabManager.selectedTab === tabs[0])
        }
    }

    /// Each page asks in turn; after the last Leave they close together, and one ⌘Z brings them all back.
    @Test func afterTheLastLeaveTheyCloseAsOneUndo() async throws {
        try await inWindow(["/plain", "/draft", "/draft", "/plain"]) { controller, tabs in
            let manager = controller.tabManager
            try await use([tabs[1], tabs[2]], in: manager)
            controller.closeOtherTabs(nil)
            for page in [tabs[1], tabs[2]] {
                #expect(await until { asking(controller) && manager.selectedTab === page })
                #expect(tabs.allSatisfy { !$0.isClosed })
                PageDialogSheet.debugConfirm()
            }
            #expect(await until { tabs.dropFirst().allSatisfy { $0.isClosed } })
            #expect(manager.selectedTab === tabs[0])
            controller.sidebarUndo.undo()
            #expect(manager.currentTabs.count == 4)
            #expect(manager.selectedTab === tabs[0], "back on the tab you were on, not one that asked")
        }
    }

    /// Closed again from another tab, a page still asking comes back with its question, and nothing closes unanswered.
    @Test func closingAgainShowsTheQuestionStillWaiting() async throws {
        try await inWindow(["/plain", "/draft", "/plain"]) { controller, tabs in
            let manager = controller.tabManager
            let window = try #require(controller.window)
            try await use([tabs[1]], in: manager)
            controller.closeOtherTabs(nil)
            #expect(await until { asking(controller) && manager.selectedTab === tabs[1] })
            let again: [(way: String, close: () -> Void)] = [("Close Other Tabs", { controller.closeOtherTabs(nil) }),
                                                             ("the window's close button", { _ = controller.windowShouldClose(window) })]
            for (way, close) in again {
                manager.select(tabs[0])
                #expect(manager.selectedTab === tabs[0])
                close()
                #expect(await until { asking(controller) && manager.selectedTab === tabs[1] }, "\(way)")
                #expect(tabs.allSatisfy { !$0.isClosed }, "\(way)")
            }
            PageDialogSheet.debugConfirm()
            #expect(await until { tabs[1].isClosed && tabs[2].isClosed })
            #expect(!controller.windowClosed)
            #expect(manager.selectedTab === tabs[0])
        }
    }

    /// ⌘W and then ⌘Q on a page slow to say whether it may go: one question, and both go by its answer.
    @Test func aSecondCloseWhileAPageDecidesGetsTheSameAnswer() async throws {
        try await withPatience(60) {
            try await inWindow(["/slow"]) { controller, tabs in
                let tab = tabs[0]
                try click(tab, y: 150)
                try await Task.sleep(for: .milliseconds(300))
                var quits = false
                for leaves in [false, true] {
                    controller.closeTab(nil)
                    _ = AppDelegate.pagesLeave(tabs, fromKey: false) { _ in quits = true }
                    #expect(!asking(controller), "still deciding")
                    #expect(await until { asking(controller) })
                    if leaves { PageDialogSheet.debugConfirm() } else { PageDialogSheet.debugCancel() }
                    try await Task.sleep(for: .milliseconds(700))
                    #expect(!asking(controller), "asked once")
                    #expect(tab.isClosed == leaves && quits == leaves, "Leave: \(leaves)")
                }
            }
        }
    }

    @Test func closingTheWindowWhileATabDecidesClosesBoth() async throws {
        try await withPatience(60) {
            try await inWindow(["/plain", "/slowplain"]) { controller, tabs in
                let window = try #require(controller.window)
                try await use([tabs[1]], in: controller.tabManager)
                controller.closeWithUndo(tabs[1])
                for _ in 0..<2 { #expect(!controller.windowShouldClose(window)) }
                #expect(await until { controller.windowClosed && tabs[1].isClosed })
                #expect(!asking(controller))
            }
        }
    }

    /// ⌫ twice on a tab and a pinned page that takes its time: they go once, as one ⌘Z.
    @Test func removingTwiceWhileAPageDecidesIsOneUndo() async throws {
        try await withPatience(60) {
            try await inWindow(["/plain", "/slowplain", "/plain"]) { controller, tabs in
                let manager = controller.tabManager
                try await use([tabs[1]], in: manager)
                manager.bookmarkTab(tabs[1], in: space)
                let pin = try #require(tabs[1].bookmarkID)
                for _ in 0..<2 { controller.listDelete([.bookmark(pin), .tab(tabs[2].id)]) }
                #expect(!tabs[1].isClosed && !tabs[2].isClosed, "still deciding")
                #expect(await until { tabs[1].isClosed && tabs[2].isClosed })
                try await Task.sleep(for: .milliseconds(300))
                #expect(Library.shared.bookmark(pin) == nil)
                controller.sidebarUndo.undo()
                #expect(manager.bookmarkTab(for: pin) != nil)
                #expect(manager.currentTabs.count == 2)
            }
        }
    }

    /// Gone to another tab or space while a page decides, you stay there when it closes without asking.
    @Test func closingASlowPageLeavesYouWhereYouWent() async throws {
        try await withPatience(60) {
            try await inWindow(["/plain", "/slowplain", "/slowplain", "/plain"]) { controller, tabs in
                let manager = controller.tabManager
                let elsewhere = Library.shared.addSpace(name: "Elsewhere", profile: Library.shared.profileID(ofSpace: space)).id
                try await use([tabs[1], tabs[2]], in: manager)
                controller.closeManyWithUndo([tabs[1]])
                #expect(!tabs[1].isClosed, "still deciding")
                manager.select(tabs[3])
                #expect(await until { tabs[1].isClosed })
                #expect(manager.selectedTab === tabs[3])

                controller.closeManyWithUndo([tabs[2]])
                #expect(!tabs[2].isClosed, "still deciding")
                manager.switchToSpace(elsewhere)
                #expect(await until { tabs[2].isClosed })
                #expect(manager.currentSpaceID == elsewhere)
            }
        }
    }

    @Test func backFromASlowPageLeavesYouWhereYouWent() async throws {
        try await withPatience(60) {
            try await inWindow(["/slowplain", "/plain", "/plain"]) { controller, tabs in
                tabs[0].opener = tabs[1]
                try click(tabs[0], y: 150)
                try await Task.sleep(for: .milliseconds(300))
                tabs[0].goBack()
                #expect(!tabs[0].isClosed, "still deciding")
                controller.tabManager.select(tabs[2])
                #expect(await until { tabs[0].isClosed })
                #expect(controller.tabManager.selectedTab === tabs[2])
            }
        }
    }

    /// A page waiting on dialogs of its own can't say whether it may go: they go unanswered, and it's asked as any other.
    @Test func aPagesOwnDialogsGoAsItCloses() async throws {
        try await withPatience(60) {
            try await inWindow(["/slowplain", "/draft"]) { controller, tabs in
                try await use(tabs, in: controller.tabManager)
                let dialogs = "setTimeout(() => { alert('one'); confirm('two'); prompt('three') })"
                @MainActor func title() -> String? { PageDialogSheet.debugState().first?["title"] as? String }
                tabs[0].webView?.evaluateJavaScript(dialogs, completionHandler: nil)
                #expect(await until { asking(controller) })
                controller.closeTab(nil)
                #expect(await until { tabs[0].isClosed })

                controller.tabManager.select(tabs[1])
                tabs[1].webView?.evaluateJavaScript(dialogs, completionHandler: nil)
                #expect(await until { asking(controller) })
                #expect(title() != "Leave this page?")
                controller.closeTab(nil)
                #expect(await until { title() == "Leave this page?" })
                PageDialogSheet.debugCancel()
                try await Task.sleep(for: .milliseconds(300))
                #expect(!tabs[1].isClosed && !asking(controller))
            }
        }
    }

    @Test func aPopUpsOwnDialogsGoAsItCloses() async throws {
        try await withPatience(60) {
            try await inPopUp("/slowplain") { popup, window in
                popup.webView.evaluateJavaScript("setTimeout(() => { alert('one'); alert('two') })", completionHandler: nil)
                #expect(await until { PageDialogSheet.isUp(on: popup.webView) })
                #expect(!popup.windowShouldClose(window))
                #expect(await until { popup.isClosed })
            }
        }
    }

    /// Asking already, for a link or a reload of its own behind another tab: closing the tab or the window, or quitting,
    /// shows that question.
    @Test func aQuestionAlreadyUpShowsWhenItsTabCloses() async throws {
        try await withPatience(0.2) {
            try await inWindow(["/plain", "/draft"]) { controller, tabs in
                let manager = controller.tabManager, draft = tabs[1]
                let window = try #require(controller.window), page = try #require(draft.webView)
                try await use([draft], in: manager)
                let closes: [(way: String, close: () -> Void)] = [
                    ("closing it", { controller.closeWithUndo(draft) }),
                    ("closing the window", { _ = controller.windowShouldClose(window) }),
                    ("quitting", { _ = AppDelegate.pagesLeave(tabs, fromKey: false) { _ in Issue.record("quits") } }),
                ]
                for asks in ["a link", "a reload"] {
                    if asks == "a link" {
                        manager.select(draft)
                        #expect(await until { page.window != nil })
                        try click(draft, y: 50)
                    } else {
                        page.evaluateJavaScript("location.reload()", completionHandler: nil)
                    }
                    #expect(await until { PageDialogSheet.isUp(on: page) }, "\(asks) asks")
                    for (way, close) in closes {
                        manager.select(tabs[0])
                        close()
                        #expect(await until { asking(controller) && manager.selectedTab === draft }, "\(asks), \(way): its question shows")
                        try await Task.sleep(for: .milliseconds(500))
                        #expect(!draft.isClosed && !controller.windowClosed && asking(controller), "\(asks), \(way): nothing closes")
                    }
                    PageDialogSheet.debugCancel()
                    try await Task.sleep(for: .milliseconds(300))
                    #expect(!asking(controller) && page.title == "draft", "\(asks): Stay")
                    manager.select(tabs[0])
                }
                controller.closeWithUndo(draft)
                #expect(await until { asking(controller) })
                PageDialogSheet.debugConfirm()
                #expect(await until { draft.isClosed })
            }
        }
    }

    @Test func aQuestionAlreadyUpKeepsItsPopUpOpen() async throws {
        try await withPatience(0.2) {
            try await inPopUp("/draft") { popup, window in
                try click(popup.webView, y: 50)
                #expect(await until { PageDialogSheet.isUp(on: popup.webView) })
                #expect(!popup.windowShouldClose(window))
                try await Task.sleep(for: .milliseconds(500))
                #expect(!popup.isClosed && PageDialogSheet.isUp(on: popup.webView))
                PageDialogSheet.debugConfirm()
                #expect(await until { popup.webView.title == "next" })
                #expect(!popup.isClosed)
            }
        }
    }

    /// The tab you were on moved to another window while a page asked: after Leave the next tab shows, not an empty space.
    @Test func aTabMovedAwayWhileAPageAsksIsntGoneBackTo() async throws {
        try await inWindow(["/plain", "/draft", "/plain"]) { controller, tabs in
            let manager = controller.tabManager
            let elsewhere = TabManager(spaceID: space)
            defer { elsewhere.invalidate() }
            try await use([tabs[1]], in: manager)
            controller.closeManyWithUndo([tabs[1]])
            #expect(await until { asking(controller) && manager.selectedTab === tabs[1] })
            elsewhere.take(tabs[0], from: manager, at: 0)
            PageDialogSheet.debugConfirm()
            #expect(await until { tabs[1].isClosed })
            #expect(manager.selectedTab === tabs[2])
            #expect(elsewhere.selectedTab === tabs[0])
        }
    }

    /// Windows sharing tabs (#162): a page the other window shows asks there; after Leave the window you closed from is
    /// in front again.
    @Test func aPageAskingInAnotherWindowGivesYoursBack() async throws {
        try await inWindow(["/plain", "/draft"]) { controller, tabs in
            let manager = controller.tabManager
            let window = try #require(controller.window as? BrowserWindow)
            let sharing = TabManager(spaceID: space, store: manager.store)
            let other = BrowserWindowController(tabManager: sharing, frame: NSRect(x: 150, y: 150, width: 900, height: 600))
            defer {
                other.window?.close()
                sharing.invalidate()
            }
            sharing.select(tabs[1])
            #expect(await until { tabs[1].webView?.window === other.window })
            try click(tabs[1], y: 150)
            try await Task.sleep(for: .milliseconds(300))
            window.debugActsKey = true
            controller.closeOtherTabs(nil)
            #expect(await until { asking(other) })
            #expect(StayBehind.madeKey === other.window)
            window.debugActsKey = false
            PageDialogSheet.debugConfirm()
            #expect(await until { tabs[1].isClosed })
            #expect(StayBehind.madeKey === window)
            #expect(manager.selectedTab === tabs[0])
        }
    }

    @Test(arguments: [false, true])
    func redoingRemovalAsksTheRestoredPage(originallyOpen: Bool) async throws {
        try await inWindow(["/plain", "/draft"]) { controller, tabs in
            let manager = controller.tabManager, undo = controller.sidebarUndo
            if originallyOpen { try await use([tabs[1]], in: manager) }
            manager.select(tabs[0])
            manager.favoriteTab(tabs[1])
            let id = try #require(tabs[1].bookmarkID)
            if !originallyOpen { manager.close(tabs[1]) }
            undo.removeAllActions()
            controller.removeFavoriteWithUndo(id)
            if originallyOpen {
                try #require(await until { asking(controller) })
                PageDialogSheet.debugConfirm()
            }
            try #require(await until { Library.shared.bookmark(id) == nil })
            undo.undo()
            if !originallyOpen { manager.openBookmark(try #require(Library.shared.bookmark(id))) }
            let draft = try #require(manager.bookmarkTab(for: id))
            manager.select(draft)
            try #require(await until { draft.webView?.isLoading == false && draft.webView?.title == "draft" })
            try await use([draft], in: manager)
            manager.select(tabs[0])

            let turn = undo.turn(redo: true)
            undo.redo()
            try #require(await until { asking(controller) || Library.shared.bookmark(id) == nil })
            try #require(asking(controller))
            PageDialogSheet.debugCancel()
            try #require(await until { !asking(controller) })
            #expect(undo.turn(redo: true) == turn)
            #expect(manager.bookmarkTab(for: id) === draft)
            #expect(Library.shared.bookmark(id) != nil)

            try await use([draft], in: manager)
            manager.select(tabs[0])
            undo.redo()
            try #require(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { manager.bookmarkTab(for: id) == nil && Library.shared.bookmark(id) == nil })
        }
    }

    @Test func removingAnOpenPinnedPageOrFavoriteAsksAndStayKeepsIt() async throws {
        try await inWindow(["/plain", "/draft", "/letter"]) { controller, tabs in
            let manager = controller.tabManager
            try await use([tabs[1], tabs[2]], in: manager)
            manager.bookmarkTab(tabs[1], in: space)
            manager.favoriteTab(tabs[2])
            let pin = try #require(tabs[1].bookmarkID), favorite = try #require(tabs[2].bookmarkID)
            let removals: [(mark: UUID, remove: () -> Void)] = [(pin, { controller.removePinnedWithUndo([pin]) }),
                                                                (favorite, { controller.removeFavoriteWithUndo(favorite) })]
            for (mark, remove) in removals {
                remove()
                #expect(await until { asking(controller) })
                PageDialogSheet.debugCancel()
                try await Task.sleep(for: .milliseconds(300))
                #expect(Library.shared.bookmark(mark) != nil)
                #expect(manager.bookmarkTab(for: mark)?.isLoaded == true)

                manager.select(tabs[0])
                remove()
                #expect(await until { asking(controller) })
                PageDialogSheet.debugConfirm()
                #expect(await until { Library.shared.bookmark(mark) == nil })
                #expect(manager.bookmarkTab(for: mark) == nil)
                #expect(manager.selectedTab === tabs[0])
                controller.sidebarUndo.undo()
                #expect(Library.shared.bookmark(mark) != nil)
                #expect(manager.bookmarkTab(for: mark) != nil)
            }
        }
    }

    /// Delete Space closes its tabs and its open pinned pages, so each with changes asks first, wherever you are; Stay
    /// keeps the space and all in it.
    @Test func deletingASpaceAsksAndStayKeepsIt() async throws {
        try await inWindow(["/plain", "/draft", "/letter"]) { controller, tabs in
            let manager = controller.tabManager
            if Library.shared.yourSpaces.count < 2 { _ = Library.shared.addSpace(name: "Other") }
            try await use([tabs[1], tabs[2]], in: manager)
            manager.bookmarkTab(tabs[1], in: space)
            let gone = space, pin = try #require(tabs[1].bookmarkID)
            controller.removeSpaceWithUndo(gone)
            #expect(await until { asking(controller) })
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(Library.shared.space(gone) != nil)
            #expect(tabs.allSatisfy { !$0.isClosed })

            manager.select(tabs[0])
            var deleted = false
            controller.removeSpaceWithUndo(gone) { deleted = true }
            for tab in [tabs[1], tabs[2]] {
                #expect(await until { asking(controller) && manager.selectedTab === tab })
                #expect(!deleted)
                PageDialogSheet.debugConfirm()
                #expect(await until { !asking(controller) || manager.selectedTab !== tab })
            }
            #expect(await until { deleted })
            #expect(Library.shared.space(gone) == nil && tabs.allSatisfy { $0.isClosed })
            controller.sidebarUndo.undo()
            #expect(Library.shared.space(gone) != nil && manager.bookmarkTab(for: pin) != nil)
            #expect(manager.tabs(in: gone).count == 2)
        }
    }

    /// A pinned page dragged to a window that has it open closes here: with changes it asks first, and Stay calls the
    /// drag off.
    @Test func aPinDraggedToAWindowThatHasItOpenAsks() async throws {
        try await inWindow(["/plain", "/draft"]) { controller, tabs in
            let manager = controller.tabManager
            try await use([tabs[1]], in: manager)
            manager.bookmarkTab(tabs[1], in: space)
            let pin = try #require(tabs[1].bookmarkID), other = TabManager(spaceID: space)
            defer { other.invalidate() }
            let target = BrowserWindowController(tabManager: other, frame: NSRect(x: 1020, y: 100, width: 900, height: 600))
            defer { target.window?.close() }
            other.insertBookmarkTab(Tab(url: nil, title: "there", spaceID: space), bookmarkID: pin, space: space)
            let there = try #require(other.bookmarkTab(for: pin))
            let first = SidebarDrop(section: .tabs, index: 0, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
            _ = target.take(pin, from: controller, to: first, at: .zero)
            #expect(await until { asking(controller) })
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(Library.shared.bookmark(pin) != nil && !tabs[1].isClosed)

            manager.select(tabs[0])
            _ = target.take(pin, from: controller, to: first, at: .zero)
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { tabs[1].isClosed })
            #expect(Library.shared.bookmark(pin) == nil)
            #expect(other.tabs(in: space).contains { $0 === there })
        }
    }

    /// A card can be open in two windows without sharing tabs. Even an unloaded destination copy would
    /// replace the source page, so a draft in that page must get a chance to stay first.
    @Test(arguments: [false, true]) func aCardDroppedOnAnotherGridAsksBeforeDiscardingADraft(favorite: Bool) async throws {
        try await inWindow(["/plain", "/draft"]) { source, tabs in
            let manager = source.tabManager, draft = tabs[1]
            try await use([draft], in: manager)
            if favorite { manager.favoriteTab(draft) } else { manager.bookmarkTab(draft, in: space) }
            let id = try #require(draft.bookmarkID)
            let mark = try #require(Library.shared.bookmark(id))
            let other = TabManager(spaceID: space)
            defer { other.invalidate() }
            let target = BrowserWindowController(tabManager: other, frame: NSRect(x: 1020, y: 100, width: 900, height: 600))
            defer { target.window?.close() }
            let there = other.pageTab(for: mark)
            #expect(there.webView == nil)
            @MainActor func drop() {
                if favorite {
                    target.sidebar.pinnedTiles.isDropTarget = true
                    _ = target.takeFavorite(mark, from: source, at: .zero)
                } else {
                    target.sidebar.favorites.isDropTarget = true
                    _ = target.takePinned(id, from: source, at: .zero)
                }
            }
            drop()
            try #require(await until { asking(source) })
            PageDialogSheet.debugCancel()
            try #require(await until { !asking(source) })
            // The sheet disappears before WebKit receives Stay. Wait for the draft to run again
            // so the next drop asks a new question instead of joining the first one.
            let page = try #require(draft.webView)
            _ = try await page.evaluateJavaScript("document.readyState")
            #expect(manager.bookmarkTab(for: id) === draft)
            #expect(!draft.isClosed)
            #expect(other.bookmarkTab(for: id) === there)
            #expect(Library.shared.isFavorite(id) == favorite)

            manager.select(tabs[0])
            drop()
            try #require(await until { asking(source) })
            PageDialogSheet.debugConfirm()
            #expect(await until { draft.isClosed })
            #expect(other.bookmarkTab(for: id) === there)
            #expect(Library.shared.isFavorite(id) != favorite)
        }
    }

    /// ⌫ on a pinned page that asks and a tab: after Leave both go in one step, and one ⌘Z brings both back.
    @Test func deletingAPinThatAsksWithATabIsOneUndo() async throws {
        try await inWindow(["/plain", "/draft", "/plain"]) { controller, tabs in
            let manager = controller.tabManager
            try await use([tabs[1]], in: manager)
            manager.bookmarkTab(tabs[1], in: space)
            let pin = try #require(tabs[1].bookmarkID)
            controller.listDelete([.bookmark(pin), .tab(tabs[2].id)])
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { tabs[1].isClosed && tabs[2].isClosed })
            #expect(Library.shared.bookmark(pin) == nil)
            controller.sidebarUndo.undo()
            #expect(manager.bookmarkTab(for: pin) != nil)
            #expect(manager.currentTabs.count == 2)
        }
    }

    @Test func deletingPickedRowsDoesNotCloseAPinOpenedDuringTheQuestion() async throws {
        try await inWindow(["/plain", "/draft"]) { controller, tabs in
            let manager = controller.tabManager
            let url = try #require(tabs[0].url)
            let pin = try #require(Library.shared.addBookmark(url: url, title: "Pin", to: space))
            try await use([tabs[1]], in: manager)
            controller.listDelete([.bookmark(pin.id), .tab(tabs[1].id)])
            try #require(await until { asking(controller) })
            let opened = manager.pageTab(for: pin)
            let draft = try #require(tabs[1].webView)
            PageDialogSheet.debugConfirm()
            try #require(await until { !asking(controller) })
            _ = try await draft.evaluateJavaScript("document.readyState")
            #expect(manager.bookmarkTab(for: pin.id) === opened)
            #expect(Library.shared.bookmark(pin.id) != nil)
            #expect(!tabs[1].isClosed)
        }
    }

    @Test func redoingMixedRemovalKeepsBothPagesAndRedoOnStay() async throws {
        try await inWindow(["/plain", "/plain", "/draft"]) { controller, tabs in
            let manager = controller.tabManager, undo = controller.sidebarUndo
            try await use([tabs[2]], in: manager)
            manager.bookmarkTab(tabs[1], in: space)
            let pin = try #require(tabs[1].bookmarkID)
            controller.listDelete([.bookmark(pin), .tab(tabs[2].id)])
            try #require(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            try #require(await until { tabs[1].isClosed && tabs[2].isClosed })
            undo.undo()
            let pinned = try #require(manager.bookmarkTab(for: pin))
            let draft = try #require(manager.tabNow(tabs[2].id))
            manager.select(draft)
            try #require(await until { draft.webView?.isLoading == false && draft.webView?.title == "draft" })
            try await use([draft], in: manager)
            manager.select(tabs[0])

            let turn = undo.turn(redo: true)
            undo.redo()
            try #require(await until { asking(controller) })
            #expect(manager.bookmarkTab(for: pin) === pinned)
            PageDialogSheet.debugCancel()
            try #require(await until { !asking(controller) })
            #expect(manager.bookmarkTab(for: pin) === pinned)
            #expect(Library.shared.bookmark(pin) != nil)
            #expect(manager.tab(with: draft.id) === draft)
            try #require(undo.canRedo && undo.turn(redo: true) == turn)

            try await use([draft], in: manager)
            manager.select(tabs[0])
            undo.redo()
            try #require(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { pinned.isClosed && draft.isClosed && Library.shared.bookmark(pin) == nil })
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

    // MARK: Zigzag Minis (#1057)

    private func asking(_ mini: MiniWindowController) -> Bool { PageDialogSheet.isShowing(in: mini.window) }

    /// A Zigzag Mini on the test server's `path`, used: over `tab`'s page, or in a window of its own.
    private func openMini(_ path: String = "/draft", from tab: Tab, in controller: BrowserWindowController, overPage: Bool = true) async throws -> MiniWindowController {
        let url = try #require(URL(string: path, relativeTo: tab.webView?.url)?.absoluteURL)
        let mini = MiniWindowController.open(fromPage: url, configuration: nil, opener: tab, in: controller, by: .page, dockedIn: overPage ? controller : nil)
        if overPage { controller.inPageMini.debugAdopt(mini, from: tab) }
        #expect(await until { mini.tab.webView?.isLoading == false && mini.tab.webView?.title == "draft" })
        try click(try #require(mini.tab.webView), y: 150)
        try await Task.sleep(for: .milliseconds(300))
        return mini
    }

    @Test func commandTInAMiniOverThePageAsksAndStayKeepsIt() async throws {
        try await inWindow(["/plain"]) { controller, tabs in
            let mini = try await openMini(from: tabs[0], in: controller)
            mini.newTab(nil)
            #expect(await until { asking(mini) })
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(mini.isDockedInPage && !mini.tab.isClosed)
            #expect(!controller.commandBar.isVisible)

            mini.newTab(nil)
            #expect(await until { asking(mini) })
            PageDialogSheet.debugConfirm()
            #expect(await until { mini.tab.isClosed && controller.commandBar.isVisible })
            #expect(controller.commandBar.mode == .newTab)
            #expect(controller.inPageMini.record == nil)
        }
    }

    /// The Mini stays over where you went until you answer; Stay takes you back to the tab it's over.
    @Test func leavingTheTabAMiniIsOverAsksAndStayGoesBackToIt() async throws {
        try await inWindow(["/plain", "/plain"]) { controller, tabs in
            let manager = controller.tabManager
            let elsewhere = Library.shared.addSpace(name: "Elsewhere", profile: Library.shared.profileID(ofSpace: space)).id
            let mini = try await openMini(from: tabs[0], in: controller)
            let ways: [(way: String, go: () -> Void)] = [
                ("another tab", { manager.select(tabs[1]) }),
                ("another space", { manager.switchToSpace(elsewhere) }),
                ("another tab, then another space", { manager.select(tabs[1]); manager.switchToSpace(elsewhere) }),
            ]
            for (way, go) in ways {
                go()
                #expect(await until { asking(mini) }, "\(way) asks")
                #expect(manager.selectedTab !== tabs[0], "\(way) shows meanwhile")
                PageDialogSheet.debugCancel()
                #expect(await until { manager.selectedTab === tabs[0] }, "\(way): Stay goes back")
                try await Task.sleep(for: .milliseconds(300))
                #expect(!asking(mini), "\(way): asked once")
                #expect(mini.isDockedInPage && !mini.tab.isClosed, "\(way): Stay keeps it")
            }

            manager.select(tabs[1])
            #expect(await until { asking(mini) })
            PageDialogSheet.debugConfirm()
            #expect(await until { mini.tab.isClosed })
            #expect(controller.inPageMini.record == nil)
            #expect(manager.selectedTab === tabs[1])
        }
    }

    /// Closing another tab that asks, with a Mini that asks over the page you're on: one question at a time, the Mini's
    /// first. Stay on it keeps the other tab too.
    @Test func closingAnotherTabThatAsksAsksTheMiniFirst() async throws {
        try await inWindow(["/plain", "/draft"]) { controller, tabs in
            let manager = controller.tabManager, other = tabs[1]
            try await use([other], in: manager)
            let mini = try await openMini(from: tabs[0], in: controller)
            let page = try #require(mini.tab.webView), behind = try #require(other.webView)
            controller.closeWithUndo(other)
            #expect(await until { PageDialogSheet.isUp(on: page) })
            #expect(!PageDialogSheet.isUp(on: behind) && manager.selectedTab === tabs[0])
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(!PageDialogSheet.isUp(on: page) && !PageDialogSheet.isUp(on: behind), "nothing asks any more")
            #expect(mini.isDockedInPage && !other.isClosed && manager.selectedTab === tabs[0])

            controller.closeWithUndo(other)
            #expect(await until { PageDialogSheet.isUp(on: page) })
            PageDialogSheet.debugConfirm()
            #expect(await until { mini.tab.isClosed && PageDialogSheet.isUp(on: behind) }, "then the tab itself")
            #expect(manager.selectedTab === other)
            PageDialogSheet.debugConfirm()
            #expect(await until { other.isClosed })
        }
    }

    /// Gone elsewhere while a Mini asks before another tab may: Stay goes back to the tab the Mini is over.
    @Test func leavingWhileAMiniAsksForAnotherTabGoesBackOnStay() async throws {
        try await inWindow(["/plain", "/draft", "/plain"]) { controller, tabs in
            let manager = controller.tabManager
            try await use([tabs[1]], in: manager)
            let elsewhere = Library.shared.addSpace(name: "Elsewhere", profile: Library.shared.profileID(ofSpace: space)).id
            let mini = try await openMini(from: tabs[0], in: controller)
            for go in [{ manager.select(tabs[2]) }, { manager.switchToSpace(elsewhere) }] {
                controller.closeWithUndo(tabs[1])
                #expect(await until { asking(mini) })
                go()
                #expect(manager.selectedTab !== tabs[0])
                PageDialogSheet.debugCancel()
                #expect(await until { manager.selectedTab === tabs[0] }, "Stay goes back")
                try await Task.sleep(for: .milliseconds(300))
                #expect(mini.isDockedInPage && !mini.tab.isClosed && !tabs[1].isClosed)
                #expect(PageDialogSheet.debugState().isEmpty, "asked once")
            }
        }
    }

    /// Asked already, by Esc or a click on the dim: the question stays in front, over the tab it's about.
    @Test func leavingTheTabOfAMiniThatIsAskingComesBackToTheQuestion() async throws {
        try await inWindow(["/plain", "/plain"]) { controller, tabs in
            let manager = controller.tabManager
            let mini = try await openMini(from: tabs[0], in: controller)
            mini.closeInPage(asking: true)
            #expect(await until { asking(mini) })
            manager.select(tabs[1])
            #expect(await until { manager.selectedTab === tabs[0] })
            #expect(asking(mini) && !mini.tab.isClosed)
            PageDialogSheet.debugConfirm()
            #expect(await until { mini.tab.isClosed })
            #expect(manager.selectedTab === tabs[0])
        }
    }

    /// Esc on a Mini slow to say whether it may go, then another tab: the Mini closes, and you stay where you went.
    @Test func leavingTheTabOfAMiniThatIsDecidingClosesIt() async throws {
        try await withPatience(60) {
            try await inWindow(["/plain", "/plain"]) { controller, tabs in
                let mini = try await openMini("/slowplain", from: tabs[0], in: controller)
                mini.closeInPage(asking: true)
                #expect(!mini.tab.isClosed, "still deciding")
                controller.tabManager.select(tabs[1])
                #expect(await until { mini.tab.isClosed })
                try await Task.sleep(for: .milliseconds(300))
                #expect(controller.tabManager.selectedTab === tabs[1])
            }
        }
    }

    @Test func commandTTwiceWhileAMiniDecidesOpensTheBar() async throws {
        try await withPatience(60) {
            try await inWindow(["/plain"]) { controller, tabs in
                let mini = try await openMini("/slowplain", from: tabs[0], in: controller)
                for _ in 0..<2 { mini.newTab(nil) }
                #expect(!controller.commandBar.isVisible, "still deciding")
                #expect(await until { mini.tab.isClosed })
                try await Task.sleep(for: .milliseconds(300))
                #expect(controller.commandBar.isVisible && controller.commandBar.mode == .newTab)
            }
        }
    }

    /// The × of its row closes a page with a Mini over it: the Mini goes, so the question can be seen.
    @Test func aPageThatAsksUnderAMiniShowsItsQuestion() async throws {
        try await inWindow(["/draft"]) { controller, tabs in
            try click(tabs[0], y: 150)
            try await Task.sleep(for: .milliseconds(300))
            let mini = try await openMini("/plain", from: tabs[0], in: controller)
            controller.listClose(tabs[0])
            #expect(await until { asking(controller) && mini.tab.isClosed })
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(!tabs[0].isClosed)
        }
    }

    /// The Mini over the page asks before a tab's question can be hidden under it. Stay on the tab keeps the window.
    @Test func closingTheWindowAsksTheMiniOverItsPageFirst() async throws {
        try await inWindow(["/draft"]) { controller, tabs in
            let window = try #require(controller.window)
            try click(tabs[0], y: 150)
            try await Task.sleep(for: .milliseconds(300))
            let mini = try await openMini(from: tabs[0], in: controller)
            #expect(!controller.windowShouldClose(window))
            #expect(await until { asking(mini) })
            #expect(!asking(controller))
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(!controller.windowClosed && mini.isDockedInPage && !mini.tab.isClosed)

            #expect(!controller.windowShouldClose(window))
            #expect(await until { asking(mini) })
            PageDialogSheet.debugConfirm()
            #expect(await until { asking(controller) && mini.tab.isClosed })
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(!controller.windowClosed && !tabs[0].isClosed)
        }
    }

    /// A private window takes its Minis and pop-ups with it, the pop-ups they opened too. A Mini that agreed to go asks
    /// again once another page has kept the window open.
    @Test func closingAPrivateWindowAsksItsMinisAndPopUps() async throws {
        let server = try LocalPageServer(Self.respond)
        let site = try await server.start()
        defer { server.stop() }
        let manager = TabManager(spaceID: space, isPrivate: true)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        let window = try #require(controller.window)
        defer {
            PageDialogSheet.debugConfirm()
            window.close()
        }
        let tab = manager.newTab(url: try #require(URL(string: site.absoluteString + "/plain")), spaceID: space)
        #expect(await until { tab.webView?.isLoading == false && tab.webView?.title == "draft" })
        let mini = try await openMini(from: tab, in: controller, overPage: false)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = try #require(manager.privateStore)
        let page = PopupWindowController.open(configuration: configuration, features: WKWindowFeatures(), parent: mini.window, opener: tab)
        let popup = try #require(PopupWindowController.all.first { $0.webView === page })
        page.load(URLRequest(url: try #require(URL(string: site.absoluteString + "/draft"))))
        #expect(await until { !page.isLoading && page.title == "draft" })
        try click(page, y: 150)
        try await Task.sleep(for: .milliseconds(300))

        for _ in 0..<2 {
            #expect(!controller.windowShouldClose(window))
            #expect(await until { asking(mini) })
            PageDialogSheet.debugConfirm()
            #expect(await until { PageDialogSheet.isShowing(in: popup.window) })
            // Closed again from the window: the question still waiting comes back in front.
            window.makeKeyAndOrderFront(nil)
            #expect(!controller.windowShouldClose(window))
            #expect(StayBehind.madeKey === popup.window)
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(!controller.windowClosed && !mini.tab.isClosed && !popup.isClosed)
        }

        #expect(!controller.windowShouldClose(window))
        #expect(await until { asking(mini) })
        PageDialogSheet.debugConfirm()
        #expect(await until { PageDialogSheet.isShowing(in: popup.window) })
        PageDialogSheet.debugConfirm()
        #expect(await until { controller.windowClosed && mini.tab.isClosed && popup.isClosed })
    }

    @Test func aWindowWithNothingToLoseClosesAtOnceWithItsMini() async throws {
        try await inWindow(["/plain"]) { controller, tabs in
            let mini = try await openMini("/plain", from: tabs[0], in: controller)
            #expect(controller.windowShouldClose(try #require(controller.window)))
            #expect(!asking(mini) && !asking(controller))
        }
    }

    /// A rule that sends the page to a space on another profile opens its address again there, so the page asks first.
    @Test func openInZigzagAsksWhereARuleLoadsThePageAgain() async throws {
        try await inWindow(["/plain"]) { controller, tabs in
            let library = Library.shared, manager = controller.tabManager
            let profile = library.addProfile(name: "Leave page")
            defer {
                library.removeProfile(profile.id)
                library.finishedRemovingProfile(profile.id)
            }
            let routed = library.addSpace(name: "Leave page", profile: profile.id).id
            library.saveRoute(SiteRoutes.Route(site: "127.0.0.1", spaceID: routed))
            let mini = try await openMini(from: tabs[0], in: controller, overPage: false)
            mini.openInZigzag()
            #expect(await until { asking(mini) })
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(!mini.tab.isClosed && !mini.isLeavingDock)
            #expect(manager.tabs(in: routed).isEmpty)

            mini.openInZigzag()
            #expect(await until { asking(mini) })
            PageDialogSheet.debugConfirm()
            #expect(await until { mini.tab.isClosed && manager.tabs(in: routed).count == 1 })
        }
    }

    /// On the same profile the page itself moves, with all in it: nothing to ask.
    @Test func openInZigzagMovesThePageWithoutAskingOnTheSameProfile() async throws {
        try await inWindow(["/plain"]) { controller, tabs in
            let library = Library.shared
            let routed = library.addSpace(name: "Leave page", profile: library.profileID(ofSpace: space)).id
            library.saveRoute(SiteRoutes.Route(site: "127.0.0.1", spaceID: routed))
            let mini = try await openMini(from: tabs[0], in: controller, overPage: false)
            let page = mini.tab
            mini.openInZigzag()
            #expect(await until { controller.tabManager.tabs(in: routed).contains { $0 === page } })
            #expect(!page.isClosed && PageDialogSheet.debugState().isEmpty)
        }
    }

    // MARK: Quitting (#1057)

    /// The Mini over a page is asked before the tabs: one that asks takes its place, and would ask for the Mini too.
    @Test func quittingAsksTheMiniOverAPageOnceBeforeTheTabs() async throws {
        try await inWindow(["/plain", "/draft"]) { controller, tabs in
            try await use([tabs[1]], in: controller.tabManager)
            let mini = try await openMini(from: tabs[0], in: controller)
            var agreed = false
            _ = AppDelegate.pagesLeave(AppDelegate.openPages(in: [controller]), fromKey: false) { _ in agreed = true }
            #expect(await until { asking(mini) })
            #expect(controller.tabManager.selectedTab === tabs[0])
            PageDialogSheet.debugConfirm()
            #expect(await until { asking(controller) && mini.tab.isClosed })
            #expect(controller.tabManager.selectedTab === tabs[1])
            PageDialogSheet.debugConfirm()
            #expect(await until { agreed })
        }
    }

    /// Quitting called off after its page agreed, the Mini asks again when it's closed.
    @Test func aMiniThatAgreedToQuitAsksAgainWhenItCloses() async throws {
        try await inWindow(["/plain"]) { controller, tabs in
            let mini = try await openMini(from: tabs[0], in: controller)
            var agreed = false
            _ = AppDelegate.pagesLeave([mini], fromKey: false) { _ in agreed = true }
            #expect(await until { asking(mini) })
            PageDialogSheet.debugConfirm()
            #expect(await until { agreed })
            #expect(await until { !asking(mini) })
            mini.closeInPage(asking: true)
            #expect(await until { asking(mini) })
            #expect(!mini.tab.isClosed)
        }
    }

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

    /// The test server's `path` in a pop-up `tab` opened, used.
    private func openPopUp(_ path: String, from tab: Tab, in controller: BrowserWindowController) async throws -> PopupWindowController {
        let opener = try #require(tab.webView)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = opener.configuration.websiteDataStore
        let page = PopupWindowController.open(configuration: configuration, features: WKWindowFeatures(), parent: controller.window, opener: tab)
        page.load(URLRequest(url: try #require(URL(string: path, relativeTo: opener.url)?.absoluteURL)))
        #expect(await until { !page.isLoading && page.title == "draft" })
        try click(page, y: 150)
        try await Task.sleep(for: .milliseconds(300))
        return try #require(PopupWindowController.all.first { $0.webView === page })
    }

    /// Open in New Tab loads a pop-up's address again, so its page asks first; no tab opens until Leave.
    @Test func aPopUpGoingToAnotherSiteAsksAndStayKeepsItsPage() async throws {
        try await inPopUp("/draft") { popup, window in
            let page = popup.webView, next = try elsewhere("/next", from: page)
            try await goByScript(page, to: next)
            #expect(await until { PageDialogSheet.isShowing(in: window) })
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(500))
            #expect(page.title == "draft" && page.url?.path == "/draft" && !popup.isClosed)
            try await goByScript(page, to: next)
            #expect(await until { PageDialogSheet.isShowing(in: window) })
            PageDialogSheet.debugConfirm()
            #expect(await until { page.title == "next" && page.url == next })
            #expect(!popup.isClosed)
        }
    }

    @Test func openInNewTabFromAPopUpAsksAndStayKeepsIt() async throws {
        try await inWindow(["/plain"]) { controller, tabs in
            WindowManager.shared.debugController = controller
            defer { WindowManager.shared.debugController = nil }
            let manager = controller.tabManager, count = manager.allTabs.count
            let popup = try await openPopUp("/draft", from: tabs[0], in: controller)
            defer { if !popup.isClosed { popup.close() } }
            try #require(popup.canOpenInTab)
            popup.openInTab()
            #expect(await until { PageDialogSheet.isShowing(in: popup.window) })
            #expect(manager.allTabs.count == count)
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(!popup.isClosed && popup.webView.title == "draft")
            #expect(manager.allTabs.count == count)

            popup.openInTab()
            #expect(await until { PageDialogSheet.isShowing(in: popup.window) })
            PageDialogSheet.debugConfirm()
            #expect(await until { popup.isClosed })
            #expect(manager.allTabs.count == count + 1)
            #expect(manager.selectedTab?.url?.path == "/draft")
        }
    }

    @Test func openInNewTabFromAPopUpWithNothingToLoseDoesntAsk() async throws {
        try await inWindow(["/plain"]) { controller, tabs in
            WindowManager.shared.debugController = controller
            defer { WindowManager.shared.debugController = nil }
            let manager = controller.tabManager, count = manager.allTabs.count
            let popup = try await openPopUp("/plain", from: tabs[0], in: controller)
            defer { if !popup.isClosed { popup.close() } }
            let questions = PageDialogs.leaveQuestions
            popup.openInTab()
            #expect(await until { popup.isClosed })
            #expect(PageDialogs.leaveQuestions == questions)
            #expect(manager.allTabs.count == count + 1)
            #expect(manager.selectedTab?.url?.path == "/plain")
        }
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

    /// Quit from its Dock icon: its small app is gone by the time the page asks, so Stay starts it again.
    @Test func quittingAnInstalledAppFromItsDockIconAsksAndStayKeepsItOpen() async throws {
        let space = self.space
        let app = WebApp(id: "0000000000000575", name: "Draft", url: URL(string: "about:blank")!,
                         profileID: Library.shared.profileID(ofSpace: space), spaceID: space, bundlePath: "/nonexistent/Draft.app", created: Date())
        let saved = WebAppInstaller.isLauncherRunning
        defer { WebAppInstaller.isLauncherRunning = saved }
        // Starting it again looks first whether the one that quit still runs.
        var restarts = 0, restartsAtEachQuit: [Int] = []
        WebAppInstaller.isLauncherRunning = { id in
            if id == app.id { restarts += 1 }
            return false
        }
        try await expectClosingAsks(open: { url in
            var draft = app
            draft.url = url
            WebAppWindowController.show(draft)
            let controller = WebAppWindowController.controller(for: app.id)
            return (controller?.window, { controller?.tab.webView })
        }, closing: { _ in
            restartsAtEachQuit.append(restarts)
            WebAppStore.handle(WebAppLink.make(.close, id: app.id))
            return WebAppWindowController.controller(for: app.id) == nil
        }, isGone: { WebAppWindowController.controller(for: app.id) == nil })
        #expect(restartsAtEachQuit == [0, 1], "Stay starts its small app again")
        #expect(restarts == 1, "Leave doesn't")
    }

    /// Its close button, then Quit from its Dock icon while the page decides: it closes, and its small app isn't started
    /// again.
    @Test func quittingAnInstalledAppThatIsClosingClosesIt() async throws {
        let space = self.space
        let server = try LocalPageServer(Self.respond)
        let site = try await server.start()
        defer { server.stop() }
        let app = WebApp(id: "0000000000000577", name: "Slow", url: try #require(URL(string: site.absoluteString + "/slowplain")),
                         profileID: Library.shared.profileID(ofSpace: space), spaceID: space, bundlePath: "/nonexistent/Slow.app", created: Date())
        let saved = WebAppInstaller.isLauncherRunning
        defer { WebAppInstaller.isLauncherRunning = saved }
        var restarts = 0
        WebAppInstaller.isLauncherRunning = { id in
            if id == app.id { restarts += 1 }
            return false
        }
        try await withPatience(60) {
            WebAppWindowController.show(app)
            let controller = try #require(WebAppWindowController.controller(for: app.id))
            defer { if !controller.tab.isClosed { controller.window?.close() } }
            #expect(await until { controller.tab.webView?.title == "draft" && !controller.tab.isLoading })
            try click(controller.tab, y: 150)
            try await Task.sleep(for: .milliseconds(300))
            #expect(!controller.windowShouldClose(try #require(controller.window)))
            WebAppStore.handle(WebAppLink.make(.close, id: app.id))
            #expect(WebAppWindowController.controller(for: app.id) != nil, "still deciding")
            #expect(await until { WebAppWindowController.controller(for: app.id) == nil })
            #expect(restarts == 0)
        }
    }

    /// ⌘Q in a pop-up over an installed app's window quits the app, so the pop-up's page is asked first.
    @Test func quittingAnInstalledAppFromItsPopUpAsksAndStayKeepsBoth() async throws {
        let space = self.space
        let app = WebApp(id: "0000000000000578", name: "Draft", url: URL(string: "http://127.0.0.1:9/app")!,
                         profileID: Library.shared.profileID(ofSpace: space), spaceID: space, bundlePath: "/nonexistent/Draft.app", created: Date())
        WebAppWindowController.show(app)
        let controller = try #require(WebAppWindowController.controller(for: app.id))
        defer { if !controller.tab.isClosed { controller.window?.close() } }
        var popup: PopupWindowController?
        try await expectClosingAsks(open: { url in
            let webView = PopupWindowController.open(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(),
                                                     parent: controller.window, opener: controller.tab)
            webView.load(URLRequest(url: url))
            popup = PopupWindowController.all.first { $0.webView === webView }
            return (popup?.window, { popup?.webView })
        }, closing: { _ in
            popup?.quitWebApp(nil)
            return popup?.isClosed ?? true
        }, isGone: { popup?.isClosed ?? true || controller.tab.isClosed })
        #expect(popup?.isClosed == true && controller.tab.isClosed)
    }

    /// Quit from its Dock icon while hidden: a pop-up hidden with it is asked too, and Stay brings both back.
    @Test func quittingAHiddenAppFromItsDockIconAsksItsPopUpAndStayBringsBothBack() async throws {
        let space = self.space, profile = Library.shared.profileID(ofSpace: space)
        func open(_ id: String) throws -> WebAppWindowController {
            WebAppWindowController.show(WebApp(id: id, name: "Draft", url: URL(string: "http://127.0.0.1:9/app")!, profileID: profile, spaceID: space,
                                               bundlePath: "/nonexistent/Draft.app", created: Date()))
            return try #require(WebAppWindowController.controller(for: id))
        }
        // Another window in sight, so Zigzag itself doesn't hide.
        let app = try open("0000000000000579"), other = try open("0000000000000580")
        defer { for controller in [app, other] where !controller.tab.isClosed { controller.window?.close() } }
        let saved = WebAppInstaller.isLauncherRunning
        defer { WebAppInstaller.isLauncherRunning = saved }
        var restarts = 0, inSightAtEachQuit: [Bool] = []
        WebAppInstaller.isLauncherRunning = { id in
            if id == app.app.id { restarts += 1 }
            return false
        }
        var popup: PopupWindowController?
        try await expectClosingAsks(open: { url in
            let webView = PopupWindowController.open(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: app.window, opener: app.tab)
            webView.load(URLRequest(url: url))
            popup = PopupWindowController.all.first { $0.webView === webView }
            return (popup?.window, { popup?.webView })
        }, closing: { window in
            inSightAtEachQuit.append(app.window?.isVisible == true && window.isVisible)
            if restarts == 1 {
                // The small app, started again, asks for the window: the pop-up stays in front.
                WebAppWindowController.show(app.app)
                #expect(StayBehind.madeKey === window)
            }
            popup?.hideWebApp(nil)
            WebAppStore.handle(WebAppLink.make(.close, id: app.app.id))
            return popup?.isClosed ?? true
        }, isGone: { popup?.isClosed ?? true || app.tab.isClosed })
        #expect(inSightAtEachQuit == [true, true], "Stay brings both back")
        #expect(popup?.isClosed == true && app.tab.isClosed)
        #expect(restarts == 1)
    }

    @Test func quittingAnInstalledAppWhosePageDoesntAskClosesIt() async throws {
        let space = self.space
        let server = try LocalPageServer(Self.respond)
        let site = try await server.start()
        defer { server.stop() }
        let app = WebApp(id: "0000000000000576", name: "Plain", url: try #require(URL(string: site.absoluteString + "/plain")),
                         profileID: Library.shared.profileID(ofSpace: space), spaceID: space, bundlePath: "/nonexistent/Plain.app", created: Date())
        WebAppWindowController.show(app)
        let controller = try #require(WebAppWindowController.controller(for: app.id))
        defer { if !controller.tab.isClosed { controller.window?.close() } }
        #expect(await until { controller.tab.webView?.title == "draft" && !controller.tab.isLoading })
        let questions = PageDialogs.leaveQuestions
        WebAppStore.handle(WebAppLink.make(.close, id: app.id))
        #expect(await until { WebAppWindowController.controller(for: app.id) == nil })
        #expect(PageDialogs.leaveQuestions == questions)
    }

    /// Its page is loaded again on the first profile, so it asks: Stay keeps the profile, Leave deletes it.
    @Test func deletingAnInstalledAppsProfileAsksAndStayKeepsIt() async throws {
        let library = Library.shared, before = library.snapshot
        let work = library.addProfile(name: "Drafts"), space = library.addSpace(name: "Drafts", profile: work.id).id
        let app = WebApp(id: "0000000000001057", name: "Draft", url: URL(string: "about:blank")!,
                         profileID: work.id, spaceID: space, bundlePath: "/nonexistent/Draft.app", created: Date())
        let settings = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600), styleMask: [.borderless], backing: .buffered, defer: false)
        settings.isReleasedWhenClosed = false
        var controller: WebAppWindowController?
        defer {
            controller?.window?.close()
            settings.close()
            library.restore(before)
            library.removeProfile(work.id)
            library.finishedRemovingProfile(work.id)
        }
        let host = try #require(settings.contentView)
        let isDeleted = { library.directory.profile(work.id) == nil }
        try await expectClosingAsks(open: { url in
            var draft = app
            draft.url = url
            WebAppWindowController.show(draft)
            controller = WebAppWindowController.controller(for: app.id)
            return (controller?.window, { controller?.tab.webView })
        }, closing: { _ in
            ProfileSheets.confirmDelete(work.id, in: host)
            guard let sheet = host.subviews.compactMap({ $0 as? FormSheet }).last else { return true }
            sheet.selfAndDescendants(of: FilledField.self).first?.stringValue = work.displayName
            sheet.debugAnswer(true)
            return isDeleted()
        }, isGone: isDeleted)
        #expect(controller?.tab.profile.isDefault == true)
    }

    // MARK: Sending a form again (#1057)

    /// A tab in front on what its form led to, the form sent once, and a plain page's tab behind it.
    private func afterAForm(_ body: (BrowserWindowController, Tab, Tab, ProfileProxyTests.Counter) async throws -> Void) async throws {
        let forms = ProfileProxyTests.Counter()
        try await inWindow(["/form", "/plain"], counting: forms) { controller, tabs in
            let tab = tabs[0]
            tab.webView?.evaluateJavaScript("document.forms[0].submit()", completionHandler: nil)
            #expect(await until { tab.webView?.title == "sent" && !tab.isLoading && tab.pageShows })
            #expect(forms.count == 1)
            try await body(controller, tab, tabs[1], forms)
        }
    }

    @Test func reloadingWhatAFormLedToAsksFirst() async throws {
        try await afterAForm { controller, tab, _, forms in
            tab.reload()
            #expect(await until { asking(controller) })
            #expect(PageDialogSheet.debugState().first?["title"] as? String == "Send the form again?")
            // Reloaded again while it asks: still the one question.
            tab.reload()
            try await Task.sleep(for: .milliseconds(300))
            #expect(tab.webView?.subviews.filter { $0 is PageDialogSheet }.count == 1)
            PageDialogSheet.debugCancel()
            #expect(await until { !tab.isLoading })
            try await Task.sleep(for: .milliseconds(300))
            #expect(!asking(controller))
            #expect(tab.webView?.title == "sent" && tab.pageShows)
            #expect(forms.count == 1)

            tab.reload()
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { forms.count == 2 && !tab.isLoading && tab.webView?.title == "sent" })
        }
    }

    /// The tab on `path`, with what its form led to one page back and WebKit keeping no pages: Back has to load it again.
    private func goOn(_ tab: Tab, to path: String) async throws -> BrowserWebView {
        let page = try #require(tab.webView as? BrowserWebView)
        let prefs = page.configuration.preferences, noCache = NSSelectorFromString("_setUsesPageCache:")
        try #require(prefs.responds(to: noCache))
        typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(prefs.method(for: noCache), to: Set.self)(prefs, noCache, false)
        tab.load(try #require(URL(string: path, relativeTo: page.url)?.absoluteURL))
        #expect(await until { page.url?.path == path && !tab.isLoading && tab.pageShows && page.backForwardList.backItem?.url.path == "/sent" })
        return page
    }

    @Test func goingBackToWhatAFormLedToAsksFirst() async throws {
        try await afterAForm { controller, tab, _, forms in
            let page = try await goOn(tab, to: "/next")
            tab.goBack()
            #expect(await until { asking(controller) })
            #expect(PageDialogSheet.debugState().first?["title"] as? String == "Send the form again?")
            PageDialogSheet.debugCancel()
            #expect(await until { !asking(controller) && page.backForwardList.currentItem?.url.path == "/next" })
            #expect(page.title == "next" && tab.url?.path == "/next" && tab.title == "next")
            #expect(forms.count == 1)

            tab.goBack()
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { forms.count == 2 && page.title == "sent" })
        }
    }

    /// The page still showing while Back asks isn't pictured as the one gone to.
    @Test func askingOnTheWayBackLeavesTheSwipesPicture() async throws {
        let wasTracking = SwipeNavigator.swipeTrackingOverride, wasOn = SwipeNavigator.isOn
        SwipeNavigator.swipeTrackingOverride = true
        SwipeNavigator.isOn = true
        defer {
            SwipeNavigator.swipeTrackingOverride = wasTracking
            SwipeNavigator.isOn = wasOn
        }
        try await afterAForm { controller, tab, _, _ in
            let page = try await goOn(tab, to: "/next")
            let sent = ObjectIdentifier(try #require(page.backForwardList.backItem))
            let taken = try #require(page.snapshots.entries[sent]?.taken, "not pictured as it was left")
            // Pictures of one page closer together than 0.25 s are one.
            try await Task.sleep(for: .milliseconds(300))
            tab.goBack()
            #expect(await until { asking(controller) })
            // The last picture after a page loads comes 1.2 s later.
            try await Task.sleep(for: .milliseconds(1300))
            #expect(page.snapshots.entries[sent]?.taken == taken)
            PageDialogSheet.debugCancel()
        }
    }

    /// Esc, pressed in `window`.
    private func pressEsc(in window: NSWindow, on tab: Tab) async throws {
        // The dialog's event monitor only accepts a key from its own window.
        window.setFrameOrigin(NSPoint(x: -6000, y: 200))
        window.orderBack(nil)
        // The sheet is in the view hierarchy before its next-turn keyboard handoff.
        // Escape in the sidebar or in another pane must leave this question open.
        let focused = await until {
            guard let view = window.firstResponder as? NSView else { return false }
            return [tab.webView, tab.pageCover].compactMap { $0 }.contains { view.isDescendant(of: $0) }
        }
        try #require(focused, "The page never received keyboard focus before Escape")

        let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                               windowNumber: window.windowNumber, context: nil, characters: "\u{1b}",
                                               charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
        try #require(key.window === window)
        NSApp.sendEvent(key)
    }

    /// A PDF stays in Zigzag's viewer, the question over it, when Back from it is called off.
    @Test func callingOffBackLeavesAPDFInItsViewer() async throws {
        try await afterAForm { controller, tab, _, forms in
            _ = try await goOn(tab, to: "/paper.pdf")
            #expect(await until(10) { tab.pdfViewer?.document != nil })
            let viewer = try #require(tab.pdfViewer), window = try #require(controller.window)
            window.makeFirstResponder(viewer.pdfView)
            tab.goBack()
            #expect(await until { asking(controller) })
            let sheet = try #require(viewer.subviews.last as? PageDialogSheet, "under the viewer, where it can't be seen")
            #expect(sheet.frame == viewer.bounds)
            try await pressEsc(in: window, on: tab)
            #expect(await until { !asking(controller) })
            try await Task.sleep(for: .milliseconds(300))
            #expect(tab.pdfViewer === viewer && viewer.window === window)
            #expect(tab.url?.path == "/paper.pdf" && forms.count == 1)
        }
    }

    /// Esc answers the question before it closes Reader; Reader closed while it asks leaves it on the page.
    @Test(arguments: [false, true])
    func theQuestionShowsOverReader(articleLoaded: Bool) async throws {
        try await afterAForm { controller, tab, _, forms in
            let page = try #require(tab.webView), window = try #require(controller.window)
            let article = Reader.Article(title: "T", byline: "", site: "S", content: "<p>x</p>", length: 1, lang: "en")
            controller.showReader(article, in: tab, from: try #require(tab.url), store: .nonPersistent())
            let reader = try #require(controller.readerHere)
            if articleLoaded {
                try #require(await until { reader.webView.title == "T" && !reader.webView.isLoading })
            }
            tab.reload()
            #expect(await until { asking(controller) })
            #expect(reader.subviews.last is PageDialogSheet, "under Reader, where it can't be seen")
            try await pressEsc(in: window, on: tab)
            try #require(!asking(controller), "Escape did not dismiss the leave prompt over Reader")
            try #require(await until { !tab.isLoading }, "The cancelled reload stayed active after the prompt closed")
            #expect(controller.readerHere === reader)

            tab.reload()
            #expect(await until { asking(controller) })
            controller.toggleReader()
            #expect(!controller.isShowingReader && asking(controller))
            #expect(page.subviews.last is PageDialogSheet)
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(page.title == "sent" && forms.count == 1)
        }
    }

    @Test func aPageNoFormLedToReloadsWithoutAsking() async throws {
        try await afterAForm { controller, _, plain, forms in
            controller.tabManager.select(plain)
            plain.webView?.evaluateJavaScript("document.title = 'before'", completionHandler: nil)
            #expect(await until { plain.webView?.title == "before" })
            plain.reload()
            #expect(await until { plain.webView?.title == "draft" || asking(controller) })
            #expect(!asking(controller))
            #expect(forms.count == 1)
        }
    }

    @Test func anImmediateRetryAfterStopGetsItsOwnFormQuestion() async throws {
        try await inWindow(["/plain"]) { controller, tabs in
            let page = try #require(tabs[0].webView)
            let window = try #require(controller.window)
            let first = Task { await PageDialogs.sendFormAgain(page, window: window) }
            try #require(await until { asking(controller) })
            PageDialogs.loadStopped(page)
            #expect(!asking(controller))

            // Retry on the same turn, before the cancelled question can finish unwinding.
            let answer = Task {
                let appeared = await until { asking(controller) }
                if appeared { PageDialogSheet.debugConfirm() }
                return appeared
            }
            let retry = await PageDialogs.sendFormAgain(page, window: window)
            #expect(await first.value == nil)
            #expect(await answer.value)
            #expect(retry == true)
        }
    }

    @Test func stopOrGoingElsewhereTakesTheQuestionAway() async throws {
        try await afterAForm { controller, tab, _, forms in
            tab.reload()
            #expect(await until { asking(controller) })
            tab.stopLoading()
            #expect(await until { !asking(controller) })
            #expect(tab.webView?.title == "sent")

            tab.reload()
            #expect(await until { asking(controller) })
            tab.load(try #require(URL(string: "/next", relativeTo: tab.webView?.url)?.absoluteURL))
            #expect(await until { tab.webView?.title == "next" })
            #expect(!asking(controller))
            #expect(forms.count == 1)
        }
    }

    /// Its page is gone, so the sheet lies over the page's place, and Cancel leaves the error page there.
    @Test func aPageThatStoppedAsksBeforeItSendsItsForm() async throws {
        try await afterAForm { controller, tab, _, forms in
            tab.webView?.perform(NSSelectorFromString("_killWebContentProcessAndResetState"))
            #expect(await until { asking(controller) })
            #expect(tab.pageHolder?.subviews.contains(where: { $0 is PageDialogSheet }) == true)
            PageDialogSheet.debugCancel()
            #expect(await until { tab.showsErrorDocument && !tab.isLoading })
            let page = try #require(tab.webView)
            let words = try await page.evaluateJavaScript("document.body.innerText") as? String
            #expect(words?.contains("The form wasn’t sent again") == true, "\(words ?? "nothing")")
            #expect(forms.count == 1)
            // Try Again opens the address without the form.
            page.evaluateJavaScript("document.querySelector('[data-action=try-again]').click()", completionHandler: nil)
            #expect(await until { page.title == "draft" && page.url?.path == "/sent" })
            #expect(forms.count == 1)
        }
    }

    @Test func aSleepingTabAsksBeforeItSendsItsForm() async throws {
        try await afterAForm { controller, tab, plain, forms in
            controller.tabManager.select(plain)
            tab.suspend(because: "test", chosen: true)
            #expect(await until { tab.isAsleep && !tab.isLoaded })
            controller.tabManager.select(tab)
            #expect(await until { asking(controller) })
            #expect(forms.count == 1)
            PageDialogSheet.debugConfirm()
            #expect(await until { forms.count == 2 && tab.webView?.title == "sent" })
        }
    }

    @Test func aPopUpAsksBeforeItSendsItsFormAgain() async throws {
        let forms = ProfileProxyTests.Counter()
        let server = try Self.server(counting: forms)
        let site = try await server.start()
        defer { server.stop() }
        let webView = PopupWindowController.open(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: nil, opener: nil)
        let popup = try #require(PopupWindowController.all.first { $0.webView === webView })
        let window = try #require(popup.window)
        defer {
            PageDialogSheet.debugConfirm()
            window.close()
        }
        webView.load(URLRequest(url: try #require(URL(string: site.absoluteString + "/form"))))
        #expect(await until { webView.title == "draft" && !webView.isLoading })
        webView.evaluateJavaScript("document.forms[0].submit()", completionHandler: nil)
        #expect(await until { webView.title == "sent" && !webView.isLoading })

        popup.reloadPage(nil)
        #expect(await until { PageDialogSheet.isShowing(in: window) })
        PageDialogSheet.debugCancel()
        try await Task.sleep(for: .milliseconds(300))
        #expect(webView.title == "sent")
        #expect(forms.count == 1)

        popup.reloadPage(nil)
        #expect(await until { PageDialogSheet.isShowing(in: window) })
        PageDialogSheet.debugConfirm()
        #expect(await until { forms.count == 2 })
    }

    /// ⌘⌫ on a pinned page whose form is filled but not sent and a regular tab asks before either closes; Stay keeps
    /// both. Redo asks again after editing the restored form since Undo, and Stay keeps the restored page and card.
    @Test func commandDeleteWithAFilledPinnedFormAndTabAsksAndRedoAsksAgain() async throws {
        try await inWindow(["/plain", "/form-draft", "/plain"]) { controller, tabs in
            let manager = controller.tabManager
            let draft = tabs[1], other = tabs[2]
            try await use([draft], in: manager)
            try await fillForm(draft, text: "unsaved first draft")
            manager.bookmarkTab(draft, in: space)
            let pin = try #require(draft.bookmarkID)
            let picked: [SidebarItem] = [.bookmark(pin), .tab(other.id)]
            manager.select(tabs[0])

            controller.listDelete(picked)
            #expect(await until { asking(controller) && manager.selectedTab === draft })
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(!asking(controller))
            #expect(!draft.isClosed && !other.isClosed && Library.shared.bookmark(pin) != nil)

            controller.listDelete(picked)
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { draft.isClosed && other.isClosed && Library.shared.bookmark(pin) == nil })

            controller.sidebarUndo.undo()
            #expect(Library.shared.bookmark(pin) != nil)
            #expect(await until { manager.bookmarkTab(for: pin) != nil })
            let restored = try #require(manager.bookmarkTab(for: pin))
            #expect(await until { restored.webView?.window != nil })
            try await use([restored], in: manager)
            try await fillForm(restored, text: "edited after undo")

            controller.sidebarUndo.redo()
            #expect(await until { asking(controller) && manager.selectedTab === restored })
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(300))
            #expect(!asking(controller))
            #expect(!restored.isClosed && Library.shared.bookmark(pin) != nil)

            controller.sidebarUndo.redo()
            #expect(await until { asking(controller) })
            PageDialogSheet.debugConfirm()
            #expect(await until { restored.isClosed && Library.shared.bookmark(pin) == nil })
        }
    }
}
