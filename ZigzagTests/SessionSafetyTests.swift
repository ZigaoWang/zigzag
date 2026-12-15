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

    // MARK: Only private windows

    /// tabs.md: "Quitting with only private windows open → an empty session replaces the last one, with the session
    /// before kept as the earlier copy, so its tabs don't come back at the next launch; nothing from a private window
    /// is saved."
    @Test func quittingWithOnlyPrivateWindowsEmptiesTheSession() async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        try await closeLeftoverWindows(windows)
        try #require(!windows.freshStartUnused && !windows.sessionWaiting)
        // A window with one tab, and a private window beside it.
        let kept = windows.newWindow(url: URL(string: "http://127.0.0.1:9/session/before-private")!, showCommandBar: false, placement: .behind)
        let keptID = try #require(kept.tabManager.selectedTab?.id)
        let secret = windows.newWindow(url: URL(string: "http://127.0.0.1:9/session/secret")!, showCommandBar: false, isPrivate: true, placement: .behind)
        let secretID = try #require(secret.tabManager.selectedTab?.id)
        defer { secret.window?.close() }
        windows.saveNow(synchronously: true)
        // Only the everyday window is written down.
        let both = try #require(JSONStore.load(SessionState.self, from: Paths.session))
        #expect(WindowManager.tabIDs(of: both).contains(keptID))
        #expect(!WindowManager.tabIDs(of: both).contains(secretID))
        // The private window is the only one left: quitting from it writes an empty session, so its tabs never come
        // back and the everyday window's don't either.
        kept.window?.close()
        await settle()
        windows.saveNow(synchronously: true)
        let saved = try #require(JSONStore.load(SessionState.self, from: Paths.session))
        #expect(saved.windows.isEmpty)
        #expect(!WindowManager.tabIDs(of: saved).contains(keptID))
        #expect(!windows.restoreSession())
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
        #expect(try setAside(in: dir).count == 1)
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

    /// tabs.md: "Quitting with only private windows open → an empty session replaces the last one, with the session
    /// before kept as the earlier copy".
    @Test func anEmptySessionKeepsTheEarlierCopy() throws {
        let files = Files(dir: try folder())
        defer { try? FileManager.default.removeItem(at: files.dir) }
        try FileManager.default.createDirectory(at: files.tabStates, withIntermediateDirectories: true)
        let before = [UUID(), UUID()]
        _ = launch(saving: [session(before)], in: files)
        let writer = launch(saving: [SessionState(windows: [])], in: files)
        #expect(JSONStore.load(SessionState.self, from: files.session)?.windows.isEmpty == true)
        let earlier = try #require(JSONStore.load(SessionState.self, from: files.earlier))
        #expect(WindowManager.tabIDs(of: earlier) == Set(before))
        #expect(writer.earlierTabIDs == Set(before))
        // Its tabs' back/forward lists stay with it.
        for id in before { #expect(FileManager.default.fileExists(atPath: files.history(id).path)) }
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
