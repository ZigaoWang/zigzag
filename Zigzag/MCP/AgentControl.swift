import AppKit

/// Which tabs an AI app is using, and the strip that says so on each one with Stop (#631). A tab is in use from the app's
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
    /// Sent when a tab starts or stops being in use, and when an app may upload to a site without asking.
    let changed = Signal<Void>()
    private(set) var stopped: Set<UUID> = []
    /// Bumped on every Stop and when the setting turns off, so earlier tool calls never act after.
    private var generation = 0
    /// How often each tab was taken back. Never cleared, so a tool running in one stops even if it's given again.
    private var takeBacks: [UUID: Int] = [:]
    /// Told when you press Stop: every AI app is cut off.
    var onStop: ((MCPClient) -> Void)?
    private var quietTimer: Timer?

    /// What an app is doing in a tab now, for its strip and its sidebar row: from a tool's start until it has been
    /// idle `idleAfter`, then Done for `doneFor`, then nothing.
    struct Activity: Equatable {
        var client: MCPClient
        var doing: AIUseDoing?
        var running = 0
        var done = false
        /// You pressed Stop, here or on another tab: there's nothing left to stop.
        var wasStopped = false
        /// When a tool last began to click, type or press a key there, and when it ended, nil while it runs.
        var actBegan: Date?
        var actEnded: Date?
    }
    private(set) var activity: [UUID: Activity] = [:]
    private var settling: [UUID: Timer] = [:]
    var idleAfter: TimeInterval = 10
    var doneFor: TimeInterval = 1.5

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

    // MARK: Uploads

    /// Sites you let an app upload to without asking again, by the app and the site's origin. Never saved: they end
    /// with the app's session, Stop, Reset Key, AI apps turned off, or quitting.
    private(set) var uploadGrants: Set<String> = []
    private static func grantKey(_ client: MCPClient, _ origin: String) -> String { client.key + "\n" + origin }
    func mayUpload(_ client: MCPClient, to origin: String) -> Bool { uploadGrants.contains(Self.grantKey(client, origin)) }
    func allowUploads(_ client: MCPClient, to origin: String) {
        uploadGrants.insert(Self.grantKey(client, origin))
        changed.send()
    }

    /// Tabs where an app's click made the page ask for a file, and Zigzag said no in its place: told with the
    /// click's answer.
    private var refusedChoosers: Set<UUID> = []
    /// Tabs of an app's own whose page asked for a new tab past the app's limits, and which limit: told the same way.
    private var refusedTabs: [UUID: String] = [:]

    /// An app is clicking or pressing a key in the tab right now: a file chooser the page asks for is its doing.
    func isClicking(_ id: UUID) -> Bool {
        guard let now = activity[id], now.running > 0, !now.done else { return false }
        switch now.doing {
        case .clicking?, .pressing?: return true
        default: return false
        }
    }

    /// With only tabs you give them, an app acts in the tab, or did a moment ago, and you haven't pressed anything there
    /// since it began: what the page opens is the app's doing, and stays behind what you're on.
    func opensBehind(_ tab: Tab) -> Bool {
        guard let now = activity[tab.id], let began = now.actBegan, isGiven(tab.id), AIAppsSetting.isGivenOnly,
              now.actEnded.map({ Date().timeIntervalSince($0) < PageInput.questionWindow }) ?? true else { return false }
        guard let webView = tab.webView, let yours = PageInput.sincePress(in: webView) else { return true }
        return yours > Date().timeIntervalSince(began)
    }

    func noteRefusedChooser(_ id: UUID) { refusedChoosers.insert(id) }
    /// Whether a chooser was refused in the tab since last asked.
    func takeRefusedChooser(_ id: UUID) -> Bool { refusedChoosers.remove(id) != nil }
    func noteRefusedTab(_ id: UUID, _ reason: String) { refusedTabs[id] = reason }
    /// Why the tab's page was refused a new tab since last asked.
    func takeRefusedTab(_ id: UUID) -> String? { refusedTabs.removeValue(forKey: id) }
    /// The most tabs apps may have open of their own at once.
    static var openedCap: Int { MCPTools.openedCap }

    /// Counts one more new tab of the apps' own, or says which limit it's past.
    func countNewTab() -> String? {
        if openedByApps.count >= Self.openedCap { return MCPSafety.tooManyTabs }
        return opens.open() ? nil : MCPSafety.tooManyNewTabs
    }

    /// Whether you can give this tab: an everyday window's website, never a private window's, nor their own profile's.
    static func canGive(_ tab: Tab, isPrivate: Bool) -> Bool {
        guard !isPrivate, !tab.isPrivate, !tab.profile.isHeadless, let url = tab.url else { return false }
        return MCPSafety.isShown(url: url, isPrivate: false)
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
        endActivity(id)
        takeBacks[id, default: 0] += 1
        refresh()
    }

    func takeBackAll() {
        guard !given.isEmpty || !openedByApps.isEmpty else { return }
        let ids = given.union(openedByApps)
        given = []
        openedByApps = []
        inUse = inUse.filter { !ids.contains($0.key) }
        ids.forEach(endActivity)
        for id in ids { takeBacks[id, default: 0] += 1 }
        refresh()
    }

    /// release_tab: the app gives a tab back without closing it.
    func released(_ id: UUID) {
        given.remove(id)
        openedByApps.remove(id)
        inUse[id] = nil
        endActivity(id)
        refresh()
    }

    /// The tab closed: its grant ends with it, so a tab reopened later isn't theirs again.
    func forget(_ id: UUID) {
        guard isGiven(id) || inUse[id] != nil || activity[id] != nil else { return }
        given.remove(id)
        openedByApps.remove(id)
        inUse[id] = nil
        endActivity(id)
        refresh()
    }

    /// The app just used this tab.
    func touch(_ tab: Tab, by client: MCPClient, now: Date = Date()) {
        inUse[tab.id] = Use(client: client, last: now)
        var current = activity[tab.id] ?? Activity(client: client)
        current.client = client
        current.done = false
        current.wasStopped = false
        activity[tab.id] = current
        if current.running == 0 { settle(tab.id) }
        refresh()
        scheduleQuiet()
    }

    /// A tool starts on the tab: the strip says what it does until it ends.
    func began(_ doing: AIUseDoing?, on tab: Tab, by client: MCPClient) {
        var current = activity[tab.id] ?? Activity(client: client)
        current.doing = doing
        current.running += 1
        if doing?.acts == true {
            current.actBegan = Date()
            current.actEnded = nil
        }
        activity[tab.id] = current
        settling.removeValue(forKey: tab.id)?.invalidate()
        touch(tab, by: client)
    }

    /// The tool found the element it acts on: its name, for the strip.
    func describe(_ doing: AIUseDoing, on id: UUID) {
        guard var current = activity[id], current.running > 0, current.doing != doing else { return }
        current.doing = doing
        activity[id] = current
        refresh()
    }

    func ended(on id: UUID) {
        guard var current = activity[id] else { return }
        current.running = max(0, current.running - 1)
        if current.running == 0, current.actBegan != nil, current.actEnded == nil { current.actEnded = Date() }
        activity[id] = current
        if current.running == 0, !current.done { settle(id) }
    }

    /// An app at work in the tab: a tool runs, or one ran a moment ago.
    func isWorking(_ id: UUID) -> Bool { activity[id].map { !$0.done } ?? false }

    /// Idle for `idleAfter`: Done, then gone after `doneFor`.
    private func settle(_ id: UUID) {
        settling.removeValue(forKey: id)?.invalidate()
        settling[id] = Timer.scheduledTimer(withTimeInterval: idleAfter, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishActivity(id) }
        }
    }

    /// The next step for an idle tab: Done, or after Done, nothing.
    func finishActivity(_ id: UUID) {
        guard var current = activity[id], current.running == 0 else { return }
        settling.removeValue(forKey: id)?.invalidate()
        if current.done {
            activity[id] = nil
        } else {
            current.done = true
            activity[id] = current
            settling[id] = Timer.scheduledTimer(withTimeInterval: doneFor, repeats: false) { [weak self] _ in
                MainActor.assumeIsolated { self?.finishActivity(id) }
            }
        }
        refresh()
    }

    /// Done now, whatever still runs, and gone after `doneFor`.
    private func markDone(_ id: UUID) {
        guard var current = activity[id], !current.done else { return }
        current.running = 0
        current.done = true
        activity[id] = current
        settling.removeValue(forKey: id)?.invalidate()
        settling[id] = Timer.scheduledTimer(withTimeInterval: doneFor, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.finishActivity(id) }
        }
    }

    private func endActivity(_ id: UUID) {
        settling.removeValue(forKey: id)?.invalidate()
        activity[id] = nil
    }

    func isStopped(_ id: UUID) -> Bool { stopped.contains(id) }

    /// What a tool notes of its tab as it starts: every Stop, and each time that tab was taken back.
    func generation(of id: UUID) -> Int { generation + takeBacks[id, default: 0] }
    /// Stopped, turned off, or this tab taken back since `generation(of:)` was read.
    func stopped(since generation: Int, on id: UUID) -> Bool { self.generation(of: id) != generation }
    /// An AI app is using the tab: it's in use (`Tab.isInUse`), so nothing puts it away under the app.
    func isUsing(_ id: UUID) -> Bool { inUse[id] != nil }

    /// Stop on the bar: the tab is let go and kept out of reach, and every app is disconnected (`onStop`).
    func stop(_ id: UUID) {
        // Its session may have ended while the strip still says Done: Stop there cuts the app off as well.
        let client = inUse.removeValue(forKey: id)?.client ?? activity[id].flatMap { $0.wasStopped ? nil : $0.client }
        stopped.insert(id)
        generation += 1
        // Stop ends every grant too.
        given = []
        openedByApps = []
        uploadGrants = []
        // The strip says Done at once, then goes.
        if let client {
            // Every tab any app had is let go too: they're all disconnected.
            inUse = [:]
            for id in activity.keys {
                activity[id]?.wasStopped = true
                markDone(id)
            }
            onStop?(client)
        } else {
            markDone(id)
        }
        refresh()
    }

    /// The app's connection ended: its tabs aren't in use any more.
    func release(_ client: MCPClient) {
        uploadGrants = uploadGrants.filter { !$0.hasPrefix(client.key + "\n") }
        let before = inUse.count
        inUse = inUse.filter { $0.value.client != client }
        let ending = activity.filter { $0.value.client == client && !$0.value.done }.keys
        // Its session ended: Done at once rather than after the idle wait.
        ending.forEach(markDone)
        if inUse.count != before || !ending.isEmpty { refresh() }
    }

    /// The setting was turned off, as Stop also does: nothing is in use, and nothing stays stopped. A strip already saying
    /// Done says it for its moment.
    func reset() {
        inUse = [:]
        activity.filter { !$0.value.done }.keys.forEach(endActivity)
        stopped = []
        given = []
        openedByApps = []
        uploadGrants = []
        refusedChoosers = []
        refusedTabs = [:]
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

    /// What the bar over a tab you gave says while no app is at work in it.
    static var givenLine: String {
        String(localized: "You gave this tab to AI apps", comment: "On the bar over a tab you gave to AI apps, while no app is using it. Its button, Take Back, takes the tab back.")
    }

    static var takeBackTitle: String {
        String(localized: "Take Back", comment: "Button on the bar over a tab you gave to AI apps, and the glyph on its sidebar row: the tab is yours alone again.")
    }

    /// The tab each of the window's shown panes holds.
    private func panes(in controller: BrowserWindowController) -> [(card: PageCardView, tab: Tab?)] {
        controller.root.paneCards.enumerated().filter { $0.offset == 0 || !$0.element.isHidden }.map { _, card in
            (card, (card.webView as? BrowserWebView)?.owner)
        }
    }

    /// What a tab's strip says, if it has one: never in a private window, nor on a file or Zigzag's own pages.
    func strip(for tab: Tab, isPrivate: Bool) -> AIUseStripView.State? {
        guard !isPrivate, !tab.isPrivate, MCPSafety.isShown(url: tab.url, isPrivate: false) else { return nil }
        let given = isGiven(tab.id)
        guard let now = activity[tab.id] else {
            guard given else { return nil }
            return AIUseStripView.State(line: Self.givenLine, app: nil, stops: inUse[tab.id] != nil, takesBack: true, isGiven: true, spoken: Self.givenLine)
        }
        let app = Self.shownName(now.client.name)
        let line = now.done ? AIUseWords.done(app) : now.doing?.sentence(app) ?? Self.line(for: now.client.name)
        // Stop keeps its place while the strip says Done, so a press meant for it never lands on Take Back.
        return AIUseStripView.State(line: line, app: app, stops: inUse[tab.id] != nil || !now.wasStopped, takesBack: given, isGiven: given,
                                    spoken: Self.line(for: now.client.name))
    }

    /// The app's own name, cut short, or a plain stand-in.
    static func shownName(_ name: String?) -> String {
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !name.isEmpty else { return AIUseWords.unnamedApp }
        return name.count > 40 ? String(name.prefix(40)) + "…" : name
    }

    /// The room the strip takes at the top of the page, so a toast sits under it.
    func reservedHeight(in controller: BrowserWindowController) -> CGFloat { controller.root.card.aiStripRoom }

    func refresh() {
        changed.send()
        // Their own background window too: when shown, it has the strip like any other. Only the app's own control
        // puts strips on windows.
        guard self === Self.shared else { return }
        var controllers = WindowManager.shared.everyController
        #if DEBUG
        controllers += (MCPBrowser.testWindows ?? []).filter { window in !controllers.contains { $0 === window } }
        #endif
        for controller in controllers { refresh(controller) }
    }

    #if DEBUG
    /// Every card a strip was put on, for the tests.
    private let cards = NSHashTable<PageCardView>.weakObjects()
    #endif

    func refresh(_ controller: BrowserWindowController) {
        #if DEBUG
        controller.root.paneCards.forEach(cards.add)
        #endif
        let isPrivate = controller.tabManager.isPrivate
        for (card, tab) in panes(in: controller) {
            guard let tab, let state = strip(for: tab, isPrivate: isPrivate) else {
                card.showAIUse(nil, for: tab?.id)
                card.isUsedByApp = false
                continue
            }
            let id = tab.id
            card.showAIUse(state, for: id, stop: { [weak self] in self?.stop(id) }, takeBack: { [weak self] in self?.takeBack(id) })
            card.isUsedByApp = isWorking(id)
        }
        for card in controller.root.paneCards.dropFirst() where card.isHidden {
            card.showAIUse(nil)
            card.isUsedByApp = false
        }
    }

    #if DEBUG
    private var shownStrips: [AIUseStripView] {
        cards.allObjects.compactMap(\.aiStrip).filter { $0.superview != nil && !$0.isLeaving }
    }
    var debugBannerLines: [String] { shownStrips.compactMap { $0.state?.spoken } }
    /// The shown strips' buttons, left to right.
    var debugBannerButtons: [String] {
        shownStrips.flatMap { [$0.takeBackButton, $0.stopButton].filter { !$0.isHidden }.map(\.title) }
    }
    #endif
}
