import AppKit

/// Which tabs an AI app is using, and the bar that says so over each one with Stop. A tab is in use from the app's
/// first tool on it until the app goes quiet for a while, its connection ends, or you press Stop. Stop cuts off every
/// AI app, not only that one (`MCPService.stopAccess`): the key is replaced and the setting goes off until you turn it
/// back on.
@MainActor
final class AgentControl {
    static let shared = AgentControl()

    struct Use: Equatable {
        var client: MCPClient
        var last: Date
    }

    /// How long a tab counts as in use after the app last did something with it.
    static let quietAfter: TimeInterval = 5 * 60

    private(set) var inUse: [UUID: Use] = [:]
    /// Sent when a tab starts or stops being in use.
    let changed = Signal<Void>()
    private(set) var stopped: Set<UUID> = []
    /// Bumped on every Stop and when the setting turns off, so earlier tool calls never act after.
    private(set) var generation = 0
    /// Told when you press Stop: every AI app is cut off.
    var onStop: ((MCPClient) -> Void)?
    private var banners: [ObjectIdentifier: ToastView] = [:]
    private var quietTimer: Timer?

    // MARK: Tabs you give them (#607)

    /// With Only tabs you give them: the tabs you gave AI apps, and the ones an app opened. Never saved: a grant
    /// ends with Take Back, the tab closing, Stop, Reset Key, another choice in Settings, or quitting.
    private(set) var given: Set<UUID> = []
    private(set) var openedByApps: Set<UUID> = []

    /// New tabs a minute, for all apps together: closing or releasing tabs doesn't make room for more.
    struct OpenRate {
        private(set) var times: [Date] = []

        mutating func open(now: Date = Date()) -> Bool {
            times = times.filter { now.timeIntervalSince($0) < 60 }
            guard times.count < MCPTools.opensPerMinute else { return false }
            times.append(now)
            return true
        }
    }

    /// Kept through Stop and Reset Key, like any rate.
    var opens = OpenRate()
    /// The most tabs apps may have open of their own at once.
    static var openedCap: Int { MCPTools.openedCap }

    /// Whether you can give this tab: an everyday window's website, never a private window's, nor their own profile's.
    static func canGive(_ tab: Tab, isPrivate: Bool) -> Bool {
        guard !isPrivate, !tab.isPrivate, !tab.profile.isHeadless, let url = tab.url else { return false }
        return MCPSafety.refusal(url: url, isPrivate: false, needsPage: false) == nil
    }

    func isGiven(_ id: UUID) -> Bool { given.contains(id) || openedByApps.contains(id) }
    /// Given by you, not opened by an app.
    func isYoursGiven(_ id: UUID) -> Bool { given.contains(id) }
    func isOpenedByApps(_ id: UUID) -> Bool { openedByApps.contains(id) }

    /// Give to AI Apps, from the tab's menu or the command bar.
    @discardableResult
    func give(_ tab: Tab, isPrivate: Bool) -> Bool {
        guard Self.canGive(tab, isPrivate: isPrivate) else { return false }
        guard given.insert(tab.id).inserted else { return true }
        refresh()
        return true
    }

    /// An app opened it: it's theirs to use and close.
    func noteOpened(_ tab: Tab) {
        openedByApps.insert(tab.id)
        refresh()
    }

    /// Take Back: out of their reach at once, and a tool working in it stops before it acts again.
    func takeBack(_ id: UUID) {
        guard isGiven(id) else { return }
        given.remove(id)
        openedByApps.remove(id)
        inUse[id] = nil
        generation += 1
        refresh()
    }

    func takeBackAll() {
        guard !given.isEmpty || !openedByApps.isEmpty else { return }
        let ids = given.union(openedByApps)
        given = []
        openedByApps = []
        inUse = inUse.filter { !ids.contains($0.key) }
        generation += 1
        refresh()
    }

    /// release_tab: the app gives a tab back without closing it.
    func released(_ id: UUID) {
        given.remove(id)
        openedByApps.remove(id)
        inUse[id] = nil
        refresh()
    }

    /// The tab closed: its grant ends with it, so a tab reopened later isn't theirs again.
    func forget(_ id: UUID) {
        guard isGiven(id) || inUse[id] != nil else { return }
        given.remove(id)
        openedByApps.remove(id)
        inUse[id] = nil
        refresh()
    }

    /// The app just used this tab.
    func touch(_ tab: Tab, by client: MCPClient, now: Date = Date()) {
        inUse[tab.id] = Use(client: client, last: now)
        refresh()
        scheduleQuiet()
    }

    func isStopped(_ id: UUID) -> Bool { stopped.contains(id) }

    /// Stopped or turned off since `generation` was read.
    func stopped(since generation: Int) -> Bool { self.generation != generation }
    /// An AI app is using the tab: it's in use (`Tab.isInUse`), so nothing puts it away under the app.
    func isUsing(_ id: UUID) -> Bool { inUse[id] != nil }

    /// Stop on the bar: the tab is let go and kept out of reach, and every app is disconnected (`onStop`).
    func stop(_ id: UUID) {
        let client = inUse.removeValue(forKey: id)?.client
        stopped.insert(id)
        generation += 1
        // Stop ends every grant too.
        given = []
        openedByApps = []
        if let client {
            // Every tab any app had is let go too: they're all disconnected.
            inUse = [:]
            onStop?(client)
        }
        refresh()
    }

    /// The app's connection ended: its tabs aren't in use any more.
    func release(_ client: MCPClient) {
        let before = inUse.count
        inUse = inUse.filter { $0.value.client != client }
        if inUse.count != before { refresh() }
    }

    /// The setting was turned off: nothing is in use, and nothing stays stopped.
    func reset() {
        inUse = [:]
        stopped = []
        given = []
        openedByApps = []
        generation += 1
        refresh()
    }

    /// Tabs an app hasn't touched for a while go back to being only yours.
    func forgetQuiet(now: Date = Date()) {
        let before = inUse.count
        inUse = inUse.filter { now.timeIntervalSince($0.value.last) < Self.quietAfter }
        if inUse.count != before { refresh() }
    }

    private func scheduleQuiet() {
        quietTimer?.invalidate()
        guard let next = inUse.values.map(\.last).min() else { return }
        let wait = max(1, next.addingTimeInterval(Self.quietAfter).timeIntervalSinceNow + 0.5)
        quietTimer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { _ in
            MainActor.assumeIsolated {
                AgentControl.shared.forgetQuiet()
                AgentControl.shared.scheduleQuiet()
            }
        }
    }

    // MARK: The bar

    /// What the bar says: the app's own name, as it gave it, or a plain stand-in.
    static func line(for name: String?) -> String {
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else {
            return String(localized: "An AI app is using this tab", comment: "On the bar over a tab an AI app is using through MCP, when the app gave no name.")
        }
        let shown = name.count > 40 ? String(name.prefix(40)) + "…" : name
        return String(localized: "\(shown) is using this tab", comment: "On the bar over a tab an AI app is using through MCP. The placeholder is the app's name, as it gives it.")
    }

    /// Of the window's tabs on screen (one, or two side by side), the one an app is using, else one you gave them.
    private func usedTab(in controller: BrowserWindowController) -> Tab? {
        guard let selected = controller.tabManager.selectedTab else { return nil }
        let shown = controller.tabManager.panes(of: selected)
        return shown.first { inUse[$0.id] != nil } ?? shown.first { isGiven($0.id) }
    }

    /// What the bar over a tab you gave says while no app is at work in it.
    static var givenLine: String {
        String(localized: "You gave this tab to AI apps", comment: "On the bar over a tab you gave to AI apps, while no app is using it. Its button, Take Back, takes the tab back.")
    }

    static var takeBackTitle: String {
        String(localized: "Take Back", comment: "Button on the bar over a tab you gave to AI apps, and the glyph on its sidebar row: the tab is yours alone again.")
    }

    /// Its pane: the page, or its part of a split or tile group.
    private func area(of tab: Tab, in controller: BrowserWindowController) -> NSRect {
        let frames = controller.root.tileFrames
        if frames.count > 1, let index = controller.tabManager.split(for: tab)?.ids.firstIndex(of: tab.id), frames.indices.contains(index) {
            return frames[index]
        }
        return controller.root.cardFrame
    }

    /// The room the bar takes at the top of the page, so a toast sits under it rather than over it.
    func reservedHeight(in controller: BrowserWindowController) -> CGFloat {
        guard let banner = banners[ObjectIdentifier(controller)], banner.superview != nil, !banner.dismissing else { return 0 }
        return banner.frame.height + Tokens.Space.x2
    }

    func refresh() {
        changed.send()
        // Their own background window too: when shown, it has the bar like any other.
        let controllers = WindowManager.shared.everyController
        let live = Set(controllers.map(ObjectIdentifier.init))
        for (key, banner) in banners where !live.contains(key) {
            banner.removeFromSuperview()
            banners[key] = nil
        }
        for controller in controllers { refresh(controller) }
    }

    func refresh(_ controller: BrowserWindowController) {
        let key = ObjectIdentifier(controller)
        guard let tab = usedTab(in: controller) else {
            if let banner = banners.removeValue(forKey: key) { banner.dismiss() }
            return
        }
        let use = inUse[tab.id]
        let banner: ToastView
        if let existing = banners[key], existing.superview === controller.root.overlay, !existing.dismissing {
            banner = existing
        } else {
            banners[key]?.removeFromSuperview()
            banner = ToastView()
            banner.actionButton.title = String(localized: "Stop", comment: "Button on the bar over a tab an AI app is using: stops it and disconnects the app.")
            banner.secondaryButton.title = Self.takeBackTitle
            banners[key] = banner
            controller.root.overlay.addSubview(banner)
            banner.slidesFromTop = true
            place(banner, for: tab, in: controller)
            banner.present()
        }
        let tabID = tab.id
        // Stop while an app is at work; Take Back on a tab you gave, beside it.
        banner.actionButton.isHidden = use == nil
        banner.secondaryButton.isHidden = !isGiven(tabID)
        banner.actionButton.onClick = { _ in AgentControl.shared.stop(tabID) }
        banner.secondaryButton.onClick = { _ in AgentControl.shared.takeBack(tabID) }
        let line = use.map { Self.line(for: $0.client.name) } ?? Self.givenLine
        if banner.label.stringValue != line {
            banner.label.stringValue = line
            Announcement.post(line, priority: .medium)
        }
        banner.setAccessibilityLabel(line)
        banner.needsLayout = true
        place(banner, for: tab, in: controller)
    }

    /// Keeps the bar over its page when the page moves: the sidebar shown or hidden, a split, a resize.
    func reposition(in controller: BrowserWindowController) {
        guard let banner = banners[ObjectIdentifier(controller)], banner.superview != nil, let tab = usedTab(in: controller) else { return }
        place(banner, for: tab, in: controller)
    }

    private func place(_ banner: ToastView, for tab: Tab, in controller: BrowserWindowController) {
        let area = area(of: tab, in: controller)
        let size = banner.size(maxWidth: max(160, area.width - Tokens.Space.x12))
        banner.frame = NSRect(x: round(area.midX - size.width / 2), y: area.minY + Tokens.Space.x3, width: size.width, height: size.height)
        banner.needsLayout = true
    }

    #if DEBUG
    var debugBannerLines: [String] { banners.values.filter { $0.superview != nil && !$0.dismissing }.map(\.label.stringValue) }
    /// The shown bars' buttons, left to right.
    var debugBannerButtons: [String] {
        banners.values.filter { $0.superview != nil && !$0.dismissing }
            .flatMap { [$0.secondaryButton, $0.actionButton].filter { !$0.isHidden }.map(\.title) }
    }
    #endif
}
