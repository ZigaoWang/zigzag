import AppKit
import WebKit

/// Zigzag Mini: one page in a small, quiet window of its own, with no sidebar, for a link from another app or a
/// quick look-up. A slim strip on top in the page's own color (`PageBar`), the page under it edge to edge: the space
/// it goes to, the page's site, Keep on Top, Copy Link and Open in. Its page is a real tab, so
/// history, blocking, autofill and extensions work as they do anywhere; Open in moves that same live page into a
/// browser window, in the space chosen on the strip. Quitting lets it go, as Arc did; an update's restart brings it
/// back (`UpdateRelaunch`).
/// The docked Mini's chrome: the page fills the card, and the strip drops over the top edge when needed.
enum MiniChromeLayout {
    static func cardFrame(in bounds: NSRect, stripHeight: CGFloat, overlays: Bool) -> NSRect {
        guard !overlays else { return bounds }
        return NSRect(x: bounds.minX, y: bounds.minY + stripHeight, width: bounds.width,
                      height: max(0, bounds.height - stripHeight))
    }

    /// The pointer's place in the flipped view: zero is the top, so the strip comes down near the top edge.
    static func revealsChrome(at point: NSPoint, in bounds: NSRect, stripHeight: CGFloat) -> Bool {
        let reach = stripHeight + Tokens.Space.x2
        return point.x >= bounds.minX && point.x <= bounds.maxX
            && point.y >= bounds.minY && point.y <= bounds.minY + reach
    }
}

/// Where a Mini is presented: a window of its own, or in a browser page as the peek and the edge preview are.
enum MiniPresentation {
    case standalone
    case inPage
}

/// How a Mini presents its chrome: a strip above the page in a window of its own, or over the page, out of the way
/// until the pointer comes near the top. Every variant shares `MiniRootView`'s overlay chrome; the mode only decides
/// whether one uses it.
enum MiniChromePresentation {
    /// The page under the strip, as a standalone Mini has always shown it.
    case inWindow
    /// The page fills the card, and the strip drops over it near the pointer, as the in-page preview's does.
    case overlay
}

/// Settings › Zigzag Mini: a standalone Mini hides its toolbar until the pointer reaches the top. One preference for
/// every standalone Mini; docked and preview Minis always use overlay chrome, whether it is on or not.
enum MiniChromeAutohide {
    static let key = "MiniAutohideChrome"
    static var defaults: UserDefaults = .standard

    static var isOn: Bool {
        get { isOn(in: defaults) }
        set { setOn(newValue, in: defaults) }
    }

    /// The setting from `defaults`; off when unset.
    static func isOn(in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: key) as? Bool ?? false
    }

    static func setOn(_ on: Bool, in defaults: UserDefaults) {
        defaults.set(on, forKey: key)
    }
}

/// Where the docked Mini sits in the page, and how its frame follows a resized page.
enum MiniDockLayout {
    /// The frame the old Peek used: 8% of the page card in from each side, 4.8% above and below.
    static func frame(in pane: NSRect) -> NSRect {
        let dx = min(max(Tokens.Space.x8, Tokens.Space.snap(pane.width * Tokens.Metric.miniPeekInsetRatio)),
                     max(0, (pane.width - 1) / 2))
        let dy = min(max(Tokens.Space.x6, Tokens.Space.snap(pane.height * Tokens.Metric.miniPeekInsetRatio * 0.6)),
                     max(0, (pane.height - 1) / 2))
        return pane.insetBy(dx: dx, dy: dy).integral
    }
}

/// The dim under a Mini docked in a page. A click puts the Mini away and never reaches the page behind it.
final class MiniPeekDimView: ColorView {
    var onClick: (() -> Void)?
    /// The Mini has gone and the dim is only fading: the page behind is live again, so clicks pass through.
    var passesClicks = false

    override init(color: NSColor? = nil) {
        super.init(color: color)
        layer?.cornerRadius = Tokens.Radius.card
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    /// A wheel over the dimmed page stays there: the page behind the Mini doesn't move under it.
    override func scrollWheel(with event: NSEvent) {}

    override func hitTest(_ point: NSPoint) -> NSView? {
        passesClicks ? nil : super.hitTest(point)
    }

    override func mouseDown(with event: NSEvent) { onClick?() }
}

/// What a docked Mini is bound to: a browser window's page card, or the screen-edge sidebar's page pane. The Mini
/// owns its window, root and page; the host owns the place it takes and the window it follows.
@MainActor protocol MiniDockHosting: AnyObject {
    var dockParentWindow: NSWindow? { get }
    /// The view `dockPageFrame` is in.
    var dockPageView: NSView { get }
    var dockPageFrame: NSRect { get }
    /// The Mini's card in the page area. The in-page peek stands in from the page card; the edge preview is the page
    /// pill itself, floor to ceiling.
    func dockCardFrame(in page: NSRect) -> NSRect
    /// The card's corner radius while docked.
    var dockCardRadius: CGFloat { get }
    /// The card's ground while docked. Nil keeps the space's own paint, as the in-page peek does.
    var dockCardColor: NSColor? { get }
    /// Whether the docked card casts its own shadow, as the edge preview's pill does.
    var dockHasShadow: Bool { get }
    /// The page comes in and goes out from the sidebar's side, its layout already final, rather than with the Mini's
    /// own fade. The edge preview does; a page card's peek does not.
    var dockSlidesPage: Bool { get }
    /// The side it slides from: the sidebar's.
    var dockPageOnRight: Bool { get }
    /// The child takes the parent's window level, as over the edge panel; a page card's peek stays normal.
    var dockFollowsParentLevel: Bool { get }
    /// Host chrome over the page: the child is ordered out under it.
    var dockIsCovered: Bool { get }
    var dockIsFullScreen: Bool { get }
    /// The dim under the Mini, when the host has a page behind it to dim. Nil when it has none.
    func dockShowDim(owner: AnyObject, onClick: @escaping () -> Void) -> MiniPeekDimView?
    func dockHideDim(owner: AnyObject)
    /// Where the keyboard goes when the Mini closes.
    func dockFocusPage()
}

extension MiniDockHosting {
    func dockCardFrame(in page: NSRect) -> NSRect { MiniDockLayout.frame(in: page) }
    var dockCardRadius: CGFloat { Tokens.Radius.card }
    var dockCardColor: NSColor? { nil }
    var dockHasShadow: Bool { false }
    var dockSlidesPage: Bool { false }
    var dockPageOnRight: Bool { false }
    var dockFollowsParentLevel: Bool { false }
}

extension BrowserWindowController: MiniDockHosting {
    var dockParentWindow: NSWindow? { window }
    var dockPageView: NSView { root }
    var dockPageFrame: NSRect { root.cardFrame }
    var dockIsCovered: Bool { root.coversInPageMini || commandBarIsOut }
    var dockIsFullScreen: Bool { window?.styleMask.contains(.fullScreen) == true }

    func dockShowDim(owner: AnyObject, onClick: @escaping () -> Void) -> MiniPeekDimView? {
        let dim = MiniPeekDimView(color: Tokens.Color.peekScrim)
        dim.onClick = onClick
        root.showInPageMiniDim(dim, owner: owner)
        return dim
    }

    func dockHideDim(owner: AnyObject) { root.hideInPageMiniDim(owner: owner) }

    func dockFocusPage() {
        if let page = tabManager.selectedTab?.webView { window?.makeFirstResponder(page) }
    }
}

/// Runs its work once, whichever comes first: the animation's completion, or the deadline that backs it up.
@MainActor
private final class OneShot {
    private var work: (@MainActor () -> Void)?
    init(_ work: @escaping @MainActor () -> Void) { self.work = work }
    func run() {
        let work = self.work
        self.work = nil
        work?()
    }
}

/// Hears the section page's observer script in Zigzag's own script world: DOM, layout and scroll changes that can
/// move the section's element. Each Mini has its own handler name, so pages never share one.
@MainActor
final class MiniSectionPageObserver: NSObject, WKScriptMessageHandler {
    weak var owner: MiniWindowController?

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let owner, message.webView === owner.tab.webView else { return }
        owner.sectionPageChanged()
    }
}

final class MiniWindowController: NSWindowController, NSWindowDelegate, AsksToLeave {
    /// The last to be asked about a key: one nothing took goes by quietly (`QuietKeys`).
    override func noResponder(for eventSelector: Selector) {
        if QuietKeys.answer(eventSelector, NSApp.currentEvent) { return }
        super.noResponder(for: eventSelector)
    }

    /// Open ones, oldest first, for placing the next one and for extensions.
    private(set) static var all: [MiniWindowController] = [] { didSet { noteSwitchable() } }
    /// The one you're in, if any.
    static var key: MiniWindowController? { all.first { $0.window?.isKeyWindow == true } }
    /// Whether a Mini, or the edge sidebar's preview, has the tab's page out: it's seen, so it doesn't sleep.
    static func shows(_ tab: Tab) -> Bool { all.contains { $0.tab === tab && !$0.startedWithoutPage } }
    /// The pages of open standalone Minis, for the command bar: never one over a page or the edge preview (#304).
    static var switchable: [Tab] { all.filter(\.isSwitchable).map(\.tab) }
    /// The ones a window of this profile and private store lists, oldest first (#304).
    static func switchable(profile: Profile, privateStore: WKWebsiteDataStore?) -> [Tab] {
        switchable.filter { $0.homeProfile === profile && $0.privateStore === privateStore }
    }
    /// Sent once after standalone Minis open, close, dock, undock or move into a window (#304).
    static let switchableChanged = Signal<Void>()
    private static let switchableNote = Coalescer()
    private static func noteSwitchable() { switchableNote.schedule { switchableChanged.send() } }
    private var isSwitchable: Bool {
        presentation == .standalone && !isBorrowingPage && !isEndingBorrow && !movedOut && !isClosing && !isLeaving
            && window != nil && !tab.isClosed
    }

    /// The × in the sidebar's Mini list: closes it as its window's close button does, asking first if its page asks.
    @discardableResult
    static func close(tabID: UUID) -> Bool {
        guard let mini = all.first(where: { $0.tab.id == tabID && $0.isSwitchable }), let window = mini.window else { return false }
        _ = mini.windowShouldClose(window)
        return true
    }

    /// Switch to Mini: brings the standalone Mini showing that page forward, out of the Dock if minimized.
    @discardableResult
    static func bringForward(tabID: UUID) -> Bool {
        guard let mini = all.first(where: { $0.tab.id == tabID && $0.isSwitchable }), let window = mini.window else { return false }
        if NSApp.isHidden { NSApp.unhide(nil) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        if !NSApp.isActive { MiniLinkWake.activatingForOneWindow() }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        if let webView = mini.tab.webView { window.makeFirstResponder(webView) }
        return true
    }

    /// What the feature is called wherever Zigzag names it.
    static var name: String { String(localized: "Zigzag Mini", comment: "The name of Zigzag's small window for one page, without the sidebar (Arc called it Little Arc). Kept in Latin letters, like the app's name.") }

    let tab: Tab
    /// The part of the page this Mini keeps in view, followed as the page lays out (#784).
    private(set) var section: MiniSection?
    /// The address the section's element was found on: a reload keeps the section; navigating elsewhere ends it.
    private var sectionURL: URL?
    /// Whether the page has answered once, so its address is the section's (`sectionURL`).
    private(set) var sectionHasLoaded = false
    /// Counts sections shown and ended, so an answer from an older page can't frame a newer one.
    private var sectionGeneration = 0
    /// Where a follow is due, while the page is moving.
    private var followWork: DispatchWorkItem?
    /// The last measured element box and uniform scale applied as the crop.
    private var sectionBox: CGRect?
    private var sectionScale: CGFloat?
    /// The scale the section opened at, what `MiniSection.opening` chose for the element, restored by Actual Size.
    private var sectionOpeningScale: CGFloat = 1
    /// The whole-page zoom the section was laid over when its Mini opened: a private window's unsaved zoom, or the
    /// source site's own. Restored when the section ends.
    private var sectionRestoredZoom: CGFloat = 1
    /// The fixed CSS layout box the section's page copy is laid out at, frozen when the section opens so a `100vh`
    /// element can never grow the layout and feed its own size back into another reflow.
    private var sectionLayout: CGSize = .zero
    /// The room size the last crop was applied for, so resizes can scale relative to what is actually displayed.
    private var sectionRoomSize: CGSize = .zero
    /// A resize drag's scale, set by `windowWillResize` and applied by `windowDidResize`.
    private var sectionPendingResizeScale: CGFloat?
    /// Whether the next placement should put a scrollable target's own scroll at its top-left (the first placement
    /// after opening or a new document); later follows preserve the user's inner scroll.
    private var sectionNeedsInitialPlacement = true
    /// The render scale the page was last measured at. Text wraps differently at another one, so a new size measured
    /// after a change of scale is that, not the page's own doing.
    private var sectionMeasuredRender: CGFloat?
    /// Kept while it still covers the element, so its text's new wrapping doesn't ask for yet another scale (#1046).
    private var sectionHeldRender: CGFloat?
    /// Measurements in a row that changed the render scale again.
    private var sectionSettling = 0
    /// The scale the page was drawn at as a drag of the window's edge began; nil outside one.
    private var sectionDragScale: CGFloat?
    /// Set while the controller itself sets a programmatic section window frame, so `windowDidResize` doesn't read it
    /// as an external resize.
    private var sectionSettingFrame = false
    /// Counts follows, so a newer follow discards an older answer.
    private var followToken = 0
    /// This Mini's handler for the section page's observer script, unique so handlers never collide.
    private let sectionObserverName = "zigzagSectionChanged." + UUID().uuidString
    private lazy var sectionPageObserver: MiniSectionPageObserver = {
        let observer = MiniSectionPageObserver()
        observer.owner = self
        return observer
    }()
    /// The page whose document has the section observer running, and its message handler.
    private weak var sectionObservedWebView: BrowserWebView?
    /// A preview that started without its page, showing the tab's card. It ends when a click brings the page out here.
    private(set) var startedWithoutPage: Bool
    let root = MiniRootView()
    private var strip: MiniStripView { root.strip }
    /// The Mini is presented in a page: dimmed page, click-out and Esc, the same root and page.
    private(set) var presentation: MiniPresentation = .standalone { didSet { Self.noteSwitchable() } }
    /// Whether that presentation is in a page, kept as the name most of the code knows it by.
    var isDockedInPage: Bool { presentation == .inPage }
    /// How the chrome sits: above the page in a window of its own, or over it and out of the way until needed. Shared
    /// by every Mini variant, set as the window is made.
    private(set) var chromePresentation: MiniChromePresentation = .inWindow
    /// Whether this Mini keeps above other windows whenever it is a window of its own. In a page there is nothing to
    /// keep above; a variant that wants it sets this as it opens, and it applies on promotion too.
    var keepsOnTopAsWindow = false
    /// Hold the transient host while docked. Other hosts are owned by their browser window or sidebar.
    private(set) var popupHost: LinkPreviewHost?
    var isLinkPopup: Bool { popupHost != nil }
    /// Nil for ordinary Minis. Even an interactive Look Up preview keeps subsequent queries in this tab.
    var previewActivation: LinkPreviewActivation? { didSet { if previewActivation != nil { openedAsPreview = true } } }
    /// Look Up opened it: the guide's ⇧-click step isn't done by one.
    private(set) var openedAsPreview = false
    private var previewPress: NSPoint?

    /// Only click-to-open previews intercept primary clicks on page content.
    func handlePreviewClick(_ event: NSEvent) -> Bool {
        guard previewActivation == .singleClick else { return false }
        let point = event.locationInWindow
        switch event.type {
        case .leftMouseDown:
            previewPress = nil
            guard !event.modifierFlags.contains(.control), isPageContent(at: point) else { return false }
            previewPress = point
            return true
        case .leftMouseDragged:
            return previewPress != nil
        case .leftMouseUp:
            guard let start = previewPress else { return false }
            previewPress = nil
            if hypot(point.x - start.x, point.y - start.y) < 5,
               isPageContent(at: point) { openInZigzag() }
            return true
        default: return false
        }
    }

    private func isPageContent(at point: NSPoint) -> Bool {
        guard let view = tab.webView, let hit = root.hitTest(point), hit.isDescendant(of: view) else { return false }
        var current: NSView? = hit
        while let child = current, child !== view {
            if child is NSScroller { return false }
            current = child.superview
        }
        return true
    }

    private weak var dockedHost: (any MiniDockHosting)?
    /// Where the docked Mini sits on screen, kept for anything that asks while the child window is ordered out.
    private(set) var dockedScreenFrame: NSRect?
    /// The dim under the docked Mini.
    private var inPageMiniDim: MiniPeekDimView?
    /// The browser's chrome covers the page card (revealed sidebar, The Whole Screen's bar): the child is out.
    private(set) var isCoveredInDock = false
    /// The edge sidebar is tucking back in: the child stays out until it has finished.
    private var isSidebarTucking = false
    private var sidebarTuckWork: DispatchWorkItem?
    /// The browser window is going in or out of full screen: the child waits until it has landed.
    private var isTransitioningWithParent = false
    private var dockedParentObservers: [NSObjectProtocol] = []
    private var chromePointerToken: Any?
    /// Counts page slides, so an older slide's end doesn't clear a newer one's mask.
    private var pageSlideGeneration = 0
    /// The host clears its record when the docked Mini closes or is promoted.
    var onInPageMiniClosed: (() -> Void)?
    var onInPageMiniDetached: (() -> Void)?
    /// Where floating things go over the page: the link under the pointer, a site's question, a toast.
    var overlay: PassthroughView { root.overlay }
    private lazy var linkStatus = LinkStatusController(overlay: overlay)
    /// ⌘L: the browser window's own command bar, over the page's site.
    lazy var commandBar = CommandBarController(host: self)
    /// ⌘F: the find bar over the page.
    private var findBar: FindBarController {
        if let madeFindBar { return madeFindBar }
        let made = FindBarController(window: self)
        madeFindBar = made
        return made
    }
    /// Created lazily so closing a window without one doesn't create one.
    private var madeFindBar: FindBarController?
    private var tokens: [SignalToken] = []
    /// The page went into a browser window: closing this one must leave it alone.
    private var movedOut = false { didSet { Self.noteSwitchable() } }
    /// Sent once the page has left (into a browser window, or closed with the window), so questions over it go too.
    private let pageGone = Signal<Void>()
    /// Sent when the window becomes or stops being key, which shows or holds its page's queued question.
    private let promptFrontChanged = Signal<Void>()
    private var isClosing = false { didSet { Self.noteSwitchable() } }

    /// Questions waiting while the page can't show them (window not key or not visible); drives the edge glow.
    private var questionsWaitingForPage: Int {
        guard let window, !movedOut, !isClosing else { return 0 }
        guard PendingQuestions.waits(tabID: tab.id, isFront: window.isKeyWindow, windowVisible: window.isVisible) else { return 0 }
        return PendingQuestions.count(tabID: tab.id)
    }
    /// Fading away before it closes or moves into Zigzag: nothing more to do in it.
    private var isLeaving = false { didSet { Self.noteSwitchable() } }
    /// The borrowed page was given back early; this window is closing, not the tab.
    private var isEndingBorrow = false { didSet { Self.noteSwitchable() } }
    /// Opened for a link from another app.
    private var fromAnotherApp = false
    /// Opened from a link on a page (⇧-click, Open Link in Zigzag Mini): the window and tab it came from.
    private(set) weak var source: BrowserWindowController?
    private weak var sourceTab: Tab?
    private(set) var fromPage = false

    /// A page on loan from the screen-edge sidebar: the row's own tab, shown here live, with the page still in the
    /// browser's tab list. Closing this window gives the page back rather than closing the tab.
    private struct BorrowedPage {
        weak var host: (any TabHost)?
        let wasOutsideTabList: Bool
        weak var origin: NSView?
        var originFrame: NSRect
        weak var card: PageCardView?
        weak var browser: BrowserWindowController?
        /// When it came out, by `TabSleep.uptime`.
        let since = TabSleep.uptime
    }
    private var borrowed: BorrowedPage? { didSet { Self.noteSwitchable() } }
    /// You clicked into it, or it had the keyboard.
    private var hadKeyboard = false
    /// The pinned page this preview stands for while its live tab isn't open. The Mini owns its unloaded card; Open in
    /// brings the saved page up in the browser, as the pinned row does.
    private(set) var previewBookmark: Bookmark?
    /// The tab's changes, kept apart so a borrowed page stops reaching this window once it is given back.
    private var tabToken: SignalToken?
    /// What runs once the borrowed page's Picture in Picture or full screen has ended, for its page to go back.
    private var afterPresentation: (@MainActor () -> Void)?
    /// That wait is over, so what was waiting goes on without asking again.
    private var presentationWaitIsOver = false
    /// A card clicked, its page's Picture in Picture ending first.
    private var isEndingForCard = false
    /// The preview is showing a row's live tab rather than a page of its own.
    var isBorrowingPage: Bool { borrowed != nil }
    func isDocked(in host: any MiniDockHosting) -> Bool { dockedHost === host }
    /// The page beside the screen-edge sidebar: a row's own tab, or a pinned page that isn't open.
    var isEdgePreview: Bool { isBorrowingPage || isEndingBorrow || previewBookmark != nil }
    /// Extensions see it as a window: every Mini but the edge preview, whose page is a tab of the browser's.
    var isExtensionWindow: Bool { !isEdgePreview }
    /// The docked page is sliding away already: a second close would only restart it.
    var isLeavingDock: Bool { isLeaving }

    /// From a private window: its own store, nothing written down.
    var isPrivate: Bool { tab.isPrivate }

    /// Settings › Zigzag Mini: links from other apps open here instead of a tab, as in Little Arc. On by default.
    static var opensExternalLinks: Bool {
        get { opensExternalLinks(in: .standard) }
        set { UserDefaults.standard.set(newValue, forKey: "OpensExternalLinksInMini") }
    }

    /// The setting from `defaults`; on when unset.
    nonisolated static func opensExternalLinks(in defaults: UserDefaults) -> Bool {
        defaults.object(forKey: "OpensExternalLinksInMini") as? Bool ?? true
    }

    /// Whether a page another app hands over goes to Zigzag Mini: only web links, only with the setting on, and
    /// never before onboarding is done, whose first window is where you start.
    nonisolated static func takes(_ url: URL, settingOn: Bool, needsOnboarding: Bool) -> Bool {
        settingOn && !needsOnboarding && ["http", "https"].contains(url.scheme?.lowercased() ?? "")
    }

    /// Whether the note on the first external link is still to come.
    nonisolated static func needsLinksNote(in defaults: UserDefaults) -> Bool {
        !defaults.bool(forKey: "MiniLinksExplained")
    }

    /// The note answered: it never shows again, and Use Tabs Instead turns the setting off.
    nonisolated static func answerLinksNote(useTabs: Bool, in defaults: UserDefaults) {
        defaults.set(true, forKey: "MiniLinksExplained")
        if useTabs { defaults.set(false, forKey: "OpensExternalLinksInMini") }
    }

    /// Undo on the toast after Use Tabs Instead.
    nonisolated static func undoUseTabs(in defaults: UserDefaults) {
        defaults.set(true, forKey: "OpensExternalLinksInMini")
    }

    /// The note on the first external link, while it's up.
    private var linksNote: MiniLinksNote?

    /// On the first external link: what Zigzag Mini is, ⌘O, and the choice of tabs instead.
    private func explainLinks() {
        guard Self.needsLinksNote(in: .standard) else { return }
        // After the window's open animation.
        DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.Motion.enter * Tokens.Motion.debugSlowdown + 0.3) { [weak self] in
            guard let self, !self.movedOut, !self.isLeaving, !self.isClosing, Self.needsLinksNote(in: .standard),
                  !Self.all.contains(where: { $0.linksNote != nil }) else { return }
            let note = MiniLinksNote(accent: self.promptAccent)
            note.anchor = { [weak self] in
                guard let self, !self.strip.openButton.isHidden else { return nil }
                return self.overlay.convert(self.strip.openButton.bounds, from: self.strip.openButton)
            }
            note.onAnswer = { [weak self] useTabs in self?.answerLinksNote(useTabs: useTabs) }
            self.linksNote = note
            note.show(over: self.overlay)
        }
    }

    private func answerLinksNote(useTabs: Bool) {
        guard let note = linksNote else { return }
        linksNote = nil
        note.takeDown()
        Self.answerLinksNote(useTabs: useTabs, in: .standard)
        guard useTabs else { return }
        moveOut { target in
            Toast.show(String(localized: "Links from other apps will open as tabs.", comment: "Toast in the browser window after Use Tabs Instead on the note shown the first time a link from another app opened in Zigzag Mini. The page has moved into a tab."),
                       action: (String(localized: "Undo", comment: "Toast button"), { MiniWindowController.undoUseTabs(in: .standard) }),
                       duration: Toast.undoDuration, in: target)
        }
    }

    /// The page left or the window closed with the note up: it goes quietly, as Got It.
    private func settleLinksNote() {
        guard let note = linksNote else { return }
        linksNote = nil
        note.takeDown(instantly: true)
        Self.answerLinksNote(useTabs: false, in: .standard)
    }

    /// Opens at the last user-set size, as Little Arc does, never below the minimum; the default until then.
    static func size(remembered: NSSize?) -> NSSize {
        guard let remembered, remembered.width >= Tokens.Metric.miniWindowMinSize.width,
              remembered.height >= Tokens.Metric.miniWindowMinSize.height else { return Tokens.Metric.miniWindowSize }
        return NSSize(width: round(remembered.width), height: round(remembered.height))
    }

    /// The size after the last manual resize.
    private static var rememberedSize: NSSize? {
        get { UserDefaults.standard.string(forKey: "MiniWindowSize").map(NSSizeFromString) }
        set { UserDefaults.standard.set(newValue.map(NSStringFromSize), forKey: "MiniWindowSize") }
    }

    /// Size for the next window.
    static var openingSize: NSSize { size(remembered: rememberedSize) }

    // MARK: - Opening one

    /// The chrome mode a Mini of this presentation uses. Every standalone variant takes the one toolbar-hiding
    /// preference; an in-page Mini (the peek, section-in-page and edge preview) always overlays its chrome.
    static func chromeMode(for presentation: MiniPresentation,
                           autohidesChrome: Bool = MiniChromeAutohide.isOn) -> MiniChromePresentation {
        switch presentation {
        case .inPage: .overlay
        case .standalone: autohidesChrome ? .overlay : .inWindow
        }
    }

    /// Makes every Mini here and records it once, whatever opened it: a link, a moved tab, a page, the edge preview,
    /// or a relaunch. The shared presentation choice picks its chrome from the one preference; nothing per-variant.
    private static func make(tab: Tab, frame: NSRect, overFullScreen: Bool,
                             presentation: MiniPresentation = .standalone,
                             deferPage: Bool = false,
                             section: MiniSection? = nil,
                             sectionOpening: MiniSection.Opening? = nil,
                             sectionRestoredZoom: CGFloat? = nil) -> MiniWindowController {
        let controller = MiniWindowController(tab: tab, frame: frame, overFullScreen: overFullScreen,
                                              chrome: chromeMode(for: presentation), deferPage: deferPage,
                                              section: section, sectionOpening: sectionOpening,
                                              sectionRestoredZoom: sectionRestoredZoom)
        all.append(controller)
        return controller
    }

    /// Brings a made Mini in the one way every variant does: docked when the host takes it, otherwise as a window of
    /// its own. The page has the keyboard before the window comes forward where that matters, so WebKit doesn't take
    /// it for a Tab from the end and scroll to the page's last link.
    @discardableResult
    private static func present(_ controller: MiniWindowController, from origin: NSRect? = nil,
                                focusesPage: Bool = true, focusBeforeAppear: Bool = true,
                                dockedIn host: (any MiniDockHosting)? = nil,
                                quiet: Bool = false, reveal: Bool = true,
                                notifiesExtensions: Bool = true,
                                appearsWhenNotDocked: Bool = true) -> MiniWindowController {
        if let host {
            controller.attachDocked(in: host, quiet: quiet, reveal: reveal)
            if controller.isDockedInPage {
                if notifiesExtensions, #available(macOS 15.4, *) { ExtensionCenter.pageWindowOpened(controller) }
                return controller
            }
            // No host window to be a child of after all: carry on as the standalone Mini, as if it had never docked.
            // Its chrome follows the standalone choice again, not the docked overlay it was made for.
            controller.setChromePresentation(chromeMode(for: .standalone))
            guard appearsWhenNotDocked else { return controller }
        }
        if focusesPage, focusBeforeAppear, let webView = controller.tab.webView {
            controller.window?.makeFirstResponder(webView)
        }
        controller.appear(from: origin)
        if notifiesExtensions, #available(macOS 15.4, *) { ExtensionCenter.pageWindowOpened(controller) }
        if focusesPage, !focusBeforeAppear, let webView = controller.tab.webView {
            controller.window?.makeFirstResponder(webView)
        }
        return controller
    }

    /// Opens one on `url`. `origin`: where it grows from (the quick open bar); without it, screen center, cascaded
    /// below existing ones. `httpFallback`: `url` is https for a scheme-less address, retried over http if unreachable
    /// (`CommandRanker.Destination`).
    @discardableResult
    static func open(url: URL, isSearch: Bool = false, from origin: NSRect? = nil, overFullScreen: Bool? = nil, fromAnotherApp: Bool = false,
                     httpFallback: Bool = false) -> MiniWindowController {
        let screen = origin.flatMap { o in NSScreen.screens.first { $0.frame.intersects(o) } } ?? NSApp.keyWindow?.screen ?? NSScreen.main
        let area = screen?.visibleFrame ?? NSRect(origin: .zero, size: Tokens.Metric.windowDefaultSize)
        let size = openingSize
        let frame = origin.map { Self.frame(size: size, under: $0, in: area) }
            ?? Self.frame(size: size, in: area, taken: Self.all.compactMap { $0.window?.frame })
        let tab = Tab(url: url, spaceID: space(for: url, fromAnotherApp: fromAnotherApp))
        tab.isSearchTab = isSearch
        // Before the window is created, since it loads during setup.
        tab.firstLoad.httpFallback = httpFallback
        let controller = make(tab: tab, frame: frame,
                              overFullScreen: overFullScreen ?? (NSApp.keyWindow?.styleMask.contains(.fullScreen) == true))
        Diagnostics.note("Zigzag Mini opened", site: url.host())
        present(controller, from: origin, focusBeforeAppear: false)
        if fromAnotherApp {
            // From a link in another app, as Little Arc: only this window comes forward, the browser windows stay
            // where they were, and closing it goes back to the app the link came from.
            controller.fromAnotherApp = true
            controller.returnTo = AppSwitching.lastOtherApp
            if !NSApp.isActive, !ZigzagApplication.staysBehind { NSRunningApplication.current.activate(options: []) }
            MiniLinkWake.linkOpenedInMini()
            controller.explainLinks()
        }
        return controller
    }

    /// Open in Zigzag Mini, from a tab's menu or a tab ⌥-dragged out of every window: the tab's page, live (the same
    /// history, nothing reloads), in a Zigzag Mini window of its own, as if it had been opened there. It wears the
    /// tab's space. The tab has already left the list (`TabManager.release`). `browser`: the window it came from,
    /// which it opens over the middle of; `point`: where on screen it was let go, which its strip's middle goes to.
    /// An installed app's link opens here too, in a tab made for it.
    @discardableResult
    static func open(moving tab: Tab, from browser: NSWindow?, at point: NSPoint? = nil) -> MiniWindowController {
        let screen = point.flatMap { p in NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } } ?? browser?.screen ?? NSScreen.main
        let area = screen?.visibleFrame ?? NSRect(origin: .zero, size: Tokens.Metric.windowDefaultSize)
        let size = openingSize
        let taken = Self.all.compactMap { $0.window?.frame }
        let frame = point.map { Self.frame(size: size, under: NSRect(origin: $0, size: .zero), in: area) }
            ?? Self.frame(size: size, in: area, taken: taken, around: browser.map { NSPoint(x: $0.frame.midX, y: $0.frame.midY) })
        tab.pageHolder?.removeFromSuperview()
        let controller = make(tab: tab, frame: frame,
                              overFullScreen: browser?.styleMask.contains(.fullScreen) == true)
        Diagnostics.note("Zigzag Mini opened", site: tab.url?.host())
        present(controller)
        return controller
    }

    /// The space a new one opens in, and so its profile: a link from another app goes to its site's space (#884),
    /// anything else to the front window's.
    static func space(for url: URL, fromAnotherApp: Bool) -> UUID {
        if fromAnotherApp, let routed = Library.shared.routedSpace(for: url) { return routed }
        return MiniQuickOpen.space.id
    }

    /// The browser window's page area in screen coordinates, for choosing the screen a Mini opens on.
    private static func pageOnScreen(in browser: BrowserWindowController) -> NSRect? {
        guard let window = browser.window else { return nil }
        return window.convertToScreen(browser.root.convert(browser.root.cardFrame, to: nil))
    }

    /// The screen holding the page the Mini comes from, so the opening size and the frame are computed for the same
    /// screen's usable area.
    private static func screen(over page: NSRect?, fallback: NSWindow?) -> NSScreen? {
        page.flatMap { p in NSScreen.screens.first { $0.frame.contains(NSPoint(x: p.midX, y: p.midY)) } }
            ?? fallback?.screen ?? NSScreen.main
    }

    /// Opens one keeping part of the page in view, from the page's menu (Open Section in Zigzag Mini), as Firefox's
    /// Mini Window does (#784): a window of its own above other windows, the same Mini, root and page as any other.
    @discardableResult
    static func open(section: MiniSection, from url: URL?, in browser: BrowserWindowController, opener: Tab?) -> MiniWindowController {
        let screen = Self.screen(over: pageOnScreen(in: browser), fallback: browser.window)
        let overlays = chromeMode(for: .standalone) == .overlay
        let opening = MiniSection.opening(for: section.size, on: screen?.visibleFrame.size, overlaysChrome: overlays)
        let restoredZoom = opener?.webView?.pageZoom ?? url.map { ZoomLevels.zoom(for: $0) } ?? 1
        let controller = open(fromPage: url, configuration: nil, opener: opener, in: browser,
                              size: opening.size, section: section, sectionOpening: opening,
                              sectionRestoredZoom: restoredZoom)
        if let window = controller.window { KeepOnTop.set(true, for: window) }
        return controller
    }

    /// A Look Up in a standalone Mini may have no browser window. Keep its space and private store
    /// without creating a browser window until the user actually opens the page as a tab.
    @discardableResult
    static func openLinkPopup(_ url: URL, from opener: Tab, in browser: BrowserWindowController?,
                              host: LinkPreviewHost) -> MiniWindowController {
        let tab = Tab(url: url, spaceID: opener.spaceID)
        tab.privateStore = opener.privateStore
        tab.opener = opener
        tab.firstLoad.sender = .page
        let frame = NSRect(origin: .zero, size: host.dockCardFrame(in: host.dockPageFrame).size)
        let mini = make(tab: tab, frame: frame, overFullScreen: host.dockIsFullScreen, presentation: .inPage)
        mini.fromPage = true
        mini.source = browser
        mini.sourceTab = opener
        mini.popupHost = host
        mini.previewActivation = LinkPreviewPresentation.popover.activation()
        Diagnostics.note("Zigzag Mini opened", site: url.host(), "beside a link", isPrivate: tab.isPrivate)
        // Interactive pages need the first drag for selection. A click-to-open preview leaves focus with its source.
        present(mini, dockedIn: host, quiet: mini.previewActivation != .interactive)
        host.watch(mini)
        return mini
    }

    /// Opens one for a link on a page (⇧-click, Open Link in Zigzag Mini), over the middle of that window's page, in the
    /// page's profile and space, private from a private window. With a configuration (from WebKit), the page keeps its
    /// opener and the returned controller's web view is the one WebKit asked for. `section`: opens it already framed
    /// and laid out at its source viewport before the page loads, so the site never lays out at the Mini's size.
    @discardableResult
    static func open(fromPage url: URL?, configuration: WKWebViewConfiguration?, opener: Tab?, in browser: BrowserWindowController,
                     by sender: Tab.LoadSender = .page, dockedIn: BrowserWindowController? = nil,
                     size: NSSize? = nil, section: MiniSection? = nil,
                     sectionOpening: MiniSection.Opening? = nil,
                     sectionRestoredZoom: CGFloat? = nil) -> MiniWindowController {
        let window = browser.window
        let root = browser.root
        let page = Self.pageOnScreen(in: browser)
        let screen = Self.screen(over: page, fallback: window)
        let area = screen?.visibleFrame ?? NSRect(origin: .zero, size: Tokens.Metric.windowDefaultSize)
        let frame = Self.frame(size: size ?? openingSize, in: area, taken: all.compactMap { $0.window?.frame },
                               around: page.map { NSPoint(x: $0.midX, y: $0.midY) })
        // With a configuration from the page that opened it, it's in that page's profile, so in its space.
        let spaceID = (configuration != nil ? opener?.spaceID : nil) ?? browser.tabManager.currentSpaceID
        let tab = Tab(url: url, spaceID: spaceID, configuration: configuration)
        tab.privateStore = browser.tabManager.privateStore
        tab.opener = opener
        tab.firstLoad.sender = sender
        let controller = make(tab: tab, frame: frame,
                              overFullScreen: window?.styleMask.contains(.fullScreen) == true,
                              presentation: dockedIn != nil ? .inPage : .standalone,
                              section: section, sectionOpening: sectionOpening,
                              sectionRestoredZoom: sectionRestoredZoom)
        controller.fromPage = true
        controller.source = browser
        controller.sourceTab = opener
        Diagnostics.note("Zigzag Mini opened", site: url?.host(), "from a page", isPrivate: tab.isPrivate)
        return present(controller, dockedIn: dockedIn)
    }

    /// Opens a Mini for a row's page, docked in the host. The page is on loan: closing the Mini gives it back to the
    /// browser rather than closing the tab. `deferPage`: the Mini shows the page's card and never loads or moves the
    /// page until the card is clicked.
    static func openPreview(of tab: Tab, from browser: BrowserWindowController,
                            dockedIn edge: any MiniDockHosting, reveal: Bool = true,
                            deferPage: Bool = false) -> MiniWindowController? {
        // Zigzag's own pages are pages too: the scheme handler serves them into a web view like any other, so a Mini
        // can hold one. Which schemes preview is `EdgeLensPolicy`'s call, not this guard's. A page still presenting
        // its video can't move: only its card comes out.
        let presenting = EdgeLensPolicy.presentation(of: tab)
        guard let url = tab.url, !tab.isPrivate, EdgeLensPolicy.previews(url: url), presenting != .fullScreen,
              deferPage || presenting != .pictureInPicture else { return nil }
        // In a browser's page card the page is the card's; a Mini has borrowed it. The preview's page must go home
        // before it is borrowed again, even if this Mini is still folding away. If that old preview is still ending
        // the page's Picture in Picture, its page can't be borrowed until the wait finishes (#1017).
        var home = tab.host
        if let old = tab.host as? MiniWindowController {
            let lent = old.borrowed?.host
            old.endBorrowingNow()
            if old.isBorrowingPage {
                guard deferPage else { return nil }
                home = lent
            } else {
                home = tab.host
            }
        }
        let holder = tab.pageHolder
        let borrow = BorrowedPage(host: home, wasOutsideTabList: tab.isOutsideTabList,
                                  origin: holder?.superview, originFrame: holder?.frame ?? .zero,
                                  card: Self.card(holding: holder), browser: browser)
        // The page is laid out once, at the pill's size, as the in-page preview does: it goes into the Mini after the
        // Mini already has the page's room, never at the remembered window's size to be resized after it is visible.
        let room = edge.dockCardFrame(in: edge.dockPageFrame).size
        let size = room.width > 1 && room.height > 1 ? room : openingSize
        let controller = make(tab: tab, frame: NSRect(origin: .zero, size: size), overFullScreen: false,
                              presentation: .inPage, deferPage: deferPage)
        controller.fromPage = true
        controller.source = browser
        controller.sourceTab = tab
        controller.borrowed = borrow
        // The row keeps its place in the list: the Mini has its page, not its tab.
        controller.tab.isOutsideTabList = borrow.wasOutsideTabList
        // A running page behind its card is still in the browser window: what it asks for stays there.
        if deferPage, tab.isLoaded { tab.host = home }
        Diagnostics.note("Zigzag Mini opened", site: url.host(), "from the edge sidebar")
        present(controller, dockedIn: edge, quiet: true, reveal: reveal,
                notifiesExtensions: false, appearsWhenNotDocked: false)
        guard controller.isDockedInPage else {
            all.removeAll { $0 === controller }
            controller.window?.close()
            return nil
        }
        // A borrowed page is the browser's tab already: extensions hear nothing for a preview that only glances at it.
        return controller
    }

    /// Ends any Picture in Picture or full screen on the borrowed page before its holder is given back to its tab:
    /// moving a presenting web view breaks WebKit's video layer (#985, #1017). True: `next` runs once it has ended, or
    /// after `EdgeLensPolicy.endingLimit`. Asked again meanwhile, `replaces` says which of the two runs.
    private func endPresentationBeforeMoving(replaces: Bool, then next: @escaping @MainActor () -> Void) -> Bool {
        guard isBorrowingPage, !startedWithoutPage, !tab.isClosed, !presentationWaitIsOver else { return false }
        if afterPresentation != nil {
            if replaces { afterPresentation = next }
            return true
        }
        guard EdgeLensPolicy.presentation(of: tab) != .none else { return false }
        afterPresentation = next
        EdgeLensPolicy.endPresentation(of: tab) { [weak self] ended in
            guard let self, let next = self.afterPresentation else { return }
            self.afterPresentation = nil
            self.presentationWaitIsOver = true
            next()
            // One that wouldn't end isn't waited for twice.
            self.presentationWaitIsOver = !ended
        }
        return true
    }

    /// Runs `move` once a card's page can leave the browser window: at once, or after its Picture in Picture ends. A
    /// page in full screen, or whose Picture in Picture doesn't end, stays where it is.
    private func whenCardPageCanMove(_ move: @escaping @MainActor () -> Void) {
        guard !isEndingForCard else { return }
        switch EdgeLensPolicy.presentation(of: tab) {
        case .none: move()
        case .fullScreen: return
        case .pictureInPicture:
            isEndingForCard = true
            EdgeLensPolicy.endPresentation(of: tab, cancelOnFullScreen: true) { [weak self] ended in
                guard let self else { return }
                self.isEndingForCard = false
                // Put away or closed meanwhile: the page stays in its tab.
                guard ended, self.startedWithoutPage, self.isDockedInPage, !self.isLeaving, !self.isClosing, !self.tab.isClosed else { return }
                // Another presentation can start while WebKit closes the first one.
                guard EdgeLensPolicy.presentation(of: self.tab) == .none else { return }
                move()
            }
        }
    }

    /// The card's page comes out in its place, borrowed from where it is now, `first` done to it on the way. False:
    /// another preview still has it.
    private func bringOutCardPage(first: (() -> Void)? = nil) -> Bool {
        if let borrowed, tab.host !== self {
            if let old = tab.host as? MiniWindowController {
                old.endBorrowingNow()
                if old.isBorrowingPage { return false }
            }
            let holder = tab.pageHolder
            self.borrowed = BorrowedPage(host: tab.host, wasOutsideTabList: borrowed.wasOutsideTabList,
                                         origin: holder?.superview, originFrame: holder?.frame ?? .zero,
                                         card: Self.card(holding: holder), browser: borrowed.browser)
            tab.host = self
        }
        startedWithoutPage = false
        first?()
        // `showPage` takes the card away and puts the page card where it was; `ensureWebView` wakes the tab.
        showPage()
        return true
    }

    /// Opens the card for a pinned page that has no live tab yet, as a preview of its saved page beside the edge
    /// sidebar. Nothing loads or wakes; a click on the card or Open in brings the saved page up there.
    static func openPreview(of bookmark: Bookmark, from browser: BrowserWindowController,
                            dockedIn edge: any MiniDockHosting, reveal: Bool = true) -> MiniWindowController? {
        let url = bookmark.url
        guard !browser.tabManager.isPrivate, EdgeLensPolicy.previews(url: url) else { return nil }
        let space = Library.shared.spaceID(ofBookmark: bookmark.id) ?? browser.tabManager.currentSpaceID
        let tab = Tab(url: bookmark.url, title: bookmark.title, spaceID: space)
        tab.customIcon = bookmark.icon
        let room = edge.dockCardFrame(in: edge.dockPageFrame).size
        let size = room.width > 1 && room.height > 1 ? room : openingSize
        let controller = make(tab: tab, frame: NSRect(origin: .zero, size: size), overFullScreen: false,
                              presentation: .inPage, deferPage: true)
        controller.fromPage = true
        controller.source = browser
        controller.previewBookmark = bookmark
        Diagnostics.note("Zigzag Mini opened", site: url.host(), "from the edge sidebar")
        present(controller, dockedIn: edge, quiet: true, reveal: reveal,
                notifiesExtensions: false, appearsWhenNotDocked: false)
        guard controller.isDockedInPage else {
            all.removeAll { $0 === controller }
            controller.window?.close()
            return nil
        }
        return controller
    }

    /// Gives the borrowed page back to its tab, in the card showing it now: the one it came from, or one that
    /// selected its tab while the preview had it.
    private func giveBackBorrowedPage() {
        guard let borrowed else { return }
        let page = tab
        self.borrowed = nil
        tabToken?.cancel()
        tabToken = nil
        // A card preview never took the page in: it is wherever it was.
        if !page.isClosed, let holder = page.pageHolder, holder.isDescendant(of: root) || holder.window === window {
            holder.removeFromSuperview()
            let came = borrowed.card.flatMap { $0.webView == nil || $0.webView === page.webView ? $0 : nil }
            if let card = came ?? borrowed.browser?.root.paneCards.first(where: { $0.webView === page.webView }) {
                // The card still counts the page as its own, but the holder left with the borrow: show it again.
                if card.webView === page.webView { card.show(nil) }
                if card.shownElsewhere == nil || card.shownElsewhere === page { card.show(page.webView) }
            } else if let origin = borrowed.origin {
                holder.frame = borrowed.originFrame
                holder.onDockedRoomChange = nil
                origin.addSubview(holder)
                origin.needsLayout = true
            }
        }
        page.isOutsideTabList = borrowed.wasOutsideTabList
        // Behind its card the page never left its host, or another preview has it by now.
        if page.host == nil || page.host === self { page.host = borrowed.host }
        // Seen here until now, unless only its card was out. One the pointer only passed wasn't used.
        guard !startedWithoutPage, !page.isClosed else { return }
        page.lastSeen = TabSleep.uptime
        if EdgePreviewHoverPolicy.wasUsed(out: TabSleep.uptime - borrowed.since, hadKeyboard: hadKeyboard) { page.markActivated() }
    }

    /// The page card a tab's holder is in, whichever pane of a split it is.
    private static func card(holding holder: PageHolder?) -> PageCardView? {
        var view = holder?.superview
        while let current = view {
            if let card = current as? PageCardView { return card }
            view = current.superview
        }
        return nil
    }

    /// Whether Expand can take the row's tab out of the browser's list.
    private var canCommitBorrowedPage: Bool {
        // A pinned page's or favorite's tab stays with the sidebar (`TabManager.release`).
        guard let browser = borrowed?.browser, !tab.isClosed, tab.bookmarkID == nil else { return false }
        return browser.tabManager.tab(with: tab.id) === tab
    }

    /// Expand with a borrowed page: the row's tab leaves the browser's list and this Mini keeps it for good, so
    /// closing the standalone window closes the page, as any Zigzag Mini does.
    private func commitBorrowedPage() -> Bool {
        guard canCommitBorrowedPage, let browser = borrowed?.browser else { return false }
        guard browser.tabManager.release(tab) != nil else { return false }
        self.borrowed = nil
        tab.host = self
        tab.isOutsideTabList = true
        sourceTab = nil
        if #available(macOS 15.4, *) { ExtensionCenter.pageWindowOpened(self) }
        return true
    }

    /// Expanded from a pinned page's card: an ordinary Mini of its own from now on, its page running.
    private func adoptBookmarkPreview() {
        previewBookmark = nil
        if startedWithoutPage {
            startedWithoutPage = false
            showPage()
        }
        if #available(macOS 15.4, *) { ExtensionCenter.pageWindowOpened(self) }
    }

    // MARK: The docked page's slide

    /// The side the last docked fold was asked to come from: `true` the right. Read by tests and the debug bridge.
    private(set) var lastRevealFromRight: Bool?

    /// Uncovers the docked page from the sidebar's side. Its layout is already the final one, so a live page doesn't
    /// reflow through the slide; the window's shadow comes back once the page is whole.
    func revealDockedPage(fromRight: Bool, then done: (() -> Void)? = nil) {
        lastRevealFromRight = fromRight
        guard dockedHost?.dockSlidesPage == true, !Tokens.Motion.reduceMotion,
              let rootLayer = root.layer, root.bounds.width > 1 else {
            done?()
            return
        }
        pageSlideGeneration += 1
        let generation = pageSlideGeneration
        let size = root.bounds.size
        let mask = pageSlideMask(fromRight: fromRight, size: size, width: 0)
        rootLayer.mask = mask
        window?.hasShadow = false
        // The page has just come from another card at another size. WebKit repaints it on its own schedule, so the
        // fold waits for a frame at the new size before it opens: otherwise the first part it uncovers is the old
        // layout, and the page visibly reflows under the fold.
        whenPageHasLaidOut { [weak self] in
            guard let self, self.pageSlideGeneration == generation else { done?(); return }
            self.slidePageIn(mask: mask, size: size, duration: Tokens.Motion.Role.drawer.duration(entering: true),
                             generation: generation, done: done)
        }
    }

    /// One frame of the page at its new size, or a short wait if WebKit can't say: two animation frames after saying
    /// so, the page has been laid out and drawn in the room it now has.
    private func whenPageHasLaidOut(_ done: @escaping @MainActor () -> Void) {
        guard !startedWithoutPage, let webView = tab.webView else {
            done()
            return
        }
        var laidOut = false
        let once = {
            guard !laidOut else { return }
            laidOut = true
            done()
        }
        let script = "await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r)));"
        webView.callAsyncJavaScript(script, arguments: [:], in: nil, in: .defaultClient) { _ in
            MainActor.assumeIsolated { once() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
            MainActor.assumeIsolated { once() }
        }
    }

    /// Once the page has laid out: the fold opens over it, then `done` when it is covered.
    private func slidePageIn(mask: CALayer, size: NSSize, duration: TimeInterval, generation: Int,
                             done: (() -> Void)?) {
        let slide = CABasicAnimation(keyPath: "bounds.size.width")
        slide.fromValue = 0
        slide.toValue = size.width
        slide.duration = duration
        slide.timingFunction = Tokens.Motion.Role.drawer.timing
        mask.add(slide, forKey: "pageSlideIn")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.bounds = CGRect(origin: .zero, size: size)
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.pageSlideGeneration == generation else { done?(); return }
                self.root.layer?.mask = nil
                self.window?.hasShadow = self.dockedHost?.dockHasShadow ?? false
                done?()
            }
        }
    }

    /// Covers the docked page from the sidebar's side, then runs `done`; the window closes there. The page stays at
    /// its final layout the whole way, so a live page doesn't reflow as it goes.
    func concealDockedPage(fromRight: Bool, then done: @escaping @MainActor () -> Void) {
        guard dockedHost?.dockSlidesPage == true, !Tokens.Motion.reduceMotion,
              let window, window.isVisible, window.alphaValue > 0.001,
              let rootLayer = root.layer, root.bounds.width > 1 else {
            done()
            return
        }
        pageSlideGeneration += 1
        let generation = pageSlideGeneration
        let size = root.bounds.size
        // Still coming out, it goes back from as far as it is; whole, it has no mask (#1057).
        let shown = rootLayer.mask.map { $0.presentation()?.bounds.width ?? $0.bounds.width } ?? size.width
        let mask = pageSlideMask(fromRight: fromRight, size: size, width: shown)
        rootLayer.mask = mask
        window.hasShadow = false
        let duration = Tokens.Motion.Role.drawer.duration(entering: false)
        let slide = CABasicAnimation(keyPath: "bounds.size.width")
        slide.fromValue = shown
        slide.toValue = 0
        slide.duration = duration
        slide.timingFunction = Tokens.Motion.Role.drawer.timing
        mask.add(slide, forKey: "pageSlideOut")
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        mask.bounds = CGRect(x: 0, y: 0, width: 0, height: size.height)
        CATransaction.commit()
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            MainActor.assumeIsolated {
                // `endBorrowingNow` has already finished it; the fold's own finish would focus and close it again.
                guard let self, self.pageSlideGeneration == generation || !self.isEndingBorrow else { return }
                done()
            }
        }
    }

    private func pageSlideMask(fromRight: Bool, size: NSSize, width: CGFloat) -> CALayer {
        let mask = CALayer()
        mask.backgroundColor = NSColor.black.cgColor
        // Anchored at the sidebar's side: the covered part stays beside it and the page grows away from it.
        mask.anchorPoint = CGPoint(x: fromRight ? 1 : 0, y: 0.5)
        mask.position = CGPoint(x: fromRight ? size.width : 0, y: size.height / 2)
        mask.bounds = CGRect(x: 0, y: 0, width: width, height: size.height)
        return mask
    }

    // MARK: - In the page

    /// Presents this Mini in `host`'s page area. The Mini keeps its own window, root, tab and web view: only the
    /// presentation changes. Its window becomes a borderless child of the host's window, bound to that page area, so
    /// menus, `window.close()`, questions, find and the command bar all see the right window while it looks like part
    /// of the page. `quiet`: shown without taking the keyboard, as the edge sidebar's preview is.
    func attachDocked(in host: any MiniDockHosting, quiet: Bool = false, reveal: Bool = true) {
        guard let window, let parent = host.dockParentWindow else { return }
        presentation = .inPage
        dockedHost = host
        setChromePresentation(isLinkPopup ? .inWindow : Self.chromeMode(for: .inPage))
        strip.trafficLightsWidth = 0
        refreshStrip()
        if let dim = host.dockShowDim(owner: self, onClick: { [weak self] in self?.closeInPage(asking: true) }) {
            inPageMiniDim = dim
        }
        // A borderless child over the page area: no title bar, never a main window or one to manage. The edge preview
        // keeps the old page card's shadow; the in-page peek stands on the page without one.
        window.styleMask = [.borderless]
        (window as? BrowserWindow)?.isOverlayChild = true
        window.collectionBehavior = [.fullScreenAuxiliary, .transient, .ignoresCycle]
        window.minSize = .zero
        window.level = host.dockFollowsParentLevel ? parent.level : .normal
        window.hasShadow = host.dockHasShadow
        window.animationBehavior = .none
        window.isMovableByWindowBackground = false
        window.isExcludedFromWindowsMenu = true
        window.tabbingMode = .disallowed
        root.popupShadow = isLinkPopup
        root.pageOverlayRadius = host.dockCardRadius
        root.pageOverlayColor = host.dockCardColor
        root.isPageOverlay = true
        root.autoresizingMask = [.width, .height]
        parent.addChildWindow(window, ordered: .above)
        observeDockedParent()
        layoutInDock(force: true)
        if quiet {
            window.orderFront(nil)
        } else {
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(tab.webView)
        }
        if host.dockSlidesPage, reveal {
            root.layoutSubtreeIfNeeded()
            revealDockedPage(fromRight: host.dockPageOnRight)
        }
    }

    /// The page area moved or resized: keep the same share of it. While the host's chrome is over it, or the window is
    /// going in or out of full screen, the child is ordered out, since a separate window is composited above the whole
    /// parent and cannot be covered by a sibling view.
    func layoutInDock(force: Bool = false) {
        guard isDockedInPage, let host = dockedHost, let window, let parent = host.dockParentWindow else { return }
        let card = host.dockCardFrame(in: host.dockPageFrame)
        let screen = parent.convertToScreen(host.dockPageView.convert(card, to: nil))
        dockedScreenFrame = screen
        guard !isTransitioningWithParent else { return }
        if force || window.frame != screen { window.setFrame(screen, display: false) }
        let covered = host.dockIsCovered || isSidebarTucking
        guard covered != isCoveredInDock || force else { return }
        isCoveredInDock = covered
        if covered {
            window.orderOut(nil)
        } else if window.parent !== parent {
            // AppKit detaches a child window when it is ordered out.
            parent.addChildWindow(window, ordered: .above)
        } else {
            window.orderFront(nil)
        }
    }

    /// Takes the Mini out of the page only if `owner` still owns the slot.
    func unembed(owner: AnyObject) {
        dockedHost?.dockHideDim(owner: owner)
        inPageMiniDim = nil
    }

    /// Reuse the same tab and child window when switching from a link popover to an interactive page Mini.
    func expandPopupInPage() {
        guard let popupHost, let browser = source, let opener = sourceTab, !isLeaving,
              browser.window === popupHost.page.window, browser.inPageMini.record == nil,
              browser.tabManager.shownTabs.contains(where: { $0 === opener }) else { return }
        releaseDock()
        previewActivation = .interactive
        attachDocked(in: browser)
        browser.inPageMini.adopt(self, from: opener)
    }

    /// Expands the docked Mini into its own window, with the same root, tab and web view.
    func promoteFromPage() {
        guard isDockedInPage, !isLeaving, let window else { return }
        // A borrowed page's tab leaves the browser's list here: the standalone Mini owns it from now on.
        if isBorrowingPage {
            guard canCommitBorrowedPage else { return }
            // From a card, its page comes out first: an independent Mini has a running page.
            if startedWithoutPage {
                whenCardPageCanMove { [weak self] in
                    guard let self, self.bringOutCardPage() else { return }
                    self.promoteFromPage()
                }
                return
            }
            guard commitBorrowedPage() else { return }
        }
        if previewBookmark != nil { adoptBookmarkPreview() }
        let card = window.frame
        endDockPresentation()
        let size = NSSize(width: card.width, height: card.height + Tokens.Metric.miniStripHeight)
        window.setFrame(window.frameRect(forContentRect: NSRect(origin: card.origin, size: size)), display: true)
        onInPageMiniDetached?()
        // The edge panel is nonactivating and may be the only part of Zigzag in front: a Mini ordered normally would
        // stay behind the app that was in front, and the panel leaving would look like the page was lost. It shows
        // regardless; a click into it activates Zigzag as any window's would.
        if NSApp.isActive {
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }
        window.makeFirstResponder(tab.webView)
    }

    /// Closes the docked Mini and its page, and gives the keyboard back to the page it was over. The window closes
    /// first, so the page still exists when the extension host hears `tabClosed`; the window's own close closes the page.
    /// `asking`: you closed it (Esc, ⌘W, a click on the dim), so a page with changes it may lose asks first, as
    /// closing its window does; Stay keeps it.
    @discardableResult
    func closeInPage(focusBack: Bool = true, animated: Bool = true, asking: Bool = false, fromBack: Bool = false) -> Bool {
        guard isDockedInPage, !isLeaving, let host = dockedHost, let window else { return false }
        if asking {
            askToClosePage { [weak self] leaves in
                guard leaves else { return }
                self?.closeInPage(focusBack: focusBack, animated: animated, fromBack: fromBack)
            }
            return true
        }
        // A borrowed page still presenting its video ends it first, while the page is still in this window.
        if endPresentationBeforeMoving(replaces: false, then: { [weak self] in
            guard let self, self.isDockedInPage, !self.isClosing, !self.isLeaving else { return }
            self.closeInPage(focusBack: focusBack && animated, animated: animated)
        }) {
            // Asked to go at once: out of sight now, its page following.
            if !animated {
                if focusBack { host.dockFocusPage() }
                window.orderOut(nil)
            }
            return true
        }
        isLeaving = true
        let finish: @MainActor () -> Void = { [weak self, weak host, weak window] in
            guard let self else { return }
            if focusBack { host?.dockFocusPage() }
            self.endDockPresentation()
            window?.close()
        }
        // The edge preview slides its page back behind the sidebar first; the host hears once it has gone.
        if animated, host.dockSlidesPage, window.isVisible {
            concealDockedPage(fromRight: host.dockPageOnRight) { [weak self] in
                guard let self else { return }
                self.onInPageMiniClosed?()
                finish()
            }
            return true
        }
        onInPageMiniClosed?()
        // A popup has no dim. Back still takes the whole surface away, including its toolbar.
        if animated, fromBack || inPageMiniDim != nil {
            inPageMiniDim?.passesClicks = true
            fadeAway(scale: fromBack ? 0.82 : 1, then: finish)
        } else {
            finish()
        }
        return true
    }

    func endBorrowingNow() {
        guard isBorrowingPage || previewBookmark != nil else { return }
        if endPresentationBeforeMoving(replaces: true, then: { [weak self] in self?.endBorrowingNow() }) { return }
        // The page is about to be borrowed again: finish this Mini now, not when its fold would have ended, or it
        // gives the page back under the new Mini and leaves the tab without a host.
        pageSlideGeneration += 1
        isEndingBorrow = true
        isLeaving = true
        onInPageMiniClosed = nil
        onInPageMiniDetached = nil
        if isBorrowingPage { giveBackBorrowedPage() }
        releaseDock()
        window?.close()
    }

    /// Lets go of the docked presentation without making the window a standalone one again: it is closing.
    private func releaseDock() {
        resetBackPull(animated: false)
        popupHost?.stop()
        popupHost = nil
        previewActivation = nil
        previewPress = nil
        if let window {
            window.parent?.removeChildWindow(window)
            window.acceptsMouseMovedEvents = false
        }
        removeChromePointerMonitor()
        removeDockedParentObservers()
        dockedHost?.dockHideDim(owner: self)
        inPageMiniDim = nil
        dockedHost = nil
        presentation = .standalone
        isCoveredInDock = false
        isTransitioningWithParent = false
        dockedScreenFrame = nil
        sidebarTuckWork?.cancel()
        sidebarTuckWork = nil
        isSidebarTucking = false
        root.isPageOverlay = false
    }

    /// Back to a window of its own: a title bar, its traffic lights, a shadow and its place in the Window menu.
    private func endDockPresentation() {
        guard let window else { return }
        // A standalone Mini never goes full screen itself; one taken out over a full-screen browser stays in that Space.
        let overFullScreen = dockedHost?.dockIsFullScreen == true
        releaseDock()
        // A child of a Keep on Top browser window inherits its level; out of the page it is an ordinary window again.
        window.level = .normal
        setChromePresentation(Self.chromeMode(for: .standalone))
        (window as? BrowserWindow)?.isOverlayChild = false
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.titlebarSeparatorStyle = .none
        window.minSize = Tokens.Metric.miniWindowMinSize
        window.collectionBehavior.remove(.transient)
        window.collectionBehavior.remove(.ignoresCycle)
        window.collectionBehavior.remove(.fullScreenPrimary)
        if overFullScreen {
            window.collectionBehavior.insert(.fullScreenAuxiliary)
        } else {
            window.collectionBehavior.remove(.fullScreenAuxiliary)
        }
        window.hasShadow = true
        window.animationBehavior = .documentWindow
        window.isMovableByWindowBackground = true
        window.isExcludedFromWindowsMenu = false
        // The title bar's buttons are new: they go with the strip as well.
        refreshTrafficLightsHidden(reapplying: true)
        refreshTrafficLightsRoom(animated: false)
        // The root was kept clear for the child; now the window is a window again and the space paints it as one.
        root.paint(space, isPrivate: isPrivate, animated: false)
        refreshStrip()
        if keepsOnTopAsWindow { KeepOnTop.set(true, for: window) }
    }

    /// The parent window's moves that do not come through the page's own layout: full screen, resizes and screens.
    private func observeDockedParent() {
        guard let parent = dockedHost?.dockParentWindow, dockedParentObservers.isEmpty else { return }
        func observe(_ name: NSNotification.Name, _ handler: @escaping @Sendable (Notification) -> Void) {
            dockedParentObservers.append(NotificationCenter.default.addObserver(forName: name, object: parent,
                                                                               queue: .main, using: handler))
        }
        observe(NSWindow.willEnterFullScreenNotification) { [weak self] _ in
            MainActor.assumeIsolated { self?.parentTransition(waiting: true) }
        }
        observe(NSWindow.willExitFullScreenNotification) { [weak self] _ in
            MainActor.assumeIsolated { self?.parentTransition(waiting: true) }
        }
        observe(NSWindow.didEnterFullScreenNotification) { [weak self] _ in
            MainActor.assumeIsolated { self?.parentTransition(waiting: false) }
        }
        observe(NSWindow.didExitFullScreenNotification) { [weak self] _ in
            MainActor.assumeIsolated { self?.parentTransition(waiting: false) }
        }

        for name in [NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
                     NSWindow.didChangeScreenNotification] {
            observe(name) { [weak self] _ in
                MainActor.assumeIsolated { self?.relayoutAfterParent() }
            }
        }
    }

    private func removeDockedParentObservers() {
        dockedParentObservers.forEach(NotificationCenter.default.removeObserver)
        dockedParentObservers = []
    }

    /// Going in or out of full screen: the child waits until the browser window has landed, so it never lags the frame.
    private func parentTransition(waiting: Bool) {
        guard isDockedInPage else { return }
        isTransitioningWithParent = waiting
        if waiting {
            window?.orderOut(nil)
        } else {
            relayoutAfterParent()
        }
    }

    /// A full-screen transition that failed never sends did-enter or did-exit: the Mini comes back instead of
    /// staying ordered out forever.
    func parentFullScreenTransitionFailed() { parentTransition(waiting: false) }

    /// Whether the docked Mini is waiting for the browser window's full-screen transition to land, for tests.
    var isWaitingForParentFullScreen: Bool { isTransitioningWithParent }

    private func relayoutAfterParent() {
        guard isDockedInPage else { return }
        layoutInDock(force: true)
    }

    /// The edge sidebar started out or back. Out, the child goes at once, before the slide's first frame; back, it
    /// waits until the tuck has finished, so it never sits over the sidebar while it moves.
    func sidebarSlid(show: Bool, duration: TimeInterval) {
        guard isDockedInPage else { return }
        sidebarTuckWork?.cancel()
        sidebarTuckWork = nil
        if show {
            isSidebarTucking = false
            guard !isCoveredInDock else { return }
            isCoveredInDock = true
            window?.orderOut(nil)
            return
        }
        isSidebarTucking = true
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            self.isSidebarTucking = false
            self.sidebarTuckWork = nil
            self.relayoutAfterParent()
        }
        sidebarTuckWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, duration) + 0.02, execute: work)
    }

    /// Sets how the chrome sits and keeps the shared overlay behaviour in step: the page fills the card and the strip
    /// starts away, or the strip is above the page again. Both docked Minis and standalone windows use this; nothing
    /// else turns overlay chrome on or handles its pointer.
    func setChromePresentation(_ presentation: MiniChromePresentation) {
        let wasOverlay = chromePresentation == .overlay
        let overlays = presentation == .overlay
        chromePresentation = presentation
        root.chromeOverlay = overlays
        root.setChromeRevealed(presentation != .overlay || keepsChromeRevealed, animated: false)
        if presentation == .overlay {
            installChromePointerMonitor()
        } else {
            removeChromePointerMonitor()
            // Even with a fixed toolbar, WebKit needs pointer moves for text and link cursors.
            window?.acceptsMouseMovedEvents = isLinkPopup && previewActivation == .interactive
        }
        let tracksWhenNotKey = presentation == .overlay && self.presentation == .standalone
        root.onPointerOver = tracksWhenNotKey ? { [weak self] point in
            guard let self, !self.isLeaving else { return }
            self.updateChromeForPointer(at: point)
        } : nil
        // The strip lives outside a section's box. Turning the toolbar setting on or off on an open section keeps
        // that room the same by moving the strip in or out of the window's frame, with the aspect lock intact.
        if section != nil, wasOverlay != overlays, let window {
            let frame = window.frame
            let delta: CGFloat = overlays ? -Tokens.Metric.miniStripHeight : Tokens.Metric.miniStripHeight
            var minimumHeight = Tokens.Metric.miniWindowMinSize.height
            if let section {
                let target = sectionBox?.size ?? section.size
                window.minSize = MiniSection.minimumWindowSize(for: target, on: window.screen?.visibleFrame.size,
                                                               overlaysChrome: overlays)
                minimumHeight = window.minSize.height
            }
            let height = max(minimumHeight, frame.height + delta)
            sectionSettingFrame = true
            window.setFrame(NSRect(x: frame.minX, y: frame.maxY - height, width: frame.width, height: height), display: true)
            sectionSettingFrame = false
            applySectionCrop()
        }
    }

    /// A standalone window with its strip away hides its traffic lights too, as a browser window does with its sidebar.
    /// `reapplying`: the window's buttons were just made again, so hidden ones are hidden again.
    private func refreshTrafficLightsHidden(reapplying: Bool = false) {
        guard let window = window as? BrowserWindow else { return }
        if reapplying { window.showsOnlyClose = strip.showsOnlyClose }
        let hidden = presentation == .standalone && chromePresentation == .overlay && !root.chromeRevealed
        guard (reapplying && hidden) || window.trafficLightsHidden != hidden else { return }
        window.trafficLightsHidden = hidden
    }

    /// Settings › Zigzag Mini › Hide the Mini’s toolbar changed: open standalone Minis follow it at once.
    static func chromeAutohideChanged() {
        for controller in all where controller.presentation == .standalone && !controller.isLeaving {
            controller.setChromePresentation(chromeMode(for: .standalone))
        }
    }

    /// The pointer over the Mini or the page it is docked in: near the top the strip comes down; away from it, it goes
    /// back up. Editing or searching keeps it down whatever the pointer does.
    private func installChromePointerMonitor() {
        guard chromePointerToken == nil else { return }
        // The child is the key window while you're in the Mini, so its tracking areas alone would not bring moves in.
        window?.acceptsMouseMovedEvents = true
        chromePointerToken = EventMonitors.add(matching: [.mouseMoved]) { [weak self] event in
            guard let self, !self.isLeaving else { return event }
            guard let point = self.pointInRoot(from: event) else { return event }
            self.updateChromeForPointer(at: point)
            return event
        }
    }

    /// The one pointer path for overlay chrome, shared by standalone windows and docked Minis.
    private func updateChromeForPointer(at point: NSPoint) {
        lastRootPointer = point
        if keepsChromeRevealed {
            root.setChromeRevealed(true, animated: false)
        } else {
            root.pointerMoved(to: point)
        }
    }

    /// Editing the address or searching keeps the strip down.
    private var keepsChromeRevealed: Bool {
        strip.isEditing || madeFindBar?.isVisible == true
    }

    /// A move in either window, in the Mini's own root coordinates: its own, or the page it is docked in.
    private func pointInRoot(from event: NSEvent) -> NSPoint? {
        guard let window, let source = event.window,
              source === window || source === dockedHost?.dockParentWindow else { return nil }
        if source === window { return root.convert(event.locationInWindow, from: nil) }
        let onScreen = source.convertToScreen(NSRect(origin: event.locationInWindow, size: .zero)).origin
        let inMini = window.convertFromScreen(NSRect(origin: onScreen, size: .zero)).origin
        return root.convert(inMini, from: nil)
    }

    /// The last pointer position over this Mini, in root coordinates: after editing ends, the chrome follows it again
    /// without waiting for the pointer to move.
    private var lastRootPointer: NSPoint?

    /// A pointer position from outside this app's event stream, as the edge sidebar's follow timer has: near the top
    /// the strip comes down; away from it, it goes back up.
    func pointerMoved(toScreen point: NSPoint) {
        // Sampled on a timer: only a move counts, so a resting pointer still lets the strip go back up.
        guard isDockedInPage, let window, point != lastScreenPointer else { return }
        lastScreenPointer = point
        let inWindow = window.convertFromScreen(NSRect(origin: point, size: .zero)).origin
        let inRoot = root.convert(inWindow, from: nil)
        updateChromeForPointer(at: inRoot)
    }

    private var lastScreenPointer: NSPoint?

    /// While the address is being edited or the find bar is up the chrome stays down; afterward it follows the
    /// pointer again, going back up after the usual delay when the pointer is away from the top.
    func chromeActivityChanged() {
        guard root.chromeOverlay else { return }
        guard !keepsChromeRevealed else {
            root.setChromeRevealed(true, animated: false)
            return
        }
        root.pointerMoved(to: lastRootPointer ?? NSPoint(x: root.bounds.midX, y: root.bounds.midY))
    }

    private func removeChromePointerMonitor() {
        if let chromePointerToken { EventMonitors.remove(chromePointerToken) }
        chromePointerToken = nil
    }

    /// Whether a tab's page can go into Zigzag Mini: an ordinary tab's web page or file. Not a pinned page's or a
    /// favorite's, which belong to the sidebar, nor Zigzag's own pages, nor a private window's: Zigzag Mini isn't
    /// private.
    nonisolated static func canTake(_ url: URL?, isPinned: Bool, isPrivate: Bool) -> Bool {
        guard !isPinned, !isPrivate, let url else { return false }
        return ["http", "https", "file"].contains(url.scheme?.lowercased() ?? "")
    }

    /// The app a link came from, to go back to when this closes, if you're still only here. Using a browser window
    /// in between means you're in Zigzag now, so closing this stays in Zigzag.
    private var returnTo: NSRunningApplication? {
        didSet {
            browserKeyToken.map(NotificationCenter.default.removeObserver)
            browserKeyToken = nil
            guard returnTo != nil else { return }
            browserKeyToken = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main) { [weak self] note in
                guard let window = note.object as? NSWindow, window is BrowserWindow else { return }
                // A Mini's window turns key as Zigzag comes forward for a link, this one's or a later one's: that isn't
                // using a browser window.
                MainActor.assumeIsolated {
                    guard let self, !(window.windowController is MiniWindowController) else { return }
                    self.returnTo = nil
                }
            }
        }
    }
    private var browserKeyToken: NSObjectProtocol?
    private var keepOnTopToken: NSObjectProtocol?

    private init(tab: Tab, frame: NSRect, overFullScreen: Bool, chrome: MiniChromePresentation = .inWindow,
                 deferPage: Bool = false, section: MiniSection? = nil, sectionOpening: MiniSection.Opening? = nil,
                 sectionRestoredZoom: CGFloat? = nil) {
        self.tab = tab
        self.sectionRestoredZoom = sectionRestoredZoom ?? 1
        self.startedWithoutPage = deferPage
        // Back to the page that opened it belongs to a browser window's tabs; here the page is shown outside a tab list,
        // and becomes a full tab once it moves.
        tab.isOutsideTabList = true

        let window = BrowserWindow(contentRect: frame)
        // A section's frame already has its aspect ratio and scale chosen; let it be set before its own minimum applies.
        window.minSize = section == nil ? Tokens.Metric.miniWindowMinSize : .zero
        window.collectionBehavior.remove(.fullScreenPrimary)
        // Opened over a full-screen window, it stays there in the same Space instead of opening off in another one.
        if overFullScreen { window.collectionBehavior.insert(.fullScreenAuxiliary) }
        window.setFrame(frame, display: false)
        super.init(window: window)
        DebugRecording.record(.windowOpened, "Zigzag Mini", site: tab.url?.host(), isPrivate: tab.isPrivate)
        window.delegate = self
        window.contentView = root
        window.eventInterceptor = { [weak self] event in
            guard let self else { return false }
            if event.type == .leftMouseDown || event.type == .rightMouseDown || event.type == .otherMouseDown {
                self.root.pressed(event)
            }
            if self.linksNote?.takes(event) == true { return true }
            if self.handlePreviewClick(event) || self.noteEscape(event) { return true }
            // Extensions' shortcuts, before the page gets the keys, as in a browser window.
            return ExtensionCenter.performCommand(for: event)
        }
        window.setAccessibilityTitle(Self.name)
        // The traffic lights come and go with the strip.
        root.onChromeRevealedChange = { [weak self] in self?.refreshTrafficLightsHidden() }
        // What was opened from the strip isn't left hanging without it (#1057). ⋯ opens the system's menu in a small window.
        root.holdsChrome = { [weak self] in
            guard let self else { return false }
            return SitePanel.isOpen(in: self.window) || MenuPanel.current?.anchor?.isDescendant(of: self.strip) == true
                || RunLoop.current.currentMode == .eventTracking
        }
        // A file's bar coming or going moves what hangs from the page's top with it.
        root.card.onTopRoom = { [weak self] _, _ in
            guard let self else { return }
            PermissionPrompt.reposition(in: self)
            NoticeCard.reposition(in: self)
            Toast.reposition(in: self)
            self.madeFindBar?.reposition()
        }
        // A page that opens with overlay chrome is laid out once, in the room it will be shown in: the card is the
        // whole root from the start, not the window's card under a strip that the presentation then takes away.
        if chrome == .overlay {
            setChromePresentation(.overlay)
            root.layoutSubtreeIfNeeded()
        }
        // A section Mini is framed before its page is ever made: the layout viewport, opening scale and minimum width
        // are in place first, so the site never sees a resize from the Mini's window at load.
        if let section {
            startSection(section, scale: sectionOpening?.scale, in: window, overlaysChrome: chrome == .overlay)
        }
        // A waiting question while the window isn't key: the edge glows, and clicking it brings the window forward.
        root.attentionWaiting = { [weak self] in self?.questionsWaitingForPage ?? 0 }
        root.attentionClicked = { [weak self] in
            NSApp.activate()
            self?.window?.makeKeyAndOrderFront(nil)
        }

        strip.popupExpand.onClick = { [weak self] _ in self?.expandPopupInPage() }
        strip.popupClose.onClick = { [weak self] _ in self?.closeInPage(asking: true) }
        strip.openButton.onClick = { [weak self] _ in self?.openInZigzag() }
        strip.title.onClick = { [weak self] _ in self?.openLocation(nil) }
        strip.title.drop.onDrop = { [weak self] destination in
            guard let self else { return false }
            self.withPageOut { [tab = self.tab] in tab.load(destination.url, httpFallback: destination.httpFallback) }
            return true
        }
        strip.copyButton.onClick = { [weak self] _ in self?.copyPageURL(nil) }
        strip.expandButton.onClick = { [weak self] _ in self?.promoteFromPage() }
        strip.siteButton.onClick = { [weak self] _ in self?.showSiteControls() }
        strip.wholePageButton.onClick = { [weak self] _ in self?.showWholePage() }
        strip.pinButton.onClick = { [weak self] _ in
            guard let self, !self.isDockedInPage, let window = self.window else { return }
            KeepOnTop.toggle(window)
        }
        keepOnTopToken = NotificationCenter.default.addObserver(forName: KeepOnTop.changed, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshStrip() }
        }
        strip.spaceChip.onClick = { [weak self] _ in self?.showSpaceMenu() }
        strip.backButton.onClick = { [weak self] _ in self?.goBack(nil) }
        strip.forwardButton.onClick = { [weak self] _ in self?.goForward(nil) }
        // Right-click or hold Back or Forward: the pages that way, to jump several at once, as in a browser window.
        BrowserWindowController.showsHistory(strip.backButton, back: true) { [weak self] in self?.tab.webView }
        BrowserWindowController.showsHistory(strip.forwardButton, back: false) { [weak self] in self?.tab.webView }
        strip.reloadButton.onClick = { [weak self] _ in
            guard let self, !self.isLeaving else { return }
            self.tab.isLoading ? self.tab.stopLoading() : self.reloadPage(nil)
        }
        root.card.showLoading(of: tab)

        tab.host = self
        observeTab()
        // The Window and Dock menus list it by its page's title from the start, not only after the next change.
        window.title = tab.displayTitle
        // The space's color or name changed, or the space went: the window follows, as a browser window does.
        tokens.append(Library.shared.changed.observe { [weak self] in
            self?.settleProfile()
            self?.paint(animated: true)
            self?.refreshStrip()
        })
        tokens.append(SidebarAppearance.changed.observe { [weak self] in self?.paint(animated: true) })
        // A shortcut changed in Settings: the button says the new one.
        tokens.append(Shortcuts.changed.observe { [weak self] in self?.refreshStrip() })
        paint(animated: false)
        if !deferPage { showPage() }
        refreshStrip()
        refreshBar(animated: false)
        let metrics = window.chromeMetrics
        window.trafficLightOrigin = NSPoint(x: metrics.lightsX, y: round((Tokens.Metric.miniStripHeight - metrics.trafficLightHeight) / 2))
        strip.trafficLightsWidth = metrics.trafficLightsWidth
        strip.onShowsOnlyCloseChange = { [weak self, weak window] in window?.showsOnlyClose = self?.strip.showsOnlyClose == true }
        // A window that opens narrow was laid out before this could hear of it.
        window.showsOnlyClose = strip.showsOnlyClose
        window.onTrafficLightsOnScreenChange = { [weak self] in self?.refreshTrafficLightsRoom(animated: true) }
        if section != nil {
            root.layoutSubtreeIfNeeded()
            watchSectionScrolling()
            refreshStrip()
            followSection()
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The lights' room in the strip, none while full screen's title bar is up (#542).
    private func refreshTrafficLightsRoom(animated: Bool) {
        guard !isDockedInPage, let window = window as? BrowserWindow else { return }
        let width = window.trafficLightsOnScreen ? window.chromeMetrics.trafficLightsWidth : 0
        guard width != strip.trafficLightsWidth else { return }
        guard animated else { strip.trafficLightsWidth = width; return }
        Tokens.Motion.animate(Tokens.Motion.gentle, evenFromKeyboard: true, moves: true) {
            self.strip.trafficLightsWidth = width
            self.strip.layoutSubtreeIfNeeded()
        }
    }

    /// Where a new one goes: its size, cut to fit, centered on the screen's usable area, or on `middle` (the middle
    /// of the browser window its page came from) as far as the area allows. One already at that spot moves it a step
    /// down and right, and so on, the way a Mac cascades windows; past the screen's edge it goes back to the middle.
    static func frame(size: NSSize, in area: NSRect, taken: [NSRect], around middle: NSPoint? = nil) -> NSRect {
        let size = NSSize(width: min(size.width, area.width), height: min(size.height, area.height))
        let mid = middle ?? NSPoint(x: area.midX, y: area.midY)
        let center = NSRect(x: min(max(area.minX, round(mid.x - size.width / 2)), area.maxX - size.width),
                            y: min(max(area.minY, round(mid.y - size.height / 2)), area.maxY - size.height),
                            width: size.width, height: size.height)
        let step = Tokens.Space.x6
        var frame = center
        func isTaken(_ frame: NSRect) -> Bool {
            taken.contains { abs($0.minX - frame.minX) < 2 && abs($0.maxY - frame.maxY) < 2 }
        }
        while isTaken(frame) {
            frame = frame.offsetBy(dx: step, dy: -step)
            guard area.contains(frame) else { return center }
        }
        return frame
    }

    /// Where one opened from the quick open bar goes: centered under the bar, its top where the bar's was, inside the
    /// screen's usable area.
    static func frame(size: NSSize, under bar: NSRect, in area: NSRect) -> NSRect {
        let size = NSSize(width: min(size.width, area.width), height: min(size.height, area.height))
        let x = min(max(area.minX, round(bar.midX - size.width / 2)), area.maxX - size.width)
        let y = min(max(area.minY, bar.maxY - size.height), area.maxY - size.height)
        return NSRect(x: x, y: y, width: size.width, height: size.height)
    }

    /// The space it wears and Open in moves its page to: the one you were in as it opened, or the one chosen on the
    /// strip; the first one if that space has gone.
    var space: SpaceInfo { Library.shared.space(tab.spaceID) ?? Library.shared.spaces[0] }

    private func paint(animated: Bool) {
        root.paint(space, isPrivate: isPrivate, animated: animated)
        strip.refreshColors()
    }

    /// The spaces, from the strip's space: the one chosen is where Open in takes the page, and the window wears it.
    private func showSpaceMenu() {
        // A private page keeps to its private window's space, a borrowed page to its browser's list, a pin's to its pin.
        guard !isLeaving, !isPrivate, !isBorrowingPage, previewBookmark == nil else { return }
        let current = space.id
        func entry(_ other: SpaceInfo) -> MenuPanel.Entry {
            let symbol = other.icon.flatMap { IconChoice.isSymbol($0) ? $0 : nil }
            let image = symbol == nil ? MiniSpaceChip.picture(of: other, size: DropdownButton.iconSide) : nil
            return .item(.init(title: other.name, image: image, symbol: symbol, isChecked: other.id == current) { [weak self] in
                self?.choose(space: other.id)
            })
        }
        // Under their profiles' names once there's more than one: a space on another profile reloads the page there.
        let entries: [MenuPanel.Entry] = Library.shared.hasManyOfYourProfiles
            ? Library.shared.spaceGroups().flatMap { group in [.header(group.profile.displayName)] + group.spaces.map(entry) }
            : Library.shared.yourSpaces.map(entry)
        strip.spaceChip.isSelected = true
        MenuPanel.show(entries, from: strip.spaceChip) { [weak self] in self?.strip.spaceChip.isSelected = false }
    }

    private func choose(space id: UUID) {
        guard !isPrivate, id != tab.spaceID, Library.shared.space(id) != nil, let host = window?.contentView else { return }
        // To a space on another profile the page reloads there: asked first, as in a browser window.
        ProfileSheets.confirmCrossing([tab], to: id, in: host) { [weak self] in
            guard let self else { return }
            self.move(to: Profiles.shared.profile(forSpace: id)) { self.tab.setSpace(id) }
            self.paint(animated: true)
            self.refreshStrip()
        }
    }

    /// Its space was put on another profile, or its profile was removed: the page is rebuilt where it now belongs,
    /// as a browser window's tabs are.
    func settleProfile() { move(to: tab.homeProfile) { tab.settleProfile() } }

    /// Does something that takes the page to `target`'s profile. If that's another profile, this window is then
    /// that profile's extensions' to know, not the one it left: it closes for one set and opens for the other.
    private func move(to target: Profile, _ change: () -> Void) {
        let crossing = target !== tab.profile
        if #available(macOS 15.4, *), crossing { ExtensionCenter.pageWindowClosed(self) }
        change()
        if #available(macOS 15.4, *), crossing { ExtensionCenter.pageWindowOpened(self) }
    }

    // MARK: Coming and going

    /// Fades in at the window server while its content grows the last few percent toward you, out of the bar it came
    /// from or its own top middle. With Reduce Motion it only fades.
    private func appear(from origin: NSRect?) {
        guard let window else { return }
        window.alphaValue = 0
        showWindow(nil)
        window.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { context in
            context.duration = Tokens.Motion.enter * Tokens.Motion.debugSlowdown
            context.timingFunction = Tokens.Motion.easeOut
            window.animator().alphaValue = 1
        }
        guard !Tokens.Motion.reduceMotion, let layer = root.layer else { return }
        let grow = CABasicAnimation(keyPath: "transform")
        grow.fromValue = NSValue(caTransform3D: Tokens.Motion.scale(Tokens.Motion.enterScale, of: layer, around: CGPoint(x: 0.5, y: 0), flipped: false))
        grow.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        grow.duration = Tokens.Motion.enter * Tokens.Motion.debugSlowdown
        grow.timingFunction = Tokens.Motion.easeOut
        layer.add(grow, forKey: "appear")
    }

    /// Scale the entire surface without resizing WebKit or changing the gesture's distance threshold.
    private var pullingBack = false

    func updateBackPull(progress: CGFloat) {
        guard isDockedInPage, !isLeaving, let layer = root.layer else { return }
        guard !Tokens.Motion.reduceMotion else { resetBackPull(animated: false); return }
        let scale = 1 - 0.12 * min(max(progress, 0), 1)
        pullingBack = true
        Tokens.Motion.withoutAnimation {
            layer.removeAnimation(forKey: "back.restore")
            layer.transform = Tokens.Motion.scale(scale, of: layer)
        }
    }

    func resetBackPull(animated: Bool) {
        guard let layer = root.layer else { return }
        if !animated { layer.removeAnimation(forKey: "back.restore") }
        guard pullingBack else { return }
        pullingBack = false
        let from = layer.presentation()?.transform ?? layer.transform
        Tokens.Motion.withoutAnimation { layer.transform = CATransform3DIdentity }
        guard animated, !Tokens.Motion.reduceMotion, !CATransform3DIsIdentity(from) else { return }
        let restore = Tokens.Motion.springAnimation(keyPath: "transform", duration: Tokens.Motion.large)
        restore.fromValue = NSValue(caTransform3D: from)
        restore.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        layer.add(restore, forKey: "back.restore")
    }

    /// The one way it leaves, closing or moving into Zigzag: a quick fade as it eases a touch smaller, quieter than
    /// it came.
    private func fadeAway(scale: CGFloat = Tokens.Motion.exitScale, then done: @escaping @MainActor () -> Void) {
        guard let window else { done(); return }
        root.cancelChromeReveal()
        if !isLeaving { isLeaving = true }
        // Open in pressed before the window finished fading in has no alpha to animate away. AppKit then never calls
        // the group's completion, so the page would wait for an animation that can't run. The same goes for a window
        // ordered out under the browser's chrome.
        guard window.isVisible, window.alphaValue > 0.001 else {
            window.alphaValue = 0
            done()
            return
        }
        if scale < 1, !Tokens.Motion.reduceMotion, let layer = root.layer {
            let shrink = CABasicAnimation(keyPath: "transform")
            shrink.fromValue = NSValue(caTransform3D: layer.presentation()?.transform ?? layer.transform)
            layer.removeAnimation(forKey: "back.restore")
            shrink.toValue = NSValue(caTransform3D: Tokens.Motion.scale(scale, of: layer, flipped: false))
            shrink.duration = Tokens.Motion.exit * Tokens.Motion.debugSlowdown
            shrink.timingFunction = Tokens.Motion.easeOut
            shrink.fillMode = .forwards
            shrink.isRemovedOnCompletion = false
            layer.add(shrink, forKey: "leave")
        }
        // AppKit's completion is the usual way out, but ordering the window out mid-fade can drop it, and the page
        // would stay lent to a window nobody can reach. The deadline makes the finish certain.
        let once = OneShot { done() }
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Tokens.Motion.exit * Tokens.Motion.debugSlowdown
            context.timingFunction = Tokens.Motion.easeOut
            window.animator().alphaValue = 0
            inPageMiniDim?.animator().alphaValue = 0
        }, completionHandler: Tokens.Motion.completion { once.run() })
        DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.Motion.exit * Tokens.Motion.debugSlowdown + 0.25) {
            MainActor.assumeIsolated { once.run() }
        }
    }

    /// Brings the page out here, in the preview's own room, and gives it the keyboard: a click on a row's card does
    /// this, so the card's place becomes the page's without the browser window coming forward (#797). `first`: done to
    /// the page as it comes out.
    @discardableResult
    func takeFocusForPage(first: (() -> Void)? = nil) -> Bool {
        guard isDockedInPage, let window else { return false }
        window.makeKeyAndOrderFront(nil)
        if startedWithoutPage || tab.isAsleep {
            whenCardPageCanMove { [weak self] in
                guard let self, self.bringOutCardPage(first: first) else { return }
                self.layoutInDock(force: true)
                self.window?.makeFirstResponder(self.tab.webView)
            }
            return true
        }
        first?()
        window.makeFirstResponder(tab.webView)
        return true
    }

    /// Does something to the page, here: behind its card it would load unseen, so it comes out with it (#1057).
    private func withPageOut(_ act: @escaping () -> Void) {
        guard asleepCard != nil, isDockedInPage, !isLeaving else { act(); return }
        takeFocusForPage(first: act)
    }

    /// A choice in Site Controls can load the page again: it comes out here, not behind its card.
    private func showPageIfLoaded() {
        guard startedWithoutPage, tab.host === self, tab.webView != nil else { return }
        startedWithoutPage = false
        showPage()
    }

    // MARK: The page

    private func showPage() {
        root.asleepCard = nil
        if let section {
            // A section's page starts with its fixed CSS layout viewport in place and a capped render frame from the
            // first byte of the first load. The frame and pageZoom keep the CSS layout fixed; magnification restores
            // the presentation scale without growing the web view to the whole layout times the zoom.
            let scale = max(sectionCurrentScale, 0.0001)
            let layout = sectionLayout
            let element = sectionBox?.size ?? section.size
            let renderScale = MiniSection.renderScale(for: element, layout: layout, presentationScale: scale)
            let frameSize = MiniSection.renderedFrameSize(layout: layout, renderScale: renderScale)
            let magnification = scale / renderScale
            root.card.setSectionLayout(layout, renderScale: renderScale)
            let webView = tab.ensureWebView(initialSize: frameSize, initialPageZoom: renderScale,
                                            initialMagnification: magnification)
            root.card.show(webView)
            if abs(webView.pageZoom - renderScale) > 0.0001 { webView.pageZoom = renderScale }
            if abs(webView.frame.width - frameSize.width) > 0.5 || abs(webView.frame.height - frameSize.height) > 0.5 {
                webView.frame = NSRect(origin: webView.frame.origin, size: frameSize)
            }
            if abs(webView.magnification - magnification) > 0.0001 { webView.magnification = magnification }
            webView.allowsMagnification = false
        } else {
            root.card.show(tab.ensureWebView())
        }
        root.card.hidePlaceholder()
    }

    // MARK: A page that isn't running

    /// The card over the preview's room while the row's page isn't running.
    private var asleepCard: EdgeAsleepPageView? { root.asleepCard }

    /// Puts the card over the previewed page; the page is never loaded for it. `onClick`: a click on the card.
    func showAsleepCard(onClick: (() -> Void)? = nil) {
        let card = asleepCard ?? EdgeAsleepPageView(frame: root.card.frame)
        card.onClick = onClick
        card.show(tab: tab)
        root.asleepCard = card
    }

    /// Test seam: the card's title while it is out.
    var asleepCardTitle: String? { asleepCard?.shownTitle }

    /// Its page's changes.
    private func observeTab() {
        tabToken?.cancel()
        tabToken = tab.changed.observe { [weak self] change in self?.tabChanged(change) }
    }

    private func tabChanged(_ change: Tab.Change) {
        // A borrowed page whose tab closed in the browser has nowhere to be shown: the preview goes with it.
        if isBorrowingPage, tab.isClosed {
            if isDockedInPage {
                closeInPage(focusBack: false)
            } else {
                window?.close()
            }
            return
        }
        // Offline, or the site is down: the error page has no such part, and the section comes back with the page.
        if section != nil, tab.showsErrorPage {
            putSectionAside()
        } else if waitingSection != nil, change == .loading, !tab.isLoading, !tab.showsErrorPage {
            bringSectionBack()
        }
        // A section is found again after a load, and ends when the page goes somewhere else. A reload keeps it.
        if section != nil {
            if change == .url, sectionHasLoaded, let current = tab.url, let sectionURL,
               !Self.samePage(current, sectionURL) {
                // The page is navigating away, so its own load restores size and scroll (including an #anchor).
                endSection(resettingPage: true, resetScroll: false)
            } else if change == .document || change == .webView {
                sectionNeedsInitialPlacement = true
                sectionHasLoaded = false
                root.card.sectionIsPlaced = false
                watchSectionScrolling()
                followSection()
            } else if change == .loading || change == .navigation {
                followSection()
            }
        }
        switch change {
        case .url, .loading, .title, .favicon, .webView, .navigation:
            refreshStrip()
            window?.title = tab.displayTitle
            // A new web view (the page crashed and came back, or crossed into an extension's page) takes the old one's place.
            // A card preview stays a card until a click on it, or something chosen on its strip, wakes the page here.
            if change == .webView, SitePanel.isOpen(in: window) { showPageIfLoaded() }
            if change == .webView, tab.webView != nil, !movedOut, !startedWithoutPage { showPage() }
            // Its page may be running behind the card: a title or an icon that comes shows there.
            if startedWithoutPage { asleepCard?.show(tab: tab) }
            // Put to sleep while out here anyway: its card, never an empty room. A click on it wakes the page here.
            if change == .webView, tab.webView == nil, tab.isAsleep, !movedOut, asleepCard == nil {
                showAsleepCard { [weak self] in
                    guard let self else { return }
                    // Docked in the panel, the page has a place to wake into: the card's. Elsewhere it has none but
                    // the browser window.
                    if self.isDockedInPage {
                        self.takeFocusForPage()
                    } else if self.isBorrowingPage, let browser = self.source {
                        let tab = self.tab
                        DispatchQueue.main.async { browser.listSelect(tab) }
                    } else {
                        self.showPage()
                    }
                }
            }
            if change == .webView || change == .loading { refreshBar(animated: false) }
        case .themeColor, .darkPage:
            refreshBar(animated: true)
        default: break
        }
    }

    /// The strip in the page's own color (`PageBar`), its ink light or dark to read on it.
    private func refreshBar(animated: Bool) {
        root.bar.show(bar: PageBar.color(for: tab), page: tab.pageColor, animated: animated)
        strip.appearance = root.bar.inkAppearance
        strip.refreshColors()
        root.refreshPopupEdge()
    }

    /// "Open in Work": what the button and ⌘O's menu item say, with the space the page goes to.
    private var openTitle: String {
        String(localized: "Open in \(placeName)", comment: "The button in Zigzag Mini's top strip, and the File menu item in place of Open File… while it's in front: moves its page into a browser window as a tab, in this space. The placeholder is the space's name.")
    }

    /// Where Open in takes the page: its space, or Private as a private window's sidebar heads itself.
    private var placeName: String {
        isPrivate ? String(localized: "Private", comment: "The heading at the top of a private window's sidebar, where a space's name would be.") : space.name
    }

    private func refreshStrip() {
        strip.title.show(tab)
        strip.spaceChip.show(space, name: isPrivate ? placeName : nil)
        // A borrowed tab keeps its place in the browser's list: moving it from the preview would move it there
        // without that list knowing. A pin's preview opens as the pin, wherever its own tab went.
        strip.hidesSpaceChip = isBorrowingPage || previewBookmark != nil || isLinkPopup
        strip.spaceChip.isHidden = strip.hidesSpaceChip
        // A private page keeps to its window's space: nothing to choose.
        strip.spaceChip.isEnabled = !isPrivate
        strip.openButton.show(openTitle, keys: Shortcuts.keys(for: #selector(openDocument(_:))))
        strip.refreshTips()
        strip.openButton.isEnabled = tab.url != nil
        strip.copyButton.isEnabled = tab.url != nil
        strip.siteButton.isEnabled = tab.url != nil
        // What Back does here: a running page behind its card still answers for the browser window it's in.
        strip.showNavigation(canGoBack: tabBackAction(tab) != .none, canGoForward: tab.canGoForward, isLoading: tab.isLoading)
        KeepOnTop.refresh(strip.pinButton, for: window)
        strip.showsWholePage = section != nil
        // Docked, the pin has nothing to keep on top of: it steps aside rather than explaining itself.
        strip.hidesPin = isDockedInPage
        strip.isDocked = isDockedInPage
        // The tab of a pinned page or favorite stays with the sidebar, so its page has no Expand.
        strip.expandButton.isHidden = !isDockedInPage || (isBorrowingPage && !canCommitBorrowedPage)
        strip.popupClose.isHidden = !isLinkPopup
        strip.popupExpand.isHidden = !isLinkPopup || source == nil || source?.window !== popupHost?.page.window
        strip.isLinkPreview = isLinkPopup
        strip.hidesHistory = isLinkPopup && !tab.canGoBack && !tab.canGoForward
        strip.needsLayout = true
    }

    // MARK: Typing an address

    /// ⌘T from the Mini: the new tab belongs to the browser, and a docked Mini steps aside first so the bar it opens
    /// isn't hidden under the page it was over. A page with changes it may lose asks first, as on ⌘W; Stay keeps it.
    @objc func newTab(_ sender: Any?) {
        // The edge preview is part of the panel: its New Tab bar opens over the screen, the window left behind (#991).
        if EdgeSidebar.shared.pagePreview === self, EdgeSidebar.shared.isShowing {
            EdgeSidebar.shared.newTab()
            return
        }
        let target = browserTarget
        guard isDockedInPage, !isLeaving else {
            target.newTab(sender)
            Self.bringForward(target)
            return
        }
        askToClosePage { [weak self] leaves in
            guard leaves else { return }
            self?.closeInPage(focusBack: false, animated: false)
            // Pressed again while the page decided, ⌘T doesn't put the bar away.
            target.showNewTab()
            Self.bringForward(target)
        }
    }

    /// ⌘L: the command bar over the page's site, the address in it to change; again, it goes.
    @objc func openLocation(_ sender: Any?) {
        guard !isLeaving else { return }
        if commandBar.isVisible { commandBar.dismiss(); return }
        commandBar.show(mode: .editCurrent)
    }

    /// Esc puts Zigzag Mini away, as it does Spotlight or Quick Look: it's there for a quick look. Only an Esc the page
    /// left alone gets here, and the command bar and Zigzag's questions over the page take their own. It stays when the
    /// page has a dialog of its own open (many close on Esc without telling WebKit they took it), and in a field you're
    /// typing in, also inside a frame or a web component, the first Esc only leaves the field, so a half-written reply
    /// never goes on a stray key.
    override func keyDown(with event: NSEvent) {
        guard event.keyCode == 53, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty else {
            super.keyDown(with: event)
            return
        }
        escape()
    }

    override func cancelOperation(_ sender: Any?) { escape() }

    /// A Vim key (`VimKeys`): with the command bar open, ⌃J and ⌃K step its list.
    func handleVimKey(_ event: NSEvent) -> Bool { commandBar.handleVimKey(event) }

    /// Docked, the Mini is still its own window (a child of the browser's), and that is the window menus, questions,
    /// `window.close()`, find and the command bar have to see.
    private var presentationWindow: NSWindow? { window }

    /// A call in its own window, a link from Calendar or Slack: Esc is the page's, and only ⌘W or the close button end it.
    private var holdsCall: Bool { tab.holdsCapture && !isDockedInPage && !isBorrowingPage }

    private func closeFromEscape() {
        guard !holdsCall else { return }
        if isDockedInPage { closeInPage(asking: true) } else { window?.performClose(nil) }
    }

    private func escape() {
        guard !isLeaving, !commandBar.isVisible, !overlay.subviews.contains(where: { $0 is PermissionPrompt || $0 is SavePasswordPrompt }) else { return }
        guard let webView = tab.webView, let focused = presentationWindow?.firstResponder as? NSView,
              focused.isDescendant(of: webView) else {
            closeFromEscape()
            return
        }
        // What the page was doing as Esc arrived (noted before the page saw it, in `noteEscape`), since by now its
        // handler may have closed its dialog. Typing: the field lets go of the focus, and the window stays. Asked in
        // Zigzag's own script world, where the page can't see the note or change what the script finds.
        let decide = """
            (() => {
              const was = window.__zigzagEsc ?? (\(Self.escapeState));
              delete window.__zigzagEsc;
              if (was === 'typing') {
                let e = document.activeElement;
                while (e && e.shadowRoot && e.shadowRoot.activeElement) e = e.shadowRoot.activeElement;
                e?.blur();
              }
              return was;
            })()
            """
        webView.evaluateJavaScript(decide, in: nil, in: .defaultClient) { [weak self] result in
            MainActor.assumeIsolated {
                guard (try? result.get()) as? String == "" else { return }
                self?.closeFromEscape()
            }
        }
    }

    /// Whether the page is in the middle of something Esc shouldn't end: "typing" in a field (inside a frame or a web
    /// component too), "dialog" with one of its own dialogs open, or "" when it's just a page.
    private static let escapeState = """
        (() => {
          let e = document.activeElement;
          while (e && e.shadowRoot && e.shadowRoot.activeElement) e = e.shadowRoot.activeElement;
          // Only a field with something in it: many sites put the cursor in their empty search box on load.
          if (e && e.isContentEditable && e.textContent.trim()) return 'typing';
          if (e && /^(input|textarea)$/i.test(e.tagName) && e.value) return 'typing';
          if (e && /^iframe$/i.test(e.tagName)) return 'typing';
          // Only a dialog you can see: many sites keep theirs in the page, hidden, until they're needed.
          const shown = (d) => { const r = d.getBoundingClientRect(); const s = getComputedStyle(d);
            return r.width > 0 && r.height > 0 && s.visibility !== 'hidden' && s.display !== 'none' && s.opacity !== '0'; };
          return [...document.querySelectorAll('dialog[open], [aria-modal="true"]')].some(shown) ? 'dialog' : '';
        })()
        """

    /// When the last Esc came, for a second one close behind it.
    private var lastEscape: TimeInterval = 0
    private static let doubleEscape: TimeInterval = 0.6

    /// Called as Esc comes in, before the page gets it: WebKit runs this script ahead of the key, so the note says
    /// what the page looked like before its own Esc handler ran.
    func noteEscape(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.keyCode == 53, !event.isARepeat,
              event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty, !holdsCall else { return false }
        // Esc twice in a row always closes it, whatever the page did with the first (some take it for themselves).
        let now = event.timestamp
        defer { lastEscape = now }
        if now - lastEscape < Self.doubleEscape, !isLeaving, !commandBar.isVisible,
           !overlay.subviews.contains(where: { $0 is PermissionPrompt || $0 is SavePasswordPrompt }) {
            closeFromEscape()
            return true
        }
        guard !commandBar.isVisible, !isLeaving, let webView = tab.webView,
              let focused = presentationWindow?.firstResponder as? NSView, focused.isDescendant(of: webView),
              !overlay.subviews.contains(where: { $0 is PermissionPrompt || $0 is SavePasswordPrompt }) else { return false }
        // Asked before the page gets the key, as some sites keep Esc for themselves (Bing's search box): just a page,
        // and Esc closes Zigzag Mini; typing in a box with text, or a dialog of the site's showing, it goes to the page.
        webView.evaluateJavaScript(Self.escapeState, in: nil, in: .defaultClient) { [weak self, weak webView] result in
            MainActor.assumeIsolated {
                guard let self, let webView else { return }
                let state = (try? result.get()) as? String ?? ""
                if state.isEmpty {
                    self.closeFromEscape()
                } else {
                    // Noted for the Esc the page leaves alone, which comes back to `escape`: typing, the field lets go.
                    webView.evaluateJavaScript("window.__zigzagEsc = '\(state)'", in: nil, in: .defaultClient)
                    webView.keyDown(with: event)
                }
            }
        }
        return true
    }

    #if DEBUG
    var debugAddressDrop: AddressDrop { strip.title.drop }
    var debugCommandBar: CommandBarController { commandBar }

    func debugEnter(_ text: String) {
        if !commandBar.isVisible { commandBar.show(mode: .editCurrent) }
        commandBar.debugType(text)
        commandBar.debugEnter()
    }

    /// minibar [text]: the command bar over the page, with this typed in it.
    func debugBar(_ text: String) {
        if !commandBar.isVisible { commandBar.show(mode: .editCurrent) }
        if !text.isEmpty { commandBar.debugType(text) }
    }

    /// minispace [name]: the strip's space menu, or that space chosen from it.
    func debugSpace(_ name: String) {
        if let id = Library.shared.yourSpaces.first(where: { $0.name == name })?.id { choose(space: id) } else { showSpaceMenu() }
    }

    /// minifind [text]: opens the find bar with this text; minifind close closes it.
    func debugFind(_ text: String) {
        if text == "close" { findBar.hide() } else { findBar.show(query: text.isEmpty ? nil : text) }
    }

    /// mininote gotit|tabs: answers the links note as its buttons do.
    func debugLinksNote(_ answer: String) {
        guard linksNote != nil else { return }
        answerLinksNote(useTabs: answer == "tabs")
    }

    func debugHoverStrip(_ name: String) { strip.debugHover(name) }

    /// Tests: a pointer move in the Mini's own root, by the same path the shared overlay monitor takes.
    func debugPointerMoved(_ point: NSPoint) { updateChromeForPointer(at: point) }

    func debugEscape() {
        if commandBar.isVisible { commandBar.debugEscape() } else { cancelOperation(nil) }
    }

    var debugState: [String: Any] {
        ["editing": commandBar.isVisible, "private": isPrivate, "fromPage": fromPage,
         "sourceWindow": source?.window?.windowNumber ?? 0, "titleShown": !strip.title.isHidden, "title": strip.title.text,
         "space": space.name, "profile": Library.shared.directory.profile(tab.profile.id)?.name ?? "",
         "store": tab.webView?.configuration.websiteDataStore.identifier?.uuidString ?? (tab.webView == nil ? "no page" : "default"),
         "open": strip.openButton.title, "openEnabled": strip.openButton.isEnabled,
         "backEnabled": strip.backButton.isEnabled, "forwardEnabled": strip.forwardButton.isEnabled, "reload": strip.reloadButton.symbol,
         "strip": strip.debugFrames, "webViewHere": tab.webView?.window === window, "movedOut": movedOut,
         "loading": tab.isLoading, "alpha": window?.alphaValue ?? 0,
         "section": section != nil, "sectionLoaded": sectionHasLoaded,
         "sectionCropped": sectionCrop != nil, "sectionScale": sectionCrop?.scale ?? 0,
         "sectionButton": !strip.wholePageButton.isHidden,
         "magnification": tab.webView?.magnification ?? 0, "pageZoom": tab.webView?.pageZoom ?? 0,
         "fullScreenAuxiliary": window?.collectionBehavior.contains(.fullScreenAuxiliary) == true, "glass": root.debugGlass]
    }
    #endif

    // MARK: Moving into Zigzag

    /// The browser window this one's pages go to: the front everyday window on this desktop, else the front one
    /// anywhere, else the one used last, else the session brought back, else a new one. Never a private window: Zigzag
    /// Mini isn't private.
    static func browserWindow() -> BrowserWindowController {
        let manager = WindowManager.shared
        let key = manager.keyController.flatMap { $0.tabManager.isPrivate ? nil : $0 }
        let everyday = manager.controllers.filter { !$0.tabManager.isPrivate }
        let frontToBack = NSApp.orderedWindows.compactMap { window in everyday.first { $0.window === window } }
        let here = Self.window(front: key, frontToBack: frontToBack) { controller in
            guard let window = controller.window else { return false }
            return window.isOnActiveSpace && window.isVisible && !window.isMiniaturized
        }
        return here ?? key ?? manager.lastUsedWindow ?? manager.restoreIfNoWindows() ?? manager.newWindow(showCommandBar: false)
    }

    /// The window in front when it's on this desktop, else the frontmost one that is; nil when none is.
    nonisolated static func window<W>(front: W?, frontToBack: [W], isHere: (W) -> Bool) -> W? {
        if let front, isHere(front) { return front }
        return frontToBack.first(where: isHere)
    }

    /// Zigzag comes forward with the window the page went to, switching to its desktop when it's on another one.
    private static func bringForward(_ target: BrowserWindowController) {
        guard let window = target.window else { return }
        if NSApp.isHidden { NSApp.unhide(nil) }
        if window.isMiniaturized { window.deminiaturize(nil) }
        if !NSApp.isActive {
            // Only this window comes up, not every browser window held for a link.
            MiniLinkWake.activatingForOneWindow()
        }
        ComingForward.asks("a page moving out of Zigzag Mini")
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    /// The window it came from while that's open, minimized or hidden too: its pages and private store stay with it.
    private var openSource: BrowserWindowController? {
        guard let source, source.window != nil, !source.windowClosed else { return nil }
        return source
    }

    /// Where this one's pages go: from a page, the window it came from while it's open; private, only a private window.
    var browserTarget: BrowserWindowController {
        if let openSource { return openSource }
        if isPrivate {
            return WindowManager.shared.controllers.last { $0.tabManager.isPrivate } ?? WindowManager.shared.newWindow(showCommandBar: false, isPrivate: true)
        }
        return Self.browserWindow()
    }

    /// In the edge preview, the browser's own commands this window doesn't answer, like ⌘1–9 and the next and previous
    /// tab, reach the browser the page belongs to, from the menu bar as from their keys. Commands about a page stay off:
    /// there they would act on the window's selected tab, not this page.
    override func supplementalTarget(forAction action: Selector, sender: Any?) -> Any? {
        if EdgeSidebar.shared.pagePreview === self, BrowserWindow.browserActions.contains(NSStringFromSelector(action)),
           let source, source.responds(to: action) {
            return source
        }
        return super.supplementalTarget(forAction: action, sender: sender)
    }

    /// Moves the page, live, into a browser window as its selected tab, in the space chosen on the strip: this window
    /// fades away first, then the page is there. A borrowed preview page is already a browser tab: it goes back to it.
    @objc func openInZigzag(_ sender: Any? = nil) {
        if let bookmark = previewBookmark {
            openBookmarkPreviewInBrowser(bookmark)
            return
        }
        if isBorrowingPage {
            returnBorrowedPageToBrowser()
            return
        }
        moveOut()
    }

    /// Open in from a pinned page's preview: close its card and bring the saved pinned page up in the browser, where
    /// clicking the row would. The preview's own unloaded page closes with it; nothing stands in the tab list.
    private func openBookmarkPreviewInBrowser(_ bookmark: Bookmark) {
        guard !isLeaving, !movedOut else { return }
        let browser = source ?? browserTarget
        returnTo = nil
        commandBar.dismiss(restoringFocus: false)
        linkStatus.hide()
        fadeAway { [weak self] in
            guard let self else { return }
            self.tokens.removeAll()
            self.window?.close()
            browser.listOpenBookmark(bookmark)
        }
    }

    /// Open in Zigzag from the edge preview: the page is already the browser's tab, so it goes back to its card, its
    /// row is selected, and the sidebar has finished its errand.
    private func returnBorrowedPageToBrowser() {
        guard isBorrowingPage, !movedOut else { return }
        if endPresentationBeforeMoving(replaces: true, then: { [weak self] in self?.returnBorrowedPageToBrowser() }) { return }
        let browser = source ?? browserTarget
        // Already leaving: the fade that would have finished it may have lost its completion. Finish now, rather than
        // answering the click with nothing.
        if isLeaving {
            endBorrowingNow()
            if let still = browser.tabManager.tab(with: tab.id), still === tab { browser.tabManager.select(tab) }
            Self.bringForward(browser)
            return
        }
        returnTo = nil
        commandBar.dismiss(restoringFocus: false)
        linkStatus.hide()
        let page = tab
        fadeAway { [weak self] in
            guard let self else { return }
            self.movedOut = true
            self.tokens.removeAll()
            self.giveBackBorrowedPage()
            self.window?.close()
            if let still = browser.tabManager.tab(with: page.id), still === page {
                browser.tabManager.select(page)
            }
            Self.bringForward(browser)
        }
    }

    /// `then`: runs in the browser window the page went to.
    private func moveOut(then: ((BrowserWindowController) -> Void)? = nil) {
        guard tab.url != nil, !movedOut, !isLeaving else { return }
        commandBar.dismiss(restoringFocus: false)
        linkStatus.hide()
        if let routed = routedSpace, isOnAnotherProfile(routed) {
            // The address opens again there and this page closes: it's asked first, as on ⌘W.
            askToClosePage { [weak self] leaves in
                guard leaves, let self, !self.movedOut, !self.isLeaving else { return }
                self.fadeIntoZigzag(then: then)
            }
        } else {
            fadeIntoZigzag(then: then)
        }
    }

    private func fadeIntoZigzag(then: ((BrowserWindowController) -> Void)?) {
        // You're going to Zigzag, not back to the app the link came from.
        returnTo = nil
        fadeAway { [weak self] in
            guard let target = self?.moveIntoZigzag() else { return }
            then?(target)
        }
    }

    /// The space a site route sends the page to (#286). Never for a private page.
    private var routedSpace: UUID? {
        isPrivate ? nil : tab.url.flatMap { SiteRoutes.target(for: $0, arrival: .fromMini, from: space.id, place: .mini, routes: Library.shared.siteRoutes) }
            .flatMap { Library.shared.space($0) != nil ? $0 : nil }
    }
    private func isOnAnotherProfile(_ other: UUID) -> Bool {
        Library.shared.profileID(ofSpace: other) != Library.shared.profileID(ofSpace: space.id)
    }

    @discardableResult
    private func moveIntoZigzag() -> BrowserWindowController {
        let target = browserTarget
        // Site routes: move the page itself when the space shares the profile, else reopen it there with that space's
        // sign-ins.
        let routed = routedSpace
        if let routed, let url = tab.url, isOnAnotherProfile(routed) {
            // The page has the other profile's cookies: close this window and reopen it there.
            window?.close()
            target.tabManager.switchToSpace(routed)
            target.tabManager.newTab(url: url, spaceID: routed, by: .zigzag)
            Self.bringForward(target)
            target.toastRouted(to: routed)
            return target
        }
        let spaceID = routed ?? space.id
        letGo()
        target.tabManager.switchToSpace(spaceID)
        // From a page: right after the tab it came from, when that's still in this space.
        let placed = fromPage && routed == nil && target === source && sourceTab.map { target.tabManager.insert(tab, after: $0) } == true
        if !placed { target.tabManager.insertAsNewTab(tab) }
        window?.close()
        Self.bringForward(target)
        if let routed { target.toastRouted(to: routed) }
        return target
    }

    /// The page is leaving for a browser window: this window lets go of it, and closing leaves it open.
    private func letGo() {
        if SitePanel.isOpen(in: window) { SitePanel.closeCurrent() }
        // A tab in a browser window isn't kept magnified to a section it no longer frames.
        if section != nil { endSection(resettingPage: true) }
        tab.webView?.onUserScroll = nil
        settleLinksNote()
        movedOut = true
        madeFindBar?.hide()
        pageGone.send()
        tokens.removeAll()
        tabToken?.cancel()
        tabToken = nil
        Autofill.shared.forget(windowOf: window)
        if #available(macOS 15.4, *) { ExtensionCenter.tabClosed(tab) }
        tab.pageHolder?.removeFromSuperview()
        tab.isOutsideTabList = false
    }

    /// ⌘Z after Open in Zigzag Mini: the page goes back to the browser window it came from, and this window closes at
    /// once. Returns the tab, or nil if the page has gone already (moved into Zigzag, or closing).
    func handBack() -> Tab? {
        guard !movedOut, !isLeaving, !isClosing, !tab.isClosed else { return nil }
        commandBar.dismiss(restoringFocus: false)
        linkStatus.hide()
        letGo()
        window?.close()
        return tab
    }

    /// ⌘O, as in Arc: Open File… becomes Open in (the space) while this window is in front.
    @objc func openDocument(_ sender: Any?) { openInZigzag(sender) }

    /// The strip's Copy Link, and ⇧⌘C: the page's address, with the toast a browser window shows.
    @objc func copyPageURL(_ sender: Any?) {
        guard let url = tab.shownURL, !isLeaving else { return }
        CleanLink.write(url, title: tab.displayTitle)
        Toast.show(String(localized: "Link copied", comment: "Toast after the page's address is copied."), symbol: "link", over: overlay, area: promptToastPlace.area)
    }

    /// The strip's Site Controls: the browser window's site panel for this page, Dark page and all (#225).
    func showSiteControls() {
        guard !isLeaving, !movedOut else { return }
        SitePanel.toggle(in: self, from: strip.isFolded(strip.siteButton) ? strip.moreButton : strip.siteButton)
    }

    @objc func showSiteControls(_ sender: Any?) { showSiteControls() }

    /// The site panel's Clear Cookies and Clear Cache, asking first over the page as a browser window does.
    func confirmClear(_ kind: WebsiteData.Kind, of tab: Tab) {
        BrowserWindowController.confirmClear(kind, of: tab, over: overlay) { [weak self] text in
            guard let self else { return }
            Toast.show(text, symbol: "checkmark.circle", over: self.overlay, area: self.promptToastPlace.area)
            self.showPageIfLoaded()
        }
    }

    // MARK: Menu commands while it's in front

    /// ⌘W closes the page, and with it the window: it holds nothing else.
    @objc func closeTab(_ sender: Any?) {
        if commandBar.isVisible { commandBar.dismiss(); return }
        // The menu targets the key window, which can be either the popup or its parent.
        if let preview = popupHost ?? tab.webView?.linkPopup {
            preview.closeSourceTab(sender)
        } else {
            window?.performClose(sender)
        }
    }
    /// Only a page's own Mini or link popup can back out to its source. EdgeSidebar also docks Minis.
    private var canCloseOnBack: Bool {
        isDockedInPage && (isLinkPopup || dockedHost is BrowserWindowController)
            && !isLeaving && !isClosing && !movedOut && !tab.isClosed
            && tab.webView?.linkPopup == nil
    }

    /// True when Back closes this Mini instead of moving through its page.
    var closesOnBack: Bool { tab.backAction == .closeMini }

    @objc func goBack(_ sender: Any?) {
        switch tabBackAction(tab) {
        case .history: withPageOut { [tab = tab] in tab.ensureWebView(); tab.goBack() }
        case .closeMini: tabWantsToCloseOnBack(tab)
        case .returnToOpener, .none: break
        }
    }
    @objc func goForward(_ sender: Any?) {
        guard asleepCard == nil || tab.canGoForward else { return }
        withPageOut { [tab = tab] in tab.ensureWebView(); tab.goForward() }
    }
    @objc func reloadPage(_ sender: Any?) { withPageOut { [tab = tab] in tab.reload() } }
    @objc func reloadPageFromOrigin(_ sender: Any?) { withPageOut { [tab = tab] in tab.reloadFromOrigin() } }
    @objc func stopLoading(_ sender: Any?) { tab.stopLoading() }

    @objc func printPage(_ sender: Any?) {
        guard tab.webView != nil, !movedOut, !isLeaving else { return }
        PagePrinting.print(tab, in: window)
    }

    @objc func showFindBar(_ sender: Any?) {
        guard findsText else { return }
        findBar.toggle()
    }

    /// Whether Find has anything to search: not in a document drawn as rich text or out of process.
    private var findsText: Bool { tab.quickLookViewer.map { $0.searchedPage != nil } ?? true }

    /// Its page still shows here: not moved into a browser window, not closing.
    var holdsPage: Bool { !movedOut && !isClosing && !startedWithoutPage }

    /// The page went into a browser window or a Mini of its own: the preview's job is done, not just closed.
    var pageMovedOut: Bool { movedOut }

    /// The browser window that translates this page, with its toasts over this one: the window it came from, else an
    /// open one of the same privacy.
    var translator: BrowserWindowController? {
        if let openSource { return openSource }
        return WindowManager.shared.controllers.last { $0.tabManager.isPrivate == isPrivate }
    }

    /// View › Translate Page, and the page's menu: translates the page here, or shows it as it was.
    @objc func translatePage(_ sender: Any?) {
        guard !isLeaving, holdsPage else { return }
        translator?.translatePage(tab: tab)
    }

    /// The Zigzag Mini a window is, for a page's menu that asks to translate.
    static func showing(_ window: NSWindow?) -> MiniWindowController? {
        window.flatMap { window in all.first { $0.window === window } }
    }
    @objc func findNextMatch(_ sender: Any?) { findBar.next(backwards: false) }
    @objc func findPreviousMatch(_ sender: Any?) { findBar.next(backwards: true) }
    @objc func useSelectionForFind(_ sender: Any?) { findBar.findSelection() }

    static var sectionNotFound: String {
        String(localized: "Couldn’t find that part of the page, so the whole page is shown.",
               comment: "Toast in Zigzag Mini, the small window for one page, when the part of the page picked with Open Section in Zigzag Mini can't be found after loading.")
    }

    /// Frames a section before its page answers: its layout, its scale and the window's narrowest. `scale`: the one it's
    /// shown at; nil for what its size asks for.
    private func startSection(_ section: MiniSection, scale: CGFloat?, in window: NSWindow, overlaysChrome overlays: Bool) {
        let screen = window.screen?.visibleFrame.size
        let scale = scale ?? MiniSection.opening(for: section.size, on: screen, overlaysChrome: overlays).scale
        self.section = section
        sectionURL = tab.url
        sectionHasLoaded = false
        sectionNeedsInitialPlacement = true
        root.card.sectionIsPlaced = false
        sectionOpeningScale = scale
        sectionScale = scale
        sectionLayout = section.layoutViewport
        sectionRoomSize = .zero
        window.minSize = MiniSection.minimumWindowSize(for: section.size, on: screen, overlaysChrome: overlays)
        root.card.setSectionLayout(sectionLayout, renderScale: MiniSection.renderScale(for: section.size, layout: sectionLayout,
                                                                                       presentationScale: scale))
        root.card.setSectionCrop(nil)
    }

    /// A section whose page couldn't be loaded, kept until it can: what it shows, and the window's size for it.
    private struct WaitingSection {
        let section: MiniSection
        let url: URL
        let size: NSSize
        let scale: CGFloat
        let zoom: CGFloat
    }
    private var waitingSection: WaitingSection?

    /// The page couldn't be loaded: what went wrong shows whole, at the Mini's ordinary size.
    private func putSectionAside() {
        guard let section, let window, let url = sectionURL ?? tab.url else { return }
        let waiting = WaitingSection(section: section, url: url, size: window.frame.size, scale: sectionCurrentScale, zoom: sectionRestoredZoom)
        endSection(resettingPage: true, resetScroll: false)
        waitingSection = waiting
    }

    /// The page is back: so is its section, in its own size at the window's top left corner. Not on another page.
    private func bringSectionBack() {
        guard let waiting = waitingSection else { return }
        waitingSection = nil
        guard let window, let url = tab.url, Self.samePage(url, waiting.url), holdsPage, !isLeaving, !isDockedInPage else { return }
        sectionRestoredZoom = waiting.zoom
        startSection(waiting.section, scale: waiting.scale, in: window, overlaysChrome: chromePresentation == .overlay)
        let old = window.frame
        sectionSettingFrame = true
        window.setFrame(NSRect(x: old.minX, y: old.maxY - waiting.size.height, width: waiting.size.width, height: waiting.size.height), display: true)
        sectionSettingFrame = false
        showPage()
        watchSectionScrolling()
        followSection()
        refreshStrip()
    }

    /// Back to the whole page, at its own size, from the top.
    @objc func showWholePage(_ sender: Any? = nil) {
        endSection(resettingPage: true)
    }

    /// Ends following an element, removing isolation and restoring the page to its own size and scroll. `resettingPage`
    /// is false for a caller that wants the page left where it is; `resetScroll` is false during navigation so the
    /// destination's own anchor scroll is not overwritten.
    private func endSection(resettingPage: Bool, resetScroll: Bool = true) {
        let sourceURL = sectionURL ?? tab.url
        waitingSection = nil
        section = nil
        sectionURL = nil
        sectionHasLoaded = false
        sectionNeedsInitialPlacement = true
        sectionBox = nil
        sectionScale = nil
        sectionOpeningScale = 1
        sectionLayout = .zero
        sectionRoomSize = .zero
        sectionPendingResizeScale = nil
        sectionSettingFrame = false
        sectionMeasuredRender = nil
        sectionHeldRender = nil
        sectionSettling = 0
        sectionDragScale = nil
        root.card.sectionStretch = 1
        root.card.sectionIsPlaced = true
        sectionGeneration &+= 1
        followToken &+= 1
        followWork?.cancel()
        followWork = nil
        stopObservingSectionPage()
        if let webView = tab.webView {
            webView.runOwnScript(MiniSection.stopGuardScript)
            webView.allowsMagnification = true
            // The section's pageZoom was its fixed layout scale: give the whole page back the zoom it had—a private
            // window's unsaved zoom, else the site's own.
            let zoom = tab.isPrivate ? sectionRestoredZoom : tab.url.map { ZoomLevels.zoom(for: $0) } ?? 1
            tab.restoreSectionZoom(zoom, for: sourceURL)
            webView.magnification = 1
        }
        tab.webView?.onUserScroll = nil
        root.card.setSectionCrop(nil)
        root.card.setSectionLayout(nil)
        window?.minSize = Tokens.Metric.miniWindowMinSize
        root.card.needsLayout = true
        root.layoutSubtreeIfNeeded()
        refreshStrip()
        if resettingPage {
            if let window { restoreWholePageFrame(window) }
            tab.webView?.magnification = 1
            if resetScroll {
                tab.webView?.runOwnScript("window.scrollTo({ left: 0, top: 0, behavior: 'instant' }); 0")
            }
        }
    }

    /// Show the Whole Page returns to the normal standalone Mini window shape, keeping its top edge where it was on
    /// screen instead of leaving it in the picked element's tall or short shape.
    private func restoreWholePageFrame(_ window: NSWindow) {
        let area = window.screen?.visibleFrame ?? NSRect(origin: .zero, size: Tokens.Metric.windowDefaultSize)
        let normal = Self.openingSize
        let size = NSSize(width: min(normal.width, area.width), height: min(normal.height, area.height))
        let old = window.frame
        let x = min(max(area.minX, old.minX), max(area.minX, area.maxX - size.width))
        let top = min(max(area.minY + size.height, old.maxY), area.maxY)
        let frame = NSRect(x: x, y: top - size.height, width: size.width, height: size.height)
        sectionSettingFrame = true
        window.setFrame(frame, display: true)
        sectionSettingFrame = false
    }

    /// The same document: an address that changes only after # (an anchor) keeps the section.
    static func samePage(_ a: URL, _ b: URL) -> Bool {
        var a = URLComponents(url: a, resolvingAgainstBaseURL: false), b = URLComponents(url: b, resolvingAgainstBaseURL: false)
        a?.fragment = nil
        b?.fragment = nil
        return a?.url == b?.url
    }

    /// The page's room, under the strip when it's in the window: what the section crop is visible through.
    private var sectionViewport: CGSize {
        let card = root.card.frame.size
        if card.width > 1, card.height > 1 { return card }
        let bounds = root.bounds.size
        let strip: CGFloat = chromePresentation == .overlay ? 0 : Tokens.Metric.miniStripHeight
        return CGSize(width: bounds.width, height: max(0, bounds.height - strip))
    }

    private var sectionCrop: MiniSectionCrop? { root.card.sectionCrop }

    private var sectionCurrentScale: CGFloat {
        sectionScale ?? sectionOpeningScale
    }

    /// Puts the page observer in place for this document. Scroll ownership itself is in the page's guard script
    /// (installed by each follow), not on `BrowserWebView.scrollWheel`: wheel, touch and key events all reach the
    /// page, and a user scroll never turns following off.
    private func watchSectionScrolling() {
        observeSectionPage()
    }

    /// Watches the page the section is in, so movement made by the page itself (lazy content, fonts, a reflow, or a
    /// scroll it runs) is followed. Reinstalled for each document and web view.
    private func observeSectionPage() {
        let current = tab.webView
        if let previous = sectionObservedWebView {
            previous.configuration.userContentController.removeScriptMessageHandler(forName: sectionObserverName,
                                                                                   contentWorld: .defaultClient)
            if previous !== current {
                previous.runOwnScript(MiniSection.stopObservingScript)
                previous.runOwnScript(MiniSection.stopGuardScript)
                previous.allowsMagnification = true
            }
        }
        sectionObservedWebView = nil
        guard let selector = section?.selector, let webView = current else { return }
        // A section owns magnification itself (fit, zoom buttons, resize); a trackpad pinch must not move WebKit's
        // magnification behind the crop's back and leave it out of step.
        webView.allowsMagnification = false
        let content = webView.configuration.userContentController
        content.add(sectionPageObserver, contentWorld: .defaultClient, name: sectionObserverName)
        sectionObservedWebView = webView
        webView.runOwnScript(MiniSection.observeScript(handler: sectionObserverName, selector: selector))
    }

    private func stopObservingSectionPage() {
        if let webView = sectionObservedWebView {
            webView.configuration.userContentController.removeScriptMessageHandler(forName: sectionObserverName,
                                                                                   contentWorld: .defaultClient)
            webView.runOwnScript(MiniSection.stopObservingScript)
        }
        sectionObservedWebView = nil
    }

    /// The page changed around the element (layout, lazy content, a scroll it made itself): follow it again after
    /// the changes settle.
    func sectionPageChanged() {
        guard section != nil else { return }
        scheduleFollow(after: 0.15)
    }

    /// Follows after the page settles, coalescing bursts of changes into one follow.
    private func scheduleFollow(after delay: TimeInterval) {
        guard section != nil else { return }
        followWork?.cancel()
        let generation = sectionGeneration
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.sectionGeneration == generation, self.section != nil else { return }
                self.followSection()
            }
        }
        followWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Isolates and places the element and frames it: the fixed CSS layout viewport stays at the captured source
    /// viewport (expanded only if needed to paint the element), and the measured element box drives the clip. A page
    /// that draws its content after loading answers nothing at first, so it's asked again; a section that's gone
    /// leaves the whole page showing.
    private func followSection(tries: Int = 0) {
        // While the window is dragged the page stays as drawn; it's followed again as the drag ends.
        guard let section, let webView = tab.webView, sectionDragScale == nil else { return }
        followWork?.cancel()
        followWork = nil
        let generation = sectionGeneration
        followToken &+= 1
        let token = followToken
        let room = sectionViewport
        guard room.width > 1, room.height > 1 else {
            retryFollowingSection(tries: tries, generation: generation, token: token)
            return
        }
        let scale = max(sectionCurrentScale, 0.0001)
        let layout = sectionLayout
        let element = sectionBox?.size ?? section.size
        let renderScale = sectionRender(for: element, layout: layout, scale: scale)
        root.card.setSectionLayout(layout, renderScale: renderScale)
        syncSectionRendering(scale: scale, layout: layout, element: element)
        root.layoutSubtreeIfNeeded()
        webView.allowsMagnification = false
        // Zigzag's own world: page code can't answer for the element or see the selector. Guard isolation is
        // installed (or re-installed for a new document), then the element is scrolled into view and measured in
        // the same JavaScript step; one measured box drives the crop. The guard keeps the document and its ancestors
        // locked while routing wheel, touch and key scrolling to scrollable descendants inside the element.
        let script = MiniSection.isolateScript(for: section.selector, gutters: section.gutters) + ";\n"
            + MiniSection.placeScript(for: section.selector, resetScroll: sectionNeedsInitialPlacement)
        webView.runOwnScript(script) { [weak self] result in
            MainActor.assumeIsolated {
                guard let self, self.sectionGeneration == generation, self.followToken == token,
                      self.section != nil, let webView = self.tab.webView else { return }
                guard case .success(let answer) = result, let box = MiniSection.viewportPlace(answer) else {
                    self.retryFollowingSection(tries: tries, generation: generation, token: token)
                    return
                }
                let known = self.sectionBox?.size ?? section.size
                let resized = abs(known.width - box.width) > 0.5 || abs(known.height - box.height) > 0.5
                if resized { self.sectionHeldRender = self.sectionMeasuredRender.map { abs($0 - renderScale) < 0.0001 } == true ? nil : renderScale }
                self.sectionMeasuredRender = renderScale
                let applied = self.reframeSectionIfSizeChanged(to: box.size)
                if self.sectionNeedsInitialPlacement {
                    self.sectionNeedsInitialPlacement = false
                }
                self.applySectionCrop(box: box, scale: applied)
                self.sectionURL = self.tab.url
                // Drawn at another scale now: the page moved with it, so it's placed again before it shows.
                if abs(webView.pageZoom - renderScale) > 0.0001, self.sectionSettling < 4 {
                    self.sectionSettling += 1
                    self.followSection()
                    return
                }
                self.sectionSettling = 0
                self.sectionHasLoaded = true
                self.root.card.sectionIsPlaced = true
            }
        }
    }

    /// The render scale for an element at a presentation scale: the one held for its text, while that covers it.
    private func sectionRender(for element: CGSize, layout: CGSize, scale: CGFloat) -> CGFloat {
        let render = MiniSection.renderScale(for: element, layout: layout, presentationScale: scale)
        if let held = sectionHeldRender, held >= render - 0.0001 { return held }
        return render
    }

    /// Shows the section at a scale you chose. In a drag of the window's edge the picture is enlarged; otherwise the
    /// page is drawn at it and placed again at once, since a page scrolls as its zoom changes.
    private func rescaleSection(to scale: CGFloat) {
        if let drawn = sectionDragScale {
            sectionScale = scale
            sectionRoomSize = sectionViewport
            root.card.sectionStretch = scale / drawn
            root.layoutSubtreeIfNeeded()
            return
        }
        if abs(scale - sectionCurrentScale) > 0.0001 { sectionHeldRender = nil }
        applySectionCrop(scale: scale)
        if sectionBox != nil { followSection() }
    }

    func windowWillStartLiveResize(_ notification: Notification) {
        guard section != nil, sectionBox != nil else { return }
        followToken &+= 1
        sectionDragScale = max(sectionCurrentScale, 0.0001)
    }

    /// Gives the section web view its capped render frame: `pageZoom` lays the fixed CSS layout out at `layout`, and
    /// magnification multiplies the rendered scale back to the presentation scale, keeping the site's CSS layout
    /// untouched while the frame only covers the element's rendered box and never grows to `layout × zoom`.
    @discardableResult
    private func syncSectionRendering(scale: CGFloat, layout: CGSize, element: CGSize) -> CGSize {
        let s = max(scale, 0.0001)
        let render = sectionRender(for: element, layout: layout, scale: s)
        let frameSize = MiniSection.renderedFrameSize(layout: layout, renderScale: render)
        let magnification = s / render
        if let webView = tab.webView {
            if abs(webView.pageZoom - render) > 0.0001 { webView.pageZoom = render }
            if abs(webView.frame.width - frameSize.width) > 0.5 || abs(webView.frame.height - frameSize.height) > 0.5 {
                webView.frame = NSRect(origin: webView.frame.origin, size: frameSize)
            }
            if abs(webView.magnification - magnification) > 0.0001 { webView.magnification = magnification }
            webView.allowsMagnification = false
        }
        root.card.setSectionLayout(layout, renderScale: render)
        return frameSize
    }

    /// The page itself changed the picked element's size: keep the current linear zoom (clamped to the new element's
    /// bounds), resize the window to the new element's aspect ratio at that scale, and update Actual Size's opening
    /// fit. The fixed layout viewport stays frozen at the size chosen when the section opened. Returns the scale to
    /// apply.
    private func reframeSectionIfSizeChanged(to target: CGSize) -> CGFloat {
        guard let currentSection = section, target.width > 0, target.height > 0 else { return sectionCurrentScale }
        if let previous = sectionBox,
           abs(previous.width - target.width) <= 0.5, abs(previous.height - target.height) <= 0.5 { return sectionCurrentScale }
        let overlays = chromePresentation == .overlay
        let screen = window?.screen?.visibleFrame.size
        let opening = MiniSection.opening(for: target, on: screen, overlaysChrome: overlays)
        sectionOpeningScale = opening.scale
        var updated = currentSection
        updated.size = target
        section = updated
        let minScale = MiniSection.minimumScale(for: target, on: screen, overlaysChrome: overlays)
        let maxScale = MiniSection.maximumScale(for: target, on: screen, overlaysChrome: overlays)
        let scale = max(0.0001, min(max(sectionCurrentScale, minScale), maxScale))
        if let window {
            let frame = window.frame
            let size = sectionFrameSize(for: target, scale: scale, overlaysChrome: overlays)
            if abs(size.width - frame.width) > 0.5 || abs(size.height - frame.height) > 0.5 {
                sectionSettingFrame = true
                window.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height,
                                       width: size.width, height: size.height),
                                display: true)
                sectionSettingFrame = false
            }
            window.minSize = MiniSection.minimumWindowSize(for: target, on: screen, overlaysChrome: overlays)
        }
        return scale
    }

    /// The aspect-locked window size for a section at a uniform scale, with the strip counted when it is in the
    /// window.
    private func sectionFrameSize(for target: CGSize, scale: CGFloat, overlaysChrome: Bool) -> CGSize {
        let strip: CGFloat = overlaysChrome ? 0 : Tokens.Metric.miniStripHeight
        let width = max(1, (target.width * scale).rounded())
        let height = max(1, (target.height * scale + strip).rounded())
        return CGSize(width: width, height: height)
    }

    /// Applies the crop to the card and lays it out. The page's web view keeps the frozen CSS layout viewport
    /// (`frame / pageZoom`), while its capped render frame and `pageZoom` × magnification share the uniform
    /// presentation scale; only the holder's offset in the full-room clip changes for the measured element's place,
    /// so the page's layout is never touched.
    private func applySectionCrop(box: CGRect? = nil, scale: CGFloat? = nil) {
        guard let currentSection = section, root.card.sectionLayoutSize != nil,
              let currentBox = box ?? sectionBox else { return }
        let applied = max(scale ?? sectionCurrentScale, 0.0001)
        root.needsLayout = true
        root.layoutSubtreeIfNeeded()
        let layout = sectionLayout
        sectionBox = currentBox
        sectionScale = applied
        sectionRoomSize = sectionViewport
        if let window {
            let minimum = MiniSection.minimumWindowSize(for: currentSection.size,
                                                        on: window.screen?.visibleFrame.size,
                                                        overlaysChrome: chromePresentation == .overlay)
            if window.minSize != minimum { window.minSize = minimum }
        }
        let render = sectionRender(for: currentBox.size, layout: layout, scale: applied)
        syncSectionRendering(scale: applied, layout: layout, element: currentBox.size)
        let crop = MiniSectionCrop(element: currentBox, scale: applied, renderScale: render)
        if root.card.sectionCrop != crop {
            root.card.setSectionCrop(crop)
            root.card.needsLayout = true
        }
        root.layoutSubtreeIfNeeded()
    }

    /// Keeps asking while the page draws itself. Once it has loaded and still has nothing that matches, the section
    /// is gone: the whole page shows instead.
    private func retryFollowingSection(tries: Int, generation: Int, token: Int) {
        guard sectionGeneration == generation, followToken == token, section != nil else { return }
        let waiting = tab.isLoading || tab.webView?.url == nil
        // A page that never finishes loading is asked for at most 30 seconds.
        if (!waiting && tries >= 12) || tries >= 60 {
            endSection(resettingPage: true)
            Toast.show(Self.sectionNotFound, symbol: "scope", duration: Toast.confirmationDuration, over: overlay, area: promptToastPlace.area)
            return
        }
        let next = tries + 1
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self, self.sectionGeneration == generation, self.followToken == token,
                  self.section != nil else { return }
            self.followSection(tries: next)
        }
    }

    @objc func zoomIn(_ sender: Any?) {
        if section != nil {
            setSectionMagnification(MiniSection.zoomStep(from: sectionCurrentScale, by: 1))
            return
        }
        guard !tab.zoomPDF(1), let webView = tab.webView else { return }
        setZoom(ZoomLevels.step(webView.pageZoom, by: 1))
    }

    @objc func zoomOut(_ sender: Any?) {
        if section != nil {
            setSectionMagnification(MiniSection.zoomStep(from: sectionCurrentScale, by: -1))
            return
        }
        guard !tab.zoomPDF(-1), let webView = tab.webView else { return }
        setZoom(ZoomLevels.step(webView.pageZoom, by: -1))
    }

    @objc func actualSize(_ sender: Any?) {
        if let section {
            let target = sectionBox?.size ?? section.size
            let overlays = chromePresentation == .overlay
            let screen = window?.screen?.visibleFrame.size
            let opening = MiniSection.opening(for: target, on: screen, overlaysChrome: overlays)
            sectionOpeningScale = opening.scale
            sectionPendingResizeScale = nil
            if let window, target.width > 0, target.height > 0 {
                let frame = window.frame
                sectionSettingFrame = true
                window.setFrame(NSRect(x: frame.midX - opening.size.width / 2, y: frame.maxY - opening.size.height,
                                       width: opening.size.width, height: opening.size.height),
                                display: true)
                sectionSettingFrame = false
            }
            if sectionBox == nil { followSection() } else { rescaleSection(to: opening.scale) }
            return
        }
        if tab.zoomPDF(0) { return }
        setZoom(ZoomLevels.defaultZoom)
        tab.webView?.magnification = 1
    }

    /// The zoom buttons change the section's linear zoom without reflowing the page, relative to the scale its
    /// displayed room is actually at, bounded by the minimum readable width and the screen's usable room. The window
    /// grows or shrinks with the element, keeping its aspect ratio. The scale never changes the page's layout or saves
    /// a site zoom. Actual Size returns to the opening fit and window size.
    private func setSectionMagnification(_ zoom: CGFloat) {
        guard section != nil, let window else { return }
        let target = sectionBox?.size ?? section?.size ?? .zero
        guard target.width > 0, target.height > 0 else { return }
        let overlays = chromePresentation == .overlay
        let screen = window.screen?.visibleFrame.size
        let minScale = MiniSection.minimumScale(for: target, on: screen, overlaysChrome: overlays)
        let maxScale = MiniSection.maximumScale(for: target, on: screen, overlaysChrome: overlays)
        let scale = max(0.0001, min(max(zoom, minScale), maxScale))
        guard abs(scale - sectionCurrentScale) > 0.001 else { return }
        let frame = window.frame
        let size = sectionFrameSize(for: target, scale: scale, overlaysChrome: overlays)
        sectionSettingFrame = true
        sectionPendingResizeScale = nil
        window.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height,
                               width: size.width, height: size.height),
                        display: true)
        sectionSettingFrame = false
        rescaleSection(to: scale)
    }

    /// The same zoom a tab keeps for the site, so the page looks the same once it moves into Zigzag.
    private func setZoom(_ zoom: CGFloat) {
        guard let webView = tab.webView, let url = tab.url else { return }
        webView.pageZoom = zoom
        // A private Mini's zoom lasts only as long as the page: nothing about the site is saved.
        if !tab.isPrivate { ZoomLevels.set(zoom, for: url) }
        Toast.show(ZoomLevels.percent(zoom), symbol: zoom < 1 ? "minus.magnifyingglass" : zoom > 1 ? "plus.magnifyingglass" : "magnifyingglass",
                   over: overlay, area: promptToastPlace.area)
    }

    /// ⌥⌘I again puts it away, as in a browser window.
    @objc func showWebInspector(_ sender: Any?) {
        guard let webView = tab.webView, webView.responds(to: NSSelectorFromString("_inspector")),
              let inspector = webView.perform(NSSelectorFromString("_inspector"))?.takeUnretainedValue() as? NSObject else { return }
        inspector.callIfPresent(inspector.inspectorFlag("isVisible") ? "close" : "show")
    }

    // MARK: Closing

    /// The page may go without asking: it closed itself, or Leave was the answer.
    private var pageMayLeave = false

    /// Asks a page of its own whether it may go, as its tab would; at once for a borrowed tab's page, which stays.
    func askToClosePage(_ done: @escaping (Bool) -> Void) {
        guard !pageMayLeave, !isBorrowingPage, !isEndingBorrow, !movedOut else { done(true); return }
        tab.askToLeave { [weak self] leaves in
            if leaves { self?.pageMayLeave = true }
            done(leaves)
        }
    }

    func askToLeave(_ done: @escaping (Bool) -> Void) { askToClosePage(done) }
    /// Asked again the next time.
    func staysAfterAll() { pageMayLeave = false }

    /// Closing fades it away first, however it's closed (⌘W, the red light, an extension); the page goes with it. A
    /// page of its own with changes it may lose asks first, as its tab would; Stay keeps the window.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if isLeaving {
            // Asked to close while already leaving: a lost fade completion must not leave the page lent to a window
            // nobody can reach, so finish it now.
            if isBorrowingPage { endBorrowingNow() }
            return false
        }
        // A borrowed page still presenting its video ends it before its window closes and moves back to its tab.
        if endPresentationBeforeMoving(replaces: false, then: { [weak self] in
            guard let self, let window = self.window, !self.isClosing, !self.isLeaving else { return }
            _ = self.windowShouldClose(window)
        }) { return false }
        var answered: Bool?
        var waiting = false
        askToClosePage { [weak self] leaves in
            guard waiting else { answered = leaves; return }
            guard leaves, let self, !self.isClosing else { return }
            _ = self.windowShouldClose(sender)
        }
        guard answered == true else {
            waiting = answered == nil
            return false
        }
        // Opened from another app and closed straight from here: back to that app, before this one fades, so no
        // browser window comes forward in its place.
        if let app = returnTo, !app.isTerminated, NSApp.keyWindow === window, Self.all.count == 1, !ZigzagApplication.staysBehind {
            app.activate()
        }
        commandBar.dismiss(restoringFocus: false)
        fadeAway { [weak self] in self?.window?.close() }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        DebugRecording.record(.windowClosed, "Zigzag Mini", site: tab.url?.host(), isPrivate: tab.isPrivate)
        followWork?.cancel()
        followWork = nil
        followToken &+= 1
        stopObservingSectionPage()
        tab.webView?.onUserScroll = nil
        // Closed from the keyboard, a menu or the app quitting while docked: the dim and the host's record go with it.
        if isDockedInPage {
            onInPageMiniClosed?()
            releaseDock()
        }
        removeChromePointerMonitor()
        root.cancelChromeReveal()
        root.onPointerOver = nil
        returnTo = nil
        isClosing = true
        settleLinksNote()
        madeFindBar?.hide()
        if SitePanel.isOpen(in: window) { SitePanel.closeCurrent() }
        pageGone.send()
        linkStatus.hide()
        Autofill.shared.forget(windowOf: window)
        let wasBorrowed = isBorrowingPage || isEndingBorrow
        let bookmarkPreview = previewBookmark != nil
        if bookmarkPreview {
            // A pinned page's card owns its one unloaded tab: closing the preview closes it, never the browser's list.
            tokens.removeAll()
            tabToken?.cancel()
            tabToken = nil
            tab.close()
        } else if isBorrowingPage {
            // The row's page goes back to its tab; closing the preview is not closing the page.
            giveBackBorrowedPage()
        } else if !wasBorrowed, !movedOut {
            tokens.removeAll()
            tabToken?.cancel()
            tabToken = nil
            if #available(macOS 15.4, *) { ExtensionCenter.tabClosed(tab, windowClosing: true) }
            tab.close()
        }
        if wasBorrowed || bookmarkPreview { tokens.removeAll() }
        if #available(macOS 15.4, *), !wasBorrowed, !bookmarkPreview { ExtensionCenter.pageWindowClosed(self) }
        // Getting started's ⇧-click step is done once a Mini from a page closes or moves into a tab. The edge
        // preview borrows a tab that was never a ⇧-click Mini, so closing it is not that step.
        if fromPage, !openedAsPreview, !wasBorrowed, !bookmarkPreview { Tutorial.complete("peek") }
        keepOnTopToken.map(NotificationCenter.default.removeObserver)
        keepOnTopToken = nil
        Self.all.removeAll { $0 === self }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        hadKeyboard = true
        // A borrowed page is the browser's tab, not a Mini the extensions know: only a Mini of its own tells them.
        if #available(macOS 15.4, *), !isBorrowingPage, previewBookmark == nil { ExtensionCenter.pageWindowFocused(self) }
        // Became key: show a held question.
        promptFrontChanged.send()
    }

    func windowDidResignKey(_ notification: Notification) {
        // No longer key: the question waits and the edge glows.
        promptFrontChanged.send()
    }

    /// Resizing a section Mini is always a uniform linear zoom of the fixed layout box, relative to the scale its
    /// displayed room is actually at: every edge and corner drag keeps the element's aspect ratio, changing the scale
    /// linearly from the dimension(s) the drag changed and clamping only to the minimum readable width and the
    /// screen's usable room. The page never reflows.
    func windowWillResize(_ sender: NSWindow, to proposed: NSSize) -> NSSize {
        guard let section else { return proposed }
        let target = sectionBox?.size ?? section.size
        guard target.width > 0, target.height > 0 else { return proposed }
        let overlays = chromePresentation == .overlay
        let strip: CGFloat = overlays ? 0 : Tokens.Metric.miniStripHeight
        let current = sender.frame.size
        let currentWidth = max(1, current.width)
        let currentRoomHeight = max(1, current.height - strip)
        let proposedWidth = max(1, proposed.width)
        let proposedRoomHeight = max(1, proposed.height - strip)
        let widthChanged = abs(proposedWidth - current.width) > 0.5
        let heightChanged = abs(proposed.height - current.height) > 0.5
        if !widthChanged && !heightChanged { return current }
        let screen = sender.screen?.visibleFrame.size
        let minScale = MiniSection.minimumScale(for: target, on: screen, overlaysChrome: overlays)
        let maxScale = MiniSection.maximumScale(for: target, on: screen, overlaysChrome: overlays)
        let currentScale = max(sectionCurrentScale, 0.0001)
        let proposedScale: CGFloat
        if widthChanged && heightChanged {
            // Corner drag: scale uniformly to stay within the dragged rectangle, relative to the room shown now.
            proposedScale = currentScale * min(proposedWidth / currentWidth, proposedRoomHeight / currentRoomHeight)
        } else if widthChanged {
            // Left/right edge drag: linear zoom from the new width.
            proposedScale = currentScale * (proposedWidth / currentWidth)
        } else {
            // Top/bottom edge drag: linear zoom from the new height.
            proposedScale = currentScale * (proposedRoomHeight / currentRoomHeight)
        }
        let scale = max(0.0001, min(max(proposedScale, minScale), maxScale))
        let size = sectionFrameSize(for: target, scale: scale, overlaysChrome: overlays)
        if abs(size.width - current.width) < 0.5 && abs(size.height - current.height) < 0.5 {
            sectionPendingResizeScale = nil
            return current
        }
        sectionPendingResizeScale = scale
        return NSSize(width: size.width, height: size.height)
    }

    /// Applies a resize as a linear zoom of the fixed layout box, relative to the displayed room. A frame change that
    /// bypassed `windowWillResize` (system tiling, a direct `setFrame` with another ratio) is snapped back to an
    /// aspect-locked frame at the linear scale its changed dimension implies.
    func windowDidResize(_ notification: Notification) {
        guard section != nil, let window, !sectionSettingFrame else { return }
        root.needsLayout = true
        root.layoutSubtreeIfNeeded()
        guard let section else { return }
        let target = sectionBox?.size ?? section.size
        guard target.width > 0, target.height > 0 else { return }
        let overlays = chromePresentation == .overlay
        if let pending = sectionPendingResizeScale {
            sectionPendingResizeScale = nil
            rescaleSection(to: max(pending, 0.0001))
            return
        }
        let oldScale = max(sectionCurrentScale, 0.0001)
        let room = sectionViewport
        let screen = window.screen?.visibleFrame.size
        let minScale = MiniSection.minimumScale(for: target, on: screen, overlaysChrome: overlays)
        let maxScale = MiniSection.maximumScale(for: target, on: screen, overlaysChrome: overlays)
        let expectedWidth = target.width * oldScale
        let expectedHeight = target.height * oldScale
        if abs(room.width - expectedWidth) <= 0.5, abs(room.height - expectedHeight) <= 0.5 {
            rescaleSection(to: oldScale)
            return
        }
        let recorded = sectionRoomSize
        let oldWidth = recorded.width > 1 ? recorded.width : expectedWidth
        let oldHeight = recorded.height > 1 ? recorded.height : expectedHeight
        let widthDriven = abs(room.width - oldWidth) >= abs(room.height - oldHeight)
        let proposedScale = oldScale * (widthDriven ? room.width / max(1, oldWidth) : room.height / max(1, oldHeight))
        let scale = max(0.0001, min(max(proposedScale, minScale), maxScale))
        let frame = window.frame
        let size = sectionFrameSize(for: target, scale: scale, overlaysChrome: overlays)
        if abs(size.width - frame.width) > 0.5 || abs(size.height - frame.height) > 0.5 {
            sectionSettingFrame = true
            window.setFrame(NSRect(x: frame.midX - size.width / 2, y: frame.maxY - size.height,
                                   width: size.width, height: size.height),
                            display: true)
            sectionSettingFrame = false
            root.needsLayout = true
            root.layoutSubtreeIfNeeded()
        }
        rescaleSection(to: scale)
    }

    /// A section box is not zoomed to AppKit's standard frame: its width, height and element scale obey the
    /// aspect-locked linear-zoom rules.
    func windowWillUseStandardFrame(_ window: NSWindow, defaultFrame newFrame: NSRect) -> NSRect {
        section != nil ? window.frame : newFrame
    }

    func windowShouldZoom(_ window: NSWindow, toFrame newFrame: NSRect) -> Bool {
        section == nil
    }

    /// Remember the manual size for the next one.
    func windowDidEndLiveResize(_ notification: Notification) {
        if let drawn = sectionDragScale {
            sectionDragScale = nil
            let scale = sectionCurrentScale
            root.card.sectionStretch = 1
            sectionScale = drawn
            rescaleSection(to: scale)
        }
        guard section == nil, let size = window?.frame.size else { return }
        Self.rememberedSize = size
    }

    // MARK: Handing off to an app

    /// Whether a Zigzag Mini closes after its page opened a Mac app: always when it has no page (the link went straight
    /// to the app), and for external links when the page got there itself, not by a click (a sign-in returning to the
    /// app, a meeting link).
    nonisolated static func closesAfterOpeningApp(hasPage: Bool, fromAnotherApp: Bool, isMainFrame: Bool, linkClick: Bool) -> Bool {
        !hasPage || (fromAnotherApp && isMainFrame && !linkClick)
    }

    /// A page opened an app (`ExternalLinks`): close its Zigzag Mini when there's nothing left to show, leaving the app
    /// in front.
    static func pageOpenedApp(_ webView: WKWebView, isMainFrame: Bool, linkClick: Bool) {
        guard let mini = all.first(where: { $0.tab.webView === webView }), !mini.isLeaving, !mini.movedOut else { return }
        let hasPage = webView.backForwardList.currentItem != nil && webView.url.map { $0.absoluteString != "about:blank" } ?? false
        guard closesAfterOpeningApp(hasPage: hasPage, fromAnotherApp: mini.fromAnotherApp, isMainFrame: isMainFrame, linkClick: linkClick) else { return }
        // The opened app comes forward, not the link's source app.
        mini.returnTo = nil
        mini.window?.performClose(nil)
    }
}

// MARK: - Through an update's restart

extension MiniWindowController {
    /// This window as an update's restart brings it back: its page, back/forward list, space, place and Keep on Top.
    var savedForRelaunch: UpdateRelaunch.Mini? {
        // A docked Mini belongs to its page: reopening it as a window would strand a second copy of the page.
        guard !isLeaving, !isDockedInPage, !isPrivate, let window, let url = tab.url else { return nil }
        // A section waiting for its page to load goes along too, at its own size.
        let waiting = section == nil ? waitingSection.flatMap { Self.samePage(url, $0.url) ? $0 : nil } : nil
        let frame = waiting.map { NSRect(x: window.frame.minX, y: window.frame.maxY - $0.size.height, width: $0.size.width, height: $0.size.height) } ?? window.frame
        return UpdateRelaunch.Mini(url: url, title: tab.title, spaceID: tab.spaceID,
                                   frame: WindowPlace.numbers(frame), displays: WindowPlace.displays(showing: window.frame),
                                   keepOnTop: KeepOnTop.isOn(window), interactionState: tab.interactionStateForSaving,
                                   section: (section ?? waiting?.section).map {
                                       .init(selector: $0.selector, size: $0.size, viewport: $0.viewport, gutters: $0.gutters,
                                             zoom: waiting?.zoom ?? sectionRestoredZoom)
                                   })
    }

    /// Opens one again as it was before an update's restart. A space that's gone gives way to the one Zigzag Mini
    /// uses now; a place on a screen no longer there, to the middle of the screen.
    @discardableResult
    static func reopen(_ saved: UpdateRelaunch.Mini) -> MiniWindowController {
        let space = Library.shared.space(saved.spaceID) != nil ? saved.spaceID : MiniQuickOpen.space.id
        let tab = Tab(url: saved.url, title: saved.title, spaceID: space, interactionState: saved.interactionState)
        // Its page starts no sound until you use it.
        tab.isRestored = true
        let area = NSScreen.main?.visibleFrame ?? NSRect(origin: .zero, size: Tokens.Metric.windowDefaultSize)
        let frame = WindowPlace.restored(saved.frame, savedOn: saved.displays)
        let section = saved.section.map { MiniSection(selector: $0.selector, size: $0.size, viewport: $0.viewport, gutters: $0.gutters) }
        // The part it showed, at the size it showed it; made to fit a smaller screen, as big as it would open there.
        var opening = section.map { MiniSection.opening(for: $0.size, on: area.size, overlaysChrome: chromeMode(for: .standalone) == .overlay) }
        if let section, let frame, section.size.width > 0, saved.frame.count == 4,
           abs(frame.width - saved.frame[2]) < 1, abs(frame.height - saved.frame[3]) < 1 {
            opening = MiniSection.Opening(size: frame.size, scale: max(0.0001, frame.width / section.size.width))
        }
        let place = frame.map { frame in
            opening.map { NSRect(x: frame.minX, y: frame.maxY - $0.size.height, width: $0.size.width, height: $0.size.height) } ?? frame
        }
        let controller = make(tab: tab, frame: place ?? Self.frame(size: opening?.size ?? openingSize, in: area, taken: all.compactMap { $0.window?.frame }),
                              overFullScreen: false, section: section, sectionOpening: opening,
                              sectionRestoredZoom: saved.section?.zoom)
        present(controller, focusesPage: false)
        if saved.keepOnTop, let window = controller.window { KeepOnTop.set(true, for: window) }
        return controller
    }
}

extension MiniWindowController: SideButtonHistory {
    func sideButtonHistory(back: Bool) -> NSMenu? { BrowserWindowController.historyMenu(of: tab.webView, back: back) }
}

extension MiniWindowController: SitePanelPageHost {
    var listsExtensions: Bool { false }
    var partZoom: CGFloat? { section == nil ? nil : sectionCurrentScale }
    func setPartZoom(_ zoom: CGFloat) { setSectionMagnification(zoom) }
}

// MARK: - Its menu items

extension MiniWindowController: NSMenuItemValidation {
    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(openDocument(_:)):
            item.title = openTitle
            return tab.url != nil && !isLeaving
        case #selector(copyPageURL(_:)): return tab.url != nil && !isLeaving
        case #selector(goBack(_:)): return tabBackAction(tab) != .none
        case #selector(goForward(_:)): return tab.canGoForward
        case #selector(stopLoading(_:)): return tab.isLoading
        case #selector(showSiteControls(_:)): return BrowserWindowController.isWebPage(tab.url) && !movedOut && !isLeaving
        case #selector(showFindBar(_:)): return !isLeaving && findsText
        case #selector(printPage(_:)): return PagePrinting.canPrint(tab) && !movedOut && !isLeaving
        case #selector(findNextMatch(_:)), #selector(findPreviousMatch(_:)): return !isLeaving && madeFindBar?.hasQuery == true && findsText
        case #selector(translatePage(_:)):
            item.title = tab.isTranslated ? String(localized: "Show Original", comment: "Menu bar item: shows the translated page as it was.")
                                          : String(localized: "Translate Page", comment: "Menu bar item: translates the page.")
            return tab.url != nil && !isLeaving && holdsPage && translator != nil
        default: return !isLeaving
        }
    }
}

// MARK: - Find on its page

extension MiniWindowController: FindBarHost {
    func findBarVisibilityChanged(_ visible: Bool) {
        chromeActivityChanged()
    }

    var findBarHeaderHeight: CGFloat { promptTopRoom(for: nil) }
    var findBarOverlay: NSView { overlay }
    var findBarIsCovered: Bool { commandBar.isVisible || SitePanel.isOpen(in: window) || MenuPanel.isOpen(in: window) }
    var findableWebView: WKWebView? {
        if movedOut { return nil }
        if let viewer = tab.quickLookViewer { return viewer.searchedPage }
        return tab.webView
    }
    var findablePDF: PDFViewerView? { movedOut ? nil : tab.pdfViewer }
}

// MARK: - Its space

extension MiniWindowController: SpaceTinted {
    var tintSpace: SpaceInfo? { space }
}

/// Over the whole window, as in a browser window.
// MARK: - The command bar over it

extension MiniWindowController: CommandBarHost {
    var commandBarOverlay: NSView { root.barLayer }
    var commandBarPageFrame: NSRect { root.card.frame }
    /// Always over the page's site, in the middle of the strip, whatever opened it.
    func commandBarAnchor(asked: NSView?) -> NSView? { strip.anchor }
    var commandBarCentersOnAnchor: Bool { true }
    var commandBarFitsAnchor: Bool { true }
    var commandBarTabs: TabManager? { isPrivate ? source?.tabManager : MiniQuickOpen.tabs }
    var commandBarProfile: Profile { tab.profile }
    var commandBarTab: Tab? { tab }
    var commandBarSpace: SpaceInfo? { space }
    var commandBarIsPrivate: Bool { isPrivate }

    func commandBarWillShow() {
        linkStatus.hide()
        tab.webView?.linkPopup?.dismiss()
        strip.title.isHidden = true
        strip.isEditing = true
        chromeActivityChanged()
        strip.layoutSubtreeIfNeeded()
    }

    func commandBarRestoreFocus() {
        // Behind its card, a running page is in another window.
        if let webView = tab.webView, webView.window === window { window?.makeFirstResponder(webView) }
    }

    func commandBarDidHide() {
        strip.title.isHidden = false
        strip.isEditing = false
        chromeActivityChanged()
        PageQuestions.barClosed(in: self)
    }

    /// The field takes the strip's light or dark, not the window's: it sits in the strip.
    var commandBarAppearance: NSAppearance? { strip.effectiveAppearance }

    /// What you choose opens here, in place of this page; an open tab is gone to in its browser window.
    func commandBarOpen(_ kind: CommandResult.Kind, modifiers: NSEvent.ModifierFlags, editing: Bool) -> Bool {
        if MiniQuickOpen.switchToTab(kind) { return true }
        guard let page = MiniQuickOpen.page(for: kind) else { return true }
        tab.isSearchTab = page.search
        withPageOut { [tab = tab] in tab.load(page.url, by: .you, httpFallback: page.httpFallback) }
        strip.title.isHidden = false
        commandBarRestoreFocus()
        return true
    }
}

// MARK: - Its page's requests

extension MiniWindowController: TabHost {
    var hostWindow: NSWindow? { window }

    /// One page lives here: a link that asks for a tab of its own goes to a browser window, as a sign-in popup's does.
    func tab(_ tab: Tab, openURL url: URL, disposition: OpenDisposition, by sender: Tab.LoadSender = .page) {
        // A page's link (Tab sends only links to the web here): the page's doing wherever it opens.
        switch disposition {
        case .currentTab, .mini:
            tab.load(url, by: sender)
        case .newWindow, .privateWindow:
            WindowManager.shared.newWindowKeepingSession(url: url, isPrivate: isPrivate || disposition == .privateWindow, by: sender, profile: tab.linkProfile)
        case .foregroundTab, .backgroundTab:
            // Docked, a tab that comes to the front takes this window's focus and closes the peek. It stays here; a
            // background tab does not take the focus, so it is still a tab.
            if isDockedInPage, disposition == .foregroundTab {
                tab.load(url, by: sender)
                return
            }
            let target = browserTarget
            target.open(url, disposition: disposition, allowSwitch: false, by: sender, profile: tab.linkProfile)
            if disposition == .foregroundTab { target.window?.makeKeyAndOrderFront(nil) }
        }
    }

    /// Whether a link that asks for a window of its own stays in the docked peek instead. The line is focus: anything
    /// that would select a tab in the same browser window closes the peek, so it goes where the click did. A background
    /// tab, another window, a menu command (`pending`) or a sized popup does not take this window's focus, and needs no
    /// reroute.
    nonisolated static func keepsDockedLink(navigationType: WKNavigationType, opensInBackground: Bool,
                                            hasWindowFeatures: Bool, hasPendingCommand: Bool, loads: Bool) -> Bool {
        guard !opensInBackground, !hasPendingCommand, !hasWindowFeatures, loads else { return false }
        return navigationType == .linkActivated || navigationType == .other
    }

    func tab(_ tab: Tab, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, features: WKWindowFeatures) -> WKWebView? {
        let pending = BrowserWebView.takePendingDisposition(for: tab.webView)
        let sender = tab.linkSender(asker: action.sourceFrame.securityOrigin,
                                    wasClicked: pending != nil || PopupNotice.isUserInitiated(action))
        // Open Link in Zigzag Mini, in Zigzag Mini: the link opens right here, as a ⇧-click on it does.
        if pending == .mini, let url = action.request.url {
            tab.load(url, by: sender)
            return nil
        }
        // Docked: only a request that would take this window's focus is rerouted into the peek. A background tab,
        // another window, a menu command or a sized popup is left to do what it says.
        let hasFeatures = features.width != nil || features.height != nil || features.toolbarsVisibility?.boolValue == false
        let opensInBackground = (action.modifierFlags.contains(.command) && !action.modifierFlags.contains(.shift))
            || (action.buttonNumber == 4 && !action.modifierFlags.contains(.shift))
        if isDockedInPage, let url = action.request.url,
           Self.keepsDockedLink(navigationType: action.navigationType, opensInBackground: opensInBackground,
                                hasWindowFeatures: hasFeatures, hasPendingCommand: pending != nil,
                                loads: Tab.route(forPageLink: url, from: tab.url) == .load) {
            tab.load(url, by: sender)
            return nil
        }
        if pending == .newWindow || pending == .privateWindow, let url = action.request.url {
            if Tab.route(forPageLink: url, from: tab.url) == .load {
                WindowManager.shared.newWindowKeepingSession(url: url, isPrivate: isPrivate || pending == .privateWindow, by: sender, profile: tab.linkProfile)
            } else {
                tab.openFromPage(url, isClick: true, asker: action.sourceFrame.securityOrigin)
            }
            return nil
        }
        // Sized window.open() calls are sign-in and payment popups: their own small window, over this one.
        if pending == nil, features.width != nil || features.height != nil || features.toolbarsVisibility?.boolValue == false {
            return PopupWindowController.open(configuration: configuration, features: features, parent: window, opener: tab)
        }
        // A link for a new tab (target=_blank, ⌘-click, Open Link in New Tab) opens in the browser window; ⌘ and the
        // menu's own items leave you here. Docked, the middle button opens it behind too, and a plain click was
        // handled above.
        let background = pending != nil || (action.modifierFlags.contains(.command) && !action.modifierFlags.contains(.shift))
            || (isDockedInPage && action.buttonNumber == 4 && !action.modifierFlags.contains(.shift))
        let target = browserTarget
        let newTab = target.tabManager.newTab(url: nil, select: !background, configuration: configuration, site: action.request.url)
        if !background { target.window?.makeKeyAndOrderFront(nil) }
        return newTab.ensureWebView()
    }

    func tabDidRequestClose(_ tab: Tab) {
        pageMayLeave = true
        window?.performClose(nil)
    }
    /// The link looked up is a file: the empty preview goes, and the page the link is on says so.
    func closeForFile(at link: URL) {
        let page = sourceTab
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.tabDidRequestClose(self.tab)
            page?.offerLinkedFile(at: link)
        }
    }

    func tabWantsToReturnToOpener(_ tab: Tab) {}
    func tabBackAction(_ tab: Tab) -> BackAction {
        guard tab === self.tab else { return .none }
        if tab.canGoBack || tab.webView?.canGoBack == true { return .history }
        return canCloseOnBack ? .closeMini : .none
    }
    func tabWantsToCloseOnBack(_ tab: Tab) {
        guard tab === self.tab else { return }
        closeInPage(asking: true, fromBack: true)
    }
    func tabWantsToBeShown(_ tab: Tab) {
        // A page beside the screen-edge sidebar, or in a Mini behind it, that hasn't been clicked into has no business
        // bringing Zigzag forward.
        if EdgeSidebar.shared.pageShowWaits(tab, for: window) { return }
        NSApp.activate()
        window?.makeKeyAndOrderFront(nil)
    }

    func tab(_ tab: Tab, hoveringLink url: URL?) {
        linkStatus.show(url, in: overlay.bounds, corner: PageCardView.attachedRadius(in: window))
    }
}

// MARK: - The window's content

/// Zigzag Mini's content: the slim strip on top in the page's own color (`PageBar`), and the page under it edge to
/// edge, meeting the strip as one surface, as a web app's window is in Chrome or Safari; the window rounds its own
/// corners. The space it goes to is the strip's chip, and the window's light or dark (`SpaceFrameView`) its own.
final class MiniRootView: SpaceFrameView {
    let bar = PageBarView()
    let strip = MiniStripView()
    let card = PageCardView()
    /// In the page's place while it isn't running: over it, and under the strip as the page is.
    var asleepCard: EdgeAsleepPageView? {
        didSet {
            guard asleepCard !== oldValue else { return }
            oldValue?.removeFromSuperview()
            placeAsleepCard()
            needsLayout = true
        }
    }
    /// Over the page: the link under the pointer, a site's question, a toast.
    let overlay = PassthroughView()
    /// Over the whole window: the command bar.
    let barLayer = PassthroughView()
    /// Glow on the window edge while a question waits and the window isn't key; there's no sidebar dot here.
    let attentionEdge = AttentionEdge()
    /// Questions waiting while the page can't show them (0 when it can).
    var attentionWaiting: (() -> Int)?
    /// Clicking the glow focuses the window so the question shows.
    var attentionClicked: (() -> Void)?
    /// True while the Mini is docked: the page fills the card and the strip is an overlay.
    var chromeOverlay = false {
        didSet {
            strip.isOverPage = chromeOverlay
            orderChrome()
            needsLayout = true
        }
    }
    /// Docked in a page: the Mini's window is a borderless child, so the window itself stays clear and the rounded card
    /// is the root's own shape.
    var popupShadow = false
    var isPageOverlay = false { didSet { applyPageOverlay() } }
    /// The docked card's shape: the in-page peek's card, or the edge preview's page pill.
    var pageOverlayRadius: CGFloat = Tokens.Radius.card { didSet { applyPageOverlay() } }
    /// The docked card's ground, where the host lends one: the edge preview's pill stands on the card's own color.
    var pageOverlayColor: NSColor? { didSet { applyPageOverlay() } }
    /// The space's own paint, remembered before a host's ground stands on it. Without it, letting go of the host's
    /// ground would clear the layer and leave the in-page peek without its space's color.
    private var paintedSpaceGround: NSColor?
    private(set) var chromeRevealed = true

    /// A link preview has no dim behind it: the hairline every floating panel has, light or dark with its page.
    func refreshPopupEdge() {
        let edged = isPageOverlay && popupShadow
        layer?.borderWidth = edged ? Tokens.Metric.hairline : 0
        layer?.borderColor = edged ? strip.cgColor(Tokens.Color.panelEdge) : nil
    }

    private func applyPageOverlay() {
        defer { refreshPopupEdge() }
        guard isPageOverlay else {
            // Back in a window of its own: the space's paint again, not the pill's ground.
            if let paintedSpaceGround { layer?.backgroundColor = cgColor(paintedSpaceGround) }
            layer?.cornerRadius = 0
            layer?.masksToBounds = false
            return
        }
        wantsLayer = true
        window?.setSeeThrough(shadow: popupShadow)
        if let ground = pageOverlayColor ?? paintedSpaceGround {
            layer?.backgroundColor = cgColor(ground)
        }
        layer?.cornerRadius = pageOverlayRadius
        layer?.cornerCurve = .continuous
        layer?.masksToBounds = true
    }

    /// The space's paint makes its window solid again; docked, it has to stay clear under the card's rounded shape.
    @discardableResult
    override func paint(_ space: SpaceInfo, isPrivate: Bool, animated: Bool,
                        crossFadesMode: Bool = true) -> (color: NSColor, end: NSColor?) {
        let painted = super.paint(space, isPrivate: isPrivate, animated: animated, crossFadesMode: crossFadesMode)
        // The space's paint is on the layer now; keep it before a docked host's ground replaces it.
        paintedSpaceGround = layer?.backgroundColor.flatMap { NSColor(cgColor: $0) }
        applyPageOverlay()
        return painted
    }
    private var pendingReveal: (point: NSPoint, work: DispatchWorkItem)?
    private var chromeHideWork: DispatchWorkItem?

    private var tokens: [SignalToken] = []
    private let keyObserver = WindowKeyObserver()

    private var chromeViews: [NSView] { [bar, strip] }

    init() {
        super.init(color: SpaceColor.sky.background)
        // The standalone Mini's order, as it has always been: bar, strip, page, then what floats over it.
        [bar, strip, card, overlay].forEach(addSubview)
        addSubview(attentionEdge)
        addSubview(barLayer)
        attentionEdge.isHidden = true
        attentionEdge.onClick = { [weak self] in self?.attentionClicked?() }
        card.isEdgeToEdge = true
        // Questions arriving or answered toggle the glow.
        tokens.append(PendingQuestions.changed.observe { [weak self] _ in self?.needsLayout = true })
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Docked, the page fills the window under the strip, so the card goes behind it; standalone, the strip sits above
    /// the page as it always has.
    private func orderChrome() {
        if chromeOverlay {
            addSubview(card, positioned: .below, relativeTo: bar)
        } else {
            addSubview(bar, positioned: .below, relativeTo: card)
            addSubview(strip, positioned: .below, relativeTo: card)
        }
        placeAsleepCard()
    }

    private func placeAsleepCard() {
        if let asleepCard { addSubview(asleepCard, positioned: .above, relativeTo: card) }
    }

    var cardFrame: NSRect {
        MiniChromeLayout.cardFrame(in: bounds, stripHeight: Tokens.Metric.miniStripHeight, overlays: chromeOverlay)
    }

    /// Set while a standalone window overlays its chrome: the pointer over it even when the window isn't key.
    var onPointerOver: ((NSPoint) -> Void)? { didSet { updateTrackingAreas() } }
    private var pointerTracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTracking { removeTrackingArea(pointerTracking) }
        pointerTracking = nil
        guard onPointerOver != nil else { return }
        // A Mini beside your work is often not key: moves over it still bring the strip down.
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
                                  owner: self)
        addTrackingArea(area)
        pointerTracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        trackedPointer(event)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        trackedPointer(event)
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        trackedPointer(event)
    }

    private func trackedPointer(_ event: NSEvent) {
        guard let onPointerOver, event.window === window else { return }
        onPointerOver(convert(event.locationInWindow, from: nil))
    }

    func pointerMoved(to point: NSPoint) {
        guard chromeOverlay else { return }
        // A standalone Mini needs a pause at the edge. Once open, the whole strip keeps it open.
        if !isPageOverlay && !chromeRevealed {
            guard bounds.contains(point), point.y <= bounds.minY + Tokens.Space.x2 else {
                cancelChromeReveal()
                return
            }
            if let anchor = pendingReveal?.point, hypot(point.x - anchor.x, point.y - anchor.y) <= 3 { return }
            cancelChromeReveal()
            let work = DispatchWorkItem { [weak self] in
                self?.setChromeRevealed(true, animated: true)
            }
            pendingReveal = (point, work)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
            return
        }
        if MiniChromeLayout.revealsChrome(at: point, in: bounds, stripHeight: Tokens.Metric.miniStripHeight) {
            chromeHideWork?.cancel()
            chromeHideWork = nil
            if !chromeRevealed { setChromeRevealed(true, animated: true) }
        } else {
            scheduleChromeHide()
        }
    }

    fileprivate func cancelChromeReveal() {
        pendingReveal?.work.cancel()
        pendingReveal = nil
    }

    /// Whether something opened from the strip is still out: it stays down for it, but doesn't come down for it.
    var holdsChrome: (() -> Bool)?
    /// The last press here went down on the strip.
    private var pressIsOnChrome = false
    /// The pointer in this view and whether the left button is down, as the system has them now.
    lazy var heldPointer: () -> (point: NSPoint, leftDown: Bool) = { [weak self] in
        guard let self, let window = self.window else { return (.zero, false) }
        return (self.convert(window.mouseLocationOutsideOfEventStream, from: nil), NSEvent.pressedMouseButtons & 1 != 0)
    }

    func pressed(_ event: NSEvent) {
        cancelChromeReveal()
        guard event.type == .leftMouseDown else { return }
        let point = convert(event.locationInWindow, from: nil)
        pressIsOnChrome = chromeOverlay && chromeRevealed && strip.frame.contains(point)
    }

    /// Called whenever the strip is set down or away.
    var onChromeRevealedChange: (() -> Void)?

    /// Drops the strip down, or takes it back above the page. In full chrome it is always down.
    func setChromeRevealed(_ revealed: Bool, animated: Bool) {
        cancelChromeReveal()
        chromeHideWork?.cancel()
        chromeHideWork = nil
        defer { onChromeRevealedChange?() }
        guard chromeOverlay else {
            chromeRevealed = true
            let frame = NSRect(x: bounds.minX, y: 0, width: bounds.width, height: Tokens.Metric.miniStripHeight)
            for view in chromeViews {
                view.isHidden = false
                view.alphaValue = 1
                view.frame = frame
            }
            return
        }
        chromeRevealed = revealed
        let height = Tokens.Metric.miniStripHeight
        let shown = NSRect(x: bounds.minX, y: 0, width: bounds.width, height: height)
        // Put away: hidden above the page, where layout keeps it.
        let away = { [weak self] in
            guard let self, !self.chromeRevealed else { return }
            for view in self.chromeViews {
                view.isHidden = true
                Tokens.Motion.settle(view)
                view.frame = NSRect(x: self.bounds.minX, y: -height, width: self.bounds.width, height: height)
            }
        }
        for view in chromeViews {
            view.isHidden = false
            view.alphaValue = 1
            view.frame = shown
        }
        guard animated else {
            chromeViews.forEach(Tokens.Motion.settle)
            away()
            return
        }
        // A bar hung from the Mini's top edge: it drops in those few points and lifts back the same way.
        for (i, view) in chromeViews.enumerated() {
            Tokens.Motion.present(view, from: .edge(.minY), entering: revealed, completion: i == 0 ? away : nil)
        }
    }

    private func scheduleChromeHide() {
        guard chromeOverlay, chromeRevealed else { return }
        chromeHideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.chromeOverlay, self.chromeRevealed else { return }
                if self.holdsChrome?() == true { self.scheduleChromeHide(); return }
                if self.pressIsOnChrome {
                    let now = self.heldPointer()
                    if now.leftDown { self.scheduleChromeHide(); return }
                    self.pressIsOnChrome = false
                    // A window dragged comes along under the pointer, with no move to say it's back on the strip.
                    if MiniChromeLayout.revealsChrome(at: now.point, in: self.bounds, stripHeight: Tokens.Metric.miniStripHeight) { return }
                }
                self.setChromeRevealed(false, animated: true)
            }
        }
        chromeHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    /// The bar and the page cover it all: a see-through space's glass has nothing to show through.
    override var glassFrame: NSRect { .zero }

    /// Key state decides between showing and glowing, so the glow tracks it as well as the questions.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        keyObserver.observe(self) { [weak self] in self?.needsLayout = true }
    }

    override func layout() {
        super.layout()
        let height = Tokens.Metric.miniStripHeight
        let y = chromeOverlay && !chromeRevealed ? -height : 0
        let chromeFrame = NSRect(x: bounds.minX, y: y, width: bounds.width, height: height)
        bar.frame = chromeFrame
        strip.frame = chromeFrame
        card.frame = cardFrame
        asleepCard?.frame = card.frame
        overlay.frame = card.frame
        attentionEdge.frame = AttentionEdge.frame(forPage: card.frame, sidebarOnRight: BrowserRootView.sidebarOnRight)
        attentionEdge.isOnRight = BrowserRootView.sidebarOnRight
        let waiting = attentionWaiting?() ?? 0
        attentionEdge.waiting = waiting
        attentionEdge.isHidden = waiting == 0
        barLayer.frame = bounds
    }
}

// MARK: - The top strip

/// The strip on top, as slim as a split view pane's: the traffic lights, back, forward and reload after them as in an
/// installed app's strip, the space the page goes to, the page's site in the middle, and Site Controls, Keep on Top, Copy Link and
/// Open in at the right end, lined up with the page's edge. Dragging it moves the window.
final class MiniStripView: TitlebarStrip {
    /// The narrowest the address field opens: below this between the space and the buttons, it takes more of the strip.
    static let narrowestField: CGFloat = 160
    /// Back, forward and reload: the browser window's own three, with its tooltips, at a pane strip's size.
    let backButton = TitlebarStrip.button("chevron.left", toolTip: MiniStripView.backTip)
    let forwardButton = TitlebarStrip.button("chevron.right", toolTip: MiniStripView.forwardTip)
    let reloadButton = TitlebarStrip.button("arrow.clockwise", toolTip: SidebarView.reloadTip(loading: false))
    let spaceChip = MiniSpaceChip()
    let title = MiniTitleView()
    let copyButton = TitlebarStrip.button("link", toolTip: MiniStripView.copyTip)
    let popupClose = TitlebarStrip.button("xmark", toolTip: String(localized: "Close", comment: "Tooltip for closing a link preview."))
    let popupExpand = TitlebarStrip.button("rectangle.inset.filled", toolTip: String(localized: "In-Page Mini", comment: "Tooltip for expanding a link preview into an in-page Mini."))
    /// Expand a docked Mini into a window of its own; hidden in a standalone Mini.
    let expandButton = TitlebarStrip.button("arrow.up.left.and.arrow.down.right",
                                            toolTip: String(localized: "Open in Window", comment: "Tooltip on the button that turns the Mini docked in a page into a window of its own."))
    /// Docked in a page: no Keep on Top pin, since the Mini goes with the page's window.
    var hidesPin = false { didSet { needsLayout = true } }
    /// A preview beside its link has no Reload, Copy Link or Site Controls, and Back and Forward only once there's
    /// somewhere to go.
    var isLinkPreview = false { didSet { if isLinkPreview != oldValue { needsLayout = true } } }
    var hidesHistory = false { didSet { if hidesHistory != oldValue { needsLayout = true } } }
    /// Borrowed from the browser's list: no space chip, since moving the page from here would move it there without
    /// the list knowing.
    var hidesSpaceChip = false { didSet { needsLayout = true } }
    /// A Mini keeping part of the page in view has the one button back to all of it; hidden otherwise (#784).
    var showsWholePage = false {
        didSet {
            guard showsWholePage != oldValue else { return }
            needsLayout = true
        }
    }

    private static var backTip: String { Shortcuts.tooltip(String(localized: "Back", comment: "Tooltip of the sidebar's back button."), for: #selector(MiniWindowController.goBack(_:))) }
    private static var forwardTip: String { Shortcuts.tooltip(String(localized: "Forward", comment: "Tooltip of the sidebar's forward button."), for: #selector(MiniWindowController.goForward(_:))) }
    private static var copyTip: String { Shortcuts.tooltip(String(localized: "Copy Link", comment: "Edit menu item."), for: #selector(MiniWindowController.copyPageURL(_:))) }

    /// The tooltips with the keys as Settings › Shortcuts has them now.
    func refreshTips() {
        backButton.toolTip = Self.backTip
        forwardButton.toolTip = Self.forwardTip
        copyButton.toolTip = Self.copyTip
    }
    /// Window › Keep on Top for this window: a pin, filled while it's on.
    let pinButton = TitlebarStrip.button("pin", toolTip: KeepOnTop.title)
    /// Site Controls, as by a browser window's address: the site panel for this page (#225).
    let siteButton = TitlebarStrip.button("slider.horizontal.3", toolTip: String(localized: "Site Controls", comment: "Name of the button by the address that opens the site panel: its tooltip and VoiceOver name."))
    /// A Mini keeping part of the page in view goes back to the whole page. Hidden otherwise, so the strip is as it
    /// was (#784).
    let wholePageButton = TitlebarStrip.button("rectangle.expand.vertical",
        toolTip: String(localized: "Show the Whole Page", comment: "Tooltip of Zigzag Mini's button that goes back from a part of the page to all of it."))

    let openButton = MiniOpenButton()
    /// Where ⌘L's command bar opens: the address field's size, in the middle of the strip.
    let anchor = NSView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        anchor.isHidden = true
        popupExpand.isHidden = true
        popupClose.isHidden = true
        expandButton.isHidden = true
        wholePageButton.isHidden = true
        [anchor, popupClose, popupExpand, expandButton, backButton, forwardButton, reloadButton, spaceChip, title, siteButton, wholePageButton, pinButton, copyButton,
         moreButton, openButton].forEach(addSubview)
        moreButton.isHidden = true
        moreButton.clicksOnMouseDown = true
        moreButton.onClick = { [weak self] _ in self?.showMore() }
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }

    func refreshColors() { [spaceChip, title, openButton].forEach { $0.stateDidChange(animated: false) } }

    private var isLoading = false

    /// Back and Forward only when there's a page that way, dimmed otherwise, as in a browser window; Reload is Stop
    /// while the page loads, with what it does now in its tooltip.
    func showNavigation(canGoBack: Bool, canGoForward: Bool, isLoading: Bool) {
        backButton.isEnabled = canGoBack
        forwardButton.isEnabled = canGoForward
        self.isLoading = isLoading
        reloadButton.symbol = isLoading ? "xmark" : "arrow.clockwise"
        reloadButton.toolTip = SidebarView.reloadTip(loading: isLoading)
    }

    #if DEBUG
    var debugFrames: [String: [CGFloat]] {
        let views: [(String, NSView)] = [("back", backButton), ("forward", forwardButton), ("reload", reloadButton), ("space", spaceChip),
                                         ("title", title), ("site", siteButton), ("whole", wholePageButton), ("pin", pinButton), ("copy", copyButton),
                                         ("more", moreButton), ("open", openButton)]
        return Dictionary(uniqueKeysWithValues: views.map { ($0.0, [$0.1.frame.minX, $0.1.frame.width]) })
    }
    #endif

    /// While the address is being edited the space's name gives the field room, rather than lying under it.
    var isEditing = false { didSet { if isEditing != oldValue { needsLayout = true } } }

    override func layout() {
        super.layout()
        // While the address is edited the shortcut stays as it was, so no button moves as the field opens.
        guard !isEditing else { place(); return }
        wantsKeys = true
        favorsSite = false
        place()
        guard !title.text.isEmpty, title.frame.width < siteRoom else { return }
        // The site cut or gone: Open in's shortcut goes first, then a long space name shortens and the site leaves
        // the middle.
        wantsKeys = false
        favorsSite = true
        place()
        guard title.frame.width < min(siteRoom, Tokens.Pane.addressMinWidth) else { return }
        // Still too little to read: the space's name has its room back. The shortcut stays away, so the buttons
        // don't move back.
        favorsSite = false
        place()
    }

    /// The site has less than `siteRoom` in the middle: the strip makes room for it (`layout`).
    private var favorsSite = false
    /// What the site gets before the shortcut and a long space name: whole, up to twice the least of a pane's address.
    private var siteRoom: CGFloat { min(title.siteWidth, Tokens.Pane.addressMinWidth * 2) }

    // MARK: Moving the window

    /// The strip lies over the page (`MiniRootView.chromeOverlay`) rather than above it.
    var isOverPage = false { didSet { if isOverPage != oldValue { refreshDragging() } } }

    /// Above the page the title bar moves the window by the site and these buttons too; over it they start that
    /// themselves. Back and Forward are held for their pages, and the space and ⋯ open on the press.
    private func refreshDragging() {
        let moves = isOverPage && !isDocked
        let controls: [InteractiveView] = [title, reloadButton, siteButton, wholePageButton, pinButton, copyButton, openButton]
        for control in controls {
            control.onDragStart = moves ? { [weak self] press in
                guard let window = self?.window, window.dragMovesWindow else { return false }
                window.performDrag(with: press)
                return true
            } : nil
        }
    }

    /// A button that's off is the empty strip then, as it is above the page.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        guard isOverPage, !isDocked, let control = hit as? InteractiveView, !control.isEnabled, !control.holdOpensMenu else { return hit }
        return self
    }

    /// Over a page AppKit hands on what the strip doesn't take to that page, and moves the window by none of it:
    /// the strip is the title bar here (#1058).
    override func mouseDown(with event: NSEvent) {
        guard isOverPage else { super.mouseDown(with: event); return }
        if !isDocked { window?.titleBarMouseDown(event) }
    }

    override func mouseDragged(with event: NSEvent) { if !isOverPage { super.mouseDragged(with: event) } }
    override func mouseUp(with event: NSEvent) { if !isOverPage { super.mouseUp(with: event) } }
    override func rightMouseDown(with event: NSEvent) { if !isOverPage { super.rightMouseDown(with: event) } }
    override func rightMouseDragged(with event: NSEvent) { if !isOverPage { super.rightMouseDragged(with: event) } }
    override func rightMouseUp(with event: NSEvent) { if !isOverPage { super.rightMouseUp(with: event) } }
    override func otherMouseDown(with event: NSEvent) { if !isOverPage { super.otherMouseDown(with: event) } }
    override func otherMouseDragged(with event: NSEvent) { if !isOverPage { super.otherMouseDragged(with: event) } }
    override func otherMouseUp(with event: NSEvent) { if !isOverPage { super.otherMouseUp(with: event) } }

    // MARK: Narrow strips

    /// The strip a window of its own always keeps free to drag it by, wherever the buttons end.
    static let narrowestDrag: CGFloat = Tokens.Space.x6
    /// Open in goes into More before its words get shorter than this.
    static let narrowestOpen: CGFloat = Tokens.Space.x12 * 2
    /// A docked Mini moves with its page, so its strip needs no room to drag it by.
    var isDocked = false {
        didSet {
            guard isDocked != oldValue else { return }
            refreshDragging()
            needsLayout = true
        }
    }
    private var dragRoom: CGFloat { isDocked ? Tokens.Space.x2 : Self.narrowestDrag }
    /// The buttons the strip has no room for, in its menu under ⋯, as a split pane's strip has them.
    let moreButton = TitlebarStrip.button("ellipsis", toolTip: String(localized: "More", comment: "Tooltip of a button in the strip on top of each page of a narrow split view: opens a menu with the split's buttons that don't fit."))
    private var folded: Set<ObjectIdentifier> = []
    /// The strip is too narrow for all three traffic lights beside More: only the close button stays.
    private(set) var showsOnlyClose = false
    var onShowsOnlyCloseChange: (() -> Void)?

    func isFolded(_ button: NSView) -> Bool { folded.contains(ObjectIdentifier(button)) }

    /// Whether a button has a place in the strip now.
    private func isPlaced(_ button: NSView) -> Bool {
        button === moreButton ? showsMore : isOffered(button) && !isFolded(button)
    }

    /// Whether this Mini has the button at all, in the strip or in More.
    private func isOffered(_ button: NSView) -> Bool {
        if button === pinButton { return !hidesPin }
        if button === wholePageButton { return showsWholePage }
        if button === backButton || button === forwardButton { return !hidesHistory }
        if button === reloadButton || button === siteButton || button === copyButton { return !isLinkPreview }
        return true
    }
    private var showsMore = false

    override var leadingControlsX: CGFloat {
        guard showsOnlyClose, trafficLightsWidth > 0 else { return super.leadingControlsX }
        return super.leadingControlsX - trafficLightsWidth + (windowChromeMetrics?.trafficLightHeight ?? WindowChromeMetrics.fallbackTrafficLightHeight)
    }

    /// Puts buttons into More, the least needed first, until the strip has its room to drag. A Mini keeping part of a
    /// page in view gives up Open in before the way back to the whole page.
    private func foldControls(rightInset: CGFloat) {
        let order: [NSView] = showsWholePage
            ? [copyButton, pinButton, forwardButton, openButton, reloadButton, siteButton, backButton, wholePageButton]
            : [copyButton, pinButton, forwardButton, reloadButton, siteButton, backButton, openButton]
        let hadOnlyClose = showsOnlyClose
        defer { if showsOnlyClose != hadOnlyClose { onShowsOnlyCloseChange?() } }
        folded = []
        showsMore = false
        showsOnlyClose = false
        for button in order where isOffered(button) && freeRoom(rightInset: rightInset) < dragRoom {
            folded.insert(ObjectIdentifier(button))
            showsMore = true
        }
        if freeRoom(rightInset: rightInset) < dragRoom, !isDocked { showsOnlyClose = true }
        // Narrower than any strip can hold: the room to drag stays, and the menu bar has the rest.
        if showsMore, freeRoom(rightInset: rightInset) < Tokens.Space.x5 { showsMore = false }
        for button in [backButton, forwardButton, reloadButton] { button.isHidden = !isPlaced(button) }
    }

    /// The room left between the strip's leading and trailing buttons, with Open in at its narrowest.
    private func freeRoom(rightInset: CGFloat) -> CGFloat {
        let step = Tokens.Pane.stripButton + Tokens.Pane.stripGap
        let leading = [popupClose, popupExpand, expandButton].filter { !$0.isHidden }.count + [backButton, forwardButton, reloadButton].filter { isPlaced($0) }.count
        let start = leading > 0 ? leadingControlsX + CGFloat(leading) * step - Tokens.Pane.stripGap : leadingControlsX - Tokens.Space.x2
        let icons = [wholePageButton, siteButton, pinButton, copyButton, moreButton].filter { isPlaced($0) }.count
        var end = bounds.width - rightInset - max(0, CGFloat(icons) * step - Tokens.Pane.stripGap)
        if isPlaced(openButton) {
            openButton.showsKeys = false
            end -= min(openButton.fittingWidth, Self.narrowestOpen) + (icons > 0 ? Tokens.Space.x2 : 0)
            openButton.showsKeys = wantsKeys
        }
        return end - start
    }
    private var wantsKeys = true

    /// What More holds: the folded buttons in the strip's order, each doing what it does there, and Minimize while
    /// its light is away.
    func foldedMenu() -> NSMenu {
        func item(_ button: IconButton, title: String, _ action: Selector? = nil) -> NSMenuItem {
            let item = SidebarMenus.Item(title, symbol: button.symbol, enabled: button.isEnabled) { [weak button] in
                if let button, let event = NSApp.currentEvent { button.onClick?(event) }
            }
            return action.map { SidebarMenus.withShortcut(item, of: $0) } ?? item
        }
        var page: [NSMenuItem] = [], window: [NSMenuItem] = []
        if isFolded(backButton) {
            page.append(item(backButton, title: String(localized: "Back", comment: "Tooltip of the sidebar's back button."), #selector(MiniWindowController.goBack(_:))))
        }
        if isFolded(forwardButton) {
            page.append(item(forwardButton, title: String(localized: "Forward", comment: "Tooltip of the sidebar's forward button."), #selector(MiniWindowController.goForward(_:))))
        }
        if isFolded(reloadButton) {
            page.append(isLoading ? item(reloadButton, title: SidebarView.stopTitle, #selector(MiniWindowController.stopLoading(_:)))
                                  : item(reloadButton, title: SidebarView.reloadTitle, #selector(MiniWindowController.reloadPage(_:))))
        }
        if isFolded(wholePageButton), showsWholePage { window.append(item(wholePageButton, title: wholePageButton.toolTip ?? "")) }
        if isFolded(siteButton) { window.append(item(siteButton, title: siteButton.toolTip ?? "")) }
        if isFolded(pinButton), !hidesPin {
            let pin = item(pinButton, title: KeepOnTop.title)
            pin.state = pinButton.showsFillAtRest ? .on : .off
            window.append(pin)
        }
        if isFolded(copyButton) {
            window.append(item(copyButton, title: String(localized: "Copy Link", comment: "Edit menu item."), #selector(MiniWindowController.copyPageURL(_:))))
        }
        var last: [NSMenuItem] = []
        if isFolded(openButton) {
            last.append(SidebarMenus.withShortcut(SidebarMenus.Item(openButton.title, symbol: "macwindow", enabled: openButton.isEnabled) { [weak self] in
                if let self, let event = NSApp.currentEvent { self.openButton.onClick?(event) }
            }, of: #selector(MiniWindowController.openDocument(_:))))
        }
        if showsOnlyClose {
            last.append(SidebarMenus.Item(String(localized: "Minimize", comment: "Window menu item."), symbol: "minus") { [weak self] in
                self?.window?.miniaturize(nil)
            })
        }
        return SidebarMenus.menu([page, window, last])
    }

    /// Zigzag's own menu where the window has room for it; in a smaller window the system's, which can reach past it.
    private func showMore() {
        if let open = MenuPanel.current, open.anchor === moreButton { open.close(); return }
        let menu = foldedMenu()
        let room = Tokens.Metric.miniWindowMinSize
        moreButton.isSelected = true
        if let size = window?.frame.size, size.width >= room.width, size.height >= room.height {
            MenuPanel.show(MenuPanel.entries(from: menu), from: moreButton) { [weak self] in self?.moreButton.isSelected = false }
        } else {
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: moreButton.bounds.maxY + Tokens.Space.x1), in: moreButton)
            moreButton.isSelected = false
        }
    }

    /// Places the strip's controls for the current width and state.
    private func place() {
        openButton.showsKeys = wantsKeys
        // Every button and pill is the address's height, as far from the strip's top and bottom as from each other.
        let h = Tokens.Pane.addressHeight, b = Tokens.Pane.stripButton, gap = Tokens.Pane.stripGap
        let y = round((bounds.height - h) / 2)
        foldControls(rightInset: y)
        // Back, forward and reload right after the lights, as in an installed app's strip.
        let leading: [NSView] = [popupClose, popupExpand, expandButton, backButton, forwardButton, reloadButton]
        let leadingEnd = placeLeadingControls(leading, y: y, size: b, gap: gap)
        let left = leading.contains { !$0.isHidden } ? leadingEnd + Tokens.Space.x2 : leadingControlsX
        // Open in sits in the window's top right corner concentric with it: as far in from the right edge as from the
        // top, a pill whose curve runs alongside the window's own (`MiniOpenButton`).
        let right = bounds.width - y
        // Site Controls first of the strip's end, as it ends the address in a browser window. Only a Mini keeping part
        // of the page in view has anything to go back to (#784), left of Site Controls in a slot of its own.
        let icons = [wholePageButton, siteButton, pinButton, copyButton, moreButton].filter { isPlaced($0) }
        let iconsWidth = icons.isEmpty ? 0 : CGFloat(icons.count) * (b + gap) - gap
        // Narrow, the shortcut goes first, then the space's name shortens.
        let chipRoom = hidesSpaceChip ? 0 : spaceChip.fittingWidth
        let opens = isPlaced(openButton)
        let besideOpen = opens && !icons.isEmpty ? Tokens.Space.x2 : 0
        if right - left < chipRoom + iconsWidth + besideOpen + openButton.fittingWidth + Tokens.Space.x4 + dragRoom { openButton.showsKeys = false }
        let openRoom = right - left + Tokens.Space.x2 - dragRoom - iconsWidth - besideOpen
        let openWidth = opens ? min(openButton.fittingWidth, max(0, openRoom)) : 0
        openButton.frame = NSRect(x: right - openWidth, y: y, width: openWidth, height: h)
        var x = right - openWidth - besideOpen
        for button in icons.reversed() {
            button.frame = NSRect(x: x - b, y: y, width: b, height: b)
            x -= b + gap
        }
        let buttons = icons.first?.frame.minX ?? openButton.frame.minX
        // At the narrowest the space's name gives way before anything overlaps; Open in still names the space. While
        // editing it also leaves the field its narrowest.
        let field = isEditing ? Self.narrowestField + Tokens.Space.x2 : max(0, dragRoom - Tokens.Space.x2)
        var chipWidth = max(0, min(spaceChip.fittingWidth, buttons - Tokens.Space.x2 - left - field))
        if hidesSpaceChip { chipWidth = 0 }
        // Shortened, but never to a letter or two.
        let shortest = min(spaceChip.fittingWidth, Tokens.Space.x16)
        let dragSide = max(dragRoom, Tokens.Space.x2)
        if favorsSite, !isEditing { chipWidth = min(chipWidth, max(shortest, buttons - Tokens.Space.x2 - left - siteRoom - dragSide)) }
        if chipWidth < shortest { chipWidth = 0 }
        spaceChip.frame = NSRect(x: left, y: y, width: chipWidth, height: h)
        spaceChip.isHidden = hidesSpaceChip || chipWidth == 0
        // The site stays in the middle of the window, as wide on both sides as the room beside it allows; with too
        // little room it steps aside.
        let titleStart = spaceChip.frame.maxX
        // One side of it is always wide enough to drag the window by.
        let titleRoom = min(centeredTitleRoom(leadingEnd: titleStart, trailingStart: buttons),
                            max(0, max(bounds.midX - titleStart, buttons - bounds.midX) - dragRoom) * 2)
        var width = title.width(in: titleRoom)
        var titleX = bounds.midX - width / 2
        let start = chipWidth > 0 ? spaceChip.frame.maxX : left - Tokens.Space.x2
        if favorsSite, width < siteRoom {
            // The site alone, as near the middle as its neighbors let it be, the room to drag on its roomier side.
            let dragsBefore = bounds.midX - start >= buttons - bounds.midX
            let least = start + (dragsBefore ? dragSide : Tokens.Space.x2)
            let most = buttons - (dragsBefore ? Tokens.Space.x2 : dragSide)
            width = min(siteRoom, max(0, most - least))
            titleX = min(max(least, bounds.midX - width / 2), most - width)
        }
        if width < Tokens.Space.x10 { width = 0 }
        title.frame = NSRect(x: round(titleX), y: y, width: width, height: h)
        // With no room it has no width, and its not-secure mark mustn't show over the buttons.
        title.alphaValue = width > 0 ? 1 : 0
        // Editing the address opens in the room between the space and Site Controls, centered on the window where it
        // can be, and never past either.
        var fieldLeft = start + Tokens.Space.x2
        var fieldRight = buttons - Tokens.Space.x2
        // Too narrow even so: the buttons beside it step aside while you type, rather than lie under the field.
        let crowded = isEditing && fieldRight - fieldLeft < Self.narrowestField
        for view in [wholePageButton, siteButton, pinButton, copyButton, moreButton, openButton] as [NSView] {
            view.isHidden = crowded || !isPlaced(view)
        }
        if crowded {
            spaceChip.isHidden = true
            fieldLeft = left
            fieldRight = right
        }
        let room = max(0, fieldRight - fieldLeft)
        let fieldWidth = min(Tokens.Metric.miniAddressWidth, room)
        let fieldX = min(max(fieldLeft, round(bounds.midX - fieldWidth / 2)), fieldRight - fieldWidth)
        anchor.frame = NSRect(x: fieldX, y: y, width: fieldWidth, height: h)
    }

    #if DEBUG
    /// minihover <name>|off: shows one of the strip's controls as under the pointer, for screenshots.
    func debugHover(_ name: String) {
        let views: [String: InteractiveView] = ["back": backButton, "forward": forwardButton, "reload": reloadButton, "space": spaceChip,
                                                "title": title, "site": siteButton, "whole": wholePageButton, "pin": pinButton,
                                                "copy": copyButton, "more": moreButton, "open": openButton]
        for (key, view) in views { view.isHovered = key == name }
    }
    #endif
}

/// The space Open in moves the page to, after the traffic lights: its icon, when it has one, and name, quiet, in
/// the sidebar's small type. A click opens the spaces to choose another; the window takes its color.
final class MiniSpaceChip: InteractiveView {
    private let picture = NSImageView()
    private let label = Label("", font: .systemFont(ofSize: Tokens.Pane.addressText, weight: .medium), color: Tokens.Color.textSecondary)
    private static let pad = Tokens.Space.x2 - 2
    private static let side = Tokens.Sidebar.rowGlyph + 3

    override init(frame: NSRect) {
        super.init(frame: frame)
        // A menu opens as the button goes down, as a pop-up button's does.
        clicksOnMouseDown = true
        layer?.cornerRadius = Tokens.Radius.control
        layer?.cornerCurve = .continuous
        picture.imageScaling = .scaleProportionallyUpOrDown
        label.lineBreakMode = .byTruncatingTail
        [picture, label].forEach(addSubview)
        setAccessibilityRole(.popUpButton)
        setAccessibilityLabel(String(localized: "Space", comment: "VoiceOver name of the space in Zigzag Mini's top strip, the one Open in moves the page to. Its value is the space's name."))
        setAccessibilityHelp(String(localized: "Chooses the space the page opens in", comment: "VoiceOver hint of the space in Zigzag Mini's top strip."))
    }

    required init?(coder: NSCoder) { fatalError() }

    /// A space's own picture where a symbol can't stand for it, its emoji; none when it has no icon, as in the sidebar.
    static func picture(of space: SpaceInfo, size: CGFloat) -> NSImage? {
        space.icon.map { IconChoice.image($0, size: size) }
    }

    func show(_ space: SpaceInfo, name: String? = nil) {
        picture.image = name == nil ? Self.picture(of: space, size: Self.side) : nil
        picture.isHidden = picture.image == nil
        label.stringValue = name ?? space.name
        setAccessibilityValue(label.stringValue)
        needsLayout = true
    }

    /// The picture's room, when the space has one.
    private var pictureRoom: CGFloat { picture.isHidden ? 0 : Self.side + Tokens.Space.x1 + 2 }

    var fittingWidth: CGFloat { Self.pad * 2 + pictureRoom + label.inkWidth + 2 }

    override func layout() {
        super.layout()
        picture.frame = NSRect(x: Self.pad, y: round((bounds.height - Self.side) / 2), width: Self.side, height: Self.side)
        let x = Self.pad + pictureRoom
        let h = label.lineHeight
        label.frame = NSRect(x: x - Label.inset, y: label.centeredY(in: bounds.height), width: max(0, bounds.width - Self.pad - x + Label.inset * 2), height: h)
    }

    override func stateDidChange(animated: Bool) {
        // Plain on the strip at rest; under the pointer and while its menu is open, the buttons' neutral wash, which
        // shows on the page's color whatever it is. Its ink is the strip's, light or dark for that color.
        let lit = isEnabled && (isHovered || isSelected)
        let fill: NSColor? = isEnabled && isPressed ? Tokens.Color.pressedFill : lit ? Tokens.Color.hoverFill : nil
        layer?.set(backgroundColor: fill.map { cgColor($0) }, animated: false)
        let ink = lit ? Tokens.Color.textPrimary : Tokens.Color.textSecondary
        label.textColor = ink
        picture.contentTintColor = ink
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stateDidChange(animated: false)
    }
}

/// The page's site in the middle of the strip, small and quiet, with the not-secure mark on a plain http page. Under
/// the pointer it shows the address field's soft fill, and a click opens the command bar over it, as the sidebar's
/// address does.
final class MiniTitleView: InteractiveView {

    // MARK: Dropping a link or words (#182)

    /// Where a link, an address or words dropped on the field go (`AddressDrop`).
    private(set) lazy var drop = AddressDrop(self)
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { drop.entered(sender) }
    override func draggingExited(_ sender: NSDraggingInfo?) { drop.exited() }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool { drop.perform(sender) }
    private let mark = NSImageView()
    private let label = Label("", font: .systemFont(ofSize: Tokens.Pane.addressText), color: Tokens.Color.textSecondary)
    private var themeToken: SignalToken?
    private static let pad = Tokens.Space.x2 + 2
    var text: String { label.stringValue }

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer?.cornerRadius = Tokens.Radius.control
        layer?.cornerCurve = .continuous
        mark.imageScaling = .scaleNone
        mark.image = Tokens.Symbol.image(SitePanel.notSecureSymbol, size: Tokens.Symbol.inline)
        mark.toolTip = SitePanel.notSecure
        mark.isHidden = true
        label.lineBreakMode = .byTruncatingMiddle
        [mark, label].forEach(addSubview)
        _ = drop
        setAccessibilityRole(.button)
        setAccessibilityHelp(String(localized: "Opens the command bar", comment: "Accessibility help of the address in the sidebar."))
        themeToken = Brand.themeChanged.observe { [weak self] in self?.stateDidChange(animated: false) }
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The full address when it fits (`FullAddress.shown`), else the site.
    private var fullAddress: FullAddress.Parts?

    func show(_ tab: Tab) {
        let name = AddressView.name(of: tab.url)
        label.stringValue = name.isEmpty ? tab.displayTitle : name
        // A long host loses its start, never the domain that says whose site it is (#189).
        label.lineBreakMode = name.isEmpty ? .byTruncatingTail : AddressView.lineBreak(forName: name)
        fullAddress = name.isEmpty ? nil : FullAddress.parts(of: tab.url)
        mark.isHidden = !tab.isNotSecure
        let spoken = fullAddress?.whole ?? label.stringValue
        setAccessibilityLabel(mark.isHidden ? spoken
                              : String(localized: "\(spoken), \(SitePanel.notSecure)", comment: "Accessibility label of the address in the sidebar on a plain http page: the site, then that it's not secure."))
        needsLayout = true
    }

    /// Width for the mark and full address, plus padding.
    var fittingWidth: CGFloat {
        let font = label.font ?? Tokens.Font.body()
        let ink = fullAddress.map { ceil(($0.whole as NSString).size(withAttributes: [.font: font]).width) } ?? label.inkWidth
        return chrome + ink
    }

    /// Width that shows the site whole without the rest of its address, or the name of a page that has no site.
    var siteWidth: CGFloat {
        let font = label.font ?? Tokens.Font.body()
        return chrome + (fullAddress.map { ceil(($0.host as NSString).size(withAttributes: [.font: font]).width) } ?? label.inkWidth)
    }

    /// Non-text width: padding, plus the not-secure mark when shown.
    private var chrome: CGFloat { Self.pad * 2 + 2 + (mark.isHidden ? 0 : Tokens.Space.x3 + Tokens.Space.x1) }

    /// Field width in `available`: the full address's width, or the site's alone when only it fits
    /// (`FullAddress.shown`), keeping the site centered with no gap.
    func width(in available: CGFloat) -> CGFloat {
        let whole = fittingWidth
        guard let fullAddress, whole > available else { return min(whole, available) }
        let font = label.font ?? Tokens.Font.body()
        func measure(_ text: String) -> CGFloat { ceil((text as NSString).size(withAttributes: [.font: font]).width) }
        guard FullAddress.shown(fullAddress, room: available - chrome, measure: measure) == .host else { return available }
        return min(siteWidth, available)
    }

    override func layout() {
        super.layout()
        var x = Self.pad
        if !mark.isHidden {
            mark.frame = NSRect(x: x, y: 0, width: Tokens.Space.x3, height: bounds.height)
            x = mark.frame.maxX + Tokens.Space.x1
        }
        let h = label.lineHeight
        label.frame = NSRect(x: x - Label.inset, y: label.centeredY(in: bounds.height), width: max(0, bounds.width - Self.pad - x + Label.inset * 2), height: h)
        showFullAddress()
    }

    /// The full address if it fits, else the site: site in primary color, the rest secondary, brighter on hover.
    private func showFullAddress() {
        guard let fullAddress else { return }
        FullAddress.show(fullAddress, in: label, room: label.frame.width - Label.inset * 2, color: Tokens.Color.textPrimary,
                         quiet: isHovered ? Tokens.Color.textSecondary : Tokens.Color.textTertiary)
    }

    override func stateDidChange(animated: Bool) {
        // Plain on the strip at rest; under the pointer, a page's neutral field, a step deeper when pressed.
        let fill: NSColor? = isPressed ? Tokens.Color.pressedFill : isHovered ? Tokens.Color.fieldFill : nil
        layer?.set(backgroundColor: fill.map { cgColor($0) }, animated: animated && !isHovered)
        label.textColor = isHovered ? Tokens.Color.textPrimary : Tokens.Color.textSecondary
        showFullAddress()
        mark.contentTintColor = Tokens.Color.textSecondary
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stateDidChange(animated: false)
    }
}

/// Open in at the strip's right end: what it does in words, "Open in Work", and its shortcut after it in quieter
/// type, on the sidebar address's soft field with a hairline edge.
final class MiniOpenButton: InteractiveView {
    private let label = Label("", font: .systemFont(ofSize: Tokens.Pane.addressText, weight: .medium), color: Tokens.Color.textPrimary)
    private let keys = Label("", font: .systemFont(ofSize: Tokens.Pane.addressText), color: Tokens.Color.textSecondary)
    /// In from the pill's round ends, so the words and the shortcut clear its curves.
    private static let pad = Tokens.Space.x3
    var title: String { label.stringValue }
    /// Whether the shortcut shows after the words; a narrow window leaves it to the tooltip.
    var showsKeys = true { didSet { keys.isHidden = !showsKeys || keys.stringValue.isEmpty; needsLayout = true } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        pressSinks = true
        layer?.cornerRadius = Tokens.Radius.control
        layer?.cornerCurve = .continuous
        label.lineBreakMode = .byTruncatingTail
        [label, keys].forEach(addSubview)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(_ title: String, keys shortcut: String) {
        label.stringValue = title
        keys.stringValue = shortcut
        keys.isHidden = !showsKeys || shortcut.isEmpty
        setAccessibilityLabel(title)
        toolTip = shortcut.isEmpty ? title : String(localized: "\(title) (\(shortcut))", comment: "A button's tooltip: its name, then its keyboard shortcut in parentheses, like “Reload (⌘R)”.")
        needsLayout = true
    }

    var fittingWidth: CGFloat {
        var width = Self.pad * 2 + label.inkWidth + 2
        if !keys.isHidden { width += Tokens.Space.x1 + 2 + keys.inkWidth + 2 }
        return width
    }

    override func layout() {
        super.layout()
        // A pill: in the window's corner, its curve runs alongside the window's (the window's radius less the inset).
        layer?.cornerRadius = Tokens.Metric.buttonRadius(height: bounds.height)
        let h = label.lineHeight
        let keysInk = keys.isHidden ? 0 : keys.inkWidth + 2
        let keysRoom = keys.isHidden ? 0 : keysInk + Tokens.Space.x1 + 2
        label.frame = NSRect(x: Self.pad - Label.inset, y: label.centeredY(in: bounds.height),
                             width: max(0, bounds.width - Self.pad * 2 - keysRoom + Label.inset * 2), height: h)
        keys.frame = NSRect(x: bounds.width - Self.pad - keysInk - Label.inset, y: label.frame.minY, width: keysInk + Label.inset * 2, height: h)
    }

    override func stateDidChange(animated: Bool) {
        // A page's neutral field, which shows on the page's color whatever it is, a step on under the pointer and
        // when pressed, with a hairline so it still reads as a button on a white page.
        let fill = isPressed ? Tokens.Color.pressedFill : isHovered ? Tokens.Color.highlight : Tokens.Color.fieldFill
        layer?.set(backgroundColor: cgColor(fill), animated: false)
        Tokens.Motion.withoutAnimation {
            layer?.borderWidth = Tokens.Metric.hairline
            layer?.borderColor = cgColor(Tokens.Color.separator)
        }
        label.textColor = Tokens.Color.textPrimary
        keys.textColor = Tokens.Color.textSecondary
        alphaValue = isEnabled ? 1 : Tokens.Opacity.disabled
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stateDidChange(animated: false)
    }

    override func accessibilityPerformPress() -> Bool {
        guard isEnabled, let event = NSApp.currentEvent else { return false }
        onClick?(event)
        return true
    }
}

// MARK: - As extensions see it

/// Zigzag Mini, for extensions: a popup-type window holding its one tab, as a sign-in popup is.
@available(macOS 15.4, *)
extension MiniWindowController: PageWindow {
    // A private page is listed only to an extension allowed in private windows.
    private func hides(from context: WKWebExtensionContext) -> Bool { movedOut || !PrivateAccess.sees(isPrivate: isPrivate, allowed: context.hasAccessToPrivateData) }
    func tabs(for context: WKWebExtensionContext) -> [any WKWebExtensionTab] { hides(from: context) ? [] : [tab] }
    func activeTab(for context: WKWebExtensionContext) -> (any WKWebExtensionTab)? { hides(from: context) ? nil : tab }
    func windowType(for context: WKWebExtensionContext) -> WKWebExtension.WindowType { .popup }
    func windowState(for context: WKWebExtensionContext) -> WKWebExtension.WindowState { window?.isMiniaturized == true ? .minimized : .normal }
    func isPrivate(for context: WKWebExtensionContext) -> Bool { isPrivate }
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

// MARK: - Its page's questions

/// A site's permission question and Save password? come up here over the one page, as they do in a browser window.
extension MiniWindowController: PromptHost {
    var promptOverlay: NSView { overlay }
    func pageFrame(showing tab: Tab) -> NSRect? { promptHolds(tab) ? overlay.bounds : nil }
    var focusedPaneFrame: NSRect { overlay.bounds }
    var promptFrontTab: Tab? { movedOut || isClosing ? nil : tab }
    func promptHolds(_ tab: Tab) -> Bool { tab === self.tab && !movedOut && !isClosing }
    /// Its page is front only while the window is key: questions asked meanwhile wait and the edge glows.
    func promptShows(_ tab: Tab) -> Bool {
        #if DEBUG
        // A test copy kept behind is never key.
        if Self.debugPromptsShow { return promptHolds(tab) }
        #endif
        return promptHolds(tab) && window?.isKeyWindow == true
    }
    #if DEBUG
    /// Debug bridge: questions show in Zigzag Mini though its window isn't key.
    static var debugPromptsShow = false
    #endif
    var promptIsPrivate: Bool { isPrivate }
    var promptAccent: NSColor { Brand.Theme.of(space).accent }
    /// The page never changes; only key state does, which is when a held question shows (see `promptShows`).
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
    var promptIsCovered: Bool { commandBar.isVisible }
    var promptAnchor: NSView? { strip }
}

/// The app you were in before Zigzag: where a link for Zigzag Mini came from, to go back to when it closes.
enum AppSwitching {
    private(set) static var lastOtherApp: NSRunningApplication?
    private static var token: NSObjectProtocol?

    static func start() {
        guard token == nil else { return }
        lastOtherApp = NSWorkspace.shared.frontmostApplication.flatMap { $0 == .current ? nil : $0 }
        token = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication, app != .current else { return }
            MainActor.assumeIsolated { lastOtherApp = app }
        }
    }
}

// MARK: - The first link's note

/// Shown the first time a link from another app opens in Zigzag Mini, pointing at Open in: what Zigzag Mini is for,
/// how to keep the page, and a choice to keep tabs instead. It stays until answered; Return and Esc are Got It.
final class MiniLinksNote: FloatingPanelView {
    private let title = Label(String(localized: "Links from other apps open here", comment: "Title of the note shown once in Zigzag Mini (the small window for one page), the first time a link from another app opens there. The note points at the Open in button."),
                              font: Tokens.Font.body(.semibold), color: Tokens.Color.textPrimary)
    private let line = Label(MiniLinksNote.text(keys: Shortcuts.keys(for: #selector(MiniWindowController.openDocument(_:)))),
                             font: Tokens.Font.body(), color: Tokens.Color.textSecondary)

    /// The note's line, with Open in's keys as Settings › Shortcuts has them, or without when it has none.
    static func text(keys: String) -> String {
        keys.isEmpty ? String(localized: "Glance, then get back to what you were doing. To keep the page, use this button.", comment: "Text of the note shown once in Zigzag Mini, the first time a link from another app opens there. The note points at the Open in button, which moves the page into a tab of a browser window.")
            : String(localized: "Glance, then get back to what you were doing. To keep the page, use this button or press \(keys).", comment: "Text of the note shown once in Zigzag Mini, the first time a link from another app opens there. The note points at the Open in button, which (like its keys, such as ⌘O) moves the page into a tab of a browser window.")
    }
    private let buttons = DialogButtons()
    private let useTabs = PillButton(title: String(localized: "Use Tabs Instead", comment: "Button on the note shown the first time a link from another app opens in Zigzag Mini: links from other apps open as tabs from now on, and this page moves into a tab."), style: .plain)
    private let gotIt = PillButton(title: String(localized: "Got It", comment: "Button on the note shown the first time a link from another app opens in Zigzag Mini: puts the note away and keeps using Zigzag Mini."), style: .prominent)
    /// True for Use Tabs Instead.
    var onAnswer: ((Bool) -> Void)?
    /// The button it points at, in the overlay's coordinates.
    var anchor: () -> NSRect? = { nil }
    private var shownAt = Date.distantFuture
    /// Typed or clicked in the page since it came up: Return is the page's from then on.
    private var pageTouched = false
    private var frameToken: NSObjectProtocol?

    private static let pad = CardOverThePage.pad
    /// Room for the German answers side by side.
    private static let width: CGFloat = 328
    /// From the window's edges.
    private static let margin = Tokens.Space.x2

    init(accent: NSColor) {
        super.init(frame: .zero)
        for label in [title, line] {
            label.usesSingleLineMode = false
            label.maximumNumberOfLines = 0
            label.lineBreakMode = .byWordWrapping
            label.cell?.wraps = true
            label.cell?.truncatesLastVisibleLine = false
        }
        gotIt.tint = accent
        buttons.trailing = [useTabs, gotIt]
        buttons.stacksWhenNarrow = true
        [title, line, buttons].forEach(addSubview)
        // No click for the first half second, so one meant for the page can't land on a button.
        useTabs.onClick = { [weak self] _ in self?.clicked(useTabs: true) }
        gotIt.onClick = { [weak self] _ in self?.clicked(useTabs: false) }
        radius = Tokens.Radius.panel
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(title.stringValue)
        onLayout = { [weak self] in self?.layoutContent() }
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(over overlay: NSView) {
        overlay.addSubview(self)
        place()
        // Follows the button as the window resizes, once the strip has laid out.
        overlay.postsFrameChangedNotifications = true
        frameToken = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: overlay, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.place()
                DispatchQueue.main.async { self?.place() }
            }
        }
        shownAt = Date()
        // Out of the button it points at.
        growsFrom = CGPoint(x: (arrowX ?? bounds.midX) / max(1, bounds.width), y: 0)
        present(arrival: .pop)
        Announcement.post(title.stringValue + ". " + line.stringValue, priority: .high)
    }

    func takeDown(instantly: Bool = false) {
        frameToken.map(NotificationCenter.default.removeObserver)
        frameToken = nil
        onAnswer = nil
        dismiss(instantly: instantly)
    }

    private func clicked(useTabs: Bool) {
        guard Toast.acceptsAction(shownAt: shownAt) else { return }
        onAnswer?(useTabs)
    }

    /// From the window, before the page: Esc is Got It, and Return too until the page has been typed or clicked in.
    func takes(_ event: NSEvent) -> Bool {
        guard !dismissing, superview != nil else { return false }
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            if !bounds.contains(convert(event.locationInWindow, from: nil)) { pageTouched = true }
            return false
        }
        guard event.type == .keyDown else { return false }
        let plain = event.modifierFlags.intersection([.command, .option, .control]).isEmpty
        // The command bar or the find bar has the keys.
        let typing = window?.firstResponder is NSText
        let isReturn = event.keyCode == 36 || event.keyCode == 76
        if plain, !typing, event.keyCode == 53 || (isReturn && !pageTouched) {
            onAnswer?(false)
            return true
        }
        if plain { pageTouched = true }
        return false
    }

    private func textHeight(_ label: Label, width: CGFloat) -> CGFloat {
        ceil(label.cell?.cellSize(forBounds: NSRect(x: 0, y: 0, width: width + Label.inset * 2, height: 1000)).height ?? label.lineHeight)
    }

    /// The title's top, so its caps start `pad` below the arrow, as the text starts `pad` in.
    private var titleTop: CGFloat {
        let font = title.font ?? Tokens.Font.body(.semibold)
        let line = title.lineHeight
        let capTop = line / 2 + Label.capsBelowMiddle(of: font, lineHeight: line) - font.capHeight / 2
        let scale = window?.backingScaleFactor ?? 2
        return ((Self.arrowHeight + Self.pad - capTop) * scale).rounded() / scale
    }

    private func height(for width: CGFloat) -> CGFloat {
        let text = width - Self.pad * 2
        return titleTop + textHeight(title, width: text) + 2 + textHeight(line, width: text) + Tokens.Space.x4 + buttons.height(for: text) + Self.pad
    }

    /// Under the button, inside the window, the arrow on the button's middle.
    private func place() {
        guard let room = superview?.bounds else { return }
        let width = min(Self.width, room.width - Self.margin * 2)
        let target = anchor() ?? NSRect(x: room.maxX - Self.margin - width / 2, y: room.minY, width: 0, height: 0)
        let x = min(max(room.minX + Self.margin, round(target.midX - width / 2)), room.maxX - Self.margin - width)
        let y = max(room.minY, target.maxY) + Tokens.Space.x1
        // In a short window the line gives up lines, so the buttons stay inside it.
        frame = NSRect(x: x, y: y, width: width, height: min(height(for: width), max(0, room.maxY - Self.margin - y)))
        arrowX = target.midX - x
        needsLayout = true
    }

    private func layoutContent() {
        let pad = Self.pad, text = bounds.width - pad * 2
        title.frame = NSRect(x: pad - Label.inset, y: titleTop, width: text + Label.inset * 2, height: textHeight(title, width: text))
        let buttonsHeight = buttons.height(for: text)
        let whole = textHeight(line, width: text)
        let room = bounds.height - pad - buttonsHeight - Tokens.Space.x4 - title.frame.maxY - 2
        let lineHeight = ceil(NSLayoutManager().defaultLineHeight(for: line.font ?? Tokens.Font.body()))
        let shown = whole <= room ? whole : max(0, floor(room / lineHeight) * lineHeight)
        line.cell?.truncatesLastVisibleLine = shown < whole
        line.frame = NSRect(x: pad - Label.inset, y: title.frame.maxY + 2, width: text + Label.inset * 2, height: shown)
        buttons.frame = NSRect(x: pad, y: bounds.height - pad - buttonsHeight, width: text, height: buttonsHeight)
    }
}
