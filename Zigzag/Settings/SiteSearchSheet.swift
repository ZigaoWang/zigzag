import AppKit

/// Settings › Search: adds a site to search with Tab, or edits one. The address can be any page of the site's results
/// for "zigzag", pasted as it is; a line under the fields shows what the shortcut will do, or what's wrong. A
/// learned site or one of Zigzag's own, changed, is saved with yours in its place; only switched on or off, it stays
/// where it is.
enum SiteSearchSheet {
    enum Site {
        case new
        case custom(CustomSiteSearch)
        case learned(LearnedSiteSearch)
        case builtIn(SiteSearch)
    }

    /// `delete` asks before deleting a site you added, over `host`; a learned site is removed at once.
    @discardableResult
    static func show(_ site: Site, in host: NSView, delete: ((CustomSiteSearch) -> Void)? = nil) -> FormSheet {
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
        let name = FilledField(placeholder: String(localized: "Name", comment: "Placeholder of the name field in the sheet that adds a site to Site Search in Settings › Search."))
        let shortcut = FilledField(placeholder: "yt")
        let address = FilledField(placeholder: "https://example.com/search?q=zigzag")
        name.stringValue = start.name
        shortcut.stringValue = start.keyword
        address.stringValue = start.template
        let toggle = Toggle(isOn: isOn)
        let note = NSTextField.dialogText(help, font: Tokens.Font.detail())
        weak var presented: FormSheet?
        toggle.onChange = { _ in presented?.revalidate() }

        func typed() -> CustomSiteSearch {
            CustomSiteSearch(id: start.id, name: name.stringValue, keyword: shortcut.stringValue,
                             template: SiteSearches.template(pasted: address.stringValue) ?? address.stringValue, isEnabled: toggle.isOn)
        }
        /// Only switched on or off: nothing to save in its place.
        func unchanged() -> Bool {
            let now = typed()
            return !isNew && now.name.trimmingCharacters(in: .whitespacesAndNewlines) == start.name
                && now.keyword.trimmingCharacters(in: .whitespacesAndNewlines) == start.keyword && SiteSearches.template(now.template) == start.template
        }

        var rows: [FormSheet.Row] = [
            .init(label: String(localized: "Name", comment: "Label of the name field in the sheet that adds a site to Site Search in Settings › Search."), view: name),
            .init(label: String(localized: "Shortcut", comment: "Label of the field in the sheet that adds or edits a site in Settings › Search: what you type in the address bar before Tab to search the site, like yt."), view: shortcut),
            .init(label: String(localized: "Search address", comment: "A setting in Settings › Search, shown when the search engine is Custom."), view: address),
        ]
        if !isNew {
            rows.append(.init(label: String(localized: "Search with Tab", comment: "Label of the switch in the sheet that edits a site in Settings › Search: whether typing its shortcut, then Tab, searches it."), view: toggle))
        }
        rows.append(.init(label: nil, view: note, height: 0))

        let sheet = FormSheet.show(in: host,
            title: isNew ? String(localized: "Add a Site", comment: "Title of the sheet that adds a site to Site Search in Settings › Search.")
                : String(localized: "Edit Site", comment: "Title of the sheet that changes a site you added to Site Search in Settings › Search."),
            symbol: "magnifyingglass",
            rows: rows,
            confirmTitle: isNew ? String(localized: "Add", comment: "Button that adds the site, in the sheet that adds a site to Site Search.")
                : String(localized: "Save", comment: "Button that saves the site, in the sheet that changes a site in Site Search."),
            canConfirm: {
                if unchanged() {
                    say(preview(start), in: note, error: false, sheet: presented)
                    shortcut.isInvalid = false
                    address.isInvalid = false
                    return true
                }
                let now = typed()
                let problem = SiteSearches.problem(name: now.name, keyword: now.keyword, template: now.template, editing: start.id, replacing: replacing)
                let word = now.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                // Said once there's something to say about: an empty field just holds the button.
                let error: String? = switch problem {
                case .keywordTaken(let other): String(localized: "“\(word)” is already the shortcut for \(other).",
                                                      comment: "In the sheet that adds a site in Settings › Search, when another site has the shortcut typed. The placeholders are the shortcut and that site's name, like YouTube.")
                case .spaceInKeyword: String(localized: "A shortcut is one word, with no spaces.", comment: "In the sheet that adds a site in Settings › Search, when the shortcut typed has a space.")
                case .keywordTooShort where !word.isEmpty:
                    String(localized: "A shortcut has at least two letters.", comment: "In the sheet that adds a site in Settings › Search, when the shortcut typed is one letter.")
                case .invalidTemplate where !address.stringValue.trimmingCharacters(in: .whitespaces).isEmpty:
                    String(localized: "Search the site for zigzag and paste the address of the results, or put %s where the words go.",
                           comment: "In the sheet that adds a site in Settings › Search, when the address can't search. Keep zigzag and %s as they are: they're typed in the address.")
                default: nil
                }
                shortcut.isInvalid = { if case .keywordTaken = problem { true } else { problem == .spaceInKeyword } }()
                address.isInvalid = problem == .invalidTemplate && error != nil
                say(error ?? (problem == nil ? preview(now) : help), in: note, error: error != nil, sheet: presented)
                return problem == nil
            }) { confirmed in
                guard confirmed else { return }
                if unchanged() {
                    switch site {
                    case .learned(let learned): SiteSearches.setEnabled(toggle.isOn, learned: learned.domain)
                    case .builtIn(let builtIn): SiteSearches.setOn(toggle.isOn, builtIn: builtIn.id)
                    case .custom(let custom): SiteSearches.setEnabled(toggle.isOn, custom: custom.id)
                    case .new: break
                    }
                    return
                }
                SiteSearches.save(typed(), replacing: replacing)
            }
        presented = sheet
        if case .new = site {} else if let icon = FaviconStore.shared.cachedIcon(for: start.home ?? URL(string: "https://example.com")!) {
            sheet.header.setImage(icon)
        }
        // Delete a site you added, after asking; remove a learned one. Zigzag's own are switched off instead.
        let leading: (String, () -> Void)? = switch site {
        case .custom(let custom): delete.map { delete in
            (String(localized: "Delete", comment: "Button of the sheet that deletes a site from Site Search in Settings › Search."), { delete(custom) })
        }
        case .learned(let learned):
            (String(localized: "Remove", comment: "Button in the sheet that changes a site learned from your searches, in Settings › Search › Site Search: forgets the site."),
             { SiteSearches.removeLearned(learned.domain) })
        default: nil
        }
        if let (title, action) = leading {
            let button = PillButton(title: title, style: .quiet)
            button.isDestructive = true
            button.onClick = { [weak sheet] _ in
                sheet?.close()
                action()
            }
            sheet.leadingButtons = [button]
        }
        return sheet
    }

    /// What the shortcut will do, in a sentence.
    private static func preview(_ site: CustomSiteSearch) -> String {
        let keyword = site.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let domain = SiteSearches.domain(ofTemplate: site.template) ?? site.home?.host() ?? ""
        return String(localized: "Typing \(keyword), Tab, then cats searches \(domain) for cats.",
                      comment: "Under the fields of the sheet that adds or edits a site in Settings › Search: what its shortcut does. The placeholders are the shortcut, like yt, and the site's domain, like youtube.com. Translate cats, both times, as any short everyday search.")
    }

    private static func say(_ text: String, in note: NSTextField, error: Bool, sheet: FormSheet?) {
        guard note.stringValue != text || (note.textColor == Tokens.Color.destructive) != error else { return }
        note.stringValue = text
        note.textColor = error ? Tokens.Color.destructive : Tokens.Color.textSecondary
        sheet?.needsLayout = true
    }

    private static var help: String {
        String(localized: "Search the site for zigzag, then paste the address of the results here.",
               comment: "Under the fields of the sheet that adds a site in Settings › Search. Keep zigzag as it is: it's what to search the site for.")
    }
}
