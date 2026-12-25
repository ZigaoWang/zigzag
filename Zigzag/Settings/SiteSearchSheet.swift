import AppKit

/// Settings › Search: adds a site to search with Tab, or edits one, the same sheet for every list. The address is any
/// page of the site's results, pasted as it is: the words in it are found and shown as a "search term" pill. Under
/// the fields, the address bar as it will look: the shortcut, Tab and the search term, then the site it searches.
enum SiteSearchSheet {
    enum Site {
        case new
        case custom(CustomSiteSearch)
        case learned(LearnedSiteSearch)
        case builtIn(SiteSearch)
    }

    /// The sheet's width: room for a web address.
    static let width: CGFloat = 560

    /// An everyday search, shown in the example and in the address of a site being edited.
    static var exampleWords: String {
        String(localized: "cats", comment: "An everyday search shown as an example in the sheet that edits a site in Settings › Search: in the address bar example and in the site's address. Keep it one short word.")
    }

    /// The word for deleting a site, on the sheet's button and in the row's menu.
    static var deleteTitle: String {
        String(localized: "Delete", comment: "Button of the sheet that deletes a site from Site Search in Settings › Search.")
    }

    /// Deletes a site: one you added after asking over `host` (`ask` stands in for that), any other at once. A learned
    /// one is learned again when you search there; Zigzag's own come back with Restore.
    static func delete(_ site: Site, in host: NSView, ask: ((CustomSiteSearch) -> Void)? = nil) {
        switch site {
        case .custom(let custom):
            if let ask { return ask(custom) }
            ConfirmSheet.show(in: host, title: String(localized: "Delete “\(custom.name)” from Site Search?", comment: "Title of the sheet that deletes a site from Site Search in Settings › Search. The placeholder is its name."),
                              message: String(localized: "Its shortcut no longer searches it from the address bar.", comment: "Message of the sheet that deletes a site from Site Search in Settings › Search."),
                              confirmTitle: deleteTitle, destructive: true) { confirmed in
                if confirmed { SiteSearches.remove(custom.id) }
            }
        case .learned(let learned): SiteSearches.removeLearned(learned.domain)
        case .builtIn(let builtIn): SiteSearches.delete(builtIn: builtIn.id)
        case .new: break
        }
    }

    /// `ask` stands in for the question before deleting a site you added.
    @discardableResult
    static func show(_ site: Site, in host: NSView, ask: ((CustomSiteSearch) -> Void)? = nil) -> FormSheet {
        let start: CustomSiteSearch
        let replacing: SiteSearches.Replacing?
        let isOn: Bool
        switch site {
        case .new: (start, replacing, isOn) = (CustomSiteSearch(name: "", keyword: "", template: ""), nil, true)
        case .custom(let custom): (start, replacing, isOn) = (custom, nil, custom.isEnabled)
        case .learned(let learned): (start, replacing, isOn) = (learned.asCustom, .learned(learned.domain), learned.isEnabled)
        case .builtIn(let builtIn):
            (start, replacing, isOn) = (CustomSiteSearch(name: builtIn.name, keyword: builtIn.keyword, template: builtIn.template), .builtIn(builtIn.id), SiteSearches.isOn(builtIn.id))
        }
        let isNew = if case .new = site { true } else { false }
        let example = exampleWords
        let name = FilledField(placeholder: String(localized: "Name", comment: "Placeholder of the name field in the sheet that adds a site to Site Search in Settings › Search."))
        let shortcut = FilledField(placeholder: "yt")
        let address = AddressField()
        name.stringValue = start.name
        shortcut.stringValue = start.keyword
        // A site's address as a page of its results, for the example's words: no %s to make sense of.
        address.field.stringValue = start.template.replacingOccurrences(of: "%s", with: example)
        let toggle = Toggle(isOn: isOn)
        let preview = SearchExample()
        let error = NSTextField.dialogText("", font: Tokens.Font.detail())
        error.textColor = Tokens.Color.destructive
        weak var presented: FormSheet?
        toggle.onChange = { _ in presented?.revalidate() }

        func detected() -> SiteSearches.Detected? {
            isNew ? SiteSearches.detect(address.field.stringValue) : SiteSearches.detect(address.field.stringValue, editing: start.template, shownWith: example)
        }
        func typed() -> CustomSiteSearch {
            CustomSiteSearch(id: start.id, name: name.stringValue, keyword: shortcut.stringValue,
                             template: detected()?.template ?? address.field.stringValue, isEnabled: toggle.isOn)
        }
        /// Only switched on or off: nothing else to save.
        func unchanged() -> Bool {
            let now = typed()
            return !isNew && now.name.trimmingCharacters(in: .whitespacesAndNewlines) == start.name
                && now.keyword.trimmingCharacters(in: .whitespacesAndNewlines) == start.keyword && SiteSearches.template(now.template) == start.template
        }

        var rows: [FormSheet.Row] = [
            .init(label: String(localized: "Name", comment: "Label of the name field in the sheet that adds a site to Site Search in Settings › Search."), view: name),
            .init(label: String(localized: "Shortcut", comment: "Label of the field in the sheet that adds or edits a site in Settings › Search: what you type in the address bar before Tab to search the site, like yt."), view: shortcut),
            .init(label: String(localized: "Search address", comment: "A setting in Settings › Search, shown when the search engine is Custom."), view: address, height: 0),
        ]
        if !isNew {
            rows.append(.init(label: String(localized: "Search with Tab", comment: "Label of the switch in the sheet that edits a site in Settings › Search: whether typing its shortcut, then Tab, searches it."), view: toggle))
        }
        let previewRow = rows.count
        rows.append(.init(label: nil, view: preview, height: 0))
        let errorRow = rows.count
        rows.append(.init(label: nil, view: error, height: 0, isHidden: true))

        let sheet = FormSheet.show(in: host,
            title: isNew ? String(localized: "Add a Site", comment: "Title of the sheet that adds a site to Site Search in Settings › Search.")
                : String(localized: "Edit Site", comment: "Title of the sheet that changes a site you added to Site Search in Settings › Search."),
            symbol: "magnifyingglass",
            rows: rows,
            confirmTitle: isNew ? String(localized: "Add", comment: "Button that adds the site, in the sheet that adds a site to Site Search.")
                : String(localized: "Save", comment: "Button that saves the site, in the sheet that changes a site in Site Search."),
            width: width,
            canConfirm: {
                let found = detected()
                address.show(found)
                presented?.needsLayout = true
                let now = typed()
                let problem = unchanged() ? nil : SiteSearches.problem(name: now.name, keyword: now.keyword, template: now.template, editing: start.id, replacing: replacing)
                let word = now.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                let pasted = !address.field.stringValue.trimmingCharacters(in: .whitespaces).isEmpty
                // Said once there's something to say about: an empty field just holds the button.
                let message: String? = switch problem {
                case .keywordTaken(let other): String(localized: "“\(word)” is already the shortcut for \(other).",
                                                      comment: "In the sheet that adds a site in Settings › Search, when another site has the shortcut typed. The placeholders are the shortcut and that site's name, like YouTube.")
                case .spaceInKeyword: String(localized: "A shortcut is one word, with no spaces.", comment: "In the sheet that adds a site in Settings › Search, when the shortcut typed has a space.")
                case .keywordTooShort where !word.isEmpty:
                    String(localized: "A shortcut has at least two letters.", comment: "In the sheet that adds a site in Settings › Search, when the shortcut typed is one letter.")
                case .invalidTemplate where pasted:
                    String(localized: "This address doesn’t show where the search words go. Search the site, then copy the address of the results page.",
                           comment: "In the sheet that adds a site in Settings › Search, when the pasted address can't be used to search.")
                default: nil
                }
                shortcut.isInvalid = { if case .keywordTaken = problem { true } else { problem == .spaceInKeyword } }()
                address.field.isInvalid = problem == .invalidTemplate && message != nil
                error.stringValue = message ?? ""
                presented?.setHidden(message == nil, forRow: errorRow)
                // The example once there's a shortcut and an address to show.
                let shows = message == nil && !word.isEmpty && found != nil
                preview.show(shortcut: word, template: now.template)
                presented?.setHidden(!shows, forRow: previewRow)
                return problem == nil
            }) { confirmed in
                guard confirmed else { return }
                let now = typed()
                switch site {
                case .new: SiteSearches.save(now)
                case .custom(let custom):
                    // Saving it whole is refused while another site has its shortcut.
                    if unchanged() { SiteSearches.setEnabled(toggle.isOn, custom: custom.id) } else { SiteSearches.save(now) }
                case .learned(let learned):
                    if !unchanged() { SiteSearches.editLearned(learned.domain, name: now.name, keyword: now.keyword, template: now.template, isEnabled: now.isEnabled) }
                    SiteSearches.setEnabled(toggle.isOn, learned: learned.domain)
                case .builtIn(let builtIn):
                    if !unchanged() { SiteSearches.editBuiltIn(builtIn.id, name: now.name, keyword: now.keyword, template: now.template) }
                    SiteSearches.setOn(toggle.isOn, builtIn: builtIn.id)
                }
            }
        presented = sheet
        sheet.revalidate()
        if !isNew, let home = start.home, let icon = FaviconStore.shared.cachedIcon(for: home) { sheet.header.setImage(icon) }
        // Delete in the same place in every list, and Reset once one of Zigzag's own is changed.
        var leading: [(String, Bool, () -> Void)] = []
        if !isNew { leading.append((deleteTitle, true, { [weak host] in if let host { delete(site, in: host, ask: ask) } })) }
        if case .builtIn(let builtIn) = site, SiteSearches.isEdited(builtIn: builtIn.id) {
            leading.append((String(localized: "Reset to Default", comment: "Button in the sheet that edits one of Zigzag's own sites in Settings › Search, once it's changed: puts its name, shortcut and address back."), false,
                            { SiteSearches.resetBuiltIn(builtIn.id) }))
        }
        sheet.leadingButtons = leading.map { title, destructive, action in
            let button = PillButton(title: title, style: .quiet)
            button.isDestructive = destructive
            button.onClick = { [weak sheet] _ in
                sheet?.close()
                action()
            }
            return button
        }
        return sheet
    }
}

/// The search address field, and under it how to fill it: two steps while it's empty, then the address with its
/// search words marked as a "search term" pill.
final class AddressField: NSView, FormSheetSizing {
    let field = FilledField(placeholder: "https://www.youtube.com/results?search_query=\(SiteSearchSheet.exampleWords)")
    private let guide = NSTextField.dialogText(String(localized: "1. Search the site for anything.\n2. Copy the address of the results page and paste it here.",
                                                      comment: "Under the address field of the sheet that adds a site in Settings › Search: how to fill it, in two numbered steps on two lines."),
                                               font: Tokens.Font.figures(Tokens.TypeSize.label))
    private let before = Label("", font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
    private let pill = Pill()
    private let after = Label("", font: Tokens.Font.detail(), color: Tokens.Color.textSecondary)
    private var detected: SiteSearches.Detected?

    init() {
        super.init(frame: .zero)
        before.lineBreakMode = .byTruncatingHead
        after.lineBreakMode = .byTruncatingTail
        [field, guide, before, pill, after].forEach(addSubview)
        show(nil)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }

    func show(_ found: SiteSearches.Detected?) {
        detected = found
        guide.isHidden = found != nil
        [before, pill, after].forEach { $0.isHidden = found == nil }
        before.stringValue = found?.before ?? ""
        after.stringValue = found?.after ?? ""
        needsLayout = true
    }

    private var lineGap: CGFloat { Tokens.Space.x2 }

    func height(for width: CGFloat) -> CGFloat {
        let below = detected == nil ? guide.wrappedHeight(width + Label.inset * 2) : Pill.height
        return Tokens.Metric.controlHeight + lineGap + below
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        field.frame = NSRect(x: 0, y: 0, width: width, height: Tokens.Metric.controlHeight)
        let y = field.frame.maxY + lineGap
        guide.frame = NSRect(x: -Label.inset, y: y, width: width + Label.inset * 2, height: guide.wrappedHeight(width + Label.inset * 2))
        // Before the words, cut at its start when long, so the part that names the words stays.
        let pillWidth = pill.intrinsicContentSize.width
        let afterWidth = min(after.inkWidth + Label.inset * 2, max(0, width * 0.3))
        let beforeWidth = min(before.inkWidth + Label.inset * 2, max(0, width - pillWidth - afterWidth - Tokens.Space.x1 * 2 + Label.inset * 2))
        let textY = y + before.centeredY(in: Pill.height)
        before.frame = NSRect(x: -Label.inset, y: textY, width: beforeWidth, height: before.lineHeight)
        pill.frame = NSRect(x: before.frame.maxX - Label.inset + Tokens.Space.x1, y: y, width: pillWidth, height: Pill.height)
        after.frame = NSRect(x: pill.frame.maxX + Tokens.Space.x1 - Label.inset, y: textY, width: afterWidth, height: after.lineHeight)
    }

    /// "search term", where the words go.
    final class Pill: NSView {
        static let height: CGFloat = Tokens.Space.x5
        private let label = Label(String(localized: "search term", comment: "In the sheet that adds a site in Settings › Search: marks where in the site's address your search words go. Lowercase, like part of an address."),
                                  font: .systemFont(ofSize: Tokens.TypeSize.label, weight: .medium), color: Tokens.Color.textPrimary)

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.cornerRadius = Pill.height / 2
            layer?.cornerCurve = .continuous
            addSubview(label)
        }

        required init?(coder: NSCoder) { fatalError() }
        nonisolated override var isFlipped: Bool { true }
        override var intrinsicContentSize: NSSize { NSSize(width: ceil(label.inkWidth) + Tokens.Space.x2 * 2, height: Pill.height) }

        override func layout() {
            super.layout()
            label.frame = NSRect(x: Tokens.Space.x2 - Label.inset, y: label.centeredY(in: bounds.height), width: ceil(label.inkWidth) + Label.inset * 2, height: label.lineHeight)
        }

        override func updateLayer() {
            let accent = Brand.Theme.for(self).accent
            layer?.backgroundColor = cgColor(accent.withAlphaComponent(0.16))
            label.textColor = accent
        }
        override var wantsUpdateLayer: Bool { true }
    }
}

/// The address bar as it will look: the shortcut and Tab as keys, the search term pill, then an arrow to the site's
/// icon and domain. On a quiet card as wide as the form.
final class SearchExample: NSView, FormSheetSizing {
    private var keys: [KeyCap] = []
    private var keyTexts: [String] = []
    private let words = AddressField.Pill()
    private let arrow = NSImageView()
    private let icon = NSImageView()
    private let domain = Label("", font: Tokens.Font.body(), color: Tokens.Color.textSecondary)
    private static let height: CGFloat = Tokens.Space.x12

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.cornerRadius = Tokens.Radius.field
        layer?.cornerCurve = .continuous
        arrow.image = Tokens.Symbol.image("arrow.right", size: Tokens.Symbol.inline)
        arrow.imageScaling = .scaleNone
        arrow.contentTintColor = Tokens.Color.textSecondary
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.contentTintColor = Tokens.Color.icon
        [words, arrow, icon, domain].forEach(addSubview)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { fatalError() }
    nonisolated override var isFlipped: Bool { true }
    func height(for width: CGFloat) -> CGFloat { Self.height }
    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() { layer?.backgroundColor = cgColor(Tokens.Color.fieldFill) }

    func show(shortcut: String, template: String) {
        let host = URL(string: template.replacingOccurrences(of: "%s", with: "q"))?.host() ?? ""
        let shown = SiteSearchRow.shownDomain(of: template)
        if keyTexts != [shortcut, "Tab"] {
            keys.forEach { $0.removeFromSuperview() }
            keyTexts = [shortcut, "Tab"]
            keys = keyTexts.map { KeyCap($0) }
            keys.forEach(addSubview)
        }
        domain.stringValue = shown
        icon.image = URL(string: "https://\(host)").flatMap { FaviconStore.shared.cachedIcon(for: $0) } ?? Tokens.Symbol.image("globe", size: Tokens.Symbol.inline)
        icon.imageScaling = icon.image?.isTemplate == true ? .scaleNone : .scaleProportionallyUpOrDown
        setAccessibilityLabel(String(localized: "Typing \(shortcut) and Tab, then a search term, searches \(shown).",
                                     comment: "VoiceOver reading of the example in the sheet that edits a site in Settings › Search. The placeholders are the shortcut and the site's domain."))
        needsLayout = true
    }

    override func layout() {
        super.layout()
        let mid = bounds.height / 2
        var x = Tokens.Space.x3
        for key in keys {
            let size = key.intrinsicContentSize
            key.frame = NSRect(x: x, y: round(mid - size.height / 2), width: size.width, height: size.height)
            x = key.frame.maxX + Tokens.Space.x1
        }
        x += Tokens.Space.x1
        let pillSize = words.intrinsicContentSize
        words.frame = NSRect(x: x, y: round(mid - pillSize.height / 2), width: pillSize.width, height: pillSize.height)
        x = words.frame.maxX + Tokens.Space.x3
        let glyph = Tokens.Symbol.inline
        arrow.frame = NSRect(x: x, y: round(mid - glyph / 2), width: glyph, height: glyph)
        x = arrow.frame.maxX + Tokens.Space.x3
        let side = Tokens.Metric.favicon
        icon.frame = NSRect(x: x, y: round(mid - side / 2), width: side, height: side)
        x = icon.frame.maxX + Tokens.Space.x2
        domain.frame = NSRect(x: x - Label.inset, y: domain.centeredY(in: bounds.height), width: max(0, bounds.width - x - Tokens.Space.x3) + Label.inset * 2, height: domain.lineHeight)
    }
}
