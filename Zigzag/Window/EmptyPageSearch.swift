import AppKit

/// The empty page with Search on the empty page on: the wordmark, the search field and the favorites, one group with one
/// center on the page. Top-down, in the page's own coordinates or its superview's, as `page` is.
struct EmptyPagePlan: Equatable {
    var field: NSRect
    /// One for each favorite that fits, in order; the rest are in the sidebar only.
    var favorites: [NSRect]

    static let rowHeight = Tokens.Sidebar.button
    static let gap = Tokens.Space.x2
    /// From the field to the favorites, and what's kept free at the page's bottom.
    static let clearance = Tokens.Space.x4
    /// From the wordmark's letters down to the field, and from the page's top to the letters at the least.
    static let markGap = Tokens.Space.x8
    static let markTop = Tokens.Space.x6
    static let mostRows = 2
    /// How far down the page the field's middle is, with room for it.
    static let middle: CGFloat = 0.375

    static func plan(page: NSRect, widths: [CGFloat]) -> EmptyPagePlan {
        let field = fieldFrame(in: page)
        var rows: [[CGFloat]] = []
        for width in widths {
            let used = rows.last.map { $0.reduce(0, +) + gap * CGFloat($0.count) } ?? .infinity
            if used + width <= field.width {
                rows[rows.count - 1].append(width)
            } else {
                let bottom = field.maxY + clearance + CGFloat(rows.count + 1) * rowHeight + CGFloat(rows.count) * gap
                guard rows.count < mostRows, bottom + clearance <= page.maxY else { break }
                rows.append([width])
            }
        }
        var favorites: [NSRect] = []
        var y = field.maxY + clearance
        for row in rows {
            var x = round(field.midX - (row.reduce(0, +) + gap * CGFloat(row.count - 1)) / 2)
            for width in row {
                favorites.append(NSRect(x: x, y: y, width: width, height: rowHeight))
                x += width + gap
            }
            y += rowHeight + gap
        }
        return EmptyPagePlan(field: field, favorites: favorites)
    }

    /// Where the field is, and the command bar opened from this page: higher when the bar's whole list wouldn't fit
    /// under it, never so high that the wordmark has no room.
    static func fieldFrame(in page: NSRect) -> NSRect {
        // Even, so it has the same center as everything else here.
        let width = floor(min(Tokens.Metric.commandBarWidth, page.width - CommandBarPlacement.pageMargin * 2) / 2) * 2
        let top = max(fieldTop, min(floor(page.height * middle) - fieldHeight / 2, page.height - CommandBarController.fullHeight))
        let fits = showsMark(in: page) ? top : max(0, min(top, page.height - fieldHeight - clearance))
        return NSRect(x: round(page.midX - width / 2), y: page.minY + fits, width: width, height: fieldHeight)
    }

    /// `EmptySpaceMark`'s frame over the field.
    static func markFrame(in page: NSRect) -> NSRect {
        let size = EmptySpaceMark.size
        return NSRect(x: round(page.midX - size.width / 2), y: fieldFrame(in: page).minY - markRise, width: size.width, height: size.height)
    }

    static func showsMark(in page: NSRect) -> Bool { page.height >= leastHeight }

    private static let fieldHeight = Tokens.Metric.commandBarFieldHeight
    /// The mark's top over the field's.
    private static var markRise: CGFloat { markGap + EmptySpaceMark.size.height - EmptySpaceMark.inkInset }
    /// The field's top at the least, the wordmark over it.
    private static var fieldTop: CGFloat { markTop + markRise - EmptySpaceMark.inkInset }
    private static var leastHeight: CGFloat { fieldTop + fieldHeight + clearance }

    /// `markFrame`'s top as the served page writes it (`ViewportPage`), and the height under which there's no mark.
    static var markCSS: (top: String, leastHeight: String) {
        ("calc(max(\(Int(fieldTop))px, min(round(down, \(middle * 100)%, 1px) - \(Int(fieldHeight / 2))px, 100% - \(Int(CommandBarController.fullHeight))px)) - \(Int(markRise))px)",
         "\(Int(leastHeight))px")
    }
}

/// The inks and washes of what's on the empty page: on the window's frame, on a space's picture, or on a private
/// window's card.
struct EmptyPageColors {
    var tile: NSColor, tileHover: NSColor, tilePressed: NSColor
    var prompt: NSColor, name: NSColor

    init(space: SpaceInfo?, isPrivate: Bool, onPicture: Bool) {
        let theme = Brand.Theme.of(isPrivate ? nil : space), text = Tokens.Color.textPrimary
        let anything = !isPrivate && (onPicture || theme.glassSpace != nil)
        let grounds = isPrivate ? [Tokens.Color.cardBackground] : theme.washGrounds
        // The bar's own ink where it reads at rest, else the next one up.
        prompt = Self.ink([Tokens.Color.textTertiary, Tokens.Color.textSecondary, Self.faded(text, 0.68)], else: text,
                          on: (anything ? [.black, .white] : grounds).map { Self.laid(FloatingPanelView.surface(of: Brand.Theme.of(space)), on: $0) })
        guard !isPrivate, !onPicture else {
            // A panel's own color under everything on a picture, as nothing else reads on any photo.
            let ground = isPrivate ? Tokens.Color.cardBackground : theme.panel
            tile = ground
            tileHover = Self.laid(Tokens.Chrome.buttonWash(pressed: false, on: [ground]), on: ground)
            tilePressed = Self.laid(Tokens.Chrome.buttonWash(pressed: true, on: [ground]), on: ground)
            name = Self.ink([text], else: text, on: [tile, tileHover, tilePressed])
            return
        }
        let row = theme.rowInk
        var tiles = [Tokens.Chrome.openWash(.closedHover, on: grounds), Tokens.Chrome.buttonWash(pressed: false, on: grounds),
                     Tokens.Chrome.buttonWash(pressed: true, on: grounds)]
        if theme.glassSpace != nil {
            // On clear glass the desktop can be any color: as much of the panel's color under the words as they need to read.
            let back = Self.backing(theme.panel, under: tiles, for: row, on: grounds)
            tiles = tiles.map { Self.stacked($0, on: back) }
        }
        (tile, tileHover, tilePressed) = (tiles[0], tiles[1], tiles[2])
        name = Self.ink([row], else: row, on: tiles.flatMap { fill in grounds.map { Self.laid(fill, on: $0) } })
    }

    /// The least of `color` that, with each of `washes` on it, leaves `ink` 4.5:1 on every one of `grounds`.
    private static func backing(_ color: NSColor, under washes: [NSColor], for ink: NSColor, on grounds: [NSColor]) -> NSColor {
        NSColor(name: nil) { appearance in
            let color = color.resolved(in: appearance), ink = ink.resolved(in: appearance)
            let washes = washes.map { $0.resolved(in: appearance) }, grounds = grounds.map { $0.resolved(in: appearance) }
            for step in 0..<50 {
                let back = color.withAlphaComponent(CGFloat(step) / 50)
                let reads = grounds.allSatisfy { ground in
                    washes.allSatisfy { wash in
                        let under = blend(wash, over: blend(back, over: ground))
                        return Brand.contrast(blend(ink, over: under), under) >= 4.55
                    }
                }
                if reads { return back }
            }
            return color
        }
    }

    /// `wash` on a see-through `back`, as one color.
    private static func stacked(_ wash: NSColor, on back: NSColor) -> NSColor {
        NSColor(name: nil) {
            let top = wash.resolved(in: $0), under = back.resolved(in: $0)
            let a = top.alphaComponent, b = under.alphaComponent * (1 - a), all = a + b
            guard all > 0 else { return .clear }
            func mix(_ x: CGFloat, _ y: CGFloat) -> CGFloat { (x * a + y * b) / all }
            return NSColor(srgbRed: mix(top.redComponent, under.redComponent), green: mix(top.greenComponent, under.greenComponent),
                           blue: mix(top.blueComponent, under.blueComponent), alpha: all)
        }
    }

    static func laid(_ wash: NSColor, on ground: NSColor) -> NSColor {
        NSColor(name: nil) { blend(wash.resolved(in: $0), over: ground.resolved(in: $0)) }
    }

    static func blend(_ top: NSColor, over ground: NSColor) -> NSColor {
        let a = top.alphaComponent
        return NSColor(srgbRed: top.redComponent * a + ground.redComponent * (1 - a), green: top.greenComponent * a + ground.greenComponent * (1 - a),
                       blue: top.blueComponent * a + ground.blueComponent * (1 - a), alpha: 1)
    }

    private static func faded(_ ink: NSColor, _ alpha: CGFloat) -> NSColor {
        NSColor(name: nil) { let c = ink.resolved(in: $0); return c.withAlphaComponent(c.alphaComponent * alpha) }
    }

    /// The first of `inks` at 4.5:1 or more on every one of `grounds`; with none, `last` made solid, then black or white.
    private static func ink(_ inks: [NSColor], else last: NSColor, on grounds: [NSColor]) -> NSColor {
        NSColor(name: nil) { appearance in
            let under = grounds.map { $0.resolved(in: appearance) }
            let worst = { (ink: NSColor) -> Double in under.map { Brand.contrast(blend(ink, over: $0), $0) }.min() ?? 21 }
            let solid = last.resolved(in: appearance).withAlphaComponent(1)
            for ink in inks.map({ $0.resolved(in: appearance) }) + [solid] where worst(ink) >= 4.5 { return ink }
            let ends = [NSColor(srgbRed: 0, green: 0, blue: 0, alpha: 1), NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)]
            return ends.max { worst($0) < worst($1) } ?? solid
        }
    }
}

/// The ⌘T bar's field at rest on the empty page, on the bar's own panel without its shadow: pressed or typed at, the
/// bar itself opens in its place.
final class EmptyPageField: InteractiveView {
    /// Made when first shown: with the setting off no window has its blur.
    private var panel: FloatingPanelView?
    private let icon = PassiveImageView()
    private let prompt = PlainTextField(font: CommandBarController.barFont, placeholder: "")

    func wear(_ colors: EmptyPageColors, theme: Brand.Theme?) {
        let panel = panel ?? {
            let made = FloatingPanelView(frame: bounds)
            made.isElevated = false
            addSubview(made, positioned: .below, relativeTo: icon)
            self.panel = made
            return made
        }()
        panel.theme = theme
        prompt.placeholderAttributedString = CommandBarController.placeholder(CommandBarController.addressPrompt, font: CommandBarController.barFont, color: colors.prompt)
    }

    init() {
        super.init(frame: .zero)
        // The keyboard's focus ring follows it.
        layer?.cornerRadius = Tokens.Radius.panel
        CommandBarController.styleField(prompt, icon: icon)
        icon.contentTintColor = Tokens.Color.textTertiary
        prompt.isEditable = false
        prompt.isSelectable = false
        [icon, prompt].forEach(addSubview)
        setAccessibilityRole(.button)
        setAccessibilityLabel(CommandBarController.addressPrompt)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The words are the field's: a press on them is a press on it.
    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func resetCursorRects() { if onClick != nil { addCursorRect(bounds, cursor: .iBeam) } }

    override func layout() {
        super.layout()
        panel?.frame = bounds
        icon.frame = CommandBarController.barIconFrame
        prompt.frame = CommandBarController.barFieldFrame(prompt, width: bounds.width)
    }

    #if DEBUG
    var debugPrompt: PlainTextField { prompt }
    var debugIcon: NSView { icon }
    var debugPanel: FloatingPanelView? { panel }
    #endif
}

/// A favorite on the empty page: its icon and name. A split's or a group's has its pages' icons and names.
final class EmptyPageFavorite: InteractiveView {
    let pages: [Bookmark]
    private let icons: [FaviconView]
    private let title = Label("", font: Tokens.Font.sidebarRow(), color: Tokens.Color.textPrimary)
    var colors: EmptyPageColors? {
        didSet {
            title.textColor = colors?.name ?? Tokens.Color.textPrimary
            stateDidChange(animated: false)
        }
    }

    private static let iconInset = BookmarksBarView.iconInset + 2
    private static let iconGap = Tokens.Space.x1
    private static let trailing = Tokens.Space.x3
    static let maxWidth: CGFloat = 160

    init(pages: [Bookmark]) {
        self.pages = pages
        icons = pages.map { _ in FaviconView() }
        super.init(frame: .zero)
        drawsMenu = true
        pressScales = true
        layer?.cornerRadius = Tokens.Metric.buttonRadius(height: EmptyPagePlan.rowHeight)
        layer?.cornerCurve = .continuous
        title.lineBreakMode = .byTruncatingTail
        let name = Words.list(pages.map(\.title))
        title.stringValue = name
        toolTip = name
        icons.forEach(addSubview)
        addSubview(title)
        setAccessibilityRole(.button)
        setAccessibilityLabel(name)
        refreshIcons()
    }

    required init?(coder: NSCoder) { fatalError() }

    func refreshIcons() {
        for (page, icon) in zip(pages, icons) {
            if let image = page.displayIcon { icon.image = image } else {
                icon.image = nil
                FaviconStore.shared.prefetch(for: page.url)
            }
        }
    }

    private var titleX: CGFloat {
        Self.iconInset + CGFloat(icons.count) * (Tokens.Metric.favicon + Self.iconGap) - Self.iconGap + BookmarksBarView.titleGap
    }
    /// Even, so a row of them has the field's center.
    var fittingWidth: CGFloat { min(Self.maxWidth, ceil((titleX + title.inkWidth + Self.trailing) / 2) * 2) }

    override func layout() {
        super.layout()
        let side = Tokens.Metric.favicon
        for (i, icon) in icons.enumerated() {
            icon.frame = NSRect(x: Self.iconInset + CGFloat(i) * (side + Self.iconGap), y: round((bounds.height - side) / 2), width: side, height: side)
        }
        let x = titleX - Label.inset
        title.frame = NSRect(x: x, y: title.centeredY(in: bounds.height), width: max(0, bounds.width - x - Self.trailing + Label.inset), height: title.lineHeight)
    }

    override func stateDidChange(animated: Bool) {
        guard let colors else { return }
        layer?.set(backgroundColor: cgColor(isPressed ? colors.tilePressed : isHovered ? colors.tileHover : colors.tile), animated: false)
    }
}

/// The search field and the favorites over an empty page (#1035): live in the window, and in the picture a space
/// swipe slides in (`SwipePageView`), which has no actions.
final class EmptyPageSearch: NSView {
    let field = EmptyPageField()
    private(set) var favorites: [EmptyPageFavorite] = []
    var onSearch: (() -> Void)? { didSet { field.onClick = onSearch.map { act in { _ in act() } } } }
    var onOpen: ((Bookmark) -> Void)?
    var onMenu: ((Bookmark) -> NSMenu?)?
    var onPicture = false { didSet { if onPicture != oldValue { recolor() } } }
    private var worn: (space: SpaceInfo?, isPrivate: Bool)?
    private(set) var plan: EmptyPagePlan?
    private var iconToken: SignalToken?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        isHidden = true
        addSubview(field)
        iconToken = FaviconStore.shared.updated.observe { [weak self] key in
            guard let self, !self.isHidden else { return }
            for favorite in self.favorites where favorite.pages.contains(where: { FaviconStore.shared.iconKey(for: $0.url) == key }) { favorite.refreshIcons() }
        }
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard isShown, let hit = super.hitTest(point), hit !== self else { return nil }
        return hit
    }

    /// Dresses it for `space` with `tiles`, the favorites as the sidebar has them.
    func show(_ tiles: [[Bookmark]], of space: SpaceInfo?, isPrivate: Bool) {
        if tiles != favorites.map(\.pages) {
            favorites.forEach { $0.removeFromSuperview() }
            favorites = tiles.map { pages in
                let view = EmptyPageFavorite(pages: pages)
                if onOpen != nil {
                    view.onClick = { [weak self] _ in self?.onOpen?(pages[0]) }
                    view.onRightClick = { [weak self] _ in self?.onMenu?(pages[0]) }
                }
                addSubview(view)
                return view
            }
            worn = nil
        } else {
            favorites.forEach { $0.refreshIcons() }
        }
        guard worn == nil || worn?.space != space || worn?.isPrivate != isPrivate else { return }
        worn = (space, isPrivate)
        recolor()
    }

    private func recolor() {
        guard let worn else { return }
        let colors = EmptyPageColors(space: worn.space, isPrivate: worn.isPrivate, onPicture: onPicture && !worn.isPrivate)
        // In a window the panel is the window's own, as the bar's is; a swipe's picture is of another space.
        field.wear(colors, theme: onSearch == nil ? Brand.Theme.of(worn.space) : nil)
        favorites.forEach { $0.colors = colors }
    }

    /// Lays it over `page`, in the superview's coordinates. `gliding`: inside an animation, each view goes there with it.
    func place(over page: NSRect, gliding: Bool = false) {
        let plan = EmptyPagePlan.plan(page: NSRect(origin: .zero, size: page.size), widths: favorites.map(\.fittingWidth))
        self.plan = plan
        func put(_ view: NSView, _ frame: NSRect) {
            if gliding, !view.isHidden, !view.frame.isEmpty { view.animator().frame = frame } else { view.frame = frame }
        }
        put(self, page)
        put(self.field, plan.field)
        for (i, view) in favorites.enumerated() {
            let fits = plan.favorites.indices.contains(i)
            if fits { put(view, plan.favorites[i]) }
            view.isHidden = !fits
        }
    }

    /// Where it and its field and favorites are, to put back (`put`).
    var places: [(view: NSView, frame: NSRect)] { ([self, field] + favorites).map { ($0, $0.frame) } }

    func put(_ places: [(view: NSView, frame: NSRect)], gliding: Bool = false) {
        for (view, frame) in places { if gliding { view.animator().frame = frame } else { view.frame = frame } }
    }

    // MARK: Coming and going

    private(set) var isShown = false
    /// Shown earlier in this turn: gone again before it reached the screen, it doesn't fade.
    private var justShown = false

    func setShown(_ on: Bool, animated: Bool) {
        guard on != isShown else { return }
        isShown = on
        layer?.removeAnimation(forKey: "opacity")
        let fades = animated && !(justShown && !on)
        if on {
            justShown = true
            DispatchQueue.main.async { [weak self] in self?.justShown = false }
            isHidden = false
        }
        guard fades else {
            alphaValue = on ? 1 : 0
            isHidden = !on
            return
        }
        if on { alphaValue = 0 }
        Tokens.Motion.animate(Tokens.Motion.change, { self.animator().alphaValue = on ? 1 : 0 }, completion: { [weak self] in
            guard let self, !self.isShown else { return }
            self.isHidden = true
        })
    }
}
