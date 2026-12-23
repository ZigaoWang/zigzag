import AppKit
import WebKit

/// Moves the front tab's playing video into the mini player (`MiniPlayer`) when you switch to another app or desktop
/// (#238), and back when you return to that tab. Off unless enabled in Settings › Tabs › Show a mini player when you
/// leave Zigzag. Only for a real switch: Zigzag must stay in the background for `AutoPictureInPictureModel.delay`,
/// with a regular app in front (not a system prompt, Spotlight, menu bar, Notification Center or a Zigzag web app),
/// and the window or the video out of sight (`AutoPictureInPictureModel.isOutOfSight`, #496, #683, #691).
/// Only a video you're watching moves (`PageVideo.isWatched`, #582): muted, paused, small or mostly offscreen videos stay,
/// as do ones already in Picture in Picture or full screen, and an existing
/// mini player isn't replaced. If the mini player can't take the video, nothing happens; Picture in Picture never
/// starts automatically.
final class AutoPictureInPicture {
    static let shared = AutoPictureInPicture()

    private static let key = "PictureInPictureWhenLeaving"
    /// Off by default. Only the switch writes the key, so a stored value is a choice.
    static var isOn: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    private var model = AutoPictureInPictureModel()
    /// The tab the mini player took the video from.
    private weak var taken: Tab?
    private weak var takenBy: BrowserWindowController?
    /// The front tab when Zigzag went to the background.
    private weak var leaving: Tab?
    private weak var leavingIn: BrowserWindowController?
    private var leaveWork: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []
    private var reports: SignalToken?

    func start() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSApplication.willResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.appWillResign() }
        })
        observers.append(center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.cameBack() }
        })
        observers.append(center.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.reconsider() }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil,
                                                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.spaceChanged() }
        })
        observers.append(center.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main) { [weak self] note in
            let window = (note.object as? NSWindow).map(ObjectIdentifier.init)
            MainActor.assumeIsolated { self?.sightChanged(window) }
        })
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil,
                                                                            queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.sightChanged(nil) }
        })
        reports = PageVideos.shared.reported.observe { [weak self] webView in self?.pageReported(webView) }
    }

    // MARK: Leaving

    /// The focused tab of the front browser window. Mini, web app windows and others have no mini player.
    private static func front() -> (tab: Tab, controller: BrowserWindowController)? {
        guard let window = NSApp.keyWindow ?? NSApp.mainWindow, window.isVisible, !window.isMiniaturized,
              let controller = window.windowController as? BrowserWindowController, let tab = controller.tabManager.selectedTab else { return nil }
        return (tab, controller)
    }

    private func appWillResign() {
        let front = Self.front()
        let followed = front.flatMap { tab, _ in
            tab.webView.flatMap { PageVideos.shared.followed(in: $0, leavingPage: tab.isLeavingPage, anywhere: true) }
        }
        let frames = front.flatMap { tab, _ in tab.webView.map { PageVideos.shared.frames(in: $0).count } } ?? 0
        let key = NSApp.keyWindow.map { String(describing: type(of: $0)) } ?? "nil"
        debugLog("autopip: Zigzag going to the background (on=\(Self.isOn) front=\(front?.tab.displayTitle ?? "none") follows=\(followed != nil) leaving=\(front?.tab.isLeavingPage ?? false) frames=\(frames) key=\(key))")
        guard Self.isOn, let (tab, controller) = front else { return }
        leaving = tab
        leavingIn = controller
        scheduleAway()
    }

    /// After the delay: away, a regular app in front, the window out of sight; else the tab keeps waiting. A locked
    /// screen hides the window without leaving it: the video stays in its page for the unlock.
    private func scheduleAway() {
        scheduleLeave(keepIfNot: true) { [weak self] in
            guard !NSApp.isActive, !ScreenLock.shared.isLocked, AutoPictureInPictureModel.isRealSwitch(to: Self.frontApp()) else { return false }
            guard let window = self?.leavingIn?.window else { return false }
            let out = AutoPictureInPictureModel.isOutOfSight(Self.sight(of: window, tab: self?.leaving))
            if !out { debugLog("autopip: window and video still in sight, waiting") }
            return out
        }
    }

    /// A window's sight changed. While Zigzag is away, the window we left from going out of sight starts the leave;
    /// any other note is ignored. Back in front of Zigzag, the same note can mean the window is seen again, and the
    /// video comes back even though the window isn't focused (#690).
    private func sightChanged(_ window: ObjectIdentifier?) {
        if NSApp.isActive {
            reconsider()
            return
        }
        guard leaving != nil, let candidate = leavingIn?.window else { return }
        if let window, window != ObjectIdentifier(candidate) { return }
        guard AutoPictureInPictureModel.isRealSwitch(to: Self.frontApp()) else { return }
        scheduleAway()
    }

    /// The page said where its videos are. While away and waiting, the watched one scrolled entirely out of view
    /// starts the leave; scrolled back before it ends, the leave finds it seen and keeps waiting (#691).
    private func pageReported(_ webView: WKWebView) {
        guard leaveWork == nil, !NSApp.isActive, let tab = leaving, tab.webView === webView, let window = leavingIn?.window,
              AutoPictureInPictureModel.isOutOfSight(Self.sight(of: window, tab: tab)),
              AutoPictureInPictureModel.isRealSwitch(to: Self.frontApp()) else { return }
        scheduleAway()
    }

    /// What the window itself says about being on screen: AppKit counts a fully covered window, one minimized to the
    /// Dock, one hidden and one on another space as not visible; partly covered stays visible (#683). And where the
    /// tab's watched video is in its frame, as the page last reported it (#691).
    private static func sight(of window: NSWindow, tab: Tab?) -> AutoPictureInPictureModel.Sight {
        let followed = tab.flatMap { tab in tab.webView.flatMap { PageVideos.shared.followed(in: $0, leavingPage: tab.isLeavingPage, anywhere: true) } }
        return .init(isHidden: NSApp.isHidden, isMinimized: window.isMiniaturized,
                     isVisible: window.occlusionState.contains(.visible),
                     video: followed?.video.rect, viewport: followed?.frame.viewport ?? .zero)
    }

    /// Another desktop came up while Zigzag stays active (none of its windows there).
    private func spaceChanged() {
        guard NSApp.isActive else { return }
        if Self.isOn, let (tab, controller) = Self.front(), let window = controller.window, !window.isOnActiveSpace {
            leaving = tab
            leavingIn = controller
            scheduleLeave { [weak window] in NSApp.isActive && window?.isOnActiveSpace == false }
        } else {
            reconsider()
        }
    }

    private static func frontApp() -> AutoPictureInPictureModel.FrontApp? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let own = Bundle.main.bundleIdentifier ?? ""
        let id = app.bundleIdentifier ?? ""
        return .init(isZigzag: app.processIdentifier == ProcessInfo.processInfo.processIdentifier,
                     isZigzagWebApp: !own.isEmpty && id.hasPrefix(own + ".app."), isRegular: app.activationPolicy == .regular)
    }

    /// `keepIfNot` keeps the tab waiting when `stillAway` fails, for `sightChanged` to try again.
    private func scheduleLeave(keepIfNot: Bool = false, while stillAway: @escaping () -> Bool) {
        leaveWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.leaveWork = nil
                let tab = self.leaving, controller = self.leavingIn
                let away = stillAway()
                if !away && keepIfNot && !NSApp.isActive { return }
                self.leaving = nil
                self.leavingIn = nil
                guard away, let tab, let controller else { return }
                self.take(tab, in: controller)
            }
        }
        leaveWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + AutoPictureInPictureModel.delay, execute: work)
    }

    /// Only if the video qualifies and the mini player accepts it.
    private func take(_ tab: Tab, in controller: BrowserWindowController) {
        guard controller.tabManager.selectedTab === tab, let webView = tab.webView else {
            debugLog("autopip: skipped (selected=\(controller.tabManager.selectedTab === tab) webView=\(tab.webView != nil))")
            return
        }
        let followed = PageVideos.shared.followed(in: webView, leavingPage: tab.isLeavingPage, anywhere: true)
        let page = AutoPictureInPictureModel.Page(
            video: followed?.video,
            isInView: followed.map { MiniPlayerLayout.isInView($0.video.rect, viewport: $0.frame.viewport) } ?? false,
            isOutOfView: followed.map { MiniPlayerLayout.isOutOfView($0.video.rect, viewport: $0.frame.viewport) } ?? false,
            isTabMuted: tab.isMuted,
            // A page with The Whole Screen stays in its space, as one in WebKit's full screen does.
            isPresentingItself: PageVideos.shared.isPresentingItself(webView) || controller.hasWholeScreen(tab),
            isMiniPlayerBusy: controller.miniPlayer.isShowing)
        guard model.leaving(tab.id, page: page, isOn: Self.isOn) else {
            #if DEBUG
            let blockers = AutoPictureInPictureModel.blockers(page, isOn: Self.isOn)
            let frames = PageVideos.shared.frames(in: webView)
            let age = PageVideos.shared.reportedAt(in: webView).map { String(format: "%.2fs", max(0, Date().timeIntervalSince($0))) } ?? "never"
            let now = Date()
            let details = frames.flatMap(\.videos).prefix(4).map { v in
                "video[\(v.index)](playing=\(v.isPlaying), ended=\(v.hasEnded), natural=\(Int(v.natural.width))x\(Int(v.natural.height)), rect=\(Int(v.rect.width))x\(Int(v.rect.height)), muted=\(v.isMuted), link=\(v.isInLink), user=\(v.isStartedByUser), audio=\(v.hasAudio), heard=\(v.heardSince.map { String(format: "%.1fs", max(0, now.timeIntervalSince($0))) } ?? "never"), duration=\(v.duration.map { "\(Int($0))s" } ?? "live"), blocks=\(v.blocksPictureInPicture))"
            }.joined(separator: " ")
            debugLog("autopip: not moving (video=\(followed != nil) inView=\(page.isInView) out=\(page.isOutOfView) muted=\(page.video?.isMuted ?? false)/\(page.isTabMuted) presenting=\(page.isPresentingItself) busy=\(page.isMiniPlayerBusy)) blockers=\(blockers.joined(separator: "; ")) leavingPage=\(tab.isLeavingPage) frames=\(frames.count) reportAge=\(age) \(details)")
            #else
            debugLog("autopip: not moving (video=\(followed != nil) inView=\(page.isInView) out=\(page.isOutOfView) muted=\(page.video?.isMuted ?? false)/\(page.isTabMuted) presenting=\(page.isPresentingItself) busy=\(page.isMiniPlayerBusy))")
            #endif
            return
        }
        guard controller.miniPlayer.takeOnLeaving(tab) else {
            // Nothing else floats it instead.
            model.forget()
            debugLog("autopip: the mini player didn't take \(tab.displayTitle)")
            return
        }
        taken = tab
        takenBy = controller
        debugLog("autopip: moved \(tab.displayTitle) into the mini player")
    }

    // MARK: Coming back

    private func cameBack() {
        leaveWork?.cancel()
        leaveWork = nil
        leaving = nil
        leavingIn = nil
        // The returned window becomes key a moment after the app activates.
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.reconsider() } }
    }

    /// Puts the video back when you're in front of the tab it came from again (app active, its window in sight on this
    /// desktop, tab visible). Called on activation, sight and key window changes, desktop changes and tab switches.
    func reconsider() {
        guard let tab = taken, let controller = takenBy else { model.forget(); return }
        let isHeld = controller.miniPlayer.holds(tab)
        let inFront = NSApp.isActive && Self.isInFront(tab, of: controller)
        guard model.returning(tab.id, isHeld: isHeld, isInFront: inFront) else {
            if !model.owns(tab.id) { taken = nil; takenBy = nil }
            return
        }
        taken = nil
        takenBy = nil
        debugLog("autopip: back, the video goes back in its page")
        controller.miniPlayer.cameBack()
    }

    /// The tab is visible in a window in sight on this desktop, selected or in a split. The window doesn't have to be
    /// key: a visible one you haven't clicked yet gives the video back too (#690).
    private static func isInFront(_ tab: Tab, of controller: BrowserWindowController) -> Bool {
        guard let window = controller.window, let selected = controller.tabManager.selectedTab else { return false }
        let state = AutoPictureInPictureModel.Front.Window(
            isVisible: window.occlusionState.contains(.visible), isOnActiveSpace: window.isOnActiveSpace,
            isMinimized: window.isMiniaturized)
        return AutoPictureInPictureModel.isInFront(state, showsTab: controller.tabManager.panes(of: selected).contains { $0 === tab })
    }
}

/// When a video moves to the mini player on leave and back on return; only videos it moved itself.
nonisolated struct AutoPictureInPictureModel {
    /// Ignores quick switches, system prompts and Mission Control passing through.
    static let delay: TimeInterval = 0.8

    struct Page {
        /// The watched video (`MiniPlayerLayout.followed`), if playing and not in a link.
        var video: PageVideo?
        /// At least half of it in view (`MiniPlayerLayout.isInView`).
        var isInView: Bool
        /// None of it in view (`MiniPlayerLayout.isOutOfView`): scrolled away, so unseen (#691).
        var isOutOfView = false
        /// Muted from the sidebar.
        var isTabMuted: Bool
        /// The page itself shows it in Picture in Picture or full screen.
        var isPresentingItself: Bool
        var isMiniPlayerBusy: Bool
    }

    /// What the window says about being on screen while Zigzag is in the background.
    struct Sight {
        var isHidden: Bool
        var isMinimized: Bool
        /// AppKit's occlusion: false when fully covered, minimized, hidden or on another space; partly covered stays
        /// true (#683).
        var isVisible: Bool
        /// The watched video's place and its frame's viewport, as the page reports them; nil without one.
        var video: CGRect? = nil
        var viewport: CGSize = .zero
    }

    /// Hidden, minimized, or not visible to AppKit (fully covered, or on a desktop not showing), or the video
    /// scrolled entirely out of its page's view (#691). Whether another app, or the pointer, is on some other display
    /// never matters: a window you can still see keeps its video (#496, #683), as does a video still partly in view.
    static func isOutOfSight(_ sight: Sight) -> Bool {
        sight.isHidden || sight.isMinimized || !sight.isVisible
            || sight.video.map { MiniPlayerLayout.isOutOfView($0, viewport: sight.viewport) } == true
    }

    /// What the window says about being in front again. Focus is not part of it: a window in sight on this desktop
    /// is seen, as on the way out (#683, #690).
    struct Front {
        struct Window {
            /// AppKit's occlusion: on screen on some desktop, not fully covered.
            var isVisible: Bool
            var isOnActiveSpace: Bool
            var isMinimized: Bool
        }
    }

    /// Seen again, and showing the tab the video came from, selected or in a split. Being key doesn't matter: an
    /// un-occluded or activated-but-unfocused window gives the video back too (#690).
    static func isInFront(_ window: Front.Window, showsTab: Bool) -> Bool {
        showsTab && window.isVisible && window.isOnActiveSpace && !window.isMinimized
    }

    struct FrontApp {
        var isZigzag: Bool
        /// A site installed as a web app.
        var isZigzagWebApp: Bool
        /// Has windows and a Dock icon; Spotlight, Notification Center, menu bar items, system prompts and the Dock
        /// don't.
        var isRegular: Bool
    }

    private(set) var owned: UUID?

    func owns(_ tab: UUID) -> Bool { owned == tab }

    /// A regular app in front, not Zigzag or one of its web apps.
    static func isRealSwitch(to app: FrontApp?) -> Bool {
        guard let app else { return false }
        return app.isRegular && !app.isZigzag && !app.isZigzagWebApp
    }

    /// Setting on, a video you're watching (`PageVideo.isWatched`) playing at least half in view or scrolled entirely
    /// out of it (#691), not already presented elsewhere, and the mini player free.
    static func moves(_ page: Page, isOn: Bool, now: Date = Date()) -> Bool {
        blockers(page, isOn: isOn, now: now).isEmpty
    }

    /// Why `moves` would refuse this page, in order; empty when the video would move. Diagnostics only.
    static func blockers(_ page: Page, isOn: Bool, now: Date = Date()) -> [String] {
        var blockers: [String] = []
        if !isOn { blockers.append("auto PiP off") }
        guard let video = page.video else {
            blockers.append("no video")
            return blockers
        }
        if !(page.isInView || page.isOutOfView) { blockers.append("video not in view") }
        if page.isTabMuted { blockers.append("tab muted") }
        if page.isPresentingItself { blockers.append("page presenting itself") }
        if page.isMiniPlayerBusy { blockers.append("mini player busy") }
        if !MiniPlayerLayout.plays(video) { blockers.append("video not playing at size") }
        if !video.isWatched(now: now) {
            var why: [String] = []
            if video.isMuted { why.append("muted") }
            if video.isInLink { why.append("in link") }
            if !MiniPlayerLayout.isWatchedSize(video.rect.size) {
                why.append("small \(Int(video.rect.width))x\(Int(video.rect.height))")
            }
            if !video.isStartedByUser {
                if let heardSince = video.heardSince {
                    why.append(String(format: "heard %.1fs", max(0, now.timeIntervalSince(heardSince))))
                } else {
                    why.append("not heard")
                }
                if let duration = video.duration, duration < MiniPlayerLayout.longVideo {
                    why.append("short \(Int(duration))s")
                }
            }
            if why.isEmpty { why.append("not watched") }
            blockers.append("not watched (" + why.joined(separator: ", ") + ")")
        }
        if video.blocksPictureInPicture { blockers.append("blocks PiP") }
        return blockers
    }

    /// Whether `page`'s video moves. If so it's owned until you return.
    mutating func leaving(_ id: UUID, page: Page, isOn: Bool) -> Bool {
        guard Self.moves(page, isOn: isOn) else { return false }
        owned = id
        return true
    }

    mutating func forget() { owned = nil }

    /// True when the mini player still has the video and you're back on its tab. Otherwise it keeps playing; if it
    /// left the mini player another way (closed, replaced), nothing to do.
    mutating func returning(_ id: UUID, isHeld: Bool, isInFront: Bool) -> Bool {
        guard owned == id else { return false }
        guard isHeld else { owned = nil; return false }
        guard isInFront else { return false }
        owned = nil
        return true
    }
}
