import os
import AppKit
import WebKit

/// Where the address bar lives (#359): in the sidebar, above the page until you scroll down, or always above the page.
enum AddressBarPlace: String {
    case off
    case autohide
    case always
}

/// How Autohide moves the bar: by the page's own movement, from its first point (#359).
enum AddressBarAutohide {
    struct Step: Equatable {
        var offset: CGFloat
        var locked: Bool
    }

    /// The bar's next offset for a page movement (down positive); a gesture that takes it fully out locks it out.
    static func step(offset: CGFloat, pageDelta: CGFloat, travel: CGFloat, locked: Bool) -> Step {
        guard travel > 0 else { return Step(offset: 0, locked: false) }
        let current = min(max(offset, 0), travel)
        if locked { return Step(offset: current, locked: true) }
        let next = min(max(current + pageDelta, 0), travel)
        // Reaching the end on the way down is what locks; a gesture that starts there is still free to bring it back.
        if next >= travel - 0.01, pageDelta > 0 { return Step(offset: travel, locked: true) }
        if next <= 0.01 { return Step(offset: 0, locked: false) }
        return Step(offset: next, locked: false)
    }
}

/// Holds the sidebar. Docked it is invisible chrome; floating it becomes a card of glass with its own shadow: the page
/// under it blurred, the space's color over the blur (`Frame.floatingCover`), so it stays that space's.
final class SidebarContainer: NSView {
    let sidebar: SidebarView
    /// On its way back to the column, how far its edge still shows it, in its superview's terms, and which way (set
    /// by the window's root): past that a press is the page's (#1010).
    var shownTo: (() -> (edge: CGFloat, onRight: Bool)?)?

    override func hitTest(_ point: NSPoint) -> NSView? {
        if let shown = shownTo?(), shown.onRight ? point.x < shown.edge : point.x > shown.edge { return nil }
        return super.hitTest(point)
    }

    var isFloating = false { didSet { refresh(); if isFloating != oldValue { needsLayout = true } } }
    // Docked, none of these show: a swipe changes them every frame, and they're put on when the sidebar floats.
    var tint: NSColor = SpaceColor.sky.background { didSet { if isFloating { refresh() } } }
    /// Floating, it carries the window's look with it: the gradient (the same slice of it the window shows there)
    /// and the grain, so sliding it out never strips them.
    var gradient: (end: NSColor, angle: Double)? { didSet { if isFloating { refresh() } } }
    var grain: Double = 0 { didSet { if isFloating { refresh() } } }
    /// The grain's texture (`SpaceInfo.texture`).
    var texture: String? { didSet { if texture != oldValue { grainLayer.backgroundColor = MaterialImages.texture(texture).cgColor } } }
    /// The window's own glass, while its space is see-through: floating, the sidebar is the same glass over the page,
    /// so it's the same color slid out as docked. Nil: a solid space, the page blurred under its color.
    var windowGlass: WindowGlass? { didSet { if windowGlass != oldValue { refresh() } } }
    private let gradientLayer = CAGradientLayer()
    private let grainLayer = CALayer()
    /// Floating, the page under it is frosted, so it shows as soft color and never reads through the sidebar's own
    /// rows. Liquid Glass where the Mac has it; the sidebar's own frosting before.
    private let frost = NSVisualEffectView()
    private var liquidGlass: NSView?
    /// Reduce Transparency, or Low Power Mode on a Mac with Liquid Glass: floating it's the space's solid color, as
    /// before glass. On battery alone it stays glass: it's there only while the sidebar is out.
    private var isGlass: Bool {
        isFloating && !NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
            && !(SpaceInfo.hasClearGlass && ProcessInfo.processInfo.isLowPowerModeEnabled)
    }

    init(sidebar: SidebarView) {
        self.sidebar = sidebar
        super.init(frame: .zero)
        wantsLayer = true
        layer?.masksToBounds = false
        frost.blendingMode = .withinWindow
        frost.material = .sidebar
        frost.state = .followsWindowActiveState
        frost.isHidden = true
        frost.wantsLayer = true
        frost.layer?.cornerCurve = .continuous
        frost.layer?.masksToBounds = true
        addSubview(frost)
        sidebar.wantsLayer = true
        sidebar.layer?.cornerCurve = .continuous
        addSubview(sidebar)
        // Behind the sidebar's own views, inside its rounded shape.
        let backdrop = CALayer()
        backdrop.masksToBounds = true
        backdrop.cornerCurve = .continuous
        // Top-down, like the window, so the gradient's slice lines up with the window around it.
        backdrop.isGeometryFlipped = true
        backdrop.addSublayer(gradientLayer)
        grainLayer.backgroundColor = MaterialImages.grain.cgColor
        backdrop.addSublayer(grainLayer)
        sidebar.layer?.insertSublayer(backdrop, at: 0)
        self.backdrop = backdrop
        // Links and files dropped on the sidebar open as tabs.
        registerForDraggedTypes([.URL, .fileURL, .string])
        dropRing.opacity = 0
        dropRing.borderWidth = 2
        dropRing.cornerCurve = .continuous
        dropRing.zPosition = 50
        layer?.addSublayer(dropRing)
        refresh()
        needsLayout = true
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    private var backdrop: CALayer?
    private let dropRing = CALayer()

    // MARK: Dropping links and files

    /// The links and files a drag carries, from another app or out of a page, the ones Zigzag opens: shared with the
    /// page area.
    static func droppedURLs(_ info: NSDraggingInfo) -> [URL] {
        let board = info.draggingPasteboard
        let page = info.draggingSource as? WKWebView
        // A download or a capture dragged out of a browser window is a file for another app.
        if page == nil, let source = info.draggingSource as? NSView, source.window?.windowController is BrowserWindowController { return [] }
        // A page can name any address in its drag: a file only when it's a file itself.
        let takesFiles = page.map { $0.url?.isFileURL == true } ?? true
        if let urls = board.readObjects(forClasses: [NSURL.self], options: nil) as? [URL], !urls.isEmpty {
            return urls.filter { url in
                let scheme = url.scheme?.lowercased() ?? ""
                return ["http", "https"].contains(scheme) || (scheme == "file" && takesFiles)
            }
        }
        return droppedLinks(in: board.string(forType: .string) ?? "")
    }

    /// The links in dropped text: a list of them, one a line; an address with spaces in its path; or the link the text
    /// begins with.
    static func droppedLinks(in text: String) -> [URL] {
        if let links = LinkList.links(in: text) { return links.map { $0.url } }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        func link(_ url: URL?) -> [URL] {
            guard let url, ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host() != nil else { return [] }
            return [url]
        }
        guard let first = text.split(whereSeparator: \.isWhitespace).first else { return [] }
        // Past the space there's more of a path or a file's ending: one address, as the command bar takes it.
        if first.endIndex < text.endIndex, !text.contains(where: \.isNewline),
           text[first.endIndex...].range(of: #"/|\.[A-Za-z0-9]{1,5}$"#, options: .regularExpression) != nil,
           let whole = CommandRanker.destination(from: text) {
            return link(whole.url)
        }
        return link(URL(string: String(first)))
    }

    private func showDropRing(_ on: Bool) { Self.showDropRing(dropRing, on, around: bounds.insetBy(dx: 4, dy: 4), in: self) }

    /// The ring that says "let go here": the same for the sidebar and the page.
    static func showDropRing(_ ring: CALayer, _ on: Bool, around frame: NSRect, in view: NSView) {
        Tokens.Motion.withoutAnimation {
            ring.frame = frame
            ring.cornerRadius = Tokens.Radius.card
            ring.borderColor = view.cgColor(Brand.Theme.for(view).accent)
        }
        // In and out from wherever it is, so it fades away too instead of vanishing.
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = ring.presentation()?.opacity ?? ring.opacity
        fade.toValue = on ? 1 : 0
        fade.duration = Tokens.Motion.selection
        fade.timingFunction = Tokens.Motion.easeOut
        Tokens.Motion.withoutAnimation { ring.opacity = on ? 1 : 0 }
        ring.isHidden = false
        ring.add(fade, forKey: "fade")
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !Self.droppedURLs(sender).isEmpty else { return [] }
        showDropRing(true)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) { showDropRing(false) }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        showDropRing(false)
        return Self.open(Self.droppedURLs(sender), in: window)
    }

    /// Dropped links and files as tabs, the first in front and any others behind it.
    static func open(_ urls: [URL], in window: NSWindow?) -> Bool {
        guard !urls.isEmpty, let controller = window?.windowController as? BrowserWindowController else { return false }
        for (i, url) in urls.prefix(20).enumerated() {
            controller.open(url, disposition: i == 0 ? .foregroundTab : .backgroundTab, allowSwitch: false)
        }
        return true
    }

    /// The window-sized gradient, placed so this slice matches the window around it, wherever the sidebar is.
    private func placeGradient() {
        let window = superview?.bounds ?? bounds
        Tokens.Motion.withoutAnimation {
            gradientLayer.frame = CGRect(x: -frame.minX, y: -frame.minY, width: window.width, height: window.height)
        }
    }

    // Sliding out moves the sidebar without resizing it, so layout alone wouldn't follow.
    override func setFrameOrigin(_ newOrigin: NSPoint) {
        super.setFrameOrigin(newOrigin)
        placeGradient()
    }

    override func layout() {
        super.layout()
        sidebar.frame = bounds
        frost.frame = bounds
        liquidGlass?.frame = bounds
        Tokens.Motion.withoutAnimation {
            backdrop?.frame = sidebar.bounds
            backdrop?.cornerRadius = isFloating ? Tokens.Radius.card : 0
            placeGradient()
            grainLayer.frame = sidebar.bounds
            // The same fine noise as the window: drawn at the screen's resolution, not doubled up.
            let scale = self.window?.backingScaleFactor ?? 2
            backdrop?.contentsScale = scale
            grainLayer.contentsScale = scale
        }
        layer?.shadowPath = isFloating ? CGPath(roundedRect: bounds, cornerWidth: Tokens.Radius.card, cornerHeight: Tokens.Radius.card, transform: nil) : nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    /// Liquid Glass, made the first time the sidebar floats as glass.
    private func showLiquidGlass(_ on: Bool) {
        guard #available(macOS 26.0, *) else { return }
        guard on else { liquidGlass?.isHidden = true; return }
        let glass = liquidGlass as? NSGlassEffectView ?? {
            let made = NSGlassEffectView()
            // Regular: blurred enough that a page behind reads as color and shape, never as text under the rows.
            made.style = .regular
            made.cornerRadius = Tokens.Radius.card
            addSubview(made, positioned: .below, relativeTo: sidebar)
            liquidGlass = made
            return made
        }()
        glass.isHidden = false
        // Tinted as the window's glass is, so the docked sidebar and the slid-out one are the same color.
        glass.tintColor = windowGlass?.tint
        glass.frame = bounds
    }

    /// Floating as glass, Liquid Glass only where the window's own glass is clear; frosted and solid spaces get the
    /// frosting, as the docked sidebar shows. A solid space used to get Liquid Glass here too, and the glass view stays
    /// in the window while the sidebar is tucked off its edge: Liquid Glass anywhere in a window holds the whole
    /// window to 80 frames a second on a ProMotion display, so a solid space stuttered with the sidebar on hover and
    /// was smooth with it docked (#394).
    static func usesLiquidGlass(isGlass: Bool, windowGlass: WindowGlass?, hasClearGlass: Bool = SpaceInfo.hasClearGlass) -> Bool {
        isGlass && hasClearGlass && windowGlass?.isClear == true
    }

    #if DEBUG
    /// The frosting it floats on, as it's set now.
    var debugFrost: NSVisualEffectView { frost }
    /// The effect views it floats on, made or not yet.
    var debugEffectViews: [(String, NSView)] { [("frost", frost as NSView)] + (liquidGlass.map { [("liquid", $0)] } ?? []) }
    #endif

    /// The space's color as it lies over the glass: at the floating cover, see-through spaces too. Docked, a
    /// see-through space's thinner wash lies over the desktop; slid out it lies over the page, mostly darker and
    /// grayer than the desktop, and as thin there it read as a grayed version of the space.
    private func overGlass(_ color: NSColor) -> CGColor {
        let solid = cgColor(color)
        guard isGlass else { return solid }
        let cover = effectiveAppearance.isDark ? Tokens.Frame.floatingCoverDark : Tokens.Frame.floatingCover
        return solid.copy(alpha: Self.floatingAlpha(of: solid.alpha, cover: cover)) ?? solid
    }

    /// How thick a color of `alpha` lies over the floating glass: the cover, however thin the space's own wash.
    static func floatingAlpha(of alpha: CGFloat, cover: CGFloat) -> CGFloat {
        alpha > 0 ? cover : 0
    }

    /// Floating, the rest of a swipe's look after the fingers lift, on the render server as the window's lands: each
    /// sample's tint, gradient and grain, from `began` over `duration`; the last is where it rests.
    func land(_ looks: [(tint: NSColor, gradient: (end: NSColor, angle: Double)?, grain: Double)], began: CFTimeInterval, duration: TimeInterval) {
        guard let last = looks.last else { return }
        tint = last.tint
        gradient = last.gradient
        grain = last.grain
        guard isFloating, looks.count > 1, let backdrop else { return }
        let begin = backdrop.convertTime(began, from: nil)
        func keyframes(_ path: String, _ values: [Any], on target: CALayer?) {
            guard let target else { return }
            let frames = CAKeyframeAnimation(keyPath: path)
            frames.values = values
            frames.calculationMode = .linear
            frames.duration = duration
            frames.beginTime = begin
            frames.fillMode = .backwards
            target.add(frames, forKey: "swipeLanding" + path)
        }
        if !isGlass { keyframes("backgroundColor", looks.map { cgColor($0.tint) }, on: sidebar.layer) }
        keyframes("backgroundColor", looks.map { overGlass($0.tint) }, on: backdrop)
        if looks.allSatisfy({ $0.gradient != nil }) {
            keyframes("colors", looks.map { [overGlass($0.tint), overGlass($0.gradient?.end ?? $0.tint)] }, on: gradientLayer)
        }
        keyframes("opacity", looks.map { Float(min(max($0.grain, 0), 1) * 0.18) }, on: grainLayer)
    }

    /// A newer look than a landing's: its animations go.
    func endLanding() {
        for (target, key) in [(sidebar.layer, "backgroundColor"), (backdrop, "backgroundColor"), (gradientLayer, "colors"), (grainLayer, "opacity")] {
            target?.removeAnimation(forKey: "swipeLanding" + key)
        }
    }

    private func refresh() {
        Tokens.Motion.withoutAnimation {
            sidebar.layer?.cornerRadius = isFloating ? Tokens.Radius.card : 0
            // As glass the color lies once, in the backdrop: twice would thicken it.
            sidebar.layer?.backgroundColor = isFloating && !isGlass ? cgColor(tint) : nil
            // The window's own kind of glass: Liquid Glass, or the frosting where the space chose it.
            let liquid = Self.usesLiquidGlass(isGlass: isGlass, windowGlass: windowGlass)
            showLiquidGlass(liquid)
            frost.isHidden = !isFloating || liquid || (!isGlass && cgColor(tint).alpha > 0.99)
            frost.layer?.cornerRadius = Tokens.Radius.card
            // The grain blends inside this clipped layer, so the color sits here too, under it, as in the window.
            backdrop?.backgroundColor = isFloating ? overGlass(tint) : nil
            backdrop?.isHidden = !isFloating
            if let gradient, isFloating {
                let r = gradient.angle * .pi / 180
                let dx = cos(r) / 2, dy = sin(r) / 2
                // A gradient's points count up from the bottom even in a top-down layer: the vertical turns over.
                gradientLayer.startPoint = CGPoint(x: 0.5 - dx, y: 0.5 + dy)
                gradientLayer.endPoint = CGPoint(x: 0.5 + dx, y: 0.5 - dy)
                gradientLayer.colors = [overGlass(tint), overGlass(gradient.end)]
                gradientLayer.isHidden = false
            } else {
                gradientLayer.isHidden = true
            }
            grainLayer.opacity = Float(min(max(grain, 0), 1) * 0.18)
            sidebar.layer?.borderWidth = isFloating ? Tokens.Metric.hairline : 0
            sidebar.layer?.borderColor = cgColor(Tokens.Color.panelEdge)
            layer?.shadowColor = cgColor(Tokens.Color.panelShadow)
            layer?.shadowOpacity = isFloating ? 1 : 0
            layer?.shadowRadius = Tokens.Shadow.panelRadius / 2
            layer?.shadowOffset = Tokens.Shadow.panelOffset(flipped: isFlipped)
        }
    }
}

/// Invisible strip for resizing: between sidebar and page, and between split panes.
final class ResizeHandle: NSView, TitlebarBandPressTarget, TitlebarNativeDoubleClick {
    /// The segment or corner this handle stands for, in a tile group (#316, #309).
    var segment: TileShape.Segment?
    var corner: TileShape.Corner?
    var onBegin: (() -> Void)?
    /// Before a press is measured from the line: puts the line where it now is.
    var willPress: (() -> Void)?
    /// The line's new place, and whether Shift is held: in a grid of four Shift moves only this segment, and once the
    /// grid is parted it keeps a near line from snapping.
    var onDrag: ((CGFloat, Bool) -> Void)?
    /// Both coordinates at once, for a corner: dragging it moves a line each way (#309).
    var onDragPoint: ((NSPoint, Bool) -> Void)?
    /// Let go, and whether Shift is held then.
    var onEnd: ((Bool) -> Void)?
    var onDoubleClick: (() -> Void)?
    /// Drags up and down (reporting y in window coordinates) instead of sideways.
    var isVertical = false { didSet { window?.invalidateCursorRects(for: self) } }
    /// Drags both ways, as a corner does.
    var dragsBothWays = false { didSet { window?.invalidateCursorRects(for: self) } }
    /// Where the line it moves is, across the strip (x, or y up from its bottom when vertical). A press anywhere in the
    /// strip moves the line from where it is, never jumping it to the pointer (#362).
    var line: CGFloat = 0
    /// From the line to where the press landed.
    private var grab: CGFloat = 0
    /// Where the press landed, in window coordinates.
    private(set) var pressedAt: NSPoint = .zero
    /// Pressed twice, the line has gone where that puts it: a slip of the pointer before the release doesn't move it.
    private var isSettled = false

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: dragsBothWays ? .frameResize(position: .topLeft, directions: .all)
            : isVertical ? .rowResize : .columnResize)
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        willPress?()
        let point = convert(event.locationInWindow, from: nil)
        grab = (isVertical ? point.y : point.x) - line
        pressedAt = event.locationInWindow
        onBegin?()
        isSettled = onDoubleClick != nil && TouchDoubleTap.clickCount(for: event, on: self) == 2
        if isSettled { onDoubleClick?() }
    }

    override func mouseDragged(with event: NSEvent) {
        guard !isSettled else { return }
        let shift = event.modifierFlags.contains(.shift)
        if let onDragPoint {
            onDragPoint(event.locationInWindow, shift)
        } else {
            onDrag?(Self.dragged(isVertical ? event.locationInWindow.y : event.locationInWindow.x, grab: grab), shift)
        }
    }

    /// Where the line goes for the pointer at `pointer`, pressed `grab` from the line.
    nonisolated static func dragged(_ pointer: CGFloat, grab: CGFloat) -> CGFloat { pointer - grab }

    override func mouseUp(with event: NSEvent) { onEnd?(event.modifierFlags.contains(.shift)) }

    // MARK: Touch

    /// A finger dragging it, from `BrowserRootView`'s touch pan: what a press, drag and release do, in window
    /// coordinates. Shift is the keyboard's.
    func touchBegan(at windowPoint: NSPoint) {
        willPress?()
        let point = convert(windowPoint, from: nil)
        grab = (isVertical ? point.y : point.x) - line
        pressedAt = windowPoint
        onBegin?()
    }

    func touchMoved(to windowPoint: NSPoint) {
        let shift = NSEvent.modifierFlags.contains(.shift)
        if let onDragPoint {
            onDragPoint(windowPoint, shift)
        } else {
            onDrag?(Self.dragged(isVertical ? windowPoint.y : windowPoint.x, grab: grab), shift)
        }
    }

    func touchEnded() { onEnd?(NSEvent.modifierFlags.contains(.shift)) }

    /// Whether a finger moving by `translation` drags it rather than scrolling past it.
    nonisolated static func touchDrags(_ translation: NSPoint, vertical: Bool, bothWays: Bool) -> Bool {
        if bothWays { return true }
        return vertical ? abs(translation.y) >= abs(translation.x) : abs(translation.x) >= abs(translation.y)
    }
}

/// The line shown at the middle while a tile divider comes near even: a guide, never a control, so it takes no pointer.
final class TileSnapGuide: ColorView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// The traffic lights and the sidebar toggle as one group in the title bar, while the sidebar is hidden and touch is
/// in use (`TouchSidebarGrabber`): on the title bar's material so it reads over any page, as the lights do in full
/// screen (#462). AppKit draws the lights over its leading end.
final class SidebarGrabber: NSView {
    /// A tap, a click or VoiceOver's press: the sidebar comes out.
    var onOpen: ((NSEvent) -> Void)?
    let button = SidebarView.chromeButton(SidebarView.toggleSymbol(onRight: false),
                                          toolTip: String(localized: "Show Sidebar", comment: "Tooltip of the sidebar button while the sidebar is hidden."))
    private let backing = NSVisualEffectView()
    /// How far in from the window's rounded corner it sits; nil where the corner is square (full screen).
    var cornerInset: CGFloat? { didSet { if cornerInset != oldValue { needsLayout = true } } }
    var onRight = false { didSet { if onRight != oldValue { button.symbol = SidebarView.toggleSymbol(onRight: onRight) } } }
    /// The toggle's frame in the group, at its trailing end.
    var toggleFrame: NSRect {
        let side = SidebarView.toolbarButton, inset = TouchSidebarGrabber.inset
        return NSRect(x: bounds.maxX - inset - side, y: inset, width: side, height: side)
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        backing.material = .titlebar
        backing.blendingMode = .withinWindow
        backing.state = .followsWindowActiveState
        backing.wantsLayer = true
        backing.layer?.cornerCurve = .continuous
        addSubview(backing)
        button.onClick = { [weak self] event in self?.onOpen?(event) }
        addSubview(button)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        backing.frame = bounds
        backing.layer?.cornerRadius = TouchSidebarGrabber.radius(height: bounds.height, toggleRadius: button.radius, cornerInset: cornerInset)
        button.frame = toggleFrame
    }
}

/// The window's content: one continuous tinted background, the sidebar, and the page card.
final class BrowserRootView: SpaceFrameView {
    /// The least a pane gets while you drag the line between two: room for its header's six buttons and some of its
    /// address, or for its header and a little page when stacked.
    static let minimumPaneWidth: CGFloat = 260
    static let minimumPaneHeight: CGFloat = 160
    let sidebarContainer: SidebarContainer
    let card = PageCardView()
    /// The dim under the one in-page Mini this window owns. The Mini itself is a borderless child window over the page
    /// card (`MiniWindowController`), so only its dim lives in this window's view tree. Owner-checked so a closing Mini
    /// cannot remove a newer one opened during its fade.
    weak var inPageMiniDim: NSView?
    private weak var inPageMiniOwner: AnyObject?
    /// True while a Mini is docked over this window's page.
    var hasInPageMini: Bool { inPageMiniOwner != nil }
    /// Chrome this window draws over the page card has to win over the docked Mini, which is a separate window and is
    /// composited above everything here: the Mini is ordered out while one of these is over the card.
    var coversInPageMini: Bool { (isSidebarFloatingVisible && (!isFolded || widenedCoversMini)) || topBarRevealed || emptyPane != nil }
    /// The docked Mini's frame in this view's terms, if one is docked (set by the window).
    var inPageMiniFrame: (() -> NSRect?)?
    /// The folded column widened would lie over the docked Mini; one clear of it stays as it is (#1010).
    var widenedCoversMini: Bool { inPageMiniFrame?().map { floatingFrame.intersects($0) } ?? true }
    /// Called when the page area moves or resizes, so the docked Mini keeps its place.
    var onInPageMiniLayout: ((NSRect) -> Void)?
    /// Called as the edge sidebar starts to slide over the page or back (`show`, duration): the docked Mini has to be
    /// out of its way for the whole slide, and come back only after it has tucked away.
    var onInPageMiniSlide: ((Bool, TimeInterval) -> Void)?
    /// With no tab open, the page card stays, empty, with the wordmark on it (#210): the same glass or color as the
    /// sidebar showing through it, a hairline keeping it apart (#649).
    ///
    /// The wordmark is a page Zigzag serves (`ViewportPage`, `zigzag://blank`), shown in the card the one way every
    /// other page is. The native mark and ground below stay for the moment before the page has drawn, which is also
    /// what a swipe shows while it paints the empty card partway between two spaces' looks.
    let emptyHint = EmptySpaceMark()
    /// Behind the wordmark: the space's tint or picture (`EmptyPage`). Only read while empty.
    let emptyBackdrop = EmptyPageBackdrop()
    /// The empty card's page, made the first time the card is empty and never for a window that opens one.
    private var blankPage: BlankPageView?
    var isEmpty = false {
        didSet {
            guard oldValue != isEmpty else { return }
            card.showsFrame = isEmpty && emptyShowsFrame
            refreshWidenedLine()
            // The bar above the page takes the page's color, and there's none now.
            refreshGlassFrame()
            refreshGlassOcclusion()
            emptyBackdrop.isActive = isEmpty
            showBlankPage(isEmpty)
            refreshEmptySearch(animated: true)
            // The native mark only shows while the served page hasn't drawn over it.
            let hint: CGFloat = isEmpty && blankPage?.isCovering != true ? 1 : 0
            // Animate in-place changes; a new or restored window shows it immediately.
            guard window?.isVisible == true else {
                emptyHint.alphaValue = hint
                emptyBackdrop.alphaValue = isEmpty ? 1 : 0
                blankPage?.alphaValue = isEmpty ? 1 : 0
                return
            }
            Tokens.Motion.animate(Tokens.Motion.change) {
                self.emptyHint.animator().alphaValue = hint
                self.emptyBackdrop.animator().alphaValue = self.isEmpty ? 1 : 0
                if self.isEmpty { self.blankPage?.animator().alphaValue = 1 }
            }
        }
    }

    /// The look the empty card was last asked for, so the served page made later draws the same one.
    private var emptyLook: (space: SpaceInfo, isPrivate: Bool, ground: NSColor)?
    /// Whether the empty card shows the window's frame through it (`EmptyPage.showsFrame`).
    private var emptyShowsFrame = false

    /// Shows `space`'s empty page tint and picture; none in a private window.
    func showEmptyPage(of space: SpaceInfo, isPrivate: Bool, animated: Bool) {
        // Use the library's copy: one being edited is a snapshot from when the editor opened.
        let kept = Library.shared.space(space.id) ?? space
        let ground = EmptyPage.ground(for: space, isPrivate: isPrivate)
        emptyBackdrop.show(ground: ground, picture: EmptyPage.picture(for: kept, isPrivate: isPrivate), animated: animated && window?.isVisible == true)
        emptyLook = (kept, isPrivate, ground)
        emptyHint.onGlass = EmptyPage.onGlass(for: kept, isPrivate: isPrivate)
        emptyShowsFrame = EmptyPage.showsFrame(for: kept, isPrivate: isPrivate)
        let surface = LoadingCardView.ground(of: space, isPrivate: isPrivate)
        paneCards.forEach { $0.surfaceGround = surface }
        refreshBarPaint()
        if card.showsFrame != (isEmpty && emptyShowsFrame) {
            card.showsFrame = isEmpty && emptyShowsFrame
            refreshGlassFrame()
            refreshGlassOcclusion()
        }
        refreshWidenedLine()
        blankPage?.request(space: kept, isPrivate: isPrivate, ground: ground)
        refreshEmptySearch(animated: false)
    }

    // MARK: Search on the empty page (#1035)

    /// The search field and the favorites on the empty card, with Settings › Appearance › Search on the empty page on.
    let emptySearch = EmptyPageSearch()
    /// A space's favorites as its sidebar shows them, a tile's pages together.
    var emptyFavorites: ((SpaceInfo) -> [[Bookmark]])?
    var hasEmptySearch: Bool { isEmpty && EmptyPageOptions.showsSearch }
    /// The command bar is open, over the field's place or elsewhere.
    var emptySearchGivesWay = false { didSet { if emptySearchGivesWay != oldValue { refreshEmptySearch(animated: false) } } }
    /// What's drawn on the empty card.
    private var emptyViews: [NSView] { [emptyHint, emptySearch] }

    func refreshEmptySearch(animated: Bool) {
        if hasEmptySearch {
            if let look = emptyLook { emptySearch.show(look.isPrivate ? [] : emptyFavorites?(look.space) ?? [], of: look.space, isPrivate: look.isPrivate) }
            placeEmptySearch(over: tileFrames[0])
        }
        emptySearch.setShown(hasEmptySearch && !emptySearchGivesWay, animated: animated && window?.isVisible == true)
    }

    private func placeEmptySearch(over page: NSRect, gliding: Bool = false) {
        if hasEmptySearch { emptySearch.place(over: page, gliding: gliding) }
    }

    /// Settings › Appearance › Search on the empty page went on or off.
    func emptySearchChanged() {
        needsLayout = true
        layoutSubtreeIfNeeded()
        blankPage?.searchChanged()
        refreshEmptySearch(animated: false)
        swipeIncoming.emptySearchChanged()
        swipeLeaving.emptySearchChanged()
        drawnAhead = []
    }

    /// The favorites on a swipe's picture of `space`'s empty page; nil with the setting off.
    private func swipeSearch(of space: SpaceInfo) -> [[Bookmark]]? {
        EmptyPageOptions.showsSearch ? emptyFavorites?(space) ?? [] : nil
    }

    /// The empty card's page, made once and reused: a window that never sits empty never makes one.
    private func showBlankPage(_ on: Bool) {
        guard on else {
            blankPage?.setActive(false)
            // Faded in again with the backdrop the next time the card is empty.
            blankPage?.alphaValue = 0
            return
        }
        let page: BlankPageView
        if let kept = blankPage {
            page = kept
        } else {
            let made = BlankPageView()
            made.alphaValue = 0
            made.onCover = { [weak self] covered in
                // The page draws the same mark on the same ground: the native one goes so the two never double.
                guard let self, self.isEmpty else { return }
                self.emptyHint.layer?.removeAllAnimations()
                self.emptyHint.alphaValue = covered ? 0 : 1
            }
            // In the page card, where a page sits: the card's shape, its moves and its place in the layout are the
            // page's, and a pane's strip still covers it as it covers any page.
            card.setBlankPage(made)
            blankPage = made
            page = made
        }
        if let look = emptyLook {
            page.request(space: look.space, isPrivate: look.isPrivate, ground: look.ground)
        } else if let controller = window?.windowController as? BrowserWindowController {
            let space = controller.tabManager.currentSpace, isPrivate = controller.tabManager.isPrivate
            page.request(space: space, isPrivate: isPrivate, ground: EmptyPage.ground(for: space, isPrivate: isPrivate))
        }
        page.setActive(true)
    }

    // MARK: Space swipe

    /// The space a swipe pulls in, as its page will show, sliding in beside the page with the fingers; after landing
    /// it stays over the live page until that has drawn.
    let swipeIncoming = SwipePageView()
    /// The page leaving once the fingers lift, when the live page has already turned to the new space's.
    let swipeLeaving = SwipePageView()
    /// Whether the pages are moved for a swipe.
    private(set) var pagesSlid = false
    /// From a swipe's first move until its pages are back where they live: the frame shows between and beside them.
    private var pagesMoving = false {
        didSet { if !pagesMoving { pagesSliding = false } }
    }
    /// While the pages slide: glass under the whole window, the frame showing beside them. Off the moment they rest,
    /// before their pictures go, so the glass is at rest on the landing's last frame.
    private var pagesSliding = false {
        didSet { if pagesSliding != oldValue { refreshGlassFrame() } }
    }
    /// The way the pages last moved: 1 right, -1 left.
    private var slideSide: CGFloat = 0
    /// How far the fingers had pulled the next space in, 0 to 1, and how far that moved a page, when they last moved.
    private var slideShare: CGFloat = 0
    private var slideOffset: CGFloat = 0
    private static let fadeKey = "spaceSwipeFade"
    /// Counts slides, so a landing finishing late leaves a newer swipe alone.
    private var slideTurn = 0
    private static let slideKey = "spaceSwipe"

    /// Room between the page leaving and the one coming in.
    private var swipeGap: CGFloat { Tokens.Metric.cardInset }
    /// How far past its edges a sliding page's shadows show.
    private var shadowReach: CGFloat {
        let look = cardLook
        return ceil(3 * max(look.shadowRadius + abs(look.shadowOffset.width), look.ambientRadius))
    }
    /// The page card's look for the pages a swipe slides: in a split, each outer corner as the pane there has it.
    private var cardLook: PageCardView.Look {
        let shown = paneCards.filter { !$0.isHidden }
        var look = card.look
        guard shown.count > 1 else { return look }
        let area = pageArea
        func near(_ point: NSPoint) -> PageCardView {
            shown.min { hypot($0.frame.midX - point.x, $0.frame.midY - point.y) < hypot($1.frame.midX - point.x, $1.frame.midY - point.y) } ?? card
        }
        // Layer corners count from the bottom: the top ones are at max Y.
        let top = isFlipped ? area.minY : area.maxY, bottom = isFlipped ? area.maxY : area.minY
        let corners: [(NSPoint, CACornerMask)] = [(NSPoint(x: area.minX, y: top), .layerMinXMaxYCorner), (NSPoint(x: area.maxX, y: top), .layerMaxXMaxYCorner),
                                                  (NSPoint(x: area.minX, y: bottom), .layerMinXMinYCorner), (NSPoint(x: area.maxX, y: bottom), .layerMaxXMinYCorner)]
        look.corners = corners.reduce(into: CACornerMask()) { mask, corner in
            if near(corner.0).look.corners.contains(corner.1) { mask.insert(corner.1) }
        }
        return look
    }
    // A developer toolbar belongs to the single page we're leaving. Split views never show it.
    private var splitDropsToolbar: Bool { !barHoldsAddress && topBar.accessory != nil }
    private var restingSplitFrame: NSRect {
        splitDropsToolbar ? cardArea(in: pageAreaFrame(showingBar: false)) : cardFrame
    }

    /// A split's pages as their cards rest in this window, as `layoutCards` places them: each card's frame, its band
    /// under the bar and its strip, the page in focus being `focused`.
    private func restingPanes(_ split: (panes: [Tab], shape: TileShape)?, focused: Tab?) -> [SwipePane] {
        guard let split, split.panes.count > 1, split.panes.count == split.shape.regions.count else { return [] }
        let frames = split.shape.frames(in: restingSplitFrame, gap: paneGap)
        // The split on screen now keeps what Autohide has taken of its bars.
        let live = tiles == split.shape && zip(split.panes, paneCards).allSatisfy { $1.header.tab === $0 }
        let lifted = splitDropsToolbar ? [] : barPanes(frames, zoomed: nil)
        return frames.indices.map { i in
            let up = lifted.contains(i), out = live ? autohideOffset(at: i) : 0
            let layout = Self.paneCardLayout(frames[i], lifted: up, barTop: !splitDropsToolbar && splitWouldJoinBar ? topBarFrame.minY : nil, expansion: min(out, topBarGeometry.height))
            // A strip the pointer has brought over the live page is over it in the picture too.
            let strip = up ? nil : PageCardView.Strip(offset: min(out, PaneHeaderView.height), floats: !PaneStrips.shown,
                                                      revealed: live && paneCards[i].stripRevealed)
            return SwipePane(tab: split.panes[i], frame: layout.frame, band: layout.band, strip: strip, focused: split.panes[i] === focused,
                             shape: split.shape, under: Self.fileBarRoom(of: split.panes[i]), ground: SwipePageView.restingGround(of: split.panes[i]))
        }
    }

    /// One page's card as it rests in this window: reaching up behind the bar when that's in its color (`joinsBar`).
    private func restingCard(of tab: Tab) -> (frame: NSRect, band: CGFloat) {
        let pane = cardFrame
        let frame = chromeBarShown && (tab.comesOnSurface || barColor(over: tab.restingPageColor) != nil) ? Self.joined(pane, barTop: topBarFrame.minY) : pane
        return (frame, frame.height - pane.height)
    }

    /// A tab's card as it rests in the page area, for the tab overview's picture of it: a split's panes (in `order`),
    /// each with its strip and its page where they sit, or one page under its file's bar; nil for a page alone.
    /// Not `drawsStrips`: strips not drawn before are left out, and `Resting.lacksStrips` says so.
    func restingPicture(of tab: Tab, split: (panes: [Tab], shape: TileShape)?, focused: Tab?, order: [Tab], drawsStrips: Bool = true) -> PagePicture.Resting? {
        let area = split == nil ? cardFrame : restingSplitFrame
        guard area.width > 0, area.height > 0 else { return nil }
        // A private window is dark whatever its space is.
        let look = (tab.isPrivate ? nil : Library.shared.space(tab.spaceID)?.windowAppearance) ?? effectiveAppearance
        func local(_ r: NSRect) -> CGRect { r.offsetBy(dx: -area.minX, dy: -area.minY) }
        let panes = restingPanes(split, focused: focused)
        guard !panes.isEmpty else {
            let under = Self.fileBarRoom(of: tab)
            guard under > 0, let bar = tab.fileBarPicture else { return nil }
            let whole = CGRect(origin: .zero, size: area.size)
            let page = PagePicture.Resting.Pane(card: whole, page: CGRect(x: 0, y: under, width: area.width, height: max(0, area.height - under)),
                                                fileBar: CGRect(x: 0, y: 0, width: area.width, height: under), fileBarPicture: bar)
            return PagePicture.Resting(size: area.size, panes: [page])
        }
        var drawn: [UUID: PagePicture.Resting.Pane] = [:]
        var lacks = false
        for pane in panes {
            guard let page = pane.tab else { return nil }
            let card = pane.frame.intersection(area)
            let barTop = pane.frame.minY + PageCardView.pageTop(band: pane.band, strip: pane.strip), top = barTop + pane.under
            var part = PagePicture.Resting.Pane(card: local(card), page: local(NSRect(x: card.minX, y: top, width: card.width, height: max(0, card.maxY - top))),
                                                ground: SwipePageView.ground(pane.ground, in: look))
            if let strip = pane.strip, !(strip.floats && !strip.revealed) {
                let ground = pane.ground ?? Tokens.Color.cardBackground
                part.strip = local(NSRect(x: card.minX, y: pane.frame.minY + pane.band - PageCardView.stripAway(strip), width: card.width, height: PaneHeaderView.height))
                part.stripPicture = stripPainter.picture(of: page, in: pane.shape, width: card.width, look: look, ground: ground, draws: drawsStrips)
                if part.stripPicture == nil { lacks = true }
                part.stripAlpha = Float(PageCardView.stripAlpha(strip, focused: pane.focused))
                if strip.floats { part.stripBacking = SwipePageView.ground(ground, in: look) }
            }
            if pane.under > 0, let bar = page.fileBarPicture {
                part.fileBar = local(NSRect(x: card.minX, y: barTop, width: card.width, height: pane.under))
                part.fileBarPicture = bar
            }
            drawn[page.id] = part
        }
        let ordered = order.compactMap { drawn[$0.id] }
        guard ordered.count == panes.count else { return nil }
        let edge = self.card.look
        return PagePicture.Resting(size: area.size, panes: ordered, radius: edge.radius,
                                   edgeColor: edge.edgeColor.flatMap { $0.copy(alpha: $0.alpha * CGFloat(edge.edgeOpacity)) }, edgeWidth: edge.edgeWidth,
                                   lacksStrips: lacks)
    }

    /// Draws the strips for `restingPicture`, out of sight in this window, in its scale.
    private lazy var stripPainter: StripPainter = {
        let painter = StripPainter()
        addSubview(painter, positioned: .below, relativeTo: nil)
        return painter
    }()

    /// How far down the page area a file's bar reaches, in whichever of a split's panes along its top has one, or in the
    /// pane enlarged over them; 0 with none.
    var fileBarRoom: CGFloat {
        let top = cardFrame.minY
        if let zoomed = zoomedPane, paneCards.indices.contains(zoomed) {
            let room = paneCards[zoomed].fileBarRoom
            return room > 0 ? zoomFrame.minY - top + room : 0
        }
        return zip(tileFrames, paneCards).reduce(0) { room, pane in pane.0.minY > top ? room : max(room, pane.1.fileBarRoom) }
    }

    /// The room a file's bar takes over `tab`'s page (`Tab.fileHeader`), there once the page is shown.
    private static func fileBarRoom(of tab: Tab) -> CGFloat {
        tab.fileHeader != nil || (tab.webView == nil && FilePage.isViewer(tab.url)) ? FileHeaderView.height : 0
    }

    /// Shows `tab` (a split's `panes`, an empty page with no tab) of `space` in `view`, placed where its cards rest.
    private func show(_ tab: Tab?, panes: [SwipePane], of space: SpaceInfo, in view: SwipePageView) {
        guard let tab else {
            Tokens.Motion.withoutAnimation { view.frame = pageArea }
            view.show(nil, of: space, search: swipeSearch(of: space))
            return
        }
        guard !panes.isEmpty else {
            let card = restingCard(of: tab)
            Tokens.Motion.withoutAnimation { view.frame = card.frame }
            view.show(tab, of: space, band: card.band, under: Self.fileBarRoom(of: tab))
            return
        }
        let frame = panes.dropFirst().reduce(panes[0].frame) { $0.union($1.frame) }
        Tokens.Motion.withoutAnimation { view.frame = frame }
        view.show(tab, of: space, panes: panes.map { pane in
            var pane = pane
            pane.frame = pane.frame.offsetBy(dx: -frame.minX, dy: -frame.minY)
            return pane
        })
    }

    /// Makes the views a swipe shows a split of `count` pages with, ahead of its first move.
    func readySwipePanes(_ count: Int) {
        swipeIncoming.ready(panes: count)
        swipeLeaving.ready(panes: count)
    }

    /// Dresses the picture of the page on screen (`tab` of `space`, a split's pages) ahead of a swipe, out of sight:
    /// the lift then only shows it.
    func readyLeaving(_ tab: Tab?, split: (panes: [Tab], shape: TileShape)?, of space: SpaceInfo) {
        guard swipeLeaving.isHidden, !pagesSlid, tab != nil else { return }
        show(tab, panes: restingPanes(split, focused: tab), of: space, in: swipeLeaving)
        wearCardLook(swipeLeaving)
    }

    /// What the incoming page was last drawn ahead as, for each side: drawn again only once that changes.
    private var drawnAhead: [String] = []

    /// Draws `tab` of `space` (a split's pages; its empty page with no tab) as a swipe would bring it in, out of sight,
    /// so the first move only shows what's drawn.
    func drawSwipeAhead(_ tab: Tab?, split: (panes: [Tab], shape: TileShape)?, of space: SpaceInfo) {
        guard swipeIncoming.isHidden, !pagesSlid, !pagesMoving, window != nil else { return }
        let key = "\(space.id) \(tab?.id.uuidString ?? "-") \(split?.panes.map(\.id.uuidString) ?? []) \(pageArea) \(space.windowAppearance.name.rawValue) \(effectiveAppearance.name.rawValue)"
            + (tab == nil ? swipeSearch(of: space).map { " \($0)" } ?? "" : "")
        guard !drawnAhead.contains(key) else { return }
        drawnAhead = Array((drawnAhead + [key]).suffix(2))
        let panes = restingPanes(split, focused: tab)
        var steps: [(String, () -> Void)] = []
        // Its split cards, made ahead but never laid out, a card a turn: the page's own layout would do them all at once.
        for i in 0..<swipeIncoming.paneCount {
            steps.append(("lay out card \(i)", { [weak self] in self?.swipeIncoming.layOutPane(i) }))
        }
        // A split a pane a turn, each drawn the turn after: dressing and drawing every strip at once holds a turn too long.
        if tab != nil, panes.count > 1 {
            let frame = panes.dropFirst().reduce(panes[0].frame) { $0.union($1.frame) }
            let local = panes.map { pane in
                var pane = pane
                pane.frame = pane.frame.offsetBy(dx: -frame.minX, dy: -frame.minY)
                return pane
            }
            let look = space.windowAppearance
            for i in local.indices {
                steps.append(("dress pane \(i)", { [weak self] in
                    guard let self else { return }
                    self.stack(self.swipeIncoming, empty: false)
                    Tokens.Motion.withoutAnimation { self.swipeIncoming.frame = frame }
                    if self.swipeIncoming.appearance !== look { self.swipeIncoming.appearance = look }
                    self.swipeIncoming.showPane(i, of: local, in: look)
                }))
                steps.append(("draw pane \(i)", { [weak self] in self.map { SwipeAhead.draw($0.swipeIncoming) } }))
            }
        }
        // Moved where it slides in, on a turn of its own: moving it takes its cards along.
        steps.append(("stack page", { [weak self] in self.map { $0.stack($0.swipeIncoming, empty: tab == nil) } }))
        // Laid out at its size on a turn of its own.
        steps.append(("lay out page", { [weak self] in
            guard let self else { return }
            let frame = tab.map { tab in panes.isEmpty ? self.restingCard(of: tab).frame : panes.dropFirst().reduce(panes[0].frame) { $0.union($1.frame) } } ?? self.pageArea
            Tokens.Motion.withoutAnimation { self.swipeIncoming.frame = frame }
            self.swipeIncoming.layoutSubtreeIfNeeded()
        }))
        steps.append(("dress page", { [weak self] in
            guard let self else { return }
            self.stack(self.swipeIncoming, empty: tab == nil)
            self.show(tab, panes: panes, of: space, in: self.swipeIncoming)
        }))
        steps.append(("wear page", { [weak self] in self.map { $0.wearCardLook($0.swipeIncoming) } }))
        // Drawn on the next turn, so dressing and drawing don't hold one turn together.
        steps.append(("draw page", { [weak self] in self.map { SwipeAhead.draw($0.swipeIncoming) } }))
        let idle = aheadSteps.isEmpty
        aheadSteps += steps
        if idle { runAheadStep() }
    }

    /// What's left of drawing the incoming pages ahead, a step per turn; one side's after the other's.
    private var aheadSteps: [(name: String, work: () -> Void)] = []

    private func runAheadStep() {
        guard !aheadSteps.isEmpty else { return }
        // A swipe has begun: it shows its pages itself.
        guard swipeIncoming.isHidden, !pagesSlid, !pagesMoving, window != nil else { aheadSteps = []; drawnAhead = []; return }
        let next = aheadSteps.removeFirst()
        SwipeAhead.step(next.work, at: next.name)
        guard !aheadSteps.isEmpty else { return }
        DispatchQueue.main.async { [weak self] in self?.runAheadStep() }
    }

    /// Every pane showing, together.
    private var pageArea: NSRect { paneCards.filter { !$0.isHidden }.reduce(card.frame) { $0.union($1.frame) } }
    /// The live page and what's drawn on it.
    private var livePageViews: [NSView] { paneCards.filter { !$0.isHidden } + emptyViews }
    /// Where a sliding page shows: everything but a docked sidebar, which is see-through.
    private var pageColumn: NSRect {
        var rect = bounds.insetBy(dx: 0, dy: -Tokens.Space.x16)
        guard !sidebarContainer.isHidden, !sidebarContainer.isFloating, sidebarContainer.frame.width > 0 else { return rect }
        if sidebarOnRight {
            rect.size.width = sidebarContainer.frame.minX - rect.minX
        } else {
            rect.size.width = rect.maxX - sidebarContainer.frame.maxX
            rect.origin.x = sidebarContainer.frame.maxX
        }
        return rect
    }

    /// Each picture carries its own space's shadow, even before the window changes appearance.
    private func wearCardLook(_ picture: SwipePageView) {
        var look = cardLook
        if picture.effectiveAppearance.isDark != card.effectiveAppearance.isDark {
            look.shadowColor = picture.cgColor(card.isAttached ? Tokens.Color.sheetContact : Tokens.Color.cardShadow)
            look.ambientColor = picture.cgColor(Tokens.Color.sheetShadow)
        }
        picture.wear(look)
    }

    /// Mid-swipe: the page `share` of the way out on the side the list moves (`side`, 1 right), and `tab` of `space`
    /// (its empty page when nil) as far in beside it.
    func slidePages(share: CGFloat, side: CGFloat, incoming tab: Tab?, split: (panes: [Tab], shape: TileShape)? = nil, of space: SpaceInfo) {
        // A new swipe takes over from a landing still under way: its finishing, due later, is no longer this one's.
        if !pagesSlid { slideTurn += 1; endLanding() }
        let area = pageArea, step = area.width + swipeGap
        let share = min(max(share, 0), 1)
        let offset = side * share * step
        stack(swipeIncoming, empty: tab == nil)
        swipeIncoming.isHidden = false
        swipeIncoming.layer?.removeAnimation(forKey: "fade")
        show(tab, panes: restingPanes(split, focused: tab), of: space, in: swipeIncoming)
        wearCardLook(swipeIncoming)
        // A page slides as a card. An empty space has no card to slide: the frame is its page, blending under the
        // fingers, and only its wordmark changes, the one going fading out where it is as the one coming fades in.
        for view in livePageViews {
            hold(view, at: isEmpty ? 0 : offset)
            fade(view, at: isEmpty ? 1 - share : 1)
        }
        hold(swipeIncoming, at: tab == nil ? 0 : offset - side * step)
        fade(swipeIncoming, at: tab == nil ? share : 1)
        pagesSlid = true
        pagesMoving = true
        pagesSliding = true
        slideSide = side
        slideShare = share
        slideOffset = offset
    }

    /// Called off: the page slides back and the one beside it goes back out.
    func restPages() {
        guard pagesSlid else { return }
        pagesSlid = false
        slideTurn += 1
        let turn = slideTurn
        var duration: TimeInterval = 0
        let step = pageArea.width + swipeGap
        let emptyComing = swipeIncoming.shownTab == nil
        for view in livePageViews + [swipeIncoming] {
            let coming = view === swipeIncoming
            if coming ? emptyComing : isEmpty {
                duration = max(duration, fade(view, from: coming ? slideShare : 1 - slideShare, to: coming ? 0 : 1, like: nil))
            } else {
                let shown = Self.shownX(view)
                duration = max(duration, move(view, from: shown, to: coming ? (shown < 0 ? -step : step) : 0, like: nil))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.02) { [weak self] in
            guard let self, self.slideTurn == turn else { return }
            self.endLanding()
        }
    }

    /// Landed: the live page shows the new space now. It and the picture over it come in from where the picture was,
    /// on the list's curve (`lead`); the page left, as `leaving` of `old` (its empty page when nil), goes out the other
    /// way; and the picture stays over the live page until that has drawn.
    /// Landing can start before the switch's work when the picture coming in shows `arriving` (nil: an empty space).
    func landsEarly(arriving: UUID?) -> Bool {
        pagesSlid && swipeIncoming.shownTab == arriving
    }

    /// After landing early, the space's own pages once it has switched. Coming to a page, they join the picture's
    /// move; coming to an empty space, they stay out of sight under its wordmark, which then fades over them.
    func joinEarlyLanding(arrivingEmpty: Bool) {
        guard !arrivingEmpty else { return }
        wearCardLook(swipeIncoming)
        // Every page in sight again, the ones that showed before the switch too.
        for view in paneCards + emptyViews { view.layer?.removeAnimation(forKey: Self.fadeKey) }
        guard let lead = swipeIncoming.layer?.animation(forKey: Self.slideKey) as? CABasicAnimation else { return }
        for view in livePageViews {
            guard (view.layer?.animation(forKey: Self.slideKey)?.duration ?? .infinity) >= Tokens.Motion.hold,
                  let copy = lead.copy() as? CABasicAnimation else { continue }
            view.layer?.add(copy, forKey: Self.slideKey)
            clip(view, moving: copy)
        }
    }

    /// `early`: called as the fingers lift, before the space has switched (`landsEarly`), `arrivingEmpty` saying where
    /// it's going; `joinEarlyLanding` follows once it has.
    func landPages(side: CGFloat, leaving: Tab?, split: (panes: [Tab], shape: TileShape)? = nil, of old: SpaceInfo, like lead: CABasicAnimation?,
                   arrived: Tab?, early: Bool = false, arrivingEmpty: Bool? = nil) {
        let isEmpty = arrivingEmpty ?? self.isEmpty
        guard pagesSlid else { return }
        pagesSlid = false
        slideTurn += 1
        let turn = slideTurn
        // Landed on the space the other side of the one pulled in (a flick back past home): no picture to carry on.
        guard side == slideSide else { endLanding(); return }
        let step = pageArea.width + swipeGap
        let share = slideShare, offset = slideOffset
        stack(swipeLeaving, empty: leaving == nil)
        swipeLeaving.isHidden = false
        show(leaving, panes: restingPanes(split, focused: leaving), of: old, in: swipeLeaving)
        wearCardLook(swipeLeaving)
        var duration: TimeInterval
        // The page left: a card goes on out the way it was going; an empty space's wordmark finishes fading where it is.
        if leaving == nil {
            hold(swipeLeaving, at: 0)
            duration = fade(swipeLeaving, from: 1 - share, to: 0, like: lead)
        } else {
            fade(swipeLeaving, at: 1)
            // Out past where its shadow reaches the column: one left at the column's edge went at once on landing (#736).
            duration = move(swipeLeaving, from: offset, to: side * (step + shadowReach), like: lead)
        }
        if isEmpty, early {
            // Coming to an empty space before it's switched: its wordmark, partway in, finishes fading in on the
            // picture, and the live page, still the one left (shown going out by its picture), stays out of sight.
            hold(swipeIncoming, at: 0)
            duration = fade(swipeIncoming, from: share, to: 1, like: lead)
            for view in livePageViews { hold(view, at: 0); fade(view, at: 0) }
        } else if isEmpty {
            // Arrived on an empty space: its wordmark, already partway in, finishes fading in, on the live page.
            swipeIncoming.isHidden = true
            unhold(swipeIncoming)
            for view in livePageViews {
                hold(view, at: 0)
                duration = max(duration, fade(view, from: share, to: 1, like: lead))
            }
        } else if early, self.isEmpty {
            // Leaving an empty space before it's switched: its wordmark goes on the picture; the page coming in moves
            // on its own picture, and the live page, still the empty one, waits out of sight to join it.
            fade(swipeIncoming, at: 1)
            duration = max(duration, move(swipeIncoming, from: offset - side * step, to: 0, like: lead))
            for view in livePageViews { hold(view, at: 0); fade(view, at: 0) }
        } else {
            // A split's picture is see-through between its panes: the page left, live under it until the switch, stays out of sight.
            let unseen = early && swipeIncoming.showsSplit
            for view in livePageViews + [swipeIncoming] {
                fade(view, at: unseen && view !== swipeIncoming ? 0 : 1)
                duration = max(duration, move(view, from: offset - side * step, to: 0, like: lead))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.02) { [weak self] in
            guard let self, self.slideTurn == turn else { return }
            self.pagesSliding = false
            for view in self.paneCards + self.emptyViews { self.unhold(view) }
            // Until the picture goes, it alone shows the page: the live card under it doubled its corners' edges.
            if !self.swipeIncoming.isHidden, !self.swipeIncoming.showsSplit {
                for view in self.livePageViews { self.fade(view, at: 0) }
                // At rest, its shadow reaches past the column as the live card's does, in the card's look here now.
                self.unhold(self.swipeIncoming)
                self.wearCardLook(self.swipeIncoming)
            }
            self.unhold(self.swipeLeaving)
            self.swipeLeaving.isHidden = true
            // The picture can stay up while a sleeping tab wakes. Keep it off the sidebar from this frame.
            self.restoreWidenedCut()
            self.whenDrawn(arrived) { [weak self] in
                guard let self, self.slideTurn == turn else { return }
                self.endLanding(fading: true)
            }
        }
    }

    /// Puts every page back where it lives and takes the pictures away.
    private func endLanding(fading: Bool = false) {
        pagesMoving = false
        for view in paneCards + emptyViews { unhold(view) }
        unhold(swipeLeaving)
        swipeLeaving.isHidden = true
        unhold(swipeIncoming)
        restoreWidenedCut()
        // An empty page's picture draws what the live one does, translucent: fading one over the other doubled it (#736).
        guard fading, !swipeIncoming.isHidden, swipeIncoming.shownTab != nil, !swipeIncoming.showsFrame, let layer = swipeIncoming.layer else {
            swipeIncoming.isHidden = true
            return
        }
        // The live card under it has the edge and shadows: the picture's on top doubled them as it faded.
        var bare = cardLook
        bare.edgeWidth = 0
        bare.shadowOpacity = 0
        bare.ambientOpacity = 0
        swipeIncoming.wear(bare)
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = Tokens.Motion.exit
        fade.timingFunction = Tokens.Motion.easeOut
        fade.fillMode = .forwards
        fade.isRemovedOnCompletion = false
        layer.add(fade, forKey: "fade")
        let turn = slideTurn
        DispatchQueue.main.asyncAfter(deadline: .now() + Tokens.Motion.exit) { [weak self] in
            guard let self, self.slideTurn == turn, !self.pagesSlid else { return }
            self.swipeIncoming.isHidden = true
            self.swipeIncoming.layer?.removeAnimation(forKey: "fade")
        }
    }

    /// Runs `done` once `tab`'s page is on screen: its web view is back (a tab that slept makes it again), WebKit has
    /// drawn the page into it and that has reached the screen; after two seconds either way. Until then the picture
    /// stays over it, so a page still loading never shows blank under a picture that left early (#649). A tab no
    /// longer the selected one ends the wait at once.
    func whenDrawn(_ tab: Tab?, started: Date = Date(), _ done: @escaping () -> Void) {
        guard let tab, !tab.drawsItself, Date().timeIntervalSince(started) < 2 else { done(); return }
        // Another tab was chosen meanwhile: the picture is of a page no longer shown, and goes now.
        if let tabs = (window?.windowController as? BrowserWindowController)?.tabManager, tabs.selectedTab !== tab { done(); return }
        guard let webView = tab.webView, webView.window != nil, tab.hasDrawnPage else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.03) { [weak self] in
                guard let self else { done(); return }
                self.whenDrawn(tab, started: started, done)
            }
            return
        }
        var called = false
        let once = { if !called { called = true; done() } }
        let next = NSSelectorFromString("_doAfterNextPresentationUpdate:")
        if webView.responds(to: next) {
            let presented: @convention(block) () -> Void = { MainActor.assumeIsolated { once() } }
            webView.perform(next, with: presented)
        } else {
            let config = WKSnapshotConfiguration()
            config.afterScreenUpdates = true
            config.rect = CGRect(x: 0, y: 0, width: 1, height: 1)
            webView.takeSnapshot(with: config) { _, _ in once() }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { once() }
    }

    /// How far a view is drawn along by a slide, now.
    private static func shownX(_ view: NSView) -> CGFloat {
        guard let layer = view.layer else { return 0 }
        // Held by the fingers: exactly where it was put, whether or not it has been drawn there yet.
        if let held = layer.animation(forKey: slideKey) as? CABasicAnimation, held.duration >= Tokens.Motion.hold, let x = held.toValue as? NSNumber {
            return CGFloat(x.doubleValue)
        }
        return ((layer.presentation() ?? layer).value(forKeyPath: "transform.translation.x") as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
    }

    /// `view` held `x` along, shown only in the page's column.
    private func hold(_ view: NSView, at x: CGFloat) {
        guard let layer = view.layer else { return }
        let still = CABasicAnimation(keyPath: "transform.translation.x")
        still.fromValue = x
        still.toValue = x
        still.duration = Tokens.Motion.hold
        still.fillMode = .both
        still.isRemovedOnCompletion = false
        layer.add(still, forKey: Self.slideKey)
        clip(view, moving: still)
    }

    /// Puts a sliding page in the stack: a card over the live page, as it slides over it, and under the bar above the
    /// page when that's there (#731); an empty space's wordmark under every card, which slide over it where it fades.
    private func stack(_ view: SwipePageView, empty: Bool) {
        let order = { [subviews] (view: NSView) in subviews.firstIndex(of: view) ?? Int.max }
        let under: NSView = empty ? (paneCards.filter { !$0.isHidden }.min { order($0) < order($1) } ?? card) : chromeBarShown ? topBar : sidebarContainer
        if view.superview === self, order(view) == order(under) - 1 { return }
        addSubview(view, positioned: .below, relativeTo: under)
    }

    /// `view` held at `share` of its own opacity, as `hold` holds it in place.
    private func fade(_ view: NSView, at share: CGFloat) {
        guard let layer = view.layer else { return }
        guard share < 1 else { layer.removeAnimation(forKey: Self.fadeKey); return }
        let still = CABasicAnimation(keyPath: "opacity")
        still.fromValue = Float(share) * layer.opacity
        still.toValue = Float(share) * layer.opacity
        still.duration = Tokens.Motion.hold
        still.fillMode = .both
        still.isRemovedOnCompletion = false
        layer.add(still, forKey: Self.fadeKey)
    }

    /// Fades `view` from `from` to `to` of its own opacity, on `lead`'s clock and curve when there is one, staying there.
    @discardableResult
    private func fade(_ view: NSView, from: CGFloat, to: CGFloat, like lead: CABasicAnimation?) -> TimeInterval {
        guard let layer = view.layer else { return 0 }
        let animation = CABasicAnimation(keyPath: "opacity")
        // A spring's overshoot would flash an opacity past 1: the lead's clock, on a plain ease out.
        animation.duration = (lead as? CASpringAnimation)?.settlingDuration ?? lead?.duration ?? Tokens.Motion.swipeSettle.duration
        animation.timingFunction = Tokens.Motion.easeOut
        animation.fromValue = Float(from) * layer.opacity
        animation.toValue = Float(to) * layer.opacity
        // On the lead's clock: begun when it began (a landing that set off as the fingers lifted).
        if let began = lead?.beginTime, began > 0 { animation.beginTime = began }
        animation.fillMode = .both
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: Self.fadeKey)
        return animation.duration
    }

    /// Moves `view` from `from` to `to`, on `lead`'s curve and clock when there is one, staying at `to`.
    @discardableResult
    private func move(_ view: NSView, from: CGFloat, to: CGFloat, like lead: CABasicAnimation?) -> TimeInterval {
        guard let layer = view.layer else { return 0 }
        let animation: CABasicAnimation
        if let lead, let copy = lead.copy() as? CABasicAnimation {
            animation = copy
        } else {
            animation = CABasicAnimation()
            animation.duration = Tokens.Motion.swipeSettle.duration
            animation.timingFunction = Tokens.Motion.easeOut
        }
        animation.keyPath = "transform.translation.x"
        animation.fromValue = from
        animation.toValue = to
        animation.fillMode = .both
        animation.isRemovedOnCompletion = false
        layer.add(animation, forKey: Self.slideKey)
        clip(view, moving: animation)
        let elapsed = animation.beginTime > 0 ? max(0, layer.convertTime(CACurrentMediaTime(), from: nil) - animation.beginTime) : 0
        return max(0, Tokens.Motion.looksDone(animation) - elapsed)
    }

    /// Masks `view` to the page's column, the mask moving back as `slide` moves the view, so its edge stays put.
    private func clip(_ view: NSView, moving slide: CABasicAnimation) {
        guard let layer = view.layer, let from = slide.fromValue as? NSNumber, let to = slide.toValue as? NSNumber else { return }
        // A card coming from the far edge never crosses the sidebar. Let its shadow travel with it
        // instead of cutting it off until the last frame. A widened sidebar overlaps the card itself.
        if view === swipeIncoming, !showsWidened, !sidebarContainer.isFloating,
           sidebarOnRight ? max(from.doubleValue, to.doubleValue) <= 0 : min(from.doubleValue, to.doubleValue) >= 0 {
            if layer.mask?.name == Self.slideKey { layer.mask = nil }
            return
        }
        let mask: CALayer
        if let shown = layer.mask, shown.name == Self.slideKey {
            mask = shown
        } else {
            mask = CALayer()
            mask.name = Self.slideKey
            // The page's own shape where it's cut, round as the resting card's corners, so a page going under the
            // sidebar never shows a square corner there (#649); above and below it, room for its shadow.
            for _ in 0..<3 {
                let part = CALayer()
                part.backgroundColor = NSColor.black.cgColor
                mask.addSublayer(part)
            }
            layer.mask = mask
        }
        let rect = view.convert(pageColumn, from: self)
        let look = cardLook
        let page = view.convert(NSRect(x: pageColumn.minX, y: card.frame.minY, width: pageColumn.width, height: card.frame.height), from: self)
            .offsetBy(dx: -rect.minX, dy: -rect.minY)
        Tokens.Motion.withoutAnimation {
            mask.frame = rect
            let parts = mask.sublayers ?? []
            if parts.count == 3 {
                parts[0].frame = page
                parts[0].cornerRadius = look.radius
                parts[0].cornerCurve = .continuous
                parts[1].frame = NSRect(x: 0, y: 0, width: rect.width, height: max(0, page.minY))
                parts[2].frame = NSRect(x: 0, y: page.maxY, width: rect.width, height: max(0, rect.height - page.maxY))
            }
        }
        guard let back = slide.copy() as? CABasicAnimation else { return }
        back.fromValue = -from.doubleValue
        back.toValue = -to.doubleValue
        mask.add(back, forKey: Self.slideKey)
    }

    private func unhold(_ view: NSView) {
        guard let layer = view.layer else { return }
        layer.removeAnimation(forKey: Self.fadeKey)
        // At rest the card's shadow reaches past the page's column: the column's clip goes now.
        if layer.mask?.name == Self.slideKey { layer.mask = nil }
        // A slide on its last sliver to rest runs out there: taken away now, the page would jump the sliver.
        if let slide = layer.animation(forKey: Self.slideKey), slide.beginTime > 0, slide.duration < Tokens.Motion.hold,
           ((slide as? CABasicAnimation)?.toValue as? NSNumber)?.doubleValue == 0 {
            let begin = slide.beginTime, left = min(1, begin + slide.duration - layer.convertTime(CACurrentMediaTime(), from: nil))
            if left > 0 {
                DispatchQueue.main.asyncAfter(deadline: .now() + left) { [weak self, weak view] in
                    guard let self, let view, view.layer?.animation(forKey: Self.slideKey)?.beginTime == begin else { return }
                    self.unhold(view)
                }
                return
            }
        }
        layer.removeAnimation(forKey: Self.slideKey)
        if layer.mask?.name == Self.slideKey { layer.mask = nil }
    }

    #if DEBUG
    /// The page a swipe shows coming in, while it shows: its tab (nil: the space's empty page) and where it's drawn.
    var debugSwipeIncoming: (tab: UUID?, frame: NSRect)? {
        guard !swipeIncoming.isHidden, swipeIncoming.superview != nil else { return nil }
        return (swipeIncoming.shownTab, swipeIncoming.frame.offsetBy(dx: Self.shownX(swipeIncoming), dy: 0))
    }
    /// The page a landing shows going out, while it shows: its tab (nil: the space's empty page) and where it's drawn.
    var debugSwipeLeaving: (tab: UUID?, frame: NSRect)? {
        guard !swipeLeaving.isHidden, swipeLeaving.superview != nil else { return nil }
        return (swipeLeaving.shownTab, swipeLeaving.frame.offsetBy(dx: Self.shownX(swipeLeaving), dy: 0))
    }
    var debugPagesMoving: Bool { pagesMoving }
    var debugPagesSliding: Bool { pagesSliding }
    /// The pages a swipe moves: the pictures coming and going, and the live panes.
    var debugPageLayers: [(String, CALayer)] {
        ([("incoming", swipeIncoming), ("leaving", swipeLeaving)] + paneCards.enumerated().map { ("pane \($0.offset)", $0.element) })
            .compactMap { name, view in view.layer.map { (name, $0) } }
    }
    /// When the page's landing move began, in media time, while it runs.
    var debugLandingBegan: CFTimeInterval? {
        guard let layer = swipeIncoming.layer, let slide = layer.animation(forKey: Self.slideKey), slide.beginTime > 0 else { return nil }
        return layer.convertTime(slide.beginTime, to: nil)
    }
    /// When the pages' landing (a move or a fade) began, in media time: the last of them to start, nil while none runs.
    var debugPageLandingBegan: CFTimeInterval? {
        let begins = ([swipeIncoming, swipeLeaving] + livePageViews).compactMap { view -> CFTimeInterval? in
            guard let layer = view.layer else { return nil }
            let started = [Self.slideKey, Self.fadeKey].compactMap { layer.animation(forKey: $0) }
                .filter { $0.beginTime > 0 && $0.duration < 1000 }.map { layer.convertTime($0.beginTime, to: nil) }
            return started.min()
        }
        return begins.max()
    }
    /// Where `tab`'s page is drawn, from where the page rests: its picture's while one shows it, else the live page's.
    func debugPageX(of tab: UUID) -> CGFloat? {
        for view in [swipeIncoming, swipeLeaving] where !view.isHidden && view.superview === self && view.shownTab == tab {
            return view.frame.minX - card.frame.minX + Self.shownX(view)
        }
        return nil
    }
    /// How far the live page is moved by a swipe.
    var debugPageSlide: CGFloat { Self.shownX(card) }
    /// The page column's views a swipe still holds or masks.
    var debugPageHolds: [String] {
        (paneCards + emptyViews).enumerated().compactMap { i, view in
            let layer = view.layer
            let held = layer?.animation(forKey: Self.slideKey) != nil, masked = layer?.mask?.name == Self.slideKey
            return held || masked ? "\(i >= paneCards.count ? "empty" : "pane \(i)")\(held ? " held" : "")\(masked ? " masked" : "")" : nil
        }
    }
    /// The least opacity a swipe holds any live page at, hidden ones too; 1 with none held.
    var debugLiveOpacity: Float {
        (paneCards + emptyViews).compactMap { ($0.layer?.animation(forKey: Self.fadeKey) as? CABasicAnimation)?.toValue as? Float }.min() ?? 1
    }
    #endif

    /// Desk view hides the pages while their picture flies into or out of a card, so the two never show at once.
    /// They stay in the window and keep drawing, so they're ready the moment they show again.
    var pagesHidden = false {
        didSet {
            guard oldValue != pagesHidden else { return }
            Tokens.Motion.withoutAnimation {
                card.alphaValue = pagesHidden ? 0 : 1
                extraCards.forEach { $0.alphaValue = pagesHidden ? 0 : 1 }
            }
            refreshGlassOcclusion()
        }
    }
    /// The second page in split view.
    let secondCard = PageCardView()
    /// A tile group's third and fourth pages (#160).
    let thirdCard = PageCardView()
    let fourthCard = PageCardView()
    /// Every pane's card, in the group's order: the first is `card`.
    var paneCards: [PageCardView] { [card, secondCard, thirdCard, fourthCard] }
    /// The cards beside the first, there only in split view.
    private var extraCards: [PageCardView] { [secondCard, thirdCard, fourthCard] }
    /// The strips between panes you drag to resize them (#316): one per segment of the line between the columns or
    /// between the rows, keyed by the panes they divide, and the squares where a line each way meet (#309).
    private var dividerHandles: [DividerKey: ResizeHandle] = [:]
    private var cornerHandles: [CornerKey: ResizeHandle] = [:]
    /// The segment or corner being dragged: the handle keeps to it as the shape moves under the pointer.
    private var draggedSegment: TileShape.Segment?
    private var draggedCorner: TileShape.Corner?
    /// From where the dragged corner's lines meet to where the press landed, so the corner never jumps to the pointer.
    private var cornerGrab: CGSize = .zero
    /// Whether the grid's line between the columns was parted when this drag began: until it is, a plain drag moves
    /// whole lines as it always did, and Shift moves one segment (#316).
    private var dragStartedParted = false
    /// The group as the drag began: which of its lines were parted then decides what the drag moves (#316).
    private var dragStart: TileShape?

    private struct DividerKey: Hashable {
        var axis: TileShape.Segment.Axis
        var first: Int
        var second: Int
        init(_ segment: TileShape.Segment) {
            axis = segment.axis
            first = segment.first
            second = segment.second
        }
    }

    private struct CornerKey: Hashable {
        var rows: [Int]
        var columns: [Int]
        init(_ corner: TileShape.Corner) {
            rows = corner.rows
            columns = corner.columns
        }
    }
    /// How the panes share the page area, a split's two or a tile group's three or four; nil with one page.
    private(set) var tiles: TileShape? { didSet { if tiles != oldValue { needsLayout = true } } }
    /// Share of the page area the left (or top) pane takes; nil when not split. Set alone, it makes a split of two.
    var splitRatio: CGFloat? {
        get { tiles.map { $0.isStacked ? $0.row : $0.column } }
        set {
            guard let newValue else { tiles = nil; return }
            var shape = tiles ?? TileShape(regions: [.left, .right])
            if shape.isStacked { shape.row = newValue } else { shape.column = newValue }
            tiles = shape
        }
    }
    /// A split of two stacked; set, it turns a split of two the other way at the same share.
    var splitVertical: Bool {
        get { tiles?.isStacked ?? false }
        set {
            guard let ratio = splitRatio, tiles?.regions.count == 2, newValue != splitVertical else { return }
            tiles = TileShape.pair(ratio: ratio, vertical: newValue)
        }
    }

    /// The pane New Split View opened, with no page and so no strip yet (#1055).
    var emptyPane: Int? { didSet { if emptyPane != oldValue { needsLayout = true } } }

    /// Lays the panes out as `shape` (nil: one page). Panes that stay slide to their new places, new ones fade in
    /// beside, and ones that go stay where they are and fade while the rest grow over their place.
    /// `barsOut`: how far out Autohide has each pane's bar, for a layout put back; none given, every bar is there.
    func setTiles(_ shape: TileShape?, animated: Bool, barsOut: [CGFloat] = []) {
        guard shape != tiles else { return }
        let before = tiles?.regions.count ?? 1, after = shape?.regions.count ?? 1
        let old = paneCards.map(\.frame)
        tiles = shape
        let fading = !leavingCards.isEmpty
        // One that was on its way out and is back stays.
        paneCards.prefix(after).forEach { leavingCards.remove(ObjectIdentifier($0)) }
        // A new group starts with every bar there.
        barOffset = after == 1 ? barsOut.first ?? 0 : 0
        barBounce = 0
        paneBarOffsets = after > 1 && barsOut.count == after ? barsOut : Array(repeating: 0, count: after)
        // Like the sidebar, a split moves the window's layout: it animates from the keyboard too.
        // Under a space swipe's picture the panes take their places at once: one still on its way to its half would
        // show through the seam between the picture's panes.
        guard animated, !Tokens.Motion.reduceMotion, window != nil, !pagesMoving else {
            needsLayout = true
            // Nothing fades here: one still going is gone, one that's back is whole.
            if fading {
                leavingCards = []
                paneCards.forEach { $0.alphaValue = pagesHidden ? 0 : 1 }
            }
            // In place now, the new panes showing, for the landing to carry them with the picture.
            if pagesMoving { layoutSubtreeIfNeeded() }
            return
        }
        placeStrips(animated: true)
        let cards = paneCards
        let leaving = after < before ? Array(cards[after..<before]) : []
        leavingCards.formUnion(leaving.map(ObjectIdentifier.init))
        layoutSubtreeIfNeeded()
        // One enlarged over the rest stays so while the lines under it move.
        let frames = tileFrames.indices.map { $0 == zoomedPane ? zoomFrame : cardViewFrame(tileFrames[$0], at: $0) }
        for i in 0..<min(before, after) { cards[i].frame = old[i] }
        for i in before..<max(before, after) {
            let target = frames[i], region = shape?.regions[i]
            cards[i].alphaValue = 0
            // From a little way off on its own side.
            let dx: CGFloat = region.map { $0.columns == 1...1 ? Tokens.Space.x6 : $0.columns == 0...0 ? -Tokens.Space.x6 : 0 } ?? 0
            let dy: CGFloat = region.map { $0.rows == 1...1 ? Tokens.Space.x6 : $0.rows == 0...0 ? -Tokens.Space.x6 : 0 } ?? 0
            cards[i].frame = target.offsetBy(dx: dx == 0 && dy == 0 ? Tokens.Space.x6 : dx, dy: dy)
        }
        for (i, card) in leaving.enumerated() { card.frame = old[after + i] }
        // At the standard pace, like the sidebar: a split is a change of layout you watch, not a show.
        Tokens.Motion.animate(Tokens.Motion.snappy, evenFromKeyboard: true, moves: true, {
            for i in 0..<after {
                cards[i].animator().frame = frames[i]
                if i >= before { cards[i].animator().alphaValue = self.pagesHidden ? 0 : 1 }
            }
            leaving.forEach { $0.animator().alphaValue = 0 }
        }, completion: {
            let count = self.tiles?.regions.count ?? 1
            for (i, card) in leaving.enumerated() where after + i >= count {
                self.leavingCards.remove(ObjectIdentifier(card))
                card.alphaValue = self.pagesHidden ? 0 : 1
            }
            self.needsLayout = true
        })
    }
    /// While closed panes fade, layout leaves them showing where they were.
    private var leavingCards: Set<ObjectIdentifier> = []

    // MARK: Zoom (#160)

    /// The pane enlarged over the others for a moment (its index in the group), nil for none. Nothing in the layout
    /// changes: the others stay where they are, live, under a firm dimming, and the pane goes back to its place.
    private(set) var zoomedPane: Int?
    /// Over the other panes, under the enlarged one, dimmed; a click on it puts the pane back.
    let zoomScrim = ScrimView()

    /// The enlarged pane's frame: the page area inset, so it reads as a layer over the page.
    var zoomFrame: NSRect {
        let area = cardFrame
        let dx = max(Tokens.Space.x8, Tokens.Space.snap(area.width * Tokens.Metric.zoomInsetRatio))
        let dy = max(Tokens.Space.x6, Tokens.Space.snap(area.height * Tokens.Metric.zoomInsetRatio * 0.6))
        return area.insetBy(dx: dx, dy: dy)
    }

    /// Whether `page` is in a pane under the one enlarged over it.
    func isUnderZoom(_ page: NSView) -> Bool {
        guard let zoomedPane else { return false }
        return paneCards.indices.contains { $0 != zoomedPane && page.isDescendant(of: paneCards[$0]) }
    }

    /// Enlarges the pane at `index` over the rest (nil: puts it back), growing out of its place and settling back
    /// into it; with Reduce Motion, a crossfade.
    func setZoomedPane(_ index: Int?, animated: Bool) {
        let index = index.flatMap { paneCards.indices.contains($0) && tiles != nil ? $0 : nil }
        guard index != zoomedPane else { return }
        let old = zoomedPane
        zoomedPane = index
        SharedQuestion.pageMoved()
        let cards = paneCards
        if let index {
            if zoomScrim.superview !== self { addSubview(zoomScrim) }
            zoomScrim.color = Tokens.Color.zoomScrim
            zoomScrim.frame = cardFrame
            orderForZoom(cards[index])
            zoomScrim.show(evenFromKeyboard: true, animated: animated)
        } else if zoomScrim.superview != nil {
            if animated { zoomScrim.hide(evenFromKeyboard: true) } else { zoomScrim.removeFromSuperview() }
        }
        let frames = tileFrames
        // The pane that leaves the zoom goes back to its place; the one that comes in grows out of it.
        let moving = [old, index].compactMap { $0 }.filter { cards.indices.contains($0) && frames.indices.contains($0) }
        let target = { (i: Int) -> NSRect in i == index ? self.zoomFrame : self.cardViewFrame(frames[i], at: i) }
        // Framed under the bar, the pane coming in takes its strip from the bar onto its card's top as it leaves the
        // bar's row, which its card's top was: the two go as one. Going back, the strip goes up again once it's there.
        if let index, splitJoinsBar, cards.indices.contains(index) {
            placeStrips(animated: false)
            cards[index].band = 0
        }
        guard animated, window != nil else {
            moving.forEach { cards[$0].frame = target($0) }
            needsLayout = true
            return
        }
        if Tokens.Motion.reduceMotion {
            for i in moving {
                cards[i].alphaValue = 0
                cards[i].frame = target(i)
            }
            Tokens.Motion.animate(Tokens.Motion.crossfading, evenFromKeyboard: true) { moving.forEach { cards[$0].animator().alphaValue = 1 } }
            needsLayout = true
            return
        }
        Tokens.Motion.animate(Tokens.Motion.snappy, evenFromKeyboard: true, moves: true, {
            moving.forEach { cards[$0].animator().frame = target($0) }
        }, completion: { self.needsLayout = true })
    }

    /// The scrim and then the enlarged pane just above the panes, under everything else (the sidebar floating in, the
    /// bar, what floats over the page), without taking any page out of the window to do it.
    private func orderForZoom(_ zoomed: PageCardView) {
        let original = subviews
        guard let last = original.lastIndex(where: { view in paneCards.contains { $0 === view } }) else { return }
        var ranks: [ObjectIdentifier: Double] = [:]
        for (i, view) in original.enumerated() { ranks[ObjectIdentifier(view)] = Double(i) }
        ranks[ObjectIdentifier(zoomScrim)] = Double(last) + 0.5
        ranks[ObjectIdentifier(zoomed)] = Double(last) + 0.7
        let box = Unmanaged.passRetained(RankBox(ranks))
        defer { box.release() }
        sortSubviews({ a, b, context in
            guard let context else { return .orderedSame }
            let ranks = Unmanaged<RankBox>.fromOpaque(context).takeUnretainedValue().ranks
            let x = ranks[ObjectIdentifier(a)] ?? 0, y = ranks[ObjectIdentifier(b)] ?? 0
            return x < y ? .orderedAscending : x > y ? .orderedDescending : .orderedSame
        }, context: box.toOpaque())
    }

    private final class RankBox {
        let ranks: [ObjectIdentifier: Double]
        init(_ ranks: [ObjectIdentifier: Double]) { self.ranks = ranks }
    }
    /// The panes' lines moved: the new shape, and whether the drag is done.
    var onTilesChange: ((TileShape, Bool) -> Void)?
    /// Back, forward, reload and the address above the page, when they're there (`addressBarPlace`).
    let topBar = TopBarView()
    /// The Bookmarks Bar's row over the page (#630), on the frame, under the bar above the page when that's there.
    let bookmarksBar = BookmarksBarView()
    /// Bookmarks › Show Bookmarks Bar.
    var showsBookmarksBar = false {
        didSet {
            guard oldValue != showsBookmarksBar else { return }
            if showsTopBar, tiles == nil { reconcileAutohide() }
            refreshBookmarksBar()
        }
    }
    /// Shown, except while a page takes The Whole Screen.
    var bookmarksBarShown: Bool { showsBookmarksBar && !isImmersive }

    private func refreshBookmarksBar() {
        bookmarksBar.isHidden = !bookmarksBarShown
        refreshBarPaint()
        needsLayout = true
        refreshGlassFrame()
        refreshGlassOcclusion()
    }
    /// The bar holds the address and its buttons (the setting), rather than being there for a page's tools alone,
    /// with the address in the sidebar. What follows the address up there (the sidebar's rows) follows this.
    var barHoldsAddress = false { didSet { if barHoldsAddress != oldValue { needsLayout = true } } }
    /// Autohide (#359): the bar may put itself away while the person reads down a page.
    var autohidesBar = false {
        didSet {
            guard autohidesBar != oldValue else { return }
            if !autohidesBar { setBarOffset(0, animated: false); barBounce = 0 }
        }
    }
    /// How far Autohide has moved the bar up with the page: 0 there, `maxBarOffset` away (#359).
    private(set) var barOffset: CGFloat = 0
    /// The travel `barOffset` was last laid out in, so a fully hidden bar can follow a new travel.
    private var lastBarTravel: CGFloat?
    /// The same for each pane's own bar in a split.
    private var lastPaneTravels: [CGFloat] = []
    /// How far below its place the bar is, going down with a page pulled past its top (#1059). Only it and the
    /// Bookmarks Bar move: the page's own pull is what it goes with.
    var barBounce: CGFloat = 0 {
        didSet {
            guard barBounce != oldValue else { return }
            card.bandPull = barBounce
            placeTopBar()
            if bookmarksBarShown { placeBookmarksBar() }
        }
    }
    /// In a split, each pane's own offset, in the panes' order.
    private(set) var paneBarOffsets: [CGFloat] = []
    var autohidePaneCount: Int { max(1, tiles?.regions.count ?? 1) }
    /// How much further than the bar the Bookmarks Bar's row travels when it is under the bar (#1100).
    private var bookmarksRowTravel: CGFloat {
        guard bookmarksBarShown, showsTopBar else { return 0 }
        return BookmarksBarView.chipHeight
    }
    /// The bar's whole travel: until its bottom edge leaves the window's top, and the Bookmarks Bar's row with it (#1100).
    var maxBarOffset: CGFloat { showsTopBar ? topBarFrame.maxY + bookmarksRowTravel : 0 }
    /// Autohide has the bar fully away; in a split, every pane's.
    var barPutAway: Bool {
        guard showsTopBar else { return false }
        if tiles != nil {
            if bookmarksBarShown && !cardsForBar.isEmpty { return false }
            return (0..<autohidePaneCount).allSatisfy { autohideOffset(at: $0) >= autohideTravel(at: $0) - 0.5 }
        }
        return maxBarOffset > 0 && barOffset >= maxBarOffset - 0.5
    }
    /// The top of the bar as it is drawn now: its usual top less how far it has travelled out.
    var barTop: CGFloat { topBarFrame.minY - barOffset + barBounce }
    /// The bar is on screen: there, even if Autohide has begun to take it out.
    var barOnScreen: Bool { chromeBarShown && !barPutAway }
    var showsTopBar = false {
        didSet {
            guard oldValue != showsTopBar else { return }
            if !showsTopBar { barOffset = 0 }
            topBar.isHidden = !chromeBarShown
            needsLayout = true
            refreshGlassFrame()
            refreshGlassOcclusion()
            refreshGrabber()
        }
    }
    /// The Whole Screen (#462): a page fills the window and the chrome gets out of its way. The bar is laid out but
    /// hidden until the keyboard needs it; the sidebar tucks away but its edge still brings it out.
    var isImmersive = false {
        didSet {
            guard oldValue != isImmersive else { return }
            // The widened column's cut goes with it: the page is whole under The Whole Screen and after (#1010).
            if isImmersive { sidebarRevealed = false; settleSlide() }
            // The Whole Screen's reveal owns the bar: none of Autohide's offset comes along.
            if isImmersive { setBarOffset(0, animated: false) }
            topBarRevealed = false
            topBar.isHidden = !chromeBarShown
            bookmarksBar.isHidden = !bookmarksBarShown
            refreshBarPaint()
            needsLayout = true
            refreshGlassFrame()
            refreshGlassOcclusion()
            refreshGrabber()
            refreshSidebarIconPrefetch()
        }
    }
    /// True while the bar is down over the page in The Whole Screen: an overlay, so the page doesn't move for it.
    private(set) var topBarRevealed = false {
        didSet {
            guard oldValue != topBarRevealed else { return }
            topBar.isHidden = !chromeBarShown
            needsLayout = true
            refreshGlassFrame()
            refreshGlassOcclusion()
            if topBarRevealed { slideTopBarDown() }
        }
    }
    /// Keeps the bar down while something hangs from it or has the keyboard (a panel, the address).
    var keepsTopBar: (() -> Bool)?
    /// Runtime-only shared collapse state (#1094): the same in every window, never saved, synced or backed up.
    static let topBarCollapsedChanged = Notification.Name("TopBarCollapsedChanged")
    private static var collapsedTopBar = false
    static var topBarCollapsed: Bool {
        get { collapsedTopBar }
        set {
            guard newValue != collapsedTopBar else { return }
            collapsedTopBar = newValue
            NotificationCenter.default.post(name: topBarCollapsedChanged, object: nil)
        }
    }
    /// This window is showing its collapsed bar during a pull-out drag (#1094).
    var isRevealingCollapsedTopBar = false
    /// The bar above the page is collapsed in this window, unless full screen or showing a pull-out preview.
    var isTopBarCollapsed: Bool {
        BrowserRootView.topBarCollapsed && BrowserRootView.addressBarPlace != .off && !isImmersive && !isInFullScreen && !isRevealingCollapsedTopBar
    }
    /// The top-edge peek is offered only where the bar above the page is collapsed and in use (#1095).
    var canShowTopBarPeek: Bool { isTopBarCollapsed }
    /// The bar can be collapsed from a drag here (#1094).
    var canCollapseTopBar: Bool {
        BrowserRootView.addressBarPlace != .off && !isImmersive && !isInFullScreen && topBar.holdsAddress && !isTopBarCollapsed
    }
    /// A grip drag in progress: the height it began at and the pointer's starting y, in the root's terms.
    private var topBarDrag: (height: CGFloat, y: CGFloat, fromCollapsed: Bool)?
    /// How far past Full the pointer must pull, with the bookmarks bar hidden, to offer and show the bar (#1093).
    static let bookmarksPullThreshold: CGFloat = Tokens.Space.x2
    private var topBarSettleLink: CADisplayLink?
    private var topBarSettleFrom: CGFloat = 0
    private var topBarSettleTo: CGFloat = 0
    private var topBarSettleStart: TimeInterval?
    private var topBarSettleSize: TopBarSize?

    /// Brings The Whole Screen's bar down for the keyboard (⌘L, ⌘T); it goes once nothing keeps it.
    func bringTopBarDown() {
        if isImmersive { topBarRevealed = true }
    }

    /// Puts the bar away again, as leaving the window does while it's down in full screen.
    func hideTopBar() {
        if keepsTopBar?() != true { topBarRevealed = false }
    }

    /// The bar comes down from above the window's top; with Reduce Motion it fades in where it is.
    private func slideTopBarDown() {
        guard let layer = topBar.layer else { return }
        let reduce = Tokens.Motion.reduceMotion
        let animation = Tokens.Motion.easeAnimation(keyPath: reduce ? "opacity" : "transform.translation.y", duration: Tokens.Motion.Role.present.duration())
        animation.fromValue = reduce ? 0 : -topBarFrame.maxY
        animation.toValue = reduce ? 1 : 0
        animation.fillMode = .backwards
        layer.add(animation, forKey: "reveal")
    }

    /// The sidebar as the window shows it: hidden in The Whole Screen's full screen.
    var chromeSidebarShown: Bool { sidebarVisible && !isImmersive }
    /// The bar as the window shows it: in The Whole Screen only while the keyboard brought it down.
    var chromeBarShown: Bool { isImmersive ? topBarRevealed : showsTopBar }
    /// The bar is laid out in full screen even while hidden, ready to come down.
    private var laysOutBar: Bool { showsTopBar || isImmersive }
    /// Highlights where a dragged tab would open beside the current page.
    let splitDropHint = SplitDropHint()
    /// The band over the sidebar's edge, on the card's inner edge while the sidebar is out over the page (#431).
    let resizeHandle = ResizeHandle()
    /// The strips and squares between the panes (#316, #309), under the page's own surfaces (a question, the command
    /// bar) and the bar above it.
    private let tileHandles = PassthroughView()
    /// The middle, shown while a divider comes near it: letting go snaps the line there (#316).
    private let snapGuideColumn = TileSnapGuide()
    private let snapGuideRow = TileSnapGuide()
    /// Glow on the sidebar edge while a question waits that this window can't show.
    private let attentionEdge = AttentionEdge()
    /// The sidebar toggle in the title bar while the sidebar is hidden and touch is in use (`TouchSidebarGrabber`).
    let grabber = SidebarGrabber()
    private var attentionToken: SignalToken?
    /// Floating surfaces (command bar, previews) live here, above everything.
    let overlay = PassthroughView()
    /// The small top-edge peek offered while the bar above the page is collapsed (#1095).
    let topBarPeek = TopBarPeekView()
    /// The peek's VoiceOver button while the visual peek waits for the pointer (#1095).
    private lazy var topBarPeekElement: TopBarPeekElement = {
        let element = TopBarPeekElement()
        element.setAccessibilityParent(self)
        element.setAccessibilityRole(.button)
        let label = TopBarPeek.label
        element.setAccessibilityLabel(label)
        element.setAccessibilityHelp(label)
        element.place = { [weak self] in
            guard let self, let window = self.window else { return .zero }
            return window.convertToScreen(self.topBarPeek.convert(self.topBarPeek.bounds, to: nil))
        }
        element.press = { [weak self] in self?.restoreCollapsedTopBar() }
        return element
    }()
    private var peekPointer: NSPoint?
    private var peekActiveToken: NSObjectProtocol?
    /// An extension's side panel, docked right of the page while open.
    let sidePanel = ExtensionSidePanelView()
    private(set) var showsSidePanel = false
    /// While the page glides back over the room a side panel had.
    private var sidePanelCloses = false

    /// The panel is in its place, or gone, at once; the page glides to make room for it or take it back.
    func setSidePanelShown(_ shown: Bool) {
        let changes = shown != showsSidePanel
        showsSidePanel = shown
        sidePanel.isHidden = !shown
        if shown {
            placeSidePanel()
            sidePanel.layoutSubtreeIfNeeded()
        }
        guard changes else { return }
        sidePanelCloses = !shown
        needsLayout = true
        Tokens.Motion.animate(Tokens.Motion.snappy, evenFromKeyboard: true, moves: true, { self.layoutSubtreeIfNeeded() }, completion: { [weak self] in
            guard let self, self.sidePanelCloses, !self.showsSidePanel else { return }
            self.sidePanelCloses = false
            self.refreshGlassFrame()
        })
    }

    /// The sidebar docked along the window's edge, whole or folded to its column of icons (#737).
    var sidebarVisible = true
    /// Its form while shown, kept while it's hidden so ⌃S brings it back as it was: the column of icons, or whole.
    private(set) var foldsToIcons = BrowserRootView.storedSidebarFolded
    /// What the sidebar comes back as when ⌃S shows it again.
    var showsFolded: Bool { foldsToIcons }

    /// The sidebar's three states (#737): its whole width, its column of icons, or hidden.
    enum SidebarForm: Int, CaseIterable {
        case full, folded, hidden

        /// Its name in View › Sidebar and the sidebar button's menu, in this order (#1010).
        var title: String {
            switch self {
            case .full: String(localized: "sidebar.form.open", defaultValue: "Open", comment: "Sidebar form in View › Sidebar and the sidebar button's menu: the whole sidebar docked beside the page.")
            case .folded: String(localized: "sidebar.form.folded", defaultValue: "Folded", comment: "Sidebar form in View › Sidebar and the sidebar button's menu: the sidebar folded to a column of icons.")
            case .hidden: String(localized: "sidebar.form.hidden", defaultValue: "Hidden", comment: "Sidebar form in View › Sidebar and the sidebar button's menu: no sidebar docked; the window's edge brings it out.")
            }
        }
    }
    var sidebarForm: SidebarForm { !sidebarVisible ? .hidden : foldsToIcons ? .folded : .full }
    /// The shared style of this window's sidebar; hidden is its visibility state, not a style (#707).
    var sidebarStyle: SidebarStyle { foldsToIcons ? .compact : .full }
    /// Shown whole or folded: what ⌃S hides.
    var isSidebarShown: Bool { sidebarVisible }

    /// Folded to the column of icons, docked along the window's edge: the sidebar shown, narrow.
    var isFolded: Bool { sidebarVisible && foldsToIcons && !isImmersive }
    /// The whole sidebar docked: what holds the address, the space's name, the dock and the update card.
    var showsWholeSidebar: Bool { chromeSidebarShown && !foldsToIcons }
    /// The column slides out of sight or in as it hides or shows: it keeps its frame and looks until it's done.
    /// Until when; past it the column is where it was going, should the slide's end never come.
    private var columnSlideEnds: Date?
    var columnSlides: Bool { columnSlideEnds.map { $0 > Date() } ?? false }
    /// The column shows: folded, or sliding in or out.
    private var showsColumn: Bool { (isFolded || columnSlides) && !isImmersive }
    /// The docked sidebar's width as the window shows it: the column's while folded.
    var dockedWidth: CGFloat { isFolded ? columnWidth : sidebarWidth }
    static var foldedWidth: CGFloat { Tokens.Sidebar.foldedWidth }
    /// Zero keeps the icon column sized to the current text size. The expanded width is independent.
    static let compactWidthKey = "SidebarCompactWidth"
    private(set) var compactWidth = CGFloat(BrowserRootView.defaults.double(forKey: BrowserRootView.compactWidthKey))
    var columnWidth: CGFloat {
        (Tokens.Sidebar.compactMinWidth..<Tokens.Metric.sidebarMinWidth).contains(compactWidth) ? compactWidth : Self.foldedWidth
    }

    func restoreCompactWidth(_ width: CGFloat) {
        compactWidth = width
    }
    /// The sidebar's width, kept across windows and launches: dragging its edge sets it, double-clicking that edge
    /// puts it back to the default (#431).
    var preferredSidebarWidth: CGFloat = BrowserRootView.storedSidebarWidth
    /// The width it shows at: narrower in a window too narrow to leave the page its room, the chosen one again
    /// once the window is wide enough. Setting it sets the chosen width.
    var sidebarWidth: CGFloat {
        get { min(preferredSidebarWidth, Self.widestSidebar(in: bounds.width)) }
        set { preferredSidebarWidth = newValue }
    }

    /// The widest the sidebar gets in a window this wide, leaving the page `Tokens.Metric.pageMinWidth`.
    static func widestSidebar(in windowWidth: CGFloat) -> CGFloat {
        guard windowWidth > 0 else { return Tokens.Metric.sidebarMaxWidth }
        return min(Tokens.Metric.sidebarMaxWidth, max(Tokens.Metric.sidebarMinWidth, windowWidth - Tokens.Metric.pageMinWidth))
    }

    static let sidebarWidthKey = "SidebarWidth"
    /// What keeps it, so a test can swap in its own suite instead of the dev app's defaults.
    static var defaults: UserDefaults = .standard

    static let sidebarFoldedKey = SidebarStyle.defaultsKey
    /// Whether a new window's sidebar is folded, as the last drag left one; each window keeps its own after.
    private static var storedSidebarFolded: Bool { SidebarStyle.stored(in: defaults) == .compact }

    private static var storedSidebarWidth: CGFloat {
        let stored = defaults.double(forKey: sidebarWidthKey)
        return stored > 0 ? min(max(CGFloat(stored), Tokens.Metric.sidebarMinWidth), Tokens.Metric.sidebarMaxWidth) : Tokens.Metric.sidebarWidth
    }

    private func saveSidebarWidth() {
        Self.defaults.set(Double(compactWidth), forKey: Self.compactWidthKey)
        Self.defaults.set(Double(preferredSidebarWidth), forKey: Self.sidebarWidthKey)
        // Unset, the closed form reads the last drag's: settled before a drag changes that (#1028).
        if !SidebarClosedForm.isStored(in: Self.defaults) { SidebarClosedForm.stored(in: Self.defaults).store(in: Self.defaults) }
        if isSidebarShown { (showsFolded ? SidebarStyle.compact : .full).store(in: Self.defaults) }
    }
    /// Out over the page. The watch on the pointer runs exactly while it is.
    private(set) var sidebarRevealed = false { didSet { if sidebarRevealed != oldValue { watchPointer(sidebarRevealed) } } }
    var onLayoutChange: (() -> Void)?
    /// Called when the sidebar starts a slide, with how long it lasts (0 = no animation) and its curve, so what rides
    /// along moves in step.
    var onSlide: ((TimeInterval, CAMediaTimingFunction) -> Void)?
    var onSidebarWidthChange: ((CGFloat) -> Void)?
    /// The width when a drag on the sidebar's edge began, kept if the drag closes it.
    private var compactWidthBeforeDrag: CGFloat = 0
    private var widthBeforeDrag: CGFloat = Tokens.Metric.sidebarMinWidth
    /// The form when it began: one it ends closed in becomes the closed form, not one it only passed.
    private var formBeforeDrag: SidebarForm?
    /// Through the whole drag, closed or not, so it can be dragged back out.
    private var isDraggingSidebarEdge = false

    /// Let go of the sidebar's edge, or found let go of (`followPointer`).
    private func endEdgeDrag() {
        isDraggingSidebarEdge = false
        if let formBeforeDrag, sidebarForm != .full, sidebarForm != formBeforeDrag { Self.closedForm = sidebarForm }
        formBeforeDrag = nil
        saveSidebarWidth()
        needsLayout = true
        onSidebarWidthChange?(sidebarWidth)
    }

    private var trackingArea: NSTrackingArea?
    private var borderlessToken: NSObjectProtocol?
    private var shortFloatingToken: NSObjectProtocol?
    private var sidebarSizeToken: NSObjectProtocol?
    private var topBarSizeToken: NSObjectProtocol?
    /// Testing: keeps the floating sidebar open.
    var holdReveal = false
    /// Also keeps it open: a panel that came out of it (the site panel, downloads, the space editor) is still showing.
    var keepsRevealed: (() -> Bool)?

    /// What keeps the sidebar out over the page wherever the pointer is.
    enum SidebarHold: String { case testing, panel, menu, appMenu, address, carry, keyboard, iconPicker, nameTyped, finger, button }

    /// What keeps it out now, each asked of what is really there at every look, so an end that never came holds
    /// nothing (#1028).
    private var sidebarHold: SidebarHold? {
        if let own = ownHold { return own }
        // The column is never out by a finger: only the hidden sidebar is.
        if isTouchHeld, !isFolded { return .finger }
        return isMouseButtonDown ? .button : nil
    }

    /// What came out of the sidebar and still shows, or is at work in it.
    private var ownHold: SidebarHold? {
        func isInSidebar(_ view: NSView?) -> Bool { view?.isDescendant(of: sidebarContainer) == true }
        if holdReveal { return .testing }
        if keepsRevealed?() == true { return .panel }
        if isInSidebar(MenuPanel.current?.anchor) { return .menu }
        if sidebarMenu != nil { return .appMenu }
        // The address in the widened column being edited where it is (#1010).
        if isFolded, isInSidebar(editingAnchor?()) { return .address }
        // A row or tile carried from it, out over the page too (#1010).
        if sidebarContainer.sidebar.isCarrying { return .carry }
        // Brought out by the keyboard: while the focus is in it (#1010).
        if revealedByKeyboard, isInSidebar(window?.firstResponder as? NSView) { return .keyboard }
        if isInSidebar(IconPickerPanel.current?.row) { return .iconPicker }
        if let editor = window?.firstResponder as? NSTextView, editor.isFieldEditor, isInSidebar(editor.delegate as? NSView) { return .nameTyped }
        return nil
    }
    private var isHeld: Bool { ownHold != nil }
    private var loggedHold: SidebarHold?

    /// The address the command bar is open over, if any (set by the window).
    var editingAnchor: (() -> NSView?)?
    /// An AppKit menu opened from the floating sidebar, while it tracks.
    private weak var sidebarMenu: NSMenu?
    private var menuTrackingTokens: [NSObjectProtocol] = []
    /// The other way round: something floats over the window where the sidebar would slide in (the command bar, a
    /// panel opened from the bar above the page), so the pointer at the edge leaves the sidebar hidden rather than
    /// sliding it in under that. Asking for it outright (`reveal`) still brings it out.
    var blocksEdgeReveal: (() -> Bool)?

    init(sidebar: SidebarView) {
        sidebarContainer = SidebarContainer(sidebar: sidebar)
        super.init(color: SpaceColor.sky.background)
        sidebarContainer.shownTo = { [weak self] in
            guard let self, self.columnState == .tucking, self.sidebarContainer.layer?.mask?.name == Self.cutKey else { return nil }
            return (self.shownEdge(else: self.columnEdge), self.sidebarOnRight)
        }
        addSubview(card)
        sidePanel.isHidden = true
        addSubview(sidePanel)
        emptyHint.alphaValue = 0
        addSubview(emptyHint)
        addSubview(emptySearch)
        emptyBackdrop.alphaValue = 0
        card.setBackdrop(emptyBackdrop)
        emptyBackdrop.onPictureChange = { [weak self] shown in
            self?.emptyHint.onPicture = shown
            self?.emptySearch.onPicture = shown
        }
        for extra in extraCards {
            extra.isHidden = true
            addSubview(extra)
        }
        addSubview(tileHandles)
        for guide in [snapGuideColumn, snapGuideRow] {
            guide.isHidden = true
            guide.layer?.cornerRadius = 1.5
            guide.layer?.shadowColor = NSColor.black.cgColor
            guide.layer?.shadowOpacity = 0.3
            guide.layer?.shadowRadius = 3
            guide.layer?.shadowOffset = .zero
            tileHandles.addSubview(guide)
        }
        bookmarksBar.isHidden = true
        addSubview(bookmarksBar)
        topBar.isHidden = true
        addSubview(topBar)
        attentionEdge.isHidden = true
        attentionEdge.onClick = { [weak self] in
            guard let self else { return }
            // In full screen the sidebar is out of the layout: its edge brings it out.
            if self.isImmersive { self.reveal(true) } else { self.setSidebarVisible(true, animated: true) }
            // Select the tab the question is for so its banner shows.
            if let waiting = self.waitingTabs.first,
               let tabs = (self.window?.windowController as? BrowserWindowController)?.tabManager {
                tabs.select(waiting)
            }
        }
        addSubview(attentionEdge)
        grabber.isHidden = true
        grabber.alphaValue = 0
        grabber.onOpen = { [weak self] event in
            self?.openFromGrabber()
            (self?.window as? BrowserWindow)?.spendFingerClick(event)
        }
        for pane in paneCards {
            pane.header.sidebarButton.onClick = { [weak self] event in
                self?.openFromGrabber()
                (self?.window as? BrowserWindow)?.spendFingerClick(event)
            }
        }
        addSubview(grabber)
        addSubview(widenedLine)
        addSubview(sidebarContainer)
        // Over the sidebar, so the part of its edge's band inside the sidebar takes the pointer too (#362).
        addSubview(resizeHandle)
        // Up in the title bar's band too (the folded column's stacked lights, #737): a press on the edge drags the edge,
        // not the window, which the window server would otherwise start moving before Zigzag sees the press.
        let edgeGuard = TitleBandGuard(frame: resizeHandle.bounds)
        edgeGuard.autoresizingMask = [.width, .height]
        resizeHandle.addSubview(edgeGuard)
        addSubview(splitDropHint)
        addSubview(overlay)
        topBarPeek.isHidden = true
        if let first = overlay.subviews.first {
            overlay.addSubview(topBarPeek, positioned: .below, relativeTo: first)
        } else {
            overlay.addSubview(topBarPeek)
        }
        topBarPeek.onBegin = { [weak self] point in
            guard let self else { return }
            self.hideTopBarPeek()
            self.beginCollapsedTopBarResize(at: self.convert(point, from: nil))
        }
        topBarPeek.onDrag = { [weak self] point in
            guard let self else { return }
            self.resizeTopBar(to: self.convert(point, from: nil))
        }
        topBarPeek.onEnd = { [weak self] point in
            guard let self else { return }
            self.endTopBarResize(at: self.convert(point, from: nil))
        }
        topBarPeek.onClick = { [weak self] _ in self?.restoreCollapsedTopBar() }
        peekActiveToken = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.hideTopBarPeek() }
        }
        borderlessToken = NotificationCenter.default.addObserver(forName: Self.borderlessChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                // Laid out at once; only the page cards travel to their new frames, as when the sidebar slides.
                let cards = self.paneCards.filter { !$0.isHidden }
                let before = cards.map(\.frame)
                self.needsLayout = true
                self.layoutSubtreeIfNeeded()
                let after = cards.map(\.frame)
                Tokens.Motion.withoutAnimation { for (card, frame) in zip(cards, before) { card.frame = frame } }
                Tokens.Motion.animate(Tokens.Motion.gentle, moves: true) {
                    for (card, frame) in zip(cards, after) { card.animator().frame = frame }
                }
            }
        }
        shortFloatingToken = NotificationCenter.default.addObserver(forName: Self.shortFloatingChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.needsLayout = true }
        }
        // Settings › Sidebar › Sidebar size: folded, the column takes its new width and the page starts there.
        sidebarSizeToken = NotificationCenter.default.addObserver(forName: Tokens.Sidebar.sizeChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.needsLayout = true }
        }
        // Settings › Appearance › Top bar size: the bar, the page, the sidebar's top row and the bookmarks row follow.
        topBarSizeToken = NotificationCenter.default.addObserver(forName: TopBarView.sizeChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                // The bar, its pages and every pane's Autohide offset follow the new travel in layout.
                self?.topBar.grip.currentSize = TopBarView.size
                self?.needsLayout = true
                self?.layoutSubtreeIfNeeded()
            }
        }
        for name in [NSMenu.didBeginTrackingNotification, NSMenu.didEndTrackingNotification] {
            menuTrackingTokens.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                nonisolated(unsafe) let menu = note.object as? NSMenu
                let began = note.name == NSMenu.didBeginTrackingNotification
                MainActor.assumeIsolated { self?.menuTracking(menu, began: began) }
            })
        }
        // Questions arriving or answered toggle the glow.
        attentionToken = PendingQuestions.changed.observe { [weak self] _ in self?.needsLayout = true }
        // Pressed while the sidebar still slides: the edge where it now is, so the drag starts from there (#737).
        resizeHandle.willPress = { [weak self] in self?.layoutSubtreeIfNeeded() }
        resizeHandle.onBegin = { [weak self] in
            guard let self else { return }
            // The width you chose, which a narrow window may be showing less of.
            self.widthBeforeDrag = self.preferredSidebarWidth
            self.compactWidthBeforeDrag = self.compactWidth
            self.formBeforeDrag = self.sidebarForm
            self.isDraggingSidebarEdge = true
        }
        resizeHandle.onDrag = { [weak self] point, _ in
            guard let self else { return }
            let x = Self.reach(of: point, in: self.bounds, onRight: self.sidebarOnRight)
            // Out over the page, the edge sets the width and nothing else: it stays out until the pointer leaves.
            if self.isSidebarFloatingVisible {
                // The card floats a frame's inset in from the window edge, so the width is the pointer's reach less it.
                let reach = x - (self.isFolded ? 0 : Tokens.Metric.cardInset)
                let width = Tokens.Space.snap(min(max(reach, Tokens.Metric.sidebarMinWidth), Self.widestSidebar(in: self.bounds.width)))
                guard width != self.sidebarWidth else { return }
                self.sidebarWidth = width
                self.needsLayout = true
                self.layoutSubtreeIfNeeded()
                return
            }
            // Keep the two widths independent even when a single drag crosses both layouts.
            let form = Self.dragForm(at: x)
            if form == .folded {
                let minimum = Tokens.Sidebar.compactMinWidth
                let width = x < (Self.foldedWidth + minimum) / 2 ? 0 : max(minimum, Tokens.Space.snap(x))
                if self.sidebarForm == .folded && self.compactWidth == width { return }
                self.compactWidth = width
                self.sidebarWidth = self.widthBeforeDrag
                self.setSidebarForm(.folded, animated: self.sidebarForm == .hidden)
                self.needsLayout = true
                self.layoutSubtreeIfNeeded()
                return
            }
            if form == .hidden {
                self.sidebarWidth = self.widthBeforeDrag
                self.setSidebarForm(.hidden, animated: true)
                return
            }
            self.compactWidth = self.compactWidthBeforeDrag
            if self.sidebarForm != .full {
                self.sidebarWidth = Tokens.Space.snap(min(x, Self.widestSidebar(in: self.bounds.width)))
                self.setSidebarForm(.full, animated: self.sidebarForm == .hidden)
                return
            }
            let width = Tokens.Space.snap(min(max(x, Tokens.Metric.sidebarMinWidth), Self.widestSidebar(in: self.bounds.width)))
            guard width != self.sidebarWidth else { return }
            self.sidebarWidth = width
            self.needsLayout = true
            self.layoutSubtreeIfNeeded()
        }
        resizeHandle.onEnd = { [weak self] _ in self?.endEdgeDrag() }
        // Double-clicking the edge puts the sidebar back to its usual width.
        resizeHandle.onDoubleClick = { [weak self] in
            guard let self else { return }
            // Folded (#737), the whole sidebar again, at its usual width as the whole sidebar's edge resets it.
            if self.isFolded { self.setSidebarForm(.full, animated: true) }
            self.sidebarWidth = Tokens.Metric.sidebarWidth
            self.compactWidth = 0
            self.saveSidebarWidth()
            self.needsLayout = true
            self.layoutSubtreeIfNeeded()
            self.onSidebarWidthChange?(self.sidebarWidth)
        }
        topBar.grip.onBegin = { [weak self] point in
            guard let self else { return }
            self.beginTopBarResize(at: self.convert(point, from: nil))
        }
        topBar.grip.onDrag = { [weak self] point in
            guard let self else { return }
            self.resizeTopBar(to: self.convert(point, from: nil))
        }
        topBar.grip.onEnd = { [weak self] point in
            guard let self else { return }
            self.endTopBarResize(at: self.convert(point, from: nil))
        }
        topBar.grip.onReset = { [weak self] in self?.resetTopBarSize() }
        topBar.grip.onStep = { [weak self] size in self?.setTopBarSize(size) }
        // Links and files dropped on the page area open as tabs too: an empty window, or with the sidebar hidden.
        // A page itself takes its own drops (a file into an upload box), as WebKit does.
        registerForDraggedTypes([.URL, .fileURL, .string])
        pageDropRing.isHidden = true
        pageDropRing.borderWidth = 2
        pageDropRing.cornerCurve = .continuous
        pageDropRing.zPosition = 50
        layer?.addSublayer(pageDropRing)
        if TouchGestures.isAvailable {
            addHandlePan()
            addSidebarPull()
            touchListener = TouchPress.listen { [weak self] event in self?.touchLanded(event) }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: Touch

    /// The resize strips are 8 points wide: a finger takes one anywhere in `TouchGestures.target` around it.
    private var touchedHandle: ResizeHandle?

    private func addHandlePan() {
        let pan = TouchPanRecognizer { [weak self] pan in self?.handlePan(pan) }
        pan.touchOnly.accepts = { [weak self] point in self?.resizeHandle(atTouch: point) != nil }
        pan.touchOnly.shouldBegin = { [weak self] recognizer in
            guard let self, let pan = recognizer as? NSPanGestureRecognizer else { return false }
            let moved = pan.translation(in: self)
            let start = NSPoint(x: pan.location(in: self).x - moved.x, y: pan.location(in: self).y - moved.y)
            guard let handle = self.resizeHandle(atTouch: start) else { return false }
            return Self.edgePanBegins(moved, vertical: handle.isVertical, bothWays: handle.dragsBothWays, holding: TouchHold.current != nil)
        }
        addGestureRecognizer(pan)
    }

    private func handlePan(_ pan: NSPanGestureRecognizer) {
        let now = pan.location(in: self), moved = pan.translation(in: self)
        switch pan.state {
        case .began:
            let start = NSPoint(x: now.x - moved.x, y: now.y - moved.y)
            guard let handle = resizeHandle(atTouch: start) else { return }
            touchedHandle = handle
            handle.touchBegan(at: convert(start, to: nil))
            handle.touchMoved(to: convert(now, to: nil))
        case .changed:
            touchedHandle?.touchMoved(to: convert(now, to: nil))
        case .ended, .cancelled, .failed:
            touchedHandle?.touchEnded()
            touchedHandle = nil
        default:
            break
        }
    }

    /// The resize strip a finger at `point` (own coordinates) takes: the nearest whose touch box holds it. The
    /// sidebar's edge takes it `sidebarEdgeReach` either side of its line, off the window's outer band.
    func resizeHandle(atTouch point: NSPoint) -> ResizeHandle? {
        var handles: [ResizeHandle] = []
        func collect(_ view: NSView) {
            for child in view.subviews where !child.isHidden {
                if let handle = child as? ResizeHandle { handles.append(handle) } else { collect(child) }
            }
        }
        collect(self)
        let boxes = handles.map { handle -> (box: NSRect, middle: NSPoint) in
            let frame = convert(handle.bounds, from: handle)
            guard handle === resizeHandle else { return (TouchGestures.box(around: frame), NSPoint(x: frame.midX, y: frame.midY)) }
            // The popout's strip sits centered on its card's edge.
            let line = isSidebarFloatingVisible ? frame.midX : frame.minX + handle.line
            return (Self.sidebarEdgeTouchBox(line: line, frame: frame, in: bounds), NSPoint(x: line, y: frame.midY))
        }
        return Self.touchTarget(boxes, at: point).map { handles[$0] }
    }

    /// Whether a finger that moved by `translation` from a resize strip drags it: along its way, and not while a hold
    /// has lifted something under it (a row held at the sidebar's edge drags as a row).
    nonisolated static func edgePanBegins(_ translation: NSPoint, vertical: Bool, bothWays: Bool, holding: Bool) -> Bool {
        !holding && ResizeHandle.touchDrags(translation, vertical: vertical, bothWays: bothWays)
    }

    /// How far either side of the sidebar's edge a finger takes it, for a target `TouchTargets.size` across.
    nonisolated static let sidebarEdgeReach = TouchTargets.size / 2

    /// Where a finger takes the sidebar's edge at `line`, its strip at `frame`: `sidebarEdgeReach` either side, its
    /// full height, short of the window's outer band at either side, which macOS takes to resize the window.
    nonisolated static func sidebarEdgeTouchBox(line: CGFloat, frame: NSRect, in bounds: NSRect) -> NSRect {
        let band = TouchSidebarPull.resizeBand
        let minX = max(line - sidebarEdgeReach, bounds.minX + band), maxX = min(line + sidebarEdgeReach, bounds.maxX - band)
        return NSRect(x: minX, y: frame.minY, width: max(0, maxX - minX), height: frame.height)
    }

    /// Of `frames`, the one whose touch box holds `point` with its middle nearest; nil when none does.
    nonisolated static func touchTarget(_ frames: [NSRect], at point: NSPoint) -> Int? {
        touchTarget(frames.map { (TouchGestures.box(around: $0), NSPoint(x: $0.midX, y: $0.midY)) }, at: point)
    }

    /// Of touch `boxes`, the one that holds `point` with its middle nearest; nil when none does.
    nonisolated static func touchTarget(_ boxes: [(box: NSRect, middle: NSPoint)], at point: NSPoint) -> Int? {
        let hits = boxes.indices.filter { boxes[$0].box.contains(point) }
        return hits.min { hypot(boxes[$0].middle.x - point.x, boxes[$0].middle.y - point.y) < hypot(boxes[$1].middle.x - point.x, boxes[$1].middle.y - point.y) }
    }

    /// Whether a finger at `point` (own coordinates) is the sidebar edge's, for the sidebar's swipe to give way.
    func sidebarEdgeTakesTouch(at point: NSPoint) -> Bool { resizeHandle(atTouch: point) === resizeHandle }

    // MARK: Touch: the hidden sidebar from the window's edge

    /// One finger in from the page's edge pulls the hidden sidebar out with it, the overlay the pointer's edge shows;
    /// held out that way, a finger on the page swipes it back, and a tap there sends it back.
    private(set) var sidebarPull: TouchSwipeRecognizer?
    /// While a finger has the card: how far its far edge reaches in from the window's edge on its side.
    private var touchReach: CGFloat?
    /// What the finger that has it is doing, and where the card reached when it took it.
    private var pullTake: TouchSidebarPull.Take?
    private var pullBase: CGFloat = 0
    /// Out by a finger: it stays until a tap on the page, a tab is picked, it's swiped back, or the pointer moves.
    private(set) var isTouchHeld = false
    /// A finger has the card (true) or let it go: the window keeps the traffic lights' picture on it meanwhile.
    var onTouchPull: ((Bool) -> Void)?

    /// From the window's edge on the sidebar's side to `x`.
    private func fromEdge(_ x: CGFloat) -> CGFloat { sidebarOnRight ? bounds.maxX - x : x - bounds.minX }

    /// How far a card at `frame` reaches in from that edge, hidden and out.
    private func reach(of frame: NSRect) -> CGFloat { fromEdge(sidebarOnRight ? frame.minX : frame.maxX) }
    private var hiddenReach: CGFloat {
        reach(of: Self.sidebarFrame(in: bounds, width: sidebarWidth, visible: false, revealed: false, onRight: sidebarOnRight))
    }
    private var outReach: CGFloat {
        reach(of: Self.sidebarFrame(in: bounds, width: sidebarWidth, visible: false, revealed: true, onRight: sidebarOnRight))
    }

    /// What a finger landing at `point` does to the sidebar, if anything.
    private func touchTake(at point: NSPoint) -> TouchSidebarPull.Take? {
        guard !chromeSidebarShown, window != nil, bounds.contains(point) else { return nil }
        if grabberTakes(point) { return .pull }
        guard resizeHandle(atTouch: point) == nil else { return nil }
        let page = pageAreaFrame
        let pageEdge = fromEdge(sidebarOnRight ? page.maxX : page.minX)
        let onCard = sidebarContainer.frame.insetBy(dx: -Tokens.Space.x1, dy: -Tokens.Space.x1).contains(point)
        let take = TouchSidebarPull.take(atX: fromEdge(point.x), pageEdge: pageEdge, revealed: sidebarRevealed, held: isTouchHeld, onCard: onCard)
        if take == .pull, blocksEdgeReveal?() == true { return nil }
        return take
    }

    private func addSidebarPull() {
        let swipe = makeSidebarPull()
        addGestureRecognizer(swipe)
        sidebarPull = swipe
    }

    /// A pull for fingers on this view, or with `onlyGrabber` on the title bar, where they start only on the grabber.
    private func makeSidebarPull(onlyGrabber: Bool = false) -> TouchSwipeRecognizer {
        let swipe = TouchSwipeRecognizer { [weak self] swipe in self?.sidebarPullChanged(swipe) }
        swipe.touchOnly.accepts = { [weak self, weak swipe] point in
            guard let self, let view = swipe?.view else { return false }
            let here = self.convert(point, from: view)
            return onlyGrabber ? self.grabberTakes(here) : self.touchTake(at: here) != nil
        }
        swipe.decides = { [weak self] swipe in
            guard let self else { return false }
            let start = self.pullStart(swipe)
            guard let take = self.touchTake(at: start) else { return false }
            let moved = NSPoint(x: self.sidebarOnRight ? -swipe.translation.x : swipe.translation.x, y: swipe.translation.y)
            guard TouchSidebarPull.goes(take, moved) else { return false }
            self.pullTake = take
            self.pullBase = take == .pull ? self.fromEdge(start.x) : self.outReach
            return true
        }
        // A tap on the page while it's held out by touch sends it back; scrolling the page leaves it be.
        swipe.failed = { [weak self, weak swipe] in
            guard let self, let swipe, TouchSidebarPull.isTap(fingers: swipe.fingers, translation: swipe.translation) else { return }
            let start = self.pullStart(swipe)
            if self.grabberTapTakes(start) {
                self.grabberTapped(at: start)
            } else if self.isTouchHeld {
                self.endTouchHold()
            }
        }
        return swipe
    }

    /// Where a pull's fingers landed, in own coordinates.
    private func pullStart(_ swipe: TouchSwipeRecognizer) -> NSPoint {
        guard let view = swipe.view, view !== self else { return swipe.start }
        return convert(swipe.start, from: view)
    }

    /// The pull from the grabber, on AppKit's title bar, which takes the fingers landing there.
    private(set) var titlebarPull: TouchSwipeRecognizer?

    /// Puts it on the title bar AppKit has now, again after it makes a new one (full screen).
    func attachTitlebarPull() {
        guard TouchGestures.isAvailable, let window, let container = window.standardWindowButton(.closeButton)?.superview?.superview,
              container.window === window, titlebarPull?.view !== container else { return }
        let swipe = titlebarPull ?? makeSidebarPull(onlyGrabber: true)
        titlebarPull = swipe
        swipe.view?.removeGestureRecognizer(swipe)
        container.addGestureRecognizer(swipe)
    }

    private func sidebarPullChanged(_ swipe: TouchSwipeRecognizer) {
        let dx = sidebarOnRight ? -swipe.translation.x : swipe.translation.x
        switch swipe.state {
        case .began:
            guard let take = pullTake else { return }
            touchPullBegan(take, base: pullBase)
            touchPullMoved(by: dx)
        case .changed:
            touchPullMoved(by: dx)
        case .ended:
            touchPullEnded(velocity: sidebarOnRight ? -swipe.velocity.x : swipe.velocity.x, cancelled: false)
            // The card now under the lifted finger doesn't take its click.
            let start = pullStart(swipe)
            if sidebarRevealed { spendTouch(at: [start, NSPoint(x: start.x + swipe.translation.x, y: start.y + swipe.translation.y)]) }
        case .cancelled, .failed:
            touchPullEnded(velocity: 0, cancelled: true)
        default:
            break
        }
    }

    /// A finger took the card (`take`), its far edge `base` in from the window's edge.
    func touchPullBegan(_ take: TouchSidebarPull.Take, base: CGFloat) {
        guard !chromeSidebarShown else { return }
        pullTake = take
        pullBase = base
        // From where it is on screen: a slide under way stops where it is.
        sidebarContainer.layer?.removeAnimation(forKey: "slide")
        sidebarContainer.layer?.removeAnimation(forKey: Self.revealFadeKey)
        touchReach = base
        onTouchPull?(true)
        refreshGrabber()
        placePulledSidebar()
    }

    /// The finger is `dx` points from where it decided, positive away from the window's edge.
    func touchPullMoved(by dx: CGFloat) {
        guard touchReach != nil else { return }
        touchReach = TouchSidebarPull.reach(base: pullBase, travel: dx, hidden: hiddenReach, out: outReach)
        placePulledSidebar()
    }

    private func placePulledSidebar() {
        Tokens.Motion.withoutAnimation { sidebarContainer.frame = sidebarFrame }
    }

    /// Let go going `velocity` points a second away from the edge: out it stays, or back it slides, from where the
    /// finger left it. Called off, it goes back to how it was.
    func touchPullEnded(velocity: CGFloat, cancelled: Bool) {
        guard let reach = touchReach else { return }
        let wasOut = pullTake == .push
        var keep = cancelled ? wasOut : TouchSidebarPull.keeps(reach: reach, out: outReach, velocity: velocity, wasOut: wasOut)
        // Something it opened keeps it out.
        if !keep, wasOut, isHeld { keep = true }
        let old = sidebarContainer.frame
        touchReach = nil
        pullTake = nil
        if keep != sidebarRevealed {
            isTouchHeld = keep
            reveal(keep)
        } else {
            let target = sidebarFrame
            let curve = keep ? Tokens.Motion.edgeSlide : Tokens.Motion.edgeTuck
            let duration = Self.together {
                Tokens.Motion.withoutAnimation { sidebarContainer.frame = target }
                return Tokens.Motion.slide(sidebarContainer, fromOffsetX: old.minX - target.minX, curve: curve)
            }
            onSlide?(duration, curve.timing)
        }
        onTouchPull?(false)
        refreshGrabber()
    }

    /// The finger at `points` (own coordinates) did its one thing: what slid under it takes neither its click nor
    /// its tap.
    func spendTouch(at points: [NSPoint]) {
        (window as? BrowserWindow)?.spendTouch(at: points.map { convert($0, to: nil) })
    }

    /// Sends a sidebar held out by touch back: a tab was picked, or the page tapped.
    func endTouchHold() {
        guard isTouchHeld else { return }
        isTouchHeld = false
        reveal(false)
    }

    // MARK: Touch: the grabber

    private var touchListener: Int?
    /// When a finger last landed in this window, and when the pointer last moved in it.
    private(set) var touchedAt: TimeInterval?
    private(set) var pointerMovedAt: TimeInterval?
    private var grabberHideWork: DispatchWorkItem?
    private(set) var isGrabberShown = false
    /// Shown with the lights by a tap in its zone or as a hint, until `grabberRevealWork` runs.
    private(set) var isGrabberRevealed = false
    private var grabberRevealWork: DispatchWorkItem?
    /// Where the tap that showed it landed, own coordinates: that tap doesn't press it.
    private var revealTapPoint: NSPoint?
    private var hadSidebarShown: Bool?

    /// Hidden in the window: not docked, not out, not under a finger.
    private var sidebarShown: Bool { chromeSidebarShown || sidebarRevealed || touchReach != nil }

    private func touchLanded(_ event: NSEvent) {
        guard let window, event.windowNumber == window.windowNumber else { return }
        noteTouch(at: event.timestamp)
        fingerLanded(at: convert(event.locationInWindow, from: nil))
    }

    /// The zone a tap shows the group with the lights from, own coordinates.
    var grabberRevealZone: NSRect {
        if !isGrabberShown { placeGrabber() }
        var group = grabber.frame
        if !isFlipped { group.origin.y = bounds.height - group.maxY }
        var zone = TouchSidebarGrabber.revealZone(group: group, width: bounds.width, onRight: sidebarOnRight)
        if !isFlipped { zone.origin.y = bounds.height - zone.maxY }
        return zone
    }

    /// Whether the group can show with the lights now: the sidebar hidden, no bar, no strip on top, a finger in use.
    private var grabberCanReveal: Bool {
        TouchSidebarGrabber.shows(sidebarShown: sidebarShown, barShown: chromeBarShown, touchedAt: touchedAt, pointerMovedAt: pointerMovedAt,
                                  now: ProcessInfo.processInfo.systemUptime) && topStrip == nil && !isImmersive
    }

    /// The window is in macOS full screen.
    var isInFullScreen: Bool {
        #if DEBUG
        if let debugFullScreen { return debugFullScreen }
        #endif
        return window?.styleMask.contains(.fullScreen) == true
    }
    #if DEBUG
    /// Lays the window out as in full screen without entering it, for tests and screenshots.
    var debugFullScreen: Bool? { didSet { needsLayout = true; refreshGrabber() } }
    #endif

    /// A finger landed at `point` (own coordinates): in the zone it shows the group, swallowing the tap; elsewhere
    /// it hides it, and the tap is the page's.
    func fingerLanded(at point: NSPoint) {
        revealTapPoint = nil
        // Where an Autohide bar went, a finger brings it back and does nothing else (#359).
        if onFingerWhereBarWent?(point) == true {
            spendTouch(at: [point])
            return
        }
        switch TouchSidebarGrabber.landing(inZone: grabberRevealZone.contains(point), revealed: isGrabberRevealed, available: grabberCanReveal) {
        case .reveal:
            revealTapPoint = point
            revealGrabber(for: TouchSidebarGrabber.revealFor)
            spendTouch(at: [point])
        case .keep: revealGrabber(for: TouchSidebarGrabber.revealFor)
        case .hide: concealGrabber()
        case .none: break
        }
    }

    /// Shows the group with the lights for `duration`, then fades it.
    func revealGrabber(for duration: TimeInterval) {
        grabberRevealWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.concealGrabber() } }
        grabberRevealWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + duration, execute: work)
        isGrabberRevealed = true
        refreshGrabber()
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        super.viewWillMove(toWindow: newWindow)
        if newWindow == nil { concealGrabber() }
    }

    /// Hides the group with the lights now.
    func concealGrabber() {
        grabberRevealWork?.cancel()
        grabberRevealWork = nil
        guard isGrabberRevealed else { return }
        isGrabberRevealed = false
        refreshGrabber()
    }

    /// Whether a tap at `start` presses the toggle: not the tap that showed it.
    func grabberTapTakes(_ start: NSPoint) -> Bool {
        if let tap = revealTapPoint, hypot(tap.x - start.x, tap.y - start.y) <= TouchGestures.target { return false }
        return grabberTakes(start)
    }

    /// A finger landed at `time`: the grabber shows, until `TouchSidebarGrabber.recent` has passed.
    func noteTouch(at time: TimeInterval) {
        touchedAt = time
        grabberHideWork?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.refreshGrabber() } }
        grabberHideWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + TouchSidebarGrabber.recent, execute: work)
        refreshGrabber()
    }

    /// The pointer moved at `time`: the mouse or trackpad is in use, so the grabber goes.
    func notePointerMoved(at time: TimeInterval) {
        pointerMovedAt = time
        grabberRevealWork?.cancel()
        grabberRevealWork = nil
        isGrabberRevealed = false
        refreshGrabber()
    }

    /// Where it shows now, nil while hidden.
    private(set) var grabberPlace: TouchSidebarGrabber.Place?
    /// The strip showing it, while it's in one.
    private(set) weak var grabberStrip: PaneHeaderView?
    /// Where the lights end in the group, in own coordinates; nil with no lights in it (full screen).
    private var grabberLightsMaxX: CGFloat?
    /// The group with the lights moved or came or went: the window puts the lights with it.
    var onGrabberMoved: (() -> Void)?
    /// A finger landed at a point (own coordinates); true when it brought an Autohide bar back.
    var onFingerWhereBarWent: ((NSPoint) -> Bool)?

    /// The strip at the top of the page area on the sidebar's side: in split view, with the strips on the cards.
    private var topStrip: PaneHeaderView? {
        guard tiles != nil else { return nil }
        let cards = paneCards.filter { !$0.isHidden && $0.showsHeader && !$0.liftsHeader }
        if let zoomed = zoomedPane, paneCards.indices.contains(zoomed), cards.contains(where: { $0 === paneCards[zoomed] }) {
            return paneCards[zoomed].header
        }
        let frames = cards.map { isFlipped ? NSRect(x: $0.frame.minX, y: bounds.height - $0.frame.maxY, width: $0.frame.width, height: $0.frame.height) : $0.frame }
        return TouchSidebarGrabber.stripPane(frames, onRight: sidebarOnRight).map { cards[$0].header }
    }

    /// The toggle's finger target with the lights, in own coordinates.
    var grabberTarget: NSRect { TouchSidebarGrabber.target(around: convert(grabber.toggleFrame, from: grabber), clearOf: grabberLightsMaxX) }

    /// A finger takes it anywhere in its target, off the strip's other buttons.
    private func grabberTakes(_ point: NSPoint) -> Bool {
        switch grabberPlace {
        case .strip?: grabberStrip.map { $0.fingerTakesSidebarButton(at: $0.convert(point, from: self)) } ?? false
        case .lights?: grabberTarget.contains(point)
        case nil: false
        }
    }

    /// Where the docked sidebar has its lights and toggle, on the lights' line.
    func placeGrabber() {
        let sidebar = sidebarContainer.sidebar
        let mirrored = sidebarOnRight && !sidebar.holdsAddress
        let row = SidebarView.topRowFrames(width: sidebarWidth, trafficLightsWidth: sidebar.trafficLightsWidth, onRight: sidebarOnRight,
                                           mirrored: mirrored)
        let side = SidebarView.toolbarButton
        let toggle = NSRect(x: row.toggle.minX, y: sidebar.trafficLightCenterY - side / 2, width: side, height: side)
        let sidebarMinX = sidebarOnRight ? bounds.width - sidebarWidth : 0
        let lightsMinX = sidebar.trafficLightsWidth > 0 && !mirrored ? sidebarMinX + SidebarView.trafficLightsX : nil
        var frame = TouchSidebarGrabber.groupFrame(toggle: TouchSidebarGrabber.frame(toggle: toggle, sidebarMinX: sidebarMinX), lightsMinX: lightsMinX)
        if !isFlipped { frame.origin.y = bounds.height - frame.maxY }
        grabber.frame = frame
        // Rounded windows: its curve runs alongside the window's corner.
        let top = isFlipped ? frame.minY : bounds.height - frame.maxY
        let edge = sidebarOnRight ? bounds.width - frame.maxX : frame.minX
        grabber.cornerInset = isInFullScreen ? nil : min(top, edge)
        grabberLightsMaxX = lightsMinX.map { $0 + sidebar.trafficLightsWidth }
        grabber.onRight = sidebarOnRight
        // Light or dark as the page's top is, so it reads as that page's title bar.
        grabber.appearance = PageBar.ink(on: pageColor, in: effectiveAppearance)
    }

    /// Shows or hides the grabber as `TouchSidebarGrabber.shows` says: in the top strip, or with the lights while
    /// revealed, fading.
    func refreshGrabber() {
        // While a page has The Whole Screen nothing of Zigzag's stays over it: the sidebar's edge still brings it out.
        let show = !isImmersive && TouchSidebarGrabber.shows(sidebarShown: sidebarShown, barShown: chromeBarShown, touchedAt: touchedAt,
                                                             pointerMovedAt: pointerMovedAt, now: ProcessInfo.processInfo.systemUptime)
        // Just hidden with a finger in use: shown a moment so it can be found.
        let hadShown = hadSidebarShown
        hadSidebarShown = sidebarShown
        if hadShown == true, !sidebarShown, show, !isGrabberRevealed {
            revealGrabber(for: TouchSidebarGrabber.hintFor)
            return
        }
        if !show, isGrabberRevealed {
            isGrabberRevealed = false
            grabberRevealWork?.cancel()
            grabberRevealWork = nil
        }
        let strip = show ? topStrip : nil
        if strip !== grabberStrip {
            grabberStrip?.showsSidebarButton = false
            strip?.showsSidebarButton = true
            grabberStrip = strip
        }
        grabberStrip?.sidebarOnRight = sidebarOnRight
        // Shown by a tap, in full screen as in a window: never left over the page on its own.
        let withLights = isGrabberRevealed
        let place: TouchSidebarGrabber.Place? = !show ? nil : strip != nil ? .strip : withLights ? .lights : nil
        isGrabberShown = place != nil
        guard place != grabberPlace else { return }
        let lights = place == .lights, hadLights = grabberPlace == .lights
        grabberPlace = place
        if lights {
            placeGrabber()
            grabber.isHidden = false
        }
        onGrabberMoved?()
        guard lights != hadLights else { return }
        Tokens.Motion.animate(lights ? Tokens.Motion.entering : Tokens.Motion.leaving, evenFromKeyboard: true, {
            self.grabber.animator().alphaValue = lights ? 1 : 0
        }, completion: { [weak self] in
            guard let self, self.grabberPlace != .lights else { return }
            self.grabber.isHidden = true
        })
    }

    /// A tap on the grabber: the sidebar comes out and stays, as after a finger's pull.
    func openFromGrabber() {
        guard !chromeSidebarShown else { return }
        // The same button as the docked sidebar's toggle: it shows the sidebar in the window, as a click does.
        if let controller = window?.windowController as? BrowserWindowController {
            controller.toggleBrowserSidebar(nil)
        } else {
            setSidebarVisible(true, animated: true)
        }
        // Gone at once, not left over the sliding sidebar.
        refreshGrabber()
    }

    /// A finger's tap on the grabber at `point`: the sidebar comes out, and what slides under the finger takes
    /// neither AppKit's click from it nor its tap.
    func grabberTapped(at point: NSPoint) {
        openFromGrabber()
        spendTouch(at: [point])
    }

    #if DEBUG
    var isPullingSidebar: Bool { touchReach != nil }

    /// The Whole Screen's bar down over the page, or away, as the pointer at the top edge brings it.
    func debugRevealTopBar(_ revealed: Bool) { topBarRevealed = revealed }

    /// As if a finger had just landed in the window.
    func debugTouchedRecently() {
        pointerMovedAt = nil
        noteTouch(at: ProcessInfo.processInfo.systemUptime)
    }

    /// As if a finger had just tapped the middle of the zone that shows the group with the lights.
    func debugRevealTap() {
        debugTouchedRecently()
        let zone = grabberRevealZone
        fingerLanded(at: NSPoint(x: zone.midX, y: zone.midY))
    }
    #endif

    private let pageDropRing = CALayer()

    /// What a drag brings to the page area: a link let go beside the page it came out of stays there.
    private func droppedURLs(_ sender: NSDraggingInfo) -> [URL] {
        if let page = sender.draggingSource as? WKWebView, page.window === window { return [] }
        return SidebarContainer.droppedURLs(sender)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !droppedURLs(sender).isEmpty else { return [] }
        SidebarContainer.showDropRing(pageDropRing, true, around: cardFrame.insetBy(dx: 4, dy: 4), in: self)
        return .copy
    }

    override func draggingExited(_ sender: NSDraggingInfo?) {
        SidebarContainer.showDropRing(pageDropRing, false, around: cardFrame.insetBy(dx: 4, dy: 4), in: self)
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        SidebarContainer.showDropRing(pageDropRing, false, around: cardFrame.insetBy(dx: 4, dy: 4), in: self)
        return SidebarContainer.open(droppedURLs(sender), in: window)
    }

    override var mouseDownCanMoveWindow: Bool { true }

    // MARK: Layout

    /// With the sidebar hidden, the page is the whole window, no frame around it; the sidebar that slides out from
    /// the edge is what moves and zooms the window. With the sidebar showing, the page floats in its frame.
    var isEdgeToEdge: Bool {
        if isImmersive { return true }
        return !sidebarVisible && (Self.isBorderless || isInFullScreen)
    }

    /// With the sidebar hidden, the page runs to the window's edges. On unless turned off in Settings.
    static var isBorderless: Bool {
        get { UserDefaults.standard.object(forKey: "borderlessPage") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "borderlessPage")
            NotificationCenter.default.post(name: borderlessChanged, object: nil)
        }
    }
    static let borderlessChanged = Notification.Name("BorderlessPageChanged")

    /// Where back, forward, reload and the address are; the old `addressAbovePage` switch on reads as `always` (#359).
    static var addressBarPlace: AddressBarPlace {
        get { addressBarPlace(in: .standard) }
        set {
            setAddressBarPlace(newValue, in: .standard)
            topBarCollapsed = false
            NotificationCenter.default.post(name: addressPlaceChanged, object: nil)
        }
    }

    static func addressBarPlace(in defaults: UserDefaults) -> AddressBarPlace {
        if let raw = defaults.string(forKey: "addressBarPlace"), let place = AddressBarPlace(rawValue: raw) { return place }
        return defaults.bool(forKey: "addressAbovePage") ? .always : .off
    }

    /// The old switch is still written, on for Autohide and Always, so an older Zigzag keeps the bar where it was.
    static func setAddressBarPlace(_ place: AddressBarPlace, in defaults: UserDefaults) {
        defaults.set(place.rawValue, forKey: "addressBarPlace")
        defaults.set(place != .off, forKey: "addressAbovePage")
    }
    static let addressPlaceChanged = Notification.Name("AddressPlaceChanged")

    /// The sidebar along the window's right edge instead of its left (#166, #707), as Arc's Sidebar on the Right. Off
    /// unless turned on in Settings › Appearance or the View menu.
    static var sidebarEdge: SidebarEdge {
        get { SidebarEdge.stored(in: .standard) }
        set {
            newValue.store(in: .standard)
            NotificationCenter.default.post(name: sidebarSideChanged, object: nil)
        }
    }

    /// The shared edge as the bool the window layout and existing call sites speak; a forwarding spelling of
    /// `sidebarEdge`.
    static var sidebarOnRight: Bool {
        get { sidebarEdge == .trailing }
        set { sidebarEdge = newValue ? .trailing : .leading }
    }
    static let sidebarSideChanged = Notification.Name("SidebarSideChanged")

    /// Which edge this window's sidebar is on now: the setting, followed by `setSidebarOnRight`.
    private(set) var sidebarOnRight = BrowserRootView.sidebarOnRight

    /// Every frame is worked out with the sidebar on the left; on the right, it's the same frame turned over the
    /// window's middle, so the two layouts are mirror images and nothing has a side of its own to get wrong.
    static func mirrored(_ rect: NSRect, in bounds: NSRect, if onRight: Bool) -> NSRect {
        guard onRight else { return rect }
        return NSRect(x: bounds.minX + bounds.maxX - rect.maxX, y: rect.minY, width: rect.width, height: rect.height)
    }

    /// This window's measured top bar geometry: Compact follows this window's screen and native chrome, not every
    /// display attached to the Mac. A drag previews only this window's bar.
    var topBarGeometry: TopBarGeometry { topBar.barGeometry }

    /// The bar above the page: from the sidebar's edge, or the window's with the sidebar hidden, to the window's other
    /// edge. `inset`: framed, the bar starts the frame's inset down, the top of the card it makes with the page, so its
    /// buttons and address sit in that card's middle.
    static func topBarFrame(in bounds: NSRect, sidebarVisible: Bool, sidebarWidth: CGFloat, inset: CGFloat = 0, onRight: Bool = false,
                            barHeight: CGFloat = TopBarView.height) -> NSRect {
        let x = sidebarVisible ? sidebarWidth : 0
        let y = min(bounds.height, inset)
        let bar = NSRect(x: bounds.minX + x, y: y, width: max(0, bounds.width - x), height: min(bounds.height - y, barHeight))
        return mirrored(bar, in: bounds, if: onRight)
    }

    var topBarFrame: NSRect {
        Self.topBarFrame(in: bounds, sidebarVisible: chromeSidebarShown, sidebarWidth: dockedWidth, inset: topBarInset, onRight: sidebarOnRight,
                         barHeight: topBarGeometry.height)
    }

    /// The bottom edge (root-flipped y from the root's top) of the live visible top chrome: the top bar, bookmarks
    /// row, collapsed peek, pane strips in the bar, and the sidebar's top row. The generic titlebar-band router uses
    /// this with AppKit's titlebar band; layout never reads it.
    var titlebarBandMaxY: CGFloat {
        var maxY = bounds.minY
        func include(_ rect: NSRect) {
            guard rect.width > 0, rect.height > 0 else { return }
            maxY = max(maxY, rect.maxY)
        }
        func includeView(_ view: NSView) {
            guard view.window === window, view.isDescendant(of: self), !view.isHiddenOrHasHiddenAncestor, view.alphaValue > 0 else { return }
            include(view.convert(view.bounds, to: self))
        }
        if topBar.window === window, topBar.isDescendant(of: self), !topBar.isHiddenOrHasHiddenAncestor, topBar.alphaValue > 0 {
            include(topBar.frame)
        }
        if bookmarksBarShown { includeView(bookmarksBar) }
        includeView(topBarPeek)
        for strip in topBar.strips where strip.window === window && !strip.isHiddenOrHasHiddenAncestor && strip.alphaValue > 0 {
            include(strip.convert(strip.bounds, to: self))
        }
        if !sidebarContainer.isHiddenOrHasHiddenAncestor, sidebarContainer.frame.intersects(bounds) {
            let sidebar = sidebarContainer.sidebar
            for view in [sidebar.sidebarButton, sidebar.backButton, sidebar.forwardButton, sidebar.reloadButton, sidebar.address]
                where view.isDescendant(of: sidebar) {
                includeView(view)
            }
        }
        return min(max(bounds.minY, maxY), bounds.maxY)
    }

    /// Where the bar is drawn now: its usual frame, moved up by however far Autohide has taken it out.
    private var topBarPlacementFrame: NSRect {
        var frame = topBarFrame
        if barOffset > 0 { frame.origin.y -= barOffset }
        frame.origin.y += barBounce
        return frame
    }

    /// Where the traffic lights start in the bar, from its leading edge (the window's). Framed, the bar is the top of
    /// the page's card, so they keep as far from the card's leading edge as from its top (#727).
    static func barLightsX(cardLead: CGFloat, lightHeight: CGFloat, midY: CGFloat = TopBarView.midY) -> CGFloat {
        cardLead > 0 ? round(cardLead + midY - lightHeight / 2) : WindowChromeMetrics.defaultLightsX
    }

    /// The same for this window now; full screen keeps AppKit's place for them.
    func barLightsX(lightHeight: CGFloat) -> CGFloat {
        let lead = barLightsFramed ? pageAreaFrame.minX - topBarFrame.minX : 0
        return Self.barLightsX(cardLead: lead, lightHeight: lightHeight, midY: topBarGeometry.midY)
    }

    /// Framed and in a window: with the sidebar hidden the lights in the bar sit further in than the docked sidebar's.
    var barLightsFramed: Bool { topBarInset > 0 && !isInFullScreen }

    /// Framed, the bar is the top of the page's card; borderless or edge to edge, it starts at the window's top.
    private var topBarInset: CGFloat { isEdgeToEdge || Self.isBorderless ? 0 : Tokens.Metric.cardInset }

    var cardFrame: NSRect { cardArea(in: pageAreaFrame) }

    private func cardArea(in whole: NSRect) -> NSRect {
        guard showsSidePanel else { return whole }
        // The side panel takes the right, a gap away; the page keeps at least a pane's worth.
        let width = min(ExtensionSidePanelView.width, max(0, whole.width - Self.minimumPaneWidth - Tokens.Metric.cardInset))
        return NSRect(x: whole.minX, y: whole.minY, width: whole.width - width - paneGap, height: whole.height)
    }

    /// Puts the dim for a Mini docked over the page. The Mini is a borderless child window; the dim is the part of the
    /// presentation that has to live in this window, under the sidebar, so its rows still take the pointer.
    func showInPageMiniDim(_ dim: NSView, owner: AnyObject) {
        if inPageMiniOwner === owner, inPageMiniDim === dim {
            dim.frame = cardFrame
            return
        }
        inPageMiniDim?.removeFromSuperview()
        inPageMiniOwner = owner
        inPageMiniDim = dim
        dim.frame = cardFrame
        addSubview(dim, positioned: .below, relativeTo: sidebarContainer)
        needsLayout = true
    }

    /// Takes the dim away only if `owner` is still the one in the slot.
    func hideInPageMiniDim(owner: AnyObject) {
        guard inPageMiniOwner === owner else { return }
        inPageMiniDim?.removeFromSuperview()
        inPageMiniDim = nil
        inPageMiniOwner = nil
        needsLayout = true
    }

    /// Where the side panel sits: beside the page, a gap away, over the same height, reaching as far right as the page
    /// would have. It reads as a second pane, like a split's.
    var sidePanelFrame: NSRect {
        let whole = pageAreaFrame, page = cardFrame, gap = paneGap
        return NSRect(x: page.maxX + gap, y: whole.minY, width: max(0, whole.maxX - page.maxX - gap), height: whole.height)
    }

    /// The page area as a whole, before a side panel takes its share.
    private var pageAreaFrame: NSRect { pageAreaFrame(showingBar: showsTopBar) }

    private func pageAreaFrame(showingBar: Bool) -> NSRect {
        return Self.pageArea(in: bounds, sidebarVisible: chromeSidebarShown, sidebarWidth: dockedWidth, edgeToEdge: isEdgeToEdge,
                             borderless: Self.isBorderless, topBar: !isImmersive && showingBar, barInset: topBarInset, barOffset: barOffset,
                             onRight: sidebarOnRight, bookmarks: bookmarksBarShown, barHeight: topBarGeometry.height)
    }

    /// Keep the first icon and overflow button aligned with the toolbar. With no bar above the page,
    /// the chips sit on the sidebar's top row. Under the bar they fill their own row.
    private func placeBookmarksBar() {
        let frame = bookmarksBarFrame.offsetBy(dx: 0, dy: barBounce)
        bookmarksBar.frame = frame
        let underBar = showsTopBar && !isImmersive
        bookmarksBar.rowCenter = underBar ? BookmarksBarView.chipHeight / 2 : BookmarksBarView.heightAlone / 2
        let page = pageAreaFrame
        let insets = TopBarView.insets(bar: frame, page: page, window: bounds)
        let icon = Tokens.Metric.favicon, button = Tokens.Sidebar.button
        // The row above starts with the traffic lights where the sidebar isn't beside it on the left: the icons go on
        // their column, as the sidebar's do.
        // Folded (#737) they stand in the column, or in the bar above the page.
        let lightsLead = (sidebarOnRight || !chromeSidebarShown) && !isFolded && !isInFullScreen
        let lightHeight = (window as? BrowserWindow)?.trafficLightHeight ?? 14
        let lightsX = (underBar ? topBarFrame.minX : bounds.minX) + barLightsX(lightHeight: lightHeight)
        if underBar, topBar.trafficLightsWidth > 0 || lightsLead {
            bookmarksBar.iconStart = lightsX - frame.minX
        } else if underBar, let mid = topBar.leadingControlMidX {
            bookmarksBar.iconStart = topBar.frame.minX + mid - icon / 2 - frame.minX
        } else if lightsLead {
            bookmarksBar.iconStart = lightsX - frame.minX
        } else {
            bookmarksBar.iconStart = insets.leading + button / 2 - icon / 2
        }
        bookmarksBar.trailingInset = underBar ? max(0, topBar.trailingInset - (topBar.frame.maxX - frame.maxX)) : insets.trailing
    }

    /// The bookmarks go with the page under them as the sidebar comes, goes or changes sides, from where they were
    /// (`BookmarksBarView.places`).
    private func slideBookmarks(from old: [ObjectIdentifier: NSRect], curve: Tokens.Motion.Curve) {
        guard bookmarksBarShown else { return }
        Tokens.Motion.withoutAnimation { placeBookmarksBar() }
        bookmarksBar.slide(from: old, curve: curve)
    }

    /// The Bookmarks Bar's row: across the page's width, from the window's top (or the bar's foot) to the page. Under
    /// the bar it rides with it, past the page's top and out of the window (#1100).
    var bookmarksBarFrame: NSRect {
        let page = pageAreaFrame
        if isImmersive || !showsTopBar {
            return NSRect(x: page.minX, y: bounds.minY, width: page.width, height: max(0, page.minY - bounds.minY))
        }
        return NSRect(x: page.minX, y: topBarFrame.maxY - barOffset, width: page.width,
                      height: BookmarksBarView.chipHeight)
    }

    /// Where the pages go: under the bar, or up into its room as Autohide takes it out (#359).
    static func pageArea(in bounds: NSRect, sidebarVisible: Bool, sidebarWidth: CGFloat, edgeToEdge: Bool, borderless: Bool, topBar: Bool,
                         barInset: CGFloat = 0, barOffset: CGFloat = 0, onRight: Bool = false, bookmarks: Bool = false,
                         barHeight: CGFloat = TopBarView.height) -> NSRect {
        let inset = Tokens.Metric.cardInset
        var area: NSRect
        if edgeToEdge {
            area = bounds
        } else if sidebarVisible {
            // Borderless, the page meets the window's edges and only its side by the sidebar is rounded.
            area = borderless ? NSRect(x: sidebarWidth, y: 0, width: max(0, bounds.width - sidebarWidth), height: bounds.height)
                : NSRect(x: sidebarWidth, y: inset, width: max(0, bounds.width - sidebarWidth - inset), height: max(0, bounds.height - inset * 2))
        } else {
            area = bounds.insetBy(dx: inset, dy: inset)
        }
        area = mirrored(area, in: bounds, if: onRight)
        // The bar and the Bookmarks Bar's row leave the page's room on the same offset, and the page keeps the frame's
        // inset at the end of it (#1100).
        let row = bookmarks ? BookmarksBarView.chipHeight : 0
        if topBar {
            let top = max(area.minY, bounds.minY + barInset + barHeight + row - barOffset)
            area.size.height = max(0, area.maxY - top)
            area.origin.y = top
        } else if bookmarks {
            let top = bounds.minY + BookmarksBarView.heightAlone
            area.size.height = max(0, area.maxY - top)
            area.origin.y = top
        }
        return area
    }

    /// The left (or only) pane and the right pane, inside the page area: the first two of `tileFrames`.
    var paneFrames: (left: NSRect, right: NSRect?) {
        let frames = tileFrames
        return (frames[0], frames.count > 1 ? frames[1] : nil)
    }

    /// The gap between panes: a hairline edge to edge, a tight gutter where the page meets the window's edges, and
    /// framed the frame's own inset, as wide as the margins around the page.
    var paneGap: CGFloat { isEdgeToEdge ? 1 : Self.isBorderless ? Tokens.Metric.paneGutter : Tokens.Metric.cardInset }

    /// Extra drag strip on each side of a gutter narrower than the frame's inset, so the strip keeps the inset's width.
    private var dividerWiden: CGFloat { paneGap == Tokens.Metric.paneGutter ? (Tokens.Metric.cardInset - paneGap) / 2 : 0 }

    /// Every pane's frame inside the page area, in the group's order; the whole of it with one page.
    var tileFrames: [NSRect] {
        guard let tiles else { return [cardFrame] }
        return tiles.frames(in: cardFrame, gap: paneGap)
    }

    /// Splits `area` (top-down) into a split's two panes, `gap` apart; the whole of it when there's no split. Desk
    /// cards draw a split the same way, so a card is the page area in small.
    static func paneFrames(in area: NSRect, ratio: CGFloat?, vertical: Bool, gap: CGFloat) -> (left: NSRect, right: NSRect?) {
        guard let ratio else { return (area, nil) }
        if vertical {
            let topHeight = floor((area.height - gap) * ratio)
            let top = NSRect(x: area.minX, y: area.minY, width: area.width, height: topHeight)
            return (top, NSRect(x: area.minX, y: top.maxY + gap, width: area.width, height: area.maxY - top.maxY - gap))
        }
        let leftWidth = floor((area.width - gap) * ratio)
        let left = NSRect(x: area.minX, y: area.minY, width: leftWidth, height: area.height)
        let right = NSRect(x: left.maxX + gap, y: area.minY, width: area.maxX - left.maxX - gap, height: area.height)
        return (left, right)
    }

    static func markFrame(in page: NSRect) -> NSRect {
        if EmptyPageOptions.showsSearch { return EmptyPagePlan.markFrame(in: page) }
        let size = EmptySpaceMark.size
        return NSRect(x: round(page.midX - size.width / 2), y: round(page.midY - size.height / 2), width: size.width, height: size.height)
    }

    /// Every pane is a card of its own with all four corners at one radius, whichever window edge, gap, bar or other
    /// pane it meets, in every layout and in full screen, as a page alone is (DESIGN.md › Page): squaring the ones on
    /// the window's edge left a split's panes with corners that didn't match, square where the window doesn't round
    /// them (full screen, or under the bar) and round at the gap.
    private func squareCorners(of card: PageCardView) {
        card.squaresRightCorners = (false, false)
        card.squaresLeftCorners = (false, false)
    }

    /// The shown page's own color, for the bar above it (`paintTopBar`).
    private var pageColor: NSColor?

    /// Whether the bar was painted as last laid out.
    private var barPainted = false

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshBarPaint()
    }

    /// The bar above the page in the page's color, nil for none: the page's card grows up under the bar, its top in
    /// that color, so the two read as one card and move as one. Not in split view, where two pages have two colors.
    func paintTopBar(_ color: NSColor?) {
        let before = (color: pageColor, painted: barPainted)
        pageColor = color
        refreshBarPaint()
        barPainted = paintsTopBar
        // The same color again (asked on every load, navigation and color report, mostly unchanged) leaves the
        // window's layout alone: laying the whole window out each time kept the main thread busy (#89).
        if before.color != color || before.painted != paintsTopBar { needsLayout = true }
        refreshGlassOcclusion()
    }

    /// The bar's color: the page's, or framed, the card's own when the page has none (Settings, a PDF, Reader), so
    /// the bar is still the top of the page's card rather than a strip on the glass with the card floating under it.
    /// A page's clear color is no color here: a band drawn in it would show the page through the bar's own controls.
    /// While nothing of the page shows, the card's own ground, borderless too: bar and card are one from the start.
    /// In the window's light or dark, which the bar's ink is judged by.
    private var barColor: NSColor? {
        guard pageColor == nil, !isEmpty, tiles == nil, card.showsSurface else { return barColor(over: pageColor) }
        return card.surfaceGround.resolved(in: effectiveAppearance)
    }
    private func barColor(over pageColor: NSColor?) -> NSColor? {
        if let pageColor, pageColor.alphaComponent > 0.01 { return pageColor }
        // For the look it's in now, so a change from light to dark is a change of color to what draws on it.
        return topBarInset > 0 ? Tokens.Color.cardBackground.resolved(in: effectiveAppearance) : nil
    }

    /// The bar's color for its ink and fills, and its own ground while it comes down over a page in The Whole Screen:
    /// the page's own color where it has a solid one, as Zigzag Mini's bar (`PageBar`), else the card's.
    private func refreshBarPaint() {
        topBar.look = effectiveAppearance
        bookmarksBar.look = effectiveAppearance
        if isImmersive {
            let ground = pageColor.flatMap { $0.alphaComponent > 0.99 ? $0 : nil } ?? Tokens.Color.cardBackground.resolved(in: effectiveAppearance)
            topBar.pageColor = ground
            topBar.ground = ground
        } else {
            topBar.pageColor = paintsTopBar ? barColor : nil
            topBar.ground = nil
        }
        topBar.isOverPage = topBar.pageColor != nil
        bookmarksBar.ground = paintsTopBar && bookmarksBarShown ? barColor : nil
    }

    private var paintsTopBar: Bool { chromeBarShown && barColor != nil && tiles == nil && !isEmpty }

    /// The bar lies on the page's card in a solid color, so no frame shows behind it.
    private var barCoversFrame: Bool { paintsTopBar && (barColor?.alphaComponent ?? 0) > 0.99 }

    /// Framed in split view under the bar, each pane whose strip is up in the bar's row is one card with it, as a page
    /// alone is with the bar: its card reaches up to the bar's top, its own ground (its page's color, or the card's)
    /// behind its strip, so no strip floats on the glass over a card. Between the panes the glass shows down to the
    /// window's frame, and the bar has no fill of its own across them. Borderless and edge to edge, the panes meet the
    /// bar in a straight line as before.
    private var splitJoinsBar: Bool { tiles != nil && !isEmpty && splitWouldJoinBar }
    /// The same for any split this window may show.
    private var splitWouldJoinBar: Bool { chromeBarShown && topBarInset > 0 && !bookmarksBarShown }

    /// Whether the card of the pane at `index` reaches up under the bar: a page alone under a bar in its color, or in
    /// split view framed, a pane whose strip is up in the bar (not one enlarged over the rest).
    private func joinsBar(_ index: Int) -> Bool {
        guard tiles != nil else { return index == 0 && paintsTopBar }
        guard splitJoinsBar, paneCards.indices.contains(index) else { return false }
        return cardsForBar.contains { $0 === paneCards[index] }
    }

    /// The page card's own frame for the pane at `index`, `pane`: joined to the bar (`joinsBar`), it reaches up to
    /// the bar's top.
    private func cardViewFrame(_ pane: NSRect, at index: Int) -> NSRect {
        cardLayout(pane, at: index).frame
    }

    /// A pane's card frame and band, with its own Autohide offset taken out of its page's top.
    private func cardLayout(_ pane: NSRect, at index: Int) -> (frame: NSRect, band: CGFloat) {
        if tiles == nil {
            let frame = joinsBar(index) ? Self.joined(pane, barTop: topBarFrame.minY) : pane
            return (frame, frame.height - pane.height)
        }
        ensurePaneBarOffsets()
        guard paneCards.indices.contains(index) else { return (pane, 0) }
        let lifted = cardsForBar.contains { $0 === paneCards[index] }
        return Self.paneCardLayout(pane, lifted: lifted, barTop: splitJoinsBar ? topBarFrame.minY : nil, expansion: min(autohideOffset(at: index), topBarGeometry.height))
    }

    /// A split pane's card frame and band. One whose strip is up in the bar (`lifted`) reaches up to `barTop` when
    /// it's one card with the bar, its band behind the strip; `expansion` is what Autohide has taken of its bar.
    static func paneCardLayout(_ pane: NSRect, lifted: Bool, barTop: CGFloat?, expansion: CGFloat) -> (frame: NSRect, band: CGFloat) {
        guard lifted else { return (pane, 0) }
        if let barTop {
            let top = min(pane.minY, barTop)
            let band = max(0, pane.minY - top - expansion)
            return (NSRect(x: pane.minX, y: top, width: pane.width, height: pane.maxY - top), band)
        }
        let top = pane.minY - expansion
        return (NSRect(x: pane.minX, y: top, width: pane.width, height: pane.maxY - top), 0)
    }

    /// How far a pane's strip has slid out of the card that keeps it: 0 for one up in the bar.
    private func headerOffset(at index: Int) -> CGFloat {
        guard tiles != nil, paneCards.indices.contains(index),
              !cardsForBar.contains(where: { $0 === paneCards[index] }) else { return 0 }
        return min(autohideOffset(at: index), PaneHeaderView.height)
    }

    /// `pane` reaching up to `barTop`, the top of the bar it's one card with.
    static func joined(_ pane: NSRect, barTop: CGFloat) -> NSRect {
        let top = min(pane.minY, barTop)
        return NSRect(x: pane.minX, y: top, width: pane.width, height: pane.maxY - top)
    }

    private func layoutCards() {
        ensurePaneBarOffsets()
        let frames = tileFrames
        // A strip returning to the shared row must not hide again when bookmarks are turned off.
        if tiles != nil, bookmarksBarShown, paneBarOffsets.contains(where: { $0 > 0 }) {
            for index in barPanes(frames, zoomed: zoomedPane) { paneBarOffsets[index] = 0 }
        }
        emptyHint.frame = Self.markFrame(in: frames[0])
        emptyHint.isHidden = EmptyPageOptions.showsSearch && !EmptyPagePlan.showsMark(in: frames[0])
        placeEmptySearch(over: frames[0])
        paneCards.forEach { $0.isEdgeToEdge = isEdgeToEdge }
        let left = cardLayout(frames[0], at: 0)
        card.frame = left.frame
        card.band = left.band
        refreshBarPaint()
        let attached = chromeSidebarShown && Self.isBorderless
        squareCorners(of: card)
        card.isAttached = attached
        for (i, extra) in extraCards.enumerated() {
            let pane = frames.count > i + 1 ? frames[i + 1] : nil
            squareCorners(of: extra)
            extra.isAttached = attached
            if let pane {
                extra.isHidden = false
                let layout = cardLayout(pane, at: i + 1)
                extra.frame = layout.frame
                extra.band = layout.band
            } else {
                extra.isHidden = !leavingCards.contains(ObjectIdentifier(extra))
            }
        }
        // A pane whose strip stays on its card slides it up as its own bar goes; one up in the row has none here.
        for i in frames.indices where paneCards.indices.contains(i) {
            paneCards[i].headerOffset = headerOffset(at: i)
        }
        placeDividers()
        splitDropHint.frame = cardFrame
        if let zoomed = zoomedPane, tiles != nil, paneCards.indices.contains(zoomed) {
            paneCards[zoomed].band = 0
            paneCards[zoomed].frame = zoomFrame
            paneCards[zoomed].headerOffset = headerOffset(at: zoomed)
            zoomScrim.frame = cardFrame
        }
        if showsSidePanel { placeSidePanel() }
    }

    private func placeSidePanel() {
        sidePanel.frame = sidePanelFrame
        // Shaped like a page pane: all four corners at its radius.
        let attached = chromeSidebarShown && Self.isBorderless
        sidePanel.setShape(radius: isEdgeToEdge ? 0 : attached ? PageCardView.attachedRadius(in: window) : Tokens.Radius.card, squareRight: (false, false))
    }

    /// A strip for each segment of the lines between the panes, and a square where a line each way meet (#316, #309).
    /// While a pane is enlarged the lines rest under the dimming.
    private func placeDividers() {
        let area = cardFrame
        let reach = Tokens.Metric.dragReach + dividerWiden
        let leading = Tokens.Metric.dragReach / 2 + dividerWiden
        tileHandles.frame = bounds
        let segments = zoomedPane == nil
            ? tiles?.segments(in: area, gap: paneGap, slop: reach, leading: leading) ?? [] : []
        let corners = zoomedPane == nil
            ? tiles?.corners(in: area, gap: paneGap, slop: reach, leading: leading) ?? [] : []
        var live: Set<DividerKey> = []
        var madeDivider = false
        for segment in segments {
            let key = DividerKey(segment)
            live.insert(key)
            let handle: ResizeHandle
            if let existing = dividerHandles[key] {
                handle = existing
            } else {
                handle = makeDividerHandle()
                dividerHandles[key] = handle
                madeDivider = true
            }
            handle.segment = segment
            let isColumn = segment.axis == .column
            let vertical = !isColumn
            if handle.isVertical != vertical { handle.isVertical = vertical }
            handle.line = isColumn ? leading : segment.frame.height - reach
            handle.isHidden = false
            handle.frame = segment.frame
        }
        if madeDivider {
            for handle in cornerHandles.values { tileHandles.addSubview(handle, positioned: .above, relativeTo: nil) }
        }
        if draggedSegment == nil {
            for key in dividerHandles.keys.filter({ !live.contains($0) }) {
                // Kept for its key to come back with a group changed back: hidden, the pointer passes it by.
                dividerHandles[key]?.isHidden = true
                dividerHandles[key]?.segment = nil
            }
        }
        var meeting: Set<CornerKey> = []
        for corner in corners {
            let key = CornerKey(corner)
            meeting.insert(key)
            let handle = cornerHandles[key] ?? makeCornerHandle()
            cornerHandles[key] = handle
            handle.corner = corner
            handle.isHidden = false
            handle.frame = corner.frame
        }
        if draggedCorner == nil {
            for key in cornerHandles.keys.filter({ !meeting.contains($0) }) {
                cornerHandles[key]?.removeFromSuperview()
                cornerHandles.removeValue(forKey: key)
            }
        }
        // The guide sits over the strips while it shows.
        tileHandles.addSubview(snapGuideColumn, positioned: .above, relativeTo: nil)
        tileHandles.addSubview(snapGuideRow, positioned: .above, relativeTo: nil)
    }

    /// A strip you drag to move its line, between the two panes either side (#316). Until a grid is parted a plain
    /// drag moves the whole line, as a split always did, and Shift moves only this segment; a parted grid moves
    /// segments plainly, with Shift keeping a near line from snapping (#316).
    private func makeDividerHandle() -> ResizeHandle {
        let handle = ResizeHandle()
        handle.onBegin = { [weak self, weak handle] in
            guard let self else { return }
            self.draggedSegment = handle?.segment
            self.dragStartedParted = self.tiles?.isParted ?? false
            self.dragStart = self.tiles
        }
        handle.onDrag = { [weak self] value, shift in
            guard let self, let segment = self.draggedSegment, var shape = self.tiles else { return }
            let area = self.cardFrame
            // Shares are of what the gap leaves (`TileShape.frames`), and a hair over, as they're rounded down there.
            let width = max(1, area.width - self.paneGap), height = max(1, area.height - self.paneGap), hair: CGFloat = 0.01
            let whole = !(self.dragStart?.movesAlone(segment.axis, shift: shift) ?? false)
            var snapColumn: CGFloat?, snapRow: CGFloat?
            if segment.axis == .column {
                shape.moveColumnLine(in: segment.row, to: (value - area.minX + hair) / width,
                                     length: area.width, minimum: Self.minimumPaneWidth, whole: whole)
                if !whole && !shift { snapColumn = shape.columnSnapShare(in: segment.row, whole: whole, length: area.width) }
            } else {
                // Window y runs bottom-up; this view is flipped.
                let y = self.convert(NSPoint(x: 0, y: value), from: nil).y
                shape.moveRowLine(in: segment.column, to: (y - area.minY + hair) / height,
                                  length: area.height, minimum: Self.minimumPaneHeight, whole: whole)
                if !whole && !shift { snapRow = shape.rowSnapShare(in: segment.column, whole: whole, length: area.height) }
            }
            self.tiles = shape
            self.layoutSubtreeIfNeeded()
            self.showSnapGuides(column: snapColumn, row: snapRow)
            self.onTilesChange?(shape, false)
        }
        handle.onEnd = { [weak self] shift in self?.endTilesDrag(shift: shift) }
        handle.onDoubleClick = { [weak self, weak handle] in self?.evenOutTiles(handle?.segment?.axis) }
        handle.isHidden = true
        tileHandles.addSubview(handle)
        return handle
    }

    /// A square where a strip each way meet: dragging it moves both, so the pane at the corner grows both ways (#309).
    /// Until a grid is parted a plain drag moves both whole lines; Shift moves only the segments that meet there.
    private func makeCornerHandle() -> ResizeHandle {
        let handle = ResizeHandle()
        handle.dragsBothWays = true
        handle.onBegin = { [weak self, weak handle] in
            guard let self else { return }
            self.draggedCorner = handle?.corner
            self.dragStartedParted = self.tiles?.isParted ?? false
            self.dragStart = self.tiles
            if let handle, let corner = handle.corner, let shape = self.tiles {
                let area = self.cardFrame, press = self.convert(handle.pressedAt, from: nil)
                let x = area.minX + shape.columnShares[corner.rows.first ?? 0] * area.width
                let y = area.minY + shape.rowShares[corner.columns.first ?? 0] * area.height
                self.cornerGrab = CGSize(width: press.x - x, height: press.y - y)
            }
        }
        handle.onDragPoint = { [weak self] point, shift in
            guard let self, let corner = self.draggedCorner, var shape = self.tiles else { return }
            let area = self.cardFrame
            let whole = !self.dragStartedParted && !shift
            let at = self.convert(point, from: nil)
            shape.moveCorner(corner, to: CGPoint(x: at.x - self.cornerGrab.width, y: at.y - self.cornerGrab.height), in: area,
                             minimumWidth: Self.minimumPaneWidth, minimumHeight: Self.minimumPaneHeight, whole: whole)
            self.tiles = shape
            self.layoutSubtreeIfNeeded()
            // Only a parted line's segments snap.
            let snapColumn = !shift && shape.columnsApart ? corner.rows.lazy.compactMap { shape.columnSnapShare(in: $0, whole: false, length: area.width) }.first : nil
            let snapRow = !shift && shape.rowsApart ? corner.columns.lazy.compactMap { shape.rowSnapShare(in: $0, whole: false, length: area.height) }.first : nil
            self.showSnapGuides(column: snapColumn, row: snapRow)
            self.onTilesChange?(shape, false)
        }
        handle.onEnd = { [weak self] shift in self?.endTilesDrag(shift: shift) }
        handle.onDoubleClick = { [weak self] in self?.evenOutTiles() }
        handle.isHidden = true
        tileHandles.addSubview(handle)
        return handle
    }

    /// Shows the line a dragged line would snap to: the middle, or the other segment's line, where two come
    /// together. Letting go there puts the line exactly there; Shift keeps it where it was let go (#316).
    private func showSnapGuides(column: CGFloat?, row: CGFloat?) {
        let area = cardFrame, thickness: CGFloat = 3, inset = Tokens.Space.x2
        snapGuideColumn.isHidden = column == nil
        snapGuideRow.isHidden = row == nil
        if let column {
            let rect = NSRect(x: area.minX + column * area.width - thickness / 2, y: area.minY + inset,
                              width: thickness, height: max(0, area.height - inset * 2))
            snapGuideColumn.frame = tileHandles.convert(rect, from: self)
            snapGuideColumn.color = Brand.Theme.for(self).accent
        }
        if let row {
            let rect = NSRect(x: area.minX + inset, y: area.minY + row * area.height - thickness / 2,
                              width: max(0, area.width - inset * 2), height: thickness)
            snapGuideRow.frame = tileHandles.convert(rect, from: self)
            snapGuideRow.color = Brand.Theme.for(self).accent
        }
    }

    private func hideSnapGuides() {
        snapGuideColumn.isHidden = true
        snapGuideRow.isHidden = true
    }

    /// The drag is over: a line let go near a snap — the middle, or the line it would meet — snaps there, unless
    /// Shift held it away, and the group's lines are saved as they ended (#316).
    private func endTilesDrag(shift: Bool) {
        // A whole line stays where it's let go, as it always did; only a segment of a line parted before the drag
        // snaps.
        guard !shift, let start = dragStart, start.isParted, var shape = tiles else {
            finishTilesDrag()
            return
        }
        let area = cardFrame
        let whole = false
        var snapped = false
        if let segment = draggedSegment {
            if segment.axis == .column, start.columnsApart, let share = shape.columnSnapShare(in: segment.row, whole: whole, length: area.width) {
                shape.snapColumnLine(in: segment.row, to: share, whole: whole)
                snapped = true
            } else if segment.axis == .row, start.rowsApart, let share = shape.rowSnapShare(in: segment.column, whole: whole, length: area.height) {
                shape.snapRowLine(in: segment.column, to: share, whole: whole)
                snapped = true
            }
        } else if let corner = draggedCorner {
            if start.columnsApart, let share = corner.rows.lazy.compactMap({ shape.columnSnapShare(in: $0, whole: whole, length: area.width) }).first {
                for row in corner.rows { shape.snapColumnLine(in: row, to: share, whole: whole) }
                snapped = true
            }
            if start.rowsApart, let share = corner.columns.lazy.compactMap({ shape.rowSnapShare(in: $0, whole: whole, length: area.height) }).first {
                for column in corner.columns { shape.snapRowLine(in: column, to: share, whole: whole) }
                snapped = true
            }
        }
        if snapped {
            tiles = shape
            layoutSubtreeIfNeeded()
        }
        finishTilesDrag()
    }

    private func finishTilesDrag() {
        draggedSegment = nil
        draggedCorner = nil
        dragStartedParted = false
        dragStart = nil
        hideSnapGuides()
        // Handles kept for the drag's sake go now, or a line that changed its pages would leave one behind.
        needsLayout = true
        if let tiles { onTilesChange?(tiles, true) }
    }

    /// Even again, the panes gliding there rather than jumping: a line's double-click puts that whole line in the
    /// middle, as it always did; a corner's, both lines.
    private func evenOutTiles(_ axis: TileShape.Segment.Axis? = nil) {
        guard var shape = tiles else { return }
        switch axis {
        case .column: shape.snapColumnLine(in: 0, to: 0.5, whole: true)
        case .row: shape.snapRowLine(in: 0, to: 0.5, whole: true)
        case nil: shape.evenOut()
        }
        setTiles(shape, animated: true)
        onTilesChange?(shape, true)
    }

    var sidebarFrame: NSRect {
        // The column on its way out keeps its width, just past the window's edge.
        if columnSlides, !isFolded {
            return Self.mirrored(NSRect(x: bounds.minX - columnWidth, y: bounds.minY, width: columnWidth, height: bounds.height), in: bounds, if: sidebarOnRight)
        }
        if isFolded { return showsWidened ? floatingFrame : columnFrame }
        let frame = Self.sidebarFrame(in: bounds, width: dockedWidth, visible: chromeSidebarShown, revealed: sidebarRevealed, onRight: sidebarOnRight)
        guard let touchReach, !chromeSidebarShown else { return frame }
        // Under a finger: the card's far edge where the finger has it.
        let out = Self.sidebarFrame(in: bounds, width: sidebarWidth, visible: false, revealed: true, onRight: false)
        let pulled = NSRect(x: bounds.minX + touchReach - sidebarWidth, y: out.minY, width: sidebarWidth, height: out.height)
        return Self.mirrored(pulled, in: bounds, if: sidebarOnRight)
    }

    /// The folded column, docked along the window's edge.
    var columnFrame: NSRect { Self.sidebarFrame(in: bounds, width: columnWidth, visible: true, revealed: false, onRight: sidebarOnRight) }

    /// The sidebar out over the page. Hidden: the floating card, a frame's inset in. Folded: the column widened where
    /// it stands, from the window's edge and its whole height, so nothing in it moves (#1010).
    var floatingFrame: NSRect {
        isFolded ? Self.sidebarFrame(in: bounds, width: sidebarWidth, visible: true, revealed: false, onRight: sidebarOnRight)
            : Self.sidebarFrame(in: bounds, width: sidebarWidth, visible: false, revealed: true, onRight: sidebarOnRight)
    }

    /// The sidebar's frame: docked along the window's edge, floating a frame's inset in from it while slid out, or
    /// out of sight past that edge. `short`: floating at two thirds of the window's height (#538).
    static func sidebarFrame(in bounds: NSRect, width: CGFloat, visible: Bool, revealed: Bool, onRight: Bool,
                             short: Bool = shortFloatingSidebar) -> NSRect {
        let inset = Tokens.Metric.cardInset
        if visible { return mirrored(NSRect(x: bounds.minX, y: bounds.minY, width: width, height: bounds.height), in: bounds, if: onRight) }
        let x = bounds.minX + (revealed ? inset : -width - inset * 4)
        let y = short ? bounds.minY + round(bounds.height / 6) : bounds.minY + inset
        let height = short ? bounds.height - round(bounds.height / 6) * 2 : bounds.height - inset * 2
        return mirrored(NSRect(x: x, y: y, width: width, height: height), in: bounds, if: onRight)
    }

    /// Settings › Sidebar › Shorter floating sidebar (#538). Off by default.
    static var shortFloatingSidebar: Bool {
        get { UserDefaults.standard.bool(forKey: shortFloatingKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: shortFloatingKey)
            NotificationCenter.default.post(name: shortFloatingChanged, object: nil)
        }
    }
    static let shortFloatingKey = "ShortFloatingSidebar"
    static let shortFloatingChanged = Notification.Name("ShortFloatingSidebarChanged")

    /// Where a panel `width` wide goes beside the sidebar, a little way out over the page: right of it, or left of it
    /// when it's on the right (tab previews, the space editor, the icon picker).
    /// Beside what `row` stands in: the sidebar, whole, out over the page or folded to its column (#1010).
    func beside(_ row: NSView, width: CGFloat) -> CGFloat { besideSidebar(width: width) }

    func besideSidebar(width: CGFloat) -> CGFloat {
        let sidebar = sidebarContainer.frame
        return sidebarOnRight ? sidebar.minX - Tokens.Space.x2 - width : sidebar.maxX + Tokens.Space.x2
    }

    /// The resize handle, on the sidebar's page-facing edge.
    /// Glow frame while the sidebar is hidden: the window edge on the sidebar's side.
    static func attentionEdgeFrame(in bounds: NSRect, onRight: Bool) -> NSRect {
        AttentionEdge.frame(forPage: bounds, sidebarOnRight: onRight)
    }

    /// The band along the sidebar's edge that takes a drag, full height: well into the sidebar's empty strip beside its
    /// rows, a little into the page, and less on the right, where the page's scroll bar is (#362).
    static func resizeHandleFrame(in bounds: NSRect, sidebarWidth: CGFloat, onRight: Bool) -> NSRect {
        let inside = Tokens.Metric.sidebarDragReach, out = resizeHandlePageReach(onRight: onRight)
        return mirrored(NSRect(x: bounds.minX + sidebarWidth - inside, y: bounds.minY, width: inside + out, height: bounds.height), in: bounds, if: onRight)
    }

    /// The band over the popout's inner edge: the same reach either side of the card's edge, the card being inset in
    /// the window rather than flush. The page faces the card's inner side, `maxX` on the left and `minX` on the right.
    static func revealedResizeHandleFrame(card: NSRect, onRight: Bool) -> NSRect {
        let width = Tokens.Metric.resizeHandleWidth
        let edge = onRight ? card.minX : card.maxX
        return NSRect(x: edge - width / 2, y: card.minY, width: width, height: card.height)
    }

    static func resizeHandlePageReach(onRight: Bool) -> CGFloat { onRight ? Tokens.Metric.dragReach / 2 : Tokens.Metric.dragReach }

    /// The sidebar's edge across its handle: from the left, past the part over the sidebar, or the part over the page.
    static func resizeHandleLine(onRight: Bool) -> CGFloat { onRight ? resizeHandlePageReach(onRight: true) : Tokens.Metric.sidebarDragReach }

    /// The sidebar's width for a drag of its edge to `x`: how far that is from the window's edge it's on.
    static func reach(of x: CGFloat, in bounds: NSRect, onRight: Bool) -> CGFloat { onRight ? bounds.maxX - x : x - bounds.minX }

    /// Where the glass needs to be: only what you can see through. With the page meeting the sidebar, that's the
    /// sidebar alone; the page covers the rest, and a live blur under it would cost the window server a fresh blur
    /// of the whole window every frame the page changes (a video, an animation). Otherwise the whole window.
    override var glassFrame: NSRect {
        // The folded column widened stands on the same glass the open sidebar does, all of it, out and on the way
        // back (#1028).
        if showsWidened { return bounds }
        // The empty card shows the frame through it: glass under all of it. So do pages sliding in a space swipe.
        if card.showsFrame, !card.isHidden { return bounds }
        if pagesSliding { return bounds }
        // The Bookmarks Bar's row on the frame, across the top; on the page's card under the bar, it's covered.
        if bookmarksBarShown, !(chromeBarShown && barCoversFrame) { return bounds }
        // Edge to edge under the bar above the page, only the bar shows the frame, as in Zigzag Mini.
        if chromeBarShown, isEdgeToEdge, !card.isHidden { return topBarFrame }
        // Beside the sidebar, a bar on the page's card covers its row too; a bar on the frame needs glass under it.
        if chromeBarShown, !barCoversFrame { return bounds }
        // Liquid Glass reads all behind it: one shape always, or the sidebar's frost shifted as a swipe landed (#736).
        if windowGlass?.isClear == true { return bounds }
        // A split view's seam between its two pages shows the frame, and so does the one beside a side panel: glass
        // under all of it then.
        guard chromeSidebarShown, card.isAttached, !card.isHidden, !showsSidePanel, !sidePanelCloses,
              extraCards.allSatisfy({ $0.isHidden || $0.alphaValue == 0 }) else { return bounds }
        return Self.mirrored(NSRect(x: 0, y: 0, width: min(bounds.width, dockedWidth + max(Tokens.Radius.attached, PageCardView.attachedRadius(in: window)) * 2), height: bounds.height),
                             in: bounds, if: sidebarOnRight)
    }

    /// Set while something opaque with glass of its own covers the whole window (the tab overview): the window's
    /// glass rests and the pages under it are hidden, so neither costs anything while out of sight.
    var glassCovered = false {
        didSet {
            guard oldValue != glassCovered else { return }
            paneCards.forEach { $0.isCoveredOver = glassCovered }
            refreshGlassOcclusion()
        }
    }

    /// Nothing to see through: the page runs edge to edge, or the tab overview covers the window with its own glass.
    override var glassIsCovered: Bool { (!showsWidened && isEdgeToEdge && (!chromeBarShown || paintsTopBar) && (!bookmarksBarShown || paintsTopBar) && !card.isHidden && !card.showsFrame) || glassCovered }

    override func layout() {
        super.layout()
        reconcileAutohide()
        placeStrips(animated: false)
        layoutCards()
        layoutTopBar()
        if bookmarksBarShown { placeBookmarksBar() }
        // The bar down over a filled page in The Whole Screen: the page's corner button goes under it.
        let bar = topBarFrame
        for card in paneCards {
            card.coveredTop = isImmersive && topBarRevealed ? max(0, bar.maxY - (card.frame.minY + card.pageTop)) : 0
        }
        sidebarContainer.frame = sidebarFrame
        // Folded, the column widened over the page while the pointer rests on it, on the window's own ground (#1010).
        sidebarContainer.isFloating = !chromeSidebarShown && !leavesDocked && !columnSlides
        sidebarContainer.sidebar.dockedColumnWidth = columnWidth
        sidebarContainer.sidebar.isFolded = showsColumn
        sidebarContainer.sidebar.isWidened = showsWidened
        sidebarContainer.sidebar.tucksBack = columnState == .tucking
        restoreWidenedCut()
        // Docked beside the bar above the page, the sidebar's top row stays on the bar's middle line.
        sidebarContainer.sidebar.topRowDrop = sidebarTopRowDrop
        // The popout's inner edge takes the pointer too: its card is inset, so the band follows the card (#431).
        resizeHandle.frame = isSidebarFloatingVisible
            ? Self.revealedResizeHandleFrame(card: floatingFrame, onRight: sidebarOnRight)
            : Self.resizeHandleFrame(in: bounds, sidebarWidth: dockedWidth, onRight: sidebarOnRight)
        resizeHandle.line = Self.resizeHandleLine(onRight: sidebarOnRight)
        resizeHandle.isHidden = !chromeSidebarShown && !sidebarRevealed && !isDraggingSidebarEdge
        // With the sidebar hidden, the glow goes on the window edge, not at the resize handle, which would sit inside
        // the page.
        attentionEdge.frame = Self.attentionEdgeFrame(in: bounds, onRight: sidebarOnRight)
        attentionEdge.isOnRight = sidebarOnRight
        let waiting = waitingTabs
        attentionEdge.waiting = waiting.count
        attentionEdge.isHidden = chromeSidebarShown || waiting.isEmpty
        if isGrabberShown { placeGrabber() }
        refreshGrabber()
        overlay.frame = bounds
        refreshTopBarPeek()
        if inPageMiniOwner != nil {
            inPageMiniDim?.frame = cardFrame
            inPageMiniDim?.isHidden = emptyPane != nil
            onInPageMiniLayout?(cardFrame)
        }
        refreshTopBarGrip()
        onLayoutChange?()
    }

    /// Full screen with the frame on: the page runs edge to edge while the sidebar is hidden, so the frame comes and
    /// goes with the sidebar, and the bar above the page moves down and up by its inset as it does.
    private var frameComesWithSidebar: Bool { !Self.isBorderless && isInFullScreen }

    /// Tabs with a waiting question that nothing shows (background tab, hidden window); the glow is for them.
    private var waitingTabs: [Tab] {
        // Asked on every layout pass, and nearly always nothing waits: no walk through every tab's panes then.
        guard PendingQuestions.total > 0,
              let tabs = (window?.windowController as? BrowserWindowController)?.tabManager.allTabs else { return [] }
        let host = window?.windowController as? PromptHost
        let visible = window?.isVisible == true
        return tabs.filter { PendingQuestions.hasPending(tabID: $0.id) && PendingQuestions.waits(tabID: $0.id, isFront: host?.promptShows($0) ?? false, windowVisible: visible) }
    }

    #if DEBUG
    var debugWaitingTabs: [Tab] { waitingTabs }
    #endif

    /// How far down the docked sidebar's top row sits, to stay on the middle line of the bar above the page. Not
    /// where the frame comes and goes with the sidebar: there the row would move as the sidebar is shown, and its
    /// toggle, the one thing you reach for in that corner, stays where it is with the sidebar hidden.
    var sidebarTopRowDrop: CGFloat {
        chromeBarShown && barHoldsAddress && !sidebarContainer.isFloating && !frameComesWithSidebar ? topBarFrame.minY : 0
    }

    /// Moves the bar and the page's top by `offset`; only Autohide may put it away (#359). `kept` is how much of the
    /// move the page scrolls back by, so its content stays where it is on screen (#645).
    func setBarOffset(_ offset: CGFloat, animated: Bool, kept: CGFloat = 0, completion: (@MainActor () -> Void)? = nil) {
        var done = completion
        defer { done?() }
        guard showsTopBar else { return }
        guard tiles == nil else {
            // A split moves each pane's own bar; only Autohide may put it away.
            let target = autohidesBar && barHoldsAddress ? max(0, offset) : 0
            for index in 0..<autohidePaneCount {
                setAutohideOffset(min(target, autohideTravel(at: index)), at: index)
            }
            return
        }
        let limit = maxBarOffset
        var target = min(max(offset, 0), limit)
        if target > 0, !(autohidesBar && barHoldsAddress) { target = 0 }
        guard abs(target - barOffset) > 0.01 else { return }
        let was = barOffset
        func placeBar() {
            barOffset = target
            needsLayout = true
            layoutSubtreeIfNeeded()
            refreshGlassFrame()
            refreshGlassOcclusion()
        }
        // While scrolling, the gesture drives each frame. Only a settling animation needs snapshots.
        guard animated, window != nil, !Tokens.Motion.reduceMotion else { placeBar(); return }
        // The Bookmarks Bar's row is under the bar and travels with it.
        let strips: [NSView] = bookmarksBarShown ? [topBar, bookmarksBar] : [topBar]
        let oldFrames = strips.map(\.frame)
        let cards = paneCards.filter { !$0.isHidden }
        let oldTops = cards.map(\.pageTopForBar)
        placeBar()
        let newFrames = strips.map(\.frame)
        // The bar and the page travel together, so nothing is left behind as a hole.
        let curve = Tokens.Motion.Role.drawer.curve(entering: target < was)
        Tokens.Motion.withoutAnimation { for (strip, frame) in zip(strips, oldFrames) { strip.frame = frame } }
        done = nil
        Tokens.Motion.animate(curve, evenFromKeyboard: true, moves: true, {
            // As the page does, from where it's drawn: a scroll on the way moves the two by as much (#1059).
            for (strip, frame) in zip(strips, newFrames) { Tokens.Motion.glide(strip, to: frame, duration: curve.duration, timing: curve.timing) }
            for (card, top) in zip(cards, oldTops) { card.slidePage(fromTop: top, with: curve, kept: kept) }
        }, completion: { [weak self] in
            self?.needsLayout = true
            completion?()
        })
    }

    /// Fully away (`true`) or fully there (`false`), for the setting and the sidebar's toggle.
    func setBarPutAway(_ putAway: Bool, animated: Bool) {
        setBarOffset(putAway ? maxBarOffset : 0, animated: animated)
    }

    /// How far one pane's bar is out now: the window's own bar for one page, its own in a split.
    func autohideOffset(at index: Int) -> CGFloat {
        guard tiles != nil else { return barOffset }
        guard paneBarOffsets.indices.contains(index) else { return 0 }
        // A scroll report can arrive between showing bookmarks and laying out the new row.
        if paneBarOffsets[index] > 0, bookmarksBarShown, barPanes(tileFrames, zoomed: zoomedPane).contains(index) { return 0 }
        return paneBarOffsets[index]
    }

    /// One pane's travel: out of the window for a strip in the row, its own height for one on its card.
    func autohideTravel(at index: Int) -> CGFloat {
        guard tiles != nil else { return maxBarOffset }
        guard paneCards.indices.contains(index) else { return 0 }
        // A strip Settings keeps away (#659) has no room on its card to give.
        if paneCards[index].stripFloats, !paneCards[index].liftsHeader { return 0 }
        guard cardsForBar.contains(where: { $0 === paneCards[index] }) else { return PaneHeaderView.height }
        // A shared bookmarks row cannot follow one strip without moving the neighboring pane.
        // Keep the strips above it in place, so neither page can slide underneath the bookmarks.
        return bookmarksBarShown ? 0 : topBarFrame.maxY
    }

    /// Keeps Autohide's offsets against the travel they were set in when that travel changes: a bar fully away
    /// stays fully away (Top bar size, the Sidebar's scale, a display's notch, the window's chrome), and one
    /// part way out stays where the page left it, pulled in if the travel shrank. Every split pane's bar does.
    private func reconcileAutohide() {
        let travel = maxBarOffset
        if let lastBarTravel, abs(travel - lastBarTravel) > 0.01 {
            barOffset = Self.offsetKept(barOffset, from: lastBarTravel, to: travel)
        } else {
            barOffset = min(barOffset, travel)
        }
        lastBarTravel = travel

        ensurePaneBarOffsets()
        let travels = (0..<autohidePaneCount).map { autohideTravel(at: $0) }
        if lastPaneTravels.count == travels.count {
            for index in travels.indices {
                paneBarOffsets[index] = abs(travels[index] - lastPaneTravels[index]) > 0.01
                    ? Self.offsetKept(paneBarOffsets[index], from: lastPaneTravels[index], to: travels[index])
                    : min(paneBarOffsets[index], travels[index])
            }
        }
        lastPaneTravels = travels
    }

    /// An offset kept against `travel` when its bar's travel was `before`: fully away stays fully away, anything
    /// else is pulled in.
    private static func offsetKept(_ offset: CGFloat, from before: CGFloat, to travel: CGFloat) -> CGFloat {
        guard offset > 0 else { return 0 }
        guard before > 0, offset >= before - 0.5 else { return min(offset, travel) }
        return travel
    }

    /// A framed bar keeps moving past the card's top. Only the part within the card changes
    /// the page's room (`pageArea`, `paneCardLayout`).
    func pageRise(from old: CGFloat, to new: CGFloat) -> CGFloat {
        let rise = topBarGeometry.height + bookmarksRowTravel
        let change = min(new, rise) - min(old, rise)
        return tiles == nil ? card.pageRise(forRoomChange: change) : change
    }

    /// Moves one pane's bar in a split, its page following by the same amount. The other panes keep their bars.
    func setAutohideOffset(_ offset: CGFloat, at index: Int) {
        guard tiles != nil else { setBarOffset(offset, animated: false); return }
        guard paneCards.indices.contains(index) else { return }
        ensurePaneBarOffsets()
        let target = min(max(offset, 0), autohideTravel(at: index))
        guard abs(target - paneBarOffsets[index]) > 0.01 else { return }
        paneBarOffsets[index] = target
        needsLayout = true
        layoutSubtreeIfNeeded()
        refreshGlassFrame()
        refreshGlassOcclusion()
        // A split's row changes together; only the single-page bar (setBarOffset) animates.
    }

    private func ensurePaneBarOffsets() {
        let count = autohidePaneCount
        guard paneBarOffsets.count != count else { return }
        paneBarOffsets = Array(repeating: 0, count: count)
    }

    /// The pane under a point in own coordinates; one page is everywhere.
    func paneIndex(at point: NSPoint) -> Int? {
        guard tiles != nil else { return bounds.contains(point) ? 0 : nil }
        let targets = tileTargets
        return targets.firstIndex { $0.contains(point) }
    }

    /// Whether `point` is in the band at the window's top that a pane's Autohide bar, and its Bookmarks Bar row, left.
    func isWhereBarWent(_ point: NSPoint) -> Bool {
        guard showsTopBar, let index = paneIndex(at: point) else { return false }
        let offset = autohideOffset(at: index), travel = autohideTravel(at: index)
        guard offset > 0.5, travel == maxBarOffset else { return false }
        return point.y >= travel - offset && point.y < travel
    }

    /// Whether the pointer is on what shows of one pane's own bar, wherever Autohide has it: its strip in the row, or
    /// the strip on its card.
    func autohideBarContains(_ point: NSPoint, at index: Int) -> Bool {
        var bar = topBarFrame.offsetBy(dx: 0, dy: -autohideOffset(at: index))
        // On a framed page the very edge that brought the bar back lies above it. Keep it there
        // through the rest of the scroll, just as on a borderless page.
        if bar.minY > 0, !isInFullScreen {
            bar.size.height += bar.minY
            bar.origin.y = 0
        }
        guard tiles != nil else {
            return bar.contains(point) || (bookmarksBarShown && bookmarksBar.frame.contains(point))
        }
        guard paneCards.indices.contains(index) else { return false }
        if cardsForBar.contains(where: { $0 === paneCards[index] }) {
            let pane = tileFrames.indices.contains(index) ? tileFrames[index] : .zero
            return bar.contains(point) && point.x >= pane.minX && point.x <= pane.maxX
        }
        let header = paneCards[index].header
        guard header.superview != nil else { return false }
        // What has slid past the card's top is out of sight.
        return header.convert(header.bounds, to: self).intersection(paneCards[index].frame).contains(point)
    }

    private func layoutTopBar() {
        guard laysOutBar else { return }
        let page = pageAreaFrame
        placeTopBar()
        // Beside it, the sidebar's favorites and tabs start under the bar's place, wherever Autohide has it.
        let content = showsTopBar && barHoldsAddress && !isImmersive ? topBarFrame.maxY : page.minY
        if chromeSidebarShown { sidebarContainer.sidebar.contentTop = content - sidebarFrame.minY }
    }

    /// The address's end is over the page's card, the bar being its top: not beside an extension's side panel, where
    /// it runs on over the panel.
    private var addressEndsOnCard: Bool { paintsTopBar && !showsSidePanel }

    /// The bar's controls run from the page's left edge to its right: at the frame's inset, or just inside the
    /// window's edges when the page meets them.
    private func placeTopBar() {
        let bar = topBarSlideFrame ?? topBarPlacementFrame
        topBar.frame = bar
        // Mid-slide the controls sit where the bar will be; moved by Autohide, they go with the bar.
        topBar.rowTop = barOffset > 0 || barBounce > 0 ? 0 : topBarFrame.minY - bar.minY
        (topBar.leadingInset, topBar.trailingInset) = TopBarView.insets(bar: bar, page: pageAreaFrame, window: bounds, onCard: addressEndsOnCard,
                                                                        toolsLead: paintsTopBar && !topBar.holdsAddress)
        // Center the site pill over the page, as in split panes.
        topBar.addressCenter = pageAreaFrame.midX - bar.minX
        let frames = tileFrames
        let over = liftedCards.map { lifted in paneCards.firstIndex { $0 === lifted }.flatMap { frames.indices.contains($0) ? frames[$0] : nil } ?? frames[0] }
        topBar.setStrips(liftedCards.map(\.header), panes: over.map { ($0.minX - bar.minX)...max($0.minX, $0.maxX) - bar.minX })
        // Each strip travels with its own pane's Autohide, up out of the row while the rest stay.
        topBar.stripOffsets = liftedCards.map { card in
            guard let index = paneCards.firstIndex(where: { $0 === card }) else { return 0 }
            return autohideOffset(at: index)
        }
        for lifted in liftedCards { lifted.header.isOnCard = splitJoinsBar }
        topBar.stripInset = TopBarView.edgeInset(page: cardFrame, window: bounds)
    }

    // MARK: Top bar grip

    func beginTopBarResize(at point: NSPoint) {
        guard !topBar.grip.isHidden else { return }
        // A new press takes over a live settle where the bar is shown now, not where it was headed.
        cancelTopBarSettle()
        layoutSubtreeIfNeeded()
        let start = displayedTopBarHeight
        let geometry = topBar.barGeometry
        topBarDrag = (height: start, y: point.y, fromCollapsed: false)
        topBar.grip.targetCollapsed = false
        topBar.previewHeight = start
        topBar.grip.offersBookmarksBar = false
        topBar.grip.isDragging = true
        topBar.grip.targetSize = TopBarSize.nearest(to: start, in: geometry)
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    func beginCollapsedTopBarResize(at point: NSPoint) {
        guard isTopBarCollapsed, topBarDrag == nil else { return }
        topBarDrag = (height: topBar.barGeometry.compactHeight - TopBarCollapseDrag.threshold, y: point.y, fromCollapsed: true)
    }

    func resizeTopBar(to point: NSPoint) {
        guard let drag = topBarDrag else { return }
        let geometry = topBar.barGeometry
        let dy = point.y - drag.y
        if drag.fromCollapsed {
            // Cross the threshold once to enter at Compact. Returning to the press point cancels.
            if isRevealingCollapsedTopBar {
                if dy <= 0 {
                    isRevealingCollapsedTopBar = false
                    topBar.previewHeight = nil
                    clearTopBarGrip()
                    (window?.windowController as? BrowserWindowController)?.placeAddress()
                    return
                }
            } else {
                guard dy >= TopBarCollapseDrag.threshold else { return }
                isRevealingCollapsedTopBar = true
                topBar.previewHeight = geometry.compactHeight
                (window?.windowController as? BrowserWindowController)?.placeAddress()
                topBar.grip.isDragging = true
            }
        }
        let raw = drag.height + dy
        let height = min(geometry.fullHeight, max(geometry.compactHeight, raw))
        let offers = !bookmarksBarShown && !isImmersive && raw - geometry.fullHeight >= Self.bookmarksPullThreshold
        topBar.previewHeight = height
        topBar.grip.targetSize = TopBarSize.nearest(to: height, in: geometry)
        topBar.grip.targetCollapsed = !drag.fromCollapsed && raw <= geometry.compactHeight - TopBarCollapseDrag.threshold && canCollapseTopBar
        topBar.grip.offersBookmarksBar = offers
        needsLayout = true
        layoutSubtreeIfNeeded()
        (window?.windowController as? BrowserWindowController)?.layoutTrafficLights()
    }

    func endTopBarResize(at point: NSPoint? = nil) {
        // A reversal can cross a threshold after the last drag event.
        if let point { resizeTopBar(to: point) }
        guard let drag = topBarDrag else { return }
        topBarDrag = nil
        if drag.fromCollapsed && !isRevealingCollapsedTopBar { return }
        if topBar.grip.targetCollapsed && canCollapseTopBar {
            topBar.previewHeight = nil
            clearTopBarGrip()
            // Re-grabbing a pull-out during its snap leaves other windows collapsed.
            if isRevealingCollapsedTopBar {
                isRevealingCollapsedTopBar = false
                (window?.windowController as? BrowserWindowController)?.placeAddress()
            } else {
                BrowserRootView.topBarCollapsed = true
                (window?.windowController as? BrowserWindowController)?.showTopBarCollapseToast()
            }
            return
        }
        let geometry = topBar.barGeometry
        let pulls = topBar.grip.offersBookmarksBar && !bookmarksBarShown && !isImmersive
        topBar.grip.offersBookmarksBar = false
        if pulls {
            BookmarksBar.isShown = true
            // A standalone root has no window controller observing the setting.
            if !showsBookmarksBar { showsBookmarksBar = true }
        }
        let height = topBar.previewHeight ?? drag.height
        settleTopBar(to: TopBarSize.nearest(to: height, in: geometry), from: height)
    }

    private func clearTopBarGrip() {
        topBar.grip.isDragging = false
        topBar.grip.targetSize = nil
        topBar.grip.offersBookmarksBar = false
        topBar.grip.targetCollapsed = false
    }

    func resetTopBarSize() {
        topBar.grip.targetCollapsed = false
        topBarDrag = nil
        topBar.grip.offersBookmarksBar = false
        settleTopBar(to: .full, from: topBar.previewHeight ?? topBar.frame.height)
    }

    func setTopBarSize(_ size: TopBarSize) {
        cancelTopBarSettle()
        topBarDrag = nil
        topBar.previewHeight = nil
        TopBarView.size = size
        clearTopBarGrip()
        topBar.grip.currentSize = size
        if isRevealingCollapsedTopBar {
            isRevealingCollapsedTopBar = false
            BrowserRootView.topBarCollapsed = false
        }
        needsLayout = true
        layoutSubtreeIfNeeded()
        (window?.windowController as? BrowserWindowController)?.layoutTrafficLights()
    }

    private func settleTopBar(to size: TopBarSize, from start: CGFloat?) {
        cancelTopBarSettle()
        let geometry = topBar.barGeometry
        let from = start ?? topBar.previewHeight ?? topBar.frame.height
        let to = geometry.height(for: size)
        let duration = TopBarSettle.duration(reduceMotion: Tokens.Motion.reduceMotion || window == nil)
        if duration == 0 || abs(to - from) <= 0.5 {
            setTopBarSize(size)
            return
        }
        topBarSettleFrom = from
        topBarSettleTo = to
        topBarSettleStart = nil
        topBarSettleSize = size
        topBar.previewHeight = from
        topBar.grip.isDragging = true
        topBar.grip.targetSize = size
        let link = displayLink(target: self, selector: #selector(stepTopBarSettle(_:)))
        link.add(to: .main, forMode: .common)
        topBarSettleLink = link
    }

    @objc private func stepTopBarSettle(_ link: CADisplayLink) {
        advanceTopBarSettle(to: CACurrentMediaTime())
    }

    /// The bar's height as it is shown: its presentation height while it moves in Core Animation, else its frame.
    private var displayedTopBarHeight: CGFloat {
        if let layer = topBar.layer, let shown = layer.presentation(), layer.animationKeys()?.isEmpty == false {
            return shown.bounds.height
        }
        return topBar.frame.height
    }

    private func advanceTopBarSettle(to now: TimeInterval) {
        guard let size = topBarSettleSize else {
            cancelTopBarSettle()
            return
        }
        if topBarSettleStart == nil { topBarSettleStart = now }
        let start = topBarSettleStart ?? now
        let duration = TopBarSettle.duration(reduceMotion: false)
        if now >= start + duration {
            setTopBarSize(size)
            return
        }
        let progress = max(0, (now - start) / duration)
        let eased = Tokens.Motion.Role.state.curve().progress(at: progress)
        let height = TopBarSettle.height(from: topBarSettleFrom, to: topBarSettleTo, progress: eased)
        topBar.previewHeight = height
        needsLayout = true
        layoutSubtreeIfNeeded()
        (window?.windowController as? BrowserWindowController)?.layoutTrafficLights()
    }

    private func cancelTopBarSettle() {
        topBarSettleLink?.invalidate()
        topBarSettleLink = nil
        topBarSettleStart = nil
        topBarSettleSize = nil
    }

    #if DEBUG
    var debugIsSettlingTopBar: Bool { topBarSettleLink != nil }

    /// Advances a live settle to `now` without waiting for a display frame.
    func debugAdvanceTopBarSettle(to now: TimeInterval) { advanceTopBarSettle(to: now) }
    #endif

    func finishTopBarSettle() {
        if let size = topBarSettleSize { setTopBarSize(size) }
    }

    func refreshTopBarGrip(geometry injected: TopBarGeometry? = nil) {
        let grip = topBar.grip
        let geometry = injected ?? topBar.barGeometry
        let gripFrame = topBar.convert(TopBarGripView.frame(in: topBar.bounds), to: self)
        let covered = sidebarContainer.frame.intersects(gripFrame)
        let offset = (0..<autohidePaneCount).contains { autohideOffset(at: $0) > 0.5 }
        grip.isHidden = !chromeBarShown || offset || !geometry.canResize || covered || !topBar.holdsAddress
        grip.currentSize = TopBarView.size
    }

    // MARK: Top bar peek

    /// Reveals the peek when `point` (root coordinates) is in its small hover region or on it; leaving hides it.
    func updateTopBarPeek(at point: NSPoint?) {
        guard canShowTopBarPeek, let point else {
            hideTopBarPeek()
            return
        }
        peekPointer = point
        refreshTopBarPeek()
    }

    /// Hides the peek and forgets the pointer that revealed it.
    func hideTopBarPeek() {
        peekPointer = nil
        let wasHidden = topBarPeek.isHidden
        topBarPeek.isHidden = true
        if !wasHidden { window?.invalidateCursorRects(for: topBarPeek) }
    }

    /// Positions the peek over the would-be bar and shows it only while the pointer rests in its small region.
    func refreshTopBarPeek() {
        guard canShowTopBarPeek else {
            if peekPointer != nil || !topBarPeek.isHidden { hideTopBarPeek() }
            return
        }
        let bar = topBarFrame
        let frame = TopBarPeek.frame(in: bounds, bar: bar)
        let moved = topBarPeek.frame != frame
        if moved { topBarPeek.frame = frame }
        let hover = TopBarPeek.hoverFrame(in: bounds, bar: bar)
        let shows = peekPointer.map { hover.contains($0) || frame.contains($0) } == true
        let wasHidden = topBarPeek.isHidden
        topBarPeek.isHidden = !shows
        if wasHidden != topBarPeek.isHidden || (moved && shows) { window?.invalidateCursorRects(for: topBarPeek) }
    }

    /// VoiceOver sees the peek's button while the bar is collapsed, before any pointer hover.
    override func accessibilityChildren() -> [Any]? {
        let children = super.accessibilityChildren() ?? []
        guard canShowTopBarPeek, topBarPeek.isHidden else { return children }
        return children + [topBarPeekElement]
    }

    /// A menu or VoiceOver press preserves the preset even when both heights are equal.
    func restoreCollapsedTopBar() {
        guard isTopBarCollapsed else { return }
        hideTopBarPeek()
        topBarDrag = nil
        BrowserRootView.topBarCollapsed = false
    }

    // MARK: Split view under the bar

    /// The cards whose strips are up in the bar's row now.
    private var liftedCards: [PageCardView] = []
    private var stripFades = 0

    /// Under the bar above the page, a split's strips are the bar: each pane's moves up into the bar's row, over its
    /// pane, and the bar's own back, forward, reload and address, which would belong to neither page, step aside.
    /// Stacked, the top pane's goes up; the bottom one keeps its own on its card. In a tile group, the panes along
    /// the top, left to right. A pane enlarged over the rest takes its strip with it, on its card.
    private var cardsForBar: [PageCardView] {
        guard tiles != nil else { return [] }
        return barPanes(tileFrames, zoomed: zoomedPane).map { paneCards[$0] }
    }

    /// Which panes of a split laid out as `frames` have their strips up in the bar's row, left to right.
    private func barPanes(_ frames: [NSRect], zoomed: Int?) -> [Int] {
        guard chromeBarShown else { return [] }
        let top = cardFrame.minY
        return frames.indices.filter { frames[$0].minY <= top + 0.5 && $0 != zoomed }.sorted { frames[$0].minX < frames[$1].minX }
    }

    /// Whether the bar's own controls have stepped aside for the panes' strips: in split view under the bar, also
    /// while the zoomed pane (stacked, the top one) has taken the only strip up there back to its card.
    private(set) var stripsInBar = false

    /// Moves the strips up into the bar or gives them back to their cards. Into a split or out of one, the bar holds
    /// still and its own controls and the strips cross-fade in place as the panes slide (the first pane's back, forward
    /// and reload come in where the bar's were); anything else changes at once.
    private func placeStrips(animated: Bool) {
        let bare = emptyPane.map { paneCards[$0] }
        let cards = cardsForBar.filter { $0 !== bare }
        // A split's pages each have their own controls: the bar's stay out the whole time, zoomed or not.
        let stepsAside = chromeBarShown && tiles != nil
        guard cards != liftedCards || stepsAside != stripsInBar else { return }
        let entering = stepsAside && !stripsInBar, leaving = !stepsAside && stripsInBar
        liftedCards = cards
        stripsInBar = stepsAside
        stripFades += 1
        let fade = stripFades
        for card in cards { card.liftsHeader = true }
        placeTopBar()
        let given = paneCards.filter { $0.liftsHeader && !cards.contains($0) }
        let own = topBar.ownControls
        guard animated, entering || leaving, window != nil, !Tokens.Motion.reduceMotion else {
            Tokens.Motion.withoutAnimation {
                given.forEach { $0.liftsHeader = false }
                cards.forEach { $0.header.alphaValue = $0.headerAlpha }
                own.forEach { $0.alphaValue = 1; $0.isHidden = stepsAside }
            }
            return
        }
        Tokens.Motion.withoutAnimation {
            if entering { cards.forEach { $0.header.alphaValue = 0 } } else { own.forEach { $0.alphaValue = 0; $0.isHidden = false } }
            topBar.layoutSubtreeIfNeeded()
        }
        Tokens.Motion.animate(Tokens.Motion.snappy, evenFromKeyboard: true, {
            for card in cards { card.header.animator().alphaValue = card.headerAlpha }
            for card in given { card.header.animator().alphaValue = 0 }
            for view in own { view.animator().alphaValue = entering ? 0 : 1 }
        }, completion: {
            // Not if another change took over meanwhile: that one settles it.
            guard self.stripFades == fade else { return }
            given.forEach { $0.liftsHeader = false }
            if entering { own.forEach { $0.isHidden = true; $0.alphaValue = 1 } }
        })
    }

    /// Where a click picks a pane in split view: the pane, and its strip up in the bar.
    var paneTargets: (left: NSRect, right: NSRect?) {
        let targets = tileTargets
        return (targets[0], targets.count > 1 ? targets[1] : nil)
    }

    /// The same for every pane, in the group's order.
    var tileTargets: [NSRect] {
        let frames = tileFrames
        guard stripsInBar else { return frames }
        let top = topBarFrame.minY
        return frames.indices.map { i in
            let pane = frames[i]
            guard liftedCards.contains(where: { $0 === paneCards[i] }) else { return pane }
            return NSRect(x: pane.minX, y: top, width: pane.width, height: pane.maxY - top)
        }
    }

    /// While the sidebar slides, the bar holds still over both where it was and where it's going, and only its
    /// controls move: a view gliding inside one that's moving too can't keep them in step.
    private var topBarSlideFrame: NSRect?
    private var topBarSlides = 0

    /// Under the bar above the page, the sidebar leaves as it sat, part of the window's frame like the bar, rather
    /// than as a floating card whose edge would cut across the bar; it floats once it's out of sight.
    private var leavesDocked = false

    /// What a drag of the sidebar's edge to `x` from the window's edge leaves (#737): hidden short of half the column,
    /// compact until the full toolbar fits, then the whole sidebar.
    static func dragForm(at x: CGFloat) -> SidebarForm {
        let column = Tokens.Sidebar.foldedWidth
        if x < column / 2 { return .hidden }
        return Tokens.Space.snap(x) < Tokens.Metric.sidebarMinWidth ? .folded : .full
    }

    /// A new or restored window's sidebar, before it shows: `folded` nil keeps the one the last drag left.
    func restoreSidebar(shown: Bool, folded: Bool?) {
        if let folded { foldsToIcons = folded }
        sidebarVisible = shown
        // A window folded when the closed form came (#1028) keeps folding: nothing changes for it.
        if shown, foldsToIcons, !SidebarClosedForm.isStored(in: Self.defaults) { Self.closedForm = .folded }
        refreshSidebarIconPrefetch()
    }

    /// What closing the sidebar gives, folded or hidden (Settings › Sidebar › When the sidebar is closed, #1028).
    static var closedForm: SidebarForm {
        get { SidebarClosedForm.stored(in: defaults) == .folded ? .folded : .hidden }
        set {
            guard newValue != .full else { return }
            let form: SidebarClosedForm = newValue == .folded ? .folded : .hidden
            let changed = !SidebarClosedForm.isStored(in: defaults) || SidebarClosedForm.stored(in: defaults) != form
            form.store(in: defaults)
            if changed { NotificationCenter.default.post(name: closedFormChanged, object: nil) }
        }
    }
    static let closedFormChanged = Notification.Name("SidebarClosedFormChanged")

    /// Settings › Sidebar › When the sidebar is closed: every window closed the other way closes this way now.
    static func chooseClosedForm(_ form: SidebarForm) {
        closedForm = form
        NotificationCenter.default.post(name: closedFormChosen, object: nil)
    }
    static let closedFormChosen = Notification.Name("SidebarClosedFormChosen")

    /// The closed form chosen in Settings: a window closed the other way closes this way now; an open one stays.
    func followClosedForm() {
        guard !isImmersive, sidebarForm != .full, sidebarForm != Self.closedForm else { return }
        setSidebarForm(Self.closedForm, animated: true)
    }

    /// ⌃S and the toggle (#1028): open, closed to the form When the sidebar is closed picks; closed, open.
    func toggleSidebarShown(animated: Bool) {
        setSidebarForm(sidebarForm == .full ? Self.closedForm : .full, animated: animated)
    }

    /// A form picked in View › Sidebar or the toggle's menu, or left by a drag: folded or hidden, it's the closed form
    /// from then on (#1028).
    func chooseSidebarForm(_ form: SidebarForm, animated: Bool) {
        setSidebarForm(form, animated: animated)
        if form != .full { Self.closedForm = form }
    }

    /// The sidebar whole, folded or hidden. Between whole and folded the new one is in place at once and the page's
    /// edge glides to it; the column slides in and out of sight as the whole sidebar does.
    func setSidebarForm(_ form: SidebarForm, animated: Bool) {
        guard form != sidebarForm else { return }
        let from = sidebarForm
        // Hidden with the pointer at the edge (a drag that hid it, a click on the toggle there): the edge waits for it
        // to leave first. Anywhere else, the edge brings the sidebar out as always.
        if form == .hidden { edgeWaitsForLeave = pointer.map { edgeZone.opens(at: $0) || edgeZone.meetsLeaving(at: $0) } ?? false }
        onFormChange?(form)
        switch (from, form) {
        case (.full, .folded), (.folded, .full):
            refold(form == .folded, animated: animated)
        case (.full, .hidden), (.hidden, .full):
            foldsToIcons = false
            slideWholeSidebar(form == .full, animated: animated)
        case (.folded, .hidden), (.hidden, .folded):
            foldsToIcons = true
            slideColumn(in: form == .folded, animated: animated)
        default: break
        }
        refreshSidebarIconPrefetch()
    }

    /// The sidebar's missing icons load only while it shows, or while its card is out over the page.
    private func refreshSidebarIconPrefetch() {
        let sidebar = sidebarContainer.sidebar
        sidebar.setVisibleForPrefetch(chromeSidebarShown || sidebarRevealed)
        sidebar.refreshVisibleIconPrefetch()
    }
    /// While a refold tells what rides along: the sidebar never leaves, so the lights go straight to their place.
    private(set) var isRefolding = false
    /// The form is about to change: what hangs from the sidebar (the peeking row, a name) goes first.
    var onFormChange: ((SidebarForm) -> Void)?

    /// Whole to the column or back: the new one in place at once, the page's edge gliding to it.
    private func refold(_ folds: Bool, animated: Bool) {
        columnSlideEnds = nil
        foldsToIcons = folds
        leaveFloating()
        sidebarContainer.sidebar.isFolded = isFolded
        sidebarContainer.isFloating = false
        guard animated, !Tokens.Motion.reduceMotion, !isImmersive else {
            needsLayout = true
            layoutSubtreeIfNeeded()
            refreshGlassFrame()
            refreshGlassOcclusion()
            return
        }
        let oldBar = topBar.frame, oldControls = topBar.controlPositions, oldBookmarks = bookmarksBar.places
        topBarSlides += 1
        let slide = topBarSlides
        let curve = folds ? Tokens.Motion.edgeTuck : Tokens.Motion.edgeSlide
        Tokens.Motion.withoutAnimation { sidebarContainer.frame = sidebarFrame }
        if barOnScreen {
            topBarSlideFrame = (topBarSlideFrame ?? oldBar).union(topBarFrame)
            placeTopBar()
        }
        isRefolding = true
        onSlide?(curve.duration, curve.timing)
        isRefolding = false
        refreshGlassFrame()
        refreshGlassOcclusion()
        if topBarSlideFrame != nil { topBar.slideControls(from: oldControls, curve: curve) }
        slideBookmarks(from: oldBookmarks, curve: curve)
        Tokens.Motion.animate(curve, evenFromKeyboard: true, moves: true, {
            if self.topBarSlideFrame == nil, self.barOnScreen { self.topBar.animator().frame = self.topBarFrame }
            let frames = self.tileFrames
            self.card.animator().frame = self.cardViewFrame(frames[0], at: 0)
            self.emptyHint.animator().frame = Self.markFrame(in: frames[0])
            self.placeEmptySearch(over: frames[0], gliding: true)
            for i in frames.indices.dropFirst() { self.paneCards[i].animator().frame = self.cardViewFrame(frames[i], at: i) }
            if self.showsSidePanel { self.sidePanel.animator().frame = self.sidePanelFrame }
        }, completion: {
            if self.topBarSlideFrame != nil, self.topBarSlides == slide { self.topBarSlideFrame = nil }
            self.needsLayout = true
        })
    }

    /// The column slides out past the window's edge as the page's edge goes to it, or in as the page makes room.
    private func slideColumn(in shows: Bool, animated: Bool) {
        let oldSidebar = sidebarContainer.frame
        let oldBar = topBar.frame, oldControls = topBar.controlPositions, oldBookmarks = bookmarksBar.places
        topBarSlides += 1
        let slide = topBarSlides
        sidebarVisible = shows
        leaveFloating()
        sidebarContainer.sidebar.isFolded = true
        sidebarContainer.isFloating = false
        guard animated, !Tokens.Motion.reduceMotion, !isImmersive else {
            columnSlideEnds = nil
            for pageCard in paneCards {
                pageCard.isAttached = chromeSidebarShown && Self.isBorderless
                pageCard.setEdgeToEdge(isEdgeToEdge, duration: 0)
            }
            needsLayout = true
            layoutSubtreeIfNeeded()
            refreshGlassFrame()
            refreshGlassOcclusion()
            return
        }
        let curve = shows ? Tokens.Motion.edgeSlide : Tokens.Motion.edgeTuck
        columnSlideEnds = Date().addingTimeInterval(curve.duration + 0.05)
        let target = sidebarFrame
        let duration = Self.together {
            Tokens.Motion.withoutAnimation { sidebarContainer.frame = target }
            // In from just past the window's edge; out from where it stood.
            let from = shows ? (sidebarOnRight ? columnWidth : -columnWidth) : oldSidebar.minX - target.minX
            return Tokens.Motion.slide(sidebarContainer, fromOffsetX: from, curve: curve, fromKeyboard: true)
        }
        if barOnScreen, duration > 0 {
            topBarSlideFrame = (topBarSlideFrame ?? oldBar).union(topBarFrame)
            placeTopBar()
        }
        onSlide?(duration, curve.timing)
        for pageCard in paneCards {
            squareCorners(of: pageCard)
            pageCard.isAttached = chromeSidebarShown && Self.isBorderless
            pageCard.setEdgeToEdge(isEdgeToEdge, duration: duration)
        }
        if shows { refreshGlassFrame() }
        refreshGlassOcclusion()
        if topBarSlideFrame != nil { topBar.slideControls(from: oldControls, curve: curve) }
        slideBookmarks(from: oldBookmarks, curve: curve)
        Tokens.Motion.animate(curve, evenFromKeyboard: true, moves: true, {
            if self.topBarSlideFrame == nil, self.barOnScreen { self.topBar.animator().frame = self.topBarFrame }
            let frames = self.tileFrames
            self.card.animator().frame = self.cardViewFrame(frames[0], at: 0)
            self.emptyHint.animator().frame = Self.markFrame(in: frames[0])
            self.placeEmptySearch(over: frames[0], gliding: true)
            for i in frames.indices.dropFirst() { self.paneCards[i].animator().frame = self.cardViewFrame(frames[i], at: i) }
            if self.showsSidePanel { self.sidePanel.animator().frame = self.sidePanelFrame }
        }, completion: {
            // Not if another slide took over meanwhile: that one ends it.
            guard self.topBarSlides == slide else { return }
            self.columnSlideEnds = nil
            if self.topBarSlideFrame != nil { self.topBarSlideFrame = nil }
            self.needsLayout = true
        })
    }

    /// Shows the sidebar as it was left, whole or folded, or hides it.
    func setSidebarVisible(_ visible: Bool, animated: Bool) {
        setSidebarForm(visible ? (foldsToIcons ? .folded : .full) : .hidden, animated: animated)
    }

    /// What showing or hiding resets: out over the page or under a finger, it's settled now.
    private func leaveFloating() {
        if sidebarRevealed { Self.edgeLog.notice("back for a form change") }
        sidebarRevealed = false
        settleSlide()
        revealedByKeyboard = false
        isTouchHeld = false
        touchReach = nil
        edgeReveal.shown(false, at: ProcessInfo.processInfo.systemUptime, settling: 0)
        refreshGrabber()
    }

    /// The whole sidebar slides out past the window's edge, or in.
    private func slideWholeSidebar(_ visible: Bool, animated: Bool) {
        guard visible != sidebarVisible else { return }
        columnSlideEnds = nil
        // An Autohide bar comes back with the sidebar, so the lights have their line while it slides (#359).
        if barOffset > 0 || paneBarOffsets.contains(where: { $0 > 0.01 }) { setBarPutAway(false, animated: false) }
        let oldSidebar = sidebarContainer.frame
        let oldBar = topBar.frame, oldControls = topBar.controlPositions, oldBookmarks = bookmarksBar.places
        topBarSlides += 1
        let slide = topBarSlides
        sidebarVisible = visible
        leaveFloating()
        sidebarContainer.sidebar.isFolded = isFolded
        leavesDocked = !visible && barOnScreen && animated && !Tokens.Motion.reduceMotion
        sidebarContainer.isFloating = !visible && !leavesDocked
        // It slides however it was asked for, the keyboard included: where the sidebar went is worth seeing.
        guard animated, !Tokens.Motion.reduceMotion else {
            needsLayout = true
            layoutSubtreeIfNeeded()
            return
        }
        // The page card resizes with AppKit's animator; the sidebar slides on the render server.
        let targetSidebar = visible ? sidebarFrame
            : Self.mirrored(NSRect(x: -sidebarWidth, y: 0, width: sidebarWidth, height: bounds.height), in: bounds, if: sidebarOnRight)
        // The move and the slide that covers it reach the screen together (`Self.together`).
        let curve = visible ? Tokens.Motion.edgeSlide : Tokens.Motion.edgeTuck
        let duration = Self.together {
            Tokens.Motion.withoutAnimation { sidebarContainer.frame = targetSidebar }
            // A drawer: out in `drawerIn`, back in `drawerOut`, on the drawer curve, the page and bar with it.
            return Tokens.Motion.slide(sidebarContainer, fromOffsetX: oldSidebar.minX - targetSidebar.minX, curve: curve, fromKeyboard: true)
        }
        if barOnScreen, duration > 0 {
            topBarSlideFrame = (topBarSlideFrame ?? oldBar).union(topBarFrame)
            placeTopBar()
        }
        onSlide?(duration, curve.timing)
        // Borderless: the corners square off as the page grows to the window's edges, and round again as it shrinks.
        // Beside the sidebar, borderless, the page rounds like the window's corner; floating, like a card.
        for pageCard in paneCards {
            squareCorners(of: pageCard)
            pageCard.isAttached = chromeSidebarShown && Self.isBorderless
            pageCard.setEdgeToEdge(isEdgeToEdge, duration: duration)
        }
        // Coming back, the glass leaves the bar's row it had edge to edge before the sidebar slides in.
        if visible { refreshGlassFrame() }
        refreshGlassOcclusion()
        // The bar's controls and the page move as one: nothing in the bar jumps to its new place.
        if topBarSlideFrame != nil { topBar.slideControls(from: oldControls, curve: curve) }
        slideBookmarks(from: oldBookmarks, curve: curve)
        Tokens.Motion.animate(curve, evenFromKeyboard: true, moves: true, {
            if self.topBarSlideFrame == nil, self.barOnScreen { self.topBar.animator().frame = self.topBarFrame }
            let frames = self.tileFrames
            self.card.animator().frame = self.cardViewFrame(frames[0], at: 0)
            self.emptyHint.animator().frame = Self.markFrame(in: frames[0])
            self.placeEmptySearch(over: frames[0], gliding: true)
            for i in frames.indices.dropFirst() { self.paneCards[i].animator().frame = self.cardViewFrame(frames[i], at: i) }
            if self.showsSidePanel { self.sidePanel.animator().frame = self.sidePanelFrame }
        }, completion: {
            self.leavesDocked = false
            // Not if another slide took over meanwhile: that one ends it.
            if self.topBarSlideFrame != nil, self.topBarSlides == slide { self.topBarSlideFrame = nil }
            self.needsLayout = true
        })
    }

    /// Moves the sidebar to the window's other edge (Settings › Sidebar › Sidebar position). Frames are final
    /// at once; the sidebar slides across on the render server while the pages glide over to their new places and
    /// the bar's controls with them, as the sidebar's show and hide moves them. A slid-out sidebar tucks away first.
    func setSidebarOnRight(_ onRight: Bool, animated: Bool) {
        guard onRight != sidebarOnRight else { return }
        if sidebarRevealed { reveal(false) }
        let oldSidebar = sidebarContainer.frame
        let oldCards = paneCards.map(\.frame), oldHint = emptyHint.frame, oldSearch = emptySearch.places, oldPanel = sidePanel.frame
        let oldBar = topBar.frame, oldControls = topBar.controlPositions, oldBookmarks = bookmarksBar.places
        topBarSlides += 1
        let slide = topBarSlides
        sidebarOnRight = onRight
        window?.invalidateCursorRects(for: resizeHandle)
        needsLayout = true
        layoutSubtreeIfNeeded()
        refreshGlassFrame()
        refreshGlassOcclusion()
        guard animated, chromeSidebarShown, !Tokens.Motion.reduceMotion, window != nil else { onSlide?(0, Tokens.Motion.gentle.timing); return }
        let curve = Tokens.Motion.gentle
        let duration = Tokens.Motion.slide(sidebarContainer, fromOffsetX: oldSidebar.minX - sidebarContainer.frame.minX, curve: curve, fromKeyboard: true)
        onSlide?(duration, curve.timing)
        if barOnScreen, duration > 0 {
            topBarSlideFrame = oldBar.union(topBarFrame)
            placeTopBar()
            topBar.slideControls(from: oldControls, curve: curve)
        }
        slideBookmarks(from: oldBookmarks, curve: curve)
        let cards = paneCards, frames = cards.map(\.frame), hint = emptyHint.frame, search = emptySearch.places, panel = sidePanel.frame
        Tokens.Motion.withoutAnimation {
            for (card, old) in zip(cards, oldCards) where !card.isHidden && !old.isEmpty { card.frame = old }
            emptyHint.frame = oldHint
            emptySearch.put(oldSearch)
            if showsSidePanel { sidePanel.frame = oldPanel }
        }
        Tokens.Motion.animate(curve, evenFromKeyboard: true, moves: true, {
            for (card, frame) in zip(cards, frames) where !card.isHidden { card.animator().frame = frame }
            self.emptyHint.animator().frame = hint
            self.emptySearch.put(search, gliding: true)
            if self.showsSidePanel { self.sidePanel.animator().frame = panel }
        }, completion: {
            if self.topBarSlideFrame != nil, self.topBarSlides == slide { self.topBarSlideFrame = nil }
            self.needsLayout = true
        })
    }

    // MARK: Edge reveal

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect], owner: self)
        addTrackingArea(area)
        trackingArea = area
    }

    /// The sidebar's edge of the window as the pointer meets it while the sidebar is hidden: where the pointer brings
    /// the sidebar out and where it keeps it out, worked out in one place (`SidebarEdgeZone`).
    private var edgeZone: SidebarEdgeZone {
        // The bar's strip at the window's left edge holds the traffic lights while the sidebar is hidden: reaching
        // for them there leaves the sidebar be, so they don't move off into it under the pointer. (A sidebar on the
        // right comes out at the other edge, clear of them.)
        let lights = chromeBarShown && !chromeSidebarShown && !sidebarOnRight ? topBarFrame.maxY : 0
        return SidebarEdgeZone(bounds: bounds, sidebar: floatingFrame, onRight: sidebarOnRight, reservedTop: lights)
    }

    /// Where the pointer is now, in this view's terms, whatever event is being handled and wherever the pointer is
    /// on screen, outside the window included.
    private var pointer: NSPoint? {
        #if DEBUG
        if let debugPointer { return debugPointer }
        #endif
        return window.map { convert($0.mouseLocationOutsideOfEventStream, from: nil) }
    }

    /// The pointer at the edge, over time: whether it meant to bring the sidebar out, decided once, and when it has
    /// left it again (`SidebarEdgeReveal`).
    private var edgeReveal = SidebarEdgeReveal()
    /// The last moved event's time and speed, to tell how fast the pointer met the edge.
    private var lastMoveTime: TimeInterval = 0
    private var lastMoveSpeed: CGFloat = 0

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        // Toward the sidebar's edge, in points a second. From the event's own movement rather than its place: at the
        // screen's edge the pointer stops, but the hand's push still shows.
        let elapsed = event.timestamp - lastMoveTime
        lastMoveSpeed = elapsed > 0 && elapsed < 0.1 ? (sidebarOnRight ? event.deltaX : -event.deltaX) / max(elapsed, 1.0 / 240) : 0
        lastMoveTime = event.timestamp
        // Out by a finger, the pointer moving takes it over: from here it keeps the sidebar out as hovering does.
        if !TouchPress.isTouchScroll(at: event.timestamp) {
            if isTouchHeld { isTouchHeld = false }
            notePointerMoved(at: event.timestamp)
        }
        let point = convert(event.locationInWindow, from: nil)
        noteEdgeLeft(at: point)
        if edgeZone.opens(at: point) { pointerAtEdge(at: event.timestamp, speed: lastMoveSpeed) }
        revealTopBar(near: point)
        // The same move brings an Autohide bar back, without waiting on the window's local event monitor.
        (window?.windowController as? BrowserWindowController)?.pointerMoved(to: point)
    }

    /// In The Whole Screen, the pointer leaving the bar puts it away again (#462).
    private func revealTopBar(near point: NSPoint) {
        guard isImmersive else { return }
        let revealed = Self.topBarRevealed(at: point, bar: topBarFrame, revealed: topBarRevealed, kept: { self.keepsTopBar?() == true })
        if revealed != topBarRevealed { topBarRevealed = revealed }
    }

    /// Whether the bar is down after the pointer moves to `point`: the pointer never brings it, and it goes once the
    /// pointer is past it, unless something keeps it.
    static func topBarRevealed(at point: NSPoint, bar: NSRect, revealed: Bool, kept: () -> Bool) -> Bool {
        guard revealed, point.y > bar.maxY + Tokens.Space.x2 else { return revealed }
        return kept()
    }

    /// The speed of the last moved event, if it came just now: entering and leaving carry none of their own.
    private func recentSpeed(at time: TimeInterval) -> CGFloat { time - lastMoveTime < 0.05 ? lastMoveSpeed : 0 }

    /// Leaving through the sidebar's edge of the window counts too: a quick move may never land a moved event
    /// inside the edge strip, and may be out past the edge's reach by the time the window hears it leave. Where it
    /// goes in the moment after decides (`pointerAtEdge`): nothing more comes from out there.
    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        hideTopBarPeek()
        if edgeZone.meetsLeaving(at: convert(event.locationInWindow, from: nil)) { pointerAtEdge(at: event.timestamp, speed: recentSpeed(at: event.timestamp)) }
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        let point = convert(event.locationInWindow, from: nil)
        noteEdgeLeft(at: point)
        if edgeZone.opens(at: point) { pointerAtEdge(at: event.timestamp, speed: recentSpeed(at: event.timestamp)) }
        revealTopBar(near: point)
        if window?.isKeyWindow == true { updateTopBarPeek(at: point) }
    }

    /// Looks at the pointer every frame in the moment after it meets the edge, outside the window too, where no
    /// events come, until `edgeReveal` has decided.
    private var edgeTimer: Timer?

    /// The hidden sidebar's edge, step by step (met, decided, tucked away and why), in the Mac's own log, so a
    /// flicker on someone's Mac can be read afterward: `log show --predicate 'category == "sidebar-edge"'`. Positions
    /// and timings only, a few lines each time the sidebar comes or goes.
    static let edgeLog = Logger(subsystem: "wang.zigao.zigzag", category: "sidebar-edge")
    /// Whether the window's sidebar edge lies on its screen's edge, where the pointer stops (for the log).
    private var windowMeetsScreenEdge: Bool {
        guard let window, let screen = window.screen else { return false }
        return sidebarOnRight ? abs(window.frame.maxX - screen.frame.maxX) < 2 : abs(window.frame.minX - screen.frame.minX) < 2
    }

    /// Just hidden, by a drag, the keys or a click (#737): the pointer is likely still at the edge, so the sidebar
    /// comes out only once it has left the edge and come back.
    private(set) var edgeWaitsForLeave = false

    /// The pointer at `point`: away from the edge, the edge takes it again.
    private func noteEdgeLeft(at point: NSPoint) {
        if edgeWaitsForLeave, !edgeZone.opens(at: point), !edgeZone.meetsLeaving(at: point) { edgeWaitsForLeave = false }
    }

    private func pointerAtEdge(at time: TimeInterval, speed: CGFloat) {
        guard !chromeSidebarShown, !sidebarRevealed, !edgeWaitsForLeave, blocksEdgeReveal?() != true else { return }
        if case .hidden = edgeReveal.phase, let p = pointer {
            Self.edgeLog.notice("met x=\(Int(p.x), privacy: .public) y=\(Int(p.y), privacy: .public) speed=\(Int(speed), privacy: .public) w=\(Int(self.bounds.width), privacy: .public) screenEdge=\(self.windowMeetsScreenEdge, privacy: .public)")
        }
        edgeReveal.met(at: time, speed: speed)
        guard edgeTimer == nil else { return }
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            MainActor.assumeIsolated { self.decideEdge() }
        }
        timer.tolerance = 0.004
        RunLoop.main.add(timer, forMode: .common)
        edgeTimer = timer
    }

    private func decideEdge() {
        // Something may have opened over the window in the meantime (⌘L with the pointer resting here).
        let open: Bool?
        if let point = pointer, !chromeSidebarShown, !sidebarRevealed, blocksEdgeReveal?() != true {
            open = edgeReveal.decide(at: point, time: ProcessInfo.processInfo.systemUptime, in: edgeZone)
        } else {
            open = false
        }
        guard let open else { return }
        Self.edgeLog.notice("decided \(open ? "open" : "stay hidden", privacy: .public) at x=\(Int(self.pointer?.x ?? -1), privacy: .public)")
        edgeTimer?.invalidate()
        edgeTimer = nil
        if open { reveal(true) } else { edgeReveal.dismiss() }
    }

    private var pointerTimer: Timer?
    private var pointerObservers: [NSObjectProtocol] = []

    /// While the sidebar floats, follow the pointer itself: web views swallow mouse-moved events,
    /// and nothing arrives at all once the pointer is outside the window.
    private func watchPointer(_ on: Bool) {
        pointerTimer?.invalidate()
        pointerTimer = nil
        pointerObservers.forEach(NotificationCenter.default.removeObserver)
        pointerObservers = []
        guard on, let window else { return }
        // How closely to follow depends on whether you're using this window, so it's rechecked whenever that changes.
        let app: [Notification.Name] = [NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification]
        let own: [Notification.Name] = [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification, NSWindow.didChangeOcclusionStateNotification]
        for (names, object) in [(app, nil as NSWindow?), (own, window)] {
            for name in names {
                pointerObservers.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.pacePointer() }
                })
            }
        }
        pacePointer()
    }

    /// The pointer is off the widened column, but not by enough to send it back.
    private var isJustOffColumn = false

    /// Every frame while you're using the window, so the sidebar hides the moment you leave it. Otherwise a
    /// look twice a second is plenty to tuck it away, and none at all while the window can't be seen.
    private func pacePointer() {
        pointerTimer?.invalidate()
        pointerTimer = nil
        guard let window, isSidebarFloatingVisible else { return }
        // Every frame only once the pointer has left, to time the hide exactly; while it rests on the sidebar a tenth of
        // a second is quick enough to notice it leave, and doesn't wake the Mac sixty times a second meanwhile. Out of
        // sight it still looks twice a second, so it never stays out for want of a look (#1028).
        let attentive = NSApp.isActive && window.isKeyWindow && window.occlusionState.contains(.visible)
        // Just off the widened column, still near enough to keep it: another step takes it away.
        let nearby = isJustOffColumn && NSApp.isActive && window.occlusionState.contains(.visible)
        let interval = nearby ? 1.0 / 60 : !attentive ? 0.5 : !edgeReveal.isLeaving ? 0.1 : 1.0 / 60
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
            // The view went away while the sidebar floated: nothing left to follow for.
            guard let self else { timer.invalidate(); return }
            MainActor.assumeIsolated {
                // An AppKit menu runs the loop in its own mode while it's up: here, none is.
                if RunLoop.main.currentMode == .default { self.sidebarMenu = nil }
                self.followPointer()
            }
        }
        timer.tolerance = interval < 0.05 ? 0.004 : interval / 2
        RunLoop.main.add(timer, forMode: .common)
        pointerTimer = timer
    }

    isolated deinit {
        pointerTimer?.invalidate()
        edgeTimer?.invalidate()
        topBarSettleLink?.invalidate()
        pointerObservers.forEach(NotificationCenter.default.removeObserver)
        if let borderlessToken { NotificationCenter.default.removeObserver(borderlessToken) }
        if let shortFloatingToken { NotificationCenter.default.removeObserver(shortFloatingToken) }
        if let sidebarSizeToken { NotificationCenter.default.removeObserver(sidebarSizeToken) }
        if let topBarSizeToken { NotificationCenter.default.removeObserver(topBarSizeToken) }
        if let peekActiveToken { NotificationCenter.default.removeObserver(peekActiveToken) }
        menuTrackingTokens.forEach(NotificationCenter.default.removeObserver)
        if let touchListener { TouchPress.stopListening(touchListener) }
        grabberHideWork?.cancel()
        grabberRevealWork?.cancel()
    }

    /// One look at the pointer while the sidebar floats, which alone decides whether it stays; `now` for tests.
    func followPointer(at now: TimeInterval = ProcessInfo.processInfo.systemUptime) {
        // A drag on the edge is not the pointer leaving: the band reaches past the card, and the width follows it.
        // Only while a button or a finger is really on it: a form change mid-drag can lose its end (#1028).
        if isDraggingSidebarEdge {
            if isMouseButtonDown || touchedHandle === resizeHandle { return }
            Self.edgeLog.notice("edge drag ended with no release")
            endEdgeDrag()
        }
        guard let point = pointer, isSidebarFloatingVisible else { return }
        let hold = sidebarHold, zone = edgeZone, away = !zone.keeps(at: point)
        // What keeps it out with the pointer away, in the Mac's log once each time it changes, for a report.
        let reason = away ? hold : nil
        if reason != loggedHold {
            loggedHold = reason
            if let reason { Self.edgeLog.notice("held out by \(reason.rawValue, privacy: .public)") }
        }
        let wasLeaving = edgeReveal.isLeaving
        // The folded column goes back the moment the pointer is off it, on this look alone (#1010, #1028).
        let leaves = isFolded ? away && hold == nil : edgeReveal.follow(at: point, time: now, in: zone, held: hold != nil)
        if leaves {
            Self.edgeLog.notice("tuck at x=\(Int(point.x), privacy: .public) y=\(Int(point.y), privacy: .public) keeps=\(!away, privacy: .public) past=\(zone.isPast(point), privacy: .public) sidebar=\(Int(zone.sidebar.minX), privacy: .public)-\(Int(zone.sidebar.maxX), privacy: .public) active=\(NSApp.isActive, privacy: .public)")
            reveal(false)
        } else if edgeReveal.isLeaving != wasLeaving {
            pacePointer()
        }
        let justOff = isFolded && isSidebarFloatingVisible && !away && bounds.contains(point) && !sidebarContainer.frame.contains(point)
        if justOff != isJustOffColumn {
            isJustOffColumn = justOff
            pacePointer()
        }
        // Out over the page, its hover follows the pointer itself, whatever a tracking event missed (#1028).
        if isFolded { sidebarContainer.sidebar.refreshHover() }
    }

    /// A mouse button is down; for the testing pointer, only as the test says.
    private var isMouseButtonDown: Bool {
        #if DEBUG
        if debugPointer != nil { return debugButtonDown }
        #endif
        return NSEvent.pressedMouseButtons != 0
    }

    /// An AppKit menu began or ended tracking: one opened over the floating sidebar holds it until it ends.
    func menuTracking(_ menu: NSMenu?, began: Bool) {
        guard let menu else { return }
        if !began {
            if menu === sidebarMenu { sidebarMenu = nil }
            return
        }
        guard sidebarMenu == nil, isSidebarFloatingVisible, let point = pointer else { return }
        if sidebarContainer.frame.contains(point) { sidebarMenu = menu }
    }

    func reveal(_ show: Bool) {
        guard floats, show != sidebarRevealed else { return }
        defer { refreshSidebarIconPrefetch() }
        // Out over the page it's the whole sidebar, even as the column it was still slides away.
        if show { columnSlideEnds = nil }
        if !show && isHeld { return }
        Self.edgeLog.notice("reveal \(show ? "out" : "in", privacy: .public)")
        if !show { revealedByKeyboard = false }
        let old = sidebarContainer.frame
        #if DEBUG
        revealMeter.begin(show ? "out" : "in", in: self)
        #endif
        sidebarRevealed = show
        if !show { isTouchHeld = false }
        refreshGrabber()
        // The edge handle follows the card, and only layout moves it.
        needsLayout = true
        let curve = isFolded ? (show ? Tokens.Motion.columnWiden : Tokens.Motion.columnTuck) : (show ? Tokens.Motion.edgeSlide : Tokens.Motion.edgeTuck)
        // Out, it slides all the way before the pointer can send it back: one slide, never cut short and begun again.
        // The folded column turns round from where it is instead (#1010).
        let slide = Tokens.Motion.reduceMotion ? Tokens.Motion.crossfade * Tokens.Motion.debugSlowdown : curve.duration
        // A docked Mini the widened column stays clear of is left as it is.
        if !isFolded || widenedCoversMini { onInPageMiniSlide?(show, slide) }
        edgeReveal.shown(show, at: ProcessInfo.processInfo.systemUptime, settling: isFolded ? 0 : slide)
        let target = sidebarFrame
        // Frames are final at once; only the drawing slides, the card whole (its glass, color, shadow and rows) as one
        // layer, with nothing laid out on the way. The real traffic lights can't follow, so a picture of them rides
        // inside the sidebar until the slide ends.
        let offset = old.minX - target.minX
        if isFolded {
            revealOverColumn(show, curve: curve)
            return
        }
        if Tokens.Motion.reduceMotion {
            Self.together {
                Tokens.Motion.withoutAnimation { sidebarContainer.frame = target }
                Self.crossfadeReveal(sidebarContainer, show: show, from: offset)
            }
            onSlide?(0, curve.timing)
            return
        }
        sidebarContainer.layer?.removeAnimation(forKey: Self.revealFadeKey)
        let duration = Self.together {
            Tokens.Motion.withoutAnimation { sidebarContainer.frame = target }
            return Tokens.Motion.slide(sidebarContainer, fromOffsetX: offset, curve: curve)
        }
        onSlide?(duration, curve.timing)
    }

    /// Folded, the keyboard brought the whole sidebar out over the column: it stays while the focus is in it (#1010).
    var revealedByKeyboard = false

    // MARK: The folded column widened (#1010)
    //
    // Widened, the sidebar stands on the window's own ground, the very surface the column stands on at rest: no glass is
    // made, shown, faded or swapped for it. The page's cards and the bars over them are cut back to its edge instead,
    // as they stand beside the whole sidebar, and only that edge travels. So the first frame is the last frame's
    // surface, and nothing crossfades.

    /// Where the folded column is: at rest, on its way out or back, or widened.
    enum ColumnState { case rest, widening, widened, tucking }

    /// Read from the two things that make it so, whether it's out and whether its edge still travels, and kept nowhere
    /// else (#1028).
    var columnState: ColumnState {
        guard isFolded else { return .rest }
        return sidebarRevealed ? (edgeTravels ? .widening : .widened) : (edgeTravels ? .tucking : .rest)
    }
    /// The folded column's edge is on its way, out or home.
    private var edgeTravels = false
    /// Widened, or on its way out or back: laid out wide.
    var showsWidened: Bool { columnState != .rest }
    /// Counts the edge's travels, so an older one's end leaves a newer one be.
    private var widenTurn = 0

    private func restoreWidenedCut() {
        guard columnState == .widened else { return }
        cut(to: widenedEdge)
        dropSidebarCut()
    }

    /// The page, its bars and any swipe picture still covering it.
    private var cutViews: [NSView] {
        ((paneCards as [NSView]) + [topBar, bookmarksBar, swipeIncoming] + (isEmpty ? emptyViews : [])).filter { $0.superview === self && !$0.isHidden && $0.layer != nil }
    }

    /// The column's edge on the page's side, at rest and widened.
    private var columnEdge: CGFloat { sidebarOnRight ? columnFrame.minX : columnFrame.maxX }
    private var widenedEdge: CGFloat { sidebarOnRight ? floatingFrame.minX : floatingFrame.maxX }

    /// What shows of the sidebar itself with its edge at `edge`: from the window's edge to there.
    private func shownPath(edge: CGFloat) -> CGPath {
        let far = bounds.width * 2, container = sidebarContainer
        let shown = sidebarOnRight ? NSRect(x: edge, y: -far, width: far, height: far * 3) : NSRect(x: edge - far, y: -far, width: far, height: far * 3)
        return CGPath(rect: container.convert(shown, from: self), transform: nil)
    }

    /// Where the travelling edge is on screen now; `else` with nothing cut back yet.
    private func shownEdge(else resting: CGFloat) -> CGFloat {
        guard let view = cutViews.first(where: { $0.layer?.mask?.name == Self.cutKey }), let mask = view.layer?.mask as? CAShapeLayer,
              let path = (mask.presentation() ?? mask).path else { return resting }
        let kept = convert(path.boundingBox, from: view)
        return sidebarOnRight ? kept.maxX : kept.minX
    }

    /// Puts the edge at `edge`, travelling there from `from` on `curve`, or at once.
    private func cut(to edge: CGFloat, from: CGFloat? = nil, curve: Tokens.Motion.Curve? = nil, delay: TimeInterval = 0) {
        func place(_ layer: CALayer?, in frame: NSRect, _ path: CGPath, _ start: CGPath?) {
            guard let layer else { return }
            // A sliding page keeps its moving mask until it lands.
            if let other = layer.mask, other.name != Self.cutKey { return }
            let mask = layer.mask as? CAShapeLayer ?? CAShapeLayer()
            mask.name = Self.cutKey
            Tokens.Motion.withoutAnimation {
                mask.frame = frame
                mask.path = path
                if layer.mask !== mask { layer.mask = mask }
            }
            mask.removeAnimation(forKey: "travel")
            guard let start, let curve else { return }
            let travel = CABasicAnimation(keyPath: "path")
            travel.fromValue = start
            travel.toValue = path
            travel.duration = curve.duration * Tokens.Motion.debugSlowdown
            travel.timingFunction = curve.timing
            travel.beginTime = mask.convertTime(CACurrentMediaTime(), from: nil) + delay
            travel.fillMode = .backwards
            mask.add(travel, forKey: "travel")
        }
        // The masks and the empty page's edge follow the same pair of corners.
        let views = cutViews
        let top = views.map(\.frame.minY).min() ?? bounds.minY
        let bottom = views.map(\.frame.maxY).max() ?? bounds.maxY
        let radius = paneCards.map(\.currentCornerRadius).max() ?? Tokens.Radius.card
        func keptPath(_ view: NSView, _ edge: CGFloat) -> CGPath {
            let far = bounds.width * 2
            let kept = NSRect(x: sidebarOnRight ? edge - far : edge, y: top, width: far, height: max(bottom - top, radius * 2 + 1))
            return CGPath(roundedRect: view.convert(kept, from: self), cornerWidth: radius, cornerHeight: radius, transform: nil)
        }
        for view in views { place(view.layer, in: view.bounds, keptPath(view, edge), from.map { keptPath(view, $0) }) }
        place(sidebarContainer.layer, in: sidebarContainer.bounds, shownPath(edge: edge), from.map(shownPath(edge:)))
        widenedLine.isOnRight = sidebarOnRight
        widenedLine.place(at: edge, from: from, curve: curve, delay: delay, leaving: !sidebarRevealed, radius: radius)
        widenedLine.outline(keptPath(widenedLine, edge), radius: radius)
        refreshWidenedLine()
    }

    /// The edge's own line and shadow, beside the empty card.
    private let widenedLine = WidenedEdgeView()

    /// Beside the empty card, the sidebar's own ground; its picture is a page like any other.
    private func refreshWidenedLine() {
        guard showsWidened else { return }
        let picture = emptyLook.map { EmptyPage.picture(for: $0.space, isPrivate: $0.isPrivate) != nil } == true
        widenedLine.show(card.showsFrame && !card.isHidden && !picture)
    }

    /// Nothing is cut back: the column at rest, or another form.
    private func uncut() {
        widenedLine.hide()
        for view in ((paneCards as [NSView]) + [topBar, bookmarksBar, swipeIncoming, emptyHint, emptySearch, sidebarContainer]) where view.layer?.mask?.name == Self.cutKey { view.layer?.mask = nil }
    }

    static let cutKey = "widenCut"

    /// The sidebar whole again, its own cut gone.
    private func dropSidebarCut() {
        if sidebarContainer.layer?.mask?.name == Self.cutKey { sidebarContainer.layer?.mask = nil }
    }

    /// A press at `point` (this view's terms) past the edge on its way home is the page's: the column is there at
    /// once, nothing of the sidebar left under the press (#1010).
    func pressed(at point: NSPoint) {
        // Off it before the next look at the pointer: the press would hold it out over the page.
        if columnState == .widened, !edgeZone.keeps(at: point), resizeHandle.isHidden || !resizeHandle.frame.contains(point) { reveal(false) }
        guard columnState == .tucking else { return }
        let edge = shownEdge(else: columnEdge)
        guard sidebarOnRight ? point.x < edge : point.x > edge else { return }
        settleSlide()
        sidebarContainer.sidebar.endEdgeTravel()
        needsLayout = true
        layoutSubtreeIfNeeded()
    }

    /// A form change mid-way: the edge is home at once, and the column is itself again.
    private func settleSlide() {
        widenTurn += 1
        edgeTravels = false
        layer?.removeAnimation(forKey: kCATransition)
        sidebarContainer.sidebar.endEdgeTravel()
        uncut()
        refreshGlassFrame()
        refreshGlassOcclusion()
    }

    /// Folded (#1010): the column widens where it stands. Its edge slides out over the page on the hidden card's
    /// slide and back on its tuck; the sidebar is laid out wide before it moves and until it's home, so nothing is
    /// laid out on the way. With Reduce Motion it fades.
    private func revealOverColumn(_ show: Bool, curve: Tokens.Motion.Curve) {
        let from = shownEdge(else: show ? columnEdge : widenedEdge)
        widenTurn += 1
        let turn = widenTurn
        // Laid out wide for all of the way back; the column again only once the edge is home.
        edgeTravels = !Tokens.Motion.reduceMotion
        if Tokens.Motion.reduceMotion {
            refreshGlassFrame()
            refreshGlassOcclusion()
            Self.together {
                let fade = CATransition()
                fade.type = .fade
                fade.duration = Tokens.Motion.crossfade * Tokens.Motion.debugSlowdown
                // A transition is kept under Core Animation's own key, whatever it's added with.
                layer?.add(fade, forKey: kCATransition)
                Tokens.Motion.withoutAnimation {
                    if !show { uncut() }
                    needsLayout = true
                    layoutSubtreeIfNeeded()
                    sidebarContainer.layoutSubtreeIfNeeded()
                    if show {
                        cut(to: widenedEdge)
                        dropSidebarCut()
                    }
                }
            }
            return
        }
        // The glass under all of it before the edge sets off, the same glass the column stands on (#1028).
        refreshGlassFrame()
        refreshGlassOcclusion()
        Self.together {
            Tokens.Motion.withoutAnimation {
                needsLayout = true
                layoutSubtreeIfNeeded()
                sidebarContainer.layoutSubtreeIfNeeded()
            }
            let to = show ? widenedEdge : columnEdge, sidebar = sidebarContainer.sidebar
            cut(to: to, from: from, curve: curve)
            // Going back each name fades as the edge sets off, gone before the edge reaches it.
            sidebar.travelEdge(from: sidebar.convert(NSPoint(x: from, y: 0), from: self).x, to: sidebar.convert(NSPoint(x: to, y: 0), from: self).x,
                               curve: curve, leaving: !show)
        }
        Self.after(curve.duration * Tokens.Motion.debugSlowdown + 0.03) { [weak self] in
            guard let self, self.widenTurn == turn else { return }
            self.endTravel()
        }
    }

    /// The edge is where it was going: out, the sidebar whole and the page cut back to its edge, a page shown on the
    /// way too; home, the column itself again, nothing cut (#1028).
    private func endTravel() {
        edgeTravels = false
        defer { sidebarContainer.sidebar.refreshHover() }
        if sidebarRevealed {
            cut(to: widenedEdge)
            dropSidebarCut()
        } else {
            uncut()
            needsLayout = true
            layoutSubtreeIfNeeded()
            refreshGlassFrame()
            refreshGlassOcclusion()
        }
    }

    #if DEBUG
    /// The way back at rest `progress` of its time, for pictures: the names fading as the edge goes home. Nil puts
    /// the widened sidebar back.
    func debugTuck(progress: CGFloat?) {
        let sidebar = sidebarContainer.sidebar
        guard let progress else {
            sidebar.debugTravelEnd()
            cut(to: widenedEdge)
            dropSidebarCut()
            return
        }
        let curve = Tokens.Motion.columnTuck
        func inSidebar(_ x: CGFloat) -> CGFloat { sidebar.convert(NSPoint(x: x, y: 0), from: self).x }
        cut(to: widenedEdge + (columnEdge - widenedEdge) * curve.progress(at: progress))
        sidebar.debugTravel(at: progress, from: inSidebar(widenedEdge), to: inSidebar(columnEdge), curve: curve)
    }

    /// The edge's travel under way, at its end now, as its timer would put it: for tests that step faster than it.
    func debugFinishTravel() {
        guard edgeTravels else { return }
        widenTurn += 1
        sidebarContainer.sidebar.endEdgeTravel()
        endTravel()
    }

    var debugWidenedLine: WidenedEdgeView { widenedLine }

    /// Something keeps the sidebar out: a menu, panel or drag from it, a name typed in it, a finger or a button held.
    var debugIsHeld: Bool { sidebarHold != nil }

    /// The edge put `progress` of the way from the column's to the widened sidebar's, at rest there, for pictures.
    func debugWiden(progress: CGFloat) { cut(to: columnEdge + (widenedEdge - columnEdge) * progress) }
    #endif

    /// Runs `work` on the main run loop after `delay`, in every mode, a slide's or a menu's tracking too.
    static func after(_ delay: TimeInterval, _ work: @escaping @MainActor () -> Void) {
        let timer = Timer(timeInterval: max(delay, 0.001), repeats: false) { _ in MainActor.assumeIsolated { work() } }
        RunLoop.main.add(timer, forMode: .common)
    }

    /// Changes that must reach the screen in one go: a view moved to where it's headed and the slide that shows it
    /// traveling there. `withoutAnimation` commits on its own, so without an outer transaction the move reached the
    /// screen a frame before its slide, and the sidebar showed for one frame where it was going (out or gone) before
    /// sliding: the flash of it opening, closing and opening again.
    @discardableResult
    static func together<T>(_ changes: () -> T) -> T {
        CATransaction.begin()
        defer { CATransaction.commit() }
        return changes()
    }

    static let revealFadeKey = "revealFade"

    /// Reduce Motion: the sidebar comes out and goes back without traveling, fading in where it lands, or out where it
    /// was (`offset` back from where its frame now is, out of sight) before it's gone.
    static func crossfadeReveal(_ view: NSView, show: Bool, from offset: CGFloat) {
        guard let layer = view.layer else { return }
        layer.removeAnimation(forKey: "slide")
        let duration = Tokens.Motion.crossfade * Tokens.Motion.debugSlowdown
        let fade = CABasicAnimation(keyPath: "opacity")
        // From where a fade under way is; otherwise from nothing coming out, from whole going back.
        let fading = layer.animation(forKey: revealFadeKey) != nil
        fade.fromValue = fading ? layer.presentation()?.opacity ?? 1 : (show ? 0 : 1)
        fade.toValue = show ? 1 : 0
        let group = CAAnimationGroup()
        if show {
            group.animations = [fade]
        } else {
            // Held where it was while it fades, then gone to where its frame already is.
            let stay = CABasicAnimation(keyPath: "transform.translation.x")
            stay.fromValue = offset
            stay.toValue = offset
            group.animations = [fade, stay]
        }
        group.duration = duration
        group.timingFunction = Tokens.Motion.easeOut
        group.fillMode = .backwards
        Tokens.Motion.withoutAnimation { layer.opacity = 1 }
        layer.add(group, forKey: revealFadeKey)
    }

    /// True while the sidebar is in its floating, slid-in state.
    var isSidebarFloatingVisible: Bool { sidebarRevealed && floats }
    /// The whole sidebar can come out over the page: hidden, by the window's edge, or folded, from its column (#1010).
    private var floats: Bool { !chromeSidebarShown || isFolded }

    #if DEBUG
    /// Testing builds: how evenly the frames come while the sidebar slides out or back (debug.log).
    private let revealMeter = DeskMeter("reveal")

    /// Testing builds: the pointer counts as here (top-down, in the window's terms; left of the window is negative),
    /// wherever the real one is.
    private var debugPointer: NSPoint?
    /// Testing builds: the testing pointer has its button down.
    var debugButtonDown = false
    var debugDividers: [ResizeHandle] { dividerHandles.values.filter { !$0.isHidden } }
    var debugPaneCards: [PageCardView] { paneCards }

    /// Testing builds: the pointer moves to `point` (nil: back to the real one), as the edge sees it.
    func debugEdgePointer(_ point: NSPoint?) {
        let now = ProcessInfo.processInfo.systemUptime
        // As fast as it came from the last place it was put, toward the sidebar's edge.
        var speed: CGFloat = 0
        if let point, let last = debugPointer, now - debugPointerTime < 0.1 {
            speed = (sidebarOnRight ? point.x - last.x : last.x - point.x) / max(now - debugPointerTime, 1.0 / 240)
        }
        // Leaving the window counts as its exited event would: out past the reach already, after a quick move.
        let leaves = debugPointer.map { bounds.contains($0) } ?? true
        debugPointer = point
        debugPointerTime = now
        if let point { noteEdgeLeft(at: point) }
        if let point, edgeZone.opens(at: point) || (leaves && !bounds.contains(point) && edgeZone.meetsLeaving(at: point)) {
            pointerAtEdge(at: now, speed: speed)
        }
    }
    private var debugPointerTime: TimeInterval = 0

    /// Testing builds: a drag on the sidebar's edge, step by step ("begin", an x, "end"), as the handle reports it.
    func debugEdgeDrag(_ step: String) {
        switch step {
        case "begin": resizeHandle.onBegin?()
        case "end": resizeHandle.onEnd?(false)
        case "reset": resizeHandle.onDoubleClick?()
        default: if let x = Double(step) { resizeHandle.onDrag?(CGFloat(x), false) }
        }
    }
    #endif
}

/// The sidebar's edge of a window whose sidebar is hidden, as the pointer meets it: where the pointer brings the
/// sidebar out (`opens`), and where it keeps it out once it's there (`keeps`). Both read the same shape, so they
/// can't disagree: wherever the pointer opens the sidebar, it also keeps it. Top-down, in the window's own terms, and
/// the pointer may be anywhere on screen, outside the window included. Worked out for a sidebar on the left, as the
/// window's frames are; on the right it's the same shape turned over the window's middle.
struct SidebarEdgeZone: Equatable {
    /// The window's whole area.
    var bounds: NSRect
    /// Where the sidebar sits once it's out.
    var sidebar: NSRect
    /// The sidebar is along the window's right edge.
    var onRight = false
    /// A strip along the top, measured from the window's top, where the edge doesn't open the sidebar: the bar above
    /// the page keeps the traffic lights there.
    var reservedTop: CGFloat = 0
    /// How far out past the window's edge the pointer still counts as at it. Further out it's somewhere else: on
    /// the desktop, or on the display beside this one.
    var reach: CGFloat = Tokens.Metric.edgeRevealReach

    /// The point, and the sidebar, as they'd be with the sidebar on the left.
    private func turned(_ point: NSPoint) -> NSPoint {
        onRight ? NSPoint(x: bounds.minX + bounds.maxX - point.x, y: point.y) : point
    }
    private var turnedSidebar: NSRect { BrowserRootView.mirrored(sidebar, in: bounds, if: onRight) }

    /// The strip just inside the window's edge ends here.
    private var stripEnd: CGFloat { bounds.minX + Tokens.Metric.edgeRevealWidth }

    /// Level with the window, and no further out past its edge than the reach.
    private func isBeside(_ point: NSPoint) -> Bool {
        point.y >= bounds.minY && point.y <= bounds.maxY && point.x >= bounds.minX - reach
    }

    /// At the sidebar's edge of the window: in the strip just inside it, or just out past it.
    func opens(at point: NSPoint) -> Bool {
        let point = turned(point)
        return isBeside(point) && point.x <= stripEnd && point.y >= bounds.minY + reservedTop
    }

    /// On the sidebar, a little around it, or past it toward the window's edge as far as the edge reaches: that's
    /// where the pointer went to summon it. The whole strip counts, so the pointer that opened it never lets it go by standing still.
    func keeps(at point: NSPoint) -> Bool {
        let point = turned(point), sidebar = turnedSidebar
        return sidebar.insetBy(dx: -Tokens.Space.x1, dy: -Tokens.Space.x1).contains(point)
            || (isBeside(point) && point.x <= max(stripEnd, sidebar.minX))
    }

    /// Out past the sidebar's edge of the window, level with it, further than the reach: where a quick move to the
    /// edge carries on for a moment before the hand brings it back, or where it goes on its way to the next display.
    func isPast(_ point: NSPoint) -> Bool {
        let point = turned(point)
        return point.x < bounds.minX - reach && point.y >= bounds.minY && point.y <= bounds.maxY
    }

    /// Leaving the window here meets the edge: through the strip, or out past the reach already, as a quick move
    /// leaves it, the window hearing nothing of it between one moved event inside and the next one far out.
    func meetsLeaving(at point: NSPoint) -> Bool {
        opens(at: point) || (isPast(point) && point.y >= bounds.minY + reservedTop)
    }
}

/// The hidden sidebar's edge over time, as the pointer meets it and leaves it: whether it meant to bring the sidebar
/// out, decided once, and then one slide out that nothing cuts short. Times are seconds, on any one clock.
///
/// It decides a breath after the pointer met the edge (`grace`), so touching it and coming straight back to the page
/// (a web app's own list along that side) leaves the sidebar be. A quick move counts as meaning it: it may run on
/// past the edge for a moment and come back (`comeBack`), or, stopped by the screen's edge, bounce back onto where
/// the sidebar lands, and either way the sidebar comes out once. Gone on past the edge to the next display, it
/// stays hidden. Once out, it waits for the slide to end before the pointer can send it back, and out past the edge
/// the pointer has as long again to come back.
struct SidebarEdgeReveal: Equatable {
    enum Phase: Equatable {
        case hidden
        /// The pointer met the edge at `since`; `flick`: it came quickly.
        case deciding(since: TimeInterval, flick: Bool)
        /// Out, sliding until `settles`; `leftAt`: when the pointer left it, while it's on its way back.
        case out(settles: TimeInterval, leftAt: TimeInterval?)
    }

    private(set) var phase = Phase.hidden
    /// How long the pointer at the edge waits before the sidebar comes out: just long enough that brushing past it
    /// and straight back leaves it be, and short enough that reaching for it feels immediate.
    static let grace: TimeInterval = 0.06
    /// How long a pointer that ran out past the edge's reach has to come back to it.
    static let comeBack: TimeInterval = 0.4
    /// Points a second toward the edge: a move at least this quick into it means it, as a flick.
    static let flickSpeed: CGFloat = 1200

    /// The pointer met the edge. Meeting it again while deciding keeps the first moment, and a quick arrival.
    mutating func met(at time: TimeInterval, speed: CGFloat) {
        let flick = speed >= Self.flickSpeed
        if case let .deciding(since, wasFlick) = phase {
            phase = .deciding(since: since, flick: wasFlick || flick)
        } else {
            phase = .deciding(since: time, flick: flick)
        }
    }

    /// While deciding, with the pointer at `point`: true to bring the sidebar out, false to leave it hidden, nil to
    /// look again a frame later.
    func decide(at point: NSPoint, time: TimeInterval, in zone: SidebarEdgeZone) -> Bool? {
        guard case let .deciding(since, flick) = phase else { return false }
        let waited = time - since >= Self.grace
        if zone.opens(at: point) { return waited ? true : nil }
        if zone.isPast(point) { return time - since < Self.comeBack ? nil : false }
        if flick, zone.keeps(at: point) { return waited ? true : nil }
        return false
    }

    /// It decided against it, or something else took over.
    mutating func dismiss() {
        if case .deciding = phase { phase = .hidden }
    }

    /// The sidebar came out (sliding for `settling`) or went back, by the pointer or any other way.
    mutating func shown(_ out: Bool, at time: TimeInterval, settling: TimeInterval) {
        phase = out ? .out(settles: time + settling, leftAt: nil) : .hidden
    }

    /// The pointer has left the sidebar, and it's about to go back.
    var isLeaving: Bool {
        if case .out(_, leftAt: .some) = phase { return true }
        return false
    }

    /// While it's out, with the pointer at `point`: true once it should go back. `held`: something keeps it out (a
    /// menu from it, a button pressed). Off toward the page it goes back at once; out past the edge it waits as long
    /// as a quick move has to come back (`comeBack`), since the move that brought it out may still be running on out
    /// there when the slide ends, and the hand on its way back.
    /// `atOnce`: the folded column widened goes back the moment the pointer leaves it (#1010).
    mutating func follow(at point: NSPoint, time: TimeInterval, in zone: SidebarEdgeZone, held: Bool, atOnce: Bool = false) -> Bool {
        guard case let .out(settles, leftAt) = phase else { return false }
        if time < settles || held || zone.keeps(at: point) {
            phase = .out(settles: settles, leftAt: nil)
            return false
        }
        if atOnce { return true }
        guard let leftAt else {
            phase = .out(settles: settles, leftAt: time)
            return false
        }
        return time - leftAt > (zone.isPast(point) ? Self.comeBack : Tokens.Motion.edgeHideDelay)
    }
}

/// A full-size layer for floating UI that lets clicks fall through where it has nothing.
final class PassthroughView: NSView {
    nonisolated override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let hit = super.hitTest(point)
        return hit === self ? nil : hit
    }
}

/// Shown while a tab is dragged over the page: where it would open, beside what's there (`TileDrop`): a half or a
/// quarter of the page, or in place of a page that can't split again. The place is shaded in the accent, and a card in
/// it names the page coming in and what the drop does; it glides from place to place and fades in and out.
final class SplitDropHint: NSView {
    private let zone = ColorView()
    /// The page coming in and what the drop does, on a panel's surface so it reads over any page.
    private let card = FloatingPanelView()
    private let icon = FaviconView()
    private let name = Label("", font: Tokens.Font.body(.semibold), color: Tokens.Color.textPrimary)
    private let label = Label("", font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
    /// The pointer, in this view's terms, while something is carried over the page: the card keeps out from under it
    /// (and from under a finger, which hides more than a pointer does).
    private var pointer: CGPoint?
    /// Where a drop now would go, in this view's terms (it covers the page area); nil while it's not over the page.
    private(set) var drop: TileDrop?
    /// Whether a place shows; while it fades out it no longer does.
    private(set) var isShowing = false

    /// The page being carried: its icon and title show in the card. Nil: the card says only what the drop does.
    var incoming: (icon: NSImage?, title: String)? {
        didSet {
            guard incoming?.title != oldValue?.title || incoming?.icon !== oldValue?.icon else { return }
            icon.image = incoming?.icon
            name.stringValue = incoming?.title ?? ""
            let solo = incoming == nil
            icon.isHidden = solo
            name.isHidden = solo
            label.font = solo ? Tokens.Font.body(.medium) : Tokens.Font.small()
            label.textColor = solo ? Tokens.Color.textPrimary : Tokens.Color.textSecondary
            if isShowing { place(animated: false) }
        }
    }

    /// Room kept clear round the pointer: about a fingertip and what hangs below it.
    nonisolated static let pointerClearance: CGFloat = 44
    private static let iconSide: CGFloat = 20
    /// A long title is cut at this width rather than stretching the card across the page.
    static let maxCardWidth: CGFloat = 320
    private static let padding = NSEdgeInsets(top: Tokens.Space.x2 + 2, left: Tokens.Space.x3, bottom: Tokens.Space.x2 + 2, right: Tokens.Space.x3)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        zone.wantsLayer = true
        zone.layer?.cornerRadius = Tokens.Radius.card
        zone.layer?.cornerCurve = .continuous
        zone.layer?.borderWidth = 2
        addSubview(zone)
        card.radius = Tokens.Radius.panel
        // Laid out with the card, inside its surface, as a toast lays out its label.
        card.onLayout = { [weak self] in self?.layoutCard() }
        icon.isHidden = true
        name.isHidden = true
        [icon, name, label].forEach(card.addSubview)
        addSubview(card)
        isHidden = true
        alphaValue = 0
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Where a pane dragged by its strip would go now (`PaneMove`), in this view's terms; nil while it would stay.
    private(set) var move: PaneMove?

    func show(_ drop: TileDrop?) {
        guard drop != self.drop || move != nil else { return }
        self.drop = drop
        move = nil
        present(drop?.frame, title: drop.map { Self.title(for: $0.kind) })
    }

    /// The same hint for a pane picked up by its strip: where it lands, the same zone, named for the move.
    func show(move: PaneMove?) {
        guard move != self.move || drop != nil else { return }
        self.move = move
        drop = nil
        present(move?.frame, title: move.map { Self.title(forMove: $0.kind) })
    }

    /// The zone for a place: inside the page's edges, so the page's own corners still show round it.
    static func zoneFrame(for place: CGRect) -> CGRect { place.insetBy(dx: Tokens.Space.x2, dy: Tokens.Space.x2) }

    private func present(_ frame: CGRect?, title: String?) {
        guard let frame else {
            hide()
            return
        }
        let target = Self.zoneFrame(for: frame)
        let accent = Brand.Theme.for(self).accent
        zone.color = accent.withAlphaComponent(0.16)
        zone.edgeColor = accent.withAlphaComponent(Tokens.Color.dropEdgeAlpha)
        label.stringValue = title ?? ""
        let arriving = !isShowing
        isShowing = true
        if arriving {
            // Fades in growing a little into its place, rather than flying in from where it last was.
            isHidden = false
            Tokens.Motion.withoutAnimation {
                zone.frame = target.insetBy(dx: min(12, target.width / 8), dy: min(12, target.height / 8))
                card.frame = cardFrame(in: target)
            }
        }
        let cardPlace = cardFrame(in: target)
        card.needsLayout = true
        Tokens.Motion.animate(Tokens.Motion.feedback, moves: true) {
            self.animator().alphaValue = 1
            self.zone.animator().frame = target
            self.card.animator().frame = cardPlace
        }
    }

    private func hide() {
        guard isShowing else { return }
        isShowing = false
        // Going as quickly as it came, so it never lingers behind the pointer.
        Tokens.Motion.animate(Tokens.Motion.feedback, { self.animator().alphaValue = 0 }, completion: { [weak self] in
            // Shown again meanwhile: it stays.
            guard let self, !self.isShowing else { return }
            self.isHidden = true
        })
    }

    /// Lays the card out again where it is now.
    private func place(animated: Bool) {
        guard isShowing, !zone.frame.isEmpty else { return }
        let target = cardFrame(in: zone.frame)
        card.needsLayout = true
        if animated {
            Tokens.Motion.animate(Tokens.Motion.feedback, moves: true) { self.card.animator().frame = target }
        } else {
            Tokens.Motion.withoutAnimation { card.frame = target }
        }
    }

    /// The pointer moved (a window point; nil: nothing carried): the card moves out of its way if it has to.
    func follow(_ windowPoint: NSPoint?) {
        pointer = windowPoint.map { convert($0, from: nil) }
        guard isShowing, !zone.frame.isEmpty else { return }
        let target = cardFrame(in: zone.frame)
        guard target != card.frame else { return }
        Tokens.Motion.animate(Tokens.Motion.feedback, moves: true) { self.card.animator().frame = target }
    }

    /// The card's size for what it says, at most `width` wide.
    private func cardSize(fitting width: CGFloat) -> CGSize {
        let p = Self.padding
        let text: CGFloat
        let height: CGFloat
        if incoming == nil {
            text = ceil(label.inkWidth) + Tokens.Space.x2
            height = Tokens.Metric.toastHeight
            // A pill, as before: even ends.
            return CGSize(width: min(text + Tokens.Space.x4 * 2, width), height: height)
        }
        text = max(ceil(name.inkWidth), ceil(label.inkWidth)) + 1
        height = p.top + Self.iconSide + 1 + label.lineHeight + p.bottom
        return CGSize(width: min(p.left + Self.iconSide + Tokens.Space.x2 + text + p.right, width, Self.maxCardWidth), height: height)
    }

    /// The card in `zone`: in its middle, or, while the pointer is on or near the middle, near its top or bottom,
    /// whichever is further from the pointer.
    private func cardFrame(in zone: CGRect) -> CGRect {
        let inset = Tokens.Space.x4
        let size = cardSize(fitting: max(0, zone.width - inset * 2))
        return Self.cardFrame(size: size, in: zone, pointer: pointer)
    }

    /// Where a card of `size` sits in `zone` with the pointer at `pointer` (all in the hint's top-down terms).
    static func cardFrame(size: CGSize, in zone: CGRect, pointer: CGPoint?) -> CGRect {
        let inset = Tokens.Space.x4
        // Clear of a pane's strip at the top, so the pane's address still shows.
        let top = zone.minY + Tokens.Pane.height + Tokens.Space.x3
        let bottom = zone.maxY - inset - size.height
        let x = round(zone.midX - size.width / 2)
        var y = round(zone.midY - size.height / 2)
        if let pointer {
            let clear = Self.pointerClearance
            let middle = CGRect(x: x, y: y, width: size.width, height: size.height).insetBy(dx: -clear, dy: -clear)
            if middle.contains(pointer) {
                y = pointer.y < zone.midY ? max(top, bottom) : min(top, bottom)
            }
        }
        return CGRect(x: x, y: round(max(zone.minY, y)), width: size.width, height: size.height)
    }

    private func layoutCard() {
        let p = Self.padding
        if incoming == nil {
            label.alignment = .center
            label.frame = NSRect(x: Tokens.Space.x4 - Label.inset, y: label.centeredY(in: card.bounds.height),
                                 width: max(0, card.bounds.width - Tokens.Space.x4 * 2 + Label.inset * 2), height: label.lineHeight)
            return
        }
        label.alignment = .left
        let side = Self.iconSide
        icon.frame = NSRect(x: p.left, y: p.top, width: side, height: side)
        let textX = icon.frame.maxX + Tokens.Space.x2 - Label.inset
        let textWidth = max(0, card.bounds.width - textX - p.right + Label.inset)
        name.frame = NSRect(x: textX, y: p.top + name.centeredY(in: side), width: textWidth, height: name.lineHeight)
        label.frame = NSRect(x: textX, y: p.top + side + 1, width: textWidth, height: label.lineHeight)
    }

    /// What the hint says over where the page would open.
    static func title(for kind: TileDrop.Kind) -> String {
        guard case .place(let region, _) = kind else {
            return String(localized: "Open Here", comment: "Shown over a page of a split view while a tab is dragged there: the tab opens in that page's place, and the page goes back to being a tab of its own.")
        }
        return switch region {
        case .left: String(localized: "Open on the Left", comment: "Shown over the left half of the page while a tab is dragged there, to open it in a split view.")
        case .right: String(localized: "Open on the Right", comment: "Shown over the right half of the page while a tab is dragged there, to open it in a split view.")
        case .top: String(localized: "Open at the Top", comment: "Shown over the top half of the page while a tab is dragged there, to open it in a split view, above the page.")
        case .bottom: String(localized: "Open at the Bottom", comment: "Shown over the bottom half of the page while a tab is dragged there, to open it in a split view, below the page.")
        case .topLeft: String(localized: "Open Top Left", comment: "Shown over the top left quarter of the page while a tab is dragged there, to open it there in a split view.")
        case .topRight: String(localized: "Open Top Right", comment: "Shown over the top right quarter of the page while a tab is dragged there, to open it there in a split view.")
        case .bottomLeft: String(localized: "Open Bottom Left", comment: "Shown over the bottom left quarter of the page while a tab is dragged there, to open it there in a split view.")
        case .bottomRight: String(localized: "Open Bottom Right", comment: "Shown over the bottom right quarter of the page while a tab is dragged there, to open it there in a split view.")
        }
    }

    /// Where a drop at a window point would go beside the panes on screen (`shape`, nil for a page alone, `gap`
    /// apart), or nil if it isn't over the page.
    func drop(at windowPoint: NSPoint, shape: TileShape?, gap: CGFloat) -> TileDrop? {
        let p = convert(windowPoint, from: nil)
        // Beside a page alone, the halves meet in the middle, as they always did.
        return TileDrop.target(at: p, in: bounds, shape: shape, gap: shape == nil ? 0 : gap)
    }

    /// Where the pane at `index` of the group on screen would go, let go at a window point; nil where it stays.
    func move(moving index: Int, at windowPoint: NSPoint, shape: TileShape, gap: CGFloat) -> PaneMove? {
        PaneMove.target(moving: index, at: convert(windowPoint, from: nil), in: bounds, shape: shape, gap: gap)
    }

    /// What the hint says over where a pane would go.
    static func title(forMove kind: PaneMove.Kind) -> String {
        guard case .place(let region, _) = kind else {
            return String(localized: "Swap Places", comment: "Shown over a page of a split view while another page of it is dragged there by its strip: the two trade places.")
        }
        return switch region {
        case .left: String(localized: "Move to the Left", comment: "Shown over the left half of the page while a page of a split view is dragged there by its strip.")
        case .right: String(localized: "Move to the Right", comment: "Shown over the right half of the page while a page of a split view is dragged there by its strip.")
        case .top: String(localized: "Move to the Top", comment: "Shown over the top half of the page while a page of a split view is dragged there by its strip.")
        case .bottom: String(localized: "Move to the Bottom", comment: "Shown over the bottom half of the page while a page of a split view is dragged there by its strip.")
        case .topLeft: String(localized: "Move Top Left", comment: "Shown over the top left quarter of the page while a page of a split view is dragged there by its strip.")
        case .topRight: String(localized: "Move Top Right", comment: "Shown over the top right quarter of the page while a page of a split view is dragged there by its strip.")
        case .bottomLeft: String(localized: "Move Bottom Left", comment: "Shown over the bottom left quarter of the page while a page of a split view is dragged there by its strip.")
        case .bottomRight: String(localized: "Move Bottom Right", comment: "Shown over the bottom right quarter of the page while a page of a split view is dragged there by its strip.")
        }
    }
}


/// What a space with no tabs shows on its empty page card: the wordmark lightly engraved into it. The letters' floor is a
/// shade darker, their upper wall casts a soft shadow inside them, and their lower rim catches a thin line of light,
/// so it reads as pressed in on any color, black and white included. Nothing to click or dismiss; ⌘T and the
/// sidebar's New Tab are where a tab comes from.
final class EmptySpaceMark: NSView {
    /// The outline nudged down a point, less the outline: kept, as working it out takes milliseconds.
    private static func rim(of ink: CGPath) -> CGPath {
        if let kept = rims.first(where: { $0.ink === ink }) { return kept.rim }
        let below = CGMutablePath(); below.addPath(ink, transform: CGAffineTransform(translationX: 0, y: -1))
        let rim = below.subtracting(ink)
        if rims.count >= 4 { rims.removeFirst() }
        rims.append((ink, rim))
        return rim
    }
    private static var rims: [(ink: CGPath, rim: CGPath)] = []

    /// Margin for the text shadow on pictures, so it isn't clipped.
    static let margin: CGFloat = 6
    /// From the view's edge to its letters.
    static let inkInset = margin + 2
    static let size = NSSize(width: 28 * WordmarkView.aspect + margin * 2, height: 28 + margin * 2)
    /// On a space picture (`EmptyPageBackdrop`) the engraving isn't legible, so the text draws white with a soft shadow
    /// (`Color.markOnPicture`).
    var onPicture = false { didSet { if onPicture != oldValue { needsDisplay = true } } }
    /// On a see-through frame the engraving can't read over every desktop, so the text draws in the sidebar's quiet ink.
    var onGlass = false { didSet { if onGlass != oldValue { needsDisplay = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); needsDisplay = true }
    override func layout() { super.layout(); needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        // A dark space has little to shade, so light carries the cut; a light one has little to light, so shade does.
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let ink = WordmarkView.outline(in: bounds.insetBy(dx: Self.inkInset, dy: Self.inkInset))
        if onPicture {
            var fill = NSColor.white.cgColor, shade = NSColor.black.cgColor
            effectiveAppearance.performAsCurrentDrawingAppearance {
                fill = Tokens.Color.markOnPicture.cgColor
                shade = Tokens.Color.markOnPictureShadow.cgColor
            }
            context.saveGState()
            context.setShadow(offset: CGSize(width: 0, height: -Tokens.Shadow.liftDrop), blur: Tokens.Shadow.liftRadius, color: shade)
            context.addPath(ink)
            context.setFillColor(fill)
            context.fillPath()
            context.restoreGState()
            return
        }
        if onGlass {
            var fill = NSColor.black.cgColor
            effectiveAppearance.performAsCurrentDrawingAppearance { fill = Tokens.Color.textSecondary.cgColor }
            context.addPath(ink)
            context.setFillColor(fill)
            context.fillPath()
            return
        }
        // The rim of light under each letter: the outline nudged down, less the letters themselves.
        context.saveGState()
        context.addPath(Self.rim(of: ink))
        context.setFillColor(NSColor.white.withAlphaComponent(dark ? 0.2 : 0.75).cgColor)
        context.fillPath()
        context.restoreGState()

        // The floor: a shade darker than a light surface; on a dark one, darker can't show, so it takes a breath of light.
        context.saveGState()
        context.addPath(ink)
        context.setFillColor((dark ? NSColor.white.withAlphaComponent(0.07) : NSColor.black.withAlphaComponent(0.025)).cgColor)
        context.fillPath()
        context.restoreGState()

        // The upper wall's shadow, inside the letters: everything but the letters casts it, clipped to them.
        context.saveGState()
        context.addPath(ink); context.clip()
        let surround = CGMutablePath(); surround.addRect(bounds.insetBy(dx: -20, dy: -20)); surround.addPath(ink)
        context.setShadow(offset: CGSize(width: 0, height: -1.2), blur: 1.4,
                          color: NSColor.black.withAlphaComponent(dark ? 0.6 : 0.13).cgColor)
        context.addPath(surround)
        context.setFillColor(NSColor.black.cgColor)
        context.fillPath(using: .evenOdd)
        context.restoreGState()
    }
}

/// The widened column's edge over the empty card, which shows the window's frame (`PageCardView.showsFrame`), so the two
/// are one ground: a hairline and a soft shadow on the page's side, as the hidden sidebar's card has over the page
/// (#1010). Nothing beside a page's card, whose own rounded edge is there.
final class WidenedEdgeView: NSView {
    /// How far onto the page the shadow falls, and so how wide this is.
    static let reach = Tokens.Shadow.panelRadius * 2

    /// The shadow of what lies past the edge, clipped to the page's side, and the hairline.
    private let clip = CALayer(), cast = CALayer(), line = CAShapeLayer(), page = CAShapeLayer()
    private(set) var isShown = false
    /// The sidebar is on the right: the page's side is the left.
    var isOnRight = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        isHidden = true
        clip.masksToBounds = true
        clip.mask = page
        line.fillColor = nil
        line.lineWidth = 2 * Tokens.Metric.hairline
        clip.opacity = 0
        clip.addSublayer(cast)
        clip.addSublayer(line)
        layer?.addSublayer(clip)
        paint()
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    nonisolated override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Stroke only the edge facing the sidebar. The page mask keeps the inner half of
    /// the stroke and the shadow falling onto the page, including around both bends.
    func outline(_ path: CGPath, radius: CGFloat) {
        let rect = path.boundingBoxOfPath
        let x = isOnRight ? rect.maxX : rect.minX
        let end = x + (isOnRight ? -radius : radius)
        let edge = CGMutablePath()
        edge.move(to: CGPoint(x: end, y: rect.minY))
        if radius > 0 {
            edge.addArc(tangent1End: CGPoint(x: x, y: rect.minY), tangent2End: CGPoint(x: x, y: rect.midY), radius: radius)
        }
        edge.addLine(to: CGPoint(x: x, y: rect.maxY - radius))
        if radius > 0 {
            edge.addArc(tangent1End: CGPoint(x: x, y: rect.maxY), tangent2End: CGPoint(x: end, y: rect.maxY), radius: radius)
        }
        let outside = x + (isOnRight ? Self.reach : -Self.reach)
        Tokens.Motion.withoutAnimation {
            clip.frame = bounds
            page.frame = clip.bounds
            page.path = path
            line.frame = clip.bounds
            line.path = edge.copy()
            edge.addLine(to: CGPoint(x: outside, y: rect.maxY))
            edge.addLine(to: CGPoint(x: outside, y: rect.minY))
            edge.closeSubpath()
            cast.frame = clip.bounds
            cast.shadowPath = edge
        }
    }

    /// There or not. Coming or going while this shows it fades, so a page opened there takes over with no flash.
    func show(_ shown: Bool) {
        let fades = !isHidden
        isHidden = false
        Tokens.Motion.withoutAnimation {
            guard shown != isShown else { return }
            isShown = shown
            let from = clip.presentation()?.opacity ?? clip.opacity
            clip.opacity = shown ? 1 : 0
            clip.removeAnimation(forKey: "show")
            guard fades else { return }
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = from
            fade.duration = Tokens.Motion.crossfade * Tokens.Motion.debugSlowdown
            clip.add(fade, forKey: "show")
        }
    }

    /// Put with the sidebar's edge at `edge` (the superview's terms), travelling there from `from` on `curve`, or at
    /// once. `leaving`, it's gone as the edge gets home, where the column has none.
    func place(at edge: CGFloat, from: CGFloat?, curve: Tokens.Motion.Curve?, delay: TimeInterval, leaving: Bool, radius: CGFloat) {
        guard let superview, let layer else { return }
        let shown = isHidden ? 0 : (layer.presentation() ?? layer).opacity
        Tokens.Motion.withoutAnimation {
            let width = max(Self.reach, radius + Tokens.Metric.hairline)
            frame = NSRect(x: isOnRight ? edge - width : edge, y: 0, width: width, height: superview.bounds.height)
        }
        ["travel", "fade"].forEach { layer.removeAnimation(forKey: $0) }
        guard let from, let curve else { return }
        let begin = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        let travel = CABasicAnimation(keyPath: "position.x")
        travel.isAdditive = true
        travel.fromValue = from - edge
        travel.toValue = 0
        travel.timingFunction = curve.timing
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = shown
        fade.toValue = leaving ? 0 : 1
        // It holds there until the column is laid out.
        fade.isRemovedOnCompletion = !leaving
        for (key, move) in [("travel", travel), ("fade", fade)] {
            move.duration = curve.duration * Tokens.Motion.debugSlowdown
            move.beginTime = begin
            move.fillMode = .both
            layer.add(move, forKey: key)
        }
    }

    /// The column at rest, or another form.
    func hide() {
        guard !isHidden else { return }
        isHidden = true
        ["travel", "fade"].forEach { layer?.removeAnimation(forKey: $0) }
        isShown = false
        Tokens.Motion.withoutAnimation { clip.opacity = 0 }
        clip.removeAnimation(forKey: "show")
    }

    private func paint() {
        Tokens.Motion.withoutAnimation {
            line.strokeColor = cgColor(Tokens.Color.panelEdge)
            cast.shadowColor = cgColor(Tokens.Color.panelShadow)
            cast.shadowOpacity = 1
            cast.shadowRadius = Tokens.Shadow.panelRadius
            cast.shadowOffset = .zero
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        paint()
    }

    #if DEBUG
    var debugOutline: CGPath? { line.path }
    /// Where it is in the superview's terms and its line's color, while it shows.
    var debugPieces: [(frame: NSRect, line: CGColor?)] { isShown && !isHidden ? [(frame, line.strokeColor)] : [] }
    #endif
}

/// A page as it will show, drawn from what's at hand, for a swipe between spaces: a tab's picture on its page color,
/// or a space's empty page with the wordmark, dressed as the page card is (`wear`).
final class SwipePageView: NSView {
    private let surface = FlippedView()
    /// Where one page is on its card; `picture` fills it.
    private let pageView = NSView()
    private let picture = CALayer()
    /// What the card says of a page with nothing to show, as the live card does.
    private var loadingCard: LoadingCardView?
    /// A file's bar over the page, as last pictured.
    private let fileBarView = NSView()
    private let fileBar = CALayer()
    /// One page's card: its top under the bar above the page, and the room a file's bar takes under that.
    private var band: CGFloat = 0
    private var under: CGFloat = 0
    private let backdrop = EmptyPageBackdrop()
    private let mark = EmptySpaceMark()
    /// The field and favorites on an empty page's picture.
    private let search = EmptyPageSearch()
    private let edge = CALayer()
    private let ambient = CALayer()
    /// The tab shown; nil for a space's empty page.
    private(set) var shownTab: UUID?
    private(set) var worn = PageCardView.Look()
    /// Showing an empty page with no ground of its own: the frame shows through, so it wears no edge or shadow.
    private(set) var showsFrame = false
    /// The size last laid out: a swipe shows the same page every frame, and only a new size needs laying out again.
    private var laidOut: NSSize?
    /// A split's panes, each its own card where it sits; none for one page.
    private var paneViews: [SwipePaneView] = []
    private var paneFrames: [NSRect] = []
    private var shownPanes: [SwipePane] = []
    /// Whether it shows a split, see-through between its panes.
    var showsSplit: Bool { !paneFrames.isEmpty }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        ambient.zPosition = -1
        ambient.backgroundColor = .clear
        layer?.addSublayer(ambient)
        surface.wantsLayer = true
        surface.layer?.cornerRadius = Tokens.Radius.card
        surface.layer?.cornerCurve = .continuous
        surface.layer?.masksToBounds = true
        // Its edges and corners drawn as the page card's are, so the two show the same.
        surface.layer?.allowsEdgeAntialiasing = true
        surface.layer?.edgeAntialiasingMask = [.layerLeftEdge, .layerRightEdge, .layerBottomEdge, .layerTopEdge]
        addSubview(surface)
        surface.addSubview(backdrop)
        surface.addSubview(mark)
        surface.addSubview(search)
        backdrop.onPictureChange = { [weak self] shown in
            self?.mark.onPicture = shown
            self?.search.onPicture = shown
        }
        picture.contentsGravity = .resizeAspectFill
        picture.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "backgroundColor": NSNull()]
        fileBar.contentsGravity = .resize
        fileBar.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        for (view, layer) in [(pageView, picture), (fileBarView, fileBar)] {
            view.wantsLayer = true
            view.layer?.masksToBounds = true
            layer.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
            layer.frame = view.bounds
            view.layer?.addSublayer(layer)
            surface.addSubview(view)
        }
        edge.cornerCurve = .continuous
        edge.zPosition = 10
        edge.actions = ["bounds": NSNull(), "position": NSNull()]
        surface.layer?.addSublayer(edge)
        isHidden = true
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        laidOut = bounds.size
        surface.frame = bounds
        backdrop.frame = bounds
        mark.frame = BrowserRootView.markFrame(in: bounds)
        if search.isShown { search.place(over: bounds) }
        Tokens.Motion.withoutAnimation {
            edge.frame = bounds
            ambient.frame = bounds
        }
        placePage()
        placePanes()
    }

    /// One page's picture where the page is on its card: under the band and a file's bar.
    private func placePage() {
        Tokens.Motion.withoutAnimation {
            let top = band + under
            pageView.frame = NSRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top))
            picture.frame = pageView.bounds
            loadingCard?.place(pageView.bounds, page: pageView.bounds)
            fileBarView.frame = NSRect(x: 0, y: band, width: bounds.width, height: under)
            fileBar.frame = fileBarView.bounds
        }
    }

    /// Each pane where it sits and the shadow cast from them, or from the whole page for one.
    private func placePanes() {
        Tokens.Motion.withoutAnimation {
            for (view, frame) in zip(paneViews, paneFrames) { view.frame = frame }
            // A split casts its shadow from each pane, never from the gap between them.
            let outline = CGMutablePath()
            for frame in paneFrames.isEmpty ? [bounds] : paneFrames {
                outline.addRoundedRect(in: frame, cornerWidth: worn.radius, cornerHeight: worn.radius)
            }
            layer?.shadowPath = outline
            ambient.shadowPath = outline
        }
    }

    /// Takes on the page card's corners, edge and shadows.
    func wear(_ look: PageCardView.Look) {
        guard look != worn else { return }
        worn = look
        dress()
    }

    private func dress() {
        let look = worn
        Tokens.Motion.withoutAnimation {
            for part in [surface.layer, edge].compactMap({ $0 }) {
                part.cornerRadius = look.radius
                part.maskedCorners = look.corners
            }
            edge.borderColor = look.edgeColor
            edge.borderWidth = showsFrame || !paneFrames.isEmpty ? 0 : look.edgeWidth
            edge.opacity = look.edgeOpacity
            for view in paneViews {
                guard let pane = view.layer else { continue }
                pane.cornerRadius = look.radius
                pane.borderColor = look.edgeColor.flatMap { $0.copy(alpha: $0.alpha * CGFloat(look.edgeOpacity)) }
                pane.borderWidth = look.edgeWidth
            }
            layer?.shadowColor = look.shadowColor
            layer?.shadowOpacity = showsFrame ? 0 : look.shadowOpacity
            layer?.shadowRadius = look.shadowRadius
            layer?.shadowOffset = look.shadowOffset
            ambient.shadowColor = look.ambientColor
            ambient.shadowOpacity = showsFrame ? 0 : look.ambientOpacity
            ambient.shadowRadius = look.ambientRadius
            ambient.shadowOffset = .zero
        }
        // Placed now: the window may not lay out again before the swipe's next frame goes to the screen.
        placePanes()
        needsLayout = true
    }

    #if DEBUG
    var debugLoadingCard: LoadingCardView? { loadingCard }
    /// One page's ground as drawn.
    var debugGround: CGColor? { picture.backgroundColor }
    /// The wordmark's frame in the window as laid out now, nil while a tab shows.
    var debugMarkFrame: NSRect? { mark.isHidden ? nil : mark.convert(mark.bounds, to: nil) }
    /// The corners and edge as drawn: radius, corners, curve, clipped.
    var debugShape: (radius: CGFloat, corners: CACornerMask, continuous: Bool, clips: Bool, edge: CGFloat) {
        let shown = surface.layer?.presentation() ?? surface.layer
        return (shown?.cornerRadius ?? 0, shown?.maskedCorners ?? [], shown?.cornerCurve == .continuous, shown?.masksToBounds == true, edge.borderWidth)
    }
    /// Each pane's card frame as set now, and the bounds of the shadow cast.
    var debugPanes: (frames: [NSRect], shadow: NSRect) {
        (paneViews.filter { !$0.isHidden }.map(\.frame), layer?.shadowPath?.boundingBoxOfPath ?? .zero)
    }
    /// Each pane as drawn now, in the window: its card, its strip while one shows (and how strong) and its page's picture.
    var debugPaneParts: [(tab: UUID, card: NSRect, strip: NSRect?, stripAlpha: CGFloat, page: NSRect)] {
        zip(paneViews, shownPanes).filter { !$0.0.isHidden }.compactMap { view, pane in
            guard let tab = pane.tab else { return nil }
            return (tab.id, view.convert(view.bounds, to: nil), view.header.isHidden ? nil : view.header.convert(view.header.bounds, to: nil),
                    view.header.alphaValue, view.pageView.convert(view.pageView.bounds, to: nil))
        }
    }
    /// Where one page's picture is drawn, in the window.
    var debugPage: NSRect { pageView.convert(pageView.bounds, to: nil) }
    /// Each pane's card ground as drawn.
    var debugGrounds: [CGColor?] { paneViews.filter { !$0.isHidden }.map { $0.layer?.backgroundColor } }
    /// The strip drawn for each pane, shown or not.
    var debugStrips: [PaneHeaderView] { paneViews.filter { !$0.isHidden }.map(\.header) }
    #endif

    /// Hidden, it lets go of what it showed: the pictures, and each strip's watch on its page.
    override var isHidden: Bool {
        didSet {
            guard isHidden, !oldValue else { return }
            picture.contents = nil
            fileBar.contents = nil
            loadingCard?.leave(fading: false)
            paneViews.forEach { $0.release() }
        }
    }

    /// Shows `tab` as its picture, or `space`'s empty page when there's no tab, in that space's light or dark; a split
    /// as its `panes`, each picture where its pane sits.
    /// One page's card has `band` of its top under the bar above the page, and a file's bar `under` that.
    func show(_ tab: Tab?, of space: SpaceInfo, panes: [SwipePane] = [], band: CGFloat = 0, under: CGFloat = 0, search favorites: [[Bookmark]]? = nil) {
        shownTab = tab?.id
        let look = space.windowAppearance
        if appearance !== look { appearance = look }
        backdrop.isHidden = tab != nil
        showSearch(tab == nil ? favorites : nil, of: space)
        backdrop.isActive = tab == nil
        let split = tab == nil || panes.count < 2 ? [] : panes
        showPanes(split, in: look)
        if let tab {
            let image: Any? = split.isEmpty ? tab.swipePicture : nil
            if (picture.contents as AnyObject?) !== (image as AnyObject?) { picture.contents = image }
            let ground = split.isEmpty ? Self.ground(Self.restingGround(of: tab), in: look) : nil
            if picture.backgroundColor != ground { picture.backgroundColor = ground }
            LoadingCardView.picture(split.isEmpty ? tab : nil, in: pageView, &loadingCard)
            // The card's own ground behind the band and a file's bar.
            if surface.layer?.backgroundColor != ground { Tokens.Motion.withoutAnimation { surface.layer?.backgroundColor = ground } }
            let bar: CGImage? = split.isEmpty && under > 0 ? tab.fileBarPicture : nil
            if fileBar.contents as AnyObject? !== bar { fileBar.contents = bar }
            let (top, room) = split.isEmpty ? (band, under) : (0, 0)
            if top != self.band || room != self.under {
                self.band = top
                self.under = room
                placePage()
            }
        } else {
            picture.contents = nil
            picture.backgroundColor = nil
            fileBar.contents = nil
            loadingCard?.leave(fading: false)
            if surface.layer?.backgroundColor != nil { Tokens.Motion.withoutAnimation { surface.layer?.backgroundColor = nil } }
            let kept = Library.shared.space(space.id) ?? space
            backdrop.show(ground: EmptyPage.ground(for: kept, isPrivate: false), picture: EmptyPage.picture(for: kept, isPrivate: false), animated: false)
            mark.onGlass = EmptyPage.onGlass(for: kept, isPrivate: false)
        }
        let frame = tab == nil && EmptyPage.showsFrame(for: space, isPrivate: false)
        if frame != showsFrame { showsFrame = frame; dress() }
        // Laid out now: a swipe's first move and its landing go to the screen before the window lays out again.
        if laidOut != bounds.size { needsLayout = true; layoutSubtreeIfNeeded() }
    }

    /// A tab's card ground as it rests: its page's color, or the space's while nothing of a page shows, as its card has.
    static func restingGround(of tab: Tab) -> NSColor? {
        tab.comesOnSurface ? LoadingCardView.ground(of: Library.shared.space(tab.spaceID), isPrivate: tab.isPrivate) : solid(tab.restingPageColor)
    }

    /// What the field and favorites were last placed for.
    private var searched: (space: SpaceInfo, favorites: [[Bookmark]], size: NSSize)?

    private func showSearch(_ favorites: [[Bookmark]]?, of space: SpaceInfo) {
        if let favorites {
            // A swipe asks on every move.
            let kept = Library.shared.space(space.id) ?? space
            if search.isShown, let searched, searched.space == kept, searched.favorites == favorites, searched.size == bounds.size { return }
            searched = (kept, favorites, bounds.size)
            search.show(favorites, of: kept, isPrivate: false)
            search.place(over: bounds)
        }
        search.setShown(favorites != nil, animated: false)
        mark.frame = BrowserRootView.markFrame(in: bounds)
        mark.isHidden = shownTab != nil || (favorites != nil && !EmptyPagePlan.showsMark(in: bounds))
    }

    /// The setting went on or off: a picture drawn before is drawn again when it's next shown.
    func emptySearchChanged() {
        search.setShown(false, animated: false)
        mark.frame = BrowserRootView.markFrame(in: bounds)
        mark.isHidden = shownTab != nil
    }

    #if DEBUG
    var debugSearch: EmptyPageSearch { search }
    #endif

    /// A page's color, unless clear: a card is never a hole for what's behind it (`PageCardView`).
    static func solid(_ color: NSColor?) -> NSColor? {
        guard let color, color.alphaComponent > 0.01 else { return nil }
        return color
    }

    /// A card's ground as drawn in `look`: its page's color, or the plain card's.
    static func ground(_ color: NSColor?, in look: NSAppearance) -> CGColor {
        var ground = NSColor.white.cgColor
        look.performAsCurrentDrawingAppearance { ground = (color ?? Tokens.Color.cardBackground).cgColor }
        return ground
    }

    /// Makes the views for a split of `count` pages, so showing one only places them.
    func ready(panes count: Int) {
        guard paneViews.count < count else { return }
        while paneViews.count < count {
            let pane = SwipePaneView()
            pane.isHidden = true
            surface.addSubview(pane)
            paneViews.append(pane)
        }
        dress()
    }

    var paneCount: Int { paneViews.count }

    /// Lays out pane `i`'s card as it is, shown or not.
    func layOutPane(_ i: Int) {
        guard paneViews.indices.contains(i) else { return }
        paneViews[i].layoutSubtreeIfNeeded()
    }

    /// Pane `i` of a split's `panes` as its own card, the others left as they are: so a split can be dressed ahead a
    /// pane a turn.
    func showPane(_ i: Int, of panes: [SwipePane], in look: NSAppearance) {
        ready(panes: panes.count)
        guard panes.indices.contains(i), let tab = panes[i].tab else { return }
        let view = paneViews[i]
        Tokens.Motion.withoutAnimation {
            let image: Any? = tab.swipePicture
            if (view.page.contents as AnyObject?) !== (image as AnyObject?) { view.page.contents = image }
            let bar: CGImage? = panes[i].under > 0 ? tab.fileBarPicture : nil
            if view.fileBar.contents as AnyObject? !== bar { view.fileBar.contents = bar }
            // Its frame first: the strip and the page are placed from it, and laid out now, before the frame
            // goes to the screen (a lift flushes at once).
            if view.frame != panes[i].frame { view.frame = panes[i].frame }
            view.show(panes[i], in: look)
            if view.isHidden { view.isHidden = false }
        }
    }

    /// Each pane of a split as its own card: its strip and its page's picture where they sit; none hides them.
    private func showPanes(_ panes: [SwipePane], in look: NSAppearance) {
        ready(panes: panes.count)
        for (i, view) in paneViews.enumerated() {
            guard panes.indices.contains(i), panes[i].tab != nil else {
                if !view.isHidden { view.isHidden = true; view.release() }
                continue
            }
            showPane(i, of: panes, in: look)
        }
        shownPanes = panes
        let frames = panes.map(\.frame)
        if frames != paneFrames {
            paneFrames = frames
            dress()
        }
    }
}

/// One page of a split as a swipe between spaces shows it: its card where it rests, and what's on the card.
struct SwipePane: Equatable {
    /// Not kept: a page closed while its picture is put away is gone.
    weak var tab: Tab?
    /// The card's frame in the picture.
    var frame: NSRect
    /// The card's top under the bar above the page.
    var band: CGFloat = 0
    /// Its strip on the card; none for one up in the bar.
    var strip: PageCardView.Strip?
    /// The page you're in: the others' strips dim.
    var focused = true
    var shape: TileShape
    /// The room a file's bar takes over the page, under the strip.
    var under: CGFloat = 0
    /// The page's own color, for the card's ground and the strip's ink; none for the plain card's.
    var ground: NSColor?

    static func == (a: SwipePane, b: SwipePane) -> Bool {
        a.tab === b.tab && a.frame == b.frame && a.band == b.band && a.strip == b.strip && a.focused == b.focused && a.shape == b.shape
            && a.under == b.under && a.ground == b.ground
    }
}

/// A split's page in a swipe's picture: the card's ground, the pane's own strip as its card has it (`PageCardView`),
/// and the page's picture under it, where the page is.
final class SwipePaneView: NSView {
    nonisolated override var isFlipped: Bool { true }
    /// Where the page is on the card; `page`, its picture, fills it.
    let pageView = NSView()
    let page = CALayer()
    private var loadingCard: LoadingCardView?
    /// A file's bar over the page, as last pictured.
    private let fileBarView = NSView()
    let fileBar = CALayer()
    let header = PaneHeaderView()
    /// Under a strip the pointer brought over the page, as the card's own backing is.
    private let stripBacking = ColorView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = true
        layer?.cornerCurve = .continuous
        pageView.wantsLayer = true
        pageView.layer?.masksToBounds = true
        page.contentsGravity = .resizeAspectFill
        page.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        page.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        page.frame = pageView.bounds
        pageView.layer?.addSublayer(page)
        addSubview(pageView)
        fileBarView.wantsLayer = true
        fileBar.contentsGravity = .resize
        fileBar.autoresizingMask = [.layerWidthSizable, .layerHeightSizable]
        fileBar.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        fileBarView.layer?.addSublayer(fileBar)
        addSubview(fileBarView)
        stripBacking.isHidden = true
        addSubview(stripBacking)
        header.makePicture()
        header.isHidden = true
        addSubview(header)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError() }
    override func accessibilityChildren() -> [Any]? { [] }

    private var shown: SwipePane?
    private var shownLook: NSAppearance.Name?
    private var placed = NSSize.zero
    /// The strip is watching its page.
    private var watches = false

    /// Lets go of the page: its picture, and the strip's watch on it.
    func release() {
        page.contents = nil
        fileBar.contents = nil
        loadingCard?.leave(fading: false)
        if watches { header.show(nil); watches = false }
    }

    /// Dresses the strip for `pane`, drawn in `look`, and places it and the page as the pane's card does, laid out
    /// at once. The same pane at the same size as last time is left as it is.
    func show(_ pane: SwipePane, in look: NSAppearance) {
        guard let tab = pane.tab else { return }
        LoadingCardView.picture(tab, in: pageView, &loadingCard)
        let old = shown
        let stripShows = pane.strip.map { !($0.floats && !$0.revealed) } ?? false
        guard old != pane || shownLook != look.name || placed != bounds.size || (stripShows && !watches) else { return }
        shown = pane
        shownLook = look.name
        let ground = Self.cgGround(pane.ground, in: look)
        if layer?.backgroundColor != ground { layer?.backgroundColor = ground }
        if let strip = pane.strip, stripShows {
            if old?.tab !== tab || old?.shape != pane.shape || header.tab !== tab {
                header.dress(for: tab, in: pane.shape, vertical: pane.shape.isStacked, zoomed: false)
            } else if !watches {
                header.show(tab)
            }
            watches = true
            // The strip lies on the card's ground, as the card's own does, its ink read in the card's light or dark.
            header.look = look
            header.ground = pane.ground ?? Tokens.Color.cardBackground
            header.alphaValue = PageCardView.stripAlpha(strip, focused: pane.focused)
            header.isHidden = false
            stripBacking.isHidden = !(strip.floats && strip.revealed)
            stripBacking.color = header.ground ?? Tokens.Color.cardBackground
        } else {
            header.isHidden = true
            stripBacking.isHidden = true
        }
        place()
        header.needsLayout = true
        layoutSubtreeIfNeeded()
    }

    private static func cgGround(_ color: NSColor?, in look: NSAppearance) -> CGColor { SwipePageView.ground(color, in: look) }

    override func layout() {
        super.layout()
        place()
    }

    private func place() {
        guard let pane = shown else { return }
        placed = bounds.size
        Tokens.Motion.withoutAnimation {
            let barTop = PageCardView.pageTop(band: pane.band, strip: pane.strip), top = barTop + pane.under
            pageView.frame = NSRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top))
            page.frame = pageView.bounds
            loadingCard?.place(pageView.bounds, page: pageView.bounds)
            fileBarView.frame = NSRect(x: 0, y: barTop, width: bounds.width, height: pane.under)
            fileBar.frame = fileBarView.bounds
            if let strip = pane.strip {
                header.frame = NSRect(x: 0, y: pane.band - PageCardView.stripAway(strip), width: bounds.width, height: PaneHeaderView.height)
                stripBacking.frame = header.frame
            }
        }
    }
}

/// Drawing a swipe's hidden views ahead, while the window is idle, so the first swipe after a window opens only shows
/// what's already drawn: each view drawn once, out of sight, a step per turn of the run loop.
enum SwipeAhead {
    /// The longest a step held the main thread, in seconds.
    static var longestStep: CFTimeInterval = 0
    static var steps = 0

    /// Typed or scrolled just now: drawing waits for a still moment.
    static var inputIsRecent: Bool {
        [CGEventType.keyDown, .scrollWheel, .leftMouseDragged].contains {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0) < 0.5
        }
    }

    /// Draws hidden `view` and everything in it now, invisible, and hides it again: its layers keep what was drawn.
    static func draw(_ view: NSView) {
        guard view.isHidden, view.window != nil, view.bounds.width > 0, view.bounds.height > 0 else { return }
        let alpha = view.alphaValue
        Tokens.Motion.withoutAnimation {
            view.alphaValue = 0
            view.isHidden = false
            view.layoutSubtreeIfNeeded()
            view.displayIfNeeded()
            view.isHidden = true
            view.alphaValue = alpha
        }
    }

    /// Where the longest step was run from.
    static var longestAt = ""

    /// Runs `work` as one step, timed.
    static func step(_ work: () -> Void, at place: String = #fileID, line: Int = #line) {
        let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
        work()
        let took = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start) / 1e9
        if took > longestStep { longestStep = took; longestAt = "\(place):\(line)" }
        steps += 1
    }
}
