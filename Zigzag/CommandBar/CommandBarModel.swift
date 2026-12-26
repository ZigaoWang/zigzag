import AppKit
import Network

/// One line in the command bar.
struct CommandResult: Equatable {
    enum Kind: Equatable {
        /// `httpFallback`: a scheme-less address, retried over http if https fails (`CommandRanker.Destination`).
        case open(URL, httpFallback: Bool = false)
        case search(String)
        /// A search on one site, from the address bar's site search.
        case searchOn(URL)
        case switchTo(UUID)
        /// An open standalone Zigzag Mini, by its page's tab ID (#304).
        case switchToMini(UUID)
        case bookmark(UUID)
        case history(URL)
        /// A page in Bookmarks (#630); `bookmark` is a pinned page or favorite.
        case savedBookmark(URL)
        case suggestion(String)
        /// Links pasted as a list, one a line (`LinkList`), to open in tabs behind.
        case links([LinkList.Link])
        /// A Zigzag command ("Import from Another Browser…"), by its ID in `CommandRanker.actions`.
        case action(String)
        /// A line that only says something ("No history yet"): nothing to run, so Return and clicks pass it by.
        case note
        /// What's typed after an extension's keyword, or one of its suggestions: sent to the extension (BridgeOmnibox).
        case omnibox(extensionID: String, content: String, isDefault: Bool)
    }

    let kind: Kind
    let title: String
    let detail: String
    var icon: NSImage?
    var symbol: String?
    /// A bookmark that's a favorite rather than a pinned tab, so the bar says which it opens.
    var isFavorite = false
    /// Stretches of the title an extension's suggestion marks as a match, dim or an address.
    var titleRuns: [OmniboxText.Run] = []

    func actionLabel(inSplit: Bool) -> String {
        if inSplit, case .switchTo = kind {
            return String(localized: "Open in Split View", comment: "Action for a tab picked in New Split View.")
        }
        return actionLabel
    }

    var actionLabel: String {
        switch kind {
        case .savedBookmark: String(localized: "Open Bookmark", comment: "Action label at the right of the selected command bar result, saying what Return does: opens the bookmark.")
        case .open, .history, .links, .omnibox(_, _, false): String(localized: "Open", comment: "Action label at the right of the selected command bar result, saying what Return does: opens the page.")
        case .search, .suggestion, .searchOn, .omnibox(_, _, true): String(localized: "Search", comment: "Action label at the right of the selected command bar result, saying what Return does: searches for it.")
        case .switchTo: String(localized: "Switch to Tab", comment: "Action label at the right of the selected command bar result, saying what Return does: goes to the open tab.")
        case .switchToMini: String(localized: "Switch to Mini", comment: "Action label at the right of the selected command bar result, saying what Return does: brings that open Zigzag Mini window forward. Mini stays in Latin letters, as in Zigzag Mini.")
        case .bookmark: isFavorite ? String(localized: "Open Favorite", comment: "Action label at the right of the selected command bar result, saying what Return does: opens the favorite.")
                                    : String(localized: "Open Pinned Tab", comment: "Action label at the right of the selected command bar result, saying what Return does: opens the pinned tab.")
        case .action: String(localized: "Run", comment: "Action label at the right of the selected command bar result, saying what Return does: runs the command.")
        case .note: ""
        }
    }

    var isActionable: Bool { kind != .note }

    /// An open tab or Zigzag Mini: Return goes to it rather than opening anything.
    var isOpenPage: Bool {
        switch kind {
        case .switchTo, .switchToMini: true
        default: false
        }
    }

    /// The plain text a search suggestion puts in the field when the arrows reach it; nil for pages and commands.
    var fillText: String? {
        switch kind {
        case .suggestion(let text): text
        case .searchOn: title
        case .omnibox(_, let content, false): content
        default: nil
        }
    }

    static func == (a: CommandResult, b: CommandResult) -> Bool { a.kind == b.kind && a.title == b.title && a.detail == b.detail }
}

/// A local source the command bar can include. The typed address and web search are not sources and always work.
nonisolated enum CommandBarSource: String, CaseIterable, Codable, Sendable {
    case openTabs, favorites, pinnedTabs, bookmarks, history, archivedTabs, commands

    var title: String {
        switch self {
        case .openTabs: String(localized: "Open tabs", comment: "A source switch in Settings › Search: includes open tabs in the command bar.")
        case .favorites: String(localized: "Favorites", comment: "A source switch in Settings › Search: includes favorites in the command bar.")
        case .pinnedTabs: String(localized: "Pinned tabs", comment: "A source switch in Settings › Search: includes pinned tabs in the command bar.")
        case .bookmarks: String(localized: "Bookmarks", comment: "A source switch in Settings › Search: includes saved bookmarks in the command bar.")
        case .history: String(localized: "History", comment: "A source switch in Settings › Search: includes history in the command bar.")
        case .archivedTabs: String(localized: "Archived tabs", comment: "A source switch in Settings › Search: includes archived tabs in the command bar.")
        case .commands: String(localized: "Commands", comment: "A source switch in Settings › Search: includes commands in the command bar.")
        }
    }

    /// More words "Find a setting" knows the row by, like the source's own name and its singular.
    var keywords: String {
        switch self {
        case .openTabs: String(localized: "tabs tab open switch window", comment: "Words that find the Open tabs source setting with Find a setting in Settings. Not shown.")
        case .favorites: String(localized: "favorites favourites favorite star", comment: "Words that find the Favorites source setting with Find a setting in Settings. Not shown.")
        case .pinnedTabs: String(localized: "pinned tabs pin tab spaces", comment: "Words that find the Pinned tabs source setting with Find a setting in Settings. Not shown.")
        case .bookmarks: String(localized: "bookmarks bookmark saved", comment: "Words that find the Bookmarks source setting with Find a setting in Settings. Not shown.")
        case .history: String(localized: "history visited pages", comment: "Words that find the History source setting with Find a setting in Settings. Not shown.")
        case .archivedTabs: String(localized: "archive archived tabs tab restore", comment: "Words that find the Archived tabs source setting with Find a setting in Settings. Not shown.")
        case .commands: String(localized: "commands command actions", comment: "Words that find the Commands source setting with Find a setting in Settings. Not shown.")
        }
    }
}

/// Which local sources the command bar searches. One global set for every profile and space; every source is on by
/// default, and a missing key or flag reads as on so older settings keep the current behavior.
nonisolated struct CommandBarSources: Codable, Equatable, Sendable {
    static let defaultsKey = "CommandBarSources"

    var openTabs = true
    var favorites = true
    var pinnedTabs = true
    var bookmarks = true
    var history = true
    var archivedTabs = true
    var commands = true

    static let all = CommandBarSources()

    static var current: CommandBarSources {
        get { read(from: .standard) }
        set { newValue.write() }
    }

    subscript(source: CommandBarSource) -> Bool {
        get {
            switch source {
            case .openTabs: openTabs
            case .favorites: favorites
            case .pinnedTabs: pinnedTabs
            case .bookmarks: bookmarks
            case .history: history
            case .archivedTabs: archivedTabs
            case .commands: commands
            }
        }
        set {
            switch source {
            case .openTabs: openTabs = newValue
            case .favorites: favorites = newValue
            case .pinnedTabs: pinnedTabs = newValue
            case .bookmarks: bookmarks = newValue
            case .history: history = newValue
            case .archivedTabs: archivedTabs = newValue
            case .commands: commands = newValue
            }
        }
    }

    init() {}

    init(from decoder: Decoder) throws {
        let values = try decoder.singleValueContainer().decode([String: Bool].self)
        self.init()
        for source in CommandBarSource.allCases {
            if let value = values[source.rawValue] { self[source] = value }
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(Dictionary(uniqueKeysWithValues: CommandBarSource.allCases.map { ($0.rawValue, self[$0]) }))
    }

    static func read(from defaults: UserDefaults) -> CommandBarSources {
        var sources = CommandBarSources()
        guard let values = defaults.dictionary(forKey: defaultsKey) else { return sources }
        for source in CommandBarSource.allCases {
            if let value = values[source.rawValue] as? Bool { sources[source] = value }
        }
        return sources
    }

    func write(to defaults: UserDefaults = .standard) {
        var values: [String: Bool] = [:]
        for source in CommandBarSource.allCases { values[source.rawValue] = self[source] }
        defaults.set(values, forKey: Self.defaultsKey)
    }
}

/// Turns what you typed into ranked results: URLs, searches, open tabs, bookmarks and history.
enum CommandRanker {
    /// Where typed, pasted, dropped or selected text goes. A scheme-less address tries https, then http once, as
    /// Chrome, Safari and Firefox do, so http-only dev servers (localtest.me:3000) still open. Not for typed schemes,
    /// addresses already on http (localhost, IPs, local names), links or searches.
    struct Destination: Equatable {
        let url: URL
        /// Retried once over http (`Tab.load`).
        var httpFallback = false
        /// It could be words too ("nas:5000", a link with a space in it): the search is the next row, and selected text
        /// doesn't count.
        var mayBeWords = false
    }

    /// A server's short name, which without a port or a slash right after it is only a word.
    private static let serverName = #"^(?=[0-9-]*[a-z])[a-z0-9]([a-z0-9-]*[a-z0-9])?(/|:[0-9]{1,5}([/?#].*)?)$"#

    /// A URL if the text looks like an address, otherwise nil.
    static func url(from text: String) -> URL? { destination(from: text)?.url }

    /// Nil unless the text looks like an address.
    static func destination(from text: String) -> Destination? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.contains(" ") { return destination(withSpaces: trimmed) }
        let lower = trimmed.lowercased()
        // An extension's page as Chrome names it opens as Zigzag's own (Tab.extensionPageAddress).
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("file://") || lower.hasPrefix("about:")
            || lower.hasPrefix("chrome-extension://") {
            return URL(string: trimmed).map { Destination(url: $0) }
        }
        // The host is everything before the first of / ? #; the port comes off too.
        let hostEnd = lower.firstIndex { "/?#".contains($0) } ?? lower.endIndex
        let hostPart = String(lower[..<hostEnd])
        // An email address is something to search for, not a place to go. An @ further on is part of the page
        // ("youtube.com/@name").
        if hostPart.contains("@") { return nil }
        let host = hostPart.split(separator: ":", omittingEmptySubsequences: false).first.map(String.init) ?? hostPart
        if opensOverHTTP(host) {
            return URL(string: "http://" + trimmed).map { Destination(url: $0) }
        }
        if lower.range(of: serverName, options: .regularExpression) != nil, let url = URL(string: "http://" + trimmed),
           url.port.map({ (1...65_535).contains($0) }) ?? true {
            return Destination(url: url, mayBeWords: true)
        }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, labels.allSatisfy({ !$0.isEmpty }), let tld = labels.last.map(String.init) else { return nil }
        // A real top-level domain, so "node.js" and "readme.txt" are searched, not opened.
        guard isTopLevelDomain(tld) else { return nil }
        // https first, then http.
        return URL(string: "https://" + trimmed).map { Destination(url: $0, httpFallback: true) }
    }

    /// A full address with a space in it past its site, as file shares and chat apps leave them. Words after a site or a
    /// slash, several links and several lines are a search.
    private static func destination(withSpaces text: String) -> Destination? {
        guard let site = text.range(of: #"^(https?://[^/?#\s]+|file://)(?=[/?#])"#, options: [.regularExpression, .caseInsensitive])?.upperBound,
              text[site...].range(of: #"^\S+[^/?#\s] (?!.*://).*$"#, options: .regularExpression) != nil else { return nil }
        // Encoded here: with anything left to encode, URL encodes the % of what's encoded already again.
        let allowed = CharacterSet.urlQueryAllowed.union(CharacterSet(charactersIn: "%"))
        let rest = text[site...].split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).map { part in
            part.replacingOccurrences(of: "%(?![0-9A-Fa-f]{2})", with: "%25", options: .regularExpression)
                .addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        }
        return URL(string: text[..<site] + rest.joined(separator: "#")).map { Destination(url: $0, mayBeWords: true) }
    }

    /// Strips surrounding quotes, brackets and punctuation. A parenthesis stays if its pair is inside
    /// (en.wikipedia.org/wiki/Mercury_(planet)); one wrapping the whole text or unpaired is stripped.
    static func withoutSurroundings(_ text: String) -> String {
        let around = CharacterSet(charactersIn: "\"'“”‘’«»<>[]{}.,;:!?。，；：！？")
        var bare = text.trimmingCharacters(in: around)
        while true {
            let before = bare
            if bare.hasPrefix("("), bare.hasSuffix(")"), bare.count >= 2 {
                bare = String(bare.dropFirst().dropLast())
            } else if bare.hasSuffix(")"), !bare.contains("(") {
                bare = String(bare.dropLast())
            } else if bare.hasPrefix("("), !bare.contains(")") {
                bare = String(bare.dropFirst())
            }
            bare = bare.trimmingCharacters(in: around)
            if bare == before { return bare }
        }
    }

    /// Selected text that is only a web address (#234): "example.com" or a full https URL, minus surrounding
    /// punctuation. Never file: or about:.
    static func destination(fromSelection text: String) -> Destination? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 2048, !trimmed.contains(where: \.isNewline) else { return nil }
        guard let destination = destination(from: withoutSurroundings(trimmed)), !destination.mayBeWords, let scheme = destination.url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", destination.url.host?.isEmpty == false else { return nil }
        return destination
    }

    /// Whether an address typed without its scheme goes over plain http: this Mac, a host of four numbers, or a name only
    /// a local network knows, the way a printer or router serves them. `host`: lowercase, without a port.
    nonisolated static func opensOverHTTP(_ host: String) -> Bool {
        if host == "localhost" || host.range(of: #"^\d{1,3}(\.\d{1,3}){3}$"#, options: .regularExpression) != nil { return true }
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        return labels.count >= 2 && labels.allSatisfy({ !$0.isEmpty }) && localTLDs.contains(String(labels[labels.count - 1]))
    }

    /// Whether a host's last label, lowercase, is one the web has.
    nonisolated static func isTopLevelDomain(_ label: String) -> Bool { knownTLDs.contains(label) || label.hasPrefix("xn--") }

    nonisolated private static let localTLDs: Set<String> = ["local", "lan", "internal", "test", "localhost", "home", "arpa", "corp", "intranet"]

    /// Every top-level domain IANA lists, bundled with the app.
    nonisolated private static let knownTLDs: Set<String> = {
        guard let url = Bundle.main.url(forResource: "tlds", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return ["com", "org", "net", "io", "app", "dev"] }
        return Set(text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
    }()

    static func matches(_ words: [String], _ haystacks: String...) -> Bool {
        let joined = haystacks.joined(separator: " ").lowercased()
        return words.allSatisfy { joined.contains($0) }
    }

    /// The grey line under a result, left out when it only says the title again (a page with no title goes by its host).
    static func detail(_ detail: String, under title: String) -> String {
        detail.withoutWWW.caseInsensitiveCompare(title.withoutWWW) == .orderedSame ? "" : detail
    }

    /// A row for an open tab on one of Zigzag's own pages that a command listed with it already opens (Settings):
    /// the command goes there too, so the row would only say the same thing twice.
    static func repeatsCommand(_ url: URL?, offered actionIDs: Set<String>) -> Bool {
        (SettingsPage.isSettings(url) && actionIDs.contains("settings")) || (HistoryPage.isHistory(url) && actionIDs.contains("history"))
            || (ArchivePage.isArchive(url) && actionIDs.contains("archive")) || (BookmarksPage.isBookmarks(url) && actionIDs.contains("bookmarks"))
    }

    /// The open tabs offered before anything is typed: the latest six but the one you're on, and, with
    /// `leavingOutFailed` (Zigzag Mini, on its own), none that are only showing an error page, as there's nothing there to go back to.
    static func recentChoices<T: AnyObject>(_ tabs: [T], selected: T?, failed: (T) -> Bool, leavingOutFailed: Bool) -> [T] {
        tabs.filter { !(leavingOutFailed && failed($0)) }.prefix(6).filter { $0 !== selected }
    }

    /// For display: no "https://", no "www.", never user info before the host (`AddressText`).
    static func displayURL(_ url: URL) -> String {
        var text = AddressText.withoutUserInfo(url).absoluteString
        for prefix in ["https://", "http://"] where text.hasPrefix(prefix) { text.removeFirst(prefix.count) }
        text = text.withoutWWW
        if text.hasSuffix("/") { text.removeLast() }
        return text
    }

    /// The address what you typed completes to, e.g. "wiki" → "wikipedia.org": sites from your history, weighed by
    /// how often and how lately you went, and the ones you keep at hand (open tabs, favorites, pinned tabs).
    /// `manager`: the browser window whose open tabs count, if there is one. `history`: the sites History has for
    /// `completionPrefix(for: text)`, read off the main thread (`HistoryLookup`).
    static func inlineCompletion(for text: String, manager: TabManager?, profile: Profile, history: [(entry: HistoryEntry, score: Double)],
                                 sources: CommandBarSources = .current) -> InlineCompletion.Match? {
        guard let bare = completionPrefix(for: text) else { return nil }
        let historySites = sources.history ? history : []
        var sites: [InlineCompletion.Site] = historySites.compactMap { entry, score in
            InlineCompletion.target(entry.url, wholePage: true).map { InlineCompletion.Site(url: $0, score: score) }
        }
        // Each place a site is kept at hand counts as much as a visit this week.
        // What you keep at hand in this profile: another's open pages, favorites and pinned tabs aren't suggested here.
        let open = sources.openTabs ? (manager?.allTabs ?? []).filter { $0.homeProfile === profile }.compactMap(\.url) : []
        let includeFavorites = sources.favorites
        let includePinned = sources.pinnedTabs
        if includeFavorites || includePinned,
           let keptSites = CommandBarSearchIndexStore.shared.hostSites(prefix: bare, profileID: profile.id,
                                                                       includeFavorites: includeFavorites, includePinned: includePinned) {
            for url in open where HistoryStore.normalizedHost(url).contains(bare) {
                if let site = InlineCompletion.target(url, wholePage: false) { sites.append(InlineCompletion.Site(url: site, score: 1)) }
            }
            sites += keptSites
        } else {
            let kept = open + (includeFavorites ? Library.shared.favorites(in: profile.id).map(\.url) : [])
                + (includePinned ? Library.shared.spaces(in: profile.id).flatMap(\.bookmarks).map(\.url) : [])
            // Whether its host or a shorter form of it matches is for `best` to say.
            for url in kept where HistoryStore.normalizedHost(url).contains(bare) {
                if let site = InlineCompletion.target(url, wholePage: false) { sites.append(InlineCompletion.Site(url: site, score: 1)) }
            }
        }
        return InlineCompletion.best(for: text, among: InlineCompletion.merge(sites))
    }

    /// What History is asked for to complete the text: its host lowercased, without "www." or the port `best` checks,
    /// or nil when it can't complete.
    static func completionPrefix(for text: String) -> String? {
        let lower = text.lowercased()
        let bare = String(lower.withoutWWW.prefix { $0 != ":" })
        return !bare.isEmpty && InlineCompletion.looksLikeHost(lower) ? bare : nil
    }

    struct Action {
        let id: String
        let title: String
        let keywords: [String]
        let symbol: String
    }

    static let actions: [Action] = [
        Action(id: "clear-cache", title: String(localized: "Clear Cache…", comment: "A command in the command bar, named as in the menu bar."),
               keywords: ["clear", "cache", "empty", "reset", "refresh"], symbol: "arrow.clockwise"),
        Action(id: "clear-cookies", title: String(localized: "Clear Cookies…", comment: "A command in the command bar, named as in the menu bar."),
               keywords: ["clear", "cookies", "sign", "out", "logout", "reset", "data"], symbol: "trash"),
        Action(id: "settings", title: String(localized: "Settings…", comment: "Zigzag menu item, and a command in the command bar."),
               keywords: ["settings", "preferences", "options", "engine", "privacy", "extensions", "shortcuts",
                          "appearance", "downloads", "profiles", "translation", "automation"], symbol: "gearshape"),
        Action(id: "archive", title: String(localized: "Show Archive", comment: "History menu item, and a command in the command bar: opens the Archive page, the list of archived tabs."),
               keywords: ["archive", "archived", "tabs", "old", "tidy", "restore"], symbol: "archivebox"),
        Action(id: "bookmarks", title: BookmarksPage.showTitle,
               keywords: ["bookmarks", "show", "manager", "library", "folders"], symbol: "book"),
        Action(id: "passwords", title: String(localized: "Passwords", comment: "A command in the command bar, named as in the menu bar."),
               keywords: ["passwords", "logins", "keychain", "accounts"], symbol: "key"),
        Action(id: "import", title: String(localized: "Import from Another Browser…", comment: "A command in the command bar, named as in the menu bar."),
               keywords: ["import", "bring", "move", "switch", "passwords", "bookmarks", "arc", "chrome", "safari", "firefox"], symbol: "square.and.arrow.down"),
        Action(id: "export", title: DataExport.title,
               keywords: ["export", "backup", "bookmarks", "html", "spaces", "data", "leave", "move"], symbol: "square.and.arrow.up"),
        Action(id: "feedback", title: String(localized: "Send Feedback…", comment: "A command in the command bar, named as in the menu bar."),
               keywords: ["feedback", "send", "suggest", "idea", "contact", "email", "help"], symbol: "bubble.left"),
        Action(id: "report", title: String(localized: "Report a Problem…", comment: "A command in the command bar, named as in the menu bar."),
               keywords: ["report", "bug", "issue", "problem", "crash", "freeze", "broken", "help"], symbol: "exclamationmark.bubble"),
    ]

    /// The Settings pane a word typed for Settings… names ("privacy", "engine"); nil for General.
    static func settingsPane(for query: String) -> SettingsPane? {
        for word in query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init) where word.count >= 3 {
            if "engine".hasPrefix(word) { return .search }
            let named = SettingsPane.allCases.filter {
                $0 != .general && $0 != .websiteData && ($0.rawValue.hasPrefix(word) || $0.title.lowercased().hasPrefix(word))
            }
            if named.count == 1 { return named[0] }
        }
        return nil
    }

    /// What the bar needs to know about the window to offer only the commands that would do something.
    struct Context {
        struct Space { let id: UUID; let name: String }
        var isPrivate = false
        /// The page you're on has an address (a blank new tab doesn't).
        var hasPage = false
        /// The page can be bookmarked (#630): a web page in a window that keeps things.
        var canBookmark = false
        /// The page is on the web, so Site Controls has choices for it.
        var isWebPage = false
        var isPinned = false
        /// What pin and unpin act on: the page, its split, or its whole group (#209).
        var whole = TabManager.ItemWhole.page
        var isFavorite = false
        var inSplit = false
        /// Another tab, the last one you were on, can open beside this one.
        var canSplitWithRecent = false
        /// The page you're on is an ordinary tab, so it can move to another space.
        var canMove = false
        var hasOtherTabs = false
        var hasTabsBelow = false
        var canReopen = false
        var spaces: [Space] = []
        var currentSpaceID: UUID?
        /// The developer tools (#141) that would do something on the page you're on.
        var developerTools: [DeveloperTool] = []
        /// The site you're on is in Developer Mode.
        var isDevelopmentSite = false
        /// The listed page sizes (Settings › Developer), offered by name where Page Size is.
        var pageSizes: [PageSizes.Size] = []
        /// The page can be captured (⇧⌘2).
        var canCapture = false
        /// AI apps work in the background (Headless): their window can be shown.
        var aiAppsInBackground = false
        /// Only tabs you give them (#607): the tab you're on can be given, or is given; some tabs are given.
        var canGiveToAIApps = false
        var isGivenToAIApps = false
        var anyGivenToAIApps = false
    }

    /// The commands about the page and window you're in, each named as in the menu bar, and only those that apply.
    static func contextActions(_ c: Context) -> [Action] {
        var list: [Action] = []
        if !c.isPrivate {
            // One verb: Save. Named as the page's menu names it: Pin Tab, Pin Split View or Pin Group, and a
            // kept page's way back to the tabs.
            let words = SidebarMenus.ItemWords(place: c.isFavorite ? .favorites : c.isPinned ? .pinned : .tabs, whole: c.whole)
            let across = words.move(to: words.across)
            if c.isPinned || c.isFavorite {
                if let across {
                    list.append(Action(id: "unpin", title: across.title, keywords: ["save", "unsave", "unpin", "pin", "tab", "group", "remove"], symbol: across.symbol))
                }
            } else {
                if let across {
                    list.append(Action(id: "pin", title: across.title, keywords: ["save", "pin", "tab", "group", "keep", "bookmark"], symbol: across.symbol))
                }
                list.append(Action(id: "pin-to-folder", title: String(localized: "Pin Tab to Folder…", comment: "A command in the command bar, named as in the menu bar: pins the page, asking which folder of the space it goes in."),
                                   keywords: ["save", "folder", "pin", "tab", "file"], symbol: "folder.badge.plus"))
            }
        }
        if c.canBookmark {
            list.append(Action(id: "bookmark-page", title: BrowserWindowController.bookmarkPageTitle,
                               keywords: ["bookmark", "add", "save", "keep", "page"], symbol: "bookmark"))
        }
        if c.isWebPage {
            list.append(Action(id: "site-controls", title: BrowserWindowController.siteControlsMenuTitle,
                               keywords: ["site", "controls", "website", "permissions", "panel"], symbol: "slider.horizontal.3"))
        }
        if !c.isFavorite, !c.isPrivate {
            list.append(Action(id: "favorite", title: String(localized: "Add to Favorites", comment: "A command in the command bar, named as in the menu bar."),
                               keywords: ["add", "favorites", "favourites", "star", "bookmark"], symbol: SidebarMenus.Symbol.favorite))
        }
        if c.inSplit {
            list.append(Action(id: "separate", title: String(localized: "Separate Tabs", comment: "A command in the command bar, named as in the menu bar."),
                               keywords: ["separate", "tabs", "split", "unsplit", "view", "close"], symbol: "rectangle.split.2x1.slash"))
        } else if c.canSplitWithRecent {
            list.append(Action(id: "split", title: String(localized: "Open in Split View", comment: "A command in the command bar, named as in the menu bar."),
                               keywords: ["open", "split", "view", "side", "two"], symbol: "rectangle.split.2x1"))
        }
        if c.canCapture {
            list.append(Action(id: "capture", title: String(localized: "Capture…", comment: "File menu item, with ⇧⌘2: a mode over the page to take a picture of an area, an element, the whole page or what's on screen."),
                               keywords: ["capture", "screenshot", "screen", "shot", "picture", "snapshot", "image", "grab"], symbol: "camera.viewfinder"))
        }
        if c.hasOtherTabs {
            list.append(Action(id: "close-others", title: String(localized: "Close Other Tabs", comment: "A command in the command bar, named as in the menu bar."),
                               keywords: ["close", "other", "tabs", "clean", "tidy"], symbol: "xmark.circle"))
        }
        if c.hasTabsBelow {
            list.append(Action(id: "close-below", title: String(localized: "Close Tabs Below", comment: "A command in the command bar, named as in the menu bar."),
                               keywords: ["close", "tabs", "below", "under"], symbol: SidebarMenus.Symbol.closeBelow))
        }
        if c.canReopen {
            list.append(Action(id: "reopen", title: String(localized: "Reopen Closed Tab", comment: "A command in the command bar, named as in the menu bar."),
                               keywords: ["reopen", "closed", "tab", "undo", "restore", "back"], symbol: "arrow.uturn.backward"))
        }
        list += c.developerTools.map {
            Action(id: $0.commandID, title: $0 == .site ? DeveloperTool.siteShortTitle(listed: c.isDevelopmentSite) : $0.title, keywords: $0.keywords, symbol: $0.symbol)
        }
        // Each listed size by its name, as the Page Size menu above the page has them: "iphone" finds iPhone 16.
        if c.developerTools.contains(.sizeCustom) {
            list += c.pageSizes.enumerated().map { i, size in
                Action(id: PageSizes.commandID(i), title: PageSizes.commandTitle(size),
                       keywords: ["page", "size", "device", "responsive", "developer"] + size.name.lowercased().split(whereSeparator: \.isWhitespace).map(String.init),
                       symbol: DeveloperBarTools.symbol(forSize: size.size))
            }
        }
        // Spaces are kept for good; a private window keeps nothing and has one space.
        guard !c.isPrivate else { return list }
        list.append(Action(id: "new-space", title: String(localized: "New Space", comment: "A command in the command bar, named as in the menu bar."),
                           keywords: ["new", "space", "create", "add"], symbol: "plus.square"))
        if c.canGiveToAIApps {
            list.append(Action(id: "give-ai", title: GivenTabsWords.giveCommand, keywords: ["give", "share", "ai", "agent", "apps", "tab"], symbol: GivenTabsWords.symbol))
        }
        if c.isGivenToAIApps {
            list.append(Action(id: "take-back-ai", title: GivenTabsWords.takeBackCommand, keywords: ["take", "back", "ai", "agent", "apps", "tab"], symbol: GivenTabsWords.symbol))
        }
        if c.anyGivenToAIApps {
            list.append(Action(id: "take-back-all-ai", title: GivenTabsWords.takeBackAllCommand, keywords: ["take", "back", "all", "ai", "agent", "apps", "tabs"], symbol: GivenTabsWords.symbol))
        }
        if c.aiAppsInBackground {
            list.append(Action(id: "show-headless", title: Headless.showTitle, keywords: ["show", "headless", "background", "ai", "agent", "window"], symbol: Headless.spaceSymbol))
        }
        for space in c.spaces where space.id != c.currentSpaceID {
            let name = space.name.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
            list.append(Action(id: "space:\(space.id.uuidString)", title: String(localized: "Switch to \(space.name)", comment: "A command in the command bar: goes to another space. The name is the space's."),
                               keywords: ["switch", "go", "space"] + name, symbol: "square.on.square"))
            if c.canMove {
                list.append(Action(id: "move:\(space.id.uuidString)", title: String(localized: "Move to \(space.name)", comment: "A command in the command bar: moves the tab to another space. The name is the space's."),
                                   keywords: ["move", "tab", "space", "send"] + name, symbol: "arrow.right.square"))
            }
        }
        return list
    }

    /// Whether every word you typed starts a word of the command's own name ("imp" for Import, "pin t" for Pin Tab),
    /// rather than only one of its hidden keywords. One or two characters found inside a page command's name (其他
    /// in 关闭其他标签页) don't count: it's listed after the search, so Return never closes tabs on a near miss.
    static func isNamed(_ action: Action, by words: [String]) -> Bool {
        let titleWords = action.title.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let inside = words.joined().count >= 3 || actions.contains { $0.id == action.id }
        return !words.isEmpty && words.allSatisfy { word in
            titleWords.contains { $0.hasPrefix(word) } || (namesFindCommands && inside && action.title.localizedCaseInsensitiveContains(word))
        }
    }

    /// The commands every word you typed starts a keyword of. The ones about this page and window (Pin Tab, Close
    /// Other Tabs) wait for three letters, so a site's first letter and Return never pins or closes anything.
    static func commands(for query: String, context: Context) -> [Action] {
        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return [] }
        let pageCommands = contextActions(context)
        let candidates = (isEnough(query, for: (pageCommands + actions).map(\.title)) ? pageCommands : []) + actions
        return candidates.filter { action in
            words.allSatisfy { word in
                action.keywords.contains { $0.hasPrefix(word) } || (namesFindCommands && action.title.localizedCaseInsensitiveContains(word))
            }
        }
    }

    /// Whether what you typed is enough for the commands about this page and window. Three letters in Latin; in
    /// Chinese or Japanese a character or two already make a word, so two are enough, and one is when it starts
    /// just one command's name (固 for 固定标签页).
    static func isEnough(_ query: String, for names: [String]) -> Bool {
        if query.count >= 3 { return true }
        let typed = query.lowercased().filter { !$0.isWhitespace }
        guard !typed.isEmpty, typed.allSatisfy(isCJK) else { return false }
        if typed.count == 2 { return true }
        return typed.count == 1 && names.filter { $0.lowercased().hasPrefix(typed) }.count == 1
    }

    /// A Chinese character, kana or Hangul: one of these says about as much as a Latin word.
    private static func isCJK(_ c: Character) -> Bool {
        c.unicodeScalars.allSatisfy { s in
            s.properties.isIdeographic || (0x3040...0x30FF).contains(s.value) || (0xAC00...0xD7AF).contains(s.value)
        }
    }

    /// The keywords are English. With Zigzag in another language, what you type in it finds a command by its own
    /// name too (Chinese has no spaces to start words at, so anywhere in the name counts). In English, only the
    /// keywords do, as they always have.
    private static let namesFindCommands = !(Bundle.main.preferredLocalizations.first ?? "en").hasPrefix("en")

    static func context(for manager: TabManager) -> Context {
        var c = Context()
        c.isPrivate = manager.isPrivate
        c.canReopen = WindowManager.shared.canReopenLastClosed(from: manager)
        c.spaces = manager.listedSpaces.map { Context.Space(id: $0.id, name: $0.name) }
        c.currentSpaceID = manager.currentSpaceID
        c.aiAppsInBackground = Headless.isActive
        c.anyGivenToAIApps = AIAppsSetting.isGivenOnly && !manager.isPrivate && (!AgentControl.shared.given.isEmpty || !AgentControl.shared.openedByApps.isEmpty)
        let tabs = manager.currentTabs
        guard let tab = manager.selectedTab else { return c }
        c.isGivenToAIApps = AIAppsSetting.isGivenOnly && AgentControl.shared.isGiven(tab.id)
        c.canGiveToAIApps = AIAppsSetting.isGivenOnly && !c.isGivenToAIApps && AgentControl.canGive(tab, isPrivate: manager.isPrivate)
        c.hasPage = tab.url != nil
        c.canBookmark = !manager.isPrivate && BookmarkAddress.bookmarked(tab.url) != nil
        c.isWebPage = BrowserWindowController.isWebPage(tab.url)
        c.canCapture = WindowManager.shared.controllers.first { $0.tabManager === manager }?.capture.canBegin ?? false
        c.developerTools = DeveloperTool.allCases.filter {
            $0.isOffered(for: tab, isPrivate: manager.isPrivate, inSplit: manager.split(for: tab) != nil) && $0.applies(in: tab.developerInEffect)
        }
        c.isDevelopmentSite = DevelopmentSites.covers(tab.url)
        c.pageSizes = PageSizes.all
        c.isFavorite = tab.isFavorite
        c.isPinned = tab.bookmarkID != nil && !tab.isFavorite
        c.whole = manager.whole(of: .tab(tab.id))
        c.inSplit = manager.split(for: tab) != nil
        c.canSplitWithRecent = splitPartner(for: tab, in: manager) != nil
        c.canMove = tab.bookmarkID == nil && tab.url != nil
        // On a pinned page or favorite, every tab is another tab, and all of them are below it.
        // Its split partner is part of it, as Close Other Tabs and Close Tabs Below count it.
        let panes = manager.panes(of: tab)
        let last = tabs.lastIndex { page in panes.contains { $0 === page } }
        c.hasOtherTabs = tabs.contains { page in !panes.contains { $0 === page } }
        c.hasTabsBelow = tabs.count > (last.map { $0 + 1 } ?? 0)
        return c
    }

    /// The page Open in Split View puts beside this one: the last other page you were on, in this space, that comes
    /// beside it with nothing kept changed.
    static func splitPartner(for tab: Tab, in manager: TabManager) -> Tab? {
        guard tab.url != nil, manager.split(for: tab) == nil else { return nil }
        return manager.recentTabs.first { other in
            other !== tab && other.url != nil && (other.spaceID == tab.spaceID || other.isFavorite) && manager.beside(.tab(other.id), tab, growing: false) == .pair
        }
    }

    /// How many pages `results` wants from History: twice what it shows, as some are already a tab or a bookmark.
    static func historyLimit(historyOnly: Bool) -> Int { historyOnly ? 20 : 8 }

    /// `manager`: the browser window whose tabs and commands are offered; with none (Zigzag Mini on its own), only
    /// pages to open and searches. `history`: the pages History has for the text, read off the main thread
    /// (`HistoryLookup`, asked for `historyLimit` of them; nil while it still is), so these results never wait on History.
    /// `minis`: the pages of open standalone Zigzag Minis (`MiniWindowController.switchable`). `severalLines`: the text
    /// was pasted from several lines, so a space in it isn't an address's.
    static func results(for text: String, manager: TabManager?, profile: Profile, suggestions: [String], history: [HistoryEntry]?,
                        editingCurrent: Bool, historyOnly: Bool, leavingOutFailed: Bool = false,
                        sources: CommandBarSources = .current, minis: [Tab] = [], severalLines: Bool = false) -> [CommandResult] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        // Search history asks for history itself, so the History switch leaves it alone.
        let includesHistory = sources.history || historyOnly
        var results: [CommandResult] = []
        var seen = Set<String>()
        func add(_ result: CommandResult, key: String) {
            guard !seen.contains(key) else { return }
            seen.insert(key)
            results.append(result)
        }

        if query.isEmpty {
            if historyOnly {
                // The pages visited last, as `history` has them once read.
                for entry in history ?? [] {
                    let title = entry.title.isEmpty ? HistoryStore.fileName(of: entry.url) ?? displayURL(entry.url) : entry.title
                    add(CommandResult(kind: .history(entry.url), title: title,
                                      detail: detail(displayURL(entry.url), under: title), icon: SiteIcons.shownIcon(for: entry.url, privateStore: manager?.privateStore)),
                        key: TabManager.normalize(entry.url))
                }
                // No history yet: say what this is for rather than showing nothing. Still being read: nothing yet.
                if results.isEmpty, history != nil {
                    add(CommandResult(kind: .note, title: String(localized: "No history yet", comment: "The command bar searching history, when there is none yet."),
                                      detail: String(localized: "Pages you visit show up here", comment: "Under No history yet, in the command bar searching history."),
                                      symbol: "clock"), key: "empty-history")
                }
                return results
            }
            guard sources.openTabs else { return results }
            // Nothing typed yet: recent tabs, so switching is one keystroke away.
            let recent = recentChoices((manager?.recentTabs ?? []).filter { $0.homeProfile === profile }, selected: manager?.selectedTab,
                                       failed: \.showsErrorPage, leavingOutFailed: leavingOutFailed)
            for tab in recent {
                guard let url = tab.url else { continue }
                add(CommandResult(kind: .switchTo(tab.id), title: tab.displayTitle, detail: detail(displayURL(url), under: tab.displayTitle), icon: tab.displayIcon),
                    key: TabManager.normalize(url))
            }
            return results
        }

        let words = query.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        let engine = Library.shared.searchEngine

        // What you typed always comes first, as a search or the address it names, so Return never does something
        // else: someone typing "settings" may want to search the web for it. Zigzag's own commands follow, the ones
        // you've named ("import", "pin tab") right under it, then those the words only touch through a keyword.
        let matched = (!historyOnly && sources.commands) ? manager.map { commands(for: query, context: context(for: $0)) } ?? [] : []
        let named = matched.filter { Self.isNamed($0, by: words) }
        func addActions(_ list: [Action]) {
            for action in list {
                // Split View says which page it puts beside this one.
                let partner = action.id == "split" ? manager.flatMap { m in m.selectedTab.flatMap { splitPartner(for: $0, in: m) } } : nil
                add(CommandResult(kind: .action(action.id), title: action.title, detail: partner.map { String(localized: "with \($0.displayTitle)", comment: "Under the command bar's Open in Split View command: the page it opens beside this one. The title is that page's.") } ?? "",
                                  symbol: action.symbol), key: "action:\(action.id)")
            }
        }
        let destination = destination(from: query).flatMap { severalLines && $0.mayBeWords ? nil : $0 }
        if !historyOnly {
            if let destination {
                let url = destination.url
                add(CommandResult(kind: .open(url, httpFallback: destination.httpFallback), title: displayURL(url), detail: "",
                                  icon: SiteIcons.shownIcon(for: url, privateStore: manager?.privateStore), symbol: "globe"),
                    key: TabManager.normalize(url))
            }
            if destination?.mayBeWords ?? true {
                add(CommandResult(kind: .search(query), title: query, detail: engine.name, symbol: "magnifyingglass"), key: "search:\(query)")
            }
        }
        addActions(named)
        addActions(matched.filter { !Self.isNamed($0, by: words) })

        if !historyOnly {
            if sources.openTabs {
                var tabCount = 0
                let offered = Set(matched.map(\.id))
                // Open pages of this profile: one typed for here never lands you in another profile's.
                for tab in (manager?.recentTabs ?? []) + (manager?.allTabs ?? []) where tabCount < 3 && tab.homeProfile === profile {
                    guard let url = tab.url, matches(words, tab.displayTitle, url.absoluteString),
                          !repeatsCommand(url, offered: offered) else { continue }
                    let key = TabManager.normalize(url)
                    guard !seen.contains(key) else { continue }
                    add(CommandResult(kind: .switchTo(tab.id), title: tab.displayTitle, detail: detail(displayURL(url), under: tab.displayTitle), icon: tab.displayIcon), key: key)
                    tabCount += 1
                }
                // Open Minis take only what the tabs left of the three, in this profile and this window's privacy (#304).
                for mini in minis where tabCount < 3 && mini.homeProfile === profile && mini.privateStore === manager?.privateStore {
                    guard let url = mini.url, matches(words, mini.displayTitle, url.absoluteString),
                          !repeatsCommand(url, offered: offered) else { continue }
                    add(CommandResult(kind: .switchToMini(mini.id), title: mini.displayTitle, detail: detail(displayURL(url), under: mini.displayTitle), icon: mini.displayIcon),
                        key: "mini:\(mini.id)")
                    tabCount += 1
                }
            }
            var bookmarkCount = 0
            // Favorites first: they're the sites you go to most.
            let includeFavorites = sources.favorites
            let includePinned = sources.pinnedTabs
            if includeFavorites || includePinned {
                if let rows = CommandBarSearchIndexStore.shared.rows(for: query, profileID: profile.id, excluding: seen,
                                                                     limit: 3 - bookmarkCount, includeFavorites: includeFavorites,
                                                                     includePinned: includePinned) {
                    for row in rows where bookmarkCount < 3 {
                        // The last index can still list a page removed while the next one builds.
                        guard let bookmark = Library.shared.bookmark(row.id) else { continue }
                        let key = TabManager.normalize(row.url)
                        add(CommandResult(kind: .bookmark(row.id), title: row.title, detail: detail(displayURL(row.url), under: row.title),
                                          icon: bookmark.displayIcon, isFavorite: row.isFavorite), key: key)
                        bookmarkCount += 1
                    }
                } else {
                    let shown = includeFavorites ? Library.shared.favorites(in: profile.id) : []
                    let favorites = Set(shown.map(\.id))
                    let pinned = includePinned ? Library.shared.spaces(in: profile.id).flatMap(\.bookmarks) : []
                    for bookmark in shown + pinned where bookmarkCount < 3 {
                        guard matches(words, bookmark.title, bookmark.url.absoluteString) else { continue }
                        let key = TabManager.normalize(bookmark.url)
                        guard !seen.contains(key) else { continue }
                        add(CommandResult(kind: .bookmark(bookmark.id), title: bookmark.title, detail: detail(displayURL(bookmark.url), under: bookmark.title),
                                          icon: bookmark.displayIcon, isFavorite: favorites.contains(bookmark.id)), key: key)
                        bookmarkCount += 1
                    }
                }
            }
            // Bookmarks, after pinned pages: the library you keep for later.
            if sources.bookmarks {
                var savedCount = 0
                for page in BookmarkStore.shared.search(query, in: profile.id, limit: 12) where savedCount < 3 {
                    guard let url = page.url else { continue }
                    let key = TabManager.normalize(url)
                    guard !seen.contains(key) else { continue }
                    let title = page.shownName
                    add(CommandResult(kind: .savedBookmark(url), title: title, detail: detail(displayURL(url), under: title),
                                      icon: SiteIcons.shownIcon(for: url, privateStore: manager?.privateStore)), key: key)
                    savedCount += 1
                }
            }
        }

        // Tabs that tidied themselves away: still a few letters from coming back.
        if !historyOnly && sources.archivedTabs {
            for entry in TabArchive.shared.search(words, limit: 2, where: { Library.shared.profileID(ofSpace: $0.spaceID) == profile.id }) {
                let key = TabManager.normalize(entry.url)
                guard !seen.contains(key) else { continue }
                let space = Library.shared.space(entry.spaceID)?.name
                add(CommandResult(kind: .history(entry.url), title: entry.title.isEmpty ? displayURL(entry.url) : entry.title,
                                  detail: space.map { String(localized: "Archived from \($0)", comment: "Under a command bar result for a tab that tidied itself away. The name is the space it was in.") }
                                      ?? String(localized: "Archived", comment: "Under a command bar result for a tab that tidied itself away."),
                                  icon: SiteIcons.shownIcon(for: entry.url, privateStore: manager?.privateStore), symbol: "archivebox"), key: key)
            }
        }

        if includesHistory {
            var historyCount = 0
            let shown = historyOnly ? 10 : 4
            for entry in history ?? [] where historyCount < shown {
                let key = TabManager.normalize(entry.url)
                guard !seen.contains(key), !SearchFolding.isSearchResultsPage(entry.url) else { continue }
                let title = entry.title.isEmpty ? displayURL(entry.url) : entry.title
                add(CommandResult(kind: .history(entry.url), title: title,
                                  detail: detail(displayURL(entry.url), under: title), icon: SiteIcons.shownIcon(for: entry.url, privateStore: manager?.privateStore)), key: key)
                historyCount += 1
            }

            // Searching history and nothing matches: never a blank bar. Say so, with the web search one Return away. Still
            // being read: nothing yet, rather than saying nothing matches a beat before it does.
            if historyOnly, results.isEmpty, history != nil {
                add(CommandResult(kind: .search(query), title: String(localized: "Search the web for “\(query)”", comment: "Command bar result when nothing in history matches. The query is what was typed."),
                                  detail: String(localized: "Nothing in your history matches", comment: "Under the command bar's search-the-web result, when nothing in history matches."),
                                  symbol: "magnifyingglass"), key: "search:\(query)")
            }
        }

        if !historyOnly && destination == nil {
            for suggestion in suggestions.prefix(4) where suggestion.lowercased() != query.lowercased() {
                add(CommandResult(kind: .suggestion(suggestion), title: suggestion, detail: "", symbol: "magnifyingglass"), key: "search:\(suggestion)")
            }
        }
        return Array(results.prefix(Tokens.Metric.commandBarMaxRows))
    }
}

/// Fetches search suggestions from the chosen engine. Only what you type in the command bar is sent.
final class SuggestionFetcher {
    private var task: Task<Void, Never>?
    /// In a private window: suggestions go through a session of their own, so the search engine can't tie them to
    /// your other browsing.
    var isPrivate = false
    /// The window's profile: suggestions take its Secure DNS while it's in use (#996).
    var profile: UUID?
    private lazy var privateSession = URLSession(configuration: .cookieless)
    private var privateSecureDNS: (key: String, session: URLSession)?
    /// Everyday windows' suggestions: no cookies and no cache either, so what you type can't be tied to you by a
    /// cookie the engine set, only your text and the address it came from.
    private static let session = URLSession(configuration: .cookieless)

    /// On by default. Off, nothing you type in the command bar leaves the Mac for suggestions.
    static var isOn: Bool {
        get { UserDefaults.standard.object(forKey: "SearchSuggestions") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "SearchSuggestions") }
    }

    /// Where a query would be sent for suggestions, or nil when it stays on the Mac. `severalLines`: as in `CommandRanker.results`.
    static func url(for query: String, engine: SearchEngine, isOn: Bool, severalLines: Bool = false) -> URL? {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        guard isOn, trimmed.count >= 2, severalLines || CommandRanker.url(from: trimmed) == nil else { return nil }
        return engine.suggestionsURL(trimmed)
    }

    /// `completion` gets an empty list when the engine can't be reached, and isn't called after another fetch or `cancel`.
    func fetch(_ query: String, severalLines: Bool = false, completion: @escaping ([String]) -> Void) {
        task?.cancel()
        #if DEBUG
        if let debugAnswer { debugAsked.append(query); completion(debugAnswer(query)); return }
        #endif
        guard let url = Self.url(for: query, engine: Library.shared.searchEngine, isOn: Self.isOn, severalLines: severalLines) else { completion([]); return }
        let session = session()
        task = Task {
            try? await Task.sleep(for: .milliseconds(90))
            guard !Task.isCancelled else { return }
            let answer = try? await session.data(from: url)
            guard !Task.isCancelled else { return }
            completion(answer.map { Self.parse($0.0) } ?? [])
        }
    }

    func cancel() { task?.cancel() }

    /// A private window's session of its own, through Secure DNS too while it's in use.
    private func session() -> URLSession {
        guard let route = SecureDNSRoutes.fetchRoute(for: profile, isPrivate: isPrivate) else { return isPrivate ? privateSession : Self.session }
        guard isPrivate else { return SecureDNSRoutes.cookielessSession(for: profile) }
        if let made = privateSecureDNS, made.key == route.key { return made.session }
        privateSecureDNS?.session.finishTasksAndInvalidate()
        let configuration = URLSessionConfiguration.cookieless
        configuration.proxyConfigurations = route.proxies
        let made = URLSession(configuration: configuration)
        privateSecureDNS = (route.key, made)
        return made
    }

    #if DEBUG
    /// Tests: the proxies a fetch now goes through.
    var debugSessionProxies: [ProxyConfiguration] { session().configuration.proxyConfigurations }
    #endif

    #if DEBUG
    /// Tests answer here instead of the engine, and see what was asked.
    var debugAnswer: ((String) -> [String])?
    private(set) var debugAsked: [String] = []
    #endif

    nonisolated static func parse(_ data: Data) -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) else { return [] }
        // OpenSearch format: [query, [suggestions...]]
        if let array = json as? [Any], array.count > 1, let list = array[1] as? [String] { return list }
        // DuckDuckGo: [{phrase: ...}]
        if let array = json as? [[String: Any]] { return array.compactMap { $0["phrase"] as? String } }
        // Kagi: [{t: ...}] or {data: [...]}
        if let dict = json as? [String: Any], let list = dict["suggestions"] as? [[String: Any]] {
            return list.compactMap { ($0["value"] ?? $0["t"]) as? String }
        }
        return []
    }
}
