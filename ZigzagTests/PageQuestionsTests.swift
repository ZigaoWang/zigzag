import AppKit
import Testing
@testable import Zigzag

/// One item at a time at the top of a page: questions take turns, toasts go below.
@MainActor
struct PageQuestionsTests {
    @Test func questionsTakeTurns() {
        let overlay = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 800))
        let camera = PermissionPrompt(frame: NSRect(x: 330, y: 12, width: 340, height: 120))
        let next = PermissionPrompt(frame: NSRect(x: 330, y: 12, width: 340, height: 120))
        overlay.addSubview(camera)
        overlay.addSubview(next)
        next.isHidden = true
        // One shows, the other waits.
        #expect(PageQuestions.showing(in: overlay) === camera)
        #expect(!PageQuestions.mayShow(next, in: overlay))
        // The one showing may stay.
        #expect(PageQuestions.mayShow(camera, in: overlay))
        // Hidden (tab went behind) or removed: next one's turn.
        camera.isHidden = true
        #expect(PageQuestions.mayShow(next, in: overlay))
        camera.isHidden = false
        camera.removeFromSuperview()
        #expect(PageQuestions.mayShow(next, in: overlay))
        // Toasts aren't questions and never block one.
        let toast = ToastView(frame: NSRect(x: 400, y: 12, width: 200, height: 36))
        overlay.addSubview(toast)
        #expect(PageQuestions.mayShow(next, in: overlay))
    }

    /// In a split each pane has its own top, so questions on different panes show together.
    @Test func questionsOnOtherPanesShowTogether() {
        let overlay = NSView(frame: NSRect(x: 0, y: 0, width: 1200, height: 800))
        let left = PermissionPrompt(frame: NSRect(x: 130, y: 12, width: 340, height: 120))
        let camera = PermissionPrompt(frame: NSRect(x: 730, y: 12, width: 340, height: 120))
        overlay.addSubview(left)
        overlay.addSubview(camera)
        camera.isHidden = true
        #expect(PageQuestions.mayShow(camera, in: overlay))
        // On the same pane they'd overlap, so it waits.
        camera.frame.origin.x = 300
        #expect(!PageQuestions.mayShow(camera, in: overlay))
    }

    private func until(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<250 where !condition() { try? await Task.sleep(for: .milliseconds(20)) }
        return condition()
    }

    private func cards(in host: any PromptHost) -> [PermissionPrompt] {
        host.promptOverlay.subviews.compactMap { $0 as? PermissionPrompt }.filter { !$0.dismissing }
    }

    /// A window with `count` blank tabs, the first in front.
    private func window(tabs count: Int) -> (BrowserWindowController, [Tab], () -> Void) {
        let (controller, done) = BookmarkStoreTests.window()
        let space = Library.shared.spaces[0].id, tabs = (0..<count).map { _ in Tab(url: nil, spaceID: space) }
        controller.tabManager.adopt(tabs, in: space)
        controller.tabManager.select(tabs[0])
        return (controller, tabs, done)
    }

    private func ask(_ tab: Tab, in host: any PromptHost) -> Task<PermissionAnswer?, Never> {
        Task { await PermissionPrompt.ask(host: tab.url?.host() ?? "example.com", what: "your location", symbol: "location", in: host, tab: tab) }
    }

    /// `tab` asks while you type in `bar`: the question comes up once the bar closes.
    private func expectItWaits(for bar: CommandBarController, _ mode: CommandBarController.Mode, _ tab: Tab, in host: any PromptHost) async {
        bar.show(mode: mode)
        let asked = ask(tab, in: host)
        #expect(await until { !cards(in: host).isEmpty })
        #expect(bar.isVisible && !PermissionPrompt.isShowing(in: host))
        bar.dismiss()
        #expect(await until { PermissionPrompt.isShowing(in: host) })
        PermissionPrompt.debugAnswer(nil, in: host)
        #expect(await asked.value == nil)
    }

    @Test func aQuestionWaitsForTheCommandBar() async throws {
        let (controller, tabs, done) = window(tabs: 1)
        defer { done() }
        await expectItWaits(for: controller.commandBar, .newTab, tabs[0], in: controller)
    }

    @Test func aQuestionInZigzagMiniWaitsForTheCommandBar() async throws {
        MiniWindowController.debugPromptsShow = true
        defer { MiniWindowController.debugPromptsShow = false }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let server = try LocalPageServer { _, _ in LocalPageServer.Reply.html("<!doctype html><title>page</title>") }
        let site = try await server.start()
        defer { server.stop() }
        let mini = MiniWindowController.open(url: site, fromAnotherApp: true)
        defer { mini.window?.close() }
        #expect(await until { mini.tab.webView?.isLoading == false && mini.tab.webView?.title == "page" })
        await expectItWaits(for: mini.commandBar, .editCurrent, mini.tab, in: mini)
    }

    /// Return in the bar, a question of the page under it waiting. In a new tab, the question is neither shown nor read
    /// until its own page is back; taking that page to another site, it never is.
    @Test func aQuestionWaitsForWhatTheCommandBarOpens() async throws {
        let server = try LocalPageServer { _, _ in LocalPageServer.Reply.html("<!doctype html><title>page</title>") }
        let site = try await server.start()
        defer { server.stop() }
        for mode in [CommandBarController.Mode.newTab, .editCurrent] {
            let (controller, tabs, done) = window(tabs: 1)
            defer { done() }
            let host = "\(mode).example", words = "\(host): Use your location?", bar = controller.commandBar
            var heard: [String] = []
            let listening = Announcement.debugPosted.observe { heard.append($0) }
            defer { listening.cancel() }
            bar.show(mode: mode)
            let asked = Task { await PermissionPrompt.ask(host: host, what: "your location", symbol: "location", in: controller, tab: tabs[0], title: "Use your location") }
            #expect(await until { !cards(in: controller).isEmpty })
            let card = try #require(cards(in: controller).first)
            Tokens.Motion.asFromKey { bar.debugActivate(CommandResult(kind: .open(site), title: "", detail: "")) }
            #expect(!bar.isVisible)
            // Past the turn a waiting question comes up on.
            try await Task.sleep(for: .milliseconds(100))
            #expect(card.shownAt == .distantFuture && !heard.contains(words), "\(mode)")
            if mode == .newTab {
                #expect(controller.tabManager.selectedTab !== tabs[0])
                controller.tabManager.select(tabs[0])
                #expect(await until { PermissionPrompt.isShowing(in: controller) })
                #expect(heard.filter { $0 == words }.count == 1, "\(heard)")
                PermissionPrompt.debugAnswer(nil, in: controller)
            }
            #expect(await asked.value == nil)
        }
    }

    /// A press at `point`, in the overlay's coordinates.
    private func press(at point: NSPoint, in controller: BrowserWindowController) throws -> NSEvent {
        let window = try #require(controller.window)
        return try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: controller.promptOverlay.convert(point, to: nil), modifierFlags: [], timestamp: 0,
                                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// The second click of a double-click that brought a question up leaves it there; a later one puts it off.
    @Test func aDoubleClickLeavesTheQuestionItBroughtUp() async throws {
        let (controller, tabs, done) = window(tabs: 1)
        defer { done() }
        let asked = ask(tabs[0], in: controller)
        #expect(await until { PermissionPrompt.isShowing(in: controller) })
        let card = try #require(cards(in: controller).first)
        let page = try press(at: NSPoint(x: card.frame.midX, y: card.frame.maxY + 40), in: controller)
        card.shownAt = Date()
        card.clicked(page)
        #expect(PermissionPrompt.isShowing(in: controller))
        card.shownAt = Date(timeIntervalSinceNow: -2)
        card.clicked(page)
        #expect(!PermissionPrompt.isShowing(in: controller))
        #expect(await asked.value == nil)
    }

    /// With both pages of a split asking, a click on one's card leaves the other's up; one on a page puts both off.
    @Test func answeringOnePanesQuestionLeavesTheOthers() async throws {
        let server = try LocalPageServer { _, _ in LocalPageServer.Reply.html("<!doctype html><title>page</title>") }
        let site = try await server.start()
        defer { server.stop() }
        let (controller, tabs, done) = window(tabs: 2)
        defer { done() }
        for tab in tabs.reversed() {
            controller.tabManager.select(tab)
            _ = tab.load(site)
            let page = tab.ensureWebView()
            #expect(await until { !page.isLoading && page.title == "page" })
        }
        controller.tabManager.makeSplit(tabs[0], with: tabs[1])
        controller.root.layoutSubtreeIfNeeded()
        #expect(await until {
            guard let one = controller.pageFrame(showing: tabs[0]), let other = controller.pageFrame(showing: tabs[1]) else { return false }
            return !one.isEmpty && !other.isEmpty && !one.intersects(other)
        })
        let asked = tabs.map { ask($0, in: controller) }
        func up() -> [PermissionPrompt] { cards(in: controller).filter { !$0.isHidden } }
        #expect(await until { up().count == 2 })
        let both = up()
        try #require(both.count == 2)
        for card in both { card.shownAt = Date(timeIntervalSinceNow: -2) }
        let onOne = try press(at: NSPoint(x: both[0].frame.midX, y: both[0].frame.midY), in: controller)
        for card in both { card.clicked(onOne) }
        #expect(up().count == 2)
        let onPage = try press(at: NSPoint(x: both[0].frame.midX, y: both[0].frame.maxY + 40), in: controller)
        for card in both { card.clicked(onPage) }
        #expect(up().isEmpty)
        for answer in asked { #expect(await answer.value == nil) }
    }

    @Test func aToastGoesUnderWhatsAtTheTop() {
        let page = NSRect(x: 300, y: 40, width: 900, height: 700)
        // Nothing there: the whole page.
        #expect(PageQuestions.area(page, below: nil) == page)
        // A question at the top: the toast area starts below it.
        let question = NSRect(x: 580, y: 52, width: 340, height: 120)
        let under = PageQuestions.area(page, below: question)
        #expect(under.minY == question.maxY)
        #expect(under.maxY == page.maxY)
        #expect(under.minX == page.minX && under.width == page.width)
        // Something over another page leaves this one alone.
        #expect(PageQuestions.area(page, below: NSRect(x: 0, y: 52, width: 200, height: 120)) == page)
    }

    @Test func toastsStayLongEnoughToReadAndReach() {
        // Undo toasts for closed tabs or removed pins last several seconds, longer under the pointer.
        #expect((6...8).contains(Toast.undoDuration))
        // "Password saved" outlasts the prompt sliding away.
        #expect(Toast.confirmationDuration >= 2.5)
    }

    /// A toast's words end as far from its edge as its symbol's ink starts.
    @Test func aToastWithAnIconIsInsetEvenly() {
        let toast = ToastView(frame: .zero)
        toast.label.stringValue = "110%"
        toast.icon.image = Tokens.Symbol.image("plus.magnifyingglass", size: Tokens.Symbol.row)
        let symbolInk = Tokens.Space.x3 + (Tokens.Metric.favicon - Tokens.Symbol.row) / 2
        let trailing = toast.fittingWidth - toast.label.inkWidth - (Tokens.Space.x3 + Tokens.Metric.favicon + Tokens.Space.x2)
        #expect(trailing == symbolInk)
        toast.icon.image = nil
        #expect(toast.fittingWidth - toast.label.inkWidth == Tokens.Space.x4 * 2)
    }
}
