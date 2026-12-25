import AppKit

/// Whether an extension works on the page Site Controls is about, as its tile shows it: dimmed when it doesn't, and
/// saying why under the pointer (#215).
enum SiteExtensionAccess: Equatable {
    /// It reads this site, or never needs to: a popup of its own works anywhere.
    case runs
    /// It wants this site and gets it from a click on its button ("On Click").
    case onClick
    /// It wants this site and hasn't been given it.
    case blocked
    /// Extensions are off on this site.
    case offHere
    /// This extension is off on this site: one of its Excluded sites (#603).
    case excludedHere

    static func of(offHere: Bool, excludedHere: Bool = false, hasAccess: Bool, wantsSite: Bool, clickAccess: Bool) -> SiteExtensionAccess {
        if offHere { return .offHere }
        if excludedHere { return .excludedHere }
        if hasAccess || !wantsSite { return .runs }
        return clickAccess ? .onClick : .blocked
    }

    var isDimmed: Bool { self != .runs }

    /// What its tooltip adds under its name.
    var note: String? {
        switch self {
        case .runs: nil
        case .onClick: String(localized: "Runs on this site when you click it", comment: "Tooltip line under an extension's name in Site Controls: its site access is On Click, and it hasn't been clicked on this site yet.")
        case .blocked: String(localized: "Can’t read this site", comment: "Tooltip line under an extension's name in Site Controls: the extension wants this site but its site access doesn't include it.")
        case .offHere: String(localized: "Extensions are off on this site", comment: "Tooltip line under an extension's name in Site Controls: the Extensions switch is off for this site.")
        case .excludedHere: String(localized: "Turned off on this site", comment: "Tooltip line under an extension's name in Site Controls: this site is one of the extension's Excluded sites, or it was turned off here from the high energy notice.")
        }
    }
}

/// How the Extensions section of Site Controls is laid out for a number of extensions and a text column: what the
/// folded header's strip holds, whether they're rows with their names or a grid of icons, and where each goes (#215).
/// Everything stands on the panel's text column, as its rows' words do: a row's icon starts on it, and the grid's
/// first and last columns meet its two edges, the same gap across and down. A row's hover wash reaches `PanelLinkRow.outset` past it on
/// each side, a tile's `tilePad`.
enum SiteExtensionsLayout {
    /// A strip icon's target in the folded header, and the room between two.
    static let stripSide = Tokens.Metric.compactIconButton
    static let stripGap: CGFloat = 0
    /// The most the strip ever holds, the "+N" included: a glance, not a second grid.
    static let stripSlots = 6
    /// The header's height: the strip's icons with a little room.
    static let headerHeight = Tokens.Space.x7Height
    /// Up to this many, each is a row with its name; more, a grid of icons.
    static let listLimit = 3
    /// An icon in the grid: the size of the actions' glyphs above it.
    static let iconSide = Tokens.Space.x5
    /// A grid tile: its icon with room around it for its hover wash.
    static let tileSide = Tokens.Space.x8
    /// Room on each side of a grid tile's icon.
    static let tilePad = (tileSide - iconSide) / 2
    /// The least room between two tiles, across and down.
    static let gap = Tokens.Space.x4
    /// From one tile to the next at the least gap: what decides how many columns fit.
    static let pitch = tileSide + gap

    /// From one tile to the next across a text column `width`, across and down: spread so the last column's icon
    /// ends on the column's right edge as the first starts on its left.
    static func pitch(width: CGFloat) -> CGFloat {
        let columns = columns(width: width)
        guard columns > 1 else { return pitch }
        return (width - iconSide) / CGFloat(columns - 1)
    }

    /// Open until you choose: a few extensions are easy to show whole, many fold to their strip.
    static func isOpen(count: Int, chosen: Bool?) -> Bool { chosen ?? (count <= 4) }

    /// The strip in the folded header, given the room after the header's name: how many icons, and how many more the
    /// "+N" counts. All of them when they fit; otherwise one slot goes to the "+N".
    static func strip(count: Int, room: CGFloat) -> (icons: Int, more: Int) {
        guard count > 0, room > 0 else { return (0, count) }
        let fit = min(stripSlots, Int(floor((room + stripGap) / (stripSide + stripGap))))
        guard fit > 0 else { return (0, count) }
        if count <= fit { return (count, 0) }
        let icons = max(0, fit - 1)
        return (icons, count - icons)
    }

    /// Rows with their names while there are only a few, so each says what it is; past that, a grid of icons that
    /// name themselves under the pointer.
    static func listed(count: Int) -> Bool { count <= listLimit }

    /// The grid's columns across a text column `width`: as many icons as fit on it at the grid's pitch.
    static func columns(width: CGFloat) -> Int {
        max(1, Int(floor((width - iconSide) / pitch)) + 1)
    }

    /// Where tile `index` goes, in the section's terms: the first column's icon on the text column's left edge, the
    /// last's on its right, left to right.
    static func tileFrame(_ index: Int, width: CGFloat) -> NSRect {
        let columns = columns(width: width), step = pitch(width: width)
        let row = index / columns, column = index % columns
        // On the half point, so an icon lands on whole pixels of a Retina screen.
        func pixel(_ v: CGFloat) -> CGFloat { (v * 2).rounded() / 2 }
        return NSRect(x: PanelLinkRow.outset - tilePad + pixel(CGFloat(column) * step), y: pixel(CGFloat(row) * step), width: tileSide, height: tileSide)
    }

    /// How tall the extensions themselves are: their rows, or the grid's.
    static func bodyHeight(count: Int, width: CGFloat) -> CGFloat {
        guard count > 0 else { return 0 }
        if listed(count: count) { return CGFloat(count) * SiteExtensionRow.height + CGFloat(count - 1) * PanelLinkRow.gap }
        let rows = (count + columns(width: width) - 1) / columns(width: width)
        return ((CGFloat(rows - 1) * pitch(width: width)) * 2).rounded() / 2 + tileSide
    }
}

/// The extensions on Site Controls' first page, in reach without another page (#215), under a header in the panel's
/// section-label voice that folds them away. Folded, the header still carries a strip of their icons, each one click
/// from its popup. Open, a few are rows with their names and many are a grid of icons, all of them, with Manage at
/// the header's end. Whether it's open is remembered everywhere, once chosen.
final class SiteExtensionsSection: NSView {
    struct Item {
        let id: String
        /// The extension's name, on its row or in its tooltip, and for VoiceOver.
        let name: String
        /// What its button says it does (Chrome's action title).
        let label: String
        let icon: NSImage?
        let badge: String
        let needsAttention: Bool
        let access: SiteExtensionAccess
        /// What its toolbar button does: its popup, or its action.
        let run: (NSView) -> Void
        /// Its menu: pinning, settings, site access, turning off, removing.
        let menu: () -> NSMenu?
    }

    /// The order they're shown in: pinned to the address first, then those that work on this site, then the rest, by
    /// name in each (#384). Pins the bar has no spot for (`notShown`) lead, in that order (#596).
    static func ordered(_ items: [Item], pinned: Set<String>, notShown: [String] = []) -> [Item] {
        func rank(_ item: Item) -> Int { notShown.contains(item.id) ? 0 : pinned.contains(item.id) ? 1 : item.access == .runs ? 2 : 3 }
        return items.sorted { a, b in
            if rank(a) != rank(b) { return rank(a) < rank(b) }
            if rank(a) == 0 { return (notShown.firstIndex(of: a.id) ?? 0) < (notShown.firstIndex(of: b.id) ?? 0) }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    /// Whether the section is open, as chosen; nil until it is.
    static var chosenOpen: Bool? {
        get { UserDefaults.standard.object(forKey: "SiteControlsExtensionsOpen") as? Bool }
        set { UserDefaults.standard.set(newValue, forKey: "SiteControlsExtensionsOpen") }
    }

    let items: [Item]
    /// On a new tab the section is the whole panel: always open, nothing to fold.
    private let isWhole: Bool
    private(set) var isOpen: Bool
    /// Tells the panel its height changed, folding (false) or opening (true).
    var onResize: ((Bool) -> Void)?

    private let header = SectionHeader()
    /// At the header's end while open: Settings › Extensions.
    private let manageLink = HeaderLink()
    private var stripTiles: [PanelTile] = []
    private let stripMore = StripMore()
    /// Each extension's button while open: a row, or a tile of the grid.
    private(set) var buttons: [InteractiveView] = []
    private var pins: [(id: String, button: InteractiveView, mark: PinMark)] = []
    /// With none yet on a new tab: Manage as a row under Get Extensions.
    private let manageRow: PanelLinkRow
    /// With no extensions yet: one quiet way to the store.
    private let getRow: PanelLinkRow

    static let title = String(localized: "Extensions", comment: "Section label in Site Controls over your extensions, which folds them away; also the title of the panel on a new tab.")
    static let getTitle = String(localized: "Get Extensions", comment: "Row in the Extensions section of Site Controls when you have none: opens the Chrome Web Store.")

    static let manageTitle = String(localized: "Manage", comment: "At the end of the Extensions heading in Site Controls: opens Settings › Extensions.")

    init(items: [Item], isWhole: Bool, get: @escaping () -> Void, manage: @escaping () -> Void) {
        self.items = items
        self.isWhole = isWhole
        isOpen = isWhole || SiteExtensionsLayout.isOpen(count: items.count, chosen: Self.chosenOpen)
        manageRow = PanelLinkRow(String(localized: "Manage Extensions", comment: "Tooltip of Manage at the end of the Extensions heading in Site Controls: opens Settings › Extensions."), goes: true, run: manage)
        getRow = PanelLinkRow(Self.getTitle, goes: true, run: get)
        super.init(frame: .zero)
        // Opening, the extensions are uncovered as the section grows, like a drawer, rather than spilling past it.
        clipsToBounds = true
        header.title = Self.title
        header.count = items.count
        // With none yet there's nothing to fold: the heading only says what Get Extensions is about.
        header.isFoldable = !isWhole && !items.isEmpty
        header.isOpen = isOpen
        header.onClick = { [weak self] _ in self?.toggle() }
        manageLink.title = Self.manageTitle
        manageLink.toolTip = String(localized: "Manage Extensions", comment: "Tooltip of Manage at the end of the Extensions heading in Site Controls: opens Settings › Extensions.")
        manageLink.setAccessibilityLabel(manageLink.toolTip)
        manageLink.onClick = { _ in manage() }
        stripMore.onClick = { [weak self] _ in self?.setOpen(true) }
        [header, manageLink, stripMore, manageRow, getRow].forEach { addSubview($0) }
        let listed = SiteExtensionsLayout.listed(count: items.count)
        for item in items {
            // Its name first, always: an icon alone doesn't say whose it is. Then why it's dimmed, when it is.
            let tip = [item.needsAttention ? String(localized: "\(item.name): needs attention", comment: "Tooltip of an extension's button in the site panel when the extension asks for attention. The name is the extension's.") : item.name,
                       item.access.note].compactMap { $0 }.joined(separator: "\n")
            let value = [item.needsAttention ? String(localized: "Needs attention", comment: "VoiceOver value of an extension's button in the site panel when the extension asks for attention.") : item.badge.isEmpty ? nil : item.badge,
                         item.access.note].compactMap { $0 }.joined(separator: ", ")
            func wire(_ view: InteractiveView) {
                view.toolTip = tip
                view.setAccessibilityLabel(item.name)
                view.setAccessibilityValue(value)
                view.onClick = { [weak view] _ in if let view { item.run(view) } }
                view.onRightClick = { _ in item.menu() }
                addSubview(view)
            }
            func tile(side: CGFloat) -> PanelTile {
                let tile = PanelTile(image: item.icon, symbol: "puzzlepiece.extension", caption: nil)
                tile.iconSide = side
                // Attention first: the badge takes its look from it.
                tile.isAttention = item.needsAttention
                tile.badge = item.needsAttention ? "!" : item.badge
                tile.isDimmed = item.access.isDimmed
                wire(tile)
                return tile
            }
            let button: InteractiveView
            if listed {
                let row = SiteExtensionRow(image: item.icon, name: item.name, badge: item.needsAttention ? "!" : item.badge, attention: item.needsAttention)
                row.isDimmed = item.access.isDimmed
                wire(row)
                button = row
            } else {
                button = tile(side: SiteExtensionsLayout.iconSide)
            }
            buttons.append(button)
            pins.append((item.id, button, PinMark()))
            stripTiles.append(tile(side: Tokens.Space.x4))
        }
        // Over its button; it takes no clicks.
        for entry in pins { addSubview(entry.mark) }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(Self.title)
        apply(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    // MARK: Pins

    /// Whether each extension is pinned to the address, shown by a mark on its button. Pinning is in its menu, and
    /// for VoiceOver an action of the button: a click on the button only ever opens the extension.
    func wirePins(state: @escaping (String) -> PinMark.State, toggle: @escaping (String) -> Void, title: @escaping (String) -> String?) {
        pinState = state
        pinToggle = toggle
        pinTitle = title
        refreshPins()
    }
    private var pinState: ((String) -> PinMark.State)?
    private var pinToggle: ((String) -> Void)?
    private var pinTitle: ((String) -> String?)?

    /// What each mark says now. Runs on every change, from here or another window.
    func refreshPins() {
        guard let pinState else { return }
        for entry in pins {
            entry.mark.state = pinState(entry.id)
            let id = entry.id
            if let name = pinTitle?(id), let toggle = pinToggle {
                entry.button.setAccessibilityCustomActions([NSAccessibilityCustomAction(name: name) {
                    MainActor.assumeIsolated { toggle(id) }
                    return true
                }])
            } else {
                entry.button.setAccessibilityCustomActions(nil)
            }
            entry.mark.isHidden = !(isOpen && entry.mark.state == .pinned)
        }
    }

    // MARK: Folding

    func toggle() { setOpen(!isOpen) }

    func setOpen(_ open: Bool) {
        guard !isWhole, open != isOpen else { return }
        isOpen = open
        Self.chosenOpen = open
        header.isOpen = open
        apply(animated: true, opening: open)
        onResize?(open)
    }

    /// Which views show for the state now; those that come or go fade, in step with the panel's drawer.
    private func apply(animated: Bool, opening: Bool = true) {
        let count = items.count
        appliedRoom = stripRoom
        let strip = SiteExtensionsLayout.strip(count: count, room: stripRoom)
        var wanted: [(NSView, Bool)] = [
            (header, hasHeading),
            (manageLink, count > 0 && isOpen),
            (stripMore, count > 0 && !isOpen && strip.more > 0),
            (manageRow, count == 0 && isWhole),
            (getRow, count == 0),
        ]
        for button in buttons { wanted.append((button, isOpen)) }
        for entry in pins { wanted.append((entry.mark, isOpen && entry.mark.state == .pinned)) }
        for (i, tile) in stripTiles.enumerated() { wanted.append((tile, !isOpen && i < strip.icons)) }
        stripMore.text = "+\(strip.more)"
        let fade = Tokens.Motion.Curve(duration: Self.drawer(opening: opening).duration)
        for (view, shows) in wanted { show(view, shows, animated: animated, fade: fade) }
        needsLayout = true
    }

    /// What comes fades in, and what goes fades out, in the drawer's time; a fade is on the house ease-out.
    private func show(_ view: NSView, _ shows: Bool, animated: Bool, fade: Tokens.Motion.Curve) {
        guard animated, window != nil, !Tokens.Motion.isFromKey else {
            view.isHidden = !shows
            view.alphaValue = 1
            return
        }
        if shows {
            // Coming, or turned around while going: from wherever it is.
            guard view.isHidden || view.alphaValue < 1 else { return }
            if view.isHidden { view.alphaValue = 0 }
            view.isHidden = false
            Tokens.Motion.animate(fade) { view.animator().alphaValue = 1 }
        } else if !view.isHidden, view.alphaValue > 0 {
            Tokens.Motion.animate(fade, { view.animator().alphaValue = 0 }) { [weak view] in
                // Shown again meanwhile: it stays.
                guard let view, view.alphaValue < 0.01 else { return }
                view.isHidden = true
                view.alphaValue = 1
            }
        }
    }

    /// The strip's room the views shown were chosen for: a width that turns out other once laid out chooses again.
    private var appliedRoom: CGFloat = 0

    /// The drawer role (DESIGN.md › Motion): coming out a touch slower than going back.
    static func drawer(opening: Bool) -> Tokens.Motion.Curve { Tokens.Motion.Role.drawer.curve(entering: opening) }

    // MARK: Layout

    /// The room after the header's name and chevron for the strip.
    private var stripRoom: CGFloat { column - header.textWidth - Tokens.Space.x2 }

    /// How tall it is for a text column `width`, for the state it's in.
    func height(for width: CGFloat) -> CGFloat {
        let count = items.count
        guard count > 0 else { return isWhole ? PanelLinkRow.height * 2 + PanelLinkRow.gap : bodyTop + PanelLinkRow.height }
        let h = SiteExtensionsLayout.headerHeight
        guard isOpen else { return h }
        return bodyTop + SiteExtensionsLayout.bodyHeight(count: count, width: width)
    }

    /// The header's name in its slot: where its caps start and where they end.
    private var headingCaps: (top: CGFloat, bottom: CGFloat) {
        let probe = Label.section("E"), y = probe.centeredY(in: SiteExtensionsLayout.headerHeight)
        return (y + probe.capsSpan.top, y + probe.capsSpan.bottom)
    }

    /// Where the extensions start: their box a step under the header's caps, as This Site's rows under its heading.
    var bodyTop: CGFloat { (headingCaps.bottom + Tokens.Space.x1).rounded() }

    /// Under its Extensions heading: always beside a site, so Get Extensions never reads as one of the site's settings.
    var hasHeading: Bool { !items.isEmpty || !isWhole }

    /// Whether its last line is a row with a wash: open as rows, or with none yet. A grid's tiles end it by their icons.
    var endsInRow: Bool { (isOpen && SiteExtensionsLayout.listed(count: items.count)) || items.isEmpty }

    /// The room above its first ink and below its last, which the panel spaces by.
    var topSlack: CGFloat { hasHeading ? headingCaps.top : getRow.topSlack }
    var bottomSlack: CGFloat {
        if items.isEmpty { return manageRow.bottomSlack }
        if isOpen { return SiteExtensionsLayout.listed(count: items.count) ? getRow.bottomSlack : SiteExtensionsLayout.tilePad }
        // Folded: the strip's icons, or the header's name when none fit.
        let strip = SiteExtensionsLayout.strip(count: items.count, room: stripRoom)
        let h = SiteExtensionsLayout.headerHeight
        return strip.icons + strip.more > 0 ? min((h - Tokens.Space.x4) / 2, h - headingCaps.bottom) : h - headingCaps.bottom
    }

    /// The text column: the section reaches `PanelLinkRow.outset` past it on each side, for its washes.
    private var column: CGFloat { (bounds.width > 0 ? bounds.width : SitePanel.width - Tokens.Space.x8 + PanelLinkRow.outset * 2) - PanelLinkRow.outset * 2 }

    override func layout() {
        super.layout()
        let o = PanelLinkRow.outset
        let width = column
        let count = items.count
        if abs(appliedRoom - stripRoom) > 0.5 { apply(animated: false) }
        func row(_ r: NSView, _ y: CGFloat) { r.frame = NSRect(x: 0, y: y, width: bounds.width, height: PanelLinkRow.height) }
        let h = SiteExtensionsLayout.headerHeight
        header.frame = NSRect(x: o, y: 0, width: width, height: h)
        guard count > 0 else {
            if hasHeading { row(getRow, bodyTop); return }
            row(getRow, 0)
            row(manageRow, PanelLinkRow.height + PanelLinkRow.gap)
            return
        }
        let side = SiteExtensionsLayout.stripSide
        // Trailing, on the text column's end: the strip folded, Manage open.
        // The strip's icons end on the column, their buttons' padding past it.
        let end = o + width + (side - Tokens.Space.x4) / 2
        let manageWidth = manageLink.inkWidth + HeaderLink.pad * 2
        manageLink.frame = NSRect(x: o + width + HeaderLink.pad - manageWidth, y: 0, width: manageWidth, height: h)
        let strip = SiteExtensionsLayout.strip(count: count, room: stripRoom)
        let slots = strip.icons + (strip.more > 0 ? 1 : 0)
        var sx = end - CGFloat(slots) * side - CGFloat(max(0, slots - 1)) * SiteExtensionsLayout.stripGap
        for (i, tile) in stripTiles.enumerated() {
            let shown = i < strip.icons
            tile.frame = NSRect(x: shown ? sx : end - side, y: (h - side) / 2, width: side, height: side)
            if shown { sx += side + SiteExtensionsLayout.stripGap }
        }
        stripMore.frame = NSRect(x: end - side, y: (h - side) / 2, width: side, height: side)

        // Open: the extensions.
        let top = bodyTop
        if SiteExtensionsLayout.listed(count: count) {
            for (i, button) in buttons.enumerated() {
                button.frame = NSRect(x: 0, y: top + CGFloat(i) * (SiteExtensionRow.height + PanelLinkRow.gap), width: bounds.width, height: SiteExtensionRow.height)
            }
        } else {
            for (i, button) in buttons.enumerated() {
                button.frame = SiteExtensionsLayout.tileFrame(i, width: width).offsetBy(dx: 0, dy: top)
            }
        }
        for entry in pins {
            if let row = entry.button as? SiteExtensionRow {
                entry.mark.frame = row.pinFrame.offsetBy(dx: row.frame.minX, dy: row.frame.minY)
            } else if let tile = entry.button as? PanelTile {
                entry.mark.frame = PinMark.frame(on: tile.frame, iconSide: SiteExtensionsLayout.iconSide, badged: !tile.badge.isEmpty)
            }
        }
    }

    #if DEBUG
    var debugState: [String: Any] {
        ["open": isOpen, "count": items.count, "listed": SiteExtensionsLayout.listed(count: items.count),
         "strip": stripTiles.filter { !$0.isHidden }.count, "more": stripMore.isHidden ? "" : stripMore.text,
         "shown": buttons.filter { !$0.isHidden }.count,
         "dimmed": zip(items, buttons).filter { ($1 as? PanelTile)?.isDimmed ?? ($1 as? SiteExtensionRow)?.isDimmed ?? false }.map(\.0.name)]
    }

    /// sitext open|fold: the header, as a click would.
    func debugCommand(_ arg: String) {
        switch arg {
        case "open": setOpen(true)
        case "fold": setOpen(false)
        default: break
        }
    }

    /// Frames as [x, y, width, height], in the panel's terms for the section and in the section's for the rest.
    var debugGeometry: [String: Any] {
        func r(_ f: NSRect) -> [CGFloat] { [f.minX, f.minY, f.width, f.height] }
        return ["frame": r(frame), "buttons": buttons.filter { !$0.isHidden }.map { r($0.frame) },
                "marks": pins.filter { !$0.mark.isHidden }.map { r($0.mark.frame) }, "header": r(header.frame),
                "manage": manageLink.isHidden ? [] : r(manageLink.frame), "manageInk": manageLink.isHidden ? [] : r(manageLink.debugInk)]
    }

    /// Whether each extension's pin mark shows.
    var debugPinMarks: [String: Bool] { Dictionary(uniqueKeysWithValues: pins.map { ($0.id, !$0.mark.isHidden) }) }

    /// An extension's button, by id.
    func debugButton(_ id: String) -> InteractiveView? { pins.first { $0.id == id }?.button }
    #endif
}

/// One extension as a row, while there are only a few: its icon on the panel's text column, with its badge on the
/// icon's corner as the address draws it, and its name after it. The row is its button, with the panel's row washes;
/// a pinned one has its pin mark at the trailing end. One that doesn't work on the site is faded, and says
/// why under the pointer.
final class SiteExtensionRow: InteractiveView {
    static var height: CGFloat { PanelLinkRow.height }
    private let iconView = NSImageView()
    private let title: Label
    var isDimmed = false { didSet { stateDidChange(animated: false) } }

    init(image: NSImage?, name: String, badge: String, attention: Bool) {
        title = Label(name, font: Tokens.Font.body(), color: Tokens.Color.textPrimary)
        title.lineBreakMode = .byTruncatingTail
        super.init(frame: .zero)
        pressScales = true
        layer?.cornerRadius = Tokens.Radius.row
        layer?.cornerCurve = .continuous
        iconView.image = image ?? Tokens.Symbol.image("puzzlepiece.extension", size: Tokens.Symbol.row)
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.contentTintColor = Tokens.Color.icon
        [iconView, title].forEach { addSubview($0) }
        if !badge.isEmpty {
            // The address's pill, hanging off the icon's corner as on a captioned tile.
            let view = BadgeView(text: badge, attention: attention)
            view.inset = PanelTile.iconBadgeInset
            iconView.addSubview(view)
        }
        setAccessibilityRole(.button)
        setAccessibilityLabel(name)
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    #if DEBUG
    var debugName: String { title.stringValue }
    #endif

    /// Where its pin mark goes, in its own terms: its edge on the text column's end, in the middle of the row.
    var pinFrame: NSRect {
        let side = Tokens.Sidebar.pinMark
        return NSRect(x: bounds.width - PanelLinkRow.outset - side, y: (bounds.height - side) / 2, width: side, height: side)
    }

    override func layout() {
        super.layout()
        let side = Tokens.Metric.favicon
        let x = PanelLinkRow.outset
        iconView.frame = NSRect(x: x, y: (bounds.height - side) / 2, width: side, height: side)
        let textX = x + side + Tokens.Space.x2
        // Short of the pin mark, so the name never runs under it.
        let right = pinFrame.minX - Tokens.Space.x1
        title.frame = NSRect(x: textX - Label.inset, y: title.centeredY(in: bounds.height), width: max(0, right - textX + Label.inset * 2), height: title.lineHeight)
        iconView.subviews.forEach { $0.needsLayout = true }
    }

    override func stateDidChange(animated: Bool) {
        applyRowStyle(animated: animated)
        let faded = !isEnabled || isDimmed
        iconView.alphaValue = faded ? Tokens.Opacity.disabled : 1
        title.alphaValue = faded ? Tokens.Opacity.disabled : 1
    }
}

/// The Extensions section's header: its name in the panel's section-label voice, and a chevron that says it folds,
/// as Effects in the space editor does. The whole row is the control, and the one way to show or hide them all.
private final class SectionHeader: InteractiveView {
    private let label = Label.section("")
    private let chevron = NSImageView()
    var title: String {
        get { label.stringValue }
        set { label.stringValue = newValue; refreshAccessibility() }
    }
    /// How many: for VoiceOver. On screen, the strip or the extensions themselves say it.
    var count = 0 { didSet { refreshAccessibility() } }
    var isOpen = false { didSet { refresh() } }
    var isFoldable = true { didSet { chevron.isHidden = !isFoldable; isEnabled = isFoldable; refresh() } }

    /// Its name and chevron, and no more: what's after it is the strip's.
    var textWidth: CGFloat { label.inkWidth + (isFoldable ? Tokens.Space.x1 + Tokens.Space.x4 : 0) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        chevron.imageScaling = .scaleNone
        [label, chevron].forEach { addSubview($0) }
        setAccessibilityRole(.disclosureTriangle)
        refresh()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func refreshAccessibility() {
        setAccessibilityLabel(count > 0 ? "\(label.stringValue), \(count)" : label.stringValue)
    }

    override func layout() {
        super.layout()
        let lh = label.lineHeight
        label.frame = NSRect(x: -Label.inset, y: label.centeredY(in: bounds.height), width: label.inkWidth + Label.inset * 2, height: lh)
        let side = Tokens.Space.x4
        chevron.frame = NSRect(x: label.inkWidth + Tokens.Space.x1, y: (bounds.height - side) / 2, width: side, height: side)
    }

    private func refresh() {
        chevron.image = Tokens.Symbol.image(isOpen ? "chevron.down" : "chevron.right", size: Tokens.Symbol.inline)
        setAccessibilityValue(isOpen ? 1 : 0)
        stateDidChange(animated: false)
    }

    override func stateDidChange(animated: Bool) {
        // No wash: the words step up under the pointer, as the space editor's Effects does.
        let hot = isHovered && isFoldable
        label.textColor = hot ? Tokens.Color.textSecondary : Tokens.Color.textTertiary
        chevron.contentTintColor = hot ? Tokens.Color.textSecondary : Tokens.Color.textTertiary
    }
}

/// Words at the end of a section heading that go somewhere: the heading's size and color, brighter under the
/// pointer, with no wash. Its words end `pad` inside it, so the click target reaches past them.
private final class HeaderLink: InteractiveView {
    static let pad = Tokens.Space.x1
    private let label = Label.section("")
    var title: String {
        get { label.stringValue }
        set { label.stringValue = newValue; needsLayout = true }
    }
    var inkWidth: CGFloat { label.inkWidth }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(label)
        setAccessibilityRole(.button)
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    #if DEBUG
    var debugInk: NSRect { NSRect(x: frame.minX + Self.pad, y: frame.minY, width: label.inkWidth, height: frame.height) }
    #endif

    override func layout() {
        super.layout()
        label.frame = NSRect(x: Self.pad - Label.inset, y: label.centeredY(in: bounds.height), width: label.inkWidth + Label.inset * 2, height: label.lineHeight)
    }

    override func stateDidChange(animated: Bool) {
        label.textColor = isPressed || isHovered ? Tokens.Color.textPrimary : Tokens.Color.textTertiary
    }
}

/// "+N" at the end of the folded strip: the rest of them, a click away.
private final class StripMore: InteractiveView {
    private let label = Label("", font: Tokens.Font.small(.medium), color: Tokens.Color.textSecondary)
    var text: String {
        get { label.stringValue }
        set {
            label.stringValue = newValue
            toolTip = String(localized: "Show All Extensions", comment: "Tooltip of the +N at the end of the folded Extensions strip in Site Controls: opens the section.")
            setAccessibilityLabel(toolTip)
            needsLayout = true
        }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer?.cornerRadius = Tokens.Radius.control
        layer?.cornerCurve = .continuous
        label.alignment = .center
        addSubview(label)
        setAccessibilityRole(.button)
        pressScales = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let lh = label.lineHeight
        label.frame = NSRect(x: -Label.inset, y: label.centeredY(in: bounds.height), width: bounds.width + Label.inset * 2, height: lh)
    }

    override func stateDidChange(animated: Bool) {
        let wash: NSColor? = isPressed ? Tokens.Color.pressedFill : isHovered ? Tokens.Color.hoverFill : nil
        layer?.set(backgroundColor: wash.map { cgColor($0) }, animated: false)
        label.textColor = isHovered ? Tokens.Color.textPrimary : Tokens.Color.textSecondary
    }
}
