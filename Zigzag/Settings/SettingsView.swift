import AppKit
import WebKit

// MARK: - Groups of rows

/// A group of rows on the page: plain rows on the page's surface with hairlines between them, starting where their
/// text does. No card behind them.
final class FormGroup: NSView {
    private(set) var rows: [NSView] = []
    private var lines: [NSView] = []
    private let background = ColorView(color: Tokens.Color.surfaceGroup)
    /// Shared width so the row menus' left edges line up.
    private var dropdowns = DropdownWidthGroup()

    /// Menus here, and in rows added later, take one width with `other`'s, so a pane's menus line up across its groups.
    func sharesMenuWidth(with other: FormGroup) {
        guard other.dropdowns !== dropdowns else { return }
        dropdowns.move(to: other.dropdowns)
        dropdowns = other.dropdowns
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        // No card: the rows sit on the page itself, a hairline between them. Space and type do the grouping.
        background.isHidden = true
        addSubview(background)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    func add(_ row: NSView) {
        if !rows.isEmpty {
            let line = ColorView(color: Tokens.Color.separator)
            lines.append(line)
            addSubview(line)
        }
        rows.append(row)
        addSubview(row)
        // Menus nested in a row's stack (beside a ×) still join the group.
        func addMenus(_ view: NSView) {
            if let menu = view as? DropdownButton { dropdowns.add(menu) }
            view.subviews.forEach(addMenus)
        }
        if let control = (row as? FormRow)?.control { addMenus(control) }
        if let box = row as? FoldBox {
            addMenus(box.headerRow.control)
            // A box's rows join when they're made.
            box.onBuild = { [weak self] rows in
                rows.forEach { if let control = ($0 as? FormRow)?.control { addMenus(control) } }
                self?.dropdowns.changed()
            }
        }
        // A row added to a group already on the page takes the group's width at its next layout.
        needsLayout = true
    }

    func removeAllRows() {
        (rows + lines).forEach { $0.removeFromSuperview() }
        rows = []
        lines = []
    }

    /// Keep the focused row and its controls attached when rules change order.
    func setRows(_ ordered: [NSView]) {
        let kept = Set(ordered.map(ObjectIdentifier.init))
        for row in rows where !kept.contains(ObjectIdentifier(row)) { row.removeFromSuperview() }
        rows = ordered
        setAccessibilityChildren(ordered)
        setAccessibilityChildrenInNavigationOrder(ordered)
        let needed = max(0, ordered.count - 1)
        while lines.count > needed { lines.removeLast().removeFromSuperview() }
        while lines.count < needed {
            let line = ColorView(color: Tokens.Color.separator)
            lines.append(line)
            addSubview(line)
        }
        for row in ordered where row.superview !== self { addSubview(row) }
        needsLayout = true
    }

    func fittingHeight(for width: CGFloat) -> CGFloat {
        let shown = rows.filter { !$0.isHidden }
        return shown.map { rowHeight($0, width) }.reduce(0, +) + zip(shown, shown.dropFirst()).map { Self.space($0, $1) }.reduce(0, +)
    }

    /// Words typed in a list's own search (Find a site): only its boxes narrow, alongside Find a setting.
    var boxFilter: [String] = []

    /// Between two rows: a box keeps a gap from what's beside it, plain rows only a hairline.
    private static func space(_ above: NSView, _ below: NSView) -> CGFloat { above is FoldBox || below is FoldBox ? FoldStyle.gap : 0 }

    /// Shows only the rows that have every word of a search (all of them when `names`, its heading or its pane,
    /// has them, or there are no words). Returns how many show.
    @discardableResult
    func filter(_ words: [String], names: [String] = []) -> Int {
        func has(_ text: String) -> Bool { words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil } }
        let all = words.isEmpty || has(names.joined(separator: " "))
        for row in rows {
            // A row that's off for now (the custom search address, until Custom is chosen) stays hidden whatever matches.
            let available = (row as? FormRow)?.isAvailable ?? true
            // A box shows when its own name or one of its rows has every word, opened to the rows that do.
            if let box = row as? FoldBox {
                row.isHidden = !available || !box.find((all ? [] : words) + boxFilter)
                continue
            }
            let named = all || has((row as? SettingsSearchable)?.searchText ?? "")
            // A list searched inside (the sites keeping data): found by its own words, it shows whole; else it
            // shows what in it matches, if anything does.
            if let list = row as? SettingsFilteredRow {
                let some = list.find(named ? [] : words)
                row.isHidden = !available || !(named || some)
                continue
            }
            row.isHidden = !available || !named
        }
        needsLayout = true
        return rows.filter { !$0.isHidden }.count
    }

    private func rowHeight(_ row: NSView, _ width: CGFloat) -> CGFloat {
        (row as? FormRow)?.height(for: width) ?? (row as? SettingsSizedRow)?.height(for: width) ?? row.frame.height
    }

    override func layout() {
        super.layout()
        background.frame = bounds
        background.layer?.borderColor = background.cgColor(Tokens.Color.surfaceGroupEdge)
        var y: CGFloat = 0
        let shown = rows.filter { !$0.isHidden }
        // A line between each two rows shown, the rest hidden. Each is only told when that changes: hidden and shown
        // again, it would fade out and in when the page changes size inside an animation.
        for (i, line) in lines.enumerated() {
            let hidden = i >= shown.count - 1 || Self.space(shown[i], shown[i + 1]) > 0 || (shown[i + 1] as? FormRow)?.isEmptyState == true
            if line.isHidden != hidden { line.isHidden.toggle() }
        }
        for (i, row) in shown.enumerated() {
            let h = rowHeight(row, bounds.width)
            row.frame = NSRect(x: 0, y: y, width: bounds.width, height: h)
            y += h
            if i < shown.count - 1 { y += Self.space(row, shown[i + 1]) }
            if i < shown.count - 1, !lines[i].isHidden {
                // The hairline starts where the text does, past any picture, and runs to the group's edge.
                let x = (row as? FormRow)?.textInset ?? (row as? SettingsItemRow)?.textInset ?? (row as? SiteSearchRow)?.textInset ?? Tokens.Page.groupPad
                lines[i].frame = NSRect(x: x, y: y, width: bounds.width - x - Tokens.Page.groupPad, height: Tokens.Metric.hairline)
            }
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsLayout = true
    }
}

/// What a group lists when its rows are read a moment after they're asked for (from disk, from WebKit). The group is
/// read and filled again only when what it lists changes: asked again for the same, its rows stay as they are, so
/// they never go and come back while you look at them.
nonisolated struct GroupListing<Key: Equatable> {
    /// What the group's rows are of.
    private(set) var shown: Key?
    /// What's being read for it, to take its rows' place once it's in.
    private(set) var reading: Key?

    /// Whether rows for `key` have to be read: not while they're showing, or already being read.
    mutating func needs(_ key: Key) -> Bool {
        guard key != shown, key != reading else { return false }
        reading = key
        return true
    }

    /// The rows read for `key` are in. False when something else has been asked for since: they're dropped.
    mutating func arrived(_ key: Key) -> Bool {
        guard reading == key else { return false }
        shown = key
        reading = nil
        return true
    }

    /// The group shows `key` now, with nothing to wait for. What was being read is no longer wanted.
    mutating func show(_ key: Key) {
        shown = key
        reading = nil
    }

    /// The group's rows were taken out: whatever is asked for next has to be read.
    mutating func forget() {
        shown = nil
        reading = nil
    }
}

/// A row "Find a setting" can find, by the words it shows.
protocol SettingsSearchable { var searchText: String { get } }

/// A row's delete button (a space's, a profile's, an extension's trash): one rule for all of them. It shows while
/// the row is pointed at or something in it has keyboard focus, and always while VoiceOver is on, which has no
/// pointer to bring it. Hidden, it keeps its place, so nothing in the row moves when it comes; with Full Keyboard
/// Access on it stays in the Tab order, see-through until Tab reaches it.
enum RowDelete {
    static func shows(hovered: Bool, focused: Bool, voiceOver: Bool) -> Bool { hovered || focused || voiceOver }

    static func apply(_ button: NSView, shows: Bool, keyboardAccess: Bool = InteractiveView.keyboardAccess) {
        button.alphaValue = shows ? 1 : 0
        button.isHidden = !shows && !keyboardAccess
    }

    static var voiceOver: Bool { NSWorkspace.shared.isVoiceOverEnabled }
}

/// A row of settings: its name (and a line saying more, which wraps) at the left, its control at the right. Rows grow
/// to fit what they say, so nothing is cut off. A picture goes before the name only where the row is a thing with a
/// face of its own: an extension, a site.
final class FormRow: NSView, SettingsSearchable {
    /// Off for now: hidden, and kept hidden by "Find a setting".
    var isAvailable = true { didSet { if oldValue != isAvailable { isHidden = !isAvailable } } }
    /// What an empty list says, not a setting.
    var isEmptyState = false
    /// Its delete button, if it has one, shown by `RowDelete`'s rule.
    private weak var deleteButton: InteractiveView?
    private var hoverArea: NSTrackingArea?
    private var isHovered = false { didSet { if oldValue != isHovered { refreshDelete() } } }
    /// Strips word joiners translations use (开\u{2060}启) so search matches.
    var searchText: String { [title.stringValue, detail.stringValue, keywords].joined(separator: " ").replacingOccurrences(of: "\u{2060}", with: "") }
    /// More words "Find a setting" knows the row by, like its button's.
    var keywords = ""
    /// The line under its title, which can change while it shows (an address, what went wrong).
    var detailText: String {
        get { detail.stringValue }
        set {
            guard detail.stringValue != newValue else { return }
            detail.stringValue = newValue
            detail.isHidden = newValue.isEmpty
            needsLayout = true
        }
    }
    /// Its title, which can change while it shows (a count).
    var titleText: String {
        get { title.stringValue }
        set {
            guard title.stringValue != newValue else { return }
            title.stringValue = newValue
            needsLayout = true
        }
    }
    var titleFont: NSFont {
        get { title.font ?? Tokens.Font.row() }
        set { title.font = newValue; needsLayout = true }
    }
    var titleColor: NSColor {
        get { title.textColor ?? Tokens.Color.textPrimary }
        set { title.textColor = newValue }
    }
    #if DEBUG
    var debugTitle: String { title.stringValue }
    var debugDetail: NSTextField { detail }
    #endif
    private let title = Label("", font: Tokens.Font.row(), color: Tokens.Color.textPrimary)
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let icon = NSImageView()
    let control: NSView

    init(title: String, detail: String? = nil, icon: NSImage? = nil, control: NSView) {
        self.control = control
        self.icon.image = icon
        self.icon.imageScaling = icon?.isTemplate == true ? .scaleNone : .scaleProportionallyUpOrDown
        self.icon.contentTintColor = Tokens.Color.icon
        self.icon.isHidden = icon == nil
        super.init(frame: NSRect(x: 0, y: 0, width: 492, height: Tokens.Page.groupRowHeight))
        self.title.stringValue = title
        self.detail.stringValue = detail ?? ""
        self.detail.font = Tokens.Font.detail()
        self.detail.textColor = Tokens.Color.textSecondary
        self.detail.isSelectable = false
        self.detail.isHidden = (detail ?? "").isEmpty
        self.title.wrapWhenLong()
        [self.icon, self.title, self.detail, control].forEach { addSubview($0) }
        // The row's title names its switch or menu for VoiceOver, which otherwise reads just "checkbox, 1".
        if (control.accessibilityLabel() ?? "").isEmpty { control.setAccessibilityLabel(title) }
        frame.size.height = height(for: frame.width)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    /// The row's trash, in its control: shown on hover, with keyboard focus anywhere in the row, and to VoiceOver.
    /// The stack it's in keeps its room while it's hidden.
    func revealsOnHover(_ button: InteractiveView) {
        deleteButton = button
        (button.superview as? NSStackView)?.detachesHiddenViews = false
        var controls: [InteractiveView] = []
        func collect(_ view: NSView) {
            if let control = view as? InteractiveView { controls.append(control) }
            view.subviews.forEach(collect)
        }
        collect(control)
        for control in controls where control === button || control.keyboardFocusChanged == nil {
            control.keyboardFocusChanged = { [weak self] _ in self?.refreshDelete() }
        }
        refreshDelete()
    }

    private func refreshDelete() {
        guard let deleteButton else { return }
        var focused = false
        func scan(_ view: NSView) {
            if (view as? InteractiveView)?.hasKeyboardFocus == true { focused = true }
            view.subviews.forEach(scan)
        }
        scan(control)
        RowDelete.apply(deleteButton, shows: RowDelete.shows(hovered: isHovered, focused: focused, voiceOver: RowDelete.voiceOver))
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        guard deleteButton != nil else { return }
        if let hoverArea { removeTrackingArea(hoverArea) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self)
        addTrackingArea(area)
        hoverArea = area
        if let window, window.isVisible { isHovered = bounds.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil)) }
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        refreshDelete()
    }

    private let pad = Tokens.Page.groupPad
    /// A picture's side: an extension's icon, a site's favicon.
    private static let iconSide = Tokens.Metric.favicon
    /// Between a row's title and its explanation.
    private static let lineGap: CGFloat = 2

    private var controlSize: NSSize {
        // Zigzag's own controls size themselves, with no constraints: the layout engine (`fittingSize`) comes to the
        // same size, many times slower, and rows ask for it at every measure.
        if control is Toggle || control is PillButton || control is DropdownButton { return control.intrinsicContentSize }
        let size = control.fittingSize
        return size.width > 0 ? size : control.intrinsicContentSize
    }

    /// A row about the row above it (a site's permission, under the site): its text starts where that row's does,
    /// past the picture it doesn't have.
    var isIndented = false { didSet { needsLayout = true } }

    /// A row about an indented row (one zapped element, under Zapped elements): a step further in.
    var isNested = false { didSet { needsLayout = true } }

    /// The line under the title on one line, cut in the middle, for text that's one long word (a CSS selector).
    var detailTruncatesMiddle = false {
        didSet {
            detail.cell?.wraps = !detailTruncatesMiddle
            detail.usesSingleLineMode = detailTruncatesMiddle
            detail.maximumNumberOfLines = detailTruncatesMiddle ? 1 : 0
            detail.lineBreakMode = detailTruncatesMiddle ? .byTruncatingMiddle : .byWordWrapping
            needsLayout = true
        }
    }

    /// The line under the title in code type (a CSS selector).
    var detailIsCode = false {
        didSet {
            detail.font = detailIsCode ? Tokens.Font.code(Tokens.TypeSize.label) : Tokens.Font.detail()
            needsLayout = true
        }
    }

    /// Whether a picture goes before its name.
    var hasPicture: Bool { !icon.isHidden }

    /// Where the row's text starts.
    var textInset: CGFloat {
        (icon.isHidden && !isIndented && !isNested ? pad : pad + Self.iconSide + Tokens.Space.x3) + (isNested ? Tokens.Space.x4 : 0)
    }

    /// Narrow (half of a split, a small window), the control goes under the text instead of squeezing it.
    private func isStacked(_ width: CGFloat, _ control: NSSize) -> Bool {
        control.width > 0 && width - pad - control.width - Tokens.Space.x4 - textInset < Self.minimumTextWidth
    }
    private static let minimumTextWidth: CGFloat = 180

    private func textWidth(for width: CGFloat, _ control: NSSize) -> CGFloat {
        let room = control.width > 0 && !isStacked(width, control) ? control.width + Tokens.Space.x4 : 0
        return max(0, width - pad - room - textInset)
    }

    /// Measured at the layout width including inset; narrower, a line that just fits counts as two and leaves a blank
    /// line.
    private func detailHeight(for width: CGFloat, _ control: NSSize) -> CGFloat {
        detail.isHidden ? 0 : ceil(detail.sizeThatFits(NSSize(width: textWidth(for: width, control) + Label.inset * 2, height: 400)).height)
    }

    /// The title's height at the row's `width`: one line, or more for a name longer than its room.
    private func titleHeight(for width: CGFloat, _ control: NSSize) -> CGFloat {
        title.height(forWidth: textWidth(for: width, control) + Label.inset * 2)
    }

    private func titleAndGap(for width: CGFloat, _ control: NSSize) -> CGFloat {
        title.stringValue.isEmpty ? 0 : titleHeight(for: width, control) + Self.lineGap
    }

    /// The height this row needs at `width`.
    func height(for width: CGFloat) -> CGFloat {
        let size = controlSize
        let stack = isStacked(width, size) ? Tokens.Space.x3 + size.height : 0
        let titleHeight = titleHeight(for: width, size)
        guard !detail.isHidden else {
            if stack > 0 { return Tokens.Page.groupRowPad * 2 + titleHeight + stack }
            return max(Tokens.Page.groupRowHeight, Tokens.Page.groupRowPad * 2 + titleHeight)
        }
        return max(Tokens.Page.groupRowHeight, Tokens.Page.groupRowPad * 2 + titleAndGap(for: width, size) + detailHeight(for: width, size) + stack)
    }

    override func layout() {
        super.layout()
        let size = controlSize
        let stacked = isStacked(bounds.width, size)
        control.frame = stacked
            ? NSRect(x: textInset, y: bounds.height - Tokens.Page.groupRowPad - size.height, width: min(size.width, bounds.width - textInset - pad), height: size.height)
            : NSRect(x: bounds.width - pad - size.width, y: round((bounds.height - size.height) / 2), width: size.width, height: size.height)
        if !icon.isHidden {
            let side = Self.iconSide
            icon.frame = NSRect(x: pad, y: round((bounds.height - side) / 2), width: side, height: side)
        }
        let x = textInset - Label.inset
        let width = textWidth(for: bounds.width, size) + Label.inset * 2
        title.fitLines(width)
        let titleHeight = titleHeight(for: bounds.width, size)
        let titleAndGap = titleAndGap(for: bounds.width, size)
        let detailHeight = detailHeight(for: bounds.width, size)
        let block = detail.isHidden ? titleHeight : titleAndGap + detailHeight
        // A lone title on one line centers its caps, level with the control's text.
        let oneLine = titleHeight == title.lineHeight
        let top = stacked ? Tokens.Page.groupRowPad : detail.isHidden && oneLine ? title.centeredY(in: bounds.height) : round((bounds.height - block) / 2)
        title.frame = NSRect(x: x, y: top, width: width, height: titleHeight)
        detail.frame = NSRect(x: x, y: top + titleAndGap, width: width, height: detailHeight)
    }
}

extension FormRow {
    /// What an empty list says: one quiet line that tells how it fills, as Site Search's lists say it. A button that
    /// fills the list can sit at its end.
    static func empty(_ text: String, control: NSView = NSView()) -> FormRow {
        let row = FormRow(title: text, control: control)
        // A row's explanation, not a setting: the detail line's size and ink.
        row.titleFont = Tokens.Font.detail()
        row.titleColor = Tokens.Color.textSecondary
        row.isEmptyState = true
        return row
    }
}

// MARK: - Boxes that fold

/// How a box that folds looks (#368): a site, an extension, what a site keeps. One card each, a gap between them,
/// headed by what it is with a chevron at the end. Shared by `FoldBox` and Stored by Websites' rows.
enum FoldStyle {
    static let radius = Tokens.Radius.group
    /// Between one box and the next.
    static let gap = Tokens.Space.x2
    static let chevronSide = Tokens.Space.x4
    /// Between the header's controls and the chevron.
    static let chevronGap = Tokens.Space.x2
    /// The room a header gives its chevron at its trailing end, past its content.
    static var chevronRoom: CGFloat { chevronSide + chevronGap }
    /// A hover inside a box: inset from its edges on every side, its corners concentric with the box's.
    static let hoverInset = Tokens.Space.x1
    static var hoverRadius: CGFloat { radius - hoverInset }

    /// The fill a row in a box shows under the pointer, inset so it never reaches the box's corners.
    static func hoverShape() -> ColorView {
        let shape = PassThroughColorView()
        shape.layer?.cornerRadius = hoverRadius
        shape.layer?.cornerCurve = .continuous
        return shape
    }

    private final class PassThroughColorView: ColorView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    /// A short list opens its boxes; a longer one starts folded.
    static let openUpTo = 3
    /// From this many boxes, the list gets a search of its own.
    static let searchFrom = 8

    static func opensByDefault(count: Int) -> Bool { count <= openUpTo }

    /// The card: the group's fill, its hairline edge and corners.
    static func paint(_ view: NSView) {
        guard let layer = view.layer else { return }
        layer.cornerRadius = radius
        layer.cornerCurve = .continuous
        layer.masksToBounds = true
        layer.backgroundColor = view.cgColor(Tokens.Color.surfaceGroup)
        layer.borderWidth = Tokens.Metric.hairline
        layer.borderColor = view.cgColor(Tokens.Color.surfaceGroupEdge)
    }

    /// A fold opening or closing: what's under it moves to make room, with nothing sliding under Reduce Motion.
    static func animate(in view: NSView?, _ changes: @escaping () -> Void, completion: (@MainActor () -> Void)? = nil) {
        Tokens.Motion.animate(moves: true, {
            changes()
            view?.layoutSubtreeIfNeeded()
        }, completion: completion)
    }

    /// A list's own search, as Stored by Websites has it: outlined and rounded.
    static func searchField(_ placeholder: String) -> FilledField {
        let field = FilledField.search(placeholder)
        field.isOutlined = true
        field.isPill = true
        return field
    }

    /// The words of a list's own search.
    static func words(_ text: String) -> [String] { text.split(whereSeparator: \.isWhitespace).map(String.init) }

    /// "3 settings", under a site's name.
    static func settingsSummary(_ count: Int) -> String {
        String(localized: "\(count) settings", comment: "Under a site's name in Settings › Privacy › Site Permissions: how many choices are kept for it.")
    }
}

/// The top of a box that folds: what's in it (a row, a site's name), then the chevron. A click anywhere but on a
/// control in it opens or folds the box; so do Space and Return, → and ←, and ↑ ↓ move to the box above or below.
/// VoiceOver reads it as a disclosure triangle, open or not.
final class FoldHeader: InteractiveView {
    let content: NSView
    private let chevron = NSImageView()
    private let hover = FoldStyle.hoverShape()
    /// Folded or open, as the chevron shows: right or down.
    var isOpen = false { didSet { if oldValue != isOpen { refresh() } } }
    /// Asked to open (true) or fold.
    var onToggle: ((Bool) -> Void)?
    /// Nothing to open: no chevron, and not a disclosure triangle.
    var isLeaf = false {
        didSet {
            guard oldValue != isLeaf else { return }
            chevron.isHidden = isLeaf
            needsLayout = true
            setAccessibilityElement(!isLeaf)
            stateDidChange(animated: false)
        }
    }

    init(content: NSView) {
        self.content = content
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: Tokens.Page.groupRowHeight))
        chevron.imageScaling = .scaleNone
        addSubview(hover)
        addSubview(content)
        addSubview(chevron)
        onClick = { [weak self] _ in
            guard let self, !self.isLeaf else { return }
            self.onToggle?(!self.isOpen)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.disclosureTriangle)
        refresh()
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        hover.frame = bounds.insetBy(dx: FoldStyle.hoverInset, dy: FoldStyle.hoverInset)
        // A leaf has no chevron, so its controls take the chevron's room and end on the list's edge.
        content.frame = NSRect(x: 0, y: 0, width: max(0, bounds.width - (isLeaf ? 0 : FoldStyle.chevronRoom)), height: bounds.height)
        // The glyph's own width, so its right edge sits the same pad in from the box as the picture does on the left.
        let side = FoldStyle.chevronSide, glyph = min(side, ceil(chevron.image?.size.width ?? side))
        chevron.frame = NSRect(x: bounds.width - Tokens.Page.groupPad - glyph, y: round((bounds.height - side) / 2), width: glyph, height: side)
    }

    private func refresh() {
        chevron.image = Tokens.Symbol.image(isOpen ? "chevron.down" : "chevron.right", size: Tokens.Symbol.inline)
        needsLayout = true
        setAccessibilityValue(isOpen ? 1 : 0)
        setAccessibilityExpanded(isOpen)
    }

    override var acceptsFirstResponder: Bool { !isLeaf && super.acceptsFirstResponder }

    override func stateDidChange(animated: Bool) {
        hover.color = !isLeaf && (isHovered || isPressed) ? (isPressed ? Tokens.Color.pressedFill : Tokens.Color.hoverFill) : nil
        chevron.contentTintColor = isHovered ? Tokens.Color.textPrimary : Tokens.Color.textSecondary
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        stateDidChange(animated: false)
    }

    /// Its controls are the box's to list; the header itself is the disclosure triangle alone.
    override func accessibilityChildren() -> [Any]? { [] }

    override func keyDown(with event: NSEvent) {
        let plain = event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty
        if hasKeyboardFocus, plain, !isLeaf {
            switch event.keyCode {
            case 124: if !isOpen { onToggle?(true) }; return
            case 123: if isOpen { onToggle?(false) }; return
            case 125: moveFocus(by: 1); return
            case 126: moveFocus(by: -1); return
            default: break
            }
        }
        super.keyDown(with: event)
    }

    /// The headers under `root`, top to bottom.
    static func headers(in root: NSView) -> [FoldHeader] {
        var found: [FoldHeader] = []
        func collect(_ view: NSView) {
            if let header = view as? FoldHeader, !header.isLeaf, !header.isHiddenOrHasHiddenAncestor { found.append(header) }
            view.subviews.forEach(collect)
        }
        collect(root)
        return found.sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
    }

    /// The keyboard to the box above or below.
    func moveFocus(by step: Int) {
        guard let window, let root = enclosingScrollView?.documentView ?? window.contentView else { return }
        let all = Self.headers(in: root)
        guard let index = all.firstIndex(where: { $0 === self }), all.indices.contains(index + step) else { return }
        window.makeFirstResponder(all[index + step])
    }
}

/// A row a box can hold: a settings row or a shortcut.
protocol FoldRow: SettingsSizedRow, SettingsSearchable {
    /// Where its text starts, for the hairline over it.
    var textInset: CGFloat { get }
}

extension FormRow: FoldRow {}

/// One thing in a list (a site with its choices, an extension with its settings, a menu's shortcuts) as a box: its
/// row heads it, with a chevron, and its own rows are inside, folded away until it's opened. A box given a builder
/// makes its rows the first time it opens or a search looks inside it. "Find a setting" and the list's own search
/// open it to the rows that match. Every action its rows had stays on them. A box with nothing inside is a card
/// with no chevron.
final class FoldBox: NSView, SettingsSizedRow, SettingsFilteredRow, SettingsSearchable {
    /// What it is, as the list remembers its fold by: "site github.com".
    let key: String
    let headerRow: FormRow
    let header: FoldHeader
    /// Its settings rows, made now if they weren't yet.
    var rows: [FormRow] { content.compactMap { $0 as? FormRow } }
    /// Every row inside, made now if they weren't yet.
    var content: [FoldRow] {
        build()
        return made
    }
    private var made: [FoldRow] = []
    private var lines: [ColorView] = []
    private var builder: (() -> [FoldRow])?
    /// Every word in its rows, so a search can pass over it without making them.
    private let contents: String?
    /// Whether its rows have been made.
    var isBuilt: Bool { builder == nil }
    /// Its rows, as they're made: the group joins their menus.
    var onBuild: (([FoldRow]) -> Void)? { didSet { if !made.isEmpty { onBuild?(made) } } }
    /// Open, as chosen or as the list starts it.
    var isOpen: Bool {
        didSet {
            guard oldValue != isOpen else { return }
            if isOpen { build() }
            // Folding, its rows stay until the box has closed over them (`settle`).
            if !isOpen { holdsRows = true }
            header.isOpen = showsOpen
            needsLayout = true
        }
    }
    /// Opened or folded by a click or a key: the list remembers it and lays the page out again.
    var onToggle: ((FoldBox, Bool) -> Void)?
    /// While a search shows it: the rows that match, the box open to them.
    private var found: Set<ObjectIdentifier>? {
        didSet {
            guard oldValue != found else { return }
            foldedInSearch = false
            header.isOpen = showsOpen
            needsLayout = true
        }
    }
    /// Folded by a click over the rows a search found, until it finds others.
    private var foldedInSearch = false
    private var holdsRows = false

    /// The header row and the rows inside, each indented so its text lines up with the name.
    convenience init(key: String, header row: FormRow, rows: [FoldRow], isOpen: Bool) {
        self.init(key: key, header: row, contents: nil, isOpen: isOpen) { rows }
        build()
    }

    /// The header row, and the rows `build` makes the first time the box opens or a search needs them. `contents`
    /// is every word they'd have; without it a search makes them to look. No builder: a card with nothing inside.
    init(key: String, header row: FormRow, contents: String?, isOpen: Bool, build: (() -> [FoldRow])?) {
        self.key = key
        headerRow = row
        header = FoldHeader(content: row)
        self.contents = contents
        builder = build
        self.isOpen = isOpen
        super.init(frame: NSRect(x: 0, y: 0, width: 492, height: Tokens.Page.groupRowHeight))
        wantsLayer = true
        addSubview(header)
        header.isOpen = isOpen
        header.isLeaf = build == nil
        header.setAccessibilityLabel(row.titleText)
        header.onToggle = { [weak self] open in
            guard let self else { return }
            self.onToggle?(self, open)
        }
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel(row.titleText)
        if isOpen { self.build() }
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    /// No card: the box's rows sit on the page like a group's, under a header that folds them (a long list under its
    /// own heading, as Zigzag's site searches).
    var isPlain = false { didSet { if oldValue != isPlain { needsDisplay = true } } }
    override func updateLayer() {
        guard isPlain else { return FoldStyle.paint(self) }
        layer?.backgroundColor = nil
        layer?.borderWidth = 0
    }

    /// Makes its rows, once.
    private func build() {
        guard let builder else { return }
        self.builder = nil
        let rows = builder()
        for row in rows {
            if let row = row as? FormRow, !row.isNested { row.isIndented = headerRow.hasPicture }
            let line = ColorView(color: Tokens.Color.separator)
            line.isHidden = true
            row.isHidden = true
            lines.append(line)
            addSubview(line)
            addSubview(row)
        }
        made = rows
        header.isLeaf = rows.isEmpty
        needsLayout = true
        if !rows.isEmpty { onBuild?(rows) }
    }

    var allRows: [FormRow] { [headerRow] + rows }
    /// Whether a search opened it to rows it found.
    var isFound: Bool { found != nil }
    /// Open now: as chosen, or by a search that found rows in it.
    var showsOpen: Bool { isFound ? !foldedInSearch : isOpen }
    var searchText: String { headerRow.searchText }

    /// The rows shown inside: every one open, those a search found, or none folded.
    var shownContent: [FoldRow] {
        guard showsOpen || holdsRows else { return [] }
        guard let found else { return made }
        return made.filter { found.contains(ObjectIdentifier($0)) }
    }
    var shownRows: [FormRow] { shownContent.compactMap { $0 as? FormRow } }

    /// Opened or folded by a click: over the rows a search found, for that search alone.
    func setOpen(_ open: Bool) {
        guard isFound else { isOpen = open; return }
        if !open { holdsRows = true }
        foldedInSearch = !open
        header.isOpen = showsOpen
        needsLayout = true
    }

    /// The box has closed over its rows: they go, so neither Tab nor VoiceOver lands on what's folded.
    func settle() {
        guard holdsRows else { return }
        holdsRows = false
        needsLayout = true
    }

    func height(for width: CGFloat) -> CGFloat {
        let top = headerHeight(width)
        guard showsOpen else { return top }
        return top + shownContent.map { $0.height(for: rowWidth(width)) }.reduce(0, +)
    }

    private func headerHeight(_ width: CGFloat) -> CGFloat { headerRow.height(for: header.isLeaf ? width : rowWidth(width)) }

    /// Rows inside stop where the header's content does, so their controls line up with its own, clear of the chevron.
    /// With nothing in the header but the chevron (a menu's shortcuts), they run the box's width, so their keys end
    /// on the chevron's edge, as far in from the box as their titles.
    private func rowWidth(_ width: CGFloat) -> CGFloat { headerHasControl ? max(0, width - FoldStyle.chevronRoom) : width }

    private var headerHasControl: Bool {
        let control = headerRow.control
        return control.fittingSize.width > 0 || control.intrinsicContentSize.width > 0
    }

    /// Shown when every word is in its name or in one of its rows; then open to just those rows. No words: as it
    /// was, folded or open as chosen. Rows not made yet are made only when their words could match.
    func find(_ words: [String]) -> Bool {
        func has(_ text: String) -> Bool { words.allSatisfy { text.range(of: $0, options: [.caseInsensitive, .diacriticInsensitive]) != nil } }
        guard !words.isEmpty, !has(searchText) else { found = nil; return true }
        if !isBuilt, let contents, !has(contents) { found = nil; return false }
        let matching = content.filter { has($0.searchText) }
        found = matching.isEmpty ? nil : Set(matching.map(ObjectIdentifier.init))
        return !matching.isEmpty
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let top = headerHeight(width)
        header.frame = NSRect(x: 0, y: 0, width: width, height: top)
        let shown = shownContent
        let showing = Set(shown.map(ObjectIdentifier.init))
        var y = top
        for (row, line) in zip(made, lines) {
            let visible = showing.contains(ObjectIdentifier(row))
            let appearing = visible && row.isHidden
            if row.isHidden == visible { row.isHidden = !visible }
            if line.isHidden == visible { line.isHidden = !visible }
            guard visible else { continue }
            let h = row.height(for: rowWidth(width))
            // The hairline over each row starts where its text does, as in every group.
            let lineFrame = NSRect(x: row.textInset, y: y, width: max(0, width - row.textInset - Tokens.Page.groupPad), height: Tokens.Metric.hairline)
            let rowFrame = NSRect(x: 0, y: y, width: rowWidth(width), height: h)
            // A row coming out starts in its place, uncovered as the box grows, rather than flying in from the top.
            if appearing {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = 0
                    ctx.allowsImplicitAnimation = false
                    line.frame = lineFrame
                    row.frame = rowFrame
                    row.layoutSubtreeIfNeeded()
                }
            } else {
                line.frame = lineFrame
                row.frame = rowFrame
            }
            y += h
        }
        // The disclosure triangle, the header's controls, then each row shown: the box reads as its name and what's in it.
        var children: [Any] = header.isLeaf ? [] : [header]
        func controls(_ view: NSView) {
            if view.isAccessibilityElement() { children.append(view); return }
            view.subviews.forEach(controls)
        }
        controls(headerRow.control)
        setAccessibilityChildren(children + shown)
    }
}

/// Buttons and a list's own search at the right of a heading, right to left from the rows' trailing edge, the
/// search last, as Stored by Websites has its own.
final class HeadingTools: NSView {
    var views: [NSView] = [] {
        didSet {
            for view in oldValue where !views.contains(where: { $0 === view }) { view.removeFromSuperview() }
            for view in views where view.superview !== self { addSubview(view) }
            needsLayout = true
        }
    }
    /// The search's width, narrower on a narrow page.
    var searchWidth: CGFloat = 180 { didSet { needsLayout = true } }

    nonisolated override var isFlipped: Bool { true }

    private var shown: [NSView] { views.filter { !$0.isHidden } }

    private func width(of view: NSView) -> CGFloat {
        if view is FilledField { return searchWidth }
        if let button = view as? PillButton { return button.fittingWidth }
        return view.fittingSize.width
    }

    override var fittingSize: NSSize {
        let widths = shown.map(width(of:))
        return NSSize(width: widths.reduce(0, +) + Tokens.Space.x2 * CGFloat(max(0, widths.count - 1)), height: Tokens.Page.controlHeight)
    }

    override func layout() {
        super.layout()
        var right = bounds.width
        for view in shown.reversed() {
            let w = width(of: view)
            view.frame = NSRect(x: right - w, y: 0, width: w, height: Tokens.Page.controlHeight)
            right -= w + Tokens.Space.x2
        }
    }
}

/// The version of Zigzag you have, at the end of General: a quiet row like the rest, so the page's one brand moment
/// is the wordmark by its title.
enum SettingsVersionRow {
    /// Shows a ready update with Restart instead of Check for Updates…, live.
    static func make() -> FormRow {
        let update = PillButton(title: checkTitle)
        update.onClick = { _ in
            if offered != nil { Updater.shared.getUpdate() } else { Updater.shared.checkForUpdates() }
        }
        let row = FormRow(title: "Zigzag", detail: "", control: update)
        row.keywords = String(localized: "check for updates", comment: "Words that find the version row with Find a setting in Settings. Not shown.")
        let refresh = { [weak row, weak update] in
            guard let row, let update else { return }
            let ready = Updater.shared.readiness.staged?.version
            let available = offered?.version
            row.detailText = detail(ready: ready, coming: Updater.shared.activity, available: available)
            update.title = ready != nil ? String(localized: "Restart", comment: "Button that restarts Zigzag into an update that's ready: on the sidebar's update card, in a toast and in Settings › General.")
                : available != nil ? String(localized: "Update", comment: "Button on the sidebar's update card and in Settings › General for an update that waits for your click: downloads it, then restarts Zigzag into it.")
                : checkTitle
        }
        refresh()
        // Lives as long as the row.
        objc_setAssociatedObject(row, &watchKey, Updater.changed.observe { refresh() }, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        return row
    }

    /// The update that waits for your click. Once it's on its way, the button brings up its progress instead.
    static var offered: UpdateReadiness.Staged? {
        let updater = Updater.shared
        return updater.readiness.staged == nil && updater.activity == nil ? updater.offer.available : nil
    }

    /// The version, plus the ready, downloading or available one, as the update card says.
    static func detail(ready: String?, coming: UpdateCardState? = nil, available: String? = nil) -> String {
        let version = VersionName.display(VersionName.running)
        switch coming {
        case .downloading(let new, _, _):
            return String(localized: "Downloading version \(VersionName.display(new))…",
                          comment: "Under Zigzag's name in Settings › General while an update you asked for downloads. The placeholder is the new version.")
        case .preparing(let new):
            return String(localized: "Preparing version \(VersionName.display(new))…",
                          comment: "Under Zigzag's name in Settings › General once an update has downloaded, while it's unpacked and checked. The placeholder is the new version.")
        default: break
        }
        if ready == nil, let available = available.map(VersionName.display) {
            return String(localized: "Version \(available) is available. You have \(version).",
                          comment: "Under Zigzag's name in Settings › General for an update that waits for your click, beside Update. The placeholders are the new version and the one running.")
        }
        guard let ready = ready.map(VersionName.display) else { return String(localized: "Version \(version)", comment: "Zigzag's version, in Settings › General.") }
        return String(localized: "Version \(ready) is ready to install. You have \(version).",
                      comment: "Under Zigzag's name in Settings › General while an update is ready, beside Restart. The placeholders are the new version and the one running.")
    }

    private static var checkTitle: String { String(localized: "Check for Updates…", comment: "Button in Settings › General, beside Zigzag's version.") }
    private static var watchKey = 0

    /// Betas first, for those who want to try new versions on their own tabs and data.
    static func betas(_ toggle: Toggle) -> FormRow {
        toggle.isOn = Updater.getsBetas
        toggle.onChange = { on in Updater.getsBetas = on }
        let row = FormRow(title: String(localized: "Beta updates", comment: "A setting in Settings › General."),
                          detail: String(localized: "Get new features first and help catch bugs before everyone else. A beta can break.", comment: "Under “Beta updates” in Settings › General: why someone would turn beta updates on, then an honest note that a beta can be rough."),
                          control: toggle)
        row.keywords = String(localized: "beta channel prerelease", comment: "Words that find the Beta updates setting with Find a setting in Settings. Not shown.")
        return row
    }

    /// On by default. Off, updates are only offered on the update card (#492).
    static func automatic(_ toggle: Toggle) -> FormRow {
        toggle.isOn = Updater.installsAutomatically
        toggle.onChange = { on in Updater.installsAutomatically = on }
        let row = FormRow(title: String(localized: "Install updates automatically", comment: "A setting in Settings › General."),
                          detail: String(localized: "When off, Zigzag still checks and asks before downloading an update.",
                                         comment: "Explanation under “Install updates automatically” in Settings › General."),
                          control: toggle)
        row.keywords = String(localized: "automatic updates download install skip version", comment: "Words that find the Install updates automatically setting with Find a setting in Settings. Not shown.")
        return row
    }

    /// Your data as it was before the last update, put back. Only there when a backup is.
    static func restore() -> FormRow? {
        guard let date = UpdateBackup.latestDate else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Words.locale
        formatter.setLocalizedDateFormatFromTemplate("MMMdjmm")
        let saved = formatter.string(from: date)
        var detail = String(localized: "Saved \(saved)", comment: "Under “Restore from before the last update” in Settings › General: when the backup was made.")
        if let name = UpdateBackup.latest?.lastPathComponent, let space = name.firstIndex(of: " ") {
            let version = VersionName.display(String(name[name.index(after: space)...]))
            detail = String(localized: "Saved \(saved), before updating from \(version)",
                            comment: "Under “Restore from before the last update” in Settings › General: when the backup was made, and the version updated from.")
        }
        let button = PillButton(title: String(localized: "Restore…", comment: "Button in Settings › General that restores the backup from before the last update."))
        button.onClick = { [weak button] _ in
            guard let host = button?.window?.contentView else { return }
            if let offer = PreviousApp.offer() { goBack(offer, in: host); return }
            ConfirmSheet.show(in: host, title: String(localized: "Restore from before the last update?", comment: "Title of the sheet that restores the backup."),
                              message: String(localized: "Your spaces, tabs, favorites and history go back to how they were before the last update, and Zigzag restarts. Bookmarks missing since then are added back. Logins and passwords aren’t affected.",
                                              comment: "Message of the sheet that restores the backup."),
                              confirmTitle: String(localized: "Restore and Restart", comment: "Button of the sheet that restores the backup.")) { confirmed in
                if confirmed, !UpdateBackup.restoreLatestAndRelaunch() { restoreFailed(in: host) }
            }
        }
        let row = FormRow(title: String(localized: "Restore from before the last update", comment: "A setting in Settings › General."), detail: detail, control: button)
        row.keywords = String(localized: "backup undo update rollback", comment: "Words that find the restore row with Find a setting in Settings. Not shown.")
        return row
    }

    /// The restore couldn't be asked for (the disk full, say): nothing changed and Zigzag didn't restart (#837).
    private static func restoreFailed(in host: NSView) {
        ConfirmSheet.notice(in: host, title: String(localized: "Couldn’t restore", comment: "Title of the sheet when Restore… in Settings › General couldn't start."),
                            message: String(localized: "Nothing was changed and Zigzag didn’t restart. Check that your Mac has free space, then try again.",
                                            comment: "Message of the sheet when Restore… in Settings › General couldn't start."))
    }

    /// With the previous app kept (#720): going back to it with its data, or the data alone as before.
    private static func goBack(_ offer: PreviousApp.Offer, in host: NSView) {
        let old = VersionName.display(offer.app.version)
        ConfirmSheet.choose(in: host, title: String(localized: "Go back to \(old)?", comment: "Title of the sheet that restores the backup from before the last update, when the version from before it is kept too. The placeholder is that version."),
                            message: String(localized: "Zigzag restarts in \(old) with your spaces, tabs and history from before the update. What you have now is saved in a backup. Restore Data Only also adds back bookmarks missing since then.",
                                            comment: "Message of the sheet that goes back to the version from before the last update. The placeholder is that version."),
                            confirmTitle: String(localized: "Go Back and Restart", comment: "Button of the sheet that goes back to the version from before the last update, with its data."),
                            alternateTitle: String(localized: "Restore Data Only", comment: "Button of the sheet that goes back to the version from before the last update: puts back only the data, staying on this version.")) { choice in
            switch choice {
            case .confirm:
                PreviousApp.goBack(offer) { [weak host] failure in
                    guard let host else { return }
                    ConfirmSheet.notice(in: host, title: String(localized: "Couldn’t go back to \(old)", comment: "Title of the sheet when going back to the version from before the last update failed. The placeholder is that version."),
                                        message: goBackFailure(failure, old: old))
                }
            case .alternate: if !UpdateBackup.restoreLatestAndRelaunch() { restoreFailed(in: host) }
            case .cancel: break
            }
        }
    }

    static func goBackFailure(_ failure: PreviousApp.Failure, old: String) -> String {
        switch failure {
        case .updating:
            return String(localized: "Nothing was changed. Zigzag is busy with an update. Try again in a moment, or after restarting into it.",
                          comment: "Why going back to the version from before the last update didn't happen: an update is being checked, downloaded or is ready.")
        case .notSigned:
            return String(localized: "Nothing was changed. The kept copy of \(old) isn’t signed as this Zigzag is, so it wasn’t used.",
                          comment: "Why going back to the version from before the last update didn't happen: the kept copy failed the signature check. The placeholder is that version.")
        case .cantReplace(let reason?):
            let nothing = String(localized: "Nothing was changed", comment: "Going back to the version from before the last update failed, said before why, like “Nothing was changed. Not enough space on your Mac.”")
            return String(localized: "\(nothing). \(reason).", comment: "A save that failed, then why, as two sentences: “Couldn’t save the page. Not enough space on your Mac.”")
        case .cantReplace(nil):
            return String(localized: "Nothing was changed. Zigzag couldn’t put \(old) in place of this version.",
                          comment: "Why going back to the version from before the last update didn't happen, when there's no plainer reason. The placeholder is that version.")
        }
    }
}

/// A symbol in a settings row, where a picture is missing (a site with no favicon): the app's icon color.
enum SettingsIcon {
    static func symbol(_ name: String) -> NSImage {
        let image = Tokens.Symbol.image(name, size: Tokens.Symbol.row)
        image.isTemplate = true
        return image
    }
}

/// Settings › Extensions: where an extension may read and change pages, Chrome's three choices, in rows under its own
/// (#324). The same answers as Site Access in its menu by the address. On All Sites and On Click also list the sites
/// it's excluded from, kept apart from On Specific Sites' own list (#603).
enum ExtensionSiteAccessRows {
    static let choices: [ExtensionInstalls.SiteAccess] = [.all, .click, .sites]

    static func title(_ access: ExtensionInstalls.SiteAccess) -> String {
        switch access {
        case .all: String(localized: "On All Sites", comment: "Site Access choice: the extension works on every site.")
        case .click: String(localized: "On Click", comment: "Site Access choice: the extension works on a site only after its button is clicked.")
        case .sites: String(localized: "On Specific Sites", comment: "Site Access choice in Settings › Extensions: the extension works only on the sites listed under it.")
        }
    }

    /// Which list a site goes on, or comes off.
    enum List { case sites, excluded }

    /// Whether this choice has an Excluded sites list: On All Sites and On Click do, On Specific Sites doesn't, because
    /// its Sites list already says where the extension runs.
    static func listsExclusions(_ access: ExtensionInstalls.SiteAccess) -> Bool { access != .sites }

    /// The Site access row, then its list or lists, each listed site with its ×. `changed` hears the site that
    /// changed, nil for all. `declared` is every pattern the extension asked for: under On Specific Sites those it
    /// can't reach are listed as wanted, each with Allow (#688).
    static func make(id: String, name: String, installs: ExtensionInstalls, declared: [String] = [],
                     add: @escaping (List) -> Void, changed: @escaping (String?) -> Void) -> [FormRow] {
        let access = installs.siteAccess(id)
        let sites = access == .sites ? installs.accessSites(id) : []
        let excluded = listsExclusions(access) ? installs.excludedSites(id) : []
        let menu = DropdownButton()
        menu.options = choices.map { DropdownButton.Option(title: title($0)) }
        menu.selectedIndex = choices.firstIndex(of: access) ?? 0
        menu.setAccessibilityLabel(String(localized: "Site access for \(name)", comment: "VoiceOver name of the Site access menu in Settings › Extensions. The placeholder is the extension's name."))
        menu.onSelect = { index in
            guard choices.indices.contains(index), choices[index] != installs.siteAccess(id) else { return }
            installs.chooseSiteAccess(id, choices[index])
            changed(nil)
        }
        // Add Site… goes on the list it adds to: beside the menu for On Specific Sites, on Excluded sites otherwise.
        let addButton = PillButton(title: String(localized: "Add Site…", comment: "Button in Settings › Extensions: opens the sheet that adds a site the extension may use, beside Site access with On Specific Sites chosen, or a site it's off on, beside Excluded sites with On All Sites or On Click chosen."))
        addButton.onClick = { _ in add(access == .sites ? .sites : .excluded) }
        let stack = NSStackView(views: listsExclusions(access) ? [menu] : [addButton, menu])
        stack.spacing = Tokens.Space.x2
        let allowed = access == .sites ? allowedSites(installs.allowedPatterns(id)) : []
        let wanted = installs.wantedSites(id, declared: declared)
        let note = access == .sites && sites.isEmpty && allowed.isEmpty
            ? wanted.isEmpty
                ? String(localized: "It runs on no site until you add one.", comment: "Under Site access in Settings › Extensions, when On Specific Sites is chosen and no site is listed yet.")
                : String(localized: "It runs on no site until you allow or add one.", comment: "Under Site access in Settings › Extensions, when On Specific Sites is chosen, no site is listed yet, and the sites the extension asked for are listed below with Allow.")
            : nil
        let row = FormRow(title: String(localized: "Site access", comment: "A setting under an extension in Settings › Extensions: which sites the extension may read and change."),
                          detail: note, control: stack)
        row.isIndented = true
        row.keywords = name
        if listsExclusions(access) {
            row.keywords = "\(name) \(String(localized: "excluded sites", comment: "Words that find an extension's Excluded sites setting with Find a setting in Settings. Not shown."))"
            let heading = FormRow(title: String(localized: "Excluded sites", comment: "Heading over the sites an extension is off on, under Site access in Settings › Extensions, when On All Sites or On Click is chosen."), control: addButton)
            heading.isIndented = true
            heading.keywords = row.keywords
            return [row, heading] + siteRows(excluded, id: id, installs: installs, name: name, list: .excluded, changed: changed)
        }
        var rows = [row] + siteRows(sites, id: id, installs: installs, name: name, list: .sites, changed: changed)
            + allowedRows(allowed, id: id, installs: installs, name: name, changed: changed)
        if !wanted.isEmpty {
            let heading = FormRow(title: wantedTitle, control: NSView())
            heading.isIndented = true
            heading.keywords = "\(name) \(String(localized: "wanted sites", comment: "Words that find an extension's wanted sites with Find a setting in Settings. Not shown."))"
            rows.append(heading)
            rows += wantedRows(wanted, id: id, installs: installs, name: name, changed: changed)
        }
        return rows
    }

    static let wantedTitle = String(localized: "Wanted by this extension", comment: "Heading over the sites an extension asked for and can't reach yet, under Site access in Settings › Extensions, when On Specific Sites is chosen.")

    /// The patterns it was allowed beyond its list, by the site each names, for their rows.
    static func allowedSites(_ patterns: [String]) -> [ExtensionInstalls.WantedSite] {
        var names: [String] = []
        var bySite: [String: [String]] = [:]
        for pattern in patterns {
            guard let name = ExtensionInstalls.siteName(of: pattern) else { continue }
            if bySite[name] == nil { names.append(name) }
            bySite[name, default: []].append(pattern)
        }
        return names.sorted().map { ExtensionInstalls.WantedSite(name: $0, patterns: bySite[$0, default: []]) }
    }

    /// Each site it was allowed by pattern, with its ×, as a listed site has.
    private static func allowedRows(_ allowed: [ExtensionInstalls.WantedSite], id: String, installs: ExtensionInstalls, name: String,
                                    changed: @escaping (String?) -> Void) -> [FormRow] {
        allowed.map { site in
            let remove = IconButton(symbol: "xmark", size: .compact,
                                    toolTip: String(localized: "Remove \(site.name)", comment: "Tooltip of the × on a row in Settings: takes a site, a language, a page size or a local server, by name, off its list."))
            remove.onClick = { _ in
                installs.removeAllowedPatterns(id, site.patterns)
                changed(site.name)
            }
            let row = FormRow(title: site.name, control: remove)
            row.isIndented = true
            row.keywords = name
            return row
        }
    }

    /// Each wanted site with Allow, which grants exactly the patterns it declared for it (#688).
    private static func wantedRows(_ wanted: [ExtensionInstalls.WantedSite], id: String, installs: ExtensionInstalls, name: String,
                                   changed: @escaping (String?) -> Void) -> [FormRow] {
        wanted.map { site in
            let allow = PillButton(title: String(localized: "Allow", comment: "Button on a wanted site in Settings › Extensions: lets the extension run there."))
            allow.onClick = { _ in
                installs.allowPatterns(id, site.patterns)
                changed(site.name)
            }
            allow.setAccessibilityLabel(String(localized: "Allow \(name) on \(site.name)", comment: "VoiceOver name of the Allow button on a wanted site in Settings › Extensions. The first placeholder is the extension's name, the second a site, like property.com.au."))
            let row = FormRow(title: site.name, control: allow)
            row.isIndented = true
            row.keywords = "\(name) \(site.name)"
            return row
        }
    }

    /// One list's sites, each with its ×.
    private static func siteRows(_ sites: [String], id: String, installs: ExtensionInstalls, name: String,
                                 list: List, changed: @escaping (String?) -> Void) -> [FormRow] {
        sites.map { site in
            let remove = IconButton(symbol: "xmark", size: .compact,
                                    toolTip: String(localized: "Remove \(site)", comment: "Tooltip of the × on a row in Settings: takes a site, a language, a page size or a local server, by name, off its list."))
            remove.onClick = { _ in
                if list == .excluded { installs.removeExcludedSite(id, site) } else { installs.removeAccessSite(id, site) }
                changed(site)
            }
            let row = FormRow(title: site, control: remove)
            row.isIndented = true
            row.keywords = name
            return row
        }
    }

    /// Asks for a site the extension may use, or is excluded from, and adds it.
    @discardableResult
    static func addSite(id: String, name: String, installs: ExtensionInstalls, in host: NSView, added: @escaping (String) -> Void,
                        list: List) -> FormSheet {
        let field = FilledField(placeholder: "github.com")
        field.field.setAccessibilityLabel(String(localized: "Address", comment: "VoiceOver name of the field in a sheet from Settings that asks for a site's address."))
        let title = list == .excluded
            ? String(localized: "Turn Off \(name) on a Site", comment: "Title of the sheet that adds a site to an extension's Excluded sites, from Settings › Extensions. The placeholder is the extension's name.")
            : String(localized: "Add a Site for \(name)", comment: "Title of the sheet that adds a site an extension may use, from Settings › Extensions. The placeholder is the extension's name.")
        return FormSheet.show(in: host, title: title, symbol: "globe",
                              message: list == .excluded
                                  ? String(localized: "It won’t read or change pages on this site and its subdomains.", comment: "Under the title of the sheet that adds a site an extension is off on, from Settings › Extensions.")
                                  : String(localized: "It can read and change pages on this site and its subdomains.", comment: "Under the title of the sheet that adds a site an extension may use, from Settings › Extensions."),
                              rows: [FormSheet.Row(label: nil, view: field)],
                              confirmTitle: String(localized: "Add", comment: "Button that adds the site, in the sheet that adds a site an extension may use."),
                              canConfirm: { [weak field] in SiteRoutes.site(typed: field?.stringValue ?? "") != nil }) { confirmed in
            guard confirmed, let site = SiteRoutes.site(typed: field.stringValue) else { return }
            if list == .excluded { installs.addExcludedSite(id, site) } else { installs.addAccessSite(id, site) }
            added(site)
        }
    }
}

/// Settings › Extensions: whether an extension runs in private windows too, off until you turn it on (#353).
enum ExtensionPrivateRow {
    static func make(id: String, name: String, installs: ExtensionInstalls) -> FormRow {
        let toggle = Toggle(isOn: installs.allowsPrivate(id))
        toggle.setAccessibilityLabel(String(localized: "Allow \(name) in private windows", comment: "VoiceOver name of the switch that lets an extension run in private windows, in Settings › Extensions. The placeholder is the extension's name."))
        toggle.onChange = { on in installs.setAllowsPrivate(id, on) }
        let row = FormRow(title: String(localized: "Allow in private windows", comment: "A setting under an extension in Settings › Extensions: whether it runs in private windows too. Off at first."),
                          control: toggle)
        row.isIndented = true
        let words = String(localized: "incognito private browsing", comment: "Words that find an extension's Allow in private windows setting with Find a setting in Settings. Not shown.")
        row.keywords = "\(name) \(words)"
        return row
    }
}

// MARK: - Lists of things

/// A thing in a Settings list (a space, a profile): its picture as a tile, its name over a plain line, and its trash
/// at the end while it's pointed at. The whole row opens it, as Site Search's rows open their sheet.
class SettingsItemRow: InteractiveView, FoldRow {
    var searchText: String { name.stringValue + " " + detail.stringValue }
    let tile = NSImageView()
    let name: Label
    let detail = Label("", font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
    private let hover = FoldStyle.hoverShape()
    /// Its trash, shown by `RowDelete`'s rule. Hidden, it keeps its place, so nothing in the row moves when it comes.
    let deleteButton: IconButton?

    /// The tile's side, as Site Search's.
    static var tileSide: CGFloat { SiteSearchRow.tileSide }
    /// Between the name and the line under it, as in every other row.
    private static let lineGap: CGFloat = 2
    private let pad = Tokens.Page.groupPad

    init(name: String, detail: String, picture: NSImage, delete: IconButton?, open: @escaping (SettingsItemRow) -> Void) {
        self.name = Label(name, font: Tokens.Font.row(), color: Tokens.Color.textPrimary)
        deleteButton = delete
        super.init(frame: NSRect(x: 0, y: 0, width: 400, height: Tokens.Page.groupRowHeight))
        self.detail.stringValue = detail
        tile.image = picture
        tile.imageScaling = .scaleNone
        [self.name, self.detail].forEach { $0.lineBreakMode = .byTruncatingTail }
        [hover, tile, self.name, self.detail].forEach { addSubview($0) }
        if let delete {
            RowDelete.apply(delete, shows: false)
            addSubview(delete)
            delete.keyboardFocusChanged = { [weak self] _ in self?.stateDidChange(animated: false) }
        }
        onClick = { [weak self] _ in if let self { open(self) } }
        keyboardFocusChanged = { [weak self] _ in self?.stateDidChange(animated: false) }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(String(localized: "Edit “\(name)”", comment: "VoiceOver label of the Edit button on a space's row in Settings › Spaces; the space's name."))
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    /// Where the row's text starts, past the tile: the hairline over the next row starts there too.
    var textInset: CGFloat { pad + Self.tileSide + Tokens.Space.x3 }

    func height(for width: CGFloat) -> CGFloat {
        max(Tokens.Page.groupRowHeight, Tokens.Page.groupRowPad * 2 + name.lineHeight + Self.lineGap + detail.lineHeight)
    }

    /// Rows under the pointer don't light while something else holds it (a space being carried).
    var hoverShows: Bool { isHovered }

    override func layout() {
        super.layout()
        hover.frame = bounds.insetBy(dx: FoldStyle.hoverInset, dy: FoldStyle.hoverInset)
        let side = Self.tileSide
        tile.frame = NSRect(x: pad, y: round((bounds.height - side) / 2), width: side, height: side)
        var end = bounds.width - pad
        if let delete = deleteButton {
            let b = delete.frame.width
            delete.frame.origin = NSPoint(x: end - b, y: round((bounds.height - b) / 2))
            // The name has the room up to the trash only while it shows: a narrow page cuts it short only on hover.
            if delete.alphaValue > 0 { end = delete.frame.minX }
        }
        let x = textInset - Label.inset
        let width = max(0, end - Tokens.Space.x4 - textInset) + Label.inset * 2
        let top = round((bounds.height - name.lineHeight - Self.lineGap - detail.lineHeight) / 2)
        name.frame = NSRect(x: x, y: top, width: width, height: name.lineHeight)
        detail.frame = NSRect(x: x, y: name.frame.maxY + Self.lineGap, width: width, height: detail.lineHeight)
    }

    override func stateDidChange(animated: Bool) {
        hover.color = hoverShows && (isHovered || isPressed) ? (isPressed ? Tokens.Color.pressedFill : Tokens.Color.hoverFill) : nil
        if let delete = deleteButton {
            let focused = delete.hasKeyboardFocus || hasKeyboardFocus
            RowDelete.apply(delete, shows: showsDelete && RowDelete.shows(hovered: isHovered, focused: focused, voiceOver: RowDelete.voiceOver),
                            keyboardAccess: InteractiveView.keyboardAccess && showsDelete)
        }
        needsLayout = true
    }

    /// Whether the trash may show at all (not while a space is carried).
    var showsDelete: Bool { true }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        stateDidChange(animated: false)
    }
}

/// A Settings row that drags to a new place (a space, a profile): drawn lifted while carried, and no row lights or
/// shows its trash while any is.
class CarriedSettingsRow: SettingsItemRow {
    /// True while the row is being dragged; it draws as lifted.
    var isLifted = false { didSet { stateDidChange(animated: false) } }
    /// True while any row is carried: rows sliding under the pointer don't count as hovered.
    static var isReordering = false

    override init(name: String, detail: String, picture: NSImage, delete: IconButton?, open: @escaping (SettingsItemRow) -> Void) {
        super.init(name: name, detail: detail, picture: picture, delete: delete, open: open)
        layer?.cornerRadius = Tokens.Radius.row
        layer?.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError() }

    override var hoverShows: Bool { !isLifted && !Self.isReordering }
    override var showsDelete: Bool { !isLifted && !Self.isReordering }

    override func layout() {
        super.layout()
        // The lifted row's shadow has a set shape: without one, it's worked out from the row's contents on every frame
        // of a drag, which is what made reordering stutter.
        let radius = layer?.cornerRadius ?? 0
        layer?.shadowPath = CGPath(roundedRect: bounds, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
}

/// A profile in Settings: its tile, its name, delete on hover, drag to reorder.
final class ProfileSettingsRow: CarriedSettingsRow {
    let profileID: UUID

    init(profile: ProfileInfo, detail: String, delete: IconButton?, open: @escaping (SettingsItemRow) -> Void) {
        profileID = profile.id
        super.init(name: profile.displayName, detail: detail, picture: ProfileSheets.tile(for: profile, side: SettingsItemRow.tileSide), delete: delete, open: open)
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }
}

/// A space in Settings: its color (click to change), its name, delete on hover, drag to reorder.
final class SpaceSettingsRow: CarriedSettingsRow {
    let spaceID: UUID

    init(space: SpaceInfo) {
        spaceID = space.id
        let delete = IconButton(symbol: "trash", size: .compact,
                                toolTip: String(localized: "Delete Space", comment: "Tooltip of the trash button on a space's row in Settings › Spaces."))
        super.init(name: space.name, detail: Self.summary(of: space), picture: Self.tile(for: space), delete: delete) { row in
            (row as? SpaceSettingsRow)?.openEditor()
        }
        delete.isEnabled = Library.shared.yourSpaces.count > 1
        onDoubleClick = { [weak self] in
            // The first click may have opened it: asked for again, it would close.
            guard let self, SpaceEditorPanel.current?.spaceID != self.spaceID else { return }
            self.openEditor()
        }
        // The row opens the same editor the sidebar uses.
        onRightClick = { [weak self] _ in
            // A finger held on it: a right-click has closed the editor by now.
            if let self, let editor = SpaceEditorPanel.current, editor.window === self.window { editor.close() }
            return self?.actionsMenu()
        }
        delete.onClick = { [weak self] _ in
            guard let self, let host = self.host else { return }
            SpaceSettingsRow.confirmDelete(self.spaceID, in: host)
        }
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func tile(for space: SpaceInfo) -> NSImage { tile(name: space.name, swatch: space.swatch, icon: space.icon, side: tileSide) }

    /// A color as a tile with a name's first letter, or an icon: a space's. A row's picture by
    /// default; a list's tile at `SettingsItemRow.tileSide`.
    static func tile(name: String, swatch: NSColor, icon: String?, side: CGFloat = Tokens.Metric.favicon) -> NSImage {
        let large = side > Tokens.Metric.favicon
        let letter = name.trimmingCharacters(in: .whitespaces).first.map { String($0).uppercased(with: Words.locale) } ?? ""
        return NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            // A list's tile is Site Search's: the corners of a box's hover, less nothing, so the two lists match.
            let radius = large ? FoldStyle.hoverRadius : Tokens.Radius.control
            let shape = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
            let base = swatch.usingColorSpace(.sRGB) ?? swatch
            NSGradient(starting: base.highlight(withLevel: 0.12) ?? base, ending: base)?.draw(in: shape, angle: -90)
            // A fine edge, so a white or pale space still shows its tile.
            Tokens.Color.keyCapEdge.setStroke()
            let half = Tokens.Metric.hairline / 4
            let edge = NSBezierPath(roundedRect: rect.insetBy(dx: half, dy: half), xRadius: radius - half, yRadius: radius - half)
            edge.lineWidth = Tokens.Metric.hairline / 2
            edge.stroke()
            // White on a color, dark on a pale one.
            let ink = Tokens.Color.ink(on: base)
            // Its icon if it has one, white on the color like the letter; an emoji in its own colors.
            if let icon {
                let image = IconChoice.image(icon, size: large ? Tokens.Symbol.row : Tokens.Symbol.inline)
                let size = image.size
                let spot = NSRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height)
                if IconChoice.isSymbol(icon), let tinted = image.copy() as? NSImage {
                    tinted.lockFocus()
                    ink.set()
                    NSRect(origin: .zero, size: size).fill(using: .sourceAtop)
                    tinted.unlockFocus()
                    tinted.draw(in: spot)
                } else {
                    image.draw(in: spot)
                }
                return true
            }
            let font = large ? Tokens.Font.row(.semibold) : Tokens.Font.small(.bold)
            let text = NSAttributedString(string: letter, attributes: [.font: font, .foregroundColor: ink])
            let size = text.size()
            // A list's letter is centered by its capitals, as every label is; a row's small one as it always was.
            let y = large ? (side - font.capHeight) / 2 + font.descender : (side - size.height) / 2
            text.draw(at: NSPoint(x: (side - size.width) / 2, y: y))
            return true
        }
    }

    /// What's in it now: tabs open and close in any window.
    func refreshSummary() {
        if let space = Library.shared.space(spaceID) { detail.stringValue = Self.summary(of: space) }
    }

    /// What's in it, said plainly.
    private static func summary(of space: SpaceInfo) -> String {
        let pinned = space.bookmarks.count
        // In every window but a private one; tabs that windows share count once.
        let windows = WindowManager.shared.controllers.map(\.tabManager).filter { !$0.isPrivate }
        let open = Set(windows.flatMap { $0.tabs(in: space.id).map(\.id) }).count
        let pinnedTabs = String(localized: "\(pinned) pinned tabs", comment: "Under a space's name in Settings › Spaces.")
        let openTabs = String(localized: "\(open) open tabs", comment: "Under a space's name in Settings › Spaces.")
        let holds: String
        switch (pinned, open) {
        case (0, 0): holds = String(localized: "Empty", comment: "Under a space's name in Settings › Spaces: it has no tabs.")
        case (_, 0): holds = pinnedTabs
        case (0, _): holds = openTabs
        default: holds = String(localized: "\(pinnedTabs) and \(openTabs)",
                                comment: "Under a space's name in Settings › Spaces: its pinned tabs, then its open tabs, like “3 pinned tabs and 2 open tabs”.")
        }
        // Which profile it's on, once there's more than one to be on.
        guard Library.shared.hasManyProfiles, let profile = Library.shared.directory.profile(Library.shared.profileID(ofSpace: space.id)) else { return holds }
        return String(localized: "\(holds), in \(profile.displayName)", comment: "Under a space's name in Settings › Spaces, with more than one profile: what the space holds, then the profile it's on, like “3 open tabs, in Work”.")
    }

    private func actionsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(SidebarMenus.Item(String(localized: "Edit Space…", comment: "Item in the menu of a space's row in Settings › Spaces.")) { [weak self] in
            self?.openEditor()
        })
        menu.addItem(SidebarMenus.useDefaultColorsItem(for: spaceID) { BrowserWindowController.changeLibrary($0, $1) })
        if Library.shared.yourSpaces.count > 1 {
            menu.addItem(SidebarMenus.Item(String(localized: "Delete Space…", comment: "Item in the menu of a space's row in Settings › Spaces.")) { [weak self] in
                guard let self, let host = self.host else { return }
                SpaceSettingsRow.confirmDelete(self.spaceID, in: host)
            })
        }
        return menu
    }

    override func resetCursorRects() { if isLifted { addCursorRect(bounds, cursor: .closedHand) } }

    override func stateDidChange(animated: Bool) {
        // Delete as on every row with one (`RowDelete`), never while the row is carried.
        super.stateDidChange(animated: animated)
        // At rest a space reads like every other row in Settings: no fill of its own. Carried, it's a card above
        // the others, solid at once so nothing shows through it.
        layer?.backgroundColor = isLifted ? cgColor(Tokens.Color.surfaceGroup) : nil
        layer?.shadowColor = cgColor(Tokens.Color.panelShadow)
        layer?.shadowOpacity = isLifted ? 1 : 0
        layer?.shadowRadius = Tokens.Shadow.panelRadius / 2
        layer?.shadowOffset = Tokens.Shadow.panelOffset(flipped: isFlipped)
        layer?.borderWidth = isLifted ? Tokens.Metric.hairline : 0
        layer?.borderColor = cgColor(Tokens.Color.surfaceGroupEdge)
        window?.invalidateCursorRects(for: self)
    }

    /// Settings, in the page it's on: what floats over a row (the editor, a confirmation) stays in that page.
    private var host: NSView? {
        sequence(first: superview, next: { $0?.superview }).compactMap { $0 as? SettingsView }.first ?? window?.contentView
    }

    func openEditor() {
        guard let host else { return }
        if let open = SpaceEditorPanel.current {
            let same = open.spaceID == spaceID
            open.close()
            if same { return }
        }
        let editor = SpaceEditorPanel(spaceID: spaceID, controller: nil)
        SpaceEditorPanel.current = editor
        editor.show(in: host, below: tile)
    }

    static func confirmDelete(_ id: UUID, in host: NSView) {
        guard let space = Library.shared.space(id), Library.shared.yourSpaces.count > 1 else { return }
        // The sidebar deletes right away, ⌘Z being right there. Here Undo is in a browser window, or with none open
        // nowhere at all, so it asks first and says which.
        let undoable = BrowserWindowController.undoTarget != nil
        ConfirmSheet.show(in: host, title: String(localized: "Delete “\(space.name)”?", comment: "Title of the sheet that deletes a space from Settings; the space's name."),
                          message: undoable
                              ? String(localized: "Its tabs and pinned tabs close. You can bring them back with Undo in a browser window.",
                                       comment: "Message of the sheet that deletes a space from Settings.")
                              : String(localized: "Its tabs and pinned tabs close. This can’t be undone.", comment: "Message of the sheet that deletes a space from Settings."),
                          confirmTitle: String(localized: "Delete Space", comment: "Button of the sheet that deletes a space from Settings."),
                          destructive: true) { confirmed in
            guard confirmed else { return }
            if let controller = BrowserWindowController.undoTarget { controller.removeSpaceWithUndo(id) } else { Library.shared.removeSpace(id) }
        }
    }
}

// MARK: - The page

/// The parts of Settings, each a pane of its own, picked from the column of sections at the left. The raw value is
/// its name in the page's address (zigzag://settings/privacy), which a tab keeps with the session: a pane can be
/// added anywhere in the column, but a name never changes.
enum SettingsPane: String, CaseIterable {
    case general, downloads, appearance, sidebar, tabs, spaces, profiles, search, mini, translation, passwords, privacy
    case websiteData = "website-data"
    case extensions, network, shortcuts, automation, developer

    var title: String {
        switch self {
        case .general: String(localized: "General", comment: "A section of Settings.")
        case .downloads: String(localized: "Downloads", comment: "A section of Settings: where files go, and rules that hand downloads and links to other apps.")
        case .appearance: String(localized: "Appearance", comment: "A section of Settings: how the window and websites look.")
        case .sidebar: String(localized: "Sidebar", comment: "A section of Settings: how the sidebar looks and behaves.")
        case .tabs: String(localized: "Tabs", comment: "A section of Settings.")
        case .spaces: String(localized: "Spaces", comment: "A section of Settings.")
        case .profiles: String(localized: "Profiles", comment: "A section of Settings: profiles, each with its own extensions and sign-ins.")
        case .search: String(localized: "Search", comment: "A section of Settings: the search engine and suggestions.")
        case .mini: MiniWindowController.name
        case .passwords: String(localized: "Passwords", comment: "A section of Settings.")
        case .privacy: String(localized: "Privacy", comment: "A section of Settings.")
        case .translation: String(localized: "Translation", comment: "A section of Settings: translating web pages.")
        case .extensions: String(localized: "Extensions", comment: "A section of Settings.")
        case .network: String(localized: "Network", comment: "A section of Settings: the proxy a profile's pages go through.")
        case .websiteData: String(localized: "Website Data", comment: "A section of Settings, there with more than one profile: what websites keep on this Mac in the profile chosen, and clearing it.")
        case .shortcuts: String(localized: "Shortcuts", comment: "A section of Settings: keyboard shortcuts.")
        case .automation: String(localized: "Automation", comment: "A section of Settings: AI apps over MCP, and what scripts and Shortcuts may do in Zigzag.")
        case .developer: String(localized: "Developer", comment: "A section of Settings: tools for people who build websites, and the sites they build.")
        }
    }

    /// More words "Find a setting" knows the whole section by.
    var keywords: String {
        switch self {
        // Its settings were in Appearance: still found by its name.
        case .sidebar: SettingsPane.appearance.title
        case .downloads: String(localized: "aria2 motrix torrent rtorrent yt-dlp mpv iina rule handoff script download", comment: "Words that find Settings › Downloads with Find a setting, separated by spaces. Add your language's words for them. Not shown.")
        case .automation: String(localized: "mcp ai agent automation api", comment: "Words that find Settings › Automation with Find a setting, separated by spaces. Add your language's words for them. Not shown.")
        case .developer: String(localized: "devtools web development localhost", comment: "Words that find Settings › Developer with Find a setting, separated by spaces. Add your language's words for them. Not shown.")
        case .network: String(localized: "proxy socks http https vpn bypass direct", comment: "Words that find Settings › Network with Find a setting, separated by spaces. Add your language's words for them. Not shown.")
        default: ""
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .downloads: "arrow.down.circle"
        case .appearance: "paintbrush"
        case .sidebar: "sidebar.left"
        case .tabs: "square.on.square"
        case .spaces: "square.stack"
        case .profiles: "person"
        case .search: "magnifyingglass"
        case .mini: "macwindow"
        case .passwords: "key"
        case .privacy: "hand.raised"
        case .translation: "translate"
        case .extensions: "puzzlepiece.extension"
        case .network: "network"
        case .websiteData: "internaldrive"
        case .shortcuts: "command"
        case .automation: "point.3.connected.trianglepath.dotted"
        case .developer: DeveloperTool.modeSymbol
        }
    }

    /// Its name in the page's address: zigzag://settings/privacy.
    var path: String { rawValue }

    /// The group a section is in, in the column: a gap and a heading between each, in the order they show.
    enum Group: CaseIterable {
        case browser, tools, privacy, advanced

        /// The heading over the group, in the column with names beside the symbols.
        var title: String {
            switch self {
            case .browser: String(localized: "Browser", comment: "A heading in the column of Settings, over General, Appearance, Sidebar, Tabs, Spaces and Profiles.")
            case .tools: String(localized: "Tools", comment: "A heading in the column of Settings, over Search, Zigzag Mini and Translation.")
            case .privacy: String(localized: "Privacy & Security", comment: "A heading in the column of Settings, over Passwords and Privacy.")
            case .advanced: String(localized: "Advanced", comment: "A heading in the column of Settings, over Extensions, Shortcuts, Automation and Developer.")
            }
        }
    }

    /// Where a section is once there's more than one profile: among the others as ever, under the profile's heading,
    /// or only there, because with one profile it's part of another section (Website Data is in Privacy).
    enum Placement { case shared, profile, profileOnly }

    /// Where the section sits in the column: its group, and what a second profile does with it. A switch over every
    /// case, so a section the enum gains doesn't compile until it says where it goes.
    var place: (group: Group, placement: Placement) {
        switch self {
        case .general, .downloads, .appearance, .sidebar, .tabs, .spaces, .profiles: (.browser, .shared)
        case .search, .mini, .translation: (.tools, .shared)
        case .passwords, .privacy: (.privacy, .shared)
        case .extensions, .network: (.advanced, .profile)
        // What websites keep is part of Privacy until there's a second profile, a section of its own then.
        case .websiteData: (.privacy, .profileOnly)
        case .shortcuts, .automation, .developer: (.advanced, .shared)
        }
    }

    /// The sections that show one profile's things. With a single profile there's nothing to tell apart: Extensions
    /// sits among the others and what Website Data holds stays in Privacy, as before there were profiles.
    /// Extensions first, as it's in the column with one profile too; then Website Data, there only with more.
    static let perProfile: [SettingsPane] = allCases.filter { $0.place.placement == .profile } + allCases.filter { $0.place.placement == .profileOnly }

    /// The column's sections in groups, a small gap between each, as System Settings has them: the browser itself,
    /// finding and reading, what's kept safe, and adding to Zigzag. With more than one profile, the sections about
    /// the profile chosen there follow under their own heading. Each section's place says its group, and the enum's
    /// order says where it is in it, so every section is in the column without a list to keep beside the enum.
    static func columnGroups(manyProfiles: Bool) -> (shared: [[SettingsPane]], profile: [SettingsPane]) {
        let groups = Group.allCases.map { group in
            allCases.filter { pane in
                guard pane.place.group == group else { return false }
                switch pane.place.placement {
                case .shared: return true
                case .profile: return !manyProfiles
                case .profileOnly: return false
                }
            }
        }.filter { !$0.isEmpty }
        guard manyProfiles else { return (groups, []) }
        return (groups, perProfile)
    }

    /// The column's sections: the ones every profile shares, then, with more than one profile, the ones about
    /// the profile chosen there.
    static func column(manyProfiles: Bool) -> (shared: [SettingsPane], profile: [SettingsPane]) {
        let groups = columnGroups(manyProfiles: manyProfiles)
        return (groups.shared.flatMap { $0 }, groups.profile)
    }

    /// The sections that start a group after the first, so the column leaves a gap before each.
    static func groupStarts(manyProfiles: Bool) -> Set<SettingsPane> {
        Set(columnGroups(manyProfiles: manyProfiles).shared.dropFirst().compactMap(\.first))
    }

    /// The headings in the column, and the section each starts: the first of each group, one with a heading.
    static func headings(manyProfiles: Bool) -> [(pane: SettingsPane, title: String)] {
        columnGroups(manyProfiles: manyProfiles).shared.compactMap { group in
            group.first.map { ($0, $0.place.group.title) }
        }
    }

    /// The section that's shown when this one is asked for: Website Data is part of Privacy until there's a
    /// second profile, so an address kept from when there was one still opens.
    func shown(manyProfiles: Bool) -> SettingsPane { self == .websiteData && !manyProfiles ? .privacy : self }

    /// Where the groups that clear and list what websites keep are.
    static func websiteData(manyProfiles: Bool) -> SettingsPane { manyProfiles ? .websiteData : .privacy }
}

/// One section in the column: a list item, as every list of places in Zigzag draws them.
private final class SectionItem: ListItem {
    let pane: SettingsPane

    init(_ pane: SettingsPane) {
        self.pane = pane
        super.init(title: pane.title, symbol: pane.symbol)
        setAccessibilityRole(.radioButton)
    }

    required init?(coder: NSCoder) { fatalError() }
}
/// Settings, as a page in a tab (zigzag://settings): the sections in a column at the left, the chosen one filling the
/// rest of the page, built from Zigzag's own controls and laid out as every Zigzag page is (`Tokens.Page`): the
/// wordmark and title at the top left, the search at the top right. It takes whatever width the page has, a whole
/// window or half of a split, and the column folds down to symbols when that gets narrow.
final class SettingsView: NSView, NSTextFieldDelegate {
    private var items: [SectionItem] = []
    /// With more than one profile: over the sections that are about one profile, with the menu that chooses it.
    private let profileHeading = Label.groupHeading(String(localized: "For This Profile", comment: "A heading in the column of Settings, with more than one profile, over the menu that chooses a profile and the sections that show that profile's things."))
    /// Whether the column was built for more than one profile.
    private var columnHasProfiles = false
    /// The sections that start a group in the column, with a gap before each.
    private var groupStarts: Set<SettingsPane> = []
    /// Over each group, in the column with names: what its sections are about.
    private var groupHeadings: [SettingsPane: Label] = [:]
    private let column = FlippedView()
    /// Scrolls the column when a short window can't fit every section in it.
    private let columnScroll = OverlayScrollView()
    /// The column's tint, behind the sections. Its own view, placed by the page's layout: on the sections' document
    /// it was only as large as that, and the document doesn't follow the page while it changes size.
    private let columnWash = ColorView()
    /// The chosen section's fill, gliding to the one you pick.
    private let sectionSelection = SelectionGlide()
    /// The wordmark and "Settings" at the top of the column, where History has its own.
    private let columnTitle = PageTitleView(String(localized: "Settings", comment: "Title of the Settings page, also its tab's name."))
    /// Over the chosen section: its name, and the search at the right, as History's header has them.
    private let header = PageHeader()
    private let paneTitle = PageTitleView("")
    private let columnEdge = ColorView(color: Tokens.Color.separator)
    private let scroll = OverlayScrollView()
    private let documentView = FlippedView()
    private(set) var pane = SettingsPane.general
    /// Finds a setting in any section, at the top right of the page.
    private let settingSearch = FilledField.search(String(localized: "Find a setting", comment: "Placeholder of the search field at the top of Settings."))
    /// You picked another section: the tab's address follows, so the tab comes back to it.
    var onPaneChange: ((SettingsPane) -> Void)?

    private let versionGroup = FormGroup()
    private let generalGroup = FormGroup()
    /// Sync, Import and Export, under their own heading in General.
    private let yourDataGroup = FormGroup()
    /// Settings › Downloads: the folder and handoff rules.
    private lazy var downloadPlaceGroup = FormGroup()
    /// Per-extension destinations under Save downloads to. They never cancel a download, so they're kept apart from
    /// handoff rules.
    private lazy var downloadTypesGroup = FormGroup()
    private lazy var addFileTypeButton = PillButton(title: String(localized: "Add File Type…", comment: "Button beside the file types in Settings › Downloads: opens the sheet that makes a per-extension destination."))
    private lazy var downloadPlaceRules = DropdownButton()
    private lazy var downloadRulesGroup = FormGroup()
    private lazy var downloadTestGroup = FormGroup()
    private lazy var downloadRuleTest: FilledField = {
        let field = FilledField(placeholder: String(localized: "https://example.com/file.zip", comment: "Placeholder of the test address in Settings › Downloads: an address to see which rule takes it."))
        // Rows size controls by fitting size: a fixed width that fits an address.
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: Tokens.Page.searchWidth).isActive = true
        field.heightAnchor.constraint(equalToConstant: Tokens.Page.controlHeight).isActive = true
        return field
    }()
    private var downloadRuleTestRow: FormRow?
    private lazy var addDownloadRuleButton = PillButton(title: String(localized: "Add Rule…", comment: "Button beside the download rules in Settings › Downloads: opens the menu of actions and presets a new rule can start from."))
    private var downloadRulesToken: SignalToken?
    /// Sites installed as apps, each with Remove, and the switch for clicked links to open in them.
    private let webAppsGroup = FormGroup()
    private var webAppsToken: SignalToken?
    /// The global switch for clicked links that open in a site's installed app.
    private let installedAppLinksToggle = Toggle()
    private var installedAppLinksRow: FormRow?
    /// Settings › Automation: AI apps, connecting one, and scripts.
    private lazy var aiGroup = FormGroup()
    private lazy var connectGroup = FormGroup()
    private lazy var scriptsGroup = FormGroup()
    /// Settings › Developer (#141): the switch, and the sites you develop on.
    private lazy var developerToolsGroup = FormGroup()
    private lazy var developmentSitesGroup = FormGroup()
    /// The sizes the developer tools offer for a page.
    private lazy var pageSizesGroup = FormGroup()
    private lazy var addSizeButton = PillButton(title: String(localized: "Add Size…", comment: "Button beside Page Sizes in Settings › Developer: opens the sheet that adds a size to the list."))
    private lazy var developerToolsToggle = Toggle()
    private lazy var developerBarToggle = Toggle()
    private lazy var developerTrustToggle = Toggle()
    private lazy var localServersGroup = FormGroup()
    /// Local servers whose certificate you chose to trust for good, each with its ×.
    private lazy var trustedCertificatesGroup = FormGroup()
    private lazy var trustedCertificatesAddSite = PillButton(title: String(localized: "Add Server…", comment: "Button beside Trusted Certificates in Settings › Developer: opens the sheet that opens a local server so its certificate can be trusted."))
    private lazy var addSiteButton = PillButton(title: String(localized: "Add Site…", comment: "Button beside Sites in Developer Mode in Settings › Developer: opens the sheet that turns Developer Mode on for a site."))
    private var developerToken: SignalToken?
    private var trustedCertificatesToken: SignalToken?
    /// Kept cookies' sites, changed in Site Controls or here (#334).
    private var keptCookiesToken: SignalToken?
    /// Per-site third-party cookie choices, changed in Site Controls or here (#801).
    private var crossSiteCookiesToken: SignalToken?
    private var sitePermissionsToken: SignalToken?
    /// Clear Cookies…, Add Site… and the quit switch, for the debug bridge.
    private weak var clearCookiesButton: PillButton?
    private weak var addKeptButton: PillButton?
    private weak var clearOnQuitToggle: Toggle?
    /// Settings › Developer › Feature Flags (#173): WebKit's flags, a group for each status, made the first time the
    /// group shows. There only while Developer Mode is on and WebKit lists them.
    private var flagBoxes: [FeatureFlags.Status: FoldBox] = [:]
    /// The boxes of the statuses always listed, and of those under More Flags.
    private lazy var flagsGroup = FormGroup()
    private lazy var flagsMoreGroup = FormGroup()
    /// Each flag's row, switch and Reset, by key, to follow a change made anywhere.
    private var flagControls: [String: (flag: FeatureFlags.Flag, row: FormRow, toggle: Toggle, changed: PillButton)] = [:]
    private lazy var flagSearch: FilledField = {
        let field = FilledField.search(String(localized: "Find a flag", comment: "Placeholder of the search field beside Feature Flags in Settings › Developer: finds a WebKit feature flag by its name or key."))
        field.isOutlined = true
        field.isPill = true
        field.field.delegate = self
        return field
    }()
    private lazy var flagsReset = PillButton(title: String(localized: "Reset to Defaults", comment: "Button beside Feature Flags in Settings › Developer: every WebKit feature flag you changed goes back to WebKit's default. Also the button of the sheet that asks first."))
    private lazy var flagsReload = PillButton(title: String(localized: "Reload All Tabs", comment: "Button in Settings › Developer › Feature Flags: reloads every open web page, so changed flags take effect."))
    /// Mature, unstable and internal flags, folded. The fold names its contents, like Effects in the space editor; Show
    /// All is for long lists (Privacy's sites).
    private lazy var flagsMore = DisclosureRow(title: String(localized: "featureflags.more", defaultValue: "More Flags",
                                                        comment: "A folding heading under the feature flags in Settings › Developer: shows WebKit's mature, unstable and internal flags too."))
    private var flagsShowAll = false
    private var flagsToken: SignalToken?
    private var shortcutsToken: SignalToken?
    private var extensionShortcutsTokens: [SignalToken] = []
    private var translationToken: SignalToken?
    private var sitePanelToken: SignalToken?
    /// Tabs in four parts: where tabs open, moving between them, tabs in the background, and video.
    private lazy var tabsGroup = FormGroup()
    private lazy var movingGroup = FormGroup()
    private lazy var backgroundTabsGroup = FormGroup()
    private lazy var videoGroup = FormGroup()
    private lazy var searchGroup = FormGroup()
    /// Which local sources the command bar searches.
    private lazy var searchIncludesGroup = FormGroup()
    private var sourceToggles: [CommandBarSource: Toggle] = [:]
    /// The sites Tab searches from the address bar: yours, then Zigzag's own (#583).
    private lazy var siteSearchGroup = FormGroup()
    private lazy var learnedSiteGroup = FormGroup()
    private lazy var builtInSiteGroup = FormGroup()
    private lazy var addSiteSearchButton = PillButton(title: String(localized: "Add Site…", comment: "Button beside Site Search in Settings › Search: opens the sheet that adds a site to search with Tab."))
    private var siteSearchToken: SignalToken?
    private lazy var blockingGroup = FormGroup()
    private lazy var spacesGroup = FormGroup()
    /// Whether new spaces get their own profile (#291).
    private lazy var newSpacesGroup = FormGroup()
    private lazy var ownProfileToggle = Toggle()
    /// Sites that always open in a space (#286).
    private lazy var routesGroup = FormGroup()
    private lazy var routeHint = FormRow(title: "", detail: String(localized: "The first enabled match chooses the space. Drag to reorder.", comment: "Byline under Sites in Spaces."),
                                    control: SiteRouteSheet.matchHelpButton())
    private var routeRows: [(id: UUID, row: SiteRouteRow)] = []
    private lazy var profilesGroup = FormGroup()
    /// Settings › Network: the proxy of the profile shown (#996).
    private lazy var proxyRows = ProxySettingsRows()
    /// Appearance in three parts: the window and pages' frame, the sidebar, and how websites look.
    private lazy var windowLookGroup = FormGroup()
    private lazy var addressLookGroup = FormGroup()
    private lazy var websitesLookGroup = FormGroup()
    private lazy var sidebarLookGroup = FormGroup()
    private lazy var sidebarListGroup = FormGroup()
    private lazy var sidebarEdgeGroup = FormGroup()
    private lazy var miniGroup = FormGroup()
    /// Zigzag Mini's shortcut, as the menu has it now.
    private lazy var miniKeys = KeyCaps()
    private lazy var passwordsGroup = FormGroup()
    /// With more than one profile, what fills forms and isn't a profile's has a group of its own.
    private lazy var cardGroup = FormGroup()
    private lazy var passwordsWindowGroup = FormGroup()
    /// What the Passkeys row last showed: changed in System Settings meanwhile, it's read again (`refresh`).
    private var shownPasskeyAccess: PasskeyAccess?
    private lazy var privacyGroup = FormGroup()
    private lazy var sitesGroup = FormGroup()
    /// The one master switch for a page reaching an app on this Mac, above the sites' own answers.
    private lazy var localReceiversGroup = FormGroup()
    /// Each site keeping cookies, storage or a cache on this Mac, to remove one at a time (#207): one list, with
    /// rows only for what's in view, and its search and Remove All by its heading.
    private lazy var siteDataGroup = FormGroup()
    private lazy var siteDataList = SiteDataList()
    private lazy var siteDataToolbar = SiteDataToolbar()
    /// Each profile's list as read while Settings is open, so showing it again is instant.
    private var siteDataModels: [UUID: SiteDataModel] = [:]
    /// While the page is laid out: a list that changes height then is measured by that layout already.
    private var isLayingOutDocument = false
    /// Whether sizes were in when the toolbar was last set: Sort shows once they are.
    private var siteDataHadSizes = false
    /// Every site with a choice made for it, not only the first 30.
    private var sitesShowAll = false
    /// Sites whose zapped elements are all listed, not just the newest few.
    private var zapsShowAll: Set<String> = []
    /// Which boxes are open or folded, by key, while Settings stays open (#368).
    private var folds: [String: Bool] = [:]
    /// Site Permissions' and Installed's own searches, there once their lists are long.
    private lazy var sitesSearch: FilledField = {
        let field = FoldStyle.searchField(String(localized: "sites.find", defaultValue: "Find a site",
                                                 comment: "Placeholder of the search beside Site Permissions in Settings › Privacy, there when many sites are listed: finds a site by its name or a choice made for it."))
        field.field.delegate = self
        return field
    }()
    private lazy var extensionsSearch: FilledField = {
        let field = FoldStyle.searchField(String(localized: "Find an extension",
                                                 comment: "Placeholder of the search beside Installed in Settings › Extensions, there when many extensions are installed: finds one by its name or a setting."))
        field.field.delegate = self
        return field
    }()
    private lazy var sitesTools = HeadingTools()
    private lazy var extensionsTools = HeadingTools()
    /// How many sites have boxes, shown or not, and how many extensions are installed.
    private var sitesListed = 0
    /// The list has every site, not only the first 30.
    private var sitesListedAll = false
    private var extensionCount = 0
    /// Permissions changed here while Settings is open ("origin|permission"): set back to Ask, a row stays, so the
    /// choice you just made doesn't vanish under the pointer.
    private var permissionsChangedHere: Set<String> = []
    /// Reset All beside the Sites heading, there only when something was chosen for a site.
    private var sitesReset: PillButton?
    private var alwaysReset: PillButton?
    private var neverReset: PillButton?
    private lazy var translationGroup = FormGroup()
    private lazy var alwaysGroup = FormGroup()
    private lazy var neverGroup = FormGroup()
    private lazy var extensionsGroup = FormGroup()
    /// Extensions that come inside apps on this Mac (#194), each with Install. Looked for when the page opens.
    private lazy var appExtensionsGroup = FormGroup()
    private var appExtensionsFound: [AppBundledExtensions.Found] = []
    private var appExtensionsTask: Task<Void, Never>?
    private var appExtensionsListing = GroupListing<[String]>()
    /// Extensions another profile has and this one doesn't, each with a way to add it here.
    private lazy var otherProfilesGroup = FormGroup()
    /// What's on disk from a profile that's in no list, to bring back or delete. Only there when there's any.
    private lazy var unlistedGroup = FormGroup()
    private var otherProfilesTask: Task<Void, Never>?
    /// Which profile's missing extensions "In Other Profiles" lists, and which they are.
    private struct OtherProfilesKey: Equatable { let profile: UUID; let ids: [String] }
    private var otherProfilesListing = GroupListing<OtherProfilesKey>()
    /// The IDs "Not Listed" shows data for.
    private var unlistedListing = GroupListing<[UUID]>()
    /// Reloads that are being gathered into one layout (`layingOutOnce`), and whether any of them asked for it.
    private var heldLayouts = 0
    private var layoutIsWanted = false
    /// Settings › Shortcuts: a box for each menu.
    private lazy var shortcutsGroup = FormGroup()
    /// Extensions' commands, under the menus' shortcuts.
    private lazy var extensionShortcutsGroup = FormGroup()
    /// What the extensions' list showed last, so it's built again only when it changes.
    private var listedExtensionCommands: [String] = []
    private var listedShortcuts: [String] = []

    private lazy var engine = DropdownButton()
    /// The engines extensions give, listed after Zigzag's own, in the order the menu shows them.
    private var engineProviders: [ExtensionSearchProvider] = []
    /// Your own search address, shown when the engine is Custom.
    private lazy var customSearch: FilledField = {
        let field = FilledField(placeholder: "https://example.com/search?q=%s")
        // Rows size their control by its fitting size: a fixed width, wide enough for a typical address.
        field.translatesAutoresizingMaskIntoConstraints = false
        field.widthAnchor.constraint(equalToConstant: 300).isActive = true
        field.heightAnchor.constraint(equalToConstant: Tokens.Page.controlHeight).isActive = true
        return field
    }()
    /// The address kept as the field last showed it.
    private var customSearchShown = ""
    /// The address last refused: its toast isn't shown again as the field is left.
    private var customSearchRefused: String?
    private lazy var customSearchRow = FormRow(title: String(localized: "Search address", comment: "A setting in Settings › Search, shown when the search engine is Custom."),
                                               detail: String(localized: "Put %s where the words you search for go.",
                                                              comment: "Explanation under “Search address” in Settings › Search. Keep %s as it is: it's what the address uses."),
                                               control: customSearch)
    private lazy var archiveAfter = DropdownButton()
    private lazy var sleepAfter = DropdownButton()
    private lazy var favoritesPerRow = DropdownButton()
    private lazy var pageZoom = DropdownButton()
    private lazy var sidebarSize = DropdownButton()
    private lazy var edgeSidebarToggle = Toggle()
    private lazy var edgeSidebarOnlyOnItsSpaceToggle = Toggle()
    private var edgeSidebarOnlyOnItsSpaceRow: FormRow?
    /// The size of your own beside Sidebar size, there while Custom is chosen (#361).
    private lazy var sidebarSizeStepper = ZoomStepper()
    private var sidebarSizeRow: FormRow?
    private lazy var darkPages = DropdownButton()
    private lazy var pureBlackToggle = Toggle()
    private lazy var pdfPictures = DropdownButton()
    private lazy var pureBlackRow: FormRow = {
        let row = FormRow(title: String(localized: "Pure black backgrounds", comment: "A setting in Settings › Appearance, under Dark pages and shown while it's on: darkened websites are black instead of dark gray."),
                          detail: String(localized: "Black, not dark gray.", comment: "Explanation under “Pure black backgrounds” in Settings › Appearance."),
                          control: pureBlackToggle)
        row.keywords = String(localized: "black pure true black oled amoled dark mode", comment: "Words that find the Pure black backgrounds setting with Find a setting in Settings. Not shown.")
        return row
    }()
    private lazy var newTabPlace = DropdownButton()
    private var newTabRow: FormRow!
    private var controlTabRow: FormRow?
    private var miniRow: FormRow?
    private lazy var controlTabOrder = DropdownButton()
    private lazy var pinOfferToggle = Toggle()
    private lazy var nestToggle = Toggle()
    private lazy var numberOpenTabsToggle = Toggle()
    private lazy var vimKeysToggle = Toggle()
    private lazy var shareTabsToggle = Toggle()
    private lazy var swipeToggle = Toggle()
    private lazy var pinchToggle = Toggle()
    private lazy var smoothWheelToggle = Toggle()
    private lazy var paneStripsToggle = Toggle()
    private lazy var miniToggle = Toggle()
    private lazy var autohideMiniChromeToggle = Toggle()
    private lazy var inPageMiniToggle = Toggle()
    private lazy var previewStyle = DropdownButton()
    private lazy var previewClick = DropdownButton()
    private var previewClickRow: FormRow?
    private lazy var energyToggle = Toggle()
    private let languagePicker = DropdownButton()
    private let launchChoice = DropdownButton()
    private lazy var automaticUpdatesToggle = Toggle()
    private lazy var betaUpdatesToggle = Toggle()
    private let defaultButton = PillButton(title: String(localized: "Set as Default", comment: "Button in Settings › General that makes Zigzag the default browser."))
    private let defaultStatus = StatusLabel(String(localized: "Zigzag is your default browser", comment: "In Settings › General, in place of Set as Default once it's done."))
    private lazy var blockingToggle = Toggle()
    private lazy var webRTCToggle = Toggle()
    private lazy var privatePinsToggle = Toggle()
    private lazy var javaScript = DropdownButton()
    private lazy var downloadsAskToggle = Toggle()
    private lazy var cookieBanners = DropdownButton()
    private lazy var pipToggle = Toggle()
    private lazy var leavePipToggle = Toggle()
    private lazy var fullScreenFill = DropdownButton()
    /// Floating or in the sidebar: the mini player's dock button, its row's and a drop choose the same (#711).
    private lazy var miniPlayerPlace = DropdownButton()
    private lazy var suggestionsToggle = Toggle()
    private lazy var sidebarAppearance = DropdownButton()
    private var sidebarAppearanceToken: SignalToken?
    private lazy var borderlessToggle = Toggle()
    private lazy var addressBarToggle = Toggle()
    private lazy var addressHideToggle = Toggle()
    private lazy var topBarSize = DropdownButton()
    private lazy var addressWidth = DropdownButton()
    private lazy var addressShows = DropdownButton()
    private lazy var addressStar = DropdownButton()
    private var addressBarRow: FormRow?
    private var addressHideRow: FormRow?
    private var addressWidthRow: FormRow?
    private var topBarSizeRow: FormRow?
    private var addressPlaceToken: NSObjectProtocol?
    private var topBarSizeToken: NSObjectProtocol?
    private lazy var sidebarSide = DropdownButton()
    /// When the sidebar is closed (#1028): Hide it or Fold it to icons, in this order.
    private lazy var sidebarClosed = DropdownButton()
    static let closedForms: [BrowserRootView.SidebarForm] = [.hidden, .folded]
    #if DEBUG
    var debugSidebarClosed: DropdownButton { sidebarClosed }
    #endif
    /// Sidebar position's choices, leading then trailing (#360), as the shared model's edges (#707).
    static let sidebarEdges: [SidebarEdge] = SidebarEdge.allCases
    /// The same choices as whether the sidebar is on the right, for callers that speak the old bool.
    static let sidebarSides = sidebarEdges.map(\.isTrailing)
    private lazy var doubleClickTabToggle = Toggle()
    private lazy var linkStatusToggle = Toggle()
    private lazy var shortFloatingToggle = Toggle()
    private lazy var bookmarksBarToggle = Toggle()
    private lazy var bookmarkIconsToggle = Toggle()
    private var bookmarkIconsRow: FormRow?
    #if DEBUG
    var debugEdgeSidebarToggle: Toggle { edgeSidebarToggle }
    var debugSpaceNamesToggle: Toggle { spaceNamesToggle }
    var debugEdgeSidebarOnlyOnItsSpaceToggle: Toggle { edgeSidebarOnlyOnItsSpaceToggle }
    var debugEdgeSidebarOnlyOnItsSpaceRow: FormRow? { edgeSidebarOnlyOnItsSpaceRow }
    var debugBookmarksBarSwitch: Toggle { bookmarksBarToggle }
    var debugTopBarSize: DropdownButton { topBarSize }
    var debugMiniPlayerPlace: DropdownButton { miniPlayerPlace }
    var debugSleepAfter: DropdownButton { sleepAfter }
    var debugMotionRow: (toggle: Toggle, note: String)? { motionRow.map { (motionToggle, $0.detailText) } }
    /// The widths of the menus in the pane's rows, in every group.
    var debugMenuWidths: [CGFloat] {
        func menus(_ view: NSView) -> [DropdownButton] { (view as? DropdownButton).map { [$0] } ?? view.subviews.flatMap(menus) }
        return groups(of: pane).flatMap { menus($0.group) }.filter { !$0.showsPictureOnly }.map(\.intrinsicContentSize.width)
    }
    var debugShortcutCopy: [String] { [controlTabRow?.detailText, newTabRow?.detailText, miniRow?.detailText].compactMap { $0 } }
    var debugControlTabOrder: DropdownButton { controlTabOrder }
    var debugNumberOpenTabsToggle: Toggle { numberOpenTabsToggle }
    var debugAddressBarToggle: Toggle { addressBarToggle }
    var debugAddressHideToggle: Toggle { addressHideToggle }
    var debugAddressBarRow: FormRow? { addressBarRow }
    var debugAddressHideRow: FormRow? { addressHideRow }
    var debugAddressWidthRow: FormRow? { addressWidthRow }
    var debugTopBarSizeRow: FormRow? { topBarSizeRow }
    var debugInstalledAppLinksToggle: Toggle { installedAppLinksToggle }
    var debugInstalledAppLinksRow: FormRow? { installedAppLinksRow }
    #endif
    private lazy var pinnedTilesToggle = Toggle()
    private var sideToken: NSObjectProtocol?
    private var closedToken: NSObjectProtocol?
    private var bookmarksBarToken: NSObjectProtocol?
    private var miniPlayerPlaceToken: NSObjectProtocol?
    private lazy var spaceNamesToggle = Toggle()
    private lazy var largeNamesToggle = Toggle()
    /// Kept to come and go with Space names.
    private var largeNamesRow: FormRow?
    private lazy var tabsLabelToggle = Toggle()
    private lazy var newTabRowToggle = Toggle()
    private lazy var emptySearchToggle = Toggle()
    private let quitToggle = Toggle()
    let syncRows = SyncSettingsRows()
    private lazy var scriptJavaScriptToggle = Toggle()
    private lazy var aiAppsToggle = Toggle()
    private var aiAppsToken: SignalToken?
    /// AI apps can use: all your tabs, only tabs you give them, or their own window in the background (#607).
    private lazy var aiUseMenu = DropdownButton()
    private var aiUseRow: FormRow?
    private var backgroundToken: SignalToken?
    private var aiUseToken: SignalToken?
    /// The sign-ins you gave AI apps in the background, each with Take Back; there only when there's one.
    private lazy var signInsGroup = FormGroup()
    private var signInsToken: SignalToken?
    /// The server's address and its key, there while AI apps may use Zigzag.
    private lazy var aiAddressRow: FormRow = {
        let copy = PillButton(title: String(localized: "Copy", comment: "Button that copies something to the clipboard."))
        copy.onClick = { [weak copy] _ in
            Self.copy(MCPService.address)
            copy?.flash(String(localized: "Copied", comment: "Shown on a Copy button for a moment after it copies."))
        }
        let row = FormRow(title: String(localized: "Server address", comment: "A row in Settings › Automation, shown while AI apps may use Zigzag: the MCP server's address, to give an app."),
                          detail: MCPService.address, control: copy)
        row.keywords = Self.aiAppsKeywords
        return row
    }()
    private lazy var aiKeyRow: FormRow = {
        let copy = PillButton(title: String(localized: "Copy Header", comment: "Button in Settings › Automation: copies the Authorization header, with the key, that an AI app sends."))
        copy.onClick = { [weak copy] _ in
            Self.copy(MCPService.authorizationHeader, concealed: true)
            copy?.flash(String(localized: "Copied", comment: "Shown on a Copy button for a moment after it copies."))
        }
        let reset = PillButton(title: String(localized: "Reset Key", comment: "Button in Settings › Automation: makes a new key for AI apps, which disconnects every app using the old one."))
        reset.onClick = { [weak reset] _ in
            MCPService.resetKey()
            reset?.flash(String(localized: "Key Reset", comment: "Shown on the Reset Key button for a moment after it makes a new key."))
        }
        let buttons = NSStackView(views: [copy, reset])
        buttons.spacing = Tokens.Space.x2
        let row = FormRow(title: String(localized: "Key", comment: "A row in Settings › Automation, shown while AI apps may use Zigzag: the secret key an app sends."),
                          detail: String(localized: "Apps send it in the Authorization header. A new key disconnects every app.",
                                         comment: "Explanation under “Key” in Settings › Automation."),
                          control: buttons)
        row.keywords = Self.aiAppsKeywords
        return row
    }()
    /// The setup most MCP apps take as JSON, with the address and key filled in.
    private lazy var aiSetupRow: FormRow = {
        let copy = PillButton(title: String(localized: "Copy Setup", comment: "Button in Settings › Automation › Connect an App: copies the JSON setup, with the address and key, that MCP apps take."))
        copy.onClick = { [weak copy] _ in
            Self.copy(MCPSetup.configuration(address: MCPService.address, token: MCPService.token), concealed: true)
            copy?.flash(String(localized: "Copied", comment: "Shown on a Copy button for a moment after it copies."))
        }
        let row = FormRow(title: String(localized: "Setup", comment: "A row in Settings › Automation › Connect an App: the JSON setup to paste into an AI app."),
                          detail: String(localized: "Paste it where the app adds MCP servers. Most apps take this form.",
                                         comment: "Explanation under “Setup” in Settings › Automation › Connect an App."),
                          control: copy)
        row.keywords = String(localized: "mcp ai agent automation model context protocol server json config", comment: "Words that find the Setup row in Settings › Automation › Connect an App with Find a setting in Settings. Not shown.")
        return row
    }()
    /// A short prompt for an app's chat, so the app connects itself.
    private lazy var aiPromptRow: FormRow = {
        let copy = PillButton(title: String(localized: "Copy Prompt", comment: "Button in Settings › Automation › Connect an App: copies a prompt to paste into an AI app's chat, so it connects to Zigzag."))
        copy.onClick = { [weak copy] _ in
            Self.copy(MCPSetup.prompt(address: MCPService.address, token: MCPService.token), concealed: true)
            copy?.flash(String(localized: "Copied", comment: "Shown on a Copy button for a moment after it copies."))
        }
        let row = FormRow(title: String(localized: "Prompt", comment: "A row in Settings › Automation › Connect an App: a prompt to paste into an AI app's chat."),
                          detail: String(localized: "Or paste this into the app’s chat, and it can set itself up.",
                                         comment: "Explanation under “Prompt” in Settings › Automation › Connect an App."),
                          control: copy)
        row.keywords = Self.aiAppsKeywords
        return row
    }()
    private lazy var motionToggle = Toggle()
    private var motionRow: FormRow?
    private lazy var dockIconToggle = Toggle()
    private var downloadPlaceToken: SignalToken?
    /// Zigzag, iCloud Passwords or a password manager extension for the shown profile (#248).
    private lazy var passwordFiller = DropdownButton()
    private var passwordChoices: [PasswordManagerChoice] = []
    private lazy var saveToggle = Toggle()
    private lazy var fillToggle = Toggle()
    private lazy var cardToggle = Toggle()
    private lazy var translateOffer = Toggle()
    private lazy var translateInto = DropdownButton()
    private var languages: [(id: String, name: String)] = []
    private lazy var addSpaceButton = PillButton(title: String(localized: "New Space", comment: "Button beside Your Spaces in Settings › Spaces."))
    private lazy var addRouteButton = PillButton(title: String(localized: "Add Rule…", comment: "Add a space routing rule in Settings."))
    private lazy var addProfileButton = PillButton(title: String(localized: "New Profile…", comment: "Button beside Your Profiles in Settings › Profiles: opens the sheet that makes a profile."))
    private lazy var getExtensionsButton = PillButton(title: String(localized: "Get Extensions", comment: "Button in Settings › Extensions: opens a menu of the Chrome Web Store, Firefox Add-ons and Apple's list of Safari extensions."))
    private lazy var loadUnpackedButton = PillButton(title: String(localized: "Install from File…", comment: "Button in Settings › Extensions: installs an extension from a folder, a Firefox package file (.xpi) or a Chrome one (.crx) on this Mac."))
    private lazy var checkUpdatesButton = PillButton(title: String(localized: "Check for Updates", comment: "Button in Settings › Extensions: checks every extension from the Chrome Web Store for a new version now."))
    private var spaceRows: [SpaceSettingsRow] = []
    /// The profiles' rows in order, the first profile's first.
    private var profileRows: [ProfileSettingsRow] = []
    /// Download rule boxes in order with their rule ids, for drag reordering.
    private var downloadRuleRows: [(id: UUID, row: FoldBox)] = []
    /// The rules as last listed, file types too, and each one's switch.
    private var listedDownloadRules: [DownloadRule] = []
    private var downloadRuleToggles: [UUID: Toggle] = [:]
    /// The profiles whose answers about the rules, and whose trusted certificates, are listed.
    private var downloadRulesProfile: UUID?
    private var certificatesProfile: UUID?
    private var token: SignalToken?
    private var extensionsToken: SignalToken?
    private var engineToken: SignalToken?

    private var keyToken: NSObjectProtocol?

    init(pane: SettingsPane = .general) {
        let timing = SettingsTiming.begin("init"); defer { timing.end() }
        self.pane = pane.shown(manyProfiles: Library.shared.hasManyProfiles)
        super.init(frame: NSRect(x: 0, y: 0, width: 960, height: 640))
        // Its own layer, so it paints the page's surface rather than showing whatever is under it.
        wantsLayer = true
        build()
        registerForDraggedTypes([.fileURL])
        if self.pane == .extensions { findAppExtensions() }
        token = Library.shared.changed.observe { [weak self] in
            guard let self, self.window != nil else { return }
            self.layingOutOnce {
                self.profilesChanged()
                self.reloadSpaces()
                self.reloadProfiles()
                self.reloadExtensions()
            }
        }
        // An extension's engine chosen from its toast, or gone with it, while Settings is open.
        engineToken = ExtensionSearchProvider.changed.observe { [weak self] in
            self?.refreshEngines()
            self?.refreshCustomSearch()
        }
        if #available(macOS 15.4, *) {
            extensionsToken = ExtensionCenter.changed.observe { [weak self] in
                guard let self, self.window != nil else { return }
                self.reloadExtensions()
                // An ad blocker turned on or off takes YouTube over from Zigzag, or hands it back.
                self.reloadBlocking()
                // A password manager added, disabled or removed changes the choice.
                self.reloadPasswords()
                if self.pane == .privacy || self.pane == .passwords || self.isSearching { self.layoutDocument() }
                // One turned on or off may give a search engine, or take yours with it.
                self.refreshEngines()
                self.refreshCustomSearch()
            }
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    isolated deinit {
        sideToken.map(NotificationCenter.default.removeObserver)
        addressPlaceToken.map(NotificationCenter.default.removeObserver)
        topBarSizeToken.map(NotificationCenter.default.removeObserver)
        closedToken.map(NotificationCenter.default.removeObserver)
        bookmarksBarToken.map(NotificationCenter.default.removeObserver)
        miniPlayerPlaceToken.map(NotificationCenter.default.removeObserver)
    }

    nonisolated override var isFlipped: Bool { true }
    /// Covering the page, it takes the keyboard from the web view underneath, so typing goes nowhere unexpected.
    override var acceptsFirstResponder: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = cgColor(Tokens.Color.surface)
        SettingsTiming.drew()
        // Drawn: what the sections asked for is read after this frame, not before it.
        if !sectionsToRead.isEmpty, !readIsQueued {
            readIsQueued = true
            DispatchQueue.main.async { [weak self] in self?.readWaitingSections() }
        }
        columnWash.color = Brand.Theme.for(self).wash
    }

    private var themeToken: SignalToken?
    /// The hue the controls here are painted in.
    private var paintedHue: Double?

    /// The space's color changed, perhaps: what keeps its paint takes the new accent.
    private func followTheme() {
        needsDisplay = true
        let theme = Brand.Theme.for(self)
        guard window != nil, theme.hue != paintedHue else { return }
        paintedHue = theme.hue
        sectionSelection.tint = theme.accent
        settingSearch.tint = theme.accent
        func repaint(_ view: NSView) {
            (view as? InteractiveView)?.stateDidChange(animated: false)
            (view as? StatusLabel)?.refreshColors()
            view.subviews.forEach(repaint)
        }
        repaint(self)
    }

    // MARK: Building

    private func build() {
        let timing = SettingsTiming.begin("build"); defer { timing.end() }
        // The column of sections, under the page's title.
        column.addSubview(columnTitle)
        column.addSubview(sectionSelection)
        buildColumn()
        // The column of sections takes a light tint of the window's space, so Settings belongs to it.
        addSubview(columnWash)
        columnScroll.drawsBackground = false
        // The column starts at the window's top, under the traffic lights, as it did before it scrolled.
        columnScroll.automaticallyAdjustsContentInsets = false
        columnScroll.useSlimScroller()
        columnScroll.verticalScrollElasticity = .allowed
        columnScroll.documentView = column
        addSubview(columnScroll)
        addSubview(columnEdge)
        themeToken = Brand.themeChanged.observe { [weak self] in self?.followTheme() }

        downloadPlaceToken = DownloadPlace.changed.observe { [weak self] in
            self?.refreshDownloadPlaceRules()
        }
        addProfileButton.onClick = { [weak self] _ in if let self { ProfileSheets.new(in: self) } }
        profilePicker.onSelect = { [weak self] index in self?.choseProfile(at: index) }
        refreshProfilePicker()

        // One search for everything, shortcuts included (by name or by keys).
        settingSearch.field.delegate = self
        header.leading = paneTitle
        header.trailing = [settingSearch]

        scroll.drawsBackground = false
        scroll.automaticallyAdjustsContentInsets = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.documentView = documentView
        scroll.useSlimScroller()
        addSubview(scroll)
        addSubview(header)
        // The header's hairline shows once the page has scrolled under it, as History's does.
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
        show(pane)
    }

    // MARK: Building a pane

    /// The panes whose rows are made. Each is made the first time it's shown or searched, so opening Settings on
    /// one pane makes no rows for the others (#536).
    private var builtPanes: Set<SettingsPane> = []

    /// Makes the panes not made yet. Privacy and Website Data are made together, as they're read together.
    private func buildIfNeeded(_ panes: [SettingsPane]) {
        let new = panes.map(Self.readKey).filter { !builtPanes.contains($0) }
        guard !new.isEmpty else { return }
        let timing = SettingsTiming.begin("buildPanes"); defer { timing.end() }
        for key in new where !builtPanes.contains(key) {
            builtPanes.insert(key)
            build(key)
            let shown = groups(of: key).map(\.group)
            shown.dropFirst().forEach { $0.sharesMenuWidth(with: shown[0]) }
        }
        // Made after Settings first showed: its switches show what changed since.
        if window != nil { refresh() }
    }

    private func build(_ key: SettingsPane) {
        switch key {
        case .general: buildGeneral()
        case .downloads: buildDownloads()
        case .appearance: buildAppearance()
        case .sidebar: buildSidebar()
        case .tabs: buildTabs()
        case .spaces: buildSpaces()
        case .profiles: break
        case .search: buildSearch()
        case .mini: buildMini()
        case .translation: buildTranslation()
        case .passwords: buildPasswords()
        case .privacy, .websiteData: buildPrivacy()
        case .extensions: buildExtensions()
        case .network: buildNetwork()
        case .shortcuts: buildShortcuts()
        case .automation: buildAutomation()
        case .developer: buildDeveloper()
        }
    }

    private func isBuilt(_ pane: SettingsPane) -> Bool { builtPanes.contains(Self.readKey(pane)) }

    private static var launchChoiceIndex: Int { LaunchChoice.allCases.firstIndex(of: LaunchChoice.choice) ?? 0 }

    /// General: the browser, its updates and the sites installed as apps.
    private func buildGeneral() {
        defaultButton.onClick = { [weak self] _ in self?.makeDefault() }
        let defaultControl = NSStackView(views: [defaultStatus, defaultButton])
        defaultControl.spacing = Tokens.Space.x2
        versionGroup.add(SettingsVersionRow.make())
        versionGroup.add(SettingsVersionRow.automatic(automaticUpdatesToggle))
        versionGroup.add(SettingsVersionRow.betas(betaUpdatesToggle))
        if let restore = SettingsVersionRow.restore() { versionGroup.add(restore) }
        let defaultRow = FormRow(title: String(localized: "Default browser", comment: "A setting in Settings › General."),
                                 control: defaultControl)
        defaultRow.keywords = String(localized: "default app links open launch", comment: "Words that find the Default browser setting with Find a setting in Settings. Not shown.")
        generalGroup.add(defaultRow)
        launchChoice.options = LaunchChoice.allCases.map { choice in
            switch choice {
            case .resume: DropdownButton.Option(title: String(localized: "Continue Where You Left Off", comment: "A choice for “On launch” in Settings › General: the last session's windows come back."))
            case .fresh: DropdownButton.Option(title: String(localized: "Open a New Window", comment: "A choice for “On launch” in Settings › General: one new window, the last session left for History › Reopen Last Session."))
            }
        }
        launchChoice.selectedIndex = Self.launchChoiceIndex
        launchChoice.onSelect = { index in LaunchChoice.choice = LaunchChoice.allCases[index] }
        let launchRow = FormRow(title: String(localized: "On launch", comment: "A setting in Settings › General: what a launch does with the last session."),
                                detail: String(localized: "Continue Where You Left Off brings back the windows and tabs you had. Open a New Window starts with one window and keeps the last session in History › Reopen Last Session.", comment: "Explanation under “On launch” in Settings › General."),
                                control: launchChoice)
        launchRow.keywords = String(localized: "startup launch on start restore session reopen windows fresh blank resume", comment: "Words that find the On launch setting with Find a setting in Settings. Not shown.")
        generalGroup.add(launchRow)
        // Only once Zigzag speaks more than one language: macOS lists an app under Language & Region only then.
        if Self.hasLanguages {
            // Each language named in itself, so anyone finds theirs whatever Zigzag is in now.
            languagePicker.options = AppLanguage.choices.map { DropdownButton.Option(title: $0.title) }
            languagePicker.selectedIndex = AppLanguage.choices.firstIndex { $0.code == AppLanguage.chosen } ?? 0
            languagePicker.onSelect = { [weak self] index in self?.chooseLanguage(AppLanguage.choices[index].code) }
            generalGroup.add(FormRow(title: String(localized: "Language", comment: "A setting in Settings › General."),
                                     control: languagePicker))
        }

        syncRows.onLayout = { [weak self] in
            guard let self, self.pane == .general || self.isSearching else { return }
            self.layoutDocument()
        }
        yourDataGroup.add(syncRows.row)
        yourDataGroup.add(syncRows.statusRow)
        yourDataGroup.add(syncRows.detailsRow)
        syncRows.choiceRows.forEach(yourDataGroup.add)

        let importButton = PillButton(title: String(localized: "Import…", comment: "Button in Settings › General that opens the Import window."))
        importButton.onClick = { _ in ImportWindowController.show() }
        yourDataGroup.add(FormRow(title: String(localized: "Import from another browser", comment: "A setting in Settings › General."),
                                 detail: String(localized: "Passwords, bookmarks and history. The other browser isn’t changed.", comment: "Explanation under “Import from another browser” in Settings › General."),
                                 control: importButton))
        let exportButton = PillButton(title: String(localized: "Export…", comment: "Button in Settings › General that opens the Export Your Data sheet."))
        exportButton.onClick = { [weak self] _ in
            guard let controller = (self?.window?.windowController as? BrowserWindowController) ?? WindowManager.shared.keyController else { return }
            DataExport.show(in: controller)
        }
        let exportRow = FormRow(title: String(localized: "Export your data", comment: "A setting in Settings › General."),
                                detail: String(localized: "Your spaces and pinned tabs as a bookmarks file for any browser, and a Zigzag backup.", comment: "Explanation under “Export your data” in Settings › General."),
                                control: exportButton)
        exportRow.keywords = String(localized: "export backup save bookmarks html restore move leave", comment: "Words that find the Export your data setting with Find a setting. Not shown.")
        yourDataGroup.add(exportRow)
        quitToggle.onChange = { on in AppDelegate.asksBeforeQuitting = on }
        let quitRow = FormRow(title: String(localized: "Ask before quitting", comment: "A setting in Settings › General."),
                              control: quitToggle)
        quitRow.keywords = String(localized: "quit quitting close command q ask confirm", comment: "Words that find the Ask before quitting setting with Find a setting in Settings. Not shown.")
        generalGroup.add(quitRow)
        reloadWebApps()
        webAppsToken = WebAppStore.shared.changed.observe { [weak self] in
            guard let self else { return }
            self.reloadWebApps()
            if self.pane == .general || self.isSearching { self.layoutDocument() }
        }
    }

    /// Downloads: the folder, file types and handoff rules.
    private func buildDownloads() {
        downloadPlaceRules.onSelect = { index in DownloadPlace.pick(index) }
        let rulesPlaceRow = FormRow(title: String(localized: "Save downloads to", comment: "A setting in Settings › Downloads."),
                                    detail: String(localized: "Or have Zigzag ask where, each time.", comment: "Explanation under “Save downloads to” in Settings › Downloads."),
                                    control: downloadPlaceRules)
        rulesPlaceRow.keywords = String(localized: "folder location downloads", comment: "Words that find the Save downloads to setting with Find a setting. Not shown.")
        downloadPlaceGroup.add(rulesPlaceRow)
        // Its menu opens as the press goes down, as a pop-up button's does.
        addDownloadRuleButton.clicksOnMouseDown = true
        addDownloadRuleButton.onClick = { [weak self] _ in self?.showDownloadRuleMenu() }
        addFileTypeButton.onClick = { [weak self] _ in
            guard let self else { return }
            DownloadRuleSheet.show(in: self, kind: .saveToFolder)
        }
        downloadRulesToken = DownloadRulesStore.shared.changed.observe { [weak self] in self?.downloadRulesChanged() }
        refreshDownloadPlaceRules()
        downloadRuleTest.field.delegate = self
        let testRow = FormRow(title: String(localized: "Test an address", comment: "A setting in Settings › Downloads: a field to type an address and see which rule takes it."),
                              control: downloadRuleTest)
        testRow.keywords = String(localized: "check preview rule test", comment: "Words that find the download rule test with Find a setting. Not shown.")
        downloadRuleTestRow = testRow
        downloadTestGroup.add(testRow)
        reloadDownloadRules()
    }

    /// Appearance.
    private func buildAppearance() {
        sidebarAppearance.options = SidebarAppearance.allCases.map { mode in
            switch mode {
            case .perSpace: DropdownButton.Option(title: String(localized: "Per Space", comment: "Sidebar appearance choice that keeps each space’s own shade."))
            case .system: DropdownButton.Option(title: String(localized: "System", comment: "Sidebar appearance follows the Mac."))
            case .light: DropdownButton.Option(title: String(localized: "Light", comment: "Light sidebar appearance."))
            case .dark: DropdownButton.Option(title: String(localized: "Dark", comment: "Dark sidebar appearance."))
            }
        }
        sidebarAppearance.selectedIndex = SidebarAppearance.current.menuIndex
        sidebarAppearance.onSelect = { index in SidebarAppearance.choose(SidebarAppearance.allCases[index]) }
        sidebarAppearanceToken = SidebarAppearance.changed.observe { [weak self] in self?.sidebarAppearance.selectedIndex = SidebarAppearance.current.menuIndex }
        windowLookGroup.add(FormRow(title: String(localized: "Sidebar appearance", comment: "A setting in Settings › Appearance."),
                                    detail: String(localized: "System follows your Mac’s light or dark appearance. Per Space uses the shade saved in each space.", comment: "Explanation under Sidebar appearance in Settings."),
                                    control: sidebarAppearance))

        borderlessToggle.onChange = { on in BrowserRootView.isBorderless = on }
        windowLookGroup.add(FormRow(title: String(localized: "Borderless page", comment: "A setting in Settings › Appearance."),
                                    detail: String(localized: "The page meets the window’s edges instead of floating inside it. Hold ⌥⌘ and drag anywhere on the page to move the window.", comment: "Explanation under “Borderless page” in Settings › Appearance. ⌥⌘ are the Option and Command keys."),
                                    control: borderlessToggle))
        bookmarksBarToggle.onChange = { on in BookmarksBar.isShown = on }
        // The Bookmarks menu turns it on and off too, with Settings open.
        bookmarksBarToken = NotificationCenter.default.addObserver(forName: BookmarksBar.shownChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshBookmarksBar() }
        }
        let bookmarksRow = FormRow(title: String(localized: "Bookmarks bar", comment: "A setting in Settings › Appearance: the row of bookmarks over the page."),
                                   detail: String(localized: "Shows the bookmarks in your Bookmarks Bar in a row over the page. Bookmarks › Show Bookmarks Bar does the same.", comment: "Explanation under “Bookmarks bar” in Settings › Appearance."),
                                   control: bookmarksBarToggle)
        bookmarksRow.keywords = String(localized: "bookmarks bar toolbar favorites row saved", comment: "Words that find the Bookmarks bar setting with Find a setting in Settings. Not shown.")
        windowLookGroup.add(bookmarksRow)
        bookmarkIconsToggle.onChange = { BookmarksBar.iconsOnly = $0 }
        let iconsRow = FormRow(title: String(localized: "Show bookmark icons only", comment: "A setting in Appearance that hides bookmark names on the bar. Folder names stay visible."),
                               control: bookmarkIconsToggle)
        bookmarkIconsRow = iconsRow
        windowLookGroup.add(iconsRow)
        refreshBookmarksBar()
        emptySearchToggle.onChange = { on in EmptyPageOptions.showsSearch = on }
        let emptySearchRow = FormRow(title: String(localized: "Search on the empty page", comment: "A setting in Settings › Appearance: a search field and the favorites on the page a space shows when no tab is open."),
                                     detail: String(localized: "With no tab open, the page has a search field and your favorites.", comment: "Explanation under “Search on the empty page” in Settings › Appearance."),
                                     control: emptySearchToggle)
        emptySearchRow.keywords = String(localized: "new tab page start home blank search field favorites no tabs", comment: "Words that find the Search on the empty page setting with Find a setting in Settings. Not shown.")
        windowLookGroup.add(emptySearchRow)
        dockIconToggle.onChange = { on in AppIconTint.isOn = on }
        let dockIconRow = FormRow(title: String(localized: "Dock icon follows the space", comment: "A setting in Settings › Appearance: Zigzag's icon in the Dock takes the color of the space in front."),
                                  detail: String(localized: "Zigzag’s icon in the Dock and the app switcher takes the color of the space you’re in. Private windows leave it as it is.",
                                                 comment: "Explanation under “Dock icon follows the space” in Settings › Appearance."),
                                  control: dockIconToggle)
        dockIconRow.keywords = String(localized: "app icon dock color tint command tab switcher", comment: "Words that find the Dock icon follows the space setting with Find a setting in Settings. Not shown.")
        windowLookGroup.add(dockIconRow)
        motionToggle.onChange = { on in Tokens.Motion.reducesMotionHere = on }
        let motionRow = FormRow(title: String(localized: "Reduce motion", comment: "A setting in Settings › Appearance."),
                                control: motionToggle)
        self.motionRow = motionRow
        windowLookGroup.add(motionRow)
        addressBarToggle.onChange = { on in
            BrowserRootView.addressBarPlace = on ? .always : .off
        }
        addressHideToggle.onChange = { on in
            BrowserRootView.addressBarPlace = on ? .autohide : .always
        }
        let addressRow = FormRow(title: String(localized: "Address bar above the page", comment: "A setting in Settings › Appearance."),
                                 detail: String(localized: "Off leaves the address in the sidebar, with no bar above the page. On shows back, forward, reload and the address in a bar above the page.",
                                                      comment: "Explanation under “Address bar above the page” in Settings › Appearance."),
                                 control: addressBarToggle)
        addressRow.keywords = String(localized: "toolbar top bar url location", comment: "Words that find the Address bar above the page setting with Find a setting in Settings. Not shown.")
        addressBarRow = addressRow
        addressLookGroup.add(addressRow)
        let hideRow = FormRow(title: String(localized: "Hide automatically", comment: "A setting in Settings › Appearance, under “Address bar above the page”: off keeps the bar above the page; on hides it as you scroll down, and brings it back when you scroll up or point at the window’s top."),
                              detail: String(localized: "Off keeps the bar above the page. On hides it as you scroll down, and brings it back when you scroll up or point at the window’s top.",
                                             comment: "Explanation under “Hide automatically” in Settings › Appearance."),
                              control: addressHideToggle)
        hideRow.keywords = String(localized: "autohide hide automatically scroll down up top show", comment: "Words that find the Hide automatically setting with Find a setting in Settings. Not shown.")
        addressHideRow = hideRow
        addressLookGroup.add(hideRow)
        topBarSize.options = TopBarSize.allCases.map { DropdownButton.Option(title: $0.title) }
        topBarSize.selectedIndex = TopBarSize.allCases.firstIndex(of: TopBarView.size) ?? 0
        topBarSize.onSelect = { index in
            guard TopBarSize.allCases.indices.contains(index) else { return }
            TopBarView.size = TopBarSize.allCases[index]
        }
        topBarSizeToken = NotificationCenter.default.addObserver(forName: TopBarView.sizeChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAddressRows() }
        }
        let sizeRow = FormRow(title: String(localized: "Top bar size", comment: "A setting in Settings › Appearance: how tall the bar above the page is, Compact or Full."),
                              detail: String(localized: "Compact makes the bar shorter and brings its buttons and address closer to the top of the window.", comment: "Explanation under “Top bar size” in Settings › Appearance."),
                              control: topBarSize)
        sizeRow.keywords = String(localized: "toolbar height smaller narrow dense compact top bar window", comment: "Words that find the Top bar size setting with Find a setting in Settings. Not shown.")
        topBarSizeRow = sizeRow
        sizeRow.isAvailable = BrowserRootView.addressBarPlace != .off
        addressLookGroup.add(sizeRow)
        addressWidth.options = [
            DropdownButton.Option(title: String(localized: "Standard", comment: "A choice for “Address bar width” in Settings › Appearance: the address's usual width.")),
            DropdownButton.Option(title: String(localized: "Wide", comment: "A choice for “Address bar width” in Settings › Appearance: the address fills the room in its bar.")),
        ]
        addressWidth.onSelect = { index in AddressOptions.isWide = index == 1 }
        let widthRow = FormRow(title: String(localized: "Address bar width", comment: "A setting in Settings › Appearance: how wide the address is in the bar above the page, Standard or Wide."),
                               detail: String(localized: "Wide fills the room between the buttons above the page.", comment: "Explanation under “Address bar width” in Settings › Appearance."),
                               control: addressWidth)
        widthRow.keywords = String(localized: "toolbar url location wider longer size", comment: "Words that find the Address bar width setting with Find a setting in Settings. Not shown.")
        addressWidthRow = widthRow
        addressLookGroup.add(widthRow)
        refreshAddressRows()
        // The View menu and other windows' Settings move the bar too, with Settings open.
        addressPlaceToken = NotificationCenter.default.addObserver(forName: BrowserRootView.addressPlaceChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshAddressRows() }
        }
        addressShows.options = [
            DropdownButton.Option(title: String(localized: "Site only", comment: "A choice for “Address shows” in Settings › Appearance: only the website's name, like github.com.")),
            DropdownButton.Option(title: String(localized: "Full address", comment: "A choice for “Address shows” in Settings › Appearance: the website and the rest of the page's address.")),
        ]
        addressShows.onSelect = { index in AddressOptions.showsFull = index == 1 }
        let showsRow = FormRow(title: String(localized: "Address shows", comment: "A setting in Settings › Appearance: what the address says while you aren't editing it, Site only or Full address."),
                               detail: String(localized: "What the address says until you click it to edit it.", comment: "Explanation under “Address shows” in Settings › Appearance."),
                               control: addressShows)
        showsRow.keywords = String(localized: "url path full link domain website address bar", comment: "Words that find the Address shows setting with Find a setting in Settings. Not shown.")
        addressLookGroup.add(showsRow)
        addressStar.options = [
            DropdownButton.Option(title: String(localized: "Always", comment: "A choice for “Star in the address” in Settings › Appearance: the star is always there.")),
            DropdownButton.Option(title: String(localized: "On hover", comment: "A choice for “Star in the address” in Settings › Appearance: the star shows while the pointer is on the address.")),
        ]
        addressStar.onSelect = { index in AddressOptions.starOnHover = index == 1 }
        let starRow = FormRow(title: String(localized: "Star in the address", comment: "A setting in Settings › Appearance: when the star that pins the page shows in the address, Always or On hover."),
                              detail: String(localized: "The star pins the page you’re on. A pinned page always shows it.", comment: "Explanation under “Star in the address” in Settings › Appearance."),
                              control: addressStar)
        starRow.keywords = String(localized: "bookmark pin save button hide address bar", comment: "Words that find the Star in the address setting with Find a setting in Settings. Not shown.")
        addressLookGroup.add(starRow)
        // Default zoom for sites without their own, as in Chrome and Safari.
        pageZoom.options = ZoomLevels.steps.map { DropdownButton.Option(title: ZoomLevels.percent($0)) }
        pageZoom.onSelect = { index in ZoomLevels.defaultZoom = ZoomLevels.steps[index] }
        let zoomRow = FormRow(title: String(localized: "Page zoom", comment: "A setting in Settings › Appearance: the zoom websites open at, like 110%."),
                              detail: String(localized: "How large websites are shown. A site you zoom with ⌘+ or ⌘− keeps its own zoom.",
                                             comment: "Explanation under “Page zoom” in Settings › Appearance."),
                              control: pageZoom)
        zoomRow.keywords = String(localized: "default zoom size bigger larger smaller scale text", comment: "Words that find the Page zoom setting with Find a setting in Settings. Not shown.")
        websitesLookGroup.add(zoomRow)
        darkPages.options = DarkPages.Mode.allCases.map { mode in
            let title = switch mode {
            case .off: String(localized: "Off", comment: "A choice for “Dark pages” in Settings › Appearance: websites are shown as they are.")
            case .system: String(localized: "When the Mac Is Dark", comment: "A choice for “Dark pages” in Settings › Appearance: websites are drawn dark while macOS is in Dark Mode.")
            case .always: String(localized: "Always", comment: "A choice for “Dark pages” in Settings › Appearance: websites are always drawn dark.")
            }
            return DropdownButton.Option(title: title)
        }
        darkPages.onSelect = { [weak self] index in
            DarkPages.mode = DarkPages.Mode.allCases[index]
            self?.refreshPureBlack()
        }
        // Dark Reader's license asks for its notice, which is in Acknowledgments; this is where people look for what
        // draws pages dark.
        let darkDetail = Words.sentences(String(localized: "Websites without a dark look of their own are drawn dark. Pictures and video stay as they are.",
                                                comment: "Explanation under “Dark pages” in Settings › Appearance."),
                                         String(localized: "Uses Dark Reader, by Dark Reader Ltd.", comment: "After the explanation under “Dark pages” in Settings › Appearance. Dark Reader is the name of the open-source dark mode engine, Dark Reader Ltd. its maker: keep both as they are."))
        let darkRow = FormRow(title: String(localized: "Dark pages", comment: "A setting in Settings › Appearance: websites without a dark look of their own are drawn dark."),
                              detail: darkDetail, control: darkPages)
        darkRow.keywords = String(localized: "dark mode light appearance night theme black invert", comment: "Words that find the Dark pages setting with Find a setting in Settings. Not shown.")
        websitesLookGroup.add(darkRow)
        pureBlackToggle.onChange = { on in DarkPages.pureBlack = on }
        websitesLookGroup.add(pureBlackRow)
        pdfPictures.options = PDFPictures.allCases.map { pictures in
            let title = switch pictures {
            case .asTheyAre: String(localized: "As They Are", comment: "A choice for “Pictures in dark PDFs” in Settings › Appearance: pictures keep their own colors and brightness.")
            case .dimmed: String(localized: "Dimmed", comment: "A choice for “Pictures in dark PDFs” in Settings › Appearance: pictures are drawn less bright.")
            case .grayscale: String(localized: "Grayscale", comment: "A choice for “Pictures in dark PDFs” in Settings › Appearance: pictures are drawn in shades of gray.")
            }
            return DropdownButton.Option(title: title)
        }
        pdfPictures.onSelect = { index in PDFPictures.chosen = PDFPictures.allCases[index] }
        let picturesRow = FormRow(title: String(localized: "Pictures in dark PDFs", comment: "A setting in Settings › Appearance: how a PDF's pictures are shown while its pages are drawn dark."),
                                  detail: String(localized: "How pictures look on a PDF’s dark pages.", comment: "Explanation under “Pictures in dark PDFs” in Settings › Appearance."),
                                  control: pdfPictures)
        picturesRow.keywords = String(localized: "pdf images photos dim dimmed gray grayscale black and white night dark mode", comment: "Words that find the Pictures in dark PDFs setting with Find a setting in Settings. Not shown.")
        websitesLookGroup.add(picturesRow)
        refreshPureBlack()
        linkStatusToggle.onChange = { on in LinkStatusController.showsOnHover = on }
        websitesLookGroup.add(FormRow(title: String(localized: "Show link address on hover", comment: "A setting in Settings › Appearance: pointing at a link shows where it goes in a small bar in the page's corner."),
                                    detail: String(localized: "Pointing at a link shows where it goes in the page’s bottom-left corner.", comment: "Explanation under “Show link address on hover” in Settings › Appearance."),
                                    control: linkStatusToggle))
        refreshMotion()
    }

    /// Sidebar.
    private func buildSidebar() {
        sidebarSide.options = [
            DropdownButton.Option(title: String(localized: "Left", comment: "A choice for “Sidebar position” in Settings › Sidebar: the sidebar along the window's left edge.")),
            DropdownButton.Option(title: String(localized: "Right", comment: "A choice for “Sidebar position” in Settings › Sidebar: the sidebar along the window's right edge.")),
        ]
        sidebarSide.onSelect = { index in
            guard SidebarEdge.allCases.indices.contains(index) else { return }
            BrowserRootView.sidebarEdge = SidebarEdge.allCases[index]
        }
        let sideRow = FormRow(title: String(localized: "Sidebar position", comment: "A setting in Settings › Sidebar: which edge of the window the sidebar runs along, Left or Right."),
                              control: sidebarSide)
        // 侧边栏 is what people type, though Zigzag says 边栏 (docs/i18n/glossaries/zh-Hans.md): found by it, never shown.
        sideRow.keywords = String(localized: "sidebar right left side position move", comment: "Words that find the Sidebar position setting with Find a setting in Settings. Not shown.") + " 侧边栏"
        sidebarLookGroup.add(sideRow)
        sidebarClosed.options = [
            DropdownButton.Option(title: String(localized: "Hide it", comment: "A choice for “When the sidebar is closed” in Settings › Sidebar: closing the sidebar hides it; the window's edge brings it out.")),
            DropdownButton.Option(title: String(localized: "Fold it to icons", comment: "A choice for “When the sidebar is closed” in Settings › Sidebar: closing the sidebar folds it to a column of icons.")),
        ]
        sidebarClosed.onSelect = { index in
            guard Self.closedForms.indices.contains(index) else { return }
            BrowserRootView.chooseClosedForm(Self.closedForms[index])
        }
        let closedRow = FormRow(title: String(localized: "When the sidebar is closed", comment: "A setting in Settings › Sidebar: what the sidebar button and ⌃S close the sidebar to, Hide it or Fold it to icons."),
                                control: sidebarClosed)
        closedRow.keywords = String(localized: "sidebar closed fold folded icons hide hidden collapse toggle", comment: "Words that find the When the sidebar is closed setting with Find a setting in Settings. Not shown.") + " 侧边栏"
        sidebarLookGroup.add(closedRow)
        // A fold or hide from the View menu or a drag changes it too, with Settings open.
        closedToken = NotificationCenter.default.addObserver(forName: BrowserRootView.closedFormChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sidebarClosed.selectedIndex = Self.closedForms.firstIndex(of: BrowserRootView.closedForm) ?? 0
            }
        }
        // The View menu moves it too, with Settings open.
        sideToken = NotificationCenter.default.addObserver(forName: BrowserRootView.sidebarSideChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.sidebarSide.selectedIndex = SidebarEdge.allCases.firstIndex(of: BrowserRootView.sidebarEdge) ?? 0
            }
        }
        // As macOS's System Settings › Appearance › Sidebar icon size, and a size of your own (#361): Medium as
        // Zigzag has always been.
        sidebarSize.options = Tokens.Sidebar.Size.allCases.map { size in
            let title = switch size {
            case .small: String(localized: "Small", comment: "A choice for “Sidebar size” in Settings › Sidebar.")
            case .medium: String(localized: "Medium", comment: "A choice for “Sidebar size” in Settings › Sidebar: the usual size.")
            case .large: String(localized: "Large", comment: "A choice for “Sidebar size” in Settings › Sidebar.")
            case .custom: String(localized: "Custom", comment: "A choice for “Sidebar size” in Settings › Sidebar: a percentage of Medium that you set.")
            }
            return DropdownButton.Option(title: title)
        }
        sidebarSizeStepper.steps = Tokens.Sidebar.customSteps
        sidebarSizeStepper.reset = { 1 }
        sidebarSizeStepper.lessTip = String(localized: "Smaller Sidebar", comment: "Tooltip of the − button on the Sidebar size row of Settings › Sidebar: a smaller size of your own.")
        sidebarSizeStepper.moreTip = String(localized: "Larger Sidebar", comment: "Tooltip of the + button on the Sidebar size row of Settings › Sidebar: a larger size of your own.")
        sidebarSizeStepper.resetTip = String(localized: "Usual Size", comment: "Tooltip of the percentage on the Sidebar size row of Settings › Sidebar: sets the size of your own back to 100%.")
        sidebarSizeStepper.typingTip = nil
        sidebarSizeStepper.percentName = String(localized: "Sidebar size %@, Usual Size", comment: "VoiceOver name of the percentage on the Sidebar size row of Settings › Sidebar: the size now, then what pressing it does.")
        sidebarSizeStepper.onChange = { value in Tokens.Sidebar.customScale = value }
        let sizeControls = NSStackView(views: [sidebarSize, sidebarSizeStepper])
        sizeControls.spacing = Tokens.Space.x2
        sizeControls.alignment = .centerY
        sizeControls.detachesHiddenViews = true
        let sizeRow = FormRow(title: String(localized: "Sidebar size", comment: "A setting in Settings › Sidebar: how large the sidebar's tabs, folders, space names, favorites and address are, as macOS's Sidebar icon size."),
                              detail: String(localized: "The size of the tabs, folders, favorites and address. To make everything on your Mac larger, use Larger Text in System Settings › Displays.",
                                             comment: "Explanation under “Sidebar size” in Settings › Sidebar. Larger Text and System Settings › Displays are macOS's own names."),
                              control: sizeControls)
        sidebarSizeRow = sizeRow
        // The menu and the percentage both set the size; the row shows whichever is chosen.
        sidebarSize.onSelect = { [weak self] index in
            Tokens.Sidebar.size = Tokens.Sidebar.Size.allCases[index]
            self?.refreshSidebarSize()
            self?.laidOutWidth = -1
            self?.needsLayout = true
        }
        // 侧边栏 is what people type, though Zigzag says 边栏 (docs/i18n/glossaries/zh-Hans.md): found by it, never shown.
        sizeRow.keywords = String(localized: "text size font bigger larger smaller scale zoom interface ui", comment: "Words that find the Sidebar size setting with Find a setting in Settings. Not shown.") + " 侧边栏"
        sidebarLookGroup.add(sizeRow)
        shortFloatingToggle.onChange = { on in BrowserRootView.shortFloatingSidebar = on }
        sidebarLookGroup.add(FormRow(title: String(localized: "Shorter floating sidebar", comment: "A setting in Settings › Sidebar: the sidebar that comes out over the page while hidden is shorter than the window."),
                                    detail: String(localized: "With the sidebar hidden, it comes out over the page at two thirds of the window’s height.", comment: "Explanation under “Shorter floating sidebar” in Settings › Sidebar."),
                                    control: shortFloatingToggle))
        spaceNamesToggle.onChange = { [weak self] on in
            SpaceHeaderView.isShown = on
            self?.refreshLargeNames()
        }
        let namesRow = FormRow(title: String(localized: "Space names", comment: "A setting in Settings › Sidebar: the space's name over its tabs in the sidebar. A switch, on unless turned off."),
                               detail: String(localized: "The space’s name above its tabs. When off, the tabs move up into its place.", comment: "Explanation under “Space names” in Settings › Sidebar."),
                               control: spaceNamesToggle)
        namesRow.keywords = String(localized: "sidebar space name title label heading hide show", comment: "Words that find the Space names setting with Find a setting in Settings. Not shown.") + " 侧边栏"
        sidebarListGroup.add(namesRow)
        largeNamesToggle.onChange = { on in SpaceHeaderView.isLarge = on }
        let largeRow = FormRow(title: String(localized: "Large space names", comment: "A setting in Settings › Sidebar."),
                               detail: String(localized: "Shows the space’s name large and light above its tabs. When off, it’s a plain heading.", comment: "Explanation under “Large space names” in Settings › Sidebar."),
                               control: largeNamesToggle)
        largeNamesRow = largeRow
        largeRow.isAvailable = SpaceHeaderView.isShown
        sidebarListGroup.add(largeRow)
        tabsLabelToggle.onChange = { on in TabListOptions.showsLabel = on }
        let labelRow = FormRow(title: String(localized: "Tabs label", comment: "A setting in Settings › Sidebar: the word Tabs over the open tabs in the sidebar."),
                               detail: String(localized: "The word Tabs over your open tabs. When off, a thin line takes its place.", comment: "Explanation under “Tabs label” in Settings › Sidebar. “Tabs” is the label's own word in the sidebar."),
                               control: tabsLabelToggle)
        labelRow.keywords = String(localized: "sidebar heading title line separator divider clear", comment: "Words that find the Tabs label setting with Find a setting in Settings. Not shown.") + " 侧边栏"
        sidebarListGroup.add(labelRow)
        newTabRowToggle.onChange = { on in TabListOptions.showsNewTabRow = on }
        let newTabRowRow = FormRow(title: String(localized: "New Tab row", comment: "A setting in Settings › Sidebar: the New Tab row over the open tabs in the sidebar."),
                                   detail: String(localized: "The New Tab row over your open tabs. When off, it shows only in a space with no tabs.", comment: "Explanation under “New Tab row” in Settings › Sidebar."),
                                   control: newTabRowToggle)
        newTabRowRow.keywords = String(localized: "sidebar new tab button plus add hide", comment: "Words that find the New Tab row setting with Find a setting in Settings. Not shown.") + " 侧边栏"
        sidebarListGroup.add(newTabRowRow)
        favoritesPerRow.options = FavoritesView.perRowChoices.map { count in
            DropdownButton.Option(title: count == 0 ? String(localized: "Automatic", comment: "A choice for “Favorites per row” in Settings › Sidebar: as many as fit the sidebar's width.") : count.formatted())
        }
        favoritesPerRow.onSelect = { index in FavoritesView.perRow = FavoritesView.perRowChoices[index] }
        sidebarListGroup.add(FormRow(title: String(localized: "Favorites per row", comment: "A setting in Settings › Sidebar: how many favorites' tiles sit side by side in the sidebar."),
                                    detail: String(localized: "Automatic fits fewer, larger ones in a narrow sidebar.", comment: "Explanation under “Favorites per row” in Settings › Sidebar."),
                                    control: favoritesPerRow))
        pinnedTilesToggle.onChange = { on in SidebarView.pinnedTabsAsTiles = on }
        sidebarListGroup.add(FormRow(title: String(localized: "Pinned tabs as tiles", comment: "A setting in Settings › Sidebar: pinned tabs show as small tiles like the favorites' instead of rows."),
                                    detail: String(localized: "Pinned tabs outside folders show as tiles under your favorites.", comment: "Explanation under “Pinned tabs as tiles” in Settings › Sidebar."),
                                    control: pinnedTilesToggle))
        doubleClickTabToggle.onChange = { on in SidebarView.doubleClickOpensNewTab = on }
        let doubleClickRow = FormRow(title: String(localized: "Double-click the sidebar for a new tab", comment: "A setting in Settings › Sidebar."),
                                     detail: String(localized: "A double-click on the empty space below your tabs opens a new tab. Turned off, it zooms the window, as a title bar does.", comment: "Explanation under “Double-click the sidebar for a new tab” in Settings › Sidebar."),
                                     control: doubleClickTabToggle)
        doubleClickRow.keywords = String(localized: "double click new tab empty space zoom", comment: "Words that find the Double-click the sidebar for a new tab setting with Find a setting in Settings. Not shown.") + " 侧边栏 双击"
        sidebarListGroup.add(doubleClickRow)
        edgeSidebarToggle.onChange = { [weak self] on in
            EdgeSidebar.shared.setOn(on)
            self?.refreshEdgeSidebarOnlyOnItsSpaceAvailability()
        }
        let edgeRow = FormRow(title: String(localized: "Sidebar from the screen edge", comment: "A setting in Settings › Sidebar: moving the pointer to the screen's edge shows the sidebar over other apps, as the Dock does."),
                              detail: String(localized: "Push the pointer against the edge of the screen on the sidebar’s side to bring the sidebar out over other apps, and click a tab to go to it. Not on a side the Dock or Stage Manager uses.",
                                             comment: "Explanation under “Sidebar from the screen edge” in Settings › Sidebar."),
                              control: edgeSidebarToggle)
        edgeRow.keywords = String(localized: "edge dock hover reveal hidden sidebar over apps corner", comment: "Words that find the Sidebar from the screen edge setting with Find a setting in Settings. Not shown.")
        sidebarEdgeGroup.add(edgeRow)
        edgeSidebarOnlyOnItsSpaceToggle.onChange = { on in EdgeSidebar.shared.setOnlyOnItsSpace(on) }
        let onlyOnItsSpaceRow = FormRow(
            title: String(localized: "Only on its window’s Space",
                          comment: "A setting in Settings › Sidebar, under Sidebar from the screen edge. On: the edge sidebar comes out only on the macOS Space (a desktop, not one of Zigzag's spaces) and display its browser window is on. Off by default."),
            detail: String(localized: "Comes out only on the Space and display its browser window is on.",
                           comment: "Explanation under “Only on its window’s Space” in Settings › Sidebar. A macOS Space, a desktop, not one of Zigzag's spaces."),
            control: edgeSidebarOnlyOnItsSpaceToggle)
        onlyOnItsSpaceRow.keywords = String(localized: "desktop workspace display monitor mission control",
                                             comment: "Words that find the Only on its window’s Space setting with Find a setting in Settings. Not shown.")
        onlyOnItsSpaceRow.isAvailable = EdgeSidebar.isOn
        edgeSidebarOnlyOnItsSpaceRow = onlyOnItsSpaceRow
        sidebarEdgeGroup.add(onlyOnItsSpaceRow)
    }

    /// Tabs.
    private func buildTabs() {
        newTabPlace.options = TabManager.NewTabPlace.allCases.map { place in
            let title = switch place {
            case .next: String(localized: "Next to the Current Tab", comment: "A choice for “New tabs open” in Settings › Tabs: just below the tab you're on, or the page a link came from.")
            case .top: String(localized: "At the Top", comment: "A choice for “New tabs open” in Settings › Tabs: above the other tabs.")
            case .bottom: String(localized: "At the Bottom", comment: "A choice for “New tabs open” in Settings › Tabs: below the other tabs.")
            case .sameSite: String(localized: "Next to Tabs from the Same Site", comment: "A choice for “New tabs open” in Settings › Tabs: a page goes right after the tabs already open from its website, like other github.com pages.")
            }
            return DropdownButton.Option(title: title)
        }
        newTabPlace.onSelect = { [weak self] index in
            TabManager.newTabPlace = TabManager.NewTabPlace.allCases[index]
            self?.refreshNewTabPlace()
        }
        newTabRow = FormRow(title: String(localized: "New tabs open", comment: "A setting in Settings › Tabs: where a new tab goes in the sidebar's list."),
                            detail: nil, control: newTabPlace)
        // There's no homepage: a new tab opens the address bar. This is the setting nearest to one.
        newTabRow.keywords = String(localized: "new tab homepage home page start page position order same site domain group organize", comment: "Words that find the New tabs open setting with Find a setting in Settings. Zigzag has no homepage, so words about one find this row. Not shown.")
        tabsGroup.add(newTabRow)
        refreshNewTabPlace()
        controlTabOrder.options = TabSwitcher.Order.allCases.map { DropdownButton.Option(title: $0.title) }
        controlTabOrder.onSelect = { index in TabSwitcher.order = TabSwitcher.Order.allCases[index] }
        let controlTabRow = FormRow(title: String(localized: "⌃Tab switches to", comment: "A setting in Settings › Tabs: what Control-Tab does. ⌃ is the Control key. Followed by Recent Tabs or Next Tab in the Sidebar."),
                                    detail: Self.controlTabDetail, control: controlTabOrder)
        self.controlTabRow = controlTabRow
        controlTabRow.keywords = String(localized: "control tab ctrl tab switcher recent order next previous cycle keyboard shortcut chrome arc", comment: "Words that find the ⌃Tab switches to setting with Find a setting in Settings. Not shown.")
        movingGroup.add(controlTabRow)
        numberOpenTabsToggle.onChange = { on in TabNumbers.openOnly = on }
        let numberRow = FormRow(title: String(localized: "⌘1–⌘9 count only open tabs", comment: "A switch in Settings › Tabs for the Command-number shortcuts that select tabs in sidebar order."),
                                detail: String(localized: "Skip favorites and pinned pages until you open them.", comment: "Explanation under “⌘1–⌘9 count only open tabs” in Settings › Tabs."),
                                control: numberOpenTabsToggle)
        numberRow.keywords = String(localized: "command cmd cmd+1 cmd+9 numbers keys keyboard shortcuts switch sidebar", comment: "Words that find the ⌘1–⌘9 setting with Find a setting in Settings. Not shown.")
        movingGroup.add(numberRow)
        vimKeysToggle.onChange = { on in VimKeys.isOn = on }
        let vimKeysRow = FormRow(title: VimKeys.title,
                                 detail: String(localized: "⌃J and ⌃K go down and up the sidebar, and the command bar’s list while it’s open. ⌃H and ⌃L go to the previous and next space. Pages and text fields no longer get these keys.",
                                                comment: "Explanation under “Vim keys” in Settings › Tabs. ⌃ is the Control key."),
                                 control: vimKeysToggle)
        vimKeysRow.keywords = String(localized: "vim hjkl control ctrl j k h l keyboard navigation next previous tab space arc", comment: "Words that find the Vim keys setting with Find a setting in Settings. Not shown.")
        movingGroup.add(vimKeysRow)
        nestToggle.onChange = { on in TabManager.nestsOpenedLinks = on }
        let nestRow = FormRow(title: String(localized: "Open ⌘-clicked links under their tab", comment: "A setting in Settings › Tabs: a link opened in a new tab goes in the sidebar nested under the tab it came from. ⌘ is the Command key."),
                              detail: String(localized: "They’re nested under the tab they came from. Drag one out to make it a tab of its own.", comment: "Explanation under “Open ⌘-clicked links under their tab” in Settings › Tabs."),
                              control: nestToggle)
        nestRow.keywords = String(localized: "nested tree child command click", comment: "Words that find the Open ⌘-clicked links under their tab setting with Find a setting in Settings. Not shown.")
        tabsGroup.add(nestRow)
        shareTabsToggle.onChange = { on in TabStore.windowsShareTabs = on }
        let shareRow = FormRow(title: String(localized: "Windows share a space’s tabs", comment: "A setting in Settings › Tabs: every window showing the same space lists the same open tabs, as in Arc, instead of each window having tabs of its own."),
                               detail: String(localized: "Every window on a space lists the same tabs, each showing its own. A page can be on screen in one window at a time.", comment: "Explanation under “Windows share a space’s tabs” in Settings › Tabs."),
                               control: shareTabsToggle)
        shareRow.keywords = String(localized: "windows share same tabs sync arc sidebar another window", comment: "Words that find the Windows share a space’s tabs setting with Find a setting in Settings. Not shown.")
        tabsGroup.add(shareRow)
        archiveAfter.options = TabArchive.After.allCases.map { DropdownButton.Option(title: $0.title) }
        archiveAfter.onSelect = { index in TabArchive.after = TabArchive.After.allCases[index] }
        backgroundTabsGroup.add(FormRow(title: String(localized: "Archive tabs you haven’t used", comment: "A setting in Settings › Tabs."),
                              detail: String(localized: "They leave the sidebar. Type a few letters in the address bar to bring one back.", comment: "Explanation under “Archive tabs you haven’t used” in Settings › Tabs."),
                              control: archiveAfter))
        sleepAfter.options = TabSleep.After.allCases.map { after in
            let title = switch after {
            case .fifteenMinutes: String(localized: "15 Minutes", comment: "A choice for “Put tabs to sleep after” in Settings › Tabs.")
            case .thirtyMinutes: String(localized: "30 Minutes", comment: "A choice for “Put tabs to sleep after” in Settings › Tabs.")
            case .hour: String(localized: "1 Hour", comment: "A choice for “Put tabs to sleep after” in Settings › Tabs.")
            case .twoHours: String(localized: "2 Hours", comment: "A choice for “Put tabs to sleep after” in Settings › Tabs.")
            case .fourHours: String(localized: "4 Hours", comment: "A choice for “Put tabs to sleep after” in Settings › Tabs.")
            case .never: String(localized: "Never", comment: "A choice in Settings for when tabs you haven't used are archived. Tabs are never archived.")
            }
            return DropdownButton.Option(title: title)
        }
        sleepAfter.onSelect = { index in TabSleep.after = TabSleep.After.allCases[index] }
        let sleepRow = FormRow(title: String(localized: "Put tabs to sleep after", comment: "A setting in Settings › Tabs: how long a tab you haven't looked at waits before it sleeps to save memory. Followed by a time, like 1 Hour, or Never."),
                               detail: String(localized: "A tab you haven’t looked at sleeps to save memory and wakes when you go back to it. Zigzag still puts tabs to sleep sooner when your Mac is short of memory.",
                                              comment: "Explanation under “Put tabs to sleep after” in Settings › Tabs."),
                               control: sleepAfter)
        sleepRow.keywords = String(localized: "sleep suspend memory unload discard tabs asleep idle saver timeout", comment: "Words that find the Put tabs to sleep after setting with Find a setting in Settings. Not shown.")
        backgroundTabsGroup.add(sleepRow)
        energyToggle.onChange = { on in EnergyWatch.sleepsBusyTabs = on }
        let energyRow = FormRow(title: String(localized: "Put busy background tabs to sleep", comment: "A setting in Settings › Tabs."),
                                detail: String(localized: "A tab you’re not using that keeps working hard sleeps until you open it again. To keep a site’s tabs awake, turn on Keep tabs awake in its Site Controls.",
                                               comment: "Explanation under “Put busy background tabs to sleep” in Settings › Tabs. Keep tabs awake is the row in the site panel; site controls is the panel by the address."),
                                control: energyToggle)
        energyRow.keywords = String(localized: "sleep asleep memory energy keep awake active exclude site", comment: "Words that find the Put busy background tabs to sleep setting with Find a setting in Settings. Not shown.")
        backgroundTabsGroup.add(energyRow)
        pipToggle.onChange = { on in PictureInPicture.followsTabs = on }
        let videoRow = FormRow(title: String(localized: "Show a mini player when you switch tabs", comment: "A setting in Settings › Tabs."),
                               detail: String(localized: "The mini player’s right-click menu can turn this off too.", comment: "Explanation under “Show a mini player when you switch tabs” in Settings › Tabs."),
                               control: pipToggle)
        videoRow.keywords = String(localized: "mini player picture in picture pip floating", comment: "Words that find the Show a mini player setting with Find a setting in Settings. Not shown.")
        videoGroup.add(videoRow)
        leavePipToggle.onChange = { on in AutoPictureInPicture.isOn = on }
        let leaveRow = FormRow(title: String(localized: "Show a mini player when you leave Zigzag", comment: "A setting in Settings › Tabs, below “Show a mini player when you switch tabs”: a playing video moves into Zigzag's small player, over other apps, when you switch to another app or desktop."),
                               detail: String(localized: "The video floats over other apps and desktops, and goes back in its page when you return.", comment: "Explanation under “Show a mini player when you leave Zigzag” in Settings › Tabs."),
                               control: leavePipToggle)
        leaveRow.keywords = String(localized: "mini player picture in picture pip floating video other app desktop space leave switch away background automatic", comment: "Words that find the Show a mini player when you leave Zigzag setting with Find a setting in Settings. Not shown.")
        videoGroup.add(leaveRow)
        miniPlayerPlace.options = [
            DropdownButton.Option(title: String(localized: "Floating", comment: "A choice for “Mini player” in Settings › Tabs: the mini player floats over the page.")),
            DropdownButton.Option(title: String(localized: "In the Sidebar", comment: "A choice for “Mini player” in Settings › Tabs: the mini player sits in the sidebar, above its tab's now-playing row.")),
        ]
        miniPlayerPlace.onSelect = { index in MiniPlayer.docks = index == 1 }
        let placeRow = FormRow(title: String(localized: "Mini player", comment: "A setting in Settings › Tabs: where the mini player shows. Followed by Floating or In the Sidebar."),
                               detail: String(localized: "A video taken as you leave Zigzag always floats.", comment: "Explanation under “Mini player” in Settings › Tabs."),
                               control: miniPlayerPlace)
        placeRow.keywords = String(localized: "mini player dock sidebar floating picture in picture pip", comment: "Words that find the Mini player setting with Find a setting in Settings. Not shown.")
        videoGroup.add(placeRow)
        // The card's and the row's dock buttons, and a drop onto the sidebar, choose it too.
        miniPlayerPlaceToken = NotificationCenter.default.addObserver(forName: MiniPlayer.docksChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.miniPlayerPlace.selectedIndex = MiniPlayer.docks ? 1 : 0 }
        }
        fullScreenFill.options = PageFullScreen.Fill.allCases.map { fill in
            let title = switch fill {
            case .screen: String(localized: "The Whole Screen", comment: "A choice for “Full screen videos fill” in Settings › Tabs: a video in full screen covers the whole screen, as usual.")
            case .page: String(localized: "The Page", comment: "A choice for “Full screen videos fill” in Settings › Tabs: a video in full screen fills the page's area in the window, with the sidebar and the rest of the window still there.")
            }
            return DropdownButton.Option(title: title)
        }
        fullScreenFill.onSelect = { index in PageFullScreen.fill = PageFullScreen.Fill.allCases[index] }
        let fullScreenRow = FormRow(title: String(localized: "Full screen videos fill", comment: "A setting in Settings › Tabs: whether a video put in full screen covers the whole screen or only the page's area in the window. Followed by The Whole Screen or The Page."),
                                    detail: String(localized: "Choose for a single site in its Site Controls.",
                                                   comment: "Explanation under “Full screen videos fill” in Settings › Tabs. Site controls is the panel by the address."),
                                    control: fullScreenFill)
        fullScreenRow.keywords = String(localized: "full screen fullscreen window tab pane video youtube in window", comment: "Words that find the Full screen videos fill setting with Find a setting in Settings. Not shown.")
        videoGroup.add(fullScreenRow)
        swipeToggle.onChange = { on in SwipeNavigator.isOn = on }
        movingGroup.add(FormRow(title: String(localized: "Swipe to go back and forward", comment: "A setting in Settings › Tabs: two fingers sideways on the trackpad go back or forward."),
                              detail: String(localized: "Two fingers sideways on the trackpad. When off, websites get every swipe.", comment: "Explanation under “Swipe to go back and forward” in Settings › Tabs."),
                              control: swipeToggle))
        pinchToggle.onChange = { on in TouchPinch.showsAllTabs = on }
        movingGroup.add(FormRow(title: String(localized: "Pinch to show all tabs", comment: "A setting in Settings › Tabs: pinching in on a page opens Show All Tabs."),
                              detail: String(localized: "Pinch in on a page at its usual size, on the trackpad or a touch screen. When off, pinching only zooms.", comment: "Explanation under “Pinch to show all tabs” in Settings › Tabs."),
                              control: pinchToggle))
        smoothWheelToggle.onChange = { on in WheelGlide.isOn = on }
        let smoothWheelRow = FormRow(title: String(localized: "Smooth scrolling with a mouse wheel", comment: "A setting in Settings › Tabs: each click of a mouse wheel scrolls a shorter step and glides there, as in Firefox."),
                                     detail: String(localized: "Each click of the wheel scrolls a shorter step and glides. Trackpads aren’t affected.", comment: "Explanation under “Smooth scrolling with a mouse wheel” in Settings › Tabs."),
                                     control: smoothWheelToggle)
        smoothWheelRow.keywords = String(localized: "scroll scrolling wheel mouse smooth jumpy speed notch step glide", comment: "Words that find the Smooth scrolling with a mouse wheel setting with Find a setting in Settings. Not shown.")
        movingGroup.add(smoothWheelRow)
        paneStripsToggle.onChange = { on in PaneStrips.shown = on }
        let paneStripsRow = FormRow(title: String(localized: "Show bars above split pages", comment: "A setting in Settings › Tabs: each page of a split view has a small bar on top with its address and buttons. Off, the bar shows only when the pointer comes to the top of that page."),
                                    detail: String(localized: "When off, a page’s bar shows when you point at its top.", comment: "Explanation under “Show bars above split pages” in Settings › Tabs."),
                                    control: paneStripsToggle)
        paneStripsRow.keywords = String(localized: "split view strip toolbar address hide header pane tile", comment: "Words that find the Show bars above split pages setting with Find a setting in Settings. Not shown.")
        tabsGroup.add(paneStripsRow)
        pinOfferToggle.onChange = { on in BrowserWindowController.offersToPinWanderedPage = on }
        tabsGroup.add(FormRow(title: String(localized: "Offer to pin the page you moved to", comment: "A setting in Settings › Tabs."),
                              detail: String(localized: "Asks when you close a pinned tab that moved away from its page, like to a new chat.", comment: "Explanation under “Offer to pin the page you moved to” in Settings › Tabs."),
                              control: pinOfferToggle))
    }

    /// Spaces: new spaces, and the buttons over the lists.
    private func buildSpaces() {
        ownProfileToggle.onChange = { on in Library.newSpacesGetOwnProfile = on }
        let ownProfileRow = FormRow(title: String(localized: "Give new spaces their own profile", comment: "A setting in Settings › Spaces: a space you make gets a new profile of its own, named after the space."),
                                    detail: String(localized: "A space you make gets a profile named after it, with its own sign-ins, extensions and history. Spaces you have now stay on theirs.",
                                                   comment: "Explanation under “Give new spaces their own profile” in Settings › Spaces."),
                                    control: ownProfileToggle)
        ownProfileRow.keywords = String(localized: "separate profile per space each own container isolate new space", comment: "Words that find the Give new spaces their own profile setting with Find a setting in Settings. Not shown.")
        newSpacesGroup.add(ownProfileRow)
        addSpaceButton.onClick = { [weak self] _ in self?.addSpace() }
        addRouteButton.onClick = { [weak self] _ in self?.addRoute() }
    }

    /// Search.
    private func buildSearch() {
        refreshEngines()
        SearchEngine.builtIn.forEach { if FaviconStore.shared.cachedIcon(for: $0.homeURL) == nil { FaviconStore.shared.prefetch(for: $0.homeURL) } }
        engine.onSelect = { [weak self] index in
            guard let self else { return }
            let builtIn = SearchEngine.builtIn
            if index >= builtIn.count {
                ExtensionSearchProvider.use(self.engineProviders[index - builtIn.count])
            } else {
                Library.shared.searchEngine = builtIn[index]
            }
            self.refreshCustomSearch()
            // Choosing Custom with no address yet: straight into the field to type one.
            if index < builtIn.count, builtIn[index] == .custom, SearchEngine.customTemplate.isEmpty {
                DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(self?.customSearch.field) }
            }
        }
        showCustomSearch()
        customSearch.field.target = self
        customSearch.field.action = #selector(customSearchChanged)
        NotificationCenter.default.addObserver(self, selector: #selector(customSearchLeft), name: NSControl.textDidEndEditingNotification, object: customSearch.field)
        searchGroup.add(FormRow(title: String(localized: "Search engine", comment: "A setting in Settings › Search."),
                                control: engine))
        searchGroup.add(customSearchRow)
        refreshCustomSearch()
        suggestionsToggle.onChange = { on in SuggestionFetcher.isOn = on }
        searchGroup.add(FormRow(title: String(localized: "Search suggestions", comment: "A setting in Settings › Search."),
                                detail: String(localized: "What you type in the address bar is sent to your search engine for suggestions.", comment: "Explanation under “Search suggestions” in Settings › Search."),
                                control: suggestionsToggle))
        for source in CommandBarSource.allCases {
            let toggle = Toggle()
            toggle.isOn = CommandBarSources.current[source]
            toggle.setAccessibilityLabel(source.title)
            toggle.onChange = { on in
                var sources = CommandBarSources.current
                sources[source] = on
                sources.write()
            }
            sourceToggles[source] = toggle
            let row = FormRow(title: source.title, control: toggle)
            row.keywords = source.keywords
            searchIncludesGroup.add(row)
        }
        addSiteSearchButton.onClick = { [weak self] _ in if let self { SiteSearchSheet.show(.new, in: self) } }
        // Changed here, in another window's Settings or by sync: the list follows.
        siteSearchToken = SiteSearches.changed.observe { [weak self] in
            guard let self else { return }
            self.reloadSiteSearches()
            if self.pane == .search || self.isSearching { self.layoutDocument() }
        }
        reloadSiteSearches()
    }

    /// Site search, in three lists: the sites you added, the ones learned from your searches and Zigzag's own, folded
    /// with how many. Each row is a site with its shortcut, and opens its Edit sheet; an empty list says how it fills.
    private func reloadSiteSearches() {
        siteSearchGroup.removeAllRows()
        learnedSiteGroup.removeAllRows()
        builtInSiteGroup.removeAllRows()
        // Opens and deletes over the Settings it's in; holds nothing, as the folded box's rows mustn't.
        func row(_ site: SiteSearchSheet.Site, name: String, template: String, keyword: String, isOn: Bool, words: String = "") -> SiteSearchRow {
            let home = URL(string: template.replacingOccurrences(of: "%s", with: "q")).flatMap { $0.host().flatMap { URL(string: "https://\($0)") } }
            let domain = SiteSearchRow.shownDomain(of: template)
            func settings(_ view: NSView) -> NSView? {
                var view: NSView? = view
                while let next = view, !(next is SettingsView) { view = next.superview }
                return view
            }
            let asks = if case .custom = site { true } else { false }
            return SiteSearchRow(name: name, domain: domain, keyword: keyword, home: home ?? URL(string: "https://example.com")!, isOn: isOn, words: words, deleteAsks: asks,
                                 open: { view in if let host = settings(view) { SiteSearchSheet.show(site, in: host) } },
                                 delete: { view in if let host = settings(view) { SiteSearchSheet.delete(site, in: host) } })
        }
        func empty(_ text: String) -> FormRow { FormRow.empty(text) }
        let custom = SiteSearches.custom
        for site in custom {
            siteSearchGroup.add(row(.custom(site), name: site.name, template: site.template, keyword: site.keyword, isOn: site.isEnabled))
        }
        if custom.isEmpty {
            siteSearchGroup.add(empty(String(localized: "Add a site you search often, like a shop or a wiki.", comment: "In Settings › Search, under Your Sites while you haven't added any.")))
        }
        let learned = SiteSearches.learned
        for site in learned {
            learnedSiteGroup.add(row(.learned(site), name: site.name, template: site.template, keyword: site.keyword, isOn: site.isEnabled, words: site.domain))
        }
        if learned.isEmpty { learnedSiteGroup.add(empty(Self.learnedExplanation)) }
        let builtIn = SiteSearches.builtIns
        let header = FormRow(title: String(localized: "\(builtIn.count) sites from Zigzag", comment: "Heads the folded list of Zigzag's own sites in Settings › Search › Site Search: how many."),
                             control: NSView())
        let box = fold("site search", header: header, contents: builtIn.map { "\($0.name) \($0.keys.joined(separator: " "))" }.joined(separator: " "),
                       in: builtIn.count) {
            builtIn.map { site in
                row(.builtIn(site), name: site.name, template: site.template, keyword: site.keyword, isOn: SiteSearches.isOn(site.id), words: site.keys.joined(separator: " "))
            }
        }
        box.isPlain = true
        builtInSiteGroup.add(box)
        // Deleted or changed ones come back as they came.
        let (deleted, changed) = SiteSearches.builtInChangeCounts
        if deleted + changed > 0 {
            let restore = PillButton(title: String(localized: "Restore", comment: "Button under Built In in Settings › Search: brings back Zigzag's own sites you deleted and undoes your changes to them."), style: .quiet)
            restore.onClick = { _ in SiteSearches.restoreBuiltIns() }
            let detail = switch (deleted, changed) {
            case (_, 0): String(localized: "\(deleted) deleted", comment: "Under “Restore Zigzag’s sites” in Settings › Search: how many of Zigzag's own sites you deleted.")
            case (0, _): String(localized: "\(changed) changed", comment: "Under “Restore Zigzag’s sites” in Settings › Search: how many of Zigzag's own sites you changed.")
            default: String(localized: "\(deleted) deleted, \(changed) changed", comment: "Under “Restore Zigzag’s sites” in Settings › Search: how many of Zigzag's own sites you deleted, then how many you changed.")
            }
            builtInSiteGroup.add(FormRow(title: String(localized: "Restore Zigzag’s sites", comment: "A row under Built In in Settings › Search, beside Restore, shown once you deleted or changed one of Zigzag's own sites."),
                                         detail: detail, control: restore))
        }
    }

    private static var learnedExplanation: String {
        String(localized: "Search once on a site and Zigzag remembers it. Type its name, then Tab.",
               comment: "In Settings › Search, under Learned from Your Searches: how sites get there and how to use them.")
    }

    /// Zigzag Mini.
    private func buildMini() {
        // Zigzag Mini: what it is and how to open it, then where links from other apps go.
        let miniRow = FormRow(title: String(localized: "New Zigzag Mini", comment: "A row in Settings › Zigzag Mini, showing its keyboard shortcut. Zigzag Mini is a name, kept in Latin letters."),
                              detail: Self.miniDetail, control: miniKeys)
        self.miniRow = miniRow
        miniGroup.add(miniRow)
        miniToggle.onChange = { on in MiniWindowController.opensExternalLinks = on }
        miniGroup.add(FormRow(title: String(localized: "Open links from other apps in Zigzag Mini", comment: "A setting in Settings › Zigzag Mini."),
                              detail: String(localized: "Sign-in pages and links from scripts and other apps open in a small window instead of a new tab.", comment: "Explanation under “Open links from other apps in Zigzag Mini” in Settings › Zigzag Mini."),
                              control: miniToggle))
        autohideMiniChromeToggle.onChange = { on in
            MiniChromeAutohide.isOn = on
            MiniWindowController.chromeAutohideChanged()
        }
        miniGroup.add(FormRow(title: String(localized: "Hide the Mini’s toolbar when not in use", comment: "A setting in Settings › Zigzag Mini: whether standalone Mini windows hide their toolbar when it isn’t in use, until the pointer reaches the top."),
                              detail: String(localized: "The toolbar stays out of the way until you point near the top of the Mini’s window. When off, it stays in view.", comment: "Explanation under “Hide the Mini’s toolbar when not in use” in Settings › Zigzag Mini."),
                              control: autohideMiniChromeToggle))
        inPageMiniToggle.onChange = { on in InPageMiniSettings.isEnabled = on }
        miniGroup.add(FormRow(title: String(localized: "Open ⇧-clicked links in the page", comment: "A setting in Settings › Zigzag Mini."),
                              detail: String(localized: "The Mini opens over the page you clicked from, and its Open in Window button makes it a window. When off, ⇧-clicked links open in a Mini window.", comment: "Explanation under “Open ⇧-clicked links in the page” in Settings › Zigzag Mini."),
                              control: inPageMiniToggle))

        previewStyle.options = LinkPreviewPresentation.allCases.map { mode in
            let title = switch mode {
            case .popover: String(localized: "Beside the Link", comment: "A choice for “Link preview” in Settings › Zigzag Mini: a small page beside the link.")
            case .inPageMini: String(localized: "In-Page Mini", comment: "A choice for “Link preview” in Settings › Zigzag Mini: a Mini over the page. Also the tooltip of the button that turns a preview beside a link into one.")
            case .standaloneMini: String(localized: "Mini Window", comment: "A choice for “Link preview” in Settings › Zigzag Mini: a Mini in a window of its own.")
            case .off: String(localized: "Off", comment: "A choice for “Link preview” in Settings › Zigzag Mini: links keep the Mac's own preview.")
            }
            return DropdownButton.Option(title: title)
        }
        previewStyle.onSelect = { [weak self] index in
            LinkPreviewPresentation.allCases[index].select()
            self?.refreshPreviewSettings()
        }
        miniGroup.add(FormRow(title: String(localized: "Link preview", comment: "A setting in Settings › Zigzag Mini: where the page of a link you use Look Up on shows."),
                              detail: String(localized: "Force click a link, or tap it with three fingers, to preview its page. Your Mac’s trackpad settings choose which. Off keeps the Mac’s own preview.", comment: "Explanation under “Link preview” in Settings › Zigzag Mini."),
                              control: previewStyle))
        previewClick.options = LinkPreviewActivation.allCases.map { behavior in
            let title = switch behavior {
            case .singleClick: String(localized: "Open in New Tab", comment: "A choice for “Clicking a preview” in Settings › Zigzag Mini: a click opens the preview as a tab.")
            case .interactive: String(localized: "Interact with Page", comment: "A choice for “Clicking a preview” in Settings › Zigzag Mini: clicks go to the page.")
            }
            return DropdownButton.Option(title: title)
        }
        previewClick.onSelect = { index in
            LinkPreviewPresentation.selected().setActivation(LinkPreviewActivation.allCases[index])
        }
        let clickRow = FormRow(title: String(localized: "Clicking a preview", comment: "A setting in Settings › Zigzag Mini: what a click on a link preview does."),
                              detail: String(localized: "A click opens the preview as a tab, or works as on any page. Each preview style remembers its own choice.", comment: "Explanation under “Clicking a preview” in Settings › Zigzag Mini."),
                              control: previewClick)
        previewClickRow = clickRow
        miniGroup.add(clickRow)
        refreshPreviewSettings()
    }

    private func refreshPreviewSettings() {
        let mode = LinkPreviewPresentation.selected()
        previewStyle.selectedIndex = LinkPreviewPresentation.allCases.firstIndex(of: mode) ?? 0
        previewClick.selectedIndex = LinkPreviewActivation.allCases.firstIndex(of: mode.activation()) ?? 0
        // Off has no preview to click.
        guard let previewClickRow, previewClickRow.isAvailable == (mode == .off) else { return }
        previewClickRow.isAvailable = mode != .off
        laidOutWidth = -1
        needsLayout = true
    }

    /// Network: the profile's proxy.
    private func buildNetwork() {
        proxyRows.onLayoutChange = { [weak self] in
            // A row came or went: the page lays out again, not just stretched.
            self?.laidOutWidth = -1
            self?.needsLayout = true
        }
        proxyRows.show(profile: profile.id)
    }

    /// Privacy, with Website Data: blocking, what sites keep and the choices made for them.
    private func buildPrivacy() {
        buildSiteData()
        blockingToggle.onChange = { [weak self] on in
            ContentBlocker.isEnabled = on
            // The row is made again: it's laid out to the page's width at once, or its switch sits where a new row starts.
            self?.reloadBlocking()
            self?.layoutDocument()
        }
        // Open pages keep their setting until reload (`WebRTCProtection`).
        webRTCToggle.onChange = { on in WebRTCProtection.isOn = on }
        privatePinsToggle.onChange = { on in SidebarView.pinsInPrivateWindows = on }
        // Same for JavaScript (#282): applies on reload.
        javaScript.options = [SitePanel.javaScriptAllowed, SitePanel.javaScriptNotAllowed].map { DropdownButton.Option(title: $0) }
        javaScript.onSelect = { index in SiteJavaScript.isAllowed = index == 0 }
        cookieBanners.options = CookieBanners.Mode.allCases.map { mode in
            let title = switch mode {
            case .reject: String(localized: "Reject When Possible", comment: "A choice for “Cookie banners” in Settings › Privacy: Zigzag says no to a site's cookie consent pop-up, or hides one that only needs hiding.")
            case .leave: String(localized: "Leave Alone", comment: "A choice for “Cookie banners” in Settings › Privacy: sites' cookie consent pop-ups are left for you to answer.")
            }
            return DropdownButton.Option(title: title)
        }
        cookieBanners.onSelect = { index in CookieBanners.mode = CookieBanners.Mode.allCases[index] }
        reloadBlocking()
        keptCookiesToken = KeptCookies.changed.observe { [weak self] in
            guard let self, self.showsWebsiteData else { return }
            self.reloadPrivacy()
            self.layoutDocument()
        }
        crossSiteCookiesToken = SiteCookiePolicy.changed.observe { [weak self] _ in
            guard let self, self.showsWebsiteData else { return }
            self.reloadPrivacy()
            self.layoutDocument()
        }
        // Changed in Site Controls, maybe in another window: the site rows follow (#420).
        sitePermissionsToken = SitePermissions.changed.observe { [weak self] in
            guard let self, self.showsWebsiteData else { return }
            self.reloadPrivacy()
            self.layoutDocument()
        }
        // The site's other choices (zoom, ad blocking, JavaScript, dark pages) once Site Controls closes.
        sitePanelToken = SitePanel.closed.observe { [weak self] in
            guard let self, self.showsWebsiteData else { return }
            self.reloadPrivacy()
            self.layoutDocument()
        }
    }

    /// Passwords.
    private func buildPasswords() {
        passwordFiller.onSelect = { [weak self] index in
            guard let self, self.passwordChoices.indices.contains(index) else { return }
            self.choosePassword(self.passwordChoices[index])
        }
        saveToggle.onChange = { [weak self] on in
            guard let self else { return }
            PasswordCapture.setOffersToSave(on, in: self.profile)
            self.reloadPasswords()
            self.layoutDocument()
        }
        fillToggle.onChange = { [weak self] on in
            guard let self else { return }
            Autofill.setOn(on, in: self.profile)
            if !on { Autofill.shared.hide() }
            self.reloadPasswords()
            self.layoutDocument()
        }
        reloadPasswords()
    }

    /// Translation.
    private func buildTranslation() {
        translateOffer.onChange = { on in PageTranslator.offers = on }
        translateInto.onSelect = { [weak self] index in
            guard let self else { return }
            PageTranslator.chosenLanguage = index == 0 ? nil : self.languages[index - 1].id
        }
        reloadTranslation()
        Task { @MainActor in showLanguages(await PageTranslator.targetLanguages()) }
        // Always or Never chosen from a page's translate menu, here or in another window: the lists follow.
        translationToken = PageTranslator.choicesChanged.observe { [weak self] in
            guard let self else { return }
            self.reloadTranslation()
            if self.pane == .translation || self.isSearching { self.layoutDocument() }
        }
    }

    /// The language chosen, as its menu lists it: System first.
    private var translateIntoIndex: Int {
        PageTranslator.chosenLanguage.flatMap { chosen in languages.firstIndex { $0.id == chosen }.map { $0 + 1 } } ?? 0
    }

    /// The languages this Mac translates into, once it has said which.
    private func showLanguages(_ found: [(id: String, name: String)]) {
        languages = found
        reloadTranslation()
        if pane == .translation || isSearching { layoutDocument() }
    }

    /// Extensions: the buttons over the list, which is read later.
    private func buildExtensions() {
        // Its menu opens as the press goes down, as a pop-up button's does.
        getExtensionsButton.clicksOnMouseDown = true
        getExtensionsButton.onClick = { [weak self] _ in if let self { self.showGetExtensionsMenu(from: self.getExtensionsButton) } }
        loadUnpackedButton.onClick = { [weak self] _ in self?.loadUnpacked() }
        checkUpdatesButton.onClick = { [weak self] _ in self?.checkForUpdates() }
    }

    /// Shortcuts: the list follows the menus.
    private func buildShortcuts() {
        // The menu bar gained or lost items (Developer tools turned on or off): the list of shortcuts is of what's there.
        shortcutsToken = Shortcuts.changed.observe { [weak self] in
            guard let self, self.pane == .shortcuts || self.isSearching else { return }
            self.reloadShortcuts()
            self.layoutDocument()
        }
        // An extension's keys changed, or one with commands came or went: its list follows.
        if #available(macOS 15.4, *) {
            extensionShortcutsTokens = [ExtensionShortcuts.changed.observe { [weak self] in
                guard let self, self.pane == .shortcuts || self.isSearching else { return }
                self.reloadShortcuts()
                self.layoutDocument()
            }, ExtensionCenter.changed.observe { [weak self] in
                guard let self, self.pane == .shortcuts || self.isSearching, self.listedExtensionCommands != self.extensionCommandsNow else { return }
                self.reloadShortcuts()
                self.layoutDocument()
            }]
        }
    }

    /// Automation: AI apps, connecting one, and scripts.
    private func buildAutomation() {
        aiAppsToggle.onChange = { [weak self] on in
            MCPService.setOn(on)
            self?.refreshAIApps()
        }
        let aiRow = FormRow(title: String(localized: "Let AI apps use Zigzag", comment: "A setting in Settings › Automation: turns on Zigzag's MCP server, for AI apps on this Mac."),
                            detail: String(localized: "Apps you connect over MCP, on this Mac only, can open, read and use your tabs. Never private windows, passwords or Zigzag’s own pages.",
                                           comment: "Explanation under “Let AI apps use Zigzag” in Settings › Automation."),
                            control: aiAppsToggle)
        aiRow.keywords = Self.aiAppsKeywords
        aiGroup.add(aiRow)
        aiUseMenu.options = AIAppsUse.allCases.map { DropdownButton.Option(title: $0.title) }
        aiUseMenu.onSelect = { index in AIAppsSetting.use = AIAppsUse.allCases[index] }
        let useRow = FormRow(title: String(localized: "AI apps can use", comment: "A setting in Settings › Automation: which tabs AI apps reach. Its choices: All Your Tabs, Only Tabs You Give Them, Their Own Window, in the Background."),
                             detail: AIAppsSetting.use.detail, control: aiUseMenu)
        useRow.keywords = [Self.aiAppsKeywords, String(localized: "headless background hidden window give share tabs", comment: "Words that find the AI apps can use setting with Find a setting in Settings. Not shown.")].joined(separator: " ")
        aiGroup.add(useRow)
        aiUseRow = useRow
        backgroundToken = Headless.changed.observe { [weak self] in self?.refreshAIApps() }
        aiUseToken = AIAppsSetting.changed.observe { [weak self] in self?.refreshAIApps() }
        reloadSignIns()
        signInsToken = SignInGrants.changed.observe { [weak self] in
            guard let self else { return }
            self.reloadSignIns()
            self.laidOutWidth = -1
            self.needsLayout = true
        }
        aiGroup.add(aiAddressRow)
        aiGroup.add(aiKeyRow)
        connectGroup.add(aiSetupRow)
        connectGroup.add(aiPromptRow)
        let guide = PillButton(title: String(localized: "Learn More", comment: "Button in Settings › Automation: opens the guide to AI apps and MCP in a new tab."))
        guide.onClick = { [weak self] _ in self?.openAutomationGuide() }
        let guideRow = FormRow(title: String(localized: "How it works", comment: "A row in Settings › Automation, beside Learn More, which opens the guide."),
                               detail: String(localized: "What apps can do, what they never touch, and what to try when one can’t connect.",
                                              comment: "Explanation under “How it works” in Settings › Automation."),
                               control: guide)
        guideRow.keywords = String(localized: "mcp ai agent automation model context protocol server help docs guide", comment: "Words that find the How it works row in Settings › Automation with Find a setting in Settings. Not shown.")
        connectGroup.add(guideRow)
        aiAppsToken = MCPService.changed.observe { [weak self] in self?.refreshAIApps() }
        scriptJavaScriptToggle.onChange = { on in Scripting.allowsJavaScript = on }
        let scriptRow = FormRow(title: String(localized: "Allow JavaScript from Apple Events", comment: "A setting in Settings › Automation, under Scripts, as Safari names it."),
                                detail: String(localized: "Scripts and apps you allow in System Settings › Privacy & Security › Automation can then read and change any page you have open, signed in or not. Never in private windows.",
                                               comment: "Explanation under “Allow JavaScript from Apple Events” in Settings › Automation."),
                                control: scriptJavaScriptToggle)
        scriptRow.keywords = String(localized: "applescript osascript shortcuts apple events", comment: "Words that find the Allow JavaScript from Apple Events setting with Find a setting in Settings. Not shown.")
        scriptsGroup.add(scriptRow)
        refreshAIApps()
    }

    /// Developer: the switches, the lists, and the feature flags.
    private func buildDeveloper() {
        developerToolsToggle.onChange = { on in DeveloperTools.isOn = on }
        let developerRow = FormRow(title: DeveloperTool.modeName,
                                   detail: String(localized: "Tools for building websites, on the sites in Developer Mode and nowhere else. Turn it on for any site in its Site Controls, in the command bar or with View › Developer. A tab in Developer Mode has a hammer on its icon in the sidebar.",
                                                  comment: "Explanation under the Developer Mode switch in Settings › Developer."),
                                   control: developerToolsToggle)
        developerToolsGroup.add(developerRow)
        developerBarToggle.onChange = { on in DeveloperTools.showsInBar = on }
        let developerBarRow = FormRow(title: String(localized: "Tools above the page", comment: "A setting in Settings › Developer: on a site in Developer Mode, the developer tools are in the bar above the page, with its full address."),
                                      detail: String(localized: "In the bar above a page in Developer Mode: its full address, the console, inspecting an element, the page’s look and size, and more. When off, they’re in Site Controls.",
                                                     comment: "Explanation under “Tools above the page” in Settings › Developer."),
                                      control: developerBarToggle)
        developerBarRow.keywords = String(localized: "toolbar top bar tools buttons copy link console inspect dark light page size reload developer bar", comment: "Words that find the Tools above the page setting with Find a setting in Settings. Not shown.")
        developerToolsGroup.add(developerBarRow)
        developerTrustToggle.onChange = { on in DeveloperTools.trustsLocalServers = on }
        localServersGroup.add(FormRow(title: String(localized: "Trust certificates of servers on this Mac", comment: "A setting in Settings › Developer, under Local Servers: a development site served from this Mac over https with a certificate of its own opens without the warning."),
                                      detail: String(localized: "A development site at localhost or 127.0.0.1 that uses its own certificate for https opens without the warning. Only for servers on this Mac, and only the certificate first shown.",
                                                     comment: "Explanation under “Trust certificates of servers on this Mac” in Settings › Developer."),
                                      control: developerTrustToggle))
        addSiteButton.onClick = { [weak self] _ in if let self { DevelopmentSiteSheet.add(in: self) } }
        addSizeButton.onClick = { [weak self] _ in if let self { PageSizeSheet.add(in: self) } }
        // Changed here or in another window's Settings: the switch and the list follow.
        developerToken = DeveloperTools.changed.observe { [weak self] in
            guard let self else { return }
            if self.developerToolsToggle.isOn != DeveloperTools.isOn { self.developerToolsToggle.isOn = DeveloperTools.isOn }
            if self.developerBarToggle.isOn != DeveloperTools.showsInBar { self.developerBarToggle.isOn = DeveloperTools.showsInBar }
            if self.developerTrustToggle.isOn != DeveloperTools.trustsLocalServers { self.developerTrustToggle.isOn = DeveloperTools.trustsLocalServers }
            self.reloadDevelopmentSites()
            self.reloadPageSizes()
            if self.pane == .developer || self.isSearching { self.layoutDocument() }
        }
        reloadDevelopmentSites()
        reloadPageSizes()
        // A local server's certificate trusted on its warning page, here or in another window: the list follows.
        trustedCertificatesAddSite.onClick = { [weak self] _ in
            guard let self else { return }
            TrustedCertificateSheet.add(in: self) { [weak self] url in
                self?.browser?.open(url, disposition: .foregroundTab, allowSwitch: false)
            }
        }
        trustedCertificatesToken = CertificateExceptions.changed.observe { [weak self] in
            guard let self else { return }
            self.reloadTrustedCertificates()
            if self.pane == .developer || self.isSearching { self.layoutDocument() }
        }
        reloadTrustedCertificates()
        flagsReset.onClick = { [weak self] _ in
            self?.confirm(title: String(localized: "Reset all feature flags?", comment: "Title of the sheet that puts every WebKit feature flag back to its default, in Settings › Developer."),
                          message: String(localized: "Every flag you changed goes back to WebKit’s default, for pages you open or reload.",
                                          comment: "Message of the sheet that puts every WebKit feature flag back to its default."),
                          action: String(localized: "Reset to Defaults", comment: "Button beside Feature Flags in Settings › Developer: every WebKit feature flag you changed goes back to WebKit's default. Also the button of the sheet that asks first.")) {
                FeatureFlags.reset()
            }
        }
        flagsReload.onClick = { _ in FeatureFlags.reloadAllTabs() }
        flagsMore.onClick = { [weak self] _ in
            guard let self else { return }
            self.flagsShowAll.toggle()
            self.flagsMore.isOpen = self.flagsShowAll
            self.layoutDocument()
        }
        // Changed here, in another window's Settings or by Reset to Defaults: the switches and their marks follow.
        flagsToken = FeatureFlags.changed.observe { [weak self] in self?.refreshFlags() }
    }

    // MARK: The page's layout

    /// How the sections sit: a column with their names, a rail of symbols when the page gets narrower, and a row of
    /// symbols across the top when it's too narrow for even that (half of a split in a small window).
    private enum Arrangement { case column, rail, row }
    private var arrangement: Arrangement { bounds.width >= 720 ? .column : bounds.width >= 520 ? .rail : .row }

    /// The page's edge to its content: the same as History's, and tighter on a narrow page.
    private var gutter: CGFloat { bounds.width < Tokens.Page.narrowWidth ? Tokens.Page.narrowGutter : Tokens.Page.gutter }

    /// Where the pane's content runs across the scroll view: as wide as the page allows up to the shared maximum,
    /// centered past it.
    private func contentSpan(in width: CGFloat) -> (x: CGFloat, width: CGFloat) {
        let inner = max(0, min(Tokens.Page.maxWidth, width - gutter * 2))
        return (round((width - inner) / 2), inner)
    }

    /// Everything here is placed from the page's own bounds, and nothing is read back from a view just placed. The
    /// page changes size inside animations (the sidebar hidden, Borderless page turned on or off): there, a view
    /// still answers with the frame it had, and a layout built on such answers is the last size's, not this one's.
    override func layout() {
        super.layout()
        let arrangement = arrangement
        let line = Tokens.Metric.hairline
        let headerHeight = Tokens.Page.headerHeight
        // Where the sections go, and where the chosen one's pane goes. The column's tint and its edge run past the
        // page's far side, as far as a card grows in one move: the page hangs from its card's top, and its far side
        // follows the card's in an animation of its own. A frame behind, the card's ground showed there as a line.
        let columnFrame: NSRect, area: NSRect
        let past = Tokens.Metric.cardInset * 2
        switch arrangement {
        case .column, .rail:
            let width = arrangement == .column ? Tokens.Page.columnWidth : Tokens.Space.x16
            columnFrame = NSRect(x: 0, y: 0, width: width, height: bounds.height)
            columnWash.frame = NSRect(x: 0, y: 0, width: width, height: bounds.height + past)
            columnEdge.frame = NSRect(x: width, y: 0, width: line, height: bounds.height + past)
            area = NSRect(x: width + line, y: 0, width: max(0, bounds.width - width - line), height: bounds.height)
        case .row:
            // The header across the top, then the sections as a row of symbols under it.
            columnFrame = NSRect(x: 0, y: headerHeight, width: bounds.width, height: Tokens.Space.x10 + Tokens.Space.x2)
            columnWash.frame = NSRect(x: 0, y: headerHeight, width: bounds.width + past, height: columnFrame.height)
            columnEdge.frame = NSRect(x: 0, y: columnFrame.maxY, width: bounds.width + past, height: line)
            area = NSRect(x: 0, y: columnFrame.maxY + line, width: bounds.width, height: max(0, bounds.height - columnFrame.maxY - line))
        }
        columnScroll.frame = columnFrame
        header.frame = NSRect(x: area.minX, y: 0, width: area.width, height: headerHeight)
        // The page scrolls under the header; in a row, under the sections too.
        let top = arrangement == .row ? area.minY : headerHeight
        scroll.frame = NSRect(x: area.minX, y: top, width: area.width, height: max(0, bounds.height - top))
        let span = contentSpan(in: area.width)
        // Rows have no card now, so their text sits a group's padding in: the title and search line up with it.
        header.contentFrame = (span.x + Tokens.Page.groupPad, span.x + span.width - Tokens.Page.groupPad)
        // With no column to carry it, the wordmark heads the pane's own title.
        refreshTitle()
        placeProfilePicker(arrangement)
        settingSearch.tint = Brand.Theme.for(self).accent
        // The sections are laid out for the height in view; what still doesn't fit scrolls. Their document is as
        // tall as they are and no taller, so it only ever scrolls when they don't fit.
        let sectionsBottom = layoutColumn(arrangement, in: columnFrame.size)
        column.frame = NSRect(x: 0, y: 0, width: columnFrame.width, height: arrangement == .row ? columnFrame.height : ceil(sectionsBottom))
        // The pane's rows depend only on the width, so a change of height leaves them be, instead of rebuilding
        // every row (Shortcuts has about a hundred).
        paneWidth = area.width
        if paneWidth != laidOutWidth { layoutDocument() }
    }

    /// The width the pane has for its rows: the scroll view's, as the last layout placed it.
    private var paneWidth: CGFloat = 0
    /// The width the rows were last laid out for; -1 has the next layout do them again.
    private var laidOutWidth: CGFloat = -1

    /// The header's title: the chosen section, or "results" while a search goes through all of them (the column
    /// already says "settings").
    private func refreshTitle() {
        paneTitle.title = isSearching ? String(localized: "Results", comment: "Title of Settings while it shows what Find a setting found.") : pane.title
        header.needsLayout = true
    }

    @objc private func scrolled() {
        header.showsEdge = scroll.contentView.bounds.minY > 0
    }

    /// Lays the sections out down `column` and returns where the last one ends.
    @discardableResult
    private func layoutColumn(_ arrangement: Arrangement, in room: NSSize) -> CGFloat {
        columnTitle.isHidden = arrangement != .column
        items.forEach { $0.isCompact = arrangement != .column }
        // With names beside them, the sections about one profile stand under a heading and the menu that chooses it;
        // as symbols alone they follow the others, and the menu is beside the search (`placeProfilePicker`).
        let grouped = arrangement == .column && columnHasProfiles
        profileHeading.isHidden = !grouped
        // Each group's heading shows only with names beside the symbols; as symbols alone, the gaps say it.
        let headed = arrangement == .column
        groupHeadings.values.forEach { $0.isHidden = !headed }
        // A heading longer than the column, as in a longer language, wraps onto a second line.
        let headingWidth = room.width - Tokens.Page.gutter * 2
        // The heading and the menu take about two sections' room.
        let count = CGFloat(items.count + (grouped ? 2 : 0))
        // A small gap before each group after the first, no label: how System Settings sets its groups apart.
        let gaps = CGFloat(items.filter { groupStarts.contains($0.pane) }.count)
        let gap = arrangement == .row ? Tokens.Space.x2 : Tokens.Space.x3
        // In the row they shrink to fit, rather than run off the page's edge.
        let side = arrangement == .row ? min(Tokens.Space.x10, floor((room.width - Tokens.Space.x2 * 2 - gaps * gap) / count)) : Tokens.Space.x10
        // Down the column, a short page (a small window) takes some height off each section, never below a control's,
        // so all of them fit under the title.
        let top = Tokens.Page.headerHeight + Tokens.Space.x1
        func height(_ tallest: CGFloat) -> CGFloat {
            let headings = headed ? groupHeadings.values.map { $0.height(forWidth: headingWidth) + Tokens.Space.x1 }.reduce(0, +) : 0
            return max(Tokens.Page.controlHeight, min(tallest, floor((room.height - top - Tokens.Space.x2 - gaps * gap - headings) / count) - 2))
        }
        var bottom: CGFloat = 0
        switch arrangement {
        case .column:
            // The title sits where History's does; the sections' text lines up under it, their fills reaching past.
            let gutter = Tokens.Page.gutter, inset = Tokens.Page.rowInset
            columnTitle.frame = NSRect(x: gutter, y: Tokens.Page.headerTop, width: room.width - gutter * 2, height: Tokens.Page.controlHeight)
            let rowHeight = height(Tokens.Page.rowHeight)
            var y = top
            for item in items {
                if grouped, item.pane == SettingsPane.perProfile.first {
                    y += Tokens.Space.x3
                    profileHeading.frame = NSRect(x: gutter - Label.inset, y: y, width: room.width - gutter * 2, height: profileHeading.lineHeight)
                    y = profileHeading.frame.maxY + Tokens.Space.x2
                    profilePicker.frame = NSRect(x: gutter - inset, y: y, width: room.width - (gutter - inset) * 2, height: Tokens.Page.controlHeight)
                    y = profilePicker.frame.maxY + Tokens.Space.x2
                }
                if groupStarts.contains(item.pane) { y += gap }
                if let heading = groupHeadings[item.pane] {
                    heading.fitLines(headingWidth)
                    heading.frame = NSRect(x: gutter - Label.inset, y: y, width: headingWidth, height: heading.height(forWidth: headingWidth))
                    y = heading.frame.maxY + Tokens.Space.x1
                }
                item.frame = NSRect(x: gutter - inset, y: y, width: room.width - (gutter - inset) * 2, height: rowHeight)
                y += rowHeight + 2
            }
            bottom = y + Tokens.Space.x2
        case .rail:
            let rowHeight = height(side)
            var y = top
            for item in items {
                if groupStarts.contains(item.pane) { y += gap }
                item.frame = NSRect(x: (room.width - side) / 2, y: y, width: side, height: rowHeight)
                y += rowHeight + 2
            }
            bottom = y + Tokens.Space.x2
        case .row:
            // Spread evenly across, but never further apart than the rail has them.
            let spacing = min(Tokens.Space.x2, max(0, (room.width - Tokens.Space.x4 * 2 - side * count - gaps * gap) / (count - 1)))
            let total = side * count + spacing * (count - 1) + gaps * gap
            var x = max(0, round((room.width - total) / 2))
            for item in items {
                if groupStarts.contains(item.pane) { x += gap }
                item.frame = NSRect(x: x, y: (room.height - side) / 2, width: side, height: side)
                x += side + spacing
            }
        }
        moveSectionSelection(animated: false)
        return bottom
    }

    private func moveSectionSelection(animated: Bool) {
        sectionSelection.tint = Brand.Theme.for(self).accent
        sectionSelection.move(to: items.first { $0.isSelected }?.frame ?? .zero, animated: animated)
    }
    /// Opens a pane.
    func show(_ pane: SettingsPane) {
        let pane = pane.shown(manyProfiles: Library.shared.hasManyProfiles)
        self.pane = pane
        extensionToShow = nil
        settingSearch.stringValue = ""
        buildIfNeeded([pane])
        items.forEach { $0.isSelected = $0.pane == pane }
        moveSectionSelection(animated: true)
        // Opened from a search or a link while the column is scrolled: the chosen section comes into view.
        if let item = items.first(where: { $0.isSelected }) { column.scrollToVisible(item.frame.insetBy(dx: 0, dy: -Tokens.Space.x2)) }
        refreshTitle()
        if showsWebsiteData { reloadPrivacy(); reloadListedSiteData() }
        readSoon([pane])
        if pane == .shortcuts { readShortcuts() }
        if pane == .extensions { findAppExtensions() }
        layoutDocument()
        documentView.scroll(.zero)
    }

    /// A section picked in the column.
    private func pick(_ pane: SettingsPane) {
        guard pane != self.pane || isSearching else { return }
        show(pane)
        onPaneChange?(pane)
    }

    /// Shown again (its tab chosen, or moved to another window): what may have changed elsewhere is read afresh.
    override func viewDidMoveToWindow() {
        let timing = SettingsTiming.begin("viewDidMoveToWindow"); defer { timing.end() }
        super.viewDidMoveToWindow()
        needsDisplay = true
        if let keyToken { NotificationCenter.default.removeObserver(keyToken) }
        keyToken = nil
        guard let window else { return }
        paintedHue = Brand.Theme.for(self).hue
        keyToken = NotificationCenter.default.addObserver(forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        layingOutOnce {
            refresh()
            // A profile made or removed while this tab wasn't showing.
            followProfiles()
            reloadSpaces()
            reloadProfiles()
            reloadExtensions()
            reloadBlocking()
            reloadPasswords()
            reloadTranslation()
            // An answer about handing off may have been given in another tab.
            if isBuilt(.downloads) { reloadDownloadRules() }
            if showsWebsiteData { reloadPrivacy(); reloadListedSiteData() }
            layoutDocument()
        }
    }

    /// Its picture, for the tab's preview and switcher. Shadows are off while it's taken: `cacheDisplay` blurs each on the CPU (#379).
    func snapshot() -> NSImage? {
        guard bounds.width > 0, bounds.height > 0, let rep = bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
        let shadowed = Self.shadowedLayers(in: self)
        let opacities = shadowed.map(\.shadowOpacity)
        Tokens.Motion.withoutAnimation {
            shadowed.forEach { $0.shadowOpacity = 0 }
            cacheDisplay(in: bounds, to: rep)
            zip(shadowed, opacities).forEach { $0.shadowOpacity = $1 }
        }
        let image = NSImage(size: bounds.size)
        image.addRepresentation(rep)
        return image
    }

    /// Every layer with a shadow, walking views as well as sublayers.
    static func shadowedLayers(in view: NSView) -> [CALayer] {
        func all(_ layer: CALayer) -> [CALayer] { [layer] + (layer.sublayers ?? []).flatMap(all) }
        return (view.layer.map(all) ?? []).filter { $0.shadowOpacity > 0 } + view.subviews.flatMap(shadowedLayers)
    }

    // MARK: The profile shown

    /// The profile chosen in the menu, for as long as Settings stays open. Nil: the one of the space it's used in.
    private var chosenProfile: UUID?
    /// The profile whose things the sections about one profile show: the one chosen in the menu, else the one of
    /// the space the window is on. One that's removed gives way to that space's again.
    private var profile: Profile {
        if let chosenProfile, Library.shared.directory.profile(chosenProfile) != nil { return Profiles.shared.profile(chosenProfile) }
        return browser?.tabManager.profile ?? Profiles.shared.default
    }
    /// Its name, as headings say it.
    private var profileName: String { Library.shared.directory.profile(profile.id)?.displayName ?? "" }
    private var hasManyProfiles: Bool { Library.shared.hasManyProfiles }
    /// Chooses that profile, once there's more than one: under its heading in the column, or beside the search
    /// when the column is only symbols.
    private let profilePicker = DropdownButton()
    /// The profiles as its menu lists them.
    private var pickerIDs: [UUID] = []

    private func refreshProfilePicker() {
        pickerIDs = ProfileChoice.fill(profilePicker, selected: profile.id)
        profilePicker.setAccessibilityLabel(ProfileChoice.label)
    }

    private func choseProfile(at index: Int) {
        guard pickerIDs.indices.contains(index) else { return }
        choose(profile: pickerIDs[index])
    }

    /// Shows a profile's things: chosen in the menu, or the one of the space Settings was asked for in.
    func choose(profile id: UUID) {
        guard id != profile.id, Library.shared.directory.profile(id) != nil else { return }
        chosenProfile = id
        profileChanged()
    }

    /// Extensions, with this extension's box open and in view: where its menu's "Wants Access" item goes (#688).
    func showExtension(_ id: String) {
        let key = "extension \(id)"
        folds[key] = true
        show(.extensions)
        reloadExtensions()
        extensionToShow = key
        DispatchQueue.main.async { [weak self] in self?.scrollToAskedExtension() }
    }

    /// The extension asked for, until its box has been scrolled to: the list may still have to be read.
    private var extensionToShow: String?

    private func scrollToAskedExtension() {
        guard let key = extensionToShow, isRead(.extensions) else { return }
        extensionToShow = nil
        guard let box = extensionsGroup.rows.lazy.compactMap({ $0 as? FoldBox }).first(where: { $0.key == key }) else { return }
        documentView.layoutSubtreeIfNeeded()
        box.scrollToVisible(box.bounds)
    }

    /// Another profile is the one shown: everything that's about one profile is read again.
    private func profileChanged() {
        layingOutOnce {
            refreshProfilePicker()
            reloadExtensions()
            reloadBlocking()
            if showsWebsiteData { reloadPrivacy(); reloadListedSiteData() }
            reloadPasswords()
            followShownProfile()
            layoutDocument()
        }
    }

    /// The sections, in the column. Built again when a second profile is made or the last other one goes.
    private func buildColumn() {
        items.forEach { $0.removeFromSuperview() }
        let many = hasManyProfiles
        let sections = SettingsPane.column(manyProfiles: many)
        columnHasProfiles = many
        groupStarts = SettingsPane.groupStarts(manyProfiles: many)
        groupHeadings.values.forEach { $0.removeFromSuperview() }
        groupHeadings = Dictionary(uniqueKeysWithValues: SettingsPane.headings(manyProfiles: many).map { heading in
            let label = Label.groupHeading(heading.title)
            label.wrapWhenLong()
            column.addSubview(label)
            return (heading.pane, label)
        })
        items = (sections.shared + sections.profile).map { pane in
            let item = SectionItem(pane)
            item.drawsSelection = false
            item.isSelected = pane == self.pane
            item.onClick = { [weak self] _ in self?.pick(pane) }
            column.addSubview(item)
            return item
        }
        if profileHeading.superview == nil { column.addSubview(profileHeading) }
    }

    /// Where the menu is: in the column under its heading, beside the search when the column has no room for it,
    /// nowhere with a single profile.
    private func placeProfilePicker(_ arrangement: Arrangement) {
        let inColumn = columnHasProfiles && arrangement == .column
        let inHeader = columnHasProfiles && !inColumn
        // Beside the search there's room for the profile's tile, not its name too: the section's title comes first.
        profilePicker.showsPictureOnly = inHeader
        if inColumn, profilePicker.superview !== column { header.trailing = [settingSearch]; column.addSubview(profilePicker) }
        if inHeader, profilePicker.superview !== header { header.trailing = [profilePicker, settingSearch] }
        if !columnHasProfiles, profilePicker.superview != nil { header.trailing = [settingSearch]; profilePicker.removeFromSuperview() }
    }

    /// A profile made, renamed or removed while Settings is open.
    private func profilesChanged() {
        layingOutOnce {
            followProfiles()
            if showsWebsiteData { reloadPrivacy(); reloadListedSiteData() }
            reloadPasswords()
            layoutDocument()
        }
    }

    /// The column and the menu as the profiles are now: grouped or not, the profile chosen still there.
    private func followProfiles() {
        if chosenProfile.map({ Library.shared.directory.profile($0) == nil }) == true { chosenProfile = nil }
        if columnHasProfiles != hasManyProfiles {
            buildColumn()
            // Website Data went back into Privacy with the last other profile.
            let shown = pane.shown(manyProfiles: hasManyProfiles)
            if shown != pane { show(shown); onPaneChange?(shown) }
            needsLayout = true
        }
        refreshProfilePicker()
        followShownProfile()
    }

    /// The proxy, the download rules' answers and the trusted certificates, read again only for another profile: the
    /// library changes often, and what's being typed or dragged there stays.
    private func followShownProfile() {
        let id = profile.id
        if isBuilt(.network), proxyRows.profile != id { proxyRows.show(profile: id) }
        if isBuilt(.downloads), downloadRulesProfile != id { reloadDownloadRules() }
        if isBuilt(.developer), certificatesProfile != id { reloadTrustedCertificates() }
    }

    /// Whether what websites keep shows, which is read when it's looked at: in its section, or found by Find a setting.
    private var showsWebsiteData: Bool { pane == .privacy || pane == .websiteData || isSearching }

    /// The browser window it's in, for what it opens there (History, the Chrome Web Store).
    private var browser: BrowserWindowController? {
        (window?.windowController as? BrowserWindowController) ?? WindowManager.shared.keyController ?? WindowManager.shared.controllers.first
    }

    // MARK: Reading a section's rows

    /// The sections whose rows were read from disk, WebKit or the extension host. Each is read the first time it's
    /// shown or searched, after the page has drawn, so opening Settings waits for none of them (#357).
    private var readSections: Set<SettingsPane> = []
    /// Sections asked for and not read yet.
    private var sectionsToRead: Set<SettingsPane> = []
    private var readIsQueued = false

    /// Privacy and Website Data are read together: one list makes both.
    private static func readKey(_ pane: SettingsPane) -> SettingsPane { pane == .websiteData ? .privacy : pane }

    private func isRead(_ pane: SettingsPane) -> Bool { readSections.contains(Self.readKey(pane)) }

    /// Reads these sections' rows once the page has drawn.
    private func readSoon(_ panes: [SettingsPane]) {
        sectionsToRead.formUnion(panes.map(Self.readKey).filter { !readSections.contains($0) })
        if !sectionsToRead.isEmpty { needsDisplay = true }
    }

    /// Reads the sections asked for, then lays the page out again, its scroll kept.
    private func readWaitingSections() {
        readIsQueued = false
        let panes = sectionsToRead
        sectionsToRead = []
        guard !panes.isEmpty else { return }
        readSections.formUnion(panes)
        let timing = SettingsTiming.begin("readSections"); defer { timing.end() }
        layingOutOnce {
            for pane in SettingsPane.allCases where panes.contains(pane) {
                switch pane {
                case .general: reloadWebApps()
                case .spaces: reloadSpaces()
                case .profiles: reloadProfiles()
                case .extensions: reloadExtensions()
                case .privacy: reloadPrivacy(); reloadListedSiteData()
                default: break
                }
            }
            layoutDocument()
        }
        scrollToAskedExtension()
    }

    private func counted(_ read: String) {
        #if DEBUG
        debugReads[read, default: 0] += 1
        #endif
    }

    // MARK: Groups

    private func reloadExtensions() {
        guard isRead(.extensions) else { return }
        let timing = SettingsTiming.begin("reloadExtensions"); defer { timing.end() }
        counted("extensions")
        extensionsGroup.removeAllRows()
        defer { if pane == .extensions || isSearching { layoutDocument() } }
        guard #available(macOS 15.4, *) else { return }
        listAppExtensions()
        let installed = profile.extensions.installed.sorted {
            ($0.value.displayName ?? $0.key).localizedCaseInsensitiveCompare($1.value.displayName ?? $1.key) == .orderedAscending
        }
        if installed.isEmpty {
            let get = PillButton(title: String(localized: "Get Extensions", comment: "Button in Settings › Extensions: opens a menu of the Chrome Web Store, Firefox Add-ons and Apple's list of Safari extensions."), style: .prominent)
            // Its menu opens as the press goes down, as a pop-up button's does.
            get.clicksOnMouseDown = true
            get.onClick = { [weak self, weak get] _ in if let get { self?.showGetExtensionsMenu(from: get) } }
            let fromFile = PillButton(title: String(localized: "Install from File…", comment: "Button in Settings › Extensions: installs an extension from a folder, a Firefox package file (.xpi) or a Chrome one (.crx) on this Mac."), style: .quiet)
            fromFile.onClick = { [weak self] _ in self?.loadUnpacked() }
            extensionsGroup.add(SettingsEmptyBlock(symbol: "puzzlepiece.extension",
                                                   title: String(localized: "No extensions yet", comment: "Title of Settings › Extensions when no extension is installed."),
                                                   text: String(localized: "Find one in the Chrome Web Store or Firefox Add-ons and choose Add to Zigzag.", comment: "Explanation under “No extensions yet” in Settings › Extensions. Firefox Add-ons is addons.mozilla.org."),
                                                   primary: get, secondary: fromFile))
        }
        extensionCount = installed.count
        for (id, ext) in installed { extensionsGroup.add(extensionFold(id: id, ext: ext, in: installed.count)) }
        // What your other profiles have that this one doesn't, to add without another trip to the store. Read from
        // each package, not from the other profile's running extensions: looking here starts none of them.
        let here = profile, has = Set(here.installs.installedIDs)
        let offered = Array(Set(Profiles.shared.all.filter { $0 !== here }.flatMap { $0.installs.installedIDs }).subtracting(has)).sorted()
        let listed = OtherProfilesKey(profile: here.id, ids: offered)
        // Another profile's rows never stand under this one's name while its own are read.
        if otherProfilesListing.shown?.profile != here.id {
            otherProfilesGroup.removeAllRows()
            otherProfilesListing.forget()
        }
        if offered.isEmpty {
            otherProfilesTask?.cancel()
            otherProfilesGroup.removeAllRows()
            otherProfilesListing.show(listed)
        } else if otherProfilesListing.needs(listed) {
            // Each package is read for its name and icon, which takes a moment. The rows showing stay until the new
            // ones are in, and the same extensions asked for again (any extension's change brings us here) read nothing.
            otherProfilesTask?.cancel()
            otherProfilesTask = Task { @MainActor [weak self] in
                var rows: [FormRow] = []
                for id in offered {
                    guard let folder = ExtensionStore.packageDirectory(for: id),
                          let ext = try? await ExtensionLoader.load(folder) else { continue }
                    let add = PillButton(title: String(localized: "Add", comment: "Button on an extension another profile has, in Settings › Extensions: adds it to the profile shown."))
                    add.onClick = { [weak self] _ in Task { await ExtensionStore.add(id, to: here); self?.reloadExtensions() } }
                    rows.append(FormRow(title: ext.displayName ?? id,
                                        detail: String(localized: "Starts fresh here: nothing it stored in another profile comes along.", comment: "Under an extension another profile has, in Settings › Extensions."),
                                        icon: ext.icon(for: NSSize(width: 24, height: 24)), control: add))
                }
                guard let self, !Task.isCancelled, self.otherProfilesListing.arrived(listed) else { return }
                self.otherProfilesGroup.removeAllRows()
                rows.forEach(self.otherProfilesGroup.add)
                if self.pane == .extensions || self.isSearching { self.layoutDocument() }
            }
        }
    }

    /// An extension as a box in a list of `count`: its row heads it, its settings are inside (#368).
    @available(macOS 15.4, *)
    private func extensionFold(id: String, ext: WKWebExtension, in count: Int) -> FoldBox {
        let name = ext.displayName ?? id
        var rows: [FormRow] = []
        // Only while the feature is on: a switch under every extension is a lot of rows for a door most people
        // never open, and the master switch in Privacy reads as the one place it starts.
        if LocalReceivers.isEnabled {
            let row = localReceiversRow(id: id)
            row.keywords = name
            rows.append(row)
        }
        // Only for one that asks to read and change sites.
        if !ext.allRequestedMatchPatterns.isEmpty {
            rows += ExtensionSiteAccessRows.make(id: id, name: name, installs: profile.installs,
                                                 declared: ext.allRequestedMatchPatterns.map(\.string).sorted(),
                                                 add: { [weak self] list in
                                                     guard let self else { return }
                                                     ExtensionSiteAccessRows.addSite(id: id, name: name, installs: self.profile.installs, in: self,
                                                                                      added: { self.siteAccessChanged($0) }, list: list)
                                                 },
                                                 changed: { [weak self] in self?.siteAccessChanged($0) })
        }
        rows.append(ExtensionPrivateRow.make(id: id, name: name, installs: profile.installs))
        // Its commands' keys are changed with Zigzag's own, in Settings › Shortcuts.
        if let commands = profile.extensions.context(for: id)?.commands, !commands.isEmpty {
            let change = PillButton(title: String(localized: "Change…", comment: "Button beside an extension's Keyboard Shortcuts in Settings › Extensions: opens Settings › Shortcuts, where its keys are."))
            change.onClick = { [weak self] _ in
                // Its own box, open, among the shortcuts.
                self?.folds["shortcuts extension \(id)"] = true
                self?.show(.shortcuts)
                self?.reloadShortcuts()
                self?.layoutDocument()
            }
            let row = FormRow(title: String(localized: "Keyboard Shortcuts", comment: "A row in an extension's box in Settings › Extensions: its commands' keys."),
                              detail: Self.shortcutsSummary(commands.count), control: change)
            row.keywords = [name, String(localized: "shortcut", comment: "A word that finds keyboard shortcuts with Find a setting in Settings. Not shown.")].joined(separator: " ")
            rows.append(row)
        }
        return fold("extension \(id)", header: extensionRow(id: id, ext: ext), rows: rows, in: count)
    }

    #if DEBUG
    var debugProxyRows: ProxySettingsRows { proxyRows }
    @available(macOS 15.4, *)
    func debugExtensionFold(id: String, ext: WKWebExtension, in count: Int) -> FoldBox { extensionFold(id: id, ext: ext, in: count) }
    #endif

    /// An extension's site access changed here: the front page, if it's on a site that changed, loads again, as from
    /// the address menu. Nil is every site.
    private func siteAccessChanged(_ site: String?) {
        if let tabs = browser?.tabManager, tabs.profile === profile, let tab = tabs.selectedTab, let front = SiteRoutes.site(of: tab.url),
           site.map({ SiteRoutes.covers($0, front) }) ?? true {
            tab.reload()
        }
        reloadExtensions()
    }

    /// Looks through the apps in Applications for extensions that come inside them, off the main thread, then lists
    /// them. When the Extensions page opens, and only then.
    private func findAppExtensions() {
        appExtensionsTask?.cancel()
        appExtensionsTask = Task { @MainActor [weak self] in
            let found = await Task.detached(priority: .utility) { AppBundledExtensions.find() }.value
            guard let self, !Task.isCancelled else { return }
            self.appExtensionsFound = found
            if #available(macOS 15.4, *) { self.listAppExtensions() }
        }
    }

    /// From Apps on This Mac: what was found, less what this profile has installed already, each with Install. Read
    /// from each folder for its name and icon; the rows showing stay until the new ones are in.
    @available(macOS 15.4, *)
    private func listAppExtensions() {
        let here = profile, has = Set(here.installs.installedIDs)
        let offered = appExtensionsFound.filter { !has.contains(ExtensionStore.unpackedID(for: $0.folder)) }
        let key = offered.map(\.folder.path)
        if offered.isEmpty {
            appExtensionsGroup.removeAllRows()
            appExtensionsListing.show(key)
            return
        }
        guard appExtensionsListing.needs(key) else { return }
        Task { @MainActor [weak self] in
            var rows: [FormRow] = []
            for found in offered {
                guard let ext = try? await ExtensionLoader.load(found) else { continue }
                let install = PillButton(title: String(localized: "Install", comment: "Button on an extension that comes inside an app, in Settings › Extensions › From Apps on This Mac."))
                install.onClick = { [weak self] _ in self?.install(found) }
                rows.append(FormRow(title: ext.displayName ?? found.appName, detail: found.detail,
                                    icon: ext.icon(for: NSSize(width: 24, height: 24)), control: install))
            }
            guard let self, self.appExtensionsListing.arrived(key) else { return }
            self.appExtensionsGroup.removeAllRows()
            rows.forEach(self.appExtensionsGroup.add)
            if self.pane == .extensions || self.isSearching { self.layoutDocument() }
        }
    }

    /// Installs an extension from its host app, read in place so app updates update it. Shows its permissions first, as
    /// for store installs.
    private func install(_ found: AppBundledExtensions.Found) {
        let profile = profile
        confirmUnpacked(found.folder, from: found.appName) { [weak self] in
            if await ExtensionStore.loadUnpacked(found.folder, in: profile) == nil, let host = self {
                ConfirmSheet.notice(in: host, title: String(localized: "Couldn’t load this extension", comment: "Title of the notice when an unpacked extension can't load."),
                                    message: String(localized: "\(found.appName) may have changed or moved. Open it once, then try again.",
                                                    comment: "Message of the notice when an extension that comes inside an app can't install. The placeholder is the app, like StopTheMadness Pro."))
            }
            self?.reloadExtensions()
        }
    }

    /// Confirms an unpacked extension: its permissions, Add or Cancel. Unreadable ones go straight to the load error.
    /// An .appex's sheet adds one honest line: Safari's own scripting calls may not be here.
    private func confirmUnpacked(_ folder: URL, from appName: String?, install: @escaping @MainActor () async -> Void) {
        // Only on Settings' own window, never another (private, another profile's).
        guard #available(macOS 15.4, *), let window, let host = window.contentView else { return }
        Task { @MainActor in
            guard let (info, report) = await ExtensionStore.reviewUnpacked(folder) else { await install(); return }
            let content = ExtensionSheet.Content(
                icon: info.icon(for: NSSize(width: 40, height: 40)),
                title: info.displayName.map { String(localized: "Add \($0)?", comment: "Title of the sheet that asks before adding an extension. The name is the extension's.") }
                    ?? String(localized: "Add this extension?", comment: "Title of the sheet that asks before adding an extension that has no name."),
                subtitle: appName.map { String(localized: "Comes inside \($0) on this Mac", comment: "Under the title of the sheet that asks before adding an extension that comes inside an app. The placeholder is the app, like StopTheMadness Pro.") }
                    ?? String(localized: "From a folder on this Mac", comment: "Under the title of the sheet that asks before adding an extension from a folder (Install from Folder in Settings › Extensions)."),
                heading: String(localized: "It will be able to", comment: "Heading over the list of what an extension can do, in the sheet that asks before adding it."),
                report: report,
                confirm: String(localized: "Add Extension", comment: "Button that adds the extension, in the sheet that asks first."),
                cancel: String(localized: "Cancel", comment: "Button that closes a sheet without doing anything."),
                note: ExtensionLoader.isAppex(folder)
                    ? String(localized: "Safari-only parts of this extension may not work in Zigzag.", comment: "In the sheet that asks before adding a Safari web extension found inside an app: a limit, that Safari's own scripting calls may be missing.")
                    : nil)
            guard let window = self.window else { return }
            window.makeKeyAndOrderFront(nil)
            let confirmed = { Task { @MainActor in await install() } }
            if let controller = window.windowController as? BrowserWindowController {
                ExtensionSheet.present(content, in: controller, onConfirm: { _ = confirmed() })
            } else {
                ExtensionSheet.present(content, over: host, onConfirm: { _ = confirmed() })
            }
        }
    }

    /// What a package's record says about where it came from, beyond its version: a Firefox package says it is one, and
    /// so does a Safari web extension, whose Safari-only parts don't run here. Its gecko ID and its signature file tell
    /// the person nothing they can act on, and a signature file's presence isn't a verification, so neither is said. A
    /// Chrome package adds nothing, as it always has, unless it came from a .crx file.
    static func packageKindDetail(_ id: String) -> [String] {
        guard ExtensionStore.package(id) != nil else { return [] }
        if ExtensionStore.isFromFile(id), ExtensionStore.kind(of: id) == .chromium {
            return [String(localized: "From a file", comment: "Under an extension's name in Settings › Extensions: it was installed from a .crx file, so Zigzag doesn't update it from the Chrome Web Store.")]
        }
        guard let detail = ExtensionStore.kind(of: id).installedDetail else { return [] }
        return [detail]
    }

    @available(macOS 15.4, *)
    private func extensionRow(id: String, ext: WKWebExtension) -> FormRow {
        var controls: [NSView] = []
        if ExtensionStore.needsApproval(id) {
            let review = PillButton(title: String(localized: "Review Update", comment: "Button on an extension's row in Settings › Extensions, when its update asks for more access."))
            review.onClick = { [weak self] _ in
                guard let controller = self?.browser else { return }
                controller.window?.makeKeyAndOrderFront(nil)
                controller.reviewExtensionUpdate(id)
            }
            controls.append(review)
        }
        if ExtensionStore.isUnpacked(id) {
            let reload = IconButton(symbol: "arrow.clockwise", size: .compact, toolTip: String(localized: "Reload from Its Folder", comment: "Tooltip of the reload button on an unpacked extension's row in Settings › Extensions."))
            reload.onClick = { _ in Task { await ExtensionStore.reloadUnpacked(id) } }
            controls.append(reload)
        }
        let remove = IconButton(symbol: "trash", size: .compact,
                                toolTip: String(localized: "Remove from Zigzag", comment: "The Chrome Web Store's own button once an extension is in, and the tooltip of the trash button on an extension's row in Settings › Extensions."))
        remove.onClick = { [weak self] _ in if let self { ConfirmSheet.removeExtension(id: id, name: ext.displayName, from: self.profile, in: self) } }
        controls.append(remove)
        let installs = profile.installs
        let toggle = Toggle(isOn: installs.isEnabled(id))
        toggle.setAccessibilityLabel(ext.displayName ?? id)
        toggle.onChange = { on in installs.setEnabled(id, on) }
        controls.append(toggle)
        let stack = NSStackView(views: controls)
        stack.spacing = Tokens.Space.x2

        // What matters about it at a glance, as one plain sentence.
        var detail: [String] = [ext.version.map { String(localized: "Version \($0)", comment: "An extension's version, under its name in Settings › Extensions.") } ?? ""]
            .filter { !$0.isEmpty }
        if let path = ExtensionStore.package(id)?.unpackedPath {
            if let app = AppBundledExtensions.app(containing: path) {
                detail.append(String(localized: "From \(app)", comment: "Under an extension's name in Settings › Extensions: it was installed from inside an app on this Mac, like StopTheMadness Pro."))
            } else {
                detail.append(String(localized: "Unpacked", comment: "Under an extension's name in Settings › Extensions: it was loaded from a folder."))
            }
        }
        if ExtensionStore.needsApproval(id) {
            detail.append(String(localized: "Update wants more access", comment: "Under an extension's name in Settings › Extensions."))
        }
        // A Firefox package adds one word, "Firefox"; a Chrome one adds nothing. Neither its gecko ID nor its
        // signature file is shown.
        detail += Self.packageKindDetail(id)
        // The features it asks for that Zigzag lacks, named right in the row rather than counted: "2 features"
        // says something is missing without saying what.
        var summary = detail.isEmpty ? "" : Words.list(detail)
        if let manifest = ExtensionStore.manifest(for: id) {
            // The lines only: the overlay is decoded once, behind ExtensionCompatibility.shared, and each row does
            // not build a whole report for them.
            let limits = ExtensionReport.limits(for: ext, manifest: manifest, id: id, firefox: ExtensionStore.kind(of: id) == .firefox)
            if let first = limits.first {
                let names = Words.list([first.text] + limits.dropFirst().map { Words.lowercasedForList($0.text) })
                let note = String(localized: "\(names) won’t work in Zigzag.",
                                  comment: "Under an extension's name in Settings › Extensions, after its version: the features it uses that Zigzag lacks, like “Side panel and notifications won’t work in Zigzag.”")
                summary = summary.isEmpty ? note : summary + "\n" + note
            }
        }
        let row = FormRow(title: ext.displayName ?? id, detail: summary, icon: ext.icon(for: NSSize(width: 24, height: 24)) ?? SettingsIcon.symbol("puzzlepiece.extension"), control: stack)
        row.revealsOnHover(remove)
        return row
    }

    /// Its own switch, indented under it: a grant the person gives one extension, with the reason in plain words.
    private func localReceiversRow(id: String) -> FormRow {
        let installs = profile.installs
        let toggle = Toggle(isOn: installs.localReceivers(id))
        toggle.setAccessibilityLabel(String(localized: "Let this extension reach apps on this Mac",
                                            comment: "Accessibility label of the apps-on-this-Mac switch under an extension in Settings › Extensions."))
        // Read where each call is made, so the switch takes effect at once: nothing to reload.
        toggle.onChange = { on in installs.setLocalReceivers(on, for: id) }
        let row = FormRow(title: String(localized: "Apps on This Mac",
                                        comment: "A switch under an extension in Settings › Extensions: its own code may reach a program listening on this Mac."),
                          detail: String(localized: "Lets this extension’s own code read what a program listening on this Mac answers, over loopback only. Without it, the program’s own CORS rules decide. Off until you turn it on.",
                                         comment: "Explanation under the apps-on-this-Mac switch on an extension’s row in Settings › Extensions. CORS is a web API name: keep it as it is."),
                          control: toggle)
        row.isIndented = true
        return row
    }

    private func loadUnpacked() {
        guard #available(macOS 15.4, *), let window else { return }
        let panel = NSOpenPanel()
        panel.allowedContentTypes = ExtensionFilePicker.types
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Install", comment: "Button of the panel that installs an extension from a folder or a package file.")
        panel.message = String(localized: "Choose a folder that holds the extension’s manifest.json, a Chrome extension (.crx) or a Firefox extension (.xpi) file.",
                               comment: "Message of the panel that installs an extension from a folder, a .crx or a .xpi file. manifest.json, .crx and .xpi are file names.")
        let profile = profile
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            // A package is installed from its file; a folder as before.
            if ExtensionFilePicker.isPackage(url) { installPackageFile(url); return }
            if ExtensionStore.folderIsThemeOnly(url) { noticeCouldNotAdd(ExtensionStore.InstallError.theme.message); return }
            confirmUnpacked(url, from: nil) { [weak self] in
                if await ExtensionStore.loadUnpacked(url, in: profile) == nil, let host = self {
                    ConfirmSheet.notice(in: host, title: String(localized: "Couldn’t load this extension", comment: "Title of the notice when an unpacked extension can't load."),
                                        message: String(localized: "That folder needs a manifest.json that Zigzag can read. Choose the folder that holds it.",
                                                        comment: "Message of the notice when an unpacked extension can't load. manifest.json is a file name."))
                }
            }
        }
    }

    /// A picked or dropped `.xpi` or `.crx`: prepared as the store prepares a package, offered with its sheet, then added.
    func installPackageFile(_ url: URL) {
        guard #available(macOS 15.4, *), let host = window?.contentView else { return }
        ExtensionSheet.installFile(url, in: profile, over: host, onDone: { [weak self] in self?.reloadExtensions() })
    }

    /// Why a picked extension file couldn't be added, in the app's own words.
    private func noticeCouldNotAdd(_ message: String) {
        guard #available(macOS 15.4, *), let host = window?.contentView else { return }
        ExtensionSheet.noticeCouldNotAdd(message, over: host)
    }

    // MARK: Dropping a package on Settings › Extensions

    /// The one file dragged in, when Settings › Extensions is showing and it's a package Install from File takes.
    private func droppedPackage(_ info: NSDraggingInfo) -> URL? {
        guard pane == .extensions,
              let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
              urls.count == 1, let url = urls.first, ExtensionFilePicker.isPackage(url) else { return nil }
        return url
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation { droppedPackage(sender) == nil ? [] : .copy }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { droppedPackage(sender) == nil ? [] : .copy }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard let url = droppedPackage(sender) else { return false }
        installPackageFile(url)
        return true
    }

    /// The profiles there are, each with what it holds and the ways to change it. The first has no trash: there's
    /// always one profile.
    private func reloadProfiles() {
        guard isRead(.profiles) else { return }
        let timing = SettingsTiming.begin("reloadProfiles"); defer { timing.end() }
        profilesGroup.removeAllRows()
        let library = Library.shared
        var rows: [ProfileSettingsRow] = []
        for profile in library.profiles {
            var trash: IconButton?
            if !profile.isDefault {
                let delete = IconButton(symbol: "trash", size: .compact,
                                        toolTip: String(localized: "Delete Profile", comment: "Button of the sheet that deletes a profile, and tooltip of the trash button on a profile's row in Settings › Profiles."))
                delete.onClick = { [weak self] _ in if let self { ProfileSheets.confirmDelete(profile.id, in: self) } }
                trash = delete
            }
            let spaces = library.spaces(in: profile.id).count
            let extensions = Profiles.shared.profile(profile.id).installs.installedIDs.count
            // No "0 extensions": a profile without any lists only its spaces.
            let counts = Words.list([String(localized: "\(spaces) spaces", comment: "Under a profile's name in Settings › Profiles: how many spaces are on it.")]
                                    + (extensions == 0 ? [] : [String(localized: "\(extensions) extensions", comment: "Under a profile's name in Settings › Profiles: how many extensions it has.")]))
            let detail = profile.isHeadless
                ? Words.sentences(String(localized: "For AI apps in the background.", comment: "Under the name of the profile AI apps use in the background (AI Apps) in Settings › Profiles: what it's for."), counts)
                : counts
            // The whole row opens the sheet that renames it and changes its color.
            let row = ProfileSettingsRow(profile: profile, detail: detail, delete: trash) { [weak self] _ in if let self { ProfileSheets.edit(profile.id, in: self) } }
            // The first profile stays first; the others drag among themselves.
            if !profile.isDefault {
                row.onDragStart = { [weak self, weak row] event in
                    guard let self, let row else { return false }
                    return self.beginProfileDrag(row, event: event)
                }
            }
            profilesGroup.add(row)
            rows.append(row)
        }
        profileRows = rows
        layoutSubtreeIfNeeded()
        syncRowHover()
        if pane == .profiles || isSearching { layoutDocument() }
        reloadUnlisted()
    }

    /// Data on this Mac from a profile that's in no list: a Profiles.json put back from an older backup, or one
    /// that couldn't be read, leaves it. Shown so it can be made a profile again or deleted, never deleted unasked.
    private func reloadUnlisted() {
        guard isRead(.profiles) else { return }
        counted("orphans")
        Task { @MainActor [weak self] in
            let orphans = SettingsTiming.begin("orphans")
            let found = await Profiles.shared.orphans()
            orphans.end()
            // The same data as is listed: its rows stay as they are.
            guard let self, self.unlistedListing.shown != found else { return }
            self.showUnlisted(found)
        }
    }

    /// Past three, one folded box headed by how many, its rows made when it opens.
    private func showUnlisted(_ found: [UUID]) {
        unlistedListing.show(found)
        unlistedGroup.removeAllRows()
        if found.count > FoldStyle.openUpTo {
            let header = FormRow(title: String(localized: "Data from \(found.count) profiles that are no longer listed", comment: "Heads the folded list in Settings › Profiles of data left on this Mac by profiles in no list, there when more than three are listed: how many."),
                                 control: NSView())
            let words = [Self.unlistedRowTitle, Self.unlistedRowDetail].joined(separator: " ")
            unlistedGroup.add(fold("unlisted profiles", header: header, contents: words, in: found.count) { [weak self] in
                found.compactMap { self?.unlistedRow($0) }
            })
        } else {
            found.forEach { unlistedGroup.add(unlistedRow($0)) }
        }
        layoutSubtreeIfNeeded()
        if pane == .profiles || isSearching { layoutDocument() }
    }

    private static var unlistedRowTitle: String { String(localized: "Data from a profile that’s no longer listed", comment: "Title of a row in Settings › Profiles, for data left on this Mac by a profile that's in no list.") }
    private static var unlistedRowDetail: String { String(localized: "Extensions, sign-ins and history kept on this Mac", comment: "Under the title of a row in Settings › Profiles, for data left by a profile that's in no list.") }

    /// One profile's data in no list, with Restore and its trash.
    private func unlistedRow(_ id: UUID) -> FormRow {
        let restore = PillButton(title: String(localized: "Restore", comment: "Button in Settings › Profiles, on data left by a profile that's no longer listed: makes it a profile again."))
        restore.onClick = { [weak self] _ in
            Library.shared.restoreProfile(id, name: String(localized: "Restored Profile", comment: "Name a profile gets when it's made again from data left on this Mac. People can rename it."))
            self?.reloadProfiles()
        }
        let delete = IconButton(symbol: "trash", size: .compact,
                                toolTip: String(localized: "Delete", comment: "Tooltip of the trash button in Settings › Profiles, on data left by a profile that's no longer listed."))
        delete.onClick = { [weak self] _ in
            self?.confirm(title: String(localized: "Delete this profile’s data?", comment: "Title of the sheet that asks before deleting data left by a profile that's no longer listed."),
                          message: String(localized: "Its extensions and everything they hold, including any wallets, are deleted, along with its sign-ins, history and bookmarks. Make sure you have your recovery phrases. This can’t be undone.", comment: "Message of the sheet that asks before deleting data left by a profile that's no longer listed."),
                          action: String(localized: "Delete", comment: "Button of the sheet that deletes data left by a profile that's no longer listed.")) {
                Task { @MainActor in
                    await Profiles.shared.eraseOrphan(id)
                    self?.reloadUnlisted()
                }
            }
        }
        let stack = NSStackView(views: [delete, restore])
        stack.spacing = Tokens.Space.x2
        let row = FormRow(title: Self.unlistedRowTitle, detail: Self.unlistedRowDetail,
                          icon: NSImage(systemSymbolName: "questionmark.folder", accessibilityDescription: nil), control: stack)
        row.revealsOnHover(delete)
        return row
    }

    private func addRoute() {
        let library = Library.shared
        guard let spaceID = BrowserWindowController.undoTarget?.tabManager.currentSpaceID ?? library.spaces.first?.id else { return }
        guard let host = window?.contentView else { return }
        SiteRouteSheet.edit(.init(site: "", spaceID: spaceID), in: host, isNew: true)
    }

    private func reloadRoutes() {
        let library = Library.shared
        let rules = library.siteRoutes
        let existing = Dictionary(uniqueKeysWithValues: routeRows.map { ($0.id, $0.row) })
        routeRows = rules.enumerated().map { index, rule in
            let row = existing[rule.id] ?? SiteRouteRow(rule)
            row.refresh(rule, spaces: library.yourSpaces, number: index + 1)
            row.onDraftChange = { [weak self] in
                self?.updateRouteWarnings()
                self?.layoutDocument()
            }
            row.onSave = library.saveRoute
            row.onDragStart = { [weak self, weak row] event in
                guard let self, let row, !row.isEditing else { return false }
                return self.beginRouteDrag(row, event: event)
            }
            return (rule.id, row)
        }
        routesGroup.setRows([routeHint] + routeRows.map(\.row))
        updateRouteWarnings()
    }

    private func updateRouteWarnings() {
        let rows = routeRows.map(\.row)
        let rules = rows.map(\.ruleForValidation)
        for (row, result) in zip(rows, SiteRoutes.coverage(in: rules)) { row.setWarning(result.warning(in: rules)) }
    }

    private func reloadSpaces() {
        guard isRead(.spaces) else { return }
        let timing = SettingsTiming.begin("reloadSpaces"); defer { timing.end() }
        reloadRoutes()
        spacesGroup.removeAllRows()
        spaceRows = Library.shared.yourSpaces.map { space in
            let row = SpaceSettingsRow(space: space)
            row.onDragStart = { [weak self, weak row] event in
                guard let self, let row else { return false }
                return self.beginDrag(row, event: event)
            }
            spacesGroup.add(row)
            return row
        }
        layoutSubtreeIfNeeded()
        syncRowHover()
        if pane == .spaces || isSearching { layoutDocument() }
    }

    /// When a password-manager extension is on, Zigzag's own saving and filling start off, and say why.
    /// Block ads, and, while an ad blocker extension in the profile shown handles YouTube in Zigzag's place, which.
    #if DEBUG
    /// For the debug bridge: Block ads and trackers flipped, as a click on its switch does.
    func debugFlipBlocking() {
        blockingToggle.isOn.toggle()
        blockingToggle.onChange?(blockingToggle.isOn)
    }
    #endif

    /// One switch, off, and a briefing before it can be turned on. The same words are the site row's name, so the two
    /// places read as one feature.
    private func reloadLocalReceivers() {
        localReceiversGroup.removeAllRows()
        let toggle = Toggle(isOn: LocalReceivers.isEnabled)
        toggle.setAccessibilityLabel(String(localized: "Allow websites to reach apps on this Mac",
                                            comment: "Accessibility label of the master switch in Settings › Privacy."))
        let more = PillButton(title: String(localized: "What This Allows…",
                                            comment: "Button on the apps-on-this-Mac setting in Settings › Privacy: reopens the briefing."))
        more.onClick = { [weak self] _ in if let self { self.explainLocalReceivers(reason: nil) } }
        toggle.onChange = { [weak self, weak toggle] on in
            guard let self else { return }
            guard on else {
                LocalReceivers.isEnabled = false
                // The switches under the extensions go with it.
                self.reloadExtensions()
                return
            }
            // The knob has already moved; the setting follows only the acknowledgement.
            toggle?.isOn = LocalReceivers.isEnabled
            self.explainLocalReceivers(reason: { [weak self, weak toggle] in
                LocalReceivers.isEnabled = true
                toggle?.isOn = true
                self?.reloadExtensions()
            })
        }
        let controls = NSStackView(views: [more, toggle])
        controls.spacing = Tokens.Space.x2
        let row = FormRow(title: String(localized: "Allow websites to reach apps on this Mac",
                                        comment: "A setting in Settings › Privacy: the master switch for a site's scripts reaching a program listening on this Mac."),
                          detail: String(localized: "A site you turn this on for in Site Controls can talk to apps running on this Mac. Never to other devices on your network, and a page can’t turn it on by itself.",
                                         comment: "Explanation under the apps-on-this-Mac setting in Settings › Privacy."),
                          control: controls)
        row.keywords = String(localized: "localhost loopback local server app fetch websocket xmlhttprequest",
                              comment: "Words that find the apps-on-this-Mac setting with Find a setting. Not shown.")
        localReceiversGroup.add(row)
    }

    /// The briefing the master switch needs before it goes on. `reason` runs only after "I understand"; without one
    /// this is the row's link, read-only.
    private func explainLocalReceivers(reason: (() -> Void)?) {
        let message = String(localized: "Sites you turn this on for in Site Controls can use fetch, XMLHttpRequest and WebSocket to talk to apps running on this Mac.\n\nThey can’t reach other devices on your network, or load images, scripts or stylesheets from this Mac, and a page can’t turn this on by itself.\n\nSome apps don’t expect a website to talk to them, so a site you allow could use them in ways you didn’t want. Only allow sites you trust.\n\nTurn this setting on, then turn on each site in its Site Controls. Turning this setting off stops every site.",
                          comment: "The briefing shown before websites may reach apps on this Mac. fetch, XMLHttpRequest and WebSocket are API names: keep them as they are.")
        guard let reason else {
            ConfirmSheet.notice(in: self, title: String(localized: "Apps on This Mac", comment: "Title of the briefing about the apps-on-this-Mac setting."),
                                message: message)
            return
        }
        ConfirmSheet.show(in: self, title: String(localized: "Before You Allow This", comment: "Title of the briefing shown before the apps-on-this-Mac setting can be turned on."),
                          message: message,
                          confirmTitle: String(localized: "I Understand", comment: "Button that acknowledges the briefing and turns the setting on.")) { agreed in
            guard agreed else { return }
            reason()
        }
    }

    private func reloadBlocking() {
        guard isBuilt(.privacy) else { return }
        blockingGroup.removeAllRows()
        // EasyList's license asks for credit, and uBlock Origin's lists do the rest; this is where people look for what
        // does the blocking.
        var detail = String(localized: "Uses EasyList and EasyPrivacy, by the EasyList authors, and uBlock Origin’s filter lists.", comment: "Explanation under “Block ads and trackers” in Settings › Privacy. EasyList, EasyPrivacy and uBlock Origin are names of open-source filter lists: keep them as they are.")
        if ContentBlocker.isEnabled, let blocker = AdBlockers.active(in: profile) {
            detail = Words.sentences(detail, String(localized: "\(blocker) is blocking ads on YouTube.",
                                                    comment: "After the explanation under “Block ads and trackers” in Settings › Privacy, while an ad blocker extension (its name, like uBlock Origin Lite) handles YouTube instead of Zigzag."))
        }
        blockingGroup.add(FormRow(title: String(localized: "Block ads and trackers", comment: "A setting in Settings › Privacy."),
                                  detail: detail, control: blockingToggle))
        // Autoconsent's license is in Acknowledgments; this is where people look for what answers the pop-ups.
        cookieBanners.selectedIndex = CookieBanners.Mode.allCases.firstIndex(of: CookieBanners.mode) ?? 0
        let bannersDetail = Words.sentences(String(localized: "Says no to the cookies a site’s pop-up asks for, or hides a pop-up that only needs hiding. Never says yes.",
                                                   comment: "Explanation under “Cookie banners” in Settings › Privacy."),
                                            String(localized: "Uses Autoconsent, by DuckDuckGo.", comment: "After the explanation under “Cookie banners” in Settings › Privacy. Autoconsent is the name of DuckDuckGo's open-source library: keep both names as they are."))
        let bannersRow = FormRow(title: String(localized: "Cookie banners", comment: "A setting in Settings › Privacy: what Zigzag does with a site's cookie consent pop-up."),
                                 detail: bannersDetail, control: cookieBanners)
        bannersRow.keywords = String(localized: "cookies consent gdpr pop-up popup notice reject accept privacy banner", comment: "Words that find the Cookie banners setting with Find a setting in Settings. Not shown.")
        blockingGroup.add(bannersRow)
        // WebRTC (#229): a switch where WebKit has one; if protection was on when the switch went, explain, and keep the
        // switch so it can still be turned off.
        if WebRTCProtection.isAvailable {
            webRTCToggle.isOn = WebRTCProtection.isOn
            let webRTCRow = FormRow(title: String(localized: "Protect IP address from WebRTC", comment: "A setting in Settings › Privacy: turns WebRTC off, except on sites you allow. WebRTC is a name: keep it as it is."),
                                    detail: String(localized: "WebRTC, which sites use for calls, can show them your real IP address even while you use a proxy or VPN. When this setting is on, only sites you allow in Site Controls can use WebRTC.",
                                                   comment: "Explanation under “Protect IP address from WebRTC” in Settings › Privacy. WebRTC is a name: keep it as it is. Site Controls is the panel from the address."),
                                    control: webRTCToggle)
            webRTCRow.keywords = String(localized: "webrtc ip address leak proxy vpn calls privacy", comment: "Words that find the Protect IP address from WebRTC setting with Find a setting in Settings. Not shown.")
            blockingGroup.add(webRTCRow)
        } else if WebRTCProtection.isOn {
            webRTCToggle.isOn = true
            let detail = String(localized: "This version of macOS doesn’t have WebKit’s switch to allow WebRTC on a site, so WebRTC is blocked everywhere.",
                                comment: "In Settings › Privacy, under “Protect IP address from WebRTC”, when WebKit no longer has the private switch Zigzag uses and protection is on. WebRTC is a name: keep it as it is.")
            let webRTCRow = FormRow(title: String(localized: "Protect IP address from WebRTC", comment: "A setting in Settings › Privacy: turns WebRTC off, except on sites you allow. WebRTC is a name: keep it as it is."),
                                    detail: detail, control: webRTCToggle)
            webRTCRow.keywords = String(localized: "webrtc ip address leak proxy vpn calls privacy", comment: "Words that find the Protect IP address from WebRTC setting with Find a setting in Settings. Not shown.")
            blockingGroup.add(webRTCRow)
        }
        javaScript.selectedIndex = SiteJavaScript.isAllowed ? 0 : 1
        let javaScriptRow = FormRow(title: String(localized: "JavaScript", comment: "A setting in Settings › Privacy: whether pages may run their scripts. A name: keep it as it is."),
                                    detail: String(localized: "Whether pages may run their scripts. Sites you change in Site Controls keep their own choice.",
                                                   comment: "Explanation under “JavaScript” in Settings › Privacy. Site Controls is the panel from the address."),
                                    control: javaScript)
        javaScriptRow.keywords = String(localized: "javascript js scripts disable block noscript privacy", comment: "Words that find the JavaScript setting with Find a setting in Settings. Not shown.")
        blockingGroup.add(javaScriptRow)
        // #885: on by default, so private windows keep your saved pages one click away.
        privatePinsToggle.isOn = SidebarView.pinsInPrivateWindows
        let privatePinsRow = FormRow(title: String(localized: "Show Favorites and pinned tabs in private windows", comment: "A setting in Settings › Privacy. On at first."),
                                     detail: String(localized: "When off, a private window’s sidebar shows only its own tabs.",
                                                    comment: "Explanation under “Show Favorites and pinned tabs in private windows” in Settings › Privacy."),
                                     control: privatePinsToggle)
        privatePinsRow.keywords = String(localized: "private incognito favorites pinned tabs folders hide sidebar", comment: "Words that find the Show Favorites and pinned tabs in private windows setting with Find a setting in Settings. Not shown.")
        blockingGroup.add(privatePinsRow)
    }

    private func reloadPasswords() {
        guard isBuilt(.passwords) else { return }
        passwordsGroup.removeAllRows()
        cardGroup.removeAllRows()
        passwordsWindowGroup.removeAllRows()
        // Saving and filling are chosen for each profile: a password manager is an extension, and those are a profile's.
        let profile = profile
        // AI apps' profile is given nothing of yours (`Profile.getsYourData`): there's nothing to choose there.
        if !profile.getsYourData {
            passwordsGroup.add(FormRow(title: String(localized: "Not used in this profile", comment: "A row in Settings › Passwords, in place of the password settings, with the profile AI apps use in the background chosen."),
                                       detail: String(localized: "AI apps work in it. Zigzag never saves or fills passwords here, nor fills forms from your card.", comment: "Explanation under “Not used in this profile” in Settings › Passwords, with the profile AI apps use in the background chosen."),
                                       control: NSView()))
        } else {
            addSavingAndFilling(in: profile)
        }
        cardToggle.isOn = ContactCard.isOn
        cardToggle.onChange = { on in ContactCard.isOn = on }
        // Not a profile's: with more than one, it stands apart from the two that are.
        (hasManyProfiles ? cardGroup : passwordsGroup).add(FormRow(title: String(localized: "Fill forms from My Card", comment: "A setting in Settings › Passwords."),
                                   detail: String(localized: "Your name, email, phone and address, from your own card in Contacts.", comment: "Explanation under “Fill forms from My Card” in Settings › Passwords."),
                                   control: cardToggle))
        let open = PillButton(title: String(localized: "Open Passwords", comment: "Button in Settings › Passwords that opens the Passwords window."))
        open.onClick = { _ in PasswordsWindowController.show() }
        // Importing is in General and in the Passwords window itself; once here would be a third time.
        passwordsWindowGroup.add(FormRow(title: String(localized: "Saved passwords", comment: "A setting in Settings › Passwords."),
                                         detail: String(localized: "See, edit, import and export them.", comment: "Explanation under “Saved passwords” in Settings › Passwords."),
                                         control: open))
        // The Mac's passkeys are every profile's, so this stands with Saved passwords. Only a copy with the entitlement can ask.
        if PasskeySuggestions.shared.isAvailable { passwordsWindowGroup.add(passkeysRow()) }
    }

    /// Whether Zigzag lists the passkeys saved on this Mac under sign-in fields: macOS's answer, asked for here or
    /// from the fill menu, and changed in System Settings.
    private func passkeysRow() -> FormRow {
        let access = PasskeySuggestions.shared.access
        shownPasskeyAccess = access
        let detail: String
        let button: PillButton
        switch access {
        case .notAsked:
            detail = String(localized: "Suggest the passkeys saved on this Mac under sign-in fields. macOS asks you first.",
                            comment: "Explanation under “Passkeys” in Settings › Passwords, before macOS has been asked whether Zigzag may list the passkeys saved on this Mac.")
            button = PillButton(title: String(localized: "Allow…", comment: "Button beside “Passkeys” in Settings › Passwords: shows macOS's prompt asking whether Zigzag may list the passkeys saved on this Mac."))
            button.onClick = { [weak self] _ in
                Task { @MainActor in
                    _ = await PasskeySuggestions.shared.requestAccess()
                    self?.reloadPasswords()
                    self?.layoutDocument()
                }
            }
        case .allowed, .denied:
            detail = access == .allowed
                ? String(localized: "Suggested under sign-in fields, only on the site each was made for. Change this in System Settings › Privacy & Security.",
                         comment: "Explanation under “Passkeys” in Settings › Passwords, with Zigzag allowed to list the passkeys saved on this Mac. System Settings › Privacy & Security are names macOS uses; match them.")
                : String(localized: "Not suggested under sign-in fields, as set in System Settings › Privacy & Security. A site that asks for a passkey still shows the Mac’s own passkey sheet.",
                         comment: "Explanation under “Passkeys” in Settings › Passwords, with Zigzag not allowed to list the passkeys saved on this Mac. System Settings › Privacy & Security are names macOS uses; match them.")
            button = PillButton(title: String(localized: "Open System Settings", comment: "Button beside “Passkeys” in Settings › Passwords: opens Privacy & Security in System Settings, where passkey access is changed."))
            button.onClick = { _ in NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy")!) }
        }
        let row = FormRow(title: String(localized: "Passkeys", comment: "A setting in Settings › Passwords: whether Zigzag suggests the passkeys saved on this Mac under sign-in fields."),
                          detail: detail, control: button)
        row.keywords = String(localized: "passkey webauthn touch id sign in suggest autofill privacy", comment: "Words that find the Passkeys setting with Find a setting in Settings. Not shown.")
        return row
    }

    /// Who saves and fills passwords in `profile`, and whether Zigzag offers to save and fill them.
    private func addSavingAndFilling(in profile: Profile) {
        let saves = PasswordCapture.offersToSave(in: profile), fills = Autofill.isOn(in: profile)
        saveToggle.isOn = saves
        fillToggle.isOn = fills
        let filler = ICloudPasswords.filler(in: profile)
        let choice = ICloudPasswords.choice(in: profile)
        passwordChoices = PasswordManagerChoice.all(listed: PasswordManagers.listed(in: profile))
        passwordFiller.options = passwordChoices.map { choice in
            switch choice {
            case .zigzag: DropdownButton.Option(title: "Zigzag")
            case .iCloud: DropdownButton.Option(title: Self.iCloudPasswordsName)
            case .manager(let id): DropdownButton.Option(title: PasswordManagers.name(of: id, in: profile))
            }
        }
        passwordFiller.selectedIndex = passwordChoices.firstIndex(of: choice) ?? 0
        let installs = profile.installs
        let fillerNote: String? = switch choice {
        case .manager: nil
        case .iCloud: String(localized: "Passwords are filled by the iCloud Passwords extension. Click its icon by the address and enter the code from macOS to connect.",
                             comment: "Under “Password manager” in Settings › Passwords, with iCloud Passwords chosen. iCloud Passwords is Apple's extension, by the name Apple gives it; the code is the one the Passwords app on the Mac shows when the extension connects.")
        case .zigzag: installs.hasRecord(ICloudPasswords.id)
            ? String(localized: "The iCloud Passwords extension is installed too. You can remove it in Settings › Extensions.",
                     comment: "Under “Password manager” in Settings › Passwords, with Zigzag chosen while Apple's iCloud Passwords extension is still installed.")
            : nil
        }
        let fillerRow = FormRow(title: String(localized: "Password manager", comment: "A setting in Settings › Passwords: whether Zigzag or Apple's iCloud Passwords extension saves and fills passwords."),
                                detail: fillerNote, control: passwordFiller)
        fillerRow.keywords = String(localized: "icloud apple keychain passwords app extension autofill manager", comment: "Words that find the Password manager setting with Find a setting in Settings. Not shown.")
        passwordsGroup.add(fillerRow)
        if filler == .iCloud {
            // Chosen, then disabled or removed in Extensions: nothing fills until it's back.
            if !ICloudPasswords.isOn(in: profile) {
                let removed = !installs.isInstalled(ICloudPasswords.id)
                let button = PillButton(title: removed ? String(localized: "Add", comment: "Button in Settings › Passwords that adds Apple's iCloud Passwords extension again, after it was removed.")
                                                       : String(localized: "Turn On", comment: "Button in Settings › Passwords that turns Apple's iCloud Passwords extension back on."))
                button.onClick = { [weak self] _ in self?.choosePasswordFiller(.iCloud) }
                passwordsGroup.add(FormRow(title: String(localized: "iCloud Passwords extension", comment: "A row in Settings › Passwords, with iCloud Passwords chosen but its extension off or removed."),
                                           detail: removed ? String(localized: "Removed, so nothing fills passwords.", comment: "Under “iCloud Passwords extension” in Settings › Passwords, when the extension was removed.")
                                                           : String(localized: "Off, so nothing fills passwords.", comment: "Under “iCloud Passwords extension” in Settings › Passwords, when the extension is turned off."),
                                           control: button))
            }
        }
        // The one chosen, when several are on.
        let manager = if case .manager(let id) = choice { PasswordManagers.name(of: id, in: profile) } else { PasswordManagers.active(in: profile) }
        let managerNote = manager.map {
            String(localized: "Off while \($0) handles passwords. Turn on to use both.",
                   comment: "Under a password setting in Settings › Passwords, while a password manager extension (its name, like 1Password) is on.")
        }
        let saveNote = manager != nil && !saves ? managerNote!
            : String(localized: "After you sign in. Kept in your Keychain, synced with iCloud.", comment: "Explanation under “Offer to save passwords” in Settings › Passwords.")
        let fillNote = manager != nil && !fills ? managerNote!
            : String(localized: "Offered under sign-in fields, only on the site each was saved for. Passwords… in that menu opens the Passwords app or your password manager.", comment: "Explanation under “Fill saved passwords” in Settings › Passwords. Passwords… is the row in the fill-password menu; the Passwords app is Apple’s, a password manager is an app like 1Password.")
        // With iCloud, Zigzag's two toggles are off and restored when Zigzag is chosen.
        if filler == .zigzag {
            passwordsGroup.add(FormRow(title: String(localized: "Offer to save passwords", comment: "A setting in Settings › Passwords."),
                                       detail: saveNote,
                                       control: saveToggle))
            passwordsGroup.add(FormRow(title: String(localized: "Fill saved passwords", comment: "A setting in Settings › Passwords."),
                                       detail: fillNote,
                                       control: fillToggle))
        }
    }

    private static var iCloudPasswordsName: String {
        String(localized: "iCloud Passwords", comment: "A choice for “Password manager” in Settings › Passwords: Apple's iCloud Passwords extension, by the name Apple gives it.")
    }

    /// Hands the profile's passwords to the choice from the Password manager menu.
    private func choosePassword(_ choice: PasswordManagerChoice) {
        switch choice {
        case .zigzag: choosePasswordFiller(.zigzag)
        case .iCloud: choosePasswordFiller(.iCloud)
        case .manager(let id):
            ICloudPasswords.useManager(id, in: profile)
            reloadPasswords()
            layoutDocument()
        }
    }

    /// Switches the profile to iCloud Passwords, installing (the usual sheet) or re-enabling its extension, or back to
    /// Zigzag. Switching back leaves the extension installed.
    private func choosePasswordFiller(_ filler: PasswordFiller) {
        let profile = profile
        let id = ICloudPasswords.id
        switch filler {
        case .zigzag:
            ICloudPasswords.useZigzag(in: profile)
        case .iCloud:
            let installs = profile.installs
            switch PasswordFiller.need(installed: installs.isInstalled(id), enabled: installs.isEnabled(id)) {
            case .nothing:
                ICloudPasswords.use(in: profile)
            case .turnOn:
                installs.setEnabled(id, true)
                ICloudPasswords.use(in: profile)
            case .install:
                // Only once installed; cancelled or failed keeps Zigzag.
                guard let browser else { break }
                browser.installExtension(id, into: profile, also: { [weak self] stage in
                    switch stage {
                    case .added: if ICloudPasswords.isOn(in: profile) { ICloudPasswords.use(in: profile) }
                    case .failed, .cancelled, .theme: break
                    case .downloading, .reviewing, .adding: return
                    }
                    self?.reloadPasswords()
                    self?.layoutDocument()
                })
                return
            }
        }
        reloadPasswords()
        layoutDocument()
    }

    private func reloadTranslation() {
        guard isBuilt(.translation) else { return }
        translationGroup.removeAllRows()
        alwaysGroup.removeAllRows()
        let system = Locale.Language(identifier: Locale.preferredLanguages.first ?? "en")
        let systemName = PageTranslator.name(of: system)
        translateInto.options = [DropdownButton.Option(title: String(localized: "System (\(systemName))",
                                                                     comment: "The first choice of Translate pages into, in Settings › Translation: the Mac's language, by name."), image: nil)]
            + languages.map { DropdownButton.Option(title: $0.name, image: nil) }
        translateInto.selectedIndex = translateIntoIndex
        translateOffer.isOn = PageTranslator.offers
        translationGroup.add(FormRow(title: String(localized: "Translate pages into", comment: "A setting in Settings › Translation."),
                                     detail: String(localized: "The language you read.", comment: "Explanation under “Translate pages into” in Settings › Translation."),
                                     control: translateInto))
        translationGroup.add(FormRow(title: String(localized: "Offer to translate", comment: "A setting in Settings › Translation."),
                                     detail: String(localized: "Zigzag asks on each page in another language.", comment: "Explanation under “Offer to translate” in Settings › Translation."),
                                     control: translateOffer))
        neverGroup.removeAllRows()
        let choices = PageTranslator.Choices()
        let name = { (code: String) in PageTranslator.name(of: Locale.Language(identifier: code)) }
        let (always, never) = choices.entries(name: name)
        // Laid out like Sites in Privacy: a heading, Reset All beside it only when there's something to reset.
        func resetAll(_ entries: [PageTranslator.Choices.Entry]) -> PillButton? {
            guard !entries.isEmpty else { return nil }
            let reset = PillButton(title: String(localized: "Reset All", comment: "Button beside Always Translate in Settings › Translation."))
            reset.onClick = { [weak self] _ in
                entries.forEach(choices.remove)
                self?.reloadTranslation()
                self?.layoutDocument()
            }
            return reset
        }
        alwaysReset = resetAll(always)
        neverReset = resetAll(never)
        func row(_ entry: PageTranslator.Choices.Entry) -> FormRow {
            let title: String, icon: NSImage
            switch entry {
            case .always(let code), .neverLanguage(let code):
                title = name(code)
                icon = SettingsIcon.symbol("translate")
            case .neverSite(let site):
                title = site
                icon = URL(string: "https://\(site)").flatMap { FaviconStore.shared.cachedIcon(for: $0) } ?? SettingsIcon.symbol("globe")
            }
            let remove = IconButton(symbol: "xmark", size: .compact,
                                    toolTip: String(localized: "Remove \(title)", comment: "Tooltip of the × on a row in Settings: takes a site, a language, a page size or a local server, by name, off its list."))
            remove.onClick = { [weak self] _ in
                choices.remove(entry)
                self?.reloadTranslation()
                self?.layoutDocument()
            }
            return FormRow(title: title, icon: icon, control: remove)
        }
        if always.isEmpty {
            alwaysGroup.add(FormRow.empty(String(localized: "To always translate a language, choose it from the translate button in the address bar.", comment: "Under Always Translate in Settings › Translation, when there's no language. The translate button is in the address bar on pages in another language.")))
        }
        always.map(row).forEach(alwaysGroup.add)
        if never.isEmpty {
            neverGroup.add(FormRow.empty(String(localized: "Languages and sites you never translate show up here.", comment: "Under Never Translate in Settings › Translation, when there's no language or site.")))
        }
        never.map(row).forEach(neverGroup.add)
    }

    // MARK: Shortcuts

    /// Every shortcut, read from the menu bar itself so the list is always right: a box for each menu, its rows made
    /// when it's opened or searched (#536).
    private func reloadShortcuts() {
        let timing = SettingsTiming.begin("reloadShortcuts"); defer { timing.end() }
        counted("shortcuts")
        listedShortcuts = shortcutsInMenu
        shortcutsGroup.removeAllRows()
        // A shortcut in a box: a menu item that can be changed, or a fixed one like ⌘1–9.
        enum Entry { case item(String, NSMenuItem), fixed(String, [String]) }
        var menus: [(title: String, entries: [Entry])] = []
        for top in NSApp.mainMenu?.items ?? [] {
            guard let menu = top.submenu else { continue }
            var entries: [Entry] = []
            func walk(_ menu: NSMenu, prefix: String) {
                for item in menu.items where !item.isSeparatorItem {
                    if let sub = item.submenu { walk(sub, prefix: item.title + " › "); continue }
                    guard Shortcuts.isListed(item) else { continue }
                    // A list of what each key does doesn't need the menu's "…".
                    entries.append(.item(prefix + (item.title.hasSuffix("…") ? String(item.title.dropLast()) : item.title), item))
                }
            }
            walk(menu, prefix: "")
            // The View menu, found by what it holds rather than by its name.
            if menu.items.contains(where: { $0.action == #selector(BrowserWindowController.selectTabByNumber(_:)) }) {
                entries.append(.fixed(String(localized: "Go to Tab 1 to 8 or the Last Tab", comment: "A shortcut in Settings › Shortcuts, under View."), ["⌘", "1–9"]))
                entries.append(.fixed(String(localized: "Go to Space 1 to 9", comment: "A shortcut in Settings › Shortcuts, under View."), ["⌃", "1–9"]))
            }
            if !entries.isEmpty { menus.append((top.title == "Zigzag" ? "Zigzag" : top.title, entries)) }
        }
        // Kept out of the rows, which would otherwise hold Settings until their box is opened.
        let changed: () -> Void = { [weak self] in
            self?.reloadShortcuts()
            self?.layoutDocument()
        }
        for menu in menus {
            let header = FormRow(title: menu.title, detail: Self.shortcutsSummary(menu.entries.count), control: NSView())
            let contents = menu.entries.map { entry in
                switch entry {
                case .item(let title, let item): ShortcutRow.searchText(title: title, keys: Shortcuts.caps(item))
                case .fixed(let title, let keys): ShortcutRow.searchText(title: title, keys: keys)
                }
            }.joined(separator: " ")
            let entries = menu.entries
            shortcutsGroup.add(fold("shortcuts \(menu.title)", header: header, contents: contents, in: menus.count) {
                entries.map { entry -> FoldRow in
                    switch entry {
                    case .item(let title, let item):
                        let row = ShortcutRow(title: title, item: item)
                        row.onChange = changed
                        row.showTakenNoteIfNeeded()
                        return row
                    case .fixed(let title, let keys): return ShortcutRow(title: title, keys: keys)
                    }
                }
            })
        }
        reloadExtensionShortcuts(changed: changed)
    }

    /// "12 shortcuts", under a menu's name.
    static func shortcutsSummary(_ count: Int) -> String {
        String(localized: "\(count) shortcuts", comment: "Under a menu's name in Settings › Shortcuts: how many shortcuts it has.")
    }

    /// Each shortcut's menu item, name and keys as the menus have them now: a row holds its item.
    private var shortcutsInMenu: [String] {
        Shortcuts.allItems.map { "\(ObjectIdentifier($0).hashValue) \($0.title) \($0.keyEquivalent) \($0.keyEquivalentModifierMask.rawValue) \($0.isHidden)" }
    }

    /// Makes the rows again only when the menus' shortcuts changed, not at every key typed in the search.
    private func readShortcuts() {
        guard isBuilt(.shortcuts) else { return }
        if listedShortcuts != shortcutsInMenu || listedExtensionCommands != extensionCommandsNow { reloadShortcuts() }
    }

    /// The extensions with commands and their keys, to tell when the list needs building again.
    private var extensionCommandsNow: [String] {
        guard #available(macOS 15.4, *) else { return [] }
        return ExtensionShortcuts.listed(in: ExtensionCenter.loadedHosts).flatMap { listed in
            listed.commands.map { listed.extensionID + " " + $0.id + " " + Shortcuts.caps(ExtensionShortcuts.combo(of: $0)).joined() }
        }
    }

    /// Settings › Shortcuts › Extensions: a box for each extension with commands, each command's keys to change.
    private func reloadExtensionShortcuts(changed: @escaping () -> Void) {
        extensionShortcutsGroup.removeAllRows()
        listedExtensionCommands = extensionCommandsNow
        guard #available(macOS 15.4, *) else { return }
        let listed = ExtensionShortcuts.listed(in: ExtensionCenter.loadedHosts)
        for each in listed {
            let header = FormRow(title: each.name, detail: Self.shortcutsSummary(each.commands.count), control: NSView())
            let entries = each.commands.map { (id: $0.id, title: ExtensionShortcuts.title(of: $0), keys: Shortcuts.caps(ExtensionShortcuts.combo(of: $0))) }
            let contents = ([each.name] + entries.map { ShortcutRow.searchText(title: $0.title, keys: $0.keys) }).joined(separator: " ")
            let extensionID = each.extensionID
            extensionShortcutsGroup.add(fold("shortcuts extension \(extensionID)", header: header, contents: contents, in: listed.count) {
                entries.map { entry -> FoldRow in
                    let editor = ShortcutRow.Editor(isCustom: {
                        ExtensionShortcuts.isCustom(commandID: entry.id, of: extensionID)
                    }, set: { press in
                        let combo = press.flatMap(ExtensionShortcuts.combo(from:)) ?? Shortcuts.Combo.none
                        let others = press.map { Shortcuts.itemKeys(for: Shortcuts.spellings(of: $0)) } ?? []
                        do {
                            try ExtensionShortcuts.set(combo, alsoWritten: others, for: entry.id, of: extensionID, in: ExtensionShortcuts.contexts(in: ExtensionCenter.loadedHosts))
                            return .done(takenFrom: nil)
                        } catch {
                            return .refused((error as? ExtensionShortcuts.Refusal).map(ExtensionShortcuts.message(for:)) ?? error.localizedDescription)
                        }
                    }, reset: {
                        ExtensionShortcuts.reset(entry.id, of: extensionID, in: ExtensionShortcuts.contexts(in: ExtensionCenter.loadedHosts))
                    })
                    let row = ShortcutRow(title: entry.title, keys: entry.keys, editor: editor)
                    row.onChange = changed
                    return row
                }
            })
        }
    }

    #if DEBUG
    var debugExtensionShortcutBoxes: [FoldBox] { extensionShortcutsGroup.rows.compactMap { $0 as? FoldBox } }
    #endif

    func controlTextDidChange(_ obj: Notification) {
        if (obj.object as? NSTextField) === settingSearch.field { searchChanged() }
        if (obj.object as? NSTextField) === flagSearch.field { layoutDocument() }
        if (obj.object as? NSTextField) === sitesSearch.field { sitesSearchChanged() }
        if (obj.object as? NSTextField) === extensionsSearch.field { layoutDocument() }
        if (obj.object as? NSTextField) === siteDataToolbar.search.field { siteDataList.model?.query = siteDataToolbar.search.stringValue }
        if (obj.object as? NSTextField) === downloadRuleTest.field { updateDownloadRuleTest() }
    }

    /// Site Permissions' own search: its boxes narrow to the sites that match, past the first 30.
    private func sitesSearchChanged() {
        relistSites()
        layoutDocument()
    }

    /// The sites past the first 30 are listed once asked for, and while a search looks through them.
    private var listsEverySite: Bool { sitesShowAll || isSearching || !FoldStyle.words(sitesSearch.stringValue).isEmpty }

    private func relistSites() {
        if sitesListed > 30, listsEverySite != sitesListedAll { reloadPrivacy() }
    }

    // MARK: Finding a setting

    private var searchWords: [String] { settingSearch.stringValue.split(whereSeparator: \.isWhitespace).map(String.init) }
    private var isSearching: Bool { !searchWords.isEmpty }

    private func searchChanged() {
        items.forEach { $0.isSelected = !isSearching && $0.pane == pane }
        moveSectionSelection(animated: false)
        refreshTitle()
        layingOutOnce {
            // Every pane is searched, so each is made now if it wasn't; boxes inside stay folded and unmade.
            if isSearching { buildIfNeeded(SettingsPane.allCases) }
            readShortcuts()
            if isSearching { readSoon(SettingsPane.allCases) }
            relistSites()
            // "Find a setting" finds sites by name too: the list is read if no pane with it has been shown yet.
            if isSearching, siteDataList.model == nil || siteDataList.model?.state == .idle { reloadSiteData() }
            layoutDocument()
        }
        documentView.scroll(.zero)
    }

    /// Escape empties the search, and the section you were on comes back.
    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if control === flagSearch.field, selector == #selector(cancelOperation(_:)), !flagSearch.stringValue.isEmpty {
            flagSearch.stringValue = ""
            layoutDocument()
            return true
        }
        if control === sitesSearch.field, selector == #selector(cancelOperation(_:)), !sitesSearch.stringValue.isEmpty {
            sitesSearch.stringValue = ""
            sitesSearchChanged()
            return true
        }
        if control === extensionsSearch.field, selector == #selector(cancelOperation(_:)), !extensionsSearch.stringValue.isEmpty {
            extensionsSearch.stringValue = ""
            layoutDocument()
            return true
        }
        if control === siteDataToolbar.search.field, selector == #selector(cancelOperation(_:)), !siteDataToolbar.search.stringValue.isEmpty {
            siteDataToolbar.search.stringValue = ""
            siteDataList.model?.query = ""
            return true
        }
        guard control === settingSearch.field, selector == #selector(cancelOperation(_:)), isSearching else { return false }
        settingSearch.stringValue = ""
        searchChanged()
        return true
    }

    #if DEBUG
    /// The titles of the rows a search shows, from every section.
    func debugHeadings(of pane: SettingsPane) -> [String?] { groups(of: pane).map(\.title) }
    var debugFound: [String] {
        SettingsPane.allCases.flatMap { groups(of: $0) }.flatMap { $0.group.rows }.filter { !$0.isHidden }
            .flatMap { row -> [String] in
                if let item = row as? SettingsItemRow { return [item.name.stringValue] }
                return ((row as? FoldBox).map { [$0.headerRow] + ($0.showsOpen ? $0.shownRows : []) } ?? [row as? FormRow].compactMap { $0 }).map(\.debugTitle)
            }
    }

    /// A group's rows, a box's header and every row in it included, folded or not.
    private func debugRows(_ group: FormGroup) -> [FormRow] {
        group.rows.flatMap { row in (row as? FoldBox)?.allRows ?? [row as? FormRow].compactMap { $0 } }
    }

    /// Site Permissions' and Installed's boxes.
    var debugSiteBoxes: [FoldBox] { sitesGroup.rows.compactMap { $0 as? FoldBox } }
    var debugExtensionBoxes: [FoldBox] { extensionsGroup.rows.compactMap { $0 as? FoldBox } }
    /// Shortcuts' boxes, one per menu, and Downloads' rule boxes.
    var debugShortcutBoxes: [FoldBox] { shortcutsGroup.rows.compactMap { $0 as? FoldBox } }
    var debugRuleBoxes: [FoldBox] { downloadRuleRows.map(\.row) }
    /// A download rule's switch, or a file type's.
    func debugRuleToggle(_ id: UUID) -> Toggle? { downloadRuleToggles[id] }
    var debugDeveloperSitesBox: FoldBox? { developmentSitesGroup.rows.first as? FoldBox }
    /// Search Includes' source rows and toggles.
    var debugSearchIncludeRows: [FormRow] { searchIncludesGroup.rows.compactMap { $0 as? FormRow } }
    func debugSearchIncludeToggle(for source: CommandBarSource) -> Toggle? { sourceToggles[source] }
    /// Site Search's rows, the box of Zigzag's own and the rows in it included.
    /// The site search lists' rows, top to bottom: each site's name and a box's header (not what's folded in it), and
    /// not what an empty list says.
    var debugSiteSearchRows: [String] {
        [siteSearchGroup, learnedSiteGroup, builtInSiteGroup].flatMap(\.rows).flatMap { row -> [String] in
            if let site = row as? SiteSearchRow { return [site.siteName] }
            if let box = row as? FoldBox { return [box.headerRow.debugTitle] }
            if let row = row as? FormRow, !row.isEmptyState { return [row.debugTitle] }
            return []
        }
    }
    func debugSiteSearch(_ arg: String) {
        let parts = arg.split(separator: " ", maxSplits: 1).map(String.init)
        let name = parts.count > 1 ? parts[1] : ""
        switch parts.first ?? "" {
        case "add": SiteSearchSheet.show(.new, in: self)
        case "edit": _ = debugSiteSearchViews.first { $0.siteName == name }?.accessibilityPerformPress()
        case "hover": debugSiteSearchViews.forEach { $0.isHovered = $0.siteName == name }
        case "delete": (debugSiteSearchViews.first { $0.siteName == name }?.actionsMenu().items.last?.representedObject as? SidebarMenus.Handler)?.run()
        case "close": subviews.compactMap { $0 as? FormSheet }.forEach { $0.close() }
        case "fill":
            // fill name|shortcut|address: the open sheet's fields, as typed.
            guard let sheet = subviews.compactMap({ $0 as? FormSheet }).last else { return }
            var fields: [FilledField] = []
            func collect(_ view: NSView) {
                if let field = view as? FilledField { fields.append(field) } else { view.subviews.forEach(collect) }
            }
            collect(sheet)
            for (field, value) in zip(fields, name.components(separatedBy: "|")) { field.stringValue = value }
            sheet.revalidate()
        default: break
        }
    }

    /// The line under Restore under Built In, while it shows.
    var debugSiteSearchRestoreDetail: String? { (builtInSiteGroup.rows.last as? FormRow)?.debugDetail.stringValue }
    /// The site search rows, for what they show at their end.
    var debugSiteSearchViews: [SiteSearchRow] {
        [siteSearchGroup, learnedSiteGroup, builtInSiteGroup].flatMap(\.rows).flatMap { row -> [SiteSearchRow] in
            (row as? SiteSearchRow).map { [$0] } ?? (row as? FoldBox)?.content.compactMap { $0 as? SiteSearchRow } ?? []
        }
    }
    /// The panes whose rows are made.
    var debugBuiltPanes: Set<SettingsPane> { builtPanes }
    /// How many rows a pane's groups hold, a box counted once, feature flags' boxes included.
    func debugRowCount(_ pane: SettingsPane) -> Int {
        groups(of: pane).map { $0.group.rows.count }.reduce(0, +) + (pane == .developer ? flagBoxes.count : 0)
    }
    /// Starts recording keys on the shortcut with this name, its box opened first.
    func debugRecordShortcut(_ title: String) {
        guard let box = debugShortcutBoxes.first(where: { $0.content.contains { ($0 as? ShortcutRow)?.debugTitle == title } }) else { return }
        setFold(box, true)
        (box.content.first { ($0 as? ShortcutRow)?.debugTitle == title } as? ShortcutRow)?.debugRecord()
    }
    /// Types into Site Permissions' or Installed's own search.
    func debugSearchSites(_ text: String) {
        sitesSearch.stringValue = text
        sitesSearchChanged()
    }
    func debugSearchExtensions(_ text: String) {
        extensionsSearch.stringValue = text
        layoutDocument()
    }
    /// open <name>: the box headed by that name opened, as a click does. top <heading>: the page scrolled to it.
    func debugFold(_ arg: String) {
        let f = arg.split(separator: " ", maxSplits: 1).map(String.init)
        let rest = f.count > 1 ? f[1] : ""
        switch f.first ?? "" {
        case "open":
            if let box = SettingsPane.allCases.flatMap({ groups(of: $0) }).flatMap({ $0.group.rows }).compactMap({ $0 as? FoldBox }).first(where: { $0.headerRow.debugTitle == rest }) {
                setFold(box, true)
            } else {
                siteDataList.setOpen(rest, true)
            }
        case "top":
            if let heading = documentView.subviews.compactMap({ $0 as? Label }).first(where: { $0.stringValue == rest }) {
                documentView.scroll(NSPoint(x: 0, y: max(0, heading.frame.minY - Tokens.Space.x4)))
            }
        default: break
        }
    }

    /// Whether the list's own search shows beside its heading.
    var debugSitesSearchShows: Bool { sitesSearch.superview != nil && sitesTools.superview != nil }
    var debugExtensionsSearchShows: Bool { extensionsSearch.superview != nil && extensionsTools.superview != nil }

    /// The headings on the page, top to bottom.
    var debugHeadings: [String] {
        documentView.subviews.compactMap { $0 as? Label }.filter { !$0.isHidden && !$0.stringValue.isEmpty }
            .sorted { $0.frame.minY < $1.frame.minY }.map(\.stringValue)
    }

    /// The space between the Site Permissions heading and its rows.
    var debugSitesGap: CGFloat? {
        documentView.subviews.compactMap { $0 as? Label }.first { $0.stringValue == sitesHeading }
            .map { sitesGroup.frame.minY - $0.frame.maxY }
    }

    /// Site Permissions' rows: a title, then ": " and the dropdown's choice where it has one.
    var debugSiteRows: [String] {
        debugRows(sitesGroup).map { row in
            let dropdown = (row.control as? NSStackView)?.arrangedSubviews.first as? DropdownButton
            return dropdown.map { "\(row.debugTitle): \($0.options[$0.selectedIndex].title)" } ?? row.debugTitle
        }
    }

    /// Site Permissions' rows themselves.
    var debugSiteFormRows: [FormRow] { debugRows(sitesGroup) }

    /// Privacy's blocking rows, WebRTC's included.
    var debugBlockingFormRows: [FormRow] { debugRows(blockingGroup) }

    /// Picks a choice in a site's permission dropdown, as a click there does.
    func debugChooseSitePermission(_ title: String, _ choice: String) {
        guard let row = debugRows(sitesGroup).first(where: { $0.debugTitle == title }),
              let dropdown = (row.control as? NSStackView)?.arrangedSubviews.first as? DropdownButton,
              let index = dropdown.options.firstIndex(where: { $0.title == choice }) else { return }
        dropdown.selectedIndex = index
        dropdown.onSelect?(index)
    }

    /// Runs a site permission row's revoke action, as its menu does.
    func debugRevokeSitePermission(_ title: String) {
        guard let row = debugRows(sitesGroup).first(where: { $0.debugTitle == title }),
              let dropdown = (row.control as? NSStackView)?.arrangedSubviews.first as? DropdownButton,
              let action = dropdown.actions.first(where: { $0.title == String(localized: "Revoke One-Day Grant",
                                                                                comment: "Action in a permission row's menu in Site Controls and Settings: ends a one-day grant for the site.") }) else { return }
        MenuPanel.current?.close(animated: false)
        action.run()
    }

    var debugScroll: NSScrollView? { scroll }
    var debugSiteDataReady: Bool { siteDataList.model?.state == .loaded && siteDataList.debugListed > 0 }
    var debugSiteDataCount: Int { siteDataList.model?.entries.count ?? 0 }
    var debugSiteDataTop: CGFloat { siteDataGroup.frame.minY }
    var debugSiteDataHeight: CGFloat { siteDataGroup.frame.height }
    var debugSiteDataExpanded: Bool { siteDataList.debugExpanded && siteDataGroup.frame.height > (SiteDataList.rowHeight + FoldStyle.gap) * CGFloat(SiteDataList.collapsedCount + 2) }
    func debugSiteDataShowAll() { siteDataList.showsAll = true }

    /// sitedata find <text> | sort name|size | state <path>: the list's search typed, its order chosen, or what it
    /// shows written as JSON.
    func debugSiteData(_ arg: String) {
        let f = arg.split(separator: " ", maxSplits: 1).map(String.init)
        let rest = f.count > 1 ? f[1] : ""
        switch f.first ?? "" {
        case "find":
            siteDataToolbar.search.stringValue = rest
            siteDataList.model?.query = rest
        case "sort":
            siteDataToolbar.sort.selectedIndex = rest == "size" ? 1 : 0
            siteDataList.model?.order = rest == "size" ? .size : .name
        case "showall": siteDataList.showsAll = true
        case "remove":
            // As the sheet's Remove does once you've said yes, then the list read again from WebKit.
            guard let model = siteDataList.model, let entry = model.entries.first(where: { $0.site == rest }) else { break }
            Task {
                await model.remove([entry])
                model.refresh()
            }
        case "top":
            documentView.scroll(NSPoint(x: 0, y: max(0, siteDataGroup.frame.minY - 120)))
        case "state":
            let model = siteDataList.model
            let state: [String: Any] = ["sites": model?.entries.count ?? 0, "shown": model?.shown.count ?? 0, "listed": siteDataList.debugListed,
                                        "rowViews": siteDataList.debugRowViews, "first": model?.shown.prefix(5).map(\.site) ?? [],
                                        "sizes": model?.hasSizes ?? false, "height": siteDataGroup.frame.height, "remove": siteDataToolbar.removeAll.title]
            if let data = try? JSONSerialization.data(withJSONObject: state, options: [.prettyPrinted, .sortedKeys]) { try? data.write(to: URL(fileURLWithPath: rest)) }
        default: break
        }
    }

    /// keptcookies clear | add | quit on|off | top: Clear Cookies… or Add Site… pressed, the quit switch flipped as a
    /// click does, or the page scrolled to them.
    func debugKeptCookies(_ arg: String) {
        let click = NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
        switch arg {
        case "clear": if let click { clearCookiesButton?.onClick?(click) }
        case "add": if let click { addKeptButton?.onClick?(click) }
        case "quit on", "quit off":
            guard let toggle = clearOnQuitToggle else { break }
            toggle.isOn = arg == "quit on"
            toggle.onChange?(toggle.isOn)
        case "top":
            guard let button = clearCookiesButton else { break }
            documentView.scroll(NSPoint(x: 0, y: max(0, button.convert(button.bounds, to: documentView).minY - 160)))
        default: break
        }
    }

    /// Chooses the password filler, or a password manager extension by ID, as the menu does.
    func debugChoosePasswordFiller(_ name: String) {
        if let filler = PasswordFiller(rawValue: name) { choosePasswordFiller(filler) }
        else if PasswordManagers.listed(in: profile).contains(name) { choosePassword(.manager(name)) }
    }

    func debugFind(_ text: String) {
        settingSearch.stringValue = text
        searchChanged()
        debugReadNow()
    }

    /// How many times each slow read has run: site data, extensions, profile orphans, web apps, privacy.
    private(set) var debugReads: [String: Int] = [:]

    /// Reads the sections waiting for the page to draw, as the next frame would.
    func debugReadNow() { readWaitingSections() }
    /// Settings › Profiles listing this data from profiles in no list, as if just read from disk.
    func debugShowUnlisted(_ ids: [UUID]) { showUnlisted(ids) }
    var debugUnlistedRows: [NSView] { unlistedGroup.rows }
    /// Settings › Translation as the Mac's languages arrive.
    func debugShowLanguages(_ found: [(id: String, name: String)]) { showLanguages(found) }
    /// Settings › Profiles' rows, the first profile's first.
    var debugProfileRows: [ProfileSettingsRow] { profileRows }
    var debugSpaceRows: [SpaceSettingsRow] { spaceRows }
    var debugRouteRows: [SiteRouteRow] { routeRows.map(\.row) }

    /// flags find <text> | all | top: Settings › Developer › Feature Flags searched, Show All opened, or scrolled to.
    func debugFlags(_ arg: String) {
        let f = arg.split(separator: " ", maxSplits: 1).map(String.init)
        switch f.first ?? "" {
        case "find":
            flagSearch.stringValue = f.count > 1 ? f[1] : ""
            layoutDocument()
        case "all":
            flagsShowAll = true
            layoutDocument()
        default: break
        }
        if let heading = documentView.subviews.compactMap({ $0 as? Label }).first(where: { $0.stringValue == Self.featureFlagsHeading }) {
            documentView.scroll(NSPoint(x: 0, y: max(0, heading.frame.minY - Tokens.Space.x4)))
        }
    }

    /// The rows the feature flags show: each key, with whether its switch is on and "Changed" shows.
    var debugFlagRows: [String] {
        flagControls.values.filter { !$0.row.isHidden && $0.row.superview?.superview != nil }
            .map { "\($0.flag.key) \($0.toggle.isOn ? "on" : "off")\($0.changed.isHidden ? "" : " changed")" }.sorted()
    }

    /// What a scripted check reads: the section and profile shown, the column as it's built, the headings of the
    /// section's groups, and whether Zigzag saves and fills passwords in that profile.
    /// How many times the page has been laid out, for a check that it isn't laid out more than it needs.
    private(set) var debugLayouts = 0
    /// Each heading's controls and label as last laid out, by heading.
    private(set) var debugHeadingControls: [String: (controls: NSRect, label: NSRect)] = [:]
    /// The space from a heading's controls to the top of its group, and from its label.
    func debugHeadingGaps(_ heading: String) -> (controls: CGFloat, label: CGFloat)? {
        guard let parts = debugHeadingControls[heading], let group = groups(of: pane).first(where: { $0.title == heading })?.group else { return nil }
        return (group.frame.minY - parts.controls.maxY, group.frame.minY - parts.label.maxY)
    }

    var debugState: [String: Any] {
        let profile = profile
        return ["layouts": debugLayouts, "flags": debugFlagRows, "flagsAvailable": FeatureFlags.isAvailable, "inOtherProfiles": otherProfilesGroup.rows.count,
                "pane": pane.rawValue, "profile": Library.shared.directory.profile(profile.id)?.name ?? "",
                "column": items.map(\.pane.rawValue), "grouped": columnHasProfiles,
                "menu": profilePicker.superview === column ? "column" : profilePicker.superview === header ? "header" : "none",
                "headings": groups(of: pane).map { $0.title ?? "" },
                "saves": PasswordCapture.offersToSave(in: profile), "fills": Autofill.isOn(in: profile), "found": debugFound,
                "manager": PasswordManagers.active(in: profile) ?? "", "filler": ICloudPasswords.filler(in: profile).rawValue]
    }
    #endif

    /// ⌘F on Settings finds a setting, rather than text in the empty page under it.
    @objc func showFindBar(_ sender: Any?) {
        window?.makeFirstResponder(settingSearch.field)
    }

    // The groups' headings, each said once for the page and its search.
    private static var webAppsHeading: String { String(localized: "Installed Apps", comment: "A heading in Settings › General: the sites installed as apps with File › Install as App.") }
    private static var yourDataHeading: String { String(localized: "Your Data", comment: "A heading in Settings › General, over Sync with iCloud, Import from another browser and Export your data.") }
    private static var windowLookHeading: String { String(localized: "Window", comment: "A heading in Settings › Appearance, over Borderless page, Bookmarks bar and Reduce motion: the window itself.") }
    private static var addressLookHeading: String { String(localized: "Address Bar", comment: "A heading in Settings › Appearance, over where the address bar is and what it shows.") }
    private static var websitesHeading: String { String(localized: "Websites", comment: "A heading in Settings › Appearance, over Page zoom and Dark pages: how websites look.") }
    private static var sidebarLayoutHeading: String { String(localized: "Layout", comment: "A heading in Settings › Sidebar, over the sidebar's position and size.") }
    private static var sidebarListHeading: String { String(localized: "Spaces & Tabs", comment: "A heading in Settings › Sidebar, over what the sidebar shows of a space: its name, tabs and favorites.") }
    private static var sidebarEdgeHeading: String { String(localized: "Screen Edge", comment: "A heading in Settings › Sidebar, over the sidebar that comes out from the edge of the screen over other apps.") }
    private static var movingHeading: String { String(localized: "Moving Around", comment: "A heading in Settings › Tabs, over ⌃Tab, Vim keys, swiping, pinching and scrolling: how you move between tabs and pages.") }
    private static var backgroundTabsHeading: String { String(localized: "Background Tabs", comment: "A heading in Settings › Tabs, over archiving unused tabs and putting busy ones to sleep.") }
    private static var videoHeading: String { String(localized: "Video", comment: "A heading in Settings › Tabs, over the mini player and full screen video settings.") }
    private static var updatesHeading: String { String(localized: "Updates", comment: "A heading in Settings › General: Zigzag's version and how it updates.") }
    static var searchIncludesHeading: String { String(localized: "Search Includes", comment: "A heading in Settings › Search, over switches that choose which local sources the command bar searches.") }
    private static var searchIncludesNote: String { String(localized: "The typed address and web search always work.", comment: "Under Search Includes in Settings › Search: these switches never turn off addresses or web search.") }
    private static var yourSitesHeading: String { String(localized: "Your Sites", comment: "A heading in Settings › Search, over the sites you added to search from the address bar by typing their shortcut and pressing Tab.") }
    private static var learnedSitesHeading: String { String(localized: "Learned from Your Searches", comment: "A heading in Settings › Search, over the sites Zigzag remembered because you searched on them.") }
    private static var builtInSitesHeading: String { String(localized: "Built In", comment: "A heading in Settings › Search, over the sites Zigzag can search with Tab out of the box.") }
    private static var downloadRulesHeading: String { String(localized: "Hand Off Downloads and Links", comment: "A heading in Settings › Downloads, over the rules that send a download or a link to another app.") }
    private static var downloadTypesHeading: String { String(localized: "File Types", comment: "A heading in Settings › Downloads, over the file types and where their downloads go.") }
    private static var connectHeading: String { String(localized: "Connect an App", comment: "A heading in Settings › Automation: how to connect an AI app to Zigzag over MCP.") }
    private static var localServersHeading: String { String(localized: "Local Servers", comment: "A heading in Settings › Developer: development servers running on this Mac.") }
    private static var trustedCertificatesHeading: String { String(localized: "Trusted Certificates", comment: "A heading in Settings › Developer: local servers whose certificate you chose to trust, so Zigzag doesn't warn again.") }
    private static var pageSizesHeading: String { String(localized: "Page Sizes", comment: "A heading in Settings › Developer: the sizes the developer tools offer for a page.") }
    private static var developmentSitesHeading: String { String(localized: "Sites in Developer Mode", comment: "A heading in Settings › Developer: the sites the developer tools show on.") }
    private static var featureFlagsHeading: String { String(localized: "Feature Flags", comment: "A heading in Settings › Developer, as Safari's Develop menu names them: WebKit's switches for new and experimental features.") }
    private static var signInsHeading: String { String(localized: "Sign-ins You Gave AI Apps", comment: "A heading in Settings › Automation, over the sites whose sign-in you let AI apps use in the background, each with Take Back.") }
    private static var scriptsHeading: String { String(localized: "Scripts", comment: "A heading in Settings › Automation: what AppleScript and Shortcuts may do in Zigzag.") }
    private static var spacesHeading: String { String(localized: "Your Spaces", comment: "A heading in Settings › Spaces.") }
    private static var routesHeading: String { String(localized: "Sites in Spaces", comment: "A heading in Settings › Spaces, over the sites that always open in a space you chose, whatever space or app the link came from.") }
    private static var profilesHeading: String { String(localized: "Your Profiles", comment: "A heading in Settings › Profiles.") }
    private static var unlistedHeading: String { String(localized: "Not Listed", comment: "A heading in Settings › Profiles, over data left on this Mac by profiles that are no longer in the list.") }
    private static var localReceiversHeading: String {
        String(localized: "Apps on This Mac", comment: "A heading in Settings › Privacy, over the master switch that lets websites reach programs on this Mac.")
    }
    private static var alwaysTranslateHeading: String { String(localized: "Always Translate", comment: "A heading in Settings › Translation.") }
    private static var neverTranslateHeading: String { String(localized: "Never Translate", comment: "A heading in Settings › Translation, over the languages and sites never offered or translated on their own.") }
    private static var fillingHeading: String { String(localized: "AutoFill", comment: "A heading in Settings › Passwords: when Zigzag offers to save and fill passwords and forms.") }
    /// With more than one profile, over the one row every profile shares: what it fills, named plainly, so it doesn't
    /// read as a second heading for what the one over saving and filling passwords already says.
    private static var formsHeading: String { String(localized: "Forms", comment: "A heading in Settings › Passwords, with more than one profile, over “Fill forms from My Card”, which every profile shares.") }
    // Over what's one profile's, a heading names the profile once there's more than one: it's the one chosen in the
    // column's menu. A heading that names none is over what every profile shares.
    private var browsingDataHeading: String {
        hasManyProfiles ? String(localized: "Clear Browsing Data in \(profileName)", comment: "A heading in Settings › Website Data, with more than one profile: buttons that clear history, cache and cookies. The placeholder is a profile's name.")
            : String(localized: "Clear Browsing Data", comment: "A heading in Settings › Privacy: buttons that clear history, cache and cookies.")
    }
    private var sitesHeading: String {
        hasManyProfiles ? String(localized: "Site Permissions in \(profileName)", comment: "A heading in Settings › Privacy, with more than one profile: camera, location, pop-ups and other choices made for single sites, kept for this profile. The placeholder is a profile's name.")
            : String(localized: "Site Permissions", comment: "A heading in Settings › Privacy: camera, location, pop-ups and other choices made for single sites.")
    }
    private var siteDataHeading: String {
        hasManyProfiles ? String(localized: "Stored by Websites in \(profileName)", comment: "A heading in Settings › Website Data, with more than one profile: what each site keeps on this Mac, with a Remove button each. The placeholder is a profile's name.")
            : String(localized: "Stored by Websites", comment: "A heading in Settings › Privacy: what each site keeps on this Mac, with a Remove button each.")
    }
    /// With one profile, the rows need no heading: they're the pane's only group.
    private var proxyHeading: String? {
        hasManyProfiles ? String(localized: "Network in \(profileName)", comment: "A heading in Settings › Network, with more than one profile: the proxy and Secure DNS the profile's pages use. The placeholder is a profile's name.") : nil
    }
    private var installedHeading: String {
        hasManyProfiles ? String(localized: "Installed in \(profileName)", comment: "A heading in Settings › Extensions, with more than one profile: the extensions the profile has. The placeholder is a profile's name.")
            : String(localized: "Installed", comment: "A heading in Settings › Extensions: the extensions you have.")
    }
    private var savingHeading: String {
        hasManyProfiles ? String(localized: "Saving and Filling in \(profileName)", comment: "A heading in Settings › Passwords, with more than one profile: whether Zigzag offers to save and fill passwords in the profile. The placeholder is a profile's name.")
            : Self.fillingHeading
    }
    /// The groups that clear and list what websites keep: in Privacy, or in a section of their own once there's
    /// more than one profile (`SettingsPane.websiteData(manyProfiles:)`).
    private var websiteDataGroups: [(title: String?, group: FormGroup)] { [(browsingDataHeading, privacyGroup), (siteDataHeading, siteDataGroup)] }
    private static var otherProfilesHeading: String { String(localized: "In Other Profiles", comment: "A heading in Settings › Extensions: extensions your other profiles have and the one shown doesn't.") }
    private static var extensionShortcutsHeading: String { String(localized: "Extensions", comment: "A heading in Settings › Shortcuts, over the shortcuts of your extensions' commands.") }
    private static var appExtensionsHeading: String { String(localized: "From Apps on This Mac", comment: "A heading in Settings › Extensions: extensions that come inside apps installed on this Mac, to install from there.") }
    /// What a button says for a moment once it has cleared something.
    private static var cleared: String { String(localized: "Cleared", comment: "Shown on a Clear button in Settings › Privacy for a moment after it clears.") }

    /// Each section's groups and their headings, as a search goes through them.
    private func groups(of pane: SettingsPane) -> [(title: String?, group: FormGroup)] {
        switch pane {
        case .general: [(nil, generalGroup), (Self.yourDataHeading, yourDataGroup), (Self.webAppsHeading, webAppsGroup), (Self.updatesHeading, versionGroup)]
        case .downloads: [(nil, downloadPlaceGroup), (Self.downloadTypesHeading, downloadTypesGroup), (Self.downloadRulesHeading, downloadRulesGroup)] + (DownloadRulesStore.shared.rules.isEmpty ? [] : [(nil, downloadTestGroup)])
        case .appearance: [(Self.windowLookHeading, windowLookGroup), (Self.addressLookHeading, addressLookGroup), (Self.websitesHeading, websitesLookGroup)]
        case .sidebar: [(Self.sidebarLayoutHeading, sidebarLookGroup), (Self.sidebarListHeading, sidebarListGroup), (Self.sidebarEdgeHeading, sidebarEdgeGroup)]
        case .tabs: [(nil, tabsGroup), (Self.movingHeading, movingGroup), (Self.backgroundTabsHeading, backgroundTabsGroup), (Self.videoHeading, videoGroup)]
        case .search: [(nil, searchGroup), (Self.searchIncludesHeading, searchIncludesGroup), (Self.yourSitesHeading, siteSearchGroup), (Self.learnedSitesHeading, learnedSiteGroup), (Self.builtInSitesHeading, builtInSiteGroup)]
        case .mini: [(nil, miniGroup)]
        case .spaces: [(nil, newSpacesGroup), (Self.spacesHeading, spacesGroup)] + (Library.shared.yourSpaces.count > 1 ? [(Self.routesHeading, routesGroup)] : [])
        case .profiles: [(Self.profilesHeading, profilesGroup), (Self.unlistedHeading, unlistedGroup)]
        case .passwords: [(nil, passwordsWindowGroup), (savingHeading, passwordsGroup)] + (hasManyProfiles ? [(Self.formsHeading, cardGroup)] : [])
        case .privacy: [(nil, blockingGroup), (Self.localReceiversHeading, localReceiversGroup), (sitesHeading, sitesGroup)] + (SettingsPane.websiteData(manyProfiles: hasManyProfiles) == .privacy ? websiteDataGroups : [])
        case .websiteData: SettingsPane.websiteData(manyProfiles: hasManyProfiles) == .websiteData ? websiteDataGroups : []
        case .translation: [(nil, translationGroup), (Self.alwaysTranslateHeading, alwaysGroup), (Self.neverTranslateHeading, neverGroup)]
        case .extensions: [(installedHeading, extensionsGroup), (Self.appExtensionsHeading, appExtensionsGroup), (Self.otherProfilesHeading, otherProfilesGroup)]
        // Its rows are made with it; none before the pane is shown or searched.
        case .network: isBuilt(.network) ? [(proxyHeading, proxyRows.group)] : []
        case .shortcuts: [(nil, shortcutsGroup)] + (extensionShortcutsGroup.rows.isEmpty ? [] : [(Self.extensionShortcutsHeading, extensionShortcutsGroup)])
        case .automation: [(nil, aiGroup)] + (signInsGroup.rows.isEmpty ? [] : [(Self.signInsHeading, signInsGroup)])
            + [(Self.connectHeading, connectGroup), (Self.scriptsHeading, scriptsGroup)]
        case .developer: [(nil, developerToolsGroup), (Self.developmentSitesHeading, developmentSitesGroup), (Self.localServersHeading, localServersGroup), (Self.trustedCertificatesHeading, trustedCertificatesGroup), (Self.pageSizesHeading, pageSizesGroup)]
        }
    }

    // MARK: Layout

    /// Several things read again, the page laid out once: what `reloads` reads may each ask for a layout, and one
    /// is done at the end if any did. Without it, choosing another profile laid the page out three times over.
    private func layingOutOnce(_ reloads: () -> Void) {
        heldLayouts += 1
        reloads()
        heldLayouts -= 1
        guard heldLayouts == 0, layoutIsWanted else { return }
        layoutIsWanted = false
        layoutDocument()
    }

    private func layoutDocument() {
        guard heldLayouts == 0 else { layoutIsWanted = true; return }
        #if DEBUG
        debugLayouts += 1
        #endif
        isLayingOutDocument = true
        defer { isLayingOutDocument = false }
        // What's on the page stays on it and is only moved: taken off and put back, everything would fade out and in
        // when the page changes size inside an animation, instead of gliding to its place.
        var placed = Set<ObjectIdentifier>()
        func place(_ view: NSView) {
            if view.superview !== documentView { documentView.addSubview(view) }
            placed.insert(ObjectIdentifier(view))
        }
        var part = 0
        // A label or button made for this layout: the one made last time for the same place, if it says the same.
        func made<Part: NSView>(_ says: String, _ make: () -> Part) -> Part {
            part += 1
            let key = "\(part) \(says)"
            if let part = madeParts[key] as? Part { return part }
            let new = make()
            madeParts[key] = new
            return new
        }
        let width = paneWidth
        laidOutWidth = width
        // Whatever the last layout placed and this one didn't comes off. The page is as tall as its rows and no
        // taller, so it scrolls only when they don't fit, whatever the height in view.
        func finish(_ y: CGFloat) {
            for view in documentView.subviews where !placed.contains(ObjectIdentifier(view)) { view.removeFromSuperview() }
            madeParts = madeParts.filter { placed.contains(ObjectIdentifier($0.value)) }
            documentView.frame = NSRect(x: 0, y: 0, width: width, height: y)
        }
        // The pane lines up with the header over it: the shared margins and maximum width, centered past it.
        let span = contentSpan(in: width)
        let pad = span.x, contentWidth = span.width
        var y: CGFloat = Tokens.Space.x3

        // A section: a quiet label low in its slot, standing in for a divider, then the group. A button that acts on the
        // whole group (New Space, Reset All) sits at the label's right, lined up with the rows' own controls.
        func section(_ title: String?, _ group: FormGroup, accessory: NSView? = nil) {
            var accessory = accessory
            // The sites' list has its search and Remove All by its heading, narrower on a narrow page.
            if group === siteDataGroup {
                siteDataToolbar.searchWidth = min(200, max(120, round(contentWidth / 3)))
                siteDataToolbar.showsSort = (siteDataList.model?.hasSizes ?? false) && contentWidth > 560
                accessory = siteDataToolbar
            }
            if title != nil || accessory != nil {
                let size = accessory.map { $0.fittingSize } ?? .zero
                let label = made(title ?? "") { Label.groupHeading(title ?? "") }
                // A heading longer than the room beside its button wraps, and the slot grows to fit.
                label.wrapWhenLong()
                let width = max(0, contentWidth - size.width - Tokens.Space.x4 - Tokens.Page.groupPad)
                label.fitLines(width)
                let labelHeight = label.height(forWidth: width)
                let slot = max(Tokens.Metric.sectionLabelHeight, size.height + Tokens.Space.x2, Tokens.Metric.sectionLabelHeight - label.lineHeight + labelHeight)
                let labelY = y + slot - Tokens.Space.x2 - labelHeight
                label.frame = NSRect(x: pad + Tokens.Page.groupPad - Label.inset, y: labelY, width: width, height: labelHeight)
                place(label)
                if let accessory {
                    // Centered on the first line's caps, which the system font draws below the line's middle.
                    let capsMiddle = label.frame.minY + label.lineHeight / 2 + Label.capsBelowMiddle(of: label.font ?? Tokens.Font.label(), lineHeight: label.lineHeight)
                    accessory.frame = NSRect(x: pad + contentWidth - Tokens.Page.groupPad - size.width, y: round(capsMiddle - size.height / 2),
                                             width: size.width, height: size.height)
                    place(accessory)
                }
                // Controls taller than the label keep the heading gap below their own bottom too.
                y = max(y + slot, (accessory?.frame.maxY ?? 0) + Tokens.Space.x2)
                #if DEBUG
                debugHeadingControls[title ?? ""] = accessory.map { ($0.frame, label.frame) }
                #endif
            }
            group.frame = NSRect(x: pad, y: y, width: contentWidth, height: group.fittingHeight(for: contentWidth))
            group.needsLayout = true
            place(group)
            y = group.frame.maxY + Tokens.Page.groupGap
        }

        // A line in the rows' own explanation style, wrapping on a narrow page.
        func explanation(_ text: String) -> NSTextField {
            made(text) {
                let label = NSTextField(wrappingLabelWithString: text)
                label.font = Tokens.Font.detail()
                label.textColor = Tokens.Color.textSecondary
                label.isSelectable = false
                return label
            }
        }
        // One said once under a group.
        func note(_ text: String) {
            let label = explanation(text)
            let textWidth = max(0, contentWidth - Tokens.Page.groupPad * 2) + Label.inset * 2
            let height = ceil(label.sizeThatFits(NSSize(width: textWidth, height: 400)).height)
            label.frame = NSRect(x: pad + Tokens.Page.groupPad - Label.inset, y: y - Tokens.Page.groupGap + Tokens.Space.x2, width: textWidth, height: height)
            place(label)
            y = label.frame.maxY + Tokens.Page.groupGap
        }

        // A search: what matches, from every section, under the section's name.
        let words = searchWords
        // A list's own search counts only while its field shows.
        func ownSearch(_ field: FilledField, of count: Int) -> [String] {
            !isSearching && count >= FoldStyle.searchFrom ? FoldStyle.words(field.stringValue) : []
        }
        extensionsGroup.boxFilter = ownSearch(extensionsSearch, of: extensionCount)
        sitesGroup.boxFilter = ownSearch(sitesSearch, of: sitesListed)
        for pane in SettingsPane.allCases {
            for (title, group) in groups(of: pane) { group.filter(words, names: [pane.title, pane.keywords, title ?? ""]) }
        }
        if isSearching {
            var found = false
            for pane in SettingsPane.allCases {
                let shown = groups(of: pane).filter { $0.group.rows.contains { !$0.isHidden } }
                guard !shown.isEmpty else { continue }
                found = true
                let heading = made(pane.title) { Label(pane.title, font: Tokens.Font.heading(), color: Tokens.Color.textPrimary) }
                heading.frame = NSRect(x: pad + Tokens.Page.groupPad - Label.inset, y: y, width: contentWidth - Tokens.Page.groupPad, height: heading.lineHeight)
                place(heading)
                y = heading.frame.maxY + Tokens.Space.x3
                for (title, group) in shown { section(title, group) }
                y += Tokens.Space.x2
            }
            if !found {
                let words = settingSearch.stringValue.trimmingCharacters(in: .whitespaces)
                let none = made(words) {
                    Label(String(localized: "No settings match “\(words)”.", comment: "In Settings when Find a setting finds nothing; what was typed."),
                          font: Tokens.Font.body(), color: Tokens.Color.textSecondary)
                }
                none.alignment = .center
                none.frame = NSRect(x: pad, y: y + Tokens.EmptyState.noMatchTop, width: contentWidth, height: none.lineHeight)
                place(none)
                y = none.frame.maxY + Tokens.Space.x6
            }
            finish(y)
            return
        }

        switch pane {
        case .downloads:
            section(nil, downloadPlaceGroup)
            section(Self.downloadTypesHeading, downloadTypesGroup, accessory: addFileTypeButton)
            section(Self.downloadRulesHeading, downloadRulesGroup, accessory: addDownloadRuleButton)
            // Said once, under the list, and only when there's an order to change, as under Your Spaces.
            if downloadRuleRows.count > 1 { note(Self.downloadRulesOrderNote) }
            // Nothing to test until there's a rule or a file type.
            if !DownloadRulesStore.shared.rules.isEmpty { section(nil, downloadTestGroup) }
        case .search:
            section(nil, searchGroup)
            section(Self.searchIncludesHeading, searchIncludesGroup)
            note(Self.searchIncludesNote)
            section(Self.yourSitesHeading, siteSearchGroup, accessory: addSiteSearchButton)
            section(Self.learnedSitesHeading, learnedSiteGroup)
            // The sentence that explains the list, under it once it has sites; until then it's the list.
            if !SiteSearches.learned.isEmpty { note(Self.learnedExplanation) }
            section(Self.builtInSitesHeading, builtInSiteGroup)
        case .general, .appearance, .sidebar, .tabs, .mini, .automation, .network:
            for (title, group) in groups(of: pane) { section(title, group) }
        case .spaces:
            section(nil, newSpacesGroup)
            section(Self.spacesHeading, spacesGroup, accessory: addSpaceButton)
            // Said once, under the list, and only when there's an order to change.
            if spaceRows.count > 1 {
                note(String(localized: "Drag a space to change its order.", comment: "Hint under Your Spaces in Settings › Spaces."))
                section(Self.routesHeading, routesGroup, accessory: addRouteButton)
            }
        case .profiles:
            section(Self.profilesHeading, profilesGroup, accessory: addProfileButton)
            note(String(localized: "Each profile has its own extensions, sign-ins, history and favorites. Spaces on the same profile share them.", comment: "Under the list in Settings › Profiles."))
            // Only when there's an order to change: the first profile stays first.
            if profileRows.count > 2 {
                note(String(localized: "Drag a profile to change its order.", comment: "Hint under the list in Settings › Profiles, with more than two profiles. The first profile can't be moved."))
            }
            if !unlistedGroup.rows.isEmpty { section(Self.unlistedHeading, unlistedGroup) }
        case .passwords, .websiteData:
            for (title, group) in groups(of: pane) { section(title, group) }
        case .privacy:
            // Each group once, in groups(of:) order: counting them here laid Site Permissions out twice (#420).
            // Reset All, and with many sites their own search.
            sitesTools.views = [sitesReset, sitesListed >= FoldStyle.searchFrom ? sitesSearch : nil].compactMap { $0 }
            sitesTools.searchWidth = min(180, max(120, round(contentWidth / 4)))
            for (title, group) in groups(of: pane) {
                section(title, group, accessory: group === sitesGroup && !sitesTools.views.isEmpty ? sitesTools : nil)
            }
        case .translation:
            section(nil, translationGroup)
            section(Self.alwaysTranslateHeading, alwaysGroup, accessory: alwaysReset)
            section(Self.neverTranslateHeading, neverGroup, accessory: neverReset)
        case .developer:
            section(nil, developerToolsGroup)
            section(Self.developmentSitesHeading, developmentSitesGroup, accessory: addSiteButton)
            note(String(localized: "A site covers every port and its subdomains: localhost is localhost:3000 and app.localhost too.", comment: "Under the list in Settings › Developer."))
            section(Self.localServersHeading, localServersGroup)
            section(Self.trustedCertificatesHeading, trustedCertificatesGroup, accessory: trustedCertificatesAddSite)
            // Said under the list once it has servers; until then its empty line says how it fills.
            if !CertificateExceptions.rememberedSites(in: profile.id).isEmpty { note(String(localized: "Local servers whose certificate you chose to trust in this profile. Zigzag doesn’t warn again while a server shows that certificate. Removing a server brings the warning back.",
                        comment: "Under Trusted Certificates in Settings › Developer.")) }
            section(Self.pageSizesHeading, pageSizesGroup, accessory: addSizeButton)
            guard DeveloperTools.isOn, let flags = FeatureFlags.flags, !flags.isEmpty else { break }
            // Feature Flags (#173): its name set as a heading over the groups by status, with Reset to Defaults and
            // its own search at its right; a line saying when a change takes effect, with Reload All Tabs; then
            // WebKit's flags, the ones for its own engineers folded under Show All.
            let h = Tokens.Page.controlHeight
            // The same small heading as every other section's, its caps centered on the controls beside it.
            let heading = made(Self.featureFlagsHeading) { Label.groupHeading(Self.featureFlagsHeading) }
            var right = pad + contentWidth - Tokens.Page.groupPad
            let searchWidth = min(Tokens.Page.searchWidth - Tokens.Space.x10, max(0, contentWidth / 3))
            flagSearch.frame = NSRect(x: right - searchWidth, y: y, width: searchWidth, height: h)
            place(flagSearch)
            right = flagSearch.frame.minX - Tokens.Space.x2
            if FeatureFlags.hasOverrides {
                let rw = flagsReset.fittingWidth
                flagsReset.frame = NSRect(x: right - rw, y: y, width: rw, height: h)
                place(flagsReset)
                right = flagsReset.frame.minX - Tokens.Space.x2
            }
            let capsBelow = Label.capsBelowMiddle(of: heading.font ?? Tokens.Font.label(), lineHeight: heading.lineHeight)
            heading.frame = NSRect(x: pad + Tokens.Page.groupPad - Label.inset, y: round(y + h / 2 - heading.lineHeight / 2 - capsBelow),
                                   width: max(0, right - pad - Tokens.Page.groupPad), height: heading.lineHeight)
            place(heading)
            y += h + Tokens.Space.x3
            let lw = flagsReload.fittingWidth
            flagsReload.frame = NSRect(x: pad + contentWidth - Tokens.Page.groupPad - lw, y: y, width: lw, height: h)
            place(flagsReload)
            let hint = explanation(String(localized: "Changes apply to pages you open or reload.", comment: "Under Feature Flags in Settings › Developer, beside Reload All Tabs."))
            let hintWidth = max(0, contentWidth - Tokens.Page.groupPad * 2 - lw - Tokens.Space.x4) + Label.inset * 2
            let hintHeight = ceil(hint.sizeThatFits(NSSize(width: hintWidth, height: 400)).height)
            let lineHeight = ceil(hint.font.map { NSLayoutManager().defaultLineHeight(for: $0) } ?? hintHeight)
            hint.frame = NSRect(x: pad + Tokens.Page.groupPad - Label.inset, y: y + round((h - lineHeight) / 2), width: hintWidth, height: hintHeight)
            place(hint)
            y = max(y + h, hint.frame.maxY)
            // A search goes through every flag, folded or not.
            let words = flagSearch.stringValue.split(whereSeparator: \.isWhitespace).map(String.init)
            var found = false
            // A box for each status, its flags made when it opens or the search looks in it (#536).
            func statuses(_ list: [FeatureFlags.Status], in group: FormGroup) {
                group.setRows(list.filter { status in flags.contains { $0.status == status } }.map { flagBox($0, flags) })
                group.boxFilter = words
                guard group.filter([]) > 0 else { return }
                found = true
                section(nil, group)
            }
            y += Tokens.Space.x3
            statuses(FeatureFlags.Status.listed, in: flagsGroup)
            if !words.isEmpty {
                statuses(FeatureFlags.Status.more, in: flagsMoreGroup)
                if !found {
                    let typed = words.joined(separator: " ")
                    let none = made("noflags " + typed) {
                        Label(String(localized: "No flags match “\(typed)”.", comment: "In Settings › Developer › Feature Flags when its search finds nothing; what was typed."),
                              font: Tokens.Font.row(), color: Tokens.Color.textSecondary)
                    }
                    y += Tokens.Space.x4
                    none.frame = NSRect(x: pad + Tokens.Page.groupPad - Label.inset, y: y, width: contentWidth - Tokens.Page.groupPad, height: none.lineHeight)
                    place(none)
                    y = none.frame.maxY + Tokens.Page.groupGap
                }
            } else if flags.contains(where: { FeatureFlags.Status.more.contains($0.status) }) {
                if !found { y += Tokens.Space.x4 }
                flagsMore.isOpen = flagsShowAll
                flagsMore.frame = NSRect(x: pad + Tokens.Page.groupPad - Label.inset, y: y - Tokens.Space.x2, width: flagsMore.fittingWidth, height: h)
                place(flagsMore)
                y = flagsMore.frame.maxY + Tokens.Space.x2
                if flagsShowAll { statuses(FeatureFlags.Status.more, in: flagsMoreGroup) } else { y += Tokens.Page.groupGap - Tokens.Space.x2 }
            }
        case .extensions:
            // Until the list is read, nothing: never Installed over an empty list.
            guard isRead(.extensions) else { break }
            // With nothing installed, the empty row already offers Get Extensions; once said is enough.
            getExtensionsButton.isHidden = !hasExtensions
            checkUpdatesButton.isHidden = !hasExtensions
            // So does Install from File…, under it.
            loadUnpackedButton.isHidden = !hasExtensions
            extensionsTools.views = [checkUpdatesButton, loadUnpackedButton, getExtensionsButton] + (extensionCount >= FoldStyle.searchFrom ? [extensionsSearch] : [])
            extensionsTools.searchWidth = min(180, max(120, round(contentWidth / 4)))
            section(installedHeading, extensionsGroup, accessory: extensionsTools)
            if !appExtensionsGroup.rows.isEmpty { section(Self.appExtensionsHeading, appExtensionsGroup) }
            if !otherProfilesGroup.rows.isEmpty { section(Self.otherProfilesHeading, otherProfilesGroup) }
        case .shortcuts:
            let resetAll: PillButton = made("reset") {
                let resetAll = PillButton(title: String(localized: "Reset All…", comment: "Button in Settings › Shortcuts that puts every shortcut back."))
                // Every shortcut you set, back to how Zigzag comes: asked first, as Sites' Reset All is.
                resetAll.onClick = { [weak self] _ in
                    self?.confirm(title: String(localized: "Reset all shortcuts?", comment: "Title of the sheet that puts every shortcut back."),
                                  message: String(localized: "Every shortcut you changed goes back to its default.", comment: "Message of the sheet that puts every shortcut back."),
                                  action: String(localized: "Reset All", comment: "Button of the sheet that puts every shortcut back.")) {
                        Shortcuts.resetAll()
                        if #available(macOS 15.4, *) { ExtensionShortcuts.resetAll(in: ExtensionShortcuts.contexts(in: ExtensionCenter.loadedHosts)) }
                        ShortcutRow.lastTaken = nil
                        self?.reloadShortcuts()
                        self?.layoutDocument()
                    }
                }
                return resetAll
            }
            resetAll.isHidden = !(Shortcuts.hasChanges || { if #available(macOS 15.4, *) { return ExtensionShortcuts.hasChanges }; return false }())
            let rw = resetAll.fittingWidth, rh = Tokens.Page.controlHeight
            resetAll.frame = NSRect(x: pad + contentWidth - Tokens.Page.groupPad - rw, y: y, width: rw, height: rh)
            place(resetAll)
            // Wraps on a narrow page rather than losing its end, its first line beside Reset All.
            let hint = explanation(String(localized: "Click a shortcut to change or remove it. To find one, type its name or keys in Find a setting.",
                                           comment: "Hint at the top of Settings › Shortcuts. “Find a setting” is the search field's placeholder."))
            let hintWidth = max(0, contentWidth - Tokens.Page.groupPad * 2 - (resetAll.isHidden ? 0 : rw + Tokens.Space.x4)) + Label.inset * 2
            let hintHeight = ceil(hint.sizeThatFits(NSSize(width: hintWidth, height: 400)).height)
            let lineHeight = ceil(hint.font.map { NSLayoutManager().defaultLineHeight(for: $0) } ?? hintHeight)
            hint.frame = NSRect(x: pad + Tokens.Page.groupPad - Label.inset, y: y + round((rh - lineHeight) / 2), width: hintWidth, height: hintHeight)
            place(hint)
            y = max(y + rh, hint.frame.maxY) + Tokens.Space.x2
            section(nil, shortcutsGroup)
            if !extensionShortcutsGroup.rows.isEmpty { section(Self.extensionShortcutsHeading, extensionShortcutsGroup) }
        }
        finish(y)
    }

    /// The labels and buttons the last layout made for the page, by where they go and what they say.
    private var madeParts: [String: NSView] = [:]

    private var hasExtensions: Bool {
        // Before the rows are read, from what's installed, without starting the profile's extensions.
        guard isRead(.extensions) else { return !profile.installs.installedIDs.isEmpty }
        if #available(macOS 15.4, *) { return !profile.extensions.installed.isEmpty }
        return false
    }

    private func refreshDownloadPlaceRules() { DownloadPlace.configure(downloadPlaceRules) }

    // MARK: Download rules

    static var downloadRulesOrderNote: String {
        String(localized: "Rules run from the top. Drag one to change its order.", comment: "Under the download rules in Settings › Downloads, when there are two or more: the first match wins, and dragging a rule changes the order.")
    }

    /// A rule turned on or off flips its switch in place, so the keyboard stays on it; anything else lists them again.
    private func downloadRulesChanged() {
        let rules = DownloadRulesStore.shared.rules
        func switchedOn(_ rules: [DownloadRule]) -> [DownloadRule] {
            rules.map { rule in
                var rule = rule
                rule.isEnabled = true
                return rule
            }
        }
        guard switchedOn(rules) == switchedOn(listedDownloadRules) else { return reloadDownloadRules() }
        listedDownloadRules = rules
        for rule in rules { downloadRuleToggles[rule.id]?.isOn = rule.isEnabled }
        updateDownloadRuleTest()
    }

    /// A listed rule as it is now: its switch may have been flipped since.
    private static func current(_ rule: DownloadRule) -> DownloadRule {
        DownloadRulesStore.shared.rules.first { $0.id == rule.id } ?? rule
    }

    /// The rules, the file types and the test address, laid out once their rows are all there.
    private func reloadDownloadRules() {
        layingOutOnce {
            listedDownloadRules = DownloadRulesStore.shared.rules
            downloadRuleToggles = [:]
            listDownloadRules()
            reloadDownloadTypes()
            updateDownloadRuleTest()
        }
    }

    /// Rule boxes in order; each toggles, drags, edits or deletes its rule, its saved answers inside (#536).
    private func listDownloadRules() {
        downloadRulesGroup.removeAllRows()
        // A rule's saved site answers are each profile's (#802): the boxes show and forget the profile Settings is on.
        let profile = self.profile
        downloadRulesProfile = profile.id
        downloadRuleRows = []
        // File types have their own list below; only handoff rules here.
        let rules = DownloadRulesStore.shared.rules.filter { !$0.action.kind.isDestination }
        guard !rules.isEmpty else {
            // One quiet line, as an empty list says it, not a setting with its control missing.
            let empty = FormRow.empty(String(localized: "Send downloads or links to another app, like a download manager or a video player.", comment: "In Settings › Downloads, under Hand Off Downloads and Links, when no rule has been made: what a rule does."))
            empty.keywords = String(localized: "add rule aria2 motrix rtorrent mpv", comment: "Words that find the empty download rules list with Find a setting. Not shown.")
            downloadRulesGroup.add(empty)
            return
        }
        // Kept out of the boxes' rows, which would otherwise hold Settings until they're opened.
        let reload: () -> Void = { [weak self] in self?.reloadDownloadRules() }
        for rule in rules {
            let toggle = Toggle(isOn: rule.isEnabled)
            toggle.onChange = { isOn in DownloadRulesStore.shared.setEnabled(isOn, for: rule.id) }
            downloadRuleToggles[rule.id] = toggle
            toggle.setAccessibilityLabel(String(localized: "Turn \(rule.name) on or off", comment: "A download rule's switch for VoiceOver. The placeholder is the rule's name."))

            let edit = IconButton(symbol: "slider.horizontal.3", size: .compact,
                                  toolTip: String(localized: "Change Rule", comment: "Tooltip of the button that changes a download rule."))
            edit.onClick = { [weak self] _ in
                guard let self else { return }
                DownloadRuleSheet.show(in: self, kind: rule.action.kind, rule: Self.current(rule))
            }
            let remove = IconButton(symbol: "trash", size: .compact,
                                    toolTip: String(localized: "Delete Rule", comment: "Tooltip of the button that deletes a download rule."))
            remove.onClick = { [weak self] _ in
                self?.confirm(title: String(localized: "Delete “\(rule.name)”?", comment: "Title of the sheet that deletes a download rule. The placeholder is its name."),
                              message: String(localized: "Zigzag goes back to saving the downloads it matched. Nothing else changes.",
                                              comment: "Message of the sheet that deletes a download rule."),
                              action: String(localized: "Delete", comment: "Button of the sheet that deletes a download rule.")) {
                    DownloadRulesStore.shared.remove(id: rule.id)
                }
            }

            // Delete first: hidden until hover, its room on the inner side, so the switch and Change reach the edge.
            let controls = NSStackView(views: [remove, toggle, edit])
            controls.orientation = .horizontal
            controls.spacing = Tokens.Space.x1
            controls.distribution = .fill
            controls.alignment = .centerY
            let content = FormRow(title: rule.name.isEmpty ? String(localized: "Untitled Rule", comment: "A download rule with no name yet.") : rule.name,
                                  detail: rule.summarySentence, control: controls)
            content.keywords = "\(rule.pattern) \(rule.action.textFields.joined(separator: " "))"
            content.revealsOnHover(remove)

            // The rule's saved answers go inside its box: its all-sites answer, stored on the rule so it travels with
            // it and is cleared here, then sites grouped by answer (handed off, left to the browser, refused) so a
            // refusal doesn't read as a handoff. Each can be forgotten alone.
            let own = rule.handoffAnswer.map { Self.handoffAnswerRow(ruleNamed: rule.name, answer: Self.handoffAnswerName($0),
                                                                     sites: String(localized: "Every site", comment: "Under a download rule in Settings › Downloads: the answer beside it was given for every site, not just one.")) }
            let groups = Self.handoffAnswerGroups(SitePermissions.decisions(prefix: PermissionSubject.handoff(rule.id),
                                                                           profile: profile.id))
            let answers = groups.map { group in
                (group, Self.handoffAnswerRow(ruleNamed: rule.name, answer: group.title, sites: group.sites.map(SiteOrigin.label).joined(separator: ", ")))
            }
            let words = ([own.map { "\($0.title) \($0.detail)" }] + answers.map { "\($0.1.title) \($0.0.title) \($0.0.sites.joined(separator: " "))" }).compactMap { $0 }
            let build: (() -> [FoldRow])? = words.isEmpty ? nil : {
                var rows: [FoldRow] = []
                if let own {
                    let forget = IconButton(symbol: "xmark", size: .compact,
                                            toolTip: String(localized: "Forget the Answer for Every Site", comment: "Tooltip of the button that forgets a download rule's standing answer about handing off, which it was given for every site."))
                    forget.onClick = { _ in
                        var remembered = Self.current(rule)
                        remembered.handoffAnswer = nil
                        DownloadRulesStore.shared.update(remembered)
                        reload()
                    }
                    let everySite = FormRow(title: own.title, detail: own.detail, control: forget)
                    everySite.keywords = "\(own.title) \(own.detail)"
                    rows.append(everySite)
                }
                for (group, answer) in answers {
                    let perSite = NSStackView()
                    perSite.orientation = .horizontal
                    perSite.spacing = Tokens.Space.x2
                    perSite.alignment = .centerY
                    for site in group.sites {
                        let forget = IconButton(symbol: "xmark", size: .compact,
                                                toolTip: String(localized: "Forget \(SiteOrigin.label(site))", comment: "Tooltip of the button that forgets one site's answer about a download rule. The placeholder is the site's name."))
                        forget.onClick = { _ in
                            SitePermissions.remember(nil, subject: PermissionSubject.handoff(rule.id), origin: site,
                                                     profile: profile.id)
                            reload()
                        }
                        perSite.addArrangedSubview(forget)
                    }
                    let sitesRow = FormRow(title: answer.title, detail: answer.detail, control: perSite)
                    sitesRow.keywords = "\(answer.title) \(group.title) \(group.sites.joined(separator: " "))"
                    rows.append(sitesRow)
                }
                return rows
            }
            let box = fold("rule \(rule.id)", header: content, contents: words.joined(separator: " "), in: rules.count, build: build)
            // Dragged by its header, like a space's row.
            box.header.onDragStart = { [weak self, weak box] event in
                guard let self, let box else { return false }
                return self.beginDownloadRuleDrag(box, event: event)
            }
            downloadRulesGroup.add(box)
            downloadRuleRows.append((rule.id, box))
        }
    }

    /// A row for a saved answer: the rule as title, the answer and its sites as detail.
    static func handoffAnswerRow(ruleNamed name: String, answer: String, sites: String) -> (title: String, detail: String) {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? String(localized: "Untitled Rule", comment: "A download rule with no name yet.")
            : name
        return (title, String(localized: "\(sites): \(answer)", comment: "Under a download rule in Settings › Downloads: the sites, then the answer kept for them, like “youtube.com: Hand Off”."))
    }

    /// Answered sites grouped by answer in the prompt's order (handed off, browser, refused), empty groups dropped.
    static func handoffAnswerGroups(_ decided: [(origin: String, action: String)]) -> [(title: String, sites: [String])] {
        ["handOff", "browser", "deny"].compactMap { action in
            let sites = decided.filter { $0.action == action }.map(\.origin)
            return sites.isEmpty ? nil : (handoffAnswerName(action), sites)
        }
    }

    /// The answer's name: the prompt button's label.
    static func handoffAnswerName(_ action: String) -> String {
        switch action {
        case "handOff": String(localized: "Hand Off", comment: "Button that runs the named download rule for a link or download.")
        case "browser": String(localized: "Open in Browser", comment: "Button that lets a link or download stay in the browser instead of running a download rule.")
        default: String(localized: "Don’t Allow", comment: "Button on a site's permission question.")
        }
    }

    /// Per-extension destinations under Save downloads to, one row each. They are ordinary rules (same switch, Change
    /// and Delete), matching the file name and acting as a folder or the Mac's app.
    private func reloadDownloadTypes() {
        downloadTypesGroup.removeAllRows()
        let rules = DownloadRulesStore.shared.rules.filter { $0.action.kind.isDestination }
        guard !rules.isEmpty else {
            let empty = FormRow.empty(String(localized: "Give a file type, like PDF, its own folder. Other files go to the folder above.",
                                             comment: "In Settings › Downloads, under File Types, when no file type has a destination of its own: what adding one does."))
            empty.keywords = String(localized: "extension type pdf epub save destination", comment: "Words that find the empty file types list with Find a setting. Not shown.")
            downloadTypesGroup.add(empty)
            return
        }
        for (index, rule) in rules.enumerated() {
            let types = DownloadRule.Match.extensions(in: rule.pattern).joined(separator: ", ")
            let toggle = Toggle(isOn: rule.isEnabled)
            toggle.onChange = { isOn in DownloadRulesStore.shared.setEnabled(isOn, for: rule.id) }
            downloadRuleToggles[rule.id] = toggle
            toggle.setAccessibilityLabel(String(localized: "Turn \(types) on or off", comment: "A per-extension destination's switch for VoiceOver. The placeholder is the file extensions it names, like pdf, epub."))

            let previous = index > 0 ? rules[index - 1].id : nil
            let next = index < rules.count - 1 ? rules[index + 1].id : nil
            let up = IconButton(symbol: "chevron.up", size: .compact,
                                toolTip: String(localized: "Move Up", comment: "Tooltip of the button that moves a download rule up the list."))
            up.isEnabled = previous != nil
            up.onClick = { _ in if let previous { DownloadRulesStore.shared.move(rule.id, before: previous) } }
            let down = IconButton(symbol: "chevron.down", size: .compact,
                                  toolTip: String(localized: "Move Down", comment: "Tooltip of the button that moves a download rule down the list."))
            down.isEnabled = next != nil
            down.onClick = { _ in if let next { DownloadRulesStore.shared.move(next, before: rule.id) } }

            let edit = IconButton(symbol: "slider.horizontal.3", size: .compact,
                                  toolTip: String(localized: "Change File Type", comment: "Tooltip of the button that changes a per-extension destination."))
            edit.onClick = { [weak self] _ in
                guard let self else { return }
                DownloadRuleSheet.show(in: self, kind: rule.action.kind, rule: Self.current(rule))
            }
            let remove = IconButton(symbol: "trash", size: .compact,
                                    toolTip: String(localized: "Delete File Type", comment: "Tooltip of the button that deletes a per-extension destination."))
            remove.onClick = { [weak self] _ in
                self?.confirm(title: String(localized: "Delete the \(types) file type?", comment: "Title of the sheet that deletes a per-extension destination. The placeholder is the extensions it names, like pdf, epub."),
                              message: String(localized: "Files of this type are saved where downloads go again.",
                                              comment: "Message of the sheet that deletes a per-extension destination."),
                              action: String(localized: "Delete", comment: "Button of the sheet that deletes a download rule.")) {
                    DownloadRulesStore.shared.remove(id: rule.id)
                }
            }

            // Delete first, as on the rules' rows.
            let controls = NSStackView(views: [remove, toggle, up, down, edit])
            controls.orientation = .horizontal
            controls.spacing = Tokens.Space.x1
            controls.distribution = .fill
            controls.alignment = .centerY
            let content = FormRow(title: types.isEmpty ? String(localized: "Untitled File Type", comment: "A per-extension destination with no extensions yet.") : types,
                                  detail: rule.destinationSentence, control: controls)
            content.keywords = "\(rule.pattern) \(rule.action.textFields.joined(separator: " "))"
            content.revealsOnHover(remove)
            // A card like the rules', with nothing inside to fold.
            downloadTypesGroup.add(fold("type \(rule.id)", header: content, contents: nil, in: rules.count, build: nil))
        }
    }

    /// Tests the address as a link and as a download: the first matching rule and its expanded first field.
    private func updateDownloadRuleTest() {
        // A wrapping result adds a line, so relayout.
        defer { if pane == .downloads || isSearching, paneWidth > 0 { layoutDocument() } }
        guard let row = downloadRuleTestRow else { return }
        let typed = downloadRuleTest.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else {
            row.detailText = String(localized: "Type an address to see which rule takes it.", comment: "Under the test address in Settings › Downloads, before anything is typed.")
            return
        }
        // Scheme-less input is https, as in the address bar.
        let url = URL(string: typed).flatMap { $0.scheme == nil ? nil : $0 } ?? URL(string: "https://\(typed)")
        guard let url, url.scheme != nil else {
            row.detailText = String(localized: "That isn’t an address.", comment: "Under the test address in Settings › Downloads, when what was typed can't be a URL.")
            return
        }
        let rules = DownloadRulesStore.shared.rules
        let linkMatch = DownloadRulesStore.firstMatch(in: rules, url: url, appliesToLinks: true)
        // As a download, list order decides: an earlier file type beats a later handoff.
        let name = url.lastPathComponent
        let downloadMatch = DownloadRulesStore.firstHandoffMatch(in: rules, url: url, filename: name, appliesToLinks: false)
        guard let rule = linkMatch ?? downloadMatch else {
            // Destinations match file names, so test those too.
            if !name.isEmpty, let (destination, _) = DownloadRulesStore.destination(in: rules, url: url, filename: name) {
                row.detailText = destination.destinationSentence
            } else {
                row.detailText = String(localized: "No rule matches, so Zigzag saves it in Downloads.", comment: "Under the test address in Settings › Downloads, when no rule takes it.")
            }
            return
        }
        let filename = DownloadTokens.filename(for: url, suggested: "")
        // A File rule tested as a download fills {file} with where it would save it, not an empty value.
        let previewFile = linkMatch == nil && rule.handoffType == .file
            ? DownloadManager.folder.appendingPathComponent(filename)
            : nil
        let preview = DownloadHandoff.preview(of: rule, testing: url, file: previewFile)
        let detail = preview.isEmpty ? rule.summarySentence : "\(rule.summarySentence)\n\(preview)"
        // A downloads-only rule catches it as a file, not as a link.
        row.detailText = linkMatch == nil
            ? String(localized: "As a download: \(detail)", comment: "Under the test address in Settings › Downloads: the rule that would take the address if it were a file. The placeholder is the rule in a sentence, and may go on to a second line with what it would send.")
            : detail
    }

    /// Add Rule: presets first (most want aria2 or Motrix), then Custom… for the four manual actions.
    private func showDownloadRuleMenu() {
        let entries: [MenuPanel.Entry] = DownloadPreset.allCases.map { preset in
            .item(MenuPanel.Item(title: preset.title, symbol: preset.rule.action.kind.symbol) { [weak self] in
                guard let self else { return }
                DownloadRuleSheet.show(in: self, kind: preset.rule.action.kind, preset: preset)
            })
        } + [
            .separator,
            .item(MenuPanel.Item(title: String(localized: "Custom…", comment: "An item in the Add Rule menu of Settings › Downloads: the actions that aren't a ready-made rule — an app, a URL, a script or a JSON-RPC service."),
                                 symbol: "slider.horizontal.3") { [weak self] in
                guard let self else { return }
                self.showCustomRuleMenu()
            }),
        ]
        MenuPanel.show(entries, from: addDownloadRuleButton) { [weak addDownloadRuleButton] in
            addDownloadRuleButton?.isSelected = false
        }
    }

    /// Custom…: the four actions, none preselected. Destinations come from Add File Type under Save downloads to.
    private func showCustomRuleMenu() {
        let entries: [MenuPanel.Entry] = DownloadRuleAction.Kind.allCases.filter { !$0.isDestination }.map { kind in
            .item(MenuPanel.Item(title: kind.title, symbol: kind.symbol) { [weak self] in
                guard let self else { return }
                DownloadRuleSheet.show(in: self, kind: kind)
            })
        }
        let menu = MenuPanel.show(entries, from: addDownloadRuleButton) { [weak self] in
            self?.addDownloadRuleButton.isSelected = false
        }
        // Opening this closed the parent menu, which deselected the button; keep it selected.
        if menu != nil { addDownloadRuleButton.isSelected = true }
    }

    /// An engine's icon: its site's, or for Custom with no address yet, a plain magnifying glass (never Google's).
    private static func engineIcon(_ engine: SearchEngine) -> NSImage? {
        if engine == .custom, !SearchEngine.isValidTemplate(SearchEngine.customTemplate) {
            return Tokens.Symbol.image("magnifyingglass", size: Tokens.Symbol.pointSize)
        }
        return FaviconStore.shared.cachedIcon(for: engine.homeURL).map(menuIcon)
            ?? (engine == .custom ? Tokens.Symbol.image("magnifyingglass", size: Tokens.Symbol.pointSize) : MenuPanel.placeholder)
    }

    /// Zigzag's engines, then those extensions give, with the one you search with picked.
    private func refreshEngines() {
        guard isBuilt(.search) else { return }
        engineProviders = ExtensionSearchProvider.available
        engineProviders.forEach { if FaviconStore.shared.cachedIcon(for: $0.homeURL) == nil { FaviconStore.shared.prefetch(for: $0.homeURL) } }
        let builtIn = SearchEngine.builtIn
        engine.options = builtIn.map { DropdownButton.Option(title: $0.name, image: Self.engineIcon($0)) }
            + engineProviders.map { DropdownButton.Option(title: $0.name, image: FaviconStore.shared.cachedIcon(for: $0.homeURL).map(Self.menuIcon) ?? MenuPanel.placeholder) }
        let chosen = ExtensionSearchProvider.chosen.flatMap { engineProviders.firstIndex(of: $0) }.map { builtIn.count + $0 }
        engine.selectedIndex = chosen ?? builtIn.firstIndex(of: Library.shared.searchEngine) ?? 0
    }

    private static var aiAppsKeywords: String {
        String(localized: "mcp ai agent automation model context protocol server", comment: "Words that find the Let AI apps use Zigzag setting with Find a setting in Settings. Not shown.")
    }

    /// One row per site whose sign-in you gave AI apps (#607), with Take Back. Never a cookie's name or value.
    private func reloadSignIns() {
        signInsGroup.removeAllRows()
        for grant in SignInGrants.all().sorted(by: { $0.site < $1.site }) {
            let back = PillButton(title: AgentControl.takeBackTitle)
            back.setAccessibilityLabel(String(localized: "Take back your sign-in to \(grant.site)", comment: "VoiceOver label of Take Back on a row in Settings › Automation › Sign-ins You Gave AI Apps. The placeholder is the site."))
            back.onClick = { _ in Task { await SignInGrants.takeBack(site: grant.site) } }
            let day = grant.date.formatted(.dateTime.month(.abbreviated).day().locale(Words.dates))
            let from = String(localized: "From \(grant.fromName), \(day).", comment: "Under a site in Settings › Automation › Sign-ins You Gave AI Apps: the profile the sign-in was copied from, then the day, like “From Personal, Nov 29.”")
            let note = String(localized: "Taking it back signs AI apps out here. \(grant.site) may still count the session as yours until you sign out of it in your own space.",
                              comment: "Under a site in Settings › Automation › Sign-ins You Gave AI Apps: what Take Back can't do. The placeholder is the site.")
            let row = FormRow(title: grant.site, detail: Words.sentences(from, note), control: back)
            row.keywords = String(localized: "mcp ai agent automation model context protocol server sign in cookies take back", comment: "Words that find a sign-in row in Settings › Automation with Find a setting in Settings. Not shown.")
            signInsGroup.add(row)
        }
    }

    /// The guide to AI apps and MCP, docs/automation.md, in a new tab of the window Settings is in.
    static let automationGuide = URL(string: "https://github.com/ZigaoWang/zigzag/blob/main/docs/automation.md")!

    private func openAutomationGuide() {
        guard let controller = browser else { return }
        controller.tabManager.newTab(url: Self.automationGuide)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    /// Copies with the AI apps' key are marked concealed and transient so clipboard managers skip them.
    static func copy(_ text: String, concealed: Bool = false, to board: NSPasteboard = .general) {
        Clipboard.write(text, marked: concealed, to: board)
    }

    /// The address and key show only while AI apps may use Zigzag; the address says so if the server couldn't start.
    private func refreshAIApps() {
        guard isBuilt(.automation) else { return }
        let shown = MCPService.isOn
        // Turned on or off elsewhere (another Settings tab): the switch follows.
        if aiAppsToggle.isOn != shown { aiAppsToggle.isOn = shown }
        // Only for AI apps that may use Zigzag at all.
        let use = AIAppsSetting.use
        if aiUseMenu.selectedIndex != AIAppsUse.allCases.firstIndex(of: use) { aiUseMenu.selectedIndex = AIAppsUse.allCases.firstIndex(of: use) ?? 0 }
        aiUseMenu.isEnabled = shown
        if let aiUseRow, aiUseRow.detailText != use.detail {
            aiUseRow.detailText = use.detail
            laidOutWidth = -1
            needsLayout = true
        }
        let detail = MCPService.problem == nil ? MCPService.address
            : MCPService.replacedKeyForBusyPort
            ? String(localized: "Couldn’t start. Port \(String(MCPService.port)) is in use by another app, so Zigzag made a new key. Give your AI apps the new key.",
                     comment: "Under “Server address” in Settings › Automation when another app holds the MCP server's port: Zigzag replaced the key, since an AI app connecting there may have sent the old one to that app. The placeholder is a port number.")
            : String(localized: "Couldn’t start. Port \(String(MCPService.port)) may be in use by another app.",
                     comment: "Under “Server address” in Settings › Automation when Zigzag's MCP server couldn't start. The placeholder is a port number.")
        let rows = [aiAddressRow, aiKeyRow, aiSetupRow, aiPromptRow]
        guard rows.contains(where: { $0.isAvailable != shown }) || aiAddressRow.detailText != detail else { return }
        aiAddressRow.detailText = detail
        rows.forEach { $0.isAvailable = shown }
        laidOutWidth = -1
        needsLayout = true
    }

    /// Reduce motion: on and fixed while the Mac's own is on, saying so; Zigzag's own choice otherwise.
    private func refreshMotion() {
        guard let motionRow else { return }
        let byMac = Tokens.Motion.macReducesMotion
        motionToggle.isOn = byMac || Tokens.Motion.reducesMotionHere
        motionToggle.isEnabled = !byMac
        let note = byMac ? String(localized: "On because Reduce motion is on in your Mac’s Accessibility settings.", comment: "Under Reduce motion in Settings › Appearance, while the Mac's own Reduce motion is on, which turns it on in Zigzag too.") : ""
        guard motionRow.detailText != note else { return }
        motionRow.detailText = note
        laidOutWidth = -1
        needsLayout = true
    }

    /// Under ⌃Tab switches to, with Next Tab's and Previous Tab's keys as they are now.
    private static var controlTabDetail: String {
        let next = Shortcuts.keys(for: #selector(BrowserWindowController.selectNextTab(_:)))
        let previous = Shortcuts.keys(for: #selector(BrowserWindowController.selectPreviousTab(_:)))
        guard !next.isEmpty, !previous.isEmpty else {
            return String(localized: "Recent Tabs shows the tabs you used last, as ⌘Tab does with apps.", comment: "Explanation under “⌃Tab switches to” in Settings › Tabs, when Next Tab or Previous Tab has no keyboard shortcut. ⌘Tab is the Mac's app switcher.")
        }
        return String(localized: "Recent Tabs shows the tabs you used last, as ⌘Tab does with apps. \(next) and \(previous) always go down and up the sidebar.",
                      comment: "Explanation under “⌃Tab switches to” in Settings › Tabs. ⌘Tab is the Mac's app switcher; the placeholders are Next Tab's and Previous Tab's keyboard shortcuts, like ⌥⌘↓ and ⌥⌘↑.")
    }

    /// Under New Zigzag Mini, with the keys that move its page into a browser window as they are now.
    private static var miniDetail: String {
        let keys = Shortcuts.keys(for: #selector(BrowserWindowController.openDocument(_:)))
        guard !keys.isEmpty else {
            return String(localized: "A small window for a quick look at a page. Esc closes it.", comment: "Explanation under “New Zigzag Mini” in Settings › Zigzag Mini: what Zigzag Mini is, when Open in has no keyboard shortcut.")
        }
        return String(localized: "A small window for a quick look at a page. Esc closes it, and \(keys) moves it into your browser window to keep it.",
                      comment: "Explanation under “New Zigzag Mini” in Settings › Zigzag Mini: what Zigzag Mini is. The placeholder is the keyboard shortcut of Open in, like ⌘O.")
    }

    /// Pure black backgrounds shows only while dark pages are on.
    /// Under “New tabs open”: with Next to Tabs from the Same Site, where a page from a site with no tabs open goes.
    private func refreshNewTabPlace() {
        guard let newTabRow else { return }
        let keys = Shortcuts.keys(for: #selector(BrowserWindowController.newTab(_:)))
        let general = keys.isEmpty
            ? String(localized: "Where new tabs and links go in the sidebar.", comment: "Explanation under “New tabs open” in Settings › Tabs, when New Tab has no keyboard shortcut.")
            : String(localized: "Where \(keys) and links put a new tab in the sidebar.", comment: "Explanation under “New tabs open” in Settings › Tabs. The placeholder is New Tab's keyboard shortcut, like ⌘T.")
        guard TabManager.newTabPlace == .sameSite else { newTabRow.detailText = general; return }
        newTabRow.detailText = switch TabManager.otherNewTabPlace {
        case .top: String(localized: "A page from a site with no tabs open goes at the top.", comment: "Explanation under “New tabs open” in Settings › Tabs when Next to Tabs from the Same Site is chosen.")
        case .bottom: String(localized: "A page from a site with no tabs open goes at the bottom.", comment: "Explanation under “New tabs open” in Settings › Tabs when Next to Tabs from the Same Site is chosen.")
        case .next, .sameSite: String(localized: "A page from a site with no tabs open goes next to the current tab.", comment: "Explanation under “New tabs open” in Settings › Tabs when Next to Tabs from the Same Site is chosen.")
        }
    }

    private func refreshPureBlack() {
        guard isBuilt(.appearance) else { return }
        let shown = DarkPages.mode != .off
        guard pureBlackRow.isAvailable != shown else { return }
        pureBlackRow.isAvailable = shown
        laidOutWidth = -1
        needsLayout = true
    }

    /// Sidebar size's row follows the size: the choice shown, and the percentage there only for Custom.
    private func refreshSidebarSize() {
        sidebarSize.selectedIndex = Tokens.Sidebar.Size.allCases.firstIndex(of: Tokens.Sidebar.size) ?? 1
        sidebarSizeStepper.zoom = Tokens.Sidebar.customScale
        sidebarSizeStepper.isHidden = Tokens.Sidebar.size != .custom
        sidebarSizeRow?.needsLayout = true
        sidebarLookGroup.needsLayout = true
    }

    /// Large space names is for a name that shows.
    private func refreshLargeNames() {
        let shown = SpaceHeaderView.isShown
        guard let largeNamesRow, largeNamesRow.isAvailable != shown else { return }
        largeNamesRow.isAvailable = shown
        laidOutWidth = -1
        needsLayout = true
    }

    private func refreshBookmarksBar() {
        let shown = BookmarksBar.isShown
        bookmarksBarToggle.isOn = shown
        bookmarkIconsToggle.isOn = BookmarksBar.iconsOnly
        guard let bookmarkIconsRow, bookmarkIconsRow.isAvailable != shown else { return }
        bookmarkIconsRow.isAvailable = shown
        laidOutWidth = -1
        needsLayout = true
    }

    /// Both toggles, the size choice, and the rows that need the bar above the page follow the one stored place:
    /// another window, sync, a restored backup, or the old `addressAbovePage` key.
    private func refreshAddressRows() {
        let place = BrowserRootView.addressBarPlace
        addressBarToggle.isOn = place != .off
        addressHideToggle.isOn = place == .autohide
        topBarSize.selectedIndex = TopBarSize.allCases.firstIndex(of: TopBarView.size) ?? 0
        let shown = place != .off
        var changed = false
        for row in [addressHideRow, topBarSizeRow, addressWidthRow].compactMap({ $0 }) where row.isAvailable != shown {
            row.isAvailable = shown
            changed = true
        }
        guard changed else { return }
        laidOutWidth = -1
        needsLayout = true
    }

    /// The custom address row shows only with Custom chosen.
    private func refreshCustomSearch() {
        guard isBuilt(.search) else { return }
        let shown = Library.shared.searchEngine == .custom
        guard customSearchRow.isAvailable != shown else { return }
        customSearchRow.isAvailable = shown
        // A row came or went: the page lays out again, not just stretched.
        laidOutWidth = -1
        needsLayout = true
    }

    /// The address kept, in its field.
    private func showCustomSearch() {
        customSearchShown = SearchEngine.customTemplate
        customSearch.stringValue = customSearchShown
        customSearch.isInvalid = false
        customSearchRefused = nil
    }

    /// The field left without Return: its address is kept too, but an emptied field shows the one kept again.
    @objc private func customSearchLeft(_ notification: Notification) {
        guard notification.userInfo?[NSText.movementUserInfoKey] as? Int != NSTextMovement.return.rawValue else { return }
        let text = customSearch.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { showCustomSearch() } else if text != customSearchRefused { customSearchChanged() }
    }

    /// Return: an address Zigzag can't use is marked and not kept, as the proxy's are.
    @objc private func customSearchChanged() {
        let text = customSearch.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        // As it was: what another window's Settings kept meanwhile stands.
        guard text != customSearchShown else { return showCustomSearch() }
        customSearch.isInvalid = !text.isEmpty && !SearchEngine.isValidTemplate(text)
        guard !customSearch.isInvalid else {
            // Not once another engine is chosen or Settings is closed.
            guard window != nil, Library.shared.searchEngine == .custom else { return }
            customSearchRefused = text
            Toast.show(String(localized: "Use a web address with %s where the words go.",
                              comment: "Toast when the custom search address in Settings › Search isn't valid. Keep %s as it is."),
                       symbol: "exclamationmark.triangle", duration: 3, over: self, area: bounds)
            return
        }
        SearchEngine.customTemplate = text
        customSearchShown = text
        customSearchRefused = nil
        // Its name and icon come from the address.
        FaviconStore.shared.prefetch(for: SearchEngine.custom.homeURL)
        refreshEngines()
    }

    /// Every switch and menu of the panes made so far, as things are now. A pane made later is refreshed then
    /// (`buildIfNeeded`), so its controls are only made with it.
    private func refresh() {
        refreshEngines()
        if let shownPasskeyAccess, shownPasskeyAccess != PasskeySuggestions.shared.access {
            reloadPasswords()
            if pane == .passwords || isSearching { layoutDocument() }
        }
        let isDefault = DefaultBrowser.isDefault
        defaultStatus.isHidden = !isDefault
        defaultButton.isHidden = isDefault
        quitToggle.isOn = AppDelegate.asksBeforeQuitting
        if isBuilt(.general) {
            launchChoice.selectedIndex = Self.launchChoiceIndex
            automaticUpdatesToggle.isOn = Updater.installsAutomatically
            betaUpdatesToggle.isOn = Updater.getsBetas
            installedAppLinksToggle.isOn = InstalledAppLinks.isEnabled
        }
        if isBuilt(.downloads) { refreshDownloadPlaceRules() }
        if isBuilt(.privacy) {
            blockingToggle.isOn = ContentBlocker.isEnabled
            webRTCToggle.isOn = WebRTCProtection.isOn
            javaScript.selectedIndex = SiteJavaScript.isAllowed ? 0 : 1
            cookieBanners.selectedIndex = CookieBanners.Mode.allCases.firstIndex(of: CookieBanners.mode) ?? 0
            privatePinsToggle.isOn = SidebarView.pinsInPrivateWindows
            downloadsAskToggle.isOn = SitePermissions.asksBeforeDownloads
        }
        if isBuilt(.tabs) {
            controlTabRow?.detailText = Self.controlTabDetail
            pipToggle.isOn = PictureInPicture.followsTabs
            leavePipToggle.isOn = AutoPictureInPicture.isOn
            miniPlayerPlace.selectedIndex = MiniPlayer.docks ? 1 : 0
            fullScreenFill.selectedIndex = PageFullScreen.Fill.allCases.firstIndex(of: PageFullScreen.fill) ?? 0
            newTabPlace.selectedIndex = TabManager.NewTabPlace.allCases.firstIndex(of: TabManager.newTabPlace) ?? 0
            controlTabOrder.selectedIndex = TabSwitcher.Order.allCases.firstIndex(of: TabSwitcher.order) ?? 0
            pinOfferToggle.isOn = BrowserWindowController.offersToPinWanderedPage
            nestToggle.isOn = TabManager.nestsOpenedLinks
            numberOpenTabsToggle.isOn = TabNumbers.openOnly
            vimKeysToggle.isOn = VimKeys.isOn
            shareTabsToggle.isOn = TabStore.windowsShareTabs
            swipeToggle.isOn = SwipeNavigator.isOn
            pinchToggle.isOn = TouchPinch.showsAllTabs
            smoothWheelToggle.isOn = WheelGlide.isOn
            paneStripsToggle.isOn = PaneStrips.shown
            energyToggle.isOn = EnergyWatch.sleepsBusyTabs
            archiveAfter.selectedIndex = TabArchive.After.allCases.firstIndex(of: TabArchive.after) ?? 0
            sleepAfter.selectedIndex = TabSleep.After.allCases.firstIndex(of: TabSleep.after) ?? 0
        }
        refreshNewTabPlace()
        if isBuilt(.search) {
            suggestionsToggle.isOn = SuggestionFetcher.isOn
            refreshCustomSearch()
            if customSearchShown != SearchEngine.customTemplate, customSearch.field.currentEditor() == nil { showCustomSearch() }
            let sources = CommandBarSources.current
            for (source, toggle) in sourceToggles { toggle.isOn = sources[source] }
        }
        if isBuilt(.appearance) {
            sidebarAppearance.selectedIndex = SidebarAppearance.current.menuIndex
            borderlessToggle.isOn = BrowserRootView.isBorderless
            linkStatusToggle.isOn = LinkStatusController.showsOnHover
            refreshBookmarksBar()
            emptySearchToggle.isOn = EmptyPageOptions.showsSearch
            addressShows.selectedIndex = AddressOptions.showsFull ? 1 : 0
            addressWidth.selectedIndex = AddressOptions.isWide ? 1 : 0
            addressStar.selectedIndex = AddressOptions.starOnHover ? 1 : 0
            refreshAddressRows()
            refreshMotion()
            dockIconToggle.isOn = AppIconTint.isOn
            pageZoom.selectedIndex = ZoomLevels.steps.firstIndex { abs($0 - ZoomLevels.defaultZoom) < 0.001 } ?? ZoomLevels.steps.firstIndex(of: 1) ?? 0
            darkPages.selectedIndex = DarkPages.Mode.allCases.firstIndex(of: DarkPages.mode) ?? 0
            pureBlackToggle.isOn = DarkPages.pureBlack
            pdfPictures.selectedIndex = PDFPictures.chosen.rawValue
        }
        if isBuilt(.sidebar) {
            sidebarSide.selectedIndex = SidebarEdge.allCases.firstIndex(of: BrowserRootView.sidebarEdge) ?? 0
            sidebarClosed.selectedIndex = Self.closedForms.firstIndex(of: BrowserRootView.closedForm) ?? 0
            doubleClickTabToggle.isOn = SidebarView.doubleClickOpensNewTab
            shortFloatingToggle.isOn = BrowserRootView.shortFloatingSidebar
            pinnedTilesToggle.isOn = SidebarView.pinnedTabsAsTiles
            spaceNamesToggle.isOn = SpaceHeaderView.isShown
            largeNamesToggle.isOn = SpaceHeaderView.isLarge
            refreshLargeNames()
            tabsLabelToggle.isOn = TabListOptions.showsLabel
            newTabRowToggle.isOn = TabListOptions.showsNewTabRow
            favoritesPerRow.selectedIndex = FavoritesView.perRowChoices.firstIndex(of: FavoritesView.perRow) ?? 0
            edgeSidebarToggle.isOn = EdgeSidebar.isOn
            edgeSidebarOnlyOnItsSpaceToggle.isOn = EdgeSidebar.isOnlyOnItsSpace
            refreshEdgeSidebarOnlyOnItsSpaceAvailability()
            // Sidebar size's dropdown, and whether the percentage beside it shows.
            refreshSidebarSize()
        }
        refreshPureBlack()
        if isBuilt(.automation) {
            scriptJavaScriptToggle.isOn = Scripting.allowsJavaScript
            aiAppsToggle.isOn = MCPService.isOn
        }
        refreshAIApps()
        if isBuilt(.developer) {
            developerToolsToggle.isOn = DeveloperTools.isOn
            developerBarToggle.isOn = DeveloperTools.showsInBar
            developerTrustToggle.isOn = DeveloperTools.trustsLocalServers
        }
        if isBuilt(.spaces) {
            ownProfileToggle.isOn = Library.newSpacesGetOwnProfile
            spaceRows.forEach { $0.refreshSummary() }
        }
        if isBuilt(.mini) {
            miniToggle.isOn = MiniWindowController.opensExternalLinks
            autohideMiniChromeToggle.isOn = MiniChromeAutohide.isOn
            inPageMiniToggle.isOn = InPageMiniSettings.isEnabled
            refreshPreviewSettings()
            miniKeys.keys = Shortcuts.allItems.first { $0.action == #selector(AppDelegate.newMiniWindow(_:)) }.map(Shortcuts.caps) ?? []
            miniRow?.detailText = Self.miniDetail
        }
        if isBuilt(.passwords) {
            saveToggle.isOn = PasswordCapture.offersToSave(in: profile)
            fillToggle.isOn = Autofill.isOn(in: profile)
            cardToggle.isOn = ContactCard.isOn
        }
        if isBuilt(.translation) {
            translateOffer.isOn = PageTranslator.offers
            translateInto.selectedIndex = translateIntoIndex
        }
        (generalGroup.rows + yourDataGroup.rows).forEach { $0.needsLayout = true }
    }

    /// The Space-only setting is a child of the screen-edge switch: hidden while the edge sidebar itself is off.
    private func refreshEdgeSidebarOnlyOnItsSpaceAvailability() {
        guard let row = edgeSidebarOnlyOnItsSpaceRow else { return }
        let available = EdgeSidebar.isOn
        guard row.isAvailable != available else { return }
        row.isAvailable = available
        laidOutWidth = -1
        needsLayout = true
    }

    // MARK: Reordering spaces

    /// Spaces drag the way tabs do in the sidebar: the space stays where it is, faint, a see-through copy follows
    /// the pointer, and a line shows where it will land. Nothing else moves until it's dropped.
    private func beginDrag(_ row: SpaceSettingsRow, event: NSEvent) -> Bool {
        SpaceEditorPanel.current?.close()
        let spaceID = row.spaceID
        return carry(row, among: spaceRows.map { ($0.spaceID, $0) }, of: { Library.shared.spaces.map(\.id) }, in: spacesGroup, event: event, drop: { next in
            BrowserWindowController.changeLibrary(String(localized: "Move Space", comment: "What Edit › Undo undoes after a space is dragged to a new place.")) {
                Library.shared.moveSpace(spaceID, before: next)
            }
        }, reload: { [weak self] in
            self?.reloadSpaces()
            return self?.spaceRows.first { $0.spaceID == spaceID }
        })
    }

    /// A profile drags as a space does, among the profiles after the first, which stays first.
    private func beginProfileDrag(_ row: ProfileSettingsRow, event: NSEvent) -> Bool {
        let profileID = row.profileID
        return carry(row, among: profileRows.dropFirst().map { ($0.profileID, $0) }, of: { Library.shared.profiles.map(\.id) }, in: profilesGroup, event: event, drop: { next in
            let others = Library.shared.profiles.dropFirst().map(\.id).filter { $0 != profileID }
            Library.shared.moveProfile(profileID, to: next.flatMap(others.firstIndex(of:)) ?? others.count)
        }, reload: { [weak self] in
            self?.reloadProfiles()
            return self?.profileRows.first { $0.profileID == profileID }
        })
    }

    /// Carries `row` among `rows` in `group`: it stays faint in place, a see-through copy follows the pointer, and a
    /// line marks where it lands. `order` is the whole list, with what has no row (AI Apps' space); `drop` hears which of
    /// it the row now goes before, nil at the end; `reload` rebuilds the list and gives the row the copy lands on.
    private func carry(_ row: CarriedSettingsRow, among rows: [(id: UUID, row: CarriedSettingsRow)], of order: @escaping () -> [UUID],
                       in group: NSView, event: NSEvent, drop: @escaping (UUID?) -> Void, reload: @escaping () -> CarriedSettingsRow?) -> Bool {
        // A row a search hides keeps an old frame: only those shown are places to land.
        let shown = rows.filter { !$0.row.isHidden }
        guard let window, shown.count > 1, let startIndex = shown.firstIndex(where: { $0.row === row }) else { return false }
        let id = shown[startIndex].id
        CarriedSettingsRow.isReordering = true
        rows.forEach { $0.row.isHovered = false }
        // Lifted for its picture: its own solid card, so the copy reads off the list.
        row.isLifted = true
        let copy = CarriedCopy(of: row, picture: CarriedCopy.picture(of: row), grabbedAt: window.convertPoint(toScreen: event.locationInWindow),
                               ground: nil, radius: Tokens.Radius.row)
        row.isLifted = false
        row.alphaValue = CarriedCopy.faint
        copy.lift()
        let line = InsertionLineView()
        line.isHidden = true
        group.addSubview(line)
        let others = shown.filter { $0.row !== row }
        var target = startIndex
        follow(copy, in: window, moved: { point in
            // Its new place: after every other row whose middle is above the pointer.
            target = Self.carriedTarget(at: group.convert(point, from: nil).y, middles: others.map(\.row.frame.midY))
            line.isHidden = target == startIndex
            Tokens.Motion.withoutAnimation { line.frame = Self.carriedLine(target: target, others: others.map(\.row.frame), width: group.bounds.width) }
        }, ended: { [self] released in
            line.removeFromSuperview()
            CarriedSettingsRow.isReordering = false
            if released, target != startIndex { drop(SpaceReorder.next(id, at: target, among: others.map(\.id), in: order())) }
            let landing = reload()
            layoutSubtreeIfNeeded()
            row.alphaValue = 1
            copy.land(on: landing) { [weak self] in self?.syncRowHover() }
        })
        return true
    }

    /// Follows the pointer with `copy` until it's let go: `moved` hears where it is in the window at each move, and again
    /// at each step the page scrolls under it; `ended` hears whether it was let go, not called off.
    private func follow(_ copy: CarriedCopy, in window: NSWindow, moved: @escaping (NSPoint) -> Void, ended: @escaping (Bool) -> Void) {
        var pointer = NSPoint.zero
        let scroller = TouchAutoscroll(scroll: scroll) { _ in moved(pointer) }
        CarriedCopy.carry(in: window, moved: { [scroll] event in
            pointer = event.locationInWindow
            copy.follow(window.convertPoint(toScreen: pointer))
            // Past the page's edge it scrolls as at the edge.
            let page = scroll.convert(scroll.bounds, to: nil)
            scroller.follow(NSPoint(x: min(max(pointer.x, page.minX), page.maxX), y: min(max(pointer.y, page.minY), page.maxY)))
            moved(pointer)
        }, ended: { released in
            scroller.stop()
            ended(released != nil)
        })
    }

    /// Where a carried row lands: after every other row whose middle is above `y`.
    static func carriedTarget(at y: CGFloat, middles: [CGFloat]) -> Int { middles.filter { $0 < y }.count }

    /// The line that marks a carried row's landing: over the row it goes before, or under the last.
    static func carriedLine(target: Int, others: [NSRect], width: CGFloat) -> NSRect {
        let edge = target < others.count ? others[target].minY : others.last?.maxY ?? 0
        return NSRect(x: 0, y: round(edge) - 3, width: width, height: 6)
    }

    /// Hover follows where the pointer really is, once rows have moved or been rebuilt under it.
    private func syncRowHover() {
        guard let window else { return }
        let mouse = window.mouseLocationOutsideOfEventStream
        for row in (spaceRows as [CarriedSettingsRow]) + profileRows {
            row.isHovered = row.window != nil && row.bounds.contains(row.convert(mouse, from: nil))
        }
    }

    // MARK: Reordering download rules

    /// Drags like a space: the rule stays faint in place, a translucent copy follows the pointer, and a line marks the
    /// drop. Nothing moves until drop.
    private func beginDownloadRuleDrag(_ row: FoldBox, event: NSEvent) -> Bool {
        let order = downloadRuleRows
        let visible = order.filter { !$0.row.isHidden }
        guard let window, visible.count > 1, let startIndex = visible.firstIndex(where: { $0.row === row }) else { return false }
        let id = visible[startIndex].id
        // The box is its own card for the drag image.
        let copy = CarriedCopy(of: row, picture: CarriedCopy.picture(of: row), grabbedAt: window.convertPoint(toScreen: event.locationInWindow),
                               ground: nil, radius: FoldStyle.radius)
        row.alphaValue = CarriedCopy.faint
        copy.lift()
        let line = InsertionLineView()
        line.isHidden = true
        downloadRulesGroup.addSubview(line)
        let others = visible.filter { $0.row !== row }
        var target = startIndex
        follow(copy, in: window, moved: { [downloadRulesGroup] point in
            // New index: after every other rule whose middle is above the pointer.
            target = Self.carriedTarget(at: downloadRulesGroup.convert(point, from: nil).y, middles: others.map(\.row.frame.midY))
            line.isHidden = target == startIndex
            // The line sits in the gap between two boxes.
            let edge = target < others.count ? others[target].row.frame.minY - FoldStyle.gap / 2 : (others.last?.row.frame.maxY ?? 0) + FoldStyle.gap / 2
            Tokens.Motion.withoutAnimation { line.frame = NSRect(x: 0, y: round(edge) - 3, width: downloadRulesGroup.bounds.width, height: 6) }
        }, ended: { [self] released in
            line.removeFromSuperview()
            if released, target != startIndex {
                // The store's change signal rebuilds the list. The list shows only handoff rules, so move before the target
                // rule's id, not an index.
                DownloadRulesStore.shared.move(id, before: SpaceReorder.next(id, at: target, among: others.map(\.id), in: order.map(\.id)))
            }
            layoutSubtreeIfNeeded()
            row.alphaValue = 1
            copy.land(on: downloadRuleRows.first { $0.id == id }?.row)
        })
        return true
    }

    // MARK: Reordering space rules

    private func beginRouteDrag(_ row: SiteRouteRow, event: NSEvent) -> Bool {
        let order = routeRows
        let visible = order.filter { !$0.row.isHidden }
        guard let window, visible.count > 1, let startIndex = visible.firstIndex(where: { $0.row === row }) else { return false }
        let id = visible[startIndex].id
        // Lifted for its picture: its own solid card, so the copy reads off the list.
        row.isLifted = true
        let copy = CarriedCopy(of: row, picture: CarriedCopy.picture(of: row), grabbedAt: window.convertPoint(toScreen: event.locationInWindow),
                               ground: nil, radius: Tokens.Radius.row)
        row.isLifted = false
        let originalOpacity = row.alphaValue
        row.alphaValue = CarriedCopy.faint
        copy.lift()
        let line = InsertionLineView()
        line.isHidden = true
        routesGroup.addSubview(line)
        let others = visible.filter { $0.row !== row }
        var target = startIndex
        follow(copy, in: window, moved: { [routesGroup] point in
            // Its new place: after every other visible row whose middle is above the pointer.
            target = Self.carriedTarget(at: routesGroup.convert(point, from: nil).y, middles: others.map(\.row.frame.midY))
            line.isHidden = target == startIndex
            Tokens.Motion.withoutAnimation { line.frame = Self.carriedLine(target: target, others: others.map(\.row.frame), width: routesGroup.bounds.width) }
        }, ended: { [self] released in
            line.removeFromSuperview()
            row.alphaValue = originalOpacity
            if released, target != startIndex {
                Library.shared.moveRoute(id, before: SpaceReorder.next(id, at: target, among: others.map(\.id), in: order.map(\.id)))
            }
            layoutSubtreeIfNeeded()
            copy.land(on: routeRows.first { $0.id == id }?.row)
        })
        return true
    }

    // MARK: Actions

    /// Whether the app has more than English to choose from.
    private static var hasLanguages: Bool { Set(Bundle.main.localizations.filter { $0 != "Base" }).count > 1 }

    /// A new language takes a fresh start: macOS gives an app its language as it launches. Asked once, with Later
    /// leaving it for the next time Zigzag opens.
    private func chooseLanguage(_ code: String?) {
        let current = AppLanguage.chosen
        guard code != current else { return }
        guard let host = window?.contentView else { AppLanguage.chosen = code; return }
        let name = AppLanguage.choices.first { $0.code == code }.map { code == nil ? AppLanguage.systemName : $0.title } ?? ""
        // Cancel keeps the language Zigzag is in; Later switches the next time it opens.
        ConfirmSheet.choose(in: host, title: String(localized: "Restart Zigzag in \(name)?", comment: "Title of the sheet after picking a language in Settings › General. The placeholder is the language’s name."),
                            message: String(localized: "Zigzag restarts to switch. Your windows and tabs come back as they are.",
                                            comment: "Message of the sheet after picking a language in Settings › General."),
                            confirmTitle: String(localized: "Restart Now", comment: "Button of the sheet after picking a language in Settings › General."),
                            alternateTitle: String(localized: "Later", comment: "Button of the sheet after picking a language in Settings › General: switches the next time Zigzag opens.")) { [weak self] choice in
            switch choice {
            case .confirm:
                AppLanguage.chosen = code
                UpdateBackup.relaunch()
            case .alternate:
                AppLanguage.chosen = code
            case .cancel:
                self?.languagePicker.selectedIndex = AppLanguage.choices.firstIndex { $0.code == current } ?? 0
            }
        }
    }

    #if DEBUG
    var debugLanguagePicker: DropdownButton { languagePicker }
    #endif

    private func makeDefault() {
        DefaultBrowser.make { [weak self] cancelled in
            guard let self else { return }
            refresh()
            layoutDocument()
            // macOS can leave the change unmade: a translocated copy, a managed Mac. The row still offers it, so say
            // the Mac didn't take it, and where the Mac keeps the setting instead. Saying no to its question needs no word.
            guard !cancelled, !DefaultBrowser.isDefault else { return }
            Toast.show(DefaultBrowser.notChanged, symbol: "exclamationmark.triangle", duration: 8, closes: true,
                       over: self, area: bounds)
        }
    }

    /// On the profile of the space the window is on, as one made from the sidebar is. Its editor opens under it, as
    /// the sidebar's does: to name it, and to give it a profile of its own there (#201).
    private func addSpace() {
        let profile = browser?.tabManager.profile.id ?? Profile.defaultID
        let own = Library.newSpacesGetOwnProfile
        var made: SpaceInfo?
        BrowserWindowController.changeLibrary(String(localized: "New Space", comment: "What Edit › Undo undoes after a space is added.")) {
            made = Library.shared.addSpace(profile: profile, ownProfile: own)
        }
        // Made here rather than from the sidebar, it's still the guide's "make a space" step.
        Tutorial.complete("space")
        guard let made else { return }
        let madeProfile = own ? Library.shared.profileID(ofSpace: made.id) : nil
        DispatchQueue.main.async { [weak self] in
            guard let self, let row = self.spaceRows.first(where: { $0.spaceID == made.id }) else { return }
            row.scrollToVisible(row.bounds)
            row.openEditor()
            if let madeProfile, SpaceEditorPanel.current?.spaceID == made.id { SpaceEditorPanel.current?.follow(madeProfile: madeProfile) }
        }
    }

    // MARK: Privacy

    /// History, website data, and every per-site decision you've made, in one place. Each button says what it
    /// did, right where you clicked.
    private func reloadPrivacy() {
        guard isRead(.privacy) else { return }
        let timing = SettingsTiming.begin("reloadPrivacy"); defer { timing.end() }
        counted("privacy")
        // Capture one profile: rows must change it even if the window switches, and it's read once.
        let profile = self.profile
        privacyGroup.removeAllRows()
        sitesGroup.removeAllRows()
        reloadLocalReceivers()
        // Ask on a site's first download, or always save.
        downloadsAskToggle.isOn = SitePermissions.asksBeforeDownloads
        downloadsAskToggle.onChange = { SitePermissions.asksBeforeDownloads = $0 }
        let downloadsAskRow = FormRow(
            title: String(localized: "Ask before a site downloads files", comment: "A setting in Settings › Privacy, under Site Permissions: whether a site's first download gets a question."),
            detail: String(localized: "Zigzag asks before saving the first file a site sends. When off, files save without asking.", comment: "Explanation under “Ask before a site downloads files” in Settings › Privacy."),
            control: downloadsAskToggle)
        downloadsAskRow.keywords = String(localized: "downloads files save block allow site permission ask", comment: "Words that find the Ask before a site downloads files setting. Not shown.")
        sitesGroup.add(downloadsAskRow)
        let history = PillButton(title: String(localized: "Clear History…", comment: "Button in Settings › Privacy."))
        history.onClick = { [weak self, weak history] _ in
            guard let profile = self?.profile else { return }
            self?.confirm(title: HistoryPage.clearTitle, message: Words.sentences(HistoryPage.clearMessage, HistoryPage.whoseNote(profile.id)),
                          action: String(localized: "Clear History", comment: "Button of the sheet that clears history.")) {
                BrowserWindowController.historyChange(String(localized: "Clear History", comment: "What Edit › Undo undoes after history is cleared.")) {
                    profile.history.remove()
                }
                if let controller = self?.browser { HistoryPage.clearedToast(in: controller) } else { history?.flash(Self.cleared) }
            }
        }
        let showHistory = PillButton(title: String(localized: "Show History", comment: "Button in Settings › Privacy that opens History."))
        showHistory.onClick = { [weak self] _ in
            guard let controller = self?.browser else { return }
            HistoryPage.open(in: controller)
        }
        let historyButtons = NSStackView(views: [showHistory, history])
        historyButtons.spacing = Tokens.Space.x2
        privacyGroup.add(FormRow(title: String(localized: "History", comment: "A setting in Settings › Privacy."),
                                 control: historyButtons))

        // What's cleared is the profile's shown here.
        let store = profile.store
        let only = ProfileSheets.onlyNote(profile.id)
        let cache = PillButton(title: String(localized: "Clear Cache…", comment: "Button in Settings › Privacy."))
        cache.onClick = { [weak self, weak cache] _ in
            self?.confirm(title: String(localized: "Clear the cache for every site?", comment: "Title of the sheet that clears the cache."),
                          message: Words.sentences(String(localized: "Pages load a little slower the first time you open them again. You stay signed in.", comment: "Message of the sheet that clears the cache."), only),
                          action: String(localized: "Clear Cache", comment: "Button of the sheet that clears the cache."), destructive: false) {
                Task { @MainActor in
                    await WebsiteData.clear(.cache, in: store)
                    cache?.flash(Self.cleared)
                    self?.reloadSiteData(afterClearing: true)
                }
            }
        }
        let cookies = PillButton(title: String(localized: "Clear Cookies…", comment: "Button in Settings › Privacy."))
        cookies.onClick = { [weak self, weak cookies] _ in
            // The sites you keep cookies for are left alone, and the sheet says so.
            let kept = KeptCookies.sites(in: profile.id)
            self?.confirm(title: kept.isEmpty ? String(localized: "Clear cookies and saved data for every site?", comment: "Title of the sheet that clears cookies and saved data.") : KeptCookies.clearTitle,
                          message: Words.sentences(kept.isEmpty ? String(localized: "You’ll be signed out of every site, and their saved data is deleted, like drafts and offline copies. This can’t be undone. Your passwords, pinned tabs and history stay.", comment: "Message of the sheet that clears cookies and saved data.")
                                                                : KeptCookies.clearMessage(keeping: kept.count), only),
                          action: String(localized: "Clear Cookies and Saved Data", comment: "Button of the sheet that clears cookies and saved data.")) {
                Task { @MainActor in
                    await WebsiteData.clear(.cookies, keeping: kept, in: store)
                    cookies?.flash(Self.cleared)
                    self?.reloadSiteData(afterClearing: true)
                }
            }
        }
        let data = NSStackView(views: [cache, cookies])
        data.spacing = Tokens.Space.x2
        privacyGroup.add(FormRow(title: String(localized: "Website data", comment: "A setting in Settings › Privacy."),
                                 control: data))

        // Sites whose cookies clearing leaves alone (#334), each with ×, then whether the rest go at quit.
        let kept = KeptCookies.sites(in: profile.id)
        let addKept = PillButton(title: String(localized: "Add Site…", comment: "Button beside “Keep cookies for these sites” in Settings › Privacy: opens the sheet that adds a site whose cookies are kept."))
        addKept.onClick = { [weak self] _ in if let self { KeptCookiesSheet.add(in: self, profile: profile.id) } }
        // Site controls offer Keep cookies only while quitting clears them (#383).
        func keptDetail(clearsOnQuit: Bool) -> String {
            kept.isEmpty && clearsOnQuit
                ? String(localized: "Sites you add keep their cookies when you clear cookies or quit, so you stay signed in. Add one here, or turn on Keep cookies in its Site Controls.", comment: "Explanation under “Keep cookies for these sites” in Settings › Privacy, while no site is listed.")
                : String(localized: "Sites you add keep their cookies when you clear cookies or quit, so you stay signed in.", comment: "Explanation under “Keep cookies for these sites” in Settings › Privacy, with sites listed, or none while quitting keeps cookies.")
        }
        let keptRow = FormRow(title: String(localized: "Keep cookies for these sites", comment: "A setting in Settings › Privacy: the sites whose cookies Clear Cookies… and quitting leave alone, listed under it."),
                              detail: keptDetail(clearsOnQuit: KeptCookies.clearsOnQuit(in: profile.id)),
                              control: addKept)
        keptRow.keywords = String(localized: "cookies keep exceptions signed in sign-in allow sites", comment: "Words that find the Keep cookies for these sites setting. Not shown.")
        privacyGroup.add(keptRow)
        for site in kept.sorted() {
            let x = IconButton(symbol: "xmark", size: .compact,
                               toolTip: String(localized: "Stop Keeping Cookies for \(site)", comment: "Tooltip of the × on a site under “Keep cookies for these sites” in Settings › Privacy. The site is a domain, like github.com."))
            x.onClick = { _ in KeptCookies.remove(site, in: profile.id) }
            let favicon = URL(string: "https://\(site)").flatMap { FaviconStore.shared.cachedIcon(for: $0) } ?? SettingsIcon.symbol("globe")
            let row = FormRow(title: site, icon: favicon, control: x)
            row.keywords = keptRow.keywords
            privacyGroup.add(row)
        }
        let quitToggle = Toggle(isOn: KeptCookies.clearsOnQuit(in: profile.id))
        quitToggle.onChange = { [weak self, weak keptRow] on in
            KeptCookies.setClearsOnQuit(on, in: profile.id)
            keptRow?.detailText = keptDetail(clearsOnQuit: on)
            self?.layoutDocument()
        }
        let quitRow = FormRow(title: String(localized: "Clear cookies when Zigzag quits", comment: "A setting in Settings › Privacy: every site's cookies and data are cleared as Zigzag quits, except the sites kept."),
                              detail: String(localized: "Each time you quit, every other site’s cookies and data are cleared, so you start signed out of them next time.", comment: "Explanation under “Clear cookies when Zigzag quits” in Settings › Privacy: every site but the ones kept."),
                              control: quitToggle)
        quitRow.keywords = keptRow.keywords
        privacyGroup.add(quitRow)
        clearCookiesButton = cookies
        addKeptButton = addKept
        clearOnQuitToggle = quitToggle

        // The choices made one site at a time, which otherwise have nowhere to be seen.
        let nothingChosen = permissionsChangedHere.isEmpty && ContentBlocker.allowedSites.isEmpty && ExtensionStore.extensionsOffSites(in: profile).isEmpty && SitePermissions.sites(profile: profile.id).isEmpty
            && ZoomLevels.count == 0 && DarkPages.sitesOn.isEmpty && DarkPages.sitesOff.isEmpty && DarkPages.sitesForced.isEmpty && KeepAwake.sites.isEmpty
            && PageFullScreen.pageSites.isEmpty && PageFullScreen.screenSites.isEmpty && CookieBanners.sitesHandled.isEmpty && CookieBanners.sitesLeft.isEmpty
            && SiteJavaScript.sitesOn.isEmpty && SiteJavaScript.sitesOff.isEmpty && ClientCertificates.sites(profile: profile.id).isEmpty && SiteBoosts.sites.isEmpty
            && SiteIcons.sites.isEmpty && SiteUserAgents.sites.isEmpty && kept.isEmpty
            && SiteCookiePolicy.sites(in: profile.id).isEmpty
        // A user agent Zigzag sends a site by itself lists like a choice, though Reset All has nothing to forget there.
        let builtInAgentSites = Set(SiteUserAgents.builtIns().map(\.site))
        let reset = PillButton(title: String(localized: "Reset All…", comment: "Button beside Sites in Settings › Privacy: forgets the choices made for single sites."))
        sitesReset = nothingChosen ? nil : reset
        reset.onClick = { [weak self] _ in
            self?.confirm(title: String(localized: "Reset choices made for single sites?", comment: "Title of the sheet that forgets the choices made for single sites."),
                          message: String(localized: "Ads are blocked again everywhere, extensions run on every site, sites ask again for your camera, microphone, location, notifications and certificates, zoom, JavaScript, dark pages, full screen, cookie banners and third-party cookies follow your settings again, every site’s tabs can sleep in the background, no site keeps its cookies when they’re cleared, and zapped elements, site styles and site icons are removed.",
                                          comment: "Message of the sheet that forgets the choices made for single sites."),
                          action: String(localized: "Reset All", comment: "Button of the sheet that forgets the choices made for single sites.")) {
                ContentBlocker.allowedSites = []
                ExtensionStore.setExtensionsOffSites([], in: profile)
                self?.permissionsChangedHere = []
                SitePermissions.forgetAll(profile: profile.id)
                ZoomLevels.resetAll()
                DarkPages.forgetAll()
                KeepAwake.sites = []
                PageFullScreen.forgetAll()
                CookieBanners.forgetAll()
                SiteJavaScript.forgetAll()
                ClientCertificates.forgetAll(profile: profile.id)
                ClientCertificates.forgetAllSessions(in: profile.storeIfMade)
                let boosted = SiteBoosts.sites
                SiteBoosts.forgetAll()
                boosted.forEach { PageBoosts.refreshOpenTabs(site: $0) }
                SiteIcons.forgetAll()
                SiteUserAgents.forgetAll()
                SiteControl.forgetAllCrossSiteCookies(in: profile.id)
                KeptCookies.setSites([], in: profile.id)
                self?.reloadPrivacy()
                self?.layoutDocument()
            }
        }
        if nothingChosen, builtInAgentSites.isEmpty {
            sitesGroup.add(FormRow.empty(String(localized: "Choices you make for one site, like allowing ads, a camera or notifications, show up here.", comment: "Explanation under “None yet” in Settings › Privacy.")))
        }

        // Then each site, one row per choice; × forgets only that one. Permissions are per origin, labeled by host for
        // https on any port (sharing a row with the host's other choices) and in full otherwise
        // (http://localhost:3000). A permission reset to Ask here keeps its row until Settings closes.
        let origins = Dictionary((SitePermissions.sites(profile: profile.id) + permissionsChangedHere.compactMap { $0.split(separator: "|", maxSplits: 1).first.map(String.init) })
            .map { (SiteOrigin.label($0), $0) }, uniquingKeysWith: { a, _ in a })
        let sites = Set(origins.keys).union(ContentBlocker.allowedSites).union(ExtensionStore.extensionsOffSites(in: profile)).union(ZoomLevels.all.keys)
            .union(DarkPages.sitesOn).union(DarkPages.sitesOff).union(DarkPages.sitesForced).union(KeepAwake.sites)
            .union(PageFullScreen.pageSites).union(PageFullScreen.screenSites).union(CookieBanners.sitesHandled).union(CookieBanners.sitesLeft)
            .union(SiteJavaScript.sitesOn).union(SiteJavaScript.sitesOff).union(ClientCertificates.sites(profile: profile.id)).union(SiteBoosts.sites)
            .union(SiteIcons.sites).union(SiteUserAgents.sites).union(builtInAgentSites).union(kept)
            .union(SiteCookiePolicy.sites(in: profile.id))
        var listed = 0, more = 0
        // Each site's header and rows, boxed once it's known how many there are.
        var items: [(site: String, header: FormRow, contents: String, build: () -> [FoldRow])] = []
        // Kept out of the boxes' builders, which would otherwise hold Settings until they're opened.
        let reload: () -> Void = { [weak self] in
            self?.reloadPrivacy()
            self?.layoutDocument()
        }
        let showsAll = listsEverySite
        for site in sites.sorted() {
            let origin = origins[site]
            let url = URL(string: origin ?? "https://\(site)")
            let controlContext = SiteControl.Context.settings(site: site, url: url, profileID: profile.id)
            // Each choice's rows, made when the site's box first opens or a search looks in it, with the words they
            // show. Zapped elements' own rows are nested under theirs and aren't counted.
            var rows: [(words: String, nested: Bool, make: () -> [FormRow])] = []
            func add(_ words: String..., nested: Bool = false, _ make: @escaping () -> [FormRow]) {
                rows.append(((words + [site]).joined(separator: " "), nested, make))
            }

            func makeRow(_ title: String, detail: String? = nil, keywords: String = "", control: NSView, clear: (() -> Void)?) -> FormRow {
                let x = IconButton(symbol: "xmark", size: .compact,
                                   toolTip: String(localized: "Clear \(title)", comment: "Tooltip of the × on a site's row in Settings › Privacy › Sites: forgets that one choice for the site."))
                x.onClick = { _ in
                    clear?()
                    reload()
                }
                x.isHidden = clear == nil
                let stack = NSStackView(views: [control, x])
                stack.spacing = Tokens.Space.x2
                // Without ×, its place stays so the control lines up with the rows that have one.
                stack.detachesHiddenViews = false
                let row = FormRow(title: title, detail: detail, control: stack)
                row.isIndented = true
                row.keywords = [site, keywords].filter { !$0.isEmpty }.joined(separator: " ")
                return row
            }

            if let origin {
                for permission in SitePermissions.rows(origin: origin, recentlyChanged: permissionsChangedHere,
                                                       profile: profile.id) {
                    // Open apps names the app the site always opens, in one sentence.
                    var detail: String?
                    if permission == .apps {
                        let apps = SitePermissions.choices(origin: origin, profile: profile.id).sorted { $0.key < $1.key }
                            .filter { $0.value && $0.key.hasPrefix("app:") }
                            .map { String(localized: "opens \(ExternalLinks.appName(forScheme: String($0.key.dropFirst(4))))", comment: "A choice made for a site in Settings › Privacy: its links of this kind open in an app, by name.") }
                        if !apps.isEmpty {
                            let line = apps.joined(separator: String(localized: "site-choices.separator", defaultValue: ", ",
                                                                     comment: "Between the choices made for a site in Settings › Privacy › Sites, like “camera allowed, zoom 125%”."))
                            let sentence = line.prefix(1).uppercased(with: Words.locale) + line.dropFirst()
                            detail = String(localized: "site-choices.sentence", defaultValue: "\(sentence).",
                                            comment: "Under a site in Settings › Privacy › Sites: the choices made for it, as one sentence.")
                        }
                    }
                    // Found by the permission's name and by its choice, as the menu and the site panel say it (#532).
                    let choice = SitePermissions.choice(permission, origin: origin, profile: profile.id)
                    let options = permission == .webRTC ? permission.choices.map(PermissionRowChoice.init(choice:)) : permission.rowChoices()
                    let rowChoice = SitePermissions.rowChoice(permission, origin: origin, profile: profile.id)
                    let status = SitePermissions.temporaryStatus(for: permission, origin: origin, profile: profile.id, choice: rowChoice)
                    let rowDetail = status ?? detail
                    let choiceWords = "\(rowChoice.title) \(PermissionChoice.summary([choice])) \(rowDetail ?? "")"
                    add(permission.title, rowDetail ?? "", choiceWords) { [weak self] in
                        let dropdown = DropdownButton()
                        dropdown.options = options.map { DropdownButton.Option(title: $0.title) }
                        dropdown.selectedIndex = options.firstIndex(of: rowChoice) ?? 0
                        if status != nil {
                            dropdown.actions = [DropdownButton.Action(
                                title: String(localized: "Revoke One-Day Grant",
                                              comment: "Action in a permission row's menu in Site Controls and Settings: ends a one-day grant for the site."),
                                symbol: "xmark") { [weak self] in
                                SitePermissions.revokeTemporaryGrant(for: permission, origin: origin, profile: profile.id)
                                self?.reloadPrivacy()
                                self?.layoutDocument()
                            }]
                        }
                        dropdown.onSelect = { [weak self] index in
                            SitePermissions.setRowChoice(options[index], for: permission, origin: origin, profile: profile.id)
                            self?.permissionsChangedHere.insert("\(origin)|\(permission.rawValue)")
                            self?.reloadPrivacy()
                            self?.layoutDocument()
                        }
                        return [makeRow(permission.title, detail: rowDetail, keywords: choiceWords, control: dropdown) { [weak self] in
                            SitePermissions.setRowChoice(.ask, for: permission, origin: origin, profile: profile.id)
                            self?.permissionsChangedHere.remove("\(origin)|\(permission.rawValue)")
                        }]
                    }
                }
            }

            // The same switch as Site Controls. Off keeps nothing, so its row stays until Settings closes, as one set to Ask.
            let localApps = "\(origin ?? "")|\(PermissionSubject.localReceivers)"
            if let origin, SitePermissions.localReceivers(origin: origin, profile: profile.id) || permissionsChangedHere.contains(localApps) {
                add(SitePanel.localAppsTitle) { [weak self] in
                    let toggle = Toggle(isOn: SitePermissions.localReceivers(origin: origin, profile: profile.id))
                    toggle.onChange = { [weak self] on in
                        self?.permissionsChangedHere.insert(localApps)
                        SitePermissions.setLocalReceivers(on, origin: origin, profile: profile.id)
                        reload()
                    }
                    return [makeRow(SitePanel.localAppsTitle, control: toggle) { [weak self] in
                        self?.permissionsChangedHere.remove(localApps)
                        SitePermissions.setLocalReceivers(false, origin: origin, profile: profile.id)
                    }]
                }
            }

            // JavaScript isn't a WebKit permission but lists and clears the same way: Allowed, Not Allowed, or default.
            if let javaScript = SiteJavaScript.choice(forSite: site) {
                let title = String(localized: "JavaScript", comment: "Row in Settings › Privacy › Sites: whether the site's pages run their scripts.")
                add(title) { [weak self] in
                    let options = [String(localized: "Follow Setting", comment: "A choice for JavaScript in Settings › Privacy › Sites: the site follows Settings › Privacy › JavaScript."),
                                   SitePanel.javaScriptAllowed, SitePanel.javaScriptNotAllowed]
                    let dropdown = DropdownButton()
                    dropdown.options = options.map { DropdownButton.Option(title: $0) }
                    dropdown.selectedIndex = javaScript ? 1 : 2
                    dropdown.onSelect = { [weak self] index in
                        let setting: Bool? = index == 0 ? nil : index == 1
                        SiteJavaScript.setChoice(setting, forSite: site)
                        self?.reloadPrivacy()
                        self?.layoutDocument()
                    }
                    return [makeRow(title, control: dropdown) { SiteJavaScript.forget(site: site) }]
                }
            }

            if let zoom = ZoomLevels.all[site], let url {
                let title = String(localized: "Zoom", comment: "Row in Settings › Privacy › Sites: this site's page zoom.")
                add(title) { [weak self] in
                    let stepper = ZoomStepper()
                    stepper.zoom = CGFloat(zoom)
                    stepper.onChange = { [weak self] value in
                        ZoomLevels.set(value, for: url)
                        self?.layoutDocument()
                    }
                    return [makeRow(title, control: stepper) { ZoomLevels.forget(host: site) }]
                }
            }

            if SiteControl.darkPage.isAvailable(in: controlContext) {
                let control = SiteControl.darkPage
                let title = control.title
                add(title) { [weak self] in
                    let choices = DarkPages.SiteChoice.allCases
                    let dropdown = DropdownButton()
                    dropdown.options = choices.map { DropdownButton.Option(title: SitePanel.title(of: $0)) }
                    dropdown.selectedIndex = choices.firstIndex(of: control.darkPageChoice(in: controlContext)) ?? 0
                    dropdown.onSelect = { [weak self] index in
                        control.write(.darkPage(choices[index]), in: controlContext)
                        self?.reloadPrivacy()
                        self?.layoutDocument()
                    }
                    return [makeRow(title, control: dropdown) { control.clear(in: controlContext) }]
                }
            }

            if SiteControl.keepAwake.isAvailable(in: controlContext) {
                let control = SiteControl.keepAwake
                let title = control.title
                add(title) { [weak self] in
                    let toggle = Toggle(isOn: control.isOn(in: controlContext))
                    toggle.onChange = { [weak self] on in
                        control.write(.keepAwake(on), in: controlContext)
                        self?.reloadPrivacy()
                        self?.layoutDocument()
                    }
                    return [makeRow(title, control: toggle) { control.clear(in: controlContext) }]
                }
            }

            // Same switches and names as Site Controls.
            // Kept from Clear Cookies… and quitting (#334).
            if kept.contains(site) {
                let title = String(localized: "Keep cookies", comment: "Row in Settings › Privacy › Sites: clearing every site's cookies, or clearing them when Zigzag quits, leaves this site's alone.")
                add(title) {
                    let toggle = Toggle(isOn: true)
                    toggle.onChange = { on in on ? KeptCookies.add(site, in: profile.id) : KeptCookies.remove(site, in: profile.id) }
                    return [makeRow(title, control: toggle) { KeptCookies.remove(site, in: profile.id) }]
                }
            }

            if SiteControl.fullScreenFills.isAvailable(in: controlContext) {
                let control = SiteControl.fullScreenFills
                let title = control.title
                add(title) { [weak self] in
                    let toggle = Toggle(isOn: control.fullScreenFill(in: controlContext) == .page)
                    toggle.onChange = { [weak self] on in
                        control.write(.fullScreenFills(on ? .page : .screen), in: controlContext)
                        self?.reloadPrivacy()
                        self?.layoutDocument()
                    }
                    return [makeRow(title, control: toggle) { control.clear(in: controlContext) }]
                }
            }

            if SiteControl.cookieBanners.isAvailable(in: controlContext) {
                let control = SiteControl.cookieBanners
                let title = control.title
                add(title) { [weak self] in
                    let toggle = Toggle(isOn: control.isOn(in: controlContext))
                    toggle.onChange = { [weak self] on in
                        control.write(.cookieBanners(on), in: controlContext)
                        self?.reloadPrivacy()
                        self?.layoutDocument()
                    }
                    return [makeRow(title, control: toggle) { control.clear(in: controlContext) }]
                }
            }

            if SiteControl.adBlocking.isAvailable(in: controlContext) {
                let control = SiteControl.adBlocking
                let title = control.title
                add(title) { [weak self] in
                    let toggle = Toggle(isOn: control.isOn(in: controlContext))
                    toggle.onChange = { [weak self] on in
                        control.write(.adBlocking(on), in: controlContext)
                        self?.reloadPrivacy()
                        self?.layoutDocument()
                    }
                    return [makeRow(title, control: toggle) { control.clear(in: controlContext) }]
                }
            }

            if url != nil, ExtensionStore.extensionsOffSites(in: profile).contains(site) {
                let title = String(localized: "Extensions", comment: "Row in Settings › Privacy › Sites: whether extensions run on this site.")
                add(title) { [weak self] in
                    let toggle = Toggle(isOn: false)
                    toggle.onChange = { [weak self] on in
                        guard let self else { return }
                        var off = ExtensionStore.extensionsOffSites(in: profile)
                        if on { off.remove(site) } else { off.insert(site) }
                        ExtensionStore.setExtensionsOffSites(off, in: profile)
                        self.reloadPrivacy()
                        self.layoutDocument()
                    }
                    return [makeRow(title, control: toggle) {
                        var off = ExtensionStore.extensionsOffSites(in: profile)
                        off.remove(site)
                        ExtensionStore.setExtensionsOffSites(off, in: profile)
                    }]
                }
            }

            if SiteControl.compatibility.isAvailable(in: controlContext) {
                let control = SiteControl.compatibility
                let title = control.title
                add(title) { [weak self] in
                    let toggle = Toggle(isOn: control.isOn(in: controlContext))
                    toggle.onChange = { [weak self] on in
                        control.write(.compatibility(on), in: controlContext)
                        self?.reloadPrivacy()
                        self?.layoutDocument()
                    }
                    return [makeRow(title, control: toggle) { control.clear(in: controlContext) }]
                }
            }

            if let boost = SiteBoosts.all[site], !boost.zaps.isEmpty {
                let zaps = boost.zaps
                let title = String(localized: "Zapped elements", comment: "Row in Settings › Privacy › Sites: elements hidden on this site.")
                let detail = String(localized: "\(zaps.count) hidden", comment: "Under Zapped elements in Settings › Privacy › Sites: how many elements are hidden. The number is that count.")
                add(title, detail) {
                    [makeRow(title, detail: detail, control: NSView()) {
                        SiteBoosts.restoreZaps(forSite: site)
                        PageBoosts.refreshOpenTabs(site: site)
                    }]
                }
                add(zaps.flatMap { [boost.name(forZap: $0), $0] }.joined(separator: " "), nested: true) { [weak self] in self?.zapRows(boost, site: site) ?? [] }
            }

            if SiteBoosts.all[site]?.hasStyle == true {
                let title = String(localized: "Custom style", comment: "Row in Settings › Privacy › Sites: CSS of your own on this site.")
                add(title) {
                    [makeRow(title, control: NSView()) {
                        guard var boost = SiteBoosts.all[site] else { return }
                        boost.style = ""
                        SiteBoosts.set(boost, forSite: site)
                        PageBoosts.refreshOpenTabs(site: site)
                    }]
                }
            }
            if SiteControl.userAgent.isAvailable(in: controlContext) {
                let control = SiteControl.userAgent
                let title = control.title
                let agent = control.userAgentChoice(in: controlContext)
                let builtIn = SiteUserAgents.builtIn(for: url)
                let detail = agent == nil ? builtIn?.note : nil
                add(title, detail ?? "") { [weak self] in
                    // The same menu as Site Controls (#720).
                    let choices = SiteUserAgents.offered(with: agent, builtIn: builtIn)
                    let dropdown = DropdownButton()
                    dropdown.options = choices.map { SiteUserAgents.option($0, builtIn: builtIn) }
                    dropdown.selectedIndex = choices.firstIndex(of: agent) ?? 0
                    dropdown.onSelect = { [weak self] index in
                        control.write(.userAgent(choices[index]), in: controlContext)
                        self?.reloadPrivacy()
                        self?.layoutDocument()
                    }
                    // Nothing kept to clear: the menu is the way to change it.
                    guard agent == nil else { return [makeRow(title, control: dropdown) { control.clear(in: controlContext) }] }
                    return [makeRow(title, detail: detail, control: dropdown, clear: nil)]
                }
            }
            if SiteControl.crossSiteCookies.isAvailable(in: controlContext) {
                let control = SiteControl.crossSiteCookies
                let title = control.title
                let choice = control.crossSiteCookieChoice(in: controlContext)
                let detail = SiteCookiePolicy.detail(for: choice)
                add(title, detail) { [weak self] in
                    guard WebKitPrivateAPI.supportsCookieExceptions else {
                        return [makeRow(title, control: NSView()) { control.clear(in: controlContext) }]
                    }
                    let choices = SiteCookiePolicy.choices
                    let dropdown = DropdownButton()
                    let menu = SiteCookiePolicy.menu(forSite: controlContext.site, in: controlContext.profileID)
                    dropdown.options = menu.titles.map { DropdownButton.Option(title: $0) }
                    dropdown.selectedIndex = menu.selected
                    dropdown.onSelect = { [weak self] index in
                        control.write(.crossSiteCookies(choices[index]), in: controlContext)
                        self?.reloadPrivacy()
                        self?.layoutDocument()
                    }
                    return [makeRow(title, detail: detail, control: dropdown) { control.clear(in: controlContext) }]
                }
            }
            if SiteIcons.all[site] != nil {
                let title = String(localized: "Site icon", comment: "Row in Settings › Privacy › Sites: an icon you set for this site in Site Controls (Change Site Icon…), shown for its tabs, pinned tabs and favorites.")
                add(title) { [makeRow(title, control: NSView()) { SiteIcons.forget(site: site) }] }
            }
            if let certificate = ClientCertificates.kept(host: site, profile: profile.id) {
                let title = String(localized: "Certificate", comment: "Row in Settings › Privacy › Sites: the certificate from your Keychain this site is always sent.")
                add(title, certificate.name) {
                    [makeRow(title, detail: certificate.name, control: NSView()) {
                        ClientCertificates.forget(site: site, profile: profile.id)
                        ClientCertificates.forgetSessions(site: site, in: profile.storeIfMade)
                    }]
                }
            }

            guard !rows.isEmpty else { continue }
            // The first 30 by name, as with site data, then the rest on request.
            guard showsAll || listed < 30 else { more += 1; continue }
            listed += 1
            let forget = PillButton(title: String(localized: "Forget", comment: "Button on a site's row in Settings › Privacy › Sites: forgets every choice made for it."))
            forget.onClick = { [weak self] _ in
                if let origin {
                    SitePermissions.forgetEverything(origin: origin, profile: profile.id)
                    // Also clears session answers the card reads (postponed or denied apps, Site Controls rows).
                    ExternalLinks.forgetAnswers(origin: origin)
                    PopupNotice.forgetAnswers(origin: origin)
                    WebNotifications.shared.removeAll(origin: origin, profile: profile.id)
                }
                self?.forgetPermissionsChanged(for: site)
                for control in SiteControl.allCases { control.clear(in: controlContext) }
                var off = ExtensionStore.extensionsOffSites(in: profile)
                off.remove(site)
                ExtensionStore.setExtensionsOffSites(off, in: profile)
                ZoomLevels.forget(host: site)
                SiteJavaScript.forget(site: site)
                ClientCertificates.forget(site: site, profile: profile.id)
                ClientCertificates.forgetSessions(site: site, in: profile.storeIfMade)
                SiteBoosts.forget(site: site)
                PageBoosts.refreshOpenTabs(site: site)
                SiteIcons.forget(site: site)
                KeptCookies.remove(site, in: profile.id)
                self?.reloadPrivacy()
                self?.layoutDocument()
            }
            let siteURL = URL(string: origin ?? "https://\(site)")
            let favicon = SiteIcons.all[site].map(IconChoice.pageIcon) ?? siteURL.flatMap { FaviconStore.shared.cachedIcon(for: $0) } ?? SettingsIcon.symbol("globe")
            // What's kept for it, counted as Site Controls lists it: zapped elements are one.
            let header = FormRow(title: site, detail: FoldStyle.settingsSummary(rows.filter { !$0.nested }.count), icon: favicon, control: forget)
            header.keywords = site
            let makers = rows.map(\.make)
            items.append((site, header, rows.map(\.words).joined(separator: " "), { makers.flatMap { $0() } }))
        }
        sitesListed = listed + more
        sitesListedAll = showsAll
        for item in items { sitesGroup.add(fold("site \(item.site)", header: item.header, contents: item.contents, in: sitesListed, build: item.build)) }
        if more > 0 {
            let all = PillButton(title: String(localized: "Show All", comment: "Button under the first 30 sites in Settings › Privacy."))
            all.onClick = { [weak self] _ in
                self?.sitesShowAll = true
                self?.reloadPrivacy()
                self?.layoutDocument()
            }
            sitesGroup.add(FormRow(title: String(localized: "\(more) more sites", comment: "Under the first 30 sites in Settings › Privacy, beside Show All."), control: all))
        }
    }

    /// Each zapped element of `site`, newest first, with × to show it again: the newest five, then the rest on request.
    private func zapRows(_ boost: SiteBoost, site: String) -> [FormRow] {
        let zaps = boost.zaps
        let shown = zapsShowAll.contains(site) ? zaps.count : 5
        var rows: [FormRow] = zaps.reversed().prefix(shown).map { selector in
            let name = boost.name(forZap: selector)
            let x = IconButton(symbol: "xmark", size: .compact, toolTip: SiteBoosts.restoreTitle)
            x.setAccessibilityLabel(SiteBoosts.restoreLabel(name))
            x.onClick = { [weak self] _ in
                SiteBoosts.unzap(selector, forSite: site)
                PageBoosts.refreshOpenTabs(site: site)
                self?.reloadPrivacy()
                self?.layoutDocument()
            }
            let row = FormRow(title: name, detail: name == selector ? nil : selector, control: x)
            row.isNested = true
            row.detailTruncatesMiddle = true
            row.detailIsCode = true
            row.toolTip = selector
            row.keywords = site
            return row
        }
        if zaps.count > shown {
            let all = PillButton(title: String(localized: "Show All", comment: "Button under the first 30 sites in Settings › Privacy."))
            all.onClick = { [weak self] _ in
                self?.zapsShowAll.insert(site)
                self?.reloadPrivacy()
                self?.layoutDocument()
            }
            let more = FormRow(title: String(localized: "\(zaps.count - shown) more", comment: "Under the newest five zapped elements of a site in Settings › Privacy › Sites, beside Show All: how many more there are."),
                               control: all)
            more.isNested = true
            more.keywords = site
            rows.append(more)
        }
        return rows
    }

    /// A box in a list of `count`, open or folded as it was left while Settings stays open, else as long lists start.
    private func fold(_ key: String, header: FormRow, rows: [FormRow], in count: Int) -> FoldBox {
        let box = FoldBox(key: key, header: header, rows: rows, isOpen: folds[key] ?? FoldStyle.opensByDefault(count: count))
        box.onToggle = { [weak self] box, open in self?.setFold(box, open) }
        return box
    }

    /// The same, its rows made by `build` the first time it opens or a search looks inside (`FoldBox`). `build`
    /// mustn't hold Settings strongly. No `build`: a card with nothing inside.
    private func fold(_ key: String, header: FormRow, contents: String?, in count: Int, build: (() -> [FoldRow])?) -> FoldBox {
        let box = FoldBox(key: key, header: header, contents: contents, isOpen: folds[key] ?? FoldStyle.opensByDefault(count: count), build: build)
        box.onToggle = { [weak self] box, open in self?.setFold(box, open) }
        return box
    }

    /// A box opened or folded: remembered unless a search opened it, and the page makes room for it.
    private func setFold(_ box: FoldBox, _ open: Bool) {
        if !box.isFound { folds[box.key] = open }
        FoldStyle.animate(in: documentView, { [weak self] in
            box.setOpen(open)
            self?.layoutDocument()
        }, completion: { box.settle() })
    }

    /// What websites keep, read again where it's listed (with more than one profile that's Website Data, and
    /// Privacy has no use for it): when the pane is shown, not each time a site's permission changes.
    private func reloadListedSiteData() {
        guard isRead(.privacy) else { return }
        if !(pane == .privacy && hasManyProfiles) { reloadSiteData() }
    }

    /// Forgets a site's in-pane changes along with it, so it doesn't reappear briefly.
    private func forgetPermissionsChanged(for site: String) {
        permissionsChangedHere = permissionsChangedHere.filter { key in
            guard let origin = key.split(separator: "|", maxSplits: 1).first.map(String.init) else { return false }
            return SiteOrigin.label(origin) != site
        }
    }

    /// Settings › Developer's sizes: each with its width and height, and its ×.
    private func reloadPageSizes() {
        pageSizesGroup.removeAllRows()
        let sizes = PageSizes.all
        if sizes.isEmpty {
            pageSizesGroup.add(FormRow.empty(String(localized: "Sizes you add show up here.", comment: "Explanation under “None yet” in Settings › Developer › Page Sizes.")))
        }
        list("developer sizes", in: pageSizesGroup, summary: String(localized: "\(sizes.count) sizes", comment: "Heads the folded list of page sizes in Settings › Developer, there when more than three are listed: how many."),
             words: sizes.map { "\($0.name) \($0.dimensions)" }) {
            sizes.map { size in
                let remove = IconButton(symbol: "xmark", size: .compact,
                                        toolTip: String(localized: "Remove \(size.name)", comment: "Tooltip of the × on a row in Settings: takes a site, a language, a page size or a local server, by name, off its list."))
                remove.onClick = { _ in PageSizes.remove(size) }
                return FormRow(title: size.name, detail: size.dimensions, control: remove)
            }
        }
    }

    /// A list of one row per thing: as it is while short, in one box headed by how many once it's longer (#536),
    /// folded until opened and its rows made then. `rows` mustn't hold Settings strongly.
    private func list(_ key: String, in group: FormGroup, summary: String, words: [String], rows: @escaping () -> [FormRow]) {
        guard words.count > FoldStyle.openUpTo else { rows().forEach(group.add); return }
        let header = FormRow(title: summary, control: NSView())
        // On the page under its heading, as Site Search's Built In: no card around a list's one box.
        let box = fold(key, header: header, contents: words.joined(separator: " "), in: words.count, build: rows)
        box.isPlain = true
        group.add(box)
    }

    /// The box of WebKit's flags of one status, headed by its name and how many: made the first time it shows, its
    /// rows when it opens or a search looks in it.
    private func flagBox(_ status: FeatureFlags.Status, _ flags: [FeatureFlags.Flag]) -> FoldBox {
        if let box = flagBoxes[status] { return box }
        let listed = FeatureFlags.flags(status, in: flags, matching: [])
        let header = FormRow(title: status.title, detail: String(localized: "\(listed.count) flags", comment: "Under a kind of feature flag, like Stable, in Settings › Developer › Feature Flags: how many flags it has."),
                             control: NSView())
        let words = listed.map { "\($0.name) \($0.details) \($0.key) \(FeatureFlags.zigzagDefault($0) ?? "")" }.joined(separator: " ")
        let box = fold("flags \(status)", header: header, contents: words, in: listed.count) { [weak self] in self?.flagRows(listed) ?? [] }
        flagBoxes[status] = box
        return box
    }

    /// The rows of WebKit's flags, each with its switch and, once changed, a quiet "Changed" before it.
    private func flagRows(_ listed: [FeatureFlags.Flag]) -> [FormRow] {
        listed.map { flag in
            let toggle = Toggle(isOn: FeatureFlags.isOn(flag))
            toggle.onChange = { on in FeatureFlags.set(on, for: flag) }
            toggle.setAccessibilityLabel(flag.name)
            let changed = PillButton(title: String(localized: "Reset", comment: "Button beside the switch of a WebKit feature flag in Settings › Developer that you changed: puts it back to its default."))
            changed.setAccessibilityLabel(String(localized: "Reset \(flag.name)", comment: "VoiceOver name of the Reset button beside a feature flag in Settings › Developer. The placeholder is the flag's name."))
            changed.onClick = { _ in FeatureFlags.set(flag.defaultValue, for: flag) }
            changed.isHidden = !FeatureFlags.isChanged(flag)
            let control = NSStackView(views: [changed, toggle])
            control.spacing = Tokens.Space.x3
            control.alignment = .centerY
            // WebKit's own words, never translated. A line that only says the name again isn't shown.
            let details = flag.details == flag.name ? nil : flag.details
            let row = FormRow(title: flag.name, detail: FeatureFlags.zigzagDefault(flag).map { [details, $0].compactMap { $0 }.joined(separator: " ") } ?? details,
                              control: control)
            row.keywords = flag.key
            flagControls[flag.key] = (flag, row, toggle, changed)
            return row
        }
    }

    /// A flag changed, here or elsewhere: each switch shows what's in effect, and "Changed" where it isn't WebKit's default.
    private func refreshFlags() {
        for (flag, row, toggle, changed) in flagControls.values {
            let on = FeatureFlags.isOn(flag)
            if toggle.isOn != on { toggle.isOn = on }
            let unchanged = !FeatureFlags.isChanged(flag)
            if changed.isHidden != unchanged {
                changed.isHidden = unchanged
                row.needsLayout = true
            }
        }
        if pane == .developer, !isSearching { layoutDocument() }
    }

    /// Settings › Developer's list: each site you develop on, with its ×.
    private func reloadDevelopmentSites() {
        developmentSitesGroup.removeAllRows()
        let sites = DevelopmentSites.sites
        if sites.isEmpty {
            developmentSitesGroup.add(FormRow.empty(String(localized: "Sites you turn Developer Mode on for show up here.", comment: "Explanation under “None yet” in Settings › Developer.")))
        }
        list("developer sites", in: developmentSitesGroup, summary: String(localized: "\(sites.count) sites", comment: "Heads the folded list of sites in Developer Mode in Settings › Developer, there when more than three are listed: how many."),
             words: sites) {
            sites.map { site in
                let remove = IconButton(symbol: "xmark", size: .compact,
                                        toolTip: String(localized: "Remove \(site)", comment: "Tooltip of the × on a row in Settings: takes a site, a language, a page size or a local server, by name, off its list."))
                remove.onClick = { _ in DevelopmentSites.remove(site) }
                let favicon = URL(string: "http://\(site)").flatMap { FaviconStore.shared.cachedIcon(for: $0) } ?? SettingsIcon.symbol("globe")
                return FormRow(title: site, icon: favicon, control: remove)
            }
        }
    }

    /// Settings › Developer's list of local servers whose certificate is trusted across launches, each with its ×. The
    /// list is the profile's chosen in the column: a choice is never another profile's.
    private func reloadTrustedCertificates() {
        trustedCertificatesGroup.removeAllRows()
        let profileID = profile.id
        certificatesProfile = profileID
        let sites = CertificateExceptions.rememberedSites(in: profileID)
        // Empty, it says so as the lists beside it do, rather than leaving a gap under its heading.
        if sites.isEmpty {
            trustedCertificatesGroup.add(FormRow.empty(String(localized: "Servers whose certificate you trust show up here.", comment: "Explanation under “None yet” in Settings › Developer › Trusted Certificates.")))
        }
        list("developer certificates", in: trustedCertificatesGroup, summary: String(localized: "\(sites.count) servers", comment: "Heads the folded list of trusted certificates in Settings › Developer, there when more than three are listed: how many local servers."),
             words: sites.map(\.name)) {
            sites.map { site in
                let remove = IconButton(symbol: "xmark", size: .compact,
                                        toolTip: String(localized: "Remove \(site.name)", comment: "Tooltip of the × on a row in Settings: takes a site, a language, a page size or a local server, by name, off its list."))
                remove.onClick = { _ in CertificateExceptions.forgetRemembered(site, of: profileID) }
                return FormRow(title: site.name, icon: SettingsIcon.symbol("lock"), control: remove)
            }
        }
    }

    /// The list of what websites keep, its search, order and Remove All, wired once.
    private func buildSiteData() {
        siteDataGroup.add(siteDataList)
        siteDataList.changed = { [weak self] grew in self?.siteDataChanged(grew) }
        siteDataList.onRemove = { [weak self] entry in self?.confirmRemove([entry]) }
        siteDataList.onClear = { [weak self] entry, kind in self?.confirmClear(kind, of: entry) }
        siteDataToolbar.search.field.delegate = self
        siteDataToolbar.sort.onSelect = { [weak self] index in
            self?.siteDataList.model?.order = SiteDataSort(rawValue: index) ?? .name
        }
        siteDataToolbar.removeAll.onClick = { [weak self] _ in
            guard let self, let model = self.siteDataList.model else { return }
            self.confirmRemove(model.shown, all: !model.isFiltering)
        }
        siteDataChanged(false)
    }

    /// The profile's list: kept from the last time it was shown, and read again in the background, so it shows
    /// at once and never empties while it's looked at. Only read where it's listed.
    private func reloadSiteData(afterClearing: Bool = false) {
        let timing = SettingsTiming.begin("reloadSiteData"); defer { timing.end() }
        counted("siteData")
        let profile = profile
        let model = siteDataModels[profile.id] ?? {
            let model = SiteDataModel(source: WebKitSiteData(store: profile.store))
            siteDataModels[profile.id] = model
            return model
        }()
        if siteDataList.model !== model {
            model.query = siteDataToolbar.search.stringValue
            model.order = SiteDataSort(rawValue: siteDataToolbar.sort.selectedIndex) ?? .name
            siteDataList.showsAll = false
            siteDataList.model = model
        }
        model.refresh(afterClearing: afterClearing)
    }

    /// The list changed what it shows: the toolbar follows, and the page lays out again if the list's height or
    /// the toolbar's width changed.
    private func siteDataChanged(_ grew: Bool) {
        let model = siteDataList.model
        let before = (siteDataToolbar.removeAll.title, siteDataToolbar.removeAll.isHidden, siteDataHadSizes)
        siteDataToolbar.setRemoveTitle(filtering: model?.isFiltering ?? false)
        siteDataToolbar.removeAll.isHidden = model?.shown.isEmpty ?? true
        siteDataHadSizes = model?.hasSizes ?? false
        if siteDataToolbar.sort.selectedIndex != model?.order.rawValue ?? 0 { siteDataToolbar.sort.selectedIndex = model?.order.rawValue ?? 0 }
        let toolbarChanged = before != (siteDataToolbar.removeAll.title, siteDataToolbar.removeAll.isHidden, siteDataHadSizes)
        guard !isLayingOutDocument, grew || toolbarChanged, window != nil else { return }
        layoutDocument()
    }

    /// Asks before clearing one kind of a site's data, from its box in Stored by Websites (#368).
    private func confirmClear(_ kind: WebsiteData.Kind, of entry: SiteDataEntry) {
        guard let model = siteDataList.model else { return }
        let site = entry.site
        switch kind {
        case .cache:
            confirm(title: String(localized: "Clear the cache for \(site)?", comment: "Title of the sheet that clears one site's cache, from its box in Settings › Privacy › Stored by Websites; the site, like apple.com."),
                    message: String(localized: "Its pages load a little slower the first time you open them again. You stay signed in.", comment: "Message of the sheet that clears one site's cache, from its box in Settings › Privacy › Stored by Websites."),
                    action: String(localized: "Clear Cache", comment: "Button of the sheet that clears the cache."), destructive: false) {
                Task { @MainActor in await model.clear(.cache, of: entry) }
            }
        case .cookies:
            confirm(title: String(localized: "Clear cookies and saved data for \(site)?", comment: "Title of the sheet that clears one site's cookies and saved data, from its box in Settings › Privacy › Stored by Websites; the site, like apple.com."),
                    message: String(localized: "You’ll be signed out of \(site), and its saved data is deleted, like drafts and offline copies. This can’t be undone. Its cache stays, and your passwords, pinned tabs and history stay too.",
                                    comment: "Message of the sheet that clears one site's cookies and saved data, from its box in Settings › Privacy › Stored by Websites; the site, like apple.com."),
                    action: String(localized: "Clear Cookies and Saved Data", comment: "Button of the sheet that clears cookies and saved data.")) {
                Task { @MainActor in await model.clear(.cookies, of: entry) }
            }
        }
    }

    /// Asks before removing sites' data: one site by its name, the ones a search shows by how many, or all.
    private func confirmRemove(_ entries: [SiteDataEntry], all: Bool = false) {
        guard let model = siteDataList.model, !entries.isEmpty else { return }
        let signsOut = entries.contains { $0.kinds.contains(.cookies) }
        let title: String, message: String, action: String
        if all {
            title = String(localized: "Remove data for every site?", comment: "Title of the sheet that removes every site's data, from Remove All in Settings › Privacy › Stored by Websites.")
            message = Words.sentences(String(localized: "You’ll be signed out of every site, and pages load fresh next time. Your passwords, pinned tabs and history stay.",
                                             comment: "Message of the sheet that removes every site's data, from Remove All in Settings › Privacy › Stored by Websites."),
                                      ProfileSheets.onlyNote(profile.id))
            action = String(localized: "Remove All", comment: "Button of the sheet that removes every site's data, or every site a search shows, in Settings › Privacy.")
        } else if entries.count == 1, let site = entries.first?.site {
            title = String(localized: "Remove data for \(site)?", comment: "Title of the sheet that removes one site's data; the site, like apple.com.")
            message = signsOut
                ? String(localized: "You’ll be signed out of \(site), and its pages load fresh next time.", comment: "Message of the sheet that removes one site's data.")
                : String(localized: "Its pages load fresh next time.", comment: "Message of the sheet that removes one site's data.")
            action = String(localized: "Remove", comment: "Button of the sheet that removes one site's data.")
        } else {
            let count = entries.count
            title = String(localized: "Remove data for the \(count) sites shown?", comment: "Title of the sheet that removes the data of the sites a search shows in Settings › Privacy › Stored by Websites; how many, always more than one.")
            message = signsOut
                ? String(localized: "You’ll be signed out of them, and their pages load fresh next time.", comment: "Message of the sheet that removes the data of the sites a search shows in Settings › Privacy.")
                : String(localized: "Their pages load fresh next time.", comment: "Message of the sheet that removes the data of the sites a search shows in Settings › Privacy, none of them with cookies.")
            action = String(localized: "Remove All", comment: "Button of the sheet that removes every site's data, or every site a search shows, in Settings › Privacy.")
        }
        confirm(title: title, message: message, action: action) {
            Task { @MainActor in
                if all { await model.removeAllShown() } else { await model.remove(entries) }
            }
        }
    }

    /// Settings › General › Installed Apps: each site installed as an app, with its toolbar's switch and Remove, which
    /// asks first.
    private func reloadWebApps() {
        guard isRead(.general) else { return }
        let timing = SettingsTiming.begin("reloadWebApps"); defer { timing.end() }
        counted("webApps")
        webAppsGroup.removeAllRows()
        installedAppLinksToggle.isOn = InstalledAppLinks.isEnabled
        installedAppLinksToggle.onChange = { on in InstalledAppLinks.isEnabled = on }
        let linksRow = FormRow(
            title: String(localized: "Open clicked links in installed apps", comment: "A setting in Settings › General, under Installed Apps: whether links you click open in the site’s installed app."),
            detail: String(localized: "Links you click open in the site’s installed app after you allow it. Private windows and new tabs stay in Zigzag.", comment: "Explanation under “Open clicked links in installed apps” in Settings › General."),
            control: installedAppLinksToggle)
        linksRow.keywords = String(localized: "web app dock install application links clicked open", comment: "Words that find the installed app link option in Settings. Not shown.")
        installedAppLinksRow = linksRow
        webAppsGroup.add(linksRow)
        let store = WebAppStore.shared
        store.pruneMissing()
        for app in store.apps.sorted(by: { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) {
            let place = store.place(of: app)
            // On a disk that isn't connected: it stays listed, and Open and Show in Finder wait for the disk.
            let offline = place == .diskNotConnected
            let remove = PillButton(title: String(localized: "Remove…", comment: "Button on an installed app's row in Settings › General › Installed Apps."))
            remove.setAccessibilityLabel(String(localized: "Remove “\(app.name)”", comment: "VoiceOver label of the Remove button on an installed app's row in Settings › General; the app's name."))
            remove.onClick = { [weak self] _ in
                self?.confirm(title: String(localized: "Remove \(app.name)?", comment: "Title of the sheet that removes a site installed as an app. The placeholder is the app's name."),
                              message: offline
                                  ? String(localized: "It leaves this list, and the app stays on its disk. You stay signed in to the site in Zigzag.", comment: "Message of the sheet that removes a site installed as an app whose disk isn't connected, so the app itself can't be deleted.")
                                  : String(localized: "The app is deleted from your Applications folder. You stay signed in to the site in Zigzag.", comment: "Message of the sheet that removes a site installed as an app."),
                              action: String(localized: "Remove", comment: "Button of the sheet that removes a site installed as an app.")) {
                    WebAppStore.shared.remove(app.id)
                }
            }
            var detail = app.url.host() ?? app.url.absoluteString
            if hasManyProfiles, let profile = Library.shared.directory.profile(app.profileID) {
                detail = String(localized: "\(detail) on \(profile.displayName)", comment: "Under an installed app in Settings › General with more than one profile: the site, then the profile it uses, like “github.com on Work”.")
            }
            if offline {
                detail = String(localized: "On a disk that isn’t connected", comment: "Under an installed app in Settings › General, in place of its site, when the app is on an external disk that isn't connected now.")
            }
            // Its toolbar, on or off: off, the app's window is just the page with the traffic lights over it.
            let toolbarLabel = Label(String(localized: "Toolbar", comment: "Beside the switch on an installed app's row in Settings › General: whether its window shows back, forward, reload and its name on top."),
                                     font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
            let toolbar = Toggle(isOn: app.showsToolbar)
            toolbar.setAccessibilityLabel(String(localized: "Show toolbar in “\(app.name)”", comment: "VoiceOver label of the switch on an installed app's row in Settings › General; the app's name."))
            toolbar.onChange = { on in WebAppStore.shared.setShowsToolbar(on, for: app.id) }
            // Where it is, without knowing the folder: the app selected in Finder.
            let finder = PillButton(title: String(localized: "Show in Finder", comment: "Button on an installed app's row in Settings › General: shows the app itself, selected in its folder in Finder."))
            finder.setAccessibilityLabel(String(localized: "Show “\(app.name)” in Finder", comment: "VoiceOver label of the Show in Finder button on an installed app's row in Settings › General; the app's name."))
            finder.onClick = { _ in WebAppStore.shared.revealInFinder(app) }
            let open = Self.openButton(for: app)
            open.isEnabled = !offline
            finder.isEnabled = !offline
            let controls = NSStackView(views: [toolbarLabel, toolbar, open, finder, remove])
            controls.spacing = Tokens.Space.x2
            controls.setCustomSpacing(Tokens.Space.x4, after: toolbar)
            var icon = SettingsIcon.symbol("app")
            if case .found(let bundle) = place { icon = NSWorkspace.shared.icon(forFile: bundle.path) }
            let row = FormRow(title: app.name, detail: detail, icon: icon, control: controls)
            row.keywords = String(localized: "web app dock install application", comment: "Words that find Installed Apps with Find a setting in Settings. Not shown.")
            webAppsGroup.add(row)
        }
    }

    /// What an installed app's Open does: the same as its Dock icon, so an open window comes forward.
    static var openWebApp: @MainActor (WebApp) -> Void = { WebAppInstaller.launch($0) }

    /// Open on an installed app's row (#355), before Show in Finder.
    static func openButton(for app: WebApp) -> PillButton {
        let open = PillButton(title: String(localized: "Open", comment: "Button on an installed app's row in Settings › General: opens the app, or brings its window forward."))
        open.setAccessibilityLabel(String(localized: "Open “\(app.name)”", comment: "VoiceOver label of the Open button on an installed app's row in Settings › General; the app's name."))
        open.onClick = { _ in openWebApp(app) }
        return open
    }

    private func confirm(title: String, message: String, action: String, destructive: Bool = true, then run: @escaping () -> Void) {
        ConfirmSheet.show(in: self, title: title, message: message, confirmTitle: action, destructive: destructive) { confirmed in
            if confirmed { run() }
        }
    }


    /// Checks every extension from the store now and says what came of it; one update that wants more access opens
    /// its review sheet (#406).
    private func checkForUpdates() {
        guard checkUpdatesButton.isEnabled else { return }
        let title = checkUpdatesButton.title
        checkUpdatesButton.title = String(localized: "Checking…", comment: "The Check for Updates button in Settings › Extensions while it checks.")
        checkUpdatesButton.isEnabled = false
        layoutDocument()
        Task { @MainActor [weak self] in
            let check = await ExtensionStore.checkForUpdatesIfDue(force: true)
            guard let self else { return }
            checkUpdatesButton.title = title
            checkUpdatesButton.isEnabled = true
            layoutDocument()
            Toast.show(check.summary, symbol: check.failed > 0 ? "exclamationmark.triangle" : "checkmark", duration: 4, over: self, area: bounds)
            if check.waiting.count == 1, let id = check.waiting.first, let controller = browser {
                controller.reviewExtensionUpdate(id)
            }
        }
    }

    /// Get Extensions: which store to open.
    private func showGetExtensionsMenu(from button: PillButton) {
        let entries: [MenuPanel.Entry] = ExtensionStore.Shop.allCases.map { shop in
            .item(MenuPanel.Item(title: shop.title) { [weak self] in self?.getExtensions(from: shop) })
        }
        button.isSelected = true
        MenuPanel.show(entries, from: button) { [weak button] in button?.isSelected = false }
    }

    private func getExtensions(from shop: ExtensionStore.Shop) {
        guard let controller = browser else { return }
        controller.tabManager.newTab(url: shop.url)
        controller.window?.makeKeyAndOrderFront(nil)
    }

    #if DEBUG
    /// The bridge's getextensions: the Get Extensions menu, as a click opens it.
    func debugShowGetExtensionsMenu() {
        func pills(in view: NSView) -> [PillButton] { view.subviews.flatMap { ($0 as? PillButton).map { [$0] } ?? pills(in: $0) } }
        let title = getExtensionsButton.title
        guard let button = pills(in: self).first(where: { $0.title == title && !$0.isHidden && $0.window != nil }) else { return }
        showGetExtensionsMenu(from: button)
    }
    #endif

    /// Favicons come in at any size; a menu wants 16 points.
    private static func menuIcon(_ icon: NSImage) -> NSImage {
        let copy = icon.copy() as! NSImage
        copy.size = NSSize(width: 16, height: 16)
        return copy
    }
}

/// A shortcut's keys as small keycaps, as Settings › Shortcuts draws them, for a row elsewhere that names one.
final class KeyCaps: NSView {
    var keys: [String] = [] {
        didSet {
            guard keys != oldValue else { return }
            caps.forEach { $0.removeFromSuperview() }
            caps = keys.map { KeyCap($0) }
            caps.forEach(addSubview)
            setAccessibilityLabel(keys.joined(separator: " "))
            invalidateIntrinsicContentSize()
            needsLayout = true
        }
    }
    private var caps: [KeyCap] = []

    nonisolated override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize {
        NSSize(width: caps.reduce(0) { $0 + $1.width } + Tokens.Space.x1 * CGFloat(max(0, caps.count - 1)), height: Tokens.Metric.keyCapHeight)
    }
    override var fittingSize: NSSize { intrinsicContentSize }

    override func layout() {
        super.layout()
        var x: CGFloat = 0
        for cap in caps {
            cap.frame = NSRect(x: x, y: (bounds.height - Tokens.Metric.keyCapHeight) / 2, width: cap.width, height: Tokens.Metric.keyCapHeight)
            x = cap.frame.maxX + Tokens.Space.x1
        }
    }
}

/// One shortcut: what it does, and its keys drawn as small keycaps. Click it to give it new keys.
final class ShortcutRow: InteractiveView, FoldRow {
    /// By name, and by its keys whichever way you type them: "⌘L", "⌘ L", or "command L".
    var searchText: String { Self.searchText(title: title.stringValue, keys: keys) }

    /// What a shortcut is found by, also before its row is made.
    static func searchText(title: String, keys: [String]) -> String {
        let names = [
            "⌘": "command cmd", "⇧": "shift", "⌥": "option alt", "⌃": "control ctrl",
            Shortcuts.globe: "fn globe",
            Shortcuts.hyper: "hyper hypr command cmd shift option alt control ctrl ⌃⌥⇧⌘",
        ]
        let spoken = keys.map { names[$0] ?? $0 }.joined(separator: " ")
        let shortcut = String(localized: "shortcut", comment: "A word that finds keyboard shortcuts with Find a setting in Settings. Not shown.")
        return title + " " + shortcut + " " + keys.joined() + " " + keys.joined(separator: " ") + " " + spoken
    }

    /// Its text starts at the row's padding, as a plain row's.
    var textInset: CGFloat { Tokens.Page.groupPad }
    private var keys: [String] = []
    private let item: NSMenuItem?
    /// What changing its keys does: a menu item's, or an extension command's.
    private let editor: Editor?
    struct Editor {
        let isCustom: () -> Bool
        /// Gives the keys pressed, or none; the name of the command they were taken from, or why they can't be had.
        let set: (NSEvent?) -> Outcome
        let reset: () -> Void
    }
    enum Outcome { case done(takenFrom: String?), refused(String) }
    private let title: Label
    private let note = Label("", font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
    private var caps: [KeyCap] = []
    private let field = ColorView(color: .clear)
    private let hover = FoldStyle.hoverShape()
    private let fieldLabel = Label("", font: Tokens.Font.small(.medium), color: Tokens.Color.textSecondary)
    private let resetButton = IconButton(symbol: "arrow.uturn.backward", size: .compact, toolTip: String(localized: "Back to Zigzag’s Shortcut", comment: "Tooltip of the button that puts a changed shortcut back, in Settings › Shortcuts."))
    /// An × beside the keys while the pointer is on the row or you're typing new ones: the command keeps no shortcut,
    /// for one that gets in a page's way. Delete does the same while typing.
    private let removeButton = IconButton(symbol: "xmark", size: .compact, toolTip: String(localized: "Remove Shortcut", comment: "Tooltip of the × beside a shortcut in Settings › Shortcuts: the command is left with no keys."))
    private var monitor: Any?
    private var isRecording = false { didSet { refresh(); refreshRemove() } }
    /// Called after the keys change, so the list can redraw rows that lost theirs.
    var onChange: (() -> Void)?
    private static weak var recording: ShortcutRow?

    /// A row for a menu item, which you can change.
    convenience init(title text: String, item: NSMenuItem) {
        let editor = Editor(isCustom: { Shortcuts.isCustom(item) }, set: { press in
            let keys = press.map(Shortcuts.spellings(of:)) ?? [.none]
            if let fixed = keys.lazy.compactMap({ Shortcuts.reserved($0) }).first {
                return .refused(String(localized: "Used for “\(fixed)”", comment: "In Settings › Shortcuts while recording, when the keys belong to a fixed command; its name."))
            }
            if #available(macOS 15.4, *), let other = press.flatMap(ExtensionShortcuts.combo(from:)).flatMap({ ExtensionShortcuts.extensionUsing($0) }) {
                return .refused(ExtensionShortcuts.message(for: .otherExtension(other)))
            }
            let taken = Shortcuts.set(keys, for: item)
            return .done(takenFrom: taken.map { $0.title.hasSuffix("…") ? String($0.title.dropLast()) : $0.title })
        }, reset: { Shortcuts.reset(item) })
        self.init(title: text, keys: Shortcuts.caps(item), item: item, editor: editor)
    }

    /// A row for keys that can be changed some other way (an extension's command).
    init(title text: String, keys: [String], item: NSMenuItem? = nil, editor: Editor) {
        self.item = item
        self.editor = editor
        title = Label(text, font: Tokens.Font.row(), color: Tokens.Color.textPrimary)
        super.init(frame: NSRect(x: 0, y: 0, width: 492, height: Tokens.Page.groupRowHeight))
        setup(keys: keys)
        toolTip = String(localized: "Click to change", comment: "Tooltip of a shortcut in Settings › Shortcuts.")
        onClick = { [weak self] _ in self?.startRecording() }
        resetButton.onClick = { [weak self] _ in
            guard let self, let editor = self.editor else { return }
            editor.reset()
            self.finish(taken: nil)
        }
        removeButton.onClick = { [weak self] _ in
            guard let self, let editor = self.editor else { return }
            _ = editor.set(nil)
            self.finish(taken: nil)
        }
    }

    /// A fixed row, like ⌘1–9, which can't be changed.
    init(title text: String, keys: [String]) {
        item = nil
        editor = nil
        title = Label(text, font: Tokens.Font.row(), color: Tokens.Color.textPrimary)
        super.init(frame: NSRect(x: 0, y: 0, width: 492, height: Tokens.Page.groupRowHeight))
        setup(keys: keys)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    private func setup(keys: [String]) {
        self.keys = keys
        title.wrapWhenLong()
        // The keyboard's ring follows these corners; the hover has its own, inset.
        layer?.cornerRadius = Tokens.Radius.group
        layer?.cornerCurve = .continuous
        addSubview(hover)
        addSubview(title)
        addSubview(note)
        note.isHidden = true
        for key in keys {
            let cap = KeyCap(key)
            addSubview(cap)
            caps.append(cap)
        }
        field.wantsLayer = true
        field.layer?.cornerRadius = Tokens.Radius.field
        field.layer?.cornerCurve = .continuous
        fieldLabel.alignment = .center
        field.addSubview(fieldLabel)
        field.isHidden = true
        addSubview(field)
        resetButton.isHidden = !(editor?.isCustom() ?? false)
        addSubview(resetButton)
        removeButton.setAccessibilityLabel(String(localized: "Remove Shortcut", comment: "Tooltip of the × beside a shortcut in Settings › Shortcuts: the command is left with no keys."))
        addSubview(removeButton)
        refreshRemove()
        setAccessibilityRole(editor == nil ? .staticText : .button)
        let name = title.stringValue, shortcut = keys.joined(separator: " ")
        setAccessibilityLabel(keys.isEmpty
            ? String(localized: "\(name): no shortcut", comment: "Accessibility label of a command with no keys in Settings › Shortcuts.")
            : String(localized: "\(name): \(shortcut)", comment: "Accessibility label of a shortcut in Settings › Shortcuts: the command, then its keys."))
        refresh()
    }

    /// Shown under the title after a change: which command the keys came from.
    func say(_ text: String) {
        note.stringValue = text
        note.textColor = Tokens.Color.caution
        note.isHidden = false
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let pad = Tokens.Page.groupPad
        let h = Tokens.Page.controlHeight
        hover.frame = bounds.insetBy(dx: FoldStyle.hoverInset, dy: FoldStyle.hoverInset)
        var x = bounds.width - pad
        if isRecording {
            let w: CGFloat = 168
            x -= w
            field.frame = NSRect(x: x, y: (bounds.height - h) / 2, width: w, height: h)
            fieldLabel.frame = NSRect(x: Tokens.Space.x2, y: fieldLabel.centeredY(in: h), width: w - Tokens.Space.x4, height: fieldLabel.lineHeight)
        } else if caps.isEmpty && editor != nil {
            fieldLabel.stringValue = String(localized: "None", comment: "In place of the keys of a command with no shortcut, in Settings › Shortcuts.")
        } else {
            for cap in caps.reversed() {
                x -= cap.width
                cap.frame = NSRect(x: x, y: (bounds.height - Tokens.Metric.keyCapHeight) / 2, width: cap.width, height: Tokens.Metric.keyCapHeight)
                x -= Tokens.Space.x1
            }
        }
        if caps.isEmpty && editor != nil && !isRecording {
            // No keys: a quiet "None" where the caps would be.
            let w = fieldLabel.inkWidth + Tokens.Space.x2
            x -= w
            field.frame = NSRect(x: x, y: (bounds.height - h) / 2, width: w, height: h)
            fieldLabel.frame = NSRect(x: 0, y: fieldLabel.centeredY(in: h), width: w, height: fieldLabel.lineHeight)
        }
        if !removeButton.isHidden {
            let b = removeButton.frame.width
            x -= b + Tokens.Space.x2
            removeButton.frame.origin = NSPoint(x: x, y: (bounds.height - b) / 2)
        }
        if !resetButton.isHidden {
            let b = resetButton.frame.width
            x -= b + Tokens.Space.x2
            resetButton.frame.origin = NSPoint(x: x, y: (bounds.height - b) / 2)
        }
        let width = titleWidth(for: bounds.width)
        title.fitLines(width)
        let titleHeight = title.height(forWidth: width)
        if note.isHidden && titleHeight == title.lineHeight {
            title.frame = NSRect(x: pad - Label.inset, y: title.centeredY(in: bounds.height), width: width, height: titleHeight)
        } else {
            let block = titleHeight + (note.isHidden ? 0 : note.lineHeight)
            title.frame = NSRect(x: pad - Label.inset, y: (bounds.height - block) / 2, width: width, height: titleHeight)
            note.frame = NSRect(x: pad - Label.inset, y: title.frame.maxY, width: width, height: note.lineHeight)
        }
    }

    /// The room its name has at `width`, left of the keys and buttons.
    private func titleWidth(for width: CGFloat) -> CGFloat {
        let pad = Tokens.Page.groupPad
        var x = width - pad
        if isRecording {
            x -= 168
        } else if caps.isEmpty && editor != nil {
            x -= fieldLabel.inkWidth + Tokens.Space.x2
        } else {
            x -= caps.map { $0.width + Tokens.Space.x1 }.reduce(0, +)
        }
        // The × shows on hover: its room is kept, so a long name doesn't rewrap under the pointer.
        if editor != nil && !caps.isEmpty { x -= removeButton.frame.width + Tokens.Space.x2 }
        if !resetButton.isHidden { x -= resetButton.frame.width + Tokens.Space.x2 }
        return max(0, x - pad - Tokens.Space.x4)
    }

    /// One row's height, or more for a name longer than its room.
    func height(for width: CGFloat) -> CGFloat {
        let titleHeight = title.height(forWidth: titleWidth(for: width))
        guard titleHeight > title.lineHeight else { return Tokens.Page.groupRowHeight }
        return max(Tokens.Page.groupRowHeight, Tokens.Page.groupRowPad * 2 + titleHeight + (note.isHidden ? 0 : note.lineHeight))
    }

    override func stateDidChange(animated: Bool) {
        refresh()
        refreshRemove()
    }

    private func refreshRemove() {
        let shown = editor != nil && !caps.isEmpty && (isHovered || isRecording)
        guard removeButton.isHidden == shown else { return }
        removeButton.isHidden = !shown
        needsLayout = true
    }

    private func refresh() {
        let editable = editor != nil
        let fill: NSColor? = isRecording ? nil : editable && isPressed ? Tokens.Color.pressedFill : editable && isHovered ? Tokens.Color.hoverFill : nil
        hover.color = fill
        caps.forEach { $0.isHidden = isRecording }
        let none = caps.isEmpty && editable
        field.isHidden = !(isRecording || none)
        // Recording looks like a field being typed in: the soft fill and the window's accent ring.
        let accent = Brand.Theme.for(self).accent
        field.layer?.borderColor = isRecording ? cgColor(accent.withAlphaComponent(Tokens.Color.focusAlpha)) : nil
        field.layer?.borderWidth = isRecording ? Tokens.Metric.fieldRing : 0
        field.layer?.backgroundColor = isRecording ? cgColor(Tokens.Color.fieldFill) : nil
        if !isRecording && none { fieldLabel.stringValue = String(localized: "None", comment: "In place of the keys of a command with no shortcut, in Settings › Shortcuts."); fieldLabel.textColor = Tokens.Color.textTertiary }
        needsLayout = true
    }

    // MARK: Recording

    private func startRecording() {
        guard let editor, !isRecording else { return }
        ShortcutRow.recording?.stopRecording()
        ShortcutRow.recording = self
        isRecording = true
        showHeld([])
        window?.makeFirstResponder(nil)
        monitor = TouchPress.addMonitor(matching: [.keyDown, .flagsChanged, .leftMouseDown]) { [weak self] event in
            guard let self else { return event }
            return self.record(event, for: editor)
        }
    }

    /// A key or a click while recording; nil when the row takes it.
    private func record(_ event: NSEvent, for editor: Editor) -> NSEvent? {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        switch event.type {
        case .leftMouseDown:
            // A click anywhere else ends it, unchanged.
            if event.window !== window || !bounds.contains(convert(event.locationInWindow, from: nil)) { stopRecording() }
            return event
        case .flagsChanged:
            // Letting go of the keys leaves the reason up.
            if let held = refusedHolding, modifiers.isSubset(of: held) { refusedHolding = modifiers; return nil }
            refusedHolding = nil
            showHeld(modifiers)
            return nil
        default:
            let plain = modifiers.isEmpty
            if plain && event.keyCode == 53 { stopRecording(); return nil }
            if plain && (event.keyCode == 51 || event.keyCode == 117) {
                _ = editor.set(nil)
                finish(taken: nil)
                return nil
            }
            guard Shortcuts.combo(from: event) != nil else {
                refuse(String(localized: "Add ⌘, ⌥ or ⌃", comment: "In Settings › Shortcuts while recording, when the keys need a modifier."), holding: modifiers)
                return nil
            }
            switch editor.set(event) {
            case .refused(let why):
                refuse(why, holding: modifiers)
            case .done(let taken):
                finish(taken: taken)
            }
            return nil
        }
    }

    /// The modifiers still held since the field said why keys weren't taken; nil while it doesn't.
    private var refusedHolding: NSEvent.ModifierFlags?

    /// Says why the keys weren't taken, until another modifier goes down or recording ends.
    private func refuse(_ why: String, holding modifiers: NSEvent.ModifierFlags) {
        fieldLabel.stringValue = why
        fieldLabel.textColor = Tokens.Color.caution
        refusedHolding = modifiers
    }

    /// While recording: the modifiers you're holding, so you can see the shortcut forming.
    private func showHeld(_ flags: NSEvent.ModifierFlags) {
        var held = ""
        if flags.isSuperset(of: Shortcuts.hyperFlags) {
            held = Shortcuts.hyper
        } else {
            if flags.contains(.control) { held += "⌃" }
            if flags.contains(.option) { held += "⌥" }
            if flags.contains(.shift) { held += "⇧" }
            if flags.contains(.command) { held += "⌘" }
        }
        fieldLabel.stringValue = held.isEmpty ? String(localized: "Type a shortcut", comment: "In Settings › Shortcuts while recording a new shortcut.") : held + " …"
        fieldLabel.textColor = held.isEmpty ? Tokens.Color.textSecondary : Tokens.Color.textPrimary
    }

    private func finish(taken name: String?) {
        stopRecording()
        ShortcutRow.lastTaken = name.map { (item: item, from: $0) }
        onChange?()
    }

    /// The last change that took keys from another command, said on the row once the list redraws.
    static var lastTaken: (item: NSMenuItem?, from: String)?

    func showTakenNoteIfNeeded() {
        guard let taken = ShortcutRow.lastTaken, taken.item === item else { return }
        say(String(localized: "Taken from “\(taken.from)”, which has no shortcut now",
                   comment: "Under a shortcut in Settings › Shortcuts, after it took keys from another command; that command's name."))
    }

    private func stopRecording() {
        if let monitor { TouchPress.removeMonitor(monitor) }
        monitor = nil
        refusedHolding = nil
        if ShortcutRow.recording === self { ShortcutRow.recording = nil }
        isRecording = false
    }

    #if DEBUG
    func debugRecord() { startRecording() }
    /// A key as the row gets it while recording.
    func debugPress(_ event: NSEvent) { _ = editor.map { record(event, for: $0) } }
    var debugField: String { fieldLabel.stringValue }
    var debugNote: String? { note.isHidden ? nil : note.stringValue }
    var debugReset: IconButton { resetButton }
    var debugRemove: IconButton { removeButton }
    var debugTitle: String { title.stringValue }
    #endif

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { stopRecording() }
    }
}

final class FlippedView: NSView {
    nonisolated override var isFlipped: Bool { true }
}

enum DefaultBrowser {
    static var isDefault: Bool {
        guard let url = URL(string: "https://example.com"),
              let app = NSWorkspace.shared.urlForApplication(toOpen: url) else { return false }
        return app.standardizedFileURL == Bundle.main.bundleURL.standardizedFileURL
            || Bundle(url: app)?.bundleIdentifier == Bundle.main.bundleIdentifier
    }

    /// Said when macOS leaves the browser as it was without being told no, as a managed Mac refuses: the row and the
    /// menu item still offer the change, and System Settings › Desktop & Dock is where the Mac keeps it.
    static var notChanged: String {
        Words.sentences(String(localized: "macOS didn’t change your default browser.",
                                comment: "First sentence of the toast after Set as Default, or Zigzag › Set as Default Browser, when macOS left the default browser as it was without being told no, as on a managed Mac."),
                        String(localized: "Choose Zigzag in System Settings › Desktop & Dock.",
                                comment: "Second sentence of the toast after Set as Default when macOS left the default browser as it was. System Settings and Desktop & Dock are names macOS uses; match them."))
    }

    /// Whether macOS's answer to the question is the person saying no, which needs no word from Zigzag.
    static func wasCancelled(_ error: Error?) -> Bool {
        guard let error = error as NSError? else { return false }
        return (error.domain == NSCocoaErrorDomain && error.code == NSUserCancelledError)
            || (error.domain == NSOSStatusErrorDomain && error.code == -128)
    }

    /// `completion` hears whether the question was cancelled.
    static func make(completion: @escaping @MainActor @Sendable (_ cancelled: Bool) -> Void = { _ in }) {
        let app = Bundle.main.bundleURL
        // macOS asks once, for http, and that answer makes Zigzag the web browser. Asking for https at the same time
        // put a second, identical question on screen; it's only asked after, and only if the first didn't cover it.
        NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "http") { error in
            guard error == nil else {
                let cancelled = wasCancelled(error)
                DispatchQueue.main.async { completion(cancelled) }
                return
            }
            DispatchQueue.main.async {
                guard let https = URL(string: "https://example.com"),
                      NSWorkspace.shared.urlForApplication(toOpen: https)?.standardizedFileURL != app.standardizedFileURL else {
                    completion(false)
                    return
                }
                NSWorkspace.shared.setDefaultApplication(at: app, toOpenURLsWithScheme: "https") { error in
                    let cancelled = wasCancelled(error)
                    DispatchQueue.main.async { completion(cancelled) }
                }
            }
        }
    }
}

/// The language Zigzag shows when you pick one in Settings instead of leaving it to the Mac. Kept where macOS keeps
/// an app's own language, which System Settings › Language & Region › Applications writes too, so both agree.
enum AppLanguage {
    struct Choice {
        /// Nil: whatever the Mac's own languages pick.
        let code: String?
        let title: String
    }

    /// Zigzag's languages, English first, each once: a release build lists each twice, from its Info.plist and from
    /// its .lproj folders.
    private static var languages: [String] {
        Set(Bundle.main.localizations.filter { $0 != "Base" }).sorted { $0 == "en" ? true : $1 == "en" ? false : $0 < $1 }
    }

    static var choices: [Choice] {
        [Choice(code: nil, title: String(localized: "System (\(systemName))", comment: "First choice of the Language menu in Settings › General. The placeholder is the language the Mac would pick, named in itself."))]
            + languages.map { Choice(code: $0, title: ownName($0)) }
    }

    /// A language as its speakers write it.
    static func ownName(_ code: String) -> String {
        switch code {
        case "de": "Deutsch"
        case "en": "English"
        case "es": "Español"
        case "fr": "Français"
        case "it": "Italiano"
        case "ja": "日本語"
        case "ko": "한국어"
        case "nl": "Nederlands"
        case "pl": "Polski"
        case "pt-BR": "Português (Brasil)"
        case "ru": "Русский"
        case "tr": "Türkçe"
        case "zh-Hans": "简体中文"
        case "zh-Hant": "繁體中文"
        default: Locale(identifier: code).localizedString(forIdentifier: code) ?? code
        }
    }

    /// The language the Mac's own list picks from Zigzag's, ignoring a choice made here.
    static var systemName: String {
        let mac = CFPreferencesCopyValue("AppleLanguages" as CFString, kCFPreferencesAnyApplication, kCFPreferencesCurrentUser, kCFPreferencesAnyHost) as? [String] ?? ["en"]
        return ownName(Bundle.preferredLocalizations(from: languages, forPreferences: mac).first ?? "en")
    }

    /// The language picked for Zigzag alone, or nil to follow the Mac.
    static var chosen: String? {
        get {
            guard let id = Bundle.main.bundleIdentifier,
                  let own = UserDefaults.standard.persistentDomain(forName: id)?["AppleLanguages"] as? [String], !own.isEmpty else { return nil }
            return Bundle.preferredLocalizations(from: languages, forPreferences: own).first
        }
        set {
            if let newValue { UserDefaults.standard.set([newValue], forKey: "AppleLanguages") } else { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        }
    }
}

/// An empty list's block, as the app's empty pages have it: a symbol, a one-line title, one line saying what to do,
/// then the main action and a quieter one under it, all centered.
final class SettingsEmptyBlock: NSView, SettingsSizedRow, SettingsSearchable {
    private let icon = NSImageView()
    private let title: Label
    private let text: NSTextField
    private let primary: PillButton
    private let secondary: PillButton
    var searchText: String { title.stringValue + " " + text.stringValue }

    init(symbol: String, title: String, text: String, primary: PillButton, secondary: PillButton) {
        self.title = Label(title, font: Tokens.Font.heading(), color: Tokens.Color.textPrimary)
        self.text = .dialogText(text)
        self.primary = primary
        self.secondary = secondary
        super.init(frame: .zero)
        icon.image = Tokens.Symbol.image(symbol, size: Tokens.TypeSize.display)
        icon.imageScaling = .scaleNone
        icon.contentTintColor = Tokens.Color.textTertiary
        self.title.alignment = .center
        self.text.alignment = .center
        [icon, self.title, self.text, primary, secondary].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    private static let pad = Tokens.Space.x10
    private static let iconSide = Tokens.Space.x8
    private func textWidth(_ width: CGFloat) -> CGFloat { min(Tokens.EmptyState.textWidth, width) }

    func height(for width: CGFloat) -> CGFloat {
        let control = Tokens.Page.controlHeight
        return Self.pad + Self.iconSide + Tokens.Space.x3 + title.lineHeight + Tokens.Space.x1 + text.wrappedHeight(textWidth(width))
            + Tokens.Space.x5 + control + Tokens.Space.x1 + control + Self.pad
    }

    override func layout() {
        super.layout()
        let w = bounds.width, control = Tokens.Page.controlHeight
        var y = Self.pad
        icon.frame = NSRect(x: round((w - Self.iconSide) / 2), y: y, width: Self.iconSide, height: Self.iconSide)
        y += Self.iconSide + Tokens.Space.x3
        title.frame = NSRect(x: 0, y: y, width: w, height: title.lineHeight)
        y += title.lineHeight + Tokens.Space.x1
        let tw = textWidth(w), th = text.wrappedHeight(tw)
        text.frame = NSRect(x: round((w - tw) / 2), y: y, width: tw, height: th)
        y += th + Tokens.Space.x5
        let pw = primary.fittingWidth
        primary.frame = NSRect(x: round((w - pw) / 2), y: y, width: pw, height: control)
        y += control + Tokens.Space.x1
        let sw = secondary.fittingWidth
        secondary.frame = NSRect(x: round((w - sw) / 2), y: y, width: sw, height: control)
    }
}
