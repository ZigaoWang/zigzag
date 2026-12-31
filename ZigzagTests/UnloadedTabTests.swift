import AppKit
import Foundation
import Network
import os
import Testing
import WebKit
@testable import Zigzag

/// A tab whose page isn't running looks the same however it got there: put to sleep, restored after a relaunch and
/// not opened yet, or a pinned page or favorite that isn't open (#205). Its hover card says why.
@MainActor struct UnloadedTabTests {
    private func restored() -> Tab {
        let tab = Tab(url: nil, title: "Example", spaceID: UUID())
        tab.isRestored = true
        return tab
    }

    @Test func aRestoredTabIsNotLoadedAndSaysSo() {
        let tab = restored()
        #expect(!tab.isLoaded)
        #expect(!tab.isAsleep)
        #expect(tab.notLoadedNote == "Not loaded since Zigzag reopened. Loads when you click it.")
    }

    @Test func aRestoredTabNeverClaimsMemoryWasFreed() {
        #expect(restored().notLoadedNote?.contains("Freed") == false)
        #expect(restored().asleepNote == nil)
    }

    @Test func aTabNotLoadedYetForAnotherReasonSaysOnlyThat() {
        let tab = Tab(url: nil, spaceID: UUID())
        #expect(!tab.isLoaded)
        #expect(tab.notLoadedNote == "Not loaded yet. Loads when you click it.")
    }

    @Test func reloadFromOriginWakesASleepingTab() throws {
        let tab = restored()
        defer { tab.close() }
        tab.ensureWebView()
        tab.suspend(because: "test")
        try #require(tab.isAsleep && !tab.isLoaded)
        tab.reloadFromOrigin()
        #expect(tab.isLoaded && !tab.isAsleep)
    }

    @Test func aLoadedTabSaysNothing() {
        let tab = restored()
        tab.ensureWebView()
        #expect(tab.isLoaded)
        #expect(!tab.isRestored)
        #expect(tab.notLoadedNote == nil)
        tab.close()
    }

    @Test func anAsleepTabIsNotLoadedAndSaysWhyItSleeps() {
        let tab = restored()
        tab.ensureWebView()
        tab.suspend(because: "test")
        #expect(tab.isAsleep)
        #expect(!tab.isLoaded)
        // What it says is why it sleeps, never that it was restored.
        #expect(tab.notLoadedNote == tab.asleepNote)
        #expect(tab.notLoadedNote?.hasPrefix("Asleep to save memory.") == true)
    }

    /// Suspend Page (#342): asleep as Zigzag would put it, said to be your doing, never memory freed.
    @Test func oneYouPutToSleepSaysSo() {
        let tab = restored()
        tab.ensureWebView()
        var refused: [Tab.StaysAwake] = []
        tab.suspend(because: "test", chosen: true) { refused.append($0) }
        #expect(refused.isEmpty)
        #expect(tab.isAsleep && !tab.isLoaded)
        #expect(tab.notLoadedNote == "You put it to sleep. Loads when you click it.")
        #expect(!SleepMemory.note(.chosen, freed: 180 << 20).contains("Freed"))
        tab.ensureWebView()
        #expect(tab.notLoadedNote == nil)
        tab.close()
    }

    @Test func aPageInTheMiniPlayerStaysAwakeAndSaysWhy() {
        let tab = restored()
        tab.ensureWebView()
        tab.isInMiniPlayer = true
        var refused: [Tab.StaysAwake] = []
        tab.suspend(because: "test", chosen: true) { refused.append($0) }
        #expect(refused == [.miniPlayer])
        #expect(tab.isLoaded && !tab.isAsleep)
        #expect(Tab.StaysAwake.miniPlayer.note == "Not put to sleep while it plays in the mini player")
        tab.isInMiniPlayer = false
        tab.close()
    }

    /// A page kept in the window for its sound isn't in the mini player: it says it plays sound, and paused it sleeps.
    @Test func aPageKeptForItsSoundIsntCalledTheMiniPlayers() {
        let tab = restored()
        tab.ensureWebView()
        tab.isInMiniPlayer = true
        tab.isKeptForSound = true
        #expect(tab.isInUse)
        #expect(tab.staysAwake == nil)
        tab.suspend(because: "test")
        #expect(tab.isLoaded, "it never sleeps on its own while it's kept")
        var refused: [Tab.StaysAwake] = []
        tab.suspend(because: "test", chosen: true) { refused.append($0) }
        #expect(refused.isEmpty && tab.isAsleep)
        tab.close()
    }

    /// The page a sign-in window reports back to stays awake while that window is open.
    @Test func aTabStaysAwakeWhileAPopUpItOpenedIsOpen() {
        let tab = restored()
        tab.ensureWebView()
        #expect(!tab.isInUse)
        let popup = PopupWindowController.open(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: nil, opener: tab)
        #expect(tab.isInUse)
        popup.window?.close()
        #expect(!tab.isInUse)
        tab.close()
    }

    /// WebKit still says whether a page shares the screen.
    @Test func aPageSharingTheScreenIsKnown() {
        #expect(WKWebView.instancesRespond(to: WKWebView.displayCaptureSelector))
        #expect(!WKWebView(frame: .zero, configuration: WKWebViewConfiguration()).isSharingScreen)
    }

    @Test func aPageHoldingAPickedFileSaysWhy() {
        #expect(Tab.StaysAwake.chosenFile.note == "Not put to sleep while it has a file you picked")
    }

    @Test func wokenItIsLoadedAgainAndQuiet() {
        let tab = restored()
        tab.ensureWebView()
        tab.suspend(because: "test")
        tab.ensureWebView()
        #expect(tab.isLoaded)
        #expect(!tab.isAsleep)
        #expect(tab.notLoadedNote == nil)
        tab.close()
    }

    @Test func goingToSleepOrWakingTellsTheRowsAtOnce() {
        let tab = Tab(url: nil, spaceID: UUID())
        var heard: [Bool] = []
        let token = tab.changed.observe { [weak tab] change in if change == .webView, let tab { heard.append(tab.isLoaded) } }
        tab.ensureWebView()
        tab.suspend(because: "test")
        tab.ensureWebView()
        #expect(heard == [true, false, true])
        _ = token
        tab.close()
    }

    @Test func inTheTabsListATabNotRunningHasNoRing() {
        let tab = Tab(url: URL(string: "https://example.com/asleep")!, title: "Asleep", spaceID: UUID())
        let row = TabRowView()
        row.configure(tab: tab)
        #expect(!tab.isLoaded)
        func dashes(_ layer: CALayer?) -> Bool {
            guard let layer, !layer.isHidden else { return false }
            if let shape = layer as? CAShapeLayer, shape.lineDashPattern != nil { return true }
            return (layer.sublayers ?? []).contains { dashes($0) }
        }
        #expect(!dashes(row.layer))
        #expect(row.icon.alphaValue == 1)
        // VoiceOver still says it isn't loaded.
        #expect(TabRowView.isNotRunning(pinned: false, loaded: false))
        #expect(!TabRowView.isNotRunning(pinned: false, loaded: true))
        #expect(!TabRowView.isNotRunning(pinned: false, loaded: nil))
    }

    @Test func pinnedPagesNotRunningLookLikeOnesNeverOpened() {
        // Asleep, or never opened (no page) alike.
        #expect(TabRowView.isNotRunning(pinned: true, loaded: false))
        #expect(TabRowView.isNotRunning(pinned: true, loaded: nil))
        #expect(!TabRowView.isNotRunning(pinned: true, loaded: true))
        // Never opened, asleep, or restored and not opened yet: no open card, all alike.
        #expect(!TabRowView.showsOpenCard(pinned: true, loaded: []))
        #expect(!TabRowView.showsOpenCard(pinned: true, loaded: [false]))
        #expect(!TabRowView.showsOpenCard(pinned: true, loaded: [false, false]))
        // The card only while a page of it is really loaded, either half of a split.
        #expect(TabRowView.showsOpenCard(pinned: true, loaded: [true]))
        #expect(TabRowView.showsOpenCard(pinned: true, loaded: [false, true]))
        // A tab's row never has the pinned page's card.
        #expect(!TabRowView.showsOpenCard(pinned: false, loaded: [true]))
    }

    /// Waits for `condition`, looking every 50 ms, for `seconds` of looking. Counted in looks, not by the clock: a busy
    /// Mac can hold up the main thread for many seconds at a time, and the page's own progress needs it too.
    private func until(_ seconds: Double = 30, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.05) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    /// A sleeping tab you click loads again on the page it was on, with its history.
    @Test func aSleepingTabClickedLoadsAgainWhereItWas() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("asleep-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("first.html"), second = folder.appendingPathComponent("second.html")
        try "<title>First</title><p>first".write(to: first, atomically: true, encoding: .utf8)
        try "<title>Second</title><p>second".write(to: second, atomically: true, encoding: .utf8)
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
        sleeper.load(second)
        #expect(await until { sleeper.webView?.url == second && sleeper.webView?.isLoading == false && sleeper.canGoBack })
        manager.select(other)
        sleeper.suspend(because: "test", chosen: true)
        #expect(await until { sleeper.isAsleep })
        #expect(sleeper.webView == nil)
        // The click on its row selects it.
        manager.select(sleeper)
        #expect(sleeper.isLoaded && !sleeper.isAsleep)
        #expect(await until { sleeper.webView?.url == second && sleeper.canGoBack })
    }

    /// Back and Forward go by the history the tab has now: none once an extension's page takes the place of a website's,
    /// or once another Mac moved it while it slept. Opened by a link, its Back is the page that opened it again.
    @Test(arguments: [false, true]) func aTabThatLostItsHistoryOffersNoBack(moved: Bool) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("history-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let pages = ["first", "second", "third"].map { folder.appendingPathComponent("\($0).html") }
        for page in pages { try "<title>Page</title><p>page".write(to: page, atomically: true, encoding: .utf8) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let opener = Tab(url: nil, title: "Opener", spaceID: space), tab = Tab(url: pages[0], title: "Page", spaceID: space)
        manager.adopt([opener, tab], in: space)
        tab.ensureWebView()
        func shows(_ page: URL) async -> Bool { await until { tab.webView?.url == page && tab.webView?.isLoading == false } }
        try #require(await shows(pages[0]))
        for page in pages.dropFirst() {
            tab.load(page)
            try #require(await shows(page))
        }
        tab.goBack()
        try #require(await shows(pages[1]))
        try #require(await until { tab.canGoBack && tab.canGoForward })
        tab.opener = opener
        #expect(tab.backAction == .history)
        var heard = 0
        let token = tab.changed.observe { if $0 == .navigation { heard += 1 } }
        if moved {
            tab.debugSleepNow()
            #expect(tab.canGoBack && tab.canGoForward, "asleep, it keeps its history")
            tab.moveUnloaded(to: pages[0], title: "Page")
        } else {
            tab.load(try #require(URL(string: "webkit-extension://\(UUID().uuidString)/page.html")))
        }
        #expect(!tab.canGoBack && !tab.canGoForward)
        #expect(tab.backAction == .returnToOpener)
        #expect(heard > 0, "the buttons hear of it")
        _ = token
    }

    /// Click a sleeping tab, then ⌘T or ⌘L at once: the field keeps the keyboard while the page loads again (#739).
    @Test(arguments: [false, true]) func aFieldOpenedAsASleepingTabWakesKeepsTheKeyboard(address: Bool) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("asleep-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let page = folder.appendingPathComponent("page.html"), blank = folder.appendingPathComponent("other.html")
        try "<title>Page</title><input autofocus><p>page".write(to: page, atomically: true, encoding: .utf8)
        try "<title>Other</title><p>other".write(to: blank, atomically: true, encoding: .utf8)
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let other = Tab(url: blank, title: "Other", spaceID: space)
        let sleeper = Tab(url: page, title: "Page", spaceID: space)
        manager.adopt([other, sleeper], in: space)
        manager.select(sleeper)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        #expect(await until { sleeper.webView?.url == page && sleeper.webView?.isLoading == false })
        manager.select(other)
        #expect(await until { other.webView?.isLoading == false })
        sleeper.suspend(because: "test", chosen: true)
        #expect(await until { sleeper.isAsleep })
        manager.select(sleeper)
        if address { controller.openLocation(nil) } else { controller.newTab(nil) }
        #expect(controller.commandBar.debugFieldHasKeys)
        #expect(await until { sleeper.webView?.url == page && sleeper.webView?.isLoading == false })
        for _ in 0..<20 { try? await Task.sleep(for: .milliseconds(50)) }
        #expect(controller.commandBar.isVisible)
        #expect(controller.commandBar.debugFieldHasKeys, "\(String(describing: controller.window?.firstResponder))")
    }

    /// A link from another app while the command bar shows: the bar goes and the page it brings forward has the keyboard.
    @Test func aPageArrivingOverTheCommandBarGetsTheKeyboard() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("arrive-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let page = folder.appendingPathComponent("page.html"), blank = folder.appendingPathComponent("other.html")
        try "<title>Page</title><p>page".write(to: page, atomically: true, encoding: .utf8)
        try "<title>Other</title><p>other".write(to: blank, atomically: true, encoding: .utf8)
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let other = Tab(url: blank, title: "Other", spaceID: space)
        let target = Tab(url: page, title: "Page", spaceID: space)
        manager.adopt([other, target], in: space)
        manager.select(target)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        let window = try #require(controller.window as? BrowserWindow)
        window.debugActsKey = true
        #expect(await until { target.webView?.isLoading == false })
        manager.select(other)
        #expect(await until { other.webView?.isLoading == false })
        controller.newTab(nil)
        #expect(controller.commandBar.debugFieldHasKeys)
        controller.open(page)
        #expect(!controller.commandBar.isVisible)
        #expect(manager.selectedTab === target)
        #expect(await until { window.firstResponder === target.webView }, "\(String(describing: window.firstResponder))")
    }

    /// A sleeping tab you click keeps its page's sessionStorage, where a site may keep you signed in (#502), and only
    /// that first page gets it back: the script that puts it back is gone once it has committed.
    @Test func aWokenTabKeepsItsSessionStorage() async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("session")
        let (manager, sleeper, other, controller) = try sessionTabs(on: page)
        defer { manager.invalidate(); controller.window?.close() }
        #expect(await until { sleeper.webView?.title == "v1" && sleeper.webView?.isLoading == false })
        manager.select(other)
        sleeper.suspend(because: "test", chosen: true)
        #expect(await until { sleeper.isAsleep })
        #expect(sleeper.pageState?.session?.items == [["k", "v1"]])
        manager.select(sleeper)
        // Asked for again (the server is on "v2" or later), it still has what the first load kept.
        #expect(await until { server.served >= 2 && sleeper.webView?.isLoading == false && sleeper.webView?.title == "v1" })
        let scripts = sleeper.webView?.configuration.userContentController.userScripts ?? []
        #expect(!scripts.contains { $0.source.hasPrefix(PageState.sessionMark) })
        #expect(sleeper.pageState?.session == nil)
        // The next load starts as any page would: a cleared session stays cleared.
        let before = server.served
        sleeper.webView?.evaluateJavaScript("sessionStorage.clear(); location.reload()", completionHandler: nil)
        #expect(await until { server.served > before && sleeper.webView?.isLoading == false
            && sleeper.webView?.title?.hasPrefix("v") == true && sleeper.webView?.title != "v1" })
    }

    /// A sign-in kept in sessionStorage on several origins, as Microsoft 365's is: the app's own, the sign-in page's
    /// the tab went through, and a renewal frame's inside the app. Woken, the tab has all three (#502).
    @Test func aWokenTabKeepsEveryOriginsSessionStorage() async throws {
        guard #available(macOS 26.0, *) else { return }
        let server = try VersionServer()
        defer { server.stop() }
        let root = try await server.start()
        let (manager, sleeper, other, controller) = try sessionTabs(on: root.appendingPathComponent("app"))
        defer { manager.invalidate(); controller.window?.close() }
        #expect(await until { sleeper.webView?.title?.hasPrefix("in c") == true && sleeper.webView?.isLoading == false })
        let signedIn = try #require(sleeper.webView?.title)
        manager.select(other)
        sleeper.suspend(because: "test", chosen: true)
        #expect(await until { sleeper.isAsleep })
        manager.select(sleeper)
        let served = server.served
        #expect(await until { server.served > served && sleeper.webView?.isLoading == false && sleeper.webView?.title == signedIn })
        // The sign-in page on its own origin still has this tab's state too.
        let port = try #require(root.port)
        sleeper.webView?.load(URLRequest(url: URL(string: "http://localhost:\(port)/login?peek")!))
        #expect(await until { sleeper.webView?.title?.hasPrefix("peek") == true })
        #expect(sleeper.webView?.title == "peek in s1")
    }

    /// A page too busy to answer as it sleeps for memory still keeps the sessionStorage WebKit holds for it (#502).
    @Test func aPageThatNeverAnswersStillKeepsItsSessionStorage() async throws {
        guard #available(macOS 26.0, *) else { return }
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("session")
        let (manager, sleeper, other, controller) = try sessionTabs(on: page)
        defer { manager.invalidate(); controller.window?.close() }
        #expect(await until { sleeper.webView?.title == "v1" && sleeper.webView?.isLoading == false })
        manager.select(other)
        sleeper.webView?.evaluateJavaScript("for (const t = Date.now(); Date.now() - t < 14000;) {}", completionHandler: nil)
        sleeper.suspend(because: TabSleep.memoryReason)
        #expect(await until(13) { sleeper.isAsleep })
        manager.select(sleeper)
        #expect(await until(20) { server.served >= 2 && sleeper.webView?.isLoading == false && sleeper.webView?.title?.isEmpty == false })
        #expect(sleeper.webView?.title == "v1")
    }

    /// WebKit's network process ends while the tab sleeps: the woken page still has its session cookie and sessionStorage.
    @Test func aWokenTabStaysSignedInAfterWebKitsNetworkProcessEnds() async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("account")
        let (manager, sleeper, other, controller) = try sessionTabs(on: page)
        defer { manager.invalidate(); controller.window?.close() }
        #expect(await until { sleeper.webView?.title == "out v1" && sleeper.webView?.isLoading == false })
        let store = try #require(sleeper.webView?.configuration.websiteDataStore)
        await NetworkProcessCookies.note(store)
        manager.select(other)
        sleeper.suspend(because: "test", chosen: true)
        #expect(await until { sleeper.isAsleep })
        let before = NetworkProcessCookies.process(of: store)
        #expect(before > 0)
        store.perform(NSSelectorFromString("_terminateNetworkProcess"))
        #expect(await until { NetworkProcessCookies.process(of: store) != before })
        manager.select(sleeper)
        #expect(await until { server.served >= 2 && sleeper.webView?.isLoading == false && sleeper.webView?.title?.isEmpty == false })
        #expect(sleeper.webView?.title == "in v1")
    }

    /// Gone back to as it goes to sleep, once its page has answered: it stays awake, its page as it was. The window is
    /// one of `WindowManager`'s, which knows the tabs you see.
    @Test(arguments: [false, true])
    func aTabGoneBackToAsItGoesToSleepStaysAwake(forEnergy: Bool) async throws {
        // Earlier systems wait for nothing between the page's answer and its sleep.
        guard #available(macOS 26.0, *) else { return }
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("session")
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        let controller = windows.newWindow(url: page, spaceID: Library.shared.spaces[0].id, showCommandBar: false, placement: .behind)
        defer { controller.window?.close() }
        controller.window?.setFrameOrigin(NSPoint(x: -6000, y: 200))
        let manager = controller.tabManager
        let sleeper = try #require(manager.selectedTab)
        #expect(await until { sleeper.webView?.title == "v1" && sleeper.webView?.isLoading == false })
        let awake = try #require(sleeper.webView)
        manager.newTab(url: URL(string: "about:blank"), select: true)
        sleeper.suspend(because: forEnergy ? EnergyWatch.sleepReason : TabSleep.memoryReason)
        // Answered right after what it's asked as it goes to sleep.
        var went = false
        sleeper.readPageState { _ in
            went = !sleeper.isAsleep
            manager.select(sleeper)
        }
        #expect(await until { manager.selectedTab === sleeper })
        #expect(went, "asleep before it was gone back to")
        try await Task.sleep(for: .seconds(1))
        #expect(!sleeper.isAsleep && sleeper.webView === awake, "its page was taken away as you went back to it")
    }

    /// The mini player takes the page after the sleep request but before the page has answered (#1021).
    @Test(arguments: [false, true])
    func aVideoMovedToTheMiniPlayerAsItsTabSleepsKeepsItsPage(chosen: Bool) async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("session")
        let (manager, sleeper, other, controller) = try sessionTabs(on: page)
        defer { manager.invalidate(); controller.window?.close() }
        try #require(await until { sleeper.webView?.title == "v1" && sleeper.webView?.isLoading == false })
        let playing = try #require(sleeper.webView)
        manager.select(other)
        var refused: [Tab.StaysAwake] = []
        sleeper.suspend(because: chosen ? "test" : TabSleep.memoryReason, chosen: chosen) { refused.append($0) }
        sleeper.isInMiniPlayer = true
        if chosen {
            #expect(await until { !refused.isEmpty || sleeper.isAsleep })
            #expect(refused == [.miniPlayer])
        } else {
            var answered = false
            sleeper.readPageState { _ in answered = true }
            #expect(await until { answered })
            let slept = await until(1) { sleeper.isAsleep }
            #expect(!slept)
            #expect(refused.isEmpty)
        }
        #expect(sleeper.webView === playing)
        sleeper.isInMiniPlayer = false
        sleeper.suspend(because: TabSleep.memoryReason)
        #expect(await until { sleeper.isAsleep })
    }

    /// A page too busy to answer in time as it goes to sleep for memory: it sleeps once it answers, keeping its
    /// sessionStorage, and woken it's still signed in (#502).
    @Test func aBusyPageSleepingForMemoryKeepsItsSessionStorage() async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("account")
        let (manager, sleeper, other, controller) = try sessionTabs(on: page)
        defer { manager.invalidate(); controller.window?.close() }
        #expect(await until { sleeper.webView?.title?.hasSuffix(" v1") == true && sleeper.webView?.isLoading == false })
        manager.select(other)
        sleeper.webView?.evaluateJavaScript("for (const t = Date.now(); Date.now() - t < 3500;) {}", completionHandler: nil)
        sleeper.suspend(because: TabSleep.memoryReason)
        #expect(await until(8) { sleeper.isAsleep })
        #expect(sleeper.pageState?.session?.items == [["k", "v1"]])
        manager.select(sleeper)
        #expect(await until { server.served >= 2 && sleeper.webView?.isLoading == false && sleeper.webView?.title?.isEmpty == false })
        #expect(sleeper.webView?.title == "in v1")
    }

    /// A page that doesn't answer still goes to sleep for memory, within the wait for it.
    @Test func aPageThatNeverAnswersStillSleepsForMemory() async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("session")
        let (manager, sleeper, other, controller) = try sessionTabs(on: page)
        defer { manager.invalidate(); controller.window?.close() }
        #expect(await until { sleeper.webView?.title?.hasPrefix("v") == true && sleeper.webView?.isLoading == false })
        manager.select(other)
        sleeper.webView?.evaluateJavaScript("for (const t = Date.now(); Date.now() - t < 20000;) {}", completionHandler: nil)
        let start = Date()
        sleeper.suspend(because: TabSleep.memoryReason)
        #expect(await until(13) { sleeper.isAsleep })
        #expect(Date().timeIntervalSince(start) >= 9)
        #expect(Tab.answerWait(chosen: false, because: "unseen for an hour") == 30)
        #expect(Tab.answerWait(chosen: true, because: TabSleep.memoryReason) == 2)
    }

    /// WebKit's network process ends while the tab is open: reloaded, its page still has its session cookie.
    @Test func anOpenTabStaysSignedInAfterWebKitsNetworkProcessEnds() async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("account")
        let (manager, tab, _, controller) = try sessionTabs(on: page)
        defer { manager.invalidate(); controller.window?.close() }
        #expect(await until { tab.webView?.title?.hasSuffix(" v1") == true && tab.webView?.isLoading == false })
        let store = try #require(tab.webView?.configuration.websiteDataStore)
        await NetworkProcessCookies.note(store)
        let before = NetworkProcessCookies.process(of: store)
        #expect(before > 0)
        store.perform(NSSelectorFromString("_terminateNetworkProcess"))
        #expect(await until { NetworkProcessCookies.process(of: store) != before })
        tab.webView?.reload()
        #expect(await until { server.served >= 2 && tab.webView?.isLoading == false && tab.webView?.title?.isEmpty == false })
        #expect(tab.webView?.title?.hasPrefix("in ") == true)
    }

    /// The same for a page that arrives after its headers: it's put back once the page runs, not lost at the commit.
    @Test func aWokenSlowPageKeepsItsSessionStorage() async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("slowsession")
        let (manager, sleeper, other, controller) = try sessionTabs(on: page)
        defer { manager.invalidate(); controller.window?.close() }
        #expect(await until { sleeper.webView?.title == "v1" && sleeper.webView?.isLoading == false })
        manager.select(other)
        sleeper.suspend(because: "test", chosen: true)
        #expect(await until { sleeper.isAsleep })
        manager.select(sleeper)
        #expect(await until { server.served >= 2 && sleeper.webView?.isLoading == false && sleeper.webView?.title?.isEmpty == false })
        #expect(sleeper.webView?.title == "v1")
        let scripts = sleeper.webView?.configuration.userContentController.userScripts ?? []
        #expect(!scripts.contains { $0.source.hasPrefix(PageState.sessionMark) })
    }

    /// A tab that stays awake when asked to sleep (it's shown again) keeps none of its sessionStorage.
    @Test func aTabThatStaysAwakeKeepsNoSession() async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("session")
        let (manager, sleeper, other, controller) = try sessionTabs(on: page)
        defer { manager.invalidate(); controller.window?.close() }
        #expect(await until { sleeper.webView?.title == "v1" && sleeper.webView?.isLoading == false })
        manager.select(other)
        var refused: [Tab.StaysAwake] = []
        sleeper.suspend(because: "test", chosen: true) { refused.append($0) }
        manager.select(sleeper)
        try? await Task.sleep(for: .milliseconds(500))
        #expect(!sleeper.isAsleep)
        #expect(sleeper.pageState?.session == nil)
    }

    /// A site's data cleared while its tab sleeps: waking it doesn't bring the sessionStorage back.
    @Test func clearingASitesDataForgetsWhatItsSleepingTabKept() async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("session")
        let (manager, sleeper, other, controller) = try sessionTabs(on: page)
        defer { manager.invalidate(); controller.window?.close() }
        #expect(await until { sleeper.webView?.title == "v1" && sleeper.webView?.isLoading == false })
        manager.select(other)
        sleeper.suspend(because: "test", chosen: true)
        #expect(await until { sleeper.isAsleep && sleeper.pageState?.session != nil })
        let store = try #require(sleeper.privateStore ?? sleeper.profile.storeIfMade)
        sleeper.forgetSession(in: store, site: "example.com")
        #expect(sleeper.pageState?.session != nil, "another site's data")
        sleeper.forgetSession(in: store, site: "128.0.0.1")
        #expect(sleeper.pageState?.session != nil, "another address")
        sleeper.forgetSession(in: store, keeping: ["127.0.0.1"])
        #expect(sleeper.pageState?.session != nil, "a site kept")
        sleeper.forgetSession(in: store, site: "127.0.0.1")
        #expect(sleeper.pageState?.session == nil)
        manager.select(sleeper)
        #expect(await until { sleeper.webView?.isLoading == false && sleeper.webView?.title?.hasPrefix("v") == true
            && sleeper.webView?.title != "v1" })
    }

    /// Zigzag quit and opened again on the last session (an update's restart): the tab's page gets the sessionStorage
    /// it had back before its own scripts first run, with or without its history, and no other page does (#502).
    @Test func aRestoredTabGetsItsSessionStorageBackBeforeItsFirstLoad() async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("session")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("restored-session-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = SavedSessionStorage.file(in: folder)
        let (manager, open, other, controller) = try sessionTabs(on: page)
        #expect(await until { open.webView?.title == "v1" && open.webView?.isLoading == false })
        // As Zigzag quits: the open page is read and written down, with a tab saved without its history beside it.
        var read: [UUID: SavedSessionStorage.Saved]?
        SavedSessionStorage.capture([open, other], within: 2) { found, _ in read = found }
        #expect(await until { read != nil })
        let saved = try #require(read?[open.id])
        #expect(read?[other.id] == nil)
        #expect(saved.items == [["k", "v1"]])
        let bare = SavedSessionStorage.Saved(tab: UUID(), url: saved.url, origin: saved.origin, items: [["k", "bare"]])
        SavedSessionStorage.write([saved, bare], to: file)
        let history = open.interactionStateForSaving
        manager.invalidate()
        controller.window?.close()
        open.close()

        // The next launch.
        SavedSessionStorage.prepare(file, resumes: true, profile: open.profile.id)
        #expect(FileManager.default.fileExists(atPath: file.path))
        let space = Library.shared.spaces[0].id
        let restored = Tab(id: open.id, url: page, title: "Session", spaceID: space, interactionState: history)
        let withoutHistory = Tab(id: bare.tab, url: page, title: "Session", spaceID: space)
        let unrelated = Tab(url: page, title: "Session", spaceID: space)
        for tab in [restored, withoutHistory, unrelated] { SavedSessionStorage.restore(into: tab) }
        SavedSessionStorage.dropWaiting()
        #expect(restored.pageState?.session?.items == [["k", "v1"]])
        #expect(unrelated.pageState == nil)
        let next = TabManager(spaceID: space)
        next.adopt([restored, withoutHistory, unrelated], in: space)
        next.select(restored)
        let window = BrowserWindowController(tabManager: next, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { next.invalidate(); window.window?.close() }
        let served = server.served
        // Asked of the server again, the page's own script found what it had kept on its first run.
        #expect(await until { server.served > served && restored.webView?.isLoading == false && restored.webView?.title == "v1" })
        #expect(restored.pageState?.session == nil)
        next.select(withoutHistory)
        #expect(await until { withoutHistory.webView?.isLoading == false && withoutHistory.webView?.title == "bare" })
        next.select(unrelated)
        #expect(await until { unrelated.webView?.isLoading == false && unrelated.webView?.title?.hasPrefix("v") == true
            && unrelated.webView?.title != "v1" })
    }

    /// A site's data cleared, or the tab closed: what a sleeping tab keeps for the next launch goes too.
    @Test func clearingASitesDataDropsWhatTheNextLaunchWouldGetBack() async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("session")
        let (manager, sleeper, other, controller) = try sessionTabs(on: page)
        defer { manager.invalidate(); controller.window?.close() }
        #expect(await until { sleeper.webView?.title == "v1" && sleeper.webView?.isLoading == false })
        manager.select(other)
        sleeper.suspend(because: "test", chosen: true)
        #expect(await until { sleeper.isAsleep && sleeper.pageState?.session != nil })
        #expect(SavedSessionStorage.entry(for: sleeper)?.items == [["k", "v1"]])
        let store = try #require(sleeper.profile.storeIfMade)
        sleeper.forgetSession(in: store, site: "127.0.0.1")
        #expect(SavedSessionStorage.entry(for: sleeper) == nil)
        // Closed, it keeps nothing either.
        sleeper.close()
        #expect(SavedSessionStorage.entry(for: sleeper) == nil)
    }

    /// Clearing history isn't clearing a site's data: a sleeping tab keeps its sessionStorage, and the saved file stays.
    @Test func clearingHistoryKeepsWhatASleepingTabKept() async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("session")
        let (manager, sleeper, other, controller) = try sessionTabs(on: page)
        defer { manager.invalidate(); controller.window?.close() }
        #expect(await until { sleeper.webView?.title == "v1" && sleeper.webView?.isLoading == false })
        manager.select(other)
        sleeper.suspend(because: "test", chosen: true)
        #expect(await until { sleeper.isAsleep && sleeper.pageState?.session != nil })
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("history-session-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = SavedSessionStorage.file(in: folder)
        let saved = try #require(SavedSessionStorage.entry(for: sleeper))
        SavedSessionStorage.write([saved], to: file)
        let before = try Data(contentsOf: file)
        _ = HistoryStore(path: ":memory:", profile: sleeper.profile.id).remove()
        #expect(sleeper.pageState?.session?.items == [["k", "v1"]])
        #expect(try Data(contentsOf: file) == before)
    }

    /// The script puts the items back before the page's own scripts run, on its own origin only, and never over a key
    /// the page has.
    @Test func theSessionRestorerKeepsToItsOriginAndTheKeysThere() async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let base = try await server.start()
        let page = base.appendingPathComponent("session")
        let origin = String(base.absoluteString.dropLast())
        let quoted = "it's \"quoted\" </script> \u{2028}"
        func title(restoring session: PageState.Session, presetting: String? = nil) async throws -> (String?, Any?) {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            if let presetting {
                configuration.userContentController.addUserScript(WKUserScript(source: presetting, injectionTime: .atDocumentStart,
                                                                               forMainFrameOnly: true, in: .page))
            }
            configuration.userContentController.addUserScript(try #require(PageState.sessionRestorer(session)))
            let heard = Heard()
            configuration.userContentController.add(heard, contentWorld: .defaultClient, name: PageState.sessionMessage)
            let webView = WKWebView(frame: .zero, configuration: configuration)
            webView.load(URLRequest(url: page))
            #expect(await until { webView.title?.isEmpty == false && !webView.isLoading })
            let q = try? await webView.evaluateJavaScript("sessionStorage.getItem('q')")
            // It says it ran only on its own origin.
            #expect(heard.count == (session.origin == origin ? 1 : 0))
            return (webView.title, q)
        }
        let mine = PageState.Session(origin: origin, items: [["k", "kept"], ["q", quoted]])
        let (restored, q) = try await title(restoring: mine)
        #expect(restored == "kept")
        #expect(q as? String == quoted)
        let (elsewhere, _) = try await title(restoring: PageState.Session(origin: "https://a.example", items: [["k", "kept"]]))
        #expect(elsewhere?.hasPrefix("v") == true)
        let (own, _) = try await title(restoring: mine, presetting: "sessionStorage.setItem('k', 'the page')")
        #expect(own == "the page")
    }

    /// Sites are matched by registrable domain, as WebKit keeps their data.
    @Test func sitesAreMatchedAsWebKitKeepsTheirData() {
        #expect(SiteDataListing.site(of: "accounts.example.com") == SiteDataListing.site(of: "app.example.com"))
        #expect(SiteDataListing.site(of: "a.example.com") != SiteDataListing.site(of: "example.org"))
    }

    /// What a page's reader gives back: its sessionStorage only with an origin and something in it.
    @Test func aPageStateReadsItsSession() {
        let url = URL(string: "https://a.example/page")
        let read = PageState(["x": 0.0, "y": 0.0, "session": ["origin": "https://a.example", "items": [["k", "v"], ["bad"]]]], url: url)
        #expect(read?.session == PageState.Session(origin: "https://a.example", items: [["k", "v"]]))
        #expect(read?.withoutSession.session == nil)
        #expect(read?.withoutSession.url == read?.url)
        let empty = PageState(["x": 0.0, "y": 0.0, "session": ["origin": "https://a.example", "items": [[String]]()]], url: url)
        #expect(empty?.session == nil)
        #expect(PageState.reader.contains("sessionStorage") == false, "read only as a tab goes to sleep")
        #expect(PageState.sleepReader.contains("__darkreader__"))
    }

    /// A session with one item too big to carry still keeps the rest: a site's sign-in sits beside a big cache.
    @Test func aBigItemDoesntCostTheRestOfTheSession() async throws {
        let server = try VersionServer()
        defer { server.stop() }
        let page = try await server.start().appendingPathComponent("session")
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.load(URLRequest(url: page))
        #expect(await until { webView.title == "v1" && !webView.isLoading })
        _ = try await webView.evaluateJavaScript("""
        sessionStorage.setItem('big', 'x'.repeat(300000));
        sessionStorage.setItem('half', 'y'.repeat(150000));
        sessionStorage.setItem('more', 'z'.repeat(150000));
        sessionStorage.setItem('token', 't');
        true
        """)
        let read = try await webView.evaluateJavaScript(PageState.sleepReader, in: nil, contentWorld: .defaultClient)
        let session = try #require(PageState(try #require(read as? [String: Any]), url: page)?.session)
        let keys = Set(session.items.map { $0[0] })
        #expect(keys.isSuperset(of: ["k", "token"]))
        #expect(!keys.contains("big"))
        #expect(keys.intersection(["half", "more"]).count == 1, "the two halves don't both fit")
        #expect(session.items.reduce(0) { $0 + $1[0].count + $1[1].count } <= 250000)
    }

    private final class Heard: NSObject, WKScriptMessageHandler {
        var count = 0
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) { count += 1 }
    }

    private func sessionTabs(on page: URL) throws -> (TabManager, Tab, Tab, BrowserWindowController) {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let other = Tab(url: nil, title: "Other", spaceID: space)
        let sleeper = Tab(url: page, title: "Session", spaceID: space)
        manager.adopt([other, sleeper], in: space)
        manager.select(sleeper)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        return (manager, sleeper, other, controller)
    }

    /// A page you open may start sound on its own; the same page woken from sleep, or restored after a relaunch,
    /// waits for you (#493). Like YouTube, the page tries again once it's shown. The sound is silence.
    @Test func aWokenOrRestoredPageStartsNoSoundOnItsOwn() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("quiet-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Self.silentWAV().write(to: folder.appendingPathComponent("silent.wav"))
        let page = folder.appendingPathComponent("sound.html")
        try """
        <title>waiting</title><audio id="a" loop src="silent.wav"></audio>
        <script>
        const play = () => document.getElementById('a').play().then(() => document.title = 'played', () => document.title = 'blocked ' + document.visibilityState);
        play();
        document.addEventListener('visibilitychange', () => { if (!document.hidden) play(); });
        </script>
        """.write(to: page, atomically: true, encoding: .utf8)
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let other = Tab(url: nil, title: "Other", spaceID: space)
        let sleeper = Tab(url: page, title: "Sound", spaceID: space)
        let restored = Tab(url: page, title: "Sound", spaceID: space)
        restored.isRestored = true
        manager.adopt([other, sleeper, restored], in: space)
        manager.select(sleeper)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.window?.orderFrontRegardless()
        #expect(await until { sleeper.title == "played" })
        // A tab playing sound doesn't sleep, nor one whose sound followed you into the mini player.
        _ = await until { sleeper.isPlayingAudio }
        _ = try await sleeper.webView?.evaluateJavaScript("document.getElementById('a').pause()")
        #expect(await until { !sleeper.isPlayingAudio })
        manager.select(other)
        sleeper.suspend(because: "test", chosen: true)
        #expect(await until { sleeper.isAsleep })
        manager.select(sleeper)
        #expect(await until { sleeper.title.hasPrefix("blocked") }, "\(sleeper.title)")
        manager.select(restored)
        #expect(await until { restored.title.hasPrefix("blocked") }, "\(restored.title)")
        // Loading it yourself plays as before.
        restored.reload()
        #expect(await until { restored.title == "played" }, "\(restored.title)")
        _ = try await restored.webView?.evaluateJavaScript("document.getElementById('a').pause()")
    }

    /// WebKit brings a restored tab's page back from its cache however old, so a page changed since (its site's theme,
    /// a sign-in) came back as it was until reloaded. It's asked of the site again and keeps its history.
    @Test func aRestoredPageIsTheSitesPageNowNotWebKitsOldCopy() async throws {
        let server = try VersionServer()
        let base = try await server.start()
        defer { server.stop() }
        let page = base.appendingPathComponent("page")
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let first = Tab(url: page, title: "Page", spaceID: space)
        manager.adopt([first], in: space)
        manager.select(first)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        #expect(await until { first.title == "v1" }, "\(first.title)")
        let state = try #require(first.interactionStateForSaving)
        let restored = Tab(url: page, title: "Page", spaceID: space, interactionState: state)
        restored.isRestored = true
        manager.adopt([first, restored], in: space)
        // A version served from here on: the first tab's page can be asked for again too while the Mac is busy.
        let served = server.served
        manager.select(restored)
        #expect(await until { (Int(restored.title.dropFirst()) ?? 0) > served && restored.title.hasPrefix("v") }, "\(restored.title)")
        #expect(restored.webView?.backForwardList.backList.isEmpty == true)
        #expect(restored.webView?.url == page)
    }

    /// Late scrolls and mutations must not reach a previous step or a check that already timed out.
    @Test func restoredRoutesOnlyWatchTheCurrentStep() async throws {
        let webView = WKWebView()
        webView.loadHTMLString("<body></body>", baseURL: nil)
        try #require(await until { !webView.isLoading })
        let result = try await webView.callAsyncJavaScript("""
        const events = new EventTarget();
        const addEventListener = events.addEventListener.bind(events);
        const removeEventListener = events.removeEventListener.bind(events);
        const navigation = new EventTarget(), window = { navigation }, location = { href: '/start' };
        \(RestoredRoutes.watch)
        const missed = async (wait) => { \(RestoredRoutes.missed) };
        const visit = (path) => {
          location.href = path;
          events.dispatchEvent(new Event('popstate'));
          return window.__zigzagSteps.step;
        };
        const first = visit('/first');
        const second = visit('/second');
        events.dispatchEvent(new Event('scroll'));
        const third = visit('/third');
        const timedOut = await missed(0);
        // WebKit reported a step but no matching popstate arrived.
        location.href = '/fourth';
        const stale = await missed(0);
        document.body.append('late');
        await Promise.resolve();
        return [first.drawn, second.drawn, third.drawn, timedOut, stale];
        """, arguments: [:], in: nil, contentWorld: .defaultClient)
        #expect(result as? [Bool] == [false, true, false, true, false])
    }

    /// #611: WebKit doesn't tell a restored page of Back and Forward to the entries from before, so a site that draws
    /// its routes from the Navigation API (reddit) kept the old route up until reloaded. The route loads then, by
    /// button, menu and swipe; a page that draws routes from popstate, and a step to a heading, load nothing.
    @Test(arguments: ["button", "menu", "swipe", "relaunch", "pushed", "popstate", "seek", "shadowSeek", "frameSeek", "nestedFrameSeek", "heading"])
    func backInARestoredTabLoadsARouteThePageNeverDraws(way: String) async throws {
        let frameSeek = way == "frameSeek" || way == "nestedFrameSeek"
        let router: String
        switch way {
        case "frameSeek", "nestedFrameSeek":
            // The page can step through its own history without a click. Only its embedded player changes.
            router = """
            const frame = document.createElement('iframe');
            const nested = \(way == "nestedFrameSeek");
            const audio = '<audio preload="auto" src="data:audio/wav;base64,\(Self.silentWAV().base64EncodedString())"></audio>';
            frame.srcdoc = nested ? `<iframe srcdoc='${audio}'></iframe>` : audio;
            document.body.append(frame);
            addEventListener('popstate', () => {
              const host = nested ? frame.contentDocument.querySelector('iframe') : frame;
              const player = host.contentDocument.querySelector('audio');
              player.addEventListener('seeked', () => { window.drawn = location.pathname.slice(1); }, { once: true });
              player.currentTime = location.pathname === '/r1' ? 0.1 : 0.3;
            });
            """
        case "seek", "shadowSeek":
            // A chapter link can move the playhead without redrawing anything on the page.
            router = """
            const shadow = \(way == "shadowSeek");
            const player = document.createElement(shadow ? 'video' : 'audio');
            player.src = 'data:audio/wav;base64,\(Self.silentWAV().base64EncodedString())';
            player.preload = 'auto';
            const parent = shadow ? document.body.appendChild(document.createElement('div')).attachShadow({mode:'open'}) : document.body;
            parent.append(player);
            addEventListener('popstate', () => {
              player.addEventListener('seeked', () => { window.drawn = location.pathname.slice(1); }, { once: true });
              player.currentTime = location.pathname === '/r1' ? 0.1 : 0.3;
            });
            """
        case "popstate":
            router = "addEventListener('popstate', () => setTimeout(draw, 300));"
        default:
            router = """
            navigation.addEventListener('navigate', (e) => { if (e.canIntercept && !e.hashChange) e.intercept({ handler: async () => draw() }); });
            """
        }
        let handled = way == "popstate" || way == "seek" || way == "shadowSeek" || frameSeek
        let html = """
        <body style='margin:0'><h1 id='app'></h1><script>
        const draw = () => { document.title = window.drawn = document.getElementById('app').textContent = location.pathname.slice(1); };
        draw();
        \(router)
        </script>
        """
        let served = OSAllocatedUnfairLock(initialState: [String]())
        let server = try LocalPageServer { _, path in
            guard path.hasPrefix("/r") else { return LocalPageServer.Reply(status: "404 Not Found") }
            served.withLock { $0.append(path) }
            return .html(html)
        }
        let base = try await server.start()
        defer { server.stop() }
        let (manager, sleeper, other, controller) = try sessionTabs(on: base.appendingPathComponent("r1"))
        defer { controller.window?.close(); manager.invalidate() }
        func drawn(_ tab: Tab) async -> String { (try? await tab.webView?.evaluateJavaScript("window.drawn")) as? String ?? "none" }
        func shows(_ tab: Tab, _ route: String) async -> Bool {
            for _ in 0..<200 {
                if tab.webView?.url?.path == "/" + route, tab.webView?.isLoading == false, await drawn(tab) == route { return true }
                try? await Task.sleep(for: .milliseconds(20))
            }
            return false
        }
        #expect(await shows(sleeper, "r1"))
        try #require(await sleeper.webView?.evaluateJavaScript("typeof navigation") as? String == "object", "this WebKit has no Navigation API")
        _ = try await sleeper.webView?.evaluateJavaScript(way == "heading" ? "location.hash = 'end'; ''" : "history.pushState(null, '', '/r2'); draw(); ''")
        #expect(await until { sleeper.canGoBack })
        var tab = sleeper
        if way == "relaunch" {
            let state = try #require(sleeper.interactionStateForSaving)
            tab = Tab(url: base.appendingPathComponent("r2"), title: "r2", spaceID: sleeper.spaceID, interactionState: state)
            tab.isRestored = true
            manager.adopt([other, sleeper, tab], in: sleeper.spaceID)
            manager.select(tab)
        } else {
            manager.select(other)
            sleeper.suspend(because: "test", chosen: true)
            #expect(await until { sleeper.isAsleep })
            manager.select(sleeper)
        }
        #expect(await shows(tab, way == "heading" ? "r1" : "r2"))
        let web = try #require(tab.webView as? BrowserWebView)
        // The page asked for again as it came back is here.
        try await Task.sleep(for: .milliseconds(500))
        if way == "pushed" {
            // A page opened since the wake, then Back to the one it woke on.
            _ = try await web.evaluateJavaScript("history.pushState(null, '', '/r3'); draw(); ''")
            #expect(await shows(tab, "r3"))
            tab.goBack()
            #expect(await shows(tab, "r2"))
            #expect(tab.canGoBack && tab.canGoForward, "the history is kept")
            #expect(served.withLock { $0.last } == "/r2")
            return
        }
        if way == "shadowSeek" {
            // Discover the component as Zigzag does when playback starts.
            _ = try await web.callAsyncJavaScript("window.__zigzagVideos.look()", arguments: [:], in: nil, contentWorld: .defaultClient)
        }
        let before = served.withLock { $0.count }
        func step(_ direction: Int) throws {
            switch way {
            case "menu":
                let list = web.backForwardList
                tab.go(to: try #require(direction < 0 ? list.backItem : list.forwardItem))
            case "swipe":
                let now = ProcessInfo.processInfo.systemUptime
                web.swipeNavigator.touchBegan(direction: direction)
                web.swipeNavigator.touchMoved(dx: CGFloat(-direction) * 60, at: now)
                web.swipeNavigator.touchMoved(dx: CGFloat(-direction) * 200, at: now + 0.03)
                web.swipeNavigator.touchEnded(at: now + 0.04, cancelled: false)
            default: if direction < 0 { tab.goBack() } else { tab.goForward() }
            }
        }
        if way == "heading" {
            try step(-1)
            #expect(await until { web.url?.fragment == nil })
            try await Task.sleep(for: .milliseconds(1500))
            #expect(served.withLock { $0.count } == before, "a step to a heading loads nothing")
            return
        }
        for (direction, route) in [(-1, "r1"), (1, "r2")] {
            if frameSeek {
                _ = try await web.evaluateJavaScript(direction < 0 ? "history.back(); ''" : "history.forward(); ''")
            } else {
                try step(direction)
            }
            if way == "swipe" {
                #expect(await until { web.swipeNavigator.isCarryingOn })
                #expect(await until(10) { !web.swipeNavigator.isCarryingOn })
                #expect(await drawn(tab) == route, "the swipe's picture went before \(route) was drawn")
            }
            let came = await shows(tab, route), showing = await drawn(tab)
            #expect(came, "\(way): at \(web.url?.path ?? "none") the page shows \(showing)")
            #expect(tab.url?.path == "/" + route)
            #expect(direction < 0 ? tab.canGoForward && !tab.canGoBack : tab.canGoBack && !tab.canGoForward, "the history is kept")
            try await Task.sleep(for: .milliseconds(handled ? 1500 : 300))
        }
        #expect(served.withLock { Array($0.dropFirst(before)) } == (handled ? [] : ["/r1", "/r2"]))
    }

    @Test func onlyARestoredWebPageFetchedWithGetIsAskedAgain() throws {
        let page = try #require(URL(string: "https://example.com/a"))
        #expect(Tab.revalidatesRestoredPage(url: page, method: "GET", type: .backForward))
        #expect(Tab.revalidatesRestoredPage(url: page, method: nil, type: .backForward))
        #expect(!Tab.revalidatesRestoredPage(url: page, method: "POST", type: .backForward))
        #expect(!Tab.revalidatesRestoredPage(url: page, method: "GET", type: .other))
        #expect(!Tab.revalidatesRestoredPage(url: URL(fileURLWithPath: "/tmp/a.html"), method: "GET", type: .backForward))
        #expect(!Tab.revalidatesRestoredPage(url: URL(string: "zigzag://settings"), method: "GET", type: .backForward))
    }

    /// Half a second of 16-bit mono silence: too short for WebKit to make the test host the Mac's Now Playing app.
    private static func silentWAV() -> Data {
        let rate: UInt32 = 8000, bytes = rate
        var data = Data()
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        data.append(contentsOf: Array("RIFF".utf8)); put(UInt32(36 + bytes)); data.append(contentsOf: Array("WAVEfmt ".utf8))
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(rate); put(rate * 2); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(bytes)
        data.append(Data(count: Int(bytes)))
        return data
    }

    /// Settings keeps its view when it sleeps, so closing the tab in front of it doesn't rebuild it (#357).
    @Test func aSleepingSettingsTabKeepsItsSettingsView() throws {
        let url = try #require(URL(string: "zigzag://settings"))
        let tab = Tab(url: url, title: "Settings", spaceID: UUID())
        tab.load(url)
        let view = try #require(tab.settingsView)
        tab.suspend(because: "test")
        #expect(tab.settingsView === view)
        tab.close()
    }
}

/// `/page` is titled with how many times it was asked for ("v1", "v2"); WebKit keeps it in its cache, stale at once.
nonisolated private final class VersionServer: @unchecked Sendable {
    let listener: NWListener
    private let count = OSAllocatedUnfairLock(initialState: 0)
    /// How many pages it has served.
    var served: Int { count.withLock { $0 } }
    private let queue = DispatchQueue(label: "zigzag.tests.version-server")

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
        let queue = queue, served = count
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            Self.receive(connection, bytes: Data(), served: served)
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

    func stop() { listener.cancel() }

    private static func receive(_ connection: NWConnection, bytes: Data, served: OSAllocatedUnfairLock<Int>) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, complete, error in
            var bytes = bytes
            if let data { bytes.append(data) }
            guard let boundary = bytes.range(of: Data("\r\n\r\n".utf8)) else {
                if !complete && error == nil && bytes.count < 65536 { receive(connection, bytes: bytes, served: served) } else { connection.cancel() }
                return
            }
            let lines = String(decoding: bytes[..<boundary.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            let line = lines.first ?? ""
            let path = line.components(separatedBy: " ").dropFirst().first ?? "/"
            let head: String, body: Data
            switch path {
            case "/page":
                let n = served.withLock { $0 += 1; return $0 }
                body = Data("<title>v\(n)</title><p>v\(n)".utf8)
                head = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nCache-Control: max-age=0\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            case "/session", "/slowsession":
                // Titled with what its sessionStorage kept: the version first served into it.
                let n = served.withLock { $0 += 1; return $0 }
                body = Data("<title></title><script>sessionStorage.k ||= 'v\(n)'; document.title = sessionStorage.k;</script>".utf8)
                head = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nCache-Control: no-store\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            case "/account":
                // Sets a session cookie on the first visit; titled "in" or "out" by the request's cookie, then sessionStorage.
                let n = served.withLock { $0 += 1; return $0 }
                let signedIn = lines.contains { $0.lowercased().hasPrefix("cookie:") && $0.contains("sid=1") }
                body = Data("<title></title><script>sessionStorage.k ||= 'v\(n)'; document.title = '\(signedIn ? "in" : "out") ' + sessionStorage.k;</script>".utf8)
                let cookie = n == 1 ? "Set-Cookie: sid=1; Path=/; HttpOnly\r\n" : ""
                head = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nCache-Control: no-store\r\n\(cookie)Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            case "/app":
                // A sign-in as Microsoft's MSAL does it: the app keeps its token in its sessionStorage, gets it from a
                // sign-in page on another origin, and renews it in a frame from there (its own sessionStorage, kept
                // for this app's tab). Titled "in <token> <frame's>".
                body = Data("""
                <title></title><body><script>
                const code = new URLSearchParams(location.hash.slice(1)).get('code');
                if (code) { sessionStorage.token = code; history.replaceState(null, '', location.pathname); }
                if (!sessionStorage.token) {
                  location.replace(`http://localhost:${location.port}/login?back=` + encodeURIComponent(location.href));
                } else {
                  addEventListener('message', (e) => { document.title = 'in ' + sessionStorage.token + ' ' + e.data; });
                  const frame = document.createElement('iframe');
                  frame.src = `http://localhost:${location.port}/silent`;
                  document.body.appendChild(frame);
                }
                </script>
                """.utf8)
                head = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nCache-Control: no-store\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            case let login where login.hasPrefix("/login"):
                // Signs you in with a session cookie and this tab's sign-in state, and sends you back with a code;
                // "/login?peek" is titled with both instead.
                let n = served.withLock { $0 += 1; return $0 }
                let signedIn = lines.contains { $0.lowercased().hasPrefix("cookie:") && $0.contains("sso=1") }
                body = Data("""
                <title></title><script>
                sessionStorage.state ||= 's\(n)';
                const back = new URLSearchParams(location.search).get('back');
                if (back) location.replace(back + '#code=c\(n)');
                else document.title = 'peek \(signedIn ? "in" : "out") ' + sessionStorage.state;
                </script>
                """.utf8)
                head = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nCache-Control: no-store\r\nSet-Cookie: sso=1; Path=/; HttpOnly\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            case "/silent":
                let n = served.withLock { $0 += 1; return $0 }
                body = Data("<script>sessionStorage.refresh ||= 'r\(n)'; parent.postMessage(sessionStorage.refresh, '*');</script>".utf8)
                head = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nCache-Control: no-store\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            default:
                body = Data("not found".utf8)
                head = "HTTP/1.1 404 Not Found\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
            }
            if path == "/slowsession" {
                // Headers first, the page later, as a page streamed from a busy site comes: WebKit commits before it runs.
                connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in
                    DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) {
                        connection.send(content: body, completion: .contentProcessed { _ in connection.cancel() })
                    }
                })
                return
            }
            connection.send(content: Data(head.utf8) + body, completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
