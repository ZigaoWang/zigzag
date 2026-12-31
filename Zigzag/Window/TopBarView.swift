import AppKit

/// The bar above the page (Settings › Appearance › Address bar above the page), like Arc's and Chrome's top bar: back,
/// forward and reload at the leading end, the site in a pill over the page's middle (`pill`, as in split panes), and
/// the address buttons at the trailing end (#275). The buttons are the sidebar's own views moved here, so actions,
/// panels, popups, the command bar and tooltips work the same. It sits on the window frame like the sidebar, centered
/// on the traffic lights' line, and drags the window and zooms on double-click.
///
/// Pages can add tools at the trailing end (`accessory`), after the address. With the address in the sidebar, the bar
/// holds only those.
/// The bar's height, from Settings › Appearance › Top bar size (#495). Full is Zigzag's usual 44pt line; Compact
/// brings it down to the controls' own height, while still fitting the address at every Sidebar size and clearing a
/// notched display's top.
enum TopBarSize: String, CaseIterable {
    case full, compact

    var title: String {
        switch self {
        case .full: String(localized: "Full", comment: "A choice for “Top bar size” in Settings › Appearance: the bar's usual height.")
        case .compact: String(localized: "Compact", comment: "A choice for “Top bar size” in Settings › Appearance: a shorter bar with its controls closer to the top.")
        }
    }

    /// The preset nearest `height`. A tie goes to Full, matching double-clicking the bar's grip.
    static func nearest(to height: CGFloat, in geometry: TopBarGeometry) -> TopBarSize {
        abs(height - geometry.fullHeight) <= abs(height - geometry.compactHeight) ? .full : .compact
    }
}

/// One bar's measured height for its own window: Full is Zigzag's usual side of the traffic lights' line; Compact
/// fits the controls, the address at the Sidebar size set, and the display/window chrome this bar is drawn under.
struct TopBarGeometry: Equatable {
    let size: TopBarSize
    let fullHeight: CGFloat
    let compactHeight: CGFloat
    let height: CGFloat

    var midY: CGFloat { height / 2 }
    var canResize: Bool { fullHeight - compactHeight >= 1 }

    func height(for size: TopBarSize) -> CGFloat { size == .compact ? compactHeight : fullHeight }

    /// The same geometry at a clamped height, keeping the measured presets and the stored size.
    func with(height: CGFloat) -> TopBarGeometry {
        TopBarGeometry(size: size, fullHeight: fullHeight, compactHeight: compactHeight,
                       height: min(fullHeight, max(compactHeight, height)))
    }
}

/// Where a top-bar drag will settle if released now: a saved preset, or collapsed completely (#1094).
enum TopBarDragTarget: Equatable {
    case preset(TopBarSize)
    case collapsed
}

/// A grip drag's target past Compact, shared by collapsing and pulling a collapsed bar back out (#1094).
enum TopBarCollapseDrag {
    /// Past Compact by this much, releasing collapses the bar instead of snapping to Compact.
    static let threshold: CGFloat = 8

    /// The height to preview and the target to show for an expanded drag that has gone `dy` from its start.
    static func expanded(startHeight: CGFloat, dy: CGFloat, in geometry: TopBarGeometry) -> (target: TopBarDragTarget, height: CGFloat) {
        let raw = startHeight + dy
        if raw <= geometry.compactHeight - threshold {
            return (.collapsed, geometry.compactHeight)
        }
        let height = min(geometry.fullHeight, max(geometry.compactHeight, raw))
        return (.preset(TopBarSize.nearest(to: height, in: geometry)), height)
    }

    /// The height and target for pulling a collapsed bar down by `dy`; nil until it passes the threshold.
    static func pullOut(dy: CGFloat, in geometry: TopBarGeometry) -> (target: TopBarDragTarget, height: CGFloat)? {
        guard dy >= threshold else { return nil }
        let height = min(geometry.fullHeight, max(geometry.compactHeight, geometry.compactHeight + dy - threshold))
        return (.preset(TopBarSize.nearest(to: height, in: geometry)), height)
    }
}

/// The release animation's arithmetic: how long a release takes, and where the bar is part way through it.
enum TopBarSettle {
    static func duration(reduceMotion: Bool = Tokens.Motion.reduceMotion) -> TimeInterval {
        reduceMotion ? 0 : Tokens.Motion.Role.state.duration(reduceMotion: false)
    }

    static func height(from: CGFloat, to: CGFloat, progress: CGFloat) -> CGFloat {
        from + (to - from) * min(max(progress, 0), 1)
    }
}

final class TopBarView: NSView {
    /// Settings › Appearance › Top bar size (#495). Full until changed.
    static let sizeKey = "TopBarSize"
    static let sizeChanged = Notification.Name("TopBarSizeChanged")
    static var size: TopBarSize {
        get { UserDefaults.standard.string(forKey: sizeKey).flatMap(TopBarSize.init(rawValue:)) ?? .full }
        set {
            guard newValue != size else { return }
            UserDefaults.standard.set(newValue.rawValue, forKey: sizeKey)
            NotificationCenter.default.post(name: sizeChanged, object: nil)
        }
    }
    static var isCompact: Bool { size == .compact }

    /// One active drag's layout-only height per window. Never written to defaults.
    private static var previews: [ObjectIdentifier: CGFloat] = [:]
    private var previewKey: ObjectIdentifier?

    /// The bar's height while a drag or its release animation is in flight; layout only, never persisted.
    var previewHeight: CGFloat? {
        didSet {
            guard previewHeight != oldValue else { return }
            updatePreview()
            needsLayout = true
        }
    }

    private func updatePreview() {
        guard let key = previewKey else { return }
        if let previewHeight { Self.previews[key] = previewHeight } else { Self.previews.removeValue(forKey: key) }
    }

    /// The bar's geometry for a window: Compact clears the window's own display notch and native chrome inset rather
    /// than the largest inset found on any attached screen. With no window, only the controls and address count.
    static func geometry(for window: NSWindow?) -> TopBarGeometry {
        let measured = geometry(screenInset: window?.screen?.safeAreaInsets.top ?? 0,
                                chromeInset: window?.contentView?.safeAreaInsets.top ?? 0)
        guard let window, let preview = previews[ObjectIdentifier(window)] else { return measured }
        return measured.with(height: preview)
    }

    /// This bar's geometry, including any preview while dragging even before the view enters a window.
    var barGeometry: TopBarGeometry {
        let measured = Self.geometry(for: window)
        guard let previewHeight else { return measured }
        return measured.with(height: previewHeight)
    }

    /// A bar's geometry for measured insets. `screenInset` is the display's notch/safe-area top; `chromeInset` is the
    /// window's native titlebar safe area. Both are points from the top of the window.
    static func geometry(size: TopBarSize = TopBarView.size, screenInset: CGFloat = 0, chromeInset: CGFloat = 0) -> TopBarGeometry {
        let full = max(Tokens.Sidebar.lightsCenter * 2, Tokens.Sidebar.addressHeight + 6, chromeInset)
        let compact = min(full, max(36, Tokens.Sidebar.addressHeight + 4, screenInset, chromeInset))
        return TopBarGeometry(size: size, fullHeight: full, compactHeight: compact, height: size == .compact ? compact : full)
    }

    /// The bar's height with no window measurement; views with a window use `geometry(for:)`.
    static var height: CGFloat { geometry().height }
    /// The bar's middle line, from its top: where its controls and a split pane's lifted strip center.
    static var midY: CGFloat { geometry().midY }
    static var fullHeight: CGFloat { geometry().fullHeight }
    static var compactHeight: CGFloat { geometry().compactHeight }

    /// The chrome metrics for this bar's lights: `lightsX` where they start from its leading edge, and the measured
    /// `trafficLightsWidth` they take there (0 while they're elsewhere or in full screen's own title bar).
    var chrome = WindowChromeMetrics(trafficLightsWidth: 0) {
        didSet { if chrome != oldValue { needsLayout = true } }
    }
    /// The traffic lights' width while they sit at the bar's leading end (the sidebar hidden); 0 while they're
    /// elsewhere or in full screen's own title bar. A view of `chrome`.
    var trafficLightsWidth: CGFloat {
        get { chrome.trafficLightsWidth }
        set { chrome.trafficLightsWidth = newValue }
    }
    /// Where the traffic lights start, from the bar's leading edge (`BrowserRootView.barLightsX`). A view of `chrome`.
    var lightsX: CGFloat {
        get { chrome.lightsX }
        set { chrome.lightsX = newValue }
    }
    /// From the bar's leading edge to its first button while the traffic lights aren't there: the page's left edge,
    /// plus the inset the address keeps from the page's right edge, so both ends match.
    var leadingInset: CGFloat = Tokens.Sidebar.edge { didSet { if leadingInset != oldValue { needsLayout = true } } }
    /// From the bar's trailing edge to the address's end: where the page ends, or `Sidebar.edge` before it while the
    /// bar is the top of the page's card (`insets`).
    var trailingInset: CGFloat = Tokens.Sidebar.edge { didSet { if trailingInset != oldValue { needsLayout = true } } }

    /// The sidebar's toggle, first after the traffic lights while the sidebar is hidden: the sidebar's own is out of
    /// sight with it then. Shown, the sidebar keeps it in its own top row. For a sidebar on the right it's last, at
    /// the bar's trailing end, the side the sidebar comes out of.
    let sidebarButton = SidebarView.chromeButton(SidebarView.toggleSymbol(onRight: false), toolTip: String(localized: "Show Sidebar", comment: "Tooltip of the sidebar button while the sidebar is hidden."))
    /// Whether the sidebar is on the window's right: the toggle sits at the bar's trailing end and its glyph mirrors.
    var sidebarOnRight = false {
        didSet {
            guard sidebarOnRight != oldValue else { return }
            sidebarButton.symbol = SidebarView.toggleSymbol(onRight: sidebarOnRight)
            needsLayout = true
        }
    }
    var showsSidebarButton = false { didSet { if showsSidebarButton != oldValue { refreshSidebarButton() } } }
    /// While the sidebar slides back in, its toggle stays here where the sidebar's own will land (this place in the
    /// window), still as the traffic lights, until the sidebar arrives with its own. Takes no room.
    var heldSidebarButtonOrigin: NSPoint? { didSet { if heldSidebarButtonOrigin != oldValue { refreshSidebarButton() } } }

    private func refreshSidebarButton() {
        sidebarButton.isHidden = !showsSidebarButton && heldSidebarButtonOrigin == nil
        needsLayout = true
    }

    /// The page's own color under the bar (the page's card reaches up under it, `PageCardView.band`), nil while the
    /// window's frame shows through. Icons and text turn light or dark, whichever reads more clearly on it, and the
    /// fills turn the neutral washes a page's own controls use: the frame's white washes would vanish on a white page.
    var pageColor: NSColor? {
        didSet {
            guard pageColor != oldValue else { return }
            appearance = PageBar.ink(on: pageColor, in: look)
            refreshOnPage()
        }
    }
    /// The window's light or dark, which a color that differs between them is read in.
    var look: NSAppearance? {
        didSet { if look?.name != oldValue?.name { appearance = PageBar.ink(on: pageColor, in: look) } }
    }

    /// The bar is over one page, whose color it wears or, before the page shows, will (#1029): the address keeps one
    /// width from the start.
    var isOverPage = false { didSet { if isOverPage != oldValue { needsLayout = true } } }

    private func refreshOnPage() {
        let onPage = pageColor != nil
        for case let button as IconButton in [sidebarButton] + buttons { button.isOnPage = onPage; button.ground = pageColor }
        (address as? AddressView)?.isOnPage = onPage
        accessory?.isOnPage = onPage
    }

    /// The page's own tools, at the bar's trailing end after the address: as wide as they ask for in the room
    /// there is, which leaves the address `addressMinWidth` at least. The bar only gives them their place; whoever
    /// sets them owns what's in them.
    var accessory: TopBarAccessory? {
        didSet {
            guard accessory !== oldValue else { return }
            if oldValue?.superview === self { oldValue?.removeFromSuperview() }
            if let accessory { addSubview(accessory) }
            refreshOnPage()
            needsLayout = true
        }
    }
    /// The star, when the pill holds it (#437).
    var pin: NSView? {
        get { pill.pin }
        set { pill.pin = newValue }
    }

    /// Whether the pill's star shows: the page can be pinned (#444). The pill is as wide as its address and the
    /// star, so the bar lays out again when it changes.
    func showPin(_ canPin: Bool, pinned: Bool = false) {
        pill.isPinned = pinned
        guard pill.showsPin != canPin else { return }
        pill.showsPin = canPin
        needsLayout = true
    }

    /// The middle of the control at the bar's leading end (the sidebar's toggle, or Back), from the bar's leading
    /// edge; nil with none there. The bookmarks bar's first icon goes under it.
    var leadingControlMidX: CGFloat? {
        let height = barGeometry.height
        let laid = Self.frames(width: bounds.width, buttons: buttons.count, sidebarButton: showsSidebarButton, onRight: sidebarOnRight,
                               trafficLightsWidth: chrome.trafficLightsWidth, lightsX: chrome.lightsX, leadingInset: leadingInset, trailingInset: trailingInset,
                               height: height)
        if showsSidebarButton, !sidebarOnRight, let toggle = laid.sidebarButton { return toggle.midX }
        return holdsAddress ? laid.buttons.first?.midX : nil
    }

    /// The least the address keeps beside a page's tools, which give way first.
    static let addressMinWidth: CGFloat = 200

    private var buttons: [NSView] = []
    private weak var address: NSView?
    /// The address is here (Settings › Appearance › Address bar above the page), not in the sidebar.
    var holdsAddress: Bool { address?.superview === self }

    /// The site pill, as in split pane strips (#275): centered over the page, as wide as the site. Click or ⌘L opens
    /// the command bar over it. The address buttons (`AddressView.buttonsOnly`) stay at the trailing end, so no Site
    /// Controls.
    let pill: PaneAddressView = {
        let pill = PaneAddressView()
        pill.hasSiteControls = false
        pill.isHidden = true
        return pill
    }()
    /// Pill center from the bar's leading edge (the page's middle); nil centers it in its room.
    var addressCenter: CGFloat? { didSet { if addressCenter != oldValue { needsLayout = true } } }

    private var page: (url: URL?, notSecure: Bool) = (nil, false)

    /// Shows the site or the full address in the pill, named as in the sidebar address (History, a file name) or the new tab prompt, with
    /// the not-secure mark when needed.
    func showPage(url: URL?, notSecure: Bool) {
        page = (url, notSecure)
        let name = AddressView.name(of: url)
        pill.full = AddressOptions.fullAddress(of: url)
        pill.text = pill.full?.whole
            ?? (name.isEmpty ? String(localized: "Search or enter address", comment: "Placeholder of the address in the sidebar, on a new tab.") : name)
        pill.notSecure = notSecure && url != nil
        needsLayout = true
    }

    /// Its own solid ground while it comes down over the page (The Whole Screen), with a hairline at its foot: the page
    /// never shows through it or runs into its controls, as Safari's full-screen toolbar. Nil on the frame or a card.
    var ground: NSColor? {
        didSet {
            guard ground != oldValue else { return }
            groundView.color = ground
            groundView.isHidden = ground == nil
            foot.isHidden = ground == nil
        }
    }
    private let groundView = BarGround()
    private let foot = BarGround(color: Tokens.Color.cardEdge)
    let grip = TopBarGripView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityRole(.toolbar)
        groundView.isHidden = true
        foot.isHidden = true
        addSubview(groundView)
        addSubview(foot)
        addSubview(grip)
        sidebarButton.isHidden = true
        addSubview(sidebarButton)
        addSubview(pill)
        // Settings › Sidebar › Sidebar size: the address held here takes its new height.
        sizeObserver = NotificationCenter.default.addObserver(forName: Tokens.Sidebar.sizeChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.needsLayout = true }
        }
        optionsObserver = NotificationCenter.default.addObserver(forName: AddressOptions.changed, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.showPage(url: self.page.url, notSecure: self.page.notSecure)
                self.pill.needsLayout = true
            }
        }
    }
    private var sizeObserver: NSObjectProtocol?
    private var optionsObserver: NSObjectProtocol?
    isolated deinit {
        [sizeObserver, optionsObserver].compactMap { $0 }.forEach(NotificationCenter.default.removeObserver)
        if let previewKey { Self.previews.removeValue(forKey: previewKey) }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let previewKey { Self.previews.removeValue(forKey: previewKey) }
        previewKey = window.map(ObjectIdentifier.init)
        updatePreview()
    }

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { true }
    override func mouseDown(with event: NSEvent) { window?.titleBarMouseDown(event) }

    /// A finger's click just beside the sidebar's toggle is the toggle's: a finger takes it anywhere in
    /// `TouchGestures.target` around it. The mouse's clicks land where they always did.
    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        guard let event = NSApp.currentEvent, event.type == .leftMouseDown else { return hit }
        let finger = TouchDoubleTap.isFromFinger(event.timestamp, landedAt: TouchPress.landedAt)
        // The press lifts inside as far out as it may land.
        let toggle = sidebarButton.frame, box = TouchGestures.box(around: toggle)
        let dx = toggle.minX - box.minX, dy = toggle.minY - box.minY
        sidebarButton.pressOutset = finger ? NSEdgeInsets(top: dy, left: dx, bottom: dy, right: dx) : NSEdgeInsets()
        guard finger, hit === self, !sidebarButton.isHidden,
              Self.fingerTakesToggle(at: convert(point, from: superview), toggle: toggle) else { return hit }
        return sidebarButton
    }

    /// Whether a finger at `point`, on the bar and not on anything in it, is on the toggle at `toggle`.
    nonisolated static func fingerTakesToggle(at point: NSPoint, toggle: NSRect) -> Bool {
        TouchGestures.box(around: toggle).contains(point)
    }

    /// Takes the sidebar's buttons and address, in order; here the address shows only its buttons and the pill shows
    /// the site (the sidebar restores its field when it takes it back).
    func hold(buttons: [NSView], address: NSView, pin: NSView? = nil) {
        self.buttons = buttons
        self.address = address
        pill.pin = pin
        (address as? AddressView)?.buttonsOnly = true
        (buttons + [address]).forEach(addSubview)
        refreshOnPage()
        needsLayout = true
    }

    struct Frames: Equatable {
        var sidebarButton: NSRect?
        var buttons: [NSRect]
        /// The address: its buttons at the room's trailing end when `addressWidth` is given, else the whole room.
        var address: NSRect
        /// The site pill, centered over the page in the room before the address buttons.
        var pill: NSRect?
        /// The page's tools, when they take any room: the bar's whole height, ending where the address would.
        var accessory: NSRect?
    }

    /// The sidebar toggle when here, then the buttons a button apart, then the address to the trailing inset, all
    /// centered on the lights' line. After the traffic lights the first glyph sits `Sidebar.lightsGap` after them, as
    /// in the sidebar's top row; without them it starts at `leadingInset`. `onRight`: the toggle goes at the trailing
    /// end (`trailingToggle`), the address ending as far before it as it starts after the buttons. `accessory`: width
    /// of page tools at the trailing end. `addressWidth`: width of the address buttons; `pill`: the pill's width,
    /// centered on `pillCenter` in the room before them (`PaneHeaderView.pillFrame`); `onCard`: the pill widens to a
    /// field's width; `wide`: to Address bar width's Wide.
    static func frames(width: CGFloat, buttons: Int, sidebarButton: Bool = false, onRight: Bool = false, trafficLightsWidth: CGFloat,
                       lightsX: CGFloat = Tokens.Sidebar.lightsX, leadingInset: CGFloat = Tokens.Sidebar.edge, trailingInset: CGFloat, accessory: CGFloat = 0,
                       addressWidth: CGFloat? = nil, pill: CGFloat? = nil, pillCenter: CGFloat? = nil, onCard: Bool = false, wide: Bool = false,
                       height: CGFloat = TopBarView.height) -> Frames {
        let mid = height / 2, b = Tokens.Sidebar.button
        let leads = sidebarButton && !onRight
        var x = leadX(sidebarButton: leads, trafficLightsWidth: trafficLightsWidth, lightsX: lightsX, leadingInset: leadingInset)
        func next() -> NSRect {
            defer { x += b }
            return NSRect(x: x, y: mid - b / 2, width: b, height: b)
        }
        let first = leads ? next() : nil
        let rects = (0..<buttons).map { _ in next() }
        let last = sidebarButton && onRight ? trailingToggle(width: width, height: height) : nil
        // The gap is after what stands before it: with nothing there, the tools start at the inset they end at.
        let start = x + (leads || buttons > 0 || trafficLightsWidth > 0 ? Tokens.Space.x2 : 0), h = Tokens.Sidebar.addressHeight
        let end = min(width - trailingInset, last.map { $0.minX - Tokens.Space.x2 } ?? .infinity)
        let tools = accessory > 0 ? NSRect(x: max(start, end - accessory), y: 0, width: min(accessory, max(0, end - start)), height: height) : nil
        let addressEnd = tools.map { $0.minX - Tokens.Space.x2 } ?? end
        let room = max(0, addressEnd - start)
        let addressWide = min(addressWidth ?? room, room)
        let address = NSRect(x: start + room - addressWide, y: round(mid - h / 2), width: addressWide, height: h)
        let pillFrame = pill.map { fitting in
            let hi = max(start, addressWidth == nil || addressWide <= 0 ? start + room : address.minX - Tokens.Space.x2)
            return PaneHeaderView.pillFrame(center: pillCenter ?? (start + hi) / 2, room: start...hi, fitting: fitting, overCard: onCard, wide: wide, midY: mid)
        }
        return Frames(sidebarButton: first ?? last, buttons: rects, address: address, pill: pillFrame, accessory: tools)
    }

    /// The toggle at the bar's trailing end, for a sidebar on the right: `Sidebar.edge` in from the window's edge
    /// (the bar reaches it while the sidebar is hidden), where the sidebar's own sits in its top row
    /// (`SidebarView.topRowFrames`), so it stays put as the sidebar comes and goes, framed or not.
    private static func trailingToggle(width: CGFloat, height: CGFloat = TopBarView.height) -> NSRect {
        let b = Tokens.Sidebar.button
        return NSRect(x: width - Tokens.Sidebar.edge - b, y: height / 2 - b / 2, width: b, height: b)
    }

    /// Where the first control goes: its glyph `Sidebar.lightsGap` after the traffic lights, or `leadingInset` in.
    private static func leadX(sidebarButton: Bool, trafficLightsWidth: CGFloat, lightsX: CGFloat, leadingInset: CGFloat) -> CGFloat {
        let b = Tokens.Sidebar.button
        let glyph = Tokens.Symbol.inkSize(sidebarButton ? SidebarView.toggleSymbol(onRight: false) : "chevron.left", size: Tokens.Sidebar.glyph).width
        return trafficLightsWidth > 0 ? round(lightsX + trafficLightsWidth + Tokens.Sidebar.lightsGap - (b - glyph) / 2) : leadingInset
    }

    /// The inset the controls keep from the page's edges: none framed, `Sidebar.edge` where the page meets the
    /// window's edge, so nothing comes closer to it than that: its right edge, or its left one beside a sidebar on
    /// the right.
    static func edgeInset(page: NSRect, window: NSRect) -> CGFloat {
        max(0, Tokens.Sidebar.edge - min(window.maxX - page.maxX, page.minX - window.minX))
    }

    /// Where the bar's controls start and end, from its own edges: the page's edges, pulled in by one inset on both
    /// ends, enough that the address never comes closer than `Sidebar.edge` to the window's edge. Framed, that's the
    /// page's edges themselves; borderless, the page meets the window, so they sit `Sidebar.edge` inside it.
    /// `onCard`: the bar is the top of the page's card, in the page's color. The card's right edge is then an edge
    /// the address has to keep clear of too, framed as well: it ends `Sidebar.edge` before it. (The first button
    /// needs nothing more: its glyph sits that far inside its target.) On the plain bar, over Settings or a PDF,
    /// there's no such edge beside the address, and the frame's own inset is all the room it needs. `toolsLead`: on
    /// that card with the address in the sidebar, the page's tools come first and keep that far from its left edge too.
    static func insets(bar: NSRect, page: NSRect, window: NSRect, onCard: Bool = false, toolsLead: Bool = false) -> (leading: CGFloat, trailing: CGFloat) {
        let inset = edgeInset(page: page, window: window)
        return (page.minX - bar.minX + (toolsLead ? Tokens.Sidebar.edge : inset), bar.maxX - page.maxX + (onCard ? Tokens.Sidebar.edge : inset))
    }

    // MARK: Split view

    /// In split view, each pane's own strip (`PaneHeaderView`) is the bar over that pane, in place of the bar's own
    /// buttons and address, which would belong to neither page: one set of controls per page, in one row.
    private(set) var strips: [PaneHeaderView] = []
    /// Each strip's pane, its left and right edges in the bar's terms, in order with `strips`.
    private var stripPanes: [ClosedRange<CGFloat>] = []
    /// How far in from its pane's edges a strip keeps: the bar's own inset from the page's (`edgeInset`).
    var stripInset: CGFloat = 0 { didSet { if stripInset != oldValue { needsLayout = true } } }
    /// In a split, how far Autohide has moved each strip up out of the row, in the panes' order.
    var stripOffsets: [CGFloat] = [] { didSet { if stripOffsets != oldValue { needsLayout = true } } }

    /// Takes the panes' strips into the row, over these panes (none: the row is the bar's own again). The bar's own
    /// controls are left as they are: the window fades them out or in (`ownControls`).
    func setStrips(_ strips: [PaneHeaderView], panes: [ClosedRange<CGFloat>]) {
        for strip in strips {
            if strip.superview !== self { addSubview(strip) }
            strip.isInBar = true
            strip.isHidden = false
        }
        if !strips.isEmpty { addSubview(grip, positioned: .above, relativeTo: nil) }
        if strips != self.strips || panes != stripPanes { needsLayout = true }
        self.strips = strips
        stripPanes = panes
    }

    /// The bar's own back, forward, reload and address, which step aside for the panes' strips.
    var ownControls: [NSView] { buttons + [address].compactMap { $0 } + (holdsAddress ? [pill] : []) }

    struct Strip: Equatable {
        var frame: NSRect
        /// Its pane's middle, from the strip's leading edge: where its address centers.
        var addressCenter: CGFloat
    }

    /// Each pane's strip: the bar's height, over its pane, `inset` in from the pane's edges, and clear of the traffic
    /// lights and the sidebar's toggle at the row's leading end, so the first pane's back button is where the bar's
    /// own would be. For a sidebar on the right the toggle is at the row's trailing end instead (`frames`), and the
    /// last strip ends where it starts.
    static func stripFrames(panes: [ClosedRange<CGFloat>], sidebarButton: Bool = false, onRight: Bool = false, width: CGFloat = 0,
                            trafficLightsWidth: CGFloat, lightsX: CGFloat = Tokens.Sidebar.lightsX, leadingInset: CGFloat, inset: CGFloat,
                            height: CGFloat = TopBarView.height) -> [Strip] {
        let leads = sidebarButton && !onRight
        let start = leadX(sidebarButton: leads, trafficLightsWidth: trafficLightsWidth, lightsX: lightsX, leadingInset: leadingInset)
            + (leads ? Tokens.Sidebar.button : 0)
        let end = sidebarButton && onRight ? trailingToggle(width: width, height: height).minX : .infinity
        return panes.map { pane in
            let minX = max(pane.lowerBound + inset, start), maxX = max(minX, min(pane.upperBound - inset, end))
            return Strip(frame: NSRect(x: minX, y: 0, width: maxX - minX, height: height),
                         addressCenter: (pane.lowerBound + pane.upperBound) / 2 - minX)
        }
    }

    /// How far below the bar's own top its row sits. While the sidebar slides, the bar is held over both where it was
    /// and where it's going; when those differ in height (the frame comes back with the sidebar in full screen), the
    /// row is where the bar will be, so the controls glide down or up with the page and nothing drops at the end.
    var rowTop: CGFloat = 0 { didSet { if rowTop != oldValue { needsLayout = true } } }

    /// Each control showing here and where it goes.
    private var places: [(view: NSView, frame: NSRect)] {
        let holdsAddress = self.holdsAddress
        // They come and go with the address.
        let buttons = holdsAddress ? self.buttons : []
        // A path can run on for the whole bar; a site's name alone never has.
        let fitting = pill.full == nil ? pill.fittingWidth : min(pill.fittingWidth, PaneHeaderView.addressMaxWidth)
        let height = barGeometry.height
        func frames(accessory: CGFloat, alone: Bool = false) -> Frames {
            Self.frames(width: bounds.width, buttons: buttons.count, sidebarButton: showsSidebarButton, onRight: sidebarOnRight,
                        trafficLightsWidth: chrome.trafficLightsWidth, lightsX: chrome.lightsX, leadingInset: leadingInset, trailingInset: trailingInset, accessory: accessory,
                        addressWidth: alone ? nil : (address as? AddressView)?.buttonsWidth,
                        pill: holdsAddress && !alone ? fitting : nil, pillCenter: addressCenter, onCard: isOverPage, wide: AddressOptions.isWide,
                        height: height)
        }
        // The page's tools take what they ask for of the room the address has, less what the address keeps while
        // it's here; with the panes' strips in the row (a split), there are none.
        var tools: CGFloat = 0
        if let accessory, strips.isEmpty {
            tools = accessory.width(fitting: max(0, frames(accessory: 0, alone: true).address.width - (holdsAddress ? Self.addressMinWidth + Tokens.Space.x2 : 0)))
        }
        accessory?.isHidden = tools <= 0
        // Extension buttons give way before the site does, as in the sidebar's field.
        if holdsAddress, let address = address as? AddressView {
            address.buttonsRoom = max(0, frames(accessory: tools, alone: true).address.width - Tokens.Pane.addressMinWidth - Tokens.Space.x2)
        }
        let frames = frames(accessory: tools)
        var places: [(view: NSView, frame: NSRect)] = []
        if let accessory, let rect = frames.accessory { places.append((accessory, rect)) }
        if let toggle = frames.sidebarButton { places.append((sidebarButton, toggle)) }
        for (button, rect) in zip(buttons, frames.buttons) where button.superview === self { places.append((button, rect)) }
        if let address, address.superview === self { places.append((address, frames.address)) }
        if let rect = frames.pill { places.append((pill, rect)) }
        for (i, strip) in strips.enumerated() where strip.superview === self && stripPlaces.indices.contains(i) {
            let up = i < stripOffsets.count ? stripOffsets[i] : 0
            places.append((strip, stripPlaces[i].frame.offsetBy(dx: 0, dy: -up)))
        }
        places = places.map { ($0.view, $0.frame.offsetBy(dx: 0, dy: rowTop)) }
        // Held for the sidebar's own: where that one lands in the window, whatever the bar's row is doing.
        if frames.sidebarButton == nil, let origin = heldSidebarButtonOrigin {
            let b = Tokens.Sidebar.button
            places.append((sidebarButton, NSRect(x: origin.x - frame.minX, y: origin.y - frame.minY, width: b, height: b)))
        }
        return places
    }

    private var stripPlaces: [Strip] {
        Self.stripFrames(panes: stripPanes, sidebarButton: showsSidebarButton, onRight: sidebarOnRight, width: bounds.width,
                         trafficLightsWidth: chrome.trafficLightsWidth, lightsX: chrome.lightsX, leadingInset: leadingInset, inset: stripInset,
                         height: barGeometry.height)
    }

    private func centerStripAddresses() {
        for (strip, place) in zip(strips, stripPlaces) { strip.addressCenter = place.addressCenter }
    }

    override func layout() {
        super.layout()
        groundView.frame = bounds
        let line = Tokens.Metric.hairline
        foot.frame = NSRect(x: 0, y: bounds.height - line, width: bounds.width, height: line)
        for place in places { place.view.frame = place.frame }
        let gripFrame = TopBarGripView.frame(in: bounds)
        if grip.frame != gripFrame {
            grip.frame = gripFrame
            window?.invalidateCursorRects(for: grip)
        }
        refreshPill()
        centerStripAddresses()
    }

    /// The pill shows while the address is here and it fits; with pane strips in the row, it fades with the bar's other
    /// controls (`ownControls`).
    override func willRemoveSubview(_ subview: NSView) {
        super.willRemoveSubview(subview)
        // The sidebar took the address back: hide the pill.
        if subview === address { pill.isHidden = true }
    }

    private func refreshPill() {
        if !holdsAddress { pill.isHidden = true } else if strips.isEmpty { pill.isHidden = !PaneHeaderView.pillFits(pill.frame) }
    }

    /// Where each control showing is now, in the superview's terms: taken before the sidebar comes or goes.
    var controlPositions: [ObjectIdentifier: NSRect] {
        Dictionary(uniqueKeysWithValues: ([sidebarButton, pill] + buttons + [address, accessory].compactMap { $0 } + (strips as [NSView]))
            .filter { $0.superview === self && !$0.isHidden }
            .map { (ObjectIdentifier($0), $0.frame.offsetBy(dx: frame.minX, dy: frame.minY)) })
    }

    /// With the bar where it stays for the slide: each control glides from where it was (`old`, from
    /// `controlPositions`) to its new place, so none jumps as the sidebar comes or goes. One that wasn't showing
    /// (the sidebar's toggle) appears where it goes, and stays put there as the traffic lights do.
    /// Each is in its new place at once and shown traveling there (`Motion.glide`), which says where it starts
    /// rather than leaving that to where it was last drawn: the bar has just moved under them, so that would be
    /// the wrong place, a sidebar's width off.
    func slideControls(from old: [ObjectIdentifier: NSRect], curve: Tokens.Motion.Curve) {
        centerStripAddresses()
        for place in places {
            let start = old[ObjectIdentifier(place.view)]?.offsetBy(dx: -frame.minX, dy: -frame.minY) ?? place.frame
            Tokens.Motion.withoutAnimation { place.view.frame = start }
            Tokens.Motion.glide(place.view, to: place.frame, duration: curve.duration, timing: curve.timing, resizes: true)
        }
    }
}

/// The bar's bottom-edge resize grip: a small centered line, with a badge that names the preset a drag will choose.
final class TopBarGripView: NSView {
    static let hitWidth: CGFloat = 44
    static let lineWidth: CGFloat = 30
    static let lineHeight: CGFloat = 2

    var onBegin: ((NSPoint) -> Void)?
    var onDrag: ((NSPoint) -> Void)?
    var onEnd: (() -> Void)?
    var onReset: (() -> Void)?
    var onStep: ((TopBarSize) -> Void)?

    /// The mode VoiceOver hears: the saved size, so the grip is right before any window lays out.
    var currentSize: TopBarSize {
        get { TopBarView.size }
        set { setAccessibilityValue(newValue.title) }
    }
    var targetSize: TopBarSize? {
        didSet { refreshTarget() }
    }
    var targetCollapsed = false {
        didSet { refreshTarget() }
    }
    var isDragging = false {
        didSet { refreshTarget() }
    }

    private let line = BarGround(color: Tokens.Color.textSecondary)
    let targetBadge = TopBarGripBadge(color: Tokens.Color.controlFill)
    let targetLabel = Label("", font: Tokens.Font.small(.medium), color: Tokens.Color.textPrimary)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(line)
        targetBadge.layer?.cornerRadius = 9
        targetBadge.layer?.borderWidth = Tokens.Metric.hairline
        targetBadge.edgeColor = Tokens.Color.chromeEdge
        targetBadge.setAccessibilityElement(false)
        targetBadge.addSubview(targetLabel)
        targetLabel.setAccessibilityElement(false)
        addSubview(targetBadge)
        setAccessibilityElement(true)
        setAccessibilityRole(.slider)
        setAccessibilityLabel(String(localized: "Top bar size", comment: "A setting in Settings › Appearance: how tall the bar above the page is, Compact or Full."))
        setAccessibilityValue(TopBarView.size.title)
        let help = String(localized: "Drag to resize the top bar. Double-click for Full.",
                          comment: "Tooltip and VoiceOver help of the grip at the bottom edge of the bar above the page.")
        toolTip = help
        setAccessibilityHelp(help)
        refreshTarget()
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .rowResize)
    }

    override func mouseDown(with event: NSEvent) {
        if TouchDoubleTap.clickCount(for: event, on: self) == 2 {
            onReset?()
            return
        }
        onBegin?(event.locationInWindow)
    }

    override func mouseDragged(with event: NSEvent) {
        onDrag?(event.locationInWindow)
    }

    override func mouseUp(with event: NSEvent) {
        onEnd?()
    }

    override func accessibilityPerformIncrement() -> Bool {
        guard currentSize != .full else { return false }
        onStep?(.full)
        currentSize = TopBarView.size
        return TopBarView.size == .full
    }

    override func accessibilityPerformDecrement() -> Bool {
        guard currentSize != .compact else { return false }
        onStep?(.compact)
        currentSize = TopBarView.size
        return TopBarView.size == .compact
    }

    static func stripHeight(barHeight: CGFloat) -> CGFloat {
        max(2, min(8, floor((barHeight - max(Tokens.Sidebar.addressHeight, Tokens.Sidebar.button)) / 2)))
    }

    static func frame(in bounds: NSRect) -> NSRect {
        let height = stripHeight(barHeight: bounds.height)
        return NSRect(x: bounds.midX - hitWidth / 2, y: bounds.maxY - height, width: hitWidth, height: height)
    }

    private func refreshTarget() {
        targetLabel.stringValue = targetCollapsed
            ? String(localized: "Hide", comment: "Target label under the top bar while dragging above Compact to collapse it.")
            : (targetSize?.title ?? "")
        let shows = isDragging && (targetCollapsed || targetSize != nil)
        targetBadge.isHidden = !shows
        targetLabel.isHidden = !shows
        targetBadge.needsLayout = true
        needsLayout = true
    }

    override func layout() {
        super.layout()
        line.frame = NSRect(x: bounds.midX - Self.lineWidth / 2, y: bounds.midY - Self.lineHeight / 2,
                            width: Self.lineWidth, height: Self.lineHeight)
        line.layer?.cornerRadius = 1
        let text = targetLabel.intrinsicContentSize
        let badgeHeight: CGFloat = 18
        let badgeWidth = max(52, ceil(text.width) + Tokens.Space.x2 * 2)
        targetBadge.frame = NSRect(x: bounds.midX - badgeWidth / 2, y: bounds.maxY + Tokens.Space.x1,
                                   width: badgeWidth, height: badgeHeight)
        targetLabel.frame = NSRect(x: (badgeWidth - text.width) / 2, y: (badgeHeight - text.height) / 2,
                                   width: text.width, height: text.height)
    }
}

/// The grip's target label ground: paint only, the grip under it takes the clicks.
final class TopBarGripBadge: ColorView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The bar's ground: paint only, the bar under it takes the clicks.
final class BarGround: ColorView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The small top-edge peek offered while the bar above the page is collapsed (#1095): centered over the would-be
/// bar, just below the native resize/titlebar band.
enum TopBarPeek {
    static let topInset: CGFloat = 5
    static let hitWidth: CGFloat = 44
    static let hitHeight: CGFloat = 14
    static let hoverWidth: CGFloat = 64
    static let hoverSlop: CGFloat = 4
    static let lineWidth: CGFloat = 30
    static let lineHeight: CGFloat = 2
    static var label: String {
        String(localized: "Show top bar", comment: "Accessibility label and tooltip for the top-edge grip that pulls a collapsed top bar back down.")
    }

    static func frame(in bounds: NSRect, bar: NSRect) -> NSRect {
        let width = min(hitWidth, bounds.width)
        let height = min(hitHeight, bounds.height)
        let x = min(max(bounds.minX, bar.midX - width / 2), bounds.maxX - width)
        let y = min(max(bounds.minY, bounds.minY + topInset), max(bounds.minY, bounds.maxY - height))
        return NSRect(x: x, y: y, width: width, height: height)
    }

    static func hoverFrame(in bounds: NSRect, bar: NSRect) -> NSRect {
        let peek = frame(in: bounds, bar: bar)
        let width = min(hoverWidth, bounds.width)
        let x = min(max(bounds.minX, peek.midX - width / 2), bounds.maxX - width)
        let height = min(bounds.height, max(0, peek.maxY + hoverSlop - bounds.minY))
        return NSRect(x: x, y: bounds.minY, width: width, height: height)
    }
}

/// The peek's small hit target and grip. It subclasses `InteractiveView` so `BrowserWindow`'s titlebar route
/// delivers presses here and keeps the drag target across the view hiding on grab.
final class TopBarPeekView: InteractiveView {
    var onBegin: ((NSPoint) -> Void)?
    var onDrag: ((NSPoint) -> Void)?
    var onEnd: (() -> Void)?

    private let line = BarGround(color: Tokens.Color.textSecondary)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        addSubview(line)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        let label = TopBarPeek.label
        setAccessibilityLabel(label)
        setAccessibilityHelp(label)
        toolTip = label
    }

    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .rowResize)
    }

    override func mouseDown(with event: NSEvent) {
        onBegin?(event.locationInWindow)
    }

    override func mouseDragged(with event: NSEvent) {
        onDrag?(event.locationInWindow)
    }

    override func mouseUp(with event: NSEvent) {
        onEnd?()
    }

    override func layout() {
        super.layout()
        line.frame = NSRect(x: (bounds.width - TopBarPeek.lineWidth) / 2, y: 2,
                            width: TopBarPeek.lineWidth, height: TopBarPeek.lineHeight)
        line.layer?.cornerRadius = 1
    }
}

/// The collapsed bar's “Show top bar” button for VoiceOver while the visual peek is hidden until hovered (#1095).
nonisolated final class TopBarPeekElement: NSAccessibilityElement {
    var place: (@MainActor () -> NSRect)?
    var press: (@MainActor () -> Void)?

    override func accessibilityFrame() -> NSRect {
        let place = place
        return MainActor.assumeIsolated { place?() ?? .zero }
    }

    override func accessibilityPerformPress() -> Bool {
        guard let press else { return false }
        MainActor.assumeIsolated { press() }
        return true
    }
}

/// A page's own tools in the bar above it (`TopBarView.accessory`).
protocol TopBarAccessory: NSView {
    /// The width they take when they have `room`: all of them, or as many as fit.
    func width(fitting room: CGFloat) -> CGFloat
    /// The bar is the top of the page's card, in the page's color: their fills are a page's, not the frame's.
    var isOnPage: Bool { get set }
}
