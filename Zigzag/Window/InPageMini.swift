import AppKit
import Foundation
import WebKit

/// Settings for showing a shift-clicked link in the page instead of a separate Mini window.
enum InPageMiniSettings {
    static let key = "InPageMini"
    static var defaults: UserDefaults = .standard

    static var isEnabled: Bool {
        get { isEnabled(in: defaults) }
        set { setEnabled(newValue, in: defaults) }
    }

    static func isEnabled(in defaults: UserDefaults) -> Bool {
        defaults.bool(forKey: key)
    }

    static func setEnabled(_ on: Bool, in defaults: UserDefaults) {
        defaults.set(on, forKey: key)
    }
}

/// Where the in-page Mini may appear: only in the frontmost, visible browser window on the active Space.
enum InPageMiniPolicy {
    static func shouldDock(enabled: Bool, windowIsKey: Bool, windowIsVisible: Bool,
                           windowIsMiniaturized: Bool, windowIsOnActiveSpace: Bool) -> Bool {
        enabled && windowIsKey && windowIsVisible && !windowIsMiniaturized && windowIsOnActiveSpace
    }
}

/// One docked Mini per browser window. The Mini is the existing Zigzag Mini, shown over the page it came from.
@MainActor
final class InPageMiniHost {
    struct Record {
        let hostTabID: UUID
        weak var hostTab: Tab?
        let tab: Tab
        let controller: MiniWindowController
    }

    weak var browser: BrowserWindowController?
    /// The host installs the browser window's Esc monitor while a Mini is docked, and takes it away after.
    var onRecordChanged: (() -> Void)?
    private(set) var record: Record? { didSet { onRecordChanged?() } }

    /// Whether this window may hold a Mini in the page: frontmost, visible, not minimized and on the active Space.
    private func shouldDock(in window: NSWindow) -> Bool {
        #if DEBUG
        if debugTreatsWindowAsFrontmost {
            return InPageMiniPolicy.shouldDock(enabled: true, windowIsKey: true, windowIsVisible: true,
                                               windowIsMiniaturized: false, windowIsOnActiveSpace: true)
        }
        #endif
        return InPageMiniPolicy.shouldDock(enabled: true, windowIsKey: window.isKeyWindow,
                                           windowIsVisible: window.isVisible,
                                           windowIsMiniaturized: window.isMiniaturized,
                                           windowIsOnActiveSpace: window.isOnActiveSpace)
    }

    /// Opens `url` in the page if the setting is on and this window can hold it. Returns false to fall back to the
    /// standalone Mini.
    func openURL(url: URL?, configuration: WKWebViewConfiguration?, opener: Tab?, by sender: Tab.LoadSender) -> Bool {
        guard InPageMiniSettings.isEnabled, let browser, let window = browser.window,
              let host = opener ?? browser.tabManager.selectedTab else { return false }
        guard shouldDock(in: window) else { return false }
        closeShown(animated: false)
        let controller = MiniWindowController.open(fromPage: url, configuration: configuration, opener: host,
                                                   in: browser, by: sender, dockedIn: browser)
        guard controller.isDockedInPage else { return false }
        adopt(controller, from: host)
        return true
    }

    /// Opens a section Mini in the page when its setting is on and this window can hold it. Returns the Mini (which may
    /// have fallen back to a window if docking failed); nil means no in-page attempt was made and the caller opens the
    /// standalone Mini. Reuses the same slot, policy and adoption as a ⇧-clicked link.
    func openSection(_ section: MiniSection, from url: URL?, opener: Tab?) -> MiniWindowController? {
        guard SectionMiniSettings.isEnabled, let browser, let window = browser.window,
              let host = opener ?? browser.tabManager.selectedTab else { return nil }
        guard shouldDock(in: window) else { return nil }
        closeShown(animated: false)
        let controller = MiniWindowController.open(section: section, from: url, in: browser, opener: host,
                                                   dockedIn: browser)
        if controller.isDockedInPage { adopt(controller, from: host) }
        return controller
    }

    /// The host owns the controller through the record; the controller's own callbacks must not own it back, or
    /// neither ever goes.
    private func adopt(_ controller: MiniWindowController, from host: Tab) {
        record = Record(hostTabID: host.id, hostTab: host, tab: controller.tab, controller: controller)
        controller.onInPageMiniClosed = { [weak self, weak controller] in
            guard let self, let controller, self.record?.controller === controller else { return }
            self.record = nil
        }
        controller.onInPageMiniDetached = { [weak self, weak controller] in
            guard let self, let controller, self.record?.controller === controller else { return }
            self.record = nil
        }
    }

    #if DEBUG
    /// Tests: treat the browser window as frontmost in the dock policy, since test windows never become key.
    var debugTreatsWindowAsFrontmost = false
    /// Tests: adopt a docked Mini without needing the browser window to be key.
    func debugAdopt(_ controller: MiniWindowController, from host: Tab) { adopt(controller, from: host) }
    #endif

    /// Closes the docked Mini, if one is up. Returns false when there was none. `asking`: you closed it, so a page
    /// with changes it may lose asks first; Stay keeps it.
    @discardableResult
    func closeShown(animated: Bool = true, asking: Bool = false) -> Bool {
        guard let record else { return false }
        if asking {
            let controller = record.controller
            controller.askToClosePage { [weak self, weak controller] leaves in
                guard leaves, let self, let controller, self.record?.controller === controller else { return }
                self.closeShown(animated: animated)
            }
            return true
        }
        self.record = nil
        record.controller.onInPageMiniClosed = nil
        record.controller.onInPageMiniDetached = nil
        if record.controller.isDockedInPage { record.controller.closeInPage(animated: animated) }
        return true
    }

    /// Esc over the docked Mini: the page keeps typed text or a dialog, otherwise the Mini closes.
    func escapePressed(_ event: NSEvent) -> Bool {
        guard let record else { return false }
        if record.controller.noteEscape(event) { return true }
        if record.controller.isDockedInPage {
            closeShown(asking: true)
            return true
        }
        return false
    }

    func willSelect(_ tab: Tab?) {
        guard let record, tab?.id != record.hostTabID else { return }
        closeShown()
    }

    func tabsChanged() {
        guard let record, record.hostTab?.isClosed != false || record.tab.isClosed else { return }
        closeShown(animated: false)
    }

    func windowClosing() { closeShown(animated: false) }

    func browserLayoutChanged() {
        guard let record, let browser else { return }
        record.controller.layoutInDock()
    }

    /// The browser window's full-screen transition failed: the docked Mini comes back.
    func fullScreenTransitionFailed() { record?.controller.parentFullScreenTransitionFailed() }

    /// The edge sidebar starts to slide over the page, or back: the docked Mini gets out of its way for the whole
    /// slide, rather than sitting over it while it moves.
    func sidebarSlid(show: Bool, duration: TimeInterval) {
        record?.controller.sidebarSlid(show: show, duration: duration)
    }
}
