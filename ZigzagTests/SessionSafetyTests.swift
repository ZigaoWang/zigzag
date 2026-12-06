import AppKit
import Foundation
import Testing
@testable import Zigzag

/// The saved session survives a window opened while none is.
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

    /// tabs.md: "The same for AppleScript's `make new window` with no address → the window it gets is the one that
    /// came back, on a new tab of its own".
    @Test func aScriptedWindowGetsATabOfItsOwn() async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        try #require(everyday(windows).isEmpty)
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
}
