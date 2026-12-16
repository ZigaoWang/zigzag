import AppKit

/// The four pages Zigzag serves itself that open as tabs (History, the Archive, Bookmarks and Settings), and the
/// rules each follows to open: in a normal window, one per space (Settings one per window), reloading an existing page
/// only where its data isn't kept live, and Settings at the pane it was asked for.
@MainActor
enum InternalPage {
    case history
    case archive
    case bookmarks
    case settings(SettingsPane?)

    /// How an open treats a tab already showing the page.
    enum SingletonPolicy: Equatable {
        /// One tab per window: an existing one is shown instead of a duplicate.
        case onePerWindow
        /// A new tab every time.
        case alwaysNew
    }

    /// Where an existing singleton tab is looked for.
    enum ExistingTabScope: Equatable {
        case currentSpace
        case allSpaces
    }

    static let scheme = "zigzag"

    var host: String {
        switch self {
        case .history: HistoryPage.host
        case .archive: ArchivePage.host
        case .bookmarks: BookmarksPage.host
        case .settings: SettingsPage.host
        }
    }

    var url: URL {
        switch self {
        case .history: HistoryPage.url
        case .archive: ArchivePage.url
        case .bookmarks: BookmarksPage.url
        case .settings(let pane): SettingsPage.url(for: pane ?? .general)
        }
    }

    func matches(_ url: URL?) -> Bool { url?.scheme == Self.scheme && url?.host() == host }

    /// Private windows keep nothing of these pages' data, so all four open in a normal window.
    var requiresNormalWindow: Bool { true }
    var singletonPolicy: SingletonPolicy { .onePerWindow }
    /// History, the Archive and Bookmarks are the space's own (specs/bookmarks.md); Settings is the window's.
    var existingTabScope: ExistingTabScope {
        if case .settings = self { return .allSpaces }
        return .currentSpace
    }
    /// History and the Archive reload an existing page to show what's changed since; Bookmarks and Settings keep
    /// themselves up to date while open, and Settings keeps the pane it shows.
    var reloadsExisting: Bool {
        switch self {
        case .history, .archive: true
        case .bookmarks, .settings: false
        }
    }

    /// Opens the page in `controller`'s window, or the normal window it redirects to from a private one.
    @discardableResult
    func open(in controller: BrowserWindowController) -> Tab? {
        if requiresNormalWindow, controller.tabManager.isPrivate {
            return open(in: Self.normalWindow())
        }
        let manager = controller.tabManager
        let askedProfile = manager.profile.id
        if singletonPolicy == .onePerWindow, let existing = existingTab(in: manager) {
            let wasInFront = manager.selectedTab === existing
            manager.select(existing)
            if case .settings(let pane) = self {
                // Already in front, Settings keeps the profile chosen there.
                if !wasInFront { existing.showSettings(of: askedProfile) }
                if let pane { existing.showSettings(pane) }
            }
            if reloadsExisting { existing.reload() }
            controller.window?.makeKeyAndOrderFront(nil)
            return manager.selectedTab
        }
        if case .settings = self { SettingsTiming.askedAt = CACurrentMediaTime() }
        controller.open(url, disposition: .foregroundTab, allowSwitch: false)
        controller.window?.makeKeyAndOrderFront(nil)
        return manager.selectedTab
    }

    private func existingTab(in manager: TabManager) -> Tab? {
        let candidates = switch existingTabScope {
        case .currentSpace: manager.currentTabs
        case .allSpaces: manager.currentTabs + manager.allTabs
        }
        return candidates.first { matches($0.url) }
    }

    /// The frontmost normal window, else the saved session's, else a new one.
    private static func normalWindow() -> BrowserWindowController {
        let normal = NSApp.orderedWindows.lazy.compactMap { window in
            WindowManager.shared.controllers.first { $0.window === window && !$0.tabManager.isPrivate }
        }.first
        return normal ?? WindowManager.shared.restoreIfNoWindows() ?? WindowManager.shared.newWindow(showCommandBar: false)
    }
}
