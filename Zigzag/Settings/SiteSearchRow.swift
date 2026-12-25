import AppKit

/// A site in Settings › Search's site lists: its icon in a soft tile, its name over its domain, and what you type to
/// search it (its keyword, then Tab) at the row's end. The whole row opens its Edit sheet, and its right-click menu
/// has Edit and Delete. A site that's off says Off there, its name in quieter text.
final class SiteSearchRow: InteractiveView, FoldRow {
    let siteName: String
    private let hover = FoldStyle.hoverShape()
    private let tile = ColorView(color: Tokens.Color.fieldFill)
    private let icon = NSImageView()
    private let title: Label
    private let detail: Label
    private let keyword: KeyCap
    private let tab = KeyCap("Tab")
    private let off = Label(String(localized: "Off", comment: "At the end of a site's row in Settings › Search when it isn't searched with Tab."),
                            font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
    private let words: String
    private let deleteAsks: Bool
    private let delete: (NSView) -> Void
    private let keywordText: String

    static let tileSide = Tokens.Space.x7Height
    private static let iconSide = Tokens.Metric.favicon
    private static let lineGap: CGFloat = 2
    private let pad = Tokens.Page.groupPad

    /// The address shown under a site's name: its host without www, or the site itself when the host is only its
    /// search's (s.taobao.com, search.bilibili.com).
    static func shownDomain(of template: String) -> String {
        let host = (URL(string: template.replacingOccurrences(of: "%s", with: "q"))?.host() ?? "").lowercased()
        let labels = host.split(separator: ".")
        if let first = labels.first, ["www", "s", "so", "search", "find"].contains(first), let domain = SiteSearches.domain(of: host) { return domain }
        return host
    }

    /// `deleteAsks` when Delete asks before deleting.
    init(name: String, domain: String, keyword: String, home: URL, isOn: Bool, words: String, deleteAsks: Bool = false,
         open: @escaping (NSView) -> Void, delete: @escaping (NSView) -> Void) {
        siteName = name
        title = Label(name, font: Tokens.Font.row(), color: isOn ? Tokens.Color.textPrimary : Tokens.Color.textSecondary)
        detail = Label(domain, font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
        self.keyword = KeyCap(keyword)
        keywordText = keyword
        self.words = [name, domain, keyword, words].joined(separator: " ")
        self.deleteAsks = deleteAsks
        self.delete = delete
        super.init(frame: NSRect(x: 0, y: 0, width: 492, height: Tokens.Page.groupRowHeight))
        tile.layer?.cornerRadius = FoldStyle.hoverRadius
        tile.layer?.cornerCurve = .continuous
        icon.image = FaviconStore.shared.cachedIcon(for: home) ?? Tokens.Symbol.image("globe", size: Tokens.Symbol.inline)
        icon.imageScaling = icon.image?.isTemplate == true ? .scaleNone : .scaleProportionallyUpOrDown
        icon.contentTintColor = Tokens.Color.icon
        [title, detail].forEach { $0.lineBreakMode = .byTruncatingTail }
        self.keyword.isHidden = !isOn
        tab.isHidden = !isOn
        off.isHidden = isOn
        [hover, tile, icon, title, detail, self.keyword, tab, off].forEach(addSubview)
        onClick = { [weak self] _ in if let self { open(self) } }
        onRightClick = { [weak self] _ in self?.actionsMenu() }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(String(localized: "Edit \(name)", comment: "VoiceOver name of a site's row in Settings › Search: opens its Edit sheet. The placeholder is the site's name."))
        setAccessibilityHelp(isOn ? String(localized: "Type \(keyword), then press Tab", comment: "Tooltip of a site's keyword in Settings › Search › Site Search. The placeholder is the keyword, like yt.") : off.stringValue)
        stateDidChange(animated: false)
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Its right-click menu: Edit… as a click does, then Delete.
    func actionsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.addItem(SidebarMenus.Item(String(localized: "Edit…", comment: "Item in the menu of a site's row in Settings › Search: opens its Edit sheet.")) { [weak self] in
            _ = self?.accessibilityPerformPress()
        })
        menu.addItem(.separator())
        let title = deleteAsks ? String(localized: "Delete…", comment: "Item in the menu of a site you added in Settings › Search: asks, then deletes it.") : SiteSearchSheet.deleteTitle
        menu.addItem(SidebarMenus.Item(title, destructive: true) { [weak self] in
            if let self { self.delete(self) }
        })
        return menu
    }

    nonisolated override var isFlipped: Bool { true }

    var searchText: String { words }

    /// Where its text starts, past the tile: the hairline over the next row starts there too.
    var textInset: CGFloat { pad + Self.tileSide + Tokens.Space.x3 }

    func height(for width: CGFloat) -> CGFloat {
        max(Tokens.Page.groupRowHeight, Tokens.Page.groupRowPad * 2 + title.lineHeight + Self.lineGap + detail.lineHeight)
    }

    override func layout() {
        super.layout()
        hover.frame = bounds.insetBy(dx: FoldStyle.hoverInset, dy: FoldStyle.hoverInset)
        let side = Self.tileSide
        tile.frame = NSRect(x: pad, y: round((bounds.height - side) / 2), width: side, height: side)
        let iconSide = Self.iconSide
        icon.frame = NSRect(x: tile.frame.midX - iconSide / 2, y: tile.frame.midY - iconSide / 2, width: iconSide, height: iconSide)
        // The end: Off, or the keyword then Tab, ending on the page's right edge.
        var right = bounds.width - pad
        if off.isHidden {
            let tabSize = tab.intrinsicContentSize, keySize = keyword.intrinsicContentSize
            tab.frame = NSRect(x: right - tabSize.width, y: round((bounds.height - tabSize.height) / 2), width: tabSize.width, height: tabSize.height)
            keyword.frame = NSRect(x: tab.frame.minX - Tokens.Space.x1 - keySize.width, y: tab.frame.minY, width: keySize.width, height: keySize.height)
            right = keyword.frame.minX
        } else {
            let width = off.inkWidth + Label.inset * 2
            off.frame = NSRect(x: right - width + Label.inset, y: off.centeredY(in: bounds.height), width: width, height: off.lineHeight)
            right = off.frame.minX
        }
        // Name over domain, the pair centered in the row.
        let x = textInset - Label.inset
        let width = max(0, right - Tokens.Space.x4 - textInset) + Label.inset * 2
        let block = title.lineHeight + Self.lineGap + detail.lineHeight
        let top = round((bounds.height - block) / 2)
        title.frame = NSRect(x: x, y: top, width: width, height: title.lineHeight)
        detail.frame = NSRect(x: x, y: title.frame.maxY + Self.lineGap, width: width, height: detail.lineHeight)
    }

    override func stateDidChange(animated: Bool) {
        hover.color = isHovered || isPressed ? (isPressed ? Tokens.Color.pressedFill : Tokens.Color.hoverFill) : nil
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        stateDidChange(animated: false)
    }

    #if DEBUG
    var debugTrailing: String { off.isHidden ? "\(keywordText) Tab" : off.stringValue }
    #endif
}
