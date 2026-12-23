import AppKit

/// Where the empty page's search field and favorites go, and whether the wordmark has room beside them. In the page's
/// own coordinates, top-down.
struct EmptyPagePlan: Equatable {
    var field: NSRect
    /// One for each favorite that fits, in order; the rest are in the sidebar only.
    var favorites: [NSRect]
    var showsMark: Bool

    static let rowHeight = Tokens.Sidebar.button
    static let gap = Tokens.Space.x2
    /// From the field to the favorites, and to the page's bottom.
    static let clearance = Tokens.Space.x4
    /// What the wordmark keeps clear on every side.
    static let markClearance = Tokens.Space.x6
    static let mostRows = 2

    /// `usual`: the field where it is until dragged, which says how many rows this page has room for.
    static func plan(page: NSSize, field: NSRect, usual: NSRect, widths: [CGFloat]) -> EmptyPagePlan {
        let mark = markInk(in: page)
        func rowsHeight(_ rows: Int) -> CGFloat { rows == 0 ? 0 : clearance + CGFloat(rows) * rowHeight + CGFloat(rows - 1) * gap }
        let room = (0...mostRows).last { usual.maxY + rowsHeight($0) + markClearance <= mark.minY } ?? 0
        let under = (0...mostRows).last { field.maxY + rowsHeight($0) + clearance <= page.height } ?? 0

        var rows: [[CGFloat]] = []
        for width in widths {
            let used = rows.last.map { $0.reduce(0, +) + gap * CGFloat($0.count) } ?? .infinity
            if used + width <= field.width {
                rows[rows.count - 1].append(width)
            } else {
                guard rows.count < min(room, under) else { break }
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
        let clear = mark.insetBy(dx: -markClearance, dy: -markClearance)
        // A rect that only touches the clear room is outside it.
        let covered = ([field] + favorites).contains { !$0.intersection(clear).isEmpty }
        return EmptyPagePlan(field: field, favorites: favorites, showsMark: !covered)
    }

    /// The wordmark's letters, centered on the page.
    static func markInk(in page: NSSize) -> NSRect {
        let size = EmptySpaceMark.size, margin = EmptySpaceMark.margin
        return NSRect(x: round(page.width / 2 - size.width / 2), y: round(page.height / 2 - size.height / 2), width: size.width, height: size.height)
            .insetBy(dx: margin, dy: margin)
    }
}

/// The colors of what's on the empty page: on the window's frame, on a space's picture, or on a private window's card.
struct EmptyPageColors {
    var fieldFill: NSColor, fieldHover: NSColor, fieldPressed: NSColor
    var tile: NSColor, tileHover: NSColor, tilePressed: NSColor
    var prompt: NSColor, name: NSColor

    init(space: SpaceInfo?, isPrivate: Bool, onPicture: Bool) {
        let theme = Brand.Theme.of(isPrivate ? nil : space)
        guard !isPrivate, !onPicture else {
            // A panel's own color under everything on a picture, as nothing else reads on any photo.
            let ground = isPrivate ? Tokens.Color.cardBackground : theme.panel
            fieldFill = isPrivate ? Self.laid(Tokens.Color.fieldFill, on: ground) : ground
            fieldHover = Self.laid(Tokens.Color.hoverFill, on: fieldFill)
            fieldPressed = Self.laid(Tokens.Color.pressedFill, on: fieldFill)
            tile = ground
            tileHover = Self.laid(Tokens.Chrome.buttonWash(pressed: false, on: [ground]), on: ground)
            tilePressed = Self.laid(Tokens.Chrome.buttonWash(pressed: true, on: [ground]), on: ground)
            prompt = Self.ink([Tokens.Color.textSecondary, Tokens.Color.textPrimary.withAlphaComponent(0.68)],
                              else: Tokens.Color.textPrimary, on: [fieldFill, fieldHover, fieldPressed])
            name = Self.ink([Tokens.Color.textPrimary], else: Tokens.Color.textPrimary, on: [tile, tileHover, tilePressed])
            return
        }
        let grounds = theme.washGrounds, row = theme.rowInk, glass = theme.glassSpace != nil
        // On clear glass the desktop can be any color: as much of the panel's color under the words as they need to read.
        func backed(_ washes: [NSColor], for ink: NSColor) -> [NSColor] {
            guard glass else { return washes }
            let back = Self.backing(theme.panel, under: washes, for: ink, on: grounds)
            return washes.map { Self.stacked($0, on: back) }
        }
        // On glass the field is the panel's color alone at rest, as the bar that opens there.
        let fields = backed(glass ? [.clear, Tokens.Color.hoverFill, Tokens.Color.pressedFill]
                                : [Tokens.Chrome.field, Tokens.Chrome.fieldHover, Tokens.Chrome.fieldPressed], for: theme.quietInk)
        let tiles = backed([Tokens.Chrome.openWash(.closedHover, on: grounds), Tokens.Chrome.buttonWash(pressed: false, on: grounds),
                            Tokens.Chrome.buttonWash(pressed: true, on: grounds)], for: row)
        (fieldFill, fieldHover, fieldPressed) = (fields[0], fields[1], fields[2])
        (tile, tileHover, tilePressed) = (tiles[0], tiles[1], tiles[2])
        prompt = Self.ink([theme.quietInk, Self.faded(row, 0.68)], else: row, on: fields.flatMap { fill in grounds.map { Self.laid(fill, on: $0) } })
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

/// The ⌘T bar's field at rest on the empty page: pressed or typed at, the bar itself opens in its place.
final class EmptyPageField: InteractiveView {
    private let icon = PassiveImageView()
    private let prompt = PlainTextField(font: CommandBarController.barFont, placeholder: "")
    var colors: EmptyPageColors? {
        didSet {
            guard let colors else { return }
            icon.contentTintColor = colors.prompt
            prompt.placeholderAttributedString = CommandBarController.placeholder(CommandBarController.addressPrompt, font: CommandBarController.barFont, color: colors.prompt)
            stateDidChange(animated: false)
        }
    }

    init() {
        super.init(frame: .zero)
        layer?.cornerRadius = Tokens.Radius.panel
        layer?.cornerCurve = .continuous
        layer?.borderWidth = Tokens.Metric.hairline
        CommandBarController.styleField(prompt, icon: icon)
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
        icon.frame = CommandBarController.barIconFrame
        prompt.frame = CommandBarController.barFieldFrame(prompt, width: bounds.width)
    }

    override func stateDidChange(animated: Bool) {
        guard let colors else { return }
        let fill = isPressed ? colors.fieldPressed : isHovered ? colors.fieldHover : colors.fieldFill
        layer?.set(backgroundColor: cgColor(fill), animated: false)
        layer?.borderColor = cgColor(Tokens.Color.panelEdge)
    }

    #if DEBUG
    var debugPrompt: PlainTextField { prompt }
    var debugIcon: NSView { icon }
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
    var fittingWidth: CGFloat { min(Self.maxWidth, ceil(titleX + title.inkWidth + Self.trailing)) }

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
    override var isFlipped: Bool { true }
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
        field.colors = colors
        favorites.forEach { $0.colors = colors }
    }

    /// Lays it over `page`, with the field at `field` and usually at `usual`, all in the superview's coordinates.
    /// `gliding`: inside an animation, each view goes there with it.
    func place(over page: NSRect, field: NSRect, usual: NSRect, gliding: Bool = false) {
        let plan = EmptyPagePlan.plan(page: page.size, field: field.offsetBy(dx: -page.minX, dy: -page.minY),
                                      usual: usual.offsetBy(dx: -page.minX, dy: -page.minY), widths: favorites.map(\.fittingWidth))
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
