import AppKit
import WebKit

/// Two fingers sideways on a page goes back or forward: the page slides aside with the fingers over a picture of the
/// page it goes to, as in Safari, and as in Chrome a short swipe is enough and letting go snaps the rest of the way. A page that can scroll sideways where you are (a carousel, a map, a wide table) keeps
/// the swipe for itself, and so does one that handles the scroll itself (Canva, Figma, Google Maps pan with their own
/// code) or asks for no overscroll (`overscroll-behavior-x`), in whichever frame the swipe lands (Excel's sheet is in
/// one): as in Safari and Chrome, the page sees the swipe's first steps and answers before anything moves. The
/// system's "Swipe between pages" setting is respected, and Settings › Tabs can turn swiping off in Zigzag alone.
@MainActor
final class SwipeNavigator {
    private static let key = "SwipeBetweenPages"
    /// Two fingers sideways go back and forward. On unless turned off in Settings; then every swipe is the page's.
    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// Whether this Mac allows swipe tracking. A test host can have "Swipe between pages" off, so a test that needs
    /// the gesture sets `swipeTrackingOverride` and puts it back.
    static var swipeTrackingEnabled: Bool {
        #if DEBUG
        if let swipeTrackingOverride { return swipeTrackingOverride }
        #endif
        return NSEvent.isSwipeTrackingFromScrollEventsEnabled
    }

    #if DEBUG
    /// Test-only override for the host's "Swipe between pages" setting.
    static var swipeTrackingOverride: Bool?
    #endif

    /// Some swipe can go back or forward now: Zigzag's setting and the system's, for the trackpad or fingers on the
    /// screen. Pages are pictured for swipes only then.
    static var anyOn: Bool { anyOn(during: NSApp.currentEvent?.type) }

    /// A link preview can start loading while Look Up is still the current event. AppKit's swipe
    /// preference reads its CGEvent, which raises for Quick Look (33). Skip this snapshot only.
    static func anyOn(during event: NSEvent.EventType?) -> Bool {
        guard event != .quickLook, isOn else { return false }
        if swipeTrackingEnabled { return true }
        if #available(macOS 27, *) { return NSEvent.isTouchSwipeNavigationEnabled }
        return false
    }

    private weak var webView: BrowserWebView?
    /// The slide is up: the page moved aside over the one it goes to.
    private var showing = false
    /// The card shows the armed cue.
    private var cueShown = false
    /// The page a swipe that went is going to, to see it arrive.
    private weak var goingTo: WKBackForwardListItem?
    /// Looks for the page gone to while it's on its way (a page of the same document never commits).
    private var arrivalCheck: Timer?

    /// `leaning`: the slide shows while the page, with nothing sideways under the pointer, still gets the scroll until it answers.
    private enum State { case idle, deciding, leaning, tracking, ignoring, finishing }
    private var state = State.idle

    /// For Help › Report a Problem (#775).
    var reportState: String { "\(state)" + (showing ? ", slide showing" : "") }
    private var dx: CGFloat = 0
    private var dy: CGFloat = 0
    /// Fingers on the screen rather than the trackpad: their distance is real travel, not scrolled points.
    private var byTouch = false
    /// -1: back, 1: forward, once the swipe has a direction.
    private var direction = 0
    /// What the page can scroll sideways under the pointer, once the page has answered.
    private var pageScrolls: (left: Bool, right: Bool)?
    /// The pointer is over a frame: only the page inside can say whether it keeps the swipe.
    private var overFrame = false
    /// Whether the page kept this gesture's sideways scrolls for itself (SwipeAnswers), once it has said.
    private var page = SwipeDecision.Page.unknown
    /// When the gesture began, to wait a moment for the page's answer and no longer.
    private var began: TimeInterval = 0
    /// The same moment as wall-clock milliseconds, the time the page's answers carry: one about an earlier gesture's
    /// scrolls (its momentum) arriving now isn't about this one.
    private var beganAt: Double = 0
    /// Counts gestures, so the probe's answer for one that's over is dropped.
    private var gesture = 0
    /// Something covering the page has this gesture (a zoomed-in PDF), and says what room it has.
    private var covered = false
    /// Where the pointer was as the gesture began, to match an answer to a probe sent as the fingers touched down.
    private var beganPoint = NSPoint.zero
    /// The probe sent as the fingers touched down, before the scroll began: where, when, and its answer once back.
    private var early: (point: NSPoint, time: TimeInterval, answer: [Bool]?)?
    /// The page that cancelled sideways scrolls with its own code (a canvas): its swipes wait for its answer again.
    private var keptOn: URL?
    /// The page was asked to listen to this gesture's scrolls (`SwipeAnswers.listen`) and hasn't been told to stop.
    private(set) var pageListens = false
    private var arming = SwipeArming()
    /// What Back would do when this gesture began; fixed for the gesture so every step decides alike.
    private var gestureBack: BackAction = .none
    private var gestureCanGoForward = false
    private weak var pulledMini: MiniWindowController?
    private var closingMini: Bool { direction < 0 && gestureBack == .closeMini }
    /// The trackpad's tap as the swipe arms; tests count it instead.
    var tap: () -> Void = { Haptics.snap() }
    /// Recent finger movement, to tell a quick flick from a slow drag.
    private var samples: [(time: TimeInterval, dx: CGFloat)] = []
    /// Clears the slide if the gesture's end never arrives (macOS sometimes drops it between quick swipes).
    private var watchdog: DispatchWorkItem?
    /// When the last step came, so the watchdog's one timer can tell a rest from a pause between steps.
    private var lastStep: TimeInterval = 0
    /// Counts the watchdog's timers, so one run early (`debugRest`) doesn't run again when its time comes.
    private var restChecks = 0
    /// While a flick has the swipe armed, the look again that disarms it once the fingers stop.
    private var flickCheck: DispatchWorkItem?
    /// How fast the page was moving as the fingers lifted, points a second, for the spring back or the carry on.
    private var letGoSpeed: CGFloat = 0
    /// While the fingers rest mid-swipe no events come at all, which looks the same as a lost end. A rest keeps the
    /// swipe where it is; only doing something else (moving the pointer, a click, a key) shows the fingers are gone.
    private var restMonitor: Any?
    private var restObservers: [NSObjectProtocol] = []
    private var restTimer: Timer?
    /// Where the pointer is on screen.
    var pointer: () -> NSPoint = { NSEvent.mouseLocation }
    /// Gone back or forward: the page carries on the swipe's way until the next one arrives, or this runs out.
    private var arrival: DispatchWorkItem?
    /// The card that carried the page on, if it moved in one.
    private weak var carried: PageCardView?
    /// Counts arrivals waited for, so a wait for the page to draw that's overtaken does nothing.
    private var drawWaits = 0
    /// The page gone to committed and the picture waits for it to draw.
    private var waitingToDraw = false
    /// WebKit laid out enough of the page gone to to draw it (`renderingProgress`), since it committed.
    private var paintedSinceCommit = false
    /// Looks in a row that found the page gone to current and nothing loading.
    private var arrivalLooks = 0
    /// The wait is for a page of the same document.
    private var waitsForSameDocument = false
    /// Waits for the page gone to: run again as it draws or loads.
    private var paintCheck: (() -> Void)?
    /// The longest the picture waits for a page that committed to draw its own content, where it was left.
    static let drawWait: TimeInterval = 1.5
    /// The longest the picture waits for a page of the same document to draw its route (#611).
    static let routeWait: TimeInterval = 1
    /// The card shown for a back swipe that closes its docked Mini.
    private static let closeTarget = SwipeTarget(title: String(localized: "Close", comment: "Swipe destination when going back closes a preview."), icon: Tokens.Symbol.image("xmark", size: 24))

    /// How far to swipe before letting go navigates: a third of the page, as in Safari (#377).
    private var threshold: CGFloat {
        let width = webView?.bounds.width ?? 0
        return byTouch ? SwipeDecision.touchDistance(forWidth: width) : SwipeDecision.distance(forWidth: width)
    }

    init(webView: BrowserWebView) {
        self.webView = webView
    }

    isolated deinit {
        watchdog?.cancel()
        stopWatchingRest()
    }

    /// The page left its window (another tab came to the front mid-swipe): its gesture's end will never come here,
    /// so the swipe is dropped now rather than holding over a page that isn't shown.
    func leftWindow() {
        pageArrived()
        stopWatchdog()
        stopWatchingRest()
        if state == .tracking || state == .leaning { cancel() }
        state = .idle
        stopPageListening()
    }

    /// Returns true when it took the event, so the page doesn't also scroll with it. `room`, from something
    /// covering the page (a zoomed-in PDF), is which way it can still scroll sideways, in place of asking the page.
    func handle(_ event: NSEvent, room: (left: Bool, right: Bool)? = nil) -> Bool {
        // Fingers touching down: the page is asked about the spot now, so it has answered by the time they move.
        // Fingers touching down again while a swipe still tracks: they lifted and its end was lost, so this is the release.
        if event.phase == .mayBegin, state == .tracking || state == .leaning { release(at: event.timestamp, ended: true) }
        if event.phase == .mayBegin, room == nil { probeEarly(event); return false }
        if event.phase == .ended || event.phase == .cancelled { stopPageListening() }
        // Mid-scroll with no swipe under way: nothing to decide, so no settings are read for it.
        if state == .idle || state == .ignoring, Self.isMidGesture(event.phase) { return false }
        // A video in full screen keeps every swipe: going back there would leave the page from under it.
        guard let webView, event.hasPreciseScrollingDeltas, Self.swipeTrackingEnabled, Self.isOn,
              webView.fullscreenState == .notInFullscreen else { return false }
        // Momentum after a swipe that navigated (or was abandoned) is part of it, not a scroll.
        if !event.momentumPhase.isEmpty {
            // Still tracking: the fingers lifted and the gesture's end was lost, so this is the release.
            if state == .tracking || state == .leaning { release(at: event.timestamp, ended: true) }
            // Still deciding when the fingers lifted: nothing was shown, and nothing is left listening.
            if state == .deciding { state = .idle; stopPageListening() }
            if event.momentumPhase == .ended || event.momentumPhase == .cancelled { if state == .finishing { state = .idle } }
            return state == .finishing
        }
        switch event.phase {
        case .began:
            // A new gesture with the last one's end lost: that one is let go now. A page carried on after going stays
            // carried until the next one arrives, unless this gesture turns out to be a swipe too (`showSlide`).
            if state == .tracking || state == .leaning { release(at: event.timestamp, ended: true) }
            stopPageListening()
            stopWatchdog()
            stopWatchingRest()
            guard webView.window != nil else { state = .idle; stopPageListening(); return false }
            // Fingers dragging the page on the screen scroll it; their own swipe goes back (PageHolder).
            if TouchPress.isTouchScroll(at: event.timestamp) { state = .ignoring; stopPageListening(); return false }
            state = .deciding
            // The first step's movement counts toward deciding.
            dx = event.scrollingDeltaX; dy = event.scrollingDeltaY
            direction = 0; arming = SwipeArming(); pageScrolls = nil; overFrame = false; samples = []
            byTouch = false
            snapshotNavigation()
            began = event.timestamp
            beganAt = (Date().timeIntervalSince1970 - (ProcessInfo.processInfo.systemUptime - event.timestamp)) * 1000
            gesture += 1
            // Something covering the page has the scroll, not the page: what it says is its room.
            covered = room != nil
            page = covered ? .left : .unknown
            beganPoint = webView.convert(event.locationInWindow, from: nil)
            log(at: event.timestamp, "began")
            if let room { pageScrolls = room } else {
                // What the page said as the fingers touched down holds until the fresh answer comes.
                if let early, let answer = early.answer, Self.sameSpot(early.point, beganPoint), event.timestamp - early.time < 1 {
                    heard(answer, early: true)
                }
                probe(at: beganPoint)
                listenIfSideways()
            }
            return false
        case .changed:
            // What covers the page knows its room as it scrolls: it's kept up to date through the gesture.
            if let room { pageScrolls = room }
            // Back is a scroll toward the page's left edge, as in Safari: fingers to the right with natural
            // scrolling, to the left without it.
            dx += event.scrollingDeltaX
            dy += event.scrollingDeltaY
            samples.append((event.timestamp, dx))
            if samples.count > 8 { samples.removeFirst(samples.count - 8) }
            switch state {
            case .deciding, .leaning:
                if room == nil { listenIfSideways() }
                let decision = SwipeDecision.decide(dx: dx, dy: dy, canGoBack: gestureCanGo.back, canGoForward: gestureCanGo.forward, pageScrolls: pageScrolls, page: page,
                                                    waited: event.timestamp - began, overFrame: overFrame,
                                                    leans: keptOn == nil || webView.url != keptOn)
                switch decision {
                case .undecided:
                    if state == .leaning { update(at: event.timestamp); armWatchdog() }
                    return false
                case .ignore:
                    if state == .leaning { cancel() }
                    log(at: event.timestamp, "ignored dx=\(Int(dx)) dy=\(Int(dy)) page=\(page) scrolls=\(String(describing: pageScrolls))")
                    state = .ignoring
                    stopPageListening()
                    return false
                case .lean(let wanted), .track(let wanted):
                    // Already leaning the same way: the slide carries on from where it is.
                    if state != .leaning || direction != wanted {
                        if state == .leaning { cancel() }
                        direction = wanted
                        showSlide()
                    }
                    let tracks = decision == .track(wanted)
                    if tracks || state != .leaning {
                        log(at: event.timestamp, "\(tracks ? "tracking" : "leaning") dx=\(Int(dx)) dy=\(Int(dy)) page=\(page) probed=\(pageScrolls != nil)")
                    }
                    state = tracks ? .tracking : .leaning
                    // Tracking, the page gets no more of the gesture to answer about.
                    if tracks { stopPageListening() }
                    update(at: event.timestamp)
                    armWatchdog()
                    // Leaning, the page still gets the scroll, so it can answer that it keeps it.
                    return tracks
                }
            case .tracking:
                // The page answered late that it scrolls this way: hand the swipe back.
                if page == .took || pageTakes(direction) { cancel(); state = .ignoring; return false }
                update(at: event.timestamp)
                armWatchdog()
                return true
            default:
                return false
            }
        case .ended, .cancelled:
            release(at: event.timestamp, ended: event.phase == .ended)
            // The page saw the gesture begin, so it sees it end too (an end carries no movement to scroll by).
            return false
        default:
            return state == .tracking
        }
    }

    /// The fingers lifted (`ended`) or the gesture was called off: it goes or springs back, and nothing is left over.
    private func release(at time: TimeInterval, ended: Bool) {
        let wasTracking = state == .tracking
        stopWatchdog()
        stopWatchingRest()
        stopPageListening()
        // Let go before the page answered: it never navigates, as before the slide showed this early.
        if state == .leaning { cancel() }
        if wasTracking {
            // Letting go goes when the swipe is armed, or with a flick still moving as the fingers lift.
            let fingers = speed(at: time)
            letGoSpeed = pageSpeed(fingers)
            if ended, arming.release(progress: progress, speed: fingers) { go() } else { cancel() }
            state = .finishing
        } else {
            state = .idle
        }
    }

    /// What the page gets of `event`: while the slide leans in, its sideways part only, so the page doesn't move up
    /// or down under a swipe that's under way.
    func forPage(_ event: NSEvent) -> NSEvent {
        guard state == .leaning, event.scrollingDeltaY != 0, let copy = event.cgEvent?.copy() else { return event }
        copy.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 0)
        copy.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 0)
        copy.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)
        return NSEvent(cgEvent: copy) ?? event
    }

    /// A scroll that neither begins nor ends a gesture: a step, the glide after it, or a wheel's turn.
    nonisolated static func isMidGesture(_ phase: NSEvent.Phase) -> Bool {
        phase != .began && phase != .ended && phase != .cancelled
    }

    /// The page's answer for one of this gesture's sideways scrolls, from the frame it landed in: whether it keeps
    /// them (`kept`). `at` is when that scroll came, in wall-clock milliseconds.
    func pageAnswered(kept: Bool, at: Double) {
        // Covered by something else (a zoomed-in PDF), the page isn't what's scrolling.
        guard !covered, state == .deciding || state == .leaning || state == .tracking else { return }
        let was = page
        page = SwipeDecision.page(page, answered: kept, at: at, began: beganAt)
        guard page != was else { return }
        log(at: ProcessInfo.processInfo.systemUptime, "page answered kept=\(kept)")
        // Kept with no room to scroll there: it pans with its own code, so its next swipes wait for it again.
        if page == .took, at.isFinite, state == .leaning || pageScrolls.map({ !$0.left && !$0.right }) == true { keptOn = webView?.url }
        // It took it after all, answering after the swipe had started: the slide goes back and the page has the rest.
        if page == .took, state == .tracking || state == .leaning { cancel(); state = .ignoring }
        // Kept, it's the page's for the rest of the gesture: nothing more to hear.
        if page == .took { stopPageListening() }
    }

    // MARK: Two fingers on the screen

    /// Whether two fingers swiping sideways on the page may go `wanted`'s way (-1 back, 1 forward): the system's
    /// setting for touch swipes and Zigzag's own allow it, and there's somewhere to go.
    func takesTouchSwipe(_ wanted: Int) -> Bool {
        guard let webView, Self.isOn, webView.fullscreenState == .notInFullscreen, webView.window != nil else { return false }
        guard #available(macOS 27, *), NSEvent.isTouchSwipeNavigationEnabled else { return false }
        let canGo = liveCanGo
        return wanted < 0 ? canGo.back : canGo.forward
    }

    /// Why fingers on the screen can't swipe here, whichever way, for the report: nil when nothing stops them.
    func touchSwipeRefusal() -> String? {
        guard let webView else { return "no page" }
        if !Self.isOn { return "swiping is off in Zigzag's settings" }
        guard #available(macOS 27, *) else { return "macOS before 27" }
        if !NSEvent.isTouchSwipeNavigationEnabled { return "the Mac's touch setting for swiping between pages is off" }
        if webView.fullscreenState != .notInFullscreen { return "a video in full screen" }
        if webView.window == nil { return "the page isn't in a window" }
        return nil
    }

    /// Fingers on the screen are swiping `wanted`'s way: the page slides, as for two fingers on the trackpad.
    func touchBegan(direction wanted: Int) {
        if state == .tracking || state == .leaning { cancel() }
        pageArrived()
        stopWatchdog()
        stopWatchingRest()
        direction = wanted
        dx = 0; dy = 0; arming = SwipeArming(); samples = []
        byTouch = true
        state = .tracking
        snapshotNavigation()
        showSlide()
        update()
    }

    /// The fingers are `dx` points from where they landed (positive to the right) at `time`.
    func touchMoved(dx moved: CGFloat, at time: TimeInterval) {
        guard state == .tracking else { return }
        dx = moved
        samples.append((time, moved))
        if samples.count > 8 { samples.removeFirst(samples.count - 8) }
        update(at: time)
    }

    /// Lifted at `time`: goes when the swipe is armed or with a flick, as letting go of the trackpad does.
    func touchEnded(at time: TimeInterval, cancelled: Bool) {
        guard state == .tracking else { return }
        let fingers = speed(at: time)
        letGoSpeed = pageSpeed(fingers)
        let goes = !cancelled && arming.release(progress: progress, touchSpeed: fingers)
        TouchReport.note(goes ? (direction < 0 ? "went back" : "went forward") : "sprang back")
        if goes { go() } else { cancel() }
        state = .idle
    }

    /// A swipe shows, or its page is on its way.
    var isBusy: Bool { showing || state == .tracking || state == .leaning || arrival != nil }

    #if DEBUG
    var isTracking: Bool { state == .tracking }
    /// Armed: letting go now goes back or forward.
    var isArmed: Bool { arming.armed }
    /// Showing the slide, tracking or leaning.
    var isShowing: Bool { showing || state == .tracking || state == .leaning }
    /// Nothing of a gesture left: no slide, no page shifted, no listener, no timer.
    var isClean: Bool {
        !showing && arrivalCheck == nil && state != .tracking && state != .leaning && state != .deciding && !pageListens && watchdog == nil
            && restMonitor == nil && (webView?.layer?.affineTransform() ?? .identity) == .identity
    }
    /// Where the page could go, in place of its history.
    var debugCanGo: (back: Bool, forward: Bool)?
    /// What the swipe uncovers, in place of the page gone to.
    var debugTarget: SwipeTarget?
    /// The probe's answer, as if the page had said it.
    func debugHeard(left: Bool, right: Bool, frame: Bool = false, still: Bool = false) { heard([left, right, frame, still], early: false) }
    /// Runs the watchdog's timer now, as if the fingers had been still that long.
    func debugRest() { lastStep = -.infinity; watchdog?.perform() }
    /// How many timers the watchdog has set.
    private(set) var debugWatchdogTimers = 0
    /// Gone, with the page carried on and waiting for the next one.
    var isCarryingOn: Bool { arrival != nil }
    /// The last page gone to was waited for to draw before its picture faded.
    var debugWaitedToDraw = false
    #endif

    /// The page gone to has arrived (or failed to): the web view is back in place, and the picture of it fades.
    func pageArrived() {
        drawWaits += 1
        waitingToDraw = false
        paintCheck = nil
        arrivalCheck?.invalidate()
        arrivalCheck = nil
        goingTo = nil
        guard let arrival else { return }
        arrival.cancel()
        self.arrival = nil
        if let carried { carried.endSwipe() } else if let layer = webView?.layer { SwipeExit.rest(layer) }
        carried = nil
        webView?.owner?.endTitleWait()
    }

    /// The page gone to committed (`sameDocument`: became the current one, as a page that changes its own address
    /// does): until it has drawn, the web view still shows the page that left, so that stays hidden under the picture.
    /// The picture goes once WebKit has drawn the page and put it on screen: one from the back-forward cache, at once;
    /// one of the same document, once it has drawn its route or after `routeWait`; one that loads again, at its first
    /// visually non-empty layout; or after `drawWait`.
    func pageCommitted(sameDocument: Bool = false) {
        guard arrival != nil, let webView, webView.window != nil else { pageArrived(); return }
        // A wait for a page of the same document gives way to a page that commits after all.
        guard !waitingToDraw || (waitsForSameDocument && !sameDocument) else { return }
        waitingToDraw = true
        waitsForSameDocument = sameDocument
        paintedSinceCommit = false
        drawWaits += 1
        let wait = drawWaits
        carried?.hideLeavingPage()
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.drawWait) { [weak self] in self?.drawn(wait) }
        if sameDocument { routeDrawn(wait); return }
        // A page from the back-forward cache is whole as it commits; a new document is still loading then.
        webView.evaluateJavaScript("document.readyState", in: nil, in: .defaultClient) { [weak self] result in
            guard let self, wait == self.drawWaits else { return }
            let whole = (try? result.get()) as? String == "complete"
            self.paintCheck = { [weak self] in
                guard let self, wait == self.drawWaits, whole || self.paintedSinceCommit else { return }
                self.paintCheck = nil
                self.presented(wait)
            }
            self.paintCheck?()
        }
    }

    /// The page gone to is another of the same document, as WebKit says.
    func sameDocumentArrived() {
        guard arrival != nil, let goingTo, webView?.backForwardList.currentItem === goingTo else { return }
        arrivalCheck?.invalidate()
        arrivalCheck = nil
        pageCommitted(sameDocument: true)
    }

    /// WebKit's rendering progress for the page (`_WKRenderingProgressEvents`).
    func renderingProgress(_ events: UInt) {
        guard waitingToDraw, events & Self.paintEvents != 0 else { return }
        paintedSinceCommit = true
        paintCheck?()
    }

    /// First visually non-empty layout, first paint after suppressed incremental rendering, first meaningful paint.
    nonisolated static let paintEvents: UInt = 1 << 1 | 1 << 5 | 1 << 8

    /// Watches, from before the step, for the page to draw the route it goes to: its body changing or the page
    /// scrolling once popstate comes, or its scroll already moved (#611). The body only: WebKit and Zigzag add styles.
    private static let routeWatchScript = """
    (() => {
      const w = window.__zigzagRoute = { x: scrollX, y: scrollY, drawn: false, done: null };
      const seen = () => {
        if (w.drawn) return;
        w.drawn = true;
        observer.disconnect();
        removeEventListener('scroll', seen, true);
        if (w.done) w.done();
      };
      const observer = new MutationObserver(seen);
      addEventListener('popstate', () => {
        observer.observe(document.body || document.documentElement, { subtree: true, childList: true, attributes: true, characterData: true });
        addEventListener('scroll', seen, true);
      }, { once: true, capture: true });
    })();
    """

    /// Resolves once the route has drawn, or after `cap` milliseconds.
    private static let routeWaitScript = """
    const w = window.__zigzagRoute;
    if (!w) return;
    if (!w.drawn && scrollX === w.x && scrollY === w.y) await new Promise(done => { w.done = done; setTimeout(done, cap); });
    delete window.__zigzagRoute;
    """

    /// A page of the same document has drawn its route, or had `routeWait` to: then the picture goes as it's on screen.
    private func routeDrawn(_ wait: Int) {
        guard let webView else { return }
        webView.callAsyncJavaScript(Self.routeWaitScript, arguments: ["cap": Int(Self.routeWait * 1000)], in: nil, in: .defaultClient) { [weak self] _ in
            self?.presented(wait)
        }
    }

    /// The page never drew the route gone to, so it's being loaded: the picture stays until that has drawn.
    func routeLoads() {
        guard arrival != nil else { return }
        drawWaits += 1
        waitingToDraw = false
        waitsForSameDocument = false
    }

    /// WebKit has drawn the page: once that's on screen, the picture goes.
    private func presented(_ wait: Int) {
        guard wait == drawWaits, let webView else { return }
        let next = NSSelectorFromString("_doAfterNextPresentationUpdate:")
        if webView.responds(to: next) {
            let done: @convention(block) () -> Void = { [weak self] in MainActor.assumeIsolated { self?.drawn(wait) } }
            webView.perform(next, with: done)
            return
        }
        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = true
        config.rect = CGRect(x: 0, y: 0, width: 1, height: 1)
        webView.takeSnapshot(with: config) { [weak self] _, _ in self?.drawn(wait) }
    }

    private func drawn(_ wait: Int) {
        guard wait == drawWaits else { return }
        paintCheck = nil
        #if DEBUG
        debugWaitedToDraw = true
        #endif
        pageArrived()
    }

    /// What the gesture could go to when it began, so a scroll step doesn't ask the page and host again.
    private var gestureCanGo: (back: Bool, forward: Bool) {
        #if DEBUG
        if let debugCanGo { return debugCanGo }
        #endif
        return (gestureBack != .none, gestureCanGoForward)
    }

    /// What the page can go to now, for a touch swipe deciding whether to begin.
    private var liveCanGo: (back: Bool, forward: Bool) {
        #if DEBUG
        if let debugCanGo { return debugCanGo }
        #endif
        guard let webView else { return (false, false) }
        return (webView.backAction != .none, webView.canGoForward)
    }

    private func snapshotNavigation() {
        guard let webView else {
            gestureBack = .none
            gestureCanGoForward = false
            return
        }
        gestureBack = webView.backAction
        gestureCanGoForward = webView.canGoForward
    }

    private var progress: CGFloat { max(0, CGFloat(-direction) * dx) / threshold }

    private func speed(at now: TimeInterval) -> CGFloat {
        SwipeDecision.speed(samples, at: now, direction: direction)
    }

    /// Still this long mid-swipe, the fingers may be resting.
    private static let restAfter: TimeInterval = 0.4

    private func armWatchdog() {
        lastStep = ProcessInfo.processInfo.systemUptime
        // Watching a rest: this step shows the fingers are moving again.
        if restMonitor != nil { stopWatchingRest(); stopWatchdog() }
        // One timer for the swipe, not one a step: when it fires it waits out the rest from the last step.
        if watchdog == nil { checkRest(after: Self.restAfter) }
    }

    /// The watchdog's timer called off and let go, so the next step sets a new one.
    private func stopWatchdog() {
        watchdog?.cancel()
        watchdog = nil
    }

    private func checkRest(after delay: TimeInterval) {
        restChecks += 1
        #if DEBUG
        debugWatchdogTimers += 1
        #endif
        let check = restChecks
        let work = DispatchWorkItem { [weak self] in self?.restCheck(check) }
        watchdog = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func restCheck(_ check: Int) {
        guard check == restChecks else { return }
        // Nothing to watch: let go, so the next swipe sets its own.
        guard restMonitor == nil, state == .tracking || state == .leaning else { watchdog = nil; return }
        let still = ProcessInfo.processInfo.systemUptime - lastStep
        if still < Self.restAfter { checkRest(after: Self.restAfter - still); return }
        // Still for a moment: the fingers may be resting (to read a little more before going back), so the swipe
        // holds. Anything else the hand does means the gesture ended without saying so, and it's dropped then.
        // Not shown any more: there's no resting on a page that's gone.
        guard webView?.window != nil else { abandonRest(); return }
        let gone: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown,
                                           .magnify, .rotate, .swipe, .smartMagnify, .scrollWheel]
        restMonitor = EventMonitors.add(matching: gone) { [weak self] event in
            // This gesture's own steps carry on; only a new gesture or a wheel's turn shows it ended.
            if event.type != .scrollWheel || SwipeNavigator.startsAnother(event) {
                MainActor.assumeIsolated { self?.abandonRest() }
            }
            return event
        }
        // Pointer moves reach a window only when it tracks them (a Zigzag Mini that isn't key doesn't), so it's watched.
        let pointer = self.pointer()
        restTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let now = self?.pointer() else { return }
                if hypot(now.x - pointer.x, now.y - pointer.y) > 2 { self?.abandonRest() }
            }
        }
        // The window or the app going to the back ends it too.
        let center = NotificationCenter.default
        restObservers = [
            center.addObserver(forName: NSWindow.didResignKeyNotification, object: webView?.window, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.abandonRest() }
            },
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.abandonRest() }
            },
        ]
        // A rest that long is a lost gesture, not a pause.
        restChecks += 1
        let lost = DispatchWorkItem { [weak self] in self?.abandonRest() }
        watchdog = lost
        DispatchQueue.main.asyncAfter(deadline: .now() + SwipeDecision.lostAfter, execute: lost)
    }

    private func abandonRest() {
        stopWatchingRest()
        stopWatchdog()
        stopPageListening()
        guard state == .tracking || state == .leaning else { return }
        cancel()
        state = .idle
    }

    private func stopWatchingRest() {
        if let restMonitor { EventMonitors.remove(restMonitor) }
        restMonitor = nil
        restObservers.forEach(NotificationCenter.default.removeObserver)
        restObservers = []
        restTimer?.invalidate()
        restTimer = nil
    }

    /// A scroll that isn't a step of a gesture under way: a new one touching down or starting, or a wheel's turn.
    nonisolated static func startsAnother(_ event: NSEvent) -> Bool {
        event.phase == .mayBegin || event.phase == .began || (event.phase.isEmpty && event.momentumPhase.isEmpty)
    }

    private func pageTakes(_ direction: Int) -> Bool {
        guard let pageScrolls else { return false }
        return direction < 0 ? pageScrolls.left : pageScrolls.right
    }

    /// Asks the page, before the gesture's first scroll reaches it, whether anything under the pointer (or the page
    /// itself) can scroll sideways and which way, whether it asked for no overscroll, and whether the pointer is over
    /// a frame, which only the frame's own answer can speak for.
    private func probe(at point: NSPoint) {
        guard let webView else { return }
        let gesture = gesture
        webView.evaluateJavaScript(probeScript(at: point, in: webView), in: nil, in: .defaultClient) { [weak self] result in
            guard let self, self.gesture == gesture, !self.covered,
                  case .success(let value) = result, let answer = value as? [Bool], answer.count >= 4 else { return }
            self.heard(answer, early: false)
        }
    }

    /// Fingers touched down at `event`'s spot: the same probe, ahead of the gesture it may begin.
    private func probeEarly(_ event: NSEvent) {
        guard let webView, webView.window != nil, event.hasPreciseScrollingDeltas, Self.swipeTrackingEnabled,
              Self.isOn, webView.fullscreenState == .notInFullscreen else { return }
        let point = webView.convert(event.locationInWindow, from: nil), time = event.timestamp
        early = (point, time, nil)
        webView.evaluateJavaScript(probeScript(at: point, in: webView), in: nil, in: .defaultClient) { [weak self] result in
            guard let self, let early = self.early, early.time == time,
                  case .success(let value) = result, let answer = value as? [Bool], answer.count >= 4 else { return }
            self.early?.answer = answer
            // The gesture began before this came back, at the same spot, and its own probe hasn't answered yet.
            if self.state == .deciding || self.state == .leaning, !self.covered, self.pageScrolls == nil,
               Self.sameSpot(point, self.beganPoint), self.began - time < 1 {
                self.heard(answer, early: true)
            }
        }
    }

    /// The probe's answer for this gesture: room left and right, a frame, no overscroll.
    private func heard(_ answer: [Bool], early: Bool) {
        pageScrolls = (answer[0], answer[1])
        overFrame = answer[2]
        log(at: ProcessInfo.processInfo.systemUptime, "probe\(early ? " (touch-down)" : "") left=\(answer[0]) right=\(answer[1]) frame=\(answer[2]) still=\(answer[3])")
        // The page asked for no overscroll: like a page that cancels the scrolls, it keeps the gesture.
        if answer[3] { pageAnswered(kept: true, at: .infinity) }
    }

    /// The gesture so far is more sideways than up and down: the page starts listening to its scrolls, to say whether
    /// it keeps them. A page that cancels them has wheel listeners of its own, so it hears the next step at once.
    /// Up and down never starts it: a listener coming and going costs the page a slow frame.
    private func listenIfSideways() {
        guard !pageListens, dx != 0, abs(dx) >= abs(dy), let webView else { return }
        pageListens = true
        webView.evaluateJavaScript("if (typeof window.\(SwipeAnswers.listen) === 'function') window.\(SwipeAnswers.listen)(true);",
                                   in: nil, in: .defaultClient) { _ in }
    }

    /// The gesture is decided, or over: the page stops listening to its scrolls.
    private func stopPageListening() {
        guard pageListens else { return }
        pageListens = false
        webView?.evaluateJavaScript("if (typeof window.\(SwipeAnswers.listen) === 'function') window.\(SwipeAnswers.listen)(false);",
                                    in: nil, in: .defaultClient) { _ in }
    }

    /// Two-finger scrolls leave the pointer where it is, so a touch-down and the gesture after it share a spot.
    nonisolated static func sameSpot(_ a: NSPoint, _ b: NSPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) < 2 }

    /// Debug builds: a line with the milliseconds since the gesture began, to see what a swipe waited for.
    private func log(at time: TimeInterval, _ line: @autoclosure () -> String) {
        #if DEBUG
        debugLog(String(format: "swipe +%.0f ms ", (time - began) * 1000) + line())
        #endif
    }

    /// What's under `point`: its room left and right, whether it's a frame, whether it asked for no overscroll, and
    /// whether it pans sideways under a finger itself (`touch-action`).
    private func probeScript(at point: NSPoint, in webView: WKWebView) -> String {
        // Pinched in, the page's points are bigger still.
        let zoom = webView.pageZoom * webView.magnification
        let x = point.x / zoom, y = (webView.isFlipped ? point.y : webView.bounds.height - point.y) / zoom
        return """
        (() => {
          // Pinched in, the visible part starts that far into the page.
          const v = window.visualViewport, el = document.elementFromPoint(\(x) + (v ? v.offsetLeft : 0), \(y) + (v ? v.offsetTop : 0));
          const room = (\(SwipeAnswers.sideways))(el, getComputedStyle, document.scrollingElement, [document.documentElement, document.body], window.visualViewport);
          return [room.left, room.right, !!el && /^(IFRAME|FRAME|EMBED|OBJECT)$/.test(el.tagName), room.still, (\(SwipeAnswers.pansItself))(el, getComputedStyle)];
        })()
        """
    }

    /// When the first finger landed on the page, and what the page said about the spot since.
    private var touchLandedAt: TimeInterval = 0
    private(set) var touchRoom: SwipeDecision.TouchRoom?

    /// A finger landed at `point` (the web view's terms): the page is asked about the spot, as a trackpad swipe's
    /// first scroll asks it, so it has answered by the time the fingers have gone far enough to decide.
    func touchLanded(at point: NSPoint, time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        touchLandedAt = time
        touchRoom = nil
        guard let webView, webView.window != nil else { return }
        gesture += 1
        let gesture = gesture
        webView.evaluateJavaScript(probeScript(at: point, in: webView), in: nil, in: .defaultClient) { [weak self] result in
            guard let self, self.gesture == gesture, case .success(let value) = result, let a = value as? [Bool], a.count == 5 else { return }
            self.touchRoom = SwipeDecision.TouchRoom(left: a[0], right: a[1], frame: a[2], still: a[3], pansItself: a[4])
            TouchLog.note("page answered left=\(a[0]) right=\(a[1]) frame=\(a[2]) still=\(a[3]) pansItself=\(a[4])")
        }
    }

    /// Whether the page leaves fingers going `wanted`'s way to go back or forward (nil: it hasn't said yet).
    func touchPageLeaves(_ wanted: Int, at time: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool? {
        SwipeDecision.touch(wanted, room: touchRoom, waited: time - touchLandedAt)
    }

    #if DEBUG
    func debugSetTouchRoom(_ room: SwipeDecision.TouchRoom?, landedAt: TimeInterval) {
        touchRoom = room
        touchLandedAt = landedAt
    }

    /// Debug builds: holds a swipe at `progress` toward navigating (1 arms it), so a test copy can show it without a
    /// trackpad (`swipestep back 0.5`). `nil` releases without navigating.
    func debugHold(direction wanted: Int, progress value: CGFloat?) {
        guard let value else {
            if state == .tracking { cancel() }
            state = .idle
            return
        }
        if state != .tracking || direction != wanted {
            if state == .tracking { cancel() }
            pageArrived()
            direction = wanted
            arming = SwipeArming()
            state = .tracking
            snapshotNavigation()
            showSlide()
        }
        dx = CGFloat(-wanted) * value * threshold
        update()
    }
    #endif

    // MARK: The slide

    private func showSlide() {
        // A page still carried on from the last swipe is back in place before this one moves it.
        pageArrived()
        guard webView?.window != nil else { return }
        showing = true
        cueShown = false
        pulledMini = closingMini ? webView?.owner?.host as? MiniWindowController : nil
        card?.beginSwipe(direction: direction, target: slideTarget(), point: threshold)
    }

    /// What the swipe uncovers: the page it goes to as it was left, or its color, icon and title.
    private func slideTarget() -> SwipeTarget {
        if closingMini {
            return Self.closeTarget
        }
        guard let webView else { return SwipeTarget() }
        #if DEBUG
        if let debugTarget { return debugTarget }
        #endif
        let list = webView.backForwardList
        if let item = direction < 0 ? list.backItem : list.forwardItem {
            let kept = webView.snapshots.entry(for: item)
            return SwipeTarget(image: kept?.image, color: kept?.color, title: item.title ?? "", url: item.url,
                               icon: FaviconStore.shared.cachedIcon(for: item.url))
        }
        // Back to the page that opened this tab: that tab as it is now. Only a picture already drawn: one that isn't
        // is drawn in the background for next time, and its color, icon and title show meanwhile.
        if direction < 0, let opener = webView.owner?.opener {
            if opener.readySnapshot == nil { opener.prepareReadySnapshot() }
            return SwipeTarget(image: opener.readySnapshot, color: opener.pageColor, title: opener.title, url: opener.url, icon: opener.favicon)
        }
        return SwipeTarget()
    }

    /// The card that slides this page aside over its own backdrop; nil when the page moves by itself.
    private var card: PageCardView? {
        var view = webView?.superview
        while let current = view, !(current is PageCardView) { view = current.superview }
        guard let card = view as? PageCardView, card.webView === webView else { return nil }
        return card
    }

    /// How far the page's moving edge has gone with the fingers.
    private var shift: CGFloat {
        // Reduce Motion: nothing moves; the page gone to fades in instead.
        guard !Tokens.Motion.reduceMotion else { return 0 }
        return SwipeSlide.travel(pulled: max(0, CGFloat(-direction) * dx), distance: threshold)
    }

    /// Points a second the moving edge goes (positive to the right) with the fingers going `fingers` the swipe's way:
    /// as fast as they do up to the distance, slower past it.
    private func pageSpeed(_ fingers: CGFloat) -> CGFloat {
        guard !Tokens.Motion.reduceMotion else { return 0 }
        let pulled = max(0, CGFloat(-direction) * dx)
        return CGFloat(-direction) * SwipeSlide.travelRate(pulled: pulled, distance: threshold) * fingers
    }

    /// `time`: the moment of the step that moved the fingers, whose speed can arm it as a flick.
    private func update(at time: TimeInterval? = nil) {
        guard let webView, showing else { return }
        if state == .tracking { pulledMini?.updateBackPull(progress: progress) }
        let offset = shift * CGFloat(-direction)
        if let card {
            card.setSwipeOffset(offset, progress: progress)
        } else {
            // A spring back from the last swipe still running would hide this one's movement.
            webView.layer?.removeAnimation(forKey: "swipe.settle")
            Tokens.Motion.withoutAnimation { webView.layer?.setAffineTransform(CGAffineTransform(translationX: offset, y: 0)) }
        }
        // Armed is when letting go would go back or forward, by distance or a flick (#377), and only once the swipe is
        // Zigzag's: while the page may still keep it, nothing arms or taps.
        if state == .tracking {
            let fingers = time.map(speed(at:)) ?? 0
            let going = time != nil && SwipeDecision.going(samples, direction: direction)
            // One tap as it arms, on the trackpad only: a display has nothing to tap.
            if arming.step(progress: progress, speed: fingers, going: going, touch: byTouch), !byTouch { tap() }
            watchFlick()
        }
        // The look changes only at the go-back point, whatever the speed; a flick still goes on letting go.
        if (state == .tracking && arming.armed && arming.byDistance) != cueShown {
            cueShown.toggle()
            card?.setSwipeArmed(cueShown)
        }
    }

    /// Armed by a flick: no events come once the fingers stop, so it looks again a moment later, and disarms then.
    private func watchFlick() {
        guard flickCheck == nil, arming.armed, !arming.byDistance else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.flickCheck = nil
            guard self.state == .tracking, self.arming.armed else { return }
            self.update(at: ProcessInfo.processInfo.systemUptime)
        }
        flickCheck = work
        DispatchQueue.main.asyncAfter(deadline: .now() + SwipeDecision.flickWindow / 2, execute: work)
    }

    /// Let go too soon: the page springs back into place.
    private func settlePage() {
        // It springs back at the speed the fingers left it with.
        let velocity = letGoSpeed
        letGoSpeed = 0
        if let card { card.settleSwipe(velocity: velocity); return }
        guard let layer = webView?.layer else { return }
        let from = layer.presentation()?.affineTransform() ?? layer.affineTransform()
        Tokens.Motion.withoutAnimation { layer.setAffineTransform(.identity) }
        guard from != .identity, !Tokens.Motion.reduceMotion else { return }
        layer.add(SwipeExit.springHome(from: from, velocity: velocity), forKey: "swipe.settle")
    }

    private func go() {
        stopWatchdog()
        stopWatchingRest()
        // Let go after its tab went to the back: it isn't where you're looking, so it doesn't move.
        guard let webView, webView.window != nil else { cancel(); return }
        // A change in history must never turn an ordinary Back into a close, or vice versa.
        if direction < 0, webView.backAction != gestureBack { cancel(); return }
        // Its tab closing as it goes back to its opener doesn't call the swipe off.
        state = .finishing
        if closingMini {
            showing = false
            cueShown = false
            webView.owner?.goBack()
            // Continue the slide through the Mini's fade. A page asking to stay needs its content back.
            if webView.window != nil, pulledMini?.isLeavingDock == true {
                card?.completeSwipe(velocity: letGoSpeed)
            } else {
                pulledMini?.resetBackPull(animated: true)
                restPage()
            }
            pulledMini = nil
            return
        }
        // In a split, the page swiped is the one that goes, and the one you're in from now on (#170).
        if let owner = webView.owner { owner.host?.tabWantsFocus(owner) }
        showing = false
        cueShown = false
        // The page left is pictured as it is, for a swipe the other way.
        if let owner = webView.owner { owner.keepPictureForSwipes() } else if let item = webView.backForwardList.currentItem {
            webView.snapshots.capture(webView, of: item, color: nil)
        }
        let list = webView.backForwardList
        let target = direction < 0 ? list.backItem : list.forwardItem
        // Back to the opener closes the tab, so no page arrives here: it goes back in place now.
        let closes = direction < 0 && gestureBack == .returnToOpener
        if closes || (card == nil && Tokens.Motion.reduceMotion) { restPage() } else { carryOn(to: target) }
        if let target, !closes { webView.owner?.headsTo(target) }
        if direction < 0 { if let owner = webView.owner { owner.goBack() } else { webView.goBack() } } else if let owner = webView.owner { owner.goForward() } else { webView.goForward() }
    }

    /// The slide snaps the rest of the way, and the picture of the page gone to holds until it arrives.
    private func carryOn(to target: WKBackForwardListItem?) {
        guard let webView else { return }
        let velocity = letGoSpeed
        letGoSpeed = 0
        if let card {
            card.completeSwipe(velocity: velocity)
            carried = card
        } else if let layer = webView.layer {
            SwipeExit.carry(layer, to: SwipeExit.offset(from: shift * CGFloat(-direction), direction: direction), velocity: velocity)
        }
        waitForArrival()
        // A page of the same document never commits: it has arrived once it's the current one and nothing loads.
        goingTo = target
        arrivalCheck?.invalidate()
        arrivalCheck = nil
        guard target != nil else { return }
        // In place before the step, so a route drawn as popstate comes is seen.
        webView.evaluateJavaScript(Self.routeWatchScript, in: nil, in: .defaultClient, completionHandler: nil)
        // WebKit says so of a page of the same document (`sameDocumentArrived`); this is for one it doesn't, held a
        // moment so a page that loads has started to by then.
        arrivalLooks = 0
        arrivalCheck = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let goingTo = self.goingTo else { return }
                guard let page = self.webView, page.backForwardList.currentItem === goingTo, !page.isLoading else { self.arrivalLooks = 0; return }
                self.arrivalLooks += 1
                guard self.arrivalLooks >= 6 else { return }
                self.arrivalCheck?.invalidate()
                self.arrivalCheck = nil
                self.pageCommitted(sameDocument: true)
            }
        }
    }

    /// Holds the picture `SwipeExit.wait` for the page gone to, and again while the page is still loading by then:
    /// only a navigation that never says it arrived or failed gives up.
    private func waitForArrival() {
        arrival?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            if self.webView?.isLoading == true { self.waitForArrival() } else { self.pageArrived() }
        }
        arrival = work
        DispatchQueue.main.asyncAfter(deadline: .now() + SwipeExit.wait, execute: work)
    }

    /// The page straight back in place, with no animation.
    private func restPage() {
        arrival?.cancel()
        arrival = nil
        if let card { card.endSwipe(fades: false) } else if let layer = webView?.layer { SwipeExit.rest(layer, undims: false) }
    }

    private func cancel() {
        stopWatchdog()
        stopWatchingRest()
        pageArrived()
        pulledMini?.resetBackPull(animated: webView?.window != nil)
        pulledMini = nil
        settlePage()
        showing = false
        cueShown = false
    }
}

/// How a page leaves after a swipe that went back or forward, until the next one takes its place (#508).
enum SwipeExit {
    /// How much further the page goes after letting go.
    static let travel: CGFloat = 44
    /// How dim it gets meanwhile.
    static let dim: Float = 0.85
    static let duration: TimeInterval = 0.18
    /// How long the picture of the page gone to holds for it to arrive before looking again: it shows while the page
    /// loads, however slowly, and goes once it commits or fails; only a navigation that never says either and isn't
    /// loading gives up after it.
    static var wait: TimeInterval {
        #if DEBUG
        if let debugWait { return debugWait }
        #endif
        return 10
    }
    #if DEBUG
    /// Debug builds: a shorter wait, for the tests that check it.
    nonisolated(unsafe) static var debugWait: TimeInterval?
    #endif

    /// Where a page shifted `offset` goes after a swipe going `direction` (-1 back, 1 forward).
    static func offset(from offset: CGFloat, direction: Int) -> CGFloat {
        offset + travel * CGFloat(-direction)
    }

    /// The house ease-out's first control point: its slope there is how fast it starts.
    private static let easeStart: (x: Float, y: Float) = (0.23, 1)

    /// The ease-out for going `distance` points in `duration` from a page moving `velocity` points a second the same
    /// way: it starts at that speed, never slower than an even pace nor faster than the house ease-out does.
    static func carryTiming(distance: CGFloat, velocity: CGFloat?) -> CAMediaTimingFunction {
        guard let velocity, distance != 0 else { return Tokens.Motion.easeOut }
        let fastest = easeStart.y / easeStart.x
        let slope = min(max(Float(velocity * CGFloat(duration) / distance), 1), fastest)
        return CAMediaTimingFunction(controlPoints: easeStart.x, easeStart.x * slope, 0.32, 1)
    }

    /// The app's critically damped spring home from `from` (a perceptual 0.28 s), starting at `velocity` points a
    /// second (positive to the right), as the fingers left the page.
    @MainActor static func springHome(from: CGAffineTransform, velocity: CGFloat) -> CASpringAnimation {
        let back = Tokens.Motion.springAnimation(keyPath: "transform", duration: Tokens.Motion.large)

        if from.tx != 0, velocity != 0 {
            // The spring counts speed in whole distances a second toward home; past its natural frequency it would
            // go past home, so it's capped there.
            let natural = sqrt(back.stiffness / back.mass)
            back.initialVelocity = max(-natural, min(natural, -velocity / from.tx))
            back.duration = back.settlingDuration
        }
        back.fromValue = NSValue(caTransform3D: CATransform3DMakeAffineTransform(from))
        back.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        return back
    }

    /// Slides `layer` on to `offset` and dims it, eased out from the page's `velocity` (points a second) when known.
    @MainActor static func carry(_ layer: CALayer, to offset: CGFloat, dims: Bool = true, velocity: CGFloat? = nil) {
        let from = layer.presentation()?.affineTransform() ?? layer.affineTransform()
        let opacity = layer.presentation()?.opacity ?? layer.opacity
        Tokens.Motion.withoutAnimation {
            layer.removeAnimation(forKey: "swipe.settle")
            layer.setAffineTransform(CGAffineTransform(translationX: offset, y: 0))
            if dims { layer.opacity = dim }
        }
        let move = CABasicAnimation(keyPath: "transform")
        move.fromValue = NSValue(caTransform3D: CATransform3DMakeAffineTransform(from))
        move.toValue = NSValue(caTransform3D: CATransform3DMakeAffineTransform(layer.affineTransform()))
        move.duration = duration
        move.timingFunction = carryTiming(distance: offset - from.tx, velocity: velocity)
        layer.add(move, forKey: "swipe.settle")
        guard dims else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = opacity
        fade.toValue = dim
        fade.duration = duration
        fade.timingFunction = Tokens.Motion.easeOut
        layer.add(fade, forKey: "swipe.dim")
    }

    /// `layer` back in place, and fully there again if `carry` dimmed it, with no animation.
    @MainActor static func rest(_ layer: CALayer, undims: Bool = true) {
        Tokens.Motion.withoutAnimation {
            layer.removeAnimation(forKey: "swipe.settle")
            layer.setAffineTransform(.identity)
            guard undims else { return }
            layer.removeAnimation(forKey: "swipe.dim")
            layer.opacity = 1
        }
    }
}

/// Whether the swipe is armed, step by step while the fingers are down: it arms at the full distance or while a
/// flick is going fast enough that letting go would take it. Filled at the distance, it stays filled until `holds` no
/// longer does, so resting fingers keep it (#377). Filled by a flick, it stays while the flick keeps going, a speed
/// hovering at the cutoff included, and empties once the fingers slow right down or stop: a pause short of the
/// distance springs back, as in Safari. Letting go goes exactly when it's filled.
struct SwipeArming {
    private(set) var armed = false
    /// Filled because the fingers went the whole distance, which a rest keeps; otherwise a flick filled it.
    private(set) var byDistance = false
    /// The furthest the fingers got since it armed.
    private var furthest: CGFloat = 0

    /// Returns true when this step armed it, the one moment for a tap. `speed`: how fast the fingers are going the
    /// swipe's way now, points a second (0 once they've stopped); `going`: this step moved them that way; `touch`:
    /// fingers on the screen, whose flick is slower in points than a trackpad's scroll.
    mutating func step(progress: CGFloat, speed: CGFloat = 0, going: Bool = false, touch: Bool = false) -> Bool {
        let was = armed
        let holds = was && SwipeDecision.holds(progress: progress, furthest: furthest)
        let distance = progress >= 1 || (byDistance && holds)
        let flicks = going && (touch ? SwipeDecision.commits(progress: progress, touchSpeed: speed)
                                     : SwipeDecision.commits(progress: progress, speed: speed))
        let keeps = was && !byDistance && holds && SwipeDecision.keepsFlick(speed: speed, touch: touch)
        armed = distance || flicks || keeps
        byDistance = distance
        furthest = armed ? max(was ? furthest : 0, progress) : 0
        return armed && !was
    }

    /// Whether letting go now navigates: filled, or a flick still going as the fingers lift.
    mutating func release(progress: CGFloat, speed: CGFloat) -> Bool {
        _ = step(progress: progress, speed: speed, going: speed > 0)
        return armed
    }

    /// The same, for fingers on the screen.
    mutating func release(progress: CGFloat, touchSpeed speed: CGFloat) -> Bool {
        _ = step(progress: progress, speed: speed, going: speed > 0, touch: true)
        return armed
    }
}

/// Whether a two-finger swipe on a page goes back or forward, from how far the fingers have gone and what the page
/// said about it.
enum SwipeDecision: Equatable {
    /// Not sure yet: the page keeps getting the swipe meanwhile, as if nothing were deciding.
    case undecided
    /// Back (-1) or forward (1): the page slides and gets no more of the gesture.
    case track(Int)
    /// Back (-1) or forward (1) unless the page says otherwise: the page slides with the fingers while it, which
    /// has nothing sideways under the pointer, still gets the scroll until it answers or the wait is up.
    case lean(Int)
    /// The page's, or a scroll: it gets the whole gesture.
    case ignore

    /// What the page did with the gesture's sideways scrolls, as SwipeAnswers hears it.
    enum Page { case unknown, left, took }

    /// How far a swipe on a page `width` wide goes before letting go navigates: a third of a narrow page, and no
    /// more than 180 scrolled points on a wide one, since the fingers travel the same trackpad whatever the window's size.
    static func distance(forWidth width: CGFloat) -> CGFloat { min(max(width / 3, 120), 180) }

    /// Whether letting go navigates, `progress` along `distance` and the fingers going at `speed` points a second
    /// the swipe's way: all the way, or a flick that got started. Pulled back, it doesn't.
    static func commits(progress: CGFloat, speed: CGFloat) -> Bool {
        progress >= 1 || (progress >= 0.3 && speed > 450)
    }

    /// A flick that armed the swipe keeps it armed while it goes on at more than this share of the speed that filled
    /// it, so a speed hovering at the cutoff doesn't flicker it (#377), and no longer once the fingers slow right down.
    static let flickKeeps: CGFloat = 0.55

    /// Whether fingers going `speed` points a second keep a flick's fill.
    static func keepsFlick(speed: CGFloat, touch: Bool = false) -> Bool {
        speed > (touch ? 300 : 450) * flickKeeps
    }

    /// How far fingers on the screen travel before letting go navigates: about the 2 cm the trackpad's distance
    /// takes the fingers there, since a trackpad scrolls further than the fingers move.
    static let touchDistance: CGFloat = 100

    /// `touchDistance`, and no more than a third of a narrow page (a split pane, Zigzag Mini), as on the trackpad.
    static func touchDistance(forWidth width: CGFloat) -> CGFloat { min(touchDistance, max(width / 3, 60)) }

    /// `commits` for fingers on the screen: a flick is measured in the points the fingers actually travel.
    static func commits(progress: CGFloat, touchSpeed speed: CGFloat) -> Bool {
        progress >= 1 || (progress >= 0.3 && speed > 300)
    }

    /// Fingers still this long mid-swipe with nothing else happening: the gesture's end was lost.
    static let lostAfter: TimeInterval = 3

    /// Whether a swipe already armed stays armed: until the fingers come `backMargin` back from the `furthest` they got
    /// (the full distance at most), so fingers hovering at the line or resting don't flip it back and forth (#377).
    static func holds(progress: CGFloat, furthest: CGFloat = 1) -> Bool { progress >= min(furthest, 1) - backMargin }

    /// How far back, as a share of the distance, an armed swipe has to come to disarm.
    static let backMargin: CGFloat = 0.15

    /// How far back a flick's speed is measured.
    static let flickWindow: TimeInterval = 0.1

    /// How fast the fingers were going `direction`'s way (-1 back, 1 forward) over the last `flickWindow` before
    /// `now`, points a second, from `samples` of the scroll so far. Still for that long, they aren't going at all.
    static func speed(_ samples: [(time: TimeInterval, dx: CGFloat)], at now: TimeInterval, direction: Int) -> CGFloat {
        // Each step asks, so no array is made for it.
        guard let start = samples.firstIndex(where: { now - $0.time < flickWindow }), let end = samples.lastIndex(where: { now - $0.time < flickWindow }) else { return 0 }
        let first = samples[start], last = samples[end]
        guard last.time > first.time else { return 0 }
        return CGFloat(-direction) * (last.dx - first.dx) / CGFloat(last.time - first.time)
    }

    /// Whether the last step of `samples` went `direction`'s way: coming back, a fast swipe's speed doesn't arm it again.
    static func going(_ samples: [(time: TimeInterval, dx: CGFloat)], direction: Int) -> Bool {
        guard samples.count > 1 else { return false }
        return CGFloat(-direction) * (samples[samples.count - 1].dx - samples[samples.count - 2].dx) > 0
    }

    /// How long a swipe waits for the page to answer before going on without it. Pages answer well within this,
    /// so on most a swipe never waits; one too busy to answer can still take it back late.
    static let answerWait: TimeInterval = 0.05
    /// Over a frame (a web app's sheet or editor) only the frame can answer, and a busy app takes longer: Chrome
    /// doesn't go back before it has. Also while it's not yet known what's under the pointer.
    static let frameWait: TimeInterval = 0.12
    /// The longest the first movement waits for the page to say what's under the pointer: one frame.
    static let probeWait: TimeInterval = 1.0 / 60

    /// What the page did with the gesture once a frame answers that it kept (`kept`) or left a scroll that came at
    /// `at`, for a gesture that began at `began` (both wall-clock milliseconds).
    static func page(_ page: Page, answered kept: Bool, at: Double, began: Double) -> Page {
        // About an earlier gesture (its momentum, answered late): not this one's.
        guard at >= began - 1, page != .took else { return page }
        // Kept once, it's the page's for the rest of the gesture: a sheet that had room when the gesture started
        // stays the page's after this same gesture scrolls it to its edge, as in Chrome.
        return kept ? .took : .left
    }

    /// What the page said about where fingers landed on it.
    struct TouchRoom: Equatable {
        var left: Bool
        var right: Bool
        var frame: Bool
        var still: Bool
        var pansItself: Bool
    }

    /// For fingers on the screen going `wanted`'s way (-1 back, 1 forward) `waited` after they landed: whether the
    /// page leaves them the swipe, or nil while it hasn't answered and may still. As in Safari, it's the page's only
    /// where it can still scroll that way, where something in it pans sideways under a finger itself, or over a frame
    /// (which only its own page can speak for); a page that eats wheel events or asks for no overscroll still swipes.
    static func touch(_ wanted: Int, room: TouchRoom?, waited: TimeInterval) -> Bool? {
        guard let room else { return waited < frameWait ? nil : true }
        if room.frame || room.pansItself { return false }
        return !(wanted < 0 ? room.left : room.right)
    }

    /// `pageScrolls` is the room the page (or what covers it) can still scroll sideways under the pointer, once known;
    /// `waited`, the time since the gesture began; `overFrame`, that the pointer is over a frame in the page. `dx` is
    /// the scroll, not the fingers: positive is toward the page's left edge, whichever way the Mac scrolls. `leans`:
    /// the slide may show while waiting, unless the page has cancelled sideways scrolls with its own code before.
    static func decide(dx: CGFloat, dy: CGFloat, canGoBack: Bool, canGoForward: Bool,
                       pageScrolls: (left: Bool, right: Bool)?, page: Page, waited: TimeInterval,
                       overFrame: Bool = false, leans: Bool = false) -> SwipeDecision {
        // A page that pans with its own code (a canvas, a map), scrolls there, or asked for no overscroll has the
        // gesture, as in Safari and Chrome.
        if page == .took { return .ignore }
        guard abs(dx) > 10 || abs(dy) > 10 else { return .undecided }
        // Mostly sideways is enough: a natural swipe is rarely dead level.
        let sideways = abs(dx) > abs(dy) * 1.2
        let wanted = dx > 0 ? -1 : 1
        let canGo = wanted < 0 ? canGoBack : canGoForward
        // Swiping toward "back" scrolls toward the page's left edge, so it's the room there that matters.
        let pageTakes = pageScrolls.map { wanted < 0 ? $0.left : $0.right } ?? false
        guard sideways, canGo, !pageTakes else { return .ignore }
        if page == .unknown, waited < (overFrame || pageScrolls == nil ? frameWait : answerWait) {
            // Known to have nothing sideways here and not a frame: the slide needn't wait for the page to say so.
            // A page too busy to say what's under the pointer within a frame leans too, rather than hold the
            // fingers back; it still has the scroll, and takes it back if it answers that it scrolls there.
            return leans && !overFrame && (pageScrolls != nil || waited >= probeWait) ? .lean(wanted) : .undecided
        }
        return .track(wanted)
    }
}

/// The page's side of a swipe, from inside whichever frame it lands in (Excel's sheet is in one, which the page
/// around it can't see into): whether the page keeps the gesture's sideways scrolls, as Safari and Chrome would let
/// it. It does when it calls preventDefault() on them, as Canva, Figma, Google Maps and Sheets do to pan or scroll
/// with their own code, when something under the pointer can still scroll that way, or when it asked for no
/// overscroll (`overscroll-behavior-x: none` or `contain`). Zigzag's own script world sees the page's events (and
/// when they're cancelled) while the page can't see it or speak for it; it says so for sideways scrolls only.
final class SwipeAnswers: NSObject, WKScriptMessageHandler {
    static let shared = SwipeAnswers()
    static let messageName = "zigzagWheelTaken"

    /// A function of the element under the pointer: which way it, the things around it, or the page itself can
    /// still scroll sideways (`left`, `right`), and whether one asked not to pass its overscroll on (`still`).
    /// `style` is getComputedStyle; `root`, the page's scrolling element; `ends`, its root and body; `view`, the
    /// page's visualViewport, which pans inside the page once it's pinched in.
    static let sideways = """
    (el, style, root, ends, view) => {
      let left = false, right = false, still = false;
      // Room past `behind` toward where the box starts and past `ahead` toward its end: a box a few pixels too wide,
      // or nudged a pixel or two by a diagonal scroll, is usually by accident (#377).
      const room = (box, rtl, behind, ahead) => {
        const max = box.scrollWidth - box.clientWidth;
        if (!(max > 0)) return;
        // Right to left, WebKit counts scrollLeft from 0 at the start down to -max; older engines from max down to 0.
        const x = box.scrollLeft || 0, done = rtl ? (x > 0 ? max - x : -x) : x;
        const back = done > behind, on = max > ahead && done < max - 1;
        // The start is on the left, or on the right of a right-to-left box.
        if (rtl) { right = right || back; left = left || on; } else { left = left || back; right = right || on; }
      };
      const [top, body] = ends;
      const rootX = top ? style(top).overflowX : 'visible';
      // The body's overflow is the page's when the root leaves its own visible.
      const pageX = rootX === 'visible' && body ? style(body).overflowX : rootX;
      for (; el; el = el.parentElement || (el.parentNode && el.parentNode.host) || null) {
        if (el.nodeType === 3) continue;
        const s = style(el);
        const scrollsX = /(auto|scroll|overlay)/.test(s.overflowX) && el.scrollWidth > el.clientWidth;
        const scrollsY = /(auto|scroll|overlay)/.test(s.overflowY) && el.scrollHeight > el.clientHeight;
        // The page's own scrolling is counted once, below.
        const isPage = el === root || (el === body && rootX === 'visible');
        if (scrollsX && !isPage) room(el, s.direction === 'rtl', 8, 24);
        // Something that scrolls and asked to keep its overscroll: the gesture never goes past it.
        if ((scrollsX || scrollsY) && /(none|contain)/.test(s.overscrollBehaviorX)) still = true;
      }
      // Pinched in, the visible part pans across the page: its room counts, however wide the page is (#377).
      if (root && view && view.scale > 1.01) {
        left = left || view.pageLeft > 0.5;
        right = right || view.pageLeft + view.width < root.scrollWidth - 1;
      } else if (root && !/(hidden|clip)/.test(pageX)) room(root, style(root).direction === 'rtl', 8, 80);
      // The page's own setting is what turns off going back and forward.
      for (const end of ends) if (end && /(none|contain)/.test(style(end).overscrollBehaviorX)) still = true;
      return { left, right, still };
    }
    """

    /// A function of the element under a finger: whether it or anything around it pans sideways itself instead of
    /// letting the finger scroll (`touch-action` without `pan-x`, as maps and carousels set). The page as a whole
    /// setting it (its root, its body, an app's frame as big as the page) doesn't count: as in Safari, the page
    /// still goes back and forward wherever it can't scroll that way.
    static let pansItself = """
    (el, style) => {
      const doc = typeof document === 'undefined' ? null : document;
      const area = typeof innerWidth === 'number' && typeof innerHeight === 'number' ? innerWidth * innerHeight : 0;
      for (; el; el = el.parentElement || (el.parentNode && el.parentNode.host) || null) {
        if (el.nodeType !== 1) continue;
        if (doc && (el === doc.documentElement || el === doc.body)) continue;
        if (area > 0 && el.getBoundingClientRect) { const r = el.getBoundingClientRect(); if (r.width * r.height >= 0.8 * area) continue; }
        const t = style(el).touchAction;
        if (t && !/(auto|manipulation|pan-x|pan-left|pan-right)/.test(t)) return true;
      }
      return false;
    }
    """

    /// Whether the page keeps a sideways scroll of `deltaX` (the page's sign: negative moves toward its left edge),
    /// given its room and whether it cancelled it.
    static let keeps = """
    (room, deltaX, prevented) => prevented || !!room && (room.still || (deltaX < 0 ? room.left : room.right))
    """

    /// The page's function, in Zigzag's world, that starts (true) or stops (false) listening to its scrolls and
    /// returns whether it listens. A wheel listener makes WebKit hand every scroll step to the page, so the page
    /// listens only while a gesture may be a swipe: from its first sideways step until Zigzag has decided.
    static let listen = "__zigzagSwipeListen"

    static let script = WKUserScript(source: """
    (() => {
      const sideways = \(sideways), keeps = \(keeps);
      let sent = null, sentAt = -1e9, lastAt = -1e9, on = false, off = 0;
      const heard = (e) => {
        if (!e.isTrusted || e.ctrlKey || e.deltaX === 0 || Math.abs(e.deltaX) < Math.abs(e.deltaY)) return;
        const now = performance.now(), fresh = now - lastAt > 80;
        lastAt = now;
        // The room there is now, before the page's listeners or the scroll itself have moved anything.
        let room = null;
        try { room = sideways(e.composedPath()[0] || e.target, getComputedStyle, document.scrollingElement, [document.documentElement, document.body], window.visualViewport); } catch (_) {}
        // When the scroll came, in wall-clock time: Zigzag drops answers about an earlier gesture.
        const age = now - e.timeStamp, at = Date.now() - (age >= 0 && age < 2000 ? age : 0);
        // Once the page's own listeners have all had it.
        setTimeout(() => {
          const kept = keeps(room, e.deltaX, e.defaultPrevented), later = performance.now();
          // The first of a gesture always; then on a change, or every 40 ms.
          if (!fresh && kept === sent && later - sentAt < 40) return;
          sent = kept; sentAt = later;
          try { window.webkit.messageHandlers.\(messageName).postMessage({ kept, at }); } catch (_) {}
        }, 0);
      };
      const set = (yes) => {
        if (yes === on) return;
        on = yes;
        if (yes) addEventListener('wheel', heard, { capture: true, passive: true }); else removeEventListener('wheel', heard, true);
      };
      // Should Zigzag never say the gesture is decided, it stops by itself.
      window.\(listen) = (yes) => {
        if (yes !== undefined) { clearTimeout(off); set(yes); if (yes) off = setTimeout(() => set(false), 10000); }
        return on;
      };
      // A frame, which Zigzag can't reach: it listens while the pointer is in it.
      if (window !== window.top) {
        set(true);
        addEventListener('mouseover', () => set(true), { capture: true, passive: true });
        addEventListener('mouseout', (e) => { if (!e.relatedTarget) set(false); }, { capture: true, passive: true });
      }
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient)

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        // From any frame: one in a frame is the page's answer as much as one from the page around it.
        guard message.name == Self.messageName, let body = message.body as? [String: Any], let kept = body["kept"] as? Bool,
              let at = body["at"] as? Double, let webView = message.webView as? BrowserWebView else { return }
        webView.pageAnsweredSwipe(kept: kept, at: at)
    }
}

/// The page's side of a pinch: a page captures a pinch by cancelling Safari's gesture events. Zigzag's script world
/// sees the page's gesture events and their cancellation, in every frame, once the page's own listeners have run.
final class PinchAnswers: NSObject, WKScriptMessageHandler {
    static let shared = PinchAnswers()
    static let messageName = "zigzagPinchTaken"

    /// Injected into every frame at document start. Safari dispatches gesturestart and gesturechange for a trackpad
    /// pinch; a page that cancels one is capturing the pinch itself. Tells Zigzag once the page's own listeners
    /// have run. Only a cancellation counts: a page that merely sets `touch-action` without capturing the gesture
    /// leaves the pinch to Zigzag.
    static let script = WKUserScript(source: """
    (() => {
      let lastSent = -1e9;
      const tell = (e) => {
        setTimeout(() => {
          if (!e.defaultPrevented) return;
          const now = performance.now();
          if (now - lastSent < 40) return;
          lastSent = now;
          const age = now - e.timeStamp, at = Date.now() - (age >= 0 && age < 2000 ? age : 0);
          try { window.webkit.messageHandlers.\(messageName).postMessage({ canceled: true, at }); } catch (_) {}
        }, 0);
      };
      addEventListener('gesturestart', tell, { capture: true });
      addEventListener('gesturechange', tell, { capture: true });
    })();
    """, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .defaultClient)

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.messageName, let body = message.body as? [String: Any],
              let canceled = body["canceled"] as? Bool, canceled,
              let at = body["at"] as? Double, let webView = message.webView as? BrowserWebView else { return }
        webView.pageCanceledPinch(at: at)
    }
}

/// The page a swipe uncovers: its picture as it was left, or with none (the first visit after a relaunch) its color,
/// icon and title.
struct SwipeTarget {
    var image: CGImage?
    var color: NSColor?
    var title = ""
    var url: URL?
    var icon: NSImage?
}

/// How a swipe looks step by step: Safari's (the page slides aside over a picture of the page it goes to, which comes
/// from a little behind and brightens as it shows) with Chrome's feel: a short swipe is enough, and letting go snaps the
/// rest of the way.
enum SwipeSlide {
    /// How far behind the page the one under it starts, as a share of the page's width.
    static let parallax: CGFloat = 0.25
    /// Past the distance that goes back or forward, the page gives at most this share of it again, ever more slowly.
    static let resistance: CGFloat = 0.5
    /// The spring that finishes a swipe or takes it back: quick and decisive, from the fingers' speed.
    static let snap: TimeInterval = Tokens.Motion.drawerOut
    /// How far the page gone to settles toward its place as letting go would go back: a small detent.
    static let detent: CGFloat = 12
    static let detentBounce: CGFloat = 0.25
    /// How long the armed cue takes to come or go.
    static let cue: TimeInterval = Tokens.Motion.state
    /// The badge with the page gone to's icon and name: its height, icon, its one width, and the least room for a name.
    static let badgeHeight: CGFloat = 30
    static let badgeIcon: CGFloat = 16
    static let badgeWidth: CGFloat = 180
    static let badgeTextMin: CGFloat = 40

    /// How long the page that arrived is given to draw before its picture fades into it.
    static let handover: TimeInterval = 0.06

    /// Where the moving edge is for fingers `pulled` points along a swipe that goes at `distance`: with them point for
    /// point up to there, then each point further moves it less, so a short swipe reads as complete.
    static func travel(pulled: CGFloat, distance: CGFloat) -> CGFloat {
        let pulled = max(0, pulled)
        guard pulled > distance, distance > 0 else { return pulled }
        let give = distance * resistance
        return distance + give * (1 - exp(-(pulled - distance) / give))
    }

    /// How far the edge moves for each point the fingers go, `pulled` points along.
    static func travelRate(pulled: CGFloat, distance: CGFloat) -> CGFloat {
        guard pulled > distance, distance > 0 else { return 1 }
        return exp(-(pulled - distance) / (distance * resistance))
    }

    /// Where everything is: the page's own layers and the page gone to (x offsets), the moving edge's shadow, and the
    /// dim over whichever page is underneath (0 to 1 of `Tokens.Color.scrim`).
    struct Layout: Equatable {
        var page: CGFloat = 0
        var target: CGFloat = 0
        var shade: CGFloat = 0
        var dim: CGFloat = 0
    }

    /// The layout with the moving edge `offset` points along (positive to the right) on a page `width` wide. Back
    /// (`direction` -1): the page slides right off the one before, which comes from a quarter behind and brightens.
    /// Forward: the next page slides in from the right over this one, which goes a quarter back and dims.
    static func layout(offset: CGFloat, width: CGFloat, direction: Int) -> Layout {
        guard width > 0 else { return Layout() }
        if direction < 0 {
            // The page before stays fully dimmed until the cue or the finish brightens it.
            let x = min(max(offset, 0), width), shown = x / width
            return Layout(page: x, target: -(1 - shown) * width * parallax, shade: x, dim: x < width ? 1 : 0)
        }
        let x = min(max(-offset, 0), width), shown = x / width
        return Layout(page: -shown * width * parallax, target: width - x, shade: width - x, dim: shown)
    }

    /// Where the moving edge is in `layout`: the page's going back, the next page's going forward.
    static func edge(_ layout: Layout, direction: Int) -> CGFloat { direction < 0 ? layout.page : layout.target }

    /// The spring's starting speed, in whole distances a second, for an edge moving `speed` points a second from
    /// `from` to `to`; capped where it would go past the end, as the spring home is.
    @MainActor static func velocity(speed: CGFloat, from: CGFloat, to: CGFloat) -> CGFloat {
        guard to != from else { return 0 }
        let spring = Tokens.Motion.springAnimation(keyPath: "transform", duration: snap)
        let natural = sqrt(spring.stiffness / spring.mass)
        return max(-natural, min(natural, speed / (to - from)))
    }

    /// The snap for `keyPath` from `from` to `to`, starting at `velocity` (`velocity(speed:from:to:)`).
    @MainActor static func spring(_ keyPath: String, from: Any, to: Any, velocity: CGFloat) -> CASpringAnimation {
        let spring = Tokens.Motion.springAnimation(keyPath: keyPath, duration: snap)
        spring.initialVelocity = velocity
        spring.duration = spring.settlingDuration
        spring.fromValue = from
        spring.toValue = to
        return spring
    }

    /// How long letting go of a swipe that goes takes to finish sliding: the page is never left half across while the
    /// next one loads.
    static let finish: TimeInterval = SwipeExit.duration

    /// Eases `layer` from where it shows now to `x` points across in exactly `finish`, along `timing`.
    @MainActor static func ease(_ layer: CALayer, to x: CGFloat, timing: CAMediaTimingFunction, key: String = "swipe.settle") {
        let from = layer.presentation()?.affineTransform() ?? layer.affineTransform()
        let to = CGAffineTransform(translationX: x, y: 0)
        Tokens.Motion.withoutAnimation {
            layer.removeAnimation(forKey: key)
            layer.setAffineTransform(to)
        }
        guard from != to else { return }
        let move = CABasicAnimation(keyPath: "transform")
        move.fromValue = NSValue(caTransform3D: CATransform3DMakeAffineTransform(from))
        move.toValue = NSValue(caTransform3D: CATransform3DMakeAffineTransform(to))
        move.duration = finish * Tokens.Motion.debugSlowdown
        move.timingFunction = timing
        layer.add(move, forKey: key)
    }

    /// Springs `layer` from where it shows now to `x` points across.
    @MainActor static func move(_ layer: CALayer, to x: CGFloat, velocity: CGFloat, key: String = "swipe.settle") {
        let from = layer.presentation()?.affineTransform() ?? layer.affineTransform()
        let to = CGAffineTransform(translationX: x, y: 0)
        Tokens.Motion.withoutAnimation {
            layer.removeAnimation(forKey: key)
            layer.setAffineTransform(to)
        }
        guard from != to else { return }
        layer.add(spring("transform", from: NSValue(caTransform3D: CATransform3DMakeAffineTransform(from)),
                         to: NSValue(caTransform3D: CATransform3DMakeAffineTransform(to)), velocity: velocity), forKey: key)
    }
}

/// Pictures of the pages a tab has left, for the page a swipe uncovers: taken as each page is left, as sharp as the
/// screen and shrunk to that off the main thread, the last few of the tab's pages only, all tabs' together held under
/// `budget`, and gone with the tab. In memory only, never on disk. Each is kept compressed, and drawn as well only for
/// the pages one swipe from the one showing, so a swipe's first frame never waits for one.
@MainActor
final class SwipeSnapshots {
    struct Entry {
        weak var item: WKBackForwardListItem?
        /// The picture drawn, ready to show.
        var image: CGImage?
        /// The picture compressed; nil for one with see-through parts, kept drawn only.
        var packed: Data?
        /// The page's own color as it was left, for its card while there's no picture.
        var color: NSColor?
        var taken: TimeInterval
        var used: TimeInterval
        /// The address it was pictured at: a page that changed its address in place is pictured again at once.
        var route: URL?
        /// Counts the pictures asked for, so one that comes back after a newer one is dropped.
        var ticket = 0
        var drawnBytes: Int { image.map { $0.bytesPerRow * $0.height } ?? 0 }
        var bytes: Int { drawnBytes + (packed?.count ?? 0) }
    }

    /// Pages kept a tab.
    static let perTab = 6
    /// All tabs' pictures together, in bytes.
    static let budget = 96 << 20
    /// The longest side of a picture, in pixels.
    nonisolated static let longestSide = 3000
    /// How soon a click or a scroll's pause pictures a page again: WebKit paints the whole page for each picture.
    static let retake: TimeInterval = 3

    private static let all = NSHashTable<SwipeSnapshots>.weakObjects()
    private(set) var entries: [ObjectIdentifier: Entry] = [:]
    /// The pages kept drawn: the one showing and those one swipe back and forward. Set by the web view.
    var nearby: () -> [WKBackForwardListItem] = { [] }
    /// Pages whose pictures are being drawn from their compressed copies.
    private var unpacking: Set<ObjectIdentifier> = []
    /// Whether its page is in a window. Set by the web view.
    var isShown: () -> Bool = { true }

    init() { Self.all.add(self) }

    #if DEBUG
    /// Pictures asked of WebKit so far.
    private(set) var debugTaken = 0
    #endif

    var bytes: Int { entries.values.reduce(0) { $0 + $1.bytes } }
    static var totalBytes: Int { all.allObjects.reduce(0) { $0 + $1.bytes } }

    /// What's kept of `item`, if anything, its picture drawn now if only its compressed copy was kept.
    func entry(for item: WKBackForwardListItem, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Entry? {
        let key = ObjectIdentifier(item)
        guard var entry = entries[key] else { return nil }
        guard entry.item === item else { entries[key] = nil; return nil }
        entry.used = now
        if entry.image == nil, let packed = entry.packed { entry.image = Self.unpack(packed) }
        entries[key] = entry
        trim()
        return entry
    }

    /// Seconds since `item` was last pictured at `route`; nil if it never was there.
    func age(of item: WKBackForwardListItem, at route: URL?, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> TimeInterval? {
        guard let kept = entries[ObjectIdentifier(item)], kept.item === item, kept.route == route else { return nil }
        return now - kept.taken
    }

    /// Pictures `shown` (the page, or Reader over it) as the page `item` it is now, at `route`, with its `color`.
    /// `cover`: what covers the page with its own picture (a PDF, Settings). `header`: the bar over the page, drawn at
    /// the picture's top. Twice within a moment for one page takes one picture; within `unlessWithin` of the last
    /// picture at the same address, none. `isHere`: asked as the picture comes, whether the page is still the one asked
    /// for; if not, it's dropped.
    func capture(_ shown: NSView, of item: WKBackForwardListItem, at route: URL? = nil, color: NSColor?, cover: NSImage? = nil,
                 header: NSImage? = nil, unlessWithin: TimeInterval? = nil, now: TimeInterval = ProcessInfo.processInfo.systemUptime,
                 isHere: (() -> Bool)? = nil) {
        let key = ObjectIdentifier(item)
        let kept = entries[key].flatMap { $0.item === item ? $0 : nil }
        // Keep the last picture of this route. A different route gets its own color, never the old picture.
        if cover == nil, let web = shown as? WKWebView, PageVideos.shared.avoidsSnapshot(in: web) {
            if kept == nil || kept?.route != route {
                entries[key] = Entry(item: item, color: color, taken: now, used: now, route: route, ticket: (kept?.ticket ?? 0) + 1)
                trim()
            }
            return
        }
        if let kept, now - kept.taken < 0.25 { return }
        if let kept, let unlessWithin, kept.route == route, now - kept.taken < unlessWithin { return }
        let ticket = (kept?.ticket ?? 0) + 1
        entries[key] = Entry(item: item, image: kept?.image, packed: kept?.packed, color: color, taken: now, used: now,
                             route: route, ticket: ticket)
        trim()
        let page = shown.bounds.size, scale = shown.window?.backingScaleFactor ?? 2
        guard let window = shown.window, page.width > 0, page.height > 0 else { return }
        if let cover {
            shrink(cover, header: nil, points: page, scale: scale, in: window, for: item, ticket: ticket)
            return
        }
        guard let web = shown as? WKWebView else { return }
        let points = CGSize(width: page.width, height: page.height + (header?.size.height ?? 0))
        let config = WKSnapshotConfiguration()
        config.afterScreenUpdates = false
        config.snapshotWidth = NSNumber(value: Double(page.width))
        #if DEBUG
        debugTaken += 1
        #endif
        web.takeSnapshot(with: config, completionHandler: SnapshotReply.later { [weak self, weak item, weak window] image in
            guard let self, let item, let image, isHere?() != false else { return }
            self.shrink(image, header: header, points: points, scale: scale, in: window, for: item, ticket: ticket)
        })
    }

    /// Draws `image` (under `header`) at `scale` pixels a point in the window's colors off the main thread, compresses
    /// it there too, then keeps it for `item`. WebKit's picture is read back and converted as it's first drawn: never
    /// on the main thread, nor as a swipe starts.
    private func shrink(_ image: NSImage, header: NSImage?, points: CGSize, scale: CGFloat, in window: NSWindow?,
                        for item: WKBackForwardListItem, ticket: Int) {
        let size = Self.pixelSize(points: points, scale: scale)
        let space = ReadyPictures.colorSpace(of: window)
        let bar = header.map { (image: Unchecked($0), share: $0.size.height / points.height) }
        let box = Unchecked(image)
        DispatchQueue.global(qos: .userInitiated).async {
            let drawn = Self.draw(box.value, under: bar.map { ($0.image.value, $0.share) }, size: size, in: space)
            let packed = drawn.flatMap(Self.pack)
            let made = Unchecked(drawn)
            DispatchQueue.main.async { [weak self, weak item] in
                MainActor.assumeIsolated {
                    guard let self, let item, let image = made.value else { return }
                    self.keep(image, packed: packed, for: item, ticket: ticket)
                }
            }
        }
    }

    /// Keeps `image` as `item`'s picture, if the page is still one of the tab's; `packed` is its compressed copy,
    /// made here when not given.
    func keep(_ image: CGImage, packed: Data? = nil, for item: WKBackForwardListItem, ticket: Int? = nil) {
        let key = ObjectIdentifier(item)
        guard var entry = entries[key] ?? (ticket == nil ? Entry(item: item, taken: 0, used: 0) : nil), entry.item === item,
              ticket == nil || ticket == entry.ticket else { return }
        let now = ProcessInfo.processInfo.systemUptime
        if ticket == nil { entry.taken = now; entry.used = now }
        entry.image = image
        entry.packed = packed ?? Self.pack(image)
        entries[key] = entry
        settle()
    }

    /// The page showing changed, or the tab came into view: the pages one swipe away are drawn, ready, from their
    /// compressed copies, off the main thread; the rest keep only those.
    func settle() {
        trim()
        for item in nearby() {
            let key = ObjectIdentifier(item)
            guard let entry = entries[key], entry.item === item, entry.image == nil, let packed = entry.packed,
                  unpacking.insert(key).inserted else { continue }
            let ticket = entry.ticket
            let box = Unchecked(packed)
            DispatchQueue.global(qos: .userInitiated).async {
                let made = Unchecked(Self.unpack(box.value))
                DispatchQueue.main.async { [weak self] in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.unpacking.remove(key)
                        guard let image = made.value, var entry = self.entries[key], entry.ticket == ticket, entry.image == nil else { return }
                        entry.image = image
                        self.entries[key] = entry
                        self.trim()
                    }
                }
            }
        }
    }

    /// The tab closed or its page went: nothing kept.
    func removeAll() { entries = [:] }

    /// Memory is short, or Zigzag has been in the background a while: pages out of sight keep only their compressed
    /// pictures, drawn again as they come into view.
    static func trimMemory() {
        for store in all.allObjects where !store.isShown() {
            for (key, entry) in store.entries where entry.image != nil && entry.packed != nil { store.entries[key]?.image = nil }
        }
    }

    /// Pages gone from the tab are dropped, then the least lately used past `perTab`; drawn copies are kept only for
    /// the pages one swipe away. Past `budget` across all tabs, other tabs give up their drawn copies first, then
    /// their least lately used pictures, then this tab its pages furthest away.
    private func trim() {
        entries = entries.filter { $0.value.item != nil }
        while entries.count > Self.perTab, let oldest = entries.min(by: { $0.value.used < $1.value.used }) { entries[oldest.key] = nil }
        let near = Set(nearby().map(ObjectIdentifier.init))
        for (key, entry) in entries where entry.image != nil && entry.packed != nil && !near.contains(key) { entries[key]?.image = nil }
        while Self.totalBytes > Self.budget {
            // Lower goes first: 0 another tab's drawn copy, 1 another tab's picture, 2 one of this tab's pages not one
            // swipe away, 3 this tab's drawn copy, 4 this tab's picture.
            var choice: (store: SwipeSnapshots, key: ObjectIdentifier, rank: Int, used: TimeInterval, drawnOnly: Bool)?
            for store in Self.all.allObjects {
                let mine = store === self
                for (key, entry) in store.entries where entry.bytes > 0 {
                    let drawnOnly = entry.image != nil && entry.packed != nil && (!mine || near.contains(key))
                    let rank = drawnOnly ? (mine ? 3 : 0) : (!mine ? 1 : near.contains(key) ? 4 : 2)
                    if choice.map({ (rank, entry.used) < ($0.rank, $0.used) }) ?? true {
                        choice = (store, key, rank, entry.used, drawnOnly)
                    }
                }
            }
            guard let choice else { break }
            choice.store.entries[choice.key]?.image = nil
            if !choice.drawnOnly { choice.store.entries[choice.key]?.packed = nil }
        }
    }

    /// `scale` pixels a point (the screen's), the longest side at most `longestSide`.
    nonisolated static func pixelSize(points: CGSize, scale: CGFloat = 1) -> (width: Int, height: Int) {
        let scale = min(scale, CGFloat(longestSide) / max(points.width, points.height, 1))
        return (max(1, Int((points.width * scale).rounded())), max(1, Int((points.height * scale).rounded())))
    }

    nonisolated static func downscale(_ image: CGImage, to size: (width: Int, height: Int)) -> CGImage? {
        if image.width == size.width, image.height == size.height { return image }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.interpolationQuality = .medium
        context.draw(image, in: CGRect(x: 0, y: 0, width: size.width, height: size.height))
        return context.makeImage()
    }

    /// `page` drawn into a bitmap `size` pixels in `space`, with `bar` (an image and the share of the height it takes)
    /// across its top. Off the main thread.
    nonisolated private static func draw(_ page: NSImage, under bar: (image: NSImage, share: CGFloat)?, size: (width: Int, height: Int),
                                         in space: CGColorSpace) -> CGImage? {
        guard let bar else { return ReadyPictures.draw(page, width: size.width, height: size.height, in: space) }
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let context = CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: info)
            ?? CGContext(data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0,
                         space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info) else { return nil }
        context.interpolationQuality = .medium
        let w = CGFloat(size.width), h = CGFloat(size.height), top = (h * bar.share).rounded()
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        page.draw(in: NSRect(x: 0, y: 0, width: w, height: h - top), from: .zero, operation: .copy, fraction: 1)
        bar.image.draw(in: NSRect(x: 0, y: h - top, width: w, height: top), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()
    }

    /// `image` compressed, at a quality a moving page shows no difference at; nil when it has see-through parts, which
    /// the format can't keep.
    nonisolated static func pack(_ image: CGImage) -> Data? {
        guard isOpaque(image) else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    /// `packed` drawn into a bitmap in the colors it was kept in, ready to show.
    nonisolated static func unpack(_ packed: Data) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(packed as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return ReadyPictures.render(image, width: nil, in: image.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!)
    }

    /// Every pixel fully opaque, read straight from the bitmap: one drawn here, alpha first in a little-endian word.
    nonisolated static func isOpaque(_ image: CGImage) -> Bool {
        if [.none, .noneSkipFirst, .noneSkipLast].contains(image.alphaInfo) { return true }
        guard image.alphaInfo == .premultipliedFirst, image.bitsPerPixel == 32, image.bitmapInfo.contains(.byteOrder32Little),
              let data = image.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { return false }
        let row = image.bytesPerRow, width = image.width
        for y in 0..<image.height {
            let line = bytes + y * row
            // In memory BGRA: alpha is the fourth byte.
            var x = 3
            while x < width * 4 { if line[x] != 255 { return false }; x += 4 }
        }
        return true
    }

    nonisolated private struct Unchecked<Value>: @unchecked Sendable {
        let value: Value
        init(_ value: Value) { self.value = value }
    }
}

/// What a swipe shows in the page's card besides the page: the page it goes to (`SwipeTarget`), the dim over whichever
/// page is underneath, and the soft shadow along the moving page's edge. Back, it lies under the page; forward, over
/// it. It never takes the pointer.
final class SwipeStageView: NSView {
    /// The page gone to: its picture, or its color with its icon and title.
    private let target = CALayer()
    private let picture = CALayer()
    /// The placeholder's icon and title: hidden while the badge carries the name, shown once the page covers the card.
    private let content = CALayer()
    private let icon = CALayer()
    private let title = CATextLayer()
    /// The placeholder title's width with the words in full.
    private var titleWidth: CGFloat = 0
    private let dim = CALayer()
    private let shade = CALayer()
    /// A hairline along the moving page's leading edge, so a white page shows its edge on a white one.
    private let edgeLine = CALayer()
    /// At the go-back point: the page gone to's icon and name on a small panel at the edge swiped from.
    private let badge = CALayer()
    private let badgeIcon = CALayer()
    private let badgeTitle = CATextLayer()
    private var info = SwipeTarget()
    private(set) var direction = 0
    /// Letting go now goes back or forward (`setArmed`).
    private(set) var armed = false
    /// The layout the fingers put everything at, before the armed cue is added.
    private var placed = SwipeSlide.Layout()
    /// The page gone to has a name or address for the badge.
    private var badgeHasName = false
    /// Where the moving edge is at the go-back point, which sizes the badge.
    private var point: CGFloat = 0

    override init(frame: NSRect) {
        super.init(frame: frame)
        let root = CALayer()
        root.masksToBounds = true
        layer = root
        wantsLayer = true
        target.masksToBounds = true
        picture.contentsGravity = .resize
        icon.contentsGravity = .resizeAspect
        title.alignmentMode = .center
        title.truncationMode = .end
        title.isWrapped = false
        [icon, title].forEach(content.addSublayer)
        [picture, content].forEach(target.addSublayer)
        shade.shadowOpacity = 1
        shade.shadowOffset = .zero
        shade.shadowRadius = Tokens.Shadow.panelRadius
        shade.addSublayer(edgeLine)
        badge.cornerRadius = SwipeSlide.badgeHeight / 2
        badge.borderWidth = Tokens.Metric.hairline
        badge.shadowOpacity = 1
        badge.shadowRadius = Tokens.Shadow.liftRadius
        badge.opacity = 0
        badgeIcon.contentsGravity = .resizeAspect
        badgeTitle.truncationMode = .end
        badgeTitle.isWrapped = false
        badgeTitle.alignmentMode = .left
        [badgeIcon, badgeTitle].forEach(badge.addSublayer)
    }

    convenience init() { self.init(frame: .zero) }

    required init?(coder: NSCoder) { fatalError() }

    /// Gone back or forward and waiting for the page itself: the picture takes clicks and scrolls, so none reaches
    /// the page that left. Otherwise it never takes the pointer.
    var holdsPointer = false

    override func hitTest(_ point: NSPoint) -> NSView? { holdsPointer && bounds.contains(convert(point, from: superview)) ? self : nil }
    override func mouseDown(with event: NSEvent) {}
    override func rightMouseDown(with event: NSEvent) {}
    override func scrollWheel(with event: NSEvent) {}

    /// Set up as a swipe going `direction` starts, showing `info`.
    func prepare(direction: Int, target info: SwipeTarget, point: CGFloat = 0) {
        self.direction = direction
        self.info = info
        self.point = point
        Tokens.Motion.withoutAnimation {
            layer?.removeAllAnimations()
            layer?.opacity = 1
            for part in [target, dim, shade, badge] {
                part.removeAllAnimations()
                part.removeFromSuperlayer()
            }
            content.removeAllAnimations()
            content.setAffineTransform(.identity)
            content.opacity = 0
            armed = false
            badge.opacity = 0
            shade.shadowRadius = Tokens.Shadow.panelRadius
            // Back, the page gone to is under the page with the dim over it; forward it comes in over the page. The
            // badge is over both.
            let order = direction < 0 ? [target, dim, shade, badge] : [dim, shade, target, badge]
            order.forEach { layer?.addSublayer($0) }
            picture.contents = info.image
            picture.isHidden = info.image == nil
            icon.isHidden = info.image != nil
            title.isHidden = info.image != nil
            refreshContent()
            layoutParts()
        }
    }

    override func layout() {
        super.layout()
        Tokens.Motion.withoutAnimation(layoutParts)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        Tokens.Motion.withoutAnimation(refreshContent)
    }

    /// Where everything goes at `layout`, at once, with the armed cue on it while armed.
    func apply(_ layout: SwipeSlide.Layout) {
        placed = layout
        Tokens.Motion.withoutAnimation {
            for part in [target, shade, dim] {
                part.removeAnimation(forKey: "swipe.settle")
                part.removeAnimation(forKey: "swipe.dim")
            }
            showCue()
        }
    }

    /// Everything as the fingers put it with the cue on while `armed`, set each step, so crossing the line any number
    /// of times shows the same thing each time. The cue's own animations only add the way there on top.
    private func showCue() {
        let shown = cued(placed, armed: armed)
        target.setAffineTransform(CGAffineTransform(translationX: Tokens.Motion.reduceMotion ? 0 : shown.target, y: 0))
        shade.setAffineTransform(CGAffineTransform(translationX: shown.shade, y: 0))
        dim.opacity = Tokens.Motion.reduceMotion ? 0 : Float(shown.dim)
        shade.shadowRadius = armed ? Tokens.Shadow.panelRadius / 2 : Tokens.Shadow.panelRadius
        badge.opacity = armed ? 1 : 0
        placeBadge()
        content.removeAnimation(forKey: "swipe.settle")
        placeContent(for: placed, fits: true)
    }

    /// `layout` with the armed cue on it: going back, the page gone to lifts its dim and settles a few points nearer
    /// its place. Going forward it's already under the fingers, so only the shadow and the badge say so.
    private func cued(_ layout: SwipeSlide.Layout, armed: Bool) -> SwipeSlide.Layout {
        guard armed, direction < 0, !Tokens.Motion.reduceMotion else { return layout }
        var cued = layout
        cued.target = layout.target + min(SwipeSlide.detent, max(0, -layout.target))
        cued.dim = 0
        return cued
    }

    /// Counts the cue's moves, so each adds its own on top of any still under way instead of cutting it off.
    private var cueMoves = 0

    /// The fingers crossed the point where letting go goes (`on`), or came back under it: the cue comes or goes at
    /// that moment, with the haptic. The page gone to brightens and settles with a small detent, the moving edge's
    /// shadow firms up, and its icon and name show in the part uncovered. Reduce Motion: it all only fades. Crossing
    /// again before that's done carries on from what shows, never a jump.
    func setArmed(_ on: Bool, animated: Bool = true) {
        guard on != armed else { return }
        let before = cued(placed, armed: armed), after = cued(placed, armed: on)
        let reduced = Tokens.Motion.reduceMotion
        // What shows now, mid-way through the last crossing's change if it's still under way.
        let faded = layer?.presentation()?.opacity ?? layer?.opacity ?? 1
        let badgeShown = badge.presentation()?.opacity ?? badge.opacity
        let radius = shade.presentation()?.shadowRadius ?? shade.shadowRadius
        armed = on
        Tokens.Motion.withoutAnimation {
            if reduced { layer?.opacity = on ? 1 : Float(fadedShown) }
            showCue()
        }
        guard animated else { return }
        cueMoves += 1
        add(badge, "opacity", from: badgeShown)
        if reduced {
            if let layer { add(layer, "opacity", from: faded) }
            return
        }
        // Added on top of where the fingers keep moving everything, so the cue never holds them back, and on top of the
        // last crossing's, so what shows goes on from where it is.
        if before.target != after.target {
            let detent = CASpringAnimation(perceptualDuration: SwipeSlide.cue * Tokens.Motion.debugSlowdown, bounce: SwipeSlide.detentBounce)
            detent.keyPath = "transform.translation.x"
            detent.isAdditive = true
            detent.fromValue = before.target - after.target
            detent.toValue = 0
            detent.duration = detent.settlingDuration
            target.add(detent, forKey: "swipe.arm.\(cueMoves)")
        }
        if before.dim != after.dim { add(dim, "opacity", from: Float(before.dim - after.dim), additive: true, key: "swipe.arm.\(cueMoves)") }
        add(shade, "shadowRadius", from: radius)
    }

    /// Gone back or forward, or let go: the cue goes with the slide, the badge fading.
    func endCue() {
        guard armed else { return }
        armed = false
        let from = badge.presentation()?.opacity ?? badge.opacity
        Tokens.Motion.withoutAnimation {
            badge.opacity = 0
            shade.shadowRadius = Tokens.Shadow.panelRadius
        }
        add(badge, "opacity", from: from)
    }

    private func add(_ layer: CALayer, _ keyPath: String, from: Any, additive: Bool = false, key: String? = nil) {
        let change = CABasicAnimation(keyPath: keyPath)
        change.fromValue = from
        if additive { change.toValue = Float(0); change.isAdditive = true }
        change.duration = SwipeSlide.cue * Tokens.Motion.debugSlowdown
        change.timingFunction = Tokens.Motion.easeOut
        layer.add(change, forKey: key ?? "swipe.arm.\(keyPath)")
    }

    /// The badge at the edge swiped from, the middle of the page's height, one size for the whole swipe: as wide as
    /// the part uncovered at the go-back point allows, up to `badgeWidth`, the icon alone where a name won't fit.
    private func placeBadge() {
        let margin = Tokens.Space.x3, h = SwipeSlide.badgeHeight, iconOnly = h
        let room = floor(min(point > 0 ? point : bounds.width, bounds.width) - 2 * margin)
        let w = badgeHasName ? min(SwipeSlide.badgeWidth, room) : iconOnly
        badge.isHidden = room < iconOnly
        let shownWidth = w < iconOnly + SwipeSlide.badgeTextMin ? iconOnly : w
        badge.bounds = CGRect(x: 0, y: 0, width: shownWidth, height: h)
        let x = direction < 0 ? margin + shownWidth / 2 : bounds.width - margin - shownWidth / 2
        badge.position = CGPoint(x: round(x), y: round(bounds.height / 2))
        let inset = (h - SwipeSlide.badgeIcon) / 2
        badgeIcon.frame = CGRect(x: shownWidth == iconOnly ? inset : Tokens.Space.x3, y: inset, width: SwipeSlide.badgeIcon, height: SwipeSlide.badgeIcon)
        let textX = badgeIcon.frame.maxX + Tokens.Space.x2
        badgeTitle.isHidden = shownWidth == iconOnly
        let font = Tokens.Font.body(.medium), lineHeight = ceil(font.boundingRectForFont.height)
        // Centered by its caps: the text layer draws its first baseline one ascender below its top.
        let scale = window?.backingScaleFactor ?? 2
        let y = ((h / 2 - font.capHeight / 2 + font.ascender - lineHeight) * scale).rounded() / scale
        badgeTitle.frame = CGRect(x: textX, y: y, width: max(0, shownWidth - textX - Tokens.Space.x3), height: lineHeight)
    }

    /// Springs everything to `layout` at `velocity` (`SwipeSlide.velocity`).
    func animate(to layout: SwipeSlide.Layout, velocity: CGFloat) {
        SwipeSlide.move(target, to: layout.target, velocity: velocity)
        SwipeSlide.move(shade, to: layout.shade, velocity: velocity)
        placeContent(for: layout, fits: false)
        SwipeSlide.move(content, to: contentShift(layout), velocity: velocity)
        let from = dim.presentation()?.opacity ?? dim.opacity
        Tokens.Motion.withoutAnimation {
            dim.removeAnimation(forKey: "swipe.dim")
            dim.opacity = Float(layout.dim)
        }
        guard from != Float(layout.dim) else { return }
        dim.add(SwipeSlide.spring("opacity", from: from, to: Float(layout.dim), velocity: velocity), forKey: "swipe.dim")
    }

    /// Finishing a swipe that goes: everything eased to `layout` in exactly `SwipeSlide.finish`.
    func ease(to layout: SwipeSlide.Layout, timing: CAMediaTimingFunction) {
        revealName(over: SwipeSlide.finish, timing: timing)
        SwipeSlide.ease(target, to: layout.target, timing: timing)
        SwipeSlide.ease(shade, to: layout.shade, timing: timing)
        placeContent(for: layout, fits: false)
        SwipeSlide.ease(content, to: contentShift(layout), timing: timing)
        let from = dim.presentation()?.opacity ?? dim.opacity
        Tokens.Motion.withoutAnimation {
            dim.removeAnimation(forKey: "swipe.dim")
            dim.opacity = Float(layout.dim)
        }
        guard from != Float(layout.dim) else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = Float(layout.dim)
        fade.duration = SwipeSlide.finish * Tokens.Motion.debugSlowdown
        fade.timingFunction = timing
        dim.add(fade, forKey: "swipe.dim")
    }

    /// Gone back or forward: the placeholder's icon and title come as the badge goes, over `duration`.
    func revealName(over duration: TimeInterval = Tokens.Motion.crossfade, timing: CAMediaTimingFunction = Tokens.Motion.easeOut) {
        let from = content.presentation()?.opacity ?? content.opacity
        Tokens.Motion.withoutAnimation { content.opacity = 1 }
        guard from != 1 else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = Float(1)
        fade.duration = duration * Tokens.Motion.debugSlowdown
        fade.timingFunction = timing
        content.add(fade, forKey: "swipe.name")
    }

    /// Reduce Motion: the page gone to only fades in over the page, `shown` of the way, and fully while armed.
    func fadeIn(_ shown: CGFloat) {
        fadedShown = min(max(shown, 0), 1)
        Tokens.Motion.withoutAnimation {
            dim.opacity = 0
            shade.isHidden = true
            target.setAffineTransform(.identity)
            layer?.removeAnimation(forKey: "swipe.fade")
            layer?.opacity = armed ? 1 : Float(fadedShown)
            placeBadge()
            placeContent(for: placed, fits: true)
        }
    }
    private var fadedShown: CGFloat = 0

    /// Fades the whole stage to `opacity`, after `delay`, then runs `done`.
    func fade(to opacity: Float, delay: TimeInterval = 0, done: (@MainActor () -> Void)? = nil) {
        guard let layer else { done?(); return }
        let from = layer.presentation()?.opacity ?? layer.opacity
        CATransaction.begin()
        CATransaction.setCompletionBlock { MainActor.assumeIsolated { done?() } }
        Tokens.Motion.withoutAnimation {
            layer.removeAnimation(forKey: "swipe.fade")
            layer.opacity = opacity
        }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = from
        fade.toValue = opacity
        fade.duration = Tokens.Motion.crossfade * Tokens.Motion.debugSlowdown
        fade.beginTime = CACurrentMediaTime() + delay
        fade.fillMode = .backwards
        fade.timingFunction = Tokens.Motion.easeOut
        layer.add(fade, forKey: "swipe.fade")
        CATransaction.commit()
    }

    /// The page gone to fully shown, nothing dimmed or shadowed: what shows as it fades into the page itself.
    func showTargetAlone() {
        Tokens.Motion.withoutAnimation {
            [target, shade, dim, badge, content].forEach { $0.removeAllAnimations() }
            target.setAffineTransform(.identity)
            content.setAffineTransform(.identity)
            content.opacity = 1
            shade.isHidden = true
            dim.opacity = 0
            badge.opacity = 0
            armed = false
        }
    }

    private func layoutParts() {
        let size = bounds.size
        for part in [target, dim, shade, content] {
            part.bounds = CGRect(origin: .zero, size: size)
            part.position = CGPoint(x: size.width / 2, y: size.height / 2)
        }
        shade.shadowPath = CGPath(rect: CGRect(origin: .zero, size: size), transform: nil)
        // Just outside the moving page, so the page never covers it.
        edgeLine.frame = CGRect(x: -Tokens.Metric.hairline, y: 0, width: Tokens.Metric.hairline, height: size.height)
        shade.isHidden = Tokens.Motion.reduceMotion
        // The picture fills the width from the top, as the page did; a window made taller since shows its color below.
        if let image = info.image, image.width > 0 {
            let height = size.width * CGFloat(image.height) / CGFloat(image.width)
            picture.frame = CGRect(x: 0, y: size.height - height, width: size.width, height: height)
        }
        let side = Self.iconSide, gap = Tokens.Space.x3
        let titleHeight = ceil(Tokens.Font.voice(Self.titleSize).boundingRectForFont.height)
        let block = side + gap + titleHeight
        let top = round(size.height / 2 + block / 2)
        icon.frame = CGRect(x: round(size.width / 2 - side / 2), y: round(top - side), width: side, height: side)
        title.frame = CGRect(x: 0, y: round(top - block), width: 0, height: titleHeight)
        placeBadge()
        placeContent(for: placed, fits: true)
    }

    /// The part `layout` uncovers, across the stage: left of the page going back, the next page going forward, all
    /// of it under Reduce Motion.
    private func uncovered(_ layout: SwipeSlide.Layout) -> ClosedRange<CGFloat> {
        let width = bounds.width
        if Tokens.Motion.reduceMotion { return 0...width }
        if direction < 0 { return 0...min(width, max(0, layout.page)) }
        return min(width, max(0, layout.target))...width
    }

    /// How far the placeholder's icon and title move from the page gone to's middle to the middle of the part uncovered.
    private func contentShift(_ layout: SwipeSlide.Layout) -> CGFloat {
        let part = uncovered(layout)
        let target = Tokens.Motion.reduceMotion ? 0 : layout.target
        return round((part.lowerBound + part.upperBound) / 2 - target - bounds.width / 2)
    }

    /// The placeholder at `layout`: moved there unless it's animated there, and its title as wide as its words and the
    /// part uncovered allow. `fits` false (sliding on by itself): the title only ever widens, so it's never cut mid-slide.
    private func placeContent(for layout: SwipeSlide.Layout, fits: Bool) {
        let part = uncovered(layout)
        let room = max(0, min(part.upperBound - part.lowerBound - 2 * Tokens.Space.x6, 520))
        let width = fits ? min(titleWidth, room) : max(title.bounds.width, min(titleWidth, room))
        Tokens.Motion.withoutAnimation {
            if title.bounds.width != width {
                title.frame = CGRect(x: round((bounds.width - width) / 2), y: title.frame.minY, width: width, height: title.frame.height)
            }
            if fits { content.setAffineTransform(CGAffineTransform(translationX: contentShift(layout), y: 0)) }
        }
    }

    static let titleSize: CGFloat = 20
    static let iconSide: CGFloat = 32

    private func refreshContent() {
        let ground = info.color ?? Tokens.Color.cardBackground
        target.backgroundColor = cgColor(ground)
        dim.backgroundColor = cgColor(Tokens.Color.scrim)
        shade.shadowColor = cgColor(Tokens.Color.panelShadow)
        edgeLine.backgroundColor = cgColor(Tokens.Color.cardEdge)
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        title.contentsScale = scale
        icon.contentsScale = scale
        refreshBadge(scale: scale)
        guard info.image == nil else { return }
        // Its words in the page's own light or dark, whatever the window's.
        var resolved = ground
        effectiveAppearance.performAsCurrentDrawingAppearance { resolved = NSColor(cgColor: ground.cgColor) ?? ground }
        let appearance = NSAppearance(named: DarkPages.isDark(resolved) ? .darkAqua : .aqua) ?? effectiveAppearance
        var ink = NSColor.labelColor, quiet = NSColor.secondaryLabelColor
        appearance.performAsCurrentDrawingAppearance {
            ink = NSColor(cgColor: Tokens.Color.textPrimary.cgColor) ?? ink
            quiet = NSColor(cgColor: Tokens.Color.textSecondary.cgColor) ?? quiet
        }
        let words = info.title.isEmpty ? (info.url?.host() ?? "") : info.title
        let text = Tokens.Font.voiceText(words, size: Self.titleSize, color: ink)
        setText(title, text)
        titleWidth = ceil(text.size().width) + 2
        let globe = Tokens.Symbol.image("globe", size: 24).withSymbolConfiguration(.init(paletteColors: [quiet]))
        icon.contents = Self.legible(info.icon, ink: Tokens.Color.textPrimary, in: appearance) ?? globe
        placeContent(for: placed, fits: true)
    }

    /// A one-color icon (GitHub's, X's) in the surface's own ink, as the sidebar draws it, so a black one reads on dark.
    private static func legible(_ icon: NSImage?, ink: NSColor, in appearance: NSAppearance) -> NSImage? {
        guard let icon, FaviconView.isMonochrome(icon) else { return icon }
        return FaviconView.inked(icon, ink, appearance: appearance)
    }

    /// `text` in `layer`, with the layer's own font set to the text's: the "…" of a name too long to fit is drawn in
    /// the layer's font (36 points by default), taller than the line, and with it nothing showed at all.
    private func setText(_ layer: CATextLayer, _ text: NSAttributedString) {
        if text.length > 0, let font = text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont {
            layer.font = font
            layer.fontSize = font.pointSize
        }
        // The "…" of a cut name is drawn in the layer's own color, white by default.
        if text.length > 0, let color = text.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor {
            layer.foregroundColor = color.cgColor
        }
        layer.string = text
    }

    /// The badge on the panel's own surface with its hairline and soft lift, in the window's light or dark.
    private func refreshBadge(scale: CGFloat) {
        badge.backgroundColor = cgColor(Brand.Theme.for(self).panel)
        badge.borderColor = cgColor(Tokens.Color.panelEdge)
        badge.shadowColor = cgColor(Tokens.Color.liftShadow)
        badge.shadowOffset = CGSize(width: 0, height: -Tokens.Shadow.liftDrop)
        badgeTitle.contentsScale = scale
        badgeIcon.contentsScale = scale
        let words = info.title.isEmpty ? (info.url?.host() ?? "") : info.title
        var ink = NSColor.labelColor, quiet = NSColor.secondaryLabelColor
        effectiveAppearance.performAsCurrentDrawingAppearance {
            ink = NSColor(cgColor: Tokens.Color.textPrimary.cgColor) ?? ink
            quiet = NSColor(cgColor: Tokens.Color.textSecondary.cgColor) ?? quiet
        }
        let text = NSAttributedString(string: words, attributes: [.font: Tokens.Font.body(.medium), .foregroundColor: ink])
        setText(badgeTitle, text)
        badgeHasName = !words.isEmpty
        badgeIcon.contents = Self.legible(info.icon, ink: Tokens.Color.textPrimary, in: effectiveAppearance)
            ?? Tokens.Symbol.image("globe", size: SwipeSlide.badgeIcon).withSymbolConfiguration(.init(paletteColors: [quiet]))
    }

    #if DEBUG
    var debugTargetX: CGFloat { target.affineTransform().tx }
    /// What shows on screen now, animations included: the stage's and badge's opacity, the page gone to's offset, the dim
    /// and the shadow's radius.
    var debugPresented: (stage: Float, badge: Float, targetX: CGFloat, dim: Float, shadow: CGFloat) {
        func shown(_ layer: CALayer) -> CALayer { layer.presentation() ?? layer }
        return ((layer.map(shown)?.opacity ?? 0), shown(badge).opacity, shown(target).affineTransform().tx, shown(dim).opacity, shown(shade).shadowRadius)
    }
    var debugBadge: (opacity: Float, hidden: Bool, frame: CGRect, title: String) {
        (badge.opacity, badge.isHidden, badge.frame, (badgeTitle.string as? NSAttributedString)?.string ?? "")
    }
    var debugShadowRadius: CGFloat { shade.shadowRadius }
    var debugShadeX: CGFloat { shade.affineTransform().tx }
    /// The moving edge's hairline, in the stage's terms, and its color.
    var debugEdgeLine: (frame: CGRect, color: CGColor?) {
        (edgeLine.frame.offsetBy(dx: shade.affineTransform().tx, dy: 0), edgeLine.backgroundColor)
    }
    var debugDim: Float { dim.opacity }
    var debugShowsPicture: Bool { !picture.isHidden && picture.contents != nil }
    /// The picture of the page gone to, as shown.
    var debugPicture: CGImage? { picture.isHidden ? nil : picture.contents.map { $0 as! CGImage } }
    /// Pixels with ink in the badge's name and the placeholder's title as drawn now: 0 when nothing shows.
    var debugBadgeTitleInk: Int { Self.ink(of: badgeTitle) }
    var debugTitleInk: Int { Self.ink(of: title) }
    /// Pixels with ink in the last 12 points of the badge's name, where a cut name's "…" is.
    var debugBadgeTitleTailInk: Int { Self.ink(of: badgeTitle, from: badgeTitle.bounds.width - 12) }
    private static func ink(of layer: CATextLayer, from: CGFloat = 0) -> Int {
        let w = Int(layer.bounds.width * 2), h = Int(layer.bounds.height * 2), start = max(0, Int(from * 2))
        guard w > 0, h > 0, let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data?.bindMemory(to: UInt8.self, capacity: w * h * 4) else { return 0 }
        context.scaleBy(x: 2, y: 2)
        layer.render(in: context)
        return (0..<(w * h)).filter { $0 % w >= start && data[$0 * 4 + 3] > 40 }.count
    }
    /// Where the middle of the badge name's ink sits, in points up from the badge's bottom; nil when nothing is drawn.
    var debugBadgeInkMiddle: CGFloat? {
        let w = Int(badgeTitle.bounds.width * 2), h = Int(badgeTitle.bounds.height * 2)
        guard w > 0, h > 0, let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data?.bindMemory(to: UInt8.self, capacity: w * h * 4) else { return nil }
        context.scaleBy(x: 2, y: 2)
        badgeTitle.render(in: context)
        let rows = (0..<h).filter { row in (0..<w).contains { data[(row * w + $0) * 4 + 3] > 128 } }
        guard let top = rows.first, let bottom = rows.last else { return nil }
        // Rows run down from the top of the drawing.
        return badgeTitle.frame.minY + badgeTitle.bounds.height - CGFloat(top + bottom + 1) / 4
    }
    var debugTitle: String { (title.string as? NSAttributedString)?.string ?? "" }
    /// The placeholder's icon and title as drawn now across the stage, and the part uncovered then (from the moving
    /// edge's shadow).
    var debugPlaceholder: (icon: CGRect, title: CGRect, uncovered: ClosedRange<CGFloat>) {
        func shown(_ layer: CALayer) -> CALayer { layer.presentation() ?? layer }
        let x = shown(target).affineTransform().tx + shown(content).affineTransform().tx
        let edge = shown(shade).affineTransform().tx, width = bounds.width
        let part = Tokens.Motion.reduceMotion ? 0...width : direction < 0 ? 0...min(width, max(0, edge)) : min(width, max(0, edge))...width
        return (icon.frame.offsetBy(dx: x, dy: 0), title.frame.offsetBy(dx: x, dy: 0), part)
    }
    var debugHasIcon: Bool { !icon.isHidden && icon.contents != nil }
    /// How much of the placeholder's icon and title shows now, 0 to 1.
    var debugPlaceholderShown: Float { (content.presentation() ?? content).opacity }
    /// The badge's frame as drawn now.
    var debugBadgeShown: CGRect { (badge.presentation() ?? badge).frame }
    /// The icons as drawn on the placeholder and the badge.
    var debugIcons: (placeholder: NSImage?, badge: NSImage?) { (icon.contents as? NSImage, badgeIcon.contents as? NSImage) }
    var debugGround: CGColor? { target.backgroundColor }
    var debugShadow: (radius: CGFloat, color: CGColor?, opacity: Float, path: CGRect?) {
        (shade.shadowRadius, shade.shadowColor, shade.shadowOpacity, shade.shadowPath?.boundingBox)
    }
    /// The page gone to lies under the dim and the shadow (back), not over them (forward).
    var debugTargetUnder: Bool { layer?.sublayers?.first === target }
    #endif
}
