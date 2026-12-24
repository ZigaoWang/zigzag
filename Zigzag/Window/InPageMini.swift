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

    /// Opens `url` in the page if the setting is on and this window can hold it. Returns false to fall back to the
    /// standalone Mini.
    func openURL(url: URL?, configuration: WKWebViewConfiguration?, opener: Tab?, by sender: Tab.LoadSender) -> Bool {
        guard InPageMiniSettings.isEnabled, canDock, let browser,
              let host = opener ?? browser.tabManager.selectedTab else { return false }
        return dock(url, configuration: configuration, host: host, browser: browser, by: sender)
    }

    private var canDock: Bool {
        guard let window = browser?.window else { return false }
        return InPageMiniPolicy.shouldDock(enabled: true, windowIsKey: window.isKeyWindow,
                                          windowIsVisible: window.isVisible,
                                          windowIsMiniaturized: window.isMiniaturized,
                                          windowIsOnActiveSpace: window.isOnActiveSpace)
    }

    /// Look Up is independent of the shift-click preference. Never displace a live Mini.
    func canPreview(from host: Tab) -> Bool {
        record == nil && canDock && browser?.tabManager.shownTabs.contains(where: { $0 === host }) == true
    }

    func openPreview(_ url: URL, from host: Tab) {
        guard let browser, canPreview(from: host) else { return }
        if dock(url, configuration: nil, host: host, browser: browser, by: .page) {
            record?.controller.previewActivation = LinkPreviewPresentation.inPageMini.activation()
        }
    }

    private func dock(_ url: URL?, configuration: WKWebViewConfiguration?, host: Tab,
                      browser: BrowserWindowController, by sender: Tab.LoadSender) -> Bool {
        closeShown(animated: false)
        let controller = MiniWindowController.open(fromPage: url, configuration: configuration, opener: host,
                                                   in: browser, by: sender, dockedIn: browser)
        guard controller.isDockedInPage else { return false }
        adopt(controller, from: host)
        return true
    }

    /// The host owns the controller through the record; the controller's own callbacks must not own it back, or
    /// neither ever goes.
    func adopt(_ controller: MiniWindowController, from host: Tab) {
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
        hostTabLeft()
    }

    /// The Mini asked as you left the tab it's over, until it closes or that tab is back in front.
    private weak var asked: MiniWindowController?

    /// You went to another tab or space: the Mini closes. A page with changes it may lose asks first, still in sight
    /// over where you went; Stay goes back to the tab it's over.
    func hostTabLeft() {
        guard let record, asked !== record.controller else { return }
        askToGo(record.controller)
    }

    private func askToGo(_ controller: MiniWindowController, then: @escaping (Bool) -> Void = { _ in }) {
        // Asked twice as you left its tab, the first goes back to it.
        let goesBack = asked !== controller
        asked = controller
        controller.askToClosePage { [weak self, weak controller] leaves in
            defer { then(leaves) }
            guard let self, let controller else { return }
            guard self.record?.controller === controller else {
                if asked === controller { asked = nil }
                return
            }
            if leaves { closeShown(); return }
            guard goesBack else { return }
            // A page that was asking already says so at once, while the other tab is still coming to the front.
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                defer { asked = nil }
                guard let host = self.record?.hostTab, let tabs = browser?.tabManager, tabs.selectedTab !== host,
                      tabs.tab(with: host.id) === host else { return }
                tabs.select(host)
            }
        }
    }

    /// `tab` is about to ask before it closes, and coming to the front it would close the Mini over another tab: the
    /// Mini asks first, so one question shows at a time. `then(false)`: the Mini stays, so `tab` does too.
    func makeRoom(for tab: Tab, then: @escaping (Bool) -> Void) {
        guard let record, record.hostTabID != tab.id else { then(true); return }
        askToGo(record.controller, then: then)
    }

    /// `tab` asks before it closes, and the Mini over it would cover the question: the Mini closes, asking first too.
    func makeWay(for tab: Tab) {
        guard record?.hostTabID == tab.id else { return }
        closeShown(asking: true)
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

/// Only Look Up reads these preferences. A Mini opened from a menu or by Shift-click stays interactive.
enum LinkPreviewPresentation: String, CaseIterable {
    /// `off`: links keep WebKit's own preview.
    case popover, inPageMini, standaloneMini, off

    static func selected(in defaults: UserDefaults = InPageMiniSettings.defaults) -> Self {
        defaults.string(forKey: "LinkPreviewPresentation").flatMap(Self.init(rawValue:)) ?? .popover
    }

    func select(in defaults: UserDefaults = InPageMiniSettings.defaults) {
        defaults.set(rawValue, forKey: "LinkPreviewPresentation")
    }

    func activation(in defaults: UserDefaults = InPageMiniSettings.defaults) -> LinkPreviewActivation {
        let saved = defaults.string(forKey: "LinkPreviewActivation." + rawValue)
        // A former double-click preference should never turn a single page click into a tab change.
        if saved == "doubleClick" { return .interactive }
        return saved.flatMap(LinkPreviewActivation.init(rawValue:)) ?? (self == .popover ? .singleClick : .interactive)
    }

    func setActivation(_ activation: LinkPreviewActivation, in defaults: UserDefaults = InPageMiniSettings.defaults) {
        defaults.set(activation.rawValue, forKey: "LinkPreviewActivation." + rawValue)
    }
}

enum LinkPreviewActivation: String, CaseIterable {
    case singleClick, interactive
}

/// A transient child of the window containing the link. The Mini owns this host until it closes or detaches.
@MainActor
final class LinkPreviewHost: MiniDockHosting {
    let page: BrowserWebView
    let anchor: NSRect
    weak var controller: MiniWindowController?
    private var monitor: Any?
    private var observers: [NSObjectProtocol] = []
    private var layoutPending = false

    init(page: BrowserWebView, anchor: NSRect) {
        self.page = page
        self.anchor = anchor
    }

    var dockParentWindow: NSWindow? { page.window }
    var dockPageView: NSView { page }
    var dockPageFrame: NSRect { page.visibleRect }
    /// The browser's sidebar or bar over the page: the preview steps aside, as the in-page Mini does.
    var dockIsCovered: Bool { (page.window?.windowController as? BrowserWindowController)?.root.coversInPageMini == true }
    var dockHasShadow: Bool { true }
    var dockFollowsParentLevel: Bool { true }
    var dockIsFullScreen: Bool { page.window?.styleMask.contains(.fullScreen) == true }
    func dockShowDim(owner: AnyObject, onClick: @escaping () -> Void) -> MiniPeekDimView? { nil }
    func dockHideDim(owner: AnyObject) {}
    func dockFocusPage() { page.window?.makeFirstResponder(page) }

    func dockCardFrame(in bounds: NSRect) -> NSRect {
        guard let window = page.window else { return bounds }
        let screen = window.screen?.visibleFrame ?? window.frame
        let visible = window.convertToScreen(page.convert(bounds, to: nil)).intersection(screen)
        let link = window.convertToScreen(page.convert(anchor, to: nil))
        let frame = Self.frame(near: link, in: visible.isEmpty ? screen : visible, parentSize: page.bounds.size)
        return page.convert(window.convertFromScreen(frame), from: nil)
    }

    /// Size the web content from the full source view. Clipping and the toolbar constrain both axes together.
    static func frame(near link: NSRect, in bounds: NSRect, parentSize: NSSize) -> NSRect {
        let area = bounds.insetBy(dx: min(10, bounds.width / 8), dy: min(10, bounds.height / 8))
        let strip = Tokens.Metric.miniStripHeight
        guard parentSize.width > 0, parentSize.height > 0, area.height > strip, area.width > 0 else { return area }
        let scale = min(2.0 / 3, area.width / parentSize.width, (area.height - strip) / parentSize.height)
        let width = parentSize.width * scale
        let height = parentSize.height * scale + strip
        // Prefer below, then above. A link in the middle can overlap the popup without changing its size.
        let below = link.minY - 10 - area.minY
        let above = area.maxY - link.maxY - 10
        let x = min(max(area.minX, round(link.midX - width / 2)), area.maxX - width)
        let y = below >= height || below >= above ? link.minY - 10 - height : link.maxY + 10
        return NSRect(x: x, y: min(max(area.minY, y), area.maxY - height), width: width, height: height)
    }

    func watch(_ mini: MiniWindowController) {
        controller = mini
        page.linkPopup = self
        // A split or sidebar can move the card without moving the window or changing the web view's own frame.
        var view: NSView? = page
        while let current = view {
            observers.append(NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification,
                                                                     object: current, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.scheduleLayout() }
            })
            if current is PageCardView { break }
            view = current.superview
        }
        monitor = EventMonitors.add(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] event in
            guard let self, let mini = self.controller, let window = mini.window else { return event }
            if event.type == .keyDown {
                guard event.window === self.page.window, window.attachedSheet == nil else { return event }
                let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
                if event.keyCode == 53, flags.isEmpty { self.dismiss(); return nil }
                if let item = Shortcuts.item(for: #selector(MiniWindowController.openDocument(_:))),
                   AppDelegate.isQuitKey(event, combo: Shortcuts.combo(of: item)) { mini.openInZigzag(); return nil }
            } else if event.window !== window, event.window?.parent !== window, window.attachedSheet == nil {
                self.dismiss()
            }
            return event
        }
        for (name, object, pageGone) in [(NSApplication.didResignActiveNotification, NSApp as AnyObject?, false),
                                         (NSWindow.willCloseNotification, page.window, true),
                                         (NSWindow.willMiniaturizeNotification, page.window, false)] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.dismiss(pageGone: pageGone) }
            })
        }
    }

    /// Let the full view hierarchy settle before converting the source rect to screen coordinates.
    func scheduleLayout() {
        guard !layoutPending else { return }
        layoutPending = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.layoutPending = false
            guard let controller = self.controller, !controller.isLeavingDock,
                  self.page.linkPopup === self, !self.page.visibleRect.isEmpty else { return }
            controller.layoutInDock()
        }
    }

    /// Close Tab belongs to the source, even when an interactive popup took the keyboard.
    /// Ask both pages before removing either. Esc and the popup's own close button still dismiss it alone.
    func closeSourceTab(_ sender: Any?) {
        guard let controller, !controller.isLeavingDock, page.linkPopup === self,
              let tab = page.owner, let parent = page.window?.windowController else { return }
        let mini = parent as? MiniWindowController
        let browser = parent as? BrowserWindowController
        guard mini?.tab === tab || browser?.tabManager.tab(with: tab.id) === tab else { return }
        let finish = { [weak self, weak parent, weak tab] (leaves: Bool) in
            guard leaves, let self, let parent, let tab, !tab.isClosed, self.page.owner === tab,
                  self.page.window?.windowController === parent, self.page.linkPopup === self else { return }
            self.controller?.closeInPage(focusBack: false, animated: false)
            if let browser = parent as? BrowserWindowController {
                browser.closeWithUndo(tab, alone: true, asking: false)
            } else {
                parent.window?.performClose(sender)
            }
        }
        let askSource = { [weak mini, weak tab] (leaves: Bool) in
            guard leaves else { return }
            if let mini { mini.askToClosePage(finish) } else { tab?.askToLeave(finish) }
        }
        if controller.previewActivation == .interactive {
            controller.tab.askToLeave(askSource)
        } else {
            askSource(true)
        }
    }

    /// `pageGone`: the source page left its window, so there is nothing to stay beside and nothing is asked.
    func dismiss(pageGone: Bool = false) {
        guard let controller, page.linkPopup === self else { return }
        controller.closeInPage(focusBack: false, animated: false, asking: !pageGone && controller.previewActivation == .interactive)
    }

    func stop() {
        controller = nil
        if page.linkPopup === self { page.linkPopup = nil }
        if let monitor { EventMonitors.remove(monitor) }
        monitor = nil
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers.removeAll()
    }
}
