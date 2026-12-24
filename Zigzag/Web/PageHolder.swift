import AppKit
import WebKit

/// A page's own parent, holding the web view and nothing else. WebKit docks the Web Inspector beside the page, in
/// the page's parent and as large as it. A tab keeps its own (`Tab.pageHolder`) and whatever shows the tab borrows
/// it, so the inspector goes where its page goes.
final class PageHolder: NSView {
    /// The page it holds.
    private(set) weak var page: WKWebView?
    private var pageObserver: NSObjectProtocol?
    private var lastDocked = NSSize.zero
    /// The page's full screen, watched so the page is settled back in here once WebKit is done with it.
    private var fullScreenWatch: NSKeyValueObservation?
    /// The room what's docked beside the page takes changed: whoever sizes the holder for the page's sake hears.
    var onDockedRoomChange: (() -> Void)?

    /// The room what's docked beside the page (the Web Inspector) takes of the holder: its width at a side, its
    /// height at the bottom. WebKit lays the two out in the holder and keeps the inspector's own size whatever the
    /// holder's is, so a holder made a page's size plus this leaves the page exactly that size. None with nothing
    /// docked.
    var dockedRoom: NSSize {
        guard let page, subviews.contains(where: { $0 !== page && $0 !== expandButton && $0 !== coverView && !$0.isHidden }) else { return .zero }
        return NSSize(width: max(0, bounds.width - page.frame.width), height: max(0, bounds.height - page.frame.height))
    }

    isolated deinit {
        if let pageObserver { NotificationCenter.default.removeObserver(pageObserver) }
    }

    /// A holder the size of the page, with the page in it.
    convenience init(holding webView: WKWebView) {
        self.init(frame: webView.frame)
        hold(webView)
    }

    /// Takes the page in, filling the holder.
    func hold(_ webView: WKWebView) {
        guard webView.superview !== self else { return }
        webView.frame = bounds
        webView.autoresizingMask = [.width, .height]
        addSubview(webView)
        page = webView
        if TouchGestures.isAvailable, pageSwipe == nil { addTouchGestures() }
        if let pageObserver { NotificationCenter.default.removeObserver(pageObserver) }
        // WebKit moves the page as the inspector docks, leaves or is dragged wider: said once the room really changed.
        // WebKit takes the page to a window of its own for an element's full screen, and puts it back here after.
        fullScreenWatch = webView.observe(\.fullscreenState) { [weak self] page, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self, page === self.page, page.fullscreenState == .notInFullscreen else { return }
                    self.settlePage(relayout: true)
                }
            }
        }
        webView.postsFrameChangedNotifications = true
        pageObserver = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: webView, queue: .main) { [weak self, weak webView] _ in
            MainActor.assumeIsolated {
                // A cover fits only the size it was put up at.
                if let self, let cover = self.coverView, let page = webView, cover.frame != page.frame {
                    // A picture waiting for a page not shown yet stays through a change of height (the bar above
                    // the page coming or going), kept at its own size from the top.
                    if self.waitsForPage, let picture = cover as? PagePictureView, cover.frame.width == page.frame.width {
                        picture.keepsHeight(cover.frame.height, ground: (page as? BrowserWebView)?.owner?.restingPageColor)
                        cover.frame = page.frame
                    } else {
                        self.uncover()
                    }
                } else if let self, self.covering == .surface, self.coverView == nil, let tab = (webView as? BrowserWebView)?.owner {
                    // Come in at another size and placed now (a split's panes): its picture may fit after all.
                    self.pictureOverSurface(for: tab)
                }
                self?.noteDockedRoom()
            }
        }
    }

    /// Says the docked room changed, if it did.
    private func noteDockedRoom() {
        guard dockedRoom != lastDocked else { return }
        lastDocked = dockedRoom
        onDockedRoomChange?()
    }

    /// The inspector comes into the holder after WebKit has made room for it, with no move of the page to say so:
    /// looked at again as it comes in. (Its leaving moves the page, which says it.)
    override func didAddSubview(_ subview: NSView) {
        super.didAddSubview(subview)
        // Only WebKit puts the page back in here (`hold` adds it before it's the page): its full screen is ending.
        if subview === page { settlePage(relayout: false); return }
        if subview === coverView { return }
        noteDockedRoom()
    }

    /// The page back from its full screen (#204). WebKit puts it back at the frame it kept for it, which is only
    /// right if nothing moved meanwhile, and lays the page out for it only as it finishes: a page that went full
    /// screen by itself could be left laid out for the screen, with a band along its top and running past the card's
    /// edge, until the window was resized. So the page is kept within its holder (filling it unless the Web Inspector
    /// is docked beside it), the card lays out again, and once WebKit is done (`relayout`) the page is given its size
    /// afresh, as resizing the window would.
    func settlePage(relayout: Bool) {
        guard let page, page.superview === self else { return }
        if !bounds.contains(page.frame) || page.frame.isEmpty { page.frame = bounds }
        page.autoresizingMask = [.width, .height]
        superview?.needsLayout = true
        guard relayout else { return }
        let size = page.frame.size
        guard size.width > 1, size.height > 1 else { return }
        page.setFrameSize(NSSize(width: size.width, height: size.height - 1))
        page.setFrameSize(size)
    }

    // MARK: Touch

    /// Two fingers sideways go back or forward; one is the page's own.
    private(set) var pageSwipe: TouchSwipeRecognizer?
    /// Two fingers pinched in on the page at its usual size open Show All Tabs when Settings allows it; the page still
    /// zooms as before.
    private(set) var overviewPinch: TouchPinchRecognizer?
    /// The fingers on the page decided on back or forward.
    private var swiping = false
    private var pinchStartZoom: CGFloat = 1
    private var pinchFired = false

    private func addTouchGestures() {
        let swipe = TouchSwipeRecognizer { [weak self] swipe in self?.pageSwipeChanged(swipe) }
        swipe.maxFingers = 2
        swipe.landed = { [weak self] swipe in self?.fingersLanded(swipe) }
        swipe.ruledOut = { [weak self] swipe in self?.swipeRuledOut(swipe) ?? true }
        swipe.waits = { [weak self] swipe in self?.swipeWaits(swipe) ?? false }
        swipe.decides = { [weak self] swipe in self?.swipeDecides(swipe) ?? false }
        swipe.notes = { [weak self] _, line in
            let seen = TouchLog.recognizers(from: self?.page)
            TouchLog.note("page swipe \(line) seen by \(seen)")
            if line.hasPrefix("ended by another") { TouchReport.note("the swipe was ended by another recognizer: \(seen)") }
        }
        // WebKit's touch scrolling takes one or two fingers from their first point of movement and gives its own
        // recognizers precedence: it waits until the swipe has decided.
        swipe.touchOnly.outranks = { [weak self] other in self?.isPageScrolling(other) ?? false }
        // And it runs alongside every recognizer WebKit puts on the page and the window's own touch pan, rather than
        // being shut out by them: WebKit's mouse and pointer tracking begin as the first finger lands, and AppKit then
        // stopped giving the swipe the fingers, so a second finger landing a moment later was never seen (#581).
        swipe.touchOnly.simultaneousWith = { [weak self] other in (self?.isOnPage(other) ?? false) || Self.isWindowsOwn(other) }
        swipe.saw = { TouchReport.swipeSaw($0) }
        addGestureRecognizer(swipe)
        pageSwipe = swipe

        let pinch = TouchPinchRecognizer { [weak self] pinch in self?.pinchChanged(pinch) }
        addGestureRecognizer(pinch)
        overviewPinch = pinch
        // Report a Problem: what each gesture on the page was made of.
        let watch = TouchReportWatch()
        watch.watched = { [weak self] in self?.reportedRecognizers() ?? [] }
        addGestureRecognizer(watch)
        reportWatch = watch
    }

    private(set) var reportWatch: TouchReportWatch?

    /// Whether fingers going `dx` this way may go back or forward: the Mac's touch setting, Zigzag's and the page's
    /// history allow it.
    func takesBackForward(dx: CGFloat) -> Bool {
        (page as? BrowserWebView)?.swipeNavigator.takesTouchSwipe(dx > 0 ? -1 : 1) == true
    }

    /// WebKit's pan on the page, which turns fingers into scrolling and sends it straight to the page, never
    /// through `scrollWheel`: on the web view or anything in it, whatever WebKit calls its class.
    func isPageScrolling(_ recognizer: NSGestureRecognizer) -> Bool {
        guard let page, let view = recognizer.view, view === page || view.isDescendant(of: page) else { return false }
        if recognizer is NSPanGestureRecognizer { return true }
        let name = String(describing: type(of: recognizer))
        return name.contains("Pan") || name.contains("Scroll")
    }

    /// A recognizer on the web view or anything in it: WebKit's.
    func isOnPage(_ recognizer: NSGestureRecognizer) -> Bool {
        guard let page, let view = recognizer.view else { return false }
        return view === page || view.isDescendant(of: page)
    }

    /// A recognizer of the window frame's own (AppKit's touch pan on the title bar and frame).
    static func isWindowsOwn(_ recognizer: NSGestureRecognizer) -> Bool {
        guard let view = recognizer.view, let frame = view.window?.contentView?.superview else { return false }
        return view === frame
    }

    /// The touch recognizers the report follows: on the page and in it, and on every view around it.
    func reportedRecognizers() -> [NSGestureRecognizer] {
        var found: [NSGestureRecognizer] = []
        func inside(_ view: NSView) {
            found += view.gestureRecognizers.filter { $0.allowedTouchTypes.contains(.direct) }
            view.subviews.forEach(inside)
        }
        if let page { inside(page) }
        for view in sequence(first: self as NSView, next: { $0.superview }) {
            found += view.gestureRecognizers.filter { $0.allowedTouchTypes.contains(.direct) }
        }
        return found
    }

    /// Fingers decided on back or forward: whatever WebKit got under way with them meanwhile (its scrolling, the mouse
    /// it makes of a finger, which would select text) is called off.
    func cancelPageScrolling() {
        guard let page else { return }
        var all: [NSGestureRecognizer] = []
        func inside(_ view: NSView) {
            all += view.gestureRecognizers
            view.subviews.forEach(inside)
        }
        inside(page)
        for recognizer in all where recognizer.state == .began || recognizer.state == .changed {
            TouchReport.note("called off \(TouchReport.name(of: recognizer))")
            recognizer.isEnabled = false
            recognizer.isEnabled = true
        }
    }

    /// Why fingers can't go back or forward here at all, for the report; nil when they can one way or the other.
    private func refusal() -> String? {
        guard let page = page as? BrowserWebView else { return "no page" }
        if takesBackForward(dx: 1) || takesBackForward(dx: -1) { return nil }
        return page.swipeNavigator.touchSwipeRefusal() ?? "nowhere to go back or forward"
    }

    private func fingersLanded(_ swipe: TouchSwipeRecognizer) {
        guard let page = page as? BrowserWebView else { return }
        let canGo = takesBackForward(dx: 1) || takesBackForward(dx: -1)
        TouchLog.note("landed fingers=\(swipe.fingers) canGo=\(canGo) seen by \(TouchLog.recognizers(from: page))")
        if canGo { page.swipeNavigator.touchLanded(at: page.convert(swipe.start, from: self)) }
    }

    func swipeRuledOut(_ swipe: TouchSwipeRecognizer) -> Bool {
        let moved = hypot(swipe.translation.x, swipe.translation.y), since = swipe.eventAt - swipe.landedAt
        let sideways = TouchSwipe.startsSideways(swipe.translation)
        let out = TouchSwipe.ruledOutOnPage(fingers: swipe.fingers, spread: swipe.spread, moved: moved, sinceLanding: since,
                                            canGoEitherWay: takesBackForward(dx: 1) || takesBackForward(dx: -1), sideways: sideways)
        if out {
            let lone = TouchSwipe.isLoneFinger(fingers: swipe.fingers, moved: moved, sinceLanding: since, sideways: sideways)
            TouchLog.note("ruled out\(lone ? " (one finger)" : "") fingers=\(swipe.fingers) spread=\(Int(swipe.spread)) "
                          + "moved=\(Self.describe(swipe.translation)) after=\(Int(since * 1000))ms")
            let why: String
            if let refused = refusal() {
                why = refused
            } else if swipe.fingers > 2 {
                why = "more than two fingers"
            } else if lone {
                why = moved >= TouchSwipe.loneFingerMove && !sideways ? "one finger moved \(Int(moved)) pt up or down"
                    : "one finger, no second within \(Int(TouchSwipe.loneFingerWait * 1000)) ms"
            } else {
                why = "a pinch (spread \(Int(swipe.spread)) pt)"
            }
            TouchReport.decided("scroll: \(why)")
        }
        return out
    }

    /// Sideways and taken so far, with the page yet to say whether it keeps the spot: asked again on the next move.
    func swipeWaits(_ swipe: TouchSwipeRecognizer) -> Bool {
        // One finger on its way sideways: its partner may still land (`TouchSwipe.isLoneFinger`).
        if swipe.fingers == 1, TouchSwipe.startsSideways(swipe.translation) { return true }
        // Two down: their way is told from where both were, once they've gone far enough together.
        if swipe.fingers == 2, hypot(swipe.pairTranslation.x, swipe.pairTranslation.y) < TouchSwipe.decision { return true }
        guard TouchSwipe.goesBackOrForward(fingers: swipe.fingers, translation: Self.way(swipe), spread: swipe.spread),
              let navigator = (page as? BrowserWebView)?.swipeNavigator else { return false }
        let waits = navigator.touchPageLeaves(Self.way(swipe).x > 0 ? -1 : 1) == nil
        if waits { TouchLog.note("waiting for the page") }
        return waits
    }

    func swipeDecides(_ swipe: TouchSwipeRecognizer) -> Bool {
        let way = Self.way(swipe)
        let wanted = way.x > 0 ? -1 : 1
        let shape = TouchSwipe.goesBackOrForward(fingers: swipe.fingers, translation: way, spread: swipe.spread)
        let open = shape && takesBackForward(dx: way.x)
        let room = (page as? BrowserWebView)?.swipeNavigator.touchRoom
        let leaves = open ? (page as? BrowserWebView)?.swipeNavigator.touchPageLeaves(wanted) ?? false : false
        TouchLog.note("decided \(leaves ? (wanted < 0 ? "back" : "forward") : "page") fingers=\(swipe.fingers) moved=\(Self.describe(way)) "
                      + "angle=\(TouchSwipe.degreesOffLevel(way)) spread=\(Int(swipe.spread)) shape=\(shape) open=\(open) room=\(String(describing: room)) "
                      + "seen by \(TouchLog.recognizers(from: page))")
        TouchReport.decided(Self.reason(leaves: leaves, wanted: wanted, fingers: swipe.fingers, way: way, spread: swipe.spread,
                                        shape: shape, open: open, room: room))
        return leaves
    }

    /// Which way the fingers go: two from where both were once the second landed, one from where it landed.
    static func way(_ swipe: TouchSwipeRecognizer) -> NSPoint { swipe.fingers == 2 ? swipe.pairTranslation : swipe.translation }

    /// The report's words for a decision on fingers going `way`.
    static func reason(leaves: Bool, wanted: Int, fingers: Int, way: NSPoint, spread: CGFloat, shape: Bool, open: Bool,
                                   room: SwipeDecision.TouchRoom?) -> String {
        let angle = TouchSwipe.degreesOffLevel(way)
        if leaves { return "\(wanted < 0 ? "back" : "forward"): \(fingers) fingers \(angle)° off level" }
        if fingers != 2 { return "scroll: \(fingers) finger\(fingers == 1 ? "" : "s")" }
        if !shape {
            if abs(spread) >= abs(way.x) / 2 { return "scroll: a pinch (spread \(Int(spread)) pt)" }
            return "scroll: \(angle)° off level, steeper than 50°"
        }
        if !open { return "scroll: nothing \(wanted < 0 ? "back" : "forward")" }
        guard let room else { return "scroll: the page hasn't said" }
        if room.frame { return "scroll: over a frame" }
        if room.pansItself { return "scroll: the page pans sideways itself" }
        return "scroll: the page scrolls that way there"
    }

    private static func describe(_ point: NSPoint) -> String { "\(Int(point.x)),\(Int(point.y))" }

    private func pageSwipeChanged(_ swipe: TouchSwipeRecognizer) {
        let x = swipe.translation.x
        switch swipe.state {
        case .began:
            cancelPageScrolling()
            touchSwipeBegan(dx: x)
        case .changed:
            touchSwipeMoved(dx: x)
        case .ended:
            touchSwipeEnded(cancelled: false)
        case .cancelled, .failed:
            touchSwipeEnded(cancelled: true)
        default:
            break
        }
    }

    /// The fingers decided, `dx` points sideways so far (positive to the right): the arrow comes, as for two fingers
    /// on the trackpad.
    func touchSwipeBegan(dx: CGFloat) {
        guard let swipe = (page as? BrowserWebView)?.swipeNavigator else { return }
        swiping = true
        swipe.touchBegan(direction: dx > 0 ? -1 : 1)
        swipe.touchMoved(dx: dx, at: ProcessInfo.processInfo.systemUptime)
    }

    /// The fingers are `dx` points sideways from where they landed.
    func touchSwipeMoved(dx: CGFloat) {
        guard swiping else { return }
        (page as? BrowserWebView)?.swipeNavigator.touchMoved(dx: dx, at: ProcessInfo.processInfo.systemUptime)
    }

    /// Lifted, or called off.
    func touchSwipeEnded(cancelled: Bool) {
        guard swiping else { return }
        swiping = false
        (page as? BrowserWebView)?.swipeNavigator.touchEnded(at: ProcessInfo.processInfo.systemUptime, cancelled: cancelled)
    }

    private func pinchChanged(_ pinch: TouchPinchRecognizer) {
        switch pinch.state {
        case .began:
            pinchFired = false
            TouchReport.decided("pinch")
            touchPinchBegan()
        case .changed:
            touchPinchChanged(magnification: pinch.magnification)
        case .ended, .cancelled, .failed:
            (page as? BrowserWebView)?.pinchEnded()
        default: break
        }
    }

    /// A pinch on the touch screen began: the page may capture it by cancelling its gesture events.
    func touchPinchBegan() {
        pinchStartZoom = page?.magnification ?? 1
        pinchFired = false
        guard TouchPinch.showsAllTabs, let page = page as? BrowserWebView else { return }
        page.pinchBegan(time: ProcessInfo.processInfo.systemUptime)
    }

    /// The pinch has magnified by `magnification` from where it began: Show All Tabs once it has gone far enough in
    /// and the page doesn't capture the gesture itself.
    func touchPinchChanged(magnification: CGFloat, time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard !pinchFired, TouchPinch.showsAllTabs,
              TouchPinch.opensOverview(magnification: magnification, startZoom: pinchStartZoom) else { return }
        pinchFired = true
        if let page = page as? BrowserWebView {
            page.pinchReachedOverview(at: time)
        } else {
            touchPinchedIn()
        }
    }

    /// Pinched in far enough: Show All Tabs, in a browser window.
    func touchPinchedIn() {
        guard let controller = window?.windowController as? BrowserWindowController, !controller.desk.isVisible else { return }
        controller.desk.show()
    }

    // MARK: Into real full screen

    /// On a page-filled video, The Page or The Whole Screen, a top-corner button that sends it to WebKit's own full
    /// screen (#257, #462). Shows on pointer movement and hides after a moment, like player controls.
    var showsExpand = false {
        didSet {
            guard showsExpand != oldValue else { return }
            if showsExpand { revealExpand() } else { removeExpand() }
        }
    }
    var onExpand: (() -> Void)?
    private var expandButton: IconButton?
    private var expandIdle: DispatchWorkItem?
    private var expandTracking: NSTrackingArea?
    private static let expandSide: CGFloat = 32
    /// How far down from the top the window's chrome covers the page (the bar down over it in The Whole Screen): the
    /// button goes that much lower, so it stays in reach under the bar rather than under its buttons.
    var coveredTop: CGFloat = 0 {
        didSet {
            guard coveredTop != oldValue, let button = expandButton else { return }
            let curve = Tokens.Motion.Role.present
            Tokens.Motion.glide(button, to: expandFrame, duration: curve.duration(entering: coveredTop > oldValue), timing: Tokens.Motion.easeOut)
        }
    }
    private static let expandIdleHide: TimeInterval = 2.5

    private func revealExpand() {
        let button = expandButton ?? makeExpandButton()
        placeExpand()
        Tokens.Motion.animate(Tokens.Motion.change, evenFromKeyboard: true) { button.animator().alphaValue = 1 }
        expandIdle?.cancel()
        let idle = DispatchWorkItem { [weak self] in
            guard let self, let button = self.expandButton, !button.isHovered else { return }
            Tokens.Motion.animate(Tokens.Motion.leaving, evenFromKeyboard: true) { button.animator().alphaValue = 0 }
        }
        expandIdle = idle
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.expandIdleHide, execute: idle)
    }

    private func makeExpandButton() -> IconButton {
        let tip = String(localized: "Enter Full Screen", comment: "Tooltip of the button over a video that fills the page: puts it in the screen's own full screen.")
        let button = MiniPlayerView.overlayButton("arrow.up.left.and.arrow.down.right", side: Self.expandSide, glyph: 15, tip: tip)
        button.alphaValue = 0
        button.onClick = { [weak self] _ in
            guard let self, !self.touchSwallow.takes() else { return }
            self.onExpand?()
        }
        addSubview(button)
        expandButton = button
        if TouchGestures.isAvailable, touchWatch == nil {
            let watch = TouchWatch()
            watch.onDown = { [weak self] point in self?.touchDown(at: point) }
            watch.onTap = { [weak self] point in self?.touchTapped(at: point) }
            addGestureRecognizer(watch)
            touchWatch = watch
        }
        let tracking = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(tracking)
        expandTracking = tracking
        return button
    }

    private func removeExpand() {
        expandIdle?.cancel()
        expandButton?.removeFromSuperview()
        expandButton = nil
        if let expandTracking { removeTrackingArea(expandTracking) }
        expandTracking = nil
    }

    private func placeExpand() {
        guard let button = expandButton else { return }
        button.frame = expandFrame
        // Keep it on top.
        if subviews.last !== button { addSubview(button, positioned: .above, relativeTo: nil) }
    }

    /// The button's place: in the page's top corner, under whatever covers the page's top.
    var expandFrame: NSRect {
        let inset = Tokens.Space.x3, top = coveredTop + inset
        return NSRect(x: bounds.maxX - inset - Self.expandSide, y: isFlipped ? top : bounds.maxY - top - Self.expandSide,
                      width: Self.expandSide, height: Self.expandSide)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        if showsExpand { revealExpand() }
    }

    private var touchWatch: TouchWatch?
    /// The click from a tap on the faded-out button: the tap only shows it.
    private var touchSwallow = TouchSwallow()

    func touchDown(at windowPoint: NSPoint) {
        guard showsExpand, let button = expandButton, button.alphaValue < 0.5,
              button.frame.contains(convert(windowPoint, from: nil)) else { return }
        touchSwallow.arm()
    }

    /// A tap on the page brings the button back, as moving the pointer does.
    func touchTapped(at windowPoint: NSPoint) {
        touchSwallow.disarm()
        if showsExpand { revealExpand() }
    }

    override func layout() {
        super.layout()
        placeExpand()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { uncover() }
    }

    // MARK: A tab switch's picture

    /// What stands in for a page as it comes into a window: its last picture, or its plain color; or, for a page not
    /// shown yet (`Tab.pageShows`), nothing over it, its card showing in its place.
    enum Cover: Equatable { case picture, plain, surface }

    /// Why a page came in with no picture over it: some wait for the page as before (`waits`), the rest get its color.
    enum Decline: String, CaseIterable {
        case notItsPage, alreadyInAWindow, noWindow, noPrivateCall, fullScreen, inspectorDocked, ownSize, noProcess
        case drawsItself, reader, pdf, sound, miniPlayer
        case neverDrawn, noPicture, pictureInFlight, otherAppearance, shownSince, addressChanged, tooOld, otherSize

        /// Whether the page comes as before, waited for until it has drawn.
        var waits: Bool {
            switch self {
            case .neverDrawn, .noPicture, .pictureInFlight, .otherAppearance, .shownSince, .addressChanged, .tooOld, .otherSize: false
            default: true
            }
        }
    }

    /// The view over the page until WebKit has drawn it again after a tab switch.
    private(set) var coverView: NSView?
    /// What `coverView` shows.
    private(set) var covering: Cover?
    /// The page's last picture, while it's what covers the page.
    var picture: NSView? { covering == .picture ? coverView : nil }
    private var pictureTurn = 0
    /// The cover stays until the page has drawn something: WebKit's white would show under it before.
    private var waitsForPaint = false
    /// The picture stands in for a page not shown yet: it stays until the page shows (`Tab.pageShows`).
    private var waitsForPage = false
    /// Longest a picture stands in for a page not shown yet, if it never draws or stops.
    static let unshownPictureLimit: TimeInterval = 15
    /// Longest a cover stays if WebKit never says the page has drawn.
    static let pictureLimit: TimeInterval = 1
    /// Longest since a picture was taken for it to stand in for its page.
    static let pictureAge: TimeInterval = 86_400
    /// The widest a tab's picture is taken, in points (`Tab.captureSnapshot`).
    static let pictureWidth: CGFloat = 1280
    private static let skipWait = NSSelectorFromString("_doAfterNextPresentationUpdateWithoutWaitingForPainting:")
    private static let afterDrawn = NSSelectorFromString("_doAfterNextPresentationUpdate:")

    #if DEBUG
    /// A plain cover's color.
    var debugCoverColor: CGColor? { covering == .plain ? coverView?.layer?.sublayers?.first?.backgroundColor : nil }
    /// How many pixels across the picture standing in is.
    var debugPicturePixels: Int { (coverView as? PagePictureView)?.debugPixelsWide ?? 0 }
    /// How often each reason kept a picture from standing in, and the last one (nil: a picture did).
    nonisolated(unsafe) static var debugDeclines: [Decline: Int] = [:]
    nonisolated(unsafe) static var debugLastDecline: Decline?
    #endif

    /// Covers the page with its fitting picture, else its plain color, and has WebKit skip its wait to draw on
    /// entering `window`; nil leaves it as before.
    func cover(for tab: Tab?, in window: NSWindow?) -> Cover? {
        uncover()
        let decline = Self.decline(for: tab, holder: self, in: window)
        #if DEBUG
        Self.debugLastDecline = decline
        if let decline { Self.debugDeclines[decline, default: 0] += 1 }
        #endif
        if let tab, !tab.pageShows, let page, let window, decline != .notItsPage, decline != .alreadyInAWindow { return coverUnshown(tab, page: page, in: window) }
        guard let page, let window, decline?.waits != true else { return nil }
        // What WebKit itself paints under the page, when the page gave no color of its own.
        let own = tab?.pageColor.flatMap { $0.alphaComponent > 0.01 ? $0.withAlphaComponent(1) : nil }
        // A page whose color isn't known yet comes on a dark window's own ground, not WebKit's white.
        let unknown = tab?.pageColorIsUnknown == true && window.effectiveAppearance.isDark
        let color = unknown ? Tokens.Color.cardBackground : own ?? page.underPageBackgroundColor ?? Tokens.Color.cardBackground
        waitsForPaint = unknown
        let view: PagePictureView
        if decline == nil, let image = tab?.readySnapshot {
            view = PagePictureView(image: image, scale: window.backingScaleFactor)
        } else {
            // In the window's light or dark, which the cover isn't in yet.
            var plain = color.cgColor
            window.effectiveAppearance.performAsCurrentDrawingAppearance { plain = color.cgColor }
            view = PagePictureView(color: plain)
        }
        view.frame = page.frame
        coverView = view
        covering = decline == nil ? .picture : .plain
        addSubview(view, positioned: .above, relativeTo: page)
        pictureTurn += 1
        let skipped: @convention(block) () -> Void = {}
        page.perform(Self.skipWait, with: skipped)
        return covering
    }

    /// A page not shown yet (woken, restored, opened, reloaded after it stopped): its last picture of that address
    /// stands in until it shows, else nothing does and its card is there without it (#1029).
    private func coverUnshown(_ tab: Tab, page: WKWebView, in window: NSWindow) -> Cover {
        let decline = Self.unshownDecline(for: tab, holder: self, in: window)
        #if DEBUG
        Self.debugLastDecline = decline
        if let decline { Self.debugDeclines[decline, default: 0] += 1 }
        #endif
        if page.responds(to: Self.skipWait), (WebKitPrivateAPI.webProcessIdentifier(of: page) ?? 0) != 0 {
            let skipped: @convention(block) () -> Void = {}
            page.perform(Self.skipWait, with: skipped)
        }
        guard decline == nil, let image = tab.wakePicture else {
            covering = .surface
            return .surface
        }
        let view = PagePictureView(image: image, scale: window.backingScaleFactor)
        view.frame = page.frame
        coverView = view
        covering = .picture
        waitsForPage = true
        addSubview(view, positioned: .above, relativeTo: page)
        pictureTurn += 1
        sharpen(view, of: tab, page: page.frame.size, in: window)
        return .picture
    }

    /// A page wider than its picture is kept: its full-size copy takes the picture's place as soon as it's decoded.
    private func sharpen(_ view: PagePictureView, of tab: Tab, page: CGSize, in window: NSWindow) {
        guard page.width > Self.pictureWidth else { return }
        let scale = window.backingScaleFactor
        tab.wakeSharpPicture(in: window) { [weak self, weak view] image in
            guard let self, let view, self.coverView === view,
                  abs(CGFloat(image.width) - page.width * scale) < 1.5, abs(CGFloat(image.height) - page.height * scale) < 1.5 else { return }
            view.show(image)
        }
    }

    /// The page on screen stopped and loads again: its last picture stands in for it, as for a woken page.
    func coverStopped(_ tab: Tab) {
        guard let page, let window, !tab.pageShows else { return }
        uncover()
        if coverUnshown(tab, page: page, in: window) == .picture { uncoverWhenDrawn() }
        tab.standInChanged()
    }

    /// Only its card is in the page's place, and its last picture fits it now: the picture stands in.
    private func pictureOverSurface(for tab: Tab) {
        guard let window, !tab.pageShows, Self.unshownDecline(for: tab, holder: self, in: window) == nil else { return }
        coverStopped(tab)
    }

    /// Why a page not shown yet gets no picture over it; nil when its last one fits.
    private static func unshownDecline(for tab: Tab, holder: PageHolder, in window: NSWindow) -> Decline? {
        guard let page = holder.page else { return .notItsPage }
        if page.fullscreenState != .notInFullscreen { return .fullScreen }
        if holder.dockedRoom != .zero { return .inspectorDocked }
        if PageCardView.canScale(page), WebKitPrivateAPI.viewScale(of: page) ?? 1 != 1 { return .ownSize }
        if tab.drawsItself { return .drawsItself }
        if tab.isInMiniPlayer { return .miniPlayer }
        guard let image = tab.wakePicture, let pictured = tab.wakePictured else { return .noPicture }
        // Not in the window yet: light or dark as the window will make it, unless it has a look of its own.
        if Tab.pictureIsStale(takenDark: pictured.dark, dark: page.appearance?.isDark ?? window.effectiveAppearance.isDark) { return .otherAppearance }
        guard let takenAt = pictured.url, Tab.picture(of: takenAt, isOf: tab.url) else { return .addressChanged }
        let fits = pictureFits(pixels: CGSize(width: image.width, height: image.height), scale: window.backingScaleFactor,
                               page: page.frame.size, takenAt: takenAt, shownAt: tab.url, age: 0)
        return fits ? nil : .otherSize
    }

    /// The page shows, or stopped with nothing on its way: a picture standing in for it until then goes.
    func endStandIn() {
        if covering == .surface { covering = nil }
        guard waitsForPage else { return }
        waitsForPage = false
        uncover()
    }

    /// Why `tab`'s picture can't stand in for its page as `holder` goes into `window`; nil when it can.
    private static func decline(for tab: Tab?, holder: PageHolder, in window: NSWindow?) -> Decline? {
        guard let tab, let page = holder.page as? BrowserWebView, page.owner === tab, page.superview === holder else { return .notItsPage }
        guard holder.window == nil, page.window == nil else { return .alreadyInAWindow }
        guard let window else { return .noWindow }
        guard page.responds(to: skipWait), page.responds(to: afterDrawn) else { return .noPrivateCall }
        if page.fullscreenState != .notInFullscreen { return .fullScreen }
        if holder.dockedRoom != .zero { return .inspectorDocked }
        if PageCardView.canScale(page), WebKitPrivateAPI.viewScale(of: page) ?? 1 != 1 { return .ownSize }
        if (WebKitPrivateAPI.webProcessIdentifier(of: page) ?? 0) == 0 { return .noProcess }
        if tab.drawsItself { return .drawsItself }
        if tab.readerWebView != nil { return .reader }
        if page.isPDF { return .pdf }
        if tab.isPlayingAudio { return .sound }
        if tab.isInMiniPlayer { return .miniPlayer }
        if !tab.hasDrawnPage { return .neverDrawn }
        guard let image = tab.readySnapshot else { return tab.isTakingPicture ? .pictureInFlight : .noPicture }
        guard let pictured = tab.pictured else { return tab.isTakingPicture ? .pictureInFlight : .noPicture }
        if tab.snapshotIsStale(windowDark: window.effectiveAppearance.isDark) { return .otherAppearance }
        let age = Date().timeIntervalSince(pictured.at)
        guard age >= 0, age < pictureAge else { return .tooOld }
        if pictured.at <= (page.cameIntoWindow ?? .distantPast) { return .shownSince }
        // The page it holds, not one on its way.
        guard let takenAt = pictured.url, let held = WebKitPrivateAPI.committedURL(of: page), takenAt == held else { return .addressChanged }
        let fits = pictureFits(pixels: CGSize(width: image.width, height: image.height), scale: window.backingScaleFactor,
                               page: page.frame.size, takenAt: takenAt, shownAt: held, age: age)
        return fits ? nil : .otherSize
    }

    /// Takes the cover away once WebKit has put the page on screen, or after `pictureLimit`.
    func uncoverWhenDrawn() {
        guard let page, coverView != nil else { return }
        let turn = pictureTurn
        if waitsForPage {
            // Gone as the page shows (`endStandIn`), or at the latest after the longer limit.
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.unshownPictureLimit) { [weak self] in
                guard let self, self.pictureTurn == turn else { return }
                self.endStandIn()
            }
            return
        }
        let drawn = { [weak self] in
            guard let self, self.pictureTurn == turn else { return }
            self.uncover()
        }
        let presented: @convention(block) () -> Void = { MainActor.assumeIsolated { drawn() } }
        whenPainted(turn: turn) { [weak page] in page?.perform(Self.afterDrawn, with: presented) }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pictureLimit) { drawn() }
    }

    /// Runs `then` at once, or for a cover that waits for the page's first paint, once it has painted; never after the cover of `turn` went.
    private func whenPainted(turn: Int, _ then: @escaping () -> Void) {
        guard pictureTurn == turn else { return }
        guard waitsForPaint, (page as? BrowserWebView)?.owner?.hasDrawnPage == false else { then(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60) { [weak self] in self?.whenPainted(turn: turn, then) }
    }

    /// Takes the cover away: the page shows as it is.
    func uncover() {
        guard let coverView else {
            covering = nil
            return
        }
        let stoodIn = waitsForPage
        waitsForPage = false
        pictureTurn += 1
        self.coverView = nil
        covering = nil
        coverView.removeFromSuperview()
        if stoodIn { (page as? BrowserWebView)?.owner?.standInChanged() }
    }

    /// Whether a picture is the page as it shows: of the same address, recent, and its exact size at `scale`, or
    /// that size brought down to `pictureWidth` for a wider page.
    nonisolated static func pictureFits(pixels: CGSize, scale: CGFloat, page: CGSize, takenAt: URL?, shownAt: URL?, age: TimeInterval) -> Bool {
        guard let takenAt, takenAt == shownAt, age >= 0, age < pictureAge, page.width > 0, page.height > 0 else { return false }
        if page.width > pictureWidth {
            let height = page.height * pictureWidth / page.width
            return abs(pixels.width - pictureWidth * scale) < 0.5 && abs(pixels.height - height * scale) < 1.5
        }
        return abs(pixels.width - page.width * scale) < 0.5 && abs(pixels.height - page.height * scale) < 0.5
    }
}

/// A page's picture or plain color standing in for it: the pointer and VoiceOver go through to the page under it.
private final class PagePictureView: NSView {
    private let picture = CALayer()

    init(image: CGImage, scale: CGFloat) {
        super.init(frame: .zero)
        wantsLayer = true
        picture.contents = image
        picture.contentsScale = scale
        picture.contentsGravity = .resize
        setUp()
    }

    /// A plain cover in the page's color.
    init(color: CGColor) {
        super.init(frame: .zero)
        wantsLayer = true
        picture.backgroundColor = color
        setUp()
    }

    private func setUp() {
        picture.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer?.addSublayer(picture)
        autoresizingMask = [.width, .height]
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// `image`, the same picture sharper, in its place.
    func show(_ image: CGImage) { Tokens.Motion.withoutAnimation { picture.contents = image } }
    #if DEBUG
    var debugPixelsWide: Int { picture.contents.map { ($0 as! CGImage).width } ?? 0 }
    #endif

    /// The picture's own height, kept from the top as the view grows or shrinks; nil fills the view.
    private var keptHeight: CGFloat?

    /// Keeps the picture `height` tall from the top, on `ground` below it, rather than stretched.
    func keepsHeight(_ height: CGFloat, ground: NSColor?) {
        if keptHeight == nil { keptHeight = height }
        var color = (ground ?? Tokens.Color.cardBackground).cgColor
        effectiveAppearance.performAsCurrentDrawingAppearance { color = (ground ?? Tokens.Color.cardBackground).cgColor }
        Tokens.Motion.withoutAnimation {
            layer?.backgroundColor = color
            layer?.masksToBounds = true
        }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        Tokens.Motion.withoutAnimation {
            if let keptHeight {
                picture.frame = NSRect(x: 0, y: bounds.maxY - keptHeight, width: bounds.width, height: keptHeight)
            } else {
                picture.frame = bounds
            }
        }
    }
}
