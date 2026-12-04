import AppKit

/// Searching one site straight from the address bar: type the start of its name ("you", "git"), press Tab, and
/// what you type next searches that site.
struct SiteSearch: Equatable {
    /// A built-in's first key ("youtube"), or `custom:` and the ID of a site you added.
    let id: String
    let name: String
    /// What you might type to mean it: its name, its address, short forms.
    let keys: [String]
    /// The search address, with `%s` where the query goes.
    let template: String
    let home: URL
    /// The chip's color, from the site's own.
    let color: NSColor

    init(id: String? = nil, name: String, keys: [String], template: String, home: URL, color: NSColor) {
        self.id = id ?? keys[0]
        self.name = name
        self.keys = keys
        self.template = template
        self.home = home
        self.color = color
    }

    static func == (a: SiteSearch, b: SiteSearch) -> Bool { a.id == b.id }

    var isCustom: Bool { id.hasPrefix(CustomSiteSearch.idPrefix) }

    var isLearned: Bool { id.hasPrefix(LearnedSiteSearch.idPrefix) }

    func url(for query: String) -> URL? {
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: "&+=?#"))) ?? query
        return URL(string: template.replacingOccurrences(of: "%s", with: encoded))
    }

    /// The keyword Settings shows: the shortest of its keys that isn't an address or two words.
    var keyword: String { keys.filter { !$0.contains(".") && !$0.contains(" ") }.min { $0.count < $1.count } ?? keys[0] }

    private static func hex(_ v: UInt32) -> NSColor { Tokens.Color.hex(v) }

    /// The sites Tab searches: the built-ins left on, then the ones you added, then the ones you searched on
    /// (`SiteSearches`).
    static var all: [SiteSearch] {
        builtIn.filter { SiteSearches.isOn($0.id) } + SiteSearches.custom.filter(\.isEnabled).map(\.site)
            + SiteSearches.learned.filter(\.isEnabled).map(\.site)
    }

    /// Zigzag's own, most used first: when two match what you've typed, the earlier one wins.
    static let builtIn: [SiteSearch] = [
        SiteSearch(name: "YouTube", keys: ["youtube", "youtube.com", "yt"], template: "https://www.youtube.com/results?search_query=%s", home: URL(string: "https://www.youtube.com")!, color: hex(0xFF0033)),
        SiteSearch(name: "GitHub", keys: ["github", "github.com", "gh"], template: "https://github.com/search?q=%s&type=repositories", home: URL(string: "https://github.com")!, color: hex(0x24292F)),
        SiteSearch(name: "AvoidXray", keys: ["avoidxray", "avoidxray.com", "axr"], template: "https://avoidxray.com/search?q=%s", home: URL(string: "https://avoidxray.com")!, color: hex(0xD8352B)),
        SiteSearch(name: "Google", keys: ["google", "google.com"], template: "https://www.google.com/search?q=%s", home: URL(string: "https://www.google.com")!, color: hex(0x4285F4)),
        SiteSearch(name: "Google Drive", keys: ["drive", "google drive", "drive.google.com", "gdrive"], template: "https://drive.google.com/drive/search?q=%s", home: URL(string: "https://drive.google.com")!, color: hex(0x1FA463)),
        SiteSearch(name: "Gmail", keys: ["gmail", "gmail.com", "mail.google.com"], template: "https://mail.google.com/mail/u/0/#search/%s", home: URL(string: "https://mail.google.com")!, color: hex(0xEA4335)),
        SiteSearch(name: "Wikipedia", keys: ["wikipedia", "wikipedia.org", "wiki"], template: "https://en.wikipedia.org/w/index.php?search=%s", home: URL(string: "https://en.wikipedia.org")!, color: hex(0x3A3A3A)),
        SiteSearch(name: "Claude", keys: ["claude", "claude.ai"], template: "https://claude.ai/new?q=%s", home: URL(string: "https://claude.ai")!, color: hex(0xD97757)),
        SiteSearch(name: "ChatGPT", keys: ["chatgpt", "chatgpt.com", "gpt"], template: "https://chatgpt.com/?q=%s", home: URL(string: "https://chatgpt.com")!, color: hex(0x10A37F)),
        SiteSearch(name: "Perplexity", keys: ["perplexity", "perplexity.ai"], template: "https://www.perplexity.ai/search?q=%s", home: URL(string: "https://www.perplexity.ai")!, color: hex(0x1F8A8A)),
        SiteSearch(name: "Reddit", keys: ["reddit", "reddit.com"], template: "https://www.reddit.com/search/?q=%s", home: URL(string: "https://www.reddit.com")!, color: hex(0xFF4500)),
        SiteSearch(name: "X", keys: ["x.com", "twitter", "twitter.com"], template: "https://x.com/search?q=%s", home: URL(string: "https://x.com")!, color: hex(0x111111)),
        SiteSearch(name: "Google Maps", keys: ["maps", "google maps", "maps.google.com"], template: "https://www.google.com/maps/search/%s", home: URL(string: "https://www.google.com/maps")!, color: hex(0x34A853)),
        SiteSearch(name: "Google Images", keys: ["images", "google images"], template: "https://www.google.com/search?tbm=isch&q=%s", home: URL(string: "https://images.google.com")!, color: hex(0x4285F4)),
        SiteSearch(name: "Amazon", keys: ["amazon", "amazon.com"], template: "https://www.amazon.com/s?k=%s", home: URL(string: "https://www.amazon.com")!, color: hex(0xFF9900)),
        SiteSearch(name: "Stack Overflow", keys: ["stackoverflow", "stack overflow", "stackoverflow.com", "so"], template: "https://stackoverflow.com/search?q=%s", home: URL(string: "https://stackoverflow.com")!, color: hex(0xF48024)),
        SiteSearch(name: "MDN", keys: ["mdn", "developer.mozilla.org"], template: "https://developer.mozilla.org/en-US/search?q=%s", home: URL(string: "https://developer.mozilla.org")!, color: hex(0x1B1B1B)),
        SiteSearch(name: "npm", keys: ["npm", "npmjs.com"], template: "https://www.npmjs.com/search?q=%s", home: URL(string: "https://www.npmjs.com")!, color: hex(0xCB3837)),
        SiteSearch(name: "Apple Developer", keys: ["apple developer", "developer.apple.com"], template: "https://developer.apple.com/search/?q=%s", home: URL(string: "https://developer.apple.com")!, color: hex(0x1D1D1F)),
        SiteSearch(name: "Spotify", keys: ["spotify", "open.spotify.com"], template: "https://open.spotify.com/search/%s", home: URL(string: "https://open.spotify.com")!, color: hex(0x1DB954)),
        SiteSearch(name: "Bilibili", keys: ["bilibili", "bilibili.com", "bili"], template: "https://search.bilibili.com/all?keyword=%s", home: URL(string: "https://www.bilibili.com")!, color: hex(0x00A1D6)),
        SiteSearch(name: "IMDb", keys: ["imdb", "imdb.com"], template: "https://www.imdb.com/find/?q=%s", home: URL(string: "https://www.imdb.com")!, color: hex(0xF5C518)),
        SiteSearch(name: "DuckDuckGo", keys: ["duckduckgo", "ddg", "duckduckgo.com"], template: "https://duckduckgo.com/?q=%s", home: URL(string: "https://duckduckgo.com")!, color: hex(0xDE5833)),
    ]

    /// The site what you've typed points at: at least two letters into one of its names, and only a name, not a
    /// sentence. "you" and "youtube.com" both mean YouTube; "youtube cats" means a search. The keyword of a site you
    /// added, typed whole, comes first.
    static func match(_ typed: String, among all: [SiteSearch] = all) -> SiteSearch? {
        let text = typed.trimmingCharacters(in: .whitespaces).lowercased()
        guard text.count >= 2 else { return nil }
        let bare = text.withoutWWW
        // Exact short forms first ("gh", "yt"), then the start of a name.
        if let exact = all.first(where: { $0.isCustom && $0.keys.first == bare }) ?? all.first(where: { $0.keys.contains(bare) }) { return exact }
        guard bare.count >= 3, !bare.contains(" ") || all.contains(where: { $0.keys.contains { $0.hasPrefix(bare) && $0.contains(" ") } }) else { return nil }
        return all.first { site in site.keys.contains { $0.hasPrefix(bare) } }
    }
}

/// A site you added in Settings › Search › Site Search: its name, the keyword that starts it and its search address.
struct CustomSiteSearch: Codable, Equatable, Identifiable {
    static let idPrefix = "custom:"

    var id: UUID
    var name: String
    var keyword: String
    /// With `%s` where the words go.
    var template: String
    var isEnabled: Bool

    init(id: UUID = UUID(), name: String, keyword: String, template: String, isEnabled: Bool = true) {
        self.id = id
        self.name = name
        self.keyword = keyword
        self.template = template
        self.isEnabled = isEnabled
    }

    /// A field missing, as from another version, never loses the rest.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        keyword = try c.decodeIfPresent(String.self, forKey: .keyword) ?? ""
        template = try c.decodeIfPresent(String.self, forKey: .template) ?? ""
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
    }

    /// The scheme and host of its search address.
    var home: URL? {
        guard let url = URL(string: template.replacingOccurrences(of: "%s", with: "q")), let scheme = url.scheme, let host = url.host() else { return nil }
        return URL(string: "\(scheme)://\(host)")
    }

    /// As the command bar uses it: known by its keyword, then its name and its address.
    var site: SiteSearch {
        let home = home ?? URL(string: "https://example.com")!
        var keys: [String] = []
        for key in [keyword.lowercased(), name.lowercased(), (home.host() ?? "").lowercased().withoutWWW] where !key.isEmpty && !keys.contains(key) {
            keys.append(key)
        }
        return SiteSearch(id: Self.idPrefix + id.uuidString, name: name, keys: keys.isEmpty ? [id.uuidString] : keys, template: template, home: home,
                          color: Tokens.Color.textPrimary)
    }
}

/// A site you searched on, remembered with the address it searches (`SiteSearchLearning`).
struct LearnedSiteSearch: Codable, Equatable, Identifiable {
    static let idPrefix = "learned:"

    /// Its registrable domain, as "taobao.com": one entry per site.
    var domain: String
    var name: String
    /// https, on `domain`, with `%s` where the words go.
    var template: String
    var isEnabled: Bool
    /// When you last searched it, on the site or with Tab.
    var searched: Date

    var id: String { domain }

    init(domain: String, name: String, template: String, isEnabled: Bool = true, searched: Date = Date()) {
        self.domain = domain
        self.name = name
        self.template = template
        self.isEnabled = isEnabled
        self.searched = searched
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        domain = try c.decodeIfPresent(String.self, forKey: .domain) ?? ""
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        template = try c.decodeIfPresent(String.self, forKey: .template) ?? ""
        isEnabled = try c.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? true
        searched = try c.decodeIfPresent(Date.self, forKey: .searched) ?? .distantPast
    }

    /// The domain's own name, "taobao" for taobao.com.
    var keyword: String { String(domain.split(separator: ".").first ?? Substring(domain)) }

    var home: URL {
        let url = URL(string: template.replacingOccurrences(of: "%s", with: "q"))
        return url.flatMap { url in url.host().flatMap { URL(string: "https://\($0)") } } ?? URL(string: "https://\(domain)")!
    }

    /// As the command bar uses it: known by its keyword, its domain, its address and its name.
    var site: SiteSearch {
        var keys: [String] = []
        for key in [keyword, domain, (home.host() ?? "").lowercased().withoutWWW, name.lowercased()] where !key.isEmpty && !keys.contains(key) {
            keys.append(key)
        }
        return SiteSearch(id: Self.idPrefix + domain, name: name, keys: keys, template: template, home: home, color: Tokens.Color.textPrimary)
    }

    /// For the sheet that edits it: it becomes one of yours.
    var asCustom: CustomSiteSearch { CustomSiteSearch(name: name, keyword: keyword, template: template, isEnabled: isEnabled) }
}

/// What Settings › Search › Site Search keeps: the built-ins turned off and the sites you added, then the sites you
/// searched on under a key of their own. Synced and backed up with the other search settings.
enum SiteSearches {
    /// Tests use their own.
    static var defaults: UserDefaults = .standard
    static let key = "SiteSearches"
    /// Apart from `key`, so a Zigzag from before learning that changes `key` keeps them.
    static let learnedKey = "LearnedSiteSearches"
    /// How many learned sites are kept.
    static let learnedLimit = 50
    /// Changed here, in another window's Settings or by sync.
    static let changed = Signal<Void>()

    struct Saved: Codable, Equatable {
        /// Built-ins turned off, by ID.
        var off: [String] = []
        var custom: [CustomSiteSearch] = []

        init(off: [String] = [], custom: [CustomSiteSearch] = []) {
            self.off = off
            self.custom = custom
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            off = try c.decodeIfPresent([String].self, forKey: .off) ?? []
            custom = try c.decodeIfPresent([CustomSiteSearch].self, forKey: .custom) ?? []
        }
    }

    static var saved: Saved {
        get {
            guard let data = defaults.data(forKey: key), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return Saved() }
            return saved
        }
        set {
            if newValue == Saved() { defaults.removeObject(forKey: key) } else if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: key) }
            changed.send()
        }
    }

    static var custom: [CustomSiteSearch] { saved.custom }

    /// The sites you searched on, most recently searched first.
    static var learned: [LearnedSiteSearch] {
        get {
            guard let data = defaults.data(forKey: learnedKey), let learned = try? JSONDecoder().decode([LearnedSiteSearch].self, from: data) else { return [] }
            return learned.filter { !$0.domain.isEmpty && template($0.template) != nil }
        }
        set {
            if newValue.isEmpty { defaults.removeObject(forKey: learnedKey) } else if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: learnedKey) }
            changed.send()
        }
    }

    /// The site a host is part of: its registrable domain, nil for an address or a host that has none.
    nonisolated static func domain(of host: String?) -> String? {
        guard let host = host?.lowercased(), !host.isEmpty else { return nil }
        return PublicSuffix.registrableDomain(host)
    }

    nonisolated static func domain(ofTemplate template: String) -> String? {
        domain(of: URL(string: template.replacingOccurrences(of: "%s", with: "q"))?.host())
    }

    /// Whether Zigzag's own sites, on or off, or the ones you added already search `domain`.
    static func knows(_ domain: String) -> Bool {
        SiteSearch.builtIn.contains { self.domain(ofTemplate: $0.template) == domain || self.domain(of: $0.home.host()) == domain }
            || custom.contains { self.domain(ofTemplate: $0.template) == domain }
    }

    /// Remembers that you searched `domain` with `template`; false when it isn't kept: a site Zigzag already has, an
    /// address that isn't https on that site with one `%s`. Known already, it's only dated, at most once a day, and
    /// stays as it is, off or on. Past `learnedLimit`, the one searched least recently goes.
    @discardableResult
    static func learn(domain: String, name: String, template: String, at date: Date = Date()) -> Bool {
        guard !knows(domain), let template = self.template(template), template.lowercased().hasPrefix("https://"),
              self.domain(ofTemplate: template) == domain else { return false }
        var learned = learned
        if let index = learned.firstIndex(where: { $0.domain == domain }) {
            if date.timeIntervalSince(learned[index].searched) > 24 * 60 * 60 {
                learned[index].searched = date
                self.learned = learned.sorted { $0.searched > $1.searched }
            }
            return true
        }
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        learned.append(LearnedSiteSearch(domain: domain, name: name.isEmpty ? domain : String(name.prefix(40)), template: template, searched: date))
        learned.sort { $0.searched > $1.searched }
        self.learned = Array(learned.prefix(learnedLimit))
        return true
    }

    /// A site searched with Tab: a learned one counts as searched.
    static func searched(_ site: SiteSearch, at date: Date = Date()) {
        guard site.isLearned, let entry = learned.first(where: { LearnedSiteSearch.idPrefix + $0.domain == site.id }) else { return }
        learn(domain: entry.domain, name: entry.name, template: entry.template, at: date)
    }

    static func setEnabled(_ on: Bool, learned domain: String) {
        var learned = learned
        guard let index = learned.firstIndex(where: { $0.domain == domain }) else { return }
        learned[index].isEnabled = on
        self.learned = learned
    }

    static func removeLearned(_ domain: String) {
        var learned = learned
        learned.removeAll { $0.domain == domain }
        self.learned = learned
    }

    static func isOn(_ builtInID: String) -> Bool { !saved.off.contains(builtInID) }

    static func setOn(_ on: Bool, builtIn id: String) {
        var saved = saved
        saved.off.removeAll { $0 == id }
        if !on { saved.off.append(id) }
        self.saved = saved
    }

    static func setEnabled(_ on: Bool, custom id: UUID) {
        var saved = saved
        guard let index = saved.custom.firstIndex(where: { $0.id == id }) else { return }
        saved.custom[index].isEnabled = on
        self.saved = saved
    }

    /// What an edited site takes the place of: one of Zigzag's own, switched off, or a learned one, forgotten.
    enum Replacing: Equatable {
        case builtIn(String), learned(String)
    }

    /// Adds `site`, or puts it in place of the one with its ID, as it's kept; nil when it can't be saved as typed. A
    /// site learned on the same domain is no longer needed and goes.
    @discardableResult
    static func save(_ site: CustomSiteSearch, replacing: Replacing? = nil) -> CustomSiteSearch? {
        guard problem(name: site.name, keyword: site.keyword, template: site.template, editing: site.id, replacing: replacing) == nil,
              let template = template(site.template) else { return nil }
        var kept = site
        kept.name = site.name.trimmingCharacters(in: .whitespacesAndNewlines)
        kept.keyword = site.keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        kept.template = template
        var saved = saved
        if let index = saved.custom.firstIndex(where: { $0.id == site.id }) { saved.custom[index] = kept } else { saved.custom.append(kept) }
        if case .builtIn(let id) = replacing, !saved.off.contains(id) { saved.off.append(id) }
        let domain = domain(ofTemplate: template)
        if case .learned(let learned) = replacing, learned != domain { removeLearned(learned) }
        if let domain, learned.contains(where: { $0.domain == domain }) { removeLearned(domain) }
        self.saved = saved
        return kept
    }

    static func remove(_ id: UUID) {
        var saved = saved
        saved.custom.removeAll { $0.id == id }
        self.saved = saved
    }

    enum Problem: Equatable {
        case noName, keywordTooShort, spaceInKeyword, invalidTemplate
        /// Another site's keyword: that site's name.
        case keywordTaken(String)
    }

    /// Why a site can't be saved as typed, or nil. A keyword is one word of two letters or more, used by no other
    /// site you added and no built-in that's on, whatever its case. The address is http or https with a host, and
    /// one `%s` or `{query}` where the words go.
    static func problem(name: String, keyword: String, template: String, editing id: UUID? = nil, replacing: Replacing? = nil) -> Problem? {
        let keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .noName }
        if keyword.contains(where: \.isWhitespace) { return .spaceInKeyword }
        if keyword.count < 2 { return .keywordTooShort }
        if let other = custom.first(where: { $0.id != id && $0.keyword.lowercased() == keyword }) { return .keywordTaken(other.name) }
        if let other = SiteSearch.builtIn.first(where: { isOn($0.id) && replacing != .builtIn($0.id) && $0.keys.contains(keyword) }) { return .keywordTaken(other.name) }
        if self.template(template) == nil { return .invalidTemplate }
        return nil
    }

    /// What's searched for on the site to show Settings the address of its results.
    static let sampleWords = "zigzag"

    /// The search address from what's pasted: a template with `%s` or `{query}`, or the address of the site's results
    /// for "zigzag", its first "zigzag" after the host taken as where the words go. Nil when it can't search.
    static func template(pasted typed: String) -> String? {
        if let template = template(typed) { return template }
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty, !text.contains("://") { text = "https://" + text }
        guard let scheme = text.range(of: "://") else { return nil }
        let afterHost = text[scheme.upperBound...].firstIndex(where: { "/?#".contains($0) }) ?? text.endIndex
        guard let words = text.range(of: sampleWords, options: .caseInsensitive, range: afterHost..<text.endIndex) else { return nil }
        text.replaceSubrange(words, with: "%s")
        return template(text)
    }

    /// The search address as it's kept, `{query}` written as `%s` and https:// added when left out; nil when it
    /// can't search.
    static func template(_ typed: String) -> String? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "{query}", with: "%s")
        if !text.isEmpty, !text.contains("://") { text = "https://" + text }
        guard text.components(separatedBy: "%s").count == 2, SearchEngine.isValidTemplate(text) else { return nil }
        return text
    }
}
