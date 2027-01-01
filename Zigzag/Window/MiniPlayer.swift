import AppKit
import WebKit

/// Arc's mini player: leave a tab while its video plays and the video keeps playing in a small card, until you come
/// back to the tab or close the card. The card floats in a panel of its own (#172), over the window and other apps,
/// on every space and beside full screen windows, as the Mac's Picture in Picture does. It is the tab's own live
/// page, moved into the card and scaled so only its video shows: nothing is copied or reloaded, the page keeps its
/// layout (its size never changes, so it never reflows), and sound simply carries on. It drags anywhere on screen;
/// minimized, it goes and the video plays on in its tab, out of sight. One per window, in private windows too, kept across spaces.
/// Settings › Tabs › Show a mini player when you switch tabs turns it off, as does Turn Off Mini Player in its menu.
/// Docked (#711), the same card sits in the sidebar above its tab's now-playing row (`MiniPlayerDock`) instead of in
/// its panel, while the sidebar is shown in a window in sight and tall enough for it; it floats otherwise.
/// The card shows at once with a still of the video; its page goes in once you've stayed away (`stayDelay`).
@MainActor
final class MiniPlayer {
    private weak var controller: BrowserWindowController?
    private var model = MiniPlayerModel()
    private(set) weak var tab: Tab?
    private weak var webView: BrowserWebView?
    private(set) var card: MiniPlayerView? { didSet { if card !== oldValue { cardGeneration &+= 1 } } }
    /// Which card is up: a reply for one that's gone (a still from WebKit) is told apart by it, never by the card.
    private var cardGeneration = 0
    /// The floating panel the card is in, while it shows.
    private var panel: MiniPlayerPanel?
    /// The window moving or resizing, or the screens changing: the card keeps to its place.
    private var windowWatch: [NSObjectProtocol] = []
    /// The frame the video is in, and which of its videos it is.
    private var frameID: String?
    private var videoIndex = 0
    private var video: PageVideo?
    /// Where that frame's viewport starts in the page, in CSS pixels.
    private var frameOrigin: CGPoint = .zero
    /// Whether that frame was found in the page; nil until it's looked for.
    private var frameFound: Bool?
    private var tokens: [SignalToken] = []
    /// The video went missing: the player waits a moment for it (a page moving on to the next video), then goes.
    private var lostWait: DispatchWorkItem?
    /// The frame whose video is shown alone (`isolate`), to give back as it was.
    private var isolatedFrame: PageVideos.Frame?
    /// Minimized videos' pages, playing on out of sight (MiniPlayerParking).
    private var parked: [Parked] = []
    private struct Parked {
        weak var tab: Tab?
        weak var webView: BrowserWebView?
        /// What waits in the window: the page in its holder.
        weak var holder: PageHolder?
        /// The card fading out with the page still in it, until it hands the page over.
        weak var card: MiniPlayerView?
        var frame: PageVideos.Frame?
        var tokens: [SignalToken] = []
        /// The video stopped: the page is let go of after a moment, unless it plays again.
        var stopped: DispatchWorkItem?
    }
    private lazy var parking: MiniPlayerParking = {
        let view = MiniPlayerParking()
        controller?.root.addSubview(view, positioned: .below, relativeTo: nil)
        return view
    }()

    init(controller: BrowserWindowController) {
        self.controller = controller
        showableWatch = PageVideos.shared.reported.observe { [weak self] page in self?.showableChanged(in: page) }
        // Chosen anywhere (another window's card, Settings): the video moves at once, after whatever chose it.
        choiceWatch = NotificationCenter.default.addObserver(forName: Self.docksChanged, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.followChoice() } }
        }
    }

    isolated deinit { choiceWatch.map(NotificationCenter.default.removeObserver) }

    private var choiceWatch: NSObjectProtocol?

    private func followChoice() {
        // Folded into its row, it keeps out of sight; it takes the choice when it's shown again.
        guard card != nil, !isDocking, card?.isDragging != true, !(isDocked && isFolded) else {
            // Show Video's glyph follows the choice.
            controller?.miniPlayerChanged()
            return
        }
        place()
        controller?.miniPlayerChanged()
    }

    /// Tabs whose now-playing row offers Show Video: their page plays a video the card isn't showing.
    private var showable: Set<UUID> = []
    private var showableWatch: SignalToken?

    /// Where the card rests, as you last let it go: a corner of the page area, or a place of its own. None until
    /// it's first moved: it starts at the bottom right of the page.
    static var place: MiniPlayerLayout.Place? {
        get { UserDefaults.standard.string(forKey: "MiniPlayerPlace").flatMap(MiniPlayerLayout.Place.init(stored:)) }
        set { UserDefaults.standard.set(newValue?.stored, forKey: "MiniPlayerPlace") }
    }

    /// The screen the card was last let go on, for a place on the screen (its corner, or a place of its own): by
    /// the screen's number, as macOS gives it. None, or a screen that's gone: the window's screen.
    static var screenID: UInt32? {
        get { (UserDefaults.standard.object(forKey: "MiniPlayerScreen") as? NSNumber)?.uint32Value }
        set { UserDefaults.standard.set(newValue.map { NSNumber(value: $0) }, forKey: "MiniPlayerScreen") }
    }

    /// The card's size as you last left it, by its longer side, for a video of any shape. None until it's first
    /// resized: it's a third of the page area wide.
    static var extent: CGFloat? {
        get { let value = UserDefaults.standard.double(forKey: "MiniPlayerSize"); return value > 0 ? value : nil }
        set { UserDefaults.standard.set(newValue.map(Double.init), forKey: "MiniPlayerSize") }
    }

    /// Docked in the sidebar, as you last chose (#711), from the card's or its row's dock button or Settings; floating until then.
    static var docks: Bool {
        get { UserDefaults.standard.bool(forKey: docksKey) }
        set {
            guard newValue != docks else { return }
            UserDefaults.standard.set(newValue, forKey: docksKey)
            NotificationCenter.default.post(name: docksChanged, object: nil)
        }
    }
    static let docksKey = "MiniPlayerDocked"
    /// `docks` changed: every window's player goes where it says, and Settings shows it.
    static let docksChanged = Notification.Name("MiniPlayerDocksChanged")

    /// The card is in the sidebar's dock, or gliding to it.
    private(set) var isDocked = false
    /// Gliding to the dock, still in its panel.
    private var isDocking = false
    /// Docked, folded into its now-playing row by minimize: it plays on there, out of sight.
    private(set) var isFolded = false { didSet { if isFolded != oldValue { watchPage() } } }
    /// The tab whose video is docked: its now-playing row always shows.
    var dockedTab: Tab? { isDocked ? tab : nil }

    var isShowing: Bool { model.tab != nil }

    /// The pointer is on the card, or the card is being dragged: the sidebar's hover previews hold off for the tabs
    /// under it, which you're not pointing at.
    var isUnderPointer: Bool {
        guard let card, let window = card.window, card.superview != nil, !card.isHiddenOrHasHiddenAncestor else { return false }
        // Docked and folded, or with no room to show: nothing of it is under anything.
        if let dock = card.superview as? MiniPlayerDock, !dock.isShown { return false }
        #if DEBUG
        if debugPointerOnCard { return true }
        #endif
        if card.isDragging { return true }
        return card.frame.contains(card.superview!.convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }
    #if DEBUG
    /// Scripted checks: the pointer counts as on the card, wherever the real one is.
    var debugPointerOnCard = false
    /// Scripted checks: the card as when it can't show the page's picture.
    var debugNoPicture = false { didSet { showsPicture() } }
    #endif

    // MARK: Moving between tabs

    /// The tabs on screen changed: `before` were in the page cards, `after` are going in now (two in a split). Called
    /// before the cards change, while a tab you're leaving is still in its card.
    func switched(from before: [Tab], to after: [Tab]) {
        let shown = Set(after.map(\.id))
        // A minimized video's tab coming back: its page goes into the page card, as from the card.
        unpark { $0.tab.map { shown.contains($0.id) } ?? true }
        // Back on the card's tab, its video is in its page again at once.
        apply(model.switched(shown: shown, playing: nil))
        // A video the page already says would follow shows in the card at once; any other page is asked afresh
        // (`takeAfterLeaving`): what it last said may be behind it (a press just now, a player laid out again since).
        leftAt = [:]
        if PictureInPicture.followsTabs {
            var shows = false
            for tab in before where !shown.contains(tab.id) && tab.id != model.tab {
                leftAt[tab.id] = .now()
                guard !shows else { continue }
                // Another video is in the player: it gives way only once you've stayed away from this tab.
                if model.tab != nil {
                    takeAfterLeaving(tab, after: Self.stayDelay)
                } else if follows(tab), let webView = tab.webView as? BrowserWebView {
                    shows = true
                    // Its page stays in the window, out of sight, until the card takes it (`take`).
                    keepInWindow(webView, of: tab)
                    apply(model.switched(shown: shown, playing: tab.id))
                } else {
                    takeAfterLeaving(tab)
                }
            }
        }
        // Any other page you leave playing sound stays in the window, out of sight: out of it, WebKit counts it as
        // hidden and won't load or start its next song, so music stopped at the end of each one (#199).
        for tab in before where !shown.contains(tab.id) && tab.id != model.tab && !tab.isOutsideTabList && !tab.isClosed {
            guard let webView = tab.webView, webView.window != nil, Self.isInPageCard(tab.pageHolder),
                  MiniPlayerLayout.keepsInWindow(playingSound: tab.isPlayingAudio, followed: false,
                                                 inFullScreen: webView.fullscreenState != .notInFullscreen) else { continue }
            keepInWindow(webView, of: tab)
        }
    }

    /// A tab's sound started or stopped. One playing while it's out of the window (started again from Now Playing,
    /// or by a page in the background) goes back in, out of sight, as one you leave playing does.
    func soundChanged() {
        guard let controller else { return }
        // Skip tabs another sharing window shows (#162).
        for tab in controller.tabManager.allTabs where tab.isPlayingAudio && !tab.isOutsideTabList && !tab.isClosed && tab.id != model.tab && !isOnScreen(tab)
            && controller.holds(tab) && !controller.tabManager.isShownElsewhere(tab) {
            guard let webView = tab.webView, webView.window == nil, tab.pageHolder?.superview == nil,
                  !parked.contains(where: { $0.webView === webView }) else { continue }
            keepInWindow(webView, of: tab)
        }
    }

    /// The page you just left hasn't said its video would follow, but plays one, can be heard, or was pressed in
    /// since it last spoke: it's asked until `secondLookLimit`, and its video shows the moment what it says
    /// qualifies, unless you've come back to the tab, left it again since, its page goes, or the player has taken
    /// another video meanwhile. An answer later than that changes nothing: a video never turns up long after you left.
    private func takeAfterLeaving(_ tab: Tab, after wait: TimeInterval = 0) {
        guard let webView = tab.webView as? BrowserWebView else { return }
        let frames = PageVideos.shared.frames(in: webView)
        let said = PageVideos.shared.reportedAt(in: webView)
        let leftAt = Date()
        let hasVideo = frames.contains { !$0.videos.isEmpty }
        // A player with no source until Play may not have sent even its first report.
        // Check once on a quick switch, without polling ordinary pages after a click.
        if !tab.isPlayingAudio, PageVideos.shared.playing(in: webView, any: true) == nil {
            guard !tab.isLeavingPage, let press = webView.pressedAt, press > (said ?? .distantPast),
                  hasVideo || leftAt.timeIntervalSince(press) <= Self.secondLookLimit else { return }
        }
        let probe = !hasVideo && !tab.isPlayingAudio
        // Out of the window a video won't start: kept in it, out of sight, for the second look, as a page you can hear is.
        let kept = !tab.isPlayingAudio && webView.window != nil && Self.isInPageCard(tab.pageHolder)
        if kept { keepInWindow(webView, of: tab, checkingForVideo: probe) }
        let id = tab.id, taken = model.tab
        let look = SecondLook(tab: tab, page: webView)
        secondLooks[id]?.cancel()
        secondLooks[id] = look
        Task { [weak self, weak tab] in
            var took = false
            defer {
                // A quick return and another leave can park the same page for a new look.
                if let self, self.secondLooks[id] === look {
                    self.secondLooks[id] = nil
                    if kept, !took, tab?.isPlayingAudio != true, !(tab.map(self.isOnScreen) ?? false) {
                        self.unpark { $0.webView === webView }
                    }
                }
            }
            var asked = Date.distantPast
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            while Date().timeIntervalSince(leftAt) < Self.secondLookLimit {
                // Its tab closed, its page went, or the player finished meanwhile: nothing more is asked of it.
                guard look.goesOn, let self, let tab, !self.isOnScreen(tab) else { return }
                // The page is asked again every 150 ms: a video just pressed may take a moment to start.
                if Date().timeIntervalSince(asked) >= 0.15 {
                    asked = Date()
                    let frames = PageVideos.shared.frames(in: webView)
                    if probe && frames.allSatisfy({ $0.videos.isEmpty }) {
                        guard await PageVideos.shared.run("report", [("onlyIfVideo", true)], in: nil, of: webView) as? Bool == true else { return }
                    } else if frames.isEmpty {
                        _ = await PageVideos.shared.run("report", in: nil, of: webView)
                    } else {
                        for frame in frames { _ = await PageVideos.shared.run("report", in: frame, of: webView) }
                    }
                    #if DEBUG
                    if Self.debugSecondLookDelay > 0 { try? await Task.sleep(for: .seconds(Self.debugSecondLookDelay)) }
                    #endif
                }
                guard look.goesOn, let controller = self.controller, self.model.tab == taken,
                      PictureInPicture.followsTabs, !self.isOnScreen(tab), controller.tabManager.tab(with: tab.id) === tab,
                      Date().timeIntervalSince(leftAt) <= Self.secondLookLimit else { return }
                // Its sound may reach the tab a moment after the video starts.
                if !Self.isSilenced(tab), controller.tabManager.selectedTab != nil, PageVideos.shared.followed(in: webView, leavingPage: tab.isLeavingPage) != nil {
                    #if DEBUG
                    debugLog("miniplayer shows the video \(Date().timeIntervalSince(leftAt)) s after leaving")
                    self.debugSecondLooks += 1
                    #endif
                    took = true
                    // In the window, out of sight, until the card takes it.
                    if !self.parked.contains(where: { $0.webView === webView }), webView.window != nil { self.keepInWindow(webView, of: tab) }
                    self.apply(self.model.switched(shown: Set(controller.tabsOnScreen.map(\.id)), playing: tab.id))
                    return
                }
                // Looked at again every other frame, so it shows as soon as the tab is heard.
                try? await Task.sleep(for: .milliseconds(30))
            }
        }
    }

    /// One leave's second look: its page is asked only while the tab is open and still shows that page, until it's
    /// called off as the page goes.
    @MainActor
    final class SecondLook {
        private weak var tab: Tab?
        private weak var page: WKWebView?
        private let document: Int
        private(set) var isCancelled = false

        init(tab: Tab, page: WKWebView) {
            self.tab = tab
            self.page = page
            document = tab.documentCommits
        }

        /// Its tab is open and still shows the page, and nothing called it off meanwhile.
        var goesOn: Bool { !isCancelled && tab?.isClosed == false && tab?.webView === page && tab?.documentCommits == document }

        func cancel() { isCancelled = true }
    }

    /// Its page is going (closed, asleep, or swapped for another): the second look stops asking it.
    func cancelSecondLook(for tab: Tab) {
        secondLooks[tab.id]?.cancel()
    }

    #if DEBUG
    /// Scripted checks: how many videos showed only after the page was asked again.
    private(set) var debugSecondLooks = 0
    #endif
    /// How long after you leave a tab its video may still follow.
    static let secondLookLimit: TimeInterval = 1
    /// How long you stay away from a tab before the card takes its page: back before that, the page was never touched.
    static let stayDelay: TimeInterval = 0.3
    /// The second looks waiting on tabs' videos, by tab: called off as a page goes or the player finishes.
    private var secondLooks: [UUID: SecondLook] = [:]
    /// When the tabs of the last switch were left, for `stayDelay`.
    private var leftAt: [UUID: DispatchTime] = [:]
    #if DEBUG
    /// Scripted checks: a page slow to answer.
    static var debugSecondLookDelay: TimeInterval = 0
    #endif

    /// Whether the now-playing row for `tab` offers Show Video: its page, off screen, plays a video with a picture that
    /// the card isn't showing.
    private func canShow(_ tab: Tab) -> Bool {
        guard !holds(tab), !tab.isClosed, !tab.isOutsideTabList, !isOnScreen(tab), let webView = tab.webView else { return false }
        return PageVideos.shared.playing(in: webView, any: true) != nil
    }

    static func reportingTab(for page: WKWebView, in manager: TabManager) -> Tab? {
        guard let tab = (page as? BrowserWebView)?.owner, tab.webView === page else { return nil }
        let member = if let id = tab.bookmarkID { manager.bookmarkTab(for: id) } else { manager.tab(with: tab.id) }
        return member === tab ? tab : nil
    }

    /// A page reported: its row offers Show Video, or stops offering it.
    private func showableChanged(in page: WKWebView) {
        guard let controller, let tab = Self.reportingTab(for: page, in: controller.tabManager) else { return }
        // A page here has a video: the next card's panel is made now, not as you switch.
        if PageVideos.shared.frames(in: page).contains(where: { !$0.videos.isEmpty }) { readyPanel() }
        let can = canShow(tab)
        guard can != showable.contains(tab.id) else { return }
        if can { showable.insert(tab.id) } else { showable.remove(tab.id) }
        controller.miniPlayerChanged()
    }

    /// Show Video on a row whose video the card isn't showing: that video goes into the player, whatever brought it
    /// to the page.
    private func showChosen(_ tab: Tab) {
        guard let controller, canShow(tab), controller.tabManager.selectedTab != nil else { return }
        chosen = tab.id
        defer { chosen = nil }
        apply(model.switched(shown: Set(controller.tabsOnScreen.map(\.id)), playing: tab.id))
    }
    /// The tab whose video you asked for with Show Video, while it starts.
    private var chosen: UUID?
    #if DEBUG
    var debugShowable: Set<UUID> { showable }
    func debugShowableChanged(_ tab: Tab) { if let webView = tab.webView { showableChanged(in: webView) } }
    #endif

    /// Keeps a page that's leaving the screen in the window, out of sight, until it stops playing (`park`).
    private func keepInWindow(_ webView: BrowserWebView, of tab: Tab, checkingForVideo: Bool = false) {
        guard let holder = tab.pageHolder else { return }
        park(webView, of: tab, frame: nil)
        tab.isKeptForSound = true
        tab.isCheckingForVideo = checkingForVideo
        parking.park(holder)
        parkedPageReported(webView)
    }

    /// Whether the tab is the one on screen in this window, or beside it in a split.
    private func isOnScreen(_ tab: Tab) -> Bool {
        controller?.tabsOnScreen.contains { $0 === tab } ?? false
    }

    /// Whether this tab's video would follow you out of it: its page is on screen, its tab is heard, and it plays
    /// a video with its sound on (`MiniPlayerLayout.followed`), not one it's leaving behind for a page on its way in.
    /// `anywhere`: scrolled out of view too, for leaving Zigzag (#691).
    private func follows(_ tab: Tab, anywhere: Bool = false) -> Bool {
        guard !tab.isOutsideTabList, !tab.isClosed, anywhere || !Self.isSilenced(tab), let webView = tab.webView, webView.window != nil, Self.isInPageCard(tab.pageHolder) else { return false }
        return PageVideos.shared.followed(in: webView, leavingPage: tab.isLeavingPage, anywhere: anywhere) != nil
    }

    /// A tab you can't hear, as its row's speaker has it: one you muted, or one playing no sound; or one playing only
    /// its own camera or microphone. Its video stays in its page.
    private static func isSilenced(_ tab: Tab) -> Bool {
        #if DEBUG
        // A test copy muted throughout, or one where any video follows, still shows the card.
        if DebugBridge.mutesEverything || ProcessInfo.processInfo.environment["ZIGZAG_MINI_ANY"] == "1" { return false }
        #endif
        return tab.isMuted || !tab.soundsForNowPlaying
    }

    /// Whether the page is shown in one of the window's page cards (not the mini player's), however
    /// deep in it its holder sits.
    private static func isInPageCard(_ holder: PageHolder?) -> Bool {
        var view = holder?.superview
        while let current = view {
            if current is PageCardView { return true }
            if current is MiniPlayerView { return false }
            view = current.superview
        }
        return false
    }

    /// Tabs came or went: one closed, or moved to another window, takes the player with it.
    func tabsChanged() {
        showable = showable.filter { id in controller?.tabManager.tab(with: id).map { !$0.isClosed } ?? false }
        unpark { entry in
            guard let tab = entry.tab, let webView = entry.webView else { return true }
            // Or that another sharing window has since shown (#162).
            let elsewhere = controller?.tabManager.store.isShared == true && webView.window != nil && webView.window !== controller?.window
                && webView.fullscreenState == .notInFullscreen
            return tab.isClosed || controller?.tabManager.tab(with: tab.id) !== tab || tab.webView !== webView || elsewhere
        }
        guard let id = model.tab else { return }
        // Still showing its picture, the page isn't in the card yet.
        if let tab, !tab.isClosed, controller?.tabManager.tab(with: id) === tab, let webView, tab.webView === webView,
           let card, isLive ? webView.isDescendant(of: card) : !isOnScreen(tab) { return }
        apply(model.lost(id))
    }

    /// Zigzag went to the background with `tab` playing a watched video on screen (`AutoPictureInPicture`): the video
    /// moves into the card and keeps playing over other apps. Not when the card already has a video. Returns whether it
    /// did.
    func takeOnLeaving(_ tab: Tab) -> Bool {
        guard model.tab == nil, card == nil, isOnScreen(tab), follows(tab, anywhere: true) else { return false }
        apply(model.left(tab.id))
        return holds(tab)
    }

    /// Back in Zigzag with the taken tab still on screen: its video returns to the page, still playing.
    func cameBack() {
        guard let tab, let controller, isOnScreen(tab) else { return }
        apply(model.switched(shown: Set(controller.tabsOnScreen.map(\.id)), playing: nil))
    }

    /// Its close button: the video stops, and the player goes.
    func close() {
        apply(model.close())
    }

    /// Returns to the tab (arrow, site name, double-click), switching spaces if needed; the playing video goes back
    /// into the page card. Finds the tab in any window (#333); closes the card if it's gone.
    func returnToTab() {
        guard let controller else { return }
        let home = Self.home(of: tab, here: controller, in: WindowManager.shared.controllers) { window, tab in
            !window.tabManager.isInvalidated && window.tabManager.tab(with: tab.id) === tab
        }
        guard let home, let tab else {
            close()
            return
        }
        // Moved to another window: give the page back first.
        if home !== controller { apply(model.lost(tab.id)) }
        home.tabManager.select(tab)
        // Already selected: select() changes nothing, so end the card here.
        if home === controller, model.tab == tab.id, isOnScreen(tab) {
            apply(model.switched(shown: Set(controller.tabsOnScreen.map(\.id)), playing: nil))
        }
        // From over another app, or a window put away in the Dock: the window comes forward with its tab.
        if let window = home.window {
            if window.isMiniaturized { window.deminiaturize(nil) }
            ComingForward.asks("the mini player's return")
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        }
    }

    /// The window holding the tab, this one first; nil if closed or in none.
    static func home<Window: AnyObject>(of tab: Tab?, here: Window, in windows: [Window], holds: (Window, Tab) -> Bool) -> Window? {
        guard let tab, !tab.isClosed else { return nil }
        if holds(here, tab) { return here }
        return windows.first { $0 !== here && holds($0, tab) }
    }

    /// Its window is closing: the card goes with it, and minimized videos' pages too.
    func windowClosing() {
        unpark { _ in true }
        guard let id = model.tab else { return }
        windowIsClosing = true
        defer { windowIsClosing = false }
        apply(model.lost(id))
    }
    /// While its window closes: the keyboard isn't handed back to it.
    private var windowIsClosing = false

    /// Its minimize button: the card goes and the video plays on in its tab, out of sight; the sidebar's now-playing
    /// row goes back to it.
    func minimize() {
        apply(model.minimize())
    }

    /// Undo of Turn Off Mini Player: the video it was showing goes back into the player, as when you left its tab,
    /// unless you've gone to that tab meanwhile.
    private func bringBack(_ id: UUID?) {
        guard let id, model.tab == nil, let controller, let tab = controller.tabManager.tab(with: id),
              let current = controller.tabManager.selectedTab else { return }
        let shown = Set(controller.tabManager.panes(of: current).map(\.id))
        guard !shown.contains(id) else { return }
        apply(model.switched(shown: shown, playing: tab.id))
    }

    /// Right-click on the card: its buttons by name, and turning the mini player off. Docked, it's drawn as the
    /// rows' own menus are, with their icons.
    private func menu() -> NSMenu? {
        guard let card, tab != nil else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        typealias S = SidebarMenus.Symbol
        let icon: (String) -> String? = { [isDocked = card.isDocked] in isDocked ? $0 : nil }
        menu.addItem(SidebarMenus.Item(String(localized: "Back to \(card.siteName)", comment: "Tooltip of the mini player's site name: goes back to the tab its video is from. The placeholder is a domain, like youtube.com."), symbol: icon(S.showTab)) { [weak self] in
            self?.returnToTab()
        })
        menu.addItem(SidebarMenus.Item(card.isPlaying ? String(localized: "Pause", comment: "Tooltip of the mini player's play button while the video plays.")
                                       : String(localized: "Play", comment: "Tooltip of the mini player's play button while the video is paused."),
                                       symbol: icon(card.isPlaying ? S.pause : S.play)) { [weak self] in
            self?.command("toggle")
        })
        for (action, title) in [(MediaSessionActions.Action.previous, String(localized: "Previous Video", comment: "Tooltip, VoiceOver name and menu item of the mini player's button that goes to the page's previous video, shown when the site offers one.")),
                                (.next, String(localized: "Next Video", comment: "Tooltip, VoiceOver name and menu item of the mini player's button that goes to the page's next video, shown when the site offers one."))]
        where card.tracks.contains(action) {
            menu.addItem(SidebarMenus.Item(title, symbol: icon(action == .next ? "forward.end" : "backward.end")) { [weak self] in self?.track(action) })
        }
        menu.addItem(.separator())
        if let tab, let control = dockControl(for: tab), control != .show {
            menu.addItem(SidebarMenus.Item(NowPlayingView.dockTitle(control), symbol: icon(NowPlayingView.dockSymbol(control))) { [weak self, weak tab] in
                if let tab { self?.pressDockControl(for: tab) }
            })
        }
        menu.addItem(SidebarMenus.Item(String(localized: "Minimize", comment: "Tooltip of the mini player's button that hides it; the video keeps playing in its tab."), symbol: icon("minus")) { [weak self] in
            self?.minimizePressed()
        })
        menu.addItem(SidebarMenus.Item(String(localized: "Close", comment: "Tooltip of the mini player's close button: stops the video and closes the player."), symbol: icon(S.close)) { [weak self] in
            self?.close()
        })
        // Taken when Zigzag went to the background with its tab on screen: that's the other Settings › Tabs switch.
        if let tab, isOnScreen(tab) { return menu }
        menu.addItem(.separator())
        menu.addItem(SidebarMenus.Item(String(localized: "Turn Off Mini Player", comment: "Item in the mini player's right-click menu: videos stop following you into a mini player when you switch tabs (Settings › Tabs)."), symbol: icon("pip.remove")) { [weak self] in
            self?.turnOff()
        })
        return menu
    }

    /// Videos stop following you out of their tabs, as with the setting off. This one plays on in its tab, out of
    /// sight, as minimized; a toast says where the setting is, and takes it back.
    func turnOff() {
        let id = model.tab
        PictureInPicture.followsTabs = false
        minimize()
        guard let controller else { return }
        Toast.show(String(localized: "Mini player is off. Turn it on again in Settings › Tabs.", comment: "Toast after turning off the mini player from its menu. Settings › Tabs is where its setting is."),
                   symbol: "pip.remove",
                   action: (String(localized: "Undo", comment: "Button in a toast: takes back what was just done."), { [weak self] in
                       PictureInPicture.followsTabs = true
                       // The player comes back for the video it was showing, not only for the next one.
                       self?.bringBack(id)
                   }),
                   duration: Toast.undoDuration, in: controller)
    }

    private func apply(_ steps: [MiniPlayerModel.Step]) {
        for step in steps {
            switch step {
            case .show(let id):
                if let tab = controller?.tabManager.tab(with: id) { start(tab) }
            case .pause:
                pause()
            case .end:
                finish(closing: steps.contains { if case .pause = $0 { true } else { false } })
            case .hide:
                finish(closing: true, parking: true)
            }
        }
    }

    // MARK: Showing and going

    #if DEBUG
    /// Scripted checks: called as the card for a video has just been made.
    var debugStarted: (() -> Void)?
    #endif

    #if DEBUG
    /// How long the last `start` held the main thread, in seconds, and the thread's own time in it (what other
    /// work on the Mac doesn't add to).
    private(set) var debugStartTime: TimeInterval = 0
    private(set) var debugStartCPU: TimeInterval = 0
    #endif

    private func start(_ tab: Tab) {
        // Discovery may have needed a second look. Count from the start of card setup.
        let previewDeadline = DispatchTime.now() + Self.stillWait
        #if DEBUG
        let began = CACurrentMediaTime(), cpu = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        defer {
            debugStartTime = CACurrentMediaTime() - began
            debugStartCPU = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - cpu) / 1e9
        }
        #endif
        // A tab still on screen is only taken on leaving Zigzag, where its video may be scrolled out of view (#691).
        let onScreen = isOnScreen(tab)
        let found = chosen == tab.id ? tab.webView.flatMap { PageVideos.shared.playing(in: $0, any: true) }
            : tab.webView.flatMap { PageVideos.shared.followed(in: $0, leavingPage: tab.isLeavingPage, anywhere: onScreen) }
        guard let controller, let webView = tab.webView, tab.pageHolder != nil, let (frame, video) = found else {
            _ = model.lost(tab.id)
            return
        }
        self.tab = tab
        self.webView = webView
        frameID = frame.id
        videoIndex = video.index
        self.video = video
        frameOrigin = .zero
        frameFound = nil
        wasChosen = chosen == tab.id || onScreen

        // Made ahead with the panel (`readyPanel`): making one can take more than a frame.
        let card = spareCard ?? MiniPlayerView()
        spareCard = nil
        card.siteName = Self.siteName(tab.url)
        card.onBack = { [weak self] in self?.returnToTab() }
        card.onClose = { [weak self] in self?.close() }
        card.onMinimize = { [weak self] in self?.minimizePressed() }
        card.onDock = { [weak self] in self?.pressCardDock() }
        card.onToggle = { [weak self] in self?.command("toggle") }
        card.onSeek = { [weak self] by in self?.command("seek", [("by", by)]) }
        card.onSeekTo = { [weak self] fraction in self?.command("seekTo", [("f", fraction)]) }
        card.onTrack = { [weak self] action in self?.track(action) }
        card.onMoved = { [weak self] in self?.dropped() }
        card.onResize = { [weak self] in self?.place() }
        card.onResized = { [weak self] in self?.resized() }
        // A tab's hover preview never stays over the card you're on.
        card.onPointer = { [weak self] in self?.controller?.previews.hide() }
        card.onMenu = { [weak self] in self?.menu() }
        self.card = card
        // Made ahead of time and used again (`readyPanel`): making a window waits on the window server, which a
        // switch never should.
        let panel = freePanel ?? madePanel()
        self.panel = panel
        isLive = false
        showsLive = false
        isDocked = false
        isDocking = false
        isFolded = false
        couldDock = false
        // Out of sight until it has its picture (`reveal`), a frame or two on.
        hiddenCard = card
        // Dock directly so AppKit doesn't move every control through a second window.
        controller.sidebar.layoutSubtreeIfNeeded()
        if shouldDock { dock(animated: true) } else { panel.take(card) }
        Tokens.Motion.withoutAnimation { card.layer?.opacity = 0 }
        // Its row took the room it needed: it floats.
        if isDocked, !shouldDock { undock(animated: false) }
        place()
        card.update(video)
        watchWindow()
        tokens = [
            PageVideos.shared.reported.observe { [weak self, weak webView] page in
                guard let self, page === webView else { return }
                self.pageReported()
            },
            MediaSessionActions.shared.changed.observe { [weak self, weak webView] page in
                guard let self, page === webView, self.isLive else { return }
                self.askTracks()
            },
            tab.changed.observe { [weak self, weak tab] change in
                guard let self, let tab else { return }
                if change == .url { self.card?.siteName = Self.siteName(tab.url); if self.isLive { self.askTracks() } }
                guard change == .webView || change == .url else { return }
                if tab.webView !== self.webView { self.apply(self.model.lost(tab.id)) }
            },
        ]
        if onScreen {
            // Leaving Zigzag: its page goes into the card at once.
            take()
            showLive(card)
        } else {
            // A still of the video stands in until its page is in the card.
            showsPicture()
            #if DEBUG
            debugStillTook = nil
            #endif
            takeStill(in: webView, for: card)
            // Give WebKit at least one frame even if layout took the whole wait.
            // A queued snapshot gets one turn before the placeholder appears.
            let deadline = max(previewDeadline, .now() + .milliseconds(16))
            DispatchQueue.main.asyncAfter(deadline: deadline) { [weak self, weak card] in
                DispatchQueue.main.async { [weak self, weak card] in
                    if let card { self?.reveal(card) }
                }
            }
            // Asked for from its row, its page comes at once; otherwise once you've stayed away.
            let takeDeadline = leftAt[tab.id].map { $0 + Self.stayDelay } ?? .now()
            if chosen == tab.id || takeDeadline <= .now() {
                take()
            } else {
                let work = DispatchWorkItem { [weak self, weak card, weak tab] in
                    guard let self, let card, self.card === card, let tab else { return }
                    // Paused, muted or gone since, or its tab somehow on screen: the card goes, the page untouched.
                    guard !self.isOnScreen(tab), PageVideos.shared.followed(in: webView, leavingPage: tab.isLeavingPage) != nil else {
                        self.apply(self.model.lost(tab.id))
                        return
                    }
                    self.take()
                }
                takeWait = work
                DispatchQueue.main.asyncAfter(deadline: takeDeadline, execute: work)
            }
        }
        controller.miniPlayerChanged()
        #if DEBUG
        debugStarted?()
        #endif
    }

    /// The panels made for this window's cards: one is used again once its card has gone.
    private var panels: [MiniPlayerPanel] = []
    private var freePanel: MiniPlayerPanel? { panels.first { !$0.isVisible && $0.contentView?.subviews.isEmpty == true } }

    private func madePanel() -> MiniPlayerPanel {
        let panel = MiniPlayerPanel()
        panels.append(panel)
        return panel
    }

    /// A panel made ahead of the first card, once a page here has a video.
    private func readyPanel() {
        guard panels.isEmpty || spareCard == nil, !makingPanel else { return }
        makingPanel = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.makingPanel = false
            if self.panels.isEmpty { _ = self.madePanel() }
            if self.spareCard == nil { self.spareCard = MiniPlayerView() }
        }
    }
    /// The next card, made ahead with its panel.
    private var spareCard: MiniPlayerView?
    private var makingPanel = false

    /// The card was asked for (Show Video) or taken as you left Zigzag: its video needn't be one that follows.
    private var wasChosen = false
    /// The page is in the card; until then the card shows a still of its video (`take`).
    private(set) var isLive = false
    /// The take waiting for you to stay away (`stayDelay`).
    private var takeWait: DispatchWorkItem?
    /// The longest the card waits for its still before it shows without one.
    static let stillWait: TimeInterval = 0.07
    /// The longest the still covers a page that doesn't answer.
    static let revealWait: TimeInterval = 0.3

    /// A picture of the video as its page shows it now, cropped to it: the card's first picture. The page is asked
    /// where the video is first, so a page scrolled since it last spoke never gives a slice of something else.
    private func takeStill(in webView: WKWebView, for card: MiniPlayerView) {
        guard webView.window != nil, let frame = currentFrame else { return }
        let index = videoIndex, generation = cardGeneration
        Task { @MainActor [weak self] in
            _ = await PageVideos.shared.run("report", in: frame, of: webView)
            guard let self, self.cardGeneration == generation, !self.isLive, self.videoIndex == index, let fresh = self.currentFrame,
                  let video = fresh.videos.first(where: { $0.index == index }),
                  MiniPlayerLayout.showsPicture(video, inFrame: false, frameFound: true) else { return }
            var origin = CGPoint.zero
            if !fresh.isMain {
                // A frame's video: where the frame is in its page.
                guard let found = await PageVideos.shared.origin(of: fresh, in: webView), self.cardGeneration == generation, !self.isLive else { return }
                origin = found
                self.frameOrigin = found
            }
            self.video = video
            self.place()
            let whole = Self.pictureRect(of: video, origin: origin, viewport: fresh.viewport, in: webView)
            let seen = Self.pictureRect(of: video, origin: origin, viewport: fresh.viewport, in: webView, seen: true).intersection(webView.bounds)
            guard !seen.isNull, seen.width >= 1, seen.height >= 1, whole.width >= 1, whole.height >= 1 else { return }
            // Where the part on screen lies in the whole picture, 0 to 1 from its top left.
            let part = CGRect(x: (seen.minX - whole.minX) / whole.width, y: (seen.minY - whole.minY) / whole.height,
                              width: seen.width / whole.width, height: seen.height / whole.height)
            let config = WKSnapshotConfiguration()
            config.afterScreenUpdates = false
            config.rect = seen
            config.snapshotWidth = NSNumber(value: Double(min(seen.width, MiniPlayerLayout.maximumWidth)))
            #if DEBUG
            self.debugStillsAsked += 1
            #endif
            webView.takeSnapshot(with: config, completionHandler: Self.stillHandler(for: self, generation: generation, part: part))
        }
    }

    /// What WebKit calls with the still. WebKit may call it from inside its own work, a closing page's teardown
    /// among it (with no picture): it keeps the picture and nothing else, and the player looks at it on the next
    /// turn of the main loop, by the card's generation.
    nonisolated static func stillHandler(for player: MiniPlayer, generation: Int, part: CGRect) -> @Sendable (NSImage?, (any Error)?) -> Void {
        let asked = Date()
        return { [weak player] image, _ in
            let still = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            let came = Date().timeIntervalSince(asked)
            let deliver = { @MainActor [weak player] in player?.stillCame(still, part: part, generation: generation, took: came) }
            #if DEBUG
            let delay = MiniPlayer.debugStillDelay
            if delay > 0 { DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated(deliver) }; return }
            #endif
            DispatchQueue.main.async { MainActor.assumeIsolated(deliver) }
        }
    }

    /// The still came: used only by the card it was taken for, while that card still waits for its picture.
    private func stillCame(_ still: CGImage?, part: CGRect, generation: Int, took: TimeInterval) {
        guard cardGeneration == generation, let card else {
            #if DEBUG
            debugStillsDropped += 1
            #endif
            return
        }
        #if DEBUG
        debugStillsUsed += 1
        debugStillTook = still == nil ? nil : took
        #endif
        // Its page already shows, or the dark card does: nothing changes under the eye.
        guard let still, !showsLive, hiddenCard === card else { return }
        card.setStill(still, part: part, animated: false)
        showsPicture()
        reveal(card)
    }
    #if DEBUG
    /// Scripted checks: a still slow to come.
    nonisolated(unsafe) static var debugStillDelay: TimeInterval = 0
    /// Scripted checks: how long the last still took; nil when none could be made.
    private(set) var debugStillTook: TimeInterval?
    /// Scripted checks: stills asked of WebKit, and those that came for the card up or for one gone.
    private(set) var debugStillsAsked = 0
    private(set) var debugStillsUsed = 0
    private(set) var debugStillsDropped = 0
    /// Scripted checks: a still as WebKit would give it, for the card up now.
    func debugStillHandler() -> @Sendable (NSImage?, (any Error)?) -> Void {
        Self.stillHandler(for: self, generation: cardGeneration, part: CGRect(x: 0, y: 0, width: 1, height: 1))
    }
    #endif

    /// The card shows its page, the still gone from over it.
    private var showsLive = false

    /// The card takes its tab's page: moved in and scaled so only its video shows, under the still until the page
    /// shows the video alone.
    private func take() {
        takeWait?.cancel()
        takeWait = nil
        guard !isLive else { return }
        guard let tab, let card, let webView, let holder = tab.pageHolder, let frame = currentFrame, let video else {
            // Its page or its video's frame is gone: a card left up would show a still with nothing behind it.
            if card != nil, let id = model.tab { apply(model.lost(id)) }
            return
        }
        // Docked, the rows make room now, under the card where it already shows.
        if isDocked, let sidebar = controller?.sidebar, sidebar.playerDock.isOverlay {
            sidebar.playerDock.isOverlay = false
            sidebar.dockChanged(animated: hiddenCard !== card)
        }
        unpark { $0.tab === tab }
        card.adopt(holder)
        card.needsLayout = true
        tab.isInMiniPlayer = true
        tab.isKeptForSound = false
        isLive = true
        showsLive = false
        place()
        #if DEBUG
        debugTaken?()
        #endif
        // Into view if you'd scrolled past it, then reporting four times a second while it's here.
        Task { [weak self] in
            guard let self, self.webView === webView else { return }
            if !frame.isMain {
                let origin = await PageVideos.shared.origin(of: frame, in: webView)
                // Let go of meanwhile: the page is told nothing more, so `finish` has the last word.
                guard self.card === card else { return }
                self.frameFound = origin != nil
                if let origin { self.frameOrigin = origin; self.place() }
                self.showsPicture()
            }
            _ = await PageVideos.shared.run("reveal", [("i", video.index)], in: frame, of: webView)
            guard self.card === card else { return }
            // The still goes once the page shows only the video: never the site's controls over it first.
            await self.isolateNow()
            guard self.card === card else { return }
            await Self.drawn(webView)
            guard self.card === card else { return }
            self.showLive(card)
            _ = await PageVideos.shared.run("watch", [("on", !self.isFolded)], in: frame, of: webView)
            self.isolate()
            self.askTracks()
        }
        // Should the page not answer, it shows anyway.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.revealWait) { [weak self, weak card] in
            if let card { self?.showLive(card) }
        }
    }

    /// Waits for the page's next frame on screen, half a second at most.
    private static func drawn(_ webView: WKWebView) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            var called = false
            let once = { if !called { called = true; continuation.resume() } }
            let next = NSSelectorFromString("_doAfterNextPresentationUpdate:")
            if webView.responds(to: next), webView.window != nil {
                let presented: @convention(block) () -> Void = { MainActor.assumeIsolated { once() } }
                webView.perform(next, with: presented)
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + (webView.window == nil ? 0 : 0.5)) { once() }
        }
    }

    /// The page shows in the card: the still fades from over it, and the card shows if it hasn't yet.
    private func showLive(_ card: MiniPlayerView) {
        guard self.card === card, isLive, !showsLive else { return }
        #if DEBUG
        if debugRevealHeld { return }
        #endif
        showsLive = true
        // Seen already, the still or the dark card fades from over the page.
        card.fadesToPicture = hiddenCard !== card
        showsPicture()
        card.fadesToPicture = false
        card.setStill(nil, animated: hiddenCard !== card)
        reveal(card)
    }

    private func hasKeyboard(_ panel: NSWindow) -> Bool {
        #if DEBUG
        if debugHasKeyboardInFront { return true }
        #endif
        return panel.isKeyWindow
    }

    private var isAppInFront: Bool {
        #if DEBUG
        if debugHasKeyboardInFront { return true }
        #endif
        return NSApp.isActive
    }
    #if DEBUG
    /// Tests count the card as having the keyboard with Zigzag in front, which a test host never is.
    var debugHasKeyboardInFront = false
    #endif

    /// The card waiting to show (`start`).
    private weak var hiddenCard: MiniPlayerView?

    /// The card fades in at its place and size, in the sidebar or floating.
    private func reveal(_ card: MiniPlayerView) {
        guard hiddenCard === card else { return }
        #if DEBUG
        if debugRevealHeld { return }
        #endif
        hiddenCard = nil
        // Closed or replaced meanwhile: it goes as it is, unseen.
        guard self.card === card, !card.isGoing else { return }
        if !card.isDocked { panel?.orderFrontRegardless() }
        // Docked, out of its row; floating, in place.
        Tokens.Motion.present(card, from: .point(CGPoint(x: 0.5, y: card.isDocked ? 1 : 0.5)), entering: true)
        #if DEBUG
        debugLog("miniplayer shows at \(card.globalFrame), \(card.isDocked ? "docked" : "floating"), \(card.hasStill ? "a still" : isLive ? "its page" : "no picture")")
        debugRevealed?()
        #endif
    }
    #if DEBUG
    /// Scripted checks: the card waits to show until `debugReveal`.
    var debugRevealHeld = false
    var debugCardHidden: Bool { hiddenCard != nil }
    /// Scripted checks: called once the card's fade has been scheduled.
    var debugRevealed: (() -> Void)?
    /// Scripted checks: called as the card takes its page, the page not yet told.
    var debugTaken: (() -> Void)?
    /// Scripted checks: the page shows in the card, the still gone.
    var debugShowsLive: Bool { showsLive }
    func debugReveal() {
        debugRevealHeld = false
        if let hiddenCard { reveal(hiddenCard) }
        if let card, isLive { showLive(card) }
    }
    #endif

    /// Lets the page go. Coming back to its tab, it's put back in the page card next, and scrolled back to where you
    /// left it; closed, the card fades as it goes. `parking`: minimized, the page stays in the window, out of sight,
    /// so its video plays on even with no sound (`park`).
    private func finish(closing: Bool, parking: Bool = false) {
        // Taken on leaving with its tab still on screen: return the page to its card, never park it.
        let onScreen = tab.map(isOnScreen) ?? false
        // Still showing its picture, the page was never touched: it stays where it is, as it is.
        let live = isLive
        let parking = parking && !onScreen && live
        lostWait?.cancel()
        lostWait = nil
        takeWait?.cancel()
        takeWait = nil
        for look in secondLooks.values { look.cancel() }
        tokens = []
        let webView = live ? webView : nil, frame = currentFrame, isolated = isolatedFrame
        isolatedFrame = nil
        // Its video gone while you're still away from its tab (a playlist between two songs, most often): the card
        // goes, but the page stays in the window, out of sight, so the next song can load and play (#199).
        let keeps = !closing && !parking && !windowIsClosing && webView != nil && tab.map { tab in
            !tab.isClosed && controller?.tabManager.tab(with: tab.id) === tab && tab.webView === webView && !isOnScreen(tab)
        } ?? false
        if let webView {
            Task {
                // The page whole again first: it's going back on screen.
                if let isolated { await Self.unisolate(isolated, in: webView) }
                guard let frame else { return }
                _ = await PageVideos.shared.run("watch", [("on", false)], in: frame, of: webView)
                // Parked, the video stays in view in its page (one scrolled out of it may be paused): the page is
                // scrolled back as it's let go of.
                if !parking { _ = await PageVideos.shared.run("restore", in: frame, of: webView) }
            }
        }
        if parking || keeps, let tab, let webView {
            park(webView, of: tab, frame: currentFrame)
        } else if live || !parked.contains(where: { $0.tab === tab }) {
            tab?.isInMiniPlayer = false
        }
        // It had the keyboard: back to the page you're on, in its window, when Zigzag is the app you're in. Not to a
        // window that's closing: the Mac picks the next one. Nor to one out of sight, which would come out of the Dock
        // or take you to its desktop (#1033).
        if let panel, hasKeyboard(panel), !windowIsClosing, let browser = controller?.window {
            if isAppInFront, Self.isShowing(browser) {
                ComingForward.asks("the mini player going")
                browser.makeKeyAndOrderFront(nil)
            }
            browser.makeFirstResponder(controller?.tabManager.selectedTab?.webView)
        }
        windowWatch.forEach(NotificationCenter.default.removeObserver)
        windowWatch = []
        if let spaceWatch { NSWorkspace.shared.notificationCenter.removeObserver(spaceWatch) }
        spaceWatch = nil
        panel = nil
        if let card {
            if hiddenCard === card {
                // Never shown: it goes unseen.
                if let holder = card.release(), parking || keeps { self.parking.park(holder) }
                card.dismiss()
            } else if closing || !live {
                // Not yet holding its page, it has nothing to give back at once: it goes in its short fade.
                card.disappear(handOff: parking ? { [weak self] holder in
                    guard let self, self.parked.contains(where: { $0.holder === holder }) else { return }
                    self.parking.park(holder)
                } : nil)
            } else {
                if let holder = card.release(), keeps { self.parking.park(holder) }
                card.dismiss()
            }
        }
        if parking, let index = parked.indices.last { parked[index].card = card }
        // Gone on its way into the dock: the room kept for it goes too, or an empty slot would stay over the rows.
        if let dock = controller?.sidebar.playerDock, isDocking || (dock.isReserved && dock.card == nil) { dock.release() }
        isDocked = false
        isDocking = false
        // Not live first, so unfolding doesn't tell the page to watch again after it was told to stop.
        isLive = false
        isFolded = false
        showsLive = false
        card = nil
        tab = nil
        self.webView = nil
        frameID = nil
        video = nil
        if keeps, let webView { parkedPageReported(webView) }
        if onScreen, let webView { controller?.miniPlayerGaveBack(webView) }
        controller?.miniPlayerChanged()
    }

    // MARK: Minimized

    /// Keeps a page in the window, out of sight (a minimized video's, or one you left playing sound), until you go to
    /// its tab, it closes, its tab gets a new page, or nothing in it has played for a while. WebKit pauses a muted or
    /// silent video in a page that isn't in a window (only sound plays on there), and won't load or start the next
    /// song of a playlist there; in the window, however small and hidden, its page counts as on screen and plays on.
    /// The tab stays awake meanwhile.
    private func park(_ webView: BrowserWebView, of tab: Tab, frame: PageVideos.Frame?) {
        unpark { $0.webView === webView }
        let tokens = [
            PageVideos.shared.reported.observe { [weak self, weak webView] page in
                guard let self, let webView, page === webView else { return }
                self.parkedPageReported(webView)
            },
            tab.changed.observe { [weak self, weak tab, weak webView] change in
                guard let self, let tab else { return }
                if change == .audio, let webView { self.parkedPageReported(webView) }
                guard change == .webView, tab.webView !== webView else { return }
                self.unpark { $0.tab === tab }
            },
        ]
        parked.append(Parked(tab: tab, webView: webView, holder: tab.pageHolder, frame: frame, tokens: tokens))
        tab.isInMiniPlayer = true
        tab.isKeptForSound = false
    }

    /// A parked page stopped playing (paused from Now Playing, ended): with nothing playing again for a while, long
    /// enough for a playlist's next song (`MiniPlayerLayout.nextItemWait`), the page is let go of, as it would be with
    /// no mini player.
    private func parkedPageReported(_ webView: BrowserWebView) {
        guard let index = parked.firstIndex(where: { $0.webView === webView }) else { return }
        if Self.playsOn(webView, of: parked[index].tab) {
            parked[index].tab?.isCheckingForVideo = false
            parked[index].stopped?.cancel()
            parked[index].stopped = nil
            return
        }
        guard parked[index].stopped == nil else { return }
        let wait = DispatchWorkItem { [weak self, weak webView] in
            guard let self, let webView, let index = self.parked.firstIndex(where: { $0.webView === webView }) else { return }
            self.parked[index].stopped = nil
            guard !Self.playsOn(webView, of: self.parked[index].tab) else { return }
            self.unpark { $0.webView === webView }
        }
        parked[index].stopped = wait
        DispatchQueue.main.asyncAfter(deadline: .now() + MiniPlayerLayout.nextItemWait, execute: wait)
    }

    /// Whether a parked page still plays: a video, or any sound.
    private static func playsOn(_ webView: BrowserWebView, of tab: Tab?) -> Bool {
        tab?.isPlayingAudio == true || PageVideos.shared.playing(in: webView, any: true) != nil
    }

    /// Lets go of the parked pages that `which` picks: out of the window (or into the page card that's about to take
    /// them), scrolled back to where you left them.
    private func unpark(_ which: (Parked) -> Bool) {
        let going = parked.filter(which)
        guard !going.isEmpty else { return }
        parked.removeAll(where: which)
        for entry in going {
            entry.tab?.isCheckingForVideo = false
            entry.stopped?.cancel()
            entry.card?.release()
            if let holder = entry.holder { parking.release(holder) }
            if entry.tab?.id != model.tab {
                entry.tab?.isInMiniPlayer = false
                entry.tab?.isKeptForSound = false
            }
            guard let webView = entry.webView else { continue }
            if let frame = entry.frame { Task { _ = await PageVideos.shared.run("restore", in: frame, of: webView) } }
        }
    }

    private func pause() {
        guard let webView else { return }
        if let frame = currentFrame {
            let index = videoIndex
            Task { _ = await PageVideos.shared.run("pause", [("i", index)], in: frame, of: webView) }
        } else {
            webView.pauseAllMediaPlayback(completionHandler: nil)
        }
    }

    /// Shows only the video in its page (the site's own controls and overlays, and the page around it, made
    /// invisible), and with a frame's video, only that frame in the page. Called as the page reports; the same video
    /// again changes nothing, and a new one (the page replaced it, an ad ended) is shown alone in its place.
    private func isolate() {
        Task { [weak self] in await self?.isolateNow() }
    }

    private func isolateNow() async {
        guard let webView, let frame = currentFrame else { return }
        let index = videoIndex, origin = frameOrigin, previous = isolatedFrame
        isolatedFrame = frame
        if let previous, previous.id != frame.id { await Self.unisolate(previous, in: webView) }
        guard self.webView === webView else { return }
        _ = await PageVideos.shared.run("isolate", [("i", index)], in: frame, of: webView)
        guard !frame.isMain, self.webView === webView else { return }
        _ = await PageVideos.shared.run("isolateFrame", [("x", origin.x), ("y", origin.y)], in: nil, of: webView)
    }

    /// The page exactly as it was: the frame's video, and the page around a frame.
    private static func unisolate(_ frame: PageVideos.Frame, in webView: WKWebView) async {
        _ = await PageVideos.shared.run("unisolate", in: frame, of: webView)
        if !frame.isMain { _ = await PageVideos.shared.run("unisolate", in: nil, of: webView) }
    }

    /// Asks the video's frame which of its own previous and next it has set, for the card's buttons.
    private func askTracks() {
        guard let webView, let frame = currentFrame else { return }
        Task { [weak self] in
            let tracks = await MediaSessionActions.shared.actions(in: frame.info, of: webView)
            guard let self, self.webView === webView, self.frameID == frame.id else { return }
            self.card?.setTracks(tracks)
        }
    }

    /// Previous or Next: the page's own handler runs in the video's frame, as a press of yours.
    private func track(_ action: MediaSessionActions.Action) {
        if !isLive, card != nil { take() }
        guard let webView, let frame = currentFrame else { return }
        Task {
            await MediaSessionActions.shared.run(action, in: frame.info, of: webView)
            _ = await PageVideos.shared.run("report", in: frame, of: webView)
        }
    }

    private func command(_ name: String, _ arguments: [(String, Any)] = []) {
        // Pressed before its page is in: the page comes in now, so the card shows what the press did.
        if !isLive, card != nil { take() }
        guard let webView, let frame = currentFrame else { return }
        let all = [("i", videoIndex as Any)] + arguments
        Task {
            _ = await PageVideos.shared.run(name, all, in: frame, of: webView)
            _ = await PageVideos.shared.run("report", in: frame, of: webView)
        }
    }

    /// `tab`'s video is in the card, playing or paused.
    func holds(_ tab: Tab) -> Bool { self.tab === tab && card != nil }

    /// `tab`'s video is in the card and playing (muted or silent counts).
    func isPlaying(_ tab: Tab) -> Bool { holds(tab) && video?.isPlaying == true }

    /// Toggles `tab`'s video if it's in the card, like the card's button. False otherwise.
    func togglePlayback(of tab: Tab) -> Bool {
        guard holds(tab), currentFrame != nil else { return false }
        command("toggle")
        return true
    }

    private var currentFrame: PageVideos.Frame? {
        guard let webView, let frameID else { return nil }
        return PageVideos.shared.frames(in: webView).first { $0.id == frameID }
    }

    // MARK: Following the page

    /// The page said something about its videos: the card follows the video's place, shape and time. No video for a
    /// couple of seconds (the page went somewhere else), or the page floats it itself, and the player goes.
    private func pageReported() {
        guard let webView, let tab else { return }
        guard isLive else {
            // Until its page is in the card, the page is left alone; one that says its video no longer follows
            // (paused, muted, gone) takes the card away.
            if !wasChosen, PageVideos.shared.followed(in: webView, leavingPage: tab.isLeavingPage) == nil { apply(model.lost(tab.id)) }
            return
        }
        if PageVideos.shared.isPresentingItself(webView) { apply(model.lost(tab.id)); return }
        let frame = currentFrame
        // Another video playing on the page (the next one in a feed).
        let elsewhere = PageVideos.shared.playing(in: webView).flatMap { found in
            found.frame.id == frameID && found.video.index == videoIndex ? nil : found
        }
        let found = frame.flatMap { frame -> PageVideo? in
            if let same = frame.videos.first(where: { $0.index == videoIndex }), same.natural.width > 0 {
                return MiniPlayerLayout.keeps(same, whilePlaying: elsewhere?.video) ? same : nil
            }
            return elsewhere == nil ? MiniPlayerLayout.choose(frame.videos, viewport: frame.viewport, by: MiniPlayerLayout.carriesOn) : nil
        } ?? elsewhere.map { found in
            if found.frame.id != frameID {
                frameID = found.frame.id
                // Another frame, or the page loaded again, hasn't been told to report as it plays.
                watchPage()
                // The one it leaves stops, or it would report four times a second for as long as its page is open.
                if let frame { Task { _ = await PageVideos.shared.run("watch", [("on", false)], in: frame, of: webView) } }
            }
            frameOrigin = .zero
            // Another frame's video: its own previous and next.
            askTracks()
            frameFound = nil
            return found.video
        }
        guard let found else {
            if lostWait == nil {
                let wait = DispatchWorkItem { [weak self] in
                    guard let self, let id = self.model.tab else { return }
                    self.apply(self.model.lost(id))
                }
                lostWait = wait
                DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: wait)
            }
            return
        }
        lostWait?.cancel()
        lostWait = nil
        videoIndex = found.index
        let wasPlaying = video?.isPlaying
        video = found
        card?.update(found)
        showsPicture()
        // Played or paused from the page, card or media key: update Now Playing.
        if wasPlaying != found.isPlaying { controller?.miniPlayerChanged() }
        place()
        isolate()
        // A frame moves with its page: its place is asked again as it reports.
        if let frame = currentFrame, !frame.isMain {
            Task { [weak self] in
                let origin = await PageVideos.shared.origin(of: frame, in: webView)
                guard let self, self.webView === webView else { return }
                self.frameFound = origin != nil
                if let origin, origin != self.frameOrigin { self.frameOrigin = origin; self.place() }
                self.showsPicture()
            }
        }
    }

    /// The page reports four times a second while its video plays in the card, and not while it's folded out of sight.
    private func watchPage() {
        guard isLive, let webView, let frame = currentFrame else { return }
        let on = !isFolded
        Task { _ = await PageVideos.shared.run("watch", [("on", on)], in: frame, of: webView) }
    }

    /// A picture the card can't show (protected, or in a frame not found in the page) gives way to the site's name
    /// on a calm dark card, its controls working as ever (#582).
    private func showsPicture() {
        guard let video else { return }
        #if DEBUG
        if debugNoPicture { card?.showsPicture = false; return }
        #endif
        // Until its page shows, the still is its picture; with none, the site's name on the dark card.
        guard showsLive else { card?.showsPicture = card?.hasStill == true; return }
        let inFrame = currentFrame.map { !$0.isMain } ?? false
        card?.showsPicture = MiniPlayerLayout.showsPicture(video, inFrame: inFrame, frameFound: frameFound ?? true)
    }

    /// The video's picture in the page's own points.
    private func pictureRect(in webView: WKWebView) -> NSRect {
        guard let video else { return .zero }
        return Self.pictureRect(of: video, origin: frameOrigin, viewport: currentFrame?.viewport ?? .zero, in: webView)
    }

    /// `seen`: only the part the page has on screen now. Otherwise the whole picture where its video fits its page's
    /// viewport (the page scrolls it into view as the card takes it, so the card has its shape from the start), and
    /// the part on screen where it's bigger than the viewport.
    private static func pictureRect(of video: PageVideo, origin: CGPoint, viewport: CGSize, in webView: WKWebView, seen onlySeen: Bool = false) -> NSRect {
        let css = MiniPlayerLayout.pictureRect(of: video).offsetBy(dx: origin.x, dy: origin.y)
        let main = PageVideos.shared.frames(in: webView).first(where: \.isMain)?.viewport.width ?? 0
        let scale = main > 0 ? webView.bounds.width / main : webView.pageZoom * webView.magnification
        let rect = NSRect(x: css.minX * scale, y: css.minY * scale, width: css.width * scale, height: css.height * scale)
        if !onlySeen, MiniPlayerLayout.fitsViewport(video.rect.size, viewport: viewport) { return rect }
        let seen = rect.intersection(webView.bounds)
        return seen.isNull || seen.width < 1 || seen.height < 1 ? rect : seen
    }

    // MARK: Where it goes

    // The card's arithmetic (MiniPlayerLayout) is done with y running down from the top of the main screen, across
    // every screen: `global` turns the Mac's screen coordinates into that, and back.

    static func global(_ rect: NSRect) -> NSRect {
        MiniPlayerLayout.flipped(rect, mainScreenHeight: NSScreen.screens.first?.frame.maxY ?? 0)
    }

    /// Each screen, and its usable part (clear of the menu bar and the Dock), as the card's arithmetic has them.
    private static var screens: [(id: UInt32?, visible: NSRect, frame: NSRect)] {
        NSScreen.screens.map { screen in
            ((screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value, global(screen.visibleFrame), global(screen.frame))
        }
    }

    /// Whether the window is where you can see it: open, not put away in the Dock, and on the space you're on (the
    /// card floats on every space; a window on another one is nowhere near it).
    private static func isShowing(_ window: NSWindow?) -> Bool {
        guard let window else { return false }
        return window.isVisible && !window.isMiniaturized && window.isOnActiveSpace
    }

    /// The window's page area on screen; nil while the window isn't showing (`isShowing`): the card takes the
    /// screen's corner then.
    private var pageArea: NSRect? {
        guard let root = controller?.root, let window = root.window, Self.isShowing(window) else { return nil }
        return Self.global(window.convertToScreen(root.convert(root.cardFrame, to: nil)))
    }

    /// The whole window on screen, the sidebar too: let go over it, the card goes to the page's corner.
    private var windowArea: NSRect? {
        guard let window = controller?.window, Self.isShowing(window) else { return nil }
        return Self.global(window.frame)
    }

    /// The floating sidebar on screen while it is out over the page, hidden or folded, in the card's flipped
    /// coordinates. Where it rests out, not where a finger has it, in a window in sight.
    private var revealedSidebarFrame: NSRect? {
        guard let root = controller?.root, root.isSidebarFloatingVisible, let window = root.window, Self.isShowing(window) else { return nil }
        let frame = root.floatingFrame
        return Self.global(window.convertToScreen(root.convert(frame, to: nil)))
    }

    #if DEBUG
    var debugRevealedSidebarFrame: NSRect? { revealedSidebarFrame }
    #endif

    /// `frame` moved clear when the revealed hidden sidebar would be covered by it; unchanged otherwise.
    private func clearOfRevealedSidebar(_ frame: NSRect, in area: NSRect) -> NSRect {
        guard !staysOverSidebar, let sidebar = revealedSidebarFrame, let root = controller?.root else { return frame }
        return MiniPlayerLayout.clearOfSidebar(frame, sidebar: sidebar, onRight: root.sidebarOnRight, in: area)
    }

    /// Let go or resized while the sidebar was out: it stays where it was put until the sidebar goes.
    private var staysOverSidebar = false

    /// Where the card may go on the screen that has this point, or the one nearest it.
    private static func movableArea(at point: NSPoint) -> NSRect {
        let all = screens
        func distance(_ frame: NSRect) -> CGFloat { hypot(frame.midX - point.x, frame.midY - point.y) }
        let screen = all.first { $0.frame.contains(point) } ?? all.min { distance($0.frame) < distance($1.frame) }
        return MiniPlayerLayout.movableArea(onScreen: screen?.visible ?? NSRect(x: 0, y: 0, width: 1440, height: 900))
    }

    /// Where the card may go for its place: the page's screen for its corner; the screen it was let go on for a place
    /// on the screen, else the window's.
    private func movableArea(for place: MiniPlayerLayout.Place) -> NSRect {
        if case .corner = place, let page = pageArea { return Self.movableArea(at: NSPoint(x: page.midX, y: page.midY)) }
        if let id = Self.screenID, let screen = Self.screens.first(where: { $0.id == id }) { return MiniPlayerLayout.movableArea(onScreen: screen.visible) }
        let window = windowArea ?? Self.global(NSScreen.main?.visibleFrame ?? .zero)
        return Self.movableArea(at: NSPoint(x: window.midX, y: window.midY))
    }

    /// Where it goes before it's ever moved (`MiniPlayerLayout.firstCorner`).
    private var firstPlace: MiniPlayerLayout.Place {
        .corner(MiniPlayerLayout.firstCorner(sidebarOnRight: controller?.root.sidebarOnRight == true))
    }

    /// Its place: a corner of the page whose window isn't on screen is the same corner of the screen meanwhile.
    private var currentPlace: MiniPlayerLayout.Place {
        let place = Self.place ?? firstPlace
        if case .corner(let corner) = place, pageArea == nil { return .screen(corner) }
        return place
    }

    /// Sizes the card for the video, where you left it (or where it's being dragged).
    func place() {
        // The sidebar came or went with no card up: Show Video's glyph on the rows follows.
        let shows = showDocks
        if shows != saidShowDocks {
            saidShowDocks = shows
            if card == nil { controller?.miniPlayerChanged() }
        }
        guard let controller, let card, let webView else { return }
        defer {
            card.dockOnRight = BrowserRootView.sidebarOnRight
            card.dockControl = cardDockControl
        }
        // The sidebar came or went, or the choice changed: into the dock, or out of it.
        // Folded into its row, it stays folded with no sidebar to show in (hidden, or its window out of sight): in
        // the window out of sight, still playing, and still folded when the sidebar is back.
        // Floating chosen meanwhile (another window, Settings), it stays folded too, until it's shown again.
        let staysFolded = isDocked && isFolded
        if !card.isDragging, !isDocking, !staysFolded, shouldDock != isDocked {
            if shouldDock { dock(animated: true) } else { undock(animated: true) }
        }
        // A sidebar to dock in came or went: the now-playing row's dock button with it.
        let can = canDock
        if can != couldDock {
            couldDock = can
            controller.miniPlayerChanged()
        }
        let picture = pictureRect(in: webView)
        if isDocked, !isDocking {
            // The sidebar sizes it (`MiniPlayerDock`).
            let dock = controller.sidebar.playerDock
            let aspect = self.aspect
            if dock.aspect != aspect { reshapeDock(to: aspect) }
            // Whole in the card, the card's black beside a picture of another shape; one off by a rounding fills it.
            let size = card.bounds.size, shown = card.shown(picture, of: webView)
            card.pictureAspect = picture.height > 0 ? picture.width / picture.height : nil
            let fills = MiniPlayerLayout.fittedPicture(aspect: aspect, in: size).size == size
            card.show(fills ? MiniPlayerLayout.placement(showing: shown, in: size) : MiniPlayerLayout.placement(fitting: shown, in: size), in: size)
            return
        }
        // The sidebar gone some other way (shown, or full screen): moved aside again the next time it's out.
        if revealedSidebarFrame == nil { staysOverSidebar = false }
        let target = floatingFrame
        card.dragArea = { Self.movableArea(at: $0) }
        if !card.isDragging, !card.isSettling, !isDocking, card.globalFrame != target { card.globalFrame = target }
        let shown = card.isDragging || card.isSettling ? card.globalFrame.size : target.size
        card.show(MiniPlayerLayout.placement(showing: card.shown(picture, of: webView), in: shown), in: shown)
    }

    /// The hidden sidebar slid out over the page or back. A floating card in its way is pushed clear with the
    /// drawer's curve, and pulled back to its place when the sidebar tucks away.
    func sidebarSlid(show: Bool, duration: TimeInterval) {
        if !show { staysOverSidebar = false }
        guard let card, !isDocked, !isDocking, !card.isDragging else { return }
        let target = floatingFrame
        guard card.globalFrame != target else { return }
        card.slide(to: target, curve: show ? Tokens.Motion.edgeSlide : Tokens.Motion.edgeTuck)
    }

    /// The docked card takes the picture's new shape, as the rows move: on the next turn, since this may be asked from
    /// the sidebar's own layout.
    private func reshapeDock(to aspect: CGFloat) {
        DispatchQueue.main.async { [weak self] in
            guard let self, let controller = self.controller, self.isDocked, !self.isDocking else { return }
            let dock = controller.sidebar.playerDock
            guard dock.aspect != aspect, dock.card === self.card else { return }
            dock.aspect = aspect
            controller.sidebar.dockChanged(animated: true)
        }
    }

    /// The picture's shape; 16:9 until it's known.
    private var aspect: CGFloat {
        guard let webView else { return MiniPlayerLayout.dockAspect }
        let picture = pictureRect(in: webView)
        return picture.height > 0 ? picture.width / picture.height : MiniPlayerLayout.dockAspect
    }

    /// Where the floating card rests: its size for the video, at the place you left it.
    private var floatingFrame: NSRect {
        let place = currentPlace
        let area = movableArea(for: place)
        let aspect = self.aspect
        let size = Self.extent.map { MiniPlayerLayout.cardSize(aspect: aspect, extent: $0, in: area.size) }
            ?? MiniPlayerLayout.cardSize(aspect: aspect, in: controller?.root.cardFrame.size ?? area.size)
        // Until it's first moved, at the bottom of the page away from the sidebar.
        let natural = MiniPlayerLayout.frame(for: place, size: size, page: pageArea ?? area, in: area)
        return clearOfRevealedSidebar(natural, in: area)
    }

    // MARK: Docked in the sidebar

    /// Whether there's a sidebar to dock in: shown docked in a window in sight, tall enough to show the video (as
    /// last laid out), the video's tab off screen.
    private var canDock: Bool {
        guard let controller, let tab else { return false }
        return controller.sidebar.dockFits && MiniPlayerLayout.canDock(sidebarShown: controller.root.showsWholeSidebar,
                                                                      windowShowing: Self.isShowing(controller.window), tabOnScreen: isOnScreen(tab))
    }

    private var shouldDock: Bool { Self.docks && canDock }
    /// `showDocks` as the rows last had it.
    private var saidShowDocks = false
    /// Whether a video shown from its now-playing row goes into the sidebar rather than floating.
    var showDocks: Bool {
        guard let controller, Self.docks, controller.sidebar.dockFits else { return false }
        return MiniPlayerLayout.canDock(sidebarShown: controller.root.showsWholeSidebar, windowShowing: Self.isShowing(controller.window), tabOnScreen: false)
    }
    /// `canDock` as the now-playing row last had it.
    private var couldDock = false

    /// What the now-playing row's dock button does for `tab`: for its video in the card, docking or floating it where
    /// there's a sidebar to dock in; for a video the card isn't showing, Show Video (`canShow`); otherwise nil.
    func dockControl(for tab: Tab) -> MiniPlayerLayout.DockControl? {
        // Never a dead end: a video the card isn't showing can be shown.
        guard holds(tab) else { return canShow(tab) ? .show : nil }
        guard canDock else { return nil }
        return MiniPlayerLayout.dockControl(docked: isDocked, folded: isFolded)
    }

    /// That button, or its menu item: docks the card, floats it again, or shows the folded video. With Settings, the
    /// only thing that changes the choice.
    func pressDockControl(for tab: Tab) {
        switch dockControl(for: tab) {
        case .show: if holds(tab) { setFolded(false) } else { showChosen(tab) }
        case .dock: Self.docks = true; place()
        case .undock: Self.docks = false; place()
        case nil: break
        }
    }

    /// The card's minimize button: docked, the video folds into its row; floating, it goes (`minimize`).
    func minimizePressed() {
        if isDocked, !isDocking { setFolded(true) } else { minimize() }
    }

    /// The card's own dock button: floating, it docks where the docked video would show; docked, it floats again.
    private var cardDockControl: MiniPlayerLayout.DockControl? {
        guard canDock else { return nil }
        if isDocked || card?.isDocked == true { return isDocked && !isFolded ? .undock : nil }
        return .dock
    }

    private func pressCardDock() {
        guard let tab, cardDockControl != nil else { return }
        pressDockControl(for: tab)
    }

    private func setFolded(_ folded: Bool) {
        guard isDocked, folded != isFolded, let controller else { return }
        isFolded = folded
        // Shown again with Floating chosen meanwhile (another window, Settings): it floats, its slot never opening.
        if !folded, !Self.docks {
            place()
            controller.miniPlayerChanged()
            return
        }
        card?.dockControl = cardDockControl
        controller.sidebar.playerDock.isFolded = folded
        if folded { card?.setControls(false, animated: false) }
        controller.miniPlayerChanged()
        controller.sidebar.dockChanged(animated: true)
        // Unfolded, it fades in in its place as the rows make room.
        if !folded, let card, controller.sidebar.dockShows { Tokens.Motion.present(card, from: .point(CGPoint(x: 0.5, y: 1)), entering: true) }
    }

    /// Into the sidebar, above its tab's now-playing row: the rows make room and the card glides from its panel to
    /// the slot, then sits in it. At once when it isn't showing yet, with Reduce Motion, or where the slot is folded.
    private func dock(animated: Bool) {
        guard let controller, let card, let tab, !isDocked else { return }
        let sidebar = controller.sidebar, dock = sidebar.playerDock
        isDocked = true
        isFolded = false
        card.keepsPageSize = true
        dock.tab = tab
        dock.aspect = aspect
        dock.isFolded = false
        dock.isReserved = true
        // Before its page is in, it shows over the rows where it will sit, and no row moves (`take` opens the slot).
        dock.isOverlay = !isLive
        if dock.isOverlay { sidebar.raiseDock() }
        controller.miniPlayerChanged()
        sidebar.dockChanged(animated: animated)
        sidebar.layoutSubtreeIfNeeded()
        let land = { [weak self, weak card, weak dock, weak sidebar] in
            guard let self, let card, let dock, self.card === card, self.isDocked, self.isDocking || !card.isDocked else { return }
            let wasGliding = self.isDocking
            self.isDocking = false
            dock.adopt(card)
            // A panel never shown has no window yet: ordering it out would make one, which holds the switch.
            if self.panel?.isVisible == true { self.panel?.orderOut(nil) }
            // The sidebar may have lost its room on the way: laid out and placed again where it landed. Straight in,
            // it was laid out for the card just now.
            if wasGliding {
                sidebar?.dockChanged(animated: false)
                self.place()
            }
        }
        guard animated, sidebar.dockShows, panel?.isVisible == true, let window = sidebar.window else {
            land()
            return
        }
        isDocking = true
        card.settle(at: Self.global(window.convertToScreen(sidebar.convert(sidebar.dockCardFrame, to: nil))), then: land)
    }

    /// Out of the sidebar into its panel, which starts where the card showed and glides to its floating place.
    private func undock(animated: Bool) {
        guard let controller, let card, let panel, isDocked else { return }
        let sidebar = controller.sidebar, dock = sidebar.playerDock
        let shown = sidebar.dockShows && card.isDocked
        let from = card.globalFrame
        isDocked = false
        isDocking = false
        isFolded = false
        if card.isDocked {
            panel.setFrame(Self.global(from), display: false)
            panel.take(card)
            // Still waiting to show, it stays out of sight and shows where it floats (`reveal`).
            if hiddenCard !== card {
                Tokens.Motion.settle(card)
                panel.orderFrontRegardless()
            }
        }
        let target = floatingFrame
        dock.release()
        controller.miniPlayerChanged()
        sidebar.dockChanged(animated: animated)
        if hiddenCard === card {
            card.globalFrame = target
            return
        }
        if animated, shown {
            card.settle(at: target)
        } else {
            // Folded, there was nothing to glide from: it shows up in its place.
            card.globalFrame = target
            Tokens.Motion.present(card, from: .point(CGPoint(x: 0.5, y: 0.5)), entering: true)
        }
    }

    /// Follows the window as it moves, resizes or goes to the Dock, and the screens as they change.
    private func watchWindow() {
        let center = NotificationCenter.default
        let moved: @Sendable (Notification) -> Void = { [weak self] _ in MainActor.assumeIsolated { self?.place() } }
        let names: [Notification.Name] = [NSWindow.didMoveNotification, NSWindow.didResizeNotification, NSWindow.didChangeScreenNotification,
                                          NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification]
        windowWatch = names.map { center.addObserver(forName: $0, object: controller?.window, queue: .main, using: moved) }
            + [center.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main, using: moved)]
        // Off to another space, the window is out of sight there as in the Dock: the screen's corner meanwhile.
        // The floating card follows onto the new Space from here, once the switch is done: ordered in there, it is a
        // non-activating panel and never brings Zigzag or its full-screen window across (#1033).
        spaceWatch = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                                       object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.spaceChanged() }
        }
    }
    /// The space you're on changing, which takes the window out of sight or back.
    private var spaceWatch: NSObjectProtocol?

    /// The space changed: the card keeps to its place and, floating, moves onto the Space now active. Hiding and
    /// ordering it in again is what makes a move-to-active-Space panel follow; ordering a non-activating panel in
    /// doesn't activate Zigzag (#1033).
    private func spaceChanged() {
        place()
        guard let panel, panel.isVisible, card?.isDocked != true, !isDocking, !panel.isOnActiveSpace else { return }
        panel.orderOut(nil)
        panel.orderFrontRegardless()
    }

    /// Let go after a drag: it stays exactly where it was let go, kept on screen, over the sidebar too. Its place, and
    /// its screen, are kept for the next video; whether it floats or docks never changes by dragging.
    private func dropped() {
        guard let card else { return }
        let frame = card.globalFrame
        let middle = NSPoint(x: frame.midX, y: frame.midY)
        let area = Self.movableArea(at: middle)
        let (target, place) = MiniPlayerLayout.rest(frame, free: true, page: pageArea ?? area, window: windowArea, in: area)
        staysOverSidebar = revealedSidebarFrame != nil
        Self.place = place
        if let id = Self.screens.first(where: { $0.frame.contains(middle) })?.id { Self.screenID = id }
        card.settle(at: clearOfRevealedSidebar(target, in: area))
    }

    /// Let go after resizing: its size is kept, for the next video too, and it stays where it is (or, never moved
    /// yet, in its first corner).
    private func resized() {
        guard let card else { return }
        Self.extent = max(card.globalFrame.width, card.globalFrame.height)
        staysOverSidebar = revealedSidebarFrame != nil
        let place = currentPlace
        if case .free = place { dropped(); return }
        if Self.place == nil { Self.place = firstPlace }
        let area = movableArea(for: place)
        let target = MiniPlayerLayout.frame(for: place, size: card.globalFrame.size, page: pageArea ?? area, in: area)
        card.settle(at: clearOfRevealedSidebar(target, in: area))
    }

    static func siteName(_ url: URL?) -> String {
        if let url, url.isFileURL { return url.lastPathComponent }
        guard let host = url?.host(), !host.isEmpty else { return url?.absoluteString ?? "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    #if DEBUG
    /// The card's state for scripted checks.
    var debugState: [String: Any] {
        ["showing": isShowing, "docked": isDocked, "folded": isFolded, "docks": Self.docks,
         "tab": tab?.displayTitle ?? "", "frame": card.map { NSStringFromRect($0.globalFrame) } ?? "",
         "anchor": Self.place?.stored ?? "", "area": NSStringFromRect(movableArea(for: currentPlace)),
         "page": pageArea.map(NSStringFromRect) ?? "",
         "panel": panel.map { ["number": $0.windowNumber, "visible": $0.isVisible, "level": $0.level.rawValue, "key": $0.isKeyWindow] as [String: Any] } ?? [:], "playing": video?.isPlaying ?? false, "time": video?.time ?? 0,
         "selected": controller?.tabManager.selectedTab?.displayTitle ?? "", "space": controller?.tabManager.currentSpaceID.uuidString ?? "",
         "follows": controller?.tabManager.allTabs.filter { follows($0) }.map(\.displayTitle) ?? [],
         // Each tab's videos as its page last told them, and whether its page is on its way out.
         "videos": controller?.tabManager.allTabs.map { tab -> [String: Any] in
             let videos = tab.webView.map { PageVideos.shared.frames(in: $0).flatMap(\.videos) } ?? []
             return ["tab": tab.displayTitle, "leaving": tab.isLeavingPage, "videos": videos.map { String(describing: $0) },
                     "inWindow": tab.webView?.window != nil, "inCard": Self.isInPageCard(tab.pageHolder),
                     "presenting": tab.webView.map { PageVideos.shared.isPresentingItself($0) } ?? false]
         } ?? [],
         "reporting": controller?.tabManager.allTabs.filter { $0.webView.map { !PageVideos.shared.frames(in: $0).isEmpty } ?? false }.map(\.displayTitle) ?? [],
         "hovered": card?.showsControls ?? false, "tracks": card.map { $0.shownTracks.map(\.rawValue).sorted() } ?? [], "webViewInCard": webView.map { $0.isDescendant(of: card ?? NSView()) } ?? false,
         "parked": parked.compactMap { $0.tab?.displayTitle }, "parkedInWindow": parked.compactMap { $0.holder.map { $0.superview === parking && $0.window != nil } }]
    }
    #endif
}

// MARK: - Minimized

/// Where a minimized video's page waits while its video plays on (MiniPlayer's `park`): in the window, so WebKit
/// counts the page as on screen, but a single point at the back of it, clipped and transparent, so nothing of it
/// shows; it never takes the pointer, and VoiceOver passes over it. The page keeps its size, so it never reflows.
final class MiniPlayerParking: NSView {
    override init(frame: NSRect) {
        super.init(frame: NSRect(x: 0, y: 0, width: 1, height: 1))
        wantsLayer = true
        clipsToBounds = true
        layer?.masksToBounds = true
        alphaValue = 0
        autoresizingMask = []
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func isAccessibilityElement() -> Bool { false }
    override func accessibilityChildren() -> [Any]? { [] }

    func park(_ holder: PageHolder) {
        let size = holder.frame.size
        holder.autoresizingMask = []
        addSubview(holder)
        holder.frame = NSRect(origin: .zero, size: size)
    }

    /// Out of the window, unless something else has already taken it (its tab's page card).
    func release(_ holder: PageHolder) {
        guard holder.superview === self else { return }
        holder.removeFromSuperview()
        holder.autoresizingMask = [.width, .height]
    }
}

// MARK: - The card

/// The card the video plays in: rounded, the page inside scaled so its video fills it, in a floating panel of its own
/// (`MiniPlayerPanel`) whose shadow is the window's. Pointing at it dims the picture and brings its controls; it drags
/// anywhere on screen, its panel with it. Where it is (`globalFrame`) runs down from the top of the main screen.
final class MiniPlayerView: NSView {
    /// Rounds the page inside: an AppKit view only clips what's in it (the page's layers included) with
    /// `clipsToBounds` on, whatever its layer says.
    private let clip = NSView()
    /// Holds the page at its own size; its bounds are the part of the page that shows, so the page is scaled into the
    /// card without being laid out again.
    private let host = MiniPlayerPage()
    /// A still of the video over the page's place, until the page shows in the card (`setStill`).
    private let still = MiniPlayerStill()
    /// Docked, the card's black over the page beside a picture of another shape, so only the picture shows.
    private let matte = MiniPlayerMatte()
    private let edge = MiniPlayerShape()
    private let controls = MiniPlayerControls()
    /// Under the controls: an even dim over the picture, deeper at the top and bottom where the words and the time
    /// sit, so white reads on any video, words in it included.
    private let scrim = MiniPlayerScrim()
    private let backButton = MiniPlayerSiteButton()
    private let minimizeButton = MiniPlayerView.overlayButton("minus", side: MiniPlayerView.Sizes.floating.top, glyph: MiniPlayerView.Sizes.floating.topGlyph,
        tip: String(localized: "Minimize", comment: "Tooltip of the mini player's button that hides it; the video keeps playing in its tab."))
    private let closeButton = MiniPlayerView.overlayButton("xmark", side: MiniPlayerView.Sizes.floating.top, glyph: MiniPlayerView.Sizes.floating.topGlyph,
        tip: String(localized: "Close", comment: "Tooltip of the mini player's close button: stops the video and closes the player."))
    /// Left of minimize: docks the floating card in the sidebar, or floats the docked one again (#711).
    private let dockButton = MiniPlayerView.overlayButton(NowPlayingView.dockSymbol(.dock), side: MiniPlayerView.Sizes.floating.top, glyph: MiniPlayerView.Sizes.floating.topGlyph,
        tip: NowPlayingView.dockTitle(.dock))
    private let rewindButton = MiniPlayerView.overlayButton("gobackward.15", side: MiniPlayerView.Sizes.floating.center, glyph: MiniPlayerView.Sizes.floating.skipGlyph,
        tip: String(localized: "Back 15 Seconds", comment: "Tooltip of the mini player's button that skips the video back 15 seconds."))
    private let playButton = MiniPlayerView.overlayButton("pause.fill", side: MiniPlayerView.Sizes.floating.center, glyph: MiniPlayerView.Sizes.floating.playGlyph,
        tip: String(localized: "Pause", comment: "Tooltip of the mini player's play button while the video plays."))
    private let forwardButton = MiniPlayerView.overlayButton("goforward.15", side: MiniPlayerView.Sizes.floating.center, glyph: MiniPlayerView.Sizes.floating.skipGlyph,
        tip: String(localized: "Forward 15 Seconds", comment: "Tooltip of the mini player's button that skips the video ahead 15 seconds."))
    /// The page's own previous and next (`MediaSessionActions`), only while it has set them.
    private let previousButton = MiniPlayerView.overlayButton("backward.end.fill", side: MiniPlayerView.Sizes.floating.center, glyph: MiniPlayerView.Sizes.floating.trackGlyph,
        tip: String(localized: "Previous Video", comment: "Tooltip, VoiceOver name and menu item of the mini player's button that goes to the page's previous video, shown when the site offers one."))
    private let nextButton = MiniPlayerView.overlayButton("forward.end.fill", side: MiniPlayerView.Sizes.floating.center, glyph: MiniPlayerView.Sizes.floating.trackGlyph,
        tip: String(localized: "Next Video", comment: "Tooltip, VoiceOver name and menu item of the mini player's button that goes to the page's next video, shown when the site offers one."))
    private let progress = MiniPlayerProgress()
    /// Over the page when its picture can't show here: the site's name on a dark card.
    private let placeholder = MiniPlayerPlaceholder()
    private weak var holder: PageHolder?

    var onBack: (() -> Void)?
    var onClose: (() -> Void)?
    var onMinimize: (() -> Void)?
    var onDock: (() -> Void)?
    var onToggle: (() -> Void)?
    var onSeek: ((Double) -> Void)?
    var onSeekTo: ((Double) -> Void)?
    /// Previous or Next, pressed.
    var onTrack: ((MediaSessionActions.Action) -> Void)?
    /// Let go after a drag.
    var onMoved: (() -> Void)?
    /// Resized by an edge or a corner: as it goes, and once let go.
    var onResize: (() -> Void)?
    var onResized: (() -> Void)?
    /// The pointer came onto the card, or pressed on it.
    var onPointer: (() -> Void)?
    /// Its right-click menu (VoiceOver's Show Menu too).
    var onMenu: (() -> NSMenu?)?
    /// Playing, as its play button shows.
    private(set) var isPlaying = true
    /// Where it may be dragged, for the pointer at a point: the room on that point's screen.
    var dragArea: (NSPoint) -> NSRect = { _ in .infinite }

    /// Where the card is on screen, y running down from the top of the main screen (`MiniPlayer.global`): its panel's
    /// frame. Set, the panel moves.
    var globalFrame: NSRect {
        get {
            if let panel { return MiniPlayer.global(panel.frame) }
            // Docked: where it shows in its window.
            guard let window else { return frame }
            return MiniPlayer.global(window.convertToScreen(convert(bounds, to: nil)))
        }
        set {
            guard !isDocked else { return }
            guard let panel else { frame = newValue; return }
            let target = MiniPlayer.global(newValue)
            if panel.frame != target { panel.setFrame(target, display: panel.isVisible) }
        }
    }
    /// Its own floating panel, while it's in it.
    private var panel: MiniPlayerPanel? { window as? MiniPlayerPanel }
    /// In the sidebar's dock (#711): no panel of its own, its corners the rows', and it neither resizes nor takes the keyboard.
    var isDocked: Bool { superview is MiniPlayerDock }
    var siteName = "" {
        didSet {
            guard siteName != oldValue else { return }
            backButton.title = siteName
            placeholder.title = siteName
            setAccessibilityLabel(String(localized: "Video from \(siteName)", comment: "VoiceOver's name for the mini player. The site is a domain, like youtube.com."))
            needsLayout = true
        }
    }

    /// The controls' sizes: one design at two sizes, floating and docked in the sidebar's narrower card (#711).
    struct Sizes: Equatable {
        /// From the card's edges to the top row and to the time line, the same at every edge.
        var inset: CGFloat
        /// The top row: its buttons and the site's name this tall, `gap` apart; the washes they take on hover have
        /// corners concentric with the card's. `topGlyph` is close's size, the others matched to it by eye.
        var top: CGFloat
        var topGlyph: CGFloat
        var radius: CGFloat
        var gap: CGFloat
        /// The middle row's circles. The skips' glyphs a step under play and pause, so the filled one doesn't outweigh
        /// the outlined two; previous and next a step under the skips, so the row's ends stay lighter than its middle.
        var center: CGFloat
        var playGlyph: CGFloat
        var skipGlyph: CGFloat
        var trackGlyph: CGFloat
        /// The time line's thickness.
        var line: CGFloat
        /// The glyphs' weight.
        var weight: NSFont.Weight = MiniPlayerView.weight

        /// In its panel, `Radius.panel`: the top row a panel's corner button's inset in, concentric at `Radius.control`.
        static let floating = Sizes(inset: Tokens.Metric.panelButtonInset, top: 28, topGlyph: 12, radius: Tokens.Radius.control,
                                    gap: Tokens.Space.x1, center: 40, playGlyph: 22, skipGlyph: 18, trackGlyph: 14, line: 4)
        /// Floating in a card this tall: the middle row a step smaller where the usual one would touch the top row,
        /// down to the docked card's smallest in the shortest card.
        static func floating(height: CGFloat) -> Sizes {
            let room = height - 2 * (floating.inset + floating.top + floating.gap)
            guard room < floating.center else { return floating }
            let t = min(max((room - 32) / (floating.center - 32), 0), 1)
            func mix(_ small: CGFloat, _ big: CGFloat) -> CGFloat { ((small + (big - small) * t) * 2).rounded() / 2 }
            var sizes = floating
            // Even, so it centers on a whole point.
            sizes.center = (mix(32, floating.center) / 2).rounded(.down) * 2
            sizes.playGlyph = mix(18, floating.playGlyph)
            sizes.skipGlyph = mix(15, floating.skipGlyph)
            sizes.trackGlyph = mix(12, floating.trackGlyph)
            return sizes
        }
        /// The floating card's usual width, where the docked card's glyphs reach the floating ones.
        static let floatingWidth: CGFloat = 320

        /// Docked in a card this wide, `Sidebar.rowRadius`: the top row is its now-playing row's buttons, so close,
        /// minimize and dock sit right above hide, mute and play. The glyphs, the middle row and the line grow with the
        /// card, from their smallest in the narrowest sidebar to the floating card's at `floatingWidth`; while small,
        /// a weight heavier, so a skip's ring doesn't go faint.
        static func docked(width: CGFloat) -> Sizes {
            let narrowest = Tokens.Metric.sidebarMinWidth - Tokens.Sidebar.edge * 2
            let t = min(max((width - narrowest) / (floatingWidth - narrowest), 0), 1)
            // Half points.
            func mix(_ small: CGFloat, _ big: CGFloat) -> CGFloat { ((small + (big - small) * t) * 2).rounded() / 2 }
            return Sizes(inset: SidebarRowView.buttonEdge, top: Tokens.Sidebar.rowButton, topGlyph: mix(10, floating.topGlyph),
                         radius: Tokens.Radius.small, gap: NowPlayingView.buttonGap, center: mix(32, floating.center).rounded(),
                         playGlyph: mix(18, floating.playGlyph), skipGlyph: mix(15, floating.skipGlyph),
                         trackGlyph: mix(12, floating.trackGlyph), line: mix(3, floating.line),
                         weight: t < 0.5 ? MiniPlayerView.heavier(MiniPlayerView.weight) : MiniPlayerView.weight)
        }
    }
    /// Every glyph on the picture in one weight, as the Mac's own Picture in Picture has them.
    static let weight: NSFont.Weight = .medium
    private var sizes: Sizes { isDocked ? .docked(width: bounds.width) : .floating(height: bounds.height) }
    private var appliedSizes: Sizes?
    /// The controls go this long after the pointer stops moving over the video.
    private static let idleHide: TimeInterval = 2.5

    /// A white glyph on the picture, on a soft shadow so it reads on white too.
    static func overlayButton(_ symbol: String, side: CGFloat, glyph: CGFloat, tip: String) -> IconButton {
        let button = IconButton(symbol: symbol, size: side, symbolSize: glyph, toolTip: tip)
        button.isOverMedia = true
        setGlyph(symbol, size: glyph, on: button)
        return button
    }

    /// The button's glyph, its ink in the middle of its shape: by its box along the top, by its weight in the middle
    /// (`byWeight`), so a skip's circle under its arrow lines up with pause, and play's triangle looks centered.
    private static func setGlyph(_ symbol: String, size: CGFloat, weight: NSFont.Weight = weight, byWeight: Bool = false, on button: IconButton) {
        let image = overlayGlyph(symbol, size: size, weight: weight)
        let key = "overlay \(symbol) \(size) \(weight.rawValue)"
        button.glyph = image
        button.glyphInk = byWeight ? Tokens.Symbol.inkWeightOffset(of: image, key: key) : Tokens.Symbol.inkOffset(of: image, key: key)
    }

    static func overlayGlyph(_ symbol: String, size: CGFloat, weight: NSFont.Weight = weight) -> NSImage {
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: weight)) ?? NSImage()
    }

    /// The size that makes `symbol` look as big as close's × at `size` in `weight`: a flat glyph (minimize's) as
    /// wide, any other (the sidebar's, Picture in Picture's, the arrow) as tall. One drawn a point or more smaller to
    /// match takes the next weight up, so its thinner strokes don't read lighter than the ×'s.
    static func matched(_ symbol: String, to size: CGFloat, weight: NSFont.Weight = weight) -> (size: CGFloat, weight: NSFont.Weight) {
        func ink(_ name: String) -> CGSize {
            Tokens.Symbol.inkSize(of: overlayGlyph(name, size: size, weight: weight), key: "overlay \(name) \(size) \(weight.rawValue)")
        }
        let own = ink(symbol), close = ink("xmark")
        guard own.width > 0, own.height > 0, close.width > 0 else { return (size, weight) }
        let ratio = own.height < own.width / 3 ? close.width / own.width : close.height / own.height
        let matched = (size * ratio * 2).rounded() / 2
        return (matched, size - matched >= 1 ? heavier(weight) : weight)
    }

    /// The next weight up.
    static func heavier(_ weight: NSFont.Weight) -> NSFont.Weight {
        let steps: [NSFont.Weight] = [.light, .regular, .medium, .semibold, .bold, .heavy]
        return steps.first { $0.rawValue > weight.rawValue } ?? weight
    }

    private static func setTopGlyph(_ symbol: String, size: CGFloat, weight: NSFont.Weight = weight, on button: IconButton) {
        let glyph = matched(symbol, to: size, weight: weight)
        setGlyph(symbol, size: glyph.size, weight: glyph.weight, on: button)
    }

    /// The controls at the card's size: glyphs, corners and the time line's thickness.
    private func applySizes() {
        let s = sizes
        guard s != appliedSizes else { return }
        appliedSizes = s
        for button in [dockButton, minimizeButton, closeButton] {
            Self.setTopGlyph(button.symbol, size: s.topGlyph, weight: s.weight, on: button)
            button.radius = s.radius
        }
        for (button, glyph) in [(rewindButton, s.skipGlyph), (playButton, s.playGlyph), (forwardButton, s.skipGlyph),
                                (previousButton, s.trackGlyph), (nextButton, s.trackGlyph)] {
            Self.setGlyph(button.symbol, size: glyph, weight: s.weight, byWeight: true, on: button)
            button.radius = s.center / 2
            // A true circle: a continuous curve at half the side flattens its sides.
            button.layer?.cornerCurve = .circular
        }
        backButton.sizes = s
        progress.line = s.line
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        autoresizingMask = [.width, .height]
        clip.wantsLayer = true
        clip.clipsToBounds = true
        clip.layer?.masksToBounds = true
        clip.layer?.cornerCurve = .continuous
        clip.layer?.backgroundColor = .black
        addSubview(clip)
        clip.addSubview(host)
        still.isHidden = true
        clip.addSubview(still)
        matte.isHidden = true
        clip.addSubview(matte)
        placeholder.isHidden = true
        clip.addSubview(placeholder)

        // The controls draw as they would at night: white glyphs and washes over the picture.
        controls.appearance = NSAppearance(named: .darkAqua)
        controls.wantsLayer = true
        // The dim takes the card's shape too.
        controls.clipsToBounds = true
        controls.layer?.masksToBounds = true
        controls.layer?.cornerCurve = .continuous
        controls.alphaValue = 0
        controls.addSubview(scrim)
        for view in [backButton, dockButton, minimizeButton, closeButton, previousButton, rewindButton, playButton, forwardButton, nextButton, progress] as [NSView] {
            controls.addSubview(view)
        }
        previousButton.isHidden = true
        nextButton.isHidden = true
        dockButton.isHidden = true
        applySizes()
        addSubview(controls)
        showControls(animated: false)

        edge.layer?.borderWidth = Tokens.Metric.hairline
        addSubview(edge)

        backButton.onClick = { [weak self] _ in self?.onBack?() }
        minimizeButton.onClick = { [weak self] _ in self?.onMinimize?() }
        // A double-click presses it once.
        dockButton.onClick = { [weak self] event in
            // Pressed by a key or VoiceOver there's no click to count.
            let isRepeat = event.type == .leftMouseUp && event.clickCount > 1
            if !isRepeat { self?.onDock?() }
        }
        closeButton.onClick = { [weak self] _ in self?.onClose?() }
        rewindButton.onClick = { [weak self] _ in self?.onSeek?(-15) }
        forwardButton.onClick = { [weak self] _ in self?.onSeek?(15) }
        playButton.onClick = { [weak self] _ in self?.onToggle?() }
        previousButton.onClick = { [weak self] _ in self?.onTrack?(.previous) }
        nextButton.onClick = { [weak self] _ in self?.onTrack?(.next) }
        progress.onSeek = { [weak self] fraction in self?.onSeekTo?(fraction) }
        // Holding the bar keeps the controls up.
        progress.onScrub = { [weak self] _ in self?.keepControls() }
        progress.onStep = { [weak self] by in self?.onSeek?(by) }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        refreshColors()
        if TouchGestures.isAvailable { addTouchWatch() }
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    // MARK: The page inside

    /// Takes the page in, in its holder, at the size it had in the page card.
    func adopt(_ holder: PageHolder) {
        self.holder = holder
        let size = holder.frame.size
        holderSize = size
        pageFrame = holder.page?.frame ?? .zero
        holder.autoresizingMask = []
        host.addSubview(holder)
        holder.frame = NSRect(origin: .zero, size: size)
    }

    /// A part of the page, in the web view's own points, as it lies in what the card shows: the same, unless the Web
    /// Inspector is docked to the page's left. When the page isn't in the card (WebKit has it in full screen for a
    /// moment while the window resizes), as given.
    func shown(_ rect: NSRect, of webView: WKWebView) -> NSRect {
        webView.isDescendant(of: host) ? host.convert(rect, from: webView) : rect
    }

    /// Lets the page go, unless something else has already taken it (its tab shown in another window), and says
    /// which it let go of.
    @discardableResult
    func release() -> PageHolder? {
        guard let holder, holder.superview === host else { return nil }
        holder.removeFromSuperview()
        holder.autoresizingMask = [.width, .height]
        self.holder = nil
        return holder
    }

    /// The page's size as it came in, which it keeps.
    private var holderSize: CGSize = .zero
    /// Set once it docks: on the way to the slot and in the browser's window, the card's changing size would
    /// size the page with it (its card gave the holder its resizing back), so the page is held at its own size.
    var keepsPageSize = false {
        didSet { if keepsPageSize { pinPage() } }
    }

    private func pinPage() {
        guard let holder, holder.superview === host, holderSize.width > 0 else { return }
        if !holder.autoresizingMask.isEmpty { holder.autoresizingMask = [] }
        if holder.frame.size != holderSize { holder.frame = NSRect(origin: .zero, size: holderSize) }
        // Sized with its holder and back, the page lands a fraction off: exactly where it was.
        if let page = holder.page, page.superview === holder, pageFrame.width > 0, page.frame != pageFrame { page.frame = pageFrame }
    }
    /// The page's place in its holder as it came in.
    private var pageFrame: NSRect = .zero
    private var placement = MiniPlayerLayout.Placement(scale: 1, origin: .zero)
    /// The card size `placement` was made for; at another size of the same shape (gliding to the dock or out of
    /// it), the page scales with the card.
    private var placedFor: CGSize = .zero

    /// Which part of the page shows, and how big, in a card of `size`.
    func show(_ placement: MiniPlayerLayout.Placement, in size: CGSize = .zero) {
        guard placement != self.placement || size != placedFor else { return }
        self.placement = placement
        placedFor = size
        needsLayout = true
    }

    /// The picture's shape, docked: beside it the card shows black (`matte`). Nil while it's not known.
    var pictureAspect: CGFloat? {
        didSet { if pictureAspect != oldValue { needsLayout = true } }
    }

    /// The corners: the floating layer's, or the sidebar rows' when docked.
    private var radius: CGFloat { isDocked ? Tokens.Sidebar.rowRadius : Tokens.Radius.panel }
    private var laidOutSize: CGSize = .zero

    override func layout() {
        super.layout()
        Tokens.Motion.withoutAnimation {
            let radius = self.radius
            if keepsPageSize { pinPage() }
            clip.frame = bounds
            clip.layer?.cornerRadius = radius
            host.frame = clip.bounds
            var shown = placement
            if placedFor.width > 0, bounds.width > 0, bounds.size != placedFor { shown.scale *= bounds.width / placedFor.width }
            host.bounds = shown.visible(in: bounds.size)
            matte.frame = clip.bounds
            let hole = isDocked ? pictureAspect.map { MiniPlayerLayout.fittedPicture(aspect: $0, in: bounds.size, scale: window?.backingScaleFactor ?? 2) } : nil
            matte.hole = hole == clip.bounds ? nil : hole
            // Over its own part of the picture's place, as the page's video will lie; the card's black elsewhere.
            let whole = hole ?? clip.bounds
            still.frame = NSRect(x: whole.minX + stillPart.minX * whole.width, y: whole.maxY - stillPart.maxY * whole.height,
                                 width: stillPart.width * whole.width, height: stillPart.height * whole.height)
            placeholder.frame = clip.bounds
            edge.frame = bounds
            edge.radius = radius
            controls.layer?.cornerRadius = radius
            layoutControls()
        }
        // The panel's shadow takes the card's rounded shape at its new size.
        panel?.invalidateShadow()
        // Docked, the sidebar sizes it: the page is placed again for the new size.
        if isDocked, bounds.size != laidOutSize {
            laidOutSize = bounds.size
            onResize?()
        }
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        laidOutSize = .zero
        needsLayout = true
    }

    /// How far the top row's corner glyphs' ink is from the card's edges: close's × centered in its button.
    private var visibleMargin: CGFloat {
        let s = sizes
        if let margin, margin.sizes == s { return margin.value }
        let ink = Tokens.Symbol.inkSize(of: Self.overlayGlyph("xmark", size: s.topGlyph, weight: s.weight), key: "overlay xmark \(s.topGlyph) \(s.weight.rawValue)")
        let value = round(s.inset + (s.top - ink.width) / 2)
        margin = (s, value)
        return value
    }
    /// `visibleMargin` for the sizes it was measured at: a drag or resize lays the card out every frame.
    private var margin: (sizes: Sizes, value: CGFloat)?

    private func layoutControls() {
        applySizes()
        controls.frame = bounds
        scrim.frame = bounds
        // Docked, the sidebar's rows have no outline either.
        edge.isHidden = isDocked
        let s = sizes, pad = s.inset, top = s.top
        // The top row: the site's pill from the left edge, the buttons from the right, all the same height and the
        // same distance in, so the arrow and the close sit as far from their corners.
        closeButton.frame = NSRect(x: bounds.width - pad - top, y: pad, width: top, height: top)
        minimizeButton.frame = NSRect(x: closeButton.frame.minX - s.gap - top, y: pad, width: top, height: top)
        dockButton.frame = NSRect(x: minimizeButton.frame.minX - s.gap - top, y: pad, width: top, height: top)
        if let dockControl {
            let symbol = NowPlayingView.dockSymbol(dockControl, onRight: dockOnRight)
            if dockButton.symbol != symbol {
                dockButton.symbol = symbol
                Self.setTopGlyph(symbol, size: s.topGlyph, weight: s.weight, on: dockButton)
            }
        }
        let first = dockButton.isHidden ? minimizeButton.frame : dockButton.frame
        // Docked, its row below names the site and goes to its tab: the card keeps only the video's own controls.
        backButton.isHidden = isDocked
        // The site's name only where it fits whole; otherwise the arrow alone.
        let room = first.minX - Tokens.Space.x2 - pad
        backButton.showsName = backButton.fittingWidth <= room
        backButton.frame = NSRect(x: pad, y: pad, width: backButton.showsName ? backButton.fittingWidth : top, height: top)
        // The time line: as far in from the sides and the bottom as the corner glyphs' ink is from the top and sides.
        let margin = visibleMargin
        let height = MiniPlayerProgress.height
        progress.frame = NSRect(x: margin, y: bounds.height - margin - s.line / 2 - height / 2, width: max(0, bounds.width - margin * 2), height: height)
        // The ones in the middle, on the card's own middle, the same distance apart, as a player's controls sit.
        let side = s.center
        let middle = NSPoint(x: bounds.midX, y: round(bounds.midY))
        let row = MiniPlayerLayout.centerRow(width: bounds.width, side: side, least: side + Tokens.Space.x2, inset: pad,
                                             seekable: isSeekable, tracks: !tracks.isEmpty)
        rewindButton.isHidden = !row.skips
        forwardButton.isHidden = !row.skips
        previousButton.isHidden = !tracks.contains(.previous)
        nextButton.isHidden = !tracks.contains(.next)
        let outer = row.skips ? row.gap * 2 : row.gap
        for (button, dx) in [(previousButton, -outer), (rewindButton, -row.gap), (playButton, 0), (forwardButton, row.gap), (nextButton, outer)] {
            button.frame = NSRect(x: round(middle.x + dx - side / 2), y: round(middle.y - side / 2), width: side, height: side)
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColors()
    }

    private func refreshColors() {
        Tokens.Motion.withoutAnimation {
            edge.layer?.borderColor = cgColor(Tokens.Color.panelEdge)
        }
    }

    // MARK: State

    /// What the dock button does; nil hides it (no sidebar here that can take the video).
    var dockControl: MiniPlayerLayout.DockControl? {
        didSet {
            guard dockControl != oldValue else { return }
            dockButton.isHidden = dockControl == nil
            if let dockControl { dockButton.toolTip = NowPlayingView.dockTitle(dockControl) }
            needsLayout = true
        }
    }
    /// The sidebar's side, which the dock glyph shows.
    var dockOnRight = false {
        didSet { if dockOnRight != oldValue { needsLayout = true } }
    }

    /// False while its picture can't show here: the placeholder covers the page, which plays on under it.
    var showsPicture = true {
        didSet {
            guard fadesToPicture, showsPicture, !oldValue, !placeholder.isHidden else { placeholder.isHidden = showsPicture; return }
            // Seen already, it fades from over the picture.
            let placeholder = placeholder
            Tokens.Motion.animate(Tokens.Motion.change, { placeholder.animator().alphaValue = 0 }, completion: { [weak self] in
                placeholder.alphaValue = 1
                if let self { placeholder.isHidden = self.showsPicture }
            })
        }
    }
    /// The placeholder goes in a short fade when the picture comes, not at once.
    var fadesToPicture = false

    /// Whether a still stands in for the page.
    var hasStill: Bool { !still.isHidden && !stillGoing }
    private var stillGoing = false

    /// The part of the picture the still shows, 0 to 1 from its top left: all of it, unless the video was partly
    /// out of its page's view.
    private var stillPart = CGRect(x: 0, y: 0, width: 1, height: 1)

    /// Shows a still of the video over the page's place, or takes it away (nil): `animated`, in a short fade.
    func setStill(_ image: CGImage?, part: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), animated: Bool) {
        if let image {
            stillPart = part
            stillGoing = false
            still.layer?.contents = image
            still.isHidden = false
            Tokens.Motion.withoutAnimation { still.alphaValue = animated ? 0 : 1 }
            if animated { Tokens.Motion.animate(Tokens.Motion.change) { self.still.animator().alphaValue = 1 } }
            needsLayout = true
            return
        }
        guard !still.isHidden, !stillGoing else { return }
        let done: @MainActor () -> Void = { [weak self] in
            guard let self, self.stillGoing else { return }
            self.stillGoing = false
            self.still.isHidden = true
            self.still.layer?.contents = nil
        }
        stillGoing = true
        guard animated else { done(); return }
        Tokens.Motion.animate(Tokens.Motion.change, { self.still.animator().alphaValue = 0 }, completion: done)
    }

    /// The video's state: play or pause, its time, and whether it can be skipped through at all (not a live stream).
    func update(_ video: PageVideo) {
        let playing = video.isPlaying
        let changed = playing != isPlaying
        isPlaying = playing
        if changed, !isGoing { showControls(animated: true) }
        let symbol = playing ? "pause.fill" : "play.fill"
        if playButton.symbol != symbol {
            let tip = playing ? String(localized: "Pause", comment: "Tooltip of the mini player's play button while the video plays.")
                : String(localized: "Play", comment: "Tooltip of the mini player's play button while the video is paused.")
            playButton.symbol = symbol
            Self.setGlyph(symbol, size: sizes.playGlyph, weight: sizes.weight, byWeight: true, on: playButton)
            playButton.toolTip = tip
        }
        let seekable = video.duration != nil
        if seekable != isSeekable {
            isSeekable = seekable
            needsLayout = true
        }
        progress.isHidden = !seekable
        if let duration = video.duration, duration > 0 { progress.setFraction(video.time / duration) }
    }

    /// The video can be skipped through: the skips show where there's room (`layoutControls`).
    private var isSeekable = false

    /// The page's previous and next it has set, for the buttons that show.
    private(set) var tracks: Set<MediaSessionActions.Action> = []

    func setTracks(_ tracks: Set<MediaSessionActions.Action>) {
        guard tracks != self.tracks else { return }
        self.tracks = tracks
        needsLayout = true
    }

    /// The previous and next buttons laid out to show.
    var shownTracks: Set<MediaSessionActions.Action> {
        layoutSubtreeIfNeeded()
        return Set([(MediaSessionActions.Action.previous, previousButton), (.next, nextButton)].filter { !$0.1.isHidden }.map(\.0))
    }

    // MARK: Showing up and going

    /// Fades as it goes, then lets the page go: to `handOff` when given (a minimized video's page, to be kept in the
    /// window), unless something else took it meanwhile.
    func disappear(handOff: ((PageHolder) -> Void)? = nil) {
        isGoing = true
        setControls(false, animated: false)
        Tokens.Motion.present(self, from: .point(CGPoint(x: 0.5, y: 0.5)), entering: false) { [weak self] in
            guard let self else { return }
            if let handOff, let holder, holder.superview === host {
                self.holder = nil
                handOff(holder)
            } else {
                release()
            }
            dismiss()
        }
    }

    /// Out of sight at once, its panel with it.
    func dismiss() {
        let panel = self.panel
        (superview as? MiniPlayerDock)?.release(self)
        removeFromSuperview()
        panel?.orderOut(nil)
    }
    /// Fading out as it closes or is put away.
    private(set) var isGoing = false

    // MARK: Pointer

    /// Only the controls take clicks; everywhere else the card is one thing to drag, click or double-click. The page
    /// inside never gets the pointer, so it can't be clicked or scrolled from here.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isGoing, !isHidden, frame.contains(point) else { return nil }
        if let dock = superview as? MiniPlayerDock, !dock.isShown { return nil }
        // Not shown yet (`MiniPlayer.reveal`): what's under it takes the pointer.
        if (layer?.opacity ?? 1) == 0 { return nil }
        let local = convert(point, from: superview)
        // A button wins over the edge it sits near, so a press on close or the site's corner is never a resize; the
        // edges resize everywhere else, the time line's bottom included, which the time line has the rest of.
        if let hit = controlHit(at: local), hit is InteractiveView { return hit }
        if !isDocked, !MiniPlayerLayout.edges(at: local, in: bounds.size).isEmpty { return self }
        return controlHit(at: local) ?? self
    }

    /// The control under a point in the card's own terms, while the controls show.
    /// Paused, the play button shows on its own and takes a press too.
    private func controlHit(at local: NSPoint) -> NSView? {
        let direct = controls.hitTest(local).flatMap { $0 is InteractiveView || $0 is MiniPlayerProgress ? $0 : nil }
        guard let hit = direct ?? reachedButton(at: local), !hit.isHidden else { return nil }
        return showsControls || (!isPlaying && hit === playButton) ? hit : nil
    }

    /// The smallest a button's target is: a docked card's smaller buttons take a press this near, the nearest one
    /// where two reach.
    static let leastTarget: CGFloat = 28

    private func reachedButton(at local: NSPoint) -> NSView? {
        let buttons: [NSView] = [dockButton, minimizeButton, closeButton, previousButton, rewindButton, playButton, forwardButton, nextButton]
        let reaching = buttons.filter { button in
            guard !button.isHidden else { return false }
            let frame = convert(button.frame, from: button.superview)
            let dx = max(0, (Self.leastTarget - frame.width) / 2), dy = max(0, (Self.leastTarget - frame.height) / 2)
            return frame.insetBy(dx: -dx, dy: -dy).contains(local)
        }
        return reaching.min { a, b in
            let fa = convert(a.frame, from: a.superview), fb = convert(b.frame, from: b.superview)
            return hypot(fa.midX - local.x, fa.midY - local.y) < hypot(fb.midX - local.x, fb.midY - local.y)
        }
    }

    private var tracking: NSTrackingArea?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        // Over another app too: it floats there.
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { onPointer?(); keepControls() }
    override func mouseMoved(with event: NSEvent) {
        // The pointer itself moving, not the finger's own: hover takes over.
        if touchRevealed, ProcessInfo.processInfo.systemUptime - fingerAt > 1 { TouchReveal.pointerMoved(over: self) }
        keepControls()
        if !isDocked { showResizeCursor(at: convert(event.locationInWindow, from: nil)) }
    }
    override func mouseExited(with event: NSEvent) {
        if !isDragging, !isDocked { NSCursor.arrow.set() }
        // Shown by a tap: the finger lifting isn't the pointer leaving.
        guard !isDragging, !progress.isScrubbing, !touchRevealed else { return }
        hideTimer?.invalidate()
        setControls(false, animated: true)
    }
    override func scrollWheel(with event: NSEvent) {}

    // MARK: Keyboard

    /// Clicked, it takes the keyboard, as a player window does: Space plays or pauses, Esc and ⌘W close it. The
    /// page you were on gets it back when you click there, or as the card goes.
    override var acceptsFirstResponder: Bool { !isDocked }

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function]).isEmpty
        if plain, event.keyCode == 49 { onToggle?(); return }
        if plain, event.keyCode == 53 { onClose?(); return }
        super.keyDown(with: event)
    }

    /// ⌘W in its own panel, which the menu bar may not reach while another app is in front.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        if window?.firstResponder === self, flags == .command, Shortcuts.latinKey(of: event) == "w" { onClose?(); return true }
        // ⌘← and ⌘→ go to the page's previous and next, as in Music, when it has them.
        let arrows: [UInt16: MediaSessionActions.Action] = [123: .previous, 124: .next]
        if window?.firstResponder === self, flags == .command, let action = arrows[event.keyCode], tracks.contains(action) {
            onTrack?(action)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { onClose?() }

    /// Docked, Zigzag's own menu opens from the press itself, never from AppKit's menu tracking.
    override func menu(for event: NSEvent) -> NSMenu? { isDocked ? nil : onMenu?() }

    /// The menu drawn as the sidebar's rows draw theirs, for a press on the docked card, which goes on through it.
    private func pressOpensMenu(_ event: NSEvent) -> Bool {
        guard isDocked, let menu = onMenu?() else { return false }
        MenuPanel.opening(from: event) { MenuPanel.show(menu: menu, from: self, placement: .at(event.locationInWindow)) }
        return true
    }

    override func rightMouseDown(with event: NSEvent) {
        if !pressOpensMenu(event) { super.rightMouseDown(with: event) }
    }

    override func rightMouseDragged(with event: NSEvent) {
        if !isDocked || !MenuPanel.pressDragged(event) { super.rightMouseDragged(with: event) }
    }

    override func rightMouseUp(with event: NSEvent) {
        if !isDocked || !MenuPanel.pressReleased(event) { super.rightMouseUp(with: event) }
    }

    override func accessibilityPerformShowMenu() -> Bool {
        guard let menu = onMenu?() else { return false }
        if isDocked {
            MenuPanel.show(menu: menu, from: self, placement: .at(convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil)))
            return true
        }
        menu.popUp(positioning: nil, at: NSPoint(x: bounds.midX, y: bounds.midY), in: self)
        return true
    }

    /// ⌘W (File › Close Tab) closes the card while it has the keyboard, not the tab under it.
    @objc func closeTab(_ sender: Any?) { onClose?() }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private(set) var showsControls = false
    private var hideTimer: Timer?

    /// Up, and up for a while longer: the pointer is on the card.
    private func keepControls() {
        setControls(true, animated: true)
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: Self.idleHide, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.isDragging, !self.progress.isScrubbing else { return }
                // Over a button, they stay.
                if let window = self.window, let hit = self.hitTest(self.superview?.convert(window.mouseLocationOutsideOfEventStream, from: nil) ?? .zero),
                   hit !== self { return }
                self.setControls(false, animated: true)
            }
        }
    }

    // MARK: Touch

    /// Shown by a tap, as hovering shows them (`TouchReveal`), until another tap on the card, a finger elsewhere, the
    /// pointer, or `idleHide` with nothing tapped.
    private(set) var touchRevealed = false
    /// When the controls last came up, and when the finger now down landed.
    private var shownAt: TimeInterval = 0
    private var fingerAt: TimeInterval = 0

    private func addTouchWatch() {
        let watch = TouchWatch()
        watch.onDown = { [weak self] _ in self?.touchDown() }
        watch.onTap = { [weak self] point in
            guard let self else { return }
            self.touchTapped(at: self.convert(point, from: nil))
        }
        addGestureRecognizer(watch)
    }

    func touchDown(at time: TimeInterval = ProcessInfo.processInfo.systemUptime) { fingerAt = time }

    /// A tap at `point` (the card's own), once AppKit's click from it has gone through: on a control that showed, the
    /// click pressed it and the controls stay; anywhere else they come up, or go if they were up before the finger
    /// landed (the click itself brings them up a moment before).
    func touchTapped(at point: NSPoint) {
        guard !isGoing else { return }
        let wasShowing = showsControls && shownAt < fingerAt - 0.3
        let onControl = controlHit(at: point).map { $0 is InteractiveView || $0 is MiniPlayerProgress } ?? false
        if wasShowing, !onControl {
            if TouchReveal.isRevealed(self) { TouchReveal.finish() }
            touchRevealed = false
            hideTimer?.invalidate()
            setControls(false, animated: true)
            return
        }
        touchRevealed = true
        setControls(true, animated: true)
        TouchReveal.reveal(self) { [weak self] in
            guard let self, self.touchRevealed else { return }
            self.touchRevealed = false
            self.hideTimer?.invalidate()
            if !self.progress.isScrubbing { self.setControls(false, animated: true) }
        }
        hideTimer?.invalidate()
        hideTimer = Timer.scheduledTimer(withTimeInterval: Self.idleHide, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.touchRevealed, !self.progress.isScrubbing, !self.isDragging else { return }
                if TouchReveal.isRevealed(self) { TouchReveal.finish() } else { self.touchRevealed = false; self.setControls(false, animated: true) }
            }
        }
    }

    /// The controls come and go in a quick fade: they sit over a moving picture, so a cut would flash.
    func setControls(_ on: Bool, animated: Bool) {
        guard on != showsControls else { return }
        showsControls = on
        if on { shownAt = ProcessInfo.processInfo.systemUptime }
        showControls(animated: animated)
        if !on { [backButton, dockButton, minimizeButton, closeButton, previousButton, rewindButton, playButton, forwardButton, nextButton].forEach { $0.isHovered = false } }
    }

    /// When paused, the play button stays visible without hover; other controls show only on hover.
    private func showControls(animated: Bool) {
        let all: CGFloat = showsControls ? 1 : 0
        let play: CGFloat = showsControls || !isPlaying ? 1 : 0
        playButton.setAloneOverMedia(!showsControls && !isPlaying, animated: animated)
        let rest: [NSView] = [scrim, backButton, dockButton, minimizeButton, closeButton, previousButton, rewindButton, forwardButton, nextButton, progress]
        let apply = {
            self.controls.animator().alphaValue = play
            rest.forEach { $0.animator().alphaValue = all }
            self.placeholder.words.forEach { $0.animator().alphaValue = 1 - all }
        }
        // A change of state in place, as the Mac's Picture in Picture fades its controls; not a press's snap.
        if animated {
            Tokens.Motion.animate(Tokens.Motion.change) { apply() }
        } else {
            Tokens.Motion.withoutAnimation {
                self.controls.alphaValue = play
                rest.forEach { $0.alphaValue = all }
                self.placeholder.words.forEach { $0.alphaValue = 1 - all }
            }
        }
    }

    // MARK: Dragging

    /// Moved or resized by the pointer, right now.
    private(set) var isDragging = false
    private var pressPoint: NSPoint?
    private var pressFrame: NSRect = .zero
    /// The edges a press took hold of, to resize the card by; none to move it.
    private var resizing: MiniPlayerLayout.Edges = []

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control), pressOpensMenu(event) { return }
        let edges: MiniPlayerLayout.Edges = isDocked ? [] : MiniPlayerLayout.edges(at: convert(event.locationInWindow, from: nil), in: bounds.size)
        // Twice on the card: back to its tab, as Arc's does.
        if event.clickCount == 2, edges.isEmpty { pressPoint = nil; onBack?(); return }
        onPointer?()
        pressPoint = Self.pointer
        pressFrame = globalFrame
        resizing = edges
    }

    override func mouseDragged(with event: NSEvent) {
        if isDocked, MenuPanel.pressDragged(event) { return }
        guard let start = pressPoint else { return }
        // On screen, not in the panel, which moves under the pointer.
        let point = Self.pointer
        let dx = point.x - start.x, dy = point.y - start.y
        if !isDragging {
            // An edge takes hold at once; the card itself after a few points, so a click stays a click.
            guard !resizing.isEmpty || hypot(dx, dy) > 4 else { return }
            // Docked, it stays in its slot: its dock button floats it.
            if isDocked { return }
            isDragging = true
        }
        if resizing.isEmpty {
            moveTo(NSPoint(x: pressFrame.minX + dx, y: pressFrame.minY + dy))
        } else {
            resize(by: CGSize(width: dx, height: dy))
        }
    }

    /// Its held edges follow the pointer, the video's shape kept.
    private func resize(by delta: CGSize) {
        let target = MiniPlayerLayout.resized(pressFrame, from: resizing, by: delta, in: dragArea(NSPoint(x: pressFrame.midX, y: pressFrame.midY)))
        guard target != globalFrame else { return }
        globalFrame = target
        onResize?()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        window?.invalidateCursorRects(for: self)
    }

    /// The resize arrows along its edges and at its corners, as a window's.
    override func resetCursorRects() {
        super.resetCursorRects()
        let w = bounds.width, h = bounds.height, g = MiniPlayerLayout.grip, c = MiniPlayerLayout.cornerGrip
        guard !isDocked, w > c * 2, h > c * 2 else { return }
        let zones: [(NSRect, NSCursor.FrameResizePosition)] = [
            (NSRect(x: c, y: 0, width: w - c * 2, height: g), .top),
            (NSRect(x: c, y: h - g, width: w - c * 2, height: g), .bottom),
            (NSRect(x: 0, y: c, width: g, height: h - c * 2), .left),
            (NSRect(x: w - g, y: c, width: g, height: h - c * 2), .right),
            (NSRect(x: 0, y: 0, width: c, height: c), .topLeft),
            (NSRect(x: w - c, y: 0, width: c, height: c), .topRight),
            (NSRect(x: 0, y: h - c, width: c, height: c), .bottomLeft),
            (NSRect(x: w - c, y: h - c, width: c, height: c), .bottomRight),
        ]
        for (rect, position) in zones { addCursorRect(rect, cursor: .frameResize(position: position, directions: .all)) }
    }

    /// The resize arrows as the pointer nears an edge or a corner. Cursor rectangles only work in the key window and
    /// the card's panel almost never is, so the pointer's moves set them, as they do for any window behind others.
    private func showResizeCursor(at point: NSPoint) {
        guard !isDragging else { return }
        // Over a button the pointer is a pointer: the button takes the press, not the edge.
        let edges: MiniPlayerLayout.Edges = controlHit(at: point) is InteractiveView ? [] : MiniPlayerLayout.edges(at: point, in: bounds.size)
        let position: NSCursor.FrameResizePosition? = switch edges {
        case [.top, .left]: .topLeft
        case [.top, .right]: .topRight
        case [.bottom, .left]: .bottomLeft
        case [.bottom, .right]: .bottomRight
        case [.top]: .top
        case [.bottom]: .bottom
        case [.left]: .left
        case [.right]: .right
        default: nil
        }
        (position.map { NSCursor.frameResize(position: $0, directions: .all) } ?? .arrow).set()
    }

    /// Glides to where it comes to rest after a drag, briefly, as a window snaps; at once with Reduce Motion.
    /// Meanwhile the page inside keeps the card's size, so nothing jumps.
    /// `then`: once it's there, before it's placed again.
    func settle(at target: NSRect, then: (@MainActor () -> Void)? = nil) {
        guard !isDocked, target != globalFrame else { then?(); return }
        guard let window = panel else { frame = target; then?(); return }
        isSettling = true
        settleGeneration &+= 1
        let generation = settleGeneration
        Tokens.Motion.animate(Tokens.Motion.snappy, moves: true) {
            window.animator().setFrame(MiniPlayer.global(target), display: true)
        } completion: { [weak self] in
            if let self, self.settleGeneration == generation { self.isSettling = false }
            then?()
            // The window may have changed meanwhile: placed again for it.
            self?.onResize?()
        }
    }

    /// Slides the panel to `target` on the drawer's curve while the hidden sidebar comes out or tucks away.
    /// `isSettling` keeps `place()` from snapping it to an older frame until it lands.
    func slide(to target: NSRect, curve: Tokens.Motion.Curve) {
        guard !isDocked, target != globalFrame else { return }
        guard let window = panel else { frame = target; return }
        isSettling = true
        settleGeneration &+= 1
        let generation = settleGeneration
        Tokens.Motion.animate(curve, evenFromKeyboard: true, moves: true) {
            window.animator().setFrame(MiniPlayer.global(target), display: true)
        } completion: { [weak self] in
            guard let self, self.settleGeneration == generation else { return }
            self.isSettling = false
            self.onResize?()
        }
    }
    private var settleGeneration = 0
    private(set) var isSettling = false

    /// Follows the pointer, never off the screen it's on.
    private func moveTo(_ origin: NSPoint, pointer: NSPoint? = nil) {
        let size = globalFrame.size
        globalFrame = MiniPlayerLayout.clamp(NSRect(origin: origin, size: size), in: dragArea(pointer ?? Self.pointer))
    }

    /// The pointer on screen, as `globalFrame` has it.
    private static var pointer: NSPoint {
        MiniPlayer.global(NSRect(origin: NSEvent.mouseLocation, size: .zero)).origin
    }

    override func mouseUp(with event: NSEvent) {
        if isDocked, MenuPanel.pressReleased(event) { return }
        guard pressPoint != nil else { return }
        pressPoint = nil
        let resized = !resizing.isEmpty
        resizing = []
        if isDragging {
            isDragging = false
            // It stays where it was let go: a player you place yourself shouldn't jump to a corner.
            if resized { onResized?() } else { onMoved?() }
        } else {
            // The keyboard, as a player's window takes it; its panel never brings Zigzag in front of the app you're in.
            // Docked, the page you're on keeps it.
            panel?.makeKey()
            panel?.makeFirstResponder(self)
        }
        // They go a moment after you let go, a drag's pointer off the card too.
        keepControls()
    }

    #if DEBUG
    /// Scripted checks: the controls as the pointer brings them, without a pointer.
    func debugHover(_ on: Bool) {
        if on { setControls(true, animated: false); hideTimer?.invalidate() } else { setControls(false, animated: false) }
    }
    /// One control as if the pointer were on it (`hover`), pressing it (`press`), or neither (`off`).
    func debugButton(_ name: String, _ state: String) {
        let all: [String: InteractiveView] = ["site": backButton, "dock": dockButton, "minimize": minimizeButton, "close": closeButton,
                                              "rewind": rewindButton, "play": playButton, "forward": forwardButton,
                                              "previous": previousButton, "next": nextButton]
        guard let button = all[name] else { return }
        button.isHovered = state != "off"
        button.isPressed = state == "press"
    }
    var debugDockButton: IconButton { dockButton }
    /// The controls are up and on their way out.
    var debugControlsLeaveSoon: Bool { showsControls && hideTimer?.isValid == true }
    var debugSiteButton: MiniPlayerSiteButton { backButton }
    var debugPlayButton: IconButton { playButton }
    /// The still standing in for the page, and the part of the picture it shows (0 to 1 from its top left).
    var debugStill: (image: CGImage, part: CGRect)? {
        guard hasStill, let contents = still.layer?.contents else { return nil }
        return (contents as! CGImage, stillPart)
    }
    /// The dark card with the site's name covers the picture.
    var debugPlaceholderShows: Bool { !placeholder.isHidden }
    private(set) weak var debugFirstWindow: NSWindow?
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if debugFirstWindow == nil { debugFirstWindow = window }
    }
    /// The hover shade's place in the card, and its corners.
    var debugShade: (frame: NSRect, radius: CGFloat) { (convert(scrim.frame, from: scrim.superview), controls.layer?.cornerRadius ?? 0) }
    /// Where the page shows through the card's black, docked; nil where it all shows.
    var debugPictureHole: NSRect? { matte.isHidden ? nil : matte.hole }
    /// The view the page sits in, placed as the card shows it.
    var debugPageHost: NSView { host }
    /// The corner glyphs' ink from the card's edges, which the time line keeps too.
    var debugMargin: CGFloat { visibleMargin }
    /// The pointer on the time line.
    func debugTimeHot(_ on: Bool) { progress.debugHot(on) }
    /// The shown controls' frames in the card, by name, for measuring.
    var debugControlFrames: [String: NSRect] {
        let all: [String: NSView] = ["site": backButton, "dock": dockButton, "minimize": minimizeButton, "close": closeButton,
                                     "rewind": rewindButton, "play": playButton, "forward": forwardButton, "previous": previousButton,
                                     "next": nextButton, "time": progress]
        return all.filter { !$0.value.isHidden }.mapValues { convert($0.frame, from: $0.superview) }
    }
    /// What a press at this point in the card takes, as the pointer finds it.
    func debugHit(at point: NSPoint) -> String? {
        let all: [String: NSView] = ["site": backButton, "dock": dockButton, "minimize": minimizeButton, "close": closeButton,
                                     "rewind": rewindButton, "play": playButton, "forward": forwardButton, "previous": previousButton,
                                     "next": nextButton, "time": progress]
        guard let hit = controlHit(at: point) else { return nil }
        return all.first { $0.value === hit }?.key
    }
    func debugPress(_ name: String) {
        switch name {
        case "back", "site": onBack?()
        case "close": onClose?()
        case "minimize": onMinimize?()
        case "dock": if dockControl != nil { onDock?() }
        case "play": onToggle?()
        case "rewind": onSeek?(-15)
        case "forward": onSeek?(15)
        case "previous": if tracks.contains(.previous) { onTrack?(.previous) }
        case "next": if tracks.contains(.next) { onTrack?(.next) }
        case "double": onBack?()
        default: break
        }
    }
    /// A drag of these edges (l, r, t, b; "tl" a corner) by this much, let go where it ends.
    func debugResize(_ edges: String, dx: CGFloat, dy: CGFloat) {
        let names: [Character: MiniPlayerLayout.Edges] = ["l": .left, "r": .right, "t": .top, "b": .bottom]
        resizing = MiniPlayerLayout.Edges(edges.compactMap { names[$0] })
        pressFrame = globalFrame
        isDragging = true
        resize(by: CGSize(width: dx, height: dy))
        isDragging = false
        resizing = []
        onResized?()
    }
    /// A drag of the card by this much, let go where it ends.
    func debugDrag(dx: CGFloat, dy: CGFloat) {
        isDragging = true
        let from = globalFrame
        let to = NSPoint(x: from.minX + dx, y: from.minY + dy)
        moveTo(to, pointer: NSPoint(x: to.x + from.width / 2, y: to.y + from.height / 2))
        isDragging = false
        onMoved?()
    }
    /// A drag let go with the pointer at this point on screen (as `globalFrame` has it), the card's middle under it.
    func debugDrop(at point: NSPoint) {
        guard !isDocked else { return }
        isDragging = true
        let size = globalFrame.size
        moveTo(NSPoint(x: point.x - size.width / 2, y: point.y - size.height / 2), pointer: point)
        isDragging = false
        pressPoint = nil
        onMoved?()
    }
    #endif
}

/// The site's name with the arrow back to its tab, in the card's top left: one button, the name as much as the arrow.
/// White on a soft shadow, as the buttons are; where the name doesn't fit whole, the arrow alone.
final class MiniPlayerSiteButton: InteractiveView {
    private let arrow = NSImageView()
    private let label = Label("", font: Tokens.Font.small(MiniPlayerView.weight), color: .white)
    var title = "" {
        didSet {
            label.stringValue = title
            toolTip = String(localized: "Back to \(title)", comment: "Tooltip of the mini player's site name: goes back to the tab its video is from. The placeholder is a domain, like youtube.com.")
            needsLayout = true
        }
    }
    var sizes = MiniPlayerView.Sizes.floating {
        didSet { if sizes != oldValue { applySizes() } }
    }
    var showsName = true {
        didSet {
            label.isHidden = !showsName
            needsLayout = true
        }
    }
    private var arrowInk: CGSize = .zero
    private var arrowWidth: CGFloat = 0
    /// From the pill's left edge to the arrow's ink, and from the arrow to the name.
    private var margin: CGFloat { round((sizes.top - arrowWidth) / 2) }
    /// From the name to the pill's round end, as a quiet pill's words (`PillButton`).
    static let wordsPad = Tokens.Space.x3

    override init(frame: NSRect) {
        super.init(frame: frame)
        pressScales = true
        layer?.cornerCurve = .continuous
        arrow.imageScaling = .scaleNone
        arrow.contentTintColor = .white
        label.lineBreakMode = .byTruncatingTail
        for view in [arrow, label] as [NSView] {
            addSubview(view)
            view.castMediaShadow()
        }
        applySizes()
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var toolTip: String? { didSet { setAccessibilityLabel(toolTip) } }

    private func applySizes() {
        let glyph = MiniPlayerView.matched("arrow.up.left", to: sizes.topGlyph)
        let image = MiniPlayerView.overlayGlyph("arrow.up.left", size: glyph.size, weight: glyph.weight)
        let key = "overlay arrow.up.left \(glyph.size) \(glyph.weight.rawValue)"
        arrow.image = image
        arrowInk = Tokens.Symbol.inkOffset(of: image, key: key)
        arrowWidth = Tokens.Symbol.inkSize(of: image, key: key).width
        stateDidChange(animated: false)
        needsLayout = true
    }

    /// Wide enough for the whole name.
    var fittingWidth: CGFloat {
        let text = ceil((title as NSString).size(withAttributes: [.font: label.font ?? Tokens.Font.small(MiniPlayerView.weight)]).width)
        return sizes.top + text + Self.wordsPad
    }

    override func layout() {
        super.layout()
        // With its name, a capsule as every button with words; the arrow alone, the top row's buttons' corners.
        layer?.cornerRadius = showsName ? Tokens.Metric.buttonRadius(height: bounds.height) : sizes.radius
        // The arrow's ink in the middle of a square as tall as the pill, as a glyph is in the close's.
        let side = sizes.top
        arrow.frame = NSRect(x: 0, y: 0, width: side, height: side).offsetBy(dx: -arrowInk.width, dy: arrowInk.height)
        // The name's capitals on the pill's middle line, `margin` after the arrow's ink, `wordsPad` before the pill's end.
        let x = side - Label.inset
        label.frame = NSRect(x: x, y: label.centeredY(in: bounds.height), width: max(0, bounds.width - Self.wordsPad - x + Label.inset),
                             height: ceil(label.intrinsicContentSize.height))
    }

    override func stateDidChange(animated: Bool) {
        // The card's other buttons' washes (`IconButton.isOverMedia`).
        let fill: NSColor? = isPressed ? Tokens.Color.mediaPressed : isHovered ? Tokens.Color.mediaHover : nil
        layer?.set(backgroundColor: fill?.cgColor, animated: animated && !isHovered)
    }

    #if DEBUG
    /// From the name's ink to the pill's right end.
    var debugNameTrail: CGFloat { bounds.width - (label.frame.maxX - Label.inset) }
    #endif
}

/// The dim under the card's controls: a light one over the whole picture, for the glyphs in the middle, and gentle
/// shades toward the top and bottom edges, where the top row and the time line sit, as Picture in Picture's.
private final class MiniPlayerScrim: NSView {
    private let dim = CALayer()
    private let top = CAGradientLayer()
    private let bottom = CAGradientLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        dim.backgroundColor = NSColor.black.withAlphaComponent(0.14).cgColor
        layer?.addSublayer(dim)
        for shade in [top, bottom] {
            shade.colors = [NSColor.black.withAlphaComponent(0.5).cgColor, NSColor.black.withAlphaComponent(0).cgColor]
            layer?.addSublayer(shade)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        Tokens.Motion.withoutAnimation {
            let shade = min(bounds.height * 0.42, 72)
            dim.frame = bounds
            // A flipped view's layer runs down too: the top shade darkens toward y 0.
            top.frame = CGRect(x: 0, y: 0, width: bounds.width, height: shade)
            top.startPoint = CGPoint(x: 0.5, y: 0)
            top.endPoint = CGPoint(x: 0.5, y: 1)
            bottom.frame = CGRect(x: 0, y: bounds.height - shade, width: bounds.width, height: shade)
            bottom.startPoint = CGPoint(x: 0.5, y: 1)
            bottom.endPoint = CGPoint(x: 0.5, y: 0)
        }
    }
}

/// What the card shows when the page's picture can't show in it (protected, or in a frame it can't find): the site's
/// name under a quiet video glyph, on a dark card. Under the controls, which fade it as they come.
private final class MiniPlayerPlaceholder: NSView {
    private let glyph = NSImageView()
    private let label = Label("", font: Tokens.Font.small(.semibold), color: NSColor.white.withAlphaComponent(0.72))
    var title = "" { didSet { label.stringValue = title; needsLayout = true } }
    /// The glyph and the name, which make way for the controls; the dark card stays under them.
    var words: [NSView] { [glyph, label] }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = NSColor(white: 0.11, alpha: 1).cgColor
        glyph.image = NSImage(systemSymbolName: "play.rectangle", accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: 22, weight: .regular))
        glyph.contentTintColor = NSColor.white.withAlphaComponent(0.45)
        glyph.imageScaling = .scaleNone
        label.alignment = .center
        label.lineBreakMode = .byTruncatingTail
        addSubview(glyph)
        addSubview(label)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        let glyphSide: CGFloat = 28, gap = Tokens.Space.x2
        let h = ceil(label.intrinsicContentSize.height)
        let top = round((bounds.height - glyphSide - gap - h) / 2)
        glyph.frame = NSRect(x: round((bounds.width - glyphSide) / 2), y: top, width: glyphSide, height: glyphSide)
        let inset = Tokens.Space.x4
        label.frame = NSRect(x: inset, y: top + glyphSide + gap, width: max(0, bounds.width - inset * 2), height: h)
    }
}

/// The card's black around a hole where the picture shows.
private final class MiniPlayerMatte: NSView {
    private let shape = CAShapeLayer()
    /// Where the picture shows; nil covers nothing.
    var hole: CGRect? {
        didSet { if hole != oldValue { needsLayout = true } }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        shape.fillColor = .black
        shape.fillRule = .evenOdd
        layer?.addSublayer(shape)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        Tokens.Motion.withoutAnimation {
            shape.frame = bounds
            let path = CGMutablePath()
            if let hole {
                path.addRect(bounds)
                path.addRect(hole)
            }
            shape.path = path
            isHidden = hole == nil
        }
    }
}

/// A picture of the video, filling its place as the video does.
private final class MiniPlayerStill: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.contentsGravity = .resizeAspectFill
        layer?.masksToBounds = true
        layer?.backgroundColor = .black
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A holder whose y runs down, for the card's controls.
private final class MiniPlayerControls: NSView {
    nonisolated override var isFlipped: Bool { true }
}

/// The card's rounded outline: drawn, never clicked.
private final class MiniPlayerShape: NSView {
    var radius: CGFloat = 0 { didSet { layer?.cornerRadius = radius } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// A view whose y runs down, as the page's does, so the part of the page that shows is placed from its top.
private final class MiniPlayerPage: NSView {
    nonisolated override var isFlipped: Bool { true }
    // The page inside never takes the pointer.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    // The page keeps its size while in here: a docked card's layout resized it with its holder by a fraction.
    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        if let page = (subview as? PageHolder)?.page, page.superview === subview { page.autoresizingMask = [] }
    }

    override func willRemoveSubview(_ subview: NSView) {
        super.willRemoveSubview(subview)
        if let page = (subview as? PageHolder)?.page, page.superview === subview { page.autoresizingMask = [.width, .height] }
    }
}

/// The video's time as a thin line along the card's bottom; press or drag on it to go to a point.
final class MiniPlayerProgress: NSView {
    static let height: CGFloat = 16
    /// The line's thickness (`MiniPlayerView.Sizes.line`).
    var line: CGFloat = 4 {
        didSet { if line != oldValue { needsLayout = true } }
    }
    private let track = CALayer()
    private let fill = CALayer()
    private var fraction: Double = 0
    var onSeek: ((Double) -> Void)?
    var onScrub: ((Double) -> Void)?
    /// VoiceOver's increment and decrement: 15 seconds on or back, as the card's buttons go.
    var onStep: ((Double) -> Void)?
    private(set) var isScrubbing = false {
        didSet { if isScrubbing != oldValue { placeBars(animated: true) } }
    }
    /// The pointer on it: the line thickens a little, as Safari's does, so it's plain where a press lands.
    private var isHot = false {
        didSet { if isHot != oldValue { placeBars(animated: true) } }
    }
    private var tracking: NSTrackingArea?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        track.backgroundColor = NSColor.white.withAlphaComponent(0.3).cgColor
        fill.backgroundColor = NSColor.white.cgColor
        for line in [track, fill] { layer?.addSublayer(line) }
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(String(localized: "Time", comment: "VoiceOver's name for the mini player's progress bar."))
    }

    required init?(coder: NSCoder) { fatalError() }

    func setFraction(_ value: Double) {
        guard !isScrubbing else { return }
        fraction = min(max(value.isFinite ? value : 0, 0), 1)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        placeBars(animated: false)
        setAccessibilityValue(fraction)
    }

    /// The line's thickness as shown: 2 points more under the pointer or while scrubbed, about its own middle.
    var shownLine: CGFloat { isHot || isScrubbing ? line + 2 : line }

    private func placeBars(animated: Bool) {
        let thick = shownLine
        let apply = {
            let y = (self.bounds.height - thick) / 2
            self.track.frame = CGRect(x: 0, y: y, width: self.bounds.width, height: thick)
            self.fill.frame = CGRect(x: 0, y: y, width: self.bounds.width * self.fraction, height: thick)
            for bar in [self.track, self.fill] { bar.cornerRadius = thick / 2 }
        }
        guard animated, !Tokens.Motion.reduceMotion else { return Tokens.Motion.withoutAnimation(apply) }
        let curve = Tokens.Motion.Role.feedback.curve()
        CATransaction.begin()
        CATransaction.setAnimationDuration(curve.duration * Tokens.Motion.debugSlowdown)
        CATransaction.setAnimationTimingFunction(curve.timing)
        apply()
        CATransaction.commit()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHot = true }
    override func mouseExited(with event: NSEvent) { isHot = false }
    #if DEBUG
    func debugHot(_ on: Bool) { isHot = on }
    #endif

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func accessibilityPerformIncrement() -> Bool { onStep?(15); return true }
    override func accessibilityPerformDecrement() -> Bool { onStep?(-15); return true }

    private func scrub(_ event: NSEvent) {
        let x = convert(event.locationInWindow, from: nil).x
        fraction = Double(min(max(x / max(bounds.width, 1), 0), 1))
        needsLayout = true
        onScrub?(fraction)
    }

    override func mouseDown(with event: NSEvent) {
        isScrubbing = true
        scrub(event)
    }

    override func mouseDragged(with event: NSEvent) { scrub(event) }

    override func mouseUp(with event: NSEvent) {
        scrub(event)
        isScrubbing = false
        onSeek?(fraction)
    }
}

/// The mini player's own floating window (#172): borderless and see-through around the card, it never makes Zigzag
/// the app in front, floats over other apps' windows, on every space and beside full screen windows, as the Mac's
/// Picture in Picture does, and stays when Zigzag isn't in front. Its shadow is the window's, in the card's shape.
final class MiniPlayerPanel: NSPanel {
    init() {
        // Its window is made as it first shows: a video docked straight away may never need it.
        super.init(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        isFloatingPanel = true
        level = .floating
        // A window that joins every Space is already on the next one before the switch finishes, and macOS can pick
        // Zigzag as the app there and pull its full-screen window across (#1033). Living on one Space and moving to
        // the active one as the card shows keeps it floating everywhere without that.
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        setSeeThrough(shadow: true)
        isMovable = false
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        tabbingMode = .disallowed
        contentView = MiniPlayerPanelContent(frame: NSRect(origin: .zero, size: frame.size))
    }

    /// Takes the card in, filling the panel: at first, and back from the sidebar's dock (#711).
    func take(_ card: MiniPlayerView) {
        guard let content = contentView else { return }
        card.autoresizingMask = [.width, .height]
        card.frame = content.bounds
        content.addSubview(card)
    }

    override var canBecomeKey: Bool { ZigzagApplication.panelMayTakeKeyboard }
    override var canBecomeMain: Bool { false }

    #if DEBUG
    /// A test copy started with `ZIGZAG_ORDER_BACK=1` keeps the card behind every other app's windows.
    override func orderFrontRegardless() {
        guard BrowserWindow.ordersBack else { return super.orderFrontRegardless() }
        level = .normal
        orderBack(nil)
    }
    #endif
}

/// The panel's view, running down as the card's places on screen do.
private final class MiniPlayerPanelContent: NSView {
    nonisolated override var isFlipped: Bool { true }
}
