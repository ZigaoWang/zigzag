import AppKit
import WebKit

/// One window's tabs by space. The tabs belong to its `TabStore`: the window's own, or shared by every everyday window
/// when Settings › Tabs shares them (#162). Current space, selection per space and MRU order are per window. Views read
/// from it; they never own web views.
final class TabManager {
    enum Change {
        /// Tabs added, removed or moved, or bookmarks changed.
        case structure
        case selection
        case space
        /// A tab navigated or changed title: nothing to redraw here, but worth saving.
        case content
    }

    /// Its own tabs, or every everyday window's while shared (#162).
    private(set) var store: TabStore
    // Any change resets the cached extension tab lists (`extensionList`) in every window showing them.
    private(set) var tabsBySpace: [UUID: [Tab]] {
        get { store.tabsBySpace }
        _modify { yield &store.tabsBySpace; store.listsChanged() }
    }
    private(set) var bookmarkTabs: [UUID: Tab] {
        get { store.bookmarkTabs }
        _modify { yield &store.bookmarkTabs; store.listsChanged() }
    }
    private var selectedBySpace: [UUID: UUID] = [:]
    private(set) var currentSpaceID: UUID { didSet { extensionLists.removeAll(); followProxy() } }
    /// MRU order in this window, for Control+Tab.
    private(set) var recentTabIDs: [UUID] = []
    /// Tabs opened from another since you last switched tabs: closing one goes back toward its opener, as in Chrome.
    private var openedSinceSwitch: Set<UUID> = []
    /// A tab you opened yourself (⌘T, New Tab), and the tab you were on: closing it before you switch goes back there.
    private var newTabReturns: [UUID: UUID] = [:]
    /// Set while a selection is Zigzag's own (a new or reopened tab, after a close), which keeps `openedSinceSwitch`.
    private var selectingQuietly = false
    #if DEBUG
    var closedTabCount: Int { closedTabs.count }
    #endif
    private var closedTabs: [ClosedTab] {
        get { store.closedTabs }
        _modify { yield &store.closedTabs }
    }
    /// Closed tabs brought back, by the id each had: the new tab's id.
    private var reopenedAs: [UUID: UUID] {
        get { store.reopenedAs }
        _modify { yield &store.reopenedAs }
    }
    /// How many closed tabs ⇧⌘T and ⌘Z can reopen (`TabStore.closedLimit`).
    private var closedLimit: Int {
        get { store.closedLimit }
        set { store.closedLimit = newValue }
    }
    /// Tab groups (#209) by id; membership is on `Tab.groupID`.
    private(set) var groups: [UUID: TabGroup] {
        get { store.groups }
        _modify { yield &store.groups }
    }
    /// Groups removed with their last tab, so reopening the tab restores its group.
    private var emptiedGroups: [UUID: TabGroup] {
        get { store.emptiedGroups }
        _modify { yield &store.emptiedGroups }
    }

    weak var host: TabHost? {
        didSet {
            // All its tabs, or with shared tabs (#162) those no window shows yet.
            let alone = store.managers.count <= 1
            allTabs.forEach { if alone || $0.host == nil { $0.host = host } }
        }
    }
    let changed = Signal<Change>()

    private var libraryToken: SignalToken?

    /// Saves navigation for crash recovery (`TabStore.watch`).
    private func watch(_ tab: Tab) { store.watch(tab) }
    private var suspendTimer: Timer?

    /// A tab closed by a change elsewhere (a space or pinned page deleted): no longer watched, among the recent or in a
    /// split.
    private func forget(_ tab: Tab) {
        store.unwatch(tab.id)
        recentTabIDs.removeAll { $0 == tab.id }
        splits.removeAll { $0.contains(tab.id) }
    }

    struct ClosedTab {
        /// The closed tab's own id, so undo brings back that tab, not just the latest closed one.
        var id = UUID()
        let url: URL?
        let title: String
        let spaceID: UUID
        let index: Int
        let interactionState: Data?
        var customTitle: String? = nil
        var customIcon: String? = nil
        /// The split it was half of, so bringing it back puts it beside its partner again.
        var split: SplitPair? = nil
        /// When it was last looked at: brought back, it's as recent as it was, so Clear and the fading see it so too.
        var lastActivated = Date()
        /// The tab it sat under, and the tabs that sat under it (they moved up a level): brought back, it goes under
        /// the one again and takes the others back, if they're still where it left them.
        var parentID: UUID? = nil
        var childIDs: [UUID] = []
        /// Whether the tabs under it were folded away, so they come back folded.
        var isCollapsed = false
        /// You had muted it: it comes back muted.
        var isMuted = false
        /// Its tab group; reopening restores it (and the group if it was removed).
        var groupID: UUID? = nil
        /// When it closed, so ⇧⌘T takes the latest closed anywhere, tab or window.
        var closedAt = Date()
        /// The pinned page or favorite it was: brought back, it opens there again rather than as a tab (#549).
        var bookmarkID: UUID? = nil
        /// Closed because its space left the library (sync, a backup, undo): for ⇧⌘T here only, never sent as a close.
        var leftWithSpace = false
        /// Its page, if Zigzag wrote it (`Tab.writtenPage`).
        var writtenPage: String? = nil
    }

    /// Private windows share one throwaway store between their tabs, gone when the window closes.
    var privateStore: WKWebsiteDataStore? { store.privateStore }
    var isPrivate: Bool { privateStore != nil }
    /// The one profile whose spaces this window shows: AI apps' window keeps to theirs.
    let keepsToProfile: UUID?

    /// Whether the window may show a space: never from a private one, only those it keeps to.
    func mayShowSpace(_ space: UUID) -> Bool { !isPrivate && keepsTo(space) }

    /// Its profile's spaces when it keeps to one, else all but AI Apps'.
    func keepsTo(_ space: UUID) -> Bool { Self.keeps(space, to: keepsToProfile) }

    private static func keeps(_ space: UUID, to profile: UUID?) -> Bool {
        guard let profile else { return !Library.shared.isAIAppsSpace(space) }
        return Library.shared.profileID(ofSpace: space) == profile
    }

    /// The spaces the window lists to go to: yours, or its profile's when it keeps to one.
    var listedSpaces: [SpaceInfo] {
        guard let keepsToProfile else { return Library.shared.yourSpaces }
        return Library.shared.spaces(in: keepsToProfile)
    }

    /// `store`: a shared store (#162); nil creates one. Private windows always get their own.
    init(spaceID: UUID? = nil, isPrivate: Bool = false, store: TabStore? = nil, keepsToProfile: UUID? = nil) {
        self.keepsToProfile = keepsToProfile
        self.store = (isPrivate ? nil : store) ?? TabStore(isPrivate: isPrivate)
        let requested = spaceID.flatMap { Library.shared.space($0)?.id }.flatMap { Self.keeps($0, to: keepsToProfile) ? $0 : nil }
        currentSpaceID = requested ?? Self.firstSpace(keepingTo: keepsToProfile)
        self.store.attach(self)
        followProxy()
        libraryToken = Library.shared.changed.observe { [weak self] in
            // Favorites and pinned pages count among the navigable tabs.
            self?.extensionLists.removeAll()
            self?.libraryDidChange()
            Brand.libraryChanged()
        }
        suspendTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                Freezes.mark("tab sleep check")
                self?.sleepIdleTabs()
            }
        }
        // Slack, so the system can fold it into other wake-ups instead of waking the Mac for it.
        suspendTimer?.tolerance = 10
    }

    /// A private window's pages use the proxy setting of the profile of the space it shows.
    private func followProxy() {
        if let privateStore { ProfileProxy.follow(privateStore, profile: profile.id, isPrivate: true) }
    }

    /// Set once the window is closed.
    private(set) var isInvalidated = false

    /// True when no other window shows its tabs; closing it closes them.
    var isLastView: Bool { store.managers.allSatisfy { $0 === self } }

    /// The window closes. The last window of a store closes its tabs; with shared tabs (#162) they stay with the other
    /// windows, which can now show its pages and get its tabs' links.
    func invalidate() {
        guard !isInvalidated else { return }
        suspendTimer?.invalidate()
        isInvalidated = true
        store.detach(self)
        let others = store.managers
        guard let heir = others.first else {
            allTabs.forEach { $0.close(keepingSnapshot: !isPrivate) }
            tabsBySpace = [:]
            bookmarkTabs = [:]
            return
        }
        var released: [Tab] = []
        for tab in allTabs {
            if tab.shownBy === self { tab.shownBy = nil; released.append(tab) }
            if tab.host == nil || tab.host === host { Self.rehost(tab, to: heir.host) }
        }
        // Pages waiting in another window show there now.
        for other in others {
            other.listChanged()
            if released.contains(where: other.isShowing) { other.pageTaken() }
        }
    }

    // MARK: Windows sharing their tabs

    /// Set while applying another window's change, so it isn't relayed back.
    private var isRelaying = false

    /// Pages on screen at the last draw; another window's change redraws only if they differ.
    private var shownLastTime: [UUID] = []
    private var shownSignature: [UUID] {
        guard let tab = selectedTab else { return [] }
        return [tab.id] + (split(for: tab)?.ids ?? [])
    }

    /// The tab extensions were last told you're on in this window; nil on the empty page.
    private weak var toldActive: Tab?

    /// Selection changed. Pages this window stopped showing appear in any shared window waiting for them. `leftAt`: when
    /// you left them, for a caller that has marked the page you're on now.
    private func selectionChanged(leftAt: Date = Date()) {
        let before = shownLastTime
        shownLastTime = shownSignature
        // Every page gone from sight was seen until then, however it left. The one you were on comes first in `before`,
        // and the pages beside it count as a second earlier, so it stays the last used.
        for (place, id) in before.enumerated() where !shownLastTime.contains(id) {
            let seen = place == 0 ? leftAt : leftAt.addingTimeInterval(-1)
            if let tab = tab(with: id), tab.lastActivated < seen { tab.markActivated(at: seen) }
        }
        if #available(macOS 15.4, *), selectedTab !== toldActive {
            let previous = toldActive.flatMap { self.tab(with: $0.id) }
            toldActive = selectedTab
            if let tab = selectedTab { SwitchSteps.time("extensions told") { ExtensionCenter.tabActivated(tab, previous: previous) } }
        }
        changed.send(.selection)
        let released = Set(before).subtracting(shownLastTime)
        guard !released.isEmpty, !isInvalidated, store.isShared else { return }
        for other in store.managers where other !== self {
            guard let tab = other.selectedTab else { continue }
            if other.panes(of: tab).contains(where: { released.contains($0.id) && $0.shownBy !== other }) { other.pageTaken() }
        }
    }

    /// Another window changed the tabs: fix selections that lost their tab and redraw the list (and the page if it
    /// changed).
    func listChanged() {
        guard !isInvalidated else { return }
        isRelaying = true
        defer { isRelaying = false }
        extensionLists.removeAll()
        settleSelection()
        changed.send(.structure)
        if shownSignature != shownLastTime { selectionChanged() }
    }

    /// Replaces each space's selection that was closed or moved elsewhere with the previous tab there (preferring one
    /// no other window shows), else the first, else none. `here`: the space you're in too.
    private func settleSelection(here: Bool = true) {
        for (space, id) in selectedBySpace where here || space != currentSpaceID {
            if let tab = tab(with: id), tab.isFavorite || tab.spaceID == space { continue }
            let list = tabs(in: space)
            let recent = recentTabs.filter { $0.spaceID == space && !$0.isFavorite && !$0.isClosed }
            let free = recent.first { !isShownElsewhere($0) } ?? list.first { !isShownElsewhere($0) }
            selectedBySpace[space] = (free ?? recent.first ?? list.first)?.id
        }
    }

    /// Whether this window shows the tab's page now (selected or beside it).
    func isShowing(_ tab: Tab) -> Bool {
        guard !isInvalidated, let selected = selectedTab else { return false }
        return selected === tab || panes(of: selected).contains { $0 === tab }
    }

    /// Pages on screen in this window.
    var allTabsShownNow: [Tab] { selectedTab.map(panes(of:)) ?? [] }

    /// Whether the tab is selected in any space here.
    func hasChosen(_ tab: Tab) -> Bool { selectedBySpace.values.contains(tab.id) }

    /// Whether a swipe in this window may show `tab`'s picture at once: a space's chosen tab or a page beside it, made
    /// ready while the window is still, or the page that opened one in sight, for a swipe back to it (`TabPictures`
    /// never packs it).
    func keepsPictureDrawn(_ tab: Tab) -> Bool {
        if let shown = selectedTab, panes(of: shown).contains(where: { $0.opener === tab }) { return true }
        return selectedBySpace.contains { space, id in
            guard let chosen = self.tab(with: id) else { return false }
            return chosen === tab || split(for: chosen, in: space)?.contains(tab.id) == true
        }
    }

    /// Another sharing window shows this page; this one shows a placeholder offering to bring it here.
    func isShownElsewhere(_ tab: Tab) -> Bool { store.isShared && store.isShownElsewhere(tab, than: self) }

    /// Takes these pages from the window showing them. Returns the windows to notify once they're here.
    private func claim(_ pages: [Tab]) -> [TabManager] {
        var losers: [TabManager] = []
        for page in pages {
            if let owner = page.shownBy, owner !== self, owner.isShowing(page), !losers.contains(where: { $0 === owner }) { losers.append(owner) }
            own(page)
        }
        // Another window's mini player releases the video.
        if store.isShared, pages.contains(where: \.isInMiniPlayer) {
            for other in store.managers where other !== self && !losers.contains(where: { $0 === other }) { losers.append(other) }
        }
        return losers
    }

    /// Called before drawing a page; takes it if no other window shows it.
    func mayShow(_ page: Tab) -> Bool {
        guard !isShownElsewhere(page) else { return false }
        own(page)
        return true
    }

    private func own(_ page: Tab) {
        page.shownBy = self
        Self.rehost(page, to: host)
    }

    /// Moves a tab to another window: its links open there and extensions are told.
    private static func rehost(_ tab: Tab, to host: TabHost?) {
        guard let host, tab.host !== host else { return }
        let old = tab.host as? BrowserWindowController
        tab.host = host
        tab.store?.listsChanged()
        if #available(macOS 15.4, *), let old, !old.tabManager.isPrivate,
           let place = old.tabManager.tabsForExtensions.firstIndex(where: { $0 === tab }) {
            ExtensionCenter.tabMoved(tab, from: place, in: old)
        }
    }

    /// Another window took a page shown here.
    private func pageTaken() {
        isRelaying = true
        defer { isRelaying = false }
        selectionChanged()
    }

    /// A new sharing window starts with this one's selections in other spaces and none in its own space (for a new tab
    /// or the command bar).
    func startSelection(from other: TabManager) {
        guard other.store === store, other !== self else { return }
        selectedBySpace = other.selectedBySpace
        selectedBySpace[currentSpaceID] = nil
        recentTabIDs = other.recentTabIDs
    }

    /// The page moved to another sharing window (Move to New Window, drag out): select the previous tab here,
    /// preferring one no other window shows, as if closed. The tab stays open.
    func moveOn(from tab: Tab) {
        guard let selected = selectedTab, isShowing(tab) else { return }
        let space = selected.spaceID
        let gone = Set(panes(of: selected).map(\.id) + [selected.id])
        let rest = recentTabs.filter { !gone.contains($0.id) && $0.spaceID == space && !$0.isClosed }
            + tabs(in: space).filter { !gone.contains($0.id) }
        if let next = rest.first(where: { !isShownElsewhere($0) }) {
            select(next, claiming: false)
        } else {
            selectedBySpace[space] = nil
            selectionChanged()
        }
    }

    /// Sharing turned on or off in Settings › Tabs (`TabStore.share`, `unshare`); now shows `store`'s tabs.
    func adopt(store new: TabStore) {
        guard new !== store else { return }
        store.detach(self)
        store = new
        new.attach(self)
    }

    /// The store changed: fix selections it no longer has and redraw.
    func storeChanged() {
        isRelaying = true
        defer { isRelaying = false }
        extensionLists.removeAll()
        recentTabIDs = recentTabIDs.filter { tab(with: $0) != nil }
        // Nested tabs whose parent moved to another window move to the top level.
        for space in Array(tabsBySpace.keys) { repairTree(in: space) }
        settleSelection()
        settleGroups()
        changed.send(.structure)
        shownLastTime = []
        selectionChanged()
    }

    func forgetExtensionLists() { extensionLists.removeAll() }

    // MARK: Reading

    /// The profile of the space you're in.
    var profile: Profile { Profiles.shared.profile(forSpace: currentSpaceID) }

    /// A space on this profile for something that belongs there (a page one of its extensions opens): the one
    /// you're in if it's on that profile, else one with tabs in this window, else the profile's first.
    func space(for profile: Profile) -> UUID? {
        if self.profile === profile { return currentSpaceID }
        let spaces = Library.shared.spaces(in: profile.id).map(\.id)
        return spaces.first { !tabs(in: $0).isEmpty } ?? spaces.first
    }
    /// That profile's extensions; none in a private window, where extensions don't run.
    @available(macOS 15.4, *)
    var extensionHost: ExtensionHost? { isPrivate ? nil : profile.extensions }
    var currentSpace: SpaceInfo { Library.shared.space(currentSpaceID) ?? Library.shared.spaces[0] }

    /// Where a window starts or goes when its space is gone: its first listed space.
    static func firstSpace(keepingTo profile: UUID?) -> UUID {
        let listed = profile.map { Library.shared.spaces(in: $0) } ?? Library.shared.yourSpaces
        return listed.first?.id ?? Library.shared.spaces[0].id
    }
    var currentTabs: [Tab] { tabs(in: currentSpaceID) }
    func tabs(in spaceID: UUID) -> [Tab] { tabsBySpace[spaceID] ?? [] }

    var allTabs: [Tab] { tabsBySpace.values.flatMap { $0 } + Array(bookmarkTabs.values) }
    /// Whether any space has a tab open here. Pinned tabs and favorites aren't counted: every window has those.
    var hasTabs: Bool { tabsBySpace.values.contains { !$0.isEmpty } }

    var selectedTab: Tab? { selectedTab(in: currentSpaceID) }

    func selectedTab(in spaceID: UUID) -> Tab? {
        guard let id = selectedBySpace[spaceID] else { return nil }
        return tab(with: id)
    }

    /// Asked once per sidebar row on every refresh: the store keeps its tabs by id (`TabStore.tab(with:)`).
    func tab(with id: UUID) -> Tab? { store.tab(with: id) }

    func bookmarkTab(for bookmarkID: UUID) -> Tab? { bookmarkTabs[bookmarkID] }

    /// MRU across spaces: this window's order, then with shared tabs (#162) tabs opened elsewhere, most recently viewed
    /// first.
    var recentTabs: [Tab] {
        // One pass to index the tabs, not a search for each id.
        let tabs = allTabs
        let byID = Dictionary(tabs.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let recent = recentTabIDs.compactMap { byID[$0] }
        guard store.isShared, recent.count < tabs.count else { return recent }
        let seen = Set(recentTabIDs)
        return recent + tabs.filter { !seen.contains($0.id) }.sorted { $0.lastActivated > $1.lastActivated }
    }

    // MARK: Creating

    /// Where a new tab goes in the list (Settings › Tabs). Next to the current tab is what Chrome and Safari do, so
    /// a tab shows up where you were looking; Arc's way, on top, and the bottom are choices. Next to tabs from the
    /// same site (#188) puts a page with the tabs already open from its site, and one from a site with none open
    /// where the choice before it put tabs (`otherNewTabPlace`).
    enum NewTabPlace: String, CaseIterable { case next, top, bottom, sameSite }
    static var newTabPlace: NewTabPlace {
        get { UserDefaults.standard.string(forKey: "NewTabPlace").flatMap(NewTabPlace.init(rawValue:)) ?? .next }
        set {
            let was = newTabPlace
            if newValue == .sameSite, was != .sameSite { UserDefaults.standard.set(was.rawValue, forKey: "NewTabPlaceOtherwise") }
            UserDefaults.standard.set(newValue.rawValue, forKey: "NewTabPlace")
        }
    }

    /// Where a new tab goes that has no tab from its site to go beside: the choice made before Next to Tabs from the
    /// Same Site, or the one itself when that isn't on.
    static var otherNewTabPlace: NewTabPlace {
        let place = newTabPlace
        guard place == .sameSite else { return place }
        let before = UserDefaults.standard.string(forKey: "NewTabPlaceOtherwise").flatMap(NewTabPlace.init(rawValue:)) ?? .next
        return before == .sameSite ? .next : before
    }

    /// What counts as one site for placing tabs: the registrable domain (mail.google.com and docs.google.com are
    /// google.com), or the whole host where there isn't one (an IP address, localhost).
    nonisolated static func site(of url: URL?) -> String? {
        guard let url, let identity = SiteIdentity(url: url), let scheme = identity.scheme,
              scheme == "http" || scheme == "https" else { return nil }
        return identity.site
    }

    /// Where a new tab lands in a space's list: next to the tab it came from, or below the tab you're on; from a page
    /// that isn't in the list, a pinned one or a favorite, at the top. After the others that page already opened
    /// there, so a row of links stays in reading order. Next to a tab means after the tabs nested under it too.
    /// The tab a new one goes beside: `beside` when it's in the space's list, else the one you're on.
    private func neighbor(_ beside: Tab?, in space: UUID) -> Tab? {
        if let beside, tabsBySpace[space]?.contains(where: { $0 === beside }) == true { return beside }
        return space == currentSpaceID ? selectedTab : nil
    }

    private func newTabIndex(in space: UUID, opener: Tab?, beside: Tab?, select: Bool) -> Int {
        let list = tabsBySpace[space] ?? []
        let nodes = treeNodes(in: space)
        switch Self.otherNewTabPlace {
        case .top, .sameSite: return 0
        case .bottom: return list.count
        case .next:
            func end(of tab: Tab?) -> Int? { list.firstIndex { $0 === tab }.map { TabTree.subtreeEnd(at: $0, in: nodes) } }
            let here = neighbor(beside, in: space)
            guard let opener else {
                let index = end(of: here) ?? 0
                // Several opened in a row beside the same tab (an extension opening a few pages) keep their order:
                // each goes after the last one placed there, not in front of it.
                if !select, let here, let beside = placedBeside, beside.anchor === here, let last = end(of: beside.last), last > index { return last }
                return index
            }
            var index = end(of: opener) ?? end(of: here) ?? 0
            while index < list.count, list[index].opener === opener { index = TabTree.subtreeEnd(at: index, in: nodes) }
            return index
        }
    }

    /// Settings › Tabs: a link opened in a new tab from a page (⌘-click, a middle-click, Open Link in New Tab, a link
    /// that opens a new window) goes under that page's tab, as Horse does. Off unless you turn it on.
    static var nestsOpenedLinks: Bool {
        get { UserDefaults.standard.bool(forKey: "NestsOpenedLinks") }
        set { UserDefaults.standard.set(newValue, forKey: "NestsOpenedLinks") }
    }

    /// Where a new tab goes and the tab it goes under. With nested tabs on, a link goes under the tab it came from,
    /// after what that tab already opened; otherwise it stands beside the tab it came from (or the one you're on),
    /// at that tab's level, and never breaks into another tab's group.
    /// With Next to Tabs from the Same Site, a page goes with its site's tabs in the space (never a pinned page or
    /// favorite: those keep their places), in the group the last of them is in.
    private func newTabPlacement(in space: UUID, opener: Tab?, beside: Tab? = nil, select: Bool, site page: URL?) -> (index: Int, parent: UUID?) {
        let nodes = treeNodes(in: space)
        if Self.nestsOpenedLinks, let opener, opener.bookmarkID == nil, !opener.isOutsideTabList, opener.spaceID == space,
           let at = TabTree.childIndex(of: opener.id, in: nodes) {
            return (at, opener.id)
        }
        if let place = sameSitePlacement(in: space, opener: opener, site: page) { return place }
        let index = newTabIndex(in: space, opener: opener, beside: beside, select: select)
        let anchor = opener ?? neighbor(beside, in: space)
        return (index, TabTree.parent(at: index, preferring: anchor?.bookmarkID == nil ? anchor?.parentID : nil, in: nodes))
    }

    /// Next to Tabs from the Same Site: where a page from `page`'s site goes among the space's tabs from it. Nil when
    /// that isn't the choice, or no tab is from that site.
    private func sameSitePlacement(in space: UUID, opener: Tab?, site page: URL?) -> (index: Int, parent: UUID?)? {
        guard Self.newTabPlace == .sameSite, let site = Self.site(of: page) else { return nil }
        var sites: [UUID: String] = [:]
        for tab in tabs(in: space) { if let other = Self.site(of: tab.url) { sites[tab.id] = other } }
        return TabTree.besideSameSite(site, sites: sites, opener: opener?.id, in: treeNodes(in: space))
    }

    /// The last tab put beside the current one with nothing that opened it, so the next lands after it.
    private var placedBeside: PlacedBeside?
    private struct PlacedBeside { weak var anchor: Tab?; weak var last: Tab? }

    /// `httpFallback`: `url` is https for a scheme-less address; retried over http if unreachable
    /// (`CommandRanker.Destination`). `keepsToAIApps`: on the AI Apps profile from the start, never yours. `beside`: the
    /// tab it's a copy of, whose place in the list stands for the one you're on.
    @discardableResult
    func newTab(url: URL?, spaceID: UUID? = nil, select: Bool = true, configuration: WKWebViewConfiguration? = nil,
                opener: Tab? = nil, beside: Tab? = nil, title: String? = nil, site: URL? = nil, by sender: Tab.LoadSender = .zigzag,
                httpFallback: Bool = false, keepsToAIApps: Bool = false) -> Tab {
        // A page another page opened stays with it: WebKit made it in that page's profile.
        // One WebKit made for a page with no tab of its own here (a Zigzag Mini's, a sign-in window's) goes to a
        // space on that page's profile, not to whichever space this window happens to show.
        let made = configuration.flatMap { Profiles.shared.profile(ofStore: $0.websiteDataStore) }
        let asked = spaceID ?? (configuration != nil ? opener?.spaceID : nil) ?? made.flatMap { self.space(for: $0) } ?? currentSpaceID
        // A window that keeps to a profile makes its tabs in that profile's spaces, as it moves them (`moveTabToSpace`).
        let space = keepsTo(asked) ? asked : currentSpaceID
        let tab = Tab(url: url, title: title, spaceID: space, configuration: configuration, keepsToAIApps: keepsToAIApps)
        // Whoever gave the address loads it: a page's link in a new tab is the page's doing, a typed one yours.
        tab.firstLoad = Tab.FirstLoad(sender: sender, httpFallback: httpFallback)
        tab.host = host
        watch(tab)
        tab.opener = opener
        if opener != nil { openedSinceSwitch.insert(tab.id) }
        if opener == nil, select, configuration == nil, let before = selectedTab, before.spaceID == space { newTabReturns[tab.id] = before.id }
        // Placed once, as Settings says; the list never reorders itself after that.
        // `site`: the page a tab made empty is about to load, for Next to Tabs from the Same Site.
        let place = newTabPlacement(in: space, opener: opener, beside: beside, select: select, site: url ?? site)
        tab.parentID = place.parent
        tabsBySpace[space, default: []].insert(tab, at: place.index)
        // Opened from a grouped tab right after the group's last tab: join the group. Inside the group it joins anyway.
        let anchor = opener ?? neighbor(beside, in: space)
        if let group = anchor?.groupID, anchor?.spaceID == space, place.index > 0, tabs(in: space)[place.index - 1].groupID == group {
            tab.groupID = group
        }
        unfold(place.parent)
        if opener == nil, !select, Self.otherNewTabPlace == .next, space == currentSpaceID { placedBeside = PlacedBeside(anchor: selectedTab, last: tab) } else { placedBeside = nil }
        if #available(macOS 15.4, *) { ExtensionCenter.tabOpened(tab) }
        // Opened in front from a page in split view: it takes that page's pane, so the split stays on screen and
        // the page it came from waits in the list. A pinned split keeps its pages; the new tab shows on its own.
        if select, let opener, opener.bookmarkID == nil, opener.spaceID == space, let index = splits.firstIndex(where: { $0.contains(opener.id) }) {
            splits[index].replace(opener.id, with: tab.id)
            // Half of the split now, it's a row of its own, not one nested under the page it came from.
            liftToTopLevel(tab)
        }
        structureChanged()
        if select {
            selectQuietly(tab)
        } else {
            recentTabIDs.insert(tab.id, at: min(1, recentTabIDs.count))
            // Background tabs start loading right away, so they're ready when you get to them.
            if url != nil || configuration != nil { tab.ensureWebView() }
        }
        return tab
    }

    /// Pages as new tabs side by side in this order, where one new tab would go (Open All in Tabs, #343). All start
    /// loading right away; the first shows, or with `select` off they all open behind the tab you're on.
    @discardableResult
    func newTabs(_ pages: [(url: URL?, title: String?)], select: Bool = true) -> [Tab] {
        guard let first = pages.first else { return [] }
        // Behind, each goes with the tabs from its own site when that's the choice.
        if !select, Self.newTabPlace == .sameSite {
            var made: [Int: Tab] = [:]
            for index in placingOrder(of: pages.map { $0.url }) { made[index] = newTab(url: pages[index].url, select: false, title: pages[index].title) }
            return pages.indices.compactMap { made[$0] }
        }
        let space = currentSpaceID
        let place = newTabPlacement(in: space, opener: nil, select: select, site: first.url)
        let anchor = selectedTab?.spaceID == space ? selectedTab : nil
        let joins = anchor?.groupID.flatMap { group in place.index > 0 && tabs(in: space)[place.index - 1].groupID == group ? group : nil }
        let made = pages.map { page in
            let tab = Tab(url: page.url, title: page.title, spaceID: space)
            tab.firstLoad = Tab.FirstLoad(sender: .zigzag, httpFallback: false)
            tab.host = host
            watch(tab)
            tab.parentID = place.parent
            tab.groupID = joins
            return tab
        }
        tabsBySpace[space, default: []].insert(contentsOf: made, at: place.index)
        unfold(place.parent)
        placedBeside = !select && Self.newTabPlace == .next ? PlacedBeside(anchor: selectedTab, last: made.last) : nil
        if #available(macOS 15.4, *) { made.forEach { ExtensionCenter.tabOpened($0) } }
        structureChanged()
        for tab in select ? made.dropFirst().reversed() : made {
            recentTabIDs.insert(tab.id, at: min(1, recentTabIDs.count))
            if tab.url != nil { tab.ensureWebView() }
        }
        if select { self.select(made[0]) }
        return made
    }

    /// The order to place `urls` in, one at a time by site, for them to end up in theirs. At the top each goes in above the
    /// one before, so the first from each site with no tab open go last to first; the rest then follow their site's.
    private func placingOrder(of urls: [URL?]) -> [Int] {
        guard Self.otherNewTabPlace == .top else { return Array(urls.indices) }
        var sites = Set(currentTabs.compactMap { Self.site(of: $0.url) })
        let onTop = urls.indices.filter { index in Self.site(of: urls[index]).map { sites.insert($0).inserted } ?? true }
        return onTop.reversed() + urls.indices.filter { !onTop.contains($0) }
    }

    /// Links as new tabs behind the one you're on, side by side in this order where one new tab would go. None loads
    /// until it's shown (#1037). With no tab to stay on, the first shows.
    func newUnloadedTabs(_ links: [LinkList.Link]) {
        guard let first = links.first else { return }
        let space = currentSpaceID
        let place = newTabPlacement(in: space, opener: nil, select: false, site: first.url)
        let anchor = selectedTab?.spaceID == space ? selectedTab : nil
        let joins = anchor?.groupID.flatMap { group in place.index > 0 && tabs(in: space)[place.index - 1].groupID == group ? group : nil }
        let made = links.map { link in
            let tab = Tab(url: link.url, title: link.title.isEmpty ? nil : link.title, spaceID: space)
            tab.firstLoad = Tab.FirstLoad(sender: .you, httpFallback: false)
            tab.host = host
            watch(tab)
            tab.parentID = place.parent
            tab.groupID = joins
            return tab
        }
        tabsBySpace[space, default: []].insert(contentsOf: made, at: place.index)
        unfold(place.parent)
        placedBeside = nil
        if #available(macOS 15.4, *) { made.forEach { ExtensionCenter.tabOpened($0) } }
        for tab in made.reversed() { recentTabIDs.insert(tab.id, at: min(1, recentTabIDs.count)) }
        structureChanged()
        if selectedTab == nil { select(made[0]) }
    }

    /// Where a tab stood in the list as it left without closing (into Zigzag Mini): `putBack` returns it there.
    struct Place {
        let spaceID: UUID
        let index: Int
        let parentID: UUID?
        /// The tabs that sat right under it, a level up while it's away.
        let childIDs: [UUID]
        /// The split or tile group it was in.
        let split: SplitPair?
        /// Its tab group.
        var groupID: UUID? = nil
    }

    /// Where tabs stood in the window they left for another (`take`): ⌘Z puts them back there (`takeBack`).
    final class Left {
        /// In the order they left, each place as the ones before it left the list.
        fileprivate(set) var places: [(id: UUID, place: Place)] = []
        /// The tab groups they were in.
        fileprivate(set) var groups: [TabGroup] = []
    }

    /// Takes a tab out of the list, its page still open, for Zigzag Mini or another window to show: as for a closed
    /// tab, the tabs under it move up a level, its split or tile group closes up, and the window goes on to another
    /// tab. Returns where it was. Not for a pinned page's or favorite's: those belong to the sidebar. `toWindow`: it's
    /// going into another window, where extensions hear it moved (`ExtensionCenter.tabMoved`), not that it closed.
    @discardableResult
    func release(_ tab: Tab, toWindow: Bool = false) -> Place? {
        guard tab.bookmarkID == nil, let index = tabs(in: tab.spaceID).firstIndex(where: { $0 === tab }) else { return nil }
        let place = Place(spaceID: tab.spaceID, index: index, parentID: tab.parentID,
                          childIDs: tabs(in: tab.spaceID).filter { $0.parentID == tab.id }.map(\.id), split: split(for: tab),
                          groupID: tab.groupID)
        let wasSelected = selectedTab === tab
        // Half of a split shown here: the rest of it stays on screen, as when the page closes.
        let partner = leaveGroup(tab, notify: false)
        tab.formerPin = nil
        liftChildren(of: tab)
        tabsBySpace[tab.spaceID]?.remove(at: index)
        recentTabIDs.removeAll { $0 == tab.id }
        store.unwatch(tab.id)
        if #available(macOS 15.4, *), !toWindow { ExtensionCenter.tabClosed(tab) }
        structureChanged()
        if wasSelected {
            chooseNext(at: index, in: tabs(in: place.spaceID)) { [self] index in
                if let partner, self.tab(with: partner.id) === partner { select(partner) } else { selectAfterClosing(tab, index: index) }
            }
        } else if place.split != nil, nextChoice == nil {
            selectionChanged()
        }
        return place
    }

    /// A tab `release` took out comes back where it was (with the tabs that sat under it, in its split if the rest
    /// is still as it was), and shows.
    func putBack(_ tab: Tab, at place: Place) {
        guard !tab.isClosed, self.tab(with: tab.id) == nil else { return }
        stand(tab, at: place, was: tab.id)
        structureChanged()
        select(tab)
    }

    /// `oldID`: the id it left with, another if it was closed and reopened since.
    private func stand(_ tab: Tab, at place: Place, was oldID: UUID) {
        let space = Library.shared.space(place.spaceID) != nil ? place.spaceID : currentSpaceID
        tab.host = host
        tab.setSpace(space)
        watch(tab)
        let at = min(place.index, tabs(in: space).count)
        let nodes = TabTree.reinserting(tab.id, at: at, parent: space == place.spaceID ? place.parentID.map(reopenedID) : nil,
                                        children: Set(place.childIDs.map(reopenedID)), in: treeNodes(in: space))
        tabsBySpace[space, default: []].insert(tab, at: at)
        applyTree(nodes, in: space)
        tab.groupID = space == place.spaceID ? place.groupID.flatMap(regroup) : nil
        if let pair = place.split { rejoin(tab, was: oldID, in: pair, space: space) }
        if #available(macOS 15.4, *) { ExtensionCenter.tabOpened(tab) }
    }

    /// A pinned page's or favorite's open page out of this window, still loaded, so another window can adopt it.
    func detachBookmarkTab(_ bookmarkID: UUID) -> Tab? {
        guard let tab = bookmarkTabs[bookmarkID] else { return nil }
        splits.removeAll { $0.contains(tab.id) }
        let wasSelected = selectedTab === tab
        bookmarkTabs[bookmarkID] = nil
        recentTabIDs.removeAll { $0 == tab.id }
        store.unwatch(tab.id)
        if #available(macOS 15.4, *) { ExtensionCenter.tabClosed(tab) }
        structureChanged()
        if wasSelected { selectAfterClosing(tab, index: 0) }
        return tab
    }

    /// A pinned page's or favorite's open page from another window, in the space you're in (or `space`).
    func insertBookmarkTab(_ tab: Tab, bookmarkID: UUID, space: UUID? = nil) {
        tab.setSpace(space ?? currentSpaceID)
        adoptBookmarkTab(tab, bookmarkID: bookmarkID)
        if #available(macOS 15.4, *) { ExtensionCenter.tabOpened(tab) }
    }

    /// Adds a tab that already has a page (from another window or Zigzag Mini) at `index` and shows it, unless it's one
    /// of several (`showing`).
    func insert(_ tab: Tab, at index: Int = 0, under parent: UUID?? = nil, showing: Bool = true) {
        tab.host = host
        tab.setSpace(currentSpaceID)
        watch(tab)
        var list = tabsBySpace[currentSpaceID] ?? []
        let at = min(max(index, 0), list.count)
        // It joins the group it lands in, if any, so the group stays whole.
        tab.parentID = parent ?? TabTree.parentForInsertion(at: at, in: treeNodes(in: currentSpaceID))
        list.insert(tab, at: at)
        tabsBySpace[currentSpaceID] = list
        if #available(macOS 15.4, *) { ExtensionCenter.tabOpened(tab) }
        structureChanged()
        // A page from Zigzag Mini made a tab still goes back to the page it came from.
        if tab.opener != nil { openedSinceSwitch.insert(tab.id) }
        // Unseen, it's next after the tab you're on.
        guard showing else { recentTabIDs.insert(tab.id, at: selectedTab == nil ? 0 : min(1, recentTabIDs.count)); return }
        selectQuietly(tab)
    }

    /// A tab from another window's list into this one at `index`, its page as it is, and shown (#167). Half of a
    /// split of two tabs brings the other half, and a page of a tile group the rest of it: they arrive as one, still
    /// side by side, so a group is never in two windows. A split with a pinned page stays there, and the tab leaves
    /// it. `alone`: it leaves its split or group and comes by itself. `group`: the tab group here it's let go in.
    /// `left` notes where it stood. Returns the pages that came, each with its place among the other window's tabs as
    /// extensions count them.
    @discardableResult
    func take(_ tab: Tab, from other: TabManager, at index: Int, alone: Bool = false, joining group: UUID? = nil,
              noting left: Left = Left()) -> [(tab: Tab, from: Int)] {
        guard let lifted = lift(tab, from: other, alone: alone, noting: left) else { return [] }
        land(lifted, at: index, joining: group)
        return lifted.pages
    }

    /// An explicit sidebar landing can be in a space the window no longer shows on undo.
    /// Pinning a group loses its nesting, so undo brings the original parents and folds.
    struct RowLanding {
        let space: UUID
        var parents: [UUID: UUID]? = nil
        var collapsed: Set<UUID> = []
    }

    /// Several tabs, one after another, each to its place as `take` brings one. The window they leave goes on to its
    /// next tab once they've all gone, and the last is shown here. Before it, the one whose video was in the other
    /// window's mini player (`playing`) and the page on screen there, if they're among them: left as when you switch
    /// tabs, their videos follow you here. None of the others loads. `whole`: the tab group they are, name and all.
    /// `landed` hears each page as it's in, with the place it had there.
    func take(_ tabs: [(tab: Tab, at: Int)], from other: TabManager, playing: Tab? = nil, joining group: UUID? = nil, whole: TabGroup? = nil,
              noting left: Left = Left(), landing: RowLanding? = nil, landed: (Tab, Int) -> Void) {
        let onScreen = other.selectedTab
        let space = landing?.space ?? currentSpaceID
        let keepSelection = landing != nil && whole?.isOpen == false
        let previous = selectedTab
        var lifted: [(item: Lifted, at: Int)] = []
        other.leaveTogether {
            for (tab, at) in tabs { if let item = lift(tab, from: other, noting: left) { lifted.append((item, at)) } }
        }
        together {
            if group == nil, let whole { groups[whole.id] = whole }
            for (item, at) in lifted {
                if let landing {
                    for (page, _) in item.pages.reversed() {
                        page.groupID = group ?? whole?.id
                        insert(page, at: at, in: landing.space)
                    }
                    if let split = item.split { restoreSplit(split) }
                } else {
                    land(item, at: at, joining: group, showing: false)
                }
                for (page, place) in item.pages { landed(page, place) }
            }
            // One nested under another that came along still is.
            for (id, place) in left.places {
                guard let tab = self.tab(with: id) else { continue }
                if landing?.collapsed.contains(id) == true { tab.isCollapsed = true }
                let parentID = landing?.parents?[id] ?? place.parentID
                guard let parent = parentID.flatMap({ self.tab(with: $0) }), tab.spaceID == parent.spaceID else { continue }
                tab.parentID = parent.id
            }
            repairTree(in: space)
        }
        guard space == currentSpaceID else { return }
        let show = keepSelection ? previous : lifted.last?.item.pages.first?.tab
        guard let show else { return }
        for tab in [playing, onScreen, show].compactMap({ $0 })
        where self.tab(with: tab.id) === tab && tab !== selectedTab { selectQuietly(tab) }
    }

    /// Whether any of the tabs that came is still a tab here.
    func has(anyOf left: Left) -> Bool { left.places.contains { tabNow($0.id).map { $0.bookmarkID == nil } ?? false } }

    /// ⌘Z after `take`, in the window the tabs left: each that's still a tab in `other` is back where it stood, in its
    /// space, its group and its split, the last to leave first, so each finds the list as it left it. `playing` and
    /// `landed`: as for `take`.
    func takeBack(_ left: Left, from other: TabManager, playing: Tab? = nil, landed: (Tab, Int) -> Void) {
        let onScreen = other.selectedTab
        for group in left.groups where groups[group.id] == nil {
            emptiedGroups[group.id] = other.group(group.id) ?? emptiedGroups[group.id] ?? group
        }
        // One closed and brought back there since is another tab now.
        let now = Set(left.places.map { other.reopenedID($0.id) })
        reopenedAs.merge(other.reopenedAs.filter { now.contains(other.reopenedID($0.key)) }) { _, new in new }
        var back: [(tab: Tab, was: UUID, place: Place, from: Int)] = []
        other.leaveTogether {
            for (id, place) in left.places.reversed() {
                guard let tab = other.tabNow(id), !tab.isClosed, tab.bookmarkID == nil else { continue }
                let from = other.tabsForExtensions.firstIndex { $0 === tab } ?? 0
                if other.release(tab, toWindow: true) != nil { back.append((tab, id, place, from)) }
            }
        }
        together {
            for item in back {
                stand(item.tab, at: item.place, was: item.was)
                if item.tab.opener != nil { openedSinceSwitch.insert(item.tab.id) }
                recentTabIDs.insert(item.tab.id, at: selectedTab == nil ? 0 : min(1, recentTabIDs.count))
                landed(item.tab, item.from)
            }
        }
        for tab in [playing, onScreen, back.last?.tab].compactMap({ $0 })
        where self.tab(with: tab.id) === tab && tab !== selectedTab { selectQuietly(tab) }
    }

    /// A tab out of another window's list with the pages that go along, not in this one's yet.
    private struct Lifted {
        let pages: [(tab: Tab, from: Int)]
        /// They come as one, side by side.
        let split: SplitPair?
    }

    private func lift(_ tab: Tab, from other: TabManager, alone: Bool = false, noting left: Left) -> Lifted? {
        guard other !== self, other.store !== store, !tab.isClosed, tab.bookmarkID == nil, other.tab(with: tab.id) === tab else { return nil }
        let pair = other.split(for: tab)
        let panes = other.panes(of: tab)
        let together = !alone && pair != nil && panes.count == pair?.count && panes.allSatisfy { $0.bookmarkID == nil }
        let pages = together ? panes : [tab]
        let places = pages.map { page in other.tabsForExtensions.firstIndex { $0 === page } ?? 0 }
        // Closed and reopened there, one has a new id: ⌘Z here still finds it by the id it left with.
        let ids = Set(pages.map(\.id))
        reopenedAs.merge(other.reopenedAs.filter { ids.contains(other.reopenedID($0.key)) }) { _, new in new }
        for page in pages {
            let group = page.groupID.flatMap(other.group)
            guard let place = other.release(page, toWindow: true) else { continue }
            left.places.append((page.id, place))
            if let group, !left.groups.contains(where: { $0.id == group.id }) { left.groups.append(group) }
        }
        return Lifted(pages: Array(zip(pages, places)), split: together ? pair : nil)
    }

    private func land(_ lifted: Lifted, at index: Int, joining group: UUID? = nil, showing: Bool = true) {
        if let group { lifted.pages.forEach { $0.tab.groupID = group } }
        // Each in at the same place, last first, so they keep their order.
        for page in lifted.pages.reversed() { insert(page.tab, at: index, showing: showing) }
        if let split = lifted.split { restoreSplit(split) }
    }

    /// A tab from another window's list in a given space, at `index`: the group hand-over's own insert, so it does
    /// not depend on which space this window shows.
    private func insert(_ tab: Tab, at index: Int, in spaceID: UUID) {
        tab.host = host
        tab.setSpace(spaceID)
        watch(tab)
        var list = tabsBySpace[spaceID] ?? []
        let at = min(max(index, 0), list.count)
        tab.parentID = nil
        list.insert(tab, at: at)
        tabsBySpace[spaceID] = list
        if #available(macOS 15.4, *) { ExtensionCenter.tabOpened(tab) }
        if tab.opener != nil { openedSinceSwitch.insert(tab.id) }
        recentTabIDs.insert(tab.id, at: selectedTab == nil ? 0 : min(1, recentTabIDs.count))
    }

    /// A page that comes in from outside the list (Zigzag Mini's), placed where a new tab would go, and shown.
    func insertAsNewTab(_ tab: Tab) {
        if let place = sameSitePlacement(in: currentSpaceID, opener: nil, site: tab.url) { return insert(tab, at: place.index, under: place.parent) }
        insert(tab, at: newTabIndex(in: currentSpaceID, opener: nil, beside: nil, select: true))
    }

    /// A page from outside the list (a Zigzag Mini opened from a link) right after the tab it came from, and shown.
    /// False when that tab isn't in the space in front.
    @discardableResult
    func insert(_ tab: Tab, after anchor: Tab) -> Bool {
        guard let at = (tabsBySpace[currentSpaceID] ?? []).firstIndex(where: { $0 === anchor }) else { return false }
        tab.groupID = anchor.groupID
        insert(tab, at: TabTree.subtreeEnd(at: at, in: treeNodes(in: currentSpaceID)), under: .some(anchor.parentID))
        return true
    }

    /// Inserts already-built tabs (session restore, imports) without selecting.
    func adopt(_ tabs: [Tab], in spaceID: UUID) {
        for tab in tabs { tab.host = host; watch(tab) }
        tabsBySpace[spaceID, default: []].append(contentsOf: tabs)
        // A session from before nested tabs has no parents; a tab whose parent didn't come back goes to the top level.
        repairTree(in: spaceID)
        recentTabIDs.append(contentsOf: tabs.sorted { $0.lastActivated > $1.lastActivated }.map(\.id))
    }

    /// Open tabs from another Mac (#595): `tabs` are this space's, in this order, each moved here from another space of
    /// this window if it was there. The space's other tabs keep their place after the tab they follow.
    func arrangeSynced(_ tabs: [Tab], in spaceID: UUID) {
        let moving = Set(tabs.map(\.id))
        for (space, list) in tabsBySpace where space != spaceID && list.contains(where: { moving.contains($0.id) }) {
            tabsBySpace[space] = list.filter { !moving.contains($0.id) }
            repairTree(in: space)
        }
        let current = tabsBySpace[spaceID] ?? []
        let byID = Dictionary((current + tabs).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for tab in tabs where tab.spaceID != spaceID { tab.setSpace(spaceID) }
        let order = SyncOpenTabs.interleaved(tabs.map(\.id), with: current.map(\.id)).compactMap { byID[$0] }
        if order.map(\.id) != current.map(\.id) { tabsBySpace[spaceID] = order }
        repairTree(in: spaceID)
        structureChanged()
    }

    func adoptBookmarkTab(_ tab: Tab, bookmarkID: UUID) {
        tab.host = host
        tab.bookmarkID = bookmarkID
        bookmarkTabs[bookmarkID] = tab
        recentTabIDs.append(tab.id)
        watch(tab)
    }

    /// The order this window's tabs were last used in, as saved. The ones it doesn't name (used only in another window
    /// sharing them, or all of them in an older session) follow, the last used first.
    func restoreRecents(_ order: [UUID]) {
        let first = order.filter { tab(with: $0) != nil }, named = Set(first)
        let others = recentTabIDs.filter { !named.contains($0) }.compactMap { tab(with: $0) }
        recentTabIDs = first + others.sorted { $0.lastActivated > $1.lastActivated }.map(\.id)
    }

    func restoreSelection(_ selection: [UUID: UUID], currentSpaceID: UUID) {
        // Only tabs it has (a shared window chose among others', #162).
        selectedBySpace = selection.filter { tab(with: $0.value) != nil }
        if Library.shared.space(currentSpaceID) != nil { self.currentSpaceID = currentSpaceID }
        if let tab = selectedTab { promote(tab) }
        // Extensions hear of the window once it's made, with this tab the active one.
        toldActive = selectedTab
        structureChanged()
        changed.send(.space)
        selectionChanged()
    }

    // MARK: Selecting

    /// `claiming`: show the page here even if another sharing window shows it (#162). Without it (an automatic
    /// selection after closing), the page stays there and this window shows a placeholder.
    func select(_ tab: Tab, claiming: Bool = true) {
        // A tab closed since (one an old undo step or a stale button still points at) never comes back from here.
        guard !tab.isClosed else { return }
        Autofill.shared.hide()
        // The Mac's Passwords list belongs to the page it opened on.
        if tab !== selectedTab { Autofill.shared.closeSystemPasswords() }
        bringFavorite(tab)
        if tab.spaceID != currentSpaceID {
            currentSpaceID = tab.spaceID
            changed.send(.space)
        }
        let previous = selectedTab
        // Switching tabs yourself forgets which tabs opened which, as in Chrome.
        if !selectingQuietly, previous !== tab { openedSinceSwitch.removeAll(); newTabReturns.removeAll() }
        SwitchSteps.time("picture asked") { previous?.captureSnapshot() }
        // Where you were and what you'd typed, in case its page has to load again while you're away.
        if previous !== tab { SwitchSteps.time("page state asked") { previous?.readPageState() } }
        // Idle counts from when you last saw a tab, not when you first opened it: a page you read for an hour
        // and just left isn't unloaded the moment you look away.
        let leftAt = Date()
        if previous !== tab { previous?.markActivated(at: leftAt) }
        selectedBySpace[tab.spaceID] = tab.id
        let losers = claiming ? claim(panes(of: tab)) : []
        tab.markActivated()
        promote(tab)
        SwitchSteps.time("web view") { _ = tab.ensureWebView() }
        tab.reloadIfItStopped()
        tab.shown()
        selectionChanged(leftAt: leftAt)
        // After the pages arrive, so the losing window sees them gone.
        for loser in losers { loser.pageTaken() }
    }

    /// Favorites belong to every space of their profile: one opens in the space you're in. Reached from a space on
    /// another profile (the command bar, an extension), it opens in a space of its own profile.
    private func bringFavorite(_ tab: Tab) {
        guard tab.isFavorite else { return }
        let home = tab.homeProfile
        if profile === home {
            tab.setSpace(currentSpaceID)
        } else if Profiles.shared.profile(forSpace: tab.spaceID) !== home, let space = space(for: home) {
            tab.setSpace(space)
        }
    }

    /// The same for the favorite a space already showed when you go there, or ⌘Z put back, unless another window has its
    /// page.
    private func bringChosenFavorite() {
        guard let tab = selectedTab, !isShownElsewhere(tab) else { return }
        bringFavorite(tab)
    }

    /// Selects without counting as your switch, so tabs opened from others still close back toward them.
    private func selectQuietly(_ tab: Tab, claiming: Bool = true) {
        quietly { select(tab, claiming: claiming) }
    }

    private func quietly(_ body: () -> Void) {
        let was = selectingQuietly
        selectingQuietly = true
        defer { selectingQuietly = was }
        body()
    }

    private func promote(_ tab: Tab) {
        recentTabIDs.removeAll { $0 == tab.id }
        recentTabIDs.insert(tab.id, at: 0)
    }

    func clearSelection() {
        selectedBySpace[currentSpaceID] = nil
        selectionChanged()
    }

    func select(at index: Int) {
        let list = navigableTabs
        guard !list.isEmpty else { return }
        select(index >= list.count ? list[list.count - 1] : list[index])
    }

    /// Open favorites, open pinned tabs, then tabs, in sidebar order.
    var navigableTabs: [Tab] {
        let favoriteLive = Library.shared.favorites(in: profile.id).compactMap { bookmarkTabs[$0.id] }
        let bookmarkLive = Library.shared.bookmarks(in: currentSpaceID).compactMap { bookmarkTabs[$0.id] }
        return favoriteLive + bookmarkLive + currentTabs
    }

    /// Every space's open pages, as Chrome lists a window's tabs: this space's first, then the others in sidebar order.
    var tabsForExtensions: [Tab] {
        var list = navigableTabs
        var listedFavorites: Set<UUID> = [profile.id]
        for space in Library.shared.spaces where space.id != currentSpaceID {
            let owner = Library.shared.profileID(ofSpace: space.id)
            if listedFavorites.insert(owner).inserted { list += Library.shared.favorites(in: owner).compactMap { bookmarkTabs[$0.id] } }
            list += Library.shared.bookmarks(in: space.id).compactMap { bookmarkTabs[$0.id] }
            list += tabs(in: space.id)
        }
        return list
    }

    /// Cached tabs per extension set, and their indexes, for `tabs(for:)` and `indexInWindow`. WebKit asks on
    /// every extension message and tab query, and rebuilding each time was slow (#89). Kept until anything here or in
    /// the library changes, or `extensionListLifetime` passes.
    private var extensionLists: [ObjectIdentifier: (tabs: [Tab], places: [ObjectIdentifier: Int])] = [:]
    private var extensionListsMade: TimeInterval = 0
    private var placesToken: SignalToken?
    /// Max cache age without a change notice: a backstop for unannounced changes.
    static let extensionListLifetime: TimeInterval = 1

    private func extensionList(seenBy key: ObjectIdentifier, isSeen: (Tab) -> Bool) -> (tabs: [Tab], places: [ObjectIdentifier: Int]) {
        let now = ProcessInfo.processInfo.systemUptime
        if now - extensionListsMade > Self.extensionListLifetime { extensionLists.removeAll() }
        if extensionLists.isEmpty {
            placesToken = placesToken ?? changed.observe { [weak self] _ in self?.extensionLists.removeAll() }
            extensionListsMade = now
        }
        if let list = extensionLists[key] { return list }
        let tabs = tabsForExtensions.filter(isSeen)
        let list = (tabs, Self.places(tabs))
        extensionLists[key] = list
        return list
    }

    func extensionPlace(of tab: Tab, seenBy key: ObjectIdentifier, isSeen: (Tab) -> Bool) -> Int? {
        extensionList(seenBy: key, isSeen: isSeen).places[ObjectIdentifier(tab)]
    }

    func extensionTabs(seenBy key: ObjectIdentifier, isSeen: (Tab) -> Bool) -> [Tab] {
        extensionList(seenBy: key, isSeen: isSeen).tabs
    }

    /// Where each item is in the list: its first place, as `firstIndex` would say.
    static func places<Item: AnyObject>(_ list: [Item]) -> [ObjectIdentifier: Int] {
        var places: [ObjectIdentifier: Int] = [:]
        for (index, item) in list.enumerated() where places[ObjectIdentifier(item)] == nil { places[ObjectIdentifier(item)] = index }
        return places
    }

    /// Runs `change`, a move of `tab` in its window, and tells extensions which tabs it moved, as Chrome does. One that
    /// went to another profile was told as it went.
    private func tellingExtensions(of tab: Tab, _ change: () -> Void) {
        guard let seer = tab.extensionHost, tab.toldTo === seer, let window = tab.host as? BrowserWindowController else { change(); return }
        // Counted as extensions count them (`BrowserWindowController.tabs(for:)`).
        let list = { window.tabManager.tabsForExtensions.filter { $0.extensionHost === seer && window.holds($0) } }
        let moving = Set([tab.id] + TabTree.descendants(of: tab.id, in: treeNodes(in: tab.spaceID)) + panes(of: tab).map(\.id))
        let before = list()
        change()
        window.tabManager.extensionLists.removeAll()
        let now = Self.places(list())
        for (index, tab) in before.enumerated() where moving.contains(tab.id) && tab.toldTo === seer {
            if let place = now[ObjectIdentifier(tab)], place != index { ExtensionCenter.tabMoved(tab, from: index, in: window) }
        }
    }

    /// Turns a tab into a favorite at a tile's place. Its page stays open behind the tile.
    func favoriteTab(_ tab: Tab, at index: Int? = nil) {
        guard let url = address(of: tab) else { return }
        // Half of a split brings the other half, and a page of a tile group the rest of it (#203): they become one
        // favorite, side by side as they are. A page with nothing to keep can't come along, so the split ends (or
        // the group closes up around this page's place) and the tab goes on its own.
        // A tab and a kept page are only shown together: each goes alone, the tab leaving the kept page's side.
        if let guest = partner(of: tab), (guest.bookmarkID == nil) != (tab.bookmarkID == nil) {
            if tab.bookmarkID == nil { unsplit(tab, notify: false) }
        } else if let pair = split(for: tab) {
            if favoriteSplit(pair, at: index) { return }
            if pair.isGroup { leaveGroup(tab, notify: false) } else { unsplit(tab, notify: false) }
        }
        if let bookmarkID = tab.bookmarkID {
            Library.shared.makeFavorite(bookmarkID, at: index, in: profile.id)
            tab.isFavorite = true
            return
        }
        removeFromList(tab)
        let id = UUID()
        tab.bookmarkID = id
        tab.isFavorite = true
        tab.settleLandingIfLoading()
        bookmarkTabs[id] = tab
        Library.shared.addFavorite(url: url, title: Self.bookmarkTitle(tab.displayTitle, url: url), icon: tab.customIcon, at: index, id: id, in: profile.id)
    }

    /// A pinned page into the favorites at a tile's place, open or not; open, a split it's in comes along.
    func favoriteBookmark(_ bookmarkID: UUID, at index: Int?) {
        if let tab = bookmarkTabs[bookmarkID] { favoriteTab(tab, at: index) } else { Library.shared.makeFavorite(bookmarkID, at: index, in: profile.id) }
    }

    /// Where a page is, or, for a pinned page not loaded yet, where it's pinned to.
    private func address(of tab: Tab) -> URL? { tab.url ?? tab.bookmarkID.flatMap { Library.shared.bookmark($0)?.url } ?? Bookmark.emptyTab }

    /// A bookmark's page, made (not yet shown) if it isn't open.
    func pageTab(for bookmark: Bookmark) -> Tab { liveTab(for: bookmark) }

    /// A split view or tile group as one favorite, laid out as it is. Pinned pages keep their ids (and so their
    /// pages); a tab becomes one. False when it can't (a page with no address yet).
    private func favoriteSplit(_ pair: SplitPair, at index: Int?) -> Bool {
        let pages = pair.ids.compactMap { tab(with: $0) }
        guard pages.count == pair.count, pages.allSatisfy({ address(of: $0) != nil }) else { return false }
        // Already a pinned split or group: it moves up as it is.
        let pinned = pages.compactMap(\.bookmarkID)
        if pinned.count == pages.count, let split = Library.shared.pinnedSplit(containing: pinned[0]), Set(split.ids) == Set(pinned) {
            if Library.shared.isFavorite(split.left) {
                if let index { Library.shared.moveFavorite(split.left, to: index) }
            } else {
                Library.shared.makeFavorite(split.left, at: index, in: profile.id)
            }
            pages.forEach { $0.isFavorite = true }
            return true
        }
        var marks: [Bookmark] = []
        for page in pages {
            let url = address(of: page)!
            if let id = page.bookmarkID, let mark = Library.shared.detachBookmark(id) ?? Library.shared.bookmark(id) {
                marks.append(mark)
            } else {
                removeFromList(page)
                let mark = Bookmark(url: url, title: Self.bookmarkTitle(page.displayTitle, url: url), icon: page.customIcon)
                page.bookmarkID = mark.id
                page.settleLandingIfLoading()
                bookmarkTabs[mark.id] = page
                marks.append(mark)
            }
            page.isFavorite = true
        }
        if let layout = PinnedSplit(marks.map(\.id), as: pair) {
            Library.shared.addFavoriteSplit(marks, as: layout, at: index, in: profile.id)
        }
        structureChanged()
        return true
    }

    // MARK: Spaces

    func switchToSpace(_ id: UUID) {
        // A private window keeps to one space: a swipe or ⌃1 there would leave its tabs out of sight.
        guard mayShowSpace(id), id != currentSpaceID, Library.shared.space(id) != nil else { return }
        // Making a space switches to it on its own; going somewhere after that is the guide's last step.
        if !isPrivate, Tutorial.done.contains("space") { Tutorial.complete("switch") }
        let left = selectedTab
        left?.captureSnapshot()
        let leftAt = Date()
        left?.markActivated(at: leftAt)
        currentSpaceID = id
        bringChosenFavorite()
        changed.send(.space)
        Brand.themeChanged.send(())
        // Where you were on the page you left, as selecting another tab notes it, in case it has to load again while
        // you're away (a favorite you left this way stays open behind the other space).
        if left !== selectedTab { left?.readPageState() }
        if let tab = selectedTab {
            tab.markActivated()
            promote(tab)
            tab.ensureWebView()
            if tab !== left { tab.shown() }
        }
        selectionChanged(leftAt: leftAt)
    }

    /// What Clear closes in a space. `unused`: tabs not used lately, keeping the current working set; then `others`:
    /// all but the current tab (and its split or tile group); then `last`: those too, emptying the space.
    ///
    /// Splits, tile groups and nests (while finding unused tabs) are one unit: aged by their newest page, kept or
    /// closed whole. `others` includes nests with yours. Units with audio, a call, or a pinned page are never closed:
    /// pinned pages are bookmarks.
    enum ClearKind { case unused, others, last }

    func tabsToClear(in spaceID: UUID, now: Date = Date()) -> (tabs: [Tab], kind: ClearKind) {
        let tabs = self.tabs(in: spaceID)
        let current = selectedTab(in: spaceID)
        let ids = Set(tabs.map(\.id))
        // Splits and groups with a page here, including those with a pinned page.
        let groups = splits.filter { !ids.isDisjoint(with: $0.ids) }.map(\.ids)
        let nested = Dictionary(tabs.compactMap { tab in tab.parentID.map { (tab.id, $0) } }, uniquingKeysWith: { a, _ in a })
        // Tab groups (#209) are kept or closed whole, like nests.
        let parents = TabGroups.clearParents(nested, nodes: treeNodes(in: spaceID), groups: groupIDs(in: spaceID))
        // Pages another sharing window shows are in use (#162).
        let busy = Set(tabs.filter { $0.isPlayingAudio || $0.isInUse || isShownElsewhere($0) }.map(\.id))
        let ages = Dictionary(tabs.map { ($0.id, now.timeIntervalSince($0.lastActivated)) }, uniquingKeysWith: { a, _ in a })
        let (closing, kind) = Self.clearing(tabs.map(\.id), current: current?.id, groups: groups, parents: parents, busy: busy, ages: ages)
        return (tabs.filter { closing.contains($0.id) }, kind)
    }

    /// Clear's choice by id, for a lone tab or a two-page split (`partner` beside `current`).
    nonisolated static func clearing(_ tabs: [UUID], current: UUID?, partner: UUID?, busy: Set<UUID>,
                                     ages: [UUID: TimeInterval]) -> (ids: Set<UUID>, kind: ClearKind) {
        clearing(tabs, current: current, partners: partner.map { [$0] } ?? [], busy: busy, ages: ages)
    }

    /// The same, with every page beside yours in a split or tile group (`partners`) kept as yours.
    nonisolated static func clearing(_ tabs: [UUID], current: UUID?, partners: [UUID], busy: Set<UUID>,
                                     ages: [UUID: TimeInterval]) -> (ids: Set<UUID>, kind: ClearKind) {
        let groups = current.map { partners.isEmpty ? [] : [[$0] + partners] } ?? []
        return clearing(tabs, current: current, groups: groups, parents: [:], busy: busy, ages: ages)
    }

    /// Clear's choice by id. `groups`: splits and tile groups by page id; a member not in `tabs` (pinned) keeps the
    /// rest open. `parents`: each nested tab's parent. While other tabs remain, even busy ones, yours stay.
    nonisolated static func clearing(_ tabs: [UUID], current: UUID?, groups: [[UUID]], parents: [UUID: UUID],
                                     busy: Set<UUID>, ages: [UUID: TimeInterval]) -> (ids: Set<UUID>, kind: ClearKind) {
        let listed = Set(tabs)
        let pinnedIn = groups.filter { !$0.allSatisfy(listed.contains) }.flatMap { $0 }
        // A unit stays while any page plays, is in a call or is beside a pinned page.
        let held = { (unit: [UUID]) in unit.contains { busy.contains($0) || pinnedIn.contains($0) } }
        // The current tab and every page on screen with it.
        let yours = Set(current.map { id in groups.first { $0.contains(id) } ?? [id] } ?? [])
        let isYours = { (unit: [UUID]) in unit.contains(where: yours.contains) }
        let inGroups = units(tabs, groups: groups, parents: [:])
        let others = inGroups.filter { !isYours($0) }
        guard !others.isEmpty else { return (Set(inGroups.filter { !held($0) }.joined()), .last) }
        // Unused: whole nests, newest first by their newest tab, past the activity break. Your nest counts as yours.
        let age = { (unit: [UUID]) in unit.map { ages[$0, default: 0] }.min() ?? 0 }
        let nests = units(tabs, groups: groups, parents: parents).filter { !isYours($0) && !held($0) }
        let newestFirst = nests.sorted { age($0) < age($1) }
        let unused = Set(newestFirst.dropFirst(keptByActivity(newestFirst.map(age))).joined())
        guard unused.isEmpty else { return (unused, .unused) }
        return (Set(others.filter { !held($0) }.joined()), .others)
    }

    /// Units Clear treats as one, in list order: each split or group, and with `parents` each tab with its nested tabs.
    /// Pages not in `tabs` (pinned) are left out.
    nonisolated static func units(_ tabs: [UUID], groups: [[UUID]], parents: [UUID: UUID]) -> [[UUID]] {
        var root = Dictionary(tabs.map { ($0, $0) }, uniquingKeysWith: { a, _ in a })
        func find(_ id: UUID) -> UUID {
            var id = id
            while let up = root[id], up != id { root[id] = root[up]; id = up }
            return id
        }
        func join(_ a: UUID, _ b: UUID) {
            guard root[a] != nil, root[b] != nil else { return }
            let (ra, rb) = (find(a), find(b))
            if ra != rb { root[rb] = ra }
        }
        for group in groups {
            let pages = group.filter { root[$0] != nil }
            for id in pages.dropFirst() { join(pages[0], id) }
        }
        for (child, parent) in parents { join(parent, child) }
        var order: [UUID] = []
        var members: [UUID: [UUID]] = [:]
        for id in tabs {
            let r = find(id)
            if members[r] == nil { order.append(r) }
            members[r, default: []].append(id)
        }
        return order.map { members[$0] ?? [] }
    }

    /// How many tabs to keep as the working set, given ages since last viewed (or opened), newest first. The break is
    /// the biggest ratio jump between neighbors (15m vs 45m equals 1h vs 3h). Ages within an eighth of the span count
    /// as equal, so the threshold scales with the session. Anything under ten minutes counts as now. Only the newest
    /// dozen are checked; a jump under 3x means no break, and the newest five stay.
    nonisolated static func keptByActivity(_ ages: [TimeInterval]) -> Int {
        let clearJump = 3.0, mostAtOnce = 12, keptWithoutBreak = 5
        guard let span = ages.prefix(mostAtOnce + 1).last else { return 0 }
        let floor = max(10 * 60, span / 8)
        let a = ages.map { max($0, floor) }
        var best = (ratio: clearJump, kept: -1)
        for i in 0..<min(mostAtOnce, max(a.count - 1, 0)) {
            let ratio = a[i + 1] / a[i]
            // The bigger jump wins; between equal ones, the later, keeping more.
            if ratio >= best.ratio { best = (ratio, i + 1) }
        }
        return best.kept >= 0 ? best.kept : min(keptWithoutBreak, a.count)
    }

    /// Ends a drag that opened another space and was dropped there: it becomes the space you're in, its colors and
    /// its own page with it, the rest of what a switch does.
    func settleInShownSpace() {
        let leftAt = Date()
        bringChosenFavorite()
        Brand.themeChanged.send(())
        if let tab = selectedTab {
            tab.markActivated()
            promote(tab)
            tab.ensureWebView()
        }
        selectionChanged(leftAt: leftAt)
    }

    /// Shows another space's list without leaving the page you're on (used while dragging a tab).
    func showSpaceKeepingPage(_ id: UUID) {
        guard mayShowSpace(id), id != currentSpaceID, Library.shared.space(id) != nil else { return }
        currentSpaceID = id
        changed.send(.space)
    }

    func switchSpace(by offset: Int) {
        let spaces = listedSpaces
        guard let index = spaces.firstIndex(where: { $0.id == currentSpaceID }) else { return }
        let next = index + offset
        guard spaces.indices.contains(next) else { return }
        switchToSpace(spaces[next].id)
    }

    private func libraryDidChange() {
        guard !isInvalidated else { return }
        // Each window handles library changes itself; nothing is relayed.
        isRelaying = true
        defer { isRelaying = false }
        // From the last draw: a window sharing these tabs may have ended the split already.
        let beside = shownLastTime.compactMap { tab(with: $0) }.first { $0 !== selectedTab }
        let spaceIDs = Set(Library.shared.spaces.map(\.id))
        // A removed space takes its tabs with it, kept as closed tabs as deleting it here does, so ⇧⌘T brings them back.
        for (id, tabs) in tabsBySpace where !spaceIDs.contains(id) {
            closedLimit = max(closedLimit, tabs.count + 50)
            for tab in tabs {
                var record = closedRecord(of: tab, at: 0, split: nil)
                record?.leftWithSpace = true
                remember(record)
                tab.close()
                forget(tab)
            }
            tabsBySpace[id] = nil
        }
        // A removed bookmark keeps its page around as a normal tab, so nothing disappears unexpectedly.
        let bookmarkIDs = Library.shared.allBookmarkIDs
        for (id, tab) in bookmarkTabs where !bookmarkIDs.contains(id) {
            bookmarkTabs[id] = nil
            tab.bookmarkID = nil
            tab.isFavorite = false
            tab.parentID = nil
            if spaceIDs.contains(tab.spaceID) {
                if tabsBySpace[tab.spaceID]?.contains(where: { $0 === tab }) != true { tabsBySpace[tab.spaceID, default: []].insert(tab, at: 0) }
                tab.formerPin = (id, splits.first { $0.contains(tab.id) }?.ids)
            } else {
                tab.close()
                forget(tab)
            }
        }
        // One that's back (⌘Z in another window, say) has its page again, unless its split is another now. Settled here
        // once: a tab that stays one is never taken by a later change.
        for tab in tabsBySpace.values.flatMap({ $0 }) {
            guard let pin = tab.formerPin, bookmarkIDs.contains(pin.id) else { continue }
            tab.formerPin = nil
            let split = splits.first { $0.contains(tab.id) }?.ids
            guard bookmarkTabs[pin.id] == nil, split == nil || split == pin.split else { continue }
            removeFromList(tab)
            tab.bookmarkID = pin.id
            bookmarkTabs[pin.id] = tab
        }
        // Bookmarks moved to another space carry their live tab; one that became, or stopped being, a favorite
        // (undo, another window) says so, as does one given an icon.
        for (id, tab) in bookmarkTabs {
            if let space = Library.shared.spaceID(ofBookmark: id) { tab.setSpace(space) }
            tab.isFavorite = Library.shared.isFavorite(id)
            tab.refreshChosenIcon()
        }
        // Pinned pages stop being a pinned split (separated, one made a favorite, undo, another window): the split on
        // screen ends with it.
        let splitCount = splits.count
        // A page that left its pinned split in another window: the rest close up around its place, as they did there.
        for index in splits.indices.reversed() where splits[index].isGroup {
            let pages = splits[index].ids.compactMap { tab(with: $0) }
            let marks = pages.compactMap(\.bookmarkID)
            guard marks.count == pages.count, marks.count == splits[index].count, !groupFits(pages) else { continue }
            guard let kept = marks.lazy.compactMap({ Library.shared.pinnedSplit(containing: $0) })
                .first(where: { Set($0.ids).isStrictSubset(of: marks) }) else { continue }
            for (page, mark) in zip(pages, marks) where !kept.contains(mark) && splits.indices.contains(index) && splits[index].contains(page.id) {
                _ = closeUp(index, without: page)
            }
        }
        // A tile group of more is ordinary tabs of one space or one pinned group's pages, or it ends too.
        splits.removeAll { pair in
            guard let left = tab(with: pair.left), let right = tab(with: pair.right) else { return false }
            if pair.isGroup { return !groupFits(pair.ids.compactMap { tab(with: $0) }) }
            guard canSplit(left, with: right) else { return true }
            // A favorite is in every space of its profile; each says only the one it was last used in.
            guard let favorite = [left, right].first(where: \.isFavorite) else { return left.spaceID != right.spaceID }
            return [left, right].contains { !$0.isFavorite && Profiles.shared.profile(forSpace: $0.spaceID) !== favorite.homeProfile }
        }
        if !spaceIDs.contains(currentSpaceID) || !keepsTo(currentSpaceID) {
            currentSpaceID = Self.firstSpace(keepingTo: keepsToProfile)
            bringChosenFavorite()
            changed.send(.space)
            selectionChanged()
        }
        // A space moved to another profile takes its open pages. Favorites stay in their profile, in another of its
        // spaces. (With shared tabs each window gets the change; the first moves them and each re-checks its
        // selection.)
        var reselected = false
        let favorites = Dictionary(bookmarkTabs.values.filter(\.isFavorite).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        for (space, id) in selectedBySpace {
            guard let tab = favorites[id], Profiles.shared.profile(forSpace: space) !== tab.homeProfile else { continue }
            selectedBySpace[space] = tabs(in: space).first?.id
            reselected = reselected || space == currentSpaceID
        }
        for tab in favorites.values where Profiles.shared.profile(forSpace: tab.spaceID) !== tab.homeProfile {
            if let space = space(for: tab.homeProfile) { tab.setSpace(space) }
        }
        for tab in allTabs { tab.settleProfile() }
        // A selected page that only moved to another space is handled below.
        if store.isShared { settleSelection(here: selectedTab == nil) }
        if reselected { selectionChanged() }
        structureChanged()
        // Leaving with others (`leaveTogether`): what shows next is chosen once they've all gone.
        guard nextChoice == nil else { return }
        // The pinned page you're on moved to another space: on to the tab it was beside, else where closing it would go.
        if let moved = selectedTab, !moved.isFavorite, moved.spaceID != currentSpaceID {
            if let beside, !beside.isClosed, beside.spaceID == currentSpaceID {
                selectQuietly(beside, claiming: false)
            } else {
                let left = Tab(url: nil, spaceID: currentSpaceID)
                left.bookmarkID = moved.bookmarkID
                selectAfterClosing(left, index: 0)
            }
        }
        if splits.count != splitCount || shownSignature != shownLastTime { selectionChanged() }
    }

    // MARK: Bookmarks

    /// Opens the bookmark's live tab, creating it on first use. A page of a pinned split or group opens with the
    /// rest of it, side by side again as it was laid out. `closed`: it closed there, and comes back as it was (#549).
    /// `alone`: just this page, whatever it's kept beside.
    func openBookmark(_ bookmark: Bookmark, reopening closed: ClosedTab? = nil, alone: Bool = false) {
        // A magnet link has no page: it goes where a clicked one does, and no tab is made.
        if bookmark.url.scheme?.lowercased() == "magnet" {
            if !isPrivate { LiveFolders.shared.markRead(bookmark: bookmark.id) }
            Task { @MainActor [weak self] in await self?.handOffLink(bookmark.url, space: Library.shared.spaceID(ofBookmark: bookmark.id)) }
            return
        }
        let tab = liveTab(for: bookmark, reopening: closed)
        // Its kept split opens whole, unless that's what is on screen already.
        let shown = Set((split(for: tab)?.ids ?? []).compactMap { self.tab(with: $0)?.bookmarkID })
        if !alone, let pinned = Library.shared.pinnedSplit(containing: bookmark.id), shown != Set(pinned.ids) || split(for: tab)?.count != pinned.ids.count {
            let marks = pinned.ids.compactMap { Library.shared.bookmark($0) }
            if marks.count == pinned.ids.count {
                let pages = marks.map { liveTab(for: $0) }
                pages.forEach { unsplit($0, notify: false) }
                if let pair = pinned.pair(of: pages.map(\.id)) {
                    splits.append(pair)
                    pages.forEach { if $0 !== tab { $0.ensureWebView() } }
                }
                structureChanged()
            }
        }
        // A live folder's new page, opened: read.
        if !isPrivate { LiveFolders.shared.markRead(bookmark: bookmark.id) }
        select(tab)
    }

    /// Whether a kept page is a new tab's empty page with nothing loaded in it: opening it is New Tab.
    func isNewTab(_ bookmark: Bookmark) -> Bool {
        bookmark.pageURL == nil && Library.shared.pinnedSplit(containing: bookmark.id) == nil && bookmarkTabs[bookmark.id]?.url == nil
    }

    /// A link rule takes the link as it would a click on a page; with none, the system's app for it opens it.
    func handOffLink(_ url: URL, space: UUID? = nil) async {
        let space = space ?? currentSpaceID
        let profile = Profiles.shared.profile(forSpace: space)
        if let rule = DownloadHandoff.firstMatch(url, appliesToLinks: true, isPrivate: isPrivate, in: profile) {
            let name = DownloadHandoff.name(for: url, given: nil)
            var request = DownloadHandoff.Request(url: url, referrer: nil, pageOrigin: nil, filename: name.filename, filenameIsKnown: name.isKnown,
                                                  space: Library.shared.space(space)?.name ?? "", dataStore: nil, isPrivate: isPrivate,
                                                  window: host?.hostWindow, tab: nil, wasClicked: true)
            let decision = await DownloadHandoff.decide(rule, request: request, forDownload: false, profile: profile.id)
            request.place = decision.place
            if decision.gate == .handOff {
                let outcome = await DownloadHandoff.perform(rule, request: request)
                if case .failed = outcome { DownloadHandoff.report(outcome, rule: rule, request: request) }
                if outcome == .handedOff { DownloadManager.shared.recordHandoff(rule, request: request, profile: profile.id) }
                if outcome != .noMatch { return }
            } else if decision.gate != .browser {
                return
            }
        }
        if NSWorkspace.shared.urlForApplication(toOpen: url) != nil {
            NSWorkspace.shared.open(url)
        } else if let host = host as? PromptHost {
            let scheme = url.scheme ?? ""
            host.promptToast(String(localized: "No app on this Mac opens “\(scheme):” links", comment: "Toast when a page opens a link no app handles. The placeholder is the link's scheme, like “zoommtg”."), symbol: "questionmark.app", duration: 3)
        }
    }

    /// A bookmark's live tab, made (not yet shown) if it isn't open: at its own address, or where `closed` left it.
    private func liveTab(for bookmark: Bookmark, reopening closed: ClosedTab? = nil) -> Tab {
        if let tab = bookmarkTabs[bookmark.id] { return tab }
        let spaceID = Library.shared.spaceID(ofBookmark: bookmark.id) ?? currentSpaceID
        let tab = closed.map { Tab(url: $0.url, title: $0.title, spaceID: spaceID, interactionState: $0.interactionState,
                                   lastActivated: $0.lastActivated, isMuted: $0.isMuted) }
            ?? Tab(url: bookmark.pageURL, title: bookmark.pageTitle, spaceID: spaceID)
        closed?.apply(to: tab)
        tab.isFavorite = Library.shared.isFavorite(bookmark.id)
        tab.host = host
        watch(tab)
        tab.bookmarkID = bookmark.id
        if closed == nil {
            tab.landingUntil = Date().addingTimeInterval(8)
            // Opened fresh, it's back: ⇧⌘T no longer has it to bring back.
            closedTabs.removeAll { $0.bookmarkID == bookmark.id }
        }
        bookmarkTabs[bookmark.id] = tab
        // Told to the extensions before its page loads: a content script that asks its extension about its tab as the
        // page starts (1Password's) otherwise hears "Tab not found".
        if #available(macOS 15.4, *) { ExtensionCenter.tabOpened(tab) }
        // Opened again after its folder was shut over it: it shows under the folder now, as a page opened there does.
        Library.shared.untuck(bookmark.id)
        structureChanged()
        return tab
    }

    /// Whether pinning pins the whole group (#209): every page has an address.
    func pinsGroup(_ tab: Tab) -> Bool {
        guard tab.bookmarkID == nil, let groupID = tab.groupID, group(groupID) != nil else { return false }
        let members = tabs(inGroup: groupID)
        return !members.isEmpty
    }

    /// Whether pinning this tab pins its split view or tile group with it, every page side by side: all its pages
    /// are tabs with a page, two of them or four.
    func pinsSplit(_ tab: Tab) -> Bool {
        guard tab.bookmarkID == nil, let pair = split(for: tab) else { return false }
        let pages = pair.ids.compactMap { self.tab(with: $0) }
        return pages.count == pair.count && pages.allSatisfy { $0.bookmarkID == nil }
    }

    /// Pins a whole tab group (#325) as one folder at a place among the pinned pages; nil if it can't be pinned whole.
    @discardableResult
    func pinGroup(_ id: UUID, at index: Int? = nil, in spaceID: UUID? = nil) -> BookmarkFolder? {
        guard let first = tabs(inGroup: id).first, pinsGroup(first) else { return nil }
        bookmarkTab(first, at: index, in: spaceID)
        return first.bookmarkID.flatMap(Library.shared.pinnedGroup(containing:))
    }

    /// Turns a tab into a bookmark at the given position. Its page stays open behind the bookmark. Half of a split
    /// pins the pair, and a page of a tile group the whole group (#203): every page, side by side as it is, still
    /// open together.
    func bookmarkTab(_ tab: Tab, at index: Int? = nil, in spaceID: UUID? = nil, keepingGroup: Bool = true) {
        guard tab.bookmarkID == nil else { return }
        let url = tab.keptURL
        let space = spaceID ?? tab.spaceID
        // A tab group (#209) pins as one named folder, splits kept.
        if keepingGroup, pinsGroup(tab), let groupID = tab.groupID, let group = group(groupID) {
            let members = tabs(inGroup: groupID)
            let memberIDs = Set(members.map(\.id))
            // Split pages in order, as a pinned split stores them.
            var ordered: [Tab] = []
            var placed: Set<UUID> = []
            var pairs: [SplitPair] = []
            for page in members where !placed.contains(page.id) {
                if let pair = split(for: page), pair.ids.allSatisfy(memberIDs.contains) {
                    pairs.append(pair)
                    for id in pair.ids { if let half = self.tab(with: id), placed.insert(id).inserted { ordered.append(half) } }
                } else {
                    placed.insert(page.id)
                    ordered.append(page)
                }
            }
            var markIDs: [UUID: UUID] = [:]
            let marks = ordered.map { page in
                let url = page.keptURL
                let mark = Bookmark(url: url, title: Self.bookmarkTitle(page.displayTitle, url: url), icon: page.customIcon)
                removeFromList(page)
                page.bookmarkID = mark.id
                page.settleLandingIfLoading()
                page.setSpace(space)
                bookmarkTabs[mark.id] = page
                markIDs[page.id] = mark.id
                return mark
            }
            let layouts = pairs.compactMap { pair in PinnedSplit(pair.ids.compactMap { markIDs[$0] }, as: pair) }
            Library.shared.addPinnedGroup(marks, splits: layouts, named: group.name, group: groupID, isOpen: group.isOpen, to: space, at: index)
            structureChanged()
            return
        }
        if pinsSplit(tab), let pair = split(for: tab) {
            let pages = pair.ids.compactMap { self.tab(with: $0) }
            let marks = pages.map { page in
                let mark = Bookmark(url: page.keptURL, title: Self.bookmarkTitle(page.displayTitle, url: page.keptURL), icon: page.customIcon)
                removeFromList(page)
                page.bookmarkID = mark.id
                page.settleLandingIfLoading()
                page.setSpace(space)
                bookmarkTabs[mark.id] = page
                return mark
            }
            if let layout = PinnedSplit(marks.map(\.id), as: pair) {
                Library.shared.addPinnedSplit(marks, as: layout, to: space, at: index)
            } else {
                marks.forEach { Library.shared.addBookmark(url: $0.url, title: $0.title, icon: $0.icon, to: space, at: index, id: $0.id) }
            }
            return
        }
        // A page of a group whose others can't be pinned (one with no page yet) is pinned on its own; the group
        // closes up around its place.
        leaveGroup(tab)
        removeFromList(tab)
        let bookmarkID = UUID()
        tab.bookmarkID = bookmarkID
        tab.settleLandingIfLoading()
        tab.setSpace(space)
        bookmarkTabs[bookmarkID] = tab
        Library.shared.addBookmark(url: url, title: Self.bookmarkTitle(tab.displayTitle, url: url), icon: tab.customIcon, to: space, at: index, id: bookmarkID)
    }

    /// Pins each of `pages` as its own pinned page, in order, at `index`. The caller has dealt with the group and split
    /// rules for the first page. A page already pinned, or one with no page, is left alone.
    func bookmarkPages(_ pages: [Tab], at index: Int?, in spaceID: UUID) {
        var at = index
        for page in pages {
            guard page.bookmarkID == nil, let url = page.url else { continue }
            removeFromList(page)
            let bookmarkID = UUID()
            page.bookmarkID = bookmarkID
            page.settleLandingIfLoading()
            page.setSpace(spaceID)
            bookmarkTabs[bookmarkID] = page
            Library.shared.addBookmark(url: url, title: Self.bookmarkTitle(page.displayTitle, url: url),
                                       icon: page.customIcon, to: spaceID, at: at, id: bookmarkID)
            at = at.map { $0 + 1 }
        }
    }

    /// A tab out of the list as the live page of a new kept page, which the caller puts in the library: a pinned page
    /// of `space`, or a favorite (nil).
    private func keepInPlace(_ tab: Tab, in space: UUID?) -> Bookmark? {
        let url = tab.keptURL
        let mark = Bookmark(url: url, title: Self.bookmarkTitle(tab.displayTitle, url: url), icon: tab.customIcon)
        removeFromList(tab)
        tab.bookmarkID = mark.id
        tab.settleLandingIfLoading()
        if let space { tab.setSpace(space) } else { tab.isFavorite = true }
        bookmarkTabs[mark.id] = tab
        return mark
    }

    /// Turns a bookmark's live tab back into a normal tab, removing the bookmark. Returns the tab now in the list:
    /// the live one, or, for an unloaded bookmark dropped at an index, a new one. `spaceID`: where a favorite goes
    /// (nil: the space you're in); a pinned page stays in its own.
    /// `parent`: the tab it goes under, where that keeps the groups whole (a drop among nested tabs).
    @discardableResult
    func unbookmark(_ bookmarkID: UUID, toIndex index: Int? = nil, in spaceID: UUID? = nil, under parent: UUID? = nil, group: UUID? = nil) -> Tab? {
        let isFavorite = Library.shared.isFavorite(bookmarkID)
        let space = (isFavorite ? spaceID : nil) ?? Library.shared.spaceID(ofBookmark: bookmarkID) ?? currentSpaceID
        if let group = Library.shared.pinnedGroup(containing: bookmarkID) { return unpin(group, returning: bookmarkID, toIndex: index, in: space) }
        if let pinned = Library.shared.pinnedSplit(containing: bookmarkID) { return unpin(pinned, returning: bookmarkID, toIndex: index, in: space) }
        if isFavorite {
            bookmarkTabs[bookmarkID]?.setSpace(space)
            bookmarkTabs[bookmarkID]?.isFavorite = false
        }
        var result: Tab?
        // Back among the tabs, it keeps the icon it had pinned.
        let icon = Library.shared.bookmark(bookmarkID)?.icon
        if let tab = bookmarkTabs[bookmarkID] {
            bookmarkTabs[bookmarkID] = nil
            tab.customIcon = icon
            // The name the pin had comes with it into the tab; a name you gave the tab stays.
            if !isFavorite, tab.customTitle == nil, let title = Library.shared.bookmark(bookmarkID)?.title, !title.isEmpty {
                tab.customTitle = title
            }
            tab.bookmarkID = nil
            let at = min(index ?? 0, tabsBySpace[tab.spaceID]?.count ?? 0)
            tab.parentID = TabTree.parent(at: at, preferring: parent, in: treeNodes(in: tab.spaceID))
            tabsBySpace[tab.spaceID, default: []].insert(tab, at: at)
            tab.groupID = group
            result = tab
        } else if let bookmark = Library.shared.bookmark(bookmarkID), let index {
            let tab = Tab(url: bookmark.pageURL, title: bookmark.pageTitle, spaceID: space)
            tab.customIcon = icon
            // The name the pin had is the tab's own until Use Page Title asks for the page's.
            if !isFavorite, !bookmark.title.isEmpty { tab.customTitle = bookmark.title }
            tab.host = host
            watch(tab)
            if #available(macOS 15.4, *) { ExtensionCenter.tabOpened(tab) }
            let at = min(index, tabsBySpace[tab.spaceID]?.count ?? 0)
            tab.parentID = TabTree.parent(at: at, preferring: parent, in: treeNodes(in: tab.spaceID))
            tabsBySpace[tab.spaceID, default: []].insert(tab, at: at)
            tab.groupID = group
            result = tab
        }
        Library.shared.removeBookmark(bookmarkID)
        return result
    }

    /// Any page of a pinned split or group unpins all of it, back to tabs side by side as they were laid out. Open
    /// pages come along as they are; one that isn't open opens fresh beside the others.
    private func unpin(_ pinned: PinnedSplit, returning bookmarkID: UUID, toIndex index: Int?, in space: UUID) -> Tab? {
        let anyOpen = pinned.ids.contains { bookmarkTabs[$0] != nil }
        var halves: [(id: UUID, tab: Tab)] = []
        for id in pinned.ids {
            let icon = Library.shared.bookmark(id)?.icon
            if let tab = bookmarkTabs[id] {
                bookmarkTabs[id] = nil
                tab.customIcon = icon
                // The name the pin had comes with it into the tab; a name you gave the tab, and a favorite's own
                // path, stay as they are.
                if !Library.shared.isFavorite(id), tab.customTitle == nil,
                   let title = Library.shared.bookmark(id)?.title, !title.isEmpty {
                    tab.customTitle = title
                }
                tab.bookmarkID = nil
                // A split favorite comes back as tabs in the space you're in.
                tab.isFavorite = false
                tab.setSpace(space)
                halves.append((id, tab))
            } else if anyOpen || index != nil, let bookmark = Library.shared.bookmark(id) {
                let tab = Tab(url: bookmark.pageURL, title: bookmark.pageTitle, spaceID: space)
                tab.customIcon = icon
                if !Library.shared.isFavorite(id), !bookmark.title.isEmpty { tab.customTitle = bookmark.title }
                tab.host = host
                watch(tab)
                halves.append((id, tab))
            }
        }
        let at = min(index ?? 0, tabsBySpace[space]?.count ?? 0)
        let parent = TabTree.parentForInsertion(at: at, in: treeNodes(in: space))
        halves.forEach { $0.tab.parentID = parent }
        tabsBySpace[space, default: []].insert(contentsOf: halves.map(\.tab), at: at)
        if #available(macOS 15.4, *) { halves.forEach { ExtensionCenter.tabOpened($0.tab) } }
        if halves.count == pinned.ids.count, let pair = pinned.pair(of: halves.map(\.tab.id)), split(for: halves[0].tab)?.ids != pair.ids {
            halves.forEach { unsplit($0.tab, notify: false) }
            splits.append(pair)
        }
        Library.shared.removeBookmarks(pinned.ids)
        // A pinned split that was on screen stays there, now as tabs.
        if halves.contains(where: { $0.tab === selectedTab }) { selectionChanged() }
        return halves.first { $0.id == bookmarkID }?.tab
    }

    /// Unpins a pinned group (#209) back into a tab group, with its folder's name and fold state.
    private func unpin(_ folder: BookmarkFolder, returning bookmarkID: UUID, toIndex index: Int?, in space: UUID) -> Tab? {
        // Only direct members belong to this group. Subfolders keep their own pages when the folder goes.
        let ids = folder.bookmarkIDs
        var pages: [(id: UUID, tab: Tab)] = []
        for id in ids {
            let icon = Library.shared.bookmark(id)?.icon
            if let tab = bookmarkTabs[id] {
                bookmarkTabs[id] = nil
                tab.customIcon = icon
                // Every page of a pinned group keeps the name its pin has, not an older name the tab carried.
                if let title = Library.shared.bookmark(id)?.title, !title.isEmpty {
                    tab.customTitle = title
                }
                tab.bookmarkID = nil
                tab.isFavorite = false
                tab.setSpace(space)
                pages.append((id, tab))
            } else if let bookmark = Library.shared.bookmark(id) {
                let tab = Tab(url: bookmark.pageURL, title: bookmark.pageTitle, spaceID: space)
                tab.customIcon = icon
                // Every page of a pinned group keeps the name its pin had.
                if !bookmark.title.isEmpty { tab.customTitle = bookmark.title }
                tab.host = host
                watch(tab)
                pages.append((id, tab))
            }
        }
        let at = min(index ?? 0, tabsBySpace[space]?.count ?? 0)
        let parent = TabTree.parentForInsertion(at: at, in: treeNodes(in: space))
        // Restore the original group with the folder's name and fold state.
        let groupID = folder.groupID
        if let groupID { groups[groupID] = TabGroup(id: groupID, name: folder.name, isOpen: folder.isOpen) }
        pages.forEach {
            $0.tab.parentID = parent
            $0.tab.groupID = groupID
        }
        tabsBySpace[space, default: []].insert(contentsOf: pages.map(\.tab), at: at)
        if #available(macOS 15.4, *) { pages.forEach { ExtensionCenter.tabOpened($0.tab) } }
        // Reopen pinned splits side by side.
        let tabsByMark = Dictionary(pages.map { ($0.id, $0.tab) }, uniquingKeysWith: { a, _ in a })
        for pinned in Library.shared.pinnedSplits(in: space) where pinned.ids.allSatisfy({ tabsByMark[$0] != nil }) {
            let halves = pinned.ids.compactMap { tabsByMark[$0] }
            guard let pair = pinned.pair(of: halves.map(\.id)) else { continue }
            halves.forEach { unsplit($0, notify: false) }
            splits.append(pair)
        }
        Library.shared.removeBookmarks(ids)
        Library.shared.removeFolder(folder.id)
        structureChanged()
        // If the pinned group was on screen, keep it there as the tab group.
        if pages.contains(where: { $0.tab === selectedTab }) { selectionChanged() }
        return pages.first { $0.id == bookmarkID }?.tab
    }

    /// True when a pinned tab has moved on from its pinned page.
    func isAway(_ bookmarkID: UUID) -> Bool {
        guard let tab = bookmarkTabs[bookmarkID], let url = tab.url, let bookmark = Library.shared.bookmark(bookmarkID) else { return false }
        let here = TabManager.normalize(url)
        return here != TabManager.normalize(bookmark.url) && here != tab.pinnedLanding.map(TabManager.normalize)
    }

    /// Turns the page a pinned tab moved on to into a tab of its own; the pinned item stays as it was, unloaded.
    func separateBookmarkTab(_ bookmarkID: UUID) {
        guard let tab = bookmarkTabs[bookmarkID] else { return }
        // Out of a pinned split too: an ordinary tab can't share a pinned one's split.
        unsplit(tab, notify: false)
        bookmarkTabs[bookmarkID] = nil
        tab.bookmarkID = nil
        tab.isFavorite = false
        tab.setSpace(currentSpaceID)
        tab.parentID = nil
        tabsBySpace[currentSpaceID, default: []].insert(tab, at: 0)
        structureChanged()
        select(tab)
    }

    /// Sends a bookmark's page back to the bookmarked address.
    func resetBookmarkTab(_ bookmarkID: UUID) {
        guard let tab = bookmarkTabs[bookmarkID], let bookmark = Library.shared.bookmark(bookmarkID) else { return }
        // Already where it lands on its own: nothing to go back to.
        if let landing = tab.pinnedLanding, let url = tab.url, TabManager.normalize(url) == TabManager.normalize(landing) { return }
        guard let url = bookmark.pageURL else {
            // A kept new tab has no address to load: its page closes, and it's an empty tab again, in its split too.
            close(tab)
            if Library.shared.pinnedSplit(containing: bookmarkID) != nil { openBookmark(bookmark) }
            return
        }
        tab.landingUntil = Date().addingTimeInterval(8)
        tab.load(url)
    }

    /// A site's home page is named for the site ("Inbox (3) - Gmail" is kept as "Gmail"): the page title there says
    /// little. Any other page keeps the title its tab showed, which says which page it is ("ZigaoWang/zigzag: A browser
    /// - GitHub" stays, never just "GitHub").
    static func bookmarkTitle(_ title: String, url: URL) -> String {
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard path.isEmpty, url.query == nil else { return title }
        let separators = [" · ", " | ", " - ", " — ", " – ", ": "]
        let host = HistoryStore.normalizedHost(url).split(separator: ".").first.map(String.init)?.lowercased() ?? ""
        for separator in separators {
            let parts = title.components(separatedBy: separator)
            guard parts.count > 1 else { continue }
            if let first = parts.first, first.lowercased().replacingOccurrences(of: " ", with: "").contains(host), !host.isEmpty { return first }
            if let last = parts.last, last.lowercased().replacingOccurrences(of: " ", with: "").contains(host), !host.isEmpty { return last }
        }
        return title
    }

    // MARK: Closing

    func close(_ tab: Tab) {
        // Opened from half of a split, it took that pane: the page it came from goes back in, as Back does. Once you've
        // switched tabs since, that's the page you're in, and the split stays on screen.
        var returned: Tab?
        if selectedTab === tab, let opener = tab.opener, !opener.isClosed, self.tab(with: opener.id) === opener,
           returnPane(of: tab, to: opener), !openedSinceSwitch.contains(tab.id) { returned = opener }
        let pair = split(for: tab)
        let heir = pair.flatMap { rowHeir(closing: tab, in: $0) }
        // Closing one half of a split shows the other half; one page of a tile group of more, the rest, closed up
        // around its place, and you're in the page that took its room.
        let partnerTab = leaveGroup(tab, notify: false) ?? returned
        if selectedTab === tab, let partnerTab {
            if #available(macOS 15.4, *) { ExtensionCenter.tabClosed(tab) }
            closeKeepingSelection(tab, split: pair, heir: heir)
            selectQuietly(partnerTab)
            return
        }
        let wasSelected = selectedTab === tab
        // The half of a split that wasn't focused: the pane it was in goes too, though the selection stays.
        defer { if pair != nil, !wasSelected { selectionChanged() } }
        if #available(macOS 15.4, *) { ExtensionCenter.tabClosed(tab) }
        if let bookmarkID = tab.bookmarkID {
            // Closing a pinned page closes it, wherever it had got to: one ⌘W, never two. The pin stays, and
            // opens fresh at its own address next time; ⇧⌘T brings it back where it was, beside its partner.
            remember(closedRecord(of: tab, at: 0, split: pair))
            bookmarkTabs[bookmarkID] = nil
            recentTabIDs.removeAll { $0 == tab.id }
            store.unwatch(tab.id)
            tab.close()
            structureChanged()
            if wasSelected { selectAfterClosing(tab, index: 0) }
            return
        }
        guard var list = tabsBySpace[tab.spaceID], let index = list.firstIndex(where: { $0 === tab }) else { return }
        remember(closedRecord(of: tab, at: index, split: pair))
        // The tabs under it move up a level rather than close with it.
        liftChildren(of: tab)
        list.remove(at: index)
        tabsBySpace[tab.spaceID] = list
        if let heir { move(heir, toListIndex: index, in: tab.spaceID) }
        recentTabIDs.removeAll { $0 == tab.id }
        store.unwatch(tab.id)
        tab.close()
        structureChanged()
        if wasSelected { selectAfterClosing(tab, index: index) }
    }

    /// The page that takes a split's row when the page the row is at closes alone (#404): nil when it stays put.
    private func rowHeir(closing tab: Tab, in pair: SplitPair) -> Tab? {
        guard tab.bookmarkID == nil, let list = tabsBySpace[tab.spaceID],
              !pair.ids.contains(where: { id in bookmarkTabs.values.contains { $0.id == id } }) else { return nil }
        let listed = pair.ids.filter { id in list.contains { $0.id == id } }
        guard listed.first == tab.id, listed.count > 1, !closingTogether.contains(listed[1]),
              let heir = list.first(where: { $0.id == listed[1] }), heir.groupID == tab.groupID, heir.parentID == tab.parentID else { return nil }
        return heir
    }

    /// Puts a tab at a place in its space's list, as counted without it.
    private func move(_ tab: Tab, toListIndex index: Int, in spaceID: UUID) {
        guard var list = tabsBySpace[spaceID], let from = list.firstIndex(where: { $0 === tab }) else { return }
        list.remove(at: from)
        list.insert(tab, at: min(index, list.count))
        tabsBySpace[spaceID] = list
    }

    /// Tabs closing in one `close(_:)` of several: none moves to take another's place.
    private var closingTogether: Set<UUID> = []

    /// Removes a tab without choosing a new selection (the caller does).
    private func closeKeepingSelection(_ tab: Tab, split pair: SplitPair? = nil, heir: Tab? = nil) {
        if let bookmarkID = tab.bookmarkID {
            remember(closedRecord(of: tab, at: 0, split: pair))
            bookmarkTabs[bookmarkID] = nil
        } else if var list = tabsBySpace[tab.spaceID], let index = list.firstIndex(where: { $0 === tab }) {
            remember(closedRecord(of: tab, at: index, split: pair))
            liftChildren(of: tab)
            list.remove(at: index)
            tabsBySpace[tab.spaceID] = list
            if let heir { move(heir, toListIndex: index, in: tab.spaceID) }
        }
        recentTabIDs.removeAll { $0 == tab.id }
        store.unwatch(tab.id)
        tab.close()
        structureChanged()
    }

    /// Keeps a closed tab for ⇧⌘T and ⌘Z, within the limit.
    private func remember(_ closed: ClosedTab?) {
        guard let closed else { return }
        closedTabs.append(closed)
        if closedTabs.count > closedLimit { closedTabs.removeFirst(closedTabs.count - closedLimit) }
        if closed.bookmarkID == nil, !isPrivate, !closed.leftWithSpace { TabStore.note(closed.id, at: closed.closedAt, in: &store.closes) }
    }

    /// None for a tab an AI app opened (#607): Reopen Closed Tab would bring its page back in your profile.
    private func closedRecord(of tab: Tab, at index: Int, split pair: SplitPair?) -> ClosedTab? {
        guard !tab.keepsToAIApps else { return nil }
        return ClosedTab(tab, at: index, split: pair, childIDs: tabs(in: tab.spaceID).filter { $0.parentID == tab.id }.map(\.id))
    }

    /// Returns the tabs' ids in the order they closed, pinned pages' too: reopening in reverse puts each back where it was.
    @discardableResult
    func close(_ tabs: [Tab]) -> [UUID] {
        let selected = selectedTab
        let closingSelected = tabs.contains { $0 === selected }
        let order = tabs.filter { $0 !== selected } + (closingSelected ? [selected].compactMap { $0 } : [])
        let ids = order.map(\.id)
        closedLimit = max(closedLimit, ids.count + 50)
        closingTogether = Set(order.map(\.id))
        defer { closingTogether = [] }
        together { order.forEach { close($0) } }
        return ids
    }

    /// Set while many tabs open or close at once: the window redraws once, at the end, not once for each.
    private(set) var isBatching = false

    func together(_ body: () -> Void) {
        if isBatching { body(); return }
        isBatching = true
        body()
        isBatching = false
        structureChanged()
    }

    /// Set while several tabs leave the list in one change (`leaveTogether`), and how the one to show next is chosen
    /// once they've all gone.
    private var isLeavingTogether = false
    private var nextChoice: (() -> Void)?

    /// Many tabs moving away at once: the window goes on to the tab to show next once, never through ones about to
    /// leave too.
    func leaveTogether(_ leave: () -> Void) {
        guard !isLeavingTogether else { leave(); return }
        isLeavingTogether = true
        together(leave)
        isLeavingTogether = false
        let choose = nextChoice
        nextChoice = nil
        choose?()
    }

    /// The tab you're on has left its place, `index` in `list`: `choose` picks what shows next from that place, now or
    /// once the rest have left too.
    private func chooseNext(at index: Int, in list: [Tab], _ choose: @escaping (Int) -> Void) {
        guard isLeavingTogether else { choose(index); return }
        let above = list.prefix(index), space = currentSpaceID
        nextChoice = { [unowned self] in
            let staying = Set(tabs(in: space).map(\.id))
            choose(above.filter { staying.contains($0.id) }.count)
        }
    }

    /// Set while Clear closes the last tabs: the space is left empty rather than opening a pinned page you
    /// visited earlier, which would look like a tab from nowhere.
    private var leavesSpaceEmpty = false

    /// Closes tabs; if that empties the space, nothing else gets picked to show.
    @discardableResult
    func closeLeavingSpaceEmpty(_ tabs: [Tab]) -> [UUID] {
        leavesSpaceEmpty = true
        defer { leavesSpaceEmpty = false }
        return close(tabs)
    }

    /// After closing the current tab, as in Chrome: one you opened yourself (⌘T) before switching goes back to the tab
    /// you were on; opened from another tab since you last switched, the next tab that one opened, else the opener;
    /// otherwise the tab below, else the one above. A pinned page or favorite
    /// goes to its opener, else the tab you were on before, else the top tab. With shared tabs (#162), prefer one no
    /// other window shows; if none, show a placeholder for it.
    private func selectAfterClosing(_ closed: Tab, index: Int) {
        let list = tabs(in: closed.spaceID)
        let recent = recentTabs
        let before = { (tab: Tab) in tab !== closed && tab.spaceID == closed.spaceID && !tab.isClosed }
        let openerCounts = openedSinceSwitch.remove(closed.id) != nil
        // The tab you were on may be a pinned page or favorite, which `list` doesn't hold.
        let returnTo = newTabReturns.removeValue(forKey: closed.id).flatMap { tab(with: $0) }.flatMap { $0.spaceID == closed.spaceID ? $0 : nil }
        if closed.bookmarkID == nil, let back = returnTo, !back.isClosed, !isShownElsewhere(back) {
            // A tab you opened yourself and closed before switching: back to the tab you were on, as in Chrome and Safari.
            selectQuietly(back, claiming: false)
        } else if closed.bookmarkID == nil, let next = heir(closing: closed, at: index, in: list, openerCounts: openerCounts, recent: recent) {
            selectQuietly(next, claiming: false)
        } else if closed.bookmarkID != nil, let opener = closed.opener, list.contains(where: { $0 === opener }), !isShownElsewhere(opener) {
            selectQuietly(opener, claiming: false)
        } else if closed.bookmarkID != nil, !leavesSpaceEmpty,
                  let previous = recent.first(where: { before($0) && !isShownElsewhere($0) }) ?? recent.first(where: before) {
            selectQuietly(previous, claiming: false)
        } else if !list.isEmpty {
            let near = list[min(index, list.count - 1)]
            selectQuietly(isShownElsewhere(near) ? list.first { !isShownElsewhere($0) } ?? near : near, claiming: false)
        } else if !leavesSpaceEmpty, let recent = recent.first(where: { $0.spaceID == closed.spaceID }) {
            selectQuietly(recent, claiming: false)
        } else {
            selectedBySpace[closed.spaceID] = nil
            selectionChanged()
        }
    }

    /// Chrome's choice after closing an ordinary tab that stood at `index` in `list` (as it is without it).
    private func heir(closing closed: Tab, at index: Int, in list: [Tab], openerCounts: Bool, recent: [Tab]) -> Tab? {
        let free = { (tab: Tab) in !tab.isClosed && !self.isShownElsewhere(tab) }
        if openerCounts, let opener = closed.opener, !opener.isClosed, opener.spaceID == closed.spaceID,
           self.tab(with: opener.id) === opener {
            let siblings = list.indices.filter { list[$0].opener === opener && openedSinceSwitch.contains(list[$0].id) && free(list[$0]) }
            if let at = siblings.first(where: { $0 >= index }) ?? siblings.last { return list[at] }
            if free(opener) { return opener }
        }
        let start = min(index, list.count)
        let shown = { (tab: Tab) in free(tab) && !self.isFoldedAway(tab) }
        let neighbor = list[start...].first(where: shown) ?? list[..<start].reversed().first(where: shown)
        // Moving a tab also uses this path. Only an actual close can skip a sleeping neighbor (#1076).
        guard closed.isClosed, let neighbor, panes(of: neighbor).contains(where: \.isAsleep) else { return neighbor }
        return recent.first { tab in
            tab.spaceID == closed.spaceID && tab.isLoaded && shown(tab)
                && panes(of: tab).allSatisfy { $0.isLoaded && free($0) }
        } ?? neighbor
    }

    /// Out of sight in the sidebar: in a shut group, or under a folded tab.
    private func isFoldedAway(_ tab: Tab) -> Bool {
        if let group = tab.groupID, groups[group]?.isOpen == false { return true }
        var parent = tab.parentID
        var steps = 0
        while let id = parent, steps < 64, let up = self.tab(with: id) {
            if up.isCollapsed { return true }
            parent = up.parentID
            steps += 1
        }
        return false
    }

    var canReopenClosedTab: Bool { !closedTabs.isEmpty }

    /// The latest closed tab here, by when it closed: windows that came to share tabs keep theirs in turn.
    var lastClosedTab: ClosedTab? {
        guard let latest = closedTabs.map(\.closedAt).max() else { return nil }
        return closedTabs.last { $0.closedAt == latest }
    }

    /// The closed tabs, oldest first, to keep once this window closes (`WindowManager.reopenLastClosed`).
    var closedTabRecords: [ClosedTab] { closedTabs }

    /// A tab closed in a window since closed, brought back here: in its own space if that's still there, on its own,
    /// since its split, group and tree stayed with that window.
    @discardableResult
    func reopenFromClosedWindow(_ record: ClosedTab) -> Tab? {
        var closed = record
        closed.split = nil
        closed.parentID = nil
        closed.childIDs = []
        closed.groupID = nil
        closedTabs.append(closed)
        return reopenClosedTab(closed.id)
    }

    /// Closed tabs with a page, newest first, for History › Recently Closed; reopen with `reopenClosedTab(id)`.
    var recentlyClosedTabs: [(id: UUID, url: URL, title: String)] {
        closedTabs.reversed().compactMap { closed in closed.url.map { (closed.id, $0, closed.customTitle ?? closed.title) } }
    }

    @discardableResult
    /// The latest closed tab (⇧⌘T), or, with an id, that one (⌘Z after closing it).
    func reopenClosedTab(_ id: UUID? = nil, select: Bool = true) -> Tab? {
        let found: Int? = id.map { id in closedTabs.lastIndex { $0.id == id } } ?? (closedTabs.isEmpty ? nil : closedTabs.count - 1)
        guard let index = found else { return nil }
        let closed = closedTabs.remove(at: index)
        // A pinned page or favorite that's still there comes back in its place, at the page it was on.
        if let mark = closed.bookmarkID.flatMap(Library.shared.bookmark) {
            let tab = liveTab(for: mark, reopening: closed)
            reopenedAs[closed.id] = tab.id
            // Split beside a tab: back beside it, as a tab comes back.
            if let pair = closed.split, split(for: tab) == nil {
                rejoin(tab, was: closed.id, in: pair, space: tab.spaceID)
                structureChanged()
            }
            guard select else { return tab }
            quietly { openBookmark(mark) }
            return bookmarkTabs[mark.id]
        }
        let space = Library.shared.space(closed.spaceID) != nil ? closed.spaceID : currentSpaceID
        let tab = Tab(url: closed.url, title: closed.title, spaceID: space, interactionState: closed.interactionState,
                      lastActivated: closed.lastActivated, isMuted: closed.isMuted)
        closed.apply(to: tab)
        tab.host = host
        watch(tab)
        // A pinned page unpinned since it closed had no place in the list: it goes where a new tab would.
        let at = closed.bookmarkID != nil ? newTabPlacement(in: space, opener: nil, select: select, site: closed.url).index
            : min(closed.index, tabs(in: space).count)
        // The tabs that were under it and moved up a level when it closed go back under it, if they still follow it.
        // Its parent and those tabs may have closed and come back too (closing many at once, then ⌘Z): they're found
        // by the ids they have now.
        let nodes = TabTree.reinserting(tab.id, at: at, parent: space == closed.spaceID ? closed.parentID.map(reopenedID) : nil,
                                        children: Set(closed.childIDs.map(reopenedID)), in: treeNodes(in: space))
        tabsBySpace[space, default: []].insert(tab, at: at)
        applyTree(nodes, in: space)
        // Back in its group, restoring the group if it was removed.
        tab.groupID = space == closed.spaceID ? closed.groupID.flatMap(regroup) : nil
        // A reopened tab is a new tab: its partner, closed with it and back first, is found by the id it had.
        reopenedAs[closed.id] = tab.id
        if reopenedAs.count > 500 { reopenedAs = [closed.id: tab.id] }
        // Half of a split: back beside its partner, on the same side and at the same size, if that's still free.
        if let pair = closed.split { rejoin(tab, was: closed.id, in: pair, space: space) }
        if #available(macOS 15.4, *) { ExtensionCenter.tabOpened(tab) }
        structureChanged()
        if select {
            let before = selectedTab
            selectQuietly(tab)
            // Back as one you just opened: closing it before you switch goes back to the tab you were on.
            if let before, before !== tab, before.spaceID == tab.spaceID { newTabReturns[tab.id] = before.id }
        } else {
            recentTabIDs.insert(tab.id, at: min(1, recentTabIDs.count))
        }
        return tab
    }

    // MARK: Moving

    /// A tab back in the list (reopened, or back from Zigzag Mini) goes back into the split or tile group it left,
    /// `oldID` being the id it had there. Half of a split: back beside its partner, on the same side and at the same
    /// size, if that's still free. A page of a tile group of more: back in its place, if the rest are still together
    /// as it left them.
    private func rejoin(_ tab: Tab, was oldID: UUID, in pair: SplitPair, space: UUID) {
        if pair.isGroup {
            let others = pair.ids.filter { $0 != oldID }
            let now = others.map(reopenedID)
            let pages = now.compactMap { self.tab(with: $0) }
            if pages.count == now.count, groupFits(pages + [tab]),
               let current = split(for: pages[0]), Set(current.ids) == Set(now) {
                var restored = pair
                restored.replace(oldID, with: tab.id)
                for (old, new) in zip(others, now) { restored.replace(old, with: new) }
                splits.removeAll { $0.contains(pages[0].id) }
                splits.append(restored)
            }
            return
        }
        let otherID = pair.left == oldID ? pair.right : pair.left
        if let other = tabNow(otherID), other.spaceID == space, !splits.contains(where: { $0.contains(other.id) }),
           canSplit(tab, with: other) {
            var restored = pair
            let onLeft = pair.left == oldID
            restored.left = onLeft ? tab.id : other.id
            restored.right = onLeft ? other.id : tab.id
            splits.append(restored)
        }
    }

    /// The id a tab goes by now: its own while it's open, else that of the tab it reopened as (and so on, if that one
    /// closed and came back).
    func reopenedID(_ id: UUID) -> UUID {
        var id = id
        var seen: Set<UUID> = [id]
        while tab(with: id) == nil, let next = reopenedAs[id], seen.insert(next).inserted { id = next }
        return id
    }

    /// The tab that had this id: itself, or the one it reopened as.
    func tabNow(_ id: UUID) -> Tab? { tab(with: reopenedID(id)) }

    /// Takes a tab out of its list (pinned, made a favorite, moved away): the tabs under it move up a level.
    private func removeFromList(_ tab: Tab) {
        tab.formerPin = nil
        liftChildren(of: tab)
        tabsBySpace[tab.spaceID]?.removeAll { $0 === tab }
    }

    /// What a move does with a tab's level: `fit` keeps it at its level if it can, else it joins the group it lands
    /// in; `under` puts it under that tab (nil: the top level), as a drop between nested rows says.
    enum Nesting: Equatable {
        case fit
        case under(UUID?)
    }

    /// A tab moves with its nested tabs. `index` counts the list without them; a spot among its own nested tabs means
    /// just after them. To another space it moves alone and its nested tabs move up a level.
    /// How a move treats a tab's group (#209): `fit` keeps it if it lands beside the group, else joins the group it
    /// lands in; `into` puts it in that group (nil: none).
    enum Grouping: Equatable {
        case fit
        case into(UUID?)
    }

    func move(_ tab: Tab, to index: Int, in spaceID: UUID? = nil, nesting: Nesting = .fit, grouping: Grouping = .fit) {
        // Closed or gone to another window since the move was asked for: there's no row to move.
        guard tab.bookmarkID == nil, self.tab(with: tab.id) === tab else { return }
        tellingExtensions(of: tab) { place(tab, at: index, in: spaceID, nesting: nesting, grouping: grouping) }
    }

    private func place(_ tab: Tab, at index: Int, in spaceID: UUID?, nesting: Nesting, grouping: Grouping) {
        // Moving to another space leaves the group unless one is given.
        let joining: UUID? = if case .into(let group) = grouping { group } else { nil }
        let target = spaceID ?? tab.spaceID
        // A split of two tabs (or a tile group of more) goes to another space as one, still side by side.
        let panes = self.panes(of: tab)
        panes.forEach { $0.formerPin = nil }
        if target != tab.spaceID, panes.count > 1, panes.count == split(for: tab)?.count, panes.allSatisfy({ $0.bookmarkID == nil }) {
            let halves = panes
            halves.forEach { removeFromList($0) }
            for half in halves {
                half.setSpace(target)
                if target != currentSpaceID, selectedBySpace[currentSpaceID] == half.id { selectedBySpace[currentSpaceID] = nil }
            }
            var list = tabsBySpace[target] ?? []
            let at = max(0, min(index, list.count))
            let parent = TabTree.parentForInsertion(at: at, in: treeNodes(in: target))
            halves.forEach { $0.parentID = parent; $0.groupID = joining }
            list.insert(contentsOf: halves, at: at)
            tabsBySpace[target] = list
            structureChanged()
            return
        }
        if target != tab.spaceID {
            // A split with a pinned page can't span two spaces: moving the tab out ends it.
            splits.removeAll { $0.contains(tab.id) }
            removeFromList(tab)
            tab.setSpace(target)
            var list = tabsBySpace[target] ?? []
            let at = max(0, min(index, list.count))
            tab.parentID = TabTree.parentForInsertion(at: at, in: treeNodes(in: target))
            tab.groupID = joining
            list.insert(tab, at: at)
            tabsBySpace[target] = list
        } else {
            let nodes = treeNodes(in: target)
            let at = TabTree.indexWithoutRun(index, moving: tab.id, in: nodes)
            let parent: UUID? = switch nesting {
            case .fit: tab.parentID
            case .under(let id): id
            }
            applyTree(TabTree.moving(tab.id, to: at, parent: parent, in: nodes), in: target)
            if case .under = nesting { unfold(tab.parentID) }
            switch grouping {
            case .into(let group): tab.groupID = group
            case .fit:
                // Stays in the group if still beside its tabs, else leaves it.
                let list = tabs(in: target)
                if let group = tab.groupID, let start = list.firstIndex(where: { $0 === tab }) {
                    let end = TabTree.subtreeEnd(at: start, in: treeNodes(in: target))
                    let beside = (start > 0 && list[start - 1].groupID == group) || (end < list.count && list[end].groupID == group)
                    if !beside { tab.groupID = nil }
                }
            }
        }
        if target != currentSpaceID, selectedBySpace[currentSpaceID] == tab.id { selectedBySpace[currentSpaceID] = nil }
        structureChanged()
    }

    /// Into another space: at `index` where it was dropped, else at the top.
    func moveTabToSpace(_ tab: Tab, spaceID: UUID, at index: Int = 0, grouping: Grouping = .fit) {
        // A window that keeps to one profile keeps its tabs in its spaces: elsewhere they'd be out of sight.
        guard keepsTo(spaceID) else { return }
        // Either half of a split moving together counts: the page you were on leaves with it.
        let wasSelected = panes(of: tab).contains { selectedTab === $0 }
        // A kept page beside it stays, and stays on screen, unless it leaves in the same change.
        let staying = partner(of: tab).flatMap { $0.bookmarkID == nil ? nil : $0 }
        let list = tabs(in: tab.spaceID)
        move(tab, to: index, in: spaceID, grouping: grouping)
        guard wasSelected, tab.spaceID == spaceID else { return }
        chooseNext(at: list.firstIndex { $0 === tab } ?? 0, in: list) { [self] index in
            if let staying, staying.isFavorite || staying.spaceID == currentSpaceID {
                selectQuietly(staying)
            } else {
                selectAfterClosing(Tab(url: nil, spaceID: currentSpaceID), index: index)
            }
        }
    }

    /// Moves a whole nested run into another space, in its source order. A tab keeps its parent when that parent is
    /// moving too; otherwise it lands at the top level. `group` joins every tab in the run to that group.
    func moveRun(_ run: [Tab], to spaceID: UUID, at index: Int = Int.max, group: UUID? = nil) {
        guard keepsTo(spaceID) else { return }
        let moving = run.filter {
            !$0.isClosed && $0.bookmarkID == nil && tab(with: $0.id) === $0 && $0.spaceID != spaceID
        }
        guard let first = moving.first else { return }
        let source = first.spaceID
        let sourceTabs = tabs(in: source)
        var ids = Set(moving.map(\.id))
        // A split inside the run comes whole, as a single tab moved to another space does.
        var grew = true
        while grew {
            grew = false
            for sourceTab in sourceTabs where ids.contains(sourceTab.id) {
                guard let pair = split(for: sourceTab), pair.ids.count == panes(of: sourceTab).count,
                      pair.ids.allSatisfy({ id in tab(with: id)?.bookmarkID == nil }) else { continue }
                for pane in pair.ids where ids.insert(pane).inserted { grew = true }
            }
        }
        // The caller gives the order the picked roots should land in. Keep it: a picked set can list a later tab
        // before an earlier one, and each subtree must still follow its own parent. A split partner added above keeps
        // its source place among the run.
        var movingTabs = run.filter { ids.contains($0.id) }
        let given = Set(movingTabs.map(\.id))
        movingTabs += sourceTabs.filter { ids.contains($0.id) && !given.contains($0.id) }
        let sourceNodes = treeNodes(in: source)
        let oldIndex = sourceTabs.firstIndex { $0 === first } ?? 0
        let selectedIndex = sourceTabs.firstIndex { selectedTab === $0 } ?? oldIndex
        let wasSelected = movingTabs.contains { panes(of: $0).contains { selectedTab === $0 } }
        // A child left behind moves out from under the parent that is going, to the nearest tab above it that stays.
        for node in sourceNodes where !ids.contains(node.id) {
            var parent = node.parent
            var seen: Set<UUID> = []
            while let id = parent, ids.contains(id), seen.insert(id).inserted {
                parent = sourceNodes.first { $0.id == id }?.parent
            }
            tab(with: node.id)?.parentID = parent
        }
        // A split with a page left behind ends; a split wholly in the run keeps its shape.
        splits.removeAll { pair in
            pair.ids.contains(where: ids.contains) && !pair.ids.allSatisfy(ids.contains)
        }
        tabsBySpace[source] = sourceTabs.filter { !ids.contains($0.id) }
        for tab in movingTabs {
            tab.setSpace(spaceID)
            for (space, selected) in selectedBySpace where selected == tab.id && space != spaceID { selectedBySpace[space] = nil }
            tab.parentID = TabTree.nearestMovingAncestor(of: tab.id, in: ids, nodes: sourceNodes)
            tab.groupID = group
        }
        var target = tabsBySpace[spaceID] ?? []
        target.insert(contentsOf: movingTabs, at: min(max(index, 0), target.count))
        tabsBySpace[spaceID] = target
        structureChanged()
        if wasSelected {
            chooseNext(at: selectedIndex, in: sourceTabs) { [self] index in
                selectAfterClosing(Tab(url: nil, spaceID: currentSpaceID), index: index)
            }
        }
    }

    /// Picked tabs move together among the tabs of one space: they land as one block in the order they show, the
    /// dragged one at `index` and `parent`, and the picked tabs keep the parents they have among themselves. A tab
    /// under a picked one that isn't picked stays where it was, one level up. One picked tab whose run is not picked
    /// moves alone the same way.
    func movePickedTabs(_ picked: [Tab], around dragged: Tab, to index: Int, parent: UUID?, group: UUID?) {
        guard dragged.bookmarkID == nil else { return }
        let space = dragged.spaceID
        let ids = picked.filter { $0.spaceID == space && self.tab(with: $0.id) === $0 }.map(\.id)
        let block = Set(ids)
        let nodes = treeNodes(in: space)
        guard !block.isEmpty, nodes.contains(where: { $0.id == dragged.id }) else { return }
        let parents = Dictionary(nodes.compactMap { node in node.parent.map { (node.id, $0) } },
                                 uniquingKeysWith: { first, _ in first })
        let moving = nodes.filter { block.contains($0.id) }
        var rest = nodes.filter { !block.contains($0.id) }
        // The tabs left behind move up past every picked tab above them, and keep their places.
        for i in rest.indices {
            var up = rest[i].parent
            var seen: Set<UUID> = []
            while let id = up, block.contains(id), seen.insert(id).inserted { up = parents[id] ?? nil }
            rest[i].parent = up
        }
        // `index` is where the dragged tab lands in the list without the picked tabs; the block starts above it.
        let offset = moving.firstIndex { $0.id == dragged.id } ?? 0
        let at = min(max(index - offset, 0), rest.count)
        let anchor = TabTree.parent(at: at, preferring: parent, in: rest)
        let placed = moving.map { node -> TabTree.Node in
            if node.id == dragged.id { return TabTree.Node(id: node.id, parent: anchor) }
            // Under the nearest picked tab above it: a picked tab whose parent stays behind is not left at the top.
            let above = TabTree.nearestMovingAncestor(of: node.id, in: block, nodes: nodes)
            return TabTree.Node(id: node.id, parent: above)
        }
        var result = rest
        result.insert(contentsOf: placed, at: at)
        applyTree(TabTree.repaired(result), in: space)
        for id in ids { tab(with: id)?.groupID = group }
        structureChanged()
    }

    // MARK: Duplicates

    static func normalize(_ url: URL) -> String {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return url.absoluteString }
        components.fragment = nil
        components.scheme = components.scheme?.lowercased() == "http" ? "https" : components.scheme?.lowercased()
        if let host = components.host?.lowercased() { components.host = host.withoutWWW }
        var path = components.path
        while path.hasSuffix("/") { path.removeLast() }
        components.path = path
        return components.string ?? url.absoluteString
    }

    /// The address a pinned page or favorite is matched by: as `normalize`, with its #fragment, since two pins can
    /// differ only there (a web app's views).
    static func pinnedKey(_ url: URL) -> String {
        let fragment = URLComponents(url: url, resolvingAgainstBaseURL: false)?.fragment
        return normalize(url) + (fragment.map { "#" + $0 } ?? "")
    }

    /// An open tab (or live bookmark) already showing this address in the profile you're in, preferring the
    /// current space. The same address open in another profile is another page: other sign-ins, other extensions.
    /// `atPart`: for a link, only a tab at the part of the page it goes to (`isAtPart`).
    func existingTab(for url: URL, atPart: Bool = false) -> Tab? {
        let key = Self.normalize(url)
        let candidates = navigableTabs + allTabs
        if addressKeys.count > 2 * candidates.count + 50 { addressKeys.removeAll() }
        return candidates.first { tab in
            addressKey(of: tab) == key && (isPrivate || tab.homeProfile === profile) && (!atPart || Self.isAtPart(of: url, tab.url))
        }
    }

    /// Whether `page`, open at the address of `url`, is at the #part `url` names (a section, a web app's view). With
    /// none named, any part is.
    static func isAtPart(of url: URL, _ page: URL?) -> Bool {
        guard url.fragment()?.isEmpty == false else { return true }
        return page.map(pinnedKey) == pinnedKey(url)
    }

    /// Each tab's `normalize`d address with the address it was made from: the command bar asks about every open tab
    /// on each key, and parsing them all again each time was slow.
    private var addressKeys: [UUID: (url: URL, key: String)] = [:]

    private func addressKey(of tab: Tab) -> String? {
        guard let url = tab.url else { return nil }
        if let kept = addressKeys[tab.id], kept.url == url { return kept.key }
        let key = Self.normalize(url)
        addressKeys[tab.id] = (url, key)
        return key
    }

    // MARK: Split view

    /// Pages side by side: a split of two, or a tile group of up to four (#160, see `TileShape`). The first two are
    /// `left` and `right` (top and bottom, stacked), as a split always had them, so a session saved with a group
    /// opens in an older Zigzag as a split of its first two pages.
    nonisolated struct SplitPair: Codable, Equatable, Sendable {
        var left: UUID
        var right: UUID
        /// Share of the width (or height, when vertical) the first pane gets. In a group of more, the share of the
        /// width left of the line between the columns.
        var ratio: Double = 0.5
        /// Stacked top and bottom instead of side by side.
        var vertical = false
        /// A tile group's third and fourth pages.
        var more: [UUID] = []
        /// Where each page of a group of more than two sits, in `ids` order; nil for two, whose halves `vertical` says.
        var regions: [TileRegion]? = nil
        /// The other line's share: in a group of more, of the height above the line between the rows; with two,
        /// kept for when a third comes.
        var otherRatio: Double = 0.5
        /// A group's own lines (#316): the line between the columns in the top row and in the bottom, then the line
        /// between the rows in the left column and in the right. Nil for two, whose one line each `ratio` and
        /// `vertical` say, and for a group saved before its rows had lines of their own.
        var shares: [Double]? = nil

        init(left: UUID, right: UUID) {
            self.left = left
            self.right = right
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            left = try c.decode(UUID.self, forKey: .left)
            right = try c.decode(UUID.self, forKey: .right)
            ratio = try c.decodeIfPresent(Double.self, forKey: .ratio) ?? 0.5
            vertical = try c.decodeIfPresent(Bool.self, forKey: .vertical) ?? false
            otherRatio = (try? c.decodeIfPresent(Double.self, forKey: .otherRatio)) ?? 0.5
            // A group whose pages or places don't add up opens as the split of its first two.
            let more = ((try? c.decodeIfPresent([UUID].self, forKey: .more)) ?? nil) ?? []
            let regions = (try? c.decodeIfPresent([TileRegion].self, forKey: .regions)) ?? nil
            if !more.isEmpty, let regions, regions.count == more.count + 2, TileShape.isValid(regions),
               Set([left, right] + more).count == more.count + 2 {
                self.more = more
                self.regions = regions
                shares = ((try? c.decodeIfPresent([Double].self, forKey: .shares)) ?? nil).flatMap { $0.count == 4 ? $0 : nil }
            }
        }

        private enum CodingKeys: String, CodingKey {
            case left, right, ratio, vertical, more, regions, otherRatio, shares
        }
    }

    /// Splits and tile groups, stored as list rows so sharing windows see them too.
    private(set) var splits: [SplitPair] {
        get { store.splits }
        _modify { yield &store.splits }
    }

    /// The split the tab is in: in its own space, or for a favorite, in the one you're in.
    func split(for tab: Tab) -> SplitPair? { split(for: tab, in: tab.isFavorite ? currentSpaceID : tab.spaceID) }

    /// The same in `space`: a favorite beside a tab is alone in every space but the tab's.
    func split(for tab: Tab, in space: UUID) -> SplitPair? {
        splits.first { pair in
            guard pair.contains(tab.id) else { return false }
            let pages = pair.ids.compactMap { self.tab(with: $0) }
            return !pages.contains(where: \.isFavorite) || pages.allSatisfy { $0.isFavorite || $0.spaceID == space }
        }
    }

    /// The other page of a split of two. Nil in a tile group of more, whose pages are `partners(of:)`: what goes for
    /// a pair (pinning both, a pinned page beside a tab) doesn't for those.
    func partner(of tab: Tab) -> Tab? {
        guard let pair = split(for: tab), !pair.isGroup else { return nil }
        return self.tab(with: pair.left == tab.id ? pair.right : pair.left)
    }

    /// The other pages on screen with this one: a split's other half, or the rest of a tile group, in order.
    func partners(of tab: Tab) -> [Tab] {
        guard let pair = split(for: tab) else { return [] }
        return pair.ids.filter { $0 != tab.id }.compactMap { self.tab(with: $0) }
    }

    /// The pages that ride in a tab's row: the other tabs of its split. A kept page beside it has a row or tile of
    /// its own.
    func rowMates(of tab: Tab) -> [Tab] { partners(of: tab).filter { $0.bookmarkID == nil } }

    /// This page and the ones beside it, in the group's order; only this one when it's alone.
    func panes(of tab: Tab) -> [Tab] {
        guard let pair = split(for: tab) else { return [tab] }
        let panes = pair.ids.compactMap { self.tab(with: $0) }
        return panes.contains { $0 === tab } ? panes : [tab]
    }

    /// A page wherever it sits in the sidebar, by what it is: a tab, or a kept page (pinned, in a folder or a favorite),
    /// as a row or a tile. Its split or tile group goes by any of its pages.
    enum RowPage: Equatable {
        case tab(UUID)
        case pinned(UUID)

        var id: UUID {
            switch self {
            case .tab(let id), .pinned(let id): id
            }
        }

        /// Its row in the sidebar's list.
        var sidebarItem: SidebarItem {
            switch self {
            case .tab(let id): .tab(id)
            case .pinned(let id): .bookmark(id)
            }
        }

        var isTab: Bool {
            if case .tab = self { true } else { false }
        }
    }

    /// Where an item is kept. Every place is listed here once: a new one has to be handled wherever this is switched.
    enum ItemPlace: Hashable, CaseIterable {
        case tabs, pinned, folder, favorites
    }

    /// Where a moved item lands in the place it goes to. Nothing set: that place's end (the tabs' top), in the space
    /// the item is in.
    struct ItemLanding {
        var space: UUID?
        /// Its place among the tabs, the pinned pages or the favorites' tiles; with `asTile`, a slot among the pinned
        /// tiles.
        var index: Int?
        /// Pinned in no folder: it lands as a tile.
        var asTile = false
        /// Among the tabs: the tab it goes under and the group it joins.
        var nesting: Nesting = .fit
        var grouping: Grouping = .fit
        /// The pinned gap the list resolved, with the rows on either side of it.
        var gap: SidebarDrop?
        /// A tab comes alone, out of its group of tabs.
        var alone = false
    }

    /// What an item can be asked to do. Its menu lists exactly these, and `abilities(of:among:)` alone decides them.
    enum ItemAbility: Hashable {
        /// A kept page that wandered off its address: back to it, keep where it is now, or let that page go as a tab.
        case goBack, keepCurrent, detach
        case leaveSplit, separate, mute, giveToAIApps
        /// A live folder's page: read or unread.
        case markRead
        case reload, suspend, suspendOthers, duplicate, copyLink
        case move(ItemPlace), bookmark, group, pickedToTabs, moveToSpace
        case openInSplit, moveToWindow, openInMini, showAsTile
        case rename, changeIcon
        /// Closing: this page, every page of its split, the tabs under it, every other tab, and taking it out of
        /// where it's kept.
        case close, closeAll, closeBelow, closeOthers, remove
        /// Deleting the item outright, with one undo, without leaving a tab behind.
        case delete
    }

    /// How much moves when an item does: its page, its split or tile group, or its group of tabs or pinned group.
    enum ItemWhole { case page, split, group }

    /// Where the page is kept; nil if it's gone.
    func place(of page: RowPage) -> ItemPlace? {
        switch resolved(page) {
        case .tab(let id): return tab(with: id) == nil ? nil : .tabs
        case .pinned(let id):
            guard Library.shared.bookmark(id) != nil else { return nil }
            if Library.shared.isFavorite(id) { return .favorites }
            return Library.shared.folderID(containing: id) == nil ? .pinned : .folder
        }
    }

    /// The page's loaded tab: a tab is its own; a kept page has one once it's opened.
    func liveTab(of page: RowPage) -> Tab? {
        switch resolved(page) {
        case .tab(let id): tab(with: id)
        case .pinned(let id): bookmarkTabs[id]
        }
    }

    /// The space the page is kept in. A favorite is every space's of its profile: the one you're in, or that
    /// profile's first.
    func space(of page: RowPage) -> UUID? {
        switch resolved(page) {
        case .tab(let id): return tab(with: id)?.spaceID
        case .pinned(let id):
            guard Library.shared.isFavorite(id) else { return Library.shared.spaceID(ofBookmark: id) }
            let profile = Library.shared.profileID(ofFavorite: id)
            return Library.shared.profileID(ofSpace: currentSpaceID) == profile ? currentSpaceID : Library.shared.spaces(in: profile).first?.id
        }
    }

    /// The loaded pages that move with the item: its split's, and a tab's group of tabs unless it comes `alone`.
    /// `asTab`: a kept page that's to be a tab.
    func loadedPages(of page: RowPage, alone: Bool = false, asTab: Bool = false) -> [Tab] {
        switch resolved(page) {
        case .tab(let id):
            guard let tab = tab(with: id) else { return [] }
            let tabs = !alone && pinsGroup(tab) ? tab.groupID.map(tabs(inGroup:)) ?? [tab] : [tab]
            return tabs.flatMap(panes(of:))
        case .pinned(let id):
            return loadedKept(Library.shared.pinnedSplit(containing: id)?.ids ?? [id], asTab: asTab)
        }
    }

    /// These kept pages' loaded ones that move with them, in this window and every other: a pinned page goes to another
    /// space in all of them. A favorite made a tab (`asTab`) leaves the other windows' pages where they are.
    func loadedKept(_ ids: [UUID], asTab: Bool = false) -> [Tab] {
        let managers = asTab && ids.allSatisfy(Library.shared.isFavorite) ? [self] : [self] + WindowManager.shared.controllers.map(\.tabManager)
        var seen = Set<UUID>()
        return ids.flatMap { id in managers.compactMap { $0.bookmarkTab(for: id) } }.filter { $0.webView != nil && seen.insert($0.id).inserted }
    }

    /// The page's address and name: a tab's as it shows now, a kept page's as it's kept.
    func address(of page: RowPage) -> (url: URL, title: String)? {
        switch resolved(page) {
        case .tab(let id): tab(with: id).flatMap { tab in tab.url.map { ($0, tab.displayTitle) } }
        case .pinned(let id): Library.shared.bookmark(id).map { ($0.url, $0.title) }
        }
    }

    /// What goes with the page when it's pinned or unpinned.
    func whole(of page: RowPage) -> ItemWhole {
        switch resolved(page) {
        case .tab(let id):
            guard let tab = tab(with: id) else { return .page }
            return pinsGroup(tab) ? .group : pinsSplit(tab) ? .split : .page
        case .pinned(let id):
            return Library.shared.pinnedGroup(containing: id) != nil ? .group : Library.shared.pinnedSplit(containing: id) != nil ? .split : .page
        }
    }

    /// The loaded pages of the item's split or tile group; none if it's a page alone.
    func splitPages(of page: RowPage) -> [Tab] {
        switch resolved(page) {
        case .tab(let id):
            let panes = tab(with: id).map(panes(of:)) ?? []
            return panes.count > 1 ? panes : []
        case .pinned(let id):
            return Library.shared.pinnedSplit(containing: id)?.ids.compactMap { bookmarkTabs[$0] } ?? []
        }
    }

    /// The tabs under a tab's row in its space; its split's other pages are part of the row.
    func tabsBelow(_ tab: Tab) -> [Tab] {
        let tabs = tabs(in: tab.spaceID), panes = panes(of: tab)
        guard let last = tabs.lastIndex(where: { page in panes.contains { $0 === page } }) else { return [] }
        return Array(tabs.dropFirst(last + 1))
    }

    /// Every tab of the space but this one and its split's other pages.
    func otherTabs(than tab: Tab) -> [Tab] {
        let panes = panes(of: tab)
        guard tabs(in: tab.spaceID).contains(where: { $0 === tab }) else { return [] }
        return tabs(in: tab.spaceID).filter { page in !panes.contains { $0 === page } }
    }

    /// Whether a tab's page can go into Zigzag Mini: Open in Zigzag Mini in its menu, and a tab ⌥-dragged out of the
    /// windows.
    func canOpenInMini(_ tab: Tab) -> Bool {
        !tab.isClosed && MiniWindowController.canTake(tab.shownURL, isPinned: tab.bookmarkID != nil, isPrivate: isPrivate)
    }

    /// What the page can do where it is, the same wherever that is (`picked`: the rows picked with it). What differs
    /// by place is listed here and nowhere else: the places it can move to, by where it already sits; groups are the
    /// tabs' and folders and tiles Pinned's; a tab closes and leaves for another window, a kept page unloads and can
    /// be removed; and a favorite has no space to move to. A private window changes nothing kept.
    func abilities(of page: RowPage, among picked: [SidebarItem] = []) -> Set<ItemAbility> {
        var can = placeAbilities(of: page, among: picked)
        // A live folder's page belongs to its feed: it's read or unread and a copy can go to Favorites, but it isn't
        // renamed, filed, moved or removed.
        if isFeeds(resolved(page)), !can.isEmpty {
            can.subtract([.keepCurrent, .rename, .changeIcon, .remove, .delete, .showAsTile, .moveToSpace, .pickedToTabs,
                          .move(.tabs), .move(.pinned), .move(.folder)])
            can.insert(.markRead)
        }
        return can
    }

    private func placeAbilities(of page: RowPage, among picked: [SidebarItem]) -> Set<ItemAbility> {
        let page = resolved(page)
        guard let place = place(of: page) else { return [] }
        var can: Set<ItemAbility> = []
        let live = liveTab(of: page)
        let url = address(of: page)?.url
        let kept = Library.shared.pinnedSplit(containing: page.id)
        let pages = kept?.ids.count ?? live.flatMap { split(for: $0)?.count } ?? 1
        // A private window leaves what's kept as it is: its name, its icon, its address and its place.
        let changes = place == .tabs || !isPrivate

        if isAway(page.id) {
            can.formUnion([.goBack, .detach])
            if changes { can.insert(.keepCurrent) }
        }
        if pages > 1 { can.insert(.separate) }
        if pages > 2, changes { can.insert(.leaveSplit) }

        if let live {
            can.formUnion([.mute, .duplicate, .close])
            if live.url != nil { can.insert(.reload) }
            if maySuspend(live) { can.insert(.suspend) }
            if canSuspendOthers(than: live) { can.insert(.suspendOthers) }
            // Only tabs you give them (#607): given here, or taken back.
            if AgentControl.shared.isGiven(live.id) || (AIAppsSetting.isGivenOnly && AgentControl.canGive(live, isPrivate: isPrivate)) { can.insert(.giveToAIApps) }
            if canOpenInMini(live) { can.insert(.openInMini) }
        }
        if url != nil { can.insert(.copyLink) }
        if !isPrivate, BookmarkAddress.bookmarked(url) != nil { can.insert(.bookmark) }
        if changes { can.formUnion([.rename, .changeIcon]) }
        if place == .tabs {
            if !splitPages(of: page).isEmpty { can.insert(.closeAll) }
            can.insert(.delete)
        } else {
            // A kept split or group offers one Unload item for every open page it stands for.
            let ids = Library.shared.pinnedSplit(containing: page.id)?.ids
                ?? Library.shared.pinnedGroup(containing: page.id)?.bookmarkIDs ?? [page.id]
            if ids.contains(where: { bookmarkTab(for: $0) != nil }) { can.insert(.close) }
        }

        if let current = selectedTab, beside(page, current, growing: false) != nil { can.insert(.openInSplit) }

        let manySpaces = Library.shared.yourSpaces.count > 1
        switch place {
        case .tabs:
            can.insert(.group)
            if let live {
                if !tabsBelow(live).isEmpty { can.insert(.closeBelow) }
                if !otherTabs(than: live).isEmpty { can.insert(.closeOthers) }
            }
            if manySpaces { can.insert(.moveToSpace) }
            // Kept pages are shared by every window; a tab is one window's and can go to another.
            if !isPrivate { can.insert(.moveToWindow) }
        case .pinned, .folder:
            if manySpaces, !isPrivate { can.insert(.moveToSpace) }
        case .favorites:
            // The one difference between places: a single favorite belongs to every space of its profile, so it has
            // no space to move to. A picked set can move to another profile's space, and its Favorites with it.
            if picked.count > 1, manySpaces, !isPrivate { can.insert(.moveToSpace) }
            break
        }
        guard !isPrivate else { return can }
        switch place {
        case .tabs: can.formUnion([.move(.pinned), .move(.favorites)])
        case .pinned:
            can.formUnion([.move(.tabs), .move(.favorites), .move(.folder), .remove, .delete])
            // A page in a folder is always a row (#670).
            if Library.shared.spaceID(ofBookmark: page.id) != nil { can.insert(.showAsTile) }
        case .folder: can.formUnion([.move(.tabs), .move(.favorites), .move(.folder), .move(.pinned), .remove, .delete])
        case .favorites: can.formUnion([.move(.tabs), .move(.pinned), .remove, .delete])
        }
        if picked.count > 1, picked.contains(where: { item in
            switch item {
            case .bookmark, .folder: true
            default: false
            }
        }) {
            can.insert(.pickedToTabs)
            // The picked set moves to Tabs as one; a single page's Move to Tabs is not offered beside it.
            can.remove(.move(.tabs))
        }
        return can
    }

    /// What a page let go on another does: the two side by side, it joins the split or group there, or the two are
    /// only shown together.
    enum MiddleDrop: Equatable {
        case pair(onRight: Bool, stacked: Bool = false)
        case grow(TileDrop.Kind)
        /// On screen only, nothing kept changes: a tab and a kept page side by side, or one page in the other's place
        /// in that pair.
        case shown(TileDrop.Kind)
    }

    /// Where on the target a page is let go: a half of its row or tile, or a place on the page area (`TileDrop`).
    enum DropSpot: Equatable {
        case half(onRight: Bool)
        case area(TileDrop.Kind)
    }

    /// How a page comes beside the one you're on (Open in Split View, New Split View).
    enum Beside: Equatable {
        /// The two side by side, ending the split the page you're on was in.
        case pair
        /// Into the split there, or beside a kept page as a drop on its row puts it.
        case join(MiddleDrop)
    }

    /// A kept page's live tab is named by its kept page.
    func resolved(_ page: RowPage) -> RowPage {
        if case .tab(let id) = page, let kept = tab(with: id)?.bookmarkID { return .pinned(kept) }
        return page
    }

    /// Whether the page is in no split, on screen or where it's kept.
    private func standsAlone(_ page: RowPage) -> Bool {
        switch page {
        case .tab(let id): return tab(with: id).map { split(for: $0) == nil } ?? false
        case .pinned(let id):
            guard Library.shared.bookmark(id) != nil, Library.shared.pinnedSplit(containing: id) == nil else { return false }
            return bookmarkTabs[id].map { split(for: $0) == nil } ?? true
        }
    }

    /// Whether the page comes alone to a drop: in no split, and a tab with an address.
    private func comesAlone(_ page: RowPage) -> Bool {
        if case .tab(let id) = page, tab(with: id)?.url == nil { return false }
        return standsAlone(page)
    }

    /// A page of a live folder belongs to its feed: it joins nothing kept and nothing joins it.
    private func isFeeds(_ page: RowPage) -> Bool {
        if case .pinned(let id) = page { Library.shared.isLivePage(id) } else { false }
    }

    func middleDrop(_ page: RowPage, onto target: RowPage, onRight: Bool) -> MiddleDrop? {
        middleDrop(page, onto: target, at: .half(onRight: onRight))
    }

    /// The pages of the split or group `page` is in, where it's kept and on screen.
    private func mates(of page: RowPage) -> [RowPage] {
        var mates: [RowPage] = []
        if case .pinned(let id) = page { mates += Library.shared.pinnedSplit(containing: id)?.ids.map { .pinned($0) } ?? [] }
        if let live = liveTab(of: page) { mates += panes(of: live).map { resolved(.tab($0.id)) } }
        return mates
    }

    /// Whether the page, pulled out of its split, comes alone to a drop on `target`: a page of another item.
    private func leavesAlone(_ page: RowPage, for target: RowPage) -> Bool {
        if case .tab(let id) = page, tab(with: id)?.url == nil { return false }
        return place(of: page) != nil && !mates(of: page).contains(target)
    }

    /// Whether the page is one of those on screen, alone or in the split you're in.
    func isOnScreen(_ page: RowPage) -> Bool {
        guard let live = liveTab(of: page), let selectedTab else { return false }
        return panes(of: selectedTab).contains { $0 === live }
    }

    /// One page out of its split or group, on screen and where it's kept, as Remove from Split View takes it: the
    /// rest close up around its place, a split of two ends, and the page stays where it's kept, on its own. The page
    /// that took its room on screen is returned.
    @discardableResult
    func leaveSplit(_ page: RowPage) -> Tab? {
        switch resolved(page) {
        case .tab(let id): return tab(with: id).flatMap { leaveGroup($0) }
        case .pinned(let id):
            if Library.shared.pinnedSplit(containing: id) != nil { return leavePinnedGroup(id) }
            // Beside a tab on screen only: that pair ends.
            return bookmarkTabs[id].flatMap { leaveGroup($0) }
        }
    }

    /// The one rule for a page let go on another, wherever each is kept. The page comes alone: a tab with an address,
    /// or a kept page, in no split.
    /// On the middle of a row or tile (`.half`): onto a page alone the two make a split; onto a split or group it
    /// joins, up to four. The result is kept where the target is: among the tabs, pinned in its space and folder, or
    /// in the favorites.
    /// On the page area (`.area`), beside what's on screen: the same, but for the one pair that isn't kept. A tab and
    /// a kept page, each alone, are only shown side by side: the kept page stays kept as it was and the tab a tab.
    /// That pair takes no third page; a page of its own kind takes one's place.
    /// `leaving`: the page is being pulled out of its split, and comes as it will be once out.
    /// Nil: nothing to offer.
    func middleDrop(_ page: RowPage, onto target: RowPage, at spot: DropSpot, leaving: Bool = false) -> MiddleDrop? {
        let page = resolved(page), target = resolved(target)
        guard page != target, leaving ? leavesAlone(page, for: target) : comesAlone(page) else { return nil }
        let live = liveTab(of: target)
        let shown = live.flatMap { split(for: $0) }
        let panes = shown?.ids.compactMap { self.tab(with: $0) } ?? []
        guard panes.count == shown?.count ?? 0 else { return nil }
        let kept: PinnedSplit?
        switch target {
        case .tab:
            guard let live, live.url != nil || shown != nil else { return nil }
            kept = nil
        case .pinned(let id):
            guard Library.shared.bookmark(id) != nil else { return nil }
            kept = Library.shared.pinnedSplit(containing: id)
        }
        let ofTabs = shown != nil && panes.allSatisfy { $0.bookmarkID == nil && $0.spaceID == panes[0].spaceID }
        // What changes something kept: kept pages are shared by every window, so a private one leaves them, and a
        // feed's pages are its own.
        var keeps: Bool { !isFeeds(page) && !isFeeds(target) && (!isPrivate || page.isTab && target.isTab) }
        switch spot {
        case .half(let onRight):
            guard keeps else { return nil }
            if let kept { return TileShape.joining(kept.shape.regions, onRight: onRight).map(MiddleDrop.grow) }
            guard let shown else { return .pair(onRight: onRight) }
            // Shown beside a tab, a kept page's row already carries that pair.
            return ofTabs ? TileShape.joining(shown.shape.regions, onRight: onRight).map(MiddleDrop.grow) : nil
        case .area(let kind):
            guard let shown else {
                guard kept == nil, case .place(let region, let placed) = kind, placed.count == 1, region.isHalf else { return nil }
                if page.isTab != target.isTab { return .shown(kind) }
                return keeps ? .pair(onRight: region == .right || region == .bottom, stacked: !region.isColumn) : nil
            }
            let whole = kept.map { $0.ids == panes.compactMap(\.bookmarkID) && $0.shape.regions == shown.shape.regions } ?? false
            if whole || ofTabs {
                // Kept pages aren't shown among a split of tabs.
                guard keeps, whole || page.isTab else { return nil }
                switch kind {
                case .place(_, let placed): return placed.count == shown.count && shown.count < TileShape.maxPanes ? .grow(kind) : nil
                case .replace(let index): return shown.ids.indices.contains(index) ? .grow(kind) : nil
                }
            }
            // The pair on screen only: one of its own kind takes a page's place.
            guard shown.count == 2, kept == nil, panes.filter({ $0.bookmarkID == nil }).count == 1,
                  case .replace(let index) = kind, panes.indices.contains(index),
                  page.isTab == (panes[index].bookmarkID == nil) else { return nil }
            return .shown(kind)
        }
    }

    /// How `page` comes beside `current`, the page you're on. A tab beside a tab pairs with it, or (`growing`, New
    /// Split View) joins the split of tabs it's in. A tab and a kept page, each alone, are the pair on screen only.
    /// Anything else joins as a drop on the current page's row does, kept where that page is.
    func beside(_ page: RowPage, _ current: Tab, growing: Bool) -> Beside? {
        let page = resolved(page), here = resolved(.tab(current.id))
        guard page != here, standsAlone(page) else { return nil }
        if page.isTab, here.isTab {
            if growing, split(for: current) != nil, let drop = middleDrop(page, onto: here, onRight: true) { return .join(drop) }
            return .pair
        }
        if page.isTab != here.isTab, Library.shared.pinnedSplit(containing: here.id) == nil {
            // A pinned page stays in its space.
            if !page.isTab, !Library.shared.isFavorite(page.id), Library.shared.spaceID(ofBookmark: page.id) != current.spaceID { return nil }
            return .pair
        }
        return middleDrop(page, onto: here, onRight: true).map(Beside.join)
    }

    /// Whether a new page can come beside `current` (New Split View): a page with an address; in a kept split, while
    /// it has room.
    func takesNewSplit(_ current: Tab) -> Bool {
        guard current.url != nil else { return false }
        guard case .pinned(let id) = resolved(.tab(current.id)), let kept = Library.shared.pinnedSplit(containing: id) else { return true }
        return !isPrivate && !Library.shared.isLivePage(id) && TileShape.joining(kept.shape.regions, onRight: true) != nil
    }

    /// The split on screen once a new page has come beside `current` (New Split View), `page` standing for it: in the
    /// split of tabs or the kept split there while it has room, else the two side by side, as `beside` has it.
    func newSplit(beside current: Tab, holding page: UUID) -> SplitPair {
        let pair = SplitPair(left: current.id, right: page)
        guard let shown = split(for: current), let place = TileShape.joining(shown.shape.regions, onRight: true) else { return pair }
        let isKept = current.bookmarkID.flatMap { Library.shared.pinnedSplit(containing: $0) } != nil
        guard isKept || panes(of: current).allSatisfy({ $0.bookmarkID == nil && $0.spaceID == current.spaceID }) else { return pair }
        return shown.adding(page, place) ?? pair
    }

    func dropOnMiddle(_ page: RowPage, onto target: RowPage, onRight: Bool) {
        dropOnMiddle(page, onto: target, at: .half(onRight: onRight))
    }

    /// Does what `middleDrop` offers. A page that joins tabs becomes a tab beside the target; one that joins a kept
    /// page is kept there with it, and the whole split opens side by side. `aside`: where the kept page it takes the
    /// place of goes, before its split's pages in the list (true) or after.
    func dropOnMiddle(_ page: RowPage, onto target: RowPage, at spot: DropSpot, aside before: Bool = false) {
        let page = resolved(page), target = resolved(target)
        guard let drop = middleDrop(page, onto: target, at: spot) else { return }
        if case .shown(let kind) = drop {
            guard let other = liveTab(of: target) else { return }
            let tab: Tab? = switch page {
            case .tab(let id): self.tab(with: id)
            case .pinned(let id): Library.shared.bookmark(id).map { liveTab(for: $0) }
            }
            if let tab { show(tab, beside: other, kind) }
            return
        }
        switch target {
        case .tab(let targetID):
            guard let other = self.tab(with: targetID) else { return }
            let tab: Tab?
            switch page {
            case .tab(let id): tab = self.tab(with: id)
            case .pinned(let id):
                // Into the tab's space first, so the two end up side by side where the tab is.
                if !Library.shared.isFavorite(id), Library.shared.spaceID(ofBookmark: id) != other.spaceID {
                    Library.shared.moveBookmark(id, to: Int.max, in: other.spaceID)
                }
                let index = tabs(in: other.spaceID).firstIndex { $0 === other }.map { $0 + 1 }
                tab = unbookmark(id, toIndex: index, in: other.spaceID)
            }
            guard let tab else { return }
            switch drop {
            case .pair(let onRight, let stacked): makeSplit(other, with: tab, otherOnRight: onRight, vertical: stacked)
            case .grow(let kind), .shown(let kind): show(tab, beside: other, kind)
            }
        case .pinned(let targetID):
            let space = Library.shared.isFavorite(targetID) ? nil : Library.shared.spaceID(ofBookmark: targetID)
            let mark: Bookmark?
            switch page {
            case .tab(let id): mark = self.tab(with: id).flatMap { keepInPlace($0, in: space) }
            case .pinned(let id):
                mark = Library.shared.bookmark(id)
                if let live = bookmarkTabs[id] {
                    live.isFavorite = space == nil
                    if let space { live.setSpace(space) }
                }
            }
            guard let mark else { return }
            Library.shared.joinKept(mark, onto: targetID, drop, aside: before)
            if let page = Library.shared.bookmark(mark.id) { openBookmark(page) }
        }
    }

    /// `tab` into the group of tabs on screen with `current`, where `drop` puts it (`TileDrop`): beside a page alone,
    /// the two make a split. A page it takes the place of goes back to being a tab of its own, where it is in the list.
    func tile(_ tab: Tab, beside current: Tab, _ drop: TileDrop.Kind) {
        dropOnMiddle(.tab(tab.id), onto: .tab(current.id), at: .area(drop))
    }

    /// Puts `tab` on screen with `current` where `drop` says, as it is: into the split there, or the two as a pair.
    private func show(_ tab: Tab, beside current: Tab, _ drop: TileDrop.Kind) {
        guard split(for: current) != nil, let index = splits.firstIndex(where: { $0.contains(current.id) }) else {
            guard let pair = SplitPair.pair(current.id, tab.id, drop) else { return }
            makeSplit(current, with: tab, otherOnRight: pair.right == tab.id, vertical: pair.vertical)
            return
        }
        guard let grown = splits[index].adding(tab.id, drop) else { return }
        if tab.spaceID != current.spaceID {
            if tab.bookmarkID == nil {
                removeFromList(tab)
                tabsBySpace[current.spaceID, default: []].insert(tab, at: 0)
            }
            tab.setSpace(current.spaceID)
        }
        liftToTopLevel(tab)
        splits[index] = grown
        tab.ensureWebView()
        structureChanged()
        select(tab)
    }

    /// The drop that puts a page in `pane`'s own place in its split; nil when it's in none.
    func replacing(_ pane: Tab) -> TileDrop.Kind? {
        split(for: pane)?.ids.firstIndex(of: pane.id).map { .replace($0) }
    }

    /// The pages kept where `page` is, in the sidebar's order: the tabs of its space, the pinned pages of its space
    /// and folder, or its profile's favorites.
    private func neighbors(of page: RowPage) -> [RowPage] {
        switch page {
        case .tab(let id):
            guard let tab = tab(with: id) else { return [] }
            return tabs(in: tab.spaceID).map { .tab($0.id) }
        case .pinned(let id):
            if Library.shared.isFavorite(id) { return Library.shared.favorites(in: Library.shared.profileID(ofFavorite: id)).map { .pinned($0.id) } }
            guard let space = Library.shared.spaceID(ofBookmark: id) else { return [] }
            let folder = Library.shared.folderID(containing: id)
            return Library.shared.bookmarks(in: space).filter { Library.shared.folderID(containing: $0.id) == folder }.map { .pinned($0.id) }
        }
    }

    /// The page `offset` rows from `pane` where it's kept, wrapping, that can take its place in its split (#932): a
    /// tab's among the tabs, a kept page's among the pages kept with it. Nil if there's none.
    func paneStep(from pane: Tab, by offset: Int) -> RowPage? {
        let here = resolved(.tab(pane.id)), list = neighbors(of: here)
        guard offset != 0, let drop = replacing(pane), let start = list.firstIndex(of: here) else { return nil }
        for step in 1..<max(list.count, 1) {
            let page = list[((start + offset.signum() * step) % list.count + list.count) % list.count]
            if middleDrop(page, onto: here, at: .area(drop)) != nil { return page }
        }
        return nil
    }

    /// Takes one page out of its tile group, which closes up around the gap; out of a split of two, the split ends.
    /// The page that takes its room is returned (nil if none, or for a favorite alone in the space you're in).
    @discardableResult
    func leaveGroup(_ tab: Tab, notify: Bool = true) -> Tab? {
        guard let index = splits.firstIndex(where: { $0.contains(tab.id) }) else { return nil }
        // A group of three or four closes up around its place, pinned or not; a split of two ends.
        guard splits[index].isGroup else {
            let other = partner(of: tab)
            unsplit(tab, notify: notify)
            return other
        }
        let taker = closeUp(index, without: tab)
        if notify {
            structureChanged()
            selectionChanged()
        }
        return taker
    }

    /// Split `index` without `tab`, the rest closed up around its place (a split of two ends); the page that grew
    /// over its room is returned.
    private func closeUp(_ index: Int, without tab: Tab) -> Tab? {
        let pair = splits[index]
        guard let rest = pair.removing(tab.id) else {
            splits.remove(at: index)
            return pair.ids.first { $0 != tab.id }.flatMap { self.tab(with: $0) }
        }
        splits[index] = rest
        // The page that grew over its room: the one whose place now covers part of where it was.
        let gone = pair.shape.regions[pair.ids.firstIndex(of: tab.id) ?? 0].cells
        let shape = rest.shape
        let taker = rest.ids.indices.first { shape.regions[$0].cells & gone != 0 } ?? 0
        return self.tab(with: rest.ids[taker])
    }

    /// One pinned page out of its pinned split, as `leaveGroup` takes a tab out of a group of tabs: it stays pinned on
    /// its own, and the rest stay one pinned split, closed up around its place, on screen too; of two, the other is a
    /// pinned page on its own. The page that grew over its room on screen is returned.
    @discardableResult
    func leavePinnedGroup(_ bookmarkID: UUID) -> Tab? {
        guard Library.shared.pinnedSplit(containing: bookmarkID) != nil else { return nil }
        // On screen first, so the group there still matches its pinned one once the library changes.
        var taker: Tab?
        if let tab = bookmarkTabs[bookmarkID], let index = splits.firstIndex(where: { $0.contains(tab.id) }) {
            taker = closeUp(index, without: tab)
        }
        Library.shared.removeFromPinnedSplit(bookmarkID)
        structureChanged()
        selectionChanged()
        return taker
    }

    /// Two to four tabs of one space side by side as a tile group laid out as `shape`, ending any splits they were in
    /// (the debug bridge's way to make one; a drop builds one a page at a time).
    func makeGroup(_ tabs: [Tab], shape: TileShape) {
        guard tabs.count >= 2, tabs.allSatisfy({ $0.bookmarkID == nil && $0.spaceID == tabs[0].spaceID }),
              let pair = SplitPair(ids: tabs.map(\.id), shape: shape) else { return }
        tabs.forEach { unsplit($0, notify: false) }
        tabs.forEach { liftToTopLevel($0) }
        splits.append(pair)
        tabs.forEach { $0.ensureWebView() }
        structureChanged()
        select(tabs[tabs.count - 1])
    }

    /// Whether a tile group's pages may stay side by side: ordinary tabs of one space, or pages of one pinned or
    /// favorite group (some may be unloaded, the rest closed up).
    private func groupFits(_ pages: [Tab]) -> Bool {
        guard let first = pages.first else { return false }
        if pages.allSatisfy({ $0.bookmarkID == nil }) { return pages.allSatisfy { $0.spaceID == first.spaceID } }
        let marks = pages.compactMap(\.bookmarkID)
        guard marks.count == pages.count, let pinned = Library.shared.pinnedSplit(containing: marks[0]) else { return false }
        return Set(marks).count == marks.count && Set(marks).isSubset(of: pinned.ids)
    }

    /// What may be side by side on screen: tabs, the pages of one kept split, and the one pair that isn't kept, a tab
    /// beside a kept page that's in no kept split.
    func canSplit(_ tab: Tab, with other: Tab) -> Bool {
        guard tab !== other else { return false }
        switch (tab.bookmarkID, other.bookmarkID) {
        case (nil, nil): return true
        case let (a?, b?): return Library.shared.pinnedSplit(containing: a)?.contains(b) == true
        case let (kept?, nil), let (nil, kept?): return Library.shared.pinnedSplit(containing: kept) == nil
        }
    }

    /// Puts `other` beside `tab` (on the right or left, or below or above, stacked), ending any splits either was in.
    func makeSplit(_ tab: Tab, with other: Tab, otherOnRight: Bool = true, vertical: Bool = false) {
        // A pinned page stays in its space; a tab moves to join the other, and a favorite is in every space.
        guard canSplit(tab, with: other), other.spaceID == tab.spaceID || other.bookmarkID == nil || other.isFavorite else { return }
        unsplit(tab, notify: false)
        unsplit(other, notify: false)
        if other.spaceID != tab.spaceID {
            if other.bookmarkID == nil {
                removeFromList(other)
                tabsBySpace[tab.spaceID, default: []].insert(other, at: 0)
            }
            other.setSpace(tab.spaceID)
        }
        // A split is one row at the top level: tabs nested under either half move up a level, where they are, as
        // they do when their page is pinned or leaves for another space.
        liftToTopLevel(tab)
        liftToTopLevel(other)
        var pair = otherOnRight ? SplitPair(left: tab.id, right: other.id) : SplitPair(left: other.id, right: tab.id)
        pair.vertical = vertical
        splits.append(pair)
        Tutorial.complete("split")
        other.ensureWebView()
        structureChanged()
        select(other)
    }

    /// A tab a link opened in a split took its opener's pane; going back from it puts the opener back there. False if
    /// it wasn't in a split, or the opener can't be.
    @discardableResult
    func returnPane(of tab: Tab, to opener: Tab) -> Bool {
        guard split(for: tab) != nil, let index = splits.firstIndex(where: { $0.contains(tab.id) }),
              !splits.contains(where: { $0.contains(opener.id) }), canSplit(tab, with: opener), opener.spaceID == tab.spaceID else { return false }
        splits[index].replace(tab.id, with: opener.id)
        opener.ensureWebView()
        return true
    }

    /// Ends the split or tile group the tab is in: its pages each a tab of its own again.
    func unsplit(_ tab: Tab, notify: Bool = true) {
        let before = splits.count
        splits.removeAll { $0.contains(tab.id) }
        if notify, splits.count != before {
            structureChanged()
            selectionChanged()
        }
    }

    /// Takes one pane out of its split and shows the other on its own.
    func unsplit(_ tab: Tab, keep other: Tab) {
        unsplit(tab, notify: false)
        structureChanged()
        select(other)
    }

    /// A split of two only: a tile group's pages keep their places.
    func toggleSplitOrientation(for tab: Tab) {
        guard let index = splits.firstIndex(where: { $0.contains(tab.id) }), !splits[index].isGroup else { return }
        splits[index].vertical.toggle()
        rememberPinnedLayout(splits[index])
        selectionChanged()
    }

    /// The two pages trade places; each keeps the size it had.
    func swapSplit(for tab: Tab) {
        guard let index = splits.firstIndex(where: { $0.contains(tab.id) }), !splits[index].isGroup else { return }
        let pair = splits[index]
        splits[index].left = pair.right
        splits[index].right = pair.left
        splits[index].ratio = 1 - pair.ratio
        rememberPinnedLayout(splits[index])
        structureChanged()
        // The panes on screen trade places too, or clicks and find go to the page that was there.
        selectionChanged()
    }

    /// Where the lines between a tile group's pages are (shares of the width and height); a split of two takes the
    /// one it has.
    func setTileRatios(column: CGFloat, row: CGFloat, for tab: Tab) {
        guard let index = splits.firstIndex(where: { $0.contains(tab.id) }) else { return }
        splits[index].setRatios(column: min(max(column, 0.2), 0.8), row: min(max(row, 0.2), 0.8))
        rememberPinnedLayout(splits[index])
    }

    /// Where each of a tile group's lines between its pages is, as the page area's shares (#316): each row's line
    /// between the columns and each column's between the rows.
    func setTileShape(_ shape: TileShape, for tab: Tab) {
        guard let index = splits.firstIndex(where: { $0.contains(tab.id) }) else { return }
        splits[index].setLines(of: shape)
        rememberPinnedLayout(splits[index])
    }

    /// The group `old` laid out again as `new`, the same pages in other places (a pane dragged by its strip, and ⌘Z
    /// putting it back). False if that group isn't on screen as `old` left it.
    @discardableResult
    func rearrange(_ old: SplitPair, to new: SplitPair) -> Bool {
        let old = reopened(old), new = reopened(new)
        guard Set(old.ids) == Set(new.ids), let index = splits.firstIndex(where: { $0.ids == old.ids && $0.shape.regions == old.shape.regions }) else { return false }
        splits[index] = new
        rememberPinnedLayout(new)
        structureChanged()
        selectionChanged()
        return true
    }

    /// A pinned split or group keeps how it was last laid out, so it opens that way again.
    private func rememberPinnedLayout(_ pair: SplitPair) {
        let marks = pair.ids.compactMap { tab(with: $0)?.bookmarkID }
        guard marks.count == pair.count, let layout = PinnedSplit(marks, as: pair) else { return }
        Library.shared.setPinnedSplitLayout(layout)
    }

    /// Puts back a split exactly as it was (undo).
    func restoreSplit(_ pair: SplitPair) {
        let pages = pair.ids.compactMap { tab(with: $0) }
        guard pages.count == pair.count else { return }
        pages.forEach { unsplit($0, notify: false) }
        splits.append(pair)
        structureChanged()
        selectionChanged()
    }

    /// The splits and groups a session saved, those whose pages all came back and may still be side by side.
    func restoreSplits(_ pairs: [SplitPair]) {
        // Leave other sharing windows' splits alone (#162).
        var placed = Set(splits.flatMap(\.ids))
        splits += pairs.filter { pair in
            let pages = pair.ids.compactMap { tab(with: $0) }
            guard pages.count == pair.count, placed.isDisjoint(with: pair.ids) else { return false }
            let fits = pair.isGroup ? groupFits(pages) : canSplit(pages[0], with: pages[1])
            if fits { placed.formUnion(pair.ids) }
            return fits
        }
    }

    // MARK: Undo

    /// Where every tab of the window is: each space's list, which pinned page or favorite each live page belongs to,
    /// and which pages are side by side. ⌘Z puts it back exactly, with the library.
    /// A change ⌘Z took back is about to be made again: the tabs it had made, closed since, are no longer ones ⇧⌘T
    /// should bring back.
    func forgetUndone(from before: Arrangement, to after: Arrangement) {
        closedTabs.removeAll { before.tabs[$0.id] == nil && after.tabs[$0.id] != nil }
    }

    struct Arrangement {
        fileprivate var lists: [UUID: [UUID]]
        fileprivate var pinned: [UUID: UUID]
        fileprivate var pairs: [[UUID]]
        fileprivate var splits: [SplitPair]
        fileprivate var tabs: [UUID: Tab]
        fileprivate var spaces: [UUID: UUID]
        fileprivate var selected: [UUID: UUID]
        /// Which tab each nested tab is under.
        fileprivate var parents: [UUID: UUID] = [:]
        /// Group per grouped tab, and the groups (#209).
        fileprivate var groupOf: [UUID: UUID] = [:]
        fileprivate var groups: [UUID: TabGroup] = [:]
        /// Each tab's nested-fold state when the arrangement was taken. `Tab` is a reference, so reading it later
        /// would see a fold change made after the move.
        fileprivate var collapsed: [UUID: Bool] = [:]
        /// Each tab's own name when the arrangement was taken, absent when it shows its page's title.
        fileprivate var customTitles: [UUID: String] = [:]

        /// Names of the groups in use: a rename counts as a change, folding doesn't.
        fileprivate var groupNames: [UUID: String] { Dictionary(Set(groupOf.values).map { ($0, groups[$0]?.name ?? "") }, uniquingKeysWith: { a, _ in a }) }
        /// Each group's fold state. Only moves that carry a group check this: other undo keeps the current fold.
        fileprivate var groupFold: [UUID: Bool] { groups.mapValues(\.isOpen) }

        /// The same tabs in the same places, whatever else opened since; selection and split sizes don't count.
        /// `checkingGroupFold` makes a group's open state part of the guard for undo of a group move;
        /// `checkingNestedFold` makes only those carried tabs' nested folds part of the guard.
        fileprivate func matches(_ now: Arrangement, checkingGroupFold: Bool = false,
                                 checkingNestedFold: Set<UUID> = []) -> Bool {
            let ids = Set(tabs.keys)
            return lists.filter { !$0.value.isEmpty } == now.lists.mapValues { $0.filter(ids.contains) }.filter { !$0.value.isEmpty }
                && pinned == now.pinned.filter { ids.contains($0.value) }
                && Set(pairs) == Set(now.pairs.filter { $0.allSatisfy(ids.contains) })
                && parents == now.parents.filter { ids.contains($0.key) }
                && groupOf == now.groupOf.filter { ids.contains($0.key) }
                && groupNames.allSatisfy { now.groups[$0.key]?.name == $0.value }
                && (!checkingGroupFold || groupFold == now.groupFold)
                && (checkingNestedFold.isEmpty
                    || checkingNestedFold.allSatisfy { collapsed[$0] == now.collapsed[$0] })
                && customTitles == now.customTitles.filter { ids.contains($0.key) }
                && now.tabs.keys.filter(ids.contains).count == ids.count
        }

        func openedPages(since before: Arrangement) -> Bool {
            tabs.keys.contains { before.tabs[$0] == nil }
        }

        /// The same tabs, in the same places.
        func isSame(as other: Arrangement, checkingGroupFold: Bool = false,
                    checkingNestedFold: Set<UUID> = []) -> Bool {
            matches(other, checkingGroupFold: checkingGroupFold, checkingNestedFold: checkingNestedFold)
                && other.matches(self, checkingGroupFold: checkingGroupFold, checkingNestedFold: checkingNestedFold)
        }
    }

    var arrangement: Arrangement {
        let tabs = allTabs
        return Arrangement(lists: tabsBySpace.mapValues { $0.map(\.id) }, pinned: bookmarkTabs.mapValues(\.id),
                           pairs: splits.map(\.ids), splits: splits,
                           tabs: Dictionary(tabs.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }),
                           spaces: Dictionary(tabs.map { ($0.id, $0.spaceID) }, uniquingKeysWith: { a, _ in a }), selected: selectedBySpace,
                           parents: Dictionary(tabs.compactMap { tab in tab.parentID.map { (tab.id, $0) } }, uniquingKeysWith: { a, _ in a }),
                           groupOf: Dictionary(tabs.compactMap { tab in tab.groupID.map { (tab.id, $0) } }, uniquingKeysWith: { a, _ in a }),
                           groups: groups,
                           collapsed: Dictionary(tabs.map { ($0.id, $0.isCollapsed) }, uniquingKeysWith: { a, _ in a }),
                           customTitles: Dictionary(tabs.compactMap { tab in
                               guard let title = tab.customTitle, !title.isEmpty else { return nil }
                               return (tab.id, title)
                           }, uniquingKeysWith: { a, _ in a }))
    }

    /// `old` with each tab that closed and came back since as the tab it is now, so ⌘Z still finds it.
    private func reopened(_ old: Arrangement) -> Arrangement {
        let ids = old.tabs.keys.reduce(into: [UUID: UUID]()) { ids, id in
            let now = reopenedID(id)
            if now != id { ids[id] = now }
        }
        guard !ids.isEmpty else { return old }
        func now(_ id: UUID) -> UUID { ids[id] ?? id }
        func byTab<Value>(_ values: [UUID: Value]) -> [UUID: Value] {
            Dictionary(values.map { (now($0.key), $0.value) }, uniquingKeysWith: { a, _ in a })
        }
        var tabs = byTab(old.tabs)
        for id in ids.values { if let tab = tab(with: id) { tabs[id] = tab } }
        return Arrangement(lists: old.lists.mapValues { $0.map(now) }, pinned: old.pinned.mapValues(now), pairs: old.pairs.map { $0.map(now) },
                           splits: old.splits.map(reopened), tabs: tabs, spaces: byTab(old.spaces), selected: old.selected.mapValues(now),
                           parents: byTab(old.parents.mapValues(now)), groupOf: byTab(old.groupOf), groups: old.groups,
                           collapsed: byTab(old.collapsed), customTitles: byTab(old.customTitles))
    }

    /// The same for a split's or tile group's pages.
    func reopened(_ pair: SplitPair) -> SplitPair {
        pair.ids.reduce(into: pair) { $0.replace($1, with: reopenedID($1)) }
    }

    /// Whether the tabs `done` placed are still where it left them.
    func isUnchanged(since done: Arrangement, checkingGroupFold: Bool = false,
                     checkingNestedFold: Set<UUID> = []) -> Bool {
        reopened(done).matches(arrangement, checkingGroupFold: checkingGroupFold, checkingNestedFold: checkingNestedFold)
    }

    /// Whether the change that led from `before` to `after`, undone since, can run again: the tabs it was made with are
    /// still open, none closed and brought back as another.
    func canRepeat(from before: Arrangement, to after: Arrangement) -> Bool {
        after.tabs.keys.allSatisfy { tab(with: $0) != nil || (before.tabs[$0] == nil && reopenedID($0) == $0) }
    }

    /// Puts `target` back after ⌘Z took it away, leaving `done`: tabs it had opened come back from the closed ones first.
    func redo(_ target: Arrangement, undoing done: Arrangement) {
        let closed = target.tabs.keys.map(reopenedID).filter { tab(with: $0) == nil }
        if !closed.isEmpty { together { for id in closed { reopenClosedTab(id, select: false) } } }
        restore(target, undoing: done)
    }

    /// Only tabs created by the step being undone. A tab closed and reopened since has a new ID.
    func pagesClosedByRestoring(_ target: Arrangement, undoing done: Arrangement) -> [Tab] {
        pagesToClose(target: reopened(target), done: reopened(done))
    }

    private func pagesToClose(target: Arrangement, done: Arrangement) -> [Tab] {
        allTabs.filter { target.tabs[$0.id] == nil && done.tabs[$0.id] != nil }
    }

    /// Puts the tabs back as `target` had them, undoing `done`: tabs `done` made are closed, kept pages it closed open
    /// again at the page they were on, and tabs opened since stay.
    func restore(_ target: Arrangement, undoing done: Arrangement) {
        let target = reopened(target), done = reopened(done)
        let now = arrangement
        let undone = pagesToClose(target: target, done: done)
        if !undone.isEmpty {
            // As closing several does, the one you're on last, so ⇧⌘T brings each back.
            closedLimit = max(closedLimit, undone.count + 50)
            let shown = selectedTab
            together {
                for tab in undone.filter({ $0 !== shown }) + undone.filter({ $0 === shown }) {
                    let pair = split(for: tab)
                    leaveGroup(tab, notify: false)
                    if #available(macOS 15.4, *) { ExtensionCenter.tabClosed(tab) }
                    closeKeepingSelection(tab, split: pair)
                    // One whose pin or favorite just left the library closes as its page, so ⌘Z opens it there again.
                    if let pin = done.pinned.first(where: { $0.value == tab.id })?.key, closedTabs.last?.id == tab.id {
                        closedTabs[closedTabs.count - 1].bookmarkID = pin
                    }
                }
            }
        }
        let since = now.tabs.filter { target.tabs[$0.key] == nil && done.tabs[$0.key] == nil }
        let alive = target.tabs.filter { now.tabs[$0.key] != nil }
        var lists = target.lists.mapValues { $0.compactMap { alive[$0] } }
        for (space, ids) in now.lists {
            for (i, id) in ids.enumerated() { if let tab = since[id] { lists[space, default: []].insert(tab, at: min(i, lists[space]?.count ?? 0)) } }
        }
        tabsBySpace = lists
        bookmarkTabs = target.pinned.compactMapValues { alive[$0] }
        for (bookmark, id) in now.pinned { if let tab = since[id], bookmarkTabs[bookmark] == nil { bookmarkTabs[bookmark] = tab } }
        // A page this takes out of its pin is a tab from here on.
        for id in done.pinned.values { alive[id]?.formerPin = nil }
        for (id, tab) in alive {
            tab.setSpace(target.spaces[id] ?? tab.spaceID)
            tab.bookmarkID = target.pinned.first { $0.value == id }?.key
            tab.isFavorite = tab.bookmarkID.map(Library.shared.isFavorite) ?? false
            tab.parentID = tab.bookmarkID == nil ? target.parents[id] : nil
            tab.groupID = tab.bookmarkID == nil ? target.groupOf[id] : nil
            tab.customTitle = target.customTitles[id]
        }
        // Restore groups as saved but with current fold state; groups of newer tabs stay.
        var restored = target.groups
        for (id, group) in groups { if restored[id] != nil { restored[id]?.isOpen = group.isOpen } else { restored[id] = group } }
        groups = restored
        for space in Array(tabsBySpace.keys) { repairTree(in: space) }
        splits = target.splits.filter { $0.ids.allSatisfy { alive[$0] != nil } }
            + splits.filter { $0.ids.contains { since[$0] != nil } }
        for (space, id) in target.selected where alive[id] != nil { selectedBySpace[space] = id }
        selectedBySpace = selectedBySpace.filter { tab(with: $0.value) != nil }
        bringChosenFavorite()
        structureChanged()
        selectionChanged()
        // A kept page the change closed (Remove from Favorites, Remove Pinned Pages), kept again now: open as it was.
        let front = target.selected[currentSpaceID]
        for (bookmark, id) in target.pinned where done.tabs[id] == nil && bookmarkTabs[bookmark] == nil && Library.shared.bookmark(bookmark) != nil {
            reopenClosedTab(id, select: id == front)
        }
    }

    // MARK: Nesting

    /// A space's tabs as the tree sees them: ids and parents, in list order.
    func treeNodes(in spaceID: UUID) -> [TabTree.Node] {
        tabs(in: spaceID).map { TabTree.Node(id: $0.id, parent: $0.parentID) }
    }

    /// Puts a space's list in the tree's order, each tab under the parent the tree gives it.
    private func applyTree(_ nodes: [TabTree.Node], in spaceID: UUID) {
        let byID = Dictionary(tabs(in: spaceID).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        tabsBySpace[spaceID] = nodes.compactMap { node in
            let tab = byID[node.id]
            tab?.parentID = node.parent
            return tab
        }
    }

    private func repairTree(in spaceID: UUID) {
        applyTree(TabTree.repaired(treeNodes(in: spaceID)), in: spaceID)
    }

    /// A tab about to leave its list: the tabs right under it move up a level, under its own parent, where they are.
    private func liftChildren(of tab: Tab) {
        if tab.bookmarkID == nil {
            for child in tabs(in: tab.spaceID) where child.parentID == tab.id { child.parentID = tab.parentID }
        }
        tab.parentID = nil
    }

    /// Half of a split: one row of its own at the top level. See `TabTree.liftingToTopLevel`.
    private func liftToTopLevel(_ tab: Tab) {
        tab.formerPin = nil
        guard tab.bookmarkID == nil else { tab.parentID = nil; return }
        applyTree(TabTree.liftingToTopLevel(tab.id, in: treeNodes(in: tab.spaceID)), in: tab.spaceID)
    }

    /// A tab put under a folded one shows: unfolded, so a link opened under it doesn't vanish into the fold.
    private func unfold(_ parent: UUID?) {
        guard let parent, let tab = tab(with: parent), tab.isCollapsed else { return }
        tab.isCollapsed = false
    }

    func hasNestedTabs(_ tab: Tab) -> Bool { tab.bookmarkID == nil && tabs(in: tab.spaceID).contains { $0.parentID == tab.id } }

    /// Every tab nested under this one, at any depth, in list order.
    func nestedTabs(under tab: Tab) -> [Tab] {
        let ids = Set(TabTree.descendants(of: tab.id, in: treeNodes(in: tab.spaceID)))
        return tabs(in: tab.spaceID).filter { ids.contains($0.id) }
    }

    /// The tabs a picked set carries. `expandingRuns` is true for a plain drag of an unmarked row: a picked tab with
    /// no picked tab above it and none below it takes its whole run. An explicit pick passes false, so exactly the
    /// marked tabs move; the tabs folded away under a picked collapsed tab come too, because they cannot be seen or
    /// unmarked. A picked tab inside another's run never carries its own run.
    func pickedRunIDs(_ picked: Set<UUID>, expandingRuns: Bool = true) -> Set<UUID> {
        guard !picked.isEmpty else { return [] }
        guard expandingRuns else {
            // The tabs hidden by a picked row's fold are part of the set it shows: carrying them is carrying what
            // the user picked, not expanding the run.
            var ids = picked
            for id in picked {
                guard let tab = tab(with: id), tab.isCollapsed else { continue }
                ids.formUnion(nestedTabs(under: tab).map(\.id))
            }
            return ids
        }
        var ids = picked
        for id in picked {
            guard let pickedTab = tab(with: id) else { continue }
            var ancestor = pickedTab.parentID
            var seen: Set<UUID> = []
            var hasPickedAncestor = false
            while let above = ancestor, seen.insert(above).inserted {
                if picked.contains(above) {
                    hasPickedAncestor = true
                    break
                }
                ancestor = tab(with: above)?.parentID
            }
            guard !hasPickedAncestor else { continue }
            let nested = nestedTabs(under: pickedTab)
            guard nested.allSatisfy({ !picked.contains($0.id) }) else { continue }
            ids.formUnion(nested.map(\.id))
        }
        return ids
    }

    /// What closing this tab closes: with the tabs under it folded away, all of them too, in list order (#155); else
    /// it alone, and they move up a level.
    func closing(_ tab: Tab) -> [Tab] {
        guard tab.bookmarkID == nil else { return [tab] }
        let ids = TabTree.closing(tab.id, folded: tab.isCollapsed, in: treeNodes(in: tab.spaceID))
        let byID = Dictionary(tabs(in: tab.spaceID).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return ids.count > 1 ? ids.compactMap { byID[$0] } : [tab]
    }

    /// Folds the tabs under this one away in the sidebar, or shows them again.
    func setNestedTabsCollapsed(_ tab: Tab, _ collapsed: Bool) {
        guard tab.isCollapsed != collapsed else { return }
        tab.isCollapsed = collapsed
        structureChanged()
    }

    /// Move Tab Up and Down: past the tab beside it at its level, both with the tabs under them. The index counts the
    /// list without the tab alone, as `move` takes it; nil at either end of its group.
    func siblingMoveTarget(_ tab: Tab, by offset: Int) -> Int? {
        guard tab.bookmarkID == nil else { return nil }
        let nodes = treeNodes(in: tab.spaceID)
        guard let target = TabTree.siblingMoveTarget(tab.id, by: offset, in: nodes),
              let start = nodes.firstIndex(where: { $0.id == tab.id }) else { return nil }
        // `target` counts the list without the whole run: as a place in the list without the tab alone, the tabs under
        // it that come before that place count too.
        let rest = nodes.filter { $0.id != tab.id }
        let runCount = TabTree.subtreeEnd(at: start, in: nodes) - start - 1
        return target <= start ? target : min(target + runCount, rest.count)
    }

    /// Nest Tab and Unnest Tab (#523): the list with the tab a level in or out, or nil where it can't go. Never a
    /// split, never under one, and never under a tab of another group.
    func nestedArrangement(of tab: Tab, deeper: Bool) -> [TabTree.Node]? {
        guard tab.bookmarkID == nil, split(for: tab) == nil else { return nil }
        let nodes = treeNodes(in: tab.spaceID)
        guard let result = deeper ? TabTree.nesting(tab.id, in: nodes) : TabTree.unnesting(tab.id, in: nodes) else { return nil }
        if deeper, let parent = result.first(where: { $0.id == tab.id })?.parent.flatMap(self.tab(with:)),
           split(for: parent) != nil || parent.groupID != tab.groupID { return nil }
        return result
    }

    /// Puts the tab a level in, under the tab above it, or a level out (#523). False when it can't go there.
    @discardableResult
    func nest(_ tab: Tab, deeper: Bool) -> Bool {
        guard let nodes = nestedArrangement(of: tab, deeper: deeper) else { return false }
        applyTree(nodes, in: tab.spaceID)
        unfold(tab.parentID)
        structureChanged()
        return true
    }

    // MARK: Groups of tabs

    /// Tabs were added, removed or moved: normalize each group to one run (`TabGroups`), drop empty groups, then
    /// notify.
    func structureChanged() {
        settleGroups()
        // In the space you're in, whoever made the change picks what shows next.
        if !isBatching { settleSelection(here: false) }
        changed.send(.structure)
        // Sharing windows (#162) redraw too.
        guard !isBatching, !isRelaying, store.isShared else { return }
        for other in store.managers where other !== self { other.listChanged() }
    }

    private func settleGroups() {
        for tab in bookmarkTabs.values { tab.groupID = nil }
        guard !groups.isEmpty || tabsBySpace.values.contains(where: { $0.contains { $0.groupID != nil } }) else { return }
        var claimed: [UUID: UUID] = [:]
        let pinnedPages = Set(bookmarkTabs.values.map(\.id))
        for (space, list) in tabsBySpace {
            // A group belongs to one space; its tabs elsewhere are ungrouped.
            let known = Set(groups.keys).filter { claimed[$0] == nil || claimed[$0] == space }
            // Pages drawn in another tab's row: split partners (in the first tab's row) and pinned-page partners (no
            // group).
            var riders: [UUID: UUID?] = [:]
            let ids = Set(list.map(\.id))
            for pair in splits where !ids.isDisjoint(with: pair.ids) {
                let lead = pair.ids.first(where: ids.contains)
                let pinned = pair.ids.contains(where: pinnedPages.contains)
                for id in pair.ids where ids.contains(id) && (pinned || id != lead) { riders[id] = pinned ? .some(nil) : lead }
            }
            let settled = TabGroups.settled(treeNodes(in: space), groups: groupIDs(in: space), riders: riders, known: known)
            for tab in list { tab.groupID = settled[tab.id] }
            for group in Set(settled.values) { claimed[group] = space }
        }
        for (id, group) in groups where claimed[id] == nil {
            groups[id] = nil
            emptiedGroups[id] = group
        }
    }

    /// Group per grouped tab in a space.
    func groupIDs(in spaceID: UUID) -> [UUID: UUID] {
        Dictionary(tabs(in: spaceID).compactMap { tab in tab.groupID.map { (tab.id, $0) } }, uniquingKeysWith: { a, _ in a })
    }

    func group(_ id: UUID) -> TabGroup? { groups[id] }

    /// A group's tabs in list order, including split partners.
    func tabs(inGroup id: UUID) -> [Tab] {
        tabsBySpace.values.lazy.map { $0.filter { $0.groupID == id } }.first { !$0.isEmpty } ?? []
    }

    /// A space's groups, top to bottom.
    func groups(in spaceID: UUID) -> [TabGroup] {
        var seen: Set<UUID> = []
        return tabs(in: spaceID).compactMap { tab in tab.groupID.flatMap { seen.insert($0).inserted ? groups[$0] : nil } }
    }

    /// The group for a reopened tab, restoring it if removed; nil if gone for good.
    private func regroup(_ id: UUID) -> UUID? {
        if groups[id] == nil, let group = emptiedGroups.removeValue(forKey: id) { groups[id] = group }
        return groups[id] != nil ? id : nil
    }

    /// Restores a session's groups before its tabs are adopted.
    func restoreGroups(_ restored: [TabGroup]) {
        for group in restored { groups[group.id] = group }
    }

    /// Creates a group named `name` from these rows (split partners and nested tabs included) at the first one's
    /// position. Tabs leave other groups. Returns its id.
    @discardableResult
    func makeGroup(with picked: [Tab], name: String) -> UUID? {
        guard let space = picked.first(where: { $0.bookmarkID == nil })?.spaceID else { return nil }
        let nodes = treeNodes(in: space)
        let index = Dictionary(nodes.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        var chosen = picked.filter { $0.bookmarkID == nil && $0.spaceID == space && index[$0.id] != nil }
        chosen.sort { index[$0.id]! < index[$1.id]! }
        guard let first = chosen.first else { return nil }
        // Each tab with its nested tabs, once.
        var blockIDs: [UUID] = []
        var taken: Set<UUID> = []
        for tab in chosen where !taken.contains(tab.id) {
            let run = [tab.id] + TabTree.descendants(of: tab.id, in: nodes)
            for id in run where taken.insert(id).inserted { blockIDs.append(id) }
        }
        var block = nodes.filter { taken.contains($0.id) }
        for i in block.indices where !taken.contains(block[i].parent ?? UUID()) { block[i].parent = nil }
        let rest = nodes.filter { !taken.contains($0.id) }
        // At the first tab's position: top level, or right after its parent if nested.
        var root = first.id
        let parents = Dictionary(nodes.map { ($0.id, $0.parent) }, uniquingKeysWith: { a, _ in a })
        while let up = parents[root] ?? nil { root = up }
        var at: Int
        if root == first.id {
            at = rest.filter { index[$0.id]! < index[first.id]! }.count
        } else {
            at = rest.firstIndex { $0.id == root }.map { TabTree.subtreeEnd(at: $0, in: rest) } ?? 0
        }
        // Never inside another group: place it after.
        let current = groupIDs(in: space)
        while at > 0, at < rest.count, let other = current[rest[at].id], current[rest[at - 1].id] == other { at += 1 }
        let group = TabGroup(name: name)
        groups[group.id] = group
        applyTree(Array(rest[..<at]) + block + Array(rest[at...]), in: space)
        for tab in tabs(in: space) where taken.contains(tab.id) { tab.groupID = group.id }
        // Split partners join via `settleGroups`.
        structureChanged()
        return group.id
    }

    /// Removes the group; its tabs stay in place, ungrouped.
    func ungroup(_ id: UUID) {
        guard groups[id] != nil else { return }
        for tab in tabs(inGroup: id) { tab.groupID = nil }
        groups[id] = nil
        emptiedGroups[id] = nil
        structureChanged()
    }

    func renameGroup(_ id: UUID, to name: String) {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, groups[id] != nil, groups[id]?.name != name else { return }
        groups[id]?.name = name
        structureChanged()
    }

    /// Folds or unfolds a group in the sidebar.
    func setGroupOpen(_ id: UUID, _ open: Bool) {
        guard groups[id] != nil, groups[id]?.isOpen != open else { return }
        groups[id]?.isOpen = open
        structureChanged()
    }

    /// Moves a tab (with its nested tabs) to the end of a group; nil ungroups it, placing it after the group.
    func setGroup(of tab: Tab, to id: UUID?) {
        guard tab.bookmarkID == nil, tab.groupID != id else { return }
        let space = tab.spaceID
        let anchor = id ?? tab.groupID
        let nodes = treeNodes(in: space)
        guard let anchor, let start = nodes.firstIndex(where: { $0.id == tab.id }) else { return }
        // Excluding its own run, the spot right after the group's last tab.
        let run = Set([tab.id] + TabTree.descendants(of: tab.id, in: nodes))
        let rest = nodes.filter { !run.contains($0.id) }
        let current = groupIDs(in: space)
        let at = (rest.lastIndex { current[$0.id] == anchor }).map { $0 + 1 } ?? min(start, rest.count)
        applyTree(TabTree.moving(tab.id, to: at, parent: nil, in: nodes), in: space)
        tab.groupID = id
        structureChanged()
    }

    /// Moves a group to `index` (counted without its tabs), in its space or another, keeping order and nesting. Never
    /// inside another group or a nest: just after it.
    func moveGroup(_ id: UUID, to index: Int, in spaceID: UUID? = nil) {
        let members = tabs(inGroup: id)
        guard let from = members.first?.spaceID else { return }
        let target = spaceID ?? from
        if target == from {
            applyTree(TabGroups.moving(members.map(\.id), to: index, in: treeNodes(in: from), groups: groupIDs(in: from)), in: from)
            structureChanged()
            return
        }
        let wasSelected = members.contains { selectedTab === $0 }
        let list = tabs(in: from)
        let ids = Set(members.map(\.id))
        // A split partly outside the group can't span spaces: unsplit it.
        splits.removeAll { pair in pair.ids.contains(where: ids.contains) && !pair.ids.allSatisfy(ids.contains) }
        tabsBySpace[from]?.removeAll { ids.contains($0.id) }
        for tab in members {
            tab.setSpace(target)
            if target != currentSpaceID, selectedBySpace[currentSpaceID] == tab.id { selectedBySpace[currentSpaceID] = nil }
        }
        tabsBySpace[target, default: []].append(contentsOf: members)
        applyTree(TabGroups.moving(members.map(\.id), to: index, in: treeNodes(in: target), groups: groupIDs(in: target)), in: target)
        structureChanged()
        guard wasSelected else { return }
        chooseNext(at: list.firstIndex { $0 === members[0] } ?? 0, in: list) { [self] index in
            selectAfterClosing(Tab(url: nil, spaceID: currentSpaceID), index: index)
        }
    }

    // MARK: Suspension

    /// Background tabs nobody has looked at in a while give their memory back (TabSleep says when): every minute,
    /// and at once when macOS says memory is short.
    func sleepIdleTabs() {
        // Every tab asks about its site's answers and keep-awake choice: each store is read once for all of them.
        SitePermissions.reading { KeepAwake.reading { checkIdleTabs() } }
    }

    private func checkIdleTabs() {
        // Kept awake: what's on screen (both halves of a split), calls, floating pages and notifying sites. A page
        // holding a file you picked stays awake too, so its upload isn't cut short (#877). Favorites and keep-awake
        // sites too, unless memory is critical (TabSleep). Other spaces sleep normally; snapshots cover swipes. With
        // shared tabs (#162) the oldest window checks for all, keeping each one's visible pages.
        let windows = store.managers.isEmpty ? [self] : store.managers
        guard windows.first === self else { return }
        var selectedIDs = Set<UUID>()
        for window in windows {
            // `shownTabs` is empty for the AI apps' unseen window, where only use keeps a tab awake.
            selectedIDs.formUnion(window.shownTabs.map(\.id))
        }
        // A page out in a Mini or the edge sidebar's preview is seen there.
        selectedIDs.formUnion(MiniWindowController.all.map(\.tab).filter(MiniWindowController.shows).map(\.id))
        let live = allTabs.filter { !$0.isSuspended }
        let now = TabSleep.uptime
        let memory = MemoryPressure.shared.level
        let candidates = live.map {
            TabSleep.Candidate(id: $0.id, unseen: now - $0.lastSeen,
                               mustStay: !$0.autoDiscardable || selectedIDs.contains($0.id) || $0.isPlayingAudio || $0.isInUse || $0.notifiesUser,
                               hasTypedText: $0.pageState?.hasTypedText == true, hasChosenFile: $0.holdsChosenFile,
                               isFavorite: $0.isFavorite, keptAwake: KeepAwake.isOn(for: $0.url), isLoading: $0.isLoading)
        }
        let byID = Dictionary(live.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let after = TabSleep.after
        for id in TabSleep.sleepers(candidates, awake: live.count, memory: memory, after: after) {
            guard let tab = byID[id] else { continue }
            let unseen = now - tab.lastSeen
            // A favorite or a site kept awake sleeps only for memory, however long unseen.
            let favorite = tab.isFavorite, keptAwake = KeepAwake.isOn(for: tab.url)
            let reason = unseen > (after.idle ?? .infinity) && !favorite && !keptAwake ? after.reason
                : memory != .normal ? TabSleep.memoryReason : "more than \(TabSleep.crowd) tabs awake"
            // A visit, playback or new site choice can intervene even while WebKit takes the snapshot.
            // Only a protected page already picked by TabSleep under critical pressure can give way.
            let seen = tab.lastSeen
            TabSleep.queue.add(tab.id) { [weak tab] in
                guard let tab, Self.mayStillSleep(tab) else { return }
                tab.suspend(because: reason, chosen: false, refused: nil, stillEligible: { page in
                    guard page.lastSeen == seen, !page.notifiesUser else { return false }
                    let critical = MemoryPressure.shared.level == .critical
                    if page.isFavorite && !(favorite && critical) { return false }
                    if KeepAwake.isOn(for: page.url) && !(keptAwake && critical) { return false }
                    return true
                })
            }
        }
        // Each space keeps the page it shows out of the archive, as before.
        archiveStaleTabs(keeping: selectedIDs.union(windows.flatMap(\.selectedBySpace.values)))
    }

    /// Whether Suspend Page is offered for a page, a tab's or a kept one's: its page is running, and, while you're on
    /// it, there's another tab to go to.
    func maySuspend(_ tab: Tab) -> Bool {
        guard tab.isLoaded, !tab.isClosed, tab.url != nil, !isShownElsewhere(tab) else { return false }
        guard let selected = selectedTab, panes(of: selected).contains(where: { $0 === tab }) else { return true }
        return panes(of: selected).count > 1 || awayTarget(from: selected, leaving: [tab]) != nil
    }

    /// Suspend Other Tabs leaves the clicked split and every visible pane alone. Look up the windows'
    /// splits once per pass, then check visibility again as each queued page goes to sleep.
    private func tabsToKeep(around tab: Tab) -> Set<UUID> {
        var keeping = Set(panes(of: tab).map(\.id))
        for window in store.managers { keeping.formUnion(window.allTabsShownNow.map(\.id)) }
        for mini in MiniWindowController.all where !mini.startedWithoutPage { keeping.insert(mini.tab.id) }
        return keeping
    }

    private func canSuspendInBackground(_ tab: Tab, in space: UUID) -> Bool {
        tab.spaceID == space && tab.isLoaded && !tab.isClosed && !tab.isLoading && tab.url != nil && !tab.isFavorite
            && !tab.isPlayingAudio && !tab.isInUse && !tab.holdsChosenFile
            && tab.pageState?.hasTypedText != true && !KeepAwake.isOn(for: tab.url) && !tab.notifiesUser
    }

    func canSuspendOthers(than tab: Tab) -> Bool {
        guard !isInvalidated, tab.spaceID == currentSpaceID, self.tab(with: tab.id) === tab else { return false }
        let keeping = tabsToKeep(around: tab)
        return SitePermissions.reading { KeepAwake.reading {
            currentTabs.contains { !keeping.contains($0.id) && canSuspendInBackground($0, in: currentSpaceID) }
                || bookmarkTabs.values.contains { !keeping.contains($0.id) && canSuspendInBackground($0, in: currentSpaceID) }
        } }
    }

    func suspendOthers(than tab: Tab) {
        guard !isInvalidated, tab.spaceID == currentSpaceID, self.tab(with: tab.id) === tab else { return }
        let keeping = tabsToKeep(around: tab)
        let space = currentSpaceID
        SitePermissions.reading { KeepAwake.reading {
            for page in currentTabs + Array(bookmarkTabs.values) where !keeping.contains(page.id) && canSuspendInBackground(page, in: space) {
                // Switching spaces leaves the batch running. Moving or revisiting a page takes it out.
                let seen = page.lastSeen
                let stillEligible: (Tab) -> Bool = { [weak self, weak store = self.store] page in
                    guard let self, let store, !self.isInvalidated, self.store === store, page.store === store,
                          self.tab(with: page.id) === page, page.lastSeen == seen,
                          !store.managers.contains(where: { $0.isShowing(page) }) else { return false }
                    return self.canSuspendInBackground(page, in: space)
                }
                TabSleep.queue.add(page.id) { [weak page] in
                    guard let page, Self.mayStillSleep(page) else { return }
                    page.suspend(because: "Suspend Other Tabs", chosen: true, refused: nil, stillEligible: stillEligible)
                }
            }
        } }
    }

    /// Puts tabs to sleep that you chose (Suspend Page), as Zigzag puts one to sleep: its page let go, where you were
    /// and its history kept, loaded again when you click it. One you're on goes out of sight first, once its page has
    /// said it holds nothing you typed or a file you picked: one page of a split leaves the split, which stays on the
    /// rest, as closing it does; a page alone, or a whole split, goes to where closing it would go, and stays when
    /// there's nowhere. `refused` hears each that stayed awake, and why.
    func suspend(chosen: [Tab], refused: @escaping (Tab, Tab.StaysAwake) -> Void) {
        var sleepers: [Tab] = []
        for tab in chosen where maySuspend(tab) {
            if let why = tab.staysAwake { refused(tab, why) } else { sleepers.append(tab) }
        }
        let shown = selectedTab.map(panes(of:)) ?? []
        let onScreen = sleepers.filter { tab in shown.contains { $0 === tab } }
        for tab in sleepers where !onScreen.contains(where: { $0 === tab }) { putToSleep(tab, refused: refused) }
        guard !onScreen.isEmpty else { return }
        // Asked before you're moved, so a page that stays awake never takes you off it.
        var holding: [(tab: Tab, why: Tab.StaysAwake)] = []
        var waiting = onScreen.count
        for tab in onScreen {
            tab.checkStaysAwake { [weak self] why in
                if let why { holding.append((tab, why)) }
                waiting -= 1
                guard waiting == 0, let self else { return }
                for refusal in holding { refused(refusal.tab, refusal.why) }
                self.leaveScreen(onScreen.filter { tab in !holding.contains { $0.tab === tab } && self.maySuspend(tab) }, refused: refused)
            }
        }
    }

    private func putToSleep(_ tab: Tab, refused: @escaping (Tab, Tab.StaysAwake) -> Void) {
        tab.suspend(because: "chosen from its menu", chosen: true) { [weak tab] why in if let tab { refused(tab, why) } }
    }

    /// Takes the tabs you're on out of sight, then puts them to sleep.
    private func leaveScreen(_ sleepers: [Tab], refused: @escaping (Tab, Tab.StaysAwake) -> Void) {
        guard let selected = selectedTab else { sleepers.forEach { putToSleep($0, refused: refused) }; return }
        let panes = panes(of: selected)
        let leaving = sleepers.filter { tab in panes.contains { $0 === tab } }
        var asleep = sleepers.filter { tab in !leaving.contains { $0 === tab } }
        if !leaving.isEmpty, leaving.count < panes.count {
            // Some of the split stays: those pages leave it, and you stay on the rest.
            var taker: Tab?
            for tab in leaving {
                let next = leaveGroup(tab, notify: false)
                if tab === selected { taker = next }
            }
            structureChanged()
            if leaving.contains(where: { $0 === selected }) {
                let rest = panes.filter { pane in !leaving.contains { $0 === pane } }
                if let next = taker.flatMap({ taker in rest.first { $0 === taker } }) ?? rest.first { select(next) }
            } else {
                selectionChanged()
            }
            asleep += leaving
        } else if !leaving.isEmpty, let next = awayTarget(from: selected, leaving: sleepers) {
            select(next)
            asleep += leaving
        }
        asleep.forEach { putToSleep($0, refused: refused) }
    }

    /// Where to go from the tab you're on when it's put to sleep: its opener, the tab you were on before, else a
    /// neighbor, never to a page of its split or one going to sleep with it.
    private func awayTarget(from tab: Tab, leaving: [Tab]) -> Tab? {
        let away = panes(of: tab) + leaving
        let fits = { (other: Tab) in !other.isClosed && other.spaceID == tab.spaceID && !away.contains { $0 === other } }
        if let opener = tab.opener, fits(opener), self.tab(with: opener.id) === opener, !isShownElsewhere(opener) { return opener }
        let recent = recentTabs
        if let previous = recent.first(where: { fits($0) && !isShownElsewhere($0) }) ?? recent.first(where: fits) { return previous }
        let list = tabs(in: tab.spaceID)
        guard let index = list.firstIndex(where: { $0 === tab }) else { return list.first(where: fits) }
        return list[(index + 1)...].first(where: fits) ?? list[..<index].reversed().first(where: fits)
    }

    /// Whether a tab on its way to sleep (TabSleep.queue) still may: it's open and awake, and no window, Mini or edge
    /// preview has come to show it, alone or beside another in a split, since it was chosen.
    static func mayStillSleep(_ tab: Tab) -> Bool {
        guard !tab.isClosed, !tab.isSuspended, !MiniWindowController.shows(tab) else { return false }
        return !WindowManager.shared.everyController.contains { $0.tabManager.shows(tab) }
    }

    /// Whether someone sees the tab here: selected or in its split, never in an unseen window.
    func shows(_ tab: Tab) -> Bool { shownTabs.contains { $0 === tab } }

    /// The tabs this window shows to someone, for a pass over many tabs to work out once.
    var shownTabs: [Tab] {
        guard host?.isOutOfSight != true, let selected = selectedTab else { return [] }
        return panes(of: selected)
    }

    /// The tabs the Archive may take, by space: never a private window's or AI apps'.
    var archivableTabs: [[Tab]] {
        guard !isPrivate else { return [] }
        return tabsBySpace.filter { Profiles.shared.profile(forSpace: $0.key).getsYourData }.map { $0.value.filter { !$0.keepsToAIApps } }
    }

    /// Ordinary tabs unseen for longer than the setting move to the archive. Never pinned pages or favorites,
    /// what's on screen, a split, anything playing or in a call, a site that sends notifications, one with something you
    /// typed still in it, or what `archivableTabs` leaves out.
    private func archiveStaleTabs(keeping onScreen: Set<UUID>) {
        let lists = archivableTabs
        TabArchive.offerIfCrowded(tabCount: lists.map(\.count).max() ?? 0)
        guard let limit = TabArchive.after.interval else { return }
        let now = Date()
        let stale = lists.flatMap { $0 }.filter {
            $0.bookmarkID == nil && !onScreen.contains($0.id) && split(for: $0) == nil && !$0.isPlayingAudio && !$0.isInUse && !$0.notifiesUser
                && $0.pageState?.hasTypedText != true && now.timeIntervalSince($0.lastActivated) > limit && $0.url != nil
        }
        guard !stale.isEmpty else { return }
        var archived: [ArchivedTab] = []
        defer { TabArchive.shared.add(contentsOf: archived) }
        for tab in stale {
            guard let url = tab.url, var list = tabsBySpace[tab.spaceID], let index = list.firstIndex(where: { $0 === tab }) else { continue }
            archived.append(ArchivedTab(url: url, title: tab.displayTitle, spaceID: tab.spaceID, archivedAt: now,
                                        customTitle: tab.customTitle, customIcon: tab.customIcon))
            if !isPrivate { TabStore.note(tab.id, at: now, in: &store.archived) }
            liftChildren(of: tab)
            list.remove(at: index)
            tabsBySpace[tab.spaceID] = list
            recentTabIDs.removeAll { $0 == tab.id }
            store.unwatch(tab.id)
            if #available(macOS 15.4, *) { ExtensionCenter.tabClosed(tab) }
            tab.close()
        }
        structureChanged()
    }
}

extension TabManager.ClosedTab {
    /// A tab as it closed, at `index` in its space's list, with the tabs that were under it.
    init(_ tab: Tab, at index: Int, split pair: TabManager.SplitPair? = nil, childIDs: [UUID] = []) {
        // A name you gave it is kept apart from its page's title, which is there again once ⌘Z takes the name off.
        self.init(id: tab.id, url: tab.url, title: tab.customTitle?.isEmpty == false ? tab.title : tab.displayTitle, spaceID: tab.spaceID, index: index,
                  interactionState: tab.interactionStateForSaving, customTitle: tab.customTitle, customIcon: tab.customIcon, split: pair,
                  lastActivated: tab.lastActivated, parentID: tab.parentID, childIDs: childIDs, isCollapsed: tab.isCollapsed,
                  isMuted: tab.isMuted, groupID: tab.groupID, bookmarkID: tab.bookmarkID, writtenPage: tab.writtenPage)
    }

    /// What it had beyond its page, back on the tab that reopens it.
    func apply(to tab: Tab) {
        tab.customTitle = customTitle
        tab.customIcon = customIcon
        tab.isCollapsed = isCollapsed
        tab.writtenPage = writtenPage
    }
}
