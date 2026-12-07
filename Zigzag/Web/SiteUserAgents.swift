import AppKit
import WebKit

/// The browser a site's pages are told they're in (#392), for sites that turn Zigzag away by its user agent. Chosen in
/// Site Controls and listed in Settings › Privacy › Sites. A site covers its subdomains and the most specific wins, as
/// with JavaScript. Private windows follow kept choices and don't offer the row, as other site choices.
@MainActor
enum SiteUserAgents {
    enum Choice: Equatable {
        /// Safari's own agent. Usually Zigzag's own, but with a version when it has to be a newer Safari than the Mac's
        /// (`Safari (Latest)`, #719). Nil is the installed Safari, and also Zigzag's own agent exactly.
        case safari(String?)
        case chrome, firefox
        case custom(String)

        static let presets: [Choice] = [.safari(nil), .chrome, .firefox]

        /// Safari's is Zigzag's own, written out so a subdomain can override a parent's choice with it.
        var string: String {
            switch self {
            case .safari(let version): version.map { WebKitSetup.userAgent(safari: $0) } ?? WebKitSetup.userAgent
            case .chrome: DeveloperState.UserAgent.chrome.string ?? ""
            case .firefox: DeveloperState.UserAgent.firefox.string ?? ""
            case .custom(let agent): agent
            }
        }

        /// What the page is sent. Safari's own is Zigzag's own agent too, so this is never nil now that no agent is
        /// applied without being chosen (#719).
        var agent: String? { string }

        var title: String {
            switch self {
            case .safari(nil): SiteUserAgents.defaultTitle
            case .safari(let version?): SiteUserAgents.latestSafariTitle(version)
            case .chrome: DeveloperTool.userAgentChrome.shortTitle
            case .firefox: DeveloperTool.userAgentFirefox.shortTitle
            case .custom: SiteUserAgents.customTitle
            }
        }

        var stored: String {
            switch self {
            case .safari(nil): "safari"
            case .safari(let version?): "safari:" + version
            case .chrome: "chrome"
            case .firefox: "firefox"
            case .custom(let agent): "custom:" + agent
            }
        }

        init?(stored: String) {
            switch stored {
            case "safari": self = .safari(nil)
            case "chrome": self = .chrome
            case "firefox": self = .firefox
            // A build before #719 saved "own" to opt out of a built-in agent, which no longer exists: that is Safari's own.
            case "own": self = .safari(nil)
            default:
                if stored.hasPrefix("safari:") {
                    let version = String(stored.dropFirst(7))
                    guard SiteUserAgents.isSafariVersion(version) else { return nil }
                    self = .safari(version)
                } else if stored.hasPrefix("custom:") {
                    guard let agent = SiteUserAgents.cleaned(String(stored.dropFirst(7))) else { return nil }
                    self = .custom(agent)
                } else {
                    return nil
                }
            }
        }

        var isCustom: Bool { if case .custom = self { true } else { false } }

        /// Whether the menu has to hold this choice to show it: a typed one, or a Safari version other than the two the
        /// menu already offers.
        var isKeptInMenu: Bool {
            switch self {
            case .custom: true
            case .safari(let version?): true
            case .safari(nil): false
            default: false
            }
        }

        /// A Safari other than the installed one: `Safari (Latest)`, or one typed down to what a site wants.
        var isAheadOfInstalled: Bool {
            guard case .safari(let version?) = self else { return false }
            return LatestSafari.compare(version, SiteUserAgents.installedSafari) > 0
        }

        /// A Safari that reports `version`, or the installed one when it is newer.
        static func latest(_ version: String) -> Choice {
            LatestSafari.compare(version, SiteUserAgents.installedSafari) > 0 ? .safari(SiteUserAgents.trimmed(version)) : .safari(nil)
        }
    }

    /// Tests use their own.
    static var defaults: UserDefaults = .standard
    private static let key = "UserAgentSites"

    static var title: String { String(localized: "site.user-agent", defaultValue: "User agent", comment: "Row in the site panel's This Site group and in Settings › Privacy › Sites: the browser this site's pages are told they're in.") }
    static var defaultTitle: String { String(localized: "user-agent.default", defaultValue: "Default (Safari)", comment: "First choice in the User agent dropdown of the site panel and Settings › Privacy › Sites: the site gets Zigzag's own user agent, as any site, which is the installed Safari's.") }
    static var customTitle: String { String(localized: "user-agent.custom", defaultValue: "Custom", comment: "Choice in the User agent dropdown of the site panel and Settings › Privacy › Sites: the site is sent a user agent you typed.") }
    static var customAction: String { String(localized: "user-agent.custom-action", defaultValue: "Custom…", comment: "Item at the end of the User agent dropdown in the site panel: opens a sheet to type the user agent this site is sent.") }

    static var editCustomAction: String { String(localized: "user-agent.edit-custom-action", defaultValue: "Edit Custom…", comment: "Item at the end of the User agent dropdown in the site panel, once the site has a typed user agent: opens the sheet to change it.") }

    /// The menu item that sends the newest Safari to this site (#719), beside Safari.
    static var latestSafariAction: String { String(localized: "user-agent.latest-safari", defaultValue: "Safari (Latest)…", comment: "Item in the User agent dropdown of the site panel, under Safari: sends the newest Safari, looked up, with a field to change the version.") }

    /// What that choice is called once it's chosen: the version is part of it, so the row shows what the site is sent.
    static func latestSafariTitle(_ version: String) -> String {
        String(localized: "user-agent.latest-safari-version", defaultValue: "Safari \(version)", comment: "Choice in the User agent dropdown of the site panel and Settings › Privacy › Sites: the site is sent this Safari version, newer than the Mac's. The placeholder is a version, like 26.7.")
    }

    /// Under the row in Settings where a version other than the Mac's is sent, so the list says why it's unusual.
    static var newerSafariNote: String {
        String(localized: "user-agent.newer-safari-note", defaultValue: "Told a newer Safari than the Mac’s", comment: "Under User agent in Settings › Privacy › Sites: the site is sent a Safari version newer than the one installed. No period, as with other details there.")
    }

    static var safariVersionTitle: String { String(localized: "user-agent.safari-version", defaultValue: "Safari Version", comment: "Title of the sheet behind Safari (Latest)…) in the site panel's User agent dropdown.") }

    /// The newest Safari found so far, while it's fresh and newer than the installed one; nil until it's looked up.
    static var newestSafari: String? {
        guard let cached = LatestSafari.cached, LatestSafari.now().timeIntervalSince(cached.at) < LatestSafari.lifetime else { return nil }
        let version = LatestSafari.newest(cached.version, installedSafari)
        return LatestSafari.compare(version, installedSafari) > 0 ? version : nil
    }

    /// "26.7" and nothing else: the version is sent in a header, and is compared as numbers.
    nonisolated static func isSafariVersion(_ text: String) -> Bool {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        return parts.allSatisfy { !$0.isEmpty && $0.allSatisfy(\.isNumber) && Int($0) != nil }
    }

    /// The first two parts of a typed version, so "26.7.3" is sent as "26.7".
    nonisolated static func trimmed(_ text: String) -> String {
        let parts = text.split(separator: ".").map(String.init)
        guard let major = parts.first else { return text }
        return "\(major).\(parts.count > 1 ? parts[1] : "0")"
    }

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
        let kept = all
        return kept.keys.filter { site == $0 || site.hasSuffix("." + $0) }.max { $0.count < $1.count }.flatMap { kept[$0] }
    }

    /// The installed Safari's version, which `Safari (Latest)` is compared against. Tests set their own.
    static var installedSafari = WebKitSetup.safariVersion

    /// What `Safari (Latest)` sends: the newest Safari, and never older than the installed one. The lookup runs here,
    /// and only for the site that asked, so a site on another agent never makes a request. Nil when Apple's list can't
    /// be read and the installed Safari is what to send.
    static func latestSafari() async -> Choice {
        guard let version = await LatestSafari.current(installed: installedSafari) else { return .safari(nil) }
        return .latest(version)
    }

    /// What a page is sent and why.
    enum Sent: Equatable {
        /// Nothing chosen: Zigzag's own.
        case own
        case saved(Choice)

        var agent: String? {
            switch self {
            case .own: nil
            case .saved(let choice): choice.agent
            }
        }
    }

    /// The site's choice, else Zigzag's own. Site Controls, Settings and `agent(for:)` all read this.
    static func sent(for url: URL?) -> Sent {
        if let choice = choice(for: url) { return .saved(choice) }
        return .own
    }

    /// What a page at `url` is sent outside the developer tools: Firefox's on addons.mozilla.org, else `sent(for:)`;
    /// nil for Zigzag's own.
    static func agent(for url: URL?) -> String? {
        if let url, Tab.addonsPage(url) != nil { return DeveloperState.UserAgent.firefox.string }
        return sent(for: url).agent
    }

    /// Site Controls' dropdown: Default (nil) and the presets, with `Safari (Latest)` in place of Safari when this Mac's
    /// Safari is behind it, and the site's own choice kept while it has one.
    static func offered(with now: Choice?, latest: String? = nil) -> [Choice?] {
        var choices: [Choice?] = [nil] + Choice.presets
        if let latest { choices[1] = .safari(trimmed(latest)) }
        if now?.isKeptInMenu == true { choices.append(now) }
        return choices
    }

    /// A dropdown entry's menu title. `Safari (Latest)` names the version it sends, so the row says what the site gets.
    static func option(_ choice: Choice?) -> DropdownButton.Option {
        guard let choice else { return DropdownButton.Option(title: defaultTitle) }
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
        if choice == nil, self.choice(for: url) != nil { set(.safari(nil), forSite: site) }
        guard let tab, before != tab.userAgent(at: page) else { return }
        Diagnostics.note("User agent", site: site, "\(choice.map { $0.isCustom ? "custom" : $0.stored } ?? "default"), reloaded", isPrivate: false)
        tab.reload()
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

    /// `Safari (Latest)…`: a sheet to set which Safari version this site is sent, starting from the newest known. The
    /// lookup runs only from here, so choosing any other agent never asks Apple anything.
    @discardableResult
    static func showLatestSheet(for url: URL, in host: NSView, tab: Tab?) async -> FormSheet? {
        let site = ContentBlocker.site(of: url) ?? ""
        let resolved = await latestSafari()
        let field = FilledField(placeholder: WebKitSetup.safariVersion)
        if case .safari(let version?) = resolved { field.stringValue = version } else { field.stringValue = WebKitSetup.safariVersion }
        let sheet = FormSheet.show(in: host, title: safariVersionTitle,
                                   message: String(localized: "Pages on \(site) are sent this Safari version in place of Zigzag’s own. A newer one is sent when it is found; the number is what a site reads.", comment: "Under the title of the Safari Version sheet. The placeholder is the site's name, like example.com."),
                                   rows: [FormSheet.Row(label: nil, view: field)],
                                   confirmTitle: String(localized: "Use", comment: "Button of the Safari Version sheet: the site is sent that Safari."),
                                   canConfirm: { [weak field] in isSafariVersion(field?.stringValue ?? "") }) { confirmed in
            guard confirmed else { return }
            let typed = field.stringValue
            guard isSafariVersion(typed) else { return }
            choose(.latest(typed), for: url, in: tab)
        }
        #if DEBUG
        latestSheet = sheet
        #endif
        return sheet
    }

    #if DEBUG
    private(set) static weak var customSheet: FormSheet?
    private(set) static weak var latestSheet: FormSheet?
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
