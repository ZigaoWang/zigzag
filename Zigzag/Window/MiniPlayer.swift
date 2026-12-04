import AppKit
import WebKit

/// Arc's mini player: leave a tab while its video plays and the video keeps playing in a small card, until you come
/// back to the tab or close the card. The card floats in a panel of its own (#172), over the window and other apps,
/// on every space and beside full screen windows, as the Mac's Picture in Picture does. It is the tab's own live
/// page, moved into the card and scaled so only its video shows: nothing is copied or reloaded, the page keeps its
/// layout (its size never changes, so it never reflows), and sound simply carries on. It drags anywhere on screen;
/// minimized, it goes and the video plays on in its tab, out of sight. One per window, in private windows too, kept across spaces.
/// Settings › Tabs › Show a mini player when you switch tabs turns it off, as does Turn Off Mini Player in its menu.
final class MiniPlayer {
    private weak var controller: BrowserWindowController?
    private var model = MiniPlayerModel()
    private(set) weak var tab: Tab?
    private weak var webView: BrowserWebView?
    private(set) var card: MiniPlayerView?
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
    }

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

    var isShowing: Bool { model.tab != nil }

    /// The pointer is on the card, or the card is being dragged: the sidebar's hover previews hold off for the tabs
    /// under it, which you're not pointing at.
    var isUnderPointer: Bool {
        guard let card, let window = card.window, card.superview != nil, !card.isHiddenOrHasHiddenAncestor else { return false }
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
        let playing = PictureInPicture.followsTabs ? before.first { !shown.contains($0.id) && $0.id != model.tab && follows($0) } : nil
        apply(model.switched(shown: shown, playing: playing?.id))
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

    /// Keeps a page that's leaving the screen in the window, out of sight, until it stops playing (`park`).
    private func keepInWindow(_ webView: BrowserWebView, of tab: Tab) {
        guard let holder = tab.pageHolder else { return }
        park(webView, of: tab, frame: nil)
        parking.park(holder)
        parkedPageReported(webView)
    }

    /// Whether the tab is the one on screen in this window, or beside it in a split.
    private func isOnScreen(_ tab: Tab) -> Bool {
        guard let manager = controller?.tabManager, let front = manager.selectedTab else { return false }
        return manager.panes(of: front).contains { $0 === tab }
    }

    /// Whether this tab's video would follow you out of it: its page is on screen, and plays a video you were
    /// watching (`MiniPlayerLayout.followed`), not one it's leaving behind for a page on its way in.
    /// `anywhere`: scrolled out of view too, for leaving Zigzag (#691).
    private func follows(_ tab: Tab, anywhere: Bool = false) -> Bool {
        guard !tab.isOutsideTabList, !tab.isClosed, let webView = tab.webView, webView.window != nil, Self.isInPageCard(tab.pageHolder) else { return false }
        return PageVideos.shared.followed(in: webView, leavingPage: tab.isLeavingPage, anywhere: anywhere) != nil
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
        unpark { entry in
            guard let tab = entry.tab, let webView = entry.webView else { return true }
            // Or that another sharing window has since shown (#162).
            let elsewhere = controller?.tabManager.store.isShared == true && webView.window != nil && webView.window !== controller?.window
                && webView.fullscreenState == .notInFullscreen
            return tab.isClosed || controller?.tabManager.tab(with: tab.id) !== tab || tab.webView !== webView || elsewhere
        }
        guard let id = model.tab else { return }
        if let tab, !tab.isClosed, controller?.tabManager.tab(with: id) === tab, let webView, tab.webView === webView,
           let card, webView.isDescendant(of: card) { return }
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
        guard let tab, let manager = controller?.tabManager, let front = manager.selectedTab, isOnScreen(tab) else { return }
        apply(model.switched(shown: Set(manager.panes(of: front).map(\.id)), playing: nil))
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
        if home === controller, model.tab == tab.id, isOnScreen(tab), let front = controller.tabManager.selectedTab {
            apply(model.switched(shown: Set(controller.tabManager.panes(of: front).map(\.id)), playing: nil))
        }
        // From over another app, or a window put away in the Dock: the window comes forward with its tab.
        if let window = home.window {
            if window.isMiniaturized { window.deminiaturize(nil) }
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
        unpark { $0.tab?.id == id }
        apply(model.switched(shown: shown, playing: tab.id))
    }

    /// Right-click on the card: its buttons by name, and turning the mini player off.
    private func menu() -> NSMenu? {
        guard let card, tab != nil else { return nil }
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.addItem(SidebarMenus.Item(String(localized: "Back to \(card.siteName)", comment: "Tooltip of the mini player's site name: goes back to the tab its video is from. The placeholder is a domain, like youtube.com.")) { [weak self] in
            self?.returnToTab()
        })
        menu.addItem(SidebarMenus.Item(card.isPlaying ? String(localized: "Pause", comment: "Tooltip of the mini player's play button while the video plays.")
                                       : String(localized: "Play", comment: "Tooltip of the mini player's play button while the video is paused.")) { [weak self] in
            self?.command("toggle")
        })
        for (action, title) in [(MediaSessionActions.Action.previous, String(localized: "Previous Video", comment: "Tooltip, VoiceOver name and menu item of the mini player's button that goes to the page's previous video, shown when the site offers one.")),
                                (.next, String(localized: "Next Video", comment: "Tooltip, VoiceOver name and menu item of the mini player's button that goes to the page's next video, shown when the site offers one."))]
        where card.tracks.contains(action) {
            menu.addItem(SidebarMenus.Item(title) { [weak self] in self?.track(action) })
        }
        menu.addItem(.separator())
        menu.addItem(SidebarMenus.Item(String(localized: "Minimize", comment: "Tooltip of the mini player's button that hides it; the video keeps playing in its tab.")) { [weak self] in
            self?.minimize()
        })
        menu.addItem(SidebarMenus.Item(String(localized: "Close", comment: "Tooltip of the mini player's close button: stops the video and closes the player.")) { [weak self] in
            self?.close()
        })
        // Taken when Zigzag went to the background with its tab on screen: that's the other Settings › Tabs switch.
        if let tab, isOnScreen(tab) { return menu }
        menu.addItem(.separator())
        menu.addItem(SidebarMenus.Item(String(localized: "Turn Off Mini Player", comment: "Item in the mini player's right-click menu: videos stop following you into a mini player when you switch tabs (Settings › Tabs).")) { [weak self] in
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

    private func start(_ tab: Tab) {
        // A tab still on screen is only taken on leaving Zigzag, where its video may be scrolled out of view (#691).
        guard let controller, let webView = tab.webView, let holder = tab.pageHolder,
              let (frame, video) = PageVideos.shared.followed(in: webView, leavingPage: tab.isLeavingPage, anywhere: isOnScreen(tab)) else {
            _ = model.lost(tab.id)
            return
        }
        let root = controller.root
        self.tab = tab
        self.webView = webView
        frameID = frame.id
        videoIndex = video.index
        self.video = video
        frameOrigin = .zero
        frameFound = nil
        // Where the video was on screen, to grow the card out of; a frame's place in its page isn't known yet.
        let source: NSRect? = frame.isMain ? webView.convert(pictureRect(in: webView), to: root) : nil

        let card = MiniPlayerView()
        card.siteName = Self.siteName(tab.url)
        card.onBack = { [weak self] in self?.returnToTab() }
        card.onClose = { [weak self] in self?.close() }
        card.onMinimize = { [weak self] in self?.minimize() }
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
        let panel = MiniPlayerPanel(card: card)
        self.panel = panel
        card.adopt(holder)
        tab.isInMiniPlayer = true
        place()
        card.update(video)
        showsPicture()
        panel.orderFrontRegardless()
        let from = source.flatMap { rect in root.window.map { Self.global($0.convertToScreen(root.convert(rect, to: nil))) } }
        #if DEBUG
        debugLog("miniplayer appears from \(from.map { String(describing: $0) } ?? "its corner") to \(card.globalFrame)")
        #endif
        card.appear(from: from, corner: MiniPlayerLayout.growPoint(of: card.globalFrame, in: movableArea(for: currentPlace)))
        watchWindow()
        controller.miniPlayerChanged()

        tokens = [
            PageVideos.shared.reported.observe { [weak self, weak webView] page in
                guard let self, page === webView else { return }
                self.pageReported()
            },
            MediaSessionActions.shared.changed.observe { [weak self, weak webView] page in
                guard let self, page === webView else { return }
                self.askTracks()
            },
            tab.changed.observe { [weak self, weak tab] change in
                guard let self, let tab else { return }
                if change == .url { self.card?.siteName = Self.siteName(tab.url); self.askTracks() }
                guard change == .webView || change == .url else { return }
                if tab.webView !== self.webView { self.apply(self.model.lost(tab.id)) }
            },
        ]
        // Into view if you'd scrolled past it, then reporting four times a second while it's here.
        Task { [weak self] in
            guard let self, self.webView === webView else { return }
            if !frame.isMain {
                let origin = await PageVideos.shared.origin(of: frame, in: webView)
                self.frameFound = origin != nil
                if let origin { self.frameOrigin = origin; self.place() }
                self.showsPicture()
            }
            _ = await PageVideos.shared.run("reveal", [("i", video.index)], in: frame, of: webView)
            _ = await PageVideos.shared.run("watch", [("on", true)], in: frame, of: webView)
            self.isolate()
            self.askTracks()
        }
    }

    /// Lets the page go. Coming back to its tab, it's put back in the page card next, and scrolled back to where you
    /// left it; closed, the card fades as it goes. `parking`: minimized, the page stays in the window, out of sight,
    /// so its video plays on even with no sound (`park`).
    private func finish(closing: Bool, parking: Bool = false) {
        // Taken on leaving with its tab still on screen: return the page to its card, never park it.
        let onScreen = tab.map(isOnScreen) ?? false
        let parking = parking && !onScreen
        lostWait?.cancel()
        lostWait = nil
        tokens = []
        let webView = webView, frame = currentFrame, isolated = isolatedFrame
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
        } else {
            tab?.isInMiniPlayer = false
        }
        // It had the keyboard: back to the page you're on, in its window, when Zigzag is the app you're in. Not to a
        // window that's closing: the Mac picks the next one.
        if let card, let window = card.window, window.isKeyWindow, !windowIsClosing, let browser = controller?.window {
            if NSApp.isActive { browser.makeKeyAndOrderFront(nil) }
            browser.makeFirstResponder(controller?.tabManager.selectedTab?.webView)
        }
        windowWatch.forEach(NotificationCenter.default.removeObserver)
        windowWatch = []
        if let spaceWatch { NSWorkspace.shared.notificationCenter.removeObserver(spaceWatch) }
        spaceWatch = nil
        panel = nil
        if let card {
            if closing {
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
    }

    /// A parked page stopped playing (paused from Now Playing, ended): with nothing playing again for a while, long
    /// enough for a playlist's next song (`MiniPlayerLayout.nextItemWait`), the page is let go of, as it would be with
    /// no mini player.
    private func parkedPageReported(_ webView: BrowserWebView) {
        guard let index = parked.firstIndex(where: { $0.webView === webView }) else { return }
        if Self.playsOn(webView, of: parked[index].tab) {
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
            entry.stopped?.cancel()
            entry.card?.release()
            if let holder = entry.holder { parking.release(holder) }
            guard let webView = entry.webView else { continue }
            if entry.tab?.id != model.tab { entry.tab?.isInMiniPlayer = false }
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
        guard let webView, let frame = currentFrame else { return }
        let index = videoIndex, origin = frameOrigin, previous = isolatedFrame
        isolatedFrame = frame
        Task { [weak self] in
            if let previous, previous.id != frame.id { await Self.unisolate(previous, in: webView) }
            guard self?.webView === webView else { return }
            _ = await PageVideos.shared.run("isolate", [("i", index)], in: frame, of: webView)
            guard !frame.isMain, self?.webView === webView else { return }
            _ = await PageVideos.shared.run("isolateFrame", [("x", origin.x), ("y", origin.y)], in: nil, of: webView)
        }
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
        guard let webView, let frame = currentFrame else { return }
        Task {
            await MediaSessionActions.shared.run(action, in: frame.info, of: webView)
            _ = await PageVideos.shared.run("report", in: frame, of: webView)
        }
    }

    private func command(_ name: String, _ arguments: [(String, Any)] = []) {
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
            frameID = found.frame.id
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

    /// A picture the card can't show (protected, or in a frame not found in the page) gives way to the site's name
    /// on a calm dark card, its controls working as ever (#582).
    private func showsPicture() {
        guard let video else { return }
        #if DEBUG
        if debugNoPicture { card?.showsPicture = false; return }
        #endif
        let inFrame = currentFrame.map { !$0.isMain } ?? false
        card?.showsPicture = MiniPlayerLayout.showsPicture(video, inFrame: inFrame, frameFound: frameFound ?? true)
    }

    /// The video's picture in the page's own points.
    private func pictureRect(in webView: WKWebView) -> NSRect {
        guard let video else { return .zero }
        let css = MiniPlayerLayout.pictureRect(of: video).offsetBy(dx: frameOrigin.x, dy: frameOrigin.y)
        let main = PageVideos.shared.frames(in: webView).first(where: \.isMain)?.viewport.width ?? 0
        let scale = main > 0 ? webView.bounds.width / main : webView.pageZoom * webView.magnification
        let rect = NSRect(x: css.minX * scale, y: css.minY * scale, width: css.width * scale, height: css.height * scale)
        // Only what the page has on screen can show.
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
        guard let controller, let card, let webView else { return }
        let place = currentPlace
        let area = movableArea(for: place)
        let picture = pictureRect(in: webView)
        let aspect = picture.height > 0 ? picture.width / picture.height : 16 / 9
        let size = Self.extent.map { MiniPlayerLayout.cardSize(aspect: aspect, extent: $0, in: area.size) }
            ?? MiniPlayerLayout.cardSize(aspect: aspect, in: controller.root.cardFrame.size)
        // Until it's first moved, at the bottom of the page away from the sidebar.
        let target = MiniPlayerLayout.frame(for: place, size: size, page: pageArea ?? area, in: area)
        card.dragArea = { Self.movableArea(at: $0) }
        // While it grows in, its panel spans the video's place and its own: set back to the card's frame then, the
        // panel would cut the growing card off, and it would show up at once only when it landed.
        if !card.isDragging, !card.isSettling, !card.isGrowing, card.globalFrame != target { card.globalFrame = target }
        let shown = card.isDragging || card.isSettling ? card.globalFrame.size : target.size
        card.show(MiniPlayerLayout.placement(showing: card.shown(picture, of: webView), in: shown))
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
        spaceWatch = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                                       object: nil, queue: .main, using: moved)
    }
    /// The space you're on changing, which takes the window out of sight or back.
    private var spaceWatch: NSObjectProtocol?

    /// Let go after a drag: it stays exactly where it was let go, kept on screen. Its place, and its screen, are kept
    /// for the next video too.
    private func dropped() {
        guard let card else { return }
        let frame = card.globalFrame
        let middle = NSPoint(x: frame.midX, y: frame.midY)
        let area = Self.movableArea(at: middle)
        let (target, place) = MiniPlayerLayout.rest(frame, free: true, page: pageArea ?? area, window: windowArea, in: area)
        Self.place = place
        if let id = Self.screens.first(where: { $0.frame.contains(middle) })?.id { Self.screenID = id }
        card.settle(at: target)
    }

    /// Let go after resizing: its size is kept, for the next video too, and it stays where it is (or, never moved
    /// yet, in its first corner).
    private func resized() {
        guard let card else { return }
        Self.extent = max(card.globalFrame.width, card.globalFrame.height)
        let place = currentPlace
        if case .free = place { dropped(); return }
        if Self.place == nil { Self.place = firstPlace }
        let area = movableArea(for: place)
        card.settle(at: MiniPlayerLayout.frame(for: place, size: card.globalFrame.size, page: pageArea ?? area, in: area))
    }

    static func siteName(_ url: URL?) -> String {
        if let url, url.isFileURL { return url.lastPathComponent }
        guard let host = url?.host(), !host.isEmpty else { return url?.absoluteString ?? "" }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    #if DEBUG
    /// The card's state for scripted checks.
    var debugState: [String: Any] {
        ["showing": isShowing, "tab": tab?.displayTitle ?? "", "frame": card.map { NSStringFromRect($0.globalFrame) } ?? "",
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
    private let edge = MiniPlayerShape()
    private let controls = MiniPlayerControls()
    /// Under the controls: an even dim over the picture, deeper at the top and bottom where the words and the time
    /// sit, so white reads on any video, words in it included.
    private let scrim = MiniPlayerScrim()
    private let backButton = MiniPlayerSiteButton()
    private let minimizeButton = MiniPlayerView.overlayButton("minus", side: MiniPlayerView.topSide, glyph: MiniPlayerView.topGlyph,
        tip: String(localized: "Minimize", comment: "Tooltip of the mini player's button that hides it; the video keeps playing in its tab."))
    private let closeButton = MiniPlayerView.overlayButton("xmark", side: MiniPlayerView.topSide, glyph: MiniPlayerView.topGlyph,
        tip: String(localized: "Close", comment: "Tooltip of the mini player's close button: stops the video and closes the player."))
    private let rewindButton = MiniPlayerView.overlayButton("gobackward.15", side: MiniPlayerView.centerSide, glyph: MiniPlayerView.skipGlyph,
        tip: String(localized: "Back 15 Seconds", comment: "Tooltip of the mini player's button that skips the video back 15 seconds."))
    private let playButton = MiniPlayerView.overlayButton("pause.fill", side: MiniPlayerView.centerSide, glyph: MiniPlayerView.playGlyph,
        tip: String(localized: "Pause", comment: "Tooltip of the mini player's play button while the video plays."))
    private let forwardButton = MiniPlayerView.overlayButton("goforward.15", side: MiniPlayerView.centerSide, glyph: MiniPlayerView.skipGlyph,
        tip: String(localized: "Forward 15 Seconds", comment: "Tooltip of the mini player's button that skips the video ahead 15 seconds."))
    /// The page's own previous and next (`MediaSessionActions`), only while it has set them.
    private let previousButton = MiniPlayerView.overlayButton("backward.end.fill", side: MiniPlayerView.centerSide, glyph: MiniPlayerView.trackGlyph,
        tip: String(localized: "Previous Video", comment: "Tooltip, VoiceOver name and menu item of the mini player's button that goes to the page's previous video, shown when the site offers one."))
    private let nextButton = MiniPlayerView.overlayButton("forward.end.fill", side: MiniPlayerView.centerSide, glyph: MiniPlayerView.trackGlyph,
        tip: String(localized: "Next Video", comment: "Tooltip, VoiceOver name and menu item of the mini player's button that goes to the page's next video, shown when the site offers one."))
    private let progress = MiniPlayerProgress()
    /// Over the page when its picture can't show here: the site's name on a dark card.
    private let placeholder = MiniPlayerPlaceholder()
    private weak var holder: PageHolder?

    var onBack: (() -> Void)?
    var onClose: (() -> Void)?
    var onMinimize: (() -> Void)?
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
        get { window.map { MiniPlayer.global($0.frame) } ?? frame }
        set {
            guard let window else { frame = newValue; return }
            let target = MiniPlayer.global(newValue)
            if window.frame != target { window.setFrame(target, display: true) }
        }
    }
    var siteName = "" {
        didSet {
            guard siteName != oldValue else { return }
            backButton.title = siteName
            placeholder.title = siteName
            setAccessibilityLabel(String(localized: "Video from \(siteName)", comment: "VoiceOver's name for the mini player. The site is a domain, like youtube.com."))
            needsLayout = true
        }
    }

    /// The buttons along the top: 28pt circles (the site's name a pill as tall), one 13pt glyph size for all three.
    static let topSide: CGFloat = 28
    static let topGlyph: CGFloat = 13
    /// The three in the middle: 44pt circles, the skips' glyphs a step under play and pause, so the filled one doesn't
    /// outweigh the outlined two.
    static let centerSide: CGFloat = 44
    static let skipGlyph: CGFloat = 22
    static let playGlyph: CGFloat = 26
    /// Previous and next, filled as play is, a step under the skips so the row's ends stay lighter than its middle.
    static let trackGlyph: CGFloat = 18
    /// The room around the controls, the same at every edge: the top row's circles, and the time line, this far in.
    static let controlsInset: CGFloat = Tokens.Space.x2
    /// The controls go this long after the pointer stops moving over the video.
    private static let idleHide: TimeInterval = 2.5

    /// A white glyph on the picture, a step bolder than the window's own, on a soft shadow so it reads on white too.
    static func overlayButton(_ symbol: String, side: CGFloat, glyph: CGFloat, tip: String) -> IconButton {
        let button = IconButton(symbol: symbol, size: side, symbolSize: glyph, toolTip: tip)
        button.isOverMedia = true
        setGlyph(symbol, size: glyph, on: button)
        return button
    }

    /// The button's glyph, its ink in the middle of its circle.
    private static func setGlyph(_ symbol: String, size: CGFloat, on button: IconButton) {
        let image = overlayGlyph(symbol, size: size)
        button.glyph = image
        button.glyphInk = Tokens.Symbol.inkOffset(of: image, key: "overlay \(symbol) \(size)")
    }

    static func overlayGlyph(_ symbol: String, size: CGFloat) -> NSImage {
        NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
            .withSymbolConfiguration(NSImage.SymbolConfiguration(pointSize: size, weight: .semibold)) ?? NSImage()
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
        for view in [backButton, minimizeButton, closeButton, previousButton, rewindButton, playButton, forwardButton, nextButton, progress] as [NSView] {
            controls.addSubview(view)
        }
        previousButton.isHidden = true
        nextButton.isHidden = true
        addSubview(controls)
        showControls(animated: false)

        edge.layer?.borderWidth = Tokens.Metric.hairline
        addSubview(edge)

        backButton.onClick = { [weak self] _ in self?.onBack?() }
        minimizeButton.onClick = { [weak self] _ in self?.onMinimize?() }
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

    override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    // MARK: The page inside

    /// Takes the page in, in its holder, at the size it had in the page card.
    func adopt(_ holder: PageHolder) {
        self.holder = holder
        let size = holder.frame.size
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

    private var placement = MiniPlayerLayout.Placement(scale: 1, origin: .zero)

    /// Which part of the page shows, and how big.
    func show(_ placement: MiniPlayerLayout.Placement) {
        guard placement != self.placement else { return }
        self.placement = placement
        needsLayout = true
    }

    override func layout() {
        super.layout()
        Tokens.Motion.withoutAnimation {
            let radius = Tokens.Radius.panel
            clip.frame = bounds
            clip.layer?.cornerRadius = radius
            host.frame = clip.bounds
            host.bounds = placement.visible(in: bounds.size)
            placeholder.frame = clip.bounds
            edge.frame = bounds
            edge.radius = radius
            controls.layer?.cornerRadius = radius
            layoutControls()
        }
        // The panel's shadow takes the card's rounded shape at its new size.
        window?.invalidateShadow()
    }

    private func layoutControls() {
        controls.frame = bounds
        scrim.frame = bounds
        let pad = Self.controlsInset, top = Self.topSide
        // The top row: the site's pill from the left edge, minimize and close from the right, all the same height and
        // the same distance in, so the arrow and the close sit as far from their corners.
        closeButton.frame = NSRect(x: bounds.width - pad - top, y: pad, width: top, height: top)
        minimizeButton.frame = NSRect(x: closeButton.frame.minX - Tokens.Space.x1 - top, y: pad, width: top, height: top)
        let room = max(top, minimizeButton.frame.minX - Tokens.Space.x2 - pad)
        backButton.frame = NSRect(x: pad, y: pad, width: min(backButton.fittingWidth, room), height: top)
        // The time line: as far in from the sides and the bottom as the top row is from the top and sides.
        let line = MiniPlayerProgress.line
        progress.frame = NSRect(x: pad, y: bounds.height - pad - line / 2 - MiniPlayerProgress.height / 2,
                                width: max(0, bounds.width - pad * 2), height: MiniPlayerProgress.height)
        // The ones in the middle, on the card's own middle, the same distance apart, as a player's controls sit.
        let side = Self.centerSide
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

    /// False while its picture can't show here: the placeholder covers the page, which plays on under it.
    var showsPicture = true {
        didSet { placeholder.isHidden = showsPicture }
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
            Self.setGlyph(symbol, size: Self.playGlyph, on: playButton)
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

    /// Grows out of where the video was on the page (`source`, on screen as `globalFrame` is), travelling as a large
    /// transition does (`Motion.Role.large`, on the drawer's curve). Where that isn't known (a video in a frame), it
    /// comes out of the corner it sits in (`corner`, 0 to 1 from its top left), as a panel grows from what opened it.
    /// With Reduce Motion it only crossfades in place. While it grows, its panel takes in both places, so nothing of
    /// it is cut off, then fits the card again.
    func appear(from source: NSRect?, corner: CGPoint) {
        guard let layer, let superview, let window else { return }
        layoutSubtreeIfNeeded()
        if Tokens.Motion.reduceMotion {
            Tokens.Motion.present(self, from: .inPlace, entering: true)
            return
        }
        guard let source, source.width > 1 else {
            Tokens.Motion.present(self, from: .point(corner), entering: true)
            return
        }
        let target = globalFrame
        let room = target.union(source)
        isGrowing = true
        window.setSeeThrough(shadow: false)
        autoresizingMask = []
        globalFrame = room
        // The panel's view runs down as `globalFrame` does: places in it are places on screen less its corner.
        frame = target.offsetBy(dx: -room.minX, dy: -room.minY)
        superview.layoutSubtreeIfNeeded()
        let from = source.offsetBy(dx: -room.minX, dy: -room.minY)
        // From the video's place and size to the card's, on the render server.
        let k = from.width / max(frame.width, 1)
        let anchor = CGPoint(x: layer.anchorPoint.x * frame.width, y: layer.anchorPoint.y * frame.height)
        let down: CGFloat = superview.isFlipped ? 1 : -1
        let dx = (from.minX + k * anchor.x) - (frame.minX + anchor.x)
        let dy = ((from.minY + k * anchor.y) - (frame.minY + anchor.y)) * down
        let start = CATransform3DConcat(CATransform3DMakeScale(k, k, 1), CATransform3DMakeTranslation(dx, dy, 0))
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            // Placed again once it has landed, for anything that changed while it grew.
            MainActor.assumeIsolated { self?.fitPanel(to: target); self?.onResize?() }
        }
        let grow = CABasicAnimation(keyPath: "transform")
        grow.fromValue = NSValue(caTransform3D: start)
        grow.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        let curve = Tokens.Motion.Role.large.curve()
        grow.duration = curve.duration * Tokens.Motion.debugSlowdown
        grow.timingFunction = curve.timing
        layer.add(grow, forKey: "grow")
        CATransaction.commit()
    }

    /// Growing in from the video's place, its panel spanning both (`appear`).
    private(set) var isGrowing = false

    /// The panel back to the card's own size once it has grown in, unless it was moved meanwhile.
    private func fitPanel(to target: NSRect) {
        isGrowing = false
        guard let window, let superview, autoresizingMask.isEmpty else { return }
        let now = frame.offsetBy(dx: MiniPlayer.global(window.frame).minX, dy: MiniPlayer.global(window.frame).minY)
        Tokens.Motion.withoutAnimation {
            globalFrame = isDragging ? now : target
            frame = superview.bounds
            autoresizingMask = [.width, .height]
        }
        window.setSeeThrough(shadow: true)
        window.invalidateShadow()
    }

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
        let panel = window
        removeFromSuperview()
        panel?.orderOut(nil)
    }
    private var isGoing = false

    // MARK: Pointer

    /// Only the controls take clicks; everywhere else the card is one thing to drag, click or double-click. The page
    /// inside never gets the pointer, so it can't be clicked or scrolled from here.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard !isGoing, !isHidden, frame.contains(point) else { return nil }
        let local = convert(point, from: superview)
        // A button wins over the edge it sits near, so a press on close or the site's corner is never a resize; the
        // edges resize everywhere else, the time line's bottom included, which the time line has the rest of.
        if let hit = controlHit(at: local), hit is InteractiveView { return hit }
        if !MiniPlayerLayout.edges(at: local, in: bounds.size).isEmpty { return self }
        return controlHit(at: local) ?? self
    }

    /// The control under a point in the card's own terms, while the controls show.
    /// Paused, the play button shows on its own and takes a press too.
    private func controlHit(at local: NSPoint) -> NSView? {
        guard let hit = controls.hitTest(local), hit is InteractiveView || hit is MiniPlayerProgress, !hit.isHidden else { return nil }
        return showsControls || (!isPlaying && hit === playButton) ? hit : nil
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
        showResizeCursor(at: convert(event.locationInWindow, from: nil))
    }
    override func mouseExited(with event: NSEvent) {
        if !isDragging { NSCursor.arrow.set() }
        // Shown by a tap: the finger lifting isn't the pointer leaving.
        guard !isDragging, !progress.isScrubbing, !touchRevealed else { return }
        hideTimer?.invalidate()
        setControls(false, animated: true)
    }
    override func scrollWheel(with event: NSEvent) {}

    // MARK: Keyboard

    /// Clicked, it takes the keyboard, as a player window does: Space plays or pauses, Esc and ⌘W close it. The
    /// page you were on gets it back when you click there, or as the card goes.
    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function]).isEmpty
        if plain, event.keyCode == 49 { onToggle?(); return }
        if plain, event.keyCode == 53 { onClose?(); return }
        super.keyDown(with: event)
    }

    /// ⌘W in its own panel, which the menu bar may not reach while another app is in front.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
        if window?.firstResponder === self, flags == .command, event.charactersIgnoringModifiers == "w" { onClose?(); return true }
        // ⌘← and ⌘→ go to the page's previous and next, as in Music, when it has them.
        let arrows: [UInt16: MediaSessionActions.Action] = [123: .previous, 124: .next]
        if window?.firstResponder === self, flags == .command, let action = arrows[event.keyCode], tracks.contains(action) {
            onTrack?(action)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    override func cancelOperation(_ sender: Any?) { onClose?() }

    override func menu(for event: NSEvent) -> NSMenu? { onMenu?() }

    override func accessibilityPerformShowMenu() -> Bool {
        guard let menu = onMenu?() else { return false }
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
        if !on { [backButton, minimizeButton, closeButton, previousButton, rewindButton, playButton, forwardButton, nextButton].forEach { $0.isHovered = false } }
    }

    /// When paused, the play button stays visible without hover; other controls show only on hover.
    private func showControls(animated: Bool) {
        let all: CGFloat = showsControls ? 1 : 0
        let play: CGFloat = showsControls || !isPlaying ? 1 : 0
        let rest: [NSView] = [scrim, backButton, minimizeButton, closeButton, previousButton, rewindButton, forwardButton, nextButton, progress]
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
        let edges = MiniPlayerLayout.edges(at: convert(event.locationInWindow, from: nil), in: bounds.size)
        // Twice on the card: back to its tab, as Arc's does.
        if event.clickCount == 2, edges.isEmpty { pressPoint = nil; onBack?(); return }
        onPointer?()
        pressPoint = Self.pointer
        pressFrame = globalFrame
        resizing = edges
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressPoint else { return }
        // On screen, not in the panel, which moves under the pointer.
        let point = Self.pointer
        let dx = point.x - start.x, dy = point.y - start.y
        if !isDragging {
            // An edge takes hold at once; the card itself after a few points, so a click stays a click.
            guard !resizing.isEmpty || hypot(dx, dy) > 4 else { return }
            isDragging = true
            layer?.removeAnimation(forKey: "grow")
            if autoresizingMask.isEmpty, let window {
                fitPanel(to: frame.offsetBy(dx: MiniPlayer.global(window.frame).minX, dy: MiniPlayer.global(window.frame).minY))
                pressFrame = globalFrame
            }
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
        guard w > c * 2, h > c * 2 else { return }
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
    func settle(at target: NSRect) {
        guard target != globalFrame else { return }
        guard let window else { frame = target; return }
        isSettling = true
        Tokens.Motion.animate(Tokens.Motion.snappy, moves: true) {
            window.animator().setFrame(MiniPlayer.global(target), display: true)
        } completion: { [weak self] in
            self?.isSettling = false
            // The window may have changed meanwhile: placed again for it.
            self?.onResize?()
        }
    }
    private(set) var isSettling = false

    /// Follows the pointer, never off the screen it's on.
    private func moveTo(_ origin: NSPoint, pointer: NSPoint? = nil) {
        let size = globalFrame.size
        let at = pointer ?? Self.pointer
        globalFrame = MiniPlayerLayout.clamp(NSRect(origin: origin, size: size), in: dragArea(at))
    }

    /// The pointer on screen, as `globalFrame` has it.
    private static var pointer: NSPoint {
        MiniPlayer.global(NSRect(origin: NSEvent.mouseLocation, size: .zero)).origin
    }

    override func mouseUp(with event: NSEvent) {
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
            window?.makeKey()
            window?.makeFirstResponder(self)
            keepControls()
        }
    }

    #if DEBUG
    /// Scripted checks: the controls as the pointer brings them, without a pointer.
    func debugHover(_ on: Bool) {
        if on { setControls(true, animated: false); hideTimer?.invalidate() } else { setControls(false, animated: false) }
    }
    /// One control as if the pointer were on it (`hover`), pressing it (`press`), or neither (`off`).
    func debugButton(_ name: String, _ state: String) {
        let all: [String: InteractiveView] = ["site": backButton, "minimize": minimizeButton, "close": closeButton,
                                              "rewind": rewindButton, "play": playButton, "forward": forwardButton,
                                              "previous": previousButton, "next": nextButton]
        guard let button = all[name] else { return }
        button.isHovered = state != "off"
        button.isPressed = state == "press"
    }
    func debugPress(_ name: String) {
        switch name {
        case "back", "site": onBack?()
        case "close": onClose?()
        case "minimize": onMinimize?()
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
    #endif
}

/// The site's name with the arrow back to its tab, in the card's top left: one button, the name as much as the arrow.
final class MiniPlayerSiteButton: InteractiveView {
    private let arrow = NSImageView()
    private let label = Label("", font: Tokens.Font.small(.semibold), color: .white)
    var title = "" {
        didSet {
            label.stringValue = title
            toolTip = String(localized: "Back to \(title)", comment: "Tooltip of the mini player's site name: goes back to the tab its video is from. The placeholder is a domain, like youtube.com.")
            needsLayout = true
        }
    }
    /// The arrow in a circle of the top row's size at the pill's left end, as the close's at the right; the name
    /// after it, and the pill's round end after the name.
    private static var side: CGFloat { MiniPlayerView.topSide }
    private static let trail: CGFloat = 12
    private var arrowInk: CGSize = .zero

    override init(frame: NSRect) {
        super.init(frame: frame)
        pressScales = true
        layer?.cornerRadius = MiniPlayerView.topSideRadius
        layer?.cornerCurve = .continuous
        let image = MiniPlayerView.overlayGlyph("arrow.up.left", size: MiniPlayerView.topGlyph)
        arrow.image = image
        arrowInk = Tokens.Symbol.inkOffset(of: image, key: "overlay arrow.up.left \(MiniPlayerView.topGlyph)")
        arrow.imageScaling = .scaleNone
        arrow.contentTintColor = .white
        label.lineBreakMode = .byTruncatingTail
        for view in [arrow, label] as [NSView] {
            addSubview(view)
            view.wantsLayer = true
            view.layer?.shadowColor = .black
            view.layer?.shadowOpacity = 0.5
            view.layer?.shadowRadius = 3
            view.layer?.shadowOffset = .zero
        }
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var toolTip: String? { didSet { setAccessibilityLabel(toolTip) } }

    /// Wide enough for the whole name.
    var fittingWidth: CGFloat { ceil(Self.side - Label.inset + ceil((title as NSString).size(withAttributes: [.font: label.font ?? Tokens.Font.small(.semibold)]).width) + Label.inset * 2 + Self.trail) }

    override func layout() {
        super.layout()
        // The arrow's ink in the middle of the left circle, as a glyph is in the close's.
        let side = Self.side
        arrow.frame = NSRect(x: 0, y: 0, width: side, height: side).offsetBy(dx: -arrowInk.width, dy: arrowInk.height)
        // The name's letters centered on the glyphs: the middle of its capitals on the pill's middle line.
        let font = label.font ?? Tokens.Font.small(.semibold)
        let h = ceil(label.intrinsicContentSize.height)
        let baseline = bounds.height / 2 + font.capHeight / 2
        let x = side - Label.inset
        label.frame = NSRect(x: x, y: round(baseline - font.ascender), width: max(0, bounds.width - x - Self.trail), height: h)
    }

    override func stateDidChange(animated: Bool) {
        // The card's other buttons' washes (`IconButton.isOverMedia`).
        let fill: NSColor? = isPressed ? Tokens.Color.mediaPressed : isHovered ? Tokens.Color.mediaHover : nil
        layer?.set(backgroundColor: fill?.cgColor, animated: animated && !isHovered)
    }
}

extension MiniPlayerView {
    static var topSideRadius: CGFloat { topSide / 2 }
}

/// The dim under the card's controls: even over the whole picture, deeper toward the top and bottom edges.
private final class MiniPlayerScrim: NSView {
    private let dim = CALayer()
    private let top = CAGradientLayer()
    private let bottom = CAGradientLayer()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        dim.backgroundColor = NSColor.black.withAlphaComponent(0.28).cgColor
        layer?.addSublayer(dim)
        for shade in [top, bottom] {
            shade.colors = [NSColor.black.withAlphaComponent(0.45).cgColor, NSColor.black.withAlphaComponent(0).cgColor]
            layer?.addSublayer(shade)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override var isFlipped: Bool { true }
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

    override var isFlipped: Bool { true }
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

/// A holder whose y runs down, for the card's controls.
private final class MiniPlayerControls: NSView {
    override var isFlipped: Bool { true }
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
    override var isFlipped: Bool { true }
    // The page inside never takes the pointer.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The video's time as a thin line along the card's bottom; press or drag on it to go to a point.
final class MiniPlayerProgress: NSView {
    static let height: CGFloat = 16
    static let line: CGFloat = 3
    private let track = CALayer()
    private let fill = CALayer()
    private var fraction: Double = 0
    var onSeek: ((Double) -> Void)?
    var onScrub: ((Double) -> Void)?
    /// VoiceOver's increment and decrement: 15 seconds on or back, as the card's buttons go.
    var onStep: ((Double) -> Void)?
    private(set) var isScrubbing = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        track.backgroundColor = NSColor.white.withAlphaComponent(0.3).cgColor
        fill.backgroundColor = NSColor.white.cgColor
        for line in [track, fill] {
            line.cornerRadius = Self.line / 2
            layer?.addSublayer(line)
        }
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
        Tokens.Motion.withoutAnimation {
            let y = (bounds.height - Self.line) / 2
            track.frame = CGRect(x: 0, y: y, width: bounds.width, height: Self.line)
            fill.frame = CGRect(x: 0, y: y, width: bounds.width * fraction, height: Self.line)
        }
        setAccessibilityValue(fraction)
    }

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
    init(card: MiniPlayerView) {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 320, height: 180), styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        setSeeThrough(shadow: true)
        isMovable = false
        isReleasedWhenClosed = false
        isExcludedFromWindowsMenu = true
        animationBehavior = .none
        tabbingMode = .disallowed
        let content = MiniPlayerPanelContent(frame: NSRect(origin: .zero, size: frame.size))
        contentView = content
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
    override var isFlipped: Bool { true }
}
