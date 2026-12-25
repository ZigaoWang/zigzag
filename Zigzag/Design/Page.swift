import AppKit

// Zigzag's page design, shared by its built-in pages (History in HTML, Settings in AppKit) and meant for its other
// surfaces too: one plain surface, the title in the app's voice at the top left, the search field and
// actions at the top right, quiet rows under it. The values live in `Tokens.Page` and `Tokens.Color`; the HTML pages
// get them from `PageStyle`, generated at serve time, so the two can't drift.

// MARK: - Native

/// The top left of a page: its title in the app's voice, large and light, as the sidebar names a space.
final class PageTitleView: NSView {
    /// Medium's space name: a page keeps its size whatever size the sidebar is.
    private static let size = Tokens.Sidebar.scaled(26, for: .medium)
    private let label = Label("", font: Tokens.Font.voice(size), color: Tokens.Color.textPrimary)
    private var written = ""
    /// The width the title needs at its full size, and the size it's drawn at.
    private var naturalWidth: CGFloat = 0
    private var shownSize = PageTitleView.size

    var title: String {
        get { written }
        set {
            written = newValue
            show(at: Self.size)
            naturalWidth = label.textWidth
            setAccessibilityLabel(newValue); needsLayout = true
        }
    }

    private func show(at size: CGFloat) {
        shownSize = size
        label.attributedStringValue = Tokens.Font.voiceText(written, size: size)
    }

    init(_ title: String) {
        super.init(frame: .zero)
        addSubview(label)
        self.title = title
        setAccessibilityElement(false)
        label.setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }

    /// The width it needs.
    var fittingWidth: CGFloat { naturalWidth }

    override func layout() {
        super.layout()
        // A title longer than the room, as in a longer language, steps down in size, to 70% at most, rather than being cut.
        if shownSize != Self.size { show(at: Self.size) }
        while bounds.width > 0, shownSize > Self.size * 0.7, label.inkWidth > bounds.width - Label.inset { show(at: shownSize - 1) }
        label.frame = NSRect(x: -Label.inset, y: label.centeredY(in: bounds.height),
                             width: max(0, bounds.width + Label.inset), height: label.lineHeight)
    }
}

/// A page's header bar: something at the left (the title), controls at the right (search, buttons), on the page's
/// surface, with a hairline under it once the page scrolls under it.
final class PageHeader: NSView {
    var leading: NSView? {
        didSet { oldValue?.removeFromSuperview(); leading.map { addSubview($0) }; needsLayout = true }
    }
    /// Right to left in reading order: the last one sits at the right edge.
    var trailing: [NSView] = [] {
        didSet {
            oldValue.forEach { if !trailing.contains($0) { $0.removeFromSuperview() } }
            trailing.forEach { if $0.superview !== self { addSubview($0) } }
            // A page's search is the outlined pill, like the buttons beside it.
            trailing.compactMap { $0 as? FilledField }.forEach { $0.isOutlined = true; $0.isPill = true }
            needsLayout = true
        }
    }
    /// Where the content starts and ends across the bar, so the header lines up with what's under it.
    var contentFrame: (minX: CGFloat, maxX: CGFloat) = (0, 0) { didSet { needsLayout = true } }
    /// The hairline under the bar, shown while something has scrolled under it.
    var showsEdge = false { didSet { edge.isHidden = !showsEdge } }
    private let edge = ColorView(color: Tokens.Color.separator)

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        edge.isHidden = true
        addSubview(edge)
    }

    required init?(coder: NSCoder) { fatalError() }

    nonisolated override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = cgColor(Tokens.Color.surface) }

    override func layout() {
        super.layout()
        let h = Tokens.Page.controlHeight, y = Tokens.Page.headerTop
        var right = contentFrame.maxX
        // The title keeps the room it needs; a search field gives way first, down to a usable width.
        let titleNeeds = (leading as? PageTitleView)?.fittingWidth ?? 0
        let others = trailing.filter { !$0.isHidden && !($0 is FilledField) }.map { Self.width(of: $0) + Tokens.Space.x2 }.reduce(0, +)
        for view in trailing.reversed() where !view.isHidden {
            var wanted = Self.width(of: view)
            if view is FilledField {
                // Less the gap after the search and the one before the title.
                let spare = contentFrame.maxX - contentFrame.minX - others - titleNeeds - Tokens.Space.x2 * 2
                wanted = max(min(wanted, spare), Self.minimumSearchWidth)
            }
            let width = min(wanted, max(0, right - contentFrame.minX))
            view.frame = NSRect(x: right - width, y: y, width: width, height: h)
            right = view.frame.minX - Tokens.Space.x2
        }
        leading?.frame = NSRect(x: contentFrame.minX, y: y, width: max(0, right - Tokens.Space.x2 - contentFrame.minX), height: h)
        edge.frame = NSRect(x: 0, y: bounds.height - Tokens.Metric.hairline, width: bounds.width, height: Tokens.Metric.hairline)
    }

    private static let minimumSearchWidth: CGFloat = 160

    private static func width(of view: NSView) -> CGFloat {
        if view is FilledField { return Tokens.Page.searchWidth }
        if let button = view as? TextButton { return ceil(button.fittingWidth) }
        if let pill = view as? PillButton { return pill.fittingWidth }
        let size = view.fittingSize
        return size.width > 0 ? size.width : view.intrinsicContentSize.width
    }
}

extension Label {
    /// A group's heading on a page ("Tabs", "Browsing data"): quiet gray, the same as a section's label in the
    /// sidebar or a panel, over the group with room above it in place of a line.
    static func groupHeading(_ text: String) -> Label { section(text) }
}

/// A row in a list of places (Settings' sections): a symbol and a name, a soft fill of the accent when chosen, the
/// hover fill under the pointer. With little room it's just the symbol.
class ListItem: InteractiveView {
    private let icon = NSImageView()
    private let label: Label
    /// Quiet text at the trailing end: how many are in it.
    private let count = Label("", font: Tokens.Font.body(), color: Tokens.Color.textTertiary)
    let title: String
    var detail: String {
        get { count.stringValue }
        set { count.stringValue = newValue; count.isHidden = newValue.isEmpty || isCompact; needsLayout = true }
    }
    /// Off where the list draws one selection that glides between its places (`SelectionGlide`): the chosen item
    /// then shows only its accent symbol.
    var drawsSelection = true { didSet { stateDidChange(animated: false) } }
    var isCompact = false {
        didSet {
            label.isHidden = isCompact
            count.isHidden = isCompact || count.stringValue.isEmpty
            toolTip = isCompact ? title : nil
            needsLayout = true
        }
    }

    init(title: String, symbol: String) {
        self.title = title
        label = Label(title, font: Tokens.Font.row(), color: Tokens.Color.textPrimary)
        super.init(frame: .zero)
        pressScales = true
        layer?.cornerRadius = Tokens.Radius.row
        layer?.cornerCurve = .continuous
        // Monochrome outline symbols in a favicon's slot, as the sidebar's rows have them.
        icon.image = Tokens.Symbol.image(symbol, size: Self.symbolSize(symbol))
        icon.imageScaling = .scaleNone
        count.alignment = .right
        count.isHidden = true
        [icon, label, count].forEach { addSubview($0) }
        setAccessibilityRole(.button)
        setAccessibilityLabel(title)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// The widest a symbol's ink may run; a wider one (translate) is drawn smaller to match the others.
    private static let widestInk: CGFloat = 20

    private static func symbolSize(_ symbol: String) -> CGFloat {
        let width = Tokens.Symbol.inkSize(symbol, size: Tokens.Symbol.row).width
        return width > widestInk ? floor(Tokens.Symbol.row * widestInk / width) : Tokens.Symbol.row
    }

    override func layout() {
        super.layout()
        let side = Tokens.Metric.favicon
        if isCompact {
            icon.frame = NSRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        } else {
            // The symbol's ink, not its box, starts at the row's inset, so it lines up with text above and below.
            icon.frame = NSRect(x: Tokens.Page.rowInset - 1, y: (bounds.height - side) / 2, width: side, height: side)
            let x = icon.frame.maxX + Tokens.Space.x2 + 1 - Label.inset
            let countWidth = count.isHidden ? 0 : count.inkWidth + Label.inset * 2
            count.frame = NSRect(x: bounds.width - Tokens.Page.rowInset + Label.inset - countWidth, y: count.centeredY(in: bounds.height),
                                 width: countWidth, height: count.lineHeight)
            let end = count.isHidden ? bounds.width - Tokens.Space.x2 : count.frame.minX - Tokens.Space.x2
            label.frame = NSRect(x: x, y: label.centeredY(in: bounds.height), width: max(0, end - x), height: label.lineHeight)
        }
    }

    override func stateDidChange(animated: Bool) {
        let accent = Brand.Theme.for(self).accent
        let fill: NSColor? = isSelected ? (drawsSelection ? accent.withAlphaComponent(isPressed ? Tokens.Color.selectionPressedAlpha : Tokens.Color.selectionAlpha) : nil)
            : isPressed ? Tokens.Color.pressedFill : isHovered ? Tokens.Color.hoverFill : nil
        layer?.set(backgroundColor: fill.map { cgColor($0) }, animated: animated && !isHovered)
        icon.contentTintColor = isSelected ? accent : Tokens.Color.icon
    }
}

/// One selection that glides between a list's places or a filter's segments, instead of each lighting on its own:
/// a soft fill of the accent, `Radius.row`, moved with `Motion.glide` in `Motion.highlightGlide`. Put it behind the
/// items; a change from the keyboard, or with Reduce Motion, lands at once.
final class SelectionGlide: ColorView {
    var tint: NSColor? { didSet { color = tint?.withAlphaComponent(Tokens.Color.selectionAlpha) } }

    init(radius: CGFloat = Tokens.Radius.row) {
        super.init(color: nil)
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Moves to `frame`; `animated` when the choice was made with the pointer.
    func move(to frame: NSRect, animated: Bool) {
        isHidden = frame.isEmpty
        if animated && !Tokens.Motion.isFromKey && frame.width > 0 && self.frame.width > 0 {
            Tokens.Motion.glide(self, to: frame, duration: Tokens.Motion.highlightGlide, timing: Tokens.Motion.easeOut)
        } else {
            layer?.removeAnimation(forKey: "glide")
            Tokens.Motion.withoutAnimation { self.frame = frame }
        }
    }
}

// MARK: - HTML

/// Makes text safe to put in a page Zigzag builds, in one place, so a page never has its own list of entities that
/// drifts from the next. The caller says where the text goes: between tags, or inside an attribute's quotes.
nonisolated enum HTMLEscape {
    /// Where the escaped text sits in the page.
    enum Context: Equatable, Sendable {
        /// Between tags. `&`, `<` and `>` would end the text or open markup; quotes are only text there.
        case text
        /// Inside an attribute's quotes, single or double. Those three and the quotes that would end the value.
        case attribute
    }

    /// `text` with the characters that would end `context` as entities, in one pass so an `&` is never escaped twice.
    static func escape(_ text: String, in context: Context) -> String {
        var out = ""
        out.reserveCapacity(text.utf8.count)
        for character in text {
            switch character {
            case "&": out += "&amp;"
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "\"" where context == .attribute: out += "&quot;"
            case "'" where context == .attribute: out += "&#39;"
            default: out.append(character)
            }
        }
        return out
    }

    /// `text` between tags.
    static func text(_ text: String) -> String { escape(text, in: .text) }

    /// `text` inside an attribute's quotes, single or double.
    static func attribute(_ text: String) -> String { escape(text, in: .attribute) }
}

/// A count's words for a page whose script counts for itself: a text for each plural form a language can have, `{n}`
/// where the number goes. The script picks among them as the catalog would ("3 страницы", "21 страница").
nonisolated enum PageCount {
    static func forms(_ text: (Int) -> String) -> [String: String] {
        // 1, 3 and 5 take the three forms Russian and Polish have; the last is a number no translation holds.
        ["one": 1, "few": 3, "many": 5, "other": 1_000_000_007].mapValues { number in
            // As written in the sentence, with the language's digit grouping ("1,000,000,007"), or plain where it has none.
            text(number).replacingOccurrences(of: String.localizedStringWithFormat("%lld", number), with: "{n}")
                .replacingOccurrences(of: String(number), with: "{n}")
        }
    }

    /// `counted(forms, n)`, with the page's `fill`.
    static let script = """
    const plural = new Intl.PluralRules(document.documentElement.lang);
    const counted = (forms, n) => fill(forms[plural.select(n)] ?? forms.other, { n });
    """
}

/// Fills the `%TOKEN%` placeholders of a page template in one pass. Tokens are read only from the template, never from
/// a value already put in, so a name that contains `%TITLE%` stays text instead of becoming markup.
nonisolated enum PageTemplate {
    /// Replaces each `%TOKEN%` present in `values`; an unknown token and a percent sign that isn't a token stay as they are.
    static func fill(_ template: String, with values: [String: String]) -> String {
        var out = ""
        out.reserveCapacity(template.count)
        var index = template.startIndex
        while index < template.endIndex {
            if template[index] == "%" {
                var end = template.index(after: index)
                while end < template.endIndex, isTokenCharacter(template[end]) { end = template.index(after: end) }
                if end > template.index(after: index), end < template.endIndex, template[end] == "%",
                   let value = values[String(template[template.index(after: index)..<end])] {
                    out += value
                    index = template.index(after: end)
                    continue
                }
            }
            out.append(template[index])
            index = template.index(after: index)
        }
        return out
    }

    private static func isTokenCharacter(_ character: Character) -> Bool {
        ("A"..."Z").contains(character) || character == "_"
    }
}

/// The same design for Zigzag's HTML pages: the tokens as CSS custom properties for light and dark, in the space's
/// accent, and the shared parts (the title with its wordmark, the search field, buttons, a menu). The parts take text
/// already escaped by `HTMLEscape`, for where it will sit.
@MainActor
enum PageStyle {
    /// A `<style>` body: the variables, then the shared parts. Put a page's own rules after it.
    static func css(theme: Brand.Theme) -> String {
        // Zigzag's own Reduce motion (Settings › Appearance) as well as the Mac's.
        variables(theme: theme) + components + "@media (prefers-reduced-motion: reduce) { \(reduced) }\n"
            + (Tokens.Motion.reduceMotion ? reduced + "\n" : "")
    }

    /// With Reduce Motion nothing moves: menus only cross-fade, a turning chevron and the header's shadow change at once.
    private static let reduced = ":root { --motion-move: 0ms; } .menu.open { animation-name: menu-fade; } "
        + ".menu.closing:not(.open) { animation-name: menu-fade-out; } .menu.open, .menu.closing:not(.open) { animation-duration: var(--motion-crossfade); } "
        + ".page-header { transition: none; }"

    /// Motion's roles in CSS, so a page's transitions run on the app's clocks and curve.
    private static var motion: [String] {
        let ms = { (t: TimeInterval) in "\(Int((t * 1000).rounded()))ms" }
        return ["--motion-state: \(ms(Tokens.Motion.state))", "--motion-enter: \(ms(Tokens.Motion.enter))", "--motion-exit: \(ms(Tokens.Motion.exit))",
                "--motion-crossfade: \(ms(Tokens.Motion.crossfade))", "--motion-move: var(--motion-state)", "--ease-out: cubic-bezier(.23, 1, .32, 1)"]
    }

    /// The wordmark and title, for the page's header; `text` escaped for between tags.
    static func title(_ text: String) -> String {
        #"<div class="page-title"><h1>"# + text + "</h1></div>"
    }

    /// The search field: a magnifying glass, then the input; `placeholder` escaped for inside an attribute's quotes.
    static func search(id: String, placeholder: String) -> String {
        #"<label class="search"><svg width="14" height="14" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.1" stroke-linecap="round" aria-hidden="true"><circle cx="7" cy="7" r="5"/><path d="M11 11l3.5 3.5"/></svg>"#
            + #"<input id="\#(id)" type="search" placeholder="\#(placeholder)" aria-label="\#(placeholder)" autocomplete="off" autofocus></label>"#
    }

    /// `icon(url)` for a page's script: the site's icon, or the globe where there's none. One in a single ink is drawn
    /// for light and for dark, and the page takes the other as its look changes. Uses the page's `el`.
    static let iconScript = """
    const icon = (url, lazy) => {
      const picture = el('picture'), dark = el('source'), img = new Image(), address = '\(HistoryPage.scheme)://icon/?u=' + encodeURIComponent(url);
      dark.media = '(prefers-color-scheme: dark)'; dark.srcset = address + '&dark=1';
      img.alt = ''; if (lazy) img.loading = 'lazy';
      img.onerror = () => picture.replaceWith(el('span', 'dot'));
      picture.append(dark, img); img.src = address;
      return picture;
    };
    """

    /// The colors alone, both looks: what a page already open takes when its space's color or the contrast changes.
    static func recolor(theme: Brand.Theme) -> String {
        ":root { \(colors(theme: theme, .aqua)) } @media (prefers-color-scheme: dark) { :root { \(colors(theme: theme, .darkAqua)) } }"
    }

    private static func color(_ color: NSColor, _ appearance: NSAppearance.Name) -> String {
        var out = "transparent"
        NSAppearance(named: appearance)?.performAsCurrentDrawingAppearance {
            guard let c = color.usingColorSpace(.sRGB) else { return }
            let (r, g, b) = (Int(round(c.redComponent * 255)), Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
            out = c.alphaComponent >= 1 ? String(format: "#%02x%02x%02x", r, g, b) : "rgba(\(r),\(g),\(b),\(String(format: "%.3g", c.alphaComponent)))"
        }
        return out
    }

    private static func px(_ value: CGFloat) -> String { "\(Int(value))px" }

    /// The colors' tokens for one appearance, as `variables` writes them: for a page that takes another's.
    static func colors(theme: Brand.Theme, _ name: NSAppearance.Name) -> String {
        tokenColors(theme: theme).map { "--\($0.0): \(color($0.1, name));" }.joined(separator: " ")
    }

    /// The tokens alone, for a page with its own look that borrows a control or two.
    static func variables(theme: Brand.Theme) -> String {
        func block(_ name: NSAppearance.Name) -> String { colors(theme: theme, name) }
        let page = Tokens.Page.self, radius = Tokens.Radius.self, size = Tokens.TypeSize.self
        return variables(metrics: page, radius: radius, size: size, block: block)
    }

    private static func tokenColors(theme: Brand.Theme) -> [(String, NSColor)] {
        typealias C = Tokens.Color
        return [
            ("accent", theme.accent), ("on-accent", theme.onAccent), ("mark", theme.mark),
            ("bg", C.surface), ("text", C.textPrimary), ("muted", C.textSecondary), ("faint", C.textTertiary), ("icon", C.icon),
            ("hover", C.hoverFill), ("pressed", C.pressedFill), ("highlight", C.highlight), ("field", C.fieldFill), ("line", C.separator),
            ("group", C.surfaceGroup), ("group-edge", C.surfaceGroupEdge),
            ("panel", C.panelBackground), ("panel-wash", C.panelWash), ("panel-edge", C.panelEdge), ("panel-shadow", C.panelShadow), ("destructive", C.destructive),
            ("control", C.controlFill), ("control-hover", C.controlHover), ("control-pressed", C.controlPressed), ("control-edge", C.controlEdge),
            ("control-shadow", C.controlShadow), ("primary", C.primaryFill), ("primary-hover", C.primaryHover), ("primary-pressed", C.primaryPressed),
            ("on-primary", C.onPrimary),
        ]
    }

    private static func variables(metrics page: Tokens.Page.Type, radius: Tokens.Radius.Type, size: Tokens.TypeSize.Type,
                                  block: (NSAppearance.Name) -> String) -> String {
        let metrics = ([
            "--gutter: \(px(page.gutter))", "--header-top: \(px(page.headerTop))", "--header-bottom: \(px(page.headerBottom))",
            "--control-height: \(px(page.controlHeight))", "--max: \(px(page.maxWidth))", "--row: \(px(page.rowHeight))", "--row-gap: \(px(Tokens.Metric.rowGap))",
            "--row-inset: \(px(page.rowInset))", "--wordmark: \(px(page.wordmarkHeight))", "--search: \(px(page.searchWidth))",
            "--radius-small: \(px(radius.small))", "--radius-control: \(px(radius.control))", "--radius-field: \(px(radius.field))", "--radius-row: \(px(radius.row))",
            "--radius-panel: \(px(radius.group))", "--radius-float: \(px(radius.panel))", "--small: \(px(size.small))", "--label: \(px(size.label))", "--body: \(px(size.body))", "--heading: \(px(size.heading))",
            "--empty-mark: \(px(Tokens.EmptyState.markWidth))", "--empty-mark-opacity: \(Tokens.EmptyState.markOpacity)",
            "--empty-gap: \(px(Tokens.EmptyState.markGap))", "--empty-action-gap: \(px(Tokens.EmptyState.actionGap))",
            "--empty-width: \(px(Tokens.EmptyState.textWidth))", "--no-match-top: \(px(Tokens.EmptyState.noMatchTop))",
            "--selection: \(Int(Tokens.Color.selectionAlpha * 100))%", "--group-gap: \(px(page.groupGap))",
            "--row-text: \(px(size.row))", "--title: \(px(size.title))", "--favicon: \(px(Tokens.Metric.favicon))",
            "--control-text: \(px(size.body))", "--focus: \(Int(Tokens.Color.focusAlpha * 100))%",
            "--disabled: \(Tokens.Opacity.disabled)", "--space-1: \(px(Tokens.Space.x1))", "--space-2: \(px(Tokens.Space.x2))", "--space-3: \(px(Tokens.Space.x3))", "--space-4: \(px(Tokens.Space.x4))", "--space-5: \(px(Tokens.Space.x5))",
            "--space-6: \(px(Tokens.Space.x6))", "--space-8: \(px(Tokens.Space.x8))",
            "--panel-blur: \(px(Tokens.Shadow.panelRadius))", "--panel-drop: \(px(Tokens.Shadow.panelDrop))",
        ] + motion).joined(separator: "; ")
        return """
        :root { color-scheme: light dark; \(metrics); \(block(.aqua)) }
        @media (prefers-color-scheme: dark) { :root { \(block(.darkAqua)) } }
        @media (max-width: \(px(page.narrowWidth))) { :root { --gutter: \(px(page.narrowGutter)); } }

        """
    }

    private static let components = """
    * { box-sizing: border-box; }
    html, body { margin: 0; background: var(--bg); color: var(--text); font: var(--body)/1.4 -apple-system, BlinkMacSystemFont, sans-serif;
                 -webkit-font-smoothing: antialiased; -webkit-user-select: none; cursor: default; }
    ::selection { background: color-mix(in srgb, var(--accent) 30%, transparent); }
    button { appearance: none; border: 0; background: none; color: inherit; font: inherit; padding: 0; cursor: default; }
    picture { display: contents; }
    .empty #emptyText { max-width: var(--empty-width); margin: 0 auto; text-wrap: balance; overflow-wrap: anywhere; }
    /* Keyboard focus: a ring in the accent just outside the control, never the system's blue. */
    :focus-visible { outline: 2px solid color-mix(in srgb, var(--accent) var(--focus), transparent); outline-offset: 2px; }

    /* The header: the title at the left, the search field and actions at the right, the page under it. */
    .page-header { position: sticky; top: 0; z-index: 4; background: var(--bg); box-shadow: 0 1px 0 transparent; transition: box-shadow var(--motion-state) var(--ease-out); }
    .page-header.scrolled { box-shadow: 0 1px 0 var(--line); }
    .page-header > .inner { max-width: calc(var(--max) + 2 * var(--gutter)); margin: 0 auto; display: flex; flex-wrap: wrap; align-items: center;
                            gap: 8px; padding: var(--header-top) var(--gutter) var(--header-bottom); }
    .page-title { display: flex; align-items: center; gap: 12px; min-height: var(--control-height); margin-right: auto; min-width: 0; }
    /* In the control height's line, as PageTitleView sets it, so the header is as tall as the native pages'; 1px up
       sets its capitals on the search field's middle, as Label.centeredY does. Room below, taken back by the margin,
       keeps descenders out of the clip the ellipsis needs. */
    .page-title h1 { font-size: 26px; font-weight: 300; letter-spacing: -0.023em; line-height: var(--control-height); position: relative; top: -1px;
                     margin: 0 0 calc(-1 * var(--space-2)); padding-bottom: var(--space-2); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }

    /* A page's search: the outlined pill, white with a hairline edge and a faint shadow, the accent's ring while typing. */
    /* Controls keep 1px more under their words than over them: flex centers the line box, and the system font draws its
       capitals a little under that box's middle (Label.centeredY), so this sets them in the middle as the app's own. */
    .search { display: flex; align-items: center; gap: 4px; background: var(--control); border-radius: calc(var(--control-height) / 2); padding: 0 14px 1px 10px;
              height: var(--control-height); width: var(--search); max-width: 100%; box-shadow: inset 0 0 0 1px var(--control-edge), 0 0.5px 1.5px var(--control-shadow); }
    .search:focus-within { box-shadow: inset 0 0 0 1.5px color-mix(in srgb, var(--accent) var(--focus), transparent); }
    .search svg { flex: none; width: 16px; padding: 1px; color: var(--faint); }
    .search input { flex: 1; min-width: 0; border: 0; outline: 0; background: none; color: var(--text); font: inherit; caret-color: var(--accent);
                    -webkit-user-select: text; padding: 0 0 0 2px; }
    .search input::placeholder { color: var(--faint); }
    .search input::-webkit-search-cancel-button { display: none; }
    @media (max-width: 520px) { .search { order: 3; width: 100%; } }

    /* A pill button (PillButton): the secondary look, white with a hairline edge and a faint shadow. `.quiet` shows a
       fill only under the pointer; `.prominent` is the primary, filled with the space's accent, one per page. Hover and press are
       instant; hover lightens the primary, press darkens, never scales. */
    .button { height: var(--control-height); padding: 0 14px 1px; border-radius: calc(var(--control-height) / 2); background: var(--control); color: var(--text);
              box-shadow: inset 0 0 0 1px var(--control-edge), 0 0.5px 1.5px var(--control-shadow); font-size: var(--control-text);
              font-weight: 400; white-space: nowrap; display: inline-flex; align-items: center; justify-content: center; text-decoration: none; }
    .button:hover, .button[aria-expanded="true"] { background: var(--control-hover); }
    .button:active { background: var(--control-pressed); }
    .button.quiet { background: none; box-shadow: none; padding: 0 var(--space-3) 1px; }
    .button.quiet:hover, .button.quiet[aria-expanded="true"] { background: var(--hover); }
    .button.quiet:active { background: var(--pressed); }
    .button.prominent { background: var(--accent); color: var(--on-accent); box-shadow: none; }
    .button.prominent:hover { background: color-mix(in srgb, var(--accent) 80%, white); }
    .button.prominent:active { background: color-mix(in srgb, var(--accent) 78%, black); }
    .button:disabled { opacity: var(--disabled); }

    /* A menu, drawn as Zigzag's menus are (MenuPanel): a solid panel with a hairline edge and the one panel shadow,
       body-size items, a soft gray row under the pointer. It arrives with a quick fade from a touch smaller. */
    .menu { position: absolute; right: 0; top: calc(100% + var(--space-1)); z-index: 5; min-width: 200px; padding: var(--space-1); border-radius: var(--radius-float);
            background: var(--panel); box-shadow: 0 0 0 1px var(--panel-edge), 0 var(--panel-drop) var(--panel-blur) var(--panel-shadow); display: none;
            transform-origin: top right; }
    /* In from 96% in 180ms, out toward 98% in 120ms, as MenuPanel (Motion.enter, exit). */
    .menu.open { display: block; animation: menu-in var(--motion-enter) var(--ease-out); }
    .menu.closing:not(.open) { display: block; pointer-events: none; animation: menu-out var(--motion-exit) var(--ease-out) forwards; }
    @keyframes menu-in { from { opacity: 0; transform: scale(.96); } }
    @keyframes menu-out { to { opacity: 0; transform: scale(.98); } }
    @keyframes menu-fade { from { opacity: 0; } }
    @keyframes menu-fade-out { to { opacity: 0; } }
    .menu [role="menuitem"] { display: block; width: 100%; text-align: left; height: var(--control-height); padding: 0 var(--row-inset) 1px; border-radius: var(--radius-row);
                              font-size: var(--body); }
    .menu [role="menuitem"]:hover, .menu [role="menuitem"]:focus-visible { background: var(--highlight); outline: none; }
    .menu [role="menuitem"]:active { background: var(--pressed); }
    .menu [role="menuitem"].destructive { color: var(--destructive); }
    .menu hr { border: 0; height: 1px; background: var(--line); margin: var(--space-1) var(--space-3); }

    """
}
