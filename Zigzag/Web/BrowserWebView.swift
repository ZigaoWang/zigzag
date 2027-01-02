import AppKit
import WebKit

/// Our WKWebView. Only adds what the browser frame needs: context menu tweaks and swipes.
final class BrowserWebView: WKWebView, PageUndo {
    weak var owner: Tab?

    // Dropping the address back onto its page must not reload it and discard a draft.
    private func isOwnAddress(_ sender: NSDraggingInfo) -> Bool {
        guard sender.draggingSource is AddressDrop, let current = owner?.url ?? url else { return false }
        return sender.draggingPasteboard.string(forType: .URL) == current.absoluteString
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        isOwnAddress(sender) ? [] : super.draggingEntered(sender)
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        isOwnAddress(sender) ? [] : super.draggingUpdated(sender)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        !isOwnAddress(sender) && super.performDragOperation(sender)
    }

    let typingUndo = WindowUndoManager()
    override var undoManager: UndoManager? { typingUndo }
    override func viewWillMove(toWindow newWindow: NSWindow?) {
        typingUndo.keepingSteps { super.viewWillMove(toWindow: newWindow) }
    }
    @objc func undo(_ sender: Any?) { takeUndoStep(redo: false) }
    @objc func redo(_ sender: Any?) { takeUndoStep(redo: true) }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        offersUndo(item) ?? super.validateUserInterfaceItem(item)
    }

    weak var linkPopup: LinkPreviewHost?

    /// A Look Up inside any preview navigates its live tab. An ordinary Mini still hosts a first popover.
    func linkPreview(for url: URL, anchor: NSRect) -> LinkPreviewAction? {
        guard allowsLinkPreview, let owner, owner.webView === self, let window, linkPopup == nil,
              let cleanup = WebKitPrivateAPI.linkPreviewCleanup(in: self) else { return nil }
        let style = LinkPreviewPresentation.selected()
        guard style != .off else { return nil }
        let browser = WindowManager.shared.controller(for: window)
        let mini = MiniWindowController.showing(window)
        let mode: LinkPreviewPresentation
        if let mini {
            guard mini.tab === owner, !mini.isLeavingDock else { return nil }
            mode = .popover
        } else {
            guard browser?.inPageMini.canPreview(from: owner) == true else { return nil }
            mode = style
        }
        let source = self.url
        return LinkPreviewAction(clearIndicator: cleanup) { [weak self, weak owner, weak browser, weak mini, weak window] in
            guard let self, let owner, let window, self.window === window, self.url == source,
                  self.owner === owner, owner.webView === self, self.linkPopup == nil else { return }
            if let mini {
                guard mini.window === window, mini.tab === owner, !mini.isLeavingDock else { return }
            } else {
                guard browser?.window === window, browser?.inPageMini.canPreview(from: owner) == true else { return }
            }
            self.runOwnScript("window.zigzagLinkPreviewOpened?.()")
            if mini?.previewActivation != nil {
                owner.load(url, by: .page)
                return
            }
            switch mode {
            case .popover:
                let host = LinkPreviewHost(page: self, anchor: anchor)
                MiniWindowController.openLinkPopup(url, from: owner, in: browser ?? mini?.source, host: host)
            case .inPageMini:
                browser?.inPageMini.openPreview(url, from: owner)
            case .standaloneMini:
                guard let browser else { return }
                let preview = MiniWindowController.open(fromPage: url, configuration: nil, opener: owner, in: browser)
                preview.previewActivation = mode.activation()
            case .off: break
            }
        }
    }

    /// Where the page's right-click menu last opened, in this view.
    private var menuPoint: NSPoint?
    /// The user scrolled the page: a section following an element stops moving the page under them (#784).
    var onUserScroll: (() -> Void)?
    private lazy var swipe = SwipeNavigator(webView: self)
    /// Pictures of the pages this one has left, for the page a swipe uncovers.
    private(set) lazy var snapshots: SwipeSnapshots = {
        let snapshots = SwipeSnapshots()
        snapshots.nearby = { [weak self] in
            guard let list = self?.backForwardList else { return [] }
            return [list.backItem, list.currentItem, list.forwardItem].compactMap { $0 }
        }
        snapshots.isShown = { [weak self] in self?.window != nil }
        return snapshots
    }()

    /// A swipe over something covering the page (the PDF viewer) goes back or forward like one over the page,
    /// unless it can still scroll that way (`room`).
    func handleSwipe(_ event: NSEvent, room: (left: Bool, right: Bool)) -> Bool { swipe.handle(event, room: room) }

    /// The trackpad pinch under way.
    private var pinch: TouchPinch.Trackpad?
    /// The page captured the gesture for the pinch under way by cancelling Safari's gesture event (`PinchAnswers`).
    private var pinchCanceled = false
    /// When the last gesture cancellation was heard from the page, in wall-clock milliseconds.
    private var pageCanceledPinchAt: Double?
    /// The pinch under way, for matching a page's cancellation to it.
    private var pinchActive = false
    private var pinchBeganWallAt: Double = 0
    /// When the pinch under way went far enough in for Show All Tabs, and whether that has been settled.
    private var pinchReachedAt: TimeInterval?
    private var pinchOverviewSettled = false
    private var pinchChecks: [DispatchWorkItem] = []

    /// Whether the page captured the pinch under way: it cancelled Safari's gesture event and keeps the pinch itself.
    /// A page that only declares `touch-action` without cancelling the gesture hasn't captured it.
    var pageTakesPinch: Bool { pinchCanceled }

    /// Pinched in on the trackpad at the page's usual size: Show All Tabs, as a pinch on a touch screen does, when
    /// Settings allows it and the page doesn't capture the pinch itself. The page zooms as before either way.
    override func magnify(with event: NSEvent) {
        super.magnify(with: event)
        magnified(by: event.magnification, phase: event.phase)
    }

    /// A trackpad pinch step: `step` the event's magnification and `phase` its phase. Driven directly by tests,
    /// since AppKit's magnify events can't be made.
    func magnified(by step: CGFloat, phase: NSEvent.Phase,
                   time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard TouchPinch.showsAllTabs else {
            pinch = nil
            pinchEnded()
            return
        }
        if phase.contains(.began) || pinch == nil {
            pinch = TouchPinch.Trackpad(startZoom: magnification)
            pinchBegan(time: time)
        }
        if pinch?.add(step) == true { pinchReachedOverview(at: time) }
        if phase.contains(.ended) || phase.contains(.cancelled) {
            pinch = nil
            pinchEnded()
        }
    }

    /// A pinch began: clear the last pinch's answers and remember when it began so its cancellation can be matched.
    func pinchBegan(time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        pinchChecks.forEach { $0.cancel() }
        pinchChecks.removeAll()
        pinchActive = true
        pinchBeganWallAt = Date().timeIntervalSince1970 * 1000
        if let canceled = pageCanceledPinchAt, abs(pinchBeganWallAt - canceled) <= TouchPinch.cancelSlop * 1000 {
            pinchCanceled = true
        } else {
            pinchCanceled = false
        }
        pinchReachedAt = nil
        pinchOverviewSettled = false
    }

    /// The pinch under way went far enough in to show all tabs: wait for a page that captures the gesture to cancel
    /// it, then open if it leaves pinch to the browser.
    func pinchReachedOverview(at time: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        guard TouchPinch.showsAllTabs, pinchReachedAt == nil else { return }
        pinchReachedAt = time
        schedulePinchCheck(after: TouchPinch.pageWait)
        checkPinchOverview(at: time)
    }

    /// The pinch under way is over (`PageHolder` or a trackpad pinch's end): a cancellation from before it belongs to
    /// the old gesture.
    func pinchEnded() {
        pinchActive = false
    }

    /// The page captured the gesture for a pinch at `wallClock` (milliseconds, `PinchAnswers`): it cancelled Safari's
    /// gesture event and keeps the pinch itself.
    func pageCanceledPinch(at wallClock: Double) {
        pageCanceledPinchAt = wallClock
        if (pinchActive || pinchReachedAt != nil), wallClock >= pinchBeganWallAt - TouchPinch.cancelSlop * 1000 {
            pinchCanceled = true
        }
        checkPinchOverview(at: ProcessInfo.processInfo.systemUptime)
    }

    private func schedulePinchCheck(after delay: TimeInterval) {
        let check = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.checkPinchOverview(at: ProcessInfo.processInfo.systemUptime)
            }
        }
        pinchChecks.append(check)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: check)
    }

    private func checkPinchOverview(at time: TimeInterval) {
        guard let reached = pinchReachedAt, !pinchOverviewSettled, TouchPinch.showsAllTabs else { return }
        let takes = pageTakesPinch
        guard TouchPinch.pageLeaves(takes, waited: time - reached) else {
            // The page captured the gesture: nothing more to wait for.
            if takes {
                pinchOverviewSettled = true
                pinchChecks.forEach { $0.cancel() }
                pinchChecks.removeAll()
            }
            return
        }
        pinchOverviewSettled = true
        pinchChecks.forEach { $0.cancel() }
        pinchChecks.removeAll()
        guard let controller = window?.windowController as? BrowserWindowController, !controller.desk.isVisible else { return }
        controller.desk.show()
    }

    /// Back and forward by a finger in from the page's edge (`PageHolder`).
    var swipeNavigator: SwipeNavigator { swipe }

    /// The page, in some frame, kept a sideways scroll from `at` (wall-clock ms) for itself, or left it (SwipeAnswers).
    func pageAnsweredSwipe(kept: Bool, at: Double) { swipe.pageAnswered(kept: kept, at: at) }

    /// Covered by the PDF viewer or Settings: typing (arrows, space, ⌘F's text) goes to that instead.
    override func becomeFirstResponder() -> Bool {
        let cover: NSView? = owner?.pdfViewer.flatMap { $0.superview != nil ? $0.pdfView : nil }
            ?? owner?.quickLookViewer.flatMap { $0.superview != nil ? $0.preview ?? $0 : nil }
            ?? owner?.settingsView.flatMap { $0.superview != nil ? $0 : nil }
        if let cover {
            // Only if the page still has the keyboard by then: a click elsewhere in between keeps it there.
            DispatchQueue.main.async { [weak self, weak cover] in
                guard let self, let cover, cover.window != nil, let window = self.window, window.firstResponder === self else { return }
                window.makeFirstResponder(cover)
            }
        }
        return super.becomeFirstResponder()
    }

    #if DEBUG
    /// Debug commands that click into a page from a test copy in the background, where the first click would
    /// otherwise only bring the window forward.
    nonisolated(unsafe) static var takesFirstMouse = false
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { Self.takesFirstMouse || super.acceptsFirstMouse(for: event) }
    /// Holds a swipe partway (`SwipeNavigator.debugHold`).
    func debugHoldSwipe(direction: Int, progress: CGFloat?) { swipe.debugHold(direction: direction, progress: progress) }
    #endif

    /// When it last came into a window: a picture taken before then may not show it as it is now.
    private(set) var cameIntoWindow: Date?
    /// It has been in a window for someone to see, whatever it has loaded since: not only held out of sight to be
    /// pictured (`Tab.holdOutOfSight`).
    var hasBeenShown = false

    override func viewDidMoveToWindow() {
        let start = ContinuousClock.now
        if window != nil { cameIntoWindow = Date(); hasBeenShown = true }
        if window != nil { SwitchSteps.time("page into window") { super.viewDidMoveToWindow() } } else { super.viewDidMoveToWindow() }
        // WebKit holds the main thread until a page coming back into a window has drawn, up to a quarter second.
        if window != nil {
            let elapsed = ContinuousClock.now - start
            Self.markPageWait(elapsed)
            #if DEBUG
            Self.debugLastMoveIn = elapsed
            #endif
        }
        // Its tab went to the back mid-swipe: the swipe can't finish here any more.
        if window == nil { linkPopup?.dismiss(pageGone: true); swipe.leftWindow() }
        // In sight again: the pages one swipe away are drawn ready.
        if window != nil { snapshots.settle() }
        SharedQuestion.pageMoved()
        holdsFocusRequests((window as? BrowserWindow)?.fieldHasKeys == true)
    }

    /// While on, the page's own requests for the keyboard are passed over; Zigzag can still give it the keyboard.
    func holdsFocusRequests(_ on: Bool) {
        let suppress = NSSelectorFromString("_setShouldSuppressFirstResponderChanges:")
        guard responds(to: suppress) else { return }
        typealias Suppress = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(method(for: suppress), to: Suppress.self)(self, suppress, on)
    }

    #if DEBUG
    /// How long the last move into a window took, WebKit's wait included.
    nonisolated(unsafe) static var debugLastMoveIn: Duration = .zero
    #endif

    /// A move into a window this long is noted for the stall report (`Freezes.mark`).
    static let longWait: Duration = .milliseconds(10)

    static func markPageWait(_ elapsed: Duration) {
        if elapsed >= longWait { Freezes.mark("waiting on page") }
    }

    /// Edit › Select All (⌘A) on the History page selects every row, as in Safari, rather than the page's text. The
    /// menu takes ⌘A before the page sees it, so it's handed on here; with something typed in the page's search
    /// field, that text is what's selected, as usual.
    override func selectAll(_ sender: Any?) {
        // After a click in the sidebar, ⌘A picks its tabs (#302).
        if (window as? BrowserWindow)?.selectAllInSidebar() == true { return }
        // A PDF from the web is in WebKit's own viewer, which takes Select All only once its plugin has the page's
        // focus, as a click in it gives: a PDF just opened has none, and ⌘A selected nothing (#219).
        if isPDF, owner?.pdfViewer == nil {
            Self.focusPDF(in: self) { [weak self] in self?.superSelectAll(sender) }
            return
        }
        guard HistoryPage.isHistory(url) || BookmarksPage.isBookmarks(url) else { super.selectAll(sender); return }
        evaluateJavaScript("window.zigzagSelectAll && window.zigzagSelectAll()") { [weak self] result, _ in
            MainActor.assumeIsolated {
                if result as? Bool != true { self?.superSelectAll(sender) }
            }
        }
    }

    private func superSelectAll(_ sender: Any?) { super.selectAll(sender) }

    /// The page is a PDF (`Tab.checkForPDF`), in WebKit's viewer unless Zigzag's covers it.
    var isPDF = false

    /// Gives WebKit's PDF viewer the page's focus, as a click in it would, then `then`. In Zigzag's own world, so
    /// the page's scripts can't stand in its way.
    static func focusPDF(in webView: WKWebView, then: @escaping @MainActor () -> Void) {
        let script = """
            (() => {
              const plugin = document.contentType === 'application/pdf' && document.querySelector('embed');
              if (plugin && document.activeElement !== plugin) plugin.focus();
              return !!plugin;
            })()
            """
        webView.evaluateJavaScript(script, in: nil, in: .defaultClient) { _ in
            MainActor.assumeIsolated { then() }
        }
    }

    // WKWebView's text input methods aren't public, so these take their selectors; WebKit's hasMarkedText reads false.
    private var markedLetters: String?
    private var composingSource: IMECommit.Source?
    private var urlObservation: NSKeyValueObservation?

    override init(frame: NSRect, configuration: WKWebViewConfiguration) {
        _ = Self.interposed
        _ = WebKitPrivateAPI.linkPreviewInstalled
        super.init(frame: frame, configuration: configuration)
        // A composition doesn't outlive its page. An address the page changes itself (a live search's) is the same page.
        urlObservation = observe(\.url) { webView, _ in
            MainActor.assumeIsolated {
                webView.linkPopup?.dismiss()
                if webView.isLoading { webView.forgetComposition() }
            }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The page took the composition away (a click, a new page): what was marked is no longer coming.
    private func forgetComposition() {
        markedLetters = nil
        composingSource = nil
    }

    #if DEBUG
    var debugMarkedLetters: String? { markedLetters }
    #endif

    /// WebKit's text input selectors and the ones here that stand in for them.
    static let imeSelectors: [(webKit: Selector, ours: Selector)] = [
        (NSSelectorFromString("setMarkedText:selectedRange:replacementRange:"), #selector(imeSetMarkedText(_:selectedRange:replacementRange:))),
        (NSSelectorFromString("insertText:replacementRange:"), #selector(imeInsertText(_:replacementRange:))),
        (NSSelectorFromString("unmarkText"), #selector(imeUnmarkText)),
    ]

    static let interposed: [Selector] = interpose(into: BrowserWebView.self, over: WKWebView.self)

    /// Adds the stand-ins to `cls` for each selector `base` implements; the others are left to `base`. Returns the
    /// selectors it took.
    static func interpose(into cls: AnyClass, over base: AnyClass) -> [Selector] {
        imeSelectors.compactMap { webKit, ours in
            guard class_getInstanceMethod(base, webKit) != nil, let method = class_getInstanceMethod(BrowserWebView.self, ours) else { return nil }
            return class_addMethod(cls, webKit, method_getImplementation(method), method_getTypeEncoding(method)) ? webKit : nil
        }
    }

    @objc(zigzagSetMarkedText:selectedRange:replacementRange:)
    func imeSetMarkedText(_ string: AnyObject, selectedRange: NSRange, replacementRange: NSRange) {
        let text = (string as? String) ?? (string as? NSAttributedString)?.string ?? ""
        if text.isEmpty { forgetComposition() } else {
            composingSource = markedLetters == nil ? IMECommit.currentSource() : composingSource
            markedLetters = text
        }
        typealias Call = @convention(c) (AnyObject, Selector, AnyObject, NSRange, NSRange) -> Void
        let selector = Self.imeSelectors[0].webKit
        Self.webKit(selector, as: Call.self)(self, selector, string, selectedRange, replacementRange)
    }

    @objc(zigzagInsertText:replacementRange:)
    func imeInsertText(_ string: AnyObject, replacementRange: NSRange) {
        let plain = (string as? String) ?? (string as? NSAttributedString)?.string
        // Only the marked letters themselves, committed: never dictation or a text replacement.
        let composing = markedLetters != nil && plain == markedLetters
        let source = composing ? composingSource ?? IMECommit.currentSource() : nil
        forgetComposition()
        superInsertText(IMECommit.cleaned(string as Any, composing: composing, source: source) as AnyObject, replacementRange)
    }

    /// Switching to English mid-word commits the marked text this way.
    @objc(zigzagUnmarkText)
    func imeUnmarkText() {
        let marked = markedLetters
        let source = composingSource ?? IMECommit.currentSource()
        forgetComposition()
        if let marked {
            let text = IMECommit.cleaned(marked, composing: true, source: source)
            if text != marked { superInsertText(text as NSString, NSRange(location: NSNotFound, length: 0)); return }
        }
        typealias Call = @convention(c) (AnyObject, Selector) -> Void
        let selector = Self.imeSelectors[2].webKit
        Self.webKit(selector, as: Call.self)(self, selector)
    }

    private func superInsertText(_ string: AnyObject, _ replacementRange: NSRange) {
        typealias Call = @convention(c) (AnyObject, Selector, AnyObject, NSRange) -> Void
        let selector = Self.imeSelectors[1].webKit
        Self.webKit(selector, as: Call.self)(self, selector, string, replacementRange)
    }

    override func resignFirstResponder() -> Bool {
        forgetComposition()
        return super.resignFirstResponder()
    }

    /// WebKit's own implementation; only called for selectors `interpose` found it has.
    private static func webKit<Call>(_ selector: Selector, as: Call.Type) -> Call {
        unsafeBitCast(class_getMethodImplementation(WKWebView.self, selector), to: Call.self)
    }

    override func scrollWheel(with event: NSEvent) {
        TouchReport.scroll(event)
        // A sideways swipe to go back or forward is taken here; everything else scrolls the page.
        if TouchSwipeRecognizer.claims(event) || swipe.handle(event) { return }
        owner?.scrolled()
        onUserScroll?()
        // Pictured where it stops, so a swipe back to it shows it as you left it, even after an address change.
        owner?.refreshPictureAfterScroll()
        if wheelGlide.take(event) { return }
        super.scrollWheel(with: swipe.forPage(touchLocked(event)))
    }

    /// A mouse wheel's notches, glided when Settings asks for smooth scrolling (`WheelGlide`).
    private lazy var wheelGlide = WheelGlide(view: self) { [weak self] step in self?.superScrollWheel(step) }
    private func superScrollWheel(_ event: NSEvent) { super.scrollWheel(with: event) }

    /// Fingers on the screen scrolling this gesture, and the axis they keep to (`TouchScrollLock`).
    private var touchLock: TouchScrollLock?

    /// `event` as the page gets it: a finger's scroll on the screen keeps to the axis it started on, as on an iPad
    /// (#581); the trackpad's and a wheel's scrolls are left as they are.
    func touchLocked(_ event: NSEvent) -> NSEvent {
        if event.phase == .began || event.phase == .mayBegin {
            touchLock = TouchPress.isTouchScroll(at: event.timestamp) ? TouchScrollLock() : nil
        } else if event.phase.isEmpty, event.momentumPhase.isEmpty {
            // A wheel's turn: no gesture of fingers.
            touchLock = nil
        }
        guard touchLock != nil, event.phase != .mayBegin else { return event }
        let x = event.scrollingDeltaX, y = event.scrollingDeltaY
        guard let kept = touchLock?.step(began: event.phase == .began, dx: x, dy: y), kept.x != x || kept.y != y,
              let copy = event.cgEvent?.copy() else { return event }
        if kept.y == 0 {
            copy.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 0)
            copy.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: 0)
            copy.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: 0)
        }
        if kept.x == 0 {
            copy.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: 0)
            copy.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: 0)
            copy.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: 0)
        }
        return NSEvent(cgEvent: copy) ?? event
    }

    // Keys (space, arrows, Page Down) and clicks (the scroll bar, a link to a heading) move the page too: the next
    // session save encodes where it is now (WindowManager).
    override func keyDown(with event: NSEvent) {
        owner?.scrolled()
        owner?.givePlaybackBack()
        pressedAt = Date()
        super.keyDown(with: event)
    }

    /// Your last key or click in the page: what its last word about its videos may not know of yet (`MiniPlayer`).
    private(set) var pressedAt: Date?

    override func mouseDown(with event: NSEvent) {
        owner?.scrolled()
        owner?.givePlaybackBack()
        pressedAt = Date()
        // A page that moves itself may leave on this click: pictured first, as WebKit gets the click after.
        if owner?.movesItself == true { owner?.keepPictureForSwipes(unlessWithin: SwipeSnapshots.retake) }
        forgetComposition()
        if event.modifierFlags.contains(.control) { readSelectionForMenu() }
        super.mouseDown(with: event)
    }

    override func rightMouseDown(with event: NSEvent) {
        // A video's menu has a Play too.
        owner?.givePlaybackBack()
        readSelectionForMenu()
        super.rightMouseDown(with: event)
    }

    /// Selected text at right-click, for the menu (#234). Read before the page gets the click, so it arrives before
    /// the menu the page sends after handling it.
    private var menuSelection: String?

    private func readSelectionForMenu() {
        menuSelection = nil
        runOwnScript(Self.selectionScript) { [weak self] result in
            MainActor.assumeIsolated {
                if case .success(let text) = result { self?.menuSelection = text as? String }
            }
        }
    }

    /// Read in Zigzag's world so the page can't fake it; falls back to the focused frame's selection when that frame
    /// is same-site.
    static let selectionScript = """
    (() => {
      let text = getSelection().toString();
      if (!text) {
        try {
          const frame = document.activeElement;
          if (frame && frame.contentWindow) text = frame.contentWindow.getSelection().toString();
        } catch (e) {}
      }
      return text;
    })()
    """

    /// When the last click in the page ended (system uptime). WebKit reports a click on the key icon in a sign-in
    /// field a moment after; a page can't make one of these.
    private(set) var lastClickUp: TimeInterval = -.infinity

    override func mouseUp(with event: NSEvent) {
        lastClickUp = ProcessInfo.processInfo.systemUptime
        super.mouseUp(with: event)
    }

    /// What Back does in this page, as its tab and host decide.
    var backAction: BackAction { owner?.backAction ?? (canGoBack ? .history : .none) }

    /// Three-finger swipes, for Macs set to swipe between pages that way: these come as swipe events, not scrolls.
    override func swipe(with event: NSEvent) {
        // In a split, the page swiped is the one that goes, and the one you're in from now on (#170).
        if event.deltaX > 0, let owner {
            switch owner.backAction {
            case .closeMini:
                Haptics.snap()
                owner.goBack()
                return
            case .history, .returnToOpener:
                owner.host?.tabWantsFocus(owner)
                owner.goBack()
                return
            case .none:
                break
            }
        }
        if event.deltaX < 0, canGoForward {
            if let owner { owner.host?.tabWantsFocus(owner); owner.goForward() } else { goForward() }
            return
        }
        super.swipe(with: event)
    }
    /// Set by a context menu item right before WebKit asks this page for a new web view. WebKit asks the page first,
    /// so on a busy page (a forum's long topic list) the request can come well after the item was chosen: the choice
    /// waits for it, a few seconds at most, rather than going and leaving the request to look like a pop-up nobody
    /// clicked for. It belongs to the page it was chosen on: another tab's pop-up in that time is still a pop-up.
    private static var pending: (disposition: OpenDisposition, source: Source, until: Date)?
    private struct Source { weak var value: WKWebView? }

    /// The disposition chosen in this page's menu, while its request is still to come.
    static func pendingDisposition(for webView: WKWebView?) -> OpenDisposition? {
        guard let pending, let webView, pending.source.value === webView, Date() < pending.until else { return nil }
        return pending.disposition
    }

    /// The same, used up: the new web view it was for is being made.
    static func takePendingDisposition(for webView: WKWebView?) -> OpenDisposition? {
        guard let disposition = pendingDisposition(for: webView) else { return nil }
        pending = nil
        return disposition
    }

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        super.willOpenMenu(menu, with: event)
        menuPoint = convert(event.locationInWindow, from: nil)
        // Extensions' own items ("Translate this page", "Save to Notion") go at the end.
        if #available(macOS 15.4, *), let owner { owner.extensionHost?.addMenuItems(for: owner, to: menu) }
        Self.arrangeLinkItems(in: menu, target: self)
        for item in menu.items {
            switch item.identifier?.rawValue {
            case "WKMenuItemIdentifierOpenImageInNewWindow":
                item.title = String(localized: "Open Image in New Tab", comment: "Item in a page's right-click menu.")
                Self.openThroughMenuChoice(item, target: self)
            case "WKMenuItemIdentifierOpenMediaInNewWindow":
                item.title = String(localized: "Open Video in New Tab", comment: "Item in a page's right-click menu.")
                Self.openThroughMenuChoice(item, target: self)
            case "WKMenuItemIdentifierOpenFrameInNewWindow":
                item.isHidden = true
            case "WKMenuItemIdentifierSearchWeb":
                // Searches with the engine you chose in Settings, in a new tab, not always Google in Safari.
                item.title = String(localized: "Search with \(Library.shared.searchEngine.name)", comment: "Item in a page's right-click menu. The placeholder is the search engine's name, like “Google”.")
                item.action = #selector(searchSelection(_:))
                item.target = self
                item.representedObject = menu.items.first { $0.identifier?.rawValue == "WKMenuItemIdentifierLookUp" }?.title
            default:
                break
            }
        }
        addMoveSectionToMini(to: menu)
        addOpenSelection(to: menu)
        addSaveToPins(to: menu)
        // In a browser window's page or Zigzag Mini's, which a browser window translates; not a web app's.
        if let owner, WindowManager.shared.controller(for: window) != nil || MiniWindowController.showing(window) != nil { Self.addTranslate(to: menu, for: owner, target: self, action: #selector(translatePage(_:))) }
        Self.addAutoFill(to: menu)
        if HistoryPage.isHistory(url) { HistoryPage.addMenuItems(to: menu, in: self) }
        Self.placeInspectElementLast(in: menu)
        #if DEBUG
        // What the page's menu holds, with submenus and actions (AutoFill › Passwords… in a field), for scripts.
        debugLog("webmenu " + Self.debugDescribe(menu))
        #endif
    }

    /// A link's menu starts as Chrome's does (#419): Open Link in New Tab, in New Window, in Private Window, then
    /// Zigzag Mini. WebKit's Open Link (in this tab, even for a target=_blank link) goes below them.
    static func arrangeLinkItems(in menu: NSMenu, target: AnyObject?) {
        guard let original = menu.items.first(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierOpenLinkInNewWindow" }) else { return }
        let openLink = menu.items.first { $0.identifier?.rawValue == "WKMenuItemIdentifierOpenLink" }
        let index = [original, openLink].compactMap { $0.map { menu.index(of: $0) } }.min() ?? 0
        menu.removeItem(original)
        if let openLink { menu.removeItem(openLink) }
        let choices = [(String(localized: "Open Link in New Tab", comment: "Item in a page's right-click menu."), #selector(openInNewTab(_:))),
                       (String(localized: "Open Link in New Window", comment: "Item in a page's right-click menu."), #selector(openInNewWindow(_:))),
                       (String(localized: "Open Link in Private Window", comment: "Item in a page's right-click menu."), #selector(openInPrivateWindow(_:))),
                       (String(localized: "Open Link in Zigzag Mini", comment: "Item in a page's right-click menu: opens the link in Zigzag Mini, the small window for one page, over this one (Arc called it Little Arc)."), #selector(openInMini(_:)))]
        let items = choices.map { title, action in
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = target
            item.representedObject = original
            return item
        } + [openLink].compactMap { $0 }
        for (offset, item) in items.enumerated() { menu.insertItem(item, at: min(index + offset, menu.items.count)) }
    }

    /// Open Image or Video in New Tab opens as your menu choice, like Open Link in New Tab: WebKit's own item
    /// asks for a new web view as the page, which the pop-up blocker stops once the menu was open more than a moment.
    static func openThroughMenuChoice(_ item: NSMenuItem, target: AnyObject?) {
        guard let original = item.copy() as? NSMenuItem else { return }
        item.action = #selector(openMediaInNewTab(_:))
        item.target = target
        item.representedObject = original
    }

    static let openSelectionIdentifier = "ZigzagOpenSelection"
    static let saveToPinsIdentifier = "ZigzagSaveToPins"

    /// A link's right-click menu gets Pin Link (#326), under Open Link's items: the link pinned without opening it.
    /// Only over a link, and only in a browser window that isn't private, which is where pins live.
    private func addSaveToPins(to menu: NSMenu) {
        // Our own Open Link items (#419) replaced WebKit's, so they're found by action.
        let openActions: Set<Selector> = [#selector(openInNewTab(_:)), #selector(openInNewWindow(_:)), #selector(openInPrivateWindow(_:)), #selector(openInMini(_:))]
        guard let owner, !owner.isPrivate, WindowManager.shared.controller(for: window) != nil,
              let last = menu.items.lastIndex(where: { $0.action.map(openActions.contains) == true || $0.identifier?.rawValue == "WKMenuItemIdentifierOpenLink" }) else { return }
        let item = NSMenuItem(title: String(localized: "Pin Link", comment: "Item in a page's right-click menu over a link: pins the link, without opening it."),
                              action: #selector(saveMenuLinkToPins(_:)), keyEquivalent: "")
        item.target = self
        // WebKit's own Open Link in New Window, which knows the link the menu is for.
        item.representedObject = menu.items.first { $0.action == #selector(openInNewTab(_:)) }?.representedObject
        item.identifier = NSUserInterfaceItemIdentifier(Self.saveToPinsIdentifier)
        item.image = Tokens.Symbol.image("star")
        // After the link's own items: Open Link in New Tab, Zigzag Mini, a New Window, a Private one, and a download.
        var at = last
        let linkItems = ["WKMenuItemIdentifierOpenLinkInNewTab", "WKMenuItemIdentifierOpenLinkInNewWindow",
                         "WKMenuItemIdentifierDownloadLinkedFile", "WKMenuItemIdentifierDownloadLinkedFileAs"]
        while at + 1 < menu.items.count, linkItems.contains(menu.items[at + 1].identifier?.rawValue ?? "") { at += 1 }
        menu.insertItem(item, at: at + 1)
        // Bookmark Link… right after Pin Link: the library, apart from the sidebar (#630).
        let bookmark = NSMenuItem(title: Self.bookmarkLinkTitle, action: #selector(bookmarkMenuLink(_:)), keyEquivalent: "")
        bookmark.target = self
        bookmark.representedObject = item.representedObject
        bookmark.identifier = NSUserInterfaceItemIdentifier(Self.bookmarkLinkIdentifier)
        bookmark.image = Tokens.Symbol.image("bookmark")
        menu.insertItem(bookmark, at: at + 2)
    }

    static let bookmarkLinkIdentifier = "ZigzagBookmarkLink"
    static var bookmarkLinkTitle: String {
        String(localized: "Bookmark Link…", comment: "Item in a page's right-click menu over a link, after Pin Link: bookmarks the link without opening it, then shows its name and folder to change.")
    }

    /// Bookmark Link… chosen: the link, through WebKit as Pin Link's is, bookmarked without opening it.
    @objc private func bookmarkMenuLink(_ sender: NSMenuItem) {
        guard let owner, !owner.isPrivate, WindowManager.shared.controller(for: window) != nil,
              let original = sender.representedObject as? NSMenuItem, let action = original.action else { return }
        BrowserWebView.pendingBookmark = (Source(value: self), owner.lastHoveredLink, Date().addingTimeInterval(3))
        NSApp.sendAction(action, to: original.target, from: original)
    }

    private typealias HoveredLink = (url: URL, text: String)
    private static var pendingBookmark: (source: Source, hovered: HoveredLink?, until: Date)?

    /// Whether this page's request for a new web view, to `url`, is Bookmark Link…'s, used up: the link's text, or nil
    /// if it isn't.
    static func takePendingBookmark(for webView: WKWebView?, to url: URL?) -> String? {
        guard let mark = pendingBookmark, let webView, mark.source.value === webView, Date() < mark.until else { return nil }
        pendingBookmark = nil
        return linkText(mark.hovered, of: url)
    }

    /// The hovered link's text on one line; empty when WebKit named another link.
    private static func linkText(_ hovered: HoveredLink?, of url: URL?) -> String {
        guard let hovered, hovered.url == url else { return "" }
        return hovered.text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Pin Link chosen in the page's menu: the link the menu was opened on, pinned without opening it, named after its
    /// text. WebKit names the link through its own Open Link in New Window, as the Open Link items do; it never
    /// opens. ⇧ held, it asks which folder (#326).
    @objc private func saveMenuLinkToPins(_ sender: NSMenuItem) {
        guard let owner, !owner.isPrivate, WindowManager.shared.controller(for: window) != nil,
              let original = sender.representedObject as? NSMenuItem, let action = original.action else { return }
        BrowserWebView.pendingPin = (Source(value: self), BrowserWindowController.shiftHeld, owner.lastHoveredLink, Date().addingTimeInterval(3))
        NSApp.sendAction(action, to: original.target, from: original)
    }

    /// Pin Link's link, on its way from WebKit as a request for a new web view: `shiftHeld` asks where.
    private static var pendingPin: (source: Source, shiftHeld: Bool, hovered: HoveredLink?, until: Date)?

    /// Whether this page's request for a new web view, to `url`, is Pin Link's, used up: ⇧ held or not and the link's
    /// text, or nil if it isn't.
    static func takePendingPin(for webView: WKWebView?, to url: URL?) -> (shiftHeld: Bool, text: String)? {
        guard let pin = pendingPin, let webView, pin.source.value === webView, Date() < pin.until else { return nil }
        pendingPin = nil
        return (pin.shiftHeld, linkText(pin.hovered, of: url))
    }

    /// Whether this page's request for a new web view is a choice in its menu, still to be taken: an Open Link item's,
    /// Pin Link's or Bookmark Link…'s.
    static func hasPendingMenuChoice(for webView: WKWebView) -> Bool {
        if pendingDisposition(for: webView) != nil { return true }
        if let pin = pendingPin, pin.source.value === webView, Date() < pin.until { return true }
        if let mark = pendingBookmark, mark.source.value === webView, Date() < mark.until { return true }
        return false
    }

    /// The choice led nowhere: the page's next request isn't it.
    static func forgetMenuChoice(for webView: WKWebView) {
        _ = takePendingDisposition(for: webView)
        _ = takePendingPin(for: webView, to: nil)
        _ = takePendingBookmark(for: webView, to: nil)
    }

    /// Selected text that's a web address but not a link ("example.com" in a post) gets Open and Open in New Tab at
    /// the top of its menu, as Chrome's Go to does (#234). Only in a browser window's page.
    private func addOpenSelection(to menu: NSMenu) {
        guard menu.items.contains(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierSearchWeb" }),
              !menu.items.contains(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierOpenLink" }),
              WindowManager.shared.controller(for: window) != nil,
              let text = selectedText(in: menu), let destination = CommandRanker.destination(fromSelection: text) else { return }
        let items = [Self.openSelectionItem(String(localized: "Open", comment: "Item in a page's right-click menu over selected text that's a web address, not a link: opens it in this tab."), destination: destination, target: self, action: #selector(openSelection(_:))),
                     Self.openSelectionItem(String(localized: "Open in New Tab", comment: "Item in a page's right-click menu over selected text that's a web address, not a link: opens it in a new tab."), destination: destination, target: self, action: #selector(openSelectionInNewTab(_:)))]
        for (index, item) in items.enumerated() { menu.insertItem(item, at: index) }
        if menu.items.count > items.count, !menu.items[items.count].isSeparatorItem { menu.insertItem(.separator(), at: items.count) }
    }

    private static func openSelectionItem(_ title: String, destination: CommandRanker.Destination, target: AnyObject, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = target
        item.representedObject = destination
        item.identifier = NSUserInterfaceItemIdentifier(openSelectionIdentifier)
        item.toolTip = destination.url.absoluteString
        return item
    }

    /// The selection read at click start, if it still matches WebKit's Look Up item (which truncates with …). A click
    /// that selected a word instead gets no Open.
    private func selectedText(in menu: NSMenu) -> String? {
        defer { menuSelection = nil }
        guard let text = menuSelection?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return nil }
        guard let lookUp = menu.items.first(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierLookUp" }) else { return text }
        return Self.lookUpTitle(lookUp.title, names: text) ? text : nil
    }

    /// Matches Look Up “example.com” or a truncated “A long sel…”, in the quote marks of any of the app's languages.
    nonisolated static func lookUpTitle(_ title: String, names text: String) -> Bool {
        guard let open = title.firstIndex(where: { "“„«「‘'".contains($0) }),
              let close = title.lastIndex(where: { "”“»」’'".contains($0) }), open < close else { return false }
        let named = String(title[title.index(after: open)..<close]).trimmingCharacters(in: .whitespacesAndNewlines)
        let squeezed = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if named == squeezed || named == text { return true }
        guard named.hasSuffix("…") else { return false }
        let start = named.dropLast().trimmingCharacters(in: .whitespaces)
        return !start.isEmpty && (squeezed.hasPrefix(start) || text.hasPrefix(start))
    }

    @objc private func openSelection(_ sender: NSMenuItem) {
        guard let destination = sender.representedObject as? CommandRanker.Destination, let owner else { return }
        owner.load(destination.url, by: .page, httpFallback: destination.httpFallback)
    }

    @objc private func openSelectionInNewTab(_ sender: NSMenuItem) {
        guard let destination = sender.representedObject as? CommandRanker.Destination, let controller = WindowManager.shared.controller(for: window) else { return }
        controller.open(destination.url, disposition: .backgroundTab, opener: owner, allowSwitch: false, by: .page, httpFallback: destination.httpFallback)
    }

    #if DEBUG
    static func debugDescribe(_ menu: NSMenu) -> String {
        menu.items.map { item in
            if item.isSeparatorItem { return "-" }
            let action = item.action.map { NSStringFromSelector($0) } ?? ""
            let sub = item.submenu.map { " [" + debugDescribe($0) + "]" } ?? ""
            return "\(item.title){\(action)}\(item.isHidden ? "(hidden)" : "")\(sub)"
        }.joined(separator: " | ")
    }
    #endif

    /// A field's menu (one with Paste) gets the Mac's AutoFill submenu, Contact…, Passwords… and Credit Card…, as in
    /// Safari: the same items as Edit › AutoFill. Chosen with the cursor in the page's field, macOS opens its AutoFill
    /// panel there, knowing the page's site, and fills what you pick into it. WebKit's own menu doesn't have it.
    static func addAutoFill(to menu: NSMenu, from mainMenu: NSMenu? = NSApp.mainMenu) {
        guard let paste = menu.items.firstIndex(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierPaste" }),
              !hasItem(SystemAutoFillPanel.command, in: menu),
              let source = mainMenu.flatMap({ autoFillItem(in: $0) }), let items = source.submenu?.items else { return }
        // Copies: an item belongs to one menu only.
        let autoFill = NSMenuItem(title: source.title, action: nil, keyEquivalent: "")
        autoFill.submenu = NSMenu(title: source.title)
        items.compactMap { $0.copy() as? NSMenuItem }.forEach { autoFill.submenu?.addItem($0) }
        menu.insertItem(.separator(), at: paste + 1)
        menu.insertItem(autoFill, at: paste + 2)
        if paste + 3 < menu.items.count, !menu.items[paste + 3].isSeparatorItem { menu.insertItem(.separator(), at: paste + 3) }
    }

    /// The menu bar's AutoFill submenu (AppKit puts it in the Edit menu, in the Mac's language).
    private static func autoFillItem(in menu: NSMenu) -> NSMenuItem? {
        for item in menu.items {
            guard let submenu = item.submenu else { continue }
            if submenu.items.contains(where: { $0.action == SystemAutoFillPanel.command }) { return item }
            if let found = autoFillItem(in: submenu) { return found }
        }
        return nil
    }

    private static func hasItem(_ action: Selector, in menu: NSMenu) -> Bool {
        menu.items.contains { $0.action == action || $0.submenu.map { hasItem(action, in: $0) } == true }
    }

    /// The page's own menu (Back, Forward, Reload) has Translate to English under Reload, as in Chrome, or Show
    /// Original once it's translated (#218). It's there whatever language the page seemed to be in.
    static func addTranslate(to menu: NSMenu, for tab: Tab, target: AnyObject?, action: Selector) {
        guard PageTranslator.offersTranslation(tab),
              let reload = menu.items.firstIndex(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierReload" }) else { return }
        let item = NSMenuItem(title: PageTranslator.menuTitle(translated: tab.isTranslated), action: action, keyEquivalent: "")
        item.target = target
        item.identifier = NSUserInterfaceItemIdentifier(translateItemIdentifier)
        menu.insertItem(item, at: reload + 1)
    }

    static let translateItemIdentifier = "ZigzagTranslatePage"

    @objc private func translatePage(_ sender: NSMenuItem) {
        if let mini = MiniWindowController.showing(window) { mini.translatePage(sender); return }
        guard let owner, let controller = WindowManager.shared.controller(for: window) else { return }
        controller.translatePage(tab: owner)
    }

    /// WebKit's Inspect Element stays the menu's last item, below extensions' own, where Chrome keeps it.
    static func placeInspectElementLast(in menu: NSMenu) {
        guard let inspect = menu.items.first(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierInspectElement" }),
              inspect !== menu.items.last else { return }
        menu.removeItem(inspect)
        // The separator it had above it went with nothing; one goes above it at the end instead.
        while menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.items.count - 1) }
        var index = 1
        while index < menu.items.count {
            if menu.items[index].isSeparatorItem, menu.items[index - 1].isSeparatorItem { menu.removeItem(at: index) } else { index += 1 }
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        menu.addItem(inspect)
    }

    @objc private func openInMini(_ sender: NSMenuItem) {
        trigger(sender.representedObject as? NSMenuItem, disposition: .mini)
    }

    /// Open Section in Zigzag Mini, as Firefox's Mini Window (#784): pick the thing to keep, then it opens in a Mini
    /// of its own, while the page stays here.
    private func addMoveSectionToMini(to menu: NSMenu) {
        guard let owner, ZapPicker.canZap(owner), WindowManager.shared.controller(for: window) != nil else { return }
        let item = NSMenuItem(title: String(localized: "Open Section in Zigzag Mini",
                                            comment: "Item in a page's right-click menu: opens just the part of the page you clicked in Zigzag Mini, the small window for one page."),
                              action: #selector(moveSectionToMini(_:)), keyEquivalent: "")
        item.target = self
        // With the page's own items, after Reload; elsewhere in its own group at the end.
        if let reload = menu.items.firstIndex(where: { $0.identifier?.rawValue == "WKMenuItemIdentifierReload" }) {
            menu.insertItem(item, at: reload + 1)
        } else {
            if let last = menu.items.last, !last.isSeparatorItem { menu.addItem(.separator()) }
            menu.addItem(item)
        }
    }

    @objc private func moveSectionToMini(_ sender: NSMenuItem) {
        guard let window, let browser = WindowManager.shared.controller(for: window) else { return }
        // The right-clicked point in the page's CSS pixels: its block is picked straight away.
        let zoom = pageZoom * magnification
        let start = menuPoint.map { CGPoint(x: $0.x / zoom, y: (isFlipped ? $0.y : bounds.height - $0.y) / zoom) }
        MiniSectionPicker.start(in: self, browser: browser, at: start)
    }

    @objc private func openInNewTab(_ sender: NSMenuItem) {
        trigger(sender.representedObject as? NSMenuItem, disposition: .backgroundTab)
    }

    /// Its own action, apart from the link items Pin Link is placed after.
    @objc private func openMediaInNewTab(_ sender: NSMenuItem) {
        trigger(sender.representedObject as? NSMenuItem, disposition: .backgroundTab)
    }

    @objc private func openInNewWindow(_ sender: NSMenuItem) {
        trigger(sender.representedObject as? NSMenuItem, disposition: .newWindow)
    }

    @objc private func openInPrivateWindow(_ sender: NSMenuItem) {
        trigger(sender.representedObject as? NSMenuItem, disposition: .privateWindow)
    }

    @objc private func searchSelection(_ sender: NSMenuItem) {
        let lookUp = sender.representedObject as? String
        Task { [weak self] in
            guard let self, let text = await selection(namedBy: lookUp) else { return }
            let url = Library.shared.searchEngine.searchURL(text)
            if let controller = WindowManager.shared.controller(for: window) {
                controller.open(url, disposition: .foregroundTab, opener: owner, allowSwitch: false)
            } else if let owner {
                // Zigzag Mini or an installed app: where its page's links in front open. Behind the page beside the
                // screen-edge sidebar, which is a tab of yours.
                let behind = (owner.host as? MiniWindowController)?.isEdgePreview == true
                owner.host?.tab(owner, openURL: url, disposition: behind ? .backgroundTab : .foregroundTab, by: .zigzag)
            }
        }
    }

    /// The text selected in the page or a frame of it: the one the menu's Look Up item names, as each keeps a selection
    /// of its own, else the first.
    private func selection(namedBy lookUp: String?) async -> String? {
        var first: String?
        for frame in [nil] + PageFrames.shared.frames(in: self) {
            guard let text = (try? await runOwnScript(Self.selectionScript, in: frame) as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !text.isEmpty else { continue }
            if lookUp.map({ Self.lookUpTitle($0, names: text) }) ?? true { return text }
            first = first ?? text
        }
        return first
    }

    private func trigger(_ original: NSMenuItem?, disposition: OpenDisposition) {
        guard let original, let action = original.action else { return }
        BrowserWebView.pending = (disposition, Source(value: self), Date().addingTimeInterval(3))
        NSApp.sendAction(action, to: original.target, from: original)
    }
}

// MARK: - Picture in picture

/// WebKit floats a page's main playing video through a method it doesn't publish; Safari's own button uses it.
/// Every use checks it's there first, so if it goes away the page's own button still works (WebKitSetup turns the
/// page-facing Picture in Picture on).
extension WKWebView {
    /// Bounces sideways only when the page scrolls sideways, as on an iPad and in Chrome; WebKit bounces every page.
    func bouncesSidewaysOnlyWhenWide() {
        let setter = NSSelectorFromString("_setAlwaysBounceHorizontal:")
        guard responds(to: setter), let method = class_getInstanceMethod(type(of: self), setter) else { return }
        typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Void
        unsafeBitCast(method_getImplementation(method), to: Set.self)(self, setter, false)
    }

    private static let canToggle = NSSelectorFromString("_canTogglePictureInPicture")
    private static let isActive = NSSelectorFromString("_isPictureInPictureActive")
    private static let toggle = NSSelectorFromString("_togglePictureInPicture")

    private func flag(_ selector: Selector) -> Bool {
        guard responds(to: selector) else { return false }
        typealias Getter = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(method(for: selector), to: Getter.self)(self, selector)
    }

    /// True when the page has a playing video that can float.
    var canTogglePictureInPicture: Bool { responds(to: Self.toggle) && flag(Self.canToggle) }
    var isPictureInPictureActive: Bool { flag(Self.isActive) }

    func togglePictureInPicture() {
        guard canTogglePictureInPicture || isPictureInPictureActive else { return }
        perform(Self.toggle)
        PictureInPicture.floatSoon()
    }

    /// Ends any out-of-window media presentation, Picture in Picture or full screen. A page's web view must not move
    /// while it presents: WebKit's video layer breaks and both the page and the floating video stay broken (#985).
    /// The completion can precede the page’s exit report. Wait for that report before moving the page (#1017).
    func endMediaPresentations(completion: @escaping @MainActor () -> Void) {
        closeAllMediaPresentations(completionHandler: completion)
    }
}

enum PictureInPicture {
    private static let key = "PictureInPictureFollowsTabs"
    /// A playing video follows you in the window's mini player when you switch to another tab (`MiniPlayer`). On
    /// unless turned off in Settings. The key is from when it floated in Picture in Picture, kept so the choice stays.
    static var followsTabs: Bool {
        get { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// WebKit's Picture in Picture window (`PIPPanel`), in any app but Safari, comes up as an ordinary window: at the
    /// normal level, on the one desktop it opened on, so it went behind the next app you switched to and stayed
    /// behind when you changed desktops (#210). Each one is lifted to float as Safari's does, over every app, on
    /// every desktop and beside full screen windows, until it's closed.
    static func floatPanels() {
        for window in NSApp.windows where isPanel(window) { float(window) }
    }

    /// `floatPanels` now and again in a moment: WebKit makes the window a little after the video asks for it.
    static func floatSoon() {
        floatPanels()
        for delay in [0.3, 1.0] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { floatPanels() } }
        }
    }

    nonisolated static func isPanel(_ window: NSWindow) -> Bool { isPanel(className: NSStringFromClass(type(of: window))) }
    nonisolated static func isPanel(className: String) -> Bool { className.hasSuffix("PIPPanel") }

    /// What the window may do as it floats: join every desktop and sit beside full screen windows; never move to
    /// one desktop alone, nor stay on one.
    nonisolated static func floatingBehavior(from current: NSWindow.CollectionBehavior) -> NSWindow.CollectionBehavior {
        var behavior = current
        behavior.subtract([.moveToActiveSpace, .stationary, .managed])
        behavior.formUnion([.canJoinAllSpaces, .fullScreenAuxiliary])
        return behavior
    }

    static func float(_ window: NSWindow) {
        let behavior = floatingBehavior(from: window.collectionBehavior)
        if window.collectionBehavior != behavior { window.collectionBehavior = behavior }
        if window.level < .floating { window.level = .floating }
        if window.hidesOnDeactivate { window.hidesOnDeactivate = false }
    }
}

/// The scripts controllers Zigzag made for tabs' pages and Reader, and the web views using each: a page's pop-ups share
/// its opener's. WebKit's message handlers hold their controller, so one with handlers is never freed, nor its scripts
/// and content rules, over a megabyte a page closed (#651). Once no page uses one, its handlers go.
@MainActor
enum PageHandlers {
    private static let users = NSMapTable<WKUserContentController, NSHashTable<WKWebView>>.weakToStrongObjects()

    /// `webView` uses its controller: one made for it (`owned`), or its opener's.
    static func use(_ webView: WKWebView, owned: Bool) {
        let controller = webView.configuration.userContentController
        if owned, users.object(forKey: controller) == nil { users.setObject(NSHashTable.weakObjects(), forKey: controller) }
        users.object(forKey: controller)?.add(webView)
    }

    /// `webView` is going; the last page of a controller takes its handlers with it.
    static func letGo(_ webView: WKWebView) {
        let controller = webView.configuration.userContentController
        guard let pages = users.object(forKey: controller) else { return }
        pages.remove(webView)
        guard pages.allObjects.isEmpty else { return }
        users.removeObject(forKey: controller)
        controller.removeAllScriptMessageHandlers()
    }
}

/// Retires a web view (tab closed, slept or rebuilt): closes it on the next main-loop turn, then releases it. Never
/// freed inside a WebKit callback: on macOS 26.5 WebKit may be swapping the page into a new process and crashes if
/// the view is gone (#305, https://bugs.webkit.org/show_bug.cgi?id=316686). Closing first stops the page even if
/// something else still holds the view.
@MainActor
enum PageRetirement {
    private static var retiring: [WKWebView] = []
    private static var releasing: [WKWebView] = []

    /// `endingPasskeys`: a waiting passkey request is ended before the page closes, in case closing leaves it with macOS (#348).
    static func retire(_ webView: WKWebView, endingPasskeys: Bool = Passkeys.available) {
        DarkPages.detach(from: webView)
        guard endingPasskeys else { queue(webView); return }
        Passkeys.endRequests(in: webView) { queue(webView) }
    }

    /// Lets go of a web view without closing it once a closing row's animation is done, Screen Time stopped first.
    static func release(_ webView: WKWebView) {
        DarkPages.detach(from: webView)
        PageHandlers.letGo(webView)
        stopScreenTimeLater(webView)
    }

    private static func queue(_ webView: WKWebView) {
        retiring.append(webView)
        guard retiring.count == 1 else { return }
        DispatchQueue.main.async { MainActor.assumeIsolated { closeRetired() } }
    }

    private static func closeRetired() {
        let going = retiring
        retiring = []
        for webView in going {
            call(closeSelector, on: webView)
            PageHandlers.letGo(webView)
            stopScreenTimeLater(webView)
        }
    }

    /// Stopping Screen Time takes the main thread a frame or more, so it waits out the sidebar's closing animation
    /// and then goes one page a turn; each view is held until its turn.
    private static func stopScreenTimeLater(_ webView: WKWebView) {
        releasing.append(webView)
        guard releasing.count == 1 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.Motion.standard + 0.15) { MainActor.assumeIsolated { stopNext() } }
    }

    private static func stopNext() {
        guard !releasing.isEmpty else { return }
        stopScreenTime(releasing[0])
        releasing.removeFirst()
        guard !releasing.isEmpty else { return }
        DispatchQueue.main.async { MainActor.assumeIsolated { stopNext() } }
    }

    /// WebKit stops it only as the view is freed, wherever that happens, and macOS's Screen Time can throw then
    /// (NSInternalInconsistencyException from its KVO). Here the throw is caught and noted; WebKit starts it again if
    /// the view goes back in a window.
    private static func stopScreenTime(_ webView: WKWebView) {
        guard let exception = catchingException({ call(stopScreenTimeSelector, on: webView) }) else { return }
        Diagnostics.note("Screen Time failed as a page closed", "\(exception.name.rawValue): \(exception.reason ?? "")")
    }

    private static let closeSelector = NSSelectorFromString("_close")
    private static let stopScreenTimeSelector = NSSelectorFromString("_uninstallScreenTimeWebpageController")

    private static func call(_ selector: Selector, on webView: WKWebView) {
        guard webView.responds(to: selector) else { return }
        // Unretained: a throw skips the release that would follow.
        typealias Call = @convention(c) (UnsafeRawPointer, Selector) -> Void
        unsafeBitCast(webView.method(for: selector), to: Call.self)(Unmanaged.passUnretained(webView).toOpaque(), selector)
    }
}
