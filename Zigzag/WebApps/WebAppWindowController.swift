import AppKit
import WebKit

/// A site installed as an app, in a window of its own, as a web app is in Chrome or Safari: a slim toolbar in the
/// page's own color (`PageBar`) with back, forward and reload, the app's name and Site Controls, the page under it edge to edge, no
/// sidebar; or, with the toolbar off, just the page with the traffic lights over it. Its page is a real tab on
/// the app's profile, so you stay signed in and extensions, blocking and passwords work as anywhere. A link you click to
/// another site opens in the browser window. Its frame is remembered for the next time. Opened only by the app's small
/// app (`ZigzagWebApp`), which quits when this window closes, or again after Zigzag's own restart (`UpdateRelaunch`).
final class WebAppWindowController: NSWindowController, NSWindowDelegate {
    override func noResponder(for eventSelector: Selector) {
        if QuietKeys.answer(eventSelector, NSApp.currentEvent) { return }
        super.noResponder(for: eventSelector)
    }

    private(set) static var all: [WebAppWindowController] = []
    static func controller(for id: String) -> WebAppWindowController? { all.first { $0.app.id == id } }
    /// When each app's window last closed, and the small apps that were running for it then: the small app becoming
    /// active as it goes asks for it again at once, which isn't you asking. A new one, opened again from the Dock
    /// right after, is.
    private static var closedAt: [String: Date] = [:]
    private static var closedLaunchers: [String: Set<pid_t>] = [:]
    /// A clicked link waiting for the small app's open message to start its window at the link.
    private static var pendingOpen: [String: (url: URL, at: Date)] = [:]
    private static let pendingOpenLifetime: TimeInterval = 15

    /// Records a clicked link for the app's window, consumed by the open message that starts it.
    static func expectOpen(_ url: URL, for id: String) {
        pendingOpen[id] = (url, Date())
    }

    /// Consumes the pending link for `id` when it is fresh enough to be this launch's.
    static func takePendingOpen(for id: String, now: Date = Date()) -> URL? {
        guard let pending = pendingOpen.removeValue(forKey: id) else { return nil }
        return now.timeIntervalSince(pending.at) <= pendingOpenLifetime ? pending.url : nil
    }

    /// Clears the pending link when it is the one that failed to open.
    static func discardPendingOpen(_ url: URL?, for id: String) {
        guard let url, let pending = pendingOpen[id], pending.url == url else { return }
        pendingOpen[id] = nil
    }

    #if DEBUG
    static func forgetPendingOpenForTesting() {
        pendingOpen.removeAll()
    }

    static func debugSetClosedLaunchers(_ launchers: Set<pid_t>?, for id: String) {
        closedLaunchers[id] = launchers
    }

    static func debugPendingOpenURL(for id: String) -> URL? {
        pendingOpen[id]?.url
    }
    #endif

    /// Whether an ask to show an app's window is the leftover one from the small app that went as its window closed:
    /// by which process asked when that's known, else by asking within a moment of the close.
    nonisolated static func isLeftover(sender: pid_t?, closing: Set<pid_t>, closedAt: Date?, now: Date = Date()) -> Bool {
        if let sender { return closing.contains(sender) }
        return closedAt.map { now.timeIntervalSince($0) < 1.5 } ?? false
    }

    let app: WebApp
    let tab: Tab
    private let root = WebAppRootView()
    private var strip: WebAppStripView { root.strip }
    var overlay: PassthroughView { root.overlay }
    private lazy var linkStatus = LinkStatusController(overlay: overlay)
    private var tokens: [SignalToken] = []
    private let pageGone = Signal<Void>()
    /// Fires when this window gains or loses key, which shows or hides its held question.
    private let promptFrontChanged = Signal<Void>()
    private var isClosing = false
    /// Zigzag is starting its small app again after a restart (`reopen`): the first ask for the window is that, not you.
    private var launcherAsksAsItStarts = false
    /// The pop-ups Hide took off screen with this window, to come back with it, the front one last.
    private var hiddenPopups: [ObjectIdentifier] = []
    /// The pop-ups that came back with the window, and until when another ask for it leaves them in front: the small app
    /// asks twice for one click in the Dock.
    private var returnedPopups: (ids: [ObjectIdentifier], until: Date)?

    /// The pop-ups over this window, each after the one that opened it. One still held for its question isn't open yet.
    private var popups: [PopupWindowController] {
        let over = PopupWindowController.all.compactMap { popup -> (popup: PopupWindowController, depth: Int)? in
            guard !popup.isHoldingFirstLoad, let own = popup.window,
                  let depth = WebAppMenuBar.windows(from: own).firstIndex(where: { $0 === window }) else { return nil }
            return (popup, depth)
        }
        return over.sorted { $0.depth < $1.depth }.map { $0.popup }
    }

    /// Questions waiting while the window isn't key or on screen; drives the edge glow.
    private var questionsWaitingForPage: Int {
        guard let window, !isClosing else { return 0 }
        guard PendingQuestions.waits(tabID: tab.id, isFront: window.isKeyWindow, windowVisible: window.isVisible) else { return 0 }
        return PendingQuestions.count(tabID: tab.id)
    }

    /// Shows the app's window, opening it if it isn't, and brings it forward on its own.
    /// `sender`: the process that asked, if known. `url`: a clicked link to load in the window, starting a new one
    /// there when it isn't open; a link-open isn't suppressed as a leftover from a closing window.
    static func show(_ app: WebApp, from sender: pid_t? = nil, opening url: URL? = nil) {
        let senderIsLeftover = sender.map { closedLaunchers[app.id]?.contains($0) == true } ?? false
        if let open = controller(for: app.id) {
            let link = url ?? (senderIsLeftover ? nil : takePendingOpen(for: app.id))
            if let link {
                open.launcherAsksAsItStarts = false
                open.bringForward()
                open.tab.load(link, by: .zigzag)
                if let webView = open.tab.webView { open.window?.makeFirstResponder(webView) }
            } else if open.launcherAsksAsItStarts {
                open.launcherAsksAsItStarts = false
            } else {
                open.bringForward()
            }
            return
        }
        // The small app that just went doesn't use up a link waiting for the one just starting.
        if senderIsLeftover, url == nil { return }
        let link = url ?? takePendingOpen(for: app.id)
        if link == nil, isLeftover(sender: sender, closing: closedLaunchers[app.id] ?? [], closedAt: closedAt[app.id]) { return }
        let controller = WebAppWindowController(app: app, opening: link)
        all.append(controller)
        ExtensionCenter.pageWindowOpened(controller, inFront: false)
        Diagnostics.note("Web app opened", site: app.url.host())
        controller.bringForward()
        if let webView = controller.tab.webView { controller.window?.makeFirstResponder(webView) }
    }

    /// The space the window wears and the page's profile comes from: the one it was installed from, else another of
    /// that profile's, else the first. For an app whose profile was deleted, that profile is the first one.
    static func space(for app: WebApp) -> UUID {
        let library = Library.shared, profile = Profiles.shared.profile(app.profileID).id
        if let space = library.space(app.spaceID), library.profileID(ofSpace: space.id) == profile { return space.id }
        return library.spaces(in: profile).first?.id ?? library.spaces[0].id
    }

    static func frameName(_ id: String) -> String { "WebApp \(id)" }

    /// `saved`: the page it had before a restart, instead of the app's own address. `opening`: a clicked link to start
    /// the window at.
    private init(app: WebApp, saved: UpdateRelaunch.WebAppWindow? = nil, opening: URL? = nil) {
        self.app = app
        tab = Tab(url: saved?.url ?? opening ?? app.url, spaceID: Self.space(for: app), interactionState: saved?.interactionState)
        // Back after a restart, its page starts no sound until you use it.
        tab.isRestored = saved != nil
        // As in Zigzag Mini: no mini player of a browser window's tabs.
        tab.isOutsideTabList = true
        tab.keepsSite = true
        let area = NSScreen.main?.visibleFrame ?? NSRect(origin: .zero, size: Tokens.Metric.windowDefaultSize)
        let size = NSSize(width: min(Tokens.Metric.webAppWindowSize.width, area.width), height: min(Tokens.Metric.webAppWindowSize.height, area.height))
        let frame = MiniWindowController.frame(size: size, in: area, taken: Self.all.compactMap { $0.window?.frame })
        let window = BrowserWindow(contentRect: frame)
        window.minSize = Tokens.Metric.miniWindowMinSize
        window.tabbingMode = .disallowed
        window.setFrame(frame, display: false)
        super.init(window: window)
        DebugRecording.record(.windowOpened, "app window", site: tab.url?.host(), isPrivate: tab.isPrivate)
        window.delegate = self
        window.contentView = root
        window.title = app.name
        window.setAccessibilityTitle(app.name)
        // Where you left it last time, and remembered from now on.
        window.setFrameUsingName(Self.frameName(app.id))
        if !AppDelegate.isHostingTests { window.setFrameAutosaveName(Self.frameName(app.id)) }

        strip.title.stringValue = app.name
        strip.back.onClick = { [weak self] _ in self?.tab.goBack() }
        strip.forward.onClick = { [weak self] _ in self?.tab.goForward() }
        BrowserWindowController.showsHistory(strip.back, back: true) { [weak self] in self?.tab.webView }
        BrowserWindowController.showsHistory(strip.forward, back: false) { [weak self] in self?.tab.webView }
        strip.reload.onClick = { [weak self] _ in
            guard let tab = self?.tab else { return }
            tab.isLoading ? tab.stopLoading() : tab.reload()
        }
        strip.site.onClick = { [weak self] _ in self?.showSiteControls() }
        root.card.showLoading(of: tab)
        tab.host = self
        tokens.append(tab.changed.observe { [weak self] change in self?.tabChanged(change) })
        // Its toolbar turned on or off, here or in Settings.
        tokens.append(WebAppStore.shared.changed.observe { [weak self] in self?.applyToolbar() })
        // A file's bar coming or going moves what hangs from the page's top with it.
        root.card.onTopRoom = { [weak self] _, _ in
            guard let self else { return }
            PermissionPrompt.reposition(in: self)
            NoticeCard.reposition(in: self)
            Toast.reposition(in: self)
        }
        root.dragStrip.menuEntries = { [weak self] in self?.toolbarMenu() ?? [] }
        strip.menuEntries = root.dragStrip.menuEntries
        root.card.show(tab.ensureWebView())
        root.card.hidePlaceholder()
        // A question waiting while not key: the edge glows, and a click brings the window forward to show it.
        root.attentionWaiting = { [weak self] in self?.questionsWaitingForPage ?? 0 }
        root.attentionClicked = { [weak self] in self?.bringForward() }
        refreshStrip()
        refreshBar(animated: false)
        strip.trafficLightsWidth = window.chromeMetrics.trafficLightsWidth
        window.onTrafficLightsOnScreenChange = { [weak self] in self?.refreshTrafficLightsRoom() }
        applyToolbar()
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The lights' room in the toolbar, none while full screen's title bar is up (#542).
    private func refreshTrafficLightsRoom() {
        guard let window = window as? BrowserWindow else { return }
        let width = window.trafficLightsOnScreen ? window.chromeMetrics.trafficLightsWidth : 0
        guard width != strip.trafficLightsWidth else { return }
        Tokens.Motion.animate(Tokens.Motion.gentle, evenFromKeyboard: true, moves: true) {
            self.strip.trafficLightsWidth = width
            self.strip.layoutSubtreeIfNeeded()
        }
    }

    var space: SpaceInfo { Library.shared.space(tab.spaceID) ?? Library.shared.spaces[0] }

    /// The app as it's saved now: its toolbar can change while the window is open.
    private var current: WebApp { WebAppStore.shared.app(app.id) ?? app }

    /// The toolbar, or just the page with the traffic lights over it, as the app is set.
    private func applyToolbar() {
        guard let window = window as? BrowserWindow else { return }
        let shows = current.showsToolbar
        // Its button goes with the toolbar.
        if !shows, SitePanel.isOpen(in: window) { SitePanel.closeCurrent() }
        root.showsToolbar = shows
        // Centered in the toolbar; without it, where a window's title bar would hold them.
        let top = shows ? Tokens.Metric.miniStripHeight : Tokens.Metric.webAppTitleBarHeight
        let metrics = window.chromeMetrics
        window.trafficLightOrigin = NSPoint(x: metrics.lightsX, y: round((top - metrics.trafficLightHeight) / 2))
        root.dragStrip.lightsEnd = metrics.lightsEndX
    }

    /// The toolbar in the page's color, from the site's theme color, the manifest's, or the page's own.
    private func refreshBar(animated: Bool) {
        let manifest = current.themeColor.flatMap(DarkPages.color(hex:))
        root.bar.show(bar: PageBar.color(for: tab, fallback: manifest), page: tab.pageColor, animated: animated)
        root.color = root.bar.color
        strip.appearance = root.bar.inkAppearance
    }

    /// The toolbar's own menu, on a right-click on it, or on the strip the traffic lights sit in while it's off.
    private func toolbarMenu() -> [MenuPanel.Entry] {
        [.item(.init(title: Self.toolbarTitle(showing: current.showsToolbar), symbol: "menubar.rectangle") { [weak self] in self?.toggleToolbar(nil) })]
    }

    static func toolbarTitle(showing: Bool) -> String {
        showing ? String(localized: "Hide Toolbar", comment: "Menu item in an installed app's window (View menu, and its toolbar's right-click menu): leaves just the page with the traffic lights over it.")
                : String(localized: "Show Toolbar", comment: "Menu item in an installed app's window (View menu, and the right-click menu of the strip at its top): brings back back, forward, reload and the app's name.")
    }

    @objc func toggleToolbar(_ sender: Any?) {
        WebAppStore.shared.setShowsToolbar(!current.showsToolbar, for: app.id)
    }

    /// Only this window comes forward, not the browser windows. It's made key first, so activating brings up just it
    /// (activation raises the key and main windows only). Since macOS 14 an app may take the front only when the app
    /// in front lets it: the small app, just opened or clicked and so in front, steps aside for Zigzag before it asks
    /// (`NSApp.yieldActivation`), and `NSApp.activate()` is the request that honors that.
    func bringForward() {
        guard let window else { return }
        let popups = returningPopups().compactMap(\.window)
        if !NSApp.isActive { MiniLinkWake.activatingForOneWindow() }
        if !popups.isEmpty, NSApp.isHidden { NSApp.unhide(nil) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        if let front = popups.last {
            front.makeKeyAndOrderFront(nil)
            // Activating raises only the pop-up in front: the windows under it come over the app you're in on their own.
            ([window] + popups).forEach { $0.orderFrontRegardless() }
        } else {
            showWindow(nil)
            window.makeKeyAndOrderFront(nil)
        }
        NSApp.activate()
    }

    /// The pop-ups to put over the window as it comes forward: the hidden ones, or those that only just came back.
    private func returningPopups() -> [PopupWindowController] {
        if !hiddenPopups.isEmpty { returnedPopups = (hiddenPopups, Date().addingTimeInterval(1.5)) }
        hiddenPopups = []
        guard let returnedPopups, Date() < returnedPopups.until else { return [] }
        return stillOpen(returnedPopups.ids)
    }

    /// Puts the hidden pop-ups back on screen without this window.
    private func showHiddenPopups() {
        let back = stillOpen(hiddenPopups)
        hiddenPopups = []
        returnedPopups = nil
        back.forEach { $0.window?.makeKeyAndOrderFront(nil) }
    }

    /// The pop-ups of `ids` that haven't closed or gone to the Dock since.
    private func stillOpen(_ ids: [ObjectIdentifier]) -> [PopupWindowController] {
        let popups = popups.filter { $0.window?.isMiniaturized == false }
        return ids.compactMap { id in popups.first { ObjectIdentifier($0) == id } }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // You went to the window itself: the pop-ups no longer go over it.
        returnedPopups = nil
        ExtensionCenter.pageWindowFocused(self)
        // Became key: show a held question.
        promptFrontChanged.send()
    }

    func windowDidResignKey(_ notification: Notification) {
        // Lost key: the question waits and the edge glows.
        promptFrontChanged.send()
    }

    private func tabChanged(_ change: Tab.Change) {
        switch change {
        case .url, .loading, .title, .navigation, .webView:
            refreshStrip()
            if change == .webView, let webView = tab.webView, !isClosing {
                root.card.show(webView)
                // The keyboard was in the page this one replaces.
                if let window, window.firstResponder === window { window.makeFirstResponder(webView) }
            }
            if change == .webView || change == .loading { refreshBar(animated: false) }
        case .themeColor, .darkPage:
            refreshBar(animated: true)
        default: break
        }
    }

    /// The app's name; on another site (a sign-in page it went to), that site's address instead, so you always see
    /// where you're typing.
    static func stripTitle(app: WebApp, page: URL?) -> String {
        guard let page, let host = page.host(), Tab.site(of: page) != Tab.site(of: app.url) else { return app.name }
        return host
    }

    private func refreshStrip() {
        strip.title.stringValue = Self.stripTitle(app: app, page: tab.url)
        // Another site's host loses its start, never its domain (#189); the app's own name its end.
        strip.title.lineBreakMode = AddressView.lineBreak(forName: strip.title.stringValue)
        strip.notSecure = tab.isNotSecure
        strip.back.isEnabled = tab.canGoBack
        strip.forward.isEnabled = tab.canGoForward
        strip.reload.symbol = tab.isLoading ? "xmark" : "arrow.clockwise"
        strip.site.isEnabled = tab.url != nil
        strip.needsLayout = true
    }

    /// The toolbar's Site Controls: the site panel for this page, as in Zigzag Mini (#356).
    func showSiteControls() {
        guard !isClosing, root.showsToolbar else { return }
        SitePanel.toggle(in: self, from: strip.site)
    }

    /// The site panel's Clear Cookies and Clear Cache, asking first over the page as a browser window does.
    func confirmClear(_ kind: WebsiteData.Kind, of tab: Tab) {
        BrowserWindowController.confirmClear(kind, of: tab, over: overlay) { [weak self] text in
            guard let self else { return }
            Toast.show(text, symbol: "checkmark.circle", over: self.overlay, area: self.promptToastPlace.area)
        }
    }

    // MARK: Menu commands while it's in front

    @objc func closeTab(_ sender: Any?) { window?.performClose(sender) }
    @objc func goBack(_ sender: Any?) { tab.goBack() }
    @objc func goForward(_ sender: Any?) { tab.goForward() }
    @objc func reloadPage(_ sender: Any?) { tab.reload() }
    @objc func reloadPageFromOrigin(_ sender: Any?) { tab.reloadFromOrigin() }
    @objc func stopLoading(_ sender: Any?) { tab.stopLoading() }
    @objc func printPage(_ sender: Any?) { PagePrinting.print(tab, in: window) }

    @objc func copyPageURL(_ sender: Any?) {
        guard let url = tab.shownURL else { return }
        CleanLink.write(url, title: tab.displayTitle)
        Toast.show(String(localized: "Link copied", comment: "Toast after the page's address is copied."), symbol: "link", over: overlay, area: promptToastPlace.area)
    }

    /// The app menu's Quit: the app quits, as any Mac app does, and Zigzag with its other windows stays.
    @objc func quitWebApp(_ sender: Any?) { window?.performClose(sender) }

    /// Quit from a pop-up over this window: the pop-ups go with the app, once every page has agreed; Stay on any keeps
    /// them all.
    func quitWithPopups() { quit(with: popups) }

    private func quit(with popups: [PopupWindowController], stays: @escaping () -> Void = {}) {
        let pages: [any AsksToLeave] = popups.reversed()
        Tab.askToLeave(pages + [tab]) { [weak self] leaves in
            guard leaves else { stays(); return }
            popups.filter { !$0.isClosed }.forEach { $0.window?.close() }
            if let self, !isClosing { window?.close() }
        }
    }

    /// The app menu's Hide: this window goes away until the app is chosen again (its Dock icon, ⌘Tab), and Zigzag's
    /// other windows stay where they are. With no other window of Zigzag's showing, Zigzag steps back so the app
    /// you were in before comes forward, as hiding an app does.
    @objc func hideWebApp(_ sender: Any?) { hide(with: []) }

    /// Hide from `front`, a pop-up over this window: the pop-ups go and come back with the app, in the order they were in.
    func hide(from front: PopupWindowController) {
        let order = NSApp.orderedWindows
        func place(_ popup: PopupWindowController) -> Int {
            popup === front ? -1 : popup.window.flatMap { order.firstIndex(of: $0) } ?? 0
        }
        hide(with: popups.filter { $0.window?.isVisible == true }.sorted { place($0) > place($1) })
    }

    private func hide(with popups: [PopupWindowController]) {
        guard let window else { return }
        let ids = popups.map { ObjectIdentifier($0) }
        hiddenPopups = hiddenPopups.filter { !ids.contains($0) } + ids
        returnedPopups = nil
        // One in the Dock stays there.
        let windows = ([window] + popups.compactMap(\.window)).filter { !$0.isMiniaturized }
        windows.forEach { $0.orderOut(nil) }
        let others = NSApp.windows.contains { !windows.contains($0) && $0.isVisible && $0.level == .normal && !($0 is NSPanel) }
        if !others { NSApp.hide(nil) }
        WebAppMenuBar.shared?.follow(NSApp.keyWindow.flatMap { windows.contains($0) ? nil : $0 })
    }

    /// File › Open in Zigzag: the page as it is now, in a tab of a browser window.
    @objc func openInBrowser(_ sender: Any?) {
        guard let url = tab.url else { return }
        let target = MiniWindowController.browserWindow()
        target.open(url, disposition: .foregroundTab, allowSwitch: false, profile: tab.linkProfile)
        target.window?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    /// File › Show in Finder: the app itself, selected in its folder.
    @objc func showAppInFinder(_ sender: Any?) {
        WebAppStore.shared.revealInFinder(app)
    }

    @objc func zoomIn(_ sender: Any?) {
        guard !tab.zoomPDF(1), let webView = tab.webView else { return }
        setZoom(ZoomLevels.step(webView.pageZoom, by: 1))
    }

    @objc func zoomOut(_ sender: Any?) {
        guard !tab.zoomPDF(-1), let webView = tab.webView else { return }
        setZoom(ZoomLevels.step(webView.pageZoom, by: -1))
    }

    @objc func actualSize(_ sender: Any?) {
        if tab.zoomPDF(0) { return }
        setZoom(ZoomLevels.defaultZoom)
        tab.webView?.magnification = 1
    }

    private func setZoom(_ zoom: CGFloat) {
        guard let webView = tab.webView, let url = tab.url else { return }
        webView.pageZoom = zoom
        ZoomLevels.set(zoom, for: url)
    }

    // MARK: Closing

    /// The page closed itself: closing the window doesn't ask it again.
    private var pageClosedItself = false

    /// A page with changes it may lose asks first, as its tab in a browser window would; Stay keeps the window open.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard !pageClosedItself else { return true }
        var answered: Bool?
        var waiting = false
        tab.askToLeave { leaves in
            guard waiting else { answered = leaves; return }
            if leaves, !self.isClosing { sender.close() }
        }
        if let answered { return answered }
        waiting = true
        return false
    }

    /// Its small app was quit and the page is being asked whether it may go.
    private(set) var isLauncherQuitting = false

    /// The small app was quit (its Dock icon, or Q in ⌘Tab): the window closes, asking first as the red light does, and
    /// pop-ups hidden with it go too. Stay starts the small app again, so the window has its Dock icon back.
    func launcherQuit() {
        isLauncherQuitting = true
        quit(with: popups.filter { hiddenPopups.contains(ObjectIdentifier($0)) }) { [weak self] in
            guard let self, !isClosing else { return }
            isLauncherQuitting = false
            if !hiddenPopups.isEmpty {
                bringForward()
                // The small app asks for the window once more when it has started again.
                returnedPopups?.until = Date().addingTimeInterval(10)
            }
            WebAppInstaller.relaunch(for: self)
        }
    }

    func windowWillClose(_ notification: Notification) {
        DebugRecording.record(.windowClosed, "app window", site: tab.url?.host(), isPrivate: tab.isPrivate)
        isClosing = true
        // Closed while hidden (removed in Settings): nothing else would bring them back.
        showHiddenPopups()
        if SitePanel.isOpen(in: window) { SitePanel.closeCurrent() }
        Self.closedAt[app.id] = Date()
        Self.closedLaunchers[app.id] = Set(WebAppStore.runningLauncher(of: app.id).map(\.processIdentifier))
        pageGone.send()
        linkStatus.hide()
        Autofill.shared.forget(windowOf: window)
        tokens.removeAll()
        ExtensionCenter.tabClosed(tab, windowClosing: true)
        tab.close()
        ExtensionCenter.pageWindowClosed(self)
        Self.all.removeAll { $0 === self }
        // The small app goes with its window, so its Dock icon does too.
        WebAppStore.runningLauncher(of: app.id).forEach { $0.terminate() }
    }

    #if DEBUG
    var debugState: [String: Any] {
        ["id": app.id, "name": app.name, "title": strip.title.stringValue, "url": tab.url?.absoluteString ?? "",
         "profile": Library.shared.directory.profile(tab.profile.id)?.name ?? "", "space": space.name,
         "store": tab.webView?.configuration.websiteDataStore.identifier?.uuidString ?? "default",
         "frame": window.map { NSStringFromRect($0.frame) } ?? "", "key": window?.isKeyWindow == true,
         "canGoBack": tab.canGoBack, "loading": tab.isLoading, "showsToolbar": root.showsToolbar, "visible": window?.isVisible == true,
         "occluded": window?.occlusionState.contains(.visible) == false, "playing": tab.isPlayingAudio,
         "watchesCover": tab.webView?.value(forKey: "_windowOcclusionDetectionEnabled") as? Bool ?? false,
         "bar": root.bar.color.flatMap { $0.usingColorSpace(.sRGB) }.map(DarkPages.hex) ?? "",
         "strip": strip.debugFrames, "siteEnabled": strip.site.isEnabled, "siteTip": strip.site.toolTip ?? "",
         "sitePanel": SitePanel.isOpen(in: window), "sitePanelFrame": SitePanel.isOpen(in: window) ? SitePanel.shown.map { NSStringFromRect($0.frame) } ?? "" : ""]
    }
    #endif
}

// MARK: - Through a restart

extension WebAppWindowController {
    /// This window as Zigzag's own restart brings it back: its page and back/forward list.
    var savedForRelaunch: UpdateRelaunch.WebAppWindow {
        UpdateRelaunch.WebAppWindow(id: app.id, url: tab.url ?? app.url, interactionState: tab.interactionStateForSaving)
    }

    /// No startup request will arrive. The next request is the person opening the app.
    func launcherFailedToStart() {
        launcherAsksAsItStarts = false
    }

    /// Opens one again as it was, and its small app behind it for its Dock icon. An app that's gone stays gone.
    @discardableResult
    static func reopen(_ saved: UpdateRelaunch.WebAppWindow) -> WebAppWindowController? {
        guard controller(for: saved.id) == nil, let app = WebAppStore.shared.app(saved.id), WebAppStore.shared.bundle(of: app) != nil else { return nil }
        let controller = WebAppWindowController(app: app, saved: saved)
        controller.launcherAsksAsItStarts = true
        all.append(controller)
        ExtensionCenter.pageWindowOpened(controller, inFront: false)
        controller.showWindow(nil)
        if let webView = controller.tab.webView { controller.window?.makeFirstResponder(webView) }
        WebAppInstaller.relaunch(for: controller)
        return controller
    }
}

// MARK: - As extensions see it

/// An installed app, for extensions: a popup-type window holding its one tab, as Zigzag Mini is.
extension WebAppWindowController: PageWindow {
    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] { [tab] }
    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? { tab }
    func windowType(for context: WKWebExtensionContext) -> WKWebExtension.WindowType { .popup }
    func windowState(for context: WKWebExtensionContext) -> WKWebExtension.WindowState {
        guard let window else { return .normal }
        if window.isMiniaturized { return .minimized }
        return window.styleMask.contains(.fullScreen) ? .fullscreen : .normal
    }
    func isPrivate(for context: WKWebExtensionContext) -> Bool { false }
    func frame(for context: WKWebExtensionContext) -> CGRect { window?.frame ?? .null }
    func screenFrame(for context: WKWebExtensionContext) -> CGRect { window?.screen?.frame ?? .null }

    func focus(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        window?.makeKeyAndOrderFront(nil)
        completionHandler(nil)
    }

    func close(for context: WKWebExtensionContext, completionHandler: @escaping ((any Error)?) -> Void) {
        window?.performClose(nil)
        completionHandler(nil)
    }
}

extension WebAppWindowController: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(goBack(_:)): return tab.canGoBack
        case #selector(goForward(_:)): return tab.canGoForward
        case #selector(stopLoading(_:)): return tab.isLoading
        case #selector(printPage(_:)): return PagePrinting.canPrint(tab)
        case #selector(copyPageURL(_:)), #selector(openInBrowser(_:)): return tab.url != nil
        case #selector(toggleToolbar(_:)):
            item.title = Self.toolbarTitle(showing: current.showsToolbar)
            return true
        default: return true
        }
    }
}

extension WebAppWindowController: SideButtonHistory {
    func sideButtonHistory(back: Bool) -> NSMenu? { BrowserWindowController.historyMenu(of: tab.webView, back: back) }
}

extension WebAppWindowController: SitePanelPageHost {
    var listsExtensions: Bool { true }
}

extension WebAppWindowController: SpaceTinted {
    var tintSpace: SpaceInfo? { space }
}

// MARK: - Its page's requests

extension WebAppWindowController: TabHost {
    var hostWindow: NSWindow? { window }

    /// The site stays here; a link for a tab of its own, or one to another site, goes to the browser window.
    func tab(_ tab: Tab, openURL url: URL, disposition: OpenDisposition, by sender: Tab.LoadSender = .page) {
        switch disposition {
        // A page's link (Tab sends only links to the web here): the page's doing wherever it opens.
        case .currentTab:
            tab.load(url, by: sender)
        case .mini:
            openInMini(url, by: sender)
        case .newWindow, .privateWindow:
            WindowManager.shared.newWindowKeepingSession(url: url, isPrivate: disposition == .privateWindow, by: sender, profile: tab.linkProfile)
        case .foregroundTab, .backgroundTab:
            let target = MiniWindowController.browserWindow()
            target.open(url, disposition: disposition, allowSwitch: false, by: sender, profile: tab.linkProfile)
            if disposition == .foregroundTab {
                target.window?.makeKeyAndOrderFront(nil)
                NSApp.activate()
            }
        }
    }

    /// A link for Zigzag Mini (⇧-click, Open Link in Zigzag Mini): one over this window, in the page's space and profile.
    /// A link to another app asks here instead. `configuration`: WebKit's, for the web view it asked for.
    @discardableResult
    private func openInMini(_ url: URL, configuration: WKWebViewConfiguration? = nil, asker: WKSecurityOrigin? = nil,
                            by sender: Tab.LoadSender = .page) -> WKWebView? {
        guard Tab.route(forPageLink: url, from: tab.url) == .load else {
            tab.openFromPage(url, isClick: true, asker: asker)
            return nil
        }
        let page = Tab(url: url, spaceID: tab.spaceID, configuration: configuration)
        page.opener = tab
        page.firstLoad.sender = sender
        return MiniWindowController.open(moving: page, from: window).tab.webView
    }

    func tab(_ tab: Tab, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, features: WKWindowFeatures) -> WKWebView? {
        let pending = BrowserWebView.takePendingDisposition(for: tab.webView)
        if pending == .mini, let url = action.request.url {
            return openInMini(url, configuration: configuration, asker: action.sourceFrame.securityOrigin)
        }
        if pending == .newWindow || pending == .privateWindow, let url = action.request.url {
            if Tab.route(forPageLink: url, from: tab.url) == .load {
                WindowManager.shared.newWindowKeepingSession(url: url, isPrivate: pending == .privateWindow,
                                                             by: tab.linkSender(asker: action.sourceFrame.securityOrigin, wasClicked: true), profile: tab.linkProfile)
            } else {
                tab.openFromPage(url, isClick: true, asker: action.sourceFrame.securityOrigin)
            }
            return nil
        }
        // Sign-in and payment popups: their own small window, over this one.
        if pending == nil, features.width != nil || features.height != nil || features.toolbarsVisibility?.boolValue == false {
            return PopupWindowController.open(configuration: configuration, features: features, parent: window, opener: tab)
        }
        // A plain click on a link to the app's own host (or its sign-in) that asks for a new tab: it opens here, as
        // the app is that site. A link through the site's redirector (google.com/url from Gmail) goes to the browser.
        // An app's link from it (no site to leave) asks, as the page's own doing, and the site's Block holds. A blank
        // window goes to the browser: the page writes in it, or gives it an address later.
        let modified = action.modifierFlags.contains(.command) || action.modifierFlags.contains(.shift)
        if pending == nil, !modified, !PopupNotice.popupTarget(action.request.url).isBlank, let url = action.request.url, let here = tab.url,
           Tab.route(forPageLink: url, from: here) != .load || Self.newTabStaysInApp(url, from: here) {
            tab.openFromPage(url, isClick: PopupNotice.isUserInitiated(action), asker: action.sourceFrame.securityOrigin)
            return nil
        }
        let background = pending != nil || (action.modifierFlags.contains(.command) && !action.modifierFlags.contains(.shift))
        let target = MiniWindowController.browserWindow()
        let newTab = target.tabManager.newTab(url: nil, select: !background, configuration: configuration, site: action.request.url)
        if !background {
            target.window?.makeKeyAndOrderFront(nil)
            NSApp.activate()
        }
        return newTab.ensureWebView()
    }

    /// A page's new-tab link the app keeps: the same host, or a sign-in on its own site (#165).
    nonisolated static func newTabStaysInApp(_ url: URL, from here: URL) -> Bool {
        guard !Tab.leavesSite(from: here, to: url) else { return false }
        func bare(_ u: URL) -> String { let h = u.host()?.lowercased() ?? ""; return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h }
        return bare(url) == bare(here) || Tab.isSignIn(url)
    }

    func tabDidRequestClose(_ tab: Tab) {
        pageClosedItself = true
        window?.performClose(nil)
    }
    func tabWantsToReturnToOpener(_ tab: Tab) {}
    func tabWantsToBeShown(_ tab: Tab) {
        // Under the page that's wanted, not over it.
        showHiddenPopups()
        // Quit from its Dock icon with another app in front: the question comes over that app.
        if isLauncherQuitting, let window { AppDelegate.bringForwardToAsk(window) } else { bringForward() }
    }
    func tab(_ tab: Tab, hoveringLink url: URL?) { linkStatus.show(url, in: overlay.bounds, corner: PageCardView.attachedRadius(in: window)) }
}

// MARK: - Its page's questions

extension WebAppWindowController: PromptHost {
    var promptOverlay: NSView { overlay }
    func pageFrame(showing tab: Tab) -> NSRect? { promptHolds(tab) ? overlay.bounds : nil }
    var focusedPaneFrame: NSRect { overlay.bounds }
    var promptFrontTab: Tab? { isClosing ? nil : tab }
    func promptHolds(_ tab: Tab) -> Bool { tab === self.tab && !isClosing }
    /// The page counts as front only while the window is key; otherwise questions wait and the edge glows instead of
    /// showing unseen.
    func promptShows(_ tab: Tab) -> Bool { promptHolds(tab) && window?.isKeyWindow == true }
    var promptIsPrivate: Bool { false }
    var promptAccent: NSColor { Brand.Theme.of(space).accent }
    /// The page never moves; key state decides when a held question shows (`promptShows`).
    func observePromptTabs(_ body: @escaping () -> Void) -> SignalToken? {
        let gone = pageGone.observe { _ in body() }
        let front = promptFrontChanged.observe { _ in body() }
        return SignalToken {
            gone.cancel()
            front.cancel()
        }
    }
    var promptPageViews: [NSView] { [root.card] }
    func clearForPrompt() { linkStatus.hide() }
    var promptIsCovered: Bool { false }
    var promptAnchor: NSView? { strip }
}
// MARK: - The window's content

/// The toolbar on top in the page's color and the page under it, edge to edge; the window rounds its own corners.
/// With the toolbar off, the page fills the window and a strip along its top, where a title bar would be, still moves
/// it.
final class WebAppRootView: ColorView {
    let bar = PageBarView()
    let strip = WebAppStripView()
    let card = PageCardView()
    let dragStrip = WebAppDragStrip()
    let overlay = PassthroughView()
    let barLayer = PassthroughView()
    /// Glows along the sidebar side while a question waits and the window isn't key; there's no sidebar dot here.
    let attentionEdge = AttentionEdge()
    /// Waiting questions while they can't show (0 when they can).
    var attentionWaiting: (() -> Int)?
    /// Click on the glow: bring the window forward.
    var attentionClicked: (() -> Void)?

    private var tokens: [SignalToken] = []
    private let keyObserver = WindowKeyObserver()

    var showsToolbar = true {
        didSet {
            guard showsToolbar != oldValue else { return }
            bar.isHidden = !showsToolbar
            strip.isHidden = !showsToolbar
            dragStrip.isHidden = showsToolbar
            needsLayout = true
        }
    }

    init() {
        super.init(color: Tokens.Color.cardBackground)
        dragStrip.isHidden = true
        [bar, strip, card, dragStrip, overlay].forEach(addSubview)
        addSubview(attentionEdge)
        addSubview(barLayer)
        attentionEdge.isHidden = true
        attentionEdge.onClick = { [weak self] in self?.attentionClicked?() }
        card.isEdgeToEdge = true
        // Questions arriving or answered toggle the glow.
        tokens.append(PendingQuestions.changed.observe { [weak self] _ in self?.needsLayout = true })
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Key state decides show vs glow, so track it along with the questions.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        keyObserver.observe(self) { [weak self] in self?.needsLayout = true }
    }

    override func layout() {
        super.layout()
        let top = showsToolbar ? Tokens.Metric.miniStripHeight : 0
        bar.frame = NSRect(x: 0, y: 0, width: bounds.width, height: top)
        strip.frame = bar.frame
        let cardFrame = NSRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top))
        card.frame = cardFrame
        dragStrip.frame = NSRect(x: 0, y: 0, width: bounds.width, height: min(bounds.height, Tokens.Metric.webAppTitleBarHeight))
        overlay.frame = cardFrame
        attentionEdge.frame = AttentionEdge.frame(forPage: cardFrame, sidebarOnRight: BrowserRootView.sidebarOnRight)
        attentionEdge.isOnRight = BrowserRootView.sidebarOnRight
        let waiting = attentionWaiting?() ?? 0
        attentionEdge.waiting = waiting
        attentionEdge.isHidden = waiting == 0
        barLayer.frame = bounds
    }
}

/// With the toolbar off, the top of the window still moves it, as a title bar would, without taking the page's
/// clicks: a thin band across the whole top, and the title bar's full height around the traffic lights. A
/// double-click zooms the window; a right-click offers the toolbar back.
final class WebAppDragStrip: NSView {
    /// Where the traffic lights end, from the window's leading edge.
    var lightsEnd: CGFloat = 70 { didSet { needsLayout = true } }
    var menuEntries: (() -> [MenuPanel.Entry])?

    override init(frame: NSRect) {
        super.init(frame: frame)
        TouchGestures.addMenuPress(to: self) { [weak self] event in self?.showMenu(for: event) }
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }

    /// The parts of it that take the pointer, in its own coordinates.
    var grabAreas: [NSRect] {
        [NSRect(x: 0, y: 0, width: bounds.width, height: min(bounds.height, Tokens.Metric.webAppDragBand)),
         NSRect(x: 0, y: 0, width: lightsEnd + Tokens.Space.x3, height: bounds.height)]
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isHidden, let superview else { return nil }
        let local = convert(point, from: superview)
        return grabAreas.contains { $0.contains(local) } ? self : nil
    }

    override func mouseDown(with event: NSEvent) { window?.titleBarMouseDown(event) }

    override func rightMouseDown(with event: NSEvent) { MenuPanel.opening(from: event) { showMenu(for: event) } }

    override func rightMouseDragged(with event: NSEvent) {
        if !MenuPanel.pressDragged(event) { super.rightMouseDragged(with: event) }
    }

    override func rightMouseUp(with event: NSEvent) {
        if !MenuPanel.pressReleased(event) { super.rightMouseUp(with: event) }
    }

    private func showMenu(for event: NSEvent) {
        guard let entries = menuEntries?(), !entries.isEmpty else { return }
        MenuPanel.show(entries, from: self, placement: .at(event.locationInWindow))
    }
}

/// The traffic lights, back, forward and reload after them on the lights' center line, the app's name in the middle
/// in a window title's type, and Site Controls at the right end, as in Zigzag Mini's strip. Its ink comes from the
/// bar's color (its appearance, set by the window). Dragging it moves the window, a double-click zooms it, and a
/// right-click offers to hide it.
final class WebAppStripView: TitlebarStrip {
    let back = TitlebarStrip.button("chevron.left", toolTip: String(localized: "Back", comment: "Tooltip of a button in the strip on top of each page of a split view: goes back."))
    let forward = TitlebarStrip.button("chevron.right", toolTip: String(localized: "Forward", comment: "Tooltip of a button in the strip on top of each page of a split view: goes forward."))
    let reload = TitlebarStrip.button("arrow.clockwise", toolTip: String(localized: "Reload", comment: "Tooltip of a button in the strip on top of each page of a split view: reloads the page."))
    /// Site Controls, as at the end of Zigzag Mini's strip (#356).
    let site = TitlebarStrip.button("slider.horizontal.3", toolTip: String(localized: "Site Controls", comment: "Name of the button by the address that opens the site panel: its tooltip and VoiceOver name."))
    let title = Label("", font: .titleBarFont(ofSize: 0), color: .labelColor)
    private let mark = NSImageView()
    var notSecure = false { didSet { mark.isHidden = !notSecure } }
    var menuEntries: (() -> [MenuPanel.Entry])?
    private let keyObserver = WindowKeyObserver()

    override init(frame: NSRect) {
        super.init(frame: frame)
        title.lineBreakMode = .byTruncatingTail
        title.alignment = .center
        mark.imageScaling = .scaleNone
        mark.image = Tokens.Symbol.image(SitePanel.notSecureSymbol, size: Tokens.Symbol.inline)
        mark.toolTip = SitePanel.notSecure
        mark.contentTintColor = .secondaryLabelColor
        mark.isHidden = true
        [back, forward, reload, mark, title, site].forEach(addSubview)
        setAccessibilityRole(.toolbar)
        TouchGestures.addMenuPress(to: self) { [weak self] event in self?.showMenu(for: event) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) { window?.titleBarMouseDown(event) }

    #if DEBUG
    var debugFrames: [String: [CGFloat]] {
        let views: [(String, NSView)] = [("back", back), ("forward", forward), ("reload", reload), ("title", title), ("site", site)]
        return Dictionary(uniqueKeysWithValues: views.map { ($0.0, [$0.1.frame.minX, $0.1.frame.width]) })
    }
    #endif

    override func rightMouseDown(with event: NSEvent) { MenuPanel.opening(from: event) { showMenu(for: event) } }

    override func rightMouseDragged(with event: NSEvent) {
        if !MenuPanel.pressDragged(event) { super.rightMouseDragged(with: event) }
    }

    override func rightMouseUp(with event: NSEvent) {
        if !MenuPanel.pressReleased(event) { super.rightMouseUp(with: event) }
    }

    private func showMenu(for event: NSEvent) {
        guard let entries = menuEntries?(), !entries.isEmpty else { return }
        MenuPanel.show(entries, from: self, placement: .at(event.locationInWindow))
    }

    /// A window's title dims while the window isn't the one you're in, as every Mac window's does.
    private func refreshTitle() {
        title.textColor = window?.isKeyWindow == false ? .tertiaryLabelColor : .labelColor
    }

    /// A button `inset` in from both edges at the window's corner: the window's radius less the inset, so its curve
    /// runs with the window's, round at most; a plain control's where the window has no corners (full screen).
    static func cornerRadius(inset: CGFloat, side: CGFloat, in window: NSWindow?) -> CGFloat {
        let outer = PageCardView.attachedRadius(in: window)
        guard outer > inset else { return Tokens.Radius.control }
        return min(outer - inset, side / 2)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        needsLayout = true
        keyObserver.observe(self) { [weak self] in self?.refreshTitle() }
    }

    override func layout() {
        super.layout()
        let mid = bounds.height / 2, b = Tokens.Pane.stripButton
        let y = round(mid - b / 2)
        // Back, forward and reload after the lights, as in Zigzag Mini's strip.
        let leadingEnd = placeLeadingControls([back, forward, reload], y: y, size: b)
        // Site Controls at the right end, as far in from the edge as from the top, as Zigzag Mini's strip ends.
        site.frame = NSRect(x: bounds.width - y - b, y: y, width: b, height: b)
        site.radius = Self.cornerRadius(inset: y, side: b, in: window)
        // The name stays in the middle of the window, as wide as the room beside the buttons allows.
        let markRoom: CGFloat = mark.isHidden ? 0 : Tokens.Space.x4
        let width = min(title.inkWidth + 4 + markRoom, centeredTitleRoom(leadingEnd: leadingEnd, trailingStart: site.frame.minX))
        let h = title.lineHeight
        let left = round(bounds.midX - width / 2)
        mark.frame = NSRect(x: left, y: 0, width: Tokens.Space.x3, height: bounds.height)
        title.frame = NSRect(x: left + markRoom - Label.inset, y: round(mid - h / 2), width: max(0, width - markRoom + Label.inset * 2), height: h)
    }
}
