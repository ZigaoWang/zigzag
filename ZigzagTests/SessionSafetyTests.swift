import AppKit
import Foundation
import Testing
@testable import Zigzag

/// The saved session survives what could replace or lose it: a window opened while none is, a file cut short, a
/// space removed elsewhere, a write that failed, a read that failed for a moment.
@MainActor @Suite(.serialized) struct SessionSafetyTests {
    /// Lets what was queued on the main queue run, a few turns deep.
    private func settle() async {
        for _ in 0..<3 {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in DispatchQueue.main.async { done.resume() } }
        }
    }

    private func everyday(_ windows: WindowManager) -> [BrowserWindowController] {
        windows.controllers.filter { !$0.tabManager.isPrivate }
    }

    /// Starts with no browser window open: a window another test in this process left open is closed first, and
    /// named, so the test that left it can be found.
    private func closeLeftoverWindows(_ windows: WindowManager) async throws {
        let left = everyday(windows)
        if !left.isEmpty {
            print("SessionSafetyTests: \(left.count) windows left open before this test: \(left.map { $0.tabManager.allTabs.map { $0.url?.absoluteString ?? "-" } })")
            left.forEach { $0.window?.close() }
            await settle()
        }
        try #require(everyday(windows).isEmpty)
    }

    // MARK: A window opened while none is

    /// Each way something outside the browser windows asks for one.
    enum Asker: String, CaseIterable, CustomTestStringConvertible {
        /// A link Zigzag Mini's page opens in a new window.
        case miniLink
        /// The same from an installed site, or a page's request for a new window in either (`newWindowKeepingSession`).
        case linkInNewWindow
        /// AppleScript's `make new window`, or a tab for AppleScript, an AI app or an extension with no window open.
        case windowForATab
        var testDescription: String { rawValue }
    }

    /// tabs.md: "Every browser window closed while Zigzag runs, then a link opened in a new window ... → the saved
    /// windows come back first".
    @Test(arguments: Asker.allCases)
    func everyWayToOpenAWindowBringsBackTheSessionFirst(_ asker: Asker) async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        try await closeLeftoverWindows(windows)
        try #require(!windows.freshStartUnused && !windows.sessionWaiting)
        // A window with one tab, closed: its tab is the session kept for next time.
        let kept = windows.newWindow(url: URL(string: "http://127.0.0.1:9/session/kept")!, showCommandBar: false, placement: .behind)
        let keptID = try #require(kept.tabManager.selectedTab?.id)
        kept.window?.close()
        await settle()
        try #require(everyday(windows).isEmpty)
        let link = URL(string: "http://127.0.0.1:9/session/link")!
        switch asker {
        case .miniLink:
            let mini = MiniWindowController.open(url: URL(string: "http://127.0.0.1:9/session/mini")!)
            mini.tab(mini.tab, openURL: link, disposition: .newWindow)
            mini.window?.close()
        case .linkInNewWindow:
            windows.newWindowKeepingSession(url: link, by: .page)
        case .windowForATab:
            windows.newWindowKeepingSession().tabManager.newTab(url: link)
        }
        await settle()
        let open = everyday(windows)
        defer { open.forEach { $0.window?.close() } }
        // One window: the saved one, the link a tab in it.
        #expect(open.count == 1)
        let tabs = open.first?.tabManager.allTabs ?? []
        #expect(tabs.contains { $0.id == keptID })
        #expect(tabs.contains { $0.url?.path == "/session/link" })
        // Saved now, the session still has the tab it kept.
        windows.saveNow(synchronously: true)
        let saved = try #require(JSONStore.load(SessionState.self, from: Paths.session))
        #expect(WindowManager.tabIDs(of: saved).contains(keptID))
    }

    /// The link's page is signed in on its own profile, whichever space the window came back on.
    @Test func aLinkThatBringsBackTheSessionOpensOnItsPagesProfile() async throws {
        let windows = WindowManager.shared, library = Library.shared
        let before = library.snapshot
        let profile = library.addProfile(name: "Session link")
        let work = library.addSpace(name: "Session link", profile: profile.id).id
        defer {
            windows.forgetClosedForTesting()
            library.removeProfile(profile.id)
            library.finishedRemovingProfile(profile.id)
            library.restore(before)
        }
        try await closeLeftoverWindows(windows)
        try #require(!windows.freshStartUnused && !windows.sessionWaiting)
        let home = library.spaces[0].id
        let kept = windows.newWindow(url: URL(string: "http://127.0.0.1:9/session/home")!, spaceID: home, showCommandBar: false, placement: .behind)
        kept.window?.close()
        await settle()
        try #require(everyday(windows).isEmpty)
        let link = URL(string: "http://127.0.0.1:9/session/link")!
        let made = windows.newWindowKeepingSession(url: link, by: .page, profile: Profiles.shared.profile(forSpace: work))
        defer { everyday(windows).forEach { $0.window?.close() } }
        #expect(made.tabManager.tabs(in: home).map(\.url?.path) == ["/session/home"])
        #expect(made.tabManager.currentSpaceID == work)
        #expect(made.tabManager.selectedTab?.url == link)
    }

    /// tabs.md: "The same for AppleScript's `make new window` with no address → the window it gets is the one that
    /// came back, on a new tab of its own".
    @Test func aScriptedWindowGetsATabOfItsOwn() async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        try await closeLeftoverWindows(windows)
        try #require(!windows.freshStartUnused && !windows.sessionWaiting)
        let kept = windows.newWindow(url: URL(string: "http://127.0.0.1:9/session/yours")!, showCommandBar: false, placement: .behind)
        let keptID = try #require(kept.tabManager.selectedTab?.id)
        kept.window?.close()
        await settle()
        try #require(everyday(windows).isEmpty)
        // As `make new window` does.
        let made = windows.newWindowKeepingSession(url: nil, ownTab: true)
        await settle()
        defer { everyday(windows).forEach { $0.window?.close() } }
        #expect(made.tabManager.allTabs.contains { $0.id == keptID })
        let shown = try #require(made.tabManager.selectedTab)
        #expect(shown.id != keptID)
        #expect(shown.url == nil)
    }

    /// The answer shows in a browser window, so one opens first, with the session in it.
    @Test func checkForUpdatesWithNoWindowOpenAnswersInOne() async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        try await closeLeftoverWindows(windows)
        try #require(!windows.freshStartUnused && !windows.sessionWaiting)
        let kept = windows.newWindow(url: URL(string: "http://127.0.0.1:9/session/updates")!, showCommandBar: false, placement: .behind)
        let keptID = try #require(kept.tabManager.selectedTab?.id)
        kept.window?.close()
        await settle()
        try #require(everyday(windows).isEmpty)
        let delegate = try #require(NSApp.delegate as? AppDelegate)
        delegate.checkForUpdates(nil)
        defer { everyday(windows).forEach { $0.window?.close() } }
        let window = try #require(everyday(windows).first)
        #expect(everyday(windows).count == 1)
        #expect(window.tabManager.allTabs.contains { $0.id == keptID })
        #expect(window.root.overlay.subviews.contains { $0 is ToastView })
    }

    // MARK: The order tabs were used

    /// shortcuts.md: "Quit and open again → ⌃Tab goes through the tabs in the order you used them, whatever space they're
    /// in, pinned pages and favorites included".
    @Test func recentTabsComeBackInTheOrderTheyWereUsed() async throws {
        let windows = WindowManager.shared, before = Library.shared.snapshot
        defer { windows.forgetClosedForTesting(); Library.shared.restore(before) }
        try await closeLeftoverWindows(windows)
        try #require(!windows.freshStartUnused && !windows.sessionWaiting)
        let spaces = [Library.shared.spaces[0].id, Library.shared.addSpace(name: "Second").id, Library.shared.addSpace(name: "Third").id]
        let address = URL(string: "http://127.0.0.1:9/recent")!
        let pinned = try #require(Library.shared.addBookmark(url: address, title: "Pinned", to: spaces[1]))
        let window = windows.newWindow(url: address.appendingPathComponent("0"), spaceID: spaces[0], showCommandBar: false, placement: .behind)
        defer { everyday(windows).forEach { $0.window?.close() } }
        let manager = window.tabManager
        let first = try #require(manager.selectedTab)
        let others = spaces.map { manager.newTab(url: address.appendingPathComponent($0.uuidString), spaceID: $0, select: false) }
        // Back and forth between the spaces and a pinned page, ending in the first one.
        for tab in [others[1], others[0], others[2]] { manager.select(tab) }
        manager.openBookmark(pinned)
        for tab in [others[2], first] { manager.select(tab) }
        // One that came from another Mac since: here, but never used.
        manager.adopt([Tab(url: address.appendingPathComponent("synced"), title: "Synced", spaceID: spaces[1])], in: spaces[1])
        let used = manager.recentTabs.map(\.id)
        try #require(used.count == 6)
        window.window?.close()
        await settle()
        try #require(everyday(windows).isEmpty)
        windows.reopen()
        let back = try #require(everyday(windows).first)
        #expect(back.tabManager.recentTabs.map(\.id) == used)
    }

    // MARK: Several windows

    /// A window out of the way with one tab, at `/session/<name>`.
    private func makeWindow(_ name: String, isPrivate: Bool = false) -> BrowserWindowController {
        WindowManager.shared.newWindow(url: URL(string: "http://127.0.0.1:9/session/\(name)")!, showCommandBar: false, isPrivate: isPrivate, placement: .behind)
    }

    /// How the saved windows come back.
    enum Comeback: String, CaseIterable, CustomTestStringConvertible {
        /// Zigzag opens again, after a quit or an update.
        case launch
        /// A link in a new window from Zigzag Mini or an installed site, with no window open.
        case linkInNewWindow
        /// ⌘N after a launch for Zigzag Mini alone.
        case newWindowAfterMini
        var testDescription: String { rawValue }
    }

    /// tabs.md: "Quit and open again, or restart for an update, with several windows open → the one you used last is in
    /// front".
    @Test(arguments: Comeback.allCases)
    func theWindowUsedLastComesBackInFront(_ comeback: Comeback) async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        try await closeLeftoverWindows(windows)
        try #require(!windows.freshStartUnused && !windows.sessionWaiting)
        let made = ["main", "side", "third"].map { makeWindow($0) }
        let ids = made.compactMap { $0.tabManager.selectedTab?.id }
        // Back in the first one made as Zigzag quits.
        for window in made.reversed() { windows.windowBecameKey(window) }
        windows.saveNow(synchronously: true)
        let saved = try #require(JSONStore.load(SessionState.self, from: Paths.session))
        made.forEach { $0.window?.close() }
        await settle()
        windows.forgetClosedForTesting()
        try #require(everyday(windows).isEmpty)
        // What the quit left for the next launch.
        windows.finishSaving()
        try #require(JSONStore.save(saved, to: Paths.session))
        let link = URL(string: "http://127.0.0.1:9/session/link")!
        switch comeback {
        case .launch: #expect(windows.restoreSession())
        case .linkInNewWindow: windows.newWindowKeepingSession(url: link, by: .page)
        case .newWindowAfterMini:
            windows.sessionWaiting = true
            windows.newWindow()
        }
        let back = everyday(windows)
        defer { back.forEach { $0.window?.close() } }
        // In the order saved: with shared tabs, the first carries the list.
        try #require(back.count == made.count)
        for (window, id) in zip(back, ids) { #expect(window.tabManager.allTabs.contains { $0.id == id }) }
        #expect(windows.keyController === back[0])
        #expect(StayBehind.madeKey === back[0].window)
        // A link waiting at launch joins it.
        if comeback != .linkInNewWindow { windows.openHandedOff(link) }
        #expect(back.map { $0.tabManager.allTabs.contains { $0.url == link } } == [true, false, false])
    }

    /// tabs.md: "The last window closed and brought back by a click on the Dock icon → it's no longer among the closed
    /// windows".
    @Test func aWindowTheDockBroughtBackIsntReopenedAgain() async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        try await closeLeftoverWindows(windows)
        windows.forgetClosedForTesting()
        try #require(!windows.freshStartUnused && !windows.sessionWaiting)
        let kept = makeWindow("kept")
        let keptID = try #require(kept.tabManager.selectedTab?.id)
        kept.window?.close()
        await settle()
        try #require(everyday(windows).isEmpty)
        // As a click on the Dock icon does.
        windows.reopen()
        defer { everyday(windows).forEach { $0.window?.close() } }
        let back = try #require(everyday(windows).first)
        let manager = back.tabManager
        // Its tab closes while the window stays open on another.
        manager.newTab(url: URL(string: "http://127.0.0.1:9/session/other")!)
        manager.close(try #require(manager.tab(with: keptID)))
        #expect(windows.recentlyClosedWindows.isEmpty)
        // ⇧⌘T brings the tab back, and there's nothing more to bring back.
        windows.reopenLastClosed(from: manager)
        #expect(manager.allTabs.contains { $0.url?.path == "/session/kept" })
        #expect(!windows.canReopenLastClosed(from: manager))
        #expect(everyday(windows).count == 1)
    }

    /// tabs.md: "The same for one History › Reopen Last Session brings back; one that had more tabs when it closed stays
    /// among them, so none is lost".
    @Test func aWindowReopenLastSessionBroughtBackIsntReopenedAgain() async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        try await closeLeftoverWindows(windows)
        windows.forgetClosedForTesting()
        try #require(!windows.freshStartUnused && !windows.sessionWaiting)
        let files = Files(dir: try folder())
        defer { try? FileManager.default.removeItem(at: files.dir) }
        // Two windows of the session a fresh start passed over, brought back once already, beside the fresh one.
        let fresh = makeWindow("fresh"), kept = makeWindow("kept"), grown = makeWindow("grown")
        defer { everyday(windows).forEach { $0.window?.close() } }
        let old = try [kept, grown].map { try #require($0.tabManager.selectedTab?.id) }
        windows.saveNow(synchronously: true)
        var passedOver = try #require(JSONStore.load(SessionState.self, from: Paths.session))
        passedOver.windows.removeAll { WindowManager.tabIDs(of: SessionState(windows: [$0])).isDisjoint(with: old) }
        try #require(passedOver.windows.count == 2 && JSONStore.save(passedOver, to: files.session))
        // Closed again, one with a tab opened since.
        grown.tabManager.newTab(url: URL(string: "http://127.0.0.1:9/session/since")!)
        kept.window?.close()
        grown.window?.close()
        await settle()
        try #require(windows.recentlyClosedWindows.count == 2 && everyday(windows).count == 1)
        windows.reopenLastSession(kept: files.session, keptTabStates: files.dir.appendingPathComponent("Kept", isDirectory: true), tabStates: files.tabStates)
        let back = everyday(windows).filter { $0 !== fresh }
        try #require(back.count == 2)
        // Their old tabs close while the windows stay open on others.
        for (window, id) in zip(back, old) {
            window.tabManager.newTab(url: URL(string: "http://127.0.0.1:9/session/other")!)
            window.tabManager.close(try #require(window.tabManager.tab(with: id)))
        }
        #expect(windows.recentlyClosedWindows.map(\.tabCount) == [2])
    }

    /// tabs.md: "Another window closed before that one → its tabs keep their pictures, for when it's reopened".
    @Test func aWindowStillClosedKeepsItsTabsPictures() async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        try await closeLeftoverWindows(windows)
        windows.forgetClosedForTesting()
        try #require(!windows.freshStartUnused && !windows.sessionWaiting)
        let first = makeWindow("first"), last = makeWindow("last")
        let firstID = try #require(first.tabManager.selectedTab?.id), lastID = try #require(last.tabManager.selectedTab?.id)
        first.window?.close()
        last.window?.close()
        await settle()
        try #require(everyday(windows).isEmpty)
        let gone = UUID()
        defer { [firstID, lastID, gone].forEach(SnapshotStore.remove) }
        savePictures(of: [firstID, lastID, gone])
        windows.reopen()
        defer { everyday(windows).forEach { $0.window?.close() } }
        #expect(hasPicture(firstID) && hasPicture(lastID))
        #expect(!hasPicture(gone))
        #expect(windows.canReopenClosedWindow)
    }

    /// tabs.md: "With On launch set to Start Fresh, so do the tabs of the session History › Reopen Last Session brings
    /// back".
    @Test func theSessionAFreshStartPassedOverKeepsItsTabsPictures() async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        try await closeLeftoverWindows(windows)
        try #require(!windows.freshStartUnused && !windows.sessionWaiting)
        let last = makeWindow("last")
        last.window?.close()
        await settle()
        try #require(everyday(windows).isEmpty)
        let suite = "ZigzagKeptPicturesTests-\(UUID().uuidString)", scratch = try #require(UserDefaults(suiteName: suite))
        let defaults = LaunchChoice.defaults, passedOver = try? Data(contentsOf: Paths.previousSession)
        LaunchChoice.defaults = scratch
        defer {
            LaunchChoice.defaults = defaults
            scratch.removeScratchSuite(suite)
            if let passedOver { try? passedOver.write(to: Paths.previousSession) } else { try? FileManager.default.removeItem(at: Paths.previousSession) }
        }
        LaunchChoice.choice = .fresh
        let kept = UUID(), gone = UUID()
        defer { [kept, gone].forEach(SnapshotStore.remove) }
        try #require(JSONStore.save(session([kept]), to: Paths.previousSession))
        savePictures(of: [kept, gone])
        windows.reopen()
        defer { everyday(windows).forEach { $0.window?.close() } }
        #expect(hasPicture(kept))
        #expect(!hasPicture(gone))
    }

    private func savePictures(of ids: [UUID]) {
        let picture = NSImage(size: NSSize(width: 8, height: 8), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            return true
        }
        for id in ids { SnapshotStore.save(picture, for: id) }
    }

    /// Whether a tab's picture is on disk, once what's queued is written or removed.
    private func hasPicture(_ id: UUID) -> Bool {
        SnapshotStore.finishWriting()
        return FileManager.default.fileExists(atPath: SnapshotStore.file(id).path)
    }

    /// tabs.md: "With a private window in front, a link from another app that opens in a tab ... → the browser window you
    /// used last that isn't private".
    @Test func withAPrivateWindowInFrontLinksGoToTheWindowUsedLast() async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        try await closeLeftoverWindows(windows)
        windows.forgetClosedForTesting()
        // Neither the first made nor the last: the one used last is in between.
        let oldest = makeWindow("oldest"), used = makeWindow("used"), newest = makeWindow("newest"), closing = makeWindow("closing")
        let secret = makeWindow("secret", isPrivate: true)
        defer { [oldest, used, newest, secret].forEach { $0.window?.close() } }
        // A tab closed in a window closed since.
        let closed = closing.tabManager.newTab(url: URL(string: "http://127.0.0.1:9/session/closed")!)
        closing.tabManager.close(closed)
        closing.window?.close()
        for window in [newest, oldest, used, secret] { windows.windowBecameKey(window) }
        try #require(windows.keyController === secret)
        func has(_ path: String) -> [Bool] {
            [oldest, used, newest, secret].map { $0.tabManager.allTabs.contains { $0.url?.path == path } }
        }
        #expect(MiniQuickOpen.tabs === used.tabManager)
        if #available(macOS 15.4, *) { #expect(ExtensionHost.windowForPages === used) }
        windows.openHandedOff(URL(string: "http://127.0.0.1:9/session/link")!)
        #expect(has("/session/link") == [false, true, false, false])
        let page = ArcImporter.OpenPage(url: URL(string: "http://127.0.0.1:9/session/imported")!, title: "Imported")
        #expect(ArcImporter.openInWindow([(space: nil, tabs: [ArcImporter.OpenTab(pages: [page])])]) == 1)
        #expect(has("/session/imported") == [false, true, false, false])
        let record = try #require(windows.recentlyClosed.tabs.last { $0.url?.path == "/session/closed" })
        #expect(windows.reopenClosedTab(record.id))
        #expect(has("/session/closed") == [false, true, false, false])
        // With none of them on this desktop, a Mini's page goes there too.
        for window in [oldest, used, newest] { window.window?.orderOut(nil) }
        #expect(MiniWindowController.browserWindow() === used)
    }

    /// tabs.md: "The browser window in front closed with a Zigzag Mini behind it → a link that opens in a tab goes to the
    /// browser window you used before that one".
    @Test func onceTheWindowInFrontClosesLinksGoToTheOneUsedBeforeIt() async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        try await closeLeftoverWindows(windows)
        let used = makeWindow("used"), newest = makeWindow("newest"), front = makeWindow("front")
        defer { [used, newest].forEach { $0.window?.close() } }
        for window in [newest, used, front] { windows.windowBecameKey(window) }
        try #require(windows.keyController === front)
        front.window?.close()
        await settle()
        #expect(windows.keyController === used)
        let link = URL(string: "http://127.0.0.1:9/session/link")!
        windows.openHandedOff(link)
        #expect([used, newest].map { $0.tabManager.allTabs.contains { $0.url == link } } == [true, false])
    }

    // MARK: The welcome

    /// A first launch: the welcome up and its browser window waiting behind it, unseen. The welcome is an empty window
    /// here, as the real one loads pictures from the web.
    private func withTheWelcomeUp(_ body: (_ waiting: BrowserWindowController, _ welcome: NSWindow) throws -> Void) async throws {
        let windows = WindowManager.shared, defaults = UserDefaults.standard, key = "ImportOfferDismissed"
        defer { windows.forgetClosedForTesting() }
        try await closeLeftoverWindows(windows)
        let dismissed = defaults.bool(forKey: key), used = WindowManager.hasBeenUsed
        defer {
            defaults.set(dismissed, forKey: key)
            WindowManager.hasBeenUsed = used
        }
        defaults.set(true, forKey: key)
        let waiting = windows.newWindow(showCommandBar: false, placement: .behind)
        defer { everyday(windows).forEach { $0.window?.close() } }
        waiting.window?.orderOut(nil)
        let welcome = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        welcome.isReleasedWhenClosed = false
        WelcomeWindowController.shared = WelcomeWindowController(window: welcome)
        defer {
            WelcomeWindowController.shared = nil
            welcome.close()
        }
        WindowManager.hasBeenUsed = false
        defaults.removeObject(forKey: key)
        try #require(WindowManager.needsOnboarding)
        try body(waiting, welcome)
    }

    /// getting-started.md: "⌘N, New Window in the Dock icon's menu or a click on the Dock icon, with the welcome up →
    /// the welcome comes forward and no other window is made".
    @Test func askingForAWindowDuringTheWelcomeMakesNone() async throws {
        try await withTheWelcomeUp { waiting, welcome in
            let app = try #require(NSApp.delegate as? AppDelegate)
            let asks: [(name: String, ask: () -> Void)] = [
                ("⌘N", { app.newWindow(nil) }),
                ("the Dock icon", { _ = app.applicationShouldHandleReopen(NSApp, hasVisibleWindows: true) }),
            ]
            for (name, ask) in asks {
                welcome.orderOut(nil)
                ask()
                let open = everyday(WindowManager.shared)
                #expect(open.count == 1 && open.first === waiting, "\(name) made another window")
                #expect(welcome.isVisible, "\(name) left the welcome where it was")
                #expect(waiting.window?.isVisible == false, "\(name) showed the window early")
            }
        }
    }

    /// getting-started.md: "⌘N from a browser window open in front of the welcome → a new window, as usual".
    @Test func aNewWindowInFrontOfTheWelcomeIsShown() async throws {
        try await withTheWelcomeUp { first, _ in
            first.window?.orderFront(nil)
            let made = WindowManager.shared.newWindow(showCommandBar: false)
            #expect(made !== first)
            #expect(made.window?.isVisible == true)
            // You're browsing now: the next launch brings both back rather than the welcome.
            #expect(!WindowManager.needsOnboarding)
        }
    }

    // MARK: Files that can't be read

    /// A folder of its own, removed afterwards.
    private func folder() throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("SessionSafety-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func setAside(in folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.contains(".unreadable-") }
    }

    /// An unreadable Library.json is set aside and said, so the toast at launch can tell you; a missing one isn't.
    @Test func anUnreadableLibraryIsSetAsideAndSaid() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Library.json")
        #expect(!Library.read(file).wasSetAside)
        try Data("{\"spaces\": [".utf8).write(to: file)
        let read = Library.read(file)
        #expect(read.stored == nil)
        #expect(read.wasSetAside)
        #expect(!read.wasNewer)
        #expect(try setAside(in: dir).count == 1)
    }

    /// A Library.json that decodes with no spaces is never one Zigzag wrote: set aside like an unreadable file, never
    /// saved over, so the toast at launch can tell you and the kept file or a backup can bring it back.
    @Test func aDecodableLibraryWithNoSpacesIsSetAside() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Library.json")
        let stored = Library.Stored(spaces: [], favorites: [Bookmark(url: URL(string: "https://example.com")!, title: "Kept")],
                                    siteRoutes: nil, favoriteSplits: nil, searchEngine: .kagi, importedFromArc: true)
        let bytes = try #require(JSONStore.encode(stored))
        #expect(JSONStore.decode(Library.Stored.self, from: bytes) != nil)
        try bytes.write(to: file)
        let read = Library.read(file)
        #expect(read.stored == nil)
        #expect(read.wasSetAside)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let aside = try setAside(in: dir)
        #expect(aside.count == 1)
        let kept = try #require(aside.first)
        #expect(try Data(contentsOf: dir.appendingPathComponent(kept)) == bytes)
    }

    /// A Library.json with a space is read and left where it is.
    @Test func aReadableLibraryIsLeftAlone() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Library.json")
        let stored = Library.Stored(spaces: [SpaceInfo(name: "Personal", color: .sky)], favorites: nil, siteRoutes: nil,
                                    favoriteSplits: nil, searchEngine: .google, importedFromArc: nil)
        try #require(JSONStore.save(stored, to: file))
        let read = Library.read(file)
        #expect(read.stored?.spaces.map(\.name) == ["Personal"])
        #expect(!read.wasSetAside)
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(try setAside(in: dir).isEmpty)
    }

    /// A Library.json written by a newer Zigzag is left where it is, and this one writes nothing over it.
    @Test func aNewerLibraryIsLeftAsItIs() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Library.json")
        let future = Data(#"{"version":2,"spaces":[],"searchEngine":"google","later":true}"#.utf8)
        try future.write(to: file)
        let read = Library.read(file)
        #expect(read.stored == nil)
        #expect(!read.wasSetAside)
        #expect(read.wasNewer)
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(try Data(contentsOf: file) == future)
        #expect(!JSONStore.saveVersioned(Library.Stored(spaces: [], searchEngine: .google), to: file))
        #expect(try Data(contentsOf: file) == future)
    }

    /// tabs.md: "One of Zigzag's files that can't be opened for a moment (too many files open) → read again a few
    /// times, a moment apart; still unreadable, it's set aside".
    @Test func aFileThatCantBeOpenedForAMomentIsReadAgain() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Session.json")
        try #require(JSONStore.save(SessionState(windows: []), to: file))
        func failure(_ code: Int32) -> Error {
            CocoaError(.fileReadUnknown, userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(code))])
        }
        // Failing once, then read: it loads, and stays where it is.
        for code in [EMFILE, ENFILE, EINTR] {
            var tries = 0
            let loaded = JSONStore.load(SessionState.self, from: file) { url in
                tries += 1
                if tries == 1 { throw failure(code) }
                return try Data(contentsOf: url)
            }
            #expect(loaded != nil, "errno \(code)")
            #expect(tries == 2)
        }
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(try setAside(in: dir).isEmpty)
        // Still failing after a few tries: set aside, never left to be saved over.
        var tries = 0
        #expect(JSONStore.load(SessionState.self, from: file) { _ in tries += 1; throw failure(EMFILE) } == nil)
        #expect(tries == 3)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(try setAside(in: dir).count == 1)
        // One that can't be opened at all is set aside at once, as before.
        let other = dir.appendingPathComponent("Library.json")
        try #require(JSONStore.save(SessionState(windows: []), to: other))
        tries = 0
        #expect(JSONStore.load(SessionState.self, from: other) { _ in tries += 1; throw failure(EACCES) } == nil)
        #expect(tries == 1)
        #expect(try setAside(in: dir).count == 2)
    }

    // MARK: The earlier copy

    /// A session of one window with a tab for each id.
    private func session(_ ids: [UUID]) -> SessionState {
        let space = UUID(), now = Date(timeIntervalSince1970: 1_800_000_000)
        let tabs = ids.map { SessionState.TabState(id: $0, url: URL(string: "http://127.0.0.1:9/\($0.uuidString)"), title: "Tab", lastActivated: now, createdAt: now) }
        return SessionState(windows: [SessionState.WindowState(frame: [0, 0, 800, 600], sidebarVisible: true, sidebarWidth: 240, currentSpaceID: space,
                                                               spaces: [SessionState.SpaceTabs(spaceID: space, tabs: tabs, selectedTabID: ids.first)],
                                                               bookmarkTabs: [], isFullScreen: nil, splits: nil)])
    }

    private struct Files {
        let dir: URL
        var session: URL { dir.appendingPathComponent("Session.json") }
        var earlier: URL { dir.appendingPathComponent("Session.previous.json") }
        var tabStates: URL { dir.appendingPathComponent("TabState", isDirectory: true) }
        func history(_ id: UUID) -> URL { tabStates.appendingPathComponent(id.uuidString) }
    }

    /// One launch's saves: `state` with a back/forward list for each of its tabs, written as the session.
    private func launch(saving states: [SessionState], in files: Files) -> SessionFileWriter {
        let writer = SessionFileWriter()
        for state in states {
            let ids = WindowManager.tabIDs(of: state)
            WindowManager.persist(state, with: writer, to: files.session, earlier: files.earlier,
                                  tabStates: ids.map { (files.history($0), Data($0.uuidString.utf8)) }, keeping: ids, in: files.tabStates)
        }
        return writer
    }

    /// tabs.md: "The first save of each launch keeps the session that launch found beside it as an earlier copy".
    @Test func theFirstSaveOfALaunchKeepsAnEarlierCopy() throws {
        let files = Files(dir: try folder())
        defer { try? FileManager.default.removeItem(at: files.dir) }
        try FileManager.default.createDirectory(at: files.tabStates, withIntermediateDirectories: true)
        let first = [UUID(), UUID()], second = [UUID()], third = [UUID()]
        // The very first launch has nothing to keep.
        _ = launch(saving: [session(first)], in: files)
        #expect(!FileManager.default.fileExists(atPath: files.earlier.path))
        // The next keeps what it found, once, however often it saves.
        let writer = launch(saving: [session(second), session(third)], in: files)
        let earlier = try #require(JSONStore.load(SessionState.self, from: files.earlier))
        #expect(WindowManager.tabIDs(of: earlier) == Set(first))
        #expect(writer.earlierTabIDs == Set(first))
        // Its tabs' back/forward lists stay though they're closed now; the ones in between go.
        for id in first { #expect(FileManager.default.fileExists(atPath: files.history(id).path)) }
        for id in second { #expect(!FileManager.default.fileExists(atPath: files.history(id).path)) }
    }

    /// tabs.md: "A saved session that can't be read (cut short when the Mac lost power) → the earlier copy comes back
    /// instead, with its back and forward lists".
    @Test func aCutShortSessionOpensTheEarlierCopyWithItsHistory() throws {
        let files = Files(dir: try folder())
        defer { try? FileManager.default.removeItem(at: files.dir) }
        try FileManager.default.createDirectory(at: files.tabStates, withIntermediateDirectories: true)
        let before = [UUID(), UUID()], after = [UUID()]
        _ = launch(saving: [session(before)], in: files)
        let savedAt = Date(timeIntervalSince1970: 1_800_000_000)
        try FileManager.default.setAttributes([.modificationDate: savedAt], ofItemAtPath: files.session.path)
        _ = launch(saving: [session(after)], in: files)
        // Power lost as the last save was written: half of it is there.
        let whole = try Data(contentsOf: files.session)
        try whole.prefix(whole.count / 2).write(to: files.session)
        let found = try #require(SavedSession.load(files.session, earlier: files.earlier))
        #expect(found.isEarlier)
        // Dated when it was saved, not when it was copied.
        #expect(found.savedAt == savedAt)
        #expect(WindowManager.tabIDs(of: found.state) == Set(before))
        for id in before { #expect(FileManager.default.fileExists(atPath: files.history(id).path)) }
        // The file cut short is kept aside, not deleted.
        #expect(try setAside(in: files.dir).count == 1)
        // The launch after that saves over nothing it needs: the earlier copy and its lists stay.
        let writer = launch(saving: [session([UUID()])], in: files)
        #expect(writer.earlierTabIDs == Set(before))
        for id in before { #expect(FileManager.default.fileExists(atPath: files.history(id).path)) }
        // A session that reads well is the one that comes back.
        let now = try #require(SavedSession.load(files.session, earlier: files.earlier))
        #expect(!now.isEarlier)
    }

    /// tabs.md: "No saved session at all (the file deleted, or left out of a backup an update restored) → no earlier
    /// copy and no toast".
    @Test func aMissingSessionDoesntOpenTheEarlierCopy() throws {
        let files = Files(dir: try folder())
        defer { try? FileManager.default.removeItem(at: files.dir) }
        try FileManager.default.createDirectory(at: files.tabStates, withIntermediateDirectories: true)
        _ = launch(saving: [session([UUID()])], in: files)
        _ = launch(saving: [session([UUID()])], in: files)
        #expect(FileManager.default.fileExists(atPath: files.earlier.path))
        try FileManager.default.removeItem(at: files.session)
        #expect(SavedSession.load(files.session, earlier: files.earlier) == nil)
        #expect(try setAside(in: files.dir).isEmpty)
    }

    // MARK: A write that failed

    /// tabs.md: "A tab's back and forward list that couldn't be written (the disk full) → written again at the next save."
    @Test func aBackAndForwardWriteThatFailedIsWrittenAgain() throws {
        let files = Files(dir: try folder())
        defer { try? FileManager.default.removeItem(at: files.dir) }
        let id = UUID(), list = Data("back and forward".utf8)
        var cache = TabStateCache()
        let first = cache.update(id, with: list)
        #expect(first)
        // Its folder isn't there to write into: the write fails, and says which tab's.
        let writer = SessionFileWriter(), state = session([id])
        let failed = WindowManager.persist(state, with: writer, to: files.session, earlier: files.earlier,
                                           tabStates: [(files.history(id), list)], keeping: [id], in: files.tabStates)
        #expect(failed == [id])
        cache.forget(failed)
        // The next save encodes it again, though nothing changed, and writes it.
        #expect(cache.needsEncoding(id, changed: false))
        let rewritten = cache.update(id, with: list)
        #expect(rewritten)
        try FileManager.default.createDirectory(at: files.tabStates, withIntermediateDirectories: true)
        let again = WindowManager.persist(state, with: writer, to: files.session, earlier: files.earlier,
                                          tabStates: [(files.history(id), list)], keeping: [id], in: files.tabStates)
        #expect(again.isEmpty)
        #expect(try Data(contentsOf: files.history(id)) == list)
    }

    // MARK: A space removed elsewhere

    /// tabs.md: "A space removed by sync, by restoring a backup or by ⌘Z → its open tabs close as closed tabs, so ⇧⌘T
    /// brings them back".
    @Test func aSpaceRemovedBySyncLeavesItsTabsToReopen() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let first = Library.shared.spaces[0].id
        let removed = Library.shared.addSpace(name: "Removed elsewhere").id
        let manager = TabManager(spaceID: first)
        defer { manager.invalidate() }
        let urls = (0..<3).map { URL(string: "http://127.0.0.1:9/space/\($0)")! }
        let tabs = urls.map { manager.newTab(url: $0, spaceID: removed, select: false) }
        let order = manager.tabs(in: removed).map(\.url)
        #expect(order.count == urls.count)
        // As sync applies a delete from another Mac: straight to the library, never through a window.
        Library.shared.removeSpace(removed)
        #expect(tabs.allSatisfy { $0.isClosed })
        #expect(manager.tabs(in: removed).isEmpty)
        #expect(manager.canReopenClosedTab)
        var back: [Tab] = []
        while let tab = manager.reopenClosedTab() { back.append(tab) }
        // Each comes back, in the space you're in, in the order they were in.
        #expect(back.count == urls.count)
        #expect(back.allSatisfy { $0.spaceID == first })
        #expect(manager.tabs(in: first).prefix(urls.count).map(\.url) == order)
    }

    /// tabs.md: "The same at quit, with no next save to come → written again at once, up to twice, 50 ms apart".
    @Test func aBackAndForwardWriteThatFailsAtQuitIsWrittenAgainAtOnce() throws {
        let files = Files(dir: try folder())
        defer { try? FileManager.default.removeItem(at: files.dir) }
        try FileManager.default.createDirectory(at: files.tabStates, withIntermediateDirectories: true)
        let id = UUID(), list = Data("back and forward".utf8), writer = SessionFileWriter(), state = session([id])
        func failure() -> Error { CocoaError(.fileWriteOutOfSpace) }
        // Failing once, then written: nothing left over, in about one wait.
        var tries = 0
        let started = Date()
        let failed = WindowManager.persist(state, with: writer, to: files.session, earlier: files.earlier,
                                           tabStates: [(files.history(id), list)], keeping: [id], in: files.tabStates,
                                           attempts: 3) { url, data in
            tries += 1
            if tries == 1 { throw failure() }
            try data.write(to: url, options: .atomic)
        }
        #expect(failed.isEmpty)
        #expect(tries == 2)
        #expect(try Data(contentsOf: files.history(id)) == list)
        #expect(Date().timeIntervalSince(started) < 0.15)
        // Still failing: three tries, then left for the next save.
        tries = 0
        let still = WindowManager.persist(state, with: writer, to: files.session, earlier: files.earlier,
                                          tabStates: [(files.history(id), list)], keeping: [id], in: files.tabStates,
                                          attempts: 3) { _, _ in tries += 1; throw failure() }
        #expect(still == [id])
        #expect(tries == 3)
        // An everyday save tries once: the next save writes it.
        tries = 0
        _ = WindowManager.persist(state, with: writer, to: files.session, earlier: files.earlier,
                                  tabStates: [(files.history(id), list)], keeping: [id], in: files.tabStates) { _, _ in
            tries += 1
            throw failure()
        }
        #expect(tries == 1)
    }
}
