import AppKit
import WebKit

/// One per-site control, built once and consumed by both Site Controls and Settings › Privacy › Sites (#860): its
/// title, when it's available, its current value, the one write path that performs the side effects every caller gets,
/// and clearing the site's own choice. Both surfaces read and change a control through this model, so a choice made in
/// either reaches open pages the same way, and private windows are refused consistently.
@MainActor
enum SiteControl: String, CaseIterable {
    case darkPage, keepAwake, fullScreenFills, userAgent, crossSiteCookies, adBlocking, cookieBanners, compatibility

    /// What a control is set to for a site: a menu's choice or a switch's state.
    enum Value: Equatable {
        case darkPage(DarkPages.SiteChoice)
        case keepAwake(Bool)
        case fullScreenFills(PageFullScreen.Fill)
        case userAgent(SiteUserAgents.Choice?)
        case crossSiteCookies(SiteCookiePolicy.Choice?)
        case adBlocking(Bool)
        case cookieBanners(Bool)
        case compatibility(Bool)
    }

    /// Where the control is being asked about and changed. Site Controls knows the page and its tab; Settings lists a
    /// site's kept choices and, with no tab of its own, reloads the open tabs a user agent change reaches (`openTabs`).
    struct Context {
        enum Surface { case siteControls, settings }

        var surface: Surface
        /// The host without "www.".
        var site: String
        var url: URL?
        var profileID: UUID = Profile.defaultID
        var isPrivate = false
        /// Site Controls' page rules, which decide visibility there; ignored in Settings.
        var page = SitePanelRows.Context()

        /// A page's Site Controls context, for availability checks.
        static func page(_ page: SitePanelRows.Context) -> Context {
            Context(surface: .siteControls, site: "", url: nil, profileID: Profile.defaultID, isPrivate: page.isPrivate, page: page)
        }

        /// A page's Site Controls context, for reading and writing its choices.
        static func siteControls(site: String, url: URL?, profileID: UUID, isPrivate: Bool, page: SitePanelRows.Context) -> Context {
            Context(surface: .siteControls, site: site, url: url, profileID: profileID, isPrivate: isPrivate, page: page)
        }

        /// Settings › Privacy › Sites' context for one site. With no address known, the site's https origin stands in,
        /// as it does for the rows' availability.
        static func settings(site: String, url: URL?, profileID: UUID) -> Context {
            let address = url ?? URL(string: SiteOrigin.origin(fromLabel: site))
            return Context(surface: .settings, site: site, url: address, profileID: profileID, isPrivate: false, page: SitePanelRows.Context())
        }
    }

    /// What every place calls the control.
    var title: String {
        switch self {
        case .darkPage:
            String(localized: "Dark page", comment: "Row in the site panel's This Site group: draws this site's pages dark.")
        case .keepAwake:
            String(localized: "Keep tabs awake", comment: "Row in the site panel's This Site group: this site's tabs never go to sleep in the background to save memory.")
        case .fullScreenFills:
            String(localized: "Keep full screen in the window", comment: "Row in the site panel's This Site group and in Settings › Privacy › Sites: a video's full screen on this site fills the page's area in the window instead of the whole screen.")
        case .userAgent:
            String(localized: "site.user-agent", defaultValue: "User agent", comment: "Row in the site panel's This Site group and in Settings › Privacy › Sites: the browser this site's pages are told they're in.")
        case .crossSiteCookies:
            String(localized: "Third-party cookies", comment: "Row in the site panel's More for This Site group and in Settings › Privacy › Sites: third-party cookies on this site, including embedded sign-in frames.")
        case .adBlocking:
            String(localized: "Ad blocking", comment: "Row in the site panel's This Site group.")
        case .cookieBanners:
            String(localized: "Cookie banners", comment: "Row in the site panel's This Site group: whether Zigzag answers this site's cookie consent pop-ups with no.")
        case .compatibility:
            String(localized: "Compatibility mode", comment: "Row in the site panel's This Site group and in Settings › Privacy › Sites: for a site that doesn't work right, turns off extensions, ad blocking, cookie banners and zapped elements on it, keeping those choices for later.")
        }
    }

    /// Whether the control has a row (Site Controls) or is listed for the site (Settings). The availability rules live
    /// here so both surfaces offer the same choices.
    func isAvailable(in context: Context) -> Bool {
        switch context.surface {
        case .siteControls:
            let page = context.page
            switch self {
            case .darkPage, .keepAwake:
                return page.siteChoices
            case .fullScreenFills:
                return page.fullScreen
            case .userAgent:
                return page.siteChoices && page.isWeb && page.userAgent
            case .crossSiteCookies:
                return page.isWeb && !page.isPrivate && WebKitPrivateAPI.supportsCookieExceptions
            case .adBlocking:
                return page.isWeb && page.adBlocking && !page.isPrivate
            case .cookieBanners:
                return page.isWeb && page.cookieBanners && !page.isPrivate
            case .compatibility:
                return page.isWeb && !page.isPrivate
            }
        case .settings:
            let site = context.site
            switch self {
            case .darkPage:
                guard context.url != nil else { return false }
                return DarkPages.hasChoice(forSite: site)
            case .keepAwake:
                guard context.url != nil else { return false }
                return KeepAwake.sites.contains(site)
            case .fullScreenFills:
                guard context.url != nil else { return false }
                return PageFullScreen.hasChoice(forSite: site)
            case .userAgent:
                let url = context.url ?? URL(string: SiteOrigin.origin(fromLabel: site))
                let builtIn = SiteUserAgents.builtIn(for: url)
                return SiteUserAgents.choice(forSite: site) != nil
                    || (builtIn?.site == site && SiteUserAgents.sent(for: url) == builtIn.map { .builtIn($0) })
            case .crossSiteCookies:
                guard context.url != nil else { return false }
                return SiteCookiePolicy.choice(forSite: site, in: context.profileID) != nil
            case .adBlocking:
                guard context.url != nil else { return false }
                return ContentBlocker.allowedSites.contains(site)
            case .cookieBanners:
                guard context.url != nil else { return false }
                return CookieBanners.hasChoice(forSite: site)
            case .compatibility:
                return SiteBoosts.all[site]?.compatible == true
            }
        }
    }

    /// What the control shows for the site now.
    func currentValue(in context: Context) -> Value {
        switch self {
        case .darkPage:
            .darkPage(darkPageChoice(in: context))
        case .keepAwake:
            .keepAwake(isOn(in: context))
        case .fullScreenFills:
            .fullScreenFills(fullScreenFill(in: context))
        case .userAgent:
            .userAgent(userAgentChoice(in: context))
        case .crossSiteCookies:
            .crossSiteCookies(crossSiteCookieChoice(in: context))
        case .adBlocking:
            .adBlocking(isOn(in: context))
        case .cookieBanners:
            .cookieBanners(isOn(in: context))
        case .compatibility:
            .compatibility(isOn(in: context))
        }
    }

    /// The Dark page choice kept for the context's site (Automatic when there is none).
    func darkPageChoice(in context: Context) -> DarkPages.SiteChoice {
        DarkPages.siteChoice(for: context.url)
    }

    /// Whether a switch control is on for the context's site.
    func isOn(in context: Context) -> Bool {
        switch self {
        case .keepAwake:
            KeepAwake.isOn(for: context.url)
        case .adBlocking:
            !ContentBlocker.isAllowed(on: context.url)
        case .cookieBanners:
            CookieBanners.handles(context.url)
        case .compatibility:
            SiteCompatibility.isOn(for: context.url)
        default:
            false
        }
    }

    /// The full-screen choice in effect for the context's site.
    func fullScreenFill(in context: Context) -> PageFullScreen.Fill {
        PageFullScreen.fills(for: context.url)
    }

    /// The user agent chosen for the context's site, nil for Zigzag's own or a built-in agent.
    func userAgentChoice(in context: Context) -> SiteUserAgents.Choice? {
        SiteUserAgents.choice(for: context.url) ?? SiteUserAgents.choice(forSite: context.site)
    }

    /// The third-party cookie choice covering the context's site, nil for tracking prevention's default.
    func crossSiteCookieChoice(in context: Context) -> SiteCookiePolicy.Choice? {
        if let choice = SiteCookiePolicy.choice(for: context.url, in: context.profileID) { return choice }
        return SiteCookiePolicy.inherited(forSite: context.site, in: context.profileID)
    }

    /// The one write path for this control: keeps `value` for the site and performs the side effects every caller
    /// gets. Private windows are refused consistently, whether the caller or the tab is private.
    func write(_ value: Value, in context: Context, tab: Tab? = nil) {
        guard !context.isPrivate, !context.page.isPrivate, tab?.isPrivate != true, let url = context.url else { return }
        let site = site(in: context)
        switch (self, value) {
        case (.darkPage, .darkPage(let choice)):
            // Automatic in Settings forgets only the listed site's own, leaving a parent site's alone.
            if context.surface == .settings, choice == .automatic { DarkPages.forget(site: site) } else { DarkPages.setSiteChoice(choice, for: url) }
        case (.keepAwake, .keepAwake(let on)):
            KeepAwake.set(on, for: url)
        case (.fullScreenFills, .fullScreenFills(let fill)):
            PageFullScreen.setChoice(fill == .page ? .page : .screen, for: url)
        case (.userAgent, .userAgent(let choice)):
            writeUserAgent(choice, site: site, in: context, tab: tab)
        case (.crossSiteCookies, .crossSiteCookies(let choice)):
            guard SiteCookiePolicy.set(choice, forSite: site, in: context.profileID) else { return }
            let targets = tab.map { [$0] } ?? (context.surface == .settings ? Self.crossSiteCookieTargets(for: site, in: context.profileID) : [])
            Self.reloadAfterCookieChange(targets, in: context.profileID)
        case (.adBlocking, .adBlocking(let blocked)):
            ContentBlocker.setAllowed(!blocked, on: url)
            for target in reloadTargets(tab: tab) {
                SiteControl.reload(target)
            }
        case (.cookieBanners, .cookieBanners(let handled)):
            CookieBanners.setChoice(handled, for: url)
            for target in reloadTargets(tab: tab) {
                if let webView = target.webView { CookieBanners.forget(in: webView) }
                SiteControl.reload(target)
            }
        case (.compatibility, .compatibility(let on)):
            // Settings changes only the listed site's own, leaving a parent site's alone.
            if context.surface == .settings { SiteCompatibility.set(on, forSite: site) } else { SiteCompatibility.set(on, for: url) }
            for target in reloadTargets(tab: tab) {
                SiteControl.reload(target)
            }
        default:
            break
        }
    }

    /// Clears the site's own choice for this control, leaving every other control and a parent site's choice alone,
    /// with the same side effects on open pages that `write` has. A private window refuses it, as it refuses writing.
    func clear(in context: Context, tab: Tab? = nil) {
        guard !context.isPrivate, !context.page.isPrivate, tab?.isPrivate != true, context.url != nil else { return }
        let site = site(in: context)
        switch self {
        case .darkPage:
            guard DarkPages.hasChoice(forSite: site) else { return }
            DarkPages.forget(site: site)
        case .keepAwake:
            var awake = KeepAwake.sites
            guard awake.remove(site) != nil else { return }
            KeepAwake.sites = awake
        case .fullScreenFills:
            guard PageFullScreen.hasChoice(forSite: site) else { return }
            PageFullScreen.forget(site: site)
        case .userAgent:
            clearUserAgent(site: site, in: context, tab: tab)
        case .crossSiteCookies:
            guard SiteCookiePolicy.choice(forSite: site, in: context.profileID) != nil,
                  SiteCookiePolicy.clear(forSite: site, in: context.profileID) else { return }
            let targets = tab.map { [$0] } ?? (context.surface == .settings ? Self.crossSiteCookieTargets(for: site, in: context.profileID) : [])
            Self.reloadAfterCookieChange(targets, in: context.profileID)
        case .adBlocking:
            var allowed = ContentBlocker.allowedSites
            guard allowed.remove(site) != nil else { return }
            ContentBlocker.allowedSites = allowed
            for target in reloadTargets(tab: tab) {
                SiteControl.reload(target)
            }
        case .cookieBanners:
            guard CookieBanners.hasChoice(forSite: site) else { return }
            CookieBanners.forget(site: site)
            for target in reloadTargets(tab: tab) {
                if let webView = target.webView { CookieBanners.forget(in: webView) }
                SiteControl.reload(target)
            }
        case .compatibility:
            guard SiteBoosts.all[site]?.compatible == true else { return }
            SiteCompatibility.set(false, forSite: site)
            for target in reloadTargets(tab: tab) {
                SiteControl.reload(target)
            }
        }
    }

    /// Tests use their own tabs for a Settings write; normally the app's open tabs.
    static var openTabs: () -> [Tab] = { WindowManager.shared.openTabs }

    /// Reloads a page a write changed; tests use their own to see which pages are reached.
    static var reload: (Tab) -> Void = { $0.reload() }

    private static var cookieTabs: [Tab] {
        openTabs() + MiniWindowController.all.map(\.tab) + WebAppWindowController.all.map(\.tab)
    }

    /// Open, non-private pages of `profile` on `site` or its subdomains, the ones a Settings change or Reset All
    /// reaches.
    static func crossSiteCookieTargets(for site: String, in profile: UUID) -> [Tab] {
        guard let site = SiteCookiePolicy.cleaned(site) else { return [] }
        var seen = Set<ObjectIdentifier>()
        return cookieTabs.filter {
            guard !$0.isPrivate, !$0.isClosed, $0.webView != nil, $0.profile.id == profile,
                  let tabSite = ContentBlocker.site(of: $0.webView?.url ?? $0.url) else { return false }
            let covered = tabSite == site || tabSite.hasSuffix("." + site)
            return covered && seen.insert(ObjectIdentifier($0)).inserted
        }
    }

    /// Settings › Privacy › Sites › Reset All: forgets the profile's third-party cookie choices and reloads the open
    /// pages they covered once revocations are applied.
    static func forgetAllCrossSiteCookies(in profile: UUID) {
        let sites = SiteCookiePolicy.sites(in: profile)
        guard !sites.isEmpty, SiteCookiePolicy.forgetAll(in: profile) else { return }
        reloadCookieSites(sites, in: profile)
    }

    static func crossSiteCookiesRestored(from previous: [String: SiteCookiePolicy.Choice], in profile: UUID) {
        let sites = SiteCookiePolicy.choicesRestored(from: previous, in: profile)
        if !sites.isEmpty { reloadCookieSites(sites, in: profile) }
    }

    private static func reloadCookieSites(_ sites: Set<String>, in profile: UUID) {
        var seen = Set<ObjectIdentifier>()
        let targets = cookieTabs.filter {
            guard !$0.isPrivate, !$0.isClosed, $0.webView != nil, $0.profile.id == profile,
                  let tabSite = ContentBlocker.site(of: $0.webView?.url ?? $0.url) else { return false }
            let covered = sites.contains { tabSite == $0 || tabSite.hasSuffix("." + $0) }
            return covered && seen.insert(ObjectIdentifier($0)).inserted
        }
        reloadAfterCookieChange(targets, in: profile)
    }

    /// Changes for a site and a subdomain can overlap while WebKit applies the profile's rules.
    /// Keep just the latest document check for each tab and reload it once.
    private static var pendingCookieReloads: [UUID: [ObjectIdentifier: @MainActor () -> Void]] = [:]

    private static func reloadAfterCookieChange(_ targets: [Tab], in profile: UUID) {
        let waiting = pendingCookieReloads[profile] != nil
        for tab in targets {
            guard let view = tab.webView else { continue }
            let commit = tab.documentCommits, address = tab.url, page = view.url
            pendingCookieReloads[profile, default: [:]][ObjectIdentifier(tab)] = { [weak tab, weak view] in
                guard let tab, let view, !tab.isClosed, !tab.isPrivate, tab.profile.id == profile,
                      tab.webView === view, !tab.isLeavingPage, tab.documentCommits == commit,
                      tab.url == address, view.url == page else { return }
                SiteControl.reload(tab)
            }
        }
        guard !waiting, pendingCookieReloads[profile] != nil else { return }
        SiteCookiePolicy.whenApplied(profile: profile) {
            guard let reloads = pendingCookieReloads.removeValue(forKey: profile) else { return }
            for reload in reloads.values { reload() }
        }
    }

    private func site(in context: Context) -> String {
        context.site.isEmpty ? (ContentBlocker.site(of: context.url) ?? "") : context.site
    }

    /// The tab Site Controls wrote from; a Settings change reaches open pages on their next load, as before.
    private func reloadTargets(tab: Tab?) -> [Tab] { tab.map { [$0] } ?? [] }

    private func writeUserAgent(_ choice: SiteUserAgents.Choice?, site: String, in context: Context, tab: Tab?) {
        let targets = userAgentTargets(in: context, tab: tab)
        let pages = targets.map { $0.webView?.url ?? $0.url }
        let before = zip(targets, pages).map { target, page in target.userAgent(at: page) }
        SiteUserAgents.keep(choice, forSite: site)
        for index in targets.indices {
            let target = targets[index], old = before[index]
            guard old != target.userAgent(at: pages[index]) else { continue }
            Diagnostics.note("User agent", site: site, "\(choice.map { $0.isCustom ? "custom" : $0.stored } ?? "default"), reloaded", isPrivate: false)
            SiteControl.reload(target)
        }
    }

    private func clearUserAgent(site: String, in context: Context, tab: Tab?) {
        guard SiteUserAgents.choice(forSite: site) != nil else { return }
        let targets = userAgentTargets(in: context, tab: tab)
        let pages = targets.map { $0.webView?.url ?? $0.url }
        let before = zip(targets, pages).map { target, page in target.userAgent(at: page) }
        SiteUserAgents.forget(site: site)
        for index in targets.indices {
            let target = targets[index], old = before[index]
            guard old != target.userAgent(at: pages[index]) else { continue }
            SiteControl.reload(target)
        }
    }

    /// The pages a user-agent write reaches: the tab Site Controls wrote from, or every open non-private tab from
    /// Settings, since a parent site's choice covers its subdomains.
    private func userAgentTargets(in context: Context, tab: Tab?) -> [Tab] {
        if let tab { return [tab] }
        guard context.surface == .settings else { return [] }
        var seen = Set<ObjectIdentifier>()
        return SiteControl.openTabs().filter {
            !$0.isPrivate && !$0.isClosed && $0.webView != nil && seen.insert(ObjectIdentifier($0)).inserted
        }
    }
}

/// The optional, user-triggered prompt for a site's third-party cookie choice (#801): opened only from Site Controls'
/// explicit Ask About Cookies… action, never on its own. Answers keep the same per-site choice the rows do; the rows
/// remain the source of truth and the place to change or clear it.
@MainActor
enum SiteCookiePrompt {
    struct Question {
        let title: String
        let detail: String
        let symbol: String
        let actions: [PermissionAction]
        let canRemember: Bool
    }

    /// The privacy symbol used for the prompt and its toast.
    static let symbol = "hand.raised"

    static func question(forSite site: String) -> Question {
        Question(
            title: String(localized: "Third-party cookies on this site", comment: "Title of the user-triggered prompt for a site's third-party cookie choice."),
            detail: String(localized: "Allowing embedded sign-in on \(site) may also affect other sites on the same domain.", comment: "Cookie prompt. The placeholder is the host. WebKit may share the sign-in allowance across subdomains."),
            symbol: symbol,
            actions: [
                PermissionAction(id: PermissionAction.cancel.id,
                                 title: String(localized: "Not now", comment: "Button on the user-triggered third-party cookies prompt: closes it without changing the site's choice."),
                                 isDeny: true, isProminent: false),
                PermissionAction(id: SiteCookiePolicy.Choice.blockThirdParty.rawValue,
                                 title: SiteCookiePolicy.Choice.blockThirdParty.title,
                                 isDeny: false, isProminent: false),
                PermissionAction(id: SiteCookiePolicy.Choice.allowSignIn.rawValue,
                                 title: SiteCookiePolicy.Choice.allowSignIn.title,
                                 isDeny: false, isProminent: true),
            ],
            canRemember: false
        )
    }

    /// The persistent choice an answer asks for; nil for Not now (cancel), dismissal, or anything unknown.
    static func choice(for answer: PermissionAnswer?) -> SiteCookiePolicy.Choice? {
        guard let answer else { return nil }
        return SiteCookiePolicy.Choice(rawValue: answer.action)
    }

    /// The toast after a choice is kept, naming where it can be changed. Not now shows none.
    static func toastLine(for choice: SiteCookiePolicy.Choice) -> String {
        switch choice {
        case .allowSignIn:
            String(localized: "Allowed embedded sign-in. You can change this in Site Controls.", comment: "Toast after the user-triggered third-party cookies prompt chooses Allow embedded sign-in; names where to change it.")
        case .blockThirdParty:
            String(localized: "Third-party cookies are blocked. You can change this in Site Controls.", comment: "Toast after the user-triggered third-party cookies prompt chooses Block all; names where to change it.")
        }
    }

    /// Shown over the page once a prompt answer chooses a setting; tests replace it to see what would show.
    static var presentToast: (SiteCookiePolicy.Choice, PromptHost, Tab?) -> Void = { choice, host, _ in
        Toast.show(toastLine(for: choice), symbol: symbol, duration: Toast.confirmationDuration,
                   over: host.promptToastPlace.over, area: host.promptToastPlace.area)
    }

    /// When the prompt may ask: not in private windows, and only where the Third-party cookies row is offered.
    static func canAsk(in context: SiteControl.Context, tab: Tab?, host: PromptHost) -> Bool {
        !context.isPrivate && !context.page.isPrivate && tab?.isPrivate != true && !host.promptIsPrivate
            && SiteControl.crossSiteCookies.isAvailable(in: context)
    }

    /// Asks for `context.site`'s third-party cookie choice, keeps the answer through the shared control model, and
    /// confirms it with a toast. Nil for Not now, dismissal, or a private window (which is never asked).
    @discardableResult
    static func ask(in context: SiteControl.Context, tab: Tab?, host: PromptHost) async -> SiteCookiePolicy.Choice? {
        guard canAsk(in: context, tab: tab, host: host) else { return nil }
        let question = question(forSite: context.site)
        let answer = await PermissionPrompt.ask(host: context.site, origin: context.url.flatMap(SiteOrigin.of),
                                                what: SiteControl.crossSiteCookies.title, symbol: question.symbol,
                                                in: host, tab: tab, title: question.title, actions: question.actions,
                                                canRemember: false, detail: question.detail)
        guard let choice = choice(for: answer) else { return nil }
        SiteControl.crossSiteCookies.write(.crossSiteCookies(choice), in: context, tab: tab)
        await SiteCookiePolicy.waitUntilApplied(profile: context.profileID)
        if SiteCookiePolicy.choice(forSite: context.site, in: context.profileID) == choice,
           SiteCookiePolicy.rulesCover(context.url, profile: context.profileID) {
            presentToast(choice, host, tab)
        }
        return choice
    }
}
