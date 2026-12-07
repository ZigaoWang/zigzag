import AppKit
import WebKit

/// The browser a site's pages are told they're in (#392), for sites that turn Zigzag away by its user agent. Chosen in
/// Site Controls and listed in Settings › Privacy › Sites. A site covers its subdomains and the most specific wins, as
/// with JavaScript. Private windows follow kept choices and don't offer the row, as other site choices.
@MainActor
enum SiteUserAgents {
    enum Choice: Equatable {
        case safari, chrome, firefox
        /// Safari's newest version, never older than the installed one (#719).
        case safariLatest
        case custom(String)
        /// Zigzag's own where a built-in agent would apply (#715).
        case own

        static let presets: [Choice] = [.safari, .safariLatest, .chrome, .firefox]

        /// Safari's is Zigzag's own, written out so a subdomain can override a parent's choice with it.
        var string: String {
            switch self {
            case .safari: WebKitSetup.userAgent(safari: SiteUserAgents.installedSafari)
            case .safariLatest: WebKitSetup.userAgent(safari: SiteUserAgents.latestSafari())
            case .chrome: DeveloperState.UserAgent.chrome.string ?? ""
            case .firefox: DeveloperState.UserAgent.firefox.string ?? ""
            case .custom(let agent): agent
            case .own: WebKitSetup.userAgent(safari: SiteUserAgents.installedSafari)
            }
        }

        /// What the page is sent; nil for Zigzag's own, as no choice.
        var agent: String? { self == .own ? nil : string }

        var title: String {
            switch self {
            case .safari: SiteUserAgents.safariTitle(SiteUserAgents.installedSafari)
            case .safariLatest: SiteUserAgents.safariTitle(SiteUserAgents.latestSafari())
            case .chrome: DeveloperTool.userAgentChrome.shortTitle
            case .firefox: DeveloperTool.userAgentFirefox.shortTitle
            case .custom: SiteUserAgents.customTitle
            case .own: SiteUserAgents.ownTitle
            }
        }

        var stored: String {
            switch self {
            case .safari: "safari"
            case .safariLatest: "safari-latest"
            case .chrome: "chrome"
            case .firefox: "firefox"
            case .custom(let agent): "custom:" + agent
            case .own: "own"
            }
        }

        init?(stored: String) {
            switch stored {
            case "safari": self = .safari
            case "safari-latest": self = .safariLatest
            case "chrome": self = .chrome
            case "firefox": self = .firefox
            case "own": self = .own
            default:
                guard stored.hasPrefix("custom:"), let agent = SiteUserAgents.cleaned(String(stored.dropFirst(7))) else { return nil }
                self = .custom(agent)
            }
        }

        var isCustom: Bool { if case .custom = self { true } else { false } }
    }

    /// Tests use their own.
    static var defaults: UserDefaults = .standard
    private static let key = "UserAgentSites"

    static var title: String { String(localized: "site.user-agent", defaultValue: "User agent", comment: "Row in the site panel's This Site group and in Settings › Privacy › Sites: the browser this site's pages are told they're in.") }
    static var defaultTitle: String { String(localized: "user-agent.default", defaultValue: "Default (Safari)", comment: "First choice in the User agent dropdown of the site panel and Settings › Privacy: the site gets Zigzag's own user agent, as any site, which is the installed Safari's. It names the agent it stands for.") }
    static var customTitle: String { String(localized: "user-agent.custom", defaultValue: "Custom", comment: "Choice in the User agent dropdown of the site panel and Settings › Privacy › Sites: the site is sent a user agent you typed.") }
    static var customAction: String { String(localized: "user-agent.custom-action", defaultValue: "Custom…", comment: "Item at the end of the User agent dropdown in the site panel: opens a sheet to type the user agent this site is sent.") }

    /// Safari's entry says which Safari: "Safari (Latest)" was a promise the version had to be trusted for, and two
    /// entries could say it for the same version (#720).
    static func safariTitle(_ version: String) -> String {
        String(localized: "user-agent.safari", defaultValue: "Safari \(version)", comment: "Choice in the User agent dropdown of the site panel and Settings › Privacy › Sites: the site is told it's in this Safari. The placeholder is the version, like 27.0.")
    }

    /// What Safari's grouped entry says while one of its versions is the one sent.
    static func safariTitle(for choice: Choice) -> String? {
        if choice == .safari { return safariTitle(installedSafari) }
        if choice == .safariLatest { return safariTitle(latestSafari()) }
        return choice.isCustom ? customTitle : nil
    }

    static var ownTitle: String { String(localized: "user-agent.own", defaultValue: "Zigzag’s Own", comment: "Choice in the User agent dropdown of the site panel and Settings › Privacy › Sites, on a site Zigzag sends another browser's user agent to by itself (Slack): the site gets Zigzag's own user agent instead.") }

    static func recommendedTitle(_ name: String) -> String {
        String(localized: "Recommended for \(name)", comment: "First choice in the User agent dropdown of the site panel and Settings › Privacy › Sites, on a site Zigzag sends another browser's user agent to by itself. The placeholder is the site's name, like Slack.")
    }

    static var editCustomAction: String { String(localized: "user-agent.edit-custom-action", defaultValue: "Edit Custom…", comment: "Item at the end of the User agent dropdown in the site panel, once the site has a typed user agent: opens the sheet to change it.") }

    /// Hosts without "www.", each with its choice.
    static var all: [String: Choice] {
        get { (defaults.dictionary(forKey: key) as? [String: String] ?? [:]).compactMapValues(Choice.init(stored:)) }
        set { defaults.set(newValue.mapValues(\.stored), forKey: key) }
    }

    static var sites: Set<String> { Set(all.keys) }

    private static let defaultKey = "UserAgentDefault"

    /// What a site with no choice of its own is sent (#720). Nil is Zigzag's own, as any site.
    ///
    /// This is what makes Default mean something other than Safari: Default is this, Safari is Safari. Without it the two
    /// entries sent the same string and the menu offered two names for one behaviour.
    static var globalDefault: Choice? {
        get { defaults.string(forKey: defaultKey).flatMap(Choice.init(stored:)) }
        set {
            if let newValue { defaults.set(newValue.stored, forKey: defaultKey) } else { defaults.removeObject(forKey: defaultKey) }
        }
    }

    /// What Default sends on a site: a choice kept for it or a parent domain, else the global default, else Zigzag's own,
    /// which is Safari's. A parent's choice is what the page inherits (`choice(for:)`), so Default must say that one.
    static func defaultAgent(forSite site: String?) -> String? {
        if let site, let kept = inherited(forSite: site) { return kept.string }
        return globalDefault?.string ?? Choice.safari.string
    }

    /// The choice covering a site, its own or a parent domain's, the most specific winning.
    static func inherited(forSite site: String) -> Choice? {
        let kept = all
        return kept.keys.filter { site == $0 || site.hasSuffix("." + $0) }.max { $0.count < $1.count }.flatMap { kept[$0] }
    }

    /// What the Default entry says on this site: the agent it sends, by name and version, so it never stands for a
    /// hidden duplicate of an entry beside it (#720).
    static func defaultTitle(forSite site: String?) -> String {
        guard let agent = defaultAgent(forSite: site), !agent.isEmpty else { return defaultTitle }
        if let safari = safariVersion(in: agent) {
            return String(localized: "Default (Safari \(safari))", comment: "First choice in the User agent dropdown of the site panel and Settings › Privacy: the site is sent this Safari, which is what Default is here. The placeholder is the version, like 27.0.")
        }
        if let named = [Choice.safariLatest, .safari, .chrome, .firefox].first(where: { $0.string == agent }), named != .safari, named != .safariLatest {
            return String(localized: "Default (\(named.title))", comment: "First choice in the User agent dropdown of the site panel, once a default user agent is set in Settings › Privacy. The placeholder is that default's name, like Chrome.")
        }
        return String(localized: "Default (Custom)", comment: "First choice in the User agent dropdown of the site panel, once a typed user agent is the default in Settings › Privacy.")
    }

    /// The Safari version an agent names, like "27.0", so the row can say which Safari it is.
    nonisolated static func safariVersion(in agent: String) -> String? {
        guard agent.contains("AppleWebKit") || agent.contains("Safari/") else { return nil }
        guard let range = agent.range(of: "Version/") else { return nil }
        let version = agent[range.upperBound...].prefix { $0.isNumber || $0 == "." }
        return version.isEmpty ? nil : String(version)
    }

    /// Longest allowed typed agent; real ones are under 300 characters.
    nonisolated static let maxLength = 512

    /// Trimmed, on one line, printable ASCII only (it's an HTTP header); nil when empty or not sendable.
    nonisolated static func cleaned(_ text: String) -> String? {
        let line = text.components(separatedBy: .newlines).joined(separator: " ").replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespaces)
        guard !line.isEmpty, line.count <= maxLength, line.unicodeScalars.allSatisfy({ (0x20...0x7E).contains($0.value) }) else { return nil }
        return line
    }

    /// The choice covering the page: its site's or a parent domain's, the most specific winning.
    static func choice(for url: URL?) -> Choice? {
        guard ["http", "https"].contains(url?.scheme?.lowercased() ?? ""), let site = ContentBlocker.site(of: url) else { return nil }
        let kept = all
        return kept.keys.filter { site == $0 || site.hasSuffix("." + $0) }.max { $0.count < $1.count }.flatMap { kept[$0] }
    }

    /// A user agent Zigzag sends a site by itself, while nothing is chosen for it; shown and replaceable in Site
    /// Controls and Settings like a choice (#715).
    struct BuiltIn: Equatable {
        /// Covers its subdomains.
        let site: String
        let name: String
        /// What the dropdown shows while it's in effect.
        let shown: String
        let agent: String
        /// Under User agent in Site Controls, beside what's shown.
        let status: String
        /// Under User agent in Settings, where there's room for why.
        let note: String
    }

    /// The installed Safari's version, which built-in agents depend on. Tests set their own.
    static var installedSafari = WebKitSetup.safariVersion

    /// Safari's newest version as of `date`, or the installed one when that's newer (`DeveloperState.UserAgent.safari(on:)`).
    static func latestSafari(installed: String = installedSafari, on date: Date = Date()) -> String {
        DeveloperState.UserAgent.latestSafari(installed: installed, on: date)
    }

    /// Built-in agents that apply with this Safari installed.
    static func builtIns(safari: String = installedSafari, on date: Date = Date()) -> [BuiltIn] {
        var table: [BuiltIn] = []
        let latest = latestSafari(installed: safari, on: date)
        let major = { (version: String) in DeveloperState.UserAgent.safariNumbers(version).first ?? 0 }
        // Slack takes the newest Safari major and the one before (#708), so only older ones are told the newest (#719).
        if major(safari) < major(latest) - 1 {
            table.append(BuiltIn(site: "slack.com", name: "Slack", shown: "Safari \(latest)", agent: WebKitSetup.userAgent(safari: latest),
                                 status: String(localized: "Slack refuses older Safari", comment: "Under User agent in the site panel, on slack.com while Zigzag sends it the newest Safari's user agent by itself; the dropdown beside it says that Safari, like Safari 27.1."),
                                 note: String(localized: "Slack turns away older Safari, so Zigzag tells it Safari \(latest).", comment: "Under User agent in the site panel and Settings › Privacy › Sites, on slack.com while Zigzag sends it the newest Safari's user agent by itself. The placeholder is that Safari's version, like 27.1.")))
        }
        return table
    }

    /// The built-in agent covering the page, if any.
    static func builtIn(for url: URL?, safari: String = installedSafari, on date: Date = Date()) -> BuiltIn? {
        guard ["http", "https"].contains(url?.scheme?.lowercased() ?? ""), let site = ContentBlocker.site(of: url) else { return nil }
        return builtIns(safari: safari, on: date).first { site == $0.site || site.hasSuffix("." + $0.site) }
    }

    /// What a page is sent and why.
    enum Sent: Equatable {
        /// Nothing chosen and nothing built in: Zigzag's own.
        case own
        case saved(Choice)
        case builtIn(BuiltIn)

        var agent: String? {
            switch self {
            case .own: nil
            case .saved(let choice): choice.agent
            case .builtIn(let builtIn): builtIn.agent
            }
        }
    }

    /// The site's choice, else a built-in agent, else the global default, else Zigzag's own. Site Controls, Settings and
    /// `agent(for:)` all read this (#392, #715, #720).
    static func sent(for url: URL?, safari: String = installedSafari) -> Sent {
        if let choice = choice(for: url) { return .saved(choice) }
        if let builtIn = builtIn(for: url, safari: safari) { return .builtIn(builtIn) }
        if let global = globalDefault { return .saved(global) }
        return .own
    }

    /// What a page at `url` is sent outside the developer tools: Firefox's on addons.mozilla.org, else `sent(for:)`;
    /// nil for Zigzag's own.
    static func agent(for url: URL?, safari: String = installedSafari) -> String? {
        if let url, Tab.addonsPage(url) != nil { return DeveloperState.UserAgent.firefox.string }
        return sent(for: url, safari: safari).agent
    }

    /// Site Controls' and Settings' dropdown: Default (nil), the site's own where a built-in applies, Chrome, Firefox,
    /// Safari's versions as one grouped entry, and the site's typed one while it has it (#720).
    static func offered(with now: Choice?, builtIn: BuiltIn? = nil, site: String? = nil) -> [Choice?] {
        var list: [Choice?] = [nil] + (builtIn == nil ? [] : [.own])
        // Never two entries that send the same agent: Default already sends what one of them sends (#720).
        var sent: Set<String> = []
        if let agent = defaultAgent(forSite: site) { sent.insert(agent) }
        for preset in [Choice.chrome, .firefox] where !sent.contains(preset.string) {
            sent.insert(preset.string)
            list.append(preset)
        }
        // Safari's own entry stands in for its whole group, so it's listed while any of its versions would change what
        // the page is sent, and while one of them is the choice already made: a choice that's kept is always shown, even
        // where it sends what Default sends (#720).
        let choseSafari = now == .safari || now == .safariLatest
        if choseSafari || safariGroup(with: now, site: site).count > 1 { list.append(.safariLatest) }
        if now?.isCustom == true && !sent.contains(now?.string ?? "") { list.append(now) }
        return list
    }

    /// Safari's versions, as the one grouped entry the menu shows them under: the Mac's own and the newest, without the
    /// one Default already sends, then Custom… (#720).
    static func safariGroup(with now: Choice?, site: String?) -> [DropdownButton.Item] {
        // Compared as agents, since that is what Default sends; the versions only name them.
        let defaultSent = defaultAgent(forSite: site)
        var items: [DropdownButton.Item] = []
        var sent: Set<String> = []
        if let defaultSent { sent.insert(defaultSent) }
        // A version is left out when it would change nothing, unless it's the one already chosen: then it's shown.
        for choice in safariPresets() where !sent.contains(choice.string) || now == choice {
            sent.insert(choice.string)
            items.append(DropdownButton.Item(title: choice.title, isChecked: now == choice))
        }
        items.append(DropdownButton.Item(title: customTitle, isChecked: now?.isCustom == true))
        return items
    }

    /// Safari's versions as choices, this Mac's and the newest, without the one that repeats the other.
    static func safariPresets() -> [Choice] {
        installedSafari == latestSafari() ? [.safari] : [.safari, .safariLatest]
    }

    /// What choosing Safari's grouped entry at `offset` means; nil for Custom…, which opens its sheet.
    static func safariChoice(at offset: Int, site: String?, chosen: Choice? = nil) -> Choice? {
        let defaultSent = defaultAgent(forSite: site)
        var versions: [Choice] = []
        var sent: Set<String> = []
        if let defaultSent { sent.insert(defaultSent) }
        for choice in safariPresets() where !sent.contains(choice.string) || chosen == choice { versions.append(choice) }
        return offset < versions.count ? versions[offset] : nil
    }

    /// A dropdown entry's menu title and, where it differs, what the closed dropdown shows.
    static func option(_ choice: Choice?, builtIn: BuiltIn?, site: String? = nil) -> DropdownButton.Option {
        guard let choice else {
            return builtIn.map { DropdownButton.Option(title: recommendedTitle($0.name), shown: $0.shown) }
                ?? DropdownButton.Option(title: defaultTitle(forSite: site))
        }
        return DropdownButton.Option(title: choice.title)
    }

    /// A page's new window or pop-up, before its first request: sent the site's choice from the start.
    static func prepare(_ webView: WKWebView?, for url: URL?) {
        guard let webView, (webView.customUserAgent ?? "").isEmpty, let agent = agent(for: url) else { return }
        webView.customUserAgent = agent
    }

    /// Only the choice under this exact name, for Site Controls and Settings.
    static func choice(forSite site: String) -> Choice? { all[site] }

    /// Nil forgets it; parent and subdomain choices are untouched.
    static func set(_ choice: Choice?, for url: URL?) {
        guard let site = ContentBlocker.site(of: url) else { return }
        set(choice, forSite: site)
    }

    static func set(_ choice: Choice?, forSite site: String) {
        var kept = all
        kept[site] = choice
        all = kept
    }

    static func forget(site: String) { set(nil, forSite: site) }

    static func forgetAll() { defaults.removeObject(forKey: key) }

    /// From Site Controls: kept for the site; `tab` reloads when what its page is sent changed, other tabs on their
    /// next load.
    static func choose(_ choice: Choice?, for url: URL?, in tab: Tab?) {
        guard let site = ContentBlocker.site(of: url), tab?.isPrivate != true else { return }
        let page = tab.flatMap { $0.webView?.url ?? $0.url }
        let before = tab?.userAgent(at: page)
        set(choice, forSite: site)
        // Default under a parent domain's choice still has to mean Zigzag's own, which Safari's is.
        if choice == nil, self.choice(for: url) != nil { set(.safari, forSite: site) }
        guard let tab, before != tab.userAgent(at: page) else { return }
        Diagnostics.note("User agent", site: site, "\(choice.map { $0.isCustom ? "custom" : $0.stored } ?? "default"), reloaded", isPrivate: false)
        tab.reload()
    }

    /// Custom… for the global default (#720): the same sheet, typing the agent every site without its own is sent.
    @discardableResult
    static func showCustomSheet(forGlobal host: NSView, then: @escaping () -> Void) -> FormSheet {
        let field = FilledField(placeholder: WebKitSetup.userAgent)
        field.stringValue = globalDefault?.string ?? WebKitSetup.userAgent
        let sheet = FormSheet.show(in: host, title: String(localized: "Custom User Agent", comment: "Title of the sheet from Custom… in the site panel's User agent dropdown."),
                                   message: String(localized: "Every site you haven’t chosen one for is sent this in place of Zigzag’s own.", comment: "Under the title of the Custom User Agent sheet, when it's opened for the default user agent in Settings › Privacy."),
                                   rows: [FormSheet.Row(label: nil, view: field)],
                                   confirmTitle: String(localized: "Use", comment: "Button of the Custom User Agent sheet: the site is sent what was typed."),
                                   canConfirm: { [weak field] in cleaned(field?.stringValue ?? "") != nil }) { confirmed in
            guard confirmed, let agent = cleaned(field.stringValue) else { return }
            globalDefault = .custom(agent)
            reloadAllTabs()
            then()
        }
        return sheet
    }

    /// Every page follows a change to the global default: what it's sent changed, and nothing else may have (#720).
    static func reloadAllTabs() {
        for tab in WindowManager.shared.openTabs where !tab.isPrivate { tab.reload() }
    }

    /// Custom…: a sheet to type the agent, starting from the one the site is sent now.
    @discardableResult
    static func showCustomSheet(for url: URL, in host: NSView, tab: Tab?) -> FormSheet {
        let field = FilledField(placeholder: WebKitSetup.userAgent)
        field.stringValue = agent(for: url) ?? WebKitSetup.userAgent
        let site = ContentBlocker.site(of: url) ?? ""
        let sheet = FormSheet.show(in: host, title: String(localized: "Custom User Agent", comment: "Title of the sheet from Custom… in the site panel's User agent dropdown."),
                                   message: String(localized: "Pages on \(site) are sent this in place of Zigzag’s own.", comment: "Under the title of the Custom User Agent sheet. The placeholder is the site's name, like example.com."),
                                   rows: [FormSheet.Row(label: nil, view: field)],
                                   confirmTitle: String(localized: "Use", comment: "Button of the Custom User Agent sheet: the site is sent what was typed."),
                                   canConfirm: { [weak field] in cleaned(field?.stringValue ?? "") != nil }) { confirmed in
            guard confirmed, let agent = cleaned(field.stringValue) else { return }
            choose(.custom(agent), for: url, in: tab)
        }
        #if DEBUG
        customSheet = sheet
        #endif
        return sheet
    }

    #if DEBUG
    private(set) static weak var customSheet: FormSheet?
    #endif
}

extension Tab {
    /// What a page at `url` is sent: the developer tools' choice on a development site, else `SiteUserAgents.agent`.
    func userAgent(at url: URL?) -> String? {
        if let url, Self.addonsPage(url) != nil { return DeveloperState.UserAgent.firefox.string }
        return developerInEffect(at: url).userAgent.string ?? SiteUserAgents.agent(for: url)
    }

    /// Sets the web view's user agent for the page it's going to, when that differs.
    func applyUserAgent() {
        guard let webView else { return }
        let wanted = userAgent(at: webView.url ?? url)
        if (webView.customUserAgent ?? "") != (wanted ?? "") { webView.customUserAgent = wanted }
    }
}
