import AppKit

#if DEBUG
/// Debug-only timings for the live command bar baseline. Off unless ZIGZAG_COMMAND_BAR_TIMING=1.
enum CommandBarTiming {
    static let isOn = ProcessInfo.processInfo.environment["ZIGZAG_COMMAND_BAR_TIMING"] == "1"
    static func now() -> UInt64 { DispatchTime.now().uptimeNanoseconds }
    static func log(_ phase: String, typed: String, source: String, start: UInt64, rows: Int) {
        guard isOn else { return }
        let ms = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        let text = typed.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        debugLog("cbtime phase=\(phase) source=\(source) typed=\"\(text)\" ms=\(String(format: "%.3f", ms)) rows=\(rows)")
    }
}
#endif

/// One result row: an icon, the title, quiet detail after it, and on the chosen row what Return does, with its key.
/// An open tab among other results says it chosen or not (`namesAction`), so it's told apart from a page to open.
/// The chosen row is a soft wash of the space's accent, so you always see where Return goes.
final class CommandRowView: InteractiveView {
    private let icon = FaviconView()
    private let symbolView = NSImageView()
    private let title = Label("", font: Tokens.Font.row(), color: Tokens.Color.textPrimary)
    private let detail = Label("", font: Tokens.Font.body(), color: Tokens.Color.textSecondary)
    /// The sidebar's row size, for suggestions under the sidebar's address.
    var isCompact = false {
        didSet {
            guard oldValue != isCompact else { return }
            title.font = isCompact ? Tokens.Font.sidebarRow() : Tokens.Font.row()
            detail.font = isCompact ? Tokens.Font.small() : Tokens.Font.body()
            styleTitle(ink: title.textColor ?? Tokens.Color.textPrimary)
            needsLayout = true
        }
    }
    var inNarrowPane = false {
        didSet { if inNarrowPane != oldValue { needsLayout = true } }
    }
    private let action = Label("", font: Tokens.Font.small(), color: Tokens.Color.textSecondary)
    private let returnKey = KeyCap(symbol: "return")
    private var namesAction = false
    private var titleRuns: [OmniboxText.Run] = []

    private var themeToken: SignalToken?
    var onPointerMoved: (() -> Void)?
    private var moveTracking: NSTrackingArea?

    override init(frame: NSRect) {
        super.init(frame: frame)
        // Its colors are the space's: worked out again once it's in a window, and when the space's look changes.
        themeToken = Brand.themeChanged.observe { [weak self] in self?.stateDidChange(animated: false) }
        layer?.cornerRadius = Tokens.Radius.row
        layer?.cornerCurve = .continuous
        symbolView.imageScaling = .scaleNone
        symbolView.contentTintColor = Tokens.Color.icon
        [icon, symbolView, title, detail, action, returnKey].forEach { addSubview($0) }
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) { fatalError() }

    func configure(_ result: CommandResult, namesAction: Bool = false, inSplit: Bool = false) {
        self.namesAction = namesAction
        titleRuns = result.titleRuns
        title.stringValue = result.title
        styleTitle(ink: title.textColor ?? Tokens.Color.textPrimary)
        detail.stringValue = result.detail
        action.stringValue = result.actionLabel(inSplit: inSplit)
        if let image = result.icon {
            icon.image = image
            icon.isHidden = false
            symbolView.isHidden = true
        } else {
            icon.isHidden = true
            symbolView.isHidden = false
            symbolView.image = Tokens.Symbol.image(result.symbol ?? "globe", size: Tokens.Symbol.row)
        }
        setAccessibilityRole(result.isActionable ? .button : .staticText)
        setAccessibilityLabel(result.detail.isEmpty ? result.title
                              : String(localized: "\(result.title), \(result.detail)", comment: "VoiceOver name of a command bar result: its title, then what's under it."))
        needsLayout = true
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stateDidChange(animated: false)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let moveTracking { removeTrackingArea(moveTracking) }
        // The edge panel's bar answers the pointer with another app in front.
        let active: NSTrackingArea.Options = tracksHoverWhileInactive ? .activeAlways : .activeInActiveApp
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, active, .inVisibleRect], owner: self)
        addTrackingArea(area)
        moveTracking = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onPointerMoved?()
    }

    /// Where a row's title starts, from the row's edge: the field's text lines up with it.
    static let titleX = CardRow.inset * 2 + Tokens.Metric.favicon

    override func layout() {
        super.layout()
        let inset = CardRow.inset
        let side = Tokens.Metric.favicon
        icon.frame = NSRect(x: inset, y: (bounds.height - side) / 2, width: side, height: side)
        symbolView.frame = icon.frame
        let hasAction = !action.stringValue.isEmpty
        action.isHidden = !(hasAction && (isSelected || namesAction))
        returnKey.isHidden = inNarrowPane || !(hasAction && isSelected)
        // Keep the destination visible as the selection moves.
        if inNarrowPane && !detail.stringValue.isEmpty { action.isHidden = true }
        detail.isHidden = inNarrowPane && !action.isHidden
        if inNarrowPane {
            let x = Self.titleX - Label.inset
            let width = max(0, bounds.width - inset - x)
            let subtitle = action.isHidden ? detail : action
            let height = title.lineHeight + (subtitle.stringValue.isEmpty ? 0 : subtitle.lineHeight)
            title.frame = NSRect(x: x, y: floor((bounds.height - height) / 2), width: width, height: title.lineHeight)
            subtitle.frame = NSRect(x: x, y: title.frame.maxY, width: width, height: subtitle.lineHeight)
            return
        }
        var right = bounds.width - inset
        // Every row with an action reserves its width, so titles don't shrink as the selection moves.
        if hasAction {
            let kw = returnKey.width, kh = Tokens.Metric.keyCapHeight
            returnKey.frame = NSRect(x: right - kw, y: round((bounds.height - kh) / 2), width: kw, height: kh)
            let w = action.textWidth
            action.frame = NSRect(x: returnKey.frame.minX - Tokens.Space.x2 - w, y: action.centeredY(in: bounds.height), width: w, height: action.lineHeight)
            right = action.frame.minX - Tokens.Space.x4
        }
        let x = Self.titleX - Label.inset
        let available = right - x
        // A long title takes the room a short detail leaves, and the larger share beside a long one.
        let titleRoom = detail.stringValue.isEmpty ? available : max(available * 0.62, available - Tokens.Space.x2 - detail.textWidth)
        let titleWidth = min(title.textWidth, titleRoom)
        title.frame = NSRect(x: x, y: title.centeredY(in: bounds.height), width: max(0, titleWidth), height: title.lineHeight)
        // On the title's baseline, though a size smaller.
        let lift = (title.font?.ascender ?? 0) - (detail.font?.ascender ?? 0)
        let detailX = title.frame.maxX + Tokens.Space.x2
        detail.frame = NSRect(x: detailX, y: title.frame.minY + round(lift), width: max(0, right - detailX), height: detail.lineHeight)
    }

    override func stateDidChange(animated: Bool) {
        // The chosen row takes the shared selection wash, as Settings' sections do.
        let theme = Brand.Theme.for(self)
        let alpha = isPressed ? Tokens.Color.selectionPressedAlpha : Tokens.Color.selectionAlpha
        let fill: NSColor? = isSelected ? theme.accent.withAlphaComponent(alpha) : nil
        layer?.set(backgroundColor: fill.map { cgColor($0) }, animated: false)
        styleTitle(ink: isSelected ? theme.rowInk : Tokens.Color.textPrimary)
        action.textColor = isSelected ? Tokens.Color.textSecondary : Tokens.Color.textTertiary
        needsLayout = true
    }

    /// An extension's marks on its suggestion's text: a match a weight heavier, an address and dim text quieter.
    private func styleTitle(ink: NSColor) {
        title.textColor = ink
        guard !titleRuns.isEmpty, let font = title.font else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        // Kerned, so the label measures it as drawn, heavier stretches included.
        let styled = NSMutableAttributedString(string: title.stringValue, attributes: [.font: font, .foregroundColor: ink, .kern: 0, .paragraphStyle: paragraph])
        for run in titleRuns {
            let range = NSIntersectionRange(run.range, NSRange(location: 0, length: styled.length))
            guard range.length > 0 else { continue }
            if run.styles.contains(.match) { styled.addAttribute(.font, value: NSFont.systemFont(ofSize: font.pointSize, weight: .semibold), range: range) }
            if run.styles.contains(.url) { styled.addAttribute(.foregroundColor, value: Tokens.Color.textSecondary, range: range) }
            if run.styles.contains(.dim) { styled.addAttribute(.foregroundColor, value: Tokens.Color.textTertiary, range: range) }
        }
        title.attributedStringValue = styled
    }
}

/// Where the command bar opens: a browser window, Zigzag Mini, or Zigzag Mini's quick open. The bar looks and types
/// the same in each; the host says where it sits, what it ranks and what Return opens.
protocol CommandBarHost: AnyObject {
    var window: NSWindow? { get }
    /// Holds the bar and the layer that catches clicks around it, over the whole host.
    var commandBarOverlay: NSView { get }
    /// The page the bar centers over, in the overlay's coordinates.
    var commandBarPageFrame: NSRect { get }
    /// The address the bar opens over while editing it, or nil to center it over the page. `asked` is the one the
    /// caller named (a split pane's).
    func commandBarAnchor(asked: NSView?) -> NSView?
    /// Over an anchor in the middle of the window (Zigzag Mini's title), the bar widens evenly both ways.
    var commandBarCentersOnAnchor: Bool { get }
    /// Over a small field in a slim strip (Zigzag Mini's), the bar opens at that field's own size, inside the strip,
    /// rather than at the sidebar address's height, which would hang below the strip and cover what sits beside it.
    var commandBarFitsAnchor: Bool { get }
    /// The light or dark of what the fitted field sits in (the strip), when it isn't the window's.
    var commandBarAppearance: NSAppearance? { get }
    /// The browser window's tabs, for open tabs among the results and for completing what you type; nil if there's none.
    var commandBarTabs: TabManager? { get }
    /// The browser window whose tabs, spaces and pages the bar opens in, when the host isn't one itself (the edge
    /// panel's bar, #560): a chosen page goes into that window's tabs, in the space the panel shows.
    var commandBarBrowser: BrowserWindowController? { get }
    /// Browser windows: the bar can be dragged and keeps its place.
    var commandBarIsMovable: Bool { get }
    /// The profile whose history, favorites and open pages the bar suggests: the one of the space it's used in.
    var commandBarProfile: Profile { get }
    /// The page ⌘L edits.
    var commandBarTab: Tab? { get }
    /// The space whose accent the bar takes; nil in a private window.
    var commandBarSpace: SpaceInfo? { get }
    var commandBarIsPrivate: Bool { get }
    /// The empty page's search field is where the bar opens: the bar takes its place at once, and leaves it at once.
    var commandBarStandsOnField: Bool { get }
    /// New Split View's bar is open beside `tab`, or (nil) it isn't: the empty pane comes and goes with it (#1055).
    func commandBarSplits(beside tab: Tab?)
    /// The empty pane, in the overlay's coordinates; nil with none open.
    var commandBarPane: NSRect? { get }
    /// Where a click beside the bar closes it, for a bar over the page.
    var commandBarClickArea: NSRect { get }
    /// Puts away whatever else floats here before the bar opens.
    func commandBarWillShow()
    /// Typing goes back to the page.
    func commandBarRestoreFocus()
    /// Opens a chosen result itself; false leaves it to the bar, which opens it in the browser window's tabs.
    func commandBarOpen(_ kind: CommandResult.Kind, modifiers: NSEvent.ModifierFlags, editing: Bool) -> Bool
    /// The bar is gone from the screen, its exit finished.
    func commandBarDidHide()
}

extension CommandBarHost {
    var commandBarCentersOnAnchor: Bool { false }
    var commandBarFitsAnchor: Bool { false }
    var commandBarAppearance: NSAppearance? { nil }
    var commandBarIsMovable: Bool { false }
    var commandBarStandsOnField: Bool { false }
    func commandBarSplits(beside tab: Tab?) {}
    var commandBarPane: NSRect? { nil }
    var commandBarClickArea: NSRect { commandBarPageFrame }
    var commandBarBrowser: BrowserWindowController? { self as? BrowserWindowController }
    func commandBarOpen(_ kind: CommandResult.Kind, modifiers: NSEvent.ModifierFlags, editing: Bool) -> Bool { false }
    func commandBarDidHide() {}
}

/// The floating command bar: one field for addresses, searches, tabs, bookmarks and history.
final class CommandBarController: NSObject, NSTextFieldDelegate {
    /// `split`: New Split View, the new tab bar whose page opens beside the current one (#931).
    enum Mode { case newTab, editCurrent, history, split }

    private weak var host: CommandBarHost?
    /// The browser window it's in, for what only a browser window does (its commands, its other panels).
    private var controller: BrowserWindowController? { host?.commandBarBrowser }
    /// Catches clicks outside the bar; it doesn't dim the page.
    private let scrim = ScrimView(dims: false)
    private let panel = FloatingPanelView()
    /// The bar itself, for pointing at it (the Getting started guide).
    var panelView: NSView { panel }
    /// On a window of its own over the desktop (Zigzag Mini's quick open).
    var showsDesktop: Bool {
        get { panel.showsDesktop }
        set { panel.showsDesktop = newValue }
    }
    private let field = PlainTextField(font: Tokens.Font.title(.regular), placeholder: CommandBarController.addressPrompt)
    /// A press on it drags the bar.
    private let fieldIcon = PassiveImageView()
    private let divider = ColorView(color: Tokens.Color.separator)
    private var rows: [CommandRowView] = []
    private var results: [CommandResult] = []
    private var selectedIndex = 0
    private(set) var mode: Mode = .newTab
    /// The page New Split View opens beside, taken when its bar opens.
    private weak var splitTab: Tab?
    /// The tab whose address ⌘L edits, taken when its bar opens; nil in a window with no page.
    private var editedTab: UUID?
    private var suggestions: [String] = []
    private let fetcher = SuggestionFetcher()
    /// History's pages and sites for what's typed, read off the main thread; they join the list as they arrive.
    private let history = HistoryLookup(store: Profiles.shared.default.history)
    /// What was typed when the inline completion was last asked of History, while the answer is still coming.
    private var completionAsked: String?
    /// A Return pressed before History said what the text completes to, until it does or `returnWait` is up.
    private var heldReturn: (modifiers: NSEvent.ModifierFlags, limit: DispatchWorkItem)?
    /// The longest a Return waits; tests give History longer.
    static var returnWait: TimeInterval = 0.15
    /// The links just pasted as a list, and the field's text they made: any change to it and they're only text.
    private var linkList: (text: String, links: [LinkList.Link])?
    /// What a paste is putting in the field, line breaks and all, until the field says it changed.
    private var pasted: String?
    /// The field's text while it holds words pasted from several lines, edited or not: a search, not an address with spaces.
    private var pastedLines: String?
    /// Whether a list of links can open from here: where a browser window's tabs open one by one, not in a split's, a
    /// Mini's, History's or a site's own search.
    private var takesLinkLists: Bool { controller != nil && !isScoped && (mode == .newTab || mode == .editCurrent) }
    /// Text the user actually typed; the field may also hold an inline completion after it.
    private var typed = ""
    /// The site what you typed completes to. The rest of its address sits selected after what you typed, unless
    /// you've typed it all; either way it's the first row and where Return goes.
    private var completion: InlineCompletion.Match?
    /// The completion just removed for a letter replacing its selected suffix, so the letter can keep it showing.
    private var replacedCompletion: (typed: String, match: InlineCompletion.Match)?
    private var completionURL: URL? { completion?.url }
    /// A search suggestion the arrows put in the field, and the field as it was before, to give back.
    private var fill: (text: String, before: String, selection: NSRange)?
    /// Takes the completion back before a letter replaces it, so the completion never enters Undo.
    private var typingMonitor: Any?
    /// The key event of the last delete command, so the change it makes is known to take away, not type.
    private weak var deleteEvent: NSEvent?
    private(set) var isVisible = false
    /// Opened for an empty window's first page.
    private(set) var isForEmptyWindow = false
    /// Where the pointer was as the bar opened and as the rows were last placed: until it moves, no row under it is picked.
    private var pointerAtOpen: NSPoint?
    private var pointerAtRest: NSPoint?
    /// The row that came under the resting pointer, picked once the pointer moves on it.
    private weak var rowAtRest: CommandRowView?
    /// Searching one site: its chip sits in front of the field, and Return searches there.
    private var scope: SiteSearch?
    private var shrinkWork: DispatchWorkItem?
    /// `rowsThatFit` when the list was last shown.
    private var shownFit = 0
    /// What you'd typed before Tab took you into a site, so Esc can give it back.
    private var typedBeforeScope = ""
    /// The site's own color, a capsule in front of the field.
    private let chip = ColorView(color: .clear)
    /// The hairline between the site's name and what you type.
    private let chipRule = ColorView(color: Tokens.Color.separator)
    private let chipLabel = Label("", font: Tokens.Font.body(.medium), color: Tokens.Color.textPrimary)
    /// "Search YouTube  Tab", at the right of the field, when what you've typed names a site.
    private let hint = Label("", font: Tokens.Font.body(), color: Tokens.Color.textTertiary)
    private let hintKey = KeyCap("Tab")
    private var hinted: SiteSearch?
    /// The hint is for the inline completion, not what you typed: Tab takes the completion first (#790).
    private var hintsCompletion = false
    /// For the guide: searching inside a site, or about to be (its name typed, Tab not yet pressed).
    var isSearchingSite: Bool { scope != nil }
    var isOfferingSiteSearch: Bool { hinted != nil }
    /// An extension's keyword mode: its name sits in front of the field, and what you type goes to the extension.
    private var keyword: OmniboxKeyword?
    private var omniboxInput: OmniboxInput?
    private var omniboxWork: DispatchWorkItem?
    /// The keyword what's typed is, so Tab enters it.
    private var hintedKeyword: OmniboxKeyword?
    /// A site's or an extension's name in front of the field.
    private var isScoped: Bool { scope != nil || keyword != nil }

    init(host: CommandBarHost) {
        self.host = host
        super.init()
        field.delegate = self
        Self.styleField(field, icon: fieldIcon)
        // Paste and Go: what's on the clipboard, opened or searched in one step, as in Safari and Chrome.
        field.pasteMenuItems = { [weak self] in self?.pasteItems(for: NSPasteboard.general.string(forType: .string)) ?? [] }
        field.onPaste = { [weak self] in self?.pasted = $0 }
        fieldIcon.contentTintColor = Tokens.Color.textTertiary
        panel.addSubview(fieldIcon)
        panel.addSubview(field)
        panel.addSubview(divider)
        // ⌘Z undoes what you typed: the completion after it is never part of that, so it goes first.
        NotificationCenter.default.addObserver(self, selector: #selector(undoWillChange), name: .NSUndoManagerWillUndoChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(undoWillChange), name: .NSUndoManagerWillRedoChange, object: nil)
        chip.wantsLayer = true
        chip.layer?.cornerCurve = .continuous
        chip.addSubview(chipLabel)
        chip.isHidden = true
        hint.alignment = .right
        hint.isHidden = true
        hintKey.isHidden = true
        [chip, chipRule, hint, hintKey].forEach { panel.addSubview($0) }
        panel.onLayout = { [weak self] in self?.layoutPanel() }
        panel.onBarePress = { [weak self] event in self?.barePress(event) }
        scrim.onClick = { [weak self] in self?.dismiss() }
        history.onPages = { [weak self] in self?.mergeArrived(source: "history") }
        history.onSites = { [weak self] in
            self?.completionArrived()
            self?.releaseReturn()
        }
    }

    /// What the field's menu offers after Paste for the copied `text`.
    func pasteItems(for text: String?) -> [NSMenuItem] {
        guard let text = text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty else { return [] }
        if takesLinkLists, let links = LinkList.links(in: text) {
            return [SidebarMenus.Item(String(localized: "Paste and Open \(links.count) Links", comment: "Item in the command bar field's right-click menu, in place of Paste and Go, when several links are copied, one a line: opens each in a tab. Always two or more.")) { [weak self] in
                self?.activate(CommandResult(kind: .links(links), title: "", detail: ""), modifiers: [])
            }]
        }
        guard !text.contains("\n") else { return [] }
        let destination = CommandRanker.destination(from: text)
        let title = destination != nil ? String(localized: "Paste and Go", comment: "Item in the command bar field's right-click menu: opens the copied address.")
                            : String(localized: "Paste and Search", comment: "Item in the command bar field's right-click menu: searches for the copied text.")
        return [SidebarMenus.Item(title) { [weak self] in
            guard let self else { return }
            let search = scope?.url(for: text).map(CommandResult.Kind.searchOn) ?? .search(text)
            // Straight to the page or the search, never a suggestion listed for what was typed before.
            activate(CommandResult(kind: destination.map { .open($0.url, httpFallback: $0.httpFallback) } ?? search,
                                   title: "", detail: ""), modifiers: [])
        }]
    }

    // MARK: Showing

    /// The bar is glass, whatever the space: what's under it shows through. It belongs to the space by its accent,
    /// in the cursor, the selected text and the chosen row.
    private func applySpaceTheme() {
        guard let host else { return }
        let accent = Brand.Theme.of(host.commandBarIsPrivate ? nil : host.commandBarSpace).accent
        if let editor = field.currentEditor() as? NSTextView {
            editor.insertionPointColor = accent
            editor.selectedTextAttributes = [.backgroundColor: accent.withAlphaComponent(Tokens.Color.textSelectionAlpha)]
        }
        rows.forEach { $0.stateDidChange(animated: false) }
    }


    /// Where the bar opens while editing an address: the sidebar's address, or a split pane's (`show(anchor:)`).
    private weak var anchor: NSView?
    /// The address the bar is open over while editing it, if any.
    var editingAnchor: NSView? { isVisible ? anchor : nil }

    /// `anchor`: open over this address instead of the sidebar's (a split pane's), whether or not the sidebar shows.
    func show(mode: Mode, anchor: NSView? = nil) {
        guard let host else { return }
        // A different place to open from is a fresh bar: it moves there.
        if isVisible, anchor !== self.anchor { dismiss(restoringFocus: false) }
        self.anchor = mode == .editCurrent ? anchor : nil
        // New Tab chosen again: what's in its bar stays.
        let keeps = isVisible && mode == .newTab && self.mode == .newTab && (!typed.isEmpty || isScoped)
        // A fresh bar, or a different one (⌘L over ⌘T): no leftover site scope, and no hint from the last thing typed.
        if !isVisible || mode != self.mode {
            typed = ""
            field.stringValue = ""
            setScope(nil, animated: false)
        }
        if !isVisible || mode != self.mode { isForEmptyWindow = mode == .newTab && host.commandBarTab == nil }
        if mode != .split { splitTab = nil } else if mode != self.mode || !isVisible { splitTab = host.commandBarTab }
        editedTab = mode == .editCurrent ? host.commandBarTab?.id : nil
        let turnsSplit = isVisible && (mode == .split) != (self.mode == .split)
        self.mode = mode
        fetcher.isPrivate = host.commandBarIsPrivate
        fetcher.profile = host.commandBarProfile.id
        if keeps {
            if field.currentEditor() == nil { host.window?.makeFirstResponder(field) }
            applySpaceTheme()
            return
        }
        let opening = !isVisible
        if opening { standsOnField = host.commandBarStandsOnField && !isAnchored }
        if opening { host.commandBarWillShow() }
        host.commandBarSplits(beside: splitTab)
        if turnsSplit {
            position = movesOnce ? .standard : CommandBarPlacement.load()
            scrim.frame = clickArea
        }
        if !isVisible {
            isVisible = true
            let sources = CommandBarSources.current
            if sources.favorites || sources.pinnedTabs {
                _ = CommandBarSearchIndexStore.shared.prepare(profileID: host.commandBarProfile.id)
            }
            // The history of the profile the bar is used in. It may have changed since the bar was last open: nothing
            // found then is reused.
            history.use(host.commandBarProfile.history)
            history.reset()
            completionAsked = nil
            // Another window may have moved it.
            position = movesOnce ? .standard : CommandBarPlacement.load()
            // The host may have made room for the bar: the edge panel widens beside its card (#560).
            scrim.frame = clickArea
            host.commandBarOverlay.addSubview(scrim)
            host.commandBarOverlay.addSubview(panel)
            scrim.show()
            typingMonitor = EventMonitors.add(matching: .keyDown) { [weak self] event in
                self?.letterWillReplaceCompletion(event)
                return event
            }
        }
        applySpaceTheme()
        // From the address: the sidebar's own size, so the text doesn't change as you click in; the centered bar for
        // a new tab is large. Regular weight both ways: what you type reads as text, not a heading.
        // Light type, the space name's voice: the sidebar's size over the address, large and airy for a new tab.
        // In a slim strip's field, the strip's own address size, so it fits the field's height.
        let fits = fitsAnchor
        let font = Tokens.Font.voice(fits ? Tokens.Pane.addressText : isAnchored ? Tokens.Font.sidebarRow().pointSize : Self.barFont.pointSize)
        field.font = font
        panel.appearance = fits ? host.commandBarAppearance ?? anchorView?.effectiveAppearance : nil
        let placeholder = mode == .history ? String(localized: "Search history", comment: "Placeholder of the command bar's field while it searches history.") : Self.addressPrompt
        field.placeholderAttributedString = Self.placeholder(placeholder, font: font, color: Tokens.Color.textTertiary)
        if mode == .editCurrent, let url = host.commandBarTab?.shownURL {
            field.stringValue = url.absoluteString
        } else if mode == .newTab, let unsent, Date().timeIntervalSince(unsent.at) < Self.unsentMemory {
            // Closed by a stray click or Esc a moment ago: what you'd typed is still here, selected, so typing replaces it.
            field.stringValue = unsent.text
        } else {
            field.stringValue = ""
        }
        unsent = nil
        fill = nil
        dropReturn()
        typed = field.stringValue
        // A site search hint from the last time the bar was open never carries over.
        refreshHint()
        completion = nil
        replacedCompletion = nil
        suggestions = []
        refreshResults(animated: false, source: "show")
        pointerAtOpen = pointerAtRest
        // The rows are the last time's, and the one the pointer was on can still be lit.
        rowAtRest = nil
        panel.frame = panelFrame()
        // Arrives once; asked again while open (⌘T twice), it simply stays. From a key (⌘T, ⌘L, the thing you do
        // most) it's simply there; clicked open, it grows out of the page's top, or fades in place over the address
        // it stands in for.
        if opening { panel.present(arrival: Tokens.Motion.isFromKey || standsOnField ? .instant : isAnchored ? .fade : .pop) }
        host.window?.makeFirstResponder(field)
        applySpaceTheme()
        field.currentEditor()?.selectAll(nil)
    }

    /// What was typed into the new tab bar when it closed without opening anything, for a few seconds.
    private var unsent: (text: String, at: Date)?
    private static let unsentMemory: TimeInterval = 10

    func dismiss(restoringFocus: Bool = true) {
        guard isVisible, let host else { return }
        isVisible = false
        dropReturn()
        splitTab = nil
        host.commandBarSplits(beside: nil)
        // Kept only for the new tab bar; opening something clears it (`activate`). In a keyword, with the keyword.
        unsent = mode == .newTab && !typed.isEmpty ? (keyword.map { "\($0.keyword) \(typed)" } ?? typed, Date()) : nil
        endKeyword()
        if let typingMonitor { EventMonitors.remove(typingMonitor) }
        typingMonitor = nil
        // Closed mid-press, a row may never hear the release.
        rows.forEach { $0.isPressed = false }
        fetcher.cancel()
        scrim.hide()
        dragStart = nil
        guides.show(x: nil, y: nil)
        coverAddress()
        // Esc or Return: gone at once, as it came.
        panel.dismiss(instantly: isAnchored || standsOnField || Tokens.Motion.isFromKey) { [weak self, weak host] in
            // Shown again while it was leaving: it's still here.
            guard self?.isVisible == false else { return }
            host?.commandBarDidHide()
        }
        if restoringFocus { host.commandBarRestoreFocus() }
    }

    /// A page came to the front another way (from Zigzag Mini, dragged in, another tab chosen), or a space with none:
    /// the empty window's bar closes for a page, and one editing an address closes for anything but its own tab, or
    /// Return would open that address here.
    func pageArrived() {
        let tab = host?.commandBarTab
        guard isVisible, (isForEmptyWindow && tab != nil) || (mode == .editCurrent && tab?.id != editedTab) else { return }
        dismiss(restoringFocus: false)
    }

    func reposition() {
        guard isVisible, host != nil else { return }
        scrim.frame = clickArea
        // The window got shorter than the list: drop the rows that no longer fit.
        if results.count > rowsThatFit { refreshResults(animated: false, source: "reposition") }
        panel.frame = panelFrame()
    }

    // MARK: Layout

    private var clickArea: NSRect {
        guard let host else { return .zero }
        return isAnchored ? host.commandBarOverlay.bounds : host.commandBarClickArea
    }

    private var listHeight: CGFloat {
        guard !results.isEmpty else { return 0 }
        return CGFloat(results.count) * rowHeight + Self.listInset * 2
    }

    /// Editing the address you're on opens right where it is: over the address field in the sidebar, reaching
    /// into the page, like a dropdown. New tabs and history keep the bar centered over the page.
    private var isAnchored: Bool {
        guard let host, mode == .editCurrent else { return false }
        return host.commandBarAnchor(asked: anchor.flatMap { $0.window != nil ? $0 : nil }) != nil
    }

    private var anchorView: NSView? { host?.commandBarAnchor(asked: anchor.flatMap { $0.window != nil ? $0 : nil }) }

    /// The address out of sight behind the bar.
    private weak var coveredAddress: NSView?

    /// With suggestions the bar's corners are rounder than the address's it stands on, which would show outside them.
    private func coverAddress() {
        let address = isVisible && isAnchored && !results.isEmpty ? anchorView : nil
        guard address !== coveredAddress else { return }
        Tokens.Motion.withoutAnimation {
            coveredAddress?.alphaValue = 1
            address?.alphaValue = 0
        }
        coveredAddress = address
    }

    /// The split pane's strip whose address the bar opens over.
    private var paneStrip: PaneHeaderView? { anchorView?.superview as? PaneHeaderView }

    /// Opened over a slim strip's field (Zigzag Mini's, a split pane's): at that field's size, in the strip's light or dark.
    private var fitsAnchor: Bool {
        guard isAnchored, let host else { return false }
        return host.commandBarFitsAnchor || paneStrip != nil
    }

    /// The address the bar opens over, in the overlay's coordinates.
    private func anchorFrame(in host: CommandBarHost) -> NSRect {
        guard let view = host.commandBarAnchor(asked: anchor.flatMap { $0.window != nil ? $0 : nil }) else { return .zero }
        return view.convert(view.bounds, to: host.commandBarOverlay)
    }

    private func panelFrame() -> NSRect {
        guard let host else { return .zero }
        if isAnchored {
            let address = anchorFrame(in: host)
            // From the address's own corner, wide enough for the whole address at once, reaching over the page;
            // suggestions continue below in the same panel. Never past the window's right edge: a pane's address
            // on the right opens toward the left.
            // The address field itself, opened in place: its own height and corners, as wide as it is unless the
            // address needs more room (then only as wide as the address), suggestions below once you type.
            let bounds = host.commandBarOverlay.bounds
            let font = field.font ?? Tokens.Font.sidebarRow()
            let textWidth = ceil((field.stringValue as NSString).size(withAttributes: [.font: font]).width)
            // The same 12pt on both sides of the text as the resting field, and a hair for the caret.
            let needed = textWidth + Tokens.Space.x3 * 2 - 1
            let wanted = results.isEmpty ? needed : max(needed, Tokens.Metric.commandBarWidth * 0.7)
            // A field wider than the bar (the address above the page) opens at its own width, never narrower.
            // Fitted to a strip's field, it stays that field's width until suggestions need the room.
            // A split pane's field may grow into the room between its strip's buttons, never over them.
            let strip = paneStrip.map { $0.convert(NSRect(x: $0.addressRoom.lowerBound, y: 0, width: $0.addressRoom.upperBound - $0.addressRoom.lowerBound, height: $0.bounds.height), to: host.commandBarOverlay) }
            let widest = fitsAnchor && results.isEmpty ? max(address.width, strip?.width ?? 0) : max(Tokens.Metric.commandBarWidth, address.width)
            let wide = min(max(wanted, address.width), widest, bounds.width - Tokens.Space.x2 - Tokens.Space.x4)
            if let strip, results.isEmpty {
                let x = min(max(round(address.midX - wide / 2), strip.minX), strip.maxX - wide)
                return NSRect(x: x, y: address.minY, width: wide, height: fieldHeight)
            }
            let start = host.commandBarCentersOnAnchor ? round(address.midX - wide / 2) : address.minX
            // A field that itself reaches nearer the edge keeps its place.
            let margin = min(Tokens.Space.x4, max(0, bounds.maxX - address.maxX))
            let x = max(min(Tokens.Space.x2, max(0, address.minX)), min(start, bounds.maxX - margin - wide))
            return NSRect(x: x, y: address.minY, width: wide, height: fieldHeight + listHeight)
        }
        if host.commandBarIsMovable {
            let placement = self.placement(in: host)
            return NSRect(origin: placement.origin(for: position), size: NSSize(width: placement.width, height: Tokens.Metric.commandBarFieldHeight + listHeight))
        }
        let card = host.commandBarPageFrame
        // Room to breathe on both sides of the page, however narrow the window.
        let margin = Tokens.Space.x8
        let width = min(Tokens.Metric.commandBarWidth, card.width - margin * 2)
        let height = Tokens.Metric.commandBarFieldHeight + listHeight
        let top = panelTop(in: card)
        // Centered on the whole window, not just the page beside the sidebar, but never tight against either edge.
        let x = min(max(card.minX + margin, floor(host.commandBarOverlay.bounds.midX - width / 2)), card.maxX - width - margin)
        return NSRect(x: x, y: top, width: width, height: height)
    }

    private func panelTop(in card: NSRect) -> CGFloat { card.minY + max(Tokens.Space.x12, floor(card.height * 0.18)) }

    /// How many rows fit under the field before the bar would run off the bottom of the window.
    private var rowsThatFit: Int {
        guard let host else { return Tokens.Metric.commandBarMaxRows }
        let top: CGFloat, bottom: CGFloat
        if isAnchored {
            top = anchorFrame(in: host).minY
            bottom = host.commandBarOverlay.bounds.maxY
        } else if host.commandBarIsMovable {
            let placement = self.placement(in: host)
            top = placement.origin(for: position).y
            bottom = placement.bottom(for: position)
        } else {
            let card = host.commandBarPageFrame
            top = panelTop(in: card)
            bottom = card.maxY
        }
        let room = bottom - Tokens.Space.x4 - top - fieldHeight - Self.listInset * 2
        return max(1, min(Tokens.Metric.commandBarMaxRows, Int(room / rowHeight)))
    }

    // MARK: Moving it

    /// The default unless dragged.
    private var position = CommandBarPlacement.load()
    private lazy var guides = CommandBarGuides()
    /// Top-left at drag start, and the guides it's on.
    private var dragStart: NSPoint?
    private var snapped = (x: false, y: false)

    /// Room a dragged bar always keeps: the field and this many rows.
    private static let minimumRows = 4

    /// The field and its whole list, with the room kept under them.
    static let fullHeight = Tokens.Metric.commandBarFieldHeight + listInset * 2
        + Tokens.Metric.commandBarRowHeight * CGFloat(Tokens.Metric.commandBarMaxRows) + Tokens.Space.x4

    /// Opened from the empty page's field, in its place.
    private var standsOnField = false
    /// In a place of its own, that field's or New Split View's pane: a drag moves it for this once, and where ⌘T opens stays.
    private var movesOnce: Bool { standsOnField || mode == .split }

    private func placement(in host: CommandBarHost) -> CommandBarPlacement {
        CommandBarPlacement(bounds: host.commandBarOverlay.bounds, page: host.commandBarPageFrame,
                            minimumHeight: Tokens.Metric.commandBarFieldHeight + Self.listInset * 2 + Tokens.Metric.commandBarRowHeight * CGFloat(Self.minimumRows),
                            home: standsOnField ? EmptyPagePlan.fieldFrame(in: host.commandBarPageFrame) : nil,
                            pane: mode == .split ? host.commandBarPane : nil)
    }

    private var isMovable: Bool { isVisible && !isAnchored && host?.commandBarIsMovable == true }

    /// A press on the bar's background drags it past a few points, as Raycast's does; a double-click resets it.
    private func barePress(_ event: NSEvent) {
        guard isMovable, let host, let window = host.window else { return }
        if event.clickCount == 2 { resetPosition(); return }
        let overlay = host.commandBarOverlay
        let start = overlay.convert(event.locationInWindow, from: nil)
        var moving = false
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { break }
            let now = overlay.convert(next.locationInWindow, from: nil)
            let delta = NSPoint(x: now.x - start.x, y: now.y - start.y)
            if !moving {
                guard hypot(delta.x, delta.y) >= CommandBarPlacement.dragThreshold else { continue }
                moving = true
                beginDrag()
            }
            drag(by: delta)
        }
        if moving { endDrag() }
    }

    private func beginDrag() {
        guard let host else { return }
        dragStart = panel.frame.origin
        snapped = (false, false)
        let overlay = host.commandBarOverlay
        guides.frame = overlay.bounds
        guides.color = Brand.Theme.of(host.commandBarIsPrivate ? nil : host.commandBarSpace).accent
        if guides.superview !== overlay { overlay.addSubview(guides, positioned: .below, relativeTo: panel) }
    }

    /// `delta`: pointer movement since drag start, top-down.
    private func drag(by delta: NSPoint) {
        guard let host, let start = dragStart else { return }
        let placement = self.placement(in: host)
        let drag = placement.drag(to: NSPoint(x: start.x + delta.x, y: start.y + delta.y))
        // Haptic tap on snapping to a guide, like Keynote.
        if (drag.snappedX && !snapped.x) || (drag.snappedY && !snapped.y) { Haptics.snap() }
        snapped = (drag.snappedX, drag.snappedY)
        position = drag.position
        guides.show(x: drag.snappedX ? placement.guideX : nil, y: drag.snappedY ? placement.guideY : nil)
        refitRows()
        panel.frame = panelFrame()
    }

    private func endDrag() {
        guard dragStart != nil else { return }
        dragStart = nil
        guides.show(x: nil, y: nil)
        if !movesOnce { CommandBarPlacement.save(position) }
    }

    /// Animates back to the default position unless Reduce Motion is on.
    private func resetPosition() {
        position = .standard
        if !movesOnce { CommandBarPlacement.save(position) }
        let from = panel.frame
        refitRows()
        let to = panelFrame()
        guard from != to else { return }
        panel.frame = from
        Tokens.Motion.animate(Tokens.Motion.snappy, moves: true) { self.panel.animator().frame = to }
    }

    /// Fit as many rows as the new height allows.
    private func refitRows() {
        // A drag calls this on every mouse move: rank again only when the room for rows changed.
        let fit = rowsThatFit
        guard fit != shownFit else { return }
        shownFit = fit
        guard let fresh = currentResults(source: "refit"), fresh.count != results.count else { return }
        display(fresh, animated: false)
    }

    /// Opened from the address it's the address field's own height, so clicking in changes nothing but the width.
    private var fieldHeight: CGFloat {
        guard isAnchored else { return Tokens.Metric.commandBarFieldHeight }
        if let host, fitsAnchor {
            let height = anchorFrame(in: host).height
            if height > 0 { return height }
        }
        return Tokens.Sidebar.addressHeight
    }

    /// Hanging from the sidebar's address, the suggestions are the sidebar's own rows in size; over the page, the
    /// larger rows of the new tab bar.
    private var rowHeight: CGFloat { isAnchored ? Tokens.Sidebar.rowHeight : Tokens.Metric.commandBarRowHeight }

    /// Rows sit this far in from the panel's edges, so their corners run with the panel's.
    private static let listInset = Tokens.Space.x1

    // MARK: The field, shared with the empty page's (`EmptyPageField`)

    static var addressPrompt: String { String(localized: "Search or enter address", comment: "Placeholder of the command bar's field.") }
    static let barFont = Tokens.Font.voice(22)
    private static let barTextX = listInset + CommandRowView.titleX

    static func placeholder(_ text: String, font: NSFont, color: NSColor) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: font, .kern: Tokens.Font.voiceKern(font.pointSize), .foregroundColor: color])
    }

    static func styleField(_ field: PlainTextField, icon: NSImageView) {
        field.textInset = 2
        field.centersText = true
        icon.image = Tokens.Symbol.image("magnifyingglass", size: Tokens.TypeSize.title)
        icon.imageScaling = .scaleNone
    }

    static var barIconFrame: NSRect {
        let side = Tokens.Space.x6, mid = listInset + CardRow.inset + Tokens.Metric.favicon / 2
        return NSRect(x: mid - side / 2, y: (Tokens.Metric.commandBarFieldHeight - side) / 2, width: side, height: side)
    }

    /// `field`'s place in a bar `width` wide with nothing typed.
    static func barFieldFrame(_ field: PlainTextField, width: CGFloat) -> NSRect {
        fieldFrame(field, from: barTextX - Label.inset, to: width - (listInset + CardRow.inset), height: Tokens.Metric.commandBarFieldHeight)
    }

    private static func fieldFrame(_ field: PlainTextField, from x: CGFloat, to right: CGFloat, height: CGFloat) -> NSRect {
        // A little taller and wider than the text, which the field keeps inside, so selections draw whole.
        let inset = field.textInset, box = ceil(field.intrinsicContentSize.height) + inset * 4
        // Caps centered, as every label's are.
        return NSRect(x: x - inset, y: field.centeredY(in: height) - inset * 2, width: max(40, right - x) + inset * 2, height: box)
    }

    private func layoutPanel() {
        let b = panel.bounds
        let narrowPane = mode == .split && b.width < CommandBarPlacement.compactBelow
        if mode == .split, !isScoped {
            let prompt = narrowPane ? String(localized: "Search", comment: "Short search prompt in a narrow split pane.") : Self.addressPrompt
            if field.placeholderAttributedString?.string != prompt {
                field.placeholderAttributedString = Self.placeholder(prompt, font: Self.barFont, color: Tokens.Color.textTertiary)
            }
        }
        // Over the address with nothing below it, it keeps the field's corners; with suggestions, the panel's.
        // In a slim strip or the bar above the page, a button's corners, as the field there has.
        let small = isAnchored && (fitsAnchor || anchorView is PaneAddressView)
        panel.radius = isAnchored && results.isEmpty ? (small ? Tokens.Radius.control : Tokens.Sidebar.addressRadius) : Tokens.Radius.panel
        coverAddress()
        let fieldHeight = self.fieldHeight
        let inset = Self.listInset
        // The glass lines up with the rows under it: its middle over their icons, the text where their titles start.
        fieldIcon.frame = Self.barIconFrame
        // Anchored there's no icon: the text starts exactly where the address's own text was.
        fieldIcon.isHidden = isAnchored
        let textHeight = ceil(field.intrinsicContentSize.height)
        // Anchored, the text's first letter lands exactly where the resting address's does (12pt in), so nothing moves
        // as you click in; the field's own text inset and its editor's padding make up the rest.
        let textX = isAnchored ? Tokens.Space.x3 - 4 : Self.barTextX
        // Unanchored, the field's cell pads its text as a label's does, so its first letter lands on the titles'.
        var fieldX = isAnchored ? textX : textX - Label.inset
        if isScoped {
            // The site's name in the field's own type, so it reads as the start of the line, then a hairline.
            let font = field.font ?? Tokens.Font.voice(22)
            chipLabel.font = font
            chipLabel.attributedStringValue = NSAttributedString(string: chipLabel.stringValue, attributes: [
                .font: font, .kern: Tokens.Font.voiceKern(font.pointSize), .foregroundColor: chipLabel.textColor ?? Tokens.Color.textPrimary,
            ])
            let ch = textHeight
            let natural = ceil(chipLabel.inkWidth) + Label.inset * 2
            let cw = narrowPane ? min(natural, floor(b.width / 3)) : natural
            chip.frame = NSRect(x: textX - Label.inset, y: round((fieldHeight - ch) / 2), width: cw, height: ch)
            chip.layer?.cornerRadius = 0
            chipLabel.frame = NSRect(x: 0, y: chipLabel.centeredY(in: ch), width: cw, height: chipLabel.lineHeight)
            chipLabel.alignment = .left
            let ruleHeight = round(font.pointSize * 0.9)
            chipRule.frame = NSRect(x: chip.frame.maxX + Tokens.Space.x2, y: round((fieldHeight - ruleHeight) / 2),
                                    width: Tokens.Metric.hairline, height: ruleHeight)
            fieldX = chipRule.frame.maxX + Tokens.Space.x2 + 2
        }
        chipRule.isHidden = !isScoped
        // Unanchored, the Tab key's cap ends where the rows' Return caps do.
        var fieldRight = b.width - (isAnchored ? Tokens.Space.x3 : inset + CardRow.inset)
        if !hint.isHidden {
            let kw = hintKey.width, kh = Tokens.Metric.keyCapHeight
            hintKey.frame = NSRect(x: fieldRight - kw, y: round((fieldHeight - kh) / 2), width: kw, height: kh)
            let room = hintKey.frame.minX - Tokens.Space.x2 - Tokens.Space.x3 - fieldX - 48
            let hw = narrowPane ? min(hint.textWidth + 4, max(0, room)) : hint.textWidth + 4
            hint.frame = NSRect(x: hintKey.frame.minX - Tokens.Space.x2 - hw, y: hint.centeredY(in: fieldHeight), width: hw, height: hint.lineHeight)
            fieldRight = hint.frame.minX - Tokens.Space.x3
        }
        field.frame = Self.fieldFrame(field, from: fieldX, to: fieldRight, height: fieldHeight)
        // A hairline between what you type and what it finds, held in from the edges like the rows.
        divider.frame = NSRect(x: Tokens.Space.x3, y: fieldHeight - Tokens.Metric.hairline, width: b.width - Tokens.Space.x3 * 2, height: Tokens.Metric.hairline)
        // No rule between what you type and what it finds: the space between them is enough.
        divider.isHidden = true
        var y = fieldHeight + inset
        for row in rows {
            row.inNarrowPane = narrowPane
            row.frame = NSRect(x: inset, y: y, width: b.width - inset * 2, height: rowHeight)
            y += rowHeight
        }
    }

    // MARK: Results

    private func refreshResults(animated: Bool, source: String) {
        guard let fresh = currentResults(source: source) else { return }
        display(fresh, animated: animated)
    }

    /// Something read in the background arrived (History's pages, web suggestions) and joins the list. A row you've
    /// moved to stays the one picked; when it would go, the list waits for your next letter instead, so the selection
    /// never jumps under you and Return does what's showing. So too while a row is pressed: letting go opens that row.
    private func mergeArrived(source: String) {
        guard isVisible, !isRowPressed, let fresh = currentResults(source: source) else { return }
        guard selectedIndex != 0, results.indices.contains(selectedIndex) else { display(fresh, animated: true); return }
        guard let index = fresh.firstIndex(of: results[selectedIndex]) else { return }
        display(fresh, animated: true)
        select(index)
    }

    private var isRowPressed: Bool { rows.contains(where: \.isPressed) }

    /// The rows for what's typed now, from what's at hand: History's part as far as it's been read.
    private func currentResults(source: String) -> [CommandResult]? {
        guard let host else { return nil }
        #if DEBUG
        let started = CommandBarTiming.now()
        var timingRows = -1
        defer { CommandBarTiming.log("currentResults", typed: typed, source: source, start: started, rows: timingRows) }
        #endif
        if let keyword {
            let found = Array(keywordResults(keyword).prefix(rowsThatFit))
            #if DEBUG
            timingRows = found.count
            #endif
            return found
        }
        let editing = mode == .editCurrent && typed == host.commandBarTab?.shownURL?.absoluteString
        let query = editing || scope != nil ? "" : typed
        let sources = CommandBarSources.current
        let pages: [HistoryEntry]?
        if !sources.history, mode != .history {
            pages = nil
        } else {
            pages = query.isEmpty ? (mode == .history ? history.recent(limit: 8) : []) : history.pages(for: query, limit: CommandRanker.historyLimit(historyOnly: mode == .history))
        }
        #if DEBUG
        let resultsStarted = CommandBarTiming.now()
        #endif
        var results = CommandRanker.results(for: query, manager: host.commandBarTabs, profile: host.commandBarProfile, suggestions: suggestions, history: pages,
                                            editingCurrent: mode == .editCurrent, historyOnly: mode == .history,
                                            leavingOutFailed: controller == nil, sources: sources,
                                            minis: sources.openTabs && mode != .split ? MiniWindowController.switchable.filter { $0 !== host.commandBarTab } : [],
                                            severalLines: pastedLines == typed)
        #if DEBUG
        CommandBarTiming.log("results", typed: typed, source: source, start: resultsStarted, rows: results.count)
        #endif
        if let linkList, linkList.text == typed {
            var seen = Set<String>()
            let sites = linkList.links.compactMap { $0.url.host()?.withoutWWW }.filter { seen.insert($0).inserted }
            let open = CommandResult(kind: .links(linkList.links),
                                     title: String(localized: "Open \(linkList.links.count) Links in Tabs", comment: "First row of the command bar after pasting several links, one a line: opens each in a tab behind the page. Always two or more."),
                                     detail: sites.prefix(3).joined(separator: ", ") + (sites.count > 3 ? "…" : ""), symbol: "square.on.square")
            results = [open] + results.filter { if case .search = $0.kind { true } else { false } }
        }
        if editing { results = [] }
        // Zigzag's commands act on a browser window's tabs: outside one there's nothing for them to act on.
        if controller == nil { results.removeAll { if case .action = $0.kind { true } else { false } } }
        if let scope {
            // Searching one site: the query there first, then suggestions, all searching that site.
            let q = typed.trimmingCharacters(in: .whitespaces)
            let queries = (q.isEmpty ? [] : [q]) + suggestions.filter { $0.lowercased() != q.lowercased() }.prefix(5)
            results = queries.compactMap { query in
                scope.url(for: query).map { CommandResult(kind: .searchOn($0), title: query, detail: String(localized: "Search \(scope.name)", comment: "Under each result while the command bar searches one site. The name is the site's, like YouTube."),
                                                         icon: FaviconStore.shared.cachedIcon(for: scope.home), symbol: "magnifyingglass") }
            }
            // Nothing typed yet: the site itself and where you've been on it, so the bar doesn't empty out at Tab.
            if q.isEmpty {
                let site = SiteIdentity(url: scope.home)?.site ?? ""
                var seen = Set([TabManager.normalize(scope.home)])
                results = [CommandResult(kind: .open(scope.home), title: scope.name, detail: CommandRanker.displayURL(scope.home),
                                         icon: FaviconStore.shared.cachedIcon(for: scope.home), symbol: "globe")]
                // Far more than it shows: History finds the text in other addresses too, x.com in netflix.com.
                for entry in (sources.history ? history.pages(for: site, limit: 60) ?? [] : []) where results.count < 6 {
                    let key = TabManager.normalize(entry.url)
                    guard SiteIdentity(url: entry.url)?.site == site, entry.url.path.count > 1, !SearchFolding.isSearchResultsPage(entry.url),
                          seen.insert(key).inserted else { continue }
                    results.append(CommandResult(kind: .history(entry.url), title: entry.title.isEmpty ? CommandRanker.displayURL(entry.url) : entry.title,
                                                 detail: CommandRanker.displayURL(entry.url), icon: SiteIcons.shownIcon(for: entry.url, privateStore: host.commandBarTabs?.privateStore)))
                }
            }
        }
        // An inline completion becomes the first result.
        if let completionURL, !typed.isEmpty {
            let top = CommandResult(kind: .open(completionURL), title: CommandRanker.displayURL(completionURL), detail: "",
                                    icon: SiteIcons.shownIcon(for: completionURL, privateStore: host.commandBarTabs?.privateStore), symbol: "globe")
            // A row for the same address goes; the search for text that may be words too ("nas:5000") stays.
            let mayBeWords = CommandRanker.destination(from: typed)?.mayBeWords == true
            results.removeAll { row in
                if mayBeWords, row.kind == .search(typed) { return false }
                return row.kind == .open(completionURL) || row.title == top.title || row.title == completion?.text
            }
            results.insert(top, at: 0)
            // Already open in another tab? Enter still opens what you typed; switching to that tab is the row under it,
            // one ↓ away, so neither ever happens by surprise.
            if sources.openTabs, let manager = host.commandBarTabs, let existing = manager.existingTab(for: completionURL), existing !== manager.selectedTab {
                let other = CommandResult(kind: .switchTo(existing.id), title: existing.displayTitle,
                                          detail: CommandRanker.displayURL(completionURL), icon: existing.displayIcon)
                results.removeAll { $0.kind == other.kind }
                results.insert(other, at: 1)
            }
        }
        // A short window shows fewer rows rather than letting the list run off its bottom edge.
        let found = Array(results.prefix(rowsThatFit))
        #if DEBUG
        timingRows = found.count
        #endif
        return found
    }

    private func display(_ fresh: [CommandResult], animated: Bool) {
        results = fresh
        shownFit = rowsThatFit
        pointerAtRest = panel.window.map { InteractiveView.pointer(in: $0) }
        while rows.count < results.count {
            let row = CommandRowView()
            row.onClick = { [weak self, weak row] event in
                guard let self, let row, let index = self.rows.firstIndex(where: { $0 === row }) else { return }
                self.activate(self.results[index], modifiers: event.modifierFlags)
            }
            row.hoverChanged = { [weak self, weak row] hovering in
                guard let self, let row, hovering else { return }
                self.pointerIsOn(row, entered: true)
            }
            row.onPointerMoved = { [weak self, weak row] in
                guard let self, let row else { return }
                self.pointerIsOn(row, entered: false)
            }
            rows.append(row)
            panel.addSubview(row)
        }
        while rows.count > results.count { rows.removeLast().removeFromSuperview() }
        // Before anything's typed they're all open tabs: saying so on each would tell nothing apart. New Split View
        // brings one beside the page rather than switching to it.
        let namesOpenPages = mode != .split && results.contains { !$0.isOpenPage }
        for (row, result) in zip(rows, results) { row.isCompact = isAnchored; row.configure(result, namesAction: namesOpenPages && result.isOpenPage, inSplit: mode == .split) }
        selectedIndex = min(selectedIndex, max(0, results.count - 1))
        if !results.isEmpty { selectedIndex = 0 }
        updateSelection()
        let frame = panelFrame()
        // While you type, the list never bounces: it grows at once to fit more, and gives back room only once the
        // results have stayed fewer for a moment (web suggestions arrive a beat after what's local).
        shrinkWork?.cancel()
        if animated, isVisible, frame.height < panel.frame.height, frame.minY == panel.frame.minY, frame.width == panel.frame.width {
            let work = DispatchWorkItem { [weak self] in
                MainActor.assumeIsolated {
                    guard let self, self.isVisible else { return }
                    self.panel.frame = self.panelFrame()
                    self.panel.needsLayout = true
                }
            }
            shrinkWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18, execute: work)
            // Meanwhile the rows that are gone just aren't drawn; the panel keeps its size.
            panel.needsLayout = true
            return
        }
        panel.frame = frame
        panel.needsLayout = true
    }

    /// Only a pointer that actually moved picks a row; a resting one must not steal the selection.
    private func pointerIsOn(_ row: CommandRowView, entered: Bool) {
        guard heldReturn == nil, let window = row.window, let index = rows.firstIndex(where: { $0 === row }) else { return }
        let pointer = InteractiveView.pointer(in: window)
        if entered, pointer == pointerAtRest {
            // Where the bar opened, a finger slipping after ⌘T doesn't take Return from the first row.
            rowAtRest = pointer == pointerAtOpen ? nil : row
        } else if entered || (row === rowAtRest && pointer != pointerAtRest) {
            rowAtRest = nil
            select(index)
        }
    }

    private func select(_ index: Int) {
        guard results.indices.contains(index) else { return }
        selectedIndex = index
        updateSelection()
    }

    /// Moves the selection by one row, wrapping around at either end.
    func step(_ delta: Int) {
        guard !results.isEmpty else { return }
        rowAtRest = nil
        dropReturn()
        select((selectedIndex + delta + results.count) % results.count)
        fillSelected()
        // Focus stays in the field, so VoiceOver hears which row the arrows landed on.
        let result = results[selectedIndex]
        Announcement.post([result.title, result.detail, result.actionLabel(inSplit: mode == .split)].filter { !$0.isEmpty }.joined(separator: ", "))
    }

    /// A search suggestion reached with the keys goes in the field, caret at its end, to edit or send; any other row,
    /// or the top one, gives back what was there. Nothing is fetched for it, so the list holds still.
    private func fillSelected() {
        guard let editor = field.currentEditor() as? NSTextView, !editor.hasMarkedText() else { return }
        guard selectedIndex != 0, let text = results[selectedIndex].fillText else { unfill(); return }
        if fill == nil {
            fill = (text, field.stringValue, editor.selectedRange)
            // Undo holds what was typed into the old text and can't apply to this.
            editor.breakUndoCoalescing()
            if let storage = editor.textStorage { editor.undoManager?.removeAllActions(withTarget: storage) }
        }
        fill?.text = text
        replaceField(editor, with: text, selection: NSRange(location: (text as NSString).length, length: 0))
    }

    /// Back to the field as it was before a suggestion filled it.
    @discardableResult
    private func unfill() -> Bool {
        guard let before = fill, let editor = field.currentEditor() as? NSTextView else { return false }
        fill = nil
        replaceField(editor, with: before.before, selection: before.selection)
        return true
    }

    /// Outside Undo and without a text change, so nothing is looked up for it.
    private func replaceField(_ editor: NSTextView, with text: String, selection: NSRange) {
        editor.replaceCharacters(in: NSRange(location: 0, length: (editor.string as NSString).length), with: text)
        editor.selectedRange = selection
        editor.scrollRangeToVisible(selection)
        panel.frame = panelFrame()
        panel.needsLayout = true
    }

    /// A Vim key (`VimKeys`) pressed in a window whose bar this is: open, ⌃J and ⌃K step its list.
    func handleVimKey(_ event: NSEvent) -> Bool {
        guard isVisible, let move = VimKeys.listMove(for: event) else { return false }
        step(move == .nextTab ? 1 : -1)
        return true
    }

    private func updateSelection() {
        // A note is never highlighted: there's nothing for Return to do on it.
        for (i, row) in rows.enumerated() { row.isSelected = i == selectedIndex && results[i].isActionable }
    }

    // MARK: Searching one site

    private func refreshHint() {
        hintedKeyword = !isScoped && mode != .history ? OmniboxKeyword.named(typed, among: keywords()) : nil
        hinted = !isScoped && hintedKeyword == nil && mode != .history ? SiteSearch.match(typed) : nil
        // A completion that names a keyword or a site whole offers it too, as typing it would (#790).
        hintsCompletion = false
        if !isScoped, mode != .history, hintedKeyword == nil, hinted == nil, completion != nil, fill == nil, field.stringValue != typed {
            let shown = field.stringValue
            hintedKeyword = OmniboxKeyword.named(shown, among: keywords())
            hinted = hintedKeyword == nil ? SiteSearch.exact(shown) : nil
            hintsCompletion = hintedKeyword != nil || hinted != nil
        }
        let name = hintedKeyword?.name ?? hinted?.name
        hint.stringValue = name.map { String(localized: "Search \($0)", comment: "In the command bar, when what's typed names a site: Tab searches it. The name is the site's, like YouTube.") } ?? ""
        hint.isHidden = name == nil
        hintKey.isHidden = name == nil
        panel.needsLayout = true
    }

    #if DEBUG
    func debugTab() {
        if !isScoped, let keyword = hintedKeyword { setKeyword(keyword, typedBefore: typed) } else if scope == nil, let site = hinted { setScope(site) }
    }
    #endif

    /// `animated` false: the last site's name goes at once, for a bar that opens afresh.
    private func setScope(_ site: SiteSearch?, animated: Bool = true) { applyScope(site: site, keyword: nil, animated: animated) }

    /// Esc, or Backspace with nothing typed: back to what was typed before, with suggestions for it.
    private func leaveScope() {
        setScope(nil)
        fetchSuggestions()
    }

    /// Into an extension's keyword. `text`: what followed the keyword and its space; `typedBefore`: what Esc gives back.
    private func setKeyword(_ keyword: OmniboxKeyword, text: String = "", typedBefore: String) {
        applyScope(site: nil, keyword: keyword, text: text, typedBefore: typedBefore)
    }

    private func applyScope(site: SiteSearch?, keyword next: OmniboxKeyword?, text: String = "", typedBefore: String? = nil, animated: Bool = true) {
        let named = site?.name ?? next?.name
        let entering = named != nil && !isScoped, leaving = named == nil && isScoped
        let before = field.frame
        dropReturn()
        scope = site
        if next != keyword {
            endKeyword()
            keyword = next
        }
        if leaving, animated {
            fadeOutChip()
        } else {
            chip.isHidden = named == nil
            // One still fading out ends here, or the next name would stay invisible.
            chip.layer?.removeAnimation(forKey: "hide")
            chip.layer?.opacity = 1
        }
        // The site's name in the space's accent, then a hairline, as a page heads itself ("zigzag | history"):
        // no capsule, no brand color.
        let theme = Brand.Theme.for(panel)
        chip.color = .clear
        chip.layer?.borderWidth = 0
        chipLabel.textColor = theme.accent
        chipLabel.stringValue = named ?? ""
        completion = nil
        fill = nil
        if named != nil {
            if entering { typedBeforeScope = typedBefore ?? typed }
            field.stringValue = text
            typed = text
            suggestions = []
            (field.currentEditor() as? NSTextView)?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        } else if leaving {
            // Back to exactly what you'd typed, cursor at its end: Tab by mistake costs nothing.
            field.stringValue = typedBeforeScope
            typed = typedBeforeScope
            suggestions = []
            (field.currentEditor() as? NSTextView)?.selectedRange = NSRange(location: (typedBeforeScope as NSString).length, length: 0)
        }
        let font = field.font ?? Tokens.Font.title(.regular)
        let placeholder = named.map { String(localized: "Search \($0)", comment: "Placeholder of the command bar's field while it searches one site. The name is the site's, like YouTube.") }
            ?? (mode == .history ? String(localized: "Search history", comment: "Placeholder of the command bar's field while it searches history.") : String(localized: "Search or enter address", comment: "Placeholder of the command bar's field."))
        field.placeholderAttributedString = NSAttributedString(string: placeholder,
                                                               attributes: [.font: font, .kern: Tokens.Font.voiceKern(font.pointSize), .foregroundColor: Tokens.Color.textTertiary])
        if let site { FaviconStore.shared.prefetch(for: site.home) }
        if let next, omniboxInput == nil { startKeyword(next, text: text) }
        // The extension's own icon where the glass was.
        let icon = next != nil ? omniboxInput?.icon : nil
        fieldIcon.image = icon ?? Tokens.Symbol.image("magnifyingglass", size: Tokens.TypeSize.title)
        refreshHint()
        refreshResults(animated: animated, source: "scope")
        if animated, entering || leaving { animateScope(entering: entering, fieldFrom: before) }
    }

    // MARK: Extension keywords

    /// The bar's extensions' omnibox, in a browser window; nil elsewhere and while searching history.
    private var omnibox: BridgeOmnibox? {
        guard controller != nil, mode != .history, let profile = host?.commandBarProfile else { return nil }
        return (profile.isDefault ? profile.extensions : profile.startedExtensions)?.bridge.omnibox
    }

    private func keywords() -> [OmniboxKeyword] { omnibox?.keywords(isPrivate: host?.commandBarIsPrivate ?? false) ?? [] }

    private func startKeyword(_ keyword: OmniboxKeyword, text: String) {
        guard let omnibox else { return }
        let input = omnibox.start(keyword, isPrivate: host?.commandBarIsPrivate ?? false)
        input.onChange = { [weak self, weak input] in
            guard let self, self.isVisible, let input, self.omniboxInput === input else { return }
            self.mergeArrived(source: "keyword")
        }
        omniboxInput = input
        if !text.isEmpty { input.change(text) }
    }

    /// Leaving the keyword without Return: onInputCancelled.
    private func endKeyword() {
        omniboxWork?.cancel()
        omniboxInput?.cancel()
        omniboxInput = nil
    }

    /// What's typed goes to the extension once typing pauses for a moment.
    private func keywordTyped(_ text: String) {
        omniboxWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.isVisible, self.typed == text else { return }
                self.omniboxInput?.change(text)
            }
        }
        omniboxWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05, execute: work)
    }

    /// What's typed as the extension's default suggestion, then what it suggests; Return sends the chosen one.
    private func keywordResults(_ keyword: OmniboxKeyword) -> [CommandResult] {
        let icon = omniboxInput?.icon
        let symbol = "puzzlepiece.extension"
        var rows: [CommandResult] = []
        if !typed.trimmingCharacters(in: .whitespaces).isEmpty {
            let styled = omniboxInput?.defaultSuggestion.map { OmniboxText.defaultSuggestion($0, typed: typed) }
            let title = styled.flatMap { $0.text.isEmpty ? nil : $0 } ?? OmniboxText.Styled(text: typed, runs: [])
            rows.append(CommandResult(kind: .omnibox(extensionID: keyword.extensionID, content: typed, isDefault: true), title: title.text,
                                      detail: keyword.name, icon: icon, symbol: symbol, titleRuns: title.runs))
        }
        for suggestion in omniboxInput?.suggestions ?? [] {
            let text = suggestion.description.text
            let address = URL(string: suggestion.content).flatMap { ["http", "https"].contains($0.scheme) ? $0 : nil }
            let shown = address.map { CommandRanker.displayURL($0) } ?? suggestion.content
            // Under the text, unless the text already says it.
            let detail = text.isEmpty || text.contains(shown) ? "" : shown
            rows.append(CommandResult(kind: .omnibox(extensionID: keyword.extensionID, content: suggestion.content, isDefault: false),
                                      title: text.isEmpty ? suggestion.content : text, detail: detail, icon: icon, symbol: symbol,
                                      titleRuns: text.isEmpty ? [] : suggestion.description.runs))
        }
        return rows
    }

    /// Tab into a site: its chip pops in where your words were, and the field slides over to make room. Leaving
    /// slides it back. Nothing jumps.
    private func animateScope(entering: Bool, fieldFrom before: NSRect) {
        guard !Tokens.Motion.reduceMotion else { return }
        panel.layoutSubtreeIfNeeded()
        let after = field.frame
        if before != after, before != .zero {
            // On the render server, so what you type next lands in the field where it ends up; the chip's clock.
            Tokens.Motion.withoutAnimation { field.frame = before }
            Tokens.Motion.glide(field, to: after, duration: Tokens.Motion.state, timing: Tokens.Motion.easeOut)
        }
        // The words you typed fade as the field empties, rather than vanishing.
        let fade = CATransition()
        fade.type = .fade
        fade.duration = Tokens.Motion.change.duration * Tokens.Motion.debugSlowdown
        fade.timingFunction = Tokens.Motion.change.timing
        field.layer?.add(fade, forKey: "scope")
        guard entering, let layer = chip.layer else { return }
        // Grows from the chip's own middle: layers scale from their corner, so shift by half the shrink.
        let size = chip.bounds.size, k: CGFloat = 0.92
        let small = CATransform3DConcat(CATransform3DMakeScale(k, k, 1),
                                        CATransform3DMakeTranslation(size.width * (1 - k) / 2, size.height * (1 - k) / 2, 0))
        let pop = CABasicAnimation(keyPath: "transform")
        pop.fromValue = NSValue(caTransform3D: small)
        pop.toValue = NSValue(caTransform3D: CATransform3DIdentity)
        pop.duration = Tokens.Motion.change.duration * Tokens.Motion.debugSlowdown
        pop.timingFunction = Tokens.Motion.change.timing
        let show = CABasicAnimation(keyPath: "opacity")
        show.fromValue = 0
        show.toValue = 1
        show.duration = Tokens.Motion.change.duration * Tokens.Motion.debugSlowdown
        show.timingFunction = Tokens.Motion.change.timing
        layer.add(pop, forKey: "pop")
        layer.add(show, forKey: "show")
    }

    private func fadeOutChip() {
        guard let layer = chip.layer, !chip.isHidden, !Tokens.Motion.reduceMotion else { chip.isHidden = true; return }
        CATransaction.begin()
        CATransaction.setCompletionBlock { [weak self] in
            guard let self, !self.isScoped else { return }
            self.chip.isHidden = true
            layer.opacity = 1
            self.panel.needsLayout = true
        }
        let out = CABasicAnimation(keyPath: "opacity")
        out.fromValue = 1
        out.toValue = 0
        out.duration = Tokens.Motion.snap.duration
        out.timingFunction = Tokens.Motion.snap.timing
        layer.add(out, forKey: "hide")
        layer.opacity = 0
        CATransaction.commit()
    }

    // MARK: Typing

    func controlTextDidChange(_ obj: Notification) {
        guard let editor = field.currentEditor() as? NSTextView else { return }
        dropReturn()
        // Typing on a filled suggestion goes on from it, as if it had been typed.
        if let fill {
            typed = fill.text
            completion = nil
            self.fill = nil
        }
        let text = field.stringValue
        let length = (text as NSString).length
        // What the field held before this change: what you'd typed, and the completion after it.
        let shown = completion.map { typed + $0.text.dropFirst(typed.count) } ?? typed
        let caretAtEnd = editor.selectedRange == NSRange(location: length, length: 0)
        let previous = completion ?? replacedCompletion.flatMap { $0.typed == typed && text.hasPrefix(typed) ? $0.match : nil }
        replacedCompletion = nil
        let deleting = (deleteEvent != nil && NSApp.currentEvent === deleteEvent)
            || editor.undoManager?.isUndoing == true || editor.undoManager?.isRedoing == true
        let allowed = InlineCompletion.allowed(text, shown: shown, typed: typed, deleting: deleting,
                                               caretAtEnd: caretAtEnd, hasMarkedText: editor.hasMarkedText())
        // An extension's keyword and a space: what follows goes to the extension. Never while deleting or composing.
        if !isScoped, !deleting, !editor.hasMarkedText(), let entered = OmniboxKeyword.entered(text, among: keywords()) {
            setKeyword(entered.keyword, text: entered.rest, typedBefore: String(text.prefix { $0 != " " }))
            return
        }
        let severalLines = pasted?.trimmingCharacters(in: .whitespacesAndNewlines).contains(where: \.isNewline) == true
        let keepsLines = pastedLines == typed && text.contains(" ") && pasted.map { !LinkList.isOnly($0, in: text) } ?? true
        pastedLines = severalLines || keepsLines ? text : nil
        typed = text
        completion = nil
        completionAsked = nil
        if let pasted, takesLinkLists, LinkList.isOnly(pasted, in: text), let links = LinkList.links(in: pasted) { linkList = (text, links) }
        pasted = nil
        if linkList?.text != text { linkList = nil }
        if keyword != nil {
            history.stopSites()
            fetcher.cancel()
            refreshResults(animated: true, source: "keyword")
            keywordTyped(text)
            return
        }
        // Not in a site search or history, and never while an input method is still composing.
        if allowed, !isScoped, host != nil, mode != .history {
            // A letter that agrees with the completion keeps it, unless it finished a host you've been to. One lookup per
            // keystroke, off the main thread: until History answers, only the completion already showing can stay.
            completion = InlineCompletion.next(previous: previous, found: foundCompletion(for: text, source: "typed"), typed: text)
            fillCompletion(editor)
        } else {
            history.stopSites()
        }
        refreshHint()
        refreshResults(animated: true, source: "typed")
        fetchSuggestions()
    }

    /// Asks the search engine for suggestions for what's typed.
    private func fetchSuggestions() {
        // Searching history stays on this Mac: nothing you type there goes to the search engine. Nor does a list of links.
        guard mode != .history, linkList == nil else { fetcher.cancel(); return }
        let text = typed
        fetcher.fetch(text, severalLines: pastedLines == text) { [weak self] list in
            guard let self, self.isVisible, self.typed == text else { return }
            self.suggestions = list
            self.mergeArrived(source: "suggestions")
        }
    }

    /// What History's sites complete the text to, once they're read; nil meanwhile (`completionArrived` follows up).
    private func foundCompletion(for text: String, source: String) -> InlineCompletion.Match? {
        guard let bare = CommandRanker.completionPrefix(for: text) else { return nil }
        let sources = CommandBarSources.current
        let sites: [(entry: HistoryEntry, score: Double)]
        if sources.history {
            guard let found = history.completionSites(for: bare) else { completionAsked = text; return nil }
            sites = found
        } else {
            history.stopSites()
            sites = []
        }
        guard let host else { return nil }
        #if DEBUG
        let started = CommandBarTiming.now()
        #endif
        let match = CommandRanker.inlineCompletion(for: text, manager: host.commandBarTabs, profile: host.commandBarProfile, history: sites, sources: sources)
        #if DEBUG
        CommandBarTiming.log("inlineCompletion", typed: text, source: source, start: started, rows: match == nil ? 0 : 1)
        #endif
        return match
    }

    /// What you typed stays as you typed it; the rest of the completion follows, selected, so the next letter replaces it.
    private func fillCompletion(_ editor: NSTextView) {
        guard let completion, completion.text.count > typed.count else { return }
        let length = (typed as NSString).length
        let rest = String(completion.text.dropFirst(typed.count))
        editor.replaceCharacters(in: NSRange(location: length, length: 0), with: rest)
        editor.selectedRange = NSRange(location: length, length: (rest as NSString).length)
    }

    /// History's sites arrived for what you typed: the completion they give fills in now, as if it had come at once,
    /// unless you've moved on since (the caret moved, a row picked with the arrows or pressed; another letter asks afresh).
    private func completionArrived() {
        let editor = isRowPressed ? nil : completingEditor
        completionAsked = nil
        guard let editor else { return }
        let next = InlineCompletion.next(previous: completion, found: foundCompletion(for: typed, source: "completion"), typed: typed)
        guard next != completion else { return }
        takeBackCompletion()
        completion = next
        fillCompletion(editor)
        refreshHint()
        refreshResults(animated: true, source: "completion")
    }

    /// The field's editor, while the completion asked of History can still fill in.
    private var completingEditor: NSTextView? {
        guard isVisible, let asked = completionAsked, asked == typed, !isScoped, mode != .history, selectedIndex == 0,
              let editor = field.currentEditor() as? NSTextView, !editor.hasMarkedText(), caretIsAfterTyped(editor) else { return nil }
        return editor
    }

    /// The caret is where typing left it: at the end, or before the completion selected after what you typed.
    private func caretIsAfterTyped(_ editor: NSTextView) -> Bool {
        completionIsSelected(editor)
            || (field.stringValue == typed && editor.selectedRange == NSRange(location: (typed as NSString).length, length: 0))
    }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)):
            step(1); return true
        case #selector(NSResponder.moveUp(_:)):
            step(-1); return true
        case #selector(NSResponder.insertNewline(_:)):
            commit(modifiers: NSApp.currentEvent?.modifierFlags ?? []); return true
        // ⌥↩ reaches a text field as this, not as a plain newline.
        case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)):
            commit(modifiers: (NSApp.currentEvent?.modifierFlags ?? []).union(.option)); return true
        // The first Esc gives back what was typed before a suggestion filled the field.
        case #selector(NSResponder.cancelOperation(_:)) where fill != nil:
            unfill()
            select(0)
            return true
        case #selector(NSResponder.cancelOperation(_:)) where isScoped:
            leaveScope()
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            // The first Esc takes back the completion, leaving what you typed; the next closes the bar.
            if takeBackCompletion() {
                refreshResults(animated: true, source: "escape")
            } else {
                dismiss()
            }
            return true
        case #selector(NSResponder.insertTab(_:)):
            // Tab on a keyword or a site's name goes into it; otherwise it accepts the inline completion.
            if fill != nil {
                step(1)
            } else if !isScoped, hintedKeyword != nil || hinted != nil {
                // The hint named the completion: it becomes what you typed, so Esc gives it back.
                let keyword = hintedKeyword, site = hinted
                if hintsCompletion, completion != nil { acceptCompletion(textView) }
                if let keyword { setKeyword(keyword, typedBefore: typed) } else if let site { setScope(site) }
            } else if completion != nil {
                acceptCompletion(textView)
            } else {
                step(1)
            }
            return true
        // Shift-Tab steps back up the list; focus stays in the field while the bar is open.
        case #selector(NSResponder.insertBacktab(_:)):
            step(-1)
            return true
        case #selector(NSResponder.deleteBackward(_:)) where isScoped && field.stringValue.isEmpty:
            leaveScope()
            return true
        // → and End take the completion as typed, caret after it. (End scrolls a text view rather than moving the caret.)
        case #selector(NSResponder.moveRight(_:)), #selector(NSResponder.moveToEndOfLine(_:)), #selector(NSResponder.moveToRightEndOfLine(_:)),
             #selector(NSResponder.moveToEndOfDocument(_:)), #selector(NSResponder.moveToEndOfParagraph(_:)),
             #selector(NSResponder.scrollToEndOfDocument(_:)):
            guard completion != nil, fill == nil, field.stringValue != typed else { return false }
            acceptCompletion(textView)
            return true
        default:
            guard NSStringFromSelector(selector).hasPrefix("delete") else { return false }
            // Deleting the selected completion takes it back, the way Esc does, so Undo never brings it back as text.
            if completionIsSelected(textView), takeBackCompletion() {
                refreshResults(animated: true, source: "delete")
                return true
            }
            deleteEvent = NSApp.currentEvent
            return false
        }
    }

    /// The completion is showing after what you typed, selected the way it was filled in.
    private func completionIsSelected(_ editor: NSTextView) -> Bool {
        guard completion != nil, fill == nil, field.stringValue != typed, !editor.hasMarkedText() else { return false }
        let end = (typed as NSString).length
        return editor.selectedRange == NSRange(location: end, length: (field.stringValue as NSString).length - end)
    }

    /// Removes the completion from the field, leaving what you typed with the caret after it. It went in without
    /// Undo and leaves the same way, so Undo only ever sees what you typed.
    @discardableResult
    private func takeBackCompletion() -> Bool {
        guard completion != nil, fill == nil, field.stringValue != typed, let editor = field.currentEditor() as? NSTextView else { return false }
        let end = (typed as NSString).length
        editor.replaceCharacters(in: NSRange(location: end, length: (field.stringValue as NSString).length - end), with: "")
        editor.selectedRange = NSRange(location: end, length: 0)
        completion = nil
        // Taken back, it stays away when an answer still coming arrives.
        completionAsked = nil
        refreshHint()
        return true
    }

    /// A letter about to replace the selected completion: it's taken back first, so the letter goes after what you
    /// typed and Undo doesn't remember the completion as something you replaced.
    private func letterWillReplaceCompletion(_ event: NSEvent) {
        guard isVisible, event.window === host?.window || event.windowNumber == host?.window?.windowNumber, let editor = field.currentEditor() as? NSTextView,
              editor.window?.firstResponder === editor, completionIsSelected(editor),
              event.modifierFlags.intersection([.command, .control]).isEmpty,
              let scalar = event.characters?.unicodeScalars.first,
              scalar.value >= 0x20, scalar.value != 0x7F, !(0xF700...0xF8FF).contains(scalar.value) else { return }
        if let keeping = completion, takeBackCompletion() { replacedCompletion = (typed, keeping) }
    }

    @objc private func undoWillChange(_ note: Notification) {
        guard isVisible, let editor = field.currentEditor(), note.object as? UndoManager === editor.undoManager else { return }
        if unfill() { select(0) }
        if takeBackCompletion() { refreshResults(animated: false, source: "undo") }
    }

    /// The completion becomes what you typed: the caret goes after it and it stays the first row.
    private func acceptCompletion(_ textView: NSTextView) {
        textView.selectedRange = NSRange(location: (field.stringValue as NSString).length, length: 0)
        typed = field.stringValue
        refreshHint()
    }

    private func commit(modifiers: NSEvent.ModifierFlags) {
        guard heldReturn == nil else { return }
        // The search is first only until History says which site the text completes to.
        if completingEditor != nil, case .search? = results.first?.kind {
            holdReturn(modifiers)
        } else {
            openSelected(modifiers: modifiers)
        }
    }

    private func holdReturn(_ modifiers: NSEvent.ModifierFlags) {
        let limit = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.releaseReturn() }
        }
        heldReturn = (modifiers, limit)
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.returnWait, execute: limit)
    }

    /// Another letter, an arrow, Esc or a click since: the Return no longer stands.
    private func dropReturn() {
        heldReturn?.limit.cancel()
        heldReturn = nil
    }

    private func releaseReturn() {
        guard let held = heldReturn else { return }
        dropReturn()
        guard !isRowPressed, let editor = field.currentEditor() as? NSTextView, caretIsAfterTyped(editor) else { return }
        Tokens.Motion.asFromKey { openSelected(modifiers: held.modifiers) }
    }

    private func openSelected(modifiers: NSEvent.ModifierFlags) {
        if results.indices.contains(selectedIndex) {
            guard results[selectedIndex].isActionable else { return }
            activate(results[selectedIndex], modifiers: modifiers)
        } else if let destination = CommandRanker.destination(from: field.stringValue) {
            activate(CommandResult(kind: .open(destination.url, httpFallback: destination.httpFallback), title: "", detail: ""), modifiers: modifiers)
        } else if mode == .editCurrent, let tab = host?.commandBarTab, field.stringValue == tab.shownURL?.absoluteString {
            tab.reload()
            dismiss()
        }
    }

    private func activate(_ result: CommandResult, modifiers: NSEvent.ModifierFlags) {
        guard let host, result.isActionable else { return }
        if DebugRecording.isRecording() {
            switch result.kind {
            case .action: break
            default:
                let name = Self.actionName(for: result.kind)
                let isPrivate = controller?.tabManager.isPrivate ?? false
                DebugRecording.record(.action, "command-bar \(name)", site: controller?.selectedTab?.url?.host(), isPrivate: isPrivate)
            }
        }
        let editing = mode == .editCurrent && host.commandBarTab != nil
        let searchedSite = scope
        let beside = mode == .split ? splitTab : nil
        let isCommand = if case .action = result.kind { true } else { false }
        // An extension's keyword: the extension decides what happens, told where to open it.
        if case .omnibox(_, let content, _) = result.kind {
            let input = omniboxInput
            omniboxInput = nil
            omniboxWork?.cancel()
            input?.enter(content, disposition: OmniboxKeyword.disposition(modifiers: modifiers, inNewTab: !editing))
            dismiss(restoringFocus: false)
            unsent = nil
            if let controller, let webView = controller.selectedWebView { controller.window?.makeFirstResponder(webView) }
            return
        }
        // What's picked opens in the empty pane, which stays until the page is in it.
        if let beside, let controller, !isCommand {
            controller.fillNewPane {
                dismiss(restoringFocus: false)
                openBeside(beside, result.kind, in: controller, searchedSite: searchedSite)
            }
            if let webView = controller.selectedWebView { controller.window?.makeFirstResponder(webView) }
            return
        }
        dismiss(restoringFocus: false)
        unsent = nil
        linkList = nil
        // A Mini is a window of its own, whichever bar chose it.
        if case .switchToMini(let id) = result.kind {
            MiniWindowController.bringForward(tabID: id)
            return
        }
        if host.commandBarOpen(result.kind, modifiers: modifiers, editing: editing) { return }
        guard let controller else { return }
        let manager = controller.tabManager
        let inBackground = modifiers.contains(.command)
        // ⌥↩ on Switch to Tab: a second copy of that page in a new tab instead.
        let forceNew = modifiers.contains(.option)
        let inCurrent = editing
        func open(_ url: URL, search: Bool = false, httpFallback: Bool = false, archived: ArchivedTab? = nil) {
            if !inCurrent { Tutorial.complete("newTab") }
            // Routed sites open in their space (#286), never over the current page. Searches stay here.
            if !search, controller.openRouted(url, arrival: .typed, inBackground: inBackground && !inCurrent, by: .you,
                                              httpFallback: httpFallback) { return }
            // Typed or chosen here: yours, so an app's link you typed opens without asking (the site's Block still holds).
            if inCurrent {
                manager.selectedTab?.load(url, by: .you, httpFallback: httpFallback)
                manager.selectedTab?.isSearchTab = search
            } else {
                let tab = manager.newTab(url: url, select: !inBackground, by: .you, httpFallback: httpFallback)
                tab.isSearchTab = search
                tab.customTitle = archived?.customTitle
                tab.customIcon = archived?.customIcon
            }
        }
        switch result.kind {
        case .open(let url, let httpFallback):
            open(url, httpFallback: httpFallback, archived: manager.takeFromArchive(url))
        case .history(let url):
            open(url, archived: manager.takeFromArchive(url))
        case .savedBookmark(let url):
            open(url)
        case .search(let query), .suggestion(let query):
            open(Library.shared.searchEngine.searchURL(query), search: true)
        case .searchOn(let url):
            open(url, search: true)
            // A learned site searched with Tab stays among the ones kept.
            if let searchedSite, !manager.isPrivate { SiteSearches.searched(searchedSite) }
        case .switchTo(let id):
            if forceNew || inBackground, let url = manager.tab(with: id)?.url {
                manager.newTab(url: url, select: !inBackground)
            } else if let tab = manager.tab(with: id) {
                manager.select(tab)
            }
        case .bookmark(let id):
            if let bookmark = Library.shared.bookmark(id) {
                if Library.shared.spaceID(ofBookmark: id) != manager.currentSpaceID, let space = Library.shared.spaceID(ofBookmark: id) {
                    manager.switchToSpace(space)
                }
                controller.openKept(bookmark)
            }
        case .action(let id):
            runAction(id)
            return
        case .links(let links):
            // The page has the keyboard first: a question about many links takes it from there.
            if let webView = controller.selectedWebView { controller.window?.makeFirstResponder(webView) }
            controller.openLinks(links)
            return
        case .note, .omnibox, .switchToMini:
            return
        }
        if let webView = controller.selectedWebView { controller.window?.makeFirstResponder(webView) }
    }
}

extension CommandBarController {
    /// New Split View: what was picked or typed opens on the right of `current`, as Open in Split View puts a tab there.
    private func openBeside(_ current: Tab, _ kind: CommandResult.Kind, in controller: BrowserWindowController, searchedSite: SiteSearch?) {
        let manager = controller.tabManager
        func page(_ url: URL?, search: Bool = false, httpFallback: Bool = false) {
            // Beside a page with the whole screen it opens behind first: in front alone, even for a moment, it would end
            // that page's full screen.
            let quiet = controller.hasWholeScreen(current)
            let tab = manager.newTab(url: url, select: !quiet, by: .you, httpFallback: httpFallback)
            tab.isSearchTab = search
            controller.openBeside(.tab(tab.id), current, growing: true)
            if quiet, manager.selectedTab !== tab { manager.select(tab) }
        }
        switch kind {
        case .open(let url, let httpFallback):
            manager.takeFromArchive(url)
            page(url, httpFallback: httpFallback)
        case .history(let url):
            manager.takeFromArchive(url)
            page(url)
        case .savedBookmark(let url):
            page(url)
        case .search(let query), .suggestion(let query):
            page(Library.shared.searchEngine.searchURL(query), search: true)
        case .searchOn(let url):
            page(url, search: true)
            if let searchedSite, !manager.isPrivate { SiteSearches.searched(searchedSite) }
        case .switchTo(let id):
            // A tab Open in Split View would offer comes over; one in another split stays there, its page opened here.
            guard let tab = manager.tab(with: id) else { return }
            if manager.beside(.tab(id), current, growing: true) != nil {
                controller.openBeside(.tab(id), current, growing: true)
            } else if let url = tab.url {
                page(url)
            }
        case .bookmark(let id):
            guard let bookmark = Library.shared.bookmark(id) else { return }
            // As its own Open in Split View; one in a split stays there, its page opened here.
            if manager.beside(.pinned(id), current, growing: true) != nil {
                controller.openBeside(.pinned(id), current, growing: true)
            } else {
                page(bookmark.pageURL)
            }
        case .action, .links, .note, .omnibox, .switchToMini:
            return
        }
    }

    func runAction(_ id: String) {
        if DebugRecording.isRecording() {
            let name = DebugTrace.sanitizeActionName(id) ?? "command"
            let isPrivate = controller?.tabManager.isPrivate ?? false
            DebugRecording.record(.action, "command-bar \(name)", site: controller?.selectedTab?.url?.host(), isPrivate: isPrivate)
        }
        guard let controller else { return }
        switch id {
        case "import": ImportWindowController.show()
        case "export": DataExport.show(in: controller)
        case "passwords": PasswordsWindowController.show()
        case "clear-cache": controller.confirmClearCache()
        case "clear-cookies": controller.confirmClearCookies()
        case "feedback": Feedback.show(in: controller)
        case "report": ProblemReport.show(in: controller)
        case "history": HistoryPage.open(in: controller)
        case "archive": ArchivePage.open(in: controller)
        case "bookmarks": BookmarksPage.open(in: controller)
        case "bookmark-page": controller.bookmarkPage(nil)
        case "site-controls": controller.showSiteControls(nil)
        case "settings": SettingsPage.open(CommandRanker.settingsPane(for: typed), in: controller)
        case "show-headless": Headless.showWindow()
        case "give-ai": if let tab = controller.tabManager.selectedTab { controller.giveToAIApps(tab) }
        case "take-back-ai": if let tab = controller.tabManager.selectedTab { AgentControl.shared.takeBack(tab.id) }
        case "take-back-all-ai": AgentControl.shared.takeBackAll()
        // The page and window commands do what the menu bar's items of the same name do.
        case "pin": if let tab = controller.tabManager.selectedTab { controller.save(tab, request: .quick) }
        case "pin-to-folder": if let tab = controller.tabManager.selectedTab { controller.save(tab, request: .picker) }
        case "unpin": if let tab = controller.tabManager.selectedTab { controller.toggleSavedState(of: tab) }
        case "favorite": controller.addToFavorites(nil)
        case "separate": controller.closeSplitView(nil)
        case "split":
            if let tab = controller.tabManager.selectedTab, let other = CommandRanker.splitPartner(for: tab, in: controller.tabManager) {
                controller.openBeside(.tab(other.id), tab)
            }
        case "close-others": controller.closeOtherTabs(nil)
        case "capture": controller.capture.begin()
        case "close-below": controller.closeTabsBelow(nil)
        case "reopen": controller.reopenClosedTab(nil)
        case "new-space": controller.newSpace(nil)
        default:
            // A developer tool does what its menu item does.
            if let tool = DeveloperTool(commandID: id) { tool.run(in: controller); return }
            if let size = PageSizes.size(commandID: id) { controller.setPageSize(size.size); return }
            if id.hasPrefix("space:"), let space = UUID(uuidString: String(id.dropFirst(6))), Library.shared.space(space) != nil {
                controller.tabManager.switchToSpace(space)
            } else if id.hasPrefix("move:"), let space = UUID(uuidString: String(id.dropFirst(5))), Library.shared.space(space) != nil,
                      let tab = controller.tabManager.selectedTab, tab.bookmarkID == nil {
                controller.moveToSpaceWithToast(tab, spaceID: space)
            }
        }
    }

    /// A coarse command-bar action kind, never any typed text, result title or page address.
    private static func actionName(for kind: CommandResult.Kind) -> String {
        switch kind {
        case .open: "open"
        case .search, .suggestion, .searchOn: "search"
        case .switchTo: "switch-to-tab"
        case .switchToMini: "switch-to-mini"
        case .bookmark: "open-pinned"
        case .history: "open-history"
        case .savedBookmark: "open-bookmark"
        case .links: "open-links"
        case .action(let id): DebugTrace.sanitizeActionName(id) ?? "command"
        case .note: "note"
        case .omnibox: "omnibox"
        }
    }
}

#if DEBUG
extension CommandBarController {
    func debugEnter(_ modifiers: NSEvent.ModifierFlags = []) { commit(modifiers: modifiers) }

    /// Return on a result, as if it were the row chosen.
    func debugActivate(_ result: CommandResult) { activate(result, modifiers: []) }

    var debugFetcher: SuggestionFetcher { fetcher }

    /// Suggestions arriving a moment after the last letter, as the engine's do.
    func debugSuggest(_ list: [String]) {
        suggestions = list
        mergeArrived(source: "suggestions")
    }

    /// `barrows <path>`: the chip, what's typed, the hint and each row.
    var debugState: [String: Any] {
        ["chip": chip.isHidden ? "" : chipLabel.stringValue, "typed": typed, "field": field.stringValue, "keyword": keyword?.keyword ?? "",
         "hint": hint.isHidden ? "" : hint.stringValue, "selected": selectedIndex,
         "rows": results.map { result in
             ["title": result.title, "detail": result.detail, "action": result.actionLabel(inSplit: mode == .split), "kind": String(describing: result.kind),
              "runs": result.titleRuns.map { "\($0.range.location)+\($0.range.length) \($0.styles.map(\.rawValue).sorted())" }] as [String: Any]
         }]
    }

    /// Backspace in the field, as the key would press it.
    func debugBackspace() {
        guard let editor = field.currentEditor() as? NSTextView else { return }
        if !control(field, textView: editor, doCommandBy: #selector(NSResponder.deleteBackward(_:))) { editor.deleteBackward(nil) }
    }

    var debugResults: [CommandResult] { results }

    /// `text` into the field as ⌘V puts it, without the clipboard.
    func debugPaste(_ text: String) {
        guard let editor = field.currentEditor() as? NSTextView else { return }
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.setString(text, forType: .string)
        field.onPaste?(text)
        editor.selectAll(nil)
        editor.readSelection(from: board, type: .string)
    }

    func debugType(_ text: String) {
        field.stringValue = text
        field.currentEditor()?.selectedRange = NSRange(location: (text as NSString).length, length: 0)
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification))
    }

    /// `bardrag`: drags the bar by its edge; `ending` releases.
    func debugDrag(_ dx: CGFloat, _ dy: CGFloat, ending: Bool) {
        guard isMovable else { return }
        if dragStart == nil { beginDrag() }
        drag(by: NSPoint(x: dx, y: dy))
        if ending { endDrag() }
    }

    /// `barreset`: as a double-click on the edge.
    func debugResetPosition() { if isMovable { resetPosition() } }

    var debugPanelFrame: NSRect { panel.frame }
    var debugPanel: FloatingPanelView { panel }
    /// Its corners, and its glass and field in it.
    var debugFieldPlaces: (radius: CGFloat, icon: NSRect, text: NSRect) { (panel.radius, fieldIcon.frame, field.frame) }

    /// Typing lands in the field: its editor has the window's keyboard.
    var debugFieldHasKeys: Bool { field.currentEditor().map { field.window?.firstResponder === $0 } ?? false }

    /// Tab in the field, as the key would press it.
    func debugTabKey() {
        guard let editor = field.currentEditor() as? NSTextView else { return }
        _ = control(field, textView: editor, doCommandBy: #selector(NSResponder.insertTab(_:)))
    }

    /// The field's key monitor, for a test that replaces a selected completion.
    func debugLetterWillReplaceCompletion(_ event: NSEvent) { letterWillReplaceCompletion(event) }
    /// Esc in the field, as the key would press it.
    func debugEscape() {
        guard let editor = field.currentEditor() as? NSTextView else { dismiss(); return }
        _ = control(field, textView: editor, doCommandBy: #selector(NSResponder.cancelOperation(_:)))
    }
}
#endif

/// Dims the page under a floating panel; clicking it dismisses the panel.
final class ScrimView: ColorView {
    var onClick: (() -> Void)?

    init(dims: Bool = true) {
        super.init(color: dims ? Tokens.Color.scrim : nil)
        layer?.cornerRadius = Tokens.Radius.card
        layer?.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError() }

    override func mouseDown(with event: NSEvent) { onClick?() }
    override var mouseDownCanMoveWindow: Bool { false }

    /// Clicks pass through while it fades out.
    private var isLeaving = false
    override func hitTest(_ point: NSPoint) -> NSView? { isLeaving ? nil : super.hitTest(point) }

    /// Fades in from its current opacity, reversing a fade-out instead of flashing. `evenFromKeyboard`: fade even from
    /// a key (a sheet), unlike the command bar. `animated` false: shown at once.
    func show(evenFromKeyboard: Bool = false, animated: Bool = true) {
        isLeaving = false
        let shown = layer?.presentation()?.opacity
        Tokens.Motion.withoutAnimation { alphaValue = animated ? shown.map { CGFloat($0) } ?? 0 : 1 }
        guard animated else { layer?.removeAnimation(forKey: "opacity"); return }
        Tokens.Motion.fadeBackdrop(self, entering: true, evenFromKeyboard: evenFromKeyboard)
    }

    /// `evenFromKeyboard`: it fades with something that leaves even from a key (a sheet), rather than going at once
    /// with the command bar.
    func hide(evenFromKeyboard: Bool = false) {
        isLeaving = true
        Tokens.Motion.fadeBackdrop(self, entering: false, evenFromKeyboard: evenFromKeyboard) {
            if self.isLeaving { self.removeFromSuperview() }
        }
    }
}

/// An image view that passes presses through.
final class PassiveImageView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// Snap guides for a dragged command bar: a vertical line at the default center and a horizontal one at its top, each
/// shown only while snapped.
final class CommandBarGuides: NSView {
    private let vertical = CALayer()
    private let horizontal = CALayer()
    var color: NSColor = Tokens.Color.textTertiary { didSet { refreshColor() } }
    private var x: CGFloat?
    private var y: CGFloat?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        for line in [vertical, horizontal] {
            line.opacity = 0
            line.cornerRadius = Tokens.Metric.hairline / 2
            layer?.addSublayer(line)
        }
        refreshColor()
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        refreshColor()
    }

    private func refreshColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let line = cgColor(color.withAlphaComponent(0.7))
            Tokens.Motion.withoutAnimation { [vertical, horizontal].forEach { $0.backgroundColor = line } }
        }
    }

    /// In overlay coordinates; nil fades that line out.
    func show(x: CGFloat?, y: CGFloat?) {
        if let x { self.x = x }
        if let y { self.y = y }
        place()
        CATransaction.begin()
        CATransaction.setAnimationDuration(Tokens.Motion.snap.duration)
        CATransaction.setAnimationTimingFunction(Tokens.Motion.snap.timing)
        vertical.opacity = x == nil ? 0 : 1
        horizontal.opacity = y == nil ? 0 : 1
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        place()
    }

    private func place() {
        let inset = Tokens.Space.x2, line = Tokens.Metric.hairline
        Tokens.Motion.withoutAnimation {
            if let x { vertical.frame = NSRect(x: floor(x), y: inset, width: line, height: max(0, bounds.height - inset * 2)) }
            if let y { horizontal.frame = NSRect(x: inset, y: floor(y), width: max(0, bounds.width - inset * 2), height: line) }
        }
    }
}
