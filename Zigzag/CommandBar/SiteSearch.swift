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
        let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.subtracting(CharacterSet(charactersIn: isOneStep ? "&+=?#/" : "&+=?#"))) ?? query
        return URL(string: template.replacingOccurrences(of: "%s", with: encoded))
    }

    /// The words are one step of the address, after search/ in Spotify's path or Gmail's fragment: a slash would make
    /// them two. In the path of a site you added or learned it goes as typed, as some servers refuse an encoded one.
    private var isOneStep: Bool {
        guard let words = template.range(of: "%s") else { return false }
        let before = template[..<words.lowerBound]
        return before.hasSuffix("#search/") || (before.hasSuffix("/search/") && (before.contains("#") || !(isCustom || isLearned)))
    }

    /// The keyword Settings shows: the shortest of its keys that isn't an address or two words.
    var keyword: String { keys.filter { !$0.contains(".") && !$0.contains(" ") }.min { $0.count < $1.count } ?? keys[0] }

    private static func hex(_ v: UInt32) -> NSColor { Tokens.Color.hex(v) }

    /// The sites Tab searches: the built-ins left on, then the ones you added, then the ones you searched on
    /// (`SiteSearches`).
    static var all: [SiteSearch] {
        // Asked several times a keystroke: comparing what's stored is cheap, decoding it each time is not.
        let stored = [SiteSearches.key, SiteSearches.builtInKey, SiteSearches.learnedKey, SiteSearches.learnedDatesKey]
            .map { SiteSearches.defaults.object(forKey: $0) as? NSObject }
        if let cached = allCache, cached.stored == stored { return cached.sites }
        let off = SiteSearches.saved.off
        let sites = SiteSearches.builtIns.filter { !off.contains($0.id) } + SiteSearches.custom.filter(\.isEnabled).map(\.site)
            + SiteSearches.learned.filter(\.isEnabled).map(\.site)
        allCache = (stored, sites)
        return sites
    }

    private static var allCache: (stored: [NSObject?], sites: [SiteSearch])?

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

    /// The site the text names whole, ignoring case and "www.": one of its keys, the keyword of a site you added first.
    static func exact(_ typed: String, among all: [SiteSearch] = all) -> SiteSearch? {
        let bare = typed.trimmingCharacters(in: .whitespaces).lowercased().withoutWWW
        guard !bare.isEmpty else { return nil }
        return all.first(where: { $0.isCustom && $0.keys.first == bare }) ?? all.first(where: { $0.keys.contains(bare) })
    }

    /// The site what you've typed points at: at least two letters into one of its names, and only a name, not a
    /// sentence. "you" and "youtube.com" both mean YouTube; "youtube cats" means a search. The keyword of a site you
    /// added, typed whole, comes first.
    static func match(_ typed: String, among all: [SiteSearch] = all) -> SiteSearch? {
        let text = typed.trimmingCharacters(in: .whitespaces).lowercased()
        guard text.count >= 2 else { return nil }
        let bare = text.withoutWWW
        // Exact short forms first ("gh", "yt"), then the start of a name.
        if let exact = exact(bare, among: all) { return exact }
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
    /// A shortcut of your own in place of the domain's name, set in its Edit sheet.
    var shortcut: String?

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
        shortcut = try c.decodeIfPresent(String.self, forKey: .shortcut)
    }

    /// Your shortcut, or the domain's own name: "taobao" for taobao.com.
    var keyword: String { shortcut ?? String(domain.split(separator: ".").first ?? Substring(domain)) }

    var home: URL {
        let url = URL(string: template.replacingOccurrences(of: "%s", with: "q"))
        return url.flatMap { url in url.host().flatMap { URL(string: "https://\($0)") } } ?? URL(string: "https://\(domain)")!
    }

    /// As the command bar uses it: known by its keyword, its domain, its address and its name.
    var site: SiteSearch {
        var keys: [String] = []
        for key in [keyword.lowercased(), domain, (home.host() ?? "").lowercased().withoutWWW, name.lowercased()] where !key.isEmpty && !keys.contains(key) {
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

    /// Zigzag's own as you have them: changed in their Edit sheet, or deleted. Under a key of its own, so a Zigzag from
    /// before this that changes `key` keeps them.
    static let builtInKey = "BuiltInSiteSearches"

    struct BuiltInChanges: Codable, Equatable {
        struct Edit: Codable, Equatable {
            var name: String
            var keyword: String
            var template: String
        }
        var deleted: [String] = []
        var edits: [String: Edit] = [:]

        // Saved as "hidden", as beta 9 called it.
        enum CodingKeys: String, CodingKey { case deleted = "hidden", edits }

        init(deleted: [String] = [], edits: [String: Edit] = [:]) {
            self.deleted = deleted
            self.edits = edits
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            deleted = try c.decodeIfPresent([String].self, forKey: .deleted) ?? []
            edits = try c.decodeIfPresent([String: Edit].self, forKey: .edits) ?? [:]
        }
    }

    static var builtInChanges: BuiltInChanges {
        get {
            guard let data = defaults.data(forKey: builtInKey), let changes = try? JSONDecoder().decode(BuiltInChanges.self, from: data) else { return BuiltInChanges() }
            return changes
        }
        set {
            if newValue == BuiltInChanges() { defaults.removeObject(forKey: builtInKey) } else if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: builtInKey) }
            changed.send()
        }
    }

    /// Zigzag's own as they search now: each as you changed it, the deleted ones left out.
    static var builtIns: [SiteSearch] {
        let changes = builtInChanges
        return SiteSearch.builtIn.filter { !changes.deleted.contains($0.id) }.map { site in changes.edits[site.id].map { edited(site, $0) } ?? site }
    }

    /// A built-in as changed: its name and address, and its keyword in place of its own short forms when that changed.
    private static func edited(_ site: SiteSearch, _ edit: BuiltInChanges.Edit) -> SiteSearch {
        let home = URL(string: edit.template.replacingOccurrences(of: "%s", with: "q")).flatMap { url in url.host().flatMap { URL(string: "https://\($0)") } } ?? site.home
        var keys = edit.keyword.lowercased() == site.keyword.lowercased() ? site.keys : [edit.keyword.lowercased()]
        for key in [edit.name.lowercased(), (home.host() ?? "").lowercased().withoutWWW] where !key.isEmpty && !keys.contains(key) { keys.append(key) }
        return SiteSearch(id: site.id, name: edit.name, keys: keys, template: edit.template, home: home, color: site.color)
    }

    static func isEdited(builtIn id: String) -> Bool { builtInChanges.edits[id] != nil }

    /// How many of Zigzag's own are deleted, and how many of the rest are changed: what Restore brings back.
    static var builtInChangeCounts: (deleted: Int, changed: Int) {
        let changes = builtInChanges, ids = Set(SiteSearch.builtIn.map(\.id))
        let deleted = Set(changes.deleted).intersection(ids)
        return (deleted.count, Set(changes.edits.keys).intersection(ids).subtracting(deleted).count)
    }

    /// Changes one of Zigzag's own where it is; false when it can't be saved as typed. Saved as it came, the change
    /// goes.
    @discardableResult
    static func editBuiltIn(_ id: String, name: String, keyword: String, template typed: String) -> Bool {
        guard let original = SiteSearch.builtIn.first(where: { $0.id == id }),
              problem(name: name, keyword: keyword, template: typed, replacing: .builtIn(id)) == nil, let template = template(typed) else { return false }
        let edit = BuiltInChanges.Edit(name: name.trimmingCharacters(in: .whitespacesAndNewlines), keyword: keyword.trimmingCharacters(in: .whitespacesAndNewlines), template: template)
        var changes = builtInChanges
        changes.edits[id] = edit == BuiltInChanges.Edit(name: original.name, keyword: original.keyword, template: original.template) ? nil : edit
        builtInChanges = changes
        return true
    }

    /// Deletes one of Zigzag's own: it's no longer listed or searched, until the built-ins are restored.
    static func delete(builtIn id: String) {
        var changes = builtInChanges
        if !changes.deleted.contains(id) { changes.deleted.append(id) }
        builtInChanges = changes
    }

    static func resetBuiltIn(_ id: String) {
        var changes = builtInChanges
        changes.edits[id] = nil
        builtInChanges = changes
    }

    /// Zigzag's own as they came: none deleted, none changed.
    static func restoreBuiltIns() { builtInChanges = BuiltInChanges() }

    /// Changes a learned site where it is; false when it can't be saved as typed.
    @discardableResult
    static func editLearned(_ domain: String, name: String, keyword: String, template typed: String, isEnabled: Bool) -> Bool {
        var learned = learned
        guard let index = learned.firstIndex(where: { $0.domain == domain }),
              problem(name: name, keyword: keyword, template: typed, replacing: .learned(domain)) == nil, let template = template(typed) else { return false }
        let word = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        learned[index].name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        learned[index].shortcut = nil
        if word != learned[index].keyword { learned[index].shortcut = word }
        learned[index].template = template
        learned[index].isEnabled = isEnabled
        self.learned = learned
        return true
    }

    /// The sites you searched on, most recently searched first.
    static var learned: [LearnedSiteSearch] {
        get {
            guard let data = defaults.data(forKey: learnedKey), let learned = try? JSONDecoder().decode([LearnedSiteSearch].self, from: data) else { return [] }
            var kept = learned.filter { !$0.domain.isEmpty && template($0.template) != nil }
            let dates = learnedDates
            guard !dates.isEmpty else { return kept }
            for index in kept.indices {
                if let date = dates[kept[index].domain], date > kept[index].searched { kept[index].searched = date }
            }
            return kept.sorted { $0.searched > $1.searched }
        }
        set {
            if newValue.isEmpty { defaults.removeObject(forKey: learnedKey) } else if let data = try? JSONEncoder().encode(newValue) { defaults.set(data, forKey: learnedKey) }
            // A site no longer kept loses its date.
            let dates = learnedDates, kept = dates.filter { date in newValue.contains { $0.domain == date.key } }
            if kept.count != dates.count { learnedDates = kept }
            changed.send()
        }
    }

    /// When each learned site was last searched on this Mac, by domain, where that's later than `learnedKey` says.
    /// Never synced: sync takes a whole key from the Mac that changed it last, so a date written into `learnedKey`
    /// would undo another Mac's newer sites and deletions.
    static let learnedDatesKey = "LearnedSiteSearchDates"

    private static var learnedDates: [String: Date] {
        get { defaults.dictionary(forKey: learnedDatesKey) as? [String: Date] ?? [:] }
        set { if newValue.isEmpty { defaults.removeObject(forKey: learnedDatesKey) } else { defaults.set(newValue, forKey: learnedDatesKey) } }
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
        (SiteSearch.builtIn + builtIns).contains { self.domain(ofTemplate: $0.template) == domain || self.domain(of: $0.home.host()) == domain }
            || custom.contains { self.domain(ofTemplate: $0.template) == domain }
    }

    /// `template` as it's kept for a learned `domain`; nil unless it's https on that site with one `%s`.
    static func learnable(_ template: String, on domain: String) -> String? {
        guard let template = self.template(template), template.lowercased().hasPrefix("https://"), self.domain(ofTemplate: template) == domain else { return nil }
        return template
    }

    /// Remembers that you searched `domain` with `template`; false when it isn't kept: a site Zigzag already has, an
    /// address that isn't `learnable`. Known already, it's only dated, at most once a day and on this Mac alone
    /// (`learnedDatesKey`), and stays as it is, off or on. Past `learnedLimit`, the one searched least recently goes.
    @discardableResult
    static func learn(domain: String, name: String, template: String, at date: Date = Date()) -> Bool {
        guard !knows(domain), let template = learnable(template, on: domain) else { return false }
        var learned = learned
        if let index = learned.firstIndex(where: { $0.domain == domain }) {
            if date.timeIntervalSince(learned[index].searched) > 24 * 60 * 60 {
                learnedDates[domain] = date
                changed.send()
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

    /// The keyword the site being edited has now, nil for a new one.
    private static func current(editing id: UUID?, replacing: Replacing?) -> String? {
        switch replacing {
        case .learned(let domain): learned.first { $0.domain == domain }?.keyword
        case .builtIn(let builtIn): builtIns.first { $0.id == builtIn }?.keyword
        case nil: custom.first { $0.id == id }?.keyword
        }
    }

    /// Why a site can't be saved as typed, or nil. A keyword is one word of two letters or more, or the one the site
    /// already has, used by no other site you added and no built-in that's on, whatever its case. The address is
    /// http or https with a host, and one `%s` or `{query}` where the words go.
    static func problem(name: String, keyword: String, template: String, editing id: UUID? = nil, replacing: Replacing? = nil) -> Problem? {
        let keyword = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return .noName }
        if keyword != current(editing: id, replacing: replacing)?.lowercased() {
            if keyword.contains(where: \.isWhitespace) { return .spaceInKeyword }
            if keyword.count < 2 { return .keywordTooShort }
        }
        if let other = custom.first(where: { $0.id != id && $0.keyword.lowercased() == keyword }) { return .keywordTaken(other.name) }
        if let other = builtIns.first(where: { isOn($0.id) && replacing != .builtIn($0.id) && $0.keys.contains(keyword) }) { return .keywordTaken(other.name) }
        if self.template(template) == nil { return .invalidTemplate }
        return nil
    }

    /// What's searched for on the site to show Settings the address of its results.
    static let sampleWords = "zigzag"

    /// Query names that hold the words on most sites, likeliest first.
    static let queryNames = ["search_query", "q", "query", "keyword", "keywords", "k", "s", "text", "term", "wd", "search", "p", "kw", "searchterm"]
    /// Path or fragment steps that come just before the words ("/search/cats", "#search/cats").
    private static let pathMarks: Set<String> = ["search", "results", "s", "find", "q", "query"]

    /// Where the words are in a pasted address: the search address it makes, and the address as shown around them.
    struct Detected: Equatable {
        var template: String
        /// The address before and after the words, without its scheme.
        var before: String
        var after: String
    }

    /// The search address in what's pasted: a template with `%s` or `{query}`; else the address of the site's results
    /// for any words, found as `hint` (the words the sheet showed), "zigzag", or the value of a query part sites use
    /// for search (`queryNames`), or the step after /search/ in its path. Nil when it can't search.
    static func detect(_ typed: String, hint: String? = nil) -> Detected? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "{query}", with: "%s")
        if !text.isEmpty, !text.contains("://") { text = "https://" + text }
        guard let scheme = text.range(of: "://") else { return nil }
        let afterHost = text[scheme.upperBound...].firstIndex(where: { "/?#".contains($0) }) ?? text.endIndex
        /// `bare`: the name has no `=` yet, so one goes in with the words.
        func found(_ range: Range<String.Index>, bare: Bool = false) -> Detected? {
            var template = text
            template.replaceSubrange(range, with: bare ? "=%s" : "%s")
            guard let kept = self.template(template) else { return nil }
            return Detected(template: kept, before: String(text[scheme.upperBound..<range.lowerBound]) + (bare ? "=" : ""), after: String(text[range.upperBound...]))
        }
        if let marked = text.range(of: "%s") { return found(marked) }
        for word in [hint, sampleWords].compactMap({ $0 }) where !word.isEmpty {
            for form in [word, word.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? word] {
                if let range = text.range(of: form, options: .caseInsensitive, range: afterHost..<text.endIndex) { return found(range) }
            }
        }
        // A part sites use for search with words in it, else the one emptied of its words.
        if let query = text[afterHost...].firstIndex(of: "?") {
            let end = text[query...].firstIndex(of: "#") ?? text.endIndex
            var parts: [(name: String, value: Range<String.Index>, bare: Bool)] = []
            var start = text.index(after: query)
            while start < end {
                let stop = text[start..<end].firstIndex(of: "&") ?? end
                if let equals = text[start..<stop].firstIndex(of: "=") {
                    parts.append((text[start..<equals].lowercased(), text.index(after: equals)..<stop, false))
                } else if start < stop {
                    parts.append((text[start..<stop].lowercased(), stop..<stop, true))
                }
                start = stop < end ? text.index(after: stop) : end
            }
            for name in queryNames {
                if let part = parts.first(where: { $0.name == name && !$0.value.isEmpty }) { return found(part.value) }
            }
            let empty = parts.filter { $0.value.isEmpty && !$0.name.isEmpty }
            if empty.count == 1 { return found(empty[0].value, bare: empty[0].bare) }
            if empty.count > 1 {
                let named = empty.filter { queryNames.contains($0.name) }
                if named.count == 1 { return found(named[0].value, bare: named[0].bare) }
            }
        }
        // The step after /search/ in the path or the fragment.
        var cursor = afterHost
        while cursor < text.endIndex {
            guard let slash = text[cursor...].firstIndex(where: { "/#".contains($0) }) else { break }
            let stepStart = text.index(after: slash)
            let stepEnd = text[stepStart...].firstIndex(where: { "/?#&".contains($0) }) ?? text.endIndex
            if pathMarks.contains(text[stepStart..<stepEnd].lowercased()), stepEnd < text.endIndex, "/".contains(text[stepEnd]) {
                let wordStart = text.index(after: stepEnd)
                let wordEnd = text[wordStart...].firstIndex(where: { "/?#&".contains($0) }) ?? text.endIndex
                if wordStart < wordEnd { return found(wordStart..<wordEnd) }
            }
            cursor = stepEnd
        }
        return nil
    }

    /// Where the words are in the address of a site being edited, shown with `words` in place of the `%s` of
    /// `template`: as shown, the template itself; changed, the words where they were shown, counted from either end,
    /// before the same word anywhere else.
    static func detect(_ typed: String, editing template: String, shownWith words: String) -> Detected? {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        if text == template.replacingOccurrences(of: "%s", with: words), let kept = detect(template) { return kept }
        guard !words.isEmpty, !text.contains("%s"), !text.contains("{query}"), let mark = template.range(of: "%s") else { return detect(typed, hint: words) }
        let lead = template.distance(from: template.startIndex, to: mark.lowerBound)
        let trail = template.distance(from: mark.upperBound, to: template.endIndex)
        for start in [lead, text.count - trail - words.count] where start >= 0 && start + words.count <= text.count {
            let lower = text.index(text.startIndex, offsetBy: start), upper = text.index(lower, offsetBy: words.count)
            // Never the host's.
            let head = text[..<lower], path = head.range(of: "://").map { head[$0.upperBound...] } ?? head
            guard text[lower..<upper] == words, path.contains(where: { "/?#".contains($0) }) else { continue }
            if let found = detect(text.replacingCharacters(in: lower..<upper, with: "%s")) { return found }
        }
        return detect(typed, hint: words)
    }

    /// The search address from what's pasted (`detect`), or nil.
    static func template(pasted typed: String, hint: String? = nil) -> String? { detect(typed, hint: hint)?.template }

    /// The search address as it's kept, `{query}` written as `%s` and https:// added when left out; nil when it
    /// can't search.
    static func template(_ typed: String) -> String? {
        var text = typed.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "{query}", with: "%s")
        if !text.isEmpty, !text.contains("://") { text = "https://" + text }
        guard text.components(separatedBy: "%s").count == 2, SearchEngine.isValidTemplate(text) else { return nil }
        return text
    }
}
