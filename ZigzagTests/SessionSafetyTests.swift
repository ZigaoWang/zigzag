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
        try #require(everyday(windows).isEmpty)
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

    /// tabs.md: "One of Zigzag's files that can't be opened for a moment (too many files open) → left where it is".
    @Test func aFileThatCantBeOpenedForAMomentStaysWhereItIs() throws {
        let dir = try folder()
        defer { try? FileManager.default.removeItem(at: dir) }
        let file = dir.appendingPathComponent("Session.json")
        try #require(JSONStore.save(SessionState(windows: []), to: file))
        func failing(_ code: Int32) -> (URL) throws -> Data {
            { _ in throw CocoaError(.fileReadUnknown, userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(code))]) }
        }
        for code in [EMFILE, ENFILE, EINTR] {
            #expect(JSONStore.load(SessionState.self, from: file, read: failing(code)) == nil)
            #expect(FileManager.default.fileExists(atPath: file.path), "errno \(code)")
        }
        #expect(try setAside(in: dir).isEmpty)
        // Read again once it can be, it's all there.
        #expect(JSONStore.load(SessionState.self, from: file) != nil)
        // One that can't be opened at all is set aside, as before.
        #expect(JSONStore.load(SessionState.self, from: file, read: failing(EACCES)) == nil)
        #expect(!FileManager.default.fileExists(atPath: file.path))
        #expect(try setAside(in: dir).count == 1)
    }
}
