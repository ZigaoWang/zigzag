import AppKit
import WebKit

/// The browser a site's pages are told they're in (#392), for sites that turn Zigzag away by its user agent. Chosen in
/// Site Controls and listed in Settings › Privacy › Sites. A site covers its subdomains and the most specific wins, as
/// with JavaScript. Private windows follow kept choices and don't offer the row, as other site choices.
///
/// Only what someone chooses is applied. Zigzag sends no site a browser version it doesn't run by itself: the Safari
/// it names is the installed one, and the one compatibility override left (addons.mozilla.org) is narrow and
/// documented in `agent(for:)` (#805, #817).
@MainActor
enum SiteUserAgents {
    enum Choice: Equatable {
        case safari, chrome, firefox
        /// Safari's newest version, never older than the installed one (#719). Someone choosing it knowingly asks for
        /// a version the installed engine doesn't have; Zigzag doesn't choose it for a site by itself.
        case safariLatest
        case custom(String)
        /// Zigzag's own, kept by earlier versions on a site they sent another browser's agent to by themselves (#715).
        /// Still read and shown, so an existing choice isn't lost; it sends what Default sends.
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

    static var ownTitle: String { String(localized: "user-agent.own", defaultValue: "Zigzag’s Own", comment: "Choice in the User agent dropdown of the site panel and Settings › Privacy › Sites, on a site a choice kept by an earlier version sends Zigzag's own user agent to: the site gets Zigzag's own user agent.") }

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

    /// The installed Safari's version, which the Safari choices name. Tests set their own.
    static var installedSafari = WebKitSetup.safariVersion

    /// Safari's newest version as of `date`, or the installed one when that's newer (`DeveloperState.UserAgent.safari(on:)`).
    /// Only Safari (Latest), a choice someone makes, sends a version newer than the installed engine.
    static func latestSafari(installed: String = installedSafari, on date: Date = Date()) -> String {
        DeveloperState.UserAgent.latestSafari(installed: installed, on: date)
    }

    /// What a page at `url` is sent outside the developer tools: Firefox's on addons.mozilla.org, else the site's
    /// choice; nil for Zigzag's own.
    ///
    /// The store is the one compatibility override Zigzag still applies by itself, and it's narrow: addons.mozilla.org
    /// shows its Add to Firefox button only to Firefox, and Zigzag's install sheet hangs on that button. Sending a
    /// Gecko user agent from WebKit is still a combination no real browser has (#817); replacing it means changing how
    /// an .xpi is installed, which waits for evidence the store still works without it.
    static func agent(for url: URL?) -> String? {
        if let url, Tab.addonsPage(url) != nil { return DeveloperState.UserAgent.firefox.string }
        return choice(for: url)?.agent
    }

    /// Site Controls' and Settings' dropdown: Default (nil), the presets, and the site's typed one while it has one.
    static func offered(with now: Choice?) -> [Choice?] {
        // A preset sending what Default sends is left out, unless it's the choice already made (#720).
        let presets = Choice.presets.filter { $0.string != Choice.own.string || $0 == now }
        return [nil] + presets + (now?.isCustom == true || now == .own ? [now] : [])
    }

    /// A dropdown entry's menu title.
    static func option(_ choice: Choice?) -> DropdownButton.Option {
        choice.map { DropdownButton.Option(title: $0.title) } ?? DropdownButton.Option(title: defaultTitle)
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
