import AppKit

/// A row in the sidebar list. Tabs, bookmarks and "New Tab" all share one look.
class SidebarRowView: InteractiveView {
    let icon = FaviconView()
    let title = Label()
    /// 1 = just looked at, down to the faded floor for tabs left alone a long time.
    var freshness: CGFloat = 1 { didSet { if oldValue != freshness { applyFreshness() } } }
    /// While lifted for dragging, the row draws as selected-ish with a shadow.
    var isLifted = false { didSet { stateDidChange(animated: false) } }
    override func touchLiftChanged() { isLifted = isTouchLifted }
    /// On its way out of the list: it takes no more clicks while it folds away.
    var isLeaving = false
    override func hitTest(_ point: NSPoint) -> NSView? { isLeaving ? nil : super.hitTest(point) }

    /// Set while the list's sliding card travels to this row: the row draws no card of its own until it lands.
    var holdsCardBack = false { didSet { if oldValue != holdsCardBack { stateDidChange(animated: false) } } }
    /// Picked with ⌘ or ⇧ along with others, to drag or act on together.
    var isMarked = false { didSet { if oldValue != isMarked { stateDidChange(animated: true) } } }
    /// A pinned page that's open: the open wash, as on a favorite's tile, so you can tell which are loaded.
    var showsOpenCard = false { didSet { if oldValue != showsOpenCard { stateDidChange(animated: false) } } }
    /// A split stacked in the folded column: its pages rest on one fill, as a split favorite's do (#1028).
    var restsOnTile = false { didSet { if oldValue != restsOnTile { stateDidChange(animated: false) } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        drawsMenu = true
        layer?.cornerRadius = Tokens.Sidebar.rowRadius
        layer?.cornerCurve = .continuous
        title.font = Tokens.Font.sidebarRow()
        // Long titles fade at the end (`Label.fadesTail`).
        title.fadesTail = true
        addSubview(icon)
        addSubview(title)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// In the sidebar folded to icons (#737): the icon alone, in the row's middle.
    var iconOnly = false { didSet { if iconOnly != oldValue { iconOnlyChanged() } } }
    func iconOnlyChanged() {
        title.isHidden = iconOnly
        needsLayout = true
    }

    /// A title beside the icon in the narrow column, before it widens over the page.
    var compactTitle = false { didSet { if compactTitle != oldValue { compactTitleChanged() } } }
    func compactTitleChanged() { needsLayout = true }

    /// Space reserved at the trailing edge for accessory buttons.
    var trailingAccessoryWidth: CGFloat { 0 }

    /// Whether `layout` fades the title; false when a subclass places and fades it later (tabs, under the close button,
    /// and folders, before the chevron).
    var fadesTitleInLayout: Bool { true }

    /// From the row's edge to its icon.
    static let inset = Tokens.Sidebar.rowInset
    /// Where a title's text frame starts after an icon frame ends: the icon gap, less the label's own padding, so the
    /// first letter sits exactly `Sidebar.iconGap` from the icon.
    static let titleOffset = Tokens.Sidebar.iconGap - Label.inset
    /// Where every title's first letter sits in a row: the text column.
    static var textX: CGFloat { inset + Tokens.Sidebar.favicon + Tokens.Sidebar.iconGap }
    /// A row's own buttons sit this far in from its trailing edge, as far as from its top and bottom.
    static var buttonEdge: CGFloat { (Tokens.Sidebar.rowHeight - Tokens.Sidebar.rowButton) / 2 }

    /// In the folded column widened on the right (#1010): the row as its mirror image, the icon at its trailing end
    /// where the column has it and the title before it.
    var iconTrailing = false { didSet { if iconTrailing != oldValue { needsLayout = true } } }
    /// How deep in `layout` the row is: the outermost one mirrors it, once everything is placed.
    private var layoutDepth = 0
    func beginLayout() { layoutDepth += 1 }
    func endLayout() {
        layoutDepth -= 1
        guard layoutDepth == 0, iconTrailing else { return }
        for view in subviews {
            var frame = view.frame
            // A short title stands by its icon, not at the row's far end.
            if let label = view as? Label, !label.isHidden {
                let fits = label.inkWidth + Label.inset * 2
                if fits < frame.width { frame.size.width = fits }
            }
            frame.origin.x = bounds.width - frame.maxX
            view.frame = frame
        }
        didMirror()
    }
    /// What sits on an icon's corner goes back on it: icons move in the mirror image but aren't turned round.
    func didMirror() {}

    override func layout() {
        beginLayout()
        defer { endLayout() }
        super.layout()
        let iconSize = Tokens.Sidebar.favicon
        icon.frame = NSRect(x: Self.inset, y: (bounds.height - iconSize) / 2, width: iconSize, height: iconSize)
        // Its icon alone has no title to place: squeezed into the tile, it would be drawn again each time it's back.
        if !iconOnly {
            let titleX = icon.frame.maxX + Self.titleOffset
            let titleHeight = title.lineHeight
            let trailing = trailingAccessoryWidth > 0 ? trailingAccessoryWidth + Self.buttonEdge : Self.inset - Label.inset
            // Center the caps on the icon, not the line box (which sits low).
            title.frame = NSRect(x: titleX, y: title.centeredY(in: bounds.height), width: max(0, bounds.width - titleX - trailing), height: titleHeight)
            if fadesTitleInLayout { title.fadeTail() }
        }
        if layer?.sublayers?.contains(where: { $0.name == "rim" && !$0.isHidden }) == true { setCardRim(true) }
        refreshCardShadowPath()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        refreshCardShadowPath()
    }

    override func stateDidChange(animated: Bool) {
        let base: NSColor?
        // While the list slides the card here from the row it was on, this row leaves its own card to it.
        let showsCard = (isSelected && !holdsCardBack) || isLifted
        if showsCard {
            base = isHovered ? Tokens.Chrome.cardHover : Tokens.Chrome.card
        } else if isMarked {
            base = Brand.Theme.for(self).accent.withAlphaComponent(isHovered ? 0.26 : 0.2)
        } else if isSelected {
            // Waiting for the sliding card: no wash of its own under the pointer, so one card arrives, not a second box.
            base = nil
        } else if isPressed {
            base = Tokens.Chrome.pressed
        } else if showsOpenCard {
            let step: Tokens.Chrome.OpenStep = isHovered ? .hover : .rest
            // A folded split's fill is a tile's: it lies on the closed one, so it never falls under it.
            base = restsOnTile ? Tokens.Chrome.tileWash(step, on: washGrounds) : Tokens.Chrome.openWash(step, on: washGrounds)
        } else if isHovered {
            base = Tokens.Chrome.hover
        } else {
            base = restsOnTile ? Tokens.Chrome.tile : nil
        }
        // Hover comes and goes at once, both ways: you sweep over these rows all day, and a fade there only reads
        // as lag. Only a change you made (picking rows) eases in.
        let animates = animated && !isHovered && isMarked
        if !animates { layer?.removeAnimation(forKey: "backgroundColor") }
        layer?.set(backgroundColor: base.map { cgColor($0) }, animated: animates)
        // The tab you're on: a soft light card of the space's color, a crisp quiet edge and a shadow-sm. A row picked
        // up to carry stands off the list.
        if isLifted {
            setLifted(true)
        } else {
            Tokens.Motion.withoutAnimation {
                // An open pinned page has its wash and no edge (#351).
                layer?.borderWidth = showsCard ? Tokens.Metric.hairline : 0
                layer?.borderColor = cgColor(Tokens.Chrome.cardEdge)
                setCardShadow(showsCard)
            }
            setCardRim(showsCard)
        }
        applyFreshness()
    }

    /// While the pointer is on Clear, the rows it would close sink back, so you see what goes before you click.
    var isAboutToClear = false {
        didSet {
            guard oldValue != isAboutToClear else { return }
            Tokens.Motion.animate(Tokens.Motion.feedback) { self.applyFreshness(animated: true) }
        }
    }

    /// The views that fade: icon and title, or every part's on a split row.
    var fadingViews: [NSView] { [icon, title] }

    func applyFreshness(animated: Bool = false) {
        let visible = isAboutToClear ? 0.18 : isSelected || isHovered || isLifted || isMarked ? 1 : freshness
        for view in fadingViews { (animated ? view.animator() : view).alphaValue = visible }
    }

    // MARK: Typing a name

    /// Whether typing ended with a key (Return, Tab), not because another view is taking the keyboard.
    static func endedByKey(_ ended: Notification) -> Bool {
        (ended.userInfo?[NSText.movementUserInfoKey] as? Int).map { $0 != NSTextMovement.other.rawValue } ?? false
    }

    /// The keyboard once a name is typed. `toPage`: back to the page, as after the command bar; not while another view
    /// is taking it, or the page would never hear that it lost it.
    func giveKeyboardBack(toPage: Bool) {
        window?.makeFirstResponder(window?.contentView)
        if toPage { (window?.windowController as? BrowserWindowController)?.commandBarRestoreFocus() }
    }

    // MARK: Used again

    /// Set while a row set aside by the list is set up for its next place: nothing on it turns into place.
    var isSettingUp = false
    /// Whether the list may set this row aside for another: not while it leaves, is pressed or is carried.
    var canBeReused: Bool { !isLeaving && !isPressed && !isLifted }

    /// Set aside, hidden: lets go of what it showed and how the pointer left it, so the next row starts as a new one.
    func resetForReuse() {
        hoverChanged = nil
        if isHovered { isHovered = false }
        holdsCardBack = false
        isMarked = false
        if isAboutToClear { isAboutToClear = false }
        alphaValue = 1
        layer?.removeAllAnimations()
        layer?.mask = nil
    }
}

/// The selected tab's card on its own, for the moment it slides between rows: the same fill, edge and shadow-sm.
final class SelectionCardView: NSView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = Tokens.Sidebar.rowRadius
        layer?.cornerCurve = .continuous
        layer?.borderWidth = Tokens.Metric.hairline
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        refreshCardShadowPath()
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        refreshCardShadowPath()
    }

    func refresh() {
        Tokens.Motion.withoutAnimation {
            layer?.backgroundColor = cgColor(Tokens.Chrome.card)
            layer?.borderColor = cgColor(Tokens.Chrome.cardEdge)
            setCardShadow(true)
        }
        setCardRim(true)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refresh()
    }
}

/// A tab (or a bookmark's live page).
final class TabRowView: SidebarRowView, NSTextFieldDelegate {
    private(set) var tab: Tab?
    private var token: SignalToken?
    private var attentionToken: SignalToken?
    /// Question count when the dots last drew, so one for another row doesn't redraw every row.
    private var waitingQuestions = 0
    let closeButton = TabRowView.rowButton("xmark", toolTip: String(localized: "Close Tab", comment: "Tooltip of a button on a tab's row in the sidebar."))
    /// The speaker of a page that's playing (or muted): sits in the ×'s place at rest, and just left of × on hover or
    /// selection. Clicking one mutes or unmutes that page.
    let audioButton = TabRowView.speakerButton()
    let partnerAudioButton = TabRowView.speakerButton()
    /// A tab given to AI apps (#607): their glyph after the title, in its quieter ink; a click takes the tab back.
    let givenButton = TabRowView.givenButton()
    /// The same for a split's other pages, each after its own title: made the first time one shows.
    private var partGivenButtons: [Int: IconButton] = [:]
    private var givenToken: SignalToken?

    // Developer Mode (#141): each page of the row that's in it has the mode's chip on its icon's corner
    // (`FaviconView.developerBadge`), as a sleeping page has its ring, so the site you're building is told from the
    // one that's live at a glance without the row growing a second line or a frame. Pointing at the icon says so, with
    // the host; the hover card says so too.

    /// Which of the row's parts are in Developer Mode, in `half(at:)`'s order.
    private var developerParts: [Bool] {
        let pages: [Tab?] = isSplit ? [tab, partner] + extraPages : [tab]
        return pages.map { $0?.isDevelopment == true }
    }

    /// The parts of a row whose pages are `inMode` (one for a row of one page) that carry the chip, in the same order:
    /// each in Developer Mode, renaming or not, at rest, under the pointer and selected alike.
    nonisolated static func developerBadges(inMode: [Bool]) -> [Int] { inMode.indices.filter { inMode[$0] } }

    /// What pointing at a page in Developer Mode says: the mode, then the host with its port and without "www."
    /// ("localhost:3000"), the line Arc puts under the title.
    static func developerTip(for url: URL?) -> String {
        [DeveloperTool.modeName, developerHost(of: url)].compactMap { $0 }.joined(separator: "\n")
    }

    nonisolated static func developerHost(of url: URL?) -> String? {
        guard let url, let host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty else { return nil }
        var name = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        if name.contains(":") { name = "[\(name)]" }
        return url.port.map { "\(name):\($0)" } ?? name
    }

    var showsDeveloperMode: Bool { !Self.developerBadges(inMode: developerParts).isEmpty }

    static func rowButton(_ symbol: String, toolTip: String) -> IconButton {
        let button = IconButton(symbol: symbol, size: Tokens.Sidebar.rowButton, symbolSize: Tokens.Sidebar.rowGlyph, toolTip: toolTip)
        button.radius = Tokens.Radius.small + 1
        return button
    }
    /// A page's speaker: a row button sized and tinted like the × so it sits cleanly in the × column.
    static func speakerButton() -> IconButton {
        let button = rowButton("speaker.wave.2", toolTip: String(localized: "Mute Tab", comment: "Tooltip of a button on a tab's row in the sidebar."))
        showSpeaker(button, muted: false)
        return button
    }

    /// The glyph on a given tab's row: drawn as the speaker is, no stock tooltip (VoiceOver has its name).
    static func givenButton() -> IconButton {
        let button = rowButton(GivenTabsWords.symbol, toolTip: "")
        button.toolTip = nil
        button.tint = Tokens.Color.textSecondary
        showAIGlyph(button, working: false)
        return button
    }

    /// The given glyph, or while an app works in the tab its pointer (#631), at the title's size.
    private static func aiGlyph(working: Bool) -> (image: NSImage, offset: CGSize, ink: CGSize) {
        if let known = aiGlyphs[working] { return known }
        let point = Tokens.Sidebar.rowText
        let symbol = working ? AIUseWords.symbol : GivenTabsWords.symbol
        let config = NSImage.SymbolConfiguration(pointSize: point, weight: .regular, scale: .small)
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(config) ?? NSImage()
        image.isTemplate = true
        let key = "row \(symbol) \(point)"
        // Its ink centered in the button, as the speaker's is.
        let glyph = (image, Tokens.Symbol.sharedInkOffsets(of: [image], keys: [key], reference: 0)[0], Tokens.Symbol.inkSize(of: image, key: key))
        aiGlyphs[working] = glyph
        return glyph
    }
    private static var aiGlyphs: [Bool: (image: NSImage, offset: CGSize, ink: CGSize)] = [:]

    private static func showAIGlyph(_ button: IconButton, working: Bool) {
        let glyph = aiGlyph(working: working)
        guard button.glyph !== glyph.image else { return }
        button.glyph = glyph.image
        button.glyphInk = glyph.offset
        button.setAccessibilityLabel(working ? AIUseWords.glyphLabel : GivenTabsWords.glyphLabel)
    }

    /// Given to AI apps, or an app at work in the page, given or not: the same place shows its pointer.
    private enum AIMark { case given, working }
    /// Each page's mark, in `half(at:)`'s order; none while renaming.
    private var aiMarks: [AIMark?] {
        let pages: [Tab?] = isSplit ? [tab, partner] + extraPages : [tab]
        return pages.map { page in
            guard renameField == nil, let page else { return nil }
            return AgentControl.shared.isWorking(page.id) ? .working : AgentControl.shared.isGiven(page.id) ? .given : nil
        }
    }
    /// The marks as the row last took them on.
    private var shownMarks: [AIMark?] = []
    private func shownMark(_ part: Int) -> AIMark? { shownMarks.indices.contains(part) ? shownMarks[part] : nil }
    /// The shown glyph's ink, for where the title ends before it.
    private func glyphInk(_ part: Int) -> CGSize { Self.aiGlyph(working: shownMark(part) == .working).ink }

    /// The glyph's button on one of the row's parts.
    private func glyphButton(part: Int) -> IconButton {
        if part == 0 { return givenButton }
        if let made = partGivenButtons[part] { return made }
        let button = TabRowView.givenButton()
        button.onClick = { [weak self] event in self?.pressGiven(part: part, event) }
        button.isHidden = true
        addSubview(button, positioned: .below, relativeTo: closeButton)
        partGivenButtons[part] = button
        return button
    }

    private func pressGiven(part: Int, _ event: NSEvent) {
        let pages = [tab, partner] + extraPages
        guard pages.indices.contains(part), let page = pages[part] else { return }
        // A tab you gave goes back to you; one an app uses in your tabs comes to the front, as the row would.
        guard AgentControl.shared.isGiven(page.id) else { onClick?(placed(event, on: glyphButton(part: part))); return }
        AgentControl.shared.takeBack(page.id)
    }

    /// `event` as a click on `button`: the row picks the page by where it is, and one from VoiceOver or the keyboard
    /// isn't on the button.
    private func placed(_ event: NSEvent, on button: IconButton) -> NSEvent {
        guard !button.bounds.contains(button.convert(event.locationInWindow, from: nil)) else { return event }
        return click(at: NSPoint(x: button.frame.midX, y: button.frame.midY), modifiers: event.modifierFlags) ?? event
    }

    /// A click at `point` (own coordinates), for a press with no place of its own.
    private func click(at point: NSPoint, modifiers: NSEvent.ModifierFlags) -> NSEvent? {
        NSEvent.mouseEvent(with: .leftMouseUp, location: convert(point, to: nil), modifierFlags: modifiers,
                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window?.windowNumber ?? 0,
                           context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
    }

    /// VoiceOver and the keyboard press a split's row on the page you're in, else its first.
    override func accessibilityPerformPress() -> Bool {
        guard isSplit else { return super.accessibilityPerformPress() }
        // From the keyboard, ⇧ picks rows as it does on any other.
        return press(part: focusedHalf, modifiers: hasKeyboardFocus ? NSApp.currentEvent?.modifierFlags ?? [] : [])
    }

    /// Presses one part of the row (`half(at:)`'s numbering), as a click in its middle does.
    private func press(part: Int, modifiers: NSEvent.ModifierFlags = []) -> Bool {
        layoutSubtreeIfNeeded()
        let spans = partSpans, place = extraCount == 0 && partnerLeads ? 1 - part : part
        guard isEnabled, let onClick, spans.indices.contains(place) else { return false }
        let along = (spans[place].start + spans[place].end) / 2
        guard let event = click(at: iconOnly ? NSPoint(x: bounds.midX, y: along) : NSPoint(x: along, y: bounds.midY), modifiers: modifiers) else { return false }
        onClick(event)
        return true
    }

    /// The speaker's glyph: the ×'s symbol size and weight, centered on the speaker's body so playing and muted share one place.
    static func showSpeaker(_ button: IconButton, muted: Bool) {
        let badge = SpeakerBadge.isBadge(button)
        button.alignsGlyphToPixels = !badge
        if badge { SpeakerBadge.show(button, muted: muted); return }
        let glyph = speakerGlyph(muted: muted)
        guard button.glyph !== glyph.image else { return }
        button.glyph = glyph.image
        button.glyphInk = glyph.ink
    }

    /// Playing and muted share one place: the speaker's body on the same pixels in both, set by the playing glyph's ink.
    private static func speakerGlyph(muted: Bool) -> (image: NSImage, ink: CGSize) {
        let point = Tokens.Sidebar.rowGlyph
        let key = "row speaker \(point)"
        if speakerGlyphs[key] == nil {
            let names = ["speaker.wave.2", "speaker.slash"], keys = names.map { "row speaker \($0) \(point)" }
            let images = names.map { name in
                let image = Tokens.Symbol.image(name, size: point)
                image.isTemplate = true
                return image
            }
            let inks = Tokens.Symbol.sharedInkOffsets(of: images, keys: keys, reference: 0)
            speakerGlyphs[key] = [(images[0], inks[0]), (images[1], inks[1])]
        }
        return speakerGlyphs[key]![muted ? 1 : 0]
    }
    private static var speakerGlyphs: [String: [(image: NSImage, ink: CGSize)]] = [:]

    /// A page's speaker as the badge on its icon's corner a favorite has (`SpeakerBadge`), or back to a row button.
    private static func showSpeaker(_ button: IconButton, badge: Bool, muted: Bool) {
        if badge {
            SpeakerBadge.style(button)
        } else if SpeakerBadge.isBadge(button) {
            SpeakerBadge.unstyle(button)
            button.setFrameSize(NSSize(width: Tokens.Sidebar.rowButton, height: Tokens.Sidebar.rowButton))
            button.radius = Tokens.Radius.small + 1
        }
        showSpeaker(button, muted: muted)
    }
    var onClose: (() -> Void)?

    /// Whether tabs are nested under this one, and shown or folded away; nil when none are.
    enum NestedTabs { case expanded, collapsed }
    var nestedTabs: NestedTabs? {
        didSet {
            guard oldValue != nestedTabs else { return }
            if let nestedTabs {
                let open = nestedTabs == .expanded
                // The folder's chevron: down while they show, right while they're folded, turning between the two.
                nestedButton.symbol = open ? "chevron.down" : "chevron.right"
                if oldValue != nil { FolderRowView.turn(nestedButton.layer, opening: open, size: nestedButton.bounds.size) }
                nestedButton.toolTip = open ? String(localized: "Hide Nested Tabs", comment: "Tooltip of the chevron on a tab's row in the sidebar that has tabs nested under it: folds them away.")
                    : String(localized: "Show Nested Tabs", comment: "Tooltip of the chevron on a tab's row in the sidebar whose nested tabs are folded away: shows them.")
                nestedButton.setAccessibilityValue(open ? 1 : 0)
            }
            setAccessibilityDisclosed(nestedTabs == .expanded)
            refreshAccessories()
        }
    }
    var onToggleNested: (() -> Void)?
    /// The chevron of a tab with tabs nested under it, in the column a folder's sits in. Made the first time it shows.
    private var madeNestedButton: IconButton?
    private var nestedButton: IconButton {
        if let madeNestedButton { return madeNestedButton }
        let button = TabRowView.rowButton("chevron.down", toolTip: "")
        button.tint = Tokens.Color.textTertiary
        button.wantsLayer = true
        button.setAccessibilityRole(.disclosureTriangle)
        button.onClick = { [weak self] _ in self?.onToggleNested?() }
        button.isHidden = true
        addSubview(button)
        madeNestedButton = button
        return button
    }
    private var showsNested: Bool { nestedTabs != nil && renameField == nil && !iconOnly }

    /// Bookmarks keep their own title; only the icon and state follow the page.
    var fixedTitle: String? { didSet { if fixedTitle != oldValue { refresh() } } }
    var isBookmark = false
    /// Called with the new name when a rename is committed (empty: go back to the page's own title).
    var onRename: ((String) -> Void)?
    var isRenaming: Bool { renameField != nil }
    private var renameField: PlainTextField?

    /// The page being renamed: in a row of several pages, the one whose part was double-clicked.
    private(set) var renamingPage: Tab?
    /// The pinned page being renamed, kept from the start: the row's split can change while you type. Nil for a tab.
    private(set) var renamingBookmarkID: UUID?
    /// Which part's name is being edited (`half(at:)`'s numbering).
    private(set) var renamingPart = 0
    /// The name the field opened with: left as it was, nothing is renamed.
    private var nameBefore = ""

    /// Double-click: the title becomes a field, the whole name selected. Return keeps it, Escape doesn't. In a row of
    /// several pages, the part at `point` (or `part`, or `page`'s part): the field takes that part's title, its icon
    /// staying; a part too narrow for a title gives the field the whole row for the moment, beside its own icon.
    func beginRename(at point: NSPoint? = nil, part: Int? = nil, page: Tab? = nil) {
        guard renameField == nil, let window else { return }
        let index = point.map(half(at:)) ?? part ?? page.flatMap { page in pages.firstIndex { $0 === page } } ?? 0
        renamingPart = partTitles.indices.contains(index) && (index == 0 || isSplit) ? index : 0
        let label = partTitles[renamingPart]
        let other = parts.indices.contains(renamingPart - 1) ? parts[renamingPart - 1] : nil
        renamingPage = renamingPart == 0 ? tab : other?.page
        renamingBookmarkID = renamingPart == 0 ? pinnedBookmarkID : other?.bookmarkID
        let field = PlainTextField(font: label.font ?? Tokens.Font.body(), placeholder: String(localized: "Name", comment: "Placeholder of the field that renames a tab, in its sidebar row."))
        // Away from its page, the pin's own name, not the title of the page it's on.
        field.stringValue = renamingPart == 0 ? pinName ?? label.stringValue : label.stringValue
        // The row's ink, so the name doesn't change color as you edit it.
        field.textColor = Brand.Theme.for(self).rowInk
        field.delegate = self
        field.onCancel = { [weak self] in self?.endRename(commit: false) }
        label.isHidden = true
        addSubview(field)
        renameField = field
        nameBefore = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        // The whole row is the name while you edit it: no close or audio button in the way.
        refreshAccessories()
        needsLayout = true
        layoutSubtreeIfNeeded()
        window.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    private func endRename(commit: Bool, toPage: Bool = true) {
        guard let field = renameField else { return }
        renameField = nil
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.removeFromSuperview()
        partTitles[renamingPart].isHidden = false
        // A group's other parts, set aside while one of them had the whole row.
        partViews.flatMap { $0 }.forEach { $0.alphaValue = 1 }
        ([divider] + (extraViews ?? []).map(\.divider)).forEach { $0.alphaValue = 1 }
        applyFreshness()
        refreshAccessories()
        if commit, name != nameBefore { onRename?(name) }
        renamingPage = nil
        renamingBookmarkID = nil
        renamingPart = 0
        giveKeyboardBack(toPage: toPage)
    }

    /// Each part's icon and title, in `half(at:)`'s order.
    private var partViews: [[NSView]] {
        [[icon, title], [partnerIcon, partnerTitle]] + (extraViews ?? []).map { [$0.icon, $0.title] }
    }
    /// The part (`half(at:)`'s numbering) a drag is carrying out of the row: faint in its place meanwhile.
    var carriedPart: Int? {
        didSet {
            guard oldValue != carriedPart else { return }
            if let oldValue, partViews.indices.contains(oldValue) { partViews[oldValue].forEach { $0.alphaValue = 1 } }
            needsLayout = true
        }
    }
    /// A split or group fades as one; while one part is renamed, the others stay hidden.
    override var fadingViews: [NSView] { renameField == nil ? partViews.flatMap { $0 } : super.fadingViews }

    /// The pinned page's own name, shown before the mark while it's away: "Apple / MacBook Pro".
    var pinName: String? { didSet { pinLabel.stringValue = pinName ?? ""; needsLayout = true } }
    private lazy var pinLabel: Label = {
        let label = Label("", font: Tokens.Font.sidebarRow(), color: Tokens.Color.textSecondary)
        label.fadesTail = true
        addSubview(label)
        return label
    }()

    /// The row's own page shows a different one from its pinned page: its × takes it back instead.
    var isAway = false {
        didSet {
            guard oldValue != isAway else { return }
            awayMark.isHidden = !isAway
            pinLabel.isHidden = !isAway
            refreshAccessories()
            needsLayout = true
        }
    }

    /// Always there while a pinned tab is away from its page: a short slanted stroke, the ribbon's own slant,
    /// between the icon and the title, so you can tell at a glance it isn't on its pinned page. A view, so it's mirrored
    /// and fades with the names.
    private lazy var awayMark: NSView = {
        let mark = NSView(frame: NSRect(x: 0, y: 0, width: 6, height: 11))
        mark.wantsLayer = true
        awayStroke.frame = mark.bounds
        mark.layer?.addSublayer(awayStroke)
        mark.isHidden = true
        addSubview(mark)
        return mark
    }()
    private lazy var awayStroke: CAShapeLayer = {
        let stroke = CAShapeLayer()
        stroke.lineWidth = 1.6
        stroke.lineCap = .round
        stroke.fillColor = nil
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 5, y: 10))
        path.addLine(to: CGPoint(x: 1, y: 1))
        stroke.path = path
        return stroke
    }()
    /// A pinned page none of whose pages is running (never opened, put to sleep, or not loaded yet since Zigzag
    /// reopened): no open card and no unload button, the way a pinned page that was never opened looks (#205).
    private(set) var isUnloaded = false { didSet { showsOpenCard = isBookmark && !isUnloaded } }

    /// Whether a page isn't running, for VoiceOver. `loaded`: nil for no page, which on a pinned page means never opened.
    nonisolated static func isNotRunning(pinned: Bool, loaded: Bool?) -> Bool { loaded == false || (pinned && loaded == nil) }

    /// Whether a pinned page's row, or a favorite's tile, has the open card: only while one of its pages is loaded.
    nonisolated static func showsOpenCard(pinned: Bool, loaded: [Bool]) -> Bool { pinned && loaded.contains(true) }

    private func showsUnloaded(_ page: Tab?) -> Bool { Self.isNotRunning(pinned: isBookmark, loaded: page?.isLoaded) }

    /// The open wash again, for the space now shown or its new color, whose frame it lies on.
    func refreshWash() { if showsOpenCard, !isSelected { stateDidChange(animated: false) } }

    private func refreshUnloaded() { isUnloaded = isBookmark && !Self.showsOpenCard(pinned: true, loaded: pages.map(\.isLoaded)) }

    /// One of the row's other pages, after its own: its page while open, and for a pinned page its pinned name and
    /// icon, there whether or not the page is. Tab rows and pinned rows give the same parts.
    struct Part {
        var page: Tab?
        var name: String? = nil
        var icon: NSImage? = nil
        /// The pinned page this part stands for while its page isn't running; nil for a tab's part.
        var bookmarkID: UUID? = nil
        /// Its page moved on from its pinned one (`isAway`).
        var isAway = false
    }
    /// The pinned page of this row, while it shows as a pinned row or split.
    var pinnedBookmarkID: UUID?
    /// The row's other pages in the group's order: a split's other half, or a tile group's other two or three.
    private(set) var parts: [Part] = [] {
        didSet {
            // A row that stops being a split has no part left to point at.
            if parts.isEmpty {
                pointedPart = nil
                reportedPart = nil
            }
        }
    }
    private var partTokens: [SignalToken] = []
    /// The second part's page.
    var partner: Tab? { parts.first?.page }
    /// Two to four pages in one row: a split or tile group, of tabs or of pinned pages.
    var isSplit: Bool { !parts.isEmpty }
    /// Which page you're working in, when split (0 = this row's own, 1 = its partner).
    var focusedHalf = 0 { didSet { if oldValue != focusedHalf { refreshTitleColor(); refreshAccessories() } } }
    /// The part whose page is zoomed over the rest of its split or group (`half(at:)`'s numbering), lit; nil for none.
    var zoomedPart: Int? { didSet { if oldValue != zoomedPart { needsLayout = true } } }
    /// The light under the zoomed part: the row's own pressed fill.
    /// Made the first time a part of this row is zoomed.
    private var zoomMarkView: ColorView?

    /// Highlight the zoomed part, or on the selected icon-only split row, the focused page, matching the page area.
    private func layoutZoomMark() {
        guard let part = zoomedPart ?? (isSelected && (!showsPartTitles || iconOnly) ? focusedHalf : nil), isSplit else {
            zoomMarkView?.isHidden = true
            return
        }
        let zoomMark = zoomMarkView ?? {
            let mark = ColorView(color: Tokens.Color.pressedFill)
            mark.layer?.cornerRadius = Tokens.Sidebar.rowRadius - Tokens.Metric.dropInset
            mark.layer?.cornerCurve = .continuous
            addSubview(mark, positioned: .below, relativeTo: icon)
            zoomMarkView = mark
            return mark
        }()
        // The part as laid out, left to right: in a split of two the partner's half can lead.
        let spatial = extraCount == 0 && partnerLeads ? 1 - part : part
        let spans = partSpans
        guard spans.indices.contains(spatial) else { zoomMark.isHidden = true; return }
        let inset = Tokens.Metric.dropInset
        let span = spans[spatial]
        // The row's own ends keep the row's inset; between parts, the middle of the gap.
        zoomMark.frame = iconOnly ? NSRect(x: inset, y: span.start + inset, width: bounds.width - inset * 2, height: max(0, span.end - span.start - inset * 2))
            : partWashFrame(span)
        // The page you're in, the row's hover wash; one zoomed over the rest, its pressed fill.
        zoomMark.color = zoomedPart == nil ? Tokens.Color.hoverFill : Tokens.Color.pressedFill
        zoomMark.isHidden = false
    }
    /// Each page's icon alone in a square as wide as the row, a split's or tile group's one above the other in the
    /// group's order, a hairline between; no title, ×, number or chevron.
    override func iconOnlyChanged() {
        super.iconOnlyChanged()
        formChanged()
        restsOnTile = iconOnly && isSplit
    }

    /// Its icon alone, or a row with its title: only what each of them shows changes, on every row each time the
    /// column widens and goes back (#1010).
    private func formChanged() {
        if isSplit { refreshAccessories() } else { showAccessories() }
    }

    override func compactTitleChanged() {
        super.compactTitleChanged()
        numberHint?.showsCommand = !compactTitle
        formChanged()
    }

    /// With its icons alone and stacked (a split in the column widened, #1010): each page's title beside its icon.
    /// Its × goes with the titles: tucked back to icons, the one you're on keeps none past the column (#1028).
    var stacksTitles = false {
        didSet {
            guard stacksTitles != oldValue else { return }
            // It says nothing of a row that isn't its icons alone.
            if iconOnly { formChanged() }
            needsLayout = true
        }
    }

    /// The row's height with its icons alone: a square for each page.
    static func iconOnlyHeight(side: CGFloat, pages: Int) -> CGFloat { side * CGFloat(max(1, pages)) + Tokens.Sidebar.foldedGap * CGFloat(max(0, pages - 1)) }

    private func layoutIconOnly() {
        // Leave room for the speaker badge even at the largest sidebar text size.
        styleClose(chip: compactTitle && bounds.width - Self.buttonEdge - Tokens.Sidebar.rowButton < Self.textX)
        let side = Tokens.Sidebar.foldedTile, size = Tokens.Sidebar.favicon
        let scale = window?.backingScaleFactor ?? 2
        func pixel(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
        let own = (icon: icon, audio: audioButton, page: tab, title: title), other = (icon: partnerIcon, audio: partnerAudioButton, page: partner, title: partnerTitle)
        let pages = extraPages
        let extras = (extraViews ?? []).prefix(extraCount).enumerated().map { i, views in
            (icon: views.icon, audio: views.audio, page: pages.indices.contains(i) ? pages[i] : nil, title: views.title)
        }
        let pieces = isSplit ? (extraCount == 0 && partnerLeads ? [other, own] : [own, other]) + extras : [own]
        let lines = [divider] + (extraViews ?? []).map(\.divider)
        for label in [title, partnerTitle] + (extraViews ?? []).map(\.title) { label.isHidden = true }
        if isAway { pinLabel.isHidden = true; awayMark.isHidden = true }
        partWash?.isHidden = true
        // The line the × is on: the page pointed at, else the one you're in.
        let closeLine = isSplit && extraCount == 0 && partnerLeads ? 1 - closePart : closePart
        var edges: [CGFloat] = []
        for (i, piece) in pieces.enumerated() {
            let top = CGFloat(i) * (side + Tokens.Sidebar.foldedGap)
            let index = isSplit && extraCount == 0 && partnerLeads ? 1 - i : i
            piece.icon.isHidden = false
            piece.icon.alphaValue = 1
            // On the icon column whatever the row's width, so widening moves nothing.
            piece.icon.frame = NSRect(x: pixel((side - size) / 2), y: pixel(top + (side - size) / 2), width: size, height: size)
            if stacksTitles {
                // The page's own line: its title beside its icon, and its × at the row's end while it shows.
                let button = closeButton.frame.size
                let closes = !closeButton.isHidden && i == closeLine
                if closes { closeButton.frame.origin = NSPoint(x: bounds.width - Self.buttonEdge - button.width, y: pixel(top + (side - button.height) / 2)) }
                let x = piece.icon.frame.maxX + Self.titleOffset
                var end = closes ? closeButton.frame.minX - Self.buttonGap : bounds.width - Self.inset
                // Clear of the ×'s place, shown or not, as on a row of one page.
                var glyphEnd = bounds.width - Self.buttonEdge - button.width - Self.buttonGap
                if index == 0, showsNumber, let hint = numberHint {
                    // On the line of the row's own page, which the number opens.
                    let height = NumberHintView.height
                    hint.frame = NSRect(x: bounds.width - Self.buttonEdge - hint.width, y: pixel(top + (side - height) / 2), width: hint.width, height: height)
                    end = hint.frame.minX - Self.buttonGap
                    glyphEnd = min(glyphEnd, end)
                }
                let field = index == renamingPart ? renameField : nil
                piece.title.isHidden = field != nil
                piece.title.frame = NSRect(x: x, y: top + piece.title.centeredY(in: side), width: max(0, end - x), height: piece.title.lineHeight)
                if let field {
                    // On the title's line, so the name doesn't move as editing starts.
                    let height = ceil(field.intrinsicContentSize.height)
                    field.frame = NSRect(x: x, y: piece.title.frame.midY - height / 2, width: max(0, bounds.width - Self.inset - x), height: height)
                }
                placePartGlyph(index, field != nil ? nil : (before: glyphEnd, end: nil))
                piece.title.fadeTail()
            } else {
                placePartGlyph(index, nil)
            }
            if piece.audio.isHidden {
                piece.icon.speakerCut = nil
            } else {
                Self.showSpeaker(piece.audio, badge: true, muted: piece.page?.isMuted == true)
                SpeakerBadge.place(piece.audio, on: piece.icon)
            }
            if i > 0 {
                // The hairline in the middle of the gap above the page.
                let line = top - Tokens.Sidebar.foldedGap / 2
                edges.append(line)
                let inset = Tokens.Space.x2
                // With titles the line runs from the row's inset to its end, under the names too (#1010).
                let reach = stacksTitles ? bounds.width - inset : side - inset * 2
                lines[i - 1].frame = backingAlignedRect(NSRect(x: inset, y: line - Tokens.Metric.hairline / 2, width: reach, height: Tokens.Metric.hairline),
                                                        options: .alignAllEdgesNearest)
                lines[i - 1].isHidden = false
            }
        }
        for line in lines.dropFirst(max(0, pieces.count - 1)) { line.isHidden = true }
        partEdges = edges
        layoutDropHalf()
        layoutZoomMark()
    }

    /// The partner is on the left of the page, so it's on the left of the row too (a pinned page beside a tab).
    var partnerLeads = false { didSet { if oldValue != partnerLeads { needsLayout = true } } }
    private let partnerIcon = FaviconView()
    private let partnerTitle: Label = {
        let label = Label("", font: Tokens.Font.sidebarRow(), color: Tokens.Color.textPrimary)
        label.fadesTail = true
        return label
    }()
    private let divider = ColorView(color: Tokens.Color.separator)
    /// A tile group's third and fourth parts' views (#160): each its own part of the row, as the partner's half is,
    /// with its icon, its title while there's room for it, and its speaker.
    private typealias ExtraViews = (icon: FaviconView, title: Label, divider: ColorView, audio: IconButton)
    /// Made the first time the row shows a group of more than two.
    private var extraViews: [ExtraViews]?
    private var extras: [ExtraViews] {
        if let extraViews { return extraViews }
        let made: [ExtraViews] = (0..<2).map { i in
            let icon = FaviconView(), title = Label("", font: Tokens.Font.sidebarRow(), color: Tokens.Color.textPrimary)
            title.fadesTail = true
            let divider = ColorView(color: Tokens.Color.separator)
            let audio = TabRowView.speakerButton()
            audio.onClick = { [weak self] _ in
                guard let self, self.extraPages.indices.contains(i), let page = self.extraPages[i] else { return }
                page.setMuted(!page.isMuted)
            }
            [icon, title, divider].forEach { $0.isHidden = true; addSubview($0, positioned: .below, relativeTo: closeButton) }
            audio.isHidden = true
            addSubview(audio, positioned: .below, relativeTo: closeButton)
            return (icon, title, divider, audio)
        }
        extraViews = made
        return made
    }
    /// Every page the row shows, its own first, in the group's order.
    var pages: [Tab] { ([tab, partner] + extraPages).compactMap { $0 } }
    /// The third and fourth parts' pages, in order: nil for a pinned page that isn't open.
    var extraPages: [Tab?] { parts.dropFirst().map(\.page) }
    /// The third and fourth parts' names.
    private var extraTitles: [String] { parts.dropFirst().map(Self.name) }
    /// How many parts the row has after its own and its partner's.
    private var extraCount: Int { max(0, parts.count - 1) }
    /// A part's name: its pinned one, else its page's.
    private static func name(_ part: Part) -> String { part.name ?? part.page?.displayTitle ?? "" }
    /// How many parts the row is split into: one, two halves, or a tile group's three or four.
    private var segmentCount: Int { isSplit ? 2 + extraCount : 1 }

    /// The part under the pointer, in `half(at:)`'s numbering; nil while it's elsewhere.
    private var pointedPart: Int? { didSet { if oldValue != pointedPart { stateDidChange(animated: false); needsLayout = true } } }
    /// Whether a part has room for the × at its end beside its centered icon (always, with its title showing).
    private func closeFitsBesideIcon(part: Int) -> Bool {
        if showsPartTitles { return true }
        let spatial = extraCount == 0 && partnerLeads ? 1 - part : part
        let spans = partSpans
        guard spans.indices.contains(spatial) else { return true }
        let span = spans[spatial], side = Tokens.Sidebar.favicon, button = Tokens.Sidebar.rowButton
        return span.end - Self.buttonEdge - button >= (span.start + span.end + side) / 2 + Self.buttonGap
    }

    /// The part the × is in, lit with the row's hover wash; made the first time it shows.
    private var partWash: ColorView?

    /// Leave four points before the favicon without moving it out of the tabs' column.
    private func partWashFrame(_ span: (start: CGFloat, end: CGFloat)) -> NSRect {
        let x = Self.inset - Tokens.Space.x1, y = Tokens.Metric.dropInset
        return NSRect(x: span.start + x, y: y, width: max(0, span.end - span.start - x * 2), height: bounds.height - y * 2)
    }

    /// Lights the part spanning `span` (nil: none), inset as the zoomed part's light is, unless that light is there.
    private func layoutPartWash(_ span: (start: CGFloat, end: CGFloat)?, lit: Bool) {
        guard let span, !lit, !closeButton.isHidden else { partWash?.isHidden = true; return }
        let wash = partWash ?? {
            let wash = ColorView(color: Tokens.Chrome.hover)
            wash.layer?.cornerRadius = Tokens.Sidebar.rowRadius - Tokens.Metric.dropInset
            wash.layer?.cornerCurve = .continuous
            addSubview(wash, positioned: .below, relativeTo: icon)
            partWash = wash
            return wash
        }()
        wash.frame = partWashFrame(span)
        wash.isHidden = false
    }
    /// The part the × is on, in `half(at:)`'s numbering: in a row of several pages, tabs or pinned, it closes one page
    /// (#404), the one pointed at, else the one you're in.
    var closePart: Int {
        guard isSplit else { return 0 }
        if let voicedPart { return voicedPart }
        if let pointedPart, pointedPart < segmentCount { return pointedPart }
        if isSelected { return min(focusedHalf, segmentCount - 1) }
        return extraCount == 0 && partnerLeads ? 0 : segmentCount - 1
    }
    /// The page the × closes: nil for a pinned page that isn't open.
    var closingPage: Tab? {
        let pages = [tab, partner] + extraPages
        return pages.indices.contains(closePart) ? pages[closePart] : nil
    }
    /// Whether each page is away from its pinned one, in `half(at:)`'s order.
    var awayParts: [Bool] { [isAway] + parts.map(\.isAway) }
    /// Whether the × is on a page away from its pinned one, and so is Back to Pinned Page.
    var closingAway: Bool { awayParts.indices.contains(closePart) && awayParts[closePart] }
    /// Whether the part's page has a × of its own: a tab always, a pinned page while it's loaded, as on its own row.
    private func partCloses(_ page: Tab?) -> Bool {
        guard let page else { return false }
        return page.bookmarkID == nil || page.isLoaded
    }
    #if DEBUG
    /// The debug bridge's pointer over one part of the row (`half(at:)`'s numbering).
    func debugPoint(atPart part: Int?) { pointedPart = part }
    /// The chevron of a tab with tabs under it, while it shows.
    var debugNestedButton: IconButton? { madeNestedButton?.isHidden == false ? madeNestedButton : nil }
    #endif
    private var moveTracking: NSTrackingArea?
    /// The part of a split or tile group the pointer moved onto, for the edge sidebar's preview.
    var onHoverPart: ((Tab?) -> Void)?
    private var reportedPart: Int?
    /// Something about one of the row's pages changed, and the row shows it.
    var onPageChange: (() -> Void)?
    /// The page under the pointer: the part of a split or tile group, or the row's own page.
    var pageUnderPointer: Tab? {
        guard let window else { return tab }
        let point = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return bounds.contains(point) ? page(at: point) : tab
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let moveTracking { removeTrackingArea(moveTracking) }
        // The edge panel answers hover with another app in front, so its parts must too.
        let active: NSTrackingArea.Options = tracksHoverWhileInactive ? .activeAlways : .activeInActiveApp
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, active, .inVisibleRect], owner: self)
        addTrackingArea(area)
        moveTracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        TouchReveal.pointerMoved(over: self)
        trackPointer(event)
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        TouchReveal.pointerMoved(over: self)
        trackPointer(event)
    }

    // MARK: Touch

    /// Shown by a tap as hovering shows it, the × of a pinned tab or a split's part included (`TouchReveal`).
    private(set) var touchRevealed = false {
        didSet { if oldValue != touchRevealed { stateDidChange(animated: false) } }
    }

    /// A tap at `point` (own coordinates): the row's buttons show as if hovered, on the part tapped.
    func touchReveal(at point: NSPoint) {
        if isSplit, bounds.contains(point) { pointedPart = half(at: point) }
        touchRevealed = true
        var area: NSView? = superview
        while let current = area, !(current is SidebarView) { area = current.superview }
        TouchReveal.reveal(self, keptWithin: area) { [weak self] in
            guard let self else { return }
            self.touchRevealed = false
            if !self.isHovered { self.pointedPart = nil }
        }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        pointedPart = nil
    }

    /// A split's row that slid under a pointer that kept still has its × on the page there, as one it moved onto.
    override func updateHover(at windowPoint: NSPoint?, afterClose: Bool) {
        let was = isHovered
        super.updateHover(at: windowPoint, afterClose: afterClose)
        guard isSplit, !touchRevealed, let window else { return }
        if isHovered, afterClose || Self.heldButtons() == 0 {
            pointedPart = half(at: convert(windowPoint ?? Self.pointer(in: window), from: nil))
        } else if was, !isHovered {
            pointedPart = nil
        }
    }

    private func trackPointer(_ event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let part = isSplit && bounds.contains(point) ? half(at: point) : nil
        pointedPart = part
        guard part != reportedPart else { return }
        reportedPart = part
        onHoverPart?(part == nil ? nil : page(at: point))
    }

    /// While another tab is dragged over this row's right half: where it would open.
    private let dropHalf = ColorView()
    /// 0 = would open on the left, 1 = on the right, nil = not a drop target.
    var splitDropSide: Int? {
        didSet {
            guard oldValue != splitDropSide else { return }
            layoutDropHalf()
            Tokens.Motion.animate(Tokens.Motion.feedback) { self.dropHalf.animator().alphaValue = self.splitDropSide == nil ? 0 : 1 }
        }
    }

    #if DEBUG
    var debugDropFrame: NSRect { dropHalf.frame }
    #endif

    private func layoutDropHalf() {
        let inset = Tokens.Metric.dropInset
        // In the folded column, widened too, the pages stack (#737): the part a drop takes is the upper or the lower one.
        let frame = iconOnly || stacksTitles
            ? NSRect(x: inset, y: splitDropSide == 0 ? inset : bounds.midY, width: bounds.width - inset * 2, height: bounds.height / 2 - inset)
            : NSRect(x: splitDropSide == 0 ? inset : bounds.midX, y: inset, width: bounds.width / 2 - inset, height: bounds.height - inset * 2)
        Tokens.Motion.withoutAnimation { dropHalf.frame = frame }
    }

    override init(frame: NSRect) {
        super.init(frame: frame)
        // Chosen on release, so pressing a row to drag it never switches the page first.
        clicksOnMouseDown = false
        closeButton.onClick = { [weak self] _ in self?.onClose?() }
        closeButton.isHidden = true
        audioButton.onClick = { [weak self] _ in
            guard let tab = self?.tab else { return }
            tab.setMuted(!tab.isMuted)
        }
        audioButton.isHidden = true
        partnerAudioButton.onClick = { [weak self] _ in
            guard let partner = self?.partner else { return }
            partner.setMuted(!partner.isMuted)
        }
        partnerAudioButton.isHidden = true
        givenButton.onClick = { [weak self] event in self?.pressGiven(part: 0, event) }
        givenButton.isHidden = true
        dropHalf.wantsLayer = true
        dropHalf.layer?.cornerRadius = Tokens.Sidebar.rowRadius - Tokens.Metric.dropInset
        dropHalf.layer?.cornerCurve = .continuous
        dropHalf.layer?.borderWidth = Tokens.Metric.dropEdge
        dropHalf.alphaValue = 0
        addSubview(dropHalf, positioned: .below, relativeTo: icon)
        partnerIcon.isHidden = true
        partnerTitle.isHidden = true
        divider.isHidden = true
        [partnerIcon, partnerTitle, divider].forEach { addSubview($0) }
        addSubview(audioButton)
        addSubview(partnerAudioButton)
        addSubview(givenButton)
        addSubview(closeButton)
        if TouchGestures.isAvailable { addTouchWatch() }
    }

    private func addTouchWatch() {
        let watch = TouchWatch()
        watch.onDown = { [weak self] point in self?.touchDown(at: point) }
        watch.onTap = { [weak self] point in self?.touchTapped(at: point) }
        addGestureRecognizer(watch)
    }

    /// A finger landing near the × but off it (`closeTouchBox`): the click AppKit makes from it is the ×'s.
    private enum CloseTouch { case none, armed(NSPoint, TimeInterval), taken }
    private var closeTouch = CloseTouch.none
    /// The press the × took over from the row, until it lifts.
    private var closePress: NSEvent?

    /// The × is 20 points; a finger takes it anywhere in `TouchTargets.size` around it, within the row.
    var closeTouchBox: NSRect { TouchGestures.box(around: closeButton.frame, minimum: TouchTargets.size).intersection(bounds) }

    /// Every visible button in the row that takes its own taps, so a finger on one beside × never triggers closeTouch.
    private var rowButtons: [IconButton] {
        var buttons: [IconButton] = [closeButton, audioButton, partnerAudioButton, givenButton] + (extraViews ?? []).map(\.audio) + [madeNestedButton].compactMap { $0 }
        buttons += partGivenButtons.values
        return buttons
    }

    /// A finger landed, in window coordinates.
    func touchDown(at windowPoint: NSPoint) {
        let point = convert(windowPoint, from: nil)
        let onButton = rowButtons.contains { !$0.isHidden && $0.frame.contains(point) }
        let nearClose = !closeButton.isHidden && !onButton && closeTouchBox.contains(point)
        closeTouch = nearClose ? .armed(windowPoint, ProcessInfo.processInfo.systemUptime) : .none
    }

    /// A tap, in window coordinates, once AppKit's click from it has gone through.
    func touchTapped(at windowPoint: NSPoint) {
        TouchLog.note("row tap \(tab?.displayTitle.prefix(20) ?? "") close=\(closeTouch) selected=\(isSelected) seen by \(TouchLog.recognizers(from: self))")
        switch closeTouch {
        case .armed:
            // No click came from it: the tap is the ×'s all the same.
            closeTouch = .none
            let event = NSEvent.mouseEvent(with: .leftMouseUp, location: windowPoint, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                           windowNumber: window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
            if let event { closeButton.onClick?(event) }
        case .taken:
            closeTouch = .none
        case .none:
            touchReveal(at: convert(windowPoint, from: nil))
        }
    }

    /// Whether a mouse-down is the click AppKit made from a finger near the ×.
    private func takesCloseTouch(_ event: NSEvent) -> Bool {
        guard case .armed(let point, let time) = closeTouch, ProcessInfo.processInfo.systemUptime - time < 1,
              hypot(event.locationInWindow.x - point.x, event.locationInWindow.y - point.y) < TouchGestures.tapSlop else { return false }
        closeTouch = .taken
        return true
    }

    override func mouseDown(with event: NSEvent) {
        let closes = takesCloseTouch(event)
        if TouchDoubleTap.isFromFinger(event.timestamp, landedAt: TouchPress.landedAt) {
            TouchLog.note("row press \(tab?.displayTitle.prefix(20) ?? "") clicks=\(event.clickCount) to×=\(closes)")
        }
        if closes { closePress = event; return }
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        if closePress != nil { return }
        super.mouseDragged(with: event)
    }

    override func mouseUp(with event: NSEvent) {
        guard let press = closePress else { return super.mouseUp(with: event) }
        closePress = nil
        let moved = hypot(event.locationInWindow.x - press.locationInWindow.x, event.locationInWindow.y - press.locationInWindow.y)
        if moved < TouchGestures.tapSlop { closeButton.onClick?(event) }
    }

    /// The row's other pages after its own, in order (none: a row of one page). The only way a row becomes a split
    /// or tile group's row, in the tab list and among the pinned pages alike.
    func configure(parts new: [Part]) {
        let new = Array(new.prefix(3))
        let samePages = new.count == parts.count && zip(new, parts).allSatisfy { $0.page === $1.page }
        guard !samePages || zip(new, parts).contains(where: { $0.name != $1.name || $0.icon !== $1.icon || $0.isAway != $1.isAway }) else { return }
        parts = new
        if !samePages {
            partTokens = new.enumerated().compactMap { i, part in
                part.page?.changed.observe { [weak self] change in
                    // `.webView`: it went to sleep or woke, which its icon shows.
                    guard change == .title || change == .favicon || change == .loading || change == .url || change == .audio || change == .capture || change == .webView || change == .developer else { return }
                    if i == 0 { self?.refreshPartner() } else { self?.refreshExtras() }
                    self?.onPageChange?()
                }
            }
        }
        [partnerIcon, partnerTitle, divider].forEach { $0.isHidden = !isSplit }
        refreshPartner()
        refreshExtras()
        restsOnTile = iconOnly && isSplit
    }

    private func refreshExtras() {
        guard extraCount > 0 || extraViews != nil else { return }
        let pages = extraPages, titles = extraTitles
        for (i, views) in extras.enumerated() {
            let shown = i < extraCount
            let page = pages.indices.contains(i) ? pages[i] : nil
            let part = parts.indices.contains(i + 1) ? parts[i + 1] : nil
            views.icon.image = page?.displayIcon ?? part?.icon
            views.icon.isLoading = (page?.isLoading ?? false) && !(page?.isSuspended ?? true)
            views.title.stringValue = titles.indices.contains(i) ? titles[i] : ""
            Self.showSpeaker(views.audio, muted: page?.isMuted == true)
            views.audio.toolTip = page?.isMuted == true ? String(localized: "Unmute Tab", comment: "Tooltip of a button on a tab's row in the sidebar.") : String(localized: "Mute Tab", comment: "Tooltip of a button on a tab's row in the sidebar.")
            [views.icon, views.title, views.divider].forEach { $0.isHidden = !shown }
            if renameField != nil, renamingPart == i + 2 { views.title.isHidden = true }
        }
        refreshUnloaded()
        refreshAccessories()
        refreshAccessibilityLabel()
        refreshTitleColor()
        needsLayout = true
    }

    private func refreshPartner() {
        partnerTitle.stringValue = parts.first.map(Self.name) ?? ""
        partnerIcon.image = partner?.displayIcon ?? parts.first?.icon
        partnerIcon.isLoading = (partner?.isLoading ?? false) && !(partner?.isSuspended ?? true)
        Self.showSpeaker(partnerAudioButton, muted: partner?.isMuted == true)
        partnerAudioButton.toolTip = partner?.isMuted == true ? String(localized: "Unmute Tab", comment: "Tooltip of a button on a tab's row in the sidebar.") : String(localized: "Mute Tab", comment: "Tooltip of a button on a tab's row in the sidebar.")
        refreshUnloaded()
        refreshAccessories()
        refreshAccessibilityLabel()
        refreshTitleColor()
        needsLayout = true
    }

    /// A split row reads out both of its pages.
    private func refreshAccessibilityLabel() {
        let names = [title.stringValue, partnerTitle.stringValue] + extraTitles
        setAccessibilityLabel(!isSplit ? title.stringValue : String(localized: "Split view: \(Words.list(names))", comment: "Accessibility label of a split view's row in the sidebar: its pages' titles, as a list (“Split view: Wikipedia, Example and Google”)."))
        // What VoiceOver says after the name: the tab you're on, and whether either page is playing or muted.
        let split = isSplit
        let development = showsDeveloperMode ? DeveloperTool.modeName : nil
        // Its page isn't running.
        let unloaded = showsUnloaded(tab) ? String(localized: "not loaded", comment: "Spoken by VoiceOver after a tab row's name: the tab's page isn't running (put to sleep, or not loaded yet since Zigzag reopened); it loads when you click it.") : nil
        let waiting = ([tab, partner] + extraPages).compactMap { $0 }.contains { PendingQuestions.hasPending(tabID: $0.id) }
            ? String(localized: "needs your answer", comment: "Spoken by VoiceOver after a tab row's name: a question is waiting for that page.")
            : nil
        let unread = isUnread ? String(localized: "unread", comment: "Spoken by VoiceOver after the name of a live folder's page in the sidebar: it hasn't been opened yet.") : nil
        let capture = Self.captureWords(for: tab)
        let separator = String(localized: "accessibility.state-separator", defaultValue: ", ", comment: "Separates the states VoiceOver reads after a tab row's name, like “current tab, playing audio”.")
        // Which page an AI app is in, or was given: in a split by its title.
        let marks: [String] = zip(aiMarks, names).compactMap { mark, name in mark.map { Self.words(for: $0, page: split ? name : nil) } }
        let given: String? = marks.isEmpty ? nil : marks.joined(separator: separator)
        let state = ([isSelected ? String(localized: "current tab", comment: "Spoken by VoiceOver after a tab row's name: it's the tab you're on.") : nil, unread, unloaded, development, waiting, capture, given, Self.soundWords(for: tab, page: split ? title.stringValue : nil), Self.soundWords(for: partner, page: partnerTitle.stringValue)]
            + zip(extraPages, extraTitles).map { Self.soundWords(for: $0, page: $1) })
            .compactMap { $0 }.joined(separator: separator)
        setAccessibilityValue(state.isEmpty ? nil : state)
        setAccessibilitySelected(isSelected)
        refreshPageActions()
    }

    /// What VoiceOver says of a page using the camera or microphone, nil when it uses neither.
    static func captureWords(for tab: Tab?) -> String? {
        guard tab?.holdsCapture == true else { return nil }
        return String(localized: "using the camera or microphone", comment: "Spoken by VoiceOver after a tab row's name: the tab's page holds the camera or the microphone, muted or not.")
    }

    /// The device on the icon of a page with no title beside it.
    static func captureMark(for tab: Tab?) -> FaviconView.BadgeMark? {
        guard let tab, tab.holdsCapture else { return nil }
        return tab.isUsingCamera ? .camera : .microphone
    }

    /// What VoiceOver says of a page playing sound or muted, nil when it's neither; `page`: its title, in a split.
    static func soundWords(for tab: Tab?, page: String?) -> String? {
        if tab?.isMuted == true {
            return page.map { String(localized: "\($0) muted", comment: "Spoken by VoiceOver after a tab row's name, for one page of a split: that page's title, then that it's muted.") }
                ?? String(localized: "muted", comment: "Spoken by VoiceOver after a tab row's name: the tab is muted.")
        }
        guard tab?.soundsForNowPlaying == true else { return nil }
        return page.map { String(localized: "\($0) playing audio", comment: "Spoken by VoiceOver after a tab row's name, for one page of a split: that page's title, then that it plays sound.") }
            ?? String(localized: "playing audio", comment: "Spoken by VoiceOver after a tab row's name: the tab plays sound.")
    }

    /// What VoiceOver says of a page with an AI mark; `page`: its title, in a split.
    private static func words(for mark: AIMark, page: String?) -> String {
        switch mark {
        case .working:
            return page.map { String(localized: "\($0) in use by an AI app", comment: "Spoken by VoiceOver after a tab row's name, for one page of a split: that page's title, then that an AI app is working in it right now.") }
                ?? AIUseWords.rowState
        case .given:
            return page.map { String(localized: "\($0) given to AI apps", comment: "Spoken by VoiceOver after a tab row's name, for one page of a split: that page's title, then that you gave it to AI apps.") }
                ?? String(localized: "given to AI apps", comment: "Spoken by VoiceOver after a tab row's name: you gave the tab to AI apps.")
        }
    }

    /// The part VoiceOver's close action is for, while it runs.
    private var voicedPart: Int?

    /// VoiceOver goes to each page of a split with its own action, and closes it, or takes it back to its pinned page, as
    /// its part's × does.
    private func refreshPageActions() {
        guard isSplit else { setAccessibilityCustomActions(nil); return }
        let pages = [tab, partner] + extraPages
        let names = partTitles.map(\.stringValue), away = awayParts
        let going = names.prefix(pages.count).enumerated().map { i, name in
            NSAccessibilityCustomAction(name: String(localized: "Go to \(name)", comment: "VoiceOver action on a split view's row in the sidebar: goes to one page of it. The name is that page's title.")) { [weak self] in
                self?.press(part: i) ?? false
            }
        }
        let closing = pages.indices.compactMap { i -> NSAccessibilityCustomAction? in
            guard partCloses(pages[i]), names.indices.contains(i) else { return nil }
            let pin = i == 0 ? pinName ?? names[i] : names[i]
            let name = away[i]
                ? String(localized: "\(pin): Back to Pinned Page", comment: "VoiceOver action on a split view's row in the sidebar, for one pinned page of it that moved on to another page: goes back to its pinned one. The name is the pinned page's.")
                : pages[i]?.bookmarkID != nil
                ? String(localized: "Unload \(names[i])", comment: "VoiceOver action on a split view's row in the sidebar: unloads one pinned page of it. The name is that page's title.")
                : String(localized: "Close \(names[i])", comment: "VoiceOver action on a split view's row in the sidebar: closes one page of it. The name is that page's title.")
            return NSAccessibilityCustomAction(name: name) { [weak self] in
                guard let self else { return false }
                self.voicedPart = i
                defer { self.voicedPart = nil }
                self.onClose?()
                return true
            }
        }
        setAccessibilityCustomActions(going + closing)
    }

    /// Which page the point is over: 0 for this row's own, 1 for its partner, 2 and 3 for a tile group's others.
    func half(at point: NSPoint) -> Int {
        guard isSplit else { return 0 }
        let count = segmentCount
        // The part's frame, from hairline to hairline: across the row, or down it with the icons alone (#737).
        let along = iconOnly ? point.y : point.x, length = iconOnly ? bounds.height : bounds.width
        let spatial = partEdges.count == count - 1 ? partEdges.filter { along >= $0 }.count
            : min(count - 1, max(0, Int(along / max(1, length / CGFloat(count)))))
        // In a split of two the partner's half can come first.
        return extraCount == 0 && partnerLeads ? 1 - spatial : spatial
    }

    /// Where a split or tile group part ends (its hairline).
    private var partEdges: [CGFloat] = []

    /// Each part's span across the row, in the row's order of parts (the partner's half first when it leads).
    private var partSpans: [(start: CGFloat, end: CGFloat)] {
        let edges = [0] + partEdges + [iconOnly ? bounds.height : bounds.width]
        return (0..<(edges.count - 1)).map { (edges[$0], edges[$0 + 1]) }
    }

    /// The title labels of the row's parts, in `half(at:)`'s order: its own, the partner's, a group's others.
    private var partTitles: [Label] { [title, partnerTitle] + (extraViews ?? []).map(\.title) }

    /// The page the point is over.
    func page(at point: NSPoint) -> Tab? {
        let pages = [tab, partner] + extraPages
        let index = half(at: point)
        return pages.indices.contains(index) ? pages[index] ?? tab : tab
    }

    /// The pinned page the point is over, or nil for a tab's row or a tab part riding beside one.
    func bookmark(at point: NSPoint) -> Bookmark? {
        guard let pinnedBookmarkID else { return nil }
        let index = half(at: point)
        if index == 0 { return Library.shared.bookmark(pinnedBookmarkID) }
        guard parts.indices.contains(index - 1), let id = parts[index - 1].bookmarkID else { return nil }
        return Library.shared.bookmark(id)
    }

    /// What hovering a point previews: the live page under it, or the saved page of an unloaded pinned part.
    func hoverSubject(at point: NSPoint) -> (tab: Tab?, bookmark: Bookmark?) {
        if pinnedBookmarkID != nil {
            if let page = partPage(at: point) { return (page, nil) }
            return (nil, bookmark(at: point))
        }
        return (partPage(at: point) ?? tab, nil)
    }

    /// The open page of the part the point is over; nil for a pinned part that isn't open.
    func partPage(at point: NSPoint) -> Tab? {
        let pages = [tab, partner] + extraPages
        let index = half(at: point)
        return pages.indices.contains(index) ? pages[index] : nil
    }

    /// Splits a row of `count` pages into equal whole-point parts up to `end`, meeting at hairlines.
    static func splitParts(count: Int, end: CGFloat) -> [(start: CGFloat, end: CGFloat)] {
        guard count > 1 else { return [(0, end)] }
        let width = end / CGFloat(count)
        return (0..<count).map { i in (round(CGFloat(i) * width), i == count - 1 ? end : round(CGFloat(i + 1) * width)) }
    }

    /// Narrowest part that fits a title beside its icon: inset, icon, title gap, a few letters, inset.
    static func segmentMinWidth(for size: Tokens.Sidebar.Size = Tokens.Sidebar.size) -> CGFloat {
        inset * 2 + Tokens.Sidebar.favicon(for: size) + Tokens.Sidebar.iconGap + Tokens.Sidebar.splitTitleMin(for: size)
    }

    /// Whether a part this wide shows its title or just a centered icon.
    static func segmentShowsTitle(width: CGFloat, size: Tokens.Sidebar.Size = Tokens.Sidebar.size) -> Bool {
        width >= segmentMinWidth(for: size)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var canBeReused: Bool { super.canBeReused && renameField == nil && closePress == nil }

    /// Lets go of its pages, so a row set aside keeps no closed tab alive and hears of none.
    override func resetForReuse() {
        super.resetForReuse()
        onHoverPart = nil
        onPageChange = nil
        if !parts.isEmpty { configure(parts: []) }
        partTokens = []
        token = nil
        tab = nil
        nestedTabs = nil
        splitDropSide = nil
        touchRevealed = false
        closeTouch = .none
        pointedPart = nil
        reportedPart = nil
    }

    func configure(tab: Tab?) {
        guard tab !== self.tab || token == nil else { refresh(); return }
        self.tab = tab
        token = tab?.changed.observe { [weak self] change in self?.tabChanged(change) }
        // Given to AI apps or taken back.
        if givenToken == nil {
            givenToken = AgentControl.shared.changed.observe { [weak self] in
                guard let self, self.shownMarks != self.aiMarks else { return }
                self.refreshAccessories()
                self.refreshAccessibilityLabel()
                self.needsLayout = true
            }
        }
        // Only questions for this row's pages update its dots.
        if attentionToken == nil {
            attentionToken = PendingQuestions.changed.observe { [weak self] _ in
                guard let self, self.pendingForRow != self.waitingQuestions else { return }
                self.refresh()
            }
        }
        refresh()
    }

    private func tabChanged(_ change: Tab.Change) {
        switch change {
        case .title, .url, .favicon, .loading, .audio, .capture, .themeColor, .webView, .activity, .developer:
            refresh()
            onPageChange?()
        default: break
        }
    }

    var showsAudio: Bool { tab?.showsSpeaker == true }
    var partnerShowsAudio: Bool { partner?.showsSpeaker == true }

    /// The gap between two of a row's buttons side by side.
    private static let buttonGap: CGFloat = 2

    private var showsClose: Bool { !closeButton.isHidden }

    /// While ⌘ is held: the number that goes to this row with ⌘, where its close button sits (which steps aside).
    var number: Int? {
        didSet {
            guard oldValue != number else { return }
            if let number {
                let hint = numberHint ?? NumberHintView()
                if numberHint == nil { numberHint = hint; addSubview(hint) }
                hint.showsCommand = !compactTitle
                hint.number = number
                hint.show(true)
            } else {
                numberHint?.show(false)
            }
            refreshAccessories()
        }
    }
    private var numberHint: NumberHintView?
    private var showsNumber: Bool { number != nil && numberHint != nil }
    /// The close button's place at the row's end, or the number's while it's there.
    private var endSlot: CGFloat { showsClose ? Tokens.Sidebar.rowButton : showsNumber ? numberHint?.width ?? 0 : 0 }

    /// The close button (or a pinned tab's unload/back button) shows on hover over the title's faded end, so the title
    /// never shifts. The selected tab keeps it visible, so it reserves the room.
    private var closeOverlays: Bool { !isSplit && !(isSelected && !isBookmark) && !reservesClose && !showsNumber && renameField == nil }
    /// A nested-tabs chevron next to it stays put; the button's room is reserved, as on multi-page rows.
    private var reservesClose: Bool { !isSplit && showsNested }

    /// Faded after placement (`layoutTitleFade`).
    override var fadesTitleInLayout: Bool { false }

    override var trailingAccessoryWidth: CGFloat {
        // A speaker keeps the ×'s room too, shown or not, so the title ends before it and nothing moves on hover.
        let keepsClose = reservesClose || !audioButton.isHidden
        let close = keepsClose ? max(endSlot, Tokens.Sidebar.rowButton) : closeOverlays ? 0 : endSlot
        let audio = !audioButton.isHidden ? Tokens.Sidebar.rowButton + Self.buttonGap : 0
        let nested = showsNested ? Tokens.Sidebar.rowButton + (close + audio > 0 ? Self.buttonGap : 0) : 0
        // Its title fades before the unread dot, as before the ×.
        if close == 0, audio == 0, nested == 0, showsUnread { return Tokens.Sidebar.rowButton }
        return close + audio + nested
    }

    func refresh() {
        // Set only when it changed: setting it draws the title again, and every reload refreshes every row.
        let text = fixedTitle ?? tab?.displayTitle ?? ""
        if title.stringValue != text { title.stringValue = text }
        // A pinned page's saved icon until the page has its own; never a globe while one is loading.
        icon.image = tab?.displayIcon ?? (fixedTitle != nil || isAway ? bookmarkIcon : nil)
        icon.isLoading = (tab?.isLoading ?? false) && !(tab?.isSuspended ?? true)
        Self.showSpeaker(audioButton, muted: tab?.isMuted == true)
        audioButton.toolTip = tab?.isMuted == true ? String(localized: "Unmute Tab", comment: "Tooltip of a button on a tab's row in the sidebar.") : String(localized: "Mute Tab", comment: "Tooltip of a button on a tab's row in the sidebar.")
        refreshUnloaded()
        refreshAccessibilityLabel()
        refreshTitleColor()
        refreshAccessories()
    }

    var bookmarkIcon: NSImage?

    /// A live folder's page not opened yet: a dot in the ×'s place, which steps aside for the × under the pointer.
    var isUnread = false {
        didSet {
            guard oldValue != isUnread else { return }
            refreshAccessories()
            refreshAccessibilityLabel()
        }
    }
    /// Made for the first page that's unread.
    private var unreadDot: ColorView?
    static let unreadSide: CGFloat = 6
    /// A tab whose page is using the camera or microphone, after its title in the address bar's orange. A page
    /// holding one shows it wherever its row is, the one you're on included.
    private var captureDot: ColorView?
    static let captureSide: CGFloat = 6
    var showsCapture: Bool { tab?.holdsCapture == true && renameField == nil && !showsNumber && !isSplit && !iconOnly }
    private var showsUnread: Bool { isUnread && closeButton.isHidden && !showsNumber && renameField == nil && !isSplit && !iconOnly }

    private func refreshTitleColor() {
        // A pinned tab that isn't loaded reads at full strength, with no mark of its own.
        let theme = Brand.Theme.for(self)
        let ink = theme.rowInk
        // Fixed weight so selection never shifts text. In the selected split, the focused page's title uses the row's ink and
        // the others are dimmer, matching the page area.
        func inked(part: Int) -> NSColor { isSplit && isSelected && focusedHalf != part ? theme.quietInk : ink }
        title.textColor = inked(part: 0)
        partnerTitle.textColor = inked(part: 1)
        extraViews?.enumerated().forEach { $1.title.textColor = inked(part: $0 + 2) }
        dropHalf.color = theme.accent.withAlphaComponent(Tokens.Color.dropAlpha)
        dropHalf.layer?.borderColor = cgColor(theme.accent.withAlphaComponent(Tokens.Color.dropEdgeAlpha))
    }

    /// Which of its buttons and marks show.
    private func showAccessories() {
        // A pinned tab you're on stays clean, as Arc's does: its button (unload, or back to its page) comes with the
        // pointer. A plain tab you're on keeps its close button in view.
        let hovering = isHovered || touchRevealed
        let pointing = isSplit ? hovering && pointedPart != nil : hovering
        // A part too narrow for its icon and the × beside it keeps its icon until you point at it.
        let resting = !compactTitle && isSelected && !isBookmark && (!isSplit || closeFitsBesideIcon(part: closePart))
        // In a split, each part's × is that page's own: none on a pinned part that isn't loaded.
        let unloaded = isSplit ? !partCloses(closingPage) : isBookmark && isUnloaded
        // Icons alone, no ×; stacked with titles (the column widened), each page's own on its line.
        let showClose = !isLeaving && (pointing || resting) && !isLifted && !unloaded && renameField == nil && number == nil && (!iconOnly || stacksTitles)
        if isSplit || compactTitle, closeButton.isHidden == showClose { needsLayout = true }
        closeButton.isHidden = !showClose
        // A split's glyphs show as they're placed, in the parts with titles (`placePartGlyph`).
        if (!isSplit && !compactTitle) || shownMark(0) == nil { givenButton.isHidden = shownMark(0) == nil || iconOnly }
        for (part, button) in partGivenButtons where shownMark(part) == nil { button.isHidden = true }
        unreadDot?.isHidden = !showsUnread
        if showsCapture, captureDot == nil {
            let dot = ColorView(color: .systemOrange)
            dot.layer?.cornerRadius = Self.captureSide / 2
            addSubview(dot)
            captureDot = dot
        }
        if captureDot?.isHidden != !showsCapture {
            captureDot?.isHidden = !showsCapture
            needsLayout = true
        }
        icon.capture = iconOnly && !isSplit ? Self.captureMark(for: tab) : nil
        // Hidden again once the last tab under it leaves (#526).
        madeNestedButton?.isHidden = !showsNested
    }

    private func refreshAccessories() {
        shownMarks = aiMarks
        showAccessories()
        let closesPinned = isSplit ? closingPage?.bookmarkID != nil : isBookmark
        let goesBack = closingAway
        closeButton.symbol = goesBack ? "arrow.uturn.backward" : "xmark"
        closeButton.toolTip = goesBack ? String(localized: "Back to Pinned Page", comment: "Tooltip of a button on a tab's row in the sidebar. The pinned tab wandered off; this goes back to its page.")
            : closesPinned ? String(localized: "Unload Page", comment: "Tooltip of a button on a tab's row in the sidebar. Unloads a pinned tab's page; the pin stays.")
            : String(localized: "Close Tab", comment: "Tooltip of a button on a tab's row in the sidebar.")
        audioButton.isHidden = !showsAudio || renameField != nil
        for (part, mark) in shownMarks.enumerated() {
            if let mark { Self.showAIGlyph(glyphButton(part: part), working: mark == .working) }
        }
        refreshDeveloperMode()
        refreshAttention()
        if isUnread, unreadDot == nil {
            let dot = ColorView()
            dot.layer?.cornerRadius = Self.unreadSide / 2
            addSubview(dot)
            unreadDot = dot
        }
        unreadDot?.isHidden = !showsUnread
        unreadDot?.color = Brand.Theme.for(self).accent
        partnerAudioButton.isHidden = !isSplit || !partnerShowsAudio || renameField != nil
        for (i, views) in (extraViews ?? []).enumerated() {
            let page = extraPages.indices.contains(i) ? extraPages[i] : nil
            views.audio.isHidden = page?.showsSpeaker != true || renameField != nil
        }
        // Quiet at rest as a folder's is, clear under the pointer or while the tabs are folded away.
        if nestedTabs != nil { nestedButton.alphaValue = isHovered || nestedTabs == .collapsed ? 1 : 0.6 }
        needsLayout = true
    }

    /// Puts Developer Mode's chip on the icon of each page of the row in it, in the space's color, and takes it off
    /// those that left it.
    private func refreshDeveloperMode() {
        let badged = Set(Self.developerBadges(inMode: developerParts))
        let color = badged.isEmpty ? nil : Brand.Theme.for(self).badge
        let pages = [tab, partner] + extraPages
        let icons = [icon, partnerIcon] + (extraViews ?? []).map(\.icon)
        for (i, view) in icons.enumerated() {
            let on = badged.contains(i)
            view.developerBadge = on ? color : nil
            // Each page in it says so on its own icon, with its host.
            view.toolTip = on ? Self.developerTip(for: pages.indices.contains(i) ? pages[i]?.url : nil) : nil
        }
    }

    /// One accent dot on each page with a question that can't show yet (tab in back or window hidden), however many.
    private func refreshAttention() {
        let pages = [tab, partner] + extraPages
        let icons = [icon, partnerIcon] + (extraViews ?? []).map(\.icon)
        let accent = Brand.Theme.for(self).badge
        for (i, view) in icons.enumerated() {
            guard pages.indices.contains(i), let page = pages[i], waitsItself(page) else {
                view.attentionColor = nil
                continue
            }
            view.attentionColor = accent
        }
        waitingQuestions = pendingForRow
    }

    /// Waiting question count for this row's pages, shown or not; the dots follow it so other rows' questions don't redraw
    /// this one.
    private var pendingForRow: Int {
        pages.reduce(0) { $0 + PendingQuestions.count(tabID: $1.id) }
    }

    /// A question waits for `page` and nothing shows it (background tab or hidden window). The dot goes once the tab is in
    /// front.
    private func waitsItself(_ page: Tab) -> Bool {
        let front = (window?.windowController as? PromptHost)?.promptShows(page) ?? false
        return PendingQuestions.waits(tabID: page.id, isFront: front, windowVisible: window?.isVisible == true)
    }

    private func layoutRenameField() {
        guard let field = renameField else { return }
        let height = ceil(field.intrinsicContentSize.height)
        // On the title's line, so the name doesn't move as editing starts.
        let y = title.frame.midY - height / 2
        // Away from its page, the row's name starts with the pin's.
        let ownStart = isAway && renamingPart == 0 ? pinLabel.frame.minX : title.frame.minX
        guard isSplit else {
            let x = ownStart
            field.frame = NSRect(x: x, y: y, width: max(0, bounds.width - x - Self.inset), height: height)
            return
        }
        let views = partViews
        guard views.indices.contains(renamingPart) else { return }
        let icon = views[renamingPart][0], label = views[renamingPart][1]
        // The part as laid out: from where its title starts to the end of its span, short of the next part.
        let spans = partSpans
        let span = spans.first { $0.start <= icon.frame.midX && icon.frame.midX < $0.end } ?? (0, bounds.width)
        let start = renamingPart == 0 ? ownStart : label.frame.minX
        let roomy = label.frame.width > 0 && span.end - start >= 48
        if roomy {
            let end = span.end >= bounds.width - 1 ? bounds.width - Self.inset : span.end - Self.buttonEdge / 2
            field.frame = NSRect(x: start, y: y, width: max(0, end - start), height: height)
            return
        }
        // Too narrow for a name: for now the row is this page's alone, its icon where a tab's is, the field after it.
        for (i, part) in views.enumerated() where i != renamingPart { part.forEach { $0.alphaValue = 0 } }
        ([divider] + (extraViews ?? []).map(\.divider)).forEach { $0.alphaValue = 0 }
        icon.frame.origin.x = Self.inset
        let x = icon.frame.maxX + Self.titleOffset
        field.frame = NSRect(x: x, y: y, width: max(0, bounds.width - x - Self.inset), height: height)
    }

    func controlTextDidEndEditing(_ obj: Notification) { endRename(commit: true, toPage: Self.endedByKey(obj)) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) { endRename(commit: false); return true }
        return false
    }

    override func stateDidChange(animated: Bool) {
        super.stateDidChange(animated: animated)
        // Pointing at one part of a split, that part is lit (`partWash`), not the whole row. Stacked in the column, its
        // pages light as one, as a split favorite's do.
        if isSplit, !iconOnly, pointedPart != nil, isHovered, !isSelected, !isMarked, !isPressed, !isLifted {
            layer?.set(backgroundColor: nil, animated: false)
        }
        refreshTitleColor()
        refreshAccessories()
        refreshAccessibilityLabel()
    }

    override func layout() {
        beginLayout()
        defer { endLayout() }
        super.layout()
        defer { if let carriedPart, partViews.indices.contains(carriedPart) { partViews[carriedPart].forEach { $0.alphaValue = min($0.alphaValue, CarriedCopy.faint) } } }
        if iconOnly { layoutIconOnly(); return }
        layoutButtonsAndHalves()
        if isAway {
            // The pin's own name, then the mark, then the page it's on now. The name takes what it needs up to
            // two fifths of the room, so the page's own title always shows too.
            let room = title.frame.width - 6 - Tokens.Space.x1 * 2
            let nameWidth = pinName == nil ? 0 : min(pinLabel.inkWidth, floor(room * 0.4))
            pinLabel.frame = NSRect(x: title.frame.minX, y: title.frame.minY, width: nameWidth + Label.inset * 2, height: title.frame.height)
            pinLabel.frame.origin.x -= Label.inset
            // While the pin's name is typed, the field has its place, the mark's and the title's.
            let renaming = renameField != nil && renamingPart == 0
            pinLabel.isHidden = nameWidth == 0 || renaming
            let shift = nameWidth > 0 ? nameWidth + Tokens.Space.x1 : 0
            title.frame.origin.x += shift
            title.frame.size.width = max(0, title.frame.width - shift)
            awayMark.isHidden = renaming
            awayMark.frame.origin = NSPoint(x: title.frame.minX, y: (bounds.height - awayMark.frame.height) / 2)
            Tokens.Motion.withoutAnimation { awayStroke.strokeColor = cgColor(Tokens.Color.textTertiary) }
            title.frame.origin.x += 6 + Tokens.Space.x1
            title.frame.size.width = max(0, title.frame.width - 6 - Tokens.Space.x1)
        }
        if !isSplit {
            // Never in the trailing controls' place, shown or not, so hover never shifts inline glyphs.
            let rightSlot = max(endSlot, Tokens.Sidebar.rowButton)
            let audioSlot = audioButton.isHidden ? 0 : Tokens.Sidebar.rowButton + Self.buttonGap
            let nestedSlot = showsNested ? Tokens.Sidebar.rowButton + Self.buttonGap : 0
            let end = bounds.width - Self.buttonEdge - rightSlot - audioSlot - nestedSlot
            let dotRoom = showsCapture ? Self.captureSide + Tokens.Sidebar.inlineGlyphGap : 0
            if !givenButton.isHidden { placeInlineGlyph(part: 0, after: title, end: end - Self.buttonGap - dotRoom) }
            if showsCapture, let captureDot { placeCaptureDot(captureDot, end: end - Self.buttonGap) }
        } else {
            for part in shownMarks.indices { placePartGlyph(part, glyphPlaces[part]) }
        }
        layoutRenameField()
        layoutTitleFade()
    }

    override func didMirror() {
        let speakers = [(icon, audioButton), (partnerIcon, partnerAudioButton)] + (extraViews ?? []).map { ($0.icon, $0.audio) }
        for (icon, speaker) in speakers where !speaker.isHidden && SpeakerBadge.isBadge(speaker) { SpeakerBadge.place(speaker, on: icon) }
    }

    /// The title fades right before the leftmost trailing control covering it, and at its own end otherwise, with the
    /// same look.
    private func layoutTitleFade() {
        // A speaker's title already ends before it (`trailingAccessoryWidth`), so only the × can cover one.
        let covered = !isSplit && closeOverlays && !closeButton.isHidden && title.frame.maxX > closeButton.frame.minX
        if !isSplit { title.fadeTail(endingAt: covered ? max(0, closeButton.frame.minX - Self.buttonGap - title.frame.minX) : nil) }
        if isAway { pinLabel.fadeTail() }
        // In a split, each part's title fades right before its speaker, close button or ⌘ number.
        if isSplit {
            let labels = partTitles
            let audios = [audioButton, partnerAudioButton] + (extraViews ?? []).prefix(extraCount).map(\.audio)
            for i in labels.indices {
                let label = labels[i]
                let audio = audios.indices.contains(i) ? audios[i] : nil
                let isLast = label === lastPartTitle
                let blocker: NSView?
                if let audio, !audio.isHidden, !SpeakerBadge.isBadge(audio) {
                    blocker = audio
                } else if !closeButton.isHidden, i == closePart {
                    blocker = closeButton
                } else if isLast, showsNumber {
                    blocker = numberHint
                } else {
                    blocker = nil
                }
                if let blocker, label.frame.maxX > blocker.frame.minX {
                    label.fadeTail(endingAt: max(0, blocker.frame.minX - Self.buttonGap - label.frame.minX))
                } else {
                    label.fadeTail()
                }
            }
        }
    }

    private func layoutButtonsAndHalves() {
        let size = NSSize(width: Tokens.Sidebar.rowButton, height: Tokens.Sidebar.rowButton)
        let edge = Self.buttonEdge
        let y = (bounds.height - size.height) / 2
        closeButton.frame.origin = NSPoint(x: bounds.width - edge - size.width, y: y)
        if let unreadDot {
            let side = Self.unreadSide
            unreadDot.frame = NSRect(x: round(closeButton.frame.midX - side / 2), y: round((bounds.height - side) / 2), width: side, height: side)
        }
        if let hint = numberHint, showsNumber {
            let height = NumberHintView.height
            hint.frame = NSRect(x: bounds.width - edge - hint.width, y: (bounds.height - height) / 2, width: hint.width, height: height)
        }
        layoutDropHalf()
        defer { layoutZoomMark() }

        guard isSplit else {
            partEdges = []
            partWash?.isHidden = true
            // Restore the title hidden for an icon-only split, unless it's being renamed.
            title.isHidden = renameField != nil
            styleClose(chip: false)
            closeButton.frame = NSRect(x: bounds.width - edge - size.width, y: y, width: size.width, height: size.height)
            Self.showSpeaker(audioButton, badge: false, muted: tab?.isMuted == true)
            icon.speakerCut = nil
            // Right to left: the × column, kept whether or not × shows; the speaker just before it; the nested-tabs
            // chevron before both. Only a wider ⌘ number pushes them over.
            var cursor = closeButton.frame.minX - Self.buttonGap
            if showsNumber, let hint = numberHint { cursor = min(cursor, hint.frame.minX - Self.buttonGap) }
            if !audioButton.isHidden {
                audioButton.frame = NSRect(x: cursor - size.width, y: y, width: size.width, height: size.height)
                cursor = audioButton.frame.minX - Self.buttonGap
            }
            if showsNested {
                nestedButton.frame = NSRect(x: cursor - size.width, y: y, width: size.width, height: size.height)
            }
            return
        }
        // A split shows its pages in one row, equal parts in screen order with hairlines between: icon, faded title, and a
        // speaker while playing or muted. Parts too narrow for a few letters show a centered icon only.
        let pieces: [(icon: FaviconView, title: Label, audio: IconButton, page: Tab?)] = {
            let own = (icon, title, audioButton, tab), other = (partnerIcon, partnerTitle, partnerAudioButton, partner)
            let pages = extraPages
            let extras = (extraViews ?? []).prefix(extraCount).enumerated().map { i, views in
                (views.icon, views.title, views.audio, pages.indices.contains(i) ? pages[i] : nil)
            }
            return (extraCount == 0 && partnerLeads ? [other, own] : [own, other]) + extras
        }()
        let lines = [divider] + (extraViews ?? []).prefix(extraCount).map(\.divider)
        let count = pieces.count
        // Parts run to the row's end and the close button (or ⌘ number) covers its part's faded title, like a tab, so
        // nothing shifts on hover or selection.
        let kept = bounds.width - edge - max(endSlot, size.width) - Self.buttonGap
        let side = icon.frame.width
        // Titles only where they'd show with the × at the row's end, so a part never shows a title the × covers.
        let titles = Self.segmentShowsTitle(width: kept / CGFloat(count))
        showsPartTitles = titles
        lastPartTitle = pieces.last?.title
        let parts = Self.splitParts(count: count, end: bounds.width)
        partEdges = parts.dropFirst().map(\.start)
        // The part whose page the × closes, left to right.
        let closeSpatial = extraCount == 0 && partnerLeads ? 1 - closePart : closePart
        var washSpan: (start: CGFloat, end: CGFloat)?
        let iconY = icon.frame.minY
        let titleY = title.frame.minY, titleH = title.frame.height
        let renaming = renameField == nil ? nil : partTitles.indices.contains(renamingPart) ? partTitles[renamingPart] : nil
        var chipOrigin: NSPoint?
        glyphPlaces = [:]
        for (i, part) in parts.enumerated() {
            let (icon, title, audio, page) = pieces[i]
            let last = i == count - 1
            let titleX = part.start + Self.inset + side + Self.titleOffset
            // The speaker just before the part's × column, kept whether or not × shows.
            let speakerX = part.end - edge - size.width - Self.buttonGap - size.width
            // Where that would leave too few letters, it's the icon's badge instead.
            let inColumn = titles && (audio.isHidden || speakerX - (titleX + Label.inset) >= Tokens.Sidebar.splitTitleMin())
            Self.showSpeaker(audio, badge: !inColumn, muted: page?.isMuted == true)
            if titles {
                icon.frame = NSRect(x: part.start + Self.inset, y: iconY, width: side, height: side)
                // Same gap from the next hairline as the icon has from its own; the last title ends where a tab's does.
                let textEnd = part.end - Self.inset + Label.inset
                title.frame = NSRect(x: titleX, y: titleY, width: max(0, textEnd - titleX), height: titleH)
                if audio.isHidden {
                    icon.speakerCut = nil
                } else if inColumn {
                    let hint = last && showsNumber ? numberHint.map { $0.frame.minX - Self.buttonGap - size.width } : nil
                    let audioX = min(speakerX, hint ?? speakerX)
                    audio.frame = NSRect(x: audioX, y: y, width: size.width, height: size.height)
                    title.frame.size.width = max(0, min(title.frame.width, audioX - titleX))
                    icon.speakerCut = nil
                } else {
                    SpeakerBadge.place(audio, on: icon)
                }
                let index = extraCount == 0 && partnerLeads ? 1 - i : i
                if shownMark(index) != nil {
                    let speaks = !audio.isHidden && inColumn, numbered = last && showsNumber
                    let column = speakerX + size.width
                    let number = numbered ? numberHint.map { $0.frame.minX - Self.buttonGap } : nil
                    let before = speaks ? audio.frame.minX - Self.buttonGap : min(column, number ?? column)
                    let taken = numbered || (i == closeSpatial && !closeButton.isHidden)
                    // Its ink ends where the title's would.
                    let end = textEnd - Label.inset + (size.width - glyphInk(index).width) / 2
                    glyphPlaces[index] = (before: before, end: taken ? nil : end)
                }
            } else {
                // Icons centered in their parts, like a segmented control, the speaker a badge on the icon's corner.
                let scale = window?.backingScaleFactor ?? 2
                icon.frame = NSRect(x: ((part.start + part.end - side) / 2 * scale).rounded() / scale, y: iconY, width: side, height: side)
                if audio.isHidden { icon.speakerCut = nil } else { SpeakerBadge.place(audio, on: icon) }
                title.frame = NSRect(x: icon.frame.maxX, y: titleY, width: 0, height: titleH)
            }
            title.isHidden = !titles || title === renaming
            icon.alphaValue = 1
            audio.alphaValue = 1
            if i == closeSpatial {
                // At the part's own end, over its faded title or beside its icon; a part too narrow for both has a
                // favorite's small × in its top corner, its icon and speaker staying, the part's wash saying whose it is.
                let end = part.end - edge - size.width
                let fits = titles || end >= icon.frame.maxX + Self.buttonGap
                if !fits, !((isHovered || touchRevealed) && pointedPart != nil) { closeButton.isHidden = true }
                if fits {
                    closeButton.frame.origin.x = end
                } else {
                    let chip = Tokens.Sidebar.favoriteClose, inset = Tokens.Metric.dropInset + Self.chipInset
                    chipOrigin = NSPoint(x: part.end - inset - chip, y: isFlipped ? inset : bounds.height - inset - chip)
                }
                washSpan = (part.start, part.end)
            }
            // Hairline between this part and the previous, inset from the row's ends.
            if i > 0, lines.indices.contains(i - 1) {
                let line = NSRect(x: part.start - Tokens.Metric.hairline / 2, y: Tokens.Space.x2, width: Tokens.Metric.hairline, height: bounds.height - Tokens.Space.x4)
                lines[i - 1].frame = backingAlignedRect(line, options: .alignAllEdgesNearest)
                lines[i - 1].isHidden = false
            }
        }
        // The light the zoomed part, or the selected icon-only row's page, already has (`layoutZoomMark`).
        let marked = zoomedPart ?? (isSelected && !titles ? focusedHalf : nil)
        let markedSpatial = marked.map { extraCount == 0 && partnerLeads ? 1 - $0 : $0 }
        layoutPartWash(washSpan, lit: markedSpatial == closeSpatial)
        // No hairline against the lit part's edges.
        if partWash?.isHidden == false {
            for j in [closeSpatial - 1, closeSpatial] where lines.indices.contains(j) { lines[j].isHidden = true }
        }
        // ⌘'s number at the row's end, over the last part's icon when there's no title to cover.
        if showsNumber, !titles, let last = pieces.last, let hint = numberHint, last.icon.frame.maxX > hint.frame.minX - Self.buttonGap {
            last.icon.alphaValue = 0
            last.audio.alphaValue = 0
        }
        styleClose(chip: chipOrigin != nil)
        if let chipOrigin { closeButton.frame.origin = chipOrigin }
    }

    /// From the part's wash to a favorite's × in its corner.
    private static let chipInset: CGFloat = 1.5
    private var closeIsChip = false

    /// The × as a row button, or as a favorite's small chip with a hairline (`FavoriteTile`).
    private func styleClose(chip: Bool) {
        if chip { Tokens.Motion.withoutAnimation { closeButton.layer?.borderColor = cgColor(Tokens.Color.controlEdge) } }
        guard chip != closeIsChip else { return }
        closeIsChip = chip
        let side = chip ? Tokens.Sidebar.favoriteClose : Tokens.Sidebar.rowButton
        closeButton.setFrameSize(NSSize(width: side, height: side))
        closeButton.symbolSize = chip ? Tokens.Sidebar.favoriteCloseGlyph : Tokens.Sidebar.rowGlyph
        closeButton.radius = chip ? side / 2 : Tokens.Radius.small + 1
        closeButton.tint = chip ? Tokens.Color.textSecondary : Tokens.Color.icon
        closeButton.showsFillAtRest = chip
        closeButton.wantsLayer = true
        Tokens.Motion.withoutAnimation { closeButton.layer?.borderWidth = chip ? Tokens.Metric.hairline : 0 }
    }

    /// An inline glyph right after its title's text (the AI glyph): in the title's line a word space after it, the
    /// button round it a full row button to press. A long title fades before it instead, so it never goes past `end`.
    /// `atEnd`: there however short the title.
    private func placeInlineGlyph(part: Int, after title: Label, end: CGFloat, atEnd: Bool = false) {
        let scale = window?.backingScaleFactor ?? 2
        func pixel(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
        let button = glyphButton(part: part)
        let side = button.frame.width, ink = glyphInk(part)
        let gap = Tokens.Sidebar.inlineGlyphGap
        let textStart = title.frame.minX + Label.inset
        let lastStart = end - (side + ink.width) / 2
        let inkStart = atEnd ? lastStart : min(textStart + title.inkWidth + gap, lastStart)
        let x = pixel(max(textStart, inkStart) + ink.width / 2 - side / 2)
        let font = title.font ?? Tokens.Font.sidebarRow()
        let below = Label.capsBelowMiddle(of: font, lineHeight: title.frame.height)
        let capsMiddle = title.frame.midY + (isFlipped ? below : -below)
        // Titles are mostly lowercase, so the eye reads them between the x-height and the caps: the glyph's middle
        // goes halfway between those two middles, a little under the caps' own.
        let lower = Self.speakerDrop(capHeight: font.capHeight, xHeight: font.xHeight)
        let middle = capsMiddle + (isFlipped ? lower : -lower)
        button.frame.origin = NSPoint(x: x, y: pixel(middle - button.frame.height / 2))
        let textEnd = x + side / 2 - ink.width / 2 - gap
        title.frame.size.width = max(0, min(title.frame.width, textEnd + Label.inset - title.frame.minX))
    }

    /// Where a split part's AI glyph can end: `before` its speaker and × column, or at its own `end`, in the ×'s place
    /// (nil while something else is there).
    private typealias GlyphPlace = (before: CGFloat, end: CGFloat?)

    /// A split page's AI glyph after its own title while that keeps a few letters, else at the part's end.
    private func placePartGlyph(_ part: Int, _ place: GlyphPlace?) {
        guard shownMark(part) != nil else { return }
        let button = glyphButton(part: part), title = partTitles[part]
        // Ending here, it leaves the title no room at all.
        let least = title.frame.minX + Label.inset + Tokens.Sidebar.inlineGlyphGap + (button.frame.width + glyphInk(part).width) / 2
        if let place, place.before - least >= Tokens.Sidebar.splitTitleMin() {
            button.isHidden = false
            placeInlineGlyph(part: part, after: title, end: place.before)
        } else if let end = place?.end, end > least {
            button.isHidden = false
            placeInlineGlyph(part: part, after: title, end: end, atEnd: true)
        } else {
            button.isHidden = true
        }
    }

    /// The capture dot after the title, or after the AI glyph when it shows, in the line's middle; the title ends
    /// before it.
    private func placeCaptureDot(_ dot: ColorView, end: CGFloat) {
        let side = Self.captureSide, gap = Tokens.Sidebar.inlineGlyphGap
        let after = givenButton.isHidden ? title.frame.minX + Label.inset + title.inkWidth
            : givenButton.frame.midX + glyphInk(0).width / 2
        let x = round(max(title.frame.minX + Label.inset, min(after + gap, end - side)))
        let font = title.font ?? Tokens.Font.sidebarRow()
        let below = Label.capsBelowMiddle(of: font, lineHeight: title.frame.height)
        let middle = title.frame.midY + (isFlipped ? below : -below)
        dot.frame = NSRect(x: x, y: round(middle - side / 2), width: side, height: side)
        if givenButton.isHidden {
            title.frame.size.width = max(0, min(title.frame.width, x - gap + Label.inset - title.frame.minX))
        }
    }

    /// How far under the caps' middle a symbol in a title's line has its middle: halfway to the x-height's middle.
    static func speakerDrop(capHeight: CGFloat, xHeight: CGFloat) -> CGFloat { max(0, capHeight - xHeight) / 4 }

    /// Each split part's place for its AI glyph, for the parts with a mark and a title.
    private var glyphPlaces: [Int: GlyphPlace] = [:]
    /// Whether split parts show titles or icons only.
    private var showsPartTitles = true
    /// The last split part's title, whose fade the ⌘ number shortens.
    private weak var lastPartTitle: Label?
}

/// "New Tab" at the top of the tab list.
final class NewTabRowView: SidebarRowView {
    private let plus = NSImageView()

    override init(frame: NSRect) {
        super.init(frame: frame)
        title.stringValue = String(localized: "New Tab", comment: "The New Tab row in the sidebar, above the tabs.")
        icon.isHidden = true
        plus.image = LineGlyph.plus
        plus.imageScaling = .scaleNone
        addSubview(plus)
        setAccessibilityLabel(String(localized: "New Tab", comment: "The New Tab row in the sidebar, above the tabs."))
    }

    override func stateDidChange(animated: Bool) {
        super.stateDidChange(animated: animated)
        // Quieter than the tabs under it, coming up when you point at it, with a lighter wash than theirs. At rest it
        // still reads on every space color, as Clear does.
        let theme = Brand.Theme.for(self)
        title.textColor = isHovered || isPressed ? theme.rowInk : theme.quietInk
        plus.contentTintColor = title.textColor
        if isHovered, !isPressed, !isSelected, !isMarked { layer?.backgroundColor = cgColor(Tokens.Chrome.quietHover) }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        beginLayout()
        defer { endLayout() }
        super.layout()
        plus.frame = icon.frame
    }
}

/// A pinned folder: chevron, folder icon and name. Click toggles, double-click renames, pinned pages drop in. Tab groups
/// (#209) use the same row.
final class FolderRowView: SidebarRowView, NSTextFieldDelegate {
    private let chevron = NSImageView()
    private let folderIcon = NSImageView()
    var isOpen = true { didSet { if oldValue != isOpen { showChevron(turning: true) } } }
    /// While a pinned page or tab is dragged over it: it lights up to say it will take it.
    var isDropTarget = false { didSet { stateDidChange(animated: true) } }
    var onRename: ((String) -> Void)?
    private var renameField: PlainTextField?
    var isRenaming: Bool { renameField != nil }
    /// The name the field opened with: left as it was, nothing is renamed.
    private var nameBefore = ""

    override init(frame: NSRect) {
        super.init(frame: frame)
        chevron.image = Tokens.Symbol.image("chevron.down", size: Tokens.Symbol.inline)
        chevron.contentTintColor = Tokens.Color.textTertiary
        chevron.imageScaling = .scaleNone
        chevron.wantsLayer = true
        addSubview(chevron)
        icon.isHidden = true
        folderIcon.imageScaling = .scaleNone
        folderIcon.contentTintColor = Tokens.Color.textSecondary
        addSubview(folderIcon)
        setAccessibilityRole(.disclosureTriangle)
    }

    required init?(coder: NSCoder) { fatalError() }

    override var canBeReused: Bool { super.canBeReused && renameField == nil }
    override var fadesTitleInLayout: Bool { false }

    override func resetForReuse() {
        super.resetForReuse()
        isDropTarget = false
    }

    /// A tab group, not a folder; affects VoiceOver and rename text.
    private var isTabGroup = false

    /// A live folder's new pages while it's shut: a dot beside its chevron.
    private var unreadDot: ColorView?
    private var showsUnread = false

    /// The live mark on a live folder's plain folder icon, as the chip on a site's icon.
    private var liveChip: CALayer?
    private var renderedChip: (side: CGFloat, scale: CGFloat, color: CGColor, mark: FaviconView.BadgeMark)?
    /// A fetch of the live folder is under way: its chip shows the turning ring.
    private(set) var isUpdating = false
    /// The chip's ring is turning, on the site's icon or the folder's.
    var isChipSpinning: Bool { liveChip.map(FaviconView.isSpinning) == true || icon.isBadgeSpinning }

    /// `live`: a live folder, wearing `siteIcon` (its site's) unless it has an icon of its own, else its folder, with
    /// the live chip on the corner either way; `unread` new pages; `updating` while it fetches.
    func configure(name: String, open: Bool, count: Int, icon: String? = nil, tabGroup: Bool = false, live: Bool = false,
                   siteIcon: NSImage? = nil, unread: Int = 0, updating: Bool = false) {
        title.stringValue = name
        let site = live && icon == nil ? siteIcon : nil
        let side = Tokens.Sidebar.favicon
        let folder = IconChoice.folder(icon, open: open, size: side)
        folderIcon.image = live && site == nil ? Self.cutForChip(folder, side: side) : folder
        folderIcon.isHidden = site != nil
        self.icon.isHidden = site == nil
        self.icon.image = site
        isUpdating = live && updating
        self.icon.badgeMark = isUpdating && site != nil ? .updating : .feed
        self.icon.developerBadge = site == nil ? nil : Brand.Theme.for(self).badge
        showChip(live && site == nil)
        isOpen = open
        isTabGroup = tabGroup
        if live {
            setAccessibilityLabel(unread > 0 ? String(localized: "\(name), live folder, \(unread) unread", comment: "Accessibility label of a live folder in the sidebar: its name, then how many of its pages are new.")
                                  : String(localized: "\(name), live folder", comment: "Accessibility label of a live folder in the sidebar with nothing new in it."))
        } else {
            setAccessibilityLabel(tabGroup ? String(localized: "\(name), group, \(count) tabs", comment: "Accessibility label of a group of tabs in the sidebar: its name, then how many tabs it holds.")
                                  : String(localized: "\(name), folder, \(count) pinned", comment: "Accessibility label of a folder in the sidebar: its name, then how many pinned tabs it holds."))
        }
        showsUnread = live && unread > 0 && !open
        if showsUnread, unreadDot == nil {
            let dot = ColorView()
            dot.layer?.cornerRadius = TabRowView.unreadSide / 2
            addSubview(dot)
            unreadDot = dot
        }
        unreadDot?.color = Brand.Theme.for(self).accent
        setAccessibilityValue(open ? 1 : 0)
        title.textColor = Brand.Theme.for(self).rowInk
        needsLayout = true
    }

    /// Down while the folder is open, right while it's shut, at every depth: the chevron is drawn pointing that way
    /// rather than kept turned, since AppKit can put a view's layer back as it was when it lays the view out. Opened
    /// or shut with a click, it turns there from where it pointed.
    private func showChevron(turning: Bool) {
        chevron.image = Tokens.Symbol.image(isOpen ? "chevron.down" : "chevron.right", size: Tokens.Symbol.inline)
        guard turning, window != nil, !isSettingUp else { return }
        Self.turn(chevron.layer, opening: isOpen, size: chevron.bounds.size)
    }

    /// A chevron just redrawn pointing its new way turns there from where it pointed: a quarter turn back, about its
    /// middle, and on to rest. A folder's, and a tab's with tabs nested under it.
    static func turn(_ layer: CALayer?, opening: Bool, size: NSSize) {
        guard let layer, !Tokens.Motion.reduceMotion else { return }
        let from = CATransform3DConcat(CATransform3DConcat(CATransform3DMakeTranslation(-size.width / 2, -size.height / 2, 0),
                                                           CATransform3DMakeRotation(opening ? -.pi / 2 : .pi / 2, 0, 0, 1)),
                                       CATransform3DMakeTranslation(size.width / 2, size.height / 2, 0))
        let turn = Tokens.Motion.easeAnimation(keyPath: "transform")
        turn.fromValue = from
        turn.toValue = CATransform3DIdentity
        layer.add(turn, forKey: "turn")
    }

    /// `image` with the chip's spot and its gap cut away, as a site's icon is cut round it (`FaviconView.badgeFrame`).
    private static func cutForChip(_ image: NSImage, side: CGFloat) -> NSImage {
        let size = image.size
        // Where the icon square sits on the image, which an image view draws centered on it.
        let square = CGPoint(x: (size.width - side) / 2, y: (size.height - side) / 2)
        let gap = Tokens.Sidebar.developerBadgeGap
        let spot = FaviconView.badgeFrame(side: side).offsetBy(dx: square.x, dy: square.y).insetBy(dx: -gap, dy: -gap)
        let cut = NSImage(size: size, flipped: false) { rect in
            image.draw(in: rect)
            NSGraphicsContext.current?.compositingOperation = .destinationOut
            NSColor.black.setFill()
            NSBezierPath(ovalIn: spot).fill()
            return true
        }
        cut.isTemplate = image.isTemplate
        return cut
    }

    private func showChip(_ on: Bool) {
        if on, liveChip == nil {
            let chip = CALayer()
            chip.contentsGravity = .resizeAspect
            layer?.addSublayer(chip)
            liveChip = chip
        }
        Tokens.Motion.withoutAnimation { liveChip?.isHidden = !on }
        if let liveChip { FaviconView.spin(liveChip, on && isUpdating) }
        needsLayout = true
    }

    /// The chip where a site icon's sits on the icon's corner, drawn again only when its size, screen or color changes.
    private func layoutChip() {
        guard let chip = liveChip, !chip.isHidden else { return }
        let square = folderIcon.frame
        let spot = FaviconView.badgeFrame(side: square.width)
        let y = isFlipped ? square.maxY - spot.maxY : square.minY + spot.minY
        let scale = window?.backingScaleFactor ?? 2
        let color = cgColor(Brand.Theme.for(self).badge)
        let mark: FaviconView.BadgeMark = isUpdating ? .updating : .feed
        Tokens.Motion.withoutAnimation {
            chip.frame = CGRect(x: square.minX + spot.minX, y: y, width: spot.width, height: spot.height)
            chip.contentsScale = scale
            if let last = renderedChip, last.side == spot.width, last.scale == scale, last.color == color, last.mark == mark { return }
            renderedChip = (spot.width, scale, color, mark)
            chip.contents = FaviconView.renderBadge(side: spot.width, scale: scale, color: color, mark: mark)
        }
    }

    override func didMirror() { layoutChip() }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsLayout = true
    }

    override func layout() {
        beginLayout()
        defer { endLayout() }
        super.layout()
        let side = Tokens.Space.x3
        // Centered where a tab's close button is, so the trailing marks run down one column.
        let column = bounds.width - Self.buttonEdge - Tokens.Sidebar.rowButton / 2
        chevron.frame = NSRect(x: round(column - side / 2), y: (bounds.height - side) / 2, width: side, height: side)
        folderIcon.frame = icon.frame
        // Keep the name readable when a group or folder is too narrow for both marks.
        let markWidth = showsUnread ? TabRowView.unreadSide + Tokens.Space.x1 : 0
        let nameWidth = chevron.frame.minX - Tokens.Space.x1 - markWidth - Self.textX
        chevron.isHidden = iconOnly || (compactTitle && nameWidth < Tokens.Sidebar.splitTitleMin())
        layoutChip()
        unreadDot?.isHidden = iconOnly || !showsUnread
        if iconOnly { title.isHidden = true; return }
        var end = chevron.isHidden ? bounds.width - Self.inset + Tokens.Space.x1 : chevron.frame.minX
        if let dot = unreadDot, !dot.isHidden {
            let side = TabRowView.unreadSide
            dot.frame = NSRect(x: round(end - Tokens.Space.x1 - side), y: round((bounds.height - side) / 2), width: side, height: side)
            end = dot.frame.minX
        }
        title.frame.size.width = max(0, end - Tokens.Space.x1 - title.frame.minX)
        title.fadeTail()
        if let field = renameField {
            let height = ceil(field.intrinsicContentSize.height)
            // On the title's line, so the name doesn't move as editing starts.
            field.frame = NSRect(x: title.frame.minX, y: title.frame.midY - height / 2, width: max(0, bounds.width - title.frame.minX - Self.inset), height: height)
        }
    }

    override func stateDidChange(animated: Bool) {
        super.stateDidChange(animated: animated)
        // The space's ink, as the pinned pages under it.
        title.textColor = Brand.Theme.for(self).rowInk
        if !icon.isHidden { icon.developerBadge = Brand.Theme.for(self).badge }
        if liveChip?.isHidden == false { needsLayout = true }
        if isDropTarget {
            // The one drop target look, as on the favorites and a split's half.
            setLifted(false)
            let accent = Brand.Theme.for(self).accent
            layer?.set(backgroundColor: cgColor(accent.withAlphaComponent(Tokens.Color.dropAlpha)), animated: animated)
            layer?.borderColor = cgColor(accent.withAlphaComponent(Tokens.Color.dropEdgeAlpha))
            layer?.borderWidth = Tokens.Metric.dropEdge
        } else {
            layer?.borderWidth = 0
        }
        chevron.alphaValue = isHovered || !isOpen || isDropTarget ? 1 : 0.6
    }

    func beginRename() {
        guard renameField == nil, let window else { return }
        let field = PlainTextField(font: title.font ?? Tokens.Font.body(), placeholder: isTabGroup ? String(localized: "Group name", comment: "Placeholder of the field that renames a group of tabs, in its sidebar row.")
                                   : String(localized: "Folder name", comment: "Placeholder of the field that renames a folder, in its sidebar row."))
        field.stringValue = title.stringValue
        // The title's own ink, so the name doesn't change color as you edit it.
        field.textColor = title.textColor
        field.delegate = self
        field.onCancel = { [weak self] in self?.endRename(commit: false) }
        title.isHidden = true
        addSubview(field)
        renameField = field
        nameBefore = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        needsLayout = true
        layoutSubtreeIfNeeded()
        window.makeFirstResponder(field)
        field.currentEditor()?.selectAll(nil)
    }

    private func endRename(commit: Bool, toPage: Bool = true) {
        guard let field = renameField else { return }
        renameField = nil
        let name = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        field.removeFromSuperview()
        title.isHidden = false
        if commit, !name.isEmpty, name != nameBefore { onRename?(name) }
        giveKeyboardBack(toPage: toPage)
    }

    func controlTextDidEndEditing(_ obj: Notification) { endRename(commit: true, toPage: Self.endedByKey(obj)) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.cancelOperation(_:)) { endRename(commit: false); return true }
        return false
    }
}

/// The space name above its bookmarks. Click it, or the chevron beside it, to fold the
/// bookmarks away.
final class SpaceHeaderView: InteractiveView {
    /// The space's name large and light (Zigzag's own style), or at row size. Always as typed: it's yours. A setting.
    static var isLarge: Bool {
        get { UserDefaults.standard.object(forKey: "LargeSpaceNames") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "LargeSpaceNames")
            NotificationCenter.default.post(name: styleChanged, object: nil)
        }
    }
    static let shownKey = "ShowsSpaceName"
    /// Settings › Sidebar › Space names. On until turned off; a private window says Private either way.
    static var isShown: Bool {
        get { UserDefaults.standard.object(forKey: shownKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: shownKey)
            NotificationCenter.default.post(name: styleChanged, object: nil)
        }
    }
    static let styleChanged = Notification.Name("SpaceNameStyleChanged")
    /// The name's font for the style in use.
    static var nameFont: NSFont { isLarge ? Tokens.Font.spaceName() : .systemFont(ofSize: Tokens.Sidebar.rowText, weight: .semibold) }
    /// How tall the name's row is for the style in use.
    static var rowHeight: CGFloat { isLarge ? Tokens.Sidebar.spaceNameHeight : Tokens.Sidebar.rowHeight }
    let label = Label("", font: Tokens.Font.spaceName(), color: Tokens.Color.textPrimary)
    /// After the space's color changes: the name takes its new ink.
    func refreshInk() { stateDidChange(animated: false) }
    /// The space's name, set large and light, a little tight, in the space's own ink.
    var name = "" {
        didSet {
            guard name != oldValue else { return }
            // Set in the voice by `stateDidChange`.
            label.stringValue = name
            stateDidChange(animated: false)
            needsLayout = true
        }
    }
    private let chevron = NSImageView()
    private let iconView = NSImageView()
    /// The profile the space is on, quiet at the end of the line, while the spaces are on more than one. It gives way
    /// to the name: where the two don't both fit, it isn't shown. A click opens Settings › Profiles; under the
    /// pointer it takes the name's ink.
    private let profileLabel = Label("", font: Tokens.Font.sidebarLabel(), color: Tokens.Color.textTertiary)
    var profileName: String? {
        didSet {
            guard profileName != oldValue else { return }
            profileLabel.stringValue = profileName ?? ""
            stateDidChange(animated: false)
            needsLayout = true
        }
    }
    /// The space's icon, before its name. Nil: the name alone.
    var icon: String? {
        didSet {
            guard icon != oldValue else { return }
            iconView.image = icon.map { IconChoice.image($0, size: Self.iconSide - 2) }
            iconView.isHidden = icon == nil
            needsLayout = true
        }
    }
    var isCollapsed = false { didSet { stateDidChange(animated: false) } }
    /// Only spaces with bookmarks can fold.
    var canCollapse = false { didSet { stateDidChange(animated: false) } }
    /// Folds or opens the pinned tabs, for VoiceOver (a click on the chevron does too).
    var onToggleCollapsed: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        drawsMenu = true
        chevron.imageScaling = .scaleNone

        chevron.contentTintColor = Tokens.Color.textTertiary
        iconView.imageScaling = .scaleProportionallyUpOrDown
        iconView.imageAlignment = .alignCenter
        iconView.contentTintColor = Tokens.Color.textTertiary
        iconView.isHidden = true
        addSubview(iconView)
        addSubview(label)
        addSubview(chevron)
        profileLabel.lineBreakMode = .byTruncatingTail
        profileLabel.alignment = .right
        addSubview(profileLabel)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        let h = label.lineHeight
        // The name stands flush with the icons' edge, the way a heading does. Its first letter's own side bearing
        // sets its ink in from the box: pulled back so the ink, not the box, meets the icons' edge, at either size.
        // Low in its slot, near the pinned tabs it names, with the room above it.
        let pad = Tokens.Space.x1
        // Large, low in its slot; at row size, centered in its row like the rows below it.
        let y = !Self.isLarge ? label.centeredY(in: bounds.height) : isFlipped ? bounds.height - h - pad : pad
        let font = Self.nameFont
        let baseline = isFlipped ? y + (h + font.ascender + font.descender) / 2 : y + (h - font.ascender - font.descender) / 2
        let bearing = Self.inkBearing(of: name, font: font)
        var x = SidebarRowView.inset - Label.inset - bearing
        if icon != nil {
            // The space's icon leads the name at the name's own scale, as one mark, not a row icon beside a heading.
            // As tall as the name's capitals, its middle on the lowercase letters' middle, and fit to that square
            // whatever its drawing's shape; centered over the rows' icon column, so it lines up with the + below.
            let side = Self.isLarge ? ceil(font.capHeight) + 2 : Tokens.Sidebar.favicon
            let column = SidebarRowView.inset + Tokens.Sidebar.favicon / 2
            // Its bottom on the name's baseline and its top at the capitals', so it stands in the line like a letter.
            let capMiddle = isFlipped ? baseline - font.capHeight / 2 : baseline + font.capHeight / 2
            iconView.frame = NSRect(x: round(column - side / 2), y: round(capMiddle - side / 2), width: side, height: side)
            x = iconView.frame.maxX + Tokens.Space.x2 - Label.inset - bearing - (Self.isLarge ? 2 : 0)
        }
        label.frame = NSRect(x: x, y: y, width: min(label.textWidth, bounds.width - x - Tokens.Space.x6), height: h)
        // The chevron's ink centers on the capitals' middle, as `Label.centeredY` centers text (#578).
        let side = Tokens.Space.x4
        let span = label.capsSpan
        let capsMiddle = isFlipped ? y + (span.top + span.bottom) / 2 : y + h - (span.top + span.bottom) / 2
        let inkMiddle = Self.chevronInkOffset(chevronSymbol, side: side)
        let scale = window?.backingScaleFactor ?? 2
        let chevronY = isFlipped ? capsMiddle - side / 2 - inkMiddle : capsMiddle - side / 2 + inkMiddle
        chevron.frame = NSRect(x: label.frame.maxX + Tokens.Space.x2, y: (chevronY * scale).rounded() / scale, width: side, height: side)
        // The profile's name, at the line's end where Clear ends on the row below, standing on the name's baseline.
        // It has what the name and its chevron leave, and under a few letters' room it isn't there at all.
        let room = bounds.width - SidebarRowView.inset - (chevron.frame.maxX + Tokens.Space.x2)
        let width = min(ceil(profileLabel.textWidth), room)
        profileLabel.isHidden = profileName == nil || room < Self.profileRoom
        let small = profileLabel.font ?? Tokens.Font.sidebarLabel()
        let lh = profileLabel.lineHeight
        let labelY = isFlipped ? baseline - (lh + small.ascender + small.descender) / 2 : baseline - (lh - small.ascender - small.descender) / 2
        profileLabel.frame = NSRect(x: bounds.width - SidebarRowView.inset + Label.inset - width, y: round(labelY), width: width, height: lh)
        updateProfileArea()
        // Cut short, the whole name is under the pointer (#189).
        if let profileTipTag { removeToolTip(profileTipTag) }
        profileTipTag = nil
        profileTip = nil
        if let profileName, !profileLabel.isHidden, width < ceil(profileLabel.textWidth) {
            profileTip = profileName as NSString
            profileTipTag = addToolTip(profileLabel.frame, owner: profileTip!, userData: nil)
        }
    }
    /// How far in from its box the first letter's ink starts, so the name's ink, not its box, meets the icon column.
    static func inkBearing(of text: String, font: NSFont) -> CGFloat {
        guard let first = text.first else { return 0 }
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: String(first), attributes: [.font: font]))
        return max(0, CTLineGetBoundsWithOptions(line, .useGlyphPathBounds).minX)
    }
    /// How far the chevron's ink sits below its box's middle (top down), drawn `side` square by an image view as the
    /// chevron is: a symbol's ink isn't centered in its image. Measured once per image.
    static func chevronInkOffset(_ symbol: String, side: CGFloat) -> CGFloat {
        let image = Tokens.Symbol.image(symbol, size: Tokens.TypeSize.body)
        let key = "\(symbol)-\(Tokens.TypeSize.body)-\(side)"
        if let known = chevronOffsets[key] { return known }
        let scale: CGFloat = 4
        var offset: CGFloat = 0
        if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side * scale), pixelsHigh: Int(side * scale), bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
            rep.size = NSSize(width: side, height: side)
            // Drawn by an image view like the chevron's, so it lands where the chevron's does.
            let probe = NSImageView(frame: NSRect(x: 0, y: 0, width: side, height: side))
            probe.imageScaling = .scaleNone
            probe.contentTintColor = .black
            probe.image = image
            probe.cacheDisplay(in: probe.bounds, to: rep)
            var top = -1, bottom = -1
            for y in 0..<rep.pixelsHigh {
                var inked = false
                for x in 0..<rep.pixelsWide where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.3 { inked = true; break }
                if inked { if top < 0 { top = y }; bottom = y }
            }
            if top >= 0 { offset = (CGFloat(top) + CGFloat(bottom + 1)) / 2 / scale - side / 2 }
        }
        chevronOffsets[key] = offset
        return offset
    }
    private static var chevronOffsets: [String: CGFloat] = [:]
    private var chevronSymbol: String { isCollapsed ? "chevron.right" : "chevron.down" }
    /// The symbol the chevron was last laid out for.
    private var chevronShown: String?

    /// Whether a window point is on the profile's name, while it shows.
    func isOnProfile(_ windowPoint: NSPoint) -> Bool {
        profileName != nil && !profileLabel.isHidden && profileLabel.frame.insetBy(dx: 0, dy: -Tokens.Space.x1).contains(convert(windowPoint, from: nil))
    }
    private var profileArea: NSTrackingArea?
    private var isProfileHovered = false { didSet { if oldValue != isProfileHovered { stateDidChange(animated: false) } } }
    private func updateProfileArea() {
        if let profileArea { removeTrackingArea(profileArea) }
        profileArea = nil
        guard profileName != nil, !profileLabel.isHidden else { isProfileHovered = false; return }
        let area = NSTrackingArea(rect: profileLabel.frame.insetBy(dx: 0, dy: -Tokens.Space.x1), options: [.mouseEnteredAndExited, tracksHoverWhileInactive ? .activeAlways : .activeInActiveApp], owner: self)
        addTrackingArea(area)
        profileArea = area
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        updateProfileArea()
    }
    override func mouseEntered(with event: NSEvent) {
        if let profileArea, event.trackingArea === profileArea { isProfileHovered = true; return }
        super.mouseEntered(with: event)
    }
    override func mouseExited(with event: NSEvent) {
        if let profileArea, event.trackingArea === profileArea { isProfileHovered = false; return }
        super.mouseExited(with: event)
    }

    #if DEBUG
    var debugChevronFrame: NSRect { chevron.frame }
    var debugProfileFrame: NSRect? { profileLabel.isHidden ? nil : profileLabel.frame }
    #endif
    /// What the cut profile name's tooltip says; a tooltip doesn't keep its owner.
    private var profileTip: NSString?
    private var profileTipTag: NSView.ToolTipTag?

    /// The least room worth showing a profile's name in: a few letters before it's cut short.
    static let profileRoom: CGFloat = 28

    /// The icon before a space's name: about the name's x-height and a little more, so the two read as one.
    static var iconSide: CGFloat { Tokens.Sidebar.scaledEven(20) }

    override func stateDidChange(animated: Bool) {
        // The name in light type and the space's own ink, quietly fuller under the pointer; its icon a step back.
        let ink = Brand.Theme.for(self).ink
        let color = isHovered ? ink : ink.withAlphaComponent(0.86)
        // The label measures by its own font, so it follows the style in use.
        if label.font != Self.nameFont { label.font = Self.nameFont; needsLayout = true }
        label.attributedStringValue = Self.isLarge ? Tokens.Font.voiceText(label.stringValue, color: color)
            : NSAttributedString(string: label.stringValue, attributes: [.font: Self.nameFont, .foregroundColor: color])
        // A symbol takes the name's own ink; an emoji keeps its colors.
        iconView.contentTintColor = ink.withAlphaComponent(0.86)
        profileLabel.textColor = isProfileHovered ? ink : Brand.Theme.for(self).quietInk
        if chevronShown != chevronSymbol { chevronShown = chevronSymbol; needsLayout = true }
        chevron.image = Tokens.Symbol.image(chevronSymbol, size: Tokens.TypeSize.body)
        // The chevron shows on hover, and stays while folded so you know something is tucked away.
        chevron.isHidden = !canCollapse || !(isHovered || isCollapsed)
        setAccessibilityLabel(isCollapsed ? String(localized: "\(label.stringValue), pinned tabs hidden", comment: "Accessibility label of the space's name above its pinned tabs, while they're folded away.") : label.stringValue)
        setAccessibilityHelp(isCollapsed ? String(localized: "Show pinned tabs", comment: "Accessibility help of the space's name above its pinned tabs, while they're folded away.") : String(localized: "Hide pinned tabs", comment: "Accessibility help of the space's name above its pinned tabs."))
        setAccessibilityCustomActions(canCollapse ? [
            NSAccessibilityCustomAction(name: isCollapsed ? String(localized: "Show Pinned Tabs", comment: "VoiceOver action on the space's name: unfolds its pinned tabs.")
                                                        : String(localized: "Hide Pinned Tabs", comment: "VoiceOver action on the space's name: folds its pinned tabs away.")) { [weak self] in
                self?.onToggleCollapsed?()
                return true
            },
        ] : [])
    }
}

/// The "Tabs" label above today's tabs, with space above instead of a line. Clear sits at its end, as in Arc, shown only
/// on hover over the list when there are tabs to clear.
final class SeparatorRowView: NSView {
    private let label = Label(String(localized: "Tabs", comment: "The quiet label above today's tabs in the sidebar, below the pinned tabs."), font: Tokens.Font.sidebarLabel(), color: Tokens.Color.textTertiary)
    let clearButton = ClearTabsButton()
    /// The label and Clear in the space's quiet ink.
    func refreshInk() {
        label.textColor = Brand.Theme.for(self).quietInk
        clearButton.stateDidChange(animated: false)
    }
    var showsClear = false { didSet { if showsClear != oldValue { refreshClear() } } }
    var hasTabs = false { didSet { if hasTabs != oldValue { refreshClear() } } }
    /// Shown under the pointer, after a tap on the label's row, or while Tab has brought keyboard focus to it.
    private var clearShown: Bool { (showsClear || touchRevealed || clearButton.hasKeyboardFocus) && hasTabs && hasRoomForClear }
    /// When Clear last came into view. A click right as it appears was meant for whatever was under the pointer
    /// a moment before (New Tab, just below), so it counts only once Clear has been there a beat.
    private var clearShownAt = Date.distantPast
    var clearIsArmed: Bool { clearButton.hasKeyboardFocus || (clearShown && Date().timeIntervalSince(clearShownAt) > 0.35) }
    /// After a step, the next one waits a beat, so a double-click never runs two steps at once.
    func rearmClear() { clearShownAt = Date() }
    /// With Full Keyboard Access on, Clear stays in the Tab order while there are tabs to clear, see-through until
    /// focus reaches it; otherwise it's hidden whenever it isn't shown.
    private var clearInTabOrder: Bool { NSApp.isFullKeyboardAccessEnabled && hasTabs && hasRoomForClear }
    /// Hover or focus on Clear previews what it would close (true) or stops (false).
    var onPreview: ((Bool) -> Void)?
    var isPreviewingClear: Bool { clearButton.isHovered || clearButton.hasKeyboardFocus }
    private func previewChanged() { onPreview?(isPreviewingClear) }
    /// In the sidebar folded to icons (#737): a hairline between the pinned pages and the tabs, no label, and Clear
    /// only once it's widened.
    var iconOnly = false {
        didSet {
            guard iconOnly != oldValue else { return }
            showLabelOrLine()
            clearRoomChanged()
        }
    }
    /// Folded and widened (#1010): Clear stands at the hairline's end, as in the open sidebar.
    var isWidened = false { didSet { if isWidened != oldValue { clearRoomChanged() } } }
    /// Widened on the right the rows are mirrored, so their end is the left.
    var clearLeads = false { didSet { if clearLeads != oldValue { needsLayout = true } } }
    private var hasRoomForClear: Bool { !iconOnly || isWidened }
    private func clearRoomChanged() {
        if !hasRoomForClear {
            clearButton.alphaValue = 0
            clearButton.isHidden = true
        }
        // Placed with the rest of the widened column, not laid out here on its own first.
        refreshClear(glides: false)
    }
    /// Widened, Clear fills the gap between two rows and takes a click a little past it, so the list asks for it
    /// before the rows beside it.
    func clear(at point: NSPoint) -> NSView? {
        iconOnly && clearShown && clearButton.pressArea.contains(clearButton.convert(point, from: superview)) ? clearButton : nil
    }
    /// Settings › Sidebar › Tabs label: off, a hairline in the label's place.
    var showsLabel = TabListOptions.showsLabel {
        didSet {
            guard showsLabel != oldValue else { return }
            showLabelOrLine()
            needsLayout = true
        }
    }
    /// First in the column, right under the lights: its room without the hairline, with nothing above to part.
    var leadsColumn = false { didSet { if leadsColumn != oldValue { showLabelOrLine() } } }
    private func showLabelOrLine() {
        label.isHidden = iconOnly || !showsLabel
        line.isHidden = iconOnly ? leadsColumn : showsLabel
    }
    private let line = ColorView(color: Tokens.Color.separator)

    override init(frame: NSRect) {
        super.init(frame: frame)
        showLabelOrLine()
        addSubview(line)
        addSubview(label)
        clearButton.alphaValue = 0
        clearButton.isHidden = true
        clearButton.keyboardFocusChanged = { [weak self] _ in
            self?.refreshClear()
            self?.previewChanged()
        }
        clearButton.hoverChanged = { [weak self] _ in self?.previewChanged() }
        addSubview(clearButton)
        if TouchGestures.isAvailable { addTouchWatch() }
    }

    // MARK: Touch

    /// Shown by a tap as hovering the list shows it (`TouchReveal`).
    private(set) var touchRevealed = false { didSet { if touchRevealed != oldValue { refreshClear() } } }

    /// A tap on the row, once AppKit's click from it has gone through: Clear shows, as over the list.
    func touchTapped() {
        touchRevealed = true
        var area: NSView? = superview
        while let current = area, !(current is SidebarView) { area = current.superview }
        TouchReveal.reveal(self, keptWithin: area) { [weak self] in self?.touchRevealed = false }
    }

    private func addTouchWatch() {
        let watch = TouchWatch()
        watch.onTap = { [weak self] _ in self?.touchTapped() }
        addGestureRecognizer(watch)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    /// `glides`: the hairline makes room for it, or takes it back, in motion.
    private func refreshClear(glides: Bool = true) {
        let show = clearShown
        if show || clearInTabOrder { clearButton.isHidden = false }
        if show { clearShownAt = Date() }
        needsLayout = true
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = Tokens.Motion.selection
            context.timingFunction = Tokens.Motion.easeOut
            context.allowsImplicitAnimation = true
            clearButton.animator().alphaValue = show ? 1 : 0
            if glides { layoutSubtreeIfNeeded() }
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.clearShown, !self.clearInTabOrder else { return }
                self.clearButton.isHidden = true
            }
        })
    }

    override func layout() {
        super.layout()
        // The label sits low, nearer the tabs it names than the pinned tabs above, on the sidebar's left edge with
        // the icons and the space's name.
        let h = label.lineHeight
        let mid = bounds.height - Tokens.Space.x3
        // Center the caps on `mid`, Clear's capsule center.
        let capsY = mid - h / 2 - Label.capsBelowMiddle(of: label.font ?? Tokens.Font.sidebarLabel(), lineHeight: h)
        let scale = window?.backingScaleFactor ?? 2
        // Its ink, not its box, on the icon column, as the space's name is.
        let bearing = SpaceHeaderView.inkBearing(of: label.stringValue, font: label.font ?? Tokens.Font.sidebarLabel())
        label.frame = NSRect(x: SidebarRowView.inset - Label.inset - bearing, y: (capsY * scale).rounded() / scale, width: label.inkWidth + Label.inset * 2, height: h)
        let cw = clearButton.fittingWidth, ch: CGFloat = 20
        clearButton.frame = NSRect(x: bounds.width - cw, y: floor(mid - ch / 2), width: cw, height: ch)
        clearButton.layoutSubtreeIfNeeded()
        // Low, in the gap between two rows: a press a little past it is its own, down and up.
        let past = iconOnly ? Tokens.Sidebar.rowGap : 0
        clearButton.pressOutset = NSEdgeInsets(top: past, left: 0, bottom: past, right: 0)
        guard iconOnly else {
            // In the label's place, from the icon column to as far from the other edge; Clear stands at its end.
            let start = SidebarRowView.inset, end = clearShown ? clearButton.frame.minX : bounds.width - start
            line.frame = backingAlignedRect(NSRect(x: start, y: mid, width: max(0, end - start), height: Tokens.Metric.hairline), options: .alignAllEdgesNearest)
            return
        }
        // Half a section's gap under the tile above, which leaves the column's gap; `Space.x1` in from either side.
        let y = Tokens.Sidebar.sectionGap / 2 - Tokens.Sidebar.foldedGap
        var start = Tokens.Space.x1, end = bounds.width - Tokens.Space.x1
        let height = Tokens.Sidebar.foldedClear
        clearButton.frame = backingAlignedRect(NSRect(x: clearLeads ? 0 : bounds.width - cw, y: y + (Tokens.Metric.hairline - height) / 2, width: cw, height: height),
                                               options: .alignAllEdgesNearest)
        if clearShown {
            if clearLeads { start = clearButton.frame.maxX } else { end = clearButton.frame.minX }
        }
        line.frame = backingAlignedRect(NSRect(x: start, y: y, width: max(0, end - start), height: Tokens.Metric.hairline), options: .alignAllEdgesNearest)
    }
}

enum SiteTint {
    /// Keyed by the icon itself, held, so a new icon at a freed one's address never takes its color.
    private static var iconColors: [ObjectIdentifier: (icon: NSImage, color: NSColor?)] = [:]

    static func color(for tab: Tab) -> NSColor? {
        if let theme = tab.themeColor, let usable = usable(theme) { return usable }
        guard let icon = tab.favicon else { return nil }
        let key = ObjectIdentifier(icon)
        if let cached = iconColors[key], cached.icon === icon { return cached.color }
        let color = FaviconStore.shared.dominantColor(of: icon)
        if iconColors.count > 500 { iconColors.removeAll() }
        iconColors[key] = (icon, color)
        return color
    }

    /// Ignores pale, gray and near-black theme colors: they say nothing about the site,
    /// and a gray wash would read as a hover state.
    private static func usable(_ color: NSColor) -> NSColor? {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        if rgb.saturationComponent < 0.35 { return nil }
        if rgb.brightnessComponent < 0.3 { return nil }
        return rgb
    }

    /// 1 for recently used tabs, easing down to the floor for tabs left alone for days.
    static func freshness(lastActivated: Date, now: Date = Date()) -> CGFloat {
        let age = now.timeIntervalSince(lastActivated)
        guard age > Tokens.Fade.start else { return 1 }
        let t = min(1, (age - Tokens.Fade.start) / (Tokens.Fade.full - Tokens.Fade.start))
        let eased = 1 - pow(1 - t, 2)
        return 1 - CGFloat(eased) * (1 - Tokens.Opacity.fadedFloor)
    }
}

/// Where a dragged tab will land: a short accent line with round ends.
final class InsertionLineView: NSView {
    private let line = ColorView()

    /// Kept between drags, so each time it shows it takes the accent of its window's space.
    override var isHidden: Bool { didSet { if !isHidden { line.color = Brand.Theme.for(self).accent } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        line.wantsLayer = true
        line.layer?.cornerRadius = 1
        addSubview(line)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        line.frame = NSRect(x: SidebarRowView.inset, y: floor((bounds.height - 2) / 2), width: bounds.width - SidebarRowView.inset * 2, height: 2)
    }
}

/// Clear, on the line above the tabs: small, quiet text with a downward arrow (it clears what's below), in the same
/// quiet ink as "Tabs" until the pointer is on it, then in the rows' ink.
final class ClearTabsButton: InteractiveView {
    /// The tabs below get swept away, the way Arc says it: an arrow pointing down at them.
    private let arrow = NSImageView()
    private let label = Label(String(localized: "Clear", comment: "Button at the end of the Tabs label in the sidebar: closes tabs."), font: Tokens.Font.sidebarLabel(), color: Tokens.Color.textTertiary)
    private static let arrowSide: CGFloat = Tokens.Symbol.inline
    /// The capsule's room at each end: the arrow's own margin and the text's rounding make the two look the same.
    private static let pad: CGFloat = 6

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer?.cornerCurve = .continuous
        arrow.image = Tokens.Symbol.image("arrow.down", size: Tokens.Symbol.inline)
        arrow.imageScaling = .scaleNone
        [arrow, label].forEach { addSubview($0) }
        setAccessibilityRole(.button)
        step = Step(kind: .others, pages: 0)
        stateDidChange(animated: false)
    }

    /// What a click does now (also the tooltip): unused tabs, then all but the current one, then that too. On a favorite or
    /// pinned page, it's all of them. `pages` counts each page (a split's two included); `oneSplit` names a single split.
    struct Step: Equatable {
        enum Kind: Equatable { case unused, others, all, last }
        var kind: Kind
        var pages: Int
        var oneSplit = false
    }
    var step = Step(kind: .others, pages: 0) {
        didSet {
            toolTip = Self.tooltip(for: step)
            setAccessibilityLabel(toolTip)
        }
    }

    /// Clear's step for a list: `listed`, its tabs; `groups`, splits and tile groups by page; `current`, the current page,
    /// which may not be listed (favorite, pinned page).
    nonisolated static func step(kind: TabManager.ClearKind, closing: Set<UUID>, current: UUID?, listed: Set<UUID>, groups: [[UUID]]) -> Step {
        let yoursListed = current.map { id in listed.contains(id) || groups.contains { $0.contains(id) && !listed.isDisjoint(with: $0) } } ?? false
        let oneSplit = closing.count > 1 && groups.contains { Set($0) == closing }
        let shown: Step.Kind = switch kind {
        case .unused: .unused
        case .others: yoursListed ? .others : .all
        case .last: .last
        }
        return Step(kind: shown, pages: closing.count, oneSplit: oneSplit)
    }

    nonisolated static func tooltip(for step: Step) -> String {
        let n = step.pages
        if step.oneSplit {
            return switch step.kind {
            case .unused: String(localized: "Close the split view you haven’t used in a while", comment: "Tooltip of the sidebar's Clear button when what it closes is one split view you haven't looked at in a while.")
            case .others: String(localized: "Close the other split view", comment: "Tooltip of the sidebar's Clear button when the only other tabs are one split view.")
            case .all: String(localized: "Close the split view", comment: "Tooltip of the sidebar's Clear button while you're on a favorite or pinned page and the only tabs are one split view.")
            case .last: String(localized: "Close this split view, leaving the space empty", comment: "Tooltip of the sidebar's Clear button when the only tabs left are the split view you're on.")
            }
        }
        return switch step.kind {
        case .unused: String(localized: "Close \(n) tabs you haven’t used in a while", comment: "Tooltip of the sidebar's Clear button: closes the tabs you haven't looked at in a while, keeping the ones you're working with now.")
        case .others: String(localized: "Close the other \(n) tabs", comment: "Tooltip of the sidebar's Clear button: closes every tab but the one you're on.")
        case .all: String(localized: "Close all \(n) tabs", comment: "Tooltip of the sidebar's Clear button while you're on a favorite or pinned page, so none of the tabs is yours: closes every tab.")
        case .last: String(localized: "Close the last \(n) tabs, leaving the space empty", comment: "Tooltip of the sidebar's Clear button when the only tabs left are the one you're on (and the pages beside it in a split).")
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    var fittingWidth: CGFloat { ceil(Self.pad + Self.arrowSide + 3 + label.inkWidth + Self.pad) }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        needsLayout = true
    }

    override func layout() {
        super.layout()
        // A capsule, so its hover fill reads as one small button on the line.
        layer?.cornerRadius = Tokens.Metric.buttonRadius(height: bounds.height)
        arrow.frame = NSRect(x: Self.pad, y: (bounds.height - Self.arrowSide) / 2, width: Self.arrowSide, height: Self.arrowSide)
        let h = label.lineHeight
        label.frame = NSRect(x: arrow.frame.maxX + 3 - Label.inset, y: label.centeredY(in: bounds.height), width: label.inkWidth + Label.inset * 2, height: h)
    }

    override func stateDidChange(animated: Bool) {
        let active = isHovered || isPressed
        let theme = Brand.Theme.for(self)
        label.textColor = active ? theme.rowInk : theme.quietInk
        arrow.contentTintColor = label.textColor
        let fill: NSColor? = isPressed ? Tokens.Chrome.pressed : isHovered ? Tokens.Chrome.hover : nil
        layer?.set(backgroundColor: fill.map { cgColor($0) }, animated: false)
    }
}
