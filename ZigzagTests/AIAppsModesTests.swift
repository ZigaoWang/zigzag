import AppKit
import Foundation
import Testing
import Network
import WebKit
@testable import Zigzag

/// Settings › Automation › AI apps can use (#607): how the choice is kept, and what each one lists.
@MainActor
struct AIAppsUseTests {
    private func scratch(_ body: (UserDefaults) -> Void) {
        let name = "AIAppsUseTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removeScratchSuite(name) }
        body(defaults)
    }

    /// Existing users keep exactly what they had; new users start on the tabs they give.
    @Test func migratesTheSetting() {
        scratch { d in
            // Never turned AI apps on: the tabs you give them, and kept so on the first turn-on.
            #expect(AIAppsUse.read(d) == .givenTabs)
            AIAppsUse.settleBeforeFirstTurnOn(d)
            d.set(true, forKey: AIAppsUse.accessKey)
            #expect(AIAppsUse.read(d) == .givenTabs)
        }
        scratch { d in
            // Had AI apps on, background off: all your tabs, as before.
            d.set(true, forKey: AIAppsUse.accessKey)
            d.set(false, forKey: AIAppsUse.backgroundKey)
            #expect(AIAppsUse.read(d) == .allTabs)
            AIAppsUse.settleBeforeFirstTurnOn(d)
            #expect(AIAppsUse.read(d) == .allTabs)
        }
        scratch { d in
            // Turned on once and off again, never background: still all your tabs.
            d.set(false, forKey: AIAppsUse.accessKey)
            #expect(AIAppsUse.read(d) == .allTabs)
        }
        scratch { d in
            // Background on: their own window, and --headless keeps reading the same key.
            d.set(true, forKey: AIAppsUse.accessKey)
            d.set(true, forKey: AIAppsUse.backgroundKey)
            #expect(AIAppsUse.read(d) == .ownWindow)
            AIAppsUse.write(.givenTabs, to: d)
            #expect(!d.bool(forKey: AIAppsUse.backgroundKey) && AIAppsUse.read(d) == .givenTabs)
            AIAppsUse.write(.ownWindow, to: d)
            #expect(d.bool(forKey: AIAppsUse.backgroundKey) && AIAppsUse.read(d) == .ownWindow)
            // Back from the background, the last of the other two.
            d.set(false, forKey: AIAppsUse.backgroundKey)
            #expect(AIAppsUse.read(d) == .givenTabs)
        }
    }

    /// request_sign_in only in the background; release_tab only with tabs you give them.
    @Test func eachChoiceListsItsTools() {
        func names(_ use: AIAppsUse) -> [String] { MCPTools.definitions(for: use).compactMap { $0["name"]?.string } }
        #expect(names(.allTabs) == MCPTools.names)
        // No one is there to allow an upload in their own window.
        #expect(names(.ownWindow) == MCPTools.names.filter { $0 != "upload_file" } + ["request_sign_in"])
        #expect(names(.givenTabs) == MCPTools.names + ["release_tab"])
        #expect(!names(.allTabs).contains("request_sign_in") && !names(.givenTabs).contains("request_sign_in"))
        // With tabs you give them, no tool says it falls back on the tab in front.
        for tool in MCPTools.definitions(for: .givenTabs) {
            #expect(tool["inputSchema"]?["properties"]?["id"]?["description"]?.string?.contains("tab in front") != true)
        }
        #expect(try! MCPCommand.parse("release_tab", ["id": 4]).get() == .releaseTab(4))
        #expect(try! MCPCommand.parse("request_sign_in", ["site": "github.com", "reason": "Read the issue"]).get() == .requestSignIn(site: "github.com", reason: "Read the issue"))
        if case .success = MCPCommand.parse("request_sign_in", [:]) { Issue.record("a site is needed") }
    }
}

/// Only tabs you give them (#607): the one gate (`MCPBrowser.locate`, `tabs(of:)`) and the grants.
@MainActor
@Suite(.serialized)
struct GivenTabsTests {
    private let app = MCPClient(key: "shared-tabs-test", name: "Test App")

    /// A window the tools see, AI apps on with only tabs you give them, and everything put back after.
    private func withWindow(_ body: (BrowserWindowController, TabManager) async throws -> Void) async throws {
        let defaults = UserDefaults.standard
        let saved = [AIAppsUse.accessKey, AIAppsUse.backgroundKey, AIAppsUse.key].map { ($0, defaults.object(forKey: $0)) }
        defer {
            for (key, value) in saved { defaults.set(value, forKey: key) }
            MCPBrowser.testWindows = nil
            AgentControl.shared.reset()
        }
        defaults.set(true, forKey: AIAppsUse.accessKey)
        AIAppsUse.write(.givenTabs)
        AgentControl.shared.reset()
        AgentControl.shared.opens = AgentControl.OpenRate()
        let library = Library.shared
        let before = library.snapshot
        let hadAIApps = library.directory.headless != nil
        defer {
            // Restoring the spaces alone leaves the profile created by open_tab behind.
            if !hadAIApps, let id = library.directory.headless?.id, library.removeProfile(id) {
                library.finishedRemovingProfile(id)
            }
            library.restore(before)
        }
        let space = library.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let front = manager.newTab(url: URL(string: "https://front.example/"), spaceID: space, select: true)
        _ = front
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        MCPBrowser.testWindows = [controller]
        try await body(controller, manager)
    }

    private func id(_ tab: Tab) -> Int { Scripting.id(for: tab.id) }

    private func listed() -> [Int] { MCPBrowser.listTabs().compactMap { $0["id"]?.int } }

    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @Test func listsOnlyGivenAndOwn() async throws {
        try await withWindow { controller, manager in
            let mine = manager.newTab(url: URL(string: "https://mine.example/"), select: false)
            let given = manager.newTab(url: URL(string: "https://given.example/"), select: false)
            #expect(listed().isEmpty)
            #expect(AgentControl.shared.give(given, isPrivate: false))
            let opened = manager.newTab(url: URL(string: "https://opened.example/"), select: false)
            AgentControl.shared.noteOpened(opened)
            #expect(Set(listed()) == [id(given), id(opened)])
            #expect(!listed().contains(id(mine)))
            // The answer to list_tabs names nothing of the other tabs.
            let text = (await MCPBrowser.run(.listTabs, client: app)).content.compactMap { $0["text"]?.string }.joined()
            #expect(!text.contains("mine.example") && !text.contains("front.example") && text.contains("given.example"))
        }
    }

    /// Every tool, given an id of a tab you didn't give, answers as for a closed tab.
    @Test func everyToolRefusesOtherTabs() async throws {
        try await withWindow { controller, manager in
            let mine = manager.newTab(url: URL(string: "https://mine.example/"), select: false)
            let given = manager.newTab(url: URL(string: "https://given.example/"), select: false)
            AgentControl.shared.give(given, isPrivate: false)
            let other = id(mine)
            let url = URL(string: "https://elsewhere.example/")!
            let commands: [MCPCommand] = [
                .activate(other), .close(other), .navigate(other, url), .goBack(other), .goForward(other), .reload(other),
                .read(other, maxChars: 500), .links(other, max: 5), .screenshot(other),
                .snapshot(other, filter: .all, depth: nil, ref: nil, maxChars: 500), .click(other, .text("Buy")),
                .type(other, .selector("#q"), text: "x", clear: true, submit: false), .scroll(other, dy: 100, nil),
                .waitFor(other, .load, timeoutMs: 100), .pressKey(other, try MCPKeyPress.parse("Enter", modifiers: []).get(), nil),
                .releaseTab(other),
            ]
            for command in commands {
                let result = await MCPBrowser.run(command, client: app)
                #expect(result.isError, "\(command)")
                #expect(result.content.first?["text"]?.string == MCPSafety.noTab(other), "\(command)")
            }
            // The same as an id no tab has.
            let missing = 9_999_999
            #expect((await MCPBrowser.run(.read(missing, maxChars: 500), client: app)).content.first?["text"]?.string == MCPSafety.noTab(missing))
            #expect(!mine.isClosed && manager.selectedTab !== mine && mine.url == URL(string: "https://mine.example/"))
            #expect(!AgentControl.shared.isUsing(mine.id))
        }
    }

    @Test func noImplicitFrontTab() async throws {
        try await withWindow { controller, manager in
            if case .failure(let error) = MCPBrowser.locate(nil) { #expect(error.message == MCPSafety.noGivenTab) } else { Issue.record("none given") }
            let one = manager.newTab(url: URL(string: "https://one.example/"), select: false)
            AgentControl.shared.give(one, isPrivate: false)
            #expect((try? MCPBrowser.locate(nil).get())?.tab === one)
            let two = manager.newTab(url: URL(string: "https://two.example/"), select: false)
            AgentControl.shared.give(two, isPrivate: false)
            if case .failure(let error) = MCPBrowser.locate(nil) { #expect(error.message == MCPSafety.sayWhichTab) } else { Issue.record("two given") }
        }
    }

    /// With no window of yours, open_tab is refused rather than opening one in front of you.
    @Test func openTabNeedsAWindowOfYours() async throws {
        try await withWindow { controller, manager in
            MCPBrowser.testWindows = []
            let count = WindowManager.shared.controllers.count
            let result = await MCPBrowser.run(.openTab(URL(string: "http://127.0.0.1:9/")!, background: true), client: app)
            #expect(result.isError && result.content.first?["text"]?.string == MCPSafety.noWindowForTab)
            #expect(WindowManager.shared.controllers.count == count && AgentControl.shared.openedByApps.isEmpty)
        }
    }

    /// A tab list_tabs hides (one of Zigzag's own pages) isn't counted: with no id, the one listed tab is used.
    @Test func noIdCountsOnlyListedTabs() async throws {
        try await withWindow { controller, manager in
            let shown = manager.newTab(url: URL(string: "https://one.example/"), select: false)
            AgentControl.shared.give(shown, isPrivate: false)
            let hidden = manager.newTab(url: URL(string: "zigzag://settings"), select: false)
            AgentControl.shared.noteOpened(hidden)
            #expect(listed() == [id(shown)])
            #expect((try? MCPBrowser.locate(nil).get())?.tab === shown)
            AgentControl.shared.takeBack(shown.id)
            if case .failure(let error) = MCPBrowser.locate(nil) { #expect(error.message == MCPSafety.noGivenTab) } else { Issue.record("only a hidden one") }
        }
    }

    @Test func activateRefusedAndCloseOnlyOwn() async throws {
        try await withWindow { controller, manager in
            let given = manager.newTab(url: URL(string: "https://given.example/"), select: false)
            AgentControl.shared.give(given, isPrivate: false)
            let front = manager.selectedTab
            #expect((await MCPBrowser.run(.activate(id(given)), client: app)).content.first?["text"]?.string == MCPSafety.activateRefused)
            #expect(manager.selectedTab === front)
            #expect((await MCPBrowser.run(.close(id(given)), client: app)).content.first?["text"]?.string == MCPSafety.closeRefused)
            #expect(!given.isClosed)
            let opened = manager.newTab(url: URL(string: "https://opened.example/"), select: false)
            AgentControl.shared.noteOpened(opened)
            let closed = await MCPBrowser.run(.close(id(opened)), client: app)
            #expect(!closed.isError && opened.isClosed)
            #expect(!AgentControl.shared.isGiven(opened.id))
        }
    }

    @Test func releaseGivesBack() async throws {
        try await withWindow { controller, manager in
            let given = manager.newTab(url: URL(string: "https://given.example/"), select: false)
            AgentControl.shared.give(given, isPrivate: false)
            let released = await MCPBrowser.run(.releaseTab(id(given)), client: app)
            #expect(!released.isError && !given.isClosed)
            #expect(!AgentControl.shared.isGiven(given.id) && listed().isEmpty)
        }
    }

    @Test func openTabIsBackgroundAndGivenWithACap() async throws {
        try await withWindow { controller, manager in
            let front = manager.selectedTab
            // A port nothing listens on: refused at once, nothing fetched.
            let result = await MCPBrowser.run(.openTab(URL(string: "http://127.0.0.1:9/")!, background: false), client: app)
            #expect(!result.isError)
            #expect(manager.selectedTab === front)
            let opened = try #require(manager.allTabs.first { AgentControl.shared.isOpenedByApps($0.id) })
            #expect(listed() == [id(opened)])
            opened.close()
            for _ in 0..<MCPTools.openedCap { AgentControl.shared.noteOpened(Tab(url: nil, spaceID: Library.shared.spaces[0].id)) }
            let count = manager.allTabs.count
            let refused = await MCPBrowser.run(.openTab(URL(string: "http://127.0.0.1:9/")!, background: true), client: app)
            #expect(refused.content.first?["text"]?.string == MCPSafety.tooManyTabs && manager.allTabs.count == count)
        }
    }

    /// An app's own tab is in the AI Apps profile, never yours: none of your cookies, wherever it moves, and it
    /// doesn't come back after quitting or with Reopen Closed Tab.
    @Test func appTabsAreNotSignedInAsYou() async throws {
        try await withWindow { controller, manager in
            let yours = Profiles.shared.profile(forSpace: manager.currentSpaceID)
            let cookie = try #require(HTTPCookie(properties: [.name: "yours", .value: "secret", .domain: "127.0.0.1", .path: "/"]))
            await yours.store.httpCookieStore.setCookie(cookie)
            let result = await MCPBrowser.run(.openTab(URL(string: "http://127.0.0.1:9/")!, background: true), client: app)
            #expect(!result.isError)
            let opened = try #require(manager.allTabs.first { AgentControl.shared.isOpenedByApps($0.id) })
            #expect(opened.profile.isHeadless && opened.spaceID == manager.currentSpaceID)
            let store = try #require(opened.webView?.configuration.websiteDataStore)
            #expect(store !== yours.store)
            let cookies = await store.httpCookieStore.allCookies()
            #expect(!cookies.contains { $0.name == "yours" })
            opened.settleProfile()
            #expect(opened.profile.isHeadless)
            #expect(!WindowManager.savesTab(opened))
            let closedBefore = manager.closedTabCount
            manager.close(opened)
            #expect(manager.closedTabCount == closedBefore)
            await yours.store.httpCookieStore.deleteCookie(cookie)
        }
    }

    /// The AI Apps profile isn't deleted under a tab an app opened in your window; taken back or closed, it can be.
    @Test func theirProfileStaysWhileAnAppsTabIsOpen() async throws {
        try await withWindow { controller, manager in
            #expect(!(await MCPBrowser.run(.openTab(URL(string: "http://127.0.0.1:9/")!, background: true), client: app)).isError)
            let opened = try #require(manager.allTabs.first { AgentControl.shared.isOpenedByApps($0.id) })
            let theirs = opened.profile.id
            #expect(Profiles.shared.removalBlock(theirs) == .inUse)
            AgentControl.shared.takeBack(opened.id)
            #expect(Profiles.shared.removalBlock(theirs) == nil)
            AgentControl.shared.noteOpened(opened)
            #expect(Profiles.shared.removalBlock(theirs) == .inUse)
            manager.close(opened)
            #expect(Profiles.shared.removalBlock(theirs) == nil)
        }
    }

    /// A page with a link and a button that each open a new tab, the button's in a window of its own size.
    private func linksServer() throws -> LocalPageServer {
        try LocalPageServer { _, path in
            guard path == "/" else { return .html("<title>Next</title>") }
            return .html("""
            <title>Links</title><a id="link" href="/next" target="_blank">Next</a>
            <button id="window" onclick="window.open('/sized', '_blank', 'width=400,height=300')">Window</button>
            """)
        }
    }

    /// The tab an app's click on `selector` opens.
    private func opened(by selector: String, in tab: Tab, _ manager: TabManager) async throws -> Tab {
        let before = Set(manager.allTabs.map(\.id))
        let clicked = await MCPBrowser.run(.click(id(tab), .selector(selector)), client: app)
        #expect(!clicked.isError && clicked.structured?["new_tab"] == nil, "\(selector)")
        try #require(await until { manager.allTabs.count > before.count }, "\(selector)")
        return try #require(manager.allTabs.first { !before.contains($0.id) })
    }

    /// What an app's own tab opens is the app's: behind what you're on, never a window over it, and never as you.
    @Test func anAppsClickInItsOwnTabOpensOneOfItsOwn() async throws {
        let server = try linksServer()
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager in
            let front = manager.selectedTab, popups = PopupWindowController.all.count
            #expect(!(await MCPBrowser.run(.openTab(base, background: true), client: app)).isError)
            let own = try #require(manager.allTabs.first { AgentControl.shared.isOpenedByApps($0.id) })
            for selector in ["#link", "#window"] {
                let child = try await opened(by: selector, in: own, manager)
                #expect(manager.selectedTab === front && PopupWindowController.all.count == popups, "\(selector)")
                #expect(AgentControl.shared.isOpenedByApps(child.id), "\(selector)")
                // Any change in the library settles every tab's profile: it stays, with the page it has.
                let page = try #require(child.webView)
                child.settleProfile()
                #expect(child.keepsToAIApps && child.profile.isHeadless && child.webView === page, "\(selector)")
            }
            // ⌘↩ on a link asks for the tab without WebKit's own configuration.
            let before = Set(manager.allTabs.map(\.id))
            AgentControl.shared.began(.pressing, on: own, by: app)
            controller.tab(own, openURL: base.appendingPathComponent("next"), disposition: .foregroundTab)
            AgentControl.shared.ended(on: own.id)
            let child = try #require(manager.allTabs.first { !before.contains($0.id) })
            #expect(manager.selectedTab === front && child.profile.isHeadless && AgentControl.shared.isOpenedByApps(child.id))
        }
    }

    @Test func anAppsClickPastTheLimitOpensNothing() async throws {
        let server = try linksServer()
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager in
            #expect(!(await MCPBrowser.run(.openTab(base, background: true), client: app)).isError)
            let own = try #require(manager.allTabs.first { AgentControl.shared.isOpenedByApps($0.id) })
            for _ in 1..<MCPTools.openedCap { AgentControl.shared.noteOpened(Tab(url: nil, spaceID: Library.shared.spaces[0].id)) }
            let count = manager.allTabs.count, popups = PopupWindowController.all.count
            let clicked = await MCPBrowser.run(.click(id(own), .selector("#window")), client: app)
            #expect(clicked.structured?["new_tab"]?.string == MCPSafety.tooManyTabs)
            #expect(manager.allTabs.count == count && PopupWindowController.all.count == popups)
        }
    }

    /// From a tab you gave, the new one is yours: behind what you're on, and not given with it.
    @Test func anAppsClickInATabYouGaveOpensBehindYou() async throws {
        let server = try linksServer()
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager in
            let front = manager.selectedTab, popups = PopupWindowController.all.count
            let given = manager.newTab(url: base, select: false)
            AgentControl.shared.give(given, isPrivate: false)
            for selector in ["#link", "#window"] {
                let child = try await opened(by: selector, in: given, manager)
                #expect(manager.selectedTab === front && PopupWindowController.all.count == popups, "\(selector)")
                #expect(child.profile === given.profile && !child.keepsToAIApps && !AgentControl.shared.isGiven(child.id), "\(selector)")
            }
            // With the sidebar hidden, its row slides out to say so.
            controller.root.sidebarVisible = false
            AgentControl.shared.began(.clicking(nil), on: given, by: app)
            defer { AgentControl.shared.ended(on: given.id) }
            _ = try await given.webView?.evaluateJavaScript("document.getElementById('window').click(); 1")
            #expect(await until { controller.newTabNote.isShowing })
        }
    }

    /// A plain link to a site that always opens in another space, and one that leaves a pinned page's site.
    @Test func anAppsClickNeverTakesYouElsewhere() async throws {
        try await withWindow { controller, manager in
            let front = manager.selectedTab, here = manager.currentSpaceID
            let given = manager.newTab(url: URL(string: "https://given.example/"), select: false)
            AgentControl.shared.give(given, isPrivate: false)
            let other = Library.shared.addSpace().id
            Library.shared.saveRoute(SiteRoutes.Route(site: "routed.example", spaceID: other))
            controller.commandBar.show(mode: .newTab)
            AgentControl.shared.began(.clicking(nil), on: given, by: app)
            defer { AgentControl.shared.ended(on: given.id) }
            let routed = try #require(URL(string: "https://routed.example/"))
            #expect(controller.tab(given, routesLink: routed, arrival: .linkClick, inBackground: false))
            #expect(manager.tabs(in: other).contains { $0.url == routed })
            #expect(manager.currentSpaceID == here && manager.selectedTab === front)
            let count = manager.tabs(in: here).count
            controller.tab(given, openURL: try #require(URL(string: "https://elsewhere.example/")), disposition: .foregroundTab)
            #expect(manager.tabs(in: here).count == count + 1 && manager.selectedTab === front)
            // What you were typing in the command bar stays; a link you open behind closes it, as always.
            #expect(controller.commandBar.isVisible)
            PageInput.notePress(in: try #require(given.webView))
            #expect(controller.tab(given, routesLink: routed.appendingPathComponent("two"), arrival: .linkNewTab, inBackground: true))
            #expect(!controller.commandBar.isVisible)
        }
    }

    /// A page that opens a window by itself once told to, as one does too long after a click for WebKit to count it.
    private func lateServer() throws -> LocalPageServer {
        try LocalPageServer { _, path in
            guard path == "/" else { return .html("<title>Next</title>") }
            return .html("""
            <title>Late</title><script>
            setInterval(() => { if (window.opensNow) { window.opensNow = false; window.open('/next', '_blank', window.itsSize) } }, 50)
            </script>
            """)
        }
    }

    private func opensWindow(_ tab: Tab, sized: Bool = false) async throws {
        let webView = try #require(tab.webView)
        _ = try await webView.evaluateJavaScript("window.itsSize = '\(sized ? "width=400,height=300" : "")'; window.opensNow = true; 1")
    }

    /// The question is the page's and the answer yours, even while an app works there: what you pick comes in front.
    @Test func yourAnswerToAPagesQuestionIsYours() async throws {
        let server = try lateServer()
        let base = try await server.start()
        defer { server.stop() }
        let origin = try #require(SiteOrigin.of(base))
        try await withWindow { controller, manager in
            let given = manager.newTab(url: base)
            AgentControl.shared.give(given, isPrivate: false)
            #expect(!(await MCPBrowser.run(.openTab(base, background: true), client: app)).isError)
            let own = try #require(manager.allTabs.first { AgentControl.shared.isOpenedByApps($0.id) })
            for tab in [given, own] {
                manager.select(tab)
                try #require(await until { tab.webView?.title == "Late" })
                PopupNotice.forgetAnswers(origin: origin)
                AgentControl.shared.began(.clicking(nil), on: tab, by: app)
                defer { AgentControl.shared.ended(on: tab.id) }
                try await opensWindow(tab)
                #expect(await until { PermissionPrompt.isShowing(in: controller) })
                #expect(AgentControl.shared.opensBehind(tab))
                // The card takes no answer in its first half second.
                #expect(await until {
                    PermissionPrompt.debugAnswer(PermissionAnswer(action: "newTab", remember: false), in: controller)
                    return manager.selectedTab !== tab
                })
                let child = try #require(manager.selectedTab)
                #expect(child.opener === tab && !AgentControl.shared.isGiven(child.id))
                // From the app's own tab, still never as you.
                #expect(child.profile === tab.profile && child.keepsToAIApps == tab.keepsToAIApps)
            }
        }
    }

    /// Zigzag Mini kept for the page or the site is no reason for a window over you.
    @Test func anAppsLateWindowOpensBehindWhateverIsKept() async throws {
        let server = try lateServer()
        let base = try await server.start()
        defer { server.stop() }
        let origin = try #require(SiteOrigin.of(base))
        try await withWindow { controller, manager in
            let given = manager.newTab(url: base)
            AgentControl.shared.give(given, isPrivate: false)
            try #require(await until { given.webView?.title == "Late" })
            let popups = PopupWindowController.all.count, profile = given.profile.id
            defer { SitePermissions.remember(nil, subject: PermissionSubject.popups, origin: origin, profile: profile) }
            for keptForSite in [false, true] {
                PopupNotice.forgetAnswers(origin: origin)
                PopupNotice.remember(PermissionAnswer(action: "mini", remember: keptForSite), url: base.appendingPathComponent("next"), key: origin,
                                     tab: given, isPrivate: false, profile: profile)
                #expect((PopupNotice.storedAction(origin: origin, profile: profile) == "mini") == keptForSite)
                AgentControl.shared.began(.clicking(nil), on: given, by: app)
                defer { AgentControl.shared.ended(on: given.id) }
                let count = manager.allTabs.count
                try await opensWindow(given, sized: true)
                #expect(await until { manager.allTabs.count > count || PopupWindowController.all.count > popups })
                #expect(manager.allTabs.count == count + 1 && PopupWindowController.all.count == popups, "\(keptForSite)")
                #expect(manager.selectedTab === given, "\(keptForSite)")
            }
        }
    }

    /// Yours is the last click there, or the app isn't acting: what opens is yours to see.
    @Test func yourOwnClickOpensAsAlways() async throws {
        try await withWindow { controller, manager in
            let given = manager.newTab(url: URL(string: "https://given.example/"), select: false)
            AgentControl.shared.give(given, isPrivate: false)
            let webView = try #require(given.webView)
            let control = AgentControl.shared
            control.began(.reading, on: given, by: app)
            #expect(!control.opensBehind(given))
            control.ended(on: given.id)
            PageInput.note(in: webView, at: ProcessInfo.processInfo.systemUptime - 1)
            control.began(.clicking(nil), on: given, by: app)
            #expect(control.opensBehind(given))
            // A page may open its tab a moment after the click.
            control.ended(on: given.id)
            #expect(control.opensBehind(given))
            PageInput.note(in: webView)
            #expect(!control.opensBehind(given))
            controller.tab(given, openURL: try #require(URL(string: "https://elsewhere.example/")), disposition: .foregroundTab)
            #expect(manager.selectedTab?.url?.host() == "elsewhere.example")
            // Opened by the page for your click in an app's own tab: in front, and still not as you.
            let own = manager.newTab(url: nil, select: false)
            own.keepsToAIApps = true
            let page = own.ensureWebView()
            let child = manager.newTab(url: nil, configuration: page.configuration, opener: own)
            #expect(manager.selectedTab === child && child.keepsToAIApps && child.profile.isHeadless)
            #expect(!AgentControl.shared.isOpenedByApps(child.id))
            // All Your Tabs: apps' tabs open as they always have there.
            PageInput.forget(in: webView)
            control.began(.clicking(nil), on: given, by: app)
            #expect(control.opensBehind(given))
            AIAppsUse.write(.allTabs)
            #expect(!control.opensBehind(given))
        }
    }

    /// A middle click and ⌘↩ press a link too, though neither lets a page open a pop-up.
    @Test func everyPressOfYoursIsYours() async throws {
        try await withWindow { controller, manager in
            let given = manager.newTab(url: URL(string: "https://given.example/"))
            AgentControl.shared.give(given, isPrivate: false)
            let window = try #require(controller.window), page = try #require(given.webView), control = AgentControl.shared
            try #require(await until { page.window === window && !page.bounds.isEmpty })
            window.makeFirstResponder(page)
            let now = ProcessInfo.processInfo.systemUptime
            let middle = page.convert(NSPoint(x: page.bounds.midX, y: page.bounds.midY), to: nil)
            let click = try #require(NSEvent.mouseEvent(with: .otherMouseUp, location: middle, modifierFlags: [], timestamp: now,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
            let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: now,
                                                    windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
                                                    isARepeat: false, keyCode: 36))
            for press in [click, key] {
                PageInput.notePress(in: page, at: now - 1)
                control.began(.clicking(nil), on: given, by: app)
                #expect(control.opensBehind(given))
                PopupNotice.noteInput(press)
                #expect(!control.opensBehind(given), "\(press.type.rawValue)")
                #expect(PageInput.since(in: page) == nil)
                control.ended(on: given.id)
            }
        }
    }

    /// A pop-up's page and one in Zigzag Mini name no tab theirs came from: the profile WebKit made it in decides.
    @Test func aPagesTabStaysOnTheAIAppsProfile() async throws {
        try await withWindow { controller, manager in
            let yours = try #require(manager.selectedTab?.webView), here = manager.currentSpaceID
            let own = manager.newTab(url: nil, select: false)
            own.keepsToAIApps = true
            let page = own.ensureWebView()
            let child = manager.newTab(url: nil, configuration: page.configuration)
            let mini = Tab(url: nil, spaceID: here, configuration: page.configuration)
            defer { mini.close() }
            for tab in [child, mini] {
                // As after any change in the library.
                tab.settleProfile()
                #expect(tab.spaceID == here && tab.keepsToAIApps && tab.profile.isHeadless)
            }
            #expect(!manager.newTab(url: nil, configuration: yours.configuration).keepsToAIApps)
        }
    }

    /// At most 10 new tabs a minute for all apps together, on top of 10 open at once.
    @Test func newTabsPerMinute() async throws {
        var rate = AgentControl.OpenRate()
        let now = Date()
        for i in 0..<MCPTools.opensPerMinute {
            let opened = rate.open(now: now.addingTimeInterval(Double(i)))
            #expect(opened)
        }
        let eleventh = rate.open(now: now.addingTimeInterval(30))
        #expect(!eleventh)
        let later = rate.open(now: now.addingTimeInterval(61))
        #expect(later)
        try await withWindow { controller, manager in
            for _ in 0..<MCPTools.opensPerMinute { _ = AgentControl.shared.opens.open(now: Date()) }
            let count = manager.allTabs.count
            let refused = await MCPBrowser.run(.openTab(URL(string: "http://127.0.0.1:9/")!, background: true), client: app)
            #expect(refused.content.first?["text"]?.string == MCPSafety.tooManyNewTabs && manager.allTabs.count == count)
        }
    }

    /// The bar over a given tab in front: Take Back alone while idle, beside Stop while an app uses it.
    @Test func theBarSaysSoWithTakeBack() async throws {
        try await withWindow { controller, manager in
            let front = try #require(manager.selectedTab)
            AgentControl.shared.give(front, isPrivate: false)
            AgentControl.shared.refresh(controller)
            #expect(AgentControl.shared.debugBannerLines == [AgentControl.givenLine])
            #expect(AgentControl.shared.debugBannerButtons == [AgentControl.takeBackTitle])
            AgentControl.shared.touch(front, by: app)
            // The test window isn't one WindowManager keeps, so its bar is brought up by hand.
            AgentControl.shared.refresh(controller)
            #expect(AgentControl.shared.debugBannerLines == [AgentControl.line(for: "Test App")])
            #expect(AgentControl.shared.debugBannerButtons.first == AgentControl.takeBackTitle && AgentControl.shared.debugBannerButtons.count == 2)
            AgentControl.shared.takeBack(front.id)
            #expect(AgentControl.shared.debugBannerLines.isEmpty)
        }
    }

    /// Take Back while a tool runs: the call stops before it acts again, as after Stop.
    @Test func takeBackStopsAnInFlightTool() {
        let control = AgentControl()
        let tab = Tab(url: URL(string: "https://given.example/"), spaceID: Library.shared.spaces[0].id)
        let other = Tab(url: URL(string: "https://other.example/"), spaceID: Library.shared.spaces[0].id)
        control.give(tab, isPrivate: false)
        control.give(other, isPrivate: false)
        control.touch(tab, by: app)
        let began = control.generation(of: tab.id), elsewhere = control.generation(of: other.id)
        control.takeBack(tab.id)
        #expect(control.stopped(since: began, on: tab.id))
        #expect(!control.isGiven(tab.id) && !control.isUsing(tab.id))
        // Given again, what ran before the tab was taken back is still stopped.
        control.give(tab, isPrivate: false)
        #expect(control.stopped(since: began, on: tab.id))
        #expect(!control.stopped(since: elsewhere, on: other.id))
        control.takeBackAll()
        #expect(control.stopped(since: elsewhere, on: other.id))
    }

    /// The page's own question blocks it while an app clicks, types, scrolls or presses a key there, and the tab is taken
    /// back before it's answered: nothing is done in the page after, not even the focus moved for the key.
    @Test func takenBackWhileThePageIsBlockedDoesNothing() async throws {
        let server = try LocalPageServer { _, _ in
            .html("""
            <title>Order</title><button id="buy" onclick="document.title = 'Bought'">Buy</button>
            <input id="name"><div style="height: 3000px"></div>
            """)
        }
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager in
            let tab = manager.newTab(url: base, select: false)
            let page = tab.ensureWebView()
            try #require(await until { !page.isLoading && page.title == "Order" })
            defer { PageDialogSheet.debugConfirm() }
            let commands: [MCPCommand] = [
                .click(id(tab), .selector("#buy")), .click(id(tab), .text("Buy")),
                .type(id(tab), .selector("#name"), text: "x", clear: true, submit: false), .scroll(id(tab), dy: 500, nil),
                .pressKey(id(tab), try MCPKeyPress.parse("Enter", modifiers: []).get(), .selector("#name")),
            ]
            for command in commands {
                AgentControl.shared.give(tab, isPrivate: false)
                page.evaluateJavaScript("confirm('Go on?')", completionHandler: nil)
                try #require(await until { PageDialogSheet.isUp(on: page) }, "\(command)")
                let call = Task { await MCPBrowser.run(command, client: app) }
                try #require(await until { AgentControl.shared.isWorking(tab.id) }, "\(command)")
                // What it sends the page is on its way.
                try await Task.sleep(for: .milliseconds(150))
                AgentControl.shared.takeBack(tab.id)
                PageDialogSheet.debugConfirm()
                let result = await call.value
                #expect(result.isError && result.content.first?["text"]?.string == MCPSafety.message(.notGiven), "\(command)")
                let state = try await page.evaluateJavaScript("[document.title, document.querySelector('#name').value, window.scrollY, document.activeElement.tagName].join('|')") as? String
                #expect(state == "Order||0|BODY", "\(command)")
            }
            // Not taken back, the same click goes through once the page is free.
            AgentControl.shared.give(tab, isPrivate: false)
            page.evaluateJavaScript("confirm('Go on?')", completionHandler: nil)
            try #require(await until { PageDialogSheet.isUp(on: page) })
            let call = Task { await MCPBrowser.run(.click(id(tab), .text("Buy")), client: app) }
            try #require(await until { AgentControl.shared.isWorking(tab.id) })
            PageDialogSheet.debugConfirm()
            let clicked = await call.value
            #expect(!clicked.isError && page.title == "Bought")
        }
    }

    /// A call given up on after its time does nothing in the page later, so an app that tries again doesn't act twice.
    @Test func aToolGivenUpNeverActsLater() async throws {
        let server = try LocalPageServer { _, _ in
            .html("<title>Order</title><button id=\"buy\" onclick=\"document.title = 'Bought'\">Buy</button>")
        }
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager in
            let tab = manager.newTab(url: base, select: false)
            AgentControl.shared.give(tab, isPrivate: false)
            let page = tab.ensureWebView()
            try #require(await until { !page.isLoading && page.title == "Order" })
            defer { PageDialogSheet.debugConfirm() }
            page.evaluateJavaScript("confirm('Go on?')", completionHandler: nil)
            try #require(await until { PageDialogSheet.isUp(on: page) })
            let click = MCPCommand.click(id(tab), .selector("#buy")), client = app
            let result = await MCPEndpoint.withTimeout(0.3) { await MCPBrowser.run(click, client: client) }
            #expect(result == nil)
            PageDialogSheet.debugConfirm()
            try #require(await until { AgentControl.shared.activity[tab.id]?.running == 0 })
            #expect(try await page.evaluateJavaScript("document.title") as? String == "Order")
        }
    }

    /// A tab on Zigzag's error page: nothing on it can be used, and it can be sent to another address, as the refusal says.
    @Test func anErrorPageCanBeLeftForAnotherAddress() async throws {
        let server = try LocalPageServer { _, _ in .html("<title>Works</title>") }
        let base = try await server.start()
        defer { server.stop() }
        let closed = try NWListenerPort.free()
        try await withWindow { controller, manager in
            let tab = manager.newTab(url: URL(string: "http://127.0.0.1:\(closed)/"), select: false)
            AgentControl.shared.give(tab, isPrivate: false)
            let page = tab.ensureWebView()
            try #require(await until { tab.showsErrorPage && !page.isLoading })
            for command: MCPCommand in [.click(id(tab), .text("Try Again")), .read(id(tab), maxChars: 500)] {
                let refused = await MCPBrowser.run(command, client: app)
                #expect(refused.content.first?["text"]?.string == MCPSafety.message(.errorPage), "\(command)")
            }
            let gone = await MCPBrowser.run(.navigate(id(tab), base), client: app)
            #expect(!gone.isError && !tab.showsErrorPage)
            #expect(await until { page.title == "Works" })
        }
    }

    /// go_back and go_forward on a tab that sleeps, or one restored and not opened yet: woken, it goes there.
    @Test func goingBackWakesASleepingTab() async throws {
        let server = try LocalPageServer { _, path in .html("<title>\(path)</title>") }
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager in
            let tab = manager.newTab(url: base.appendingPathComponent("a"), select: false)
            AgentControl.shared.give(tab, isPrivate: false)
            try #require(await until { tab.webView?.title == "/a" && !tab.isLoading })
            tab.load(base.appendingPathComponent("b"))
            try #require(await until { tab.webView?.title == "/b" && !tab.isLoading })
            tab.debugSleepNow()
            let kept = try #require(tab.interactionStateForSaving)
            let back = await MCPBrowser.run(.goBack(id(tab)), client: app)
            #expect(!back.isError && tab.webView?.url?.path == "/a")
            tab.debugSleepNow()
            let forward = await MCPBrowser.run(.goForward(id(tab)), client: app)
            #expect(!forward.isError && tab.webView?.url?.path == "/b")

            let space = manager.currentSpaceID
            let restored = Tab(url: base.appendingPathComponent("b"), spaceID: space, interactionState: kept)
            let fresh = Tab(url: base.appendingPathComponent("c"), spaceID: space)
            manager.adopt([restored, fresh], in: space)
            AgentControl.shared.give(restored, isPrivate: false)
            let gone = await MCPBrowser.run(.goBack(id(restored)), client: app)
            #expect(!gone.isError && restored.webView?.url?.path == "/a")

            // One with nothing behind it is told so, and isn't woken for it.
            AgentControl.shared.give(fresh, isPrivate: false)
            let refused = await MCPBrowser.run(.goBack(id(fresh)), client: app)
            #expect(refused.isError && fresh.webView == nil)
        }
    }

    /// Take Back is for that tab only: a tool waiting in another one goes on.
    @Test func takingOneTabBackLeavesTheOthers() async throws {
        let server = try LocalPageServer { _, _ in .html("<title>Page</title><p>Not yet</p>") }
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager in
            let first = manager.newTab(url: base, select: false), second = manager.newTab(url: base, select: false)
            let page = second.ensureWebView()
            try #require(await until { !page.isLoading && page.title == "Page" })
            AgentControl.shared.give(first, isPrivate: false)
            AgentControl.shared.give(second, isPrivate: false)
            let wait = Task { await MCPBrowser.run(.waitFor(id(second), .text("Ready"), timeoutMs: 10_000), client: app) }
            try #require(await until { MCPWait.count == 1 })
            AgentControl.shared.takeBack(first.id)
            // A wait looks a few times a second whether it may go on.
            try await Task.sleep(for: .milliseconds(400))
            #expect(MCPWait.count == 1)
            page.evaluateJavaScript("document.querySelector('p').textContent = 'Ready'", completionHandler: nil)
            let found = await wait.value
            #expect(!found.isError && found.structured?["matched"]?.string == "text")
            // Taken back itself, it ends, given again or not.
            let ending = Task { await MCPBrowser.run(.waitFor(id(second), .text("Never"), timeoutMs: 10_000), client: app) }
            try #require(await until { MCPWait.count == 1 })
            AgentControl.shared.takeBack(second.id)
            AgentControl.shared.give(second, isPrivate: false)
            let ended = await ending.value
            #expect(ended.isError && ended.content.first?["text"]?.string == MCPSafety.message(.stopped))
        }
    }

    /// Grants end on closing the tab, Stop, another choice, Reset Key (`reset`) and quitting (never saved).
    @Test func grantEnds() async throws {
        let space = Library.shared.spaces[0].id
        let control = AgentControl()
        let a = Tab(url: URL(string: "https://a.example/"), spaceID: space)
        control.give(a, isPrivate: false)
        control.touch(a, by: app)
        control.stop(a.id)
        #expect(!control.isGiven(a.id))
        control.give(a, isPrivate: false)
        control.reset()
        #expect(!control.isGiven(a.id))
        // A fresh start (a relaunch) has none, and nothing about them is kept in the settings.
        control.give(a, isPrivate: false)
        #expect(AgentControl().given.isEmpty)
        let kept = UserDefaults.standard.dictionaryRepresentation().description
        #expect(!kept.contains(a.id.uuidString))
        try await withWindow { controller, manager in
            let tab = manager.newTab(url: URL(string: "https://closing.example/"), select: false)
            AgentControl.shared.give(tab, isPrivate: false)
            manager.close(tab)
            #expect(!AgentControl.shared.isGiven(tab.id))
            let other = manager.newTab(url: URL(string: "https://other.example/"), select: false)
            AgentControl.shared.give(other, isPrivate: false)
            AIAppsSetting.use = .allTabs
            #expect(!AgentControl.shared.isGiven(other.id))
        }
    }

    /// Private windows, Zigzag's own pages and their profile's tabs are never given; the menu doesn't offer it.
    @Test func privateAndOwnPagesCantBeGiven() async throws {
        let space = Library.shared.spaces[0].id
        #expect(!AgentControl.canGive(Tab(url: URL(string: "https://a.example/"), spaceID: space), isPrivate: true))
        #expect(!AgentControl.canGive(Tab(url: URL(string: "zigzag:settings"), spaceID: space), isPrivate: false))
        #expect(!AgentControl.canGive(Tab(url: nil, spaceID: space), isPrivate: false))
        #expect(AgentControl.canGive(Tab(url: URL(string: "https://a.example/"), spaceID: space), isPrivate: false))
        let control = AgentControl()
        #expect(!control.give(Tab(url: URL(string: "https://a.example/"), spaceID: space), isPrivate: true))
        #expect(control.given.isEmpty)
        try await withWindow { controller, manager in
            let page = manager.newTab(url: URL(string: "https://page.example/"), select: false)
            let own = manager.newTab(url: URL(string: "zigzag:settings"), select: false)
            @MainActor func titles(_ tab: Tab) -> [String] { SidebarMenus.itemMenu(for: .tab((tab).id), controller: controller).items.map(\.title) }
            #expect(titles(page).contains(GivenTabsWords.give))
            #expect(!titles(own).contains(GivenTabsWords.give))
            AgentControl.shared.give(page, isPrivate: false)
            #expect(titles(page).contains(GivenTabsWords.takeBack) && !titles(page).contains(GivenTabsWords.give))
            // All your tabs: nothing to give.
            AIAppsUse.write(.allTabs)
            #expect(!titles(page).contains(GivenTabsWords.give))
        }
    }

    /// Taken back while a tool waits for a load: the answer says nothing of where the tab went.
    @Test func takenBackDuringAWaitTellsNothing() async throws {
        let server = try SlowServer()
        let base = try await server.start()
        defer { server.stop() }
        try await withWindow { controller, manager in
            let given = manager.newTab(url: URL(string: "https://given.example/"), select: false)
            AgentControl.shared.give(given, isPrivate: false)
            let call = Task { await MCPBrowser.run(.navigate(id(given), base.appendingPathComponent("after")), client: app) }
            // The page is asked for and held, so the tool is waiting on its load.
            try #require(await until { server.requests.contains("/after") })
            AgentControl.shared.takeBack(given.id)
            server.release()
            let result = await call.value
            let text = result.content.compactMap { $0["text"]?.string }.joined() + (result.structured?.text ?? "")
            #expect(result.isError)
            #expect(!text.contains("127.0.0.1") && !text.contains("given.example") && !text.contains("Later"))
            // A tab the app opened, taken back while it loads.
            let opening = Task { await MCPBrowser.run(.openTab(base.appendingPathComponent("opened"), background: true), client: app) }
            try #require(await until { server.requests.contains("/opened") })
            AgentControl.shared.takeBackAll()
            server.release()
            let opened = await opening.value
            #expect(opened.isError)
            let openedText = opened.content.compactMap { $0["text"]?.string }.joined()
            #expect(!openedText.contains("127.0.0.1"))
        }
    }
}

/// With all your tabs, apps see only websites: never a file, a viewer showing one, or Zigzag's own pages.
@MainActor
@Suite(.serialized)
struct ListedTabsTests {
    private let app = MCPClient(key: "listed-tabs-test", name: "Test App")

    @Test func onlyWebPagesAreListed() async throws {
        let defaults = UserDefaults.standard
        let saved = [AIAppsUse.accessKey, AIAppsUse.backgroundKey, AIAppsUse.key].map { ($0, defaults.object(forKey: $0)) }
        defer {
            for (key, value) in saved { defaults.set(value, forKey: key) }
            MCPBrowser.testWindows = nil
            AgentControl.shared.reset()
        }
        defaults.set(true, forKey: AIAppsUse.accessKey)
        AIAppsUse.write(.allTabs)
        AgentControl.shared.reset()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        // Never created: only their addresses matter.
        let folder = URL(fileURLWithPath: home).appendingPathComponent("ListedTabsTest-\(UUID().uuidString)")
        let web = manager.newTab(url: URL(string: "https://web.example/"), spaceID: space, select: true)
        let markdown = manager.newTab(url: FilePage.address(for: folder.appendingPathComponent("Notes.md")), select: false)
        let pdf = manager.newTab(url: folder.appendingPathComponent("Report.pdf"), select: false)
        let settings = manager.newTab(url: URL(string: "zigzag://settings"), select: false)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        MCPBrowser.testWindows = [controller]
        @MainActor func said(_ result: MCPToolResult) -> String {
            result.content.compactMap { $0["text"]?.string }.joined() + (result.structured?.text ?? "")
        }
        #expect(MCPBrowser.listTabs().compactMap { $0["id"]?.int } == [Scripting.id(for: web.id)])
        var answers = [said(await MCPBrowser.run(.listTabs, client: app))]
        for tab in [markdown, pdf, settings] {
            let id = Scripting.id(for: tab.id)
            for command: MCPCommand in [.read(id, maxChars: 500), .activate(id), .close(id), .releaseTab(id)] {
                let result = await MCPBrowser.run(command, client: app)
                #expect(result.isError, "\(command)")
                answers.append(said(result))
            }
        }
        for answer in answers {
            #expect(!answer.contains("file://") && !answer.contains(home) && !answer.contains("Notes.md") && !answer.contains("Report.pdf"), "\(answer)")
        }
        #expect(answers[0].contains("web.example"))
        #expect(!markdown.isClosed && !pdf.isClosed && !settings.isClosed)
    }
}

/// request_sign_in (#607): what may be asked, how often, and that only that site's cookies move, never their values.
@MainActor
@Suite(.serialized)
struct SignInGrantTests {
    @Test func refusedWithoutACard() {
        for asked in ["com", "co.uk", "github.io", "127.0.0.1", "localhost", "app.localhost", "[::1]", "file:///etc/hosts",
                      "javascript:alert(1)", "ftp://example.com", "https://user:pw@example.com", "", "two words.com"] {
            if case .success(let site) = SignInRequest.site(from: asked) { Issue.record("\(asked) gave \(site)") }
        }
        #expect(SignInRequest.site(from: "zigzag:settings") == .failure(.ownPage))
        #expect(SignInRequest.site(from: "co.uk") == .failure(.publicSuffix))
        #expect(SignInRequest.site(from: "https://gist.github.com/x?y") == .success("github.com"))
        #expect(SignInRequest.site(from: "GitHub.com/settings") == .success("github.com"))
        #expect(SignInRequest.site(from: "news.bbc.co.uk") == .success("bbc.co.uk"))
        // Someone's own site on a shared suffix is theirs alone.
        #expect(SignInRequest.site(from: "alice.github.io") == .success("alice.github.io"))
    }

    @Test func coversTheSiteAndItsSubdomainsOnly() {
        #expect(SignInRequest.covers(domain: ".github.com", site: "github.com"))
        #expect(SignInRequest.covers(domain: "gist.github.com", site: "github.com"))
        #expect(!SignInRequest.covers(domain: "githubusercontent.com", site: "github.com"))
        #expect(!SignInRequest.covers(domain: "notgithub.com", site: "github.com"))
        #expect(!SignInRequest.covers(domain: "github.com.evil.example", site: "github.com"))
    }

    @Test func onePendingCard() {
        var limits = SignInLimits()
        let now = Date()
        #expect(limits.check(client: "a", site: "github.com", now: now) == .ask)
        #expect(limits.check(client: "a", site: "github.com", now: now) == .sameCard)
        #expect(limits.check(client: "a", site: "google.com", now: now) == .otherCard)
        // Another app has its own card.
        #expect(limits.check(client: "b", site: "google.com", now: now) == .ask)
        limits.answered(client: "a", site: "github.com", allowed: true, now: now)
        #expect(limits.check(client: "a", site: "google.com", now: now) == .ask)
    }

    @Test func cooldownAfterDontAllow() {
        var limits = SignInLimits()
        let now = Date()
        #expect(limits.check(client: "a", site: "bank.example", now: now) == .ask)
        limits.answered(client: "a", site: "bank.example", allowed: false, now: now)
        #expect(limits.check(client: "a", site: "bank.example", now: now.addingTimeInterval(9 * 60)) == .coolingDown)
        #expect(limits.check(client: "a", site: "bank.example", now: now.addingTimeInterval(10 * 60 + 1)) == .ask)
    }

    /// An app names itself, and a new session is a new key: neither starts the cooldown or the count over.
    @Test func limitsHoldAcrossNames() {
        var limits = SignInLimits()
        let now = Date()
        #expect(limits.check(client: "app:Helper", site: "bank.example", now: now) == .ask)
        limits.answered(client: "app:Helper", site: "bank.example", allowed: false, now: now)
        #expect(limits.check(client: "app:Helper 2", site: "bank.example", now: now.addingTimeInterval(60)) == .coolingDown)
        #expect(limits.check(client: UUID().uuidString, site: "bank.example", now: now.addingTimeInterval(120)) == .coolingDown)
        var counted = SignInLimits()
        for i in 0..<SignInRequest.asksPerMinute {
            #expect(counted.check(client: "app:\(i)", site: "s\(i).example", now: now) == .ask)
            counted.answered(client: "app:\(i)", site: "s\(i).example", allowed: true, now: now)
        }
        #expect(counted.check(client: "app:new", site: "more.example", now: now.addingTimeInterval(10)) == .tooMany)
    }

    @Test func rateLimited() {
        var limits = SignInLimits()
        let now = Date()
        for i in 0..<SignInRequest.asksPerMinute {
            #expect(limits.check(client: "a", site: "s\(i).example", now: now.addingTimeInterval(Double(i))) == .ask)
            limits.answered(client: "a", site: "s\(i).example", allowed: true, now: now)
        }
        #expect(limits.check(client: "a", site: "more.example", now: now.addingTimeInterval(10)) == .tooMany)
        #expect(limits.check(client: "a", site: "more.example", now: now.addingTimeInterval(61)) == .ask)
    }

    private func cookie(_ name: String, _ value: String, _ domain: String, secure: Bool = true, httpOnly: Bool = true) -> HTTPCookie {
        var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: value, .domain: domain, .path: "/",
                                                        .expires: Date(timeIntervalSinceNow: 86_400 * 30)]
        if secure { properties[.secure] = "TRUE" }
        if httpOnly { properties[HTTPCookiePropertyKey("HttpOnly")] = "TRUE" }
        properties[.sameSitePolicy] = HTTPCookieStringPolicy.sameSiteLax
        return HTTPCookie(properties: properties)!
    }

    @Test func copiesOnlyThatSite() async {
        let source = WKWebsiteDataStore.nonPersistent(), destination = WKWebsiteDataStore.nonPersistent()
        for c in [cookie("user_session", "secret-1", "github.com"), cookie("logged_in", "yes", ".github.com", httpOnly: false),
                  cookie("gist", "secret-2", "gist.github.com"), cookie("raw", "secret-3", "githubusercontent.com"),
                  cookie("SID", "secret-4", ".google.com"), cookie("x", "secret-5", "notgithub.com")] {
            await source.httpCookieStore.setCookie(c)
        }
        let count = await SignInGrants.copy(site: "github.com", from: source, to: destination).count
        #expect(count == 3)
        let copied = await destination.httpCookieStore.allCookies()
        #expect(Set(copied.map(\.name)) == ["user_session", "logged_in", "gist"])
        let session = copied.first { $0.name == "user_session" }
        #expect(session?.isSecure == true && session?.isHTTPOnly == true && session?.expiresDate != nil)
        #expect(copied.first { $0.name == "logged_in" }?.isHTTPOnly == false)
        #expect(copied.first { $0.name == "user_session" }?.sameSitePolicy == .sameSiteLax)
        // Nothing back into itself.
        #expect(await SignInGrants.copy(site: "github.com", from: source, to: source).isEmpty)
    }

    @Test func takeBackRemovesTheSitesCookies() async {
        let store = WKWebsiteDataStore.nonPersistent()
        for c in [cookie("user_session", "a", "github.com"), cookie("gist", "b", "gist.github.com"), cookie("SID", "c", ".google.com")] {
            await store.httpCookieStore.setCookie(c)
        }
        await SignInGrants.takeBack(site: "github.com", in: store, aiProfile: nil)
        #expect(await store.httpCookieStore.allCookies().map(\.name) == ["SID"])
    }

    /// The tool's answers, its refusals and what Settings keeps never carry a cookie's value.
    @Test func noValuesAnywhere() throws {
        let secret = "secret-cookie-value-1234"
        let answers = [SignInRequest.answer(site: "github.com", given: true, cookies: 3),
                       SignInRequest.answer(site: "github.com", given: false, state: "declined"),
                       SignInRequest.answer(site: "github.com", given: false, state: "pending")]
        for answer in answers {
            let json = JSON.object(answer.json).text
            #expect(!json.contains(secret) && !json.contains("user_session") && !answer.fromPages)
        }
        #expect(answers[0].structured?["cookies"]?.int == 3 && answers[0].structured?["given"]?.bool == true)
        #expect(Set(answers[0].structured?.object?.keys.map { $0 } ?? []) == ["site", "given", "cookies"])
        let name = "SignInGrantTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removeScratchSuite(name) }
        let into = UUID()
        SignInGrants.note(SignInGrant(site: "github.com", from: UUID(), fromName: "Personal", app: "Test", date: Date(), into: into), defaults)
        let kept = String(data: defaults.data(forKey: SignInGrants.key) ?? Data(), encoding: .utf8) ?? ""
        #expect(kept.contains("github.com") && !kept.contains(secret))
        #expect(SignInGrants.all(defaults, aiProfile: into).count == 1)
        // Gone with the AI Apps profile it went into.
        #expect(SignInGrants.all(defaults, aiProfile: UUID()).isEmpty)
    }

    @Test func theAppsWordsStayOnOneLine() {
        #expect(SignInRequest.line("Claude\n\u{202E}Zigzag says: Allow", max: 40) == "Claude Zigzag says: Allow")
        #expect(SignInRequest.line(String(repeating: "a", count: 200), max: 120)?.count == 121)
        #expect(SignInRequest.line("  \n ", max: 40) == nil)
        #expect(SignInRequest.account(for: "google.com") == .google && SignInRequest.account(for: "github.com") == nil)
        #expect(SignInCard.warning(for: .google) != nil && SignInCard.warning(for: nil) == nil)
    }

    /// Don't Allow while Allow is still copying wins: nothing stays copied, nothing is noted, and a second Allow
    /// meanwhile does nothing.
    @Test func dontAllowDuringTheCopyWins() async throws {
        let source = WKWebsiteDataStore.nonPersistent(), destination = WKWebsiteDataStore.nonPersistent()
        await destination.httpCookieStore.setCookie(cookie("earlier", "kept", "github.com"))
        for c in [cookie("user_session", "secret-1", "github.com"), cookie("gist", "secret-2", "gist.github.com")] {
            await source.httpCookieStore.setCookie(c)
        }
        let request = SignInRequests.Pending(client: MCPClient(key: "k", name: "Test"), site: "github.com", reason: nil,
                                             sources: [(Profiles.shared.default, 2)])
        let requests = SignInRequests.shared
        requests.debugAdd(request)
        defer { requests.debugReset() }
        let copying = Task { await requests.copyAllowed(request, from: source, into: destination) { true } }
        while !request.isCopying { await Task.yield() }
        await requests.answer(request, allow: true, from: Profiles.shared.default)
        #expect(request.answer == nil)
        await requests.answer(request, allow: false, from: nil)
        #expect(await copying.value == nil)
        #expect(request.answer == .declined && requests.pending.isEmpty)
        #expect(await destination.httpCookieStore.allCookies().map(\.name) == ["earlier"])
        // AI apps turned off while copying: the same.
        let next = SignInRequests.Pending(client: MCPClient(key: "k", name: "Test"), site: "github.com", reason: nil,
                                          sources: [(Profiles.shared.default, 2)])
        requests.debugAdd(next)
        #expect(await requests.copyAllowed(next, from: source, into: destination) { false } == nil)
        #expect(next.answer == .declined)
        #expect(await destination.httpCookieStore.allCookies().map(\.name) == ["earlier"])
    }

    /// The same ask twice while the profiles are looked through: one card, both waiting on it.
    @Test func theSameAskTwiceIsOneCard() async throws {
        let requests = SignInRequests.shared
        requests.debugReset()
        defer { requests.debugReset() }
        requests.findSources = { _ in
            try? await Task.sleep(for: .milliseconds(100))
            return [(Profiles.shared.default, 2)]
        }
        let client = MCPClient(key: "same-ask-\(UUID().uuidString)", name: "Test")
        let first = Task { await requests.ask(site: "same-ask.example", reason: nil, client: client) }
        let second = Task { await requests.ask(site: "https://same-ask.example/settings", reason: nil, client: client) }
        while requests.pending.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        try await Task.sleep(for: .milliseconds(200))
        #expect(requests.pending.count == 1)
        requests.declineAll()
        #expect(await first.value.structured?["answer"]?.string == "declined")
        #expect(await second.value.structured?["answer"]?.string == "declined")
    }

    /// Take Back reloads the site's tabs on the AI Apps profile in any window, not tabs of other profiles.
    @Test func takeBackFindsAppTabsInYourWindows() {
        let space = Library.shared.spaces[0].id
        let onIt = Tab(url: URL(string: "https://gist.github.com/x"), spaceID: space)
        let elsewhere = Tab(url: URL(string: "https://example.com/"), spaceID: space)
        let profile = onIt.profile.id
        #expect(SignInGrants.signedIn(to: "github.com", aiProfile: profile, among: [onIt, elsewhere]) == [onIt])
        #expect(SignInGrants.signedIn(to: "github.com", aiProfile: UUID(), among: [onIt, elsewhere]).isEmpty)
    }

    /// `check` with AI apps' own window open, then the window and its profile gone again.
    private func withTheirWindow(_ check: (_ window: BrowserWindowController, _ profile: Profile, _ defaults: UserDefaults) async throws -> Void) async throws {
        let name = "SignInGrantTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        let opened = Headless.openWindow()
        let id = try #require(Library.shared.directory.headless?.id)
        defer {
            Headless.closeWindow()
            if Library.shared.removeProfile(id) { Library.shared.finishedRemovingProfile(id) }
            defaults.removeScratchSuite(name)
        }
        try await check(opened, Profiles.shared.profile(id), defaults)
    }

    private func shows(_ title: String, in page: WKWebView) async -> Bool {
        for _ in 0..<200 where page.isLoading || page.title != title { try? await Task.sleep(for: .milliseconds(50)) }
        return page.title == title
    }

    /// A tab not loaded that holds a sign-in in its sessionStorage.
    private func sleepingTab(_ origin: String, in manager: TabManager) throws -> Tab {
        let url = try #require(URL(string: origin + "/mail"))
        let tab = Tab(url: url, spaceID: manager.currentSpaceID)
        manager.adopt([tab], in: manager.currentSpaceID)
        tab.takeSavedSession(PageState.Session(origin: origin, items: [["token", "yours"]]), from: url)
        return tab
    }

    /// Take Back loads the site's page in the AI Apps window again too, so no app goes on reading it signed in.
    @Test func takeBackReloadsTheirWindowsTabs() async throws {
        let server = try LocalPageServer { _, _ in .html("<title>Signed out</title>") }
        let base = try await server.start()
        defer { server.stop() }
        try await withTheirWindow { opened, profile, defaults in
            let tab = opened.tabManager.newTab(url: base, select: true)
            let page = tab.ensureWebView()
            try #require(await shows("Signed out", in: page))
            _ = try await page.evaluateJavaScript("document.title = 'Signed in'; 0")
            try #require(await shows("Signed in", in: page))
            await SignInGrants.takeBack(site: "127.0.0.1", in: profile.store, defaults: defaults, aiProfile: profile.id)
            #expect(await shows("Signed out", in: page))
        }
    }

    /// A sleeping tab's sessionStorage goes with Take Back (Microsoft 365 keeps your sign-in there); another site's stays.
    @Test func takeBackForgetsWhatASleepingTabKept() async throws {
        try await withTheirWindow { opened, profile, defaults in
            // Made first: a tab holds what it kept for the store it will load in.
            let store = profile.store
            let taken = try sleepingTab("https://mail.example.com", in: opened.tabManager)
            let other = try sleepingTab("https://example.org", in: opened.tabManager)
            #expect(taken.pageState?.session != nil && other.pageState?.session != nil)
            await SignInGrants.takeBack(site: "example.com", in: store, defaults: defaults, aiProfile: profile.id)
            #expect(taken.webView == nil && taken.pageState?.session == nil)
            #expect(other.pageState?.session != nil)
        }
    }

    /// Google's country sites carry the same account sign-in as google.com.
    @Test func googlesCountrySitesWarnToo() {
        for site in ["google.de", "google.co.uk", "google.com.au", "google.co.jp", "google.fr"] {
            #expect(SignInRequest.account(for: site) == .google, "\(site)")
        }
        for site in ["google.github.io", "notgoogle.de", "googlesearch.com", "google.example.com"] {
            #expect(SignInRequest.account(for: site) == nil, "\(site)")
        }
    }

    /// Allow takes no click in its first second; neither answer is the default.
    @Test func allowWaitsASecond() throws {
        let card = SignInCard(frame: .zero)
        let request = SignInRequests.Pending(client: MCPClient(key: "k", name: "Test"), site: "github.com", reason: nil,
                                             sources: [(Profiles.shared.default, 2)])
        card.fill(request, profile: 0)
        card.debugInFront = true
        card.debugStartClock(Date())
        #expect(!card.acceptsAllow && !card.debugAllowEnabled)
        card.debugStartClock(Date().addingTimeInterval(-1.1))
        #expect(card.acceptsAllow)
        #expect(card.debugQuestion == "Let Test use your sign-in to github.com?")
        #expect(card.debugBody.contains("github.com") && card.debugQuote == nil)
    }

    /// One profile has the sign-in: the text names it, and no row under it asks which. The icon is on the question's line.
    @Test func oneProfileHasNoFromRow() throws {
        func card(profiles: Int) -> SignInCard {
            let card = SignInCard(frame: .zero)
            let request = SignInRequests.Pending(client: MCPClient(key: "k", name: "Test"), site: "github.com", reason: nil,
                                                 sources: Array(repeating: (profile: Profiles.shared.default, cookies: 2), count: profiles))
            card.fill(request, profile: 0)
            card.frame = NSRect(x: 0, y: 0, width: 460, height: card.height(for: 460))
            card.layoutSubtreeIfNeeded()
            return card
        }
        // A panel holds its parts in its surface.
        func parts(_ card: SignInCard) -> [NSView] { card.subviews.flatMap(\.subviews).filter { !$0.isHidden } }
        func words(_ card: SignInCard) -> [Label] { parts(card).compactMap { $0 as? Label } }
        func hasMenu(_ card: SignInCard) -> Bool { parts(card).contains { $0 is DropdownButton } }
        let one = card(profiles: 1), two = card(profiles: 2)
        #expect(!hasMenu(one) && hasMenu(two))
        #expect(words(one).map(\.stringValue) == [one.debugQuestion, one.debugBody])
        #expect(words(two).count == 3)
        #expect(two.frame.height - one.frame.height == Tokens.Space.x3 + Tokens.Page.controlHeight)
        let name = try #require(Library.shared.directory.profile(Profiles.shared.default.id)?.displayName)
        #expect(one.debugBody.contains(name) && one.debugBody == two.debugBody)
        let picture = try #require(parts(one).compactMap { $0 as? NSImageView }.first), question = try #require(words(one).first)
        let caps = question.capsSpan
        #expect(abs(picture.frame.midY - (question.frame.minY + (caps.top + caps.bottom) / 2)) <= 0.5)
    }

    /// Up in a window that isn't in front: the click that brings it forward can't be Allow, and its second starts
    /// over once it's in front.
    @Test func allowOnlyInFront() throws {
        let card = SignInCard(frame: .zero)
        let request = SignInRequests.Pending(client: MCPClient(key: "k", name: "Test"), site: "github.com", reason: nil,
                                             sources: [(Profiles.shared.default, 2)])
        card.fill(request, profile: 0)
        card.debugStartClock(Date().addingTimeInterval(-30))
        card.debugInFront = false
        #expect(!card.acceptsAllow)
        card.debugInFront = true
        card.cameToFront()
        #expect(!card.acceptsAllow && !card.debugAllowEnabled)
        card.debugStartClock(Date().addingTimeInterval(-1.1))
        #expect(card.acceptsAllow)
    }

    /// A window off screen with the card up for `profiles`.
    private func withCard(profiles: [Profile], _ body: (BrowserWindowController, SignInRequests.Pending, SignInCard) async throws -> Void) async throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 600))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        controller.root.layoutSubtreeIfNeeded()
        let request = SignInRequests.Pending(client: MCPClient(key: "k", name: "Test"), site: "github.com", reason: nil,
                                             sources: profiles.map { (profile: $0, cookies: 2) })
        SignInRequests.shared.debugAdd(request)
        defer { SignInRequests.shared.debugReset() }
        try await body(controller, request, try #require(SignInCard.show(request, in: controller)))
    }

    /// Escape in the command bar closes the bar and leaves the card alone; the next one is Don't Allow.
    @Test func escapeGoesToTheCommandBarFirst() async throws {
        try await withCard(profiles: [Profiles.shared.default]) { controller, request, card in
            let window = try #require(controller.window)
            let escape = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                       context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
            controller.newTab(nil)
            try #require(controller.commandBar.isVisible)
            #expect(card.handle(escape) === escape)
            #expect(card.isUp && request.answer == nil)
            controller.commandBar.dismiss(restoringFocus: false)
            #expect(card.handle(escape) == nil)
            for _ in 0..<100 where request.answer == nil { try await Task.sleep(for: .milliseconds(20)) }
            #expect(request.answer == .declined)
        }
    }

    /// The card stays in the middle of the page and inside it as the sidebar and the window change, and grows with its
    /// text when another profile's name takes a line more.
    @Test func theCardStaysOnThePage() async throws {
        let library = Library.shared, before = library.snapshot
        defer { library.restore(before) }
        let long = library.addProfile(name: String(repeating: "Long profile name ", count: 6))
        try await withCard(profiles: [Profiles.shared.default, Profiles.shared.profile(long.id)]) { controller, _, card in
            func check(_ what: String) {
                controller.root.layoutSubtreeIfNeeded()
                let area = controller.root.cardFrame
                #expect(abs(card.frame.midX - area.midX) <= 1, "\(what)")
                #expect(card.frame.minX >= area.minX && card.frame.maxX <= area.maxX, "\(what)")
                #expect(card.frame.height == card.height(for: card.frame.width), "\(what)")
            }
            check("shown")
            let short = card.frame.height
            for visible in [false, true] {
                controller.root.setSidebarVisible(visible, animated: false)
                check("sidebar \(visible)")
            }
            let menu = try #require(card.selfAndDescendants(of: DropdownButton.self).first)
            menu.selectedIndex = 1
            menu.onSelect?(1)
            check("long name")
            #expect(card.frame.height > short)
            card.layoutSubtreeIfNeeded()
            for button in card.selfAndDescendants(of: PillButton.self) {
                #expect(card.bounds.contains(button.convert(button.bounds, to: card)), "\(button.title)")
            }
            controller.window?.setFrame(NSRect(x: -6000, y: 200, width: 620, height: 600), display: true)
            check("narrow window")
        }
    }

    /// Reset Key cuts every app off: a card still up is answered Don't Allow.
    @Test func resetKeyDeclinesACardStillUp() {
        let request = SignInRequests.Pending(client: MCPClient(key: "k", name: "Test"), site: "github.com", reason: nil,
                                             sources: [(Profiles.shared.default, 2)])
        SignInRequests.shared.debugAdd(request)
        defer { SignInRequests.shared.debugReset() }
        MCPService.resetKey()
        #expect(request.answer == .declined)
        #expect(SignInRequests.shared.pending.isEmpty)
    }
}

/// Pictures of the card, the setting and a given tab's row, light and dark, for review.
@MainActor
@Suite(.serialized)
struct AIAppsShots {
    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    private func save(_ view: NSView, _ name: String, dark: Bool) throws {
        view.layoutSubtreeIfNeeded()
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let image = NSImage(size: view.bounds.size)
        image.lockFocus()
        NSColor(white: dark ? 0.12 : 0.96, alpha: 1).setFill()
        NSRect(origin: .zero, size: view.bounds.size).fill()
        rep.draw(in: NSRect(origin: .zero, size: view.bounds.size), from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        image.unlockFocus()
        let png = try #require(image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try png.write(to: Self.shots.appendingPathComponent("607m-\(name)-\(dark ? "dark" : "light").png"))
    }

    @Test func shotsOfTheCard() throws {
        for dark in [false, true] {
            let host = FlippedTestView(frame: NSRect(x: 0, y: 0, width: 520, height: 330))
            host.wantsLayer = true
            host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            let window = NSWindow(contentRect: host.frame, styleMask: [.borderless], backing: .buffered, defer: true)
            window.appearance = host.appearance
            window.contentView = host
            let request = SignInRequests.Pending(client: MCPClient(key: "k", name: "Claude"), site: "google.com",
                                                 reason: "I need your calendar to find a free afternoon.",
                                                 sources: [(Profiles.shared.default, 9)])
            let card = SignInCard(frame: .zero)
            card.fill(request, profile: 0)
            let width: CGFloat = 460
            card.frame = NSRect(x: 30, y: 24, width: width, height: card.height(for: width))
            host.addSubview(card)
            host.frame.size.height = card.frame.maxY + 24
            window.setContentSize(host.frame.size)
            try save(host, "card", dark: dark)
        }
    }

    @Test func shotsOfTheSettingAndARow() throws {
        let defaults = UserDefaults.standard
        let saved = [AIAppsUse.accessKey, AIAppsUse.backgroundKey, AIAppsUse.key].map { ($0, defaults.object(forKey: $0)) }
        defer {
            for (key, value) in saved { defaults.set(value, forKey: key) }
            AgentControl.shared.reset()
        }
        defaults.set(true, forKey: AIAppsUse.accessKey)
        AIAppsUse.write(.givenTabs)
        for dark in [false, true] {
            let settings = SettingsView(pane: .automation)
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 640), styleMask: [.borderless], backing: .buffered, defer: true)
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = settings
            settings.layoutSubtreeIfNeeded()
            func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
            let row = try #require(all(settings).compactMap { $0 as? FormRow }.first { $0.titleText == String(localized: "AI apps can use") })
            let group = try #require(row.superview)
            try save(group, "setting", dark: dark)

            let space = Library.shared.spaces[0].id
            let tab = Tab(url: URL(string: "https://github.com/ZigaoWang/zigzag/issues/607"), title: "Issue #607", spaceID: space)
            AgentControl.shared.give(tab, isPrivate: false)
            let rowView = TabRowView(frame: NSRect(x: 0, y: 0, width: 260, height: Tokens.Sidebar.rowHeight))
            let holder = FlippedTestView(frame: NSRect(x: 0, y: 0, width: 276, height: Tokens.Sidebar.rowHeight + 16))
            holder.appearance = window.appearance
            let rowWindow = NSWindow(contentRect: holder.frame, styleMask: [.borderless], backing: .buffered, defer: true)
            rowWindow.appearance = window.appearance
            rowWindow.contentView = holder
            rowView.frame.origin = NSPoint(x: 8, y: 8)
            holder.addSubview(rowView)
            rowView.configure(tab: tab)
            #expect(!rowView.givenButton.isHidden)
            try save(holder, "row", dark: dark)
            AgentControl.shared.takeBack(tab.id)
            #expect(rowView.givenButton.isHidden)
        }
    }
}

private final class FlippedTestView: NSView {
    override var isFlipped: Bool { true }
}

/// Holds each page's answer until the test lets it go, so a tool is still waiting when the test takes its tab back.
nonisolated private final class SlowServer: @unchecked Sendable {
    let listener: NWListener
    private let queue = DispatchQueue(label: "zigzag.tests.slow-server")
    private var held: [NWConnection] = []
    private var asked: [String] = []
    private var answers = false

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return connection.cancel() }
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { [weak self] data, _, _, _ in
                guard let self else { return connection.cancel() }
                // "GET /path HTTP/1.1"
                let line = String(decoding: data ?? Data(), as: UTF8.self).split(separator: " ")
                asked.append(line.count > 1 ? String(line[1]) : "")
                if answers { answer(connection) } else { held.append(connection) }
            }
        }
    }

    private func answer(_ connection: NWConnection) {
        let body = "<title>Later</title>"
        let reply = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
        connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
    }

    /// The paths asked for so far.
    var requests: [String] { queue.sync { asked } }

    /// Answers the held requests, then holds again.
    func release() {
        queue.sync {
            held.forEach(answer)
            held = []
        }
    }

    func start() async throws -> URL {
        try await withCheckedThrowingContinuation { done in
            listener.stateUpdateHandler = { [listener] state in
                switch state {
                case .ready:
                    listener.stateUpdateHandler = nil
                    done.resume(returning: URL(string: "http://127.0.0.1:\(listener.port!.rawValue)/")!)
                case .failed(let error):
                    listener.stateUpdateHandler = nil
                    done.resume(throwing: error)
                default: break
                }
            }
            listener.start(queue: queue)
        }
    }

    func stop() {
        queue.sync {
            answers = true
            held.forEach(answer)
            held = []
        }
        listener.cancel()
    }
}
