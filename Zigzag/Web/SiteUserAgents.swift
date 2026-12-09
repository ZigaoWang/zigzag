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
            case .safari: "Safari"
            case .safariLatest: SiteUserAgents.safariLatestTitle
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
    /// Names the Safari it sends, so it never reads as a second Safari entry (#720).
    static var defaultTitle: String { String(localized: "user-agent.default", defaultValue: "Default (Safari \(installedSafari))", comment: "First choice in the User agent dropdown of the site panel and Settings › Privacy › Sites: the site gets Zigzag's own user agent, as any site, which is the installed Safari's. The placeholder is its version, like 27.3.") }
    static var customTitle: String { String(localized: "user-agent.custom", defaultValue: "Custom", comment: "Choice in the User agent dropdown of the site panel and Settings › Privacy › Sites: the site is sent a user agent you typed.") }
    static var customAction: String { String(localized: "user-agent.custom-action", defaultValue: "Custom…", comment: "Item at the end of the User agent dropdown in the site panel: opens a sheet to type the user agent this site is sent.") }

    static var safariLatestTitle: String { String(localized: "user-agent.safari-latest", defaultValue: "Safari (Latest)", comment: "Choice in the User agent dropdown of the site panel and Settings › Privacy › Sites: the site is told it's in Safari's newest version, or the installed one when that's newer.") }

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
        return inherited(forSite: site)
    }

    /// The choice covering a site, its own or a parent domain's, the most specific winning.
    static func inherited(forSite site: String) -> Choice? {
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

    /// The site's choice, else a built-in agent, else Zigzag's own. Site Controls, Settings and `agent(for:)` all read
    /// this.
    static func sent(for url: URL?, safari: String = installedSafari) -> Sent {
        if let choice = choice(for: url) { return .saved(choice) }
        if let builtIn = builtIn(for: url, safari: safari) { return .builtIn(builtIn) }
        return .own
    }

    /// What a page at `url` is sent outside the developer tools: Firefox's on addons.mozilla.org, else `sent(for:)`;
    /// nil for Zigzag's own.
    static func agent(for url: URL?, safari: String = installedSafari) -> String? {
        if let url, Tab.addonsPage(url) != nil { return DeveloperState.UserAgent.firefox.string }
        return sent(for: url, safari: safari).agent
    }

    /// Site Controls' and Settings' dropdown: Default (nil), the presets, and the site's typed one while it has one.
    /// Where a built-in agent applies, nil is it, then Zigzag's own.
    static func offered(with now: Choice?, builtIn: BuiltIn? = nil) -> [Choice?] {
        guard builtIn == nil else { return [nil, .own] + Choice.presets + (now?.isCustom == true ? [now] : []) }
        // A preset sending what Default sends is left out, unless it's the choice already made (#720).
        let presets = Choice.presets.filter { $0.string != Choice.own.string || $0 == now }
        return [nil] + presets + (now?.isCustom == true || now == .own ? [now] : [])
    }

    /// A dropdown entry's menu title and, where it differs, what the closed dropdown shows.
    static func option(_ choice: Choice?, builtIn: BuiltIn?) -> DropdownButton.Option {
        guard let choice else {
            return builtIn.map { DropdownButton.Option(title: recommendedTitle($0.name), shown: $0.shown) } ?? DropdownButton.Option(title: defaultTitle)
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

    /// From a dropdown: kept for the site. Default under a parent domain's choice still has to mean Zigzag's own,
    /// which Safari's is.
    static func keep(_ choice: Choice?, forSite site: String) {
        set(choice, forSite: site)
        if choice == nil, inherited(forSite: site) != nil { set(.safari, forSite: site) }
    }

    static func forget(site: String) { set(nil, forSite: site) }

    static func forgetAll() { defaults.removeObject(forKey: key) }

    /// From Site Controls: kept for the site; `tab` reloads when what its page is sent changed, other tabs on their
    /// next load.
    static func choose(_ choice: Choice?, for url: URL?, in tab: Tab?) {
        guard let site = ContentBlocker.site(of: url), tab?.isPrivate != true else { return }
        let page = tab.flatMap { $0.webView?.url ?? $0.url }
        let before = tab?.userAgent(at: page)
        keep(choice, forSite: site)
        guard let tab, before != tab.userAgent(at: page) else { return }
        Diagnostics.note("User agent", site: site, "\(choice.map { $0.isCustom ? "custom" : $0.stored } ?? "default"), reloaded", isPrivate: false)
        tab.reload()
    }

    /// Custom…: a sheet to type the agent, starting from the one the site is sent now.
    @discardableResult
    static func showCustomSheet(for url: URL, in host: NSView, tab: Tab?) -> FormSheet {
        // The whole agent shows, wrapped; Return still answers the sheet.
        let field = MultilineField(text: agent(for: url) ?? WebKitSetup.userAgent)
        field.returnSubmits = true
        field.setAccessibilityLabel(String(localized: "Custom User Agent", comment: "Title of the sheet from Custom… in the site panel's User agent dropdown."))
        let site = ContentBlocker.site(of: url) ?? ""
        weak var sheetRef: FormSheet?
        field.onChange = { _ in sheetRef?.revalidate() }
        let sheet = FormSheet.show(in: host, title: String(localized: "Custom User Agent", comment: "Title of the sheet from Custom… in the site panel's User agent dropdown."),
                                   symbol: "globe",
                                   message: String(localized: "Pages on \(site) are sent this in place of Zigzag’s own.", comment: "Under the title of the Custom User Agent sheet. The placeholder is the site's name, like example.com."),
                                   rows: [FormSheet.Row(label: nil, view: field, height: Self.fieldHeight)],
                                   confirmTitle: String(localized: "Use", comment: "Button of the Custom User Agent sheet: the site is sent what was typed."),
                                   canConfirm: { [weak field] in cleaned(field?.text ?? "") != nil }) { confirmed in
            guard confirmed, let agent = cleaned(field.text) else { return }
            choose(.custom(agent), for: url, in: tab)
        }
        sheetRef = sheet
        DispatchQueue.main.async { field.focus() }
        #if DEBUG
        customSheet = sheet
        #endif
        return sheet
    }

    /// Three lines of the field's text: room for a whole agent string.
    private static let fieldHeight: CGFloat = ceil(NSLayoutManager().defaultLineHeight(for: Tokens.Font.body()) * 3) + 12 + 3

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
