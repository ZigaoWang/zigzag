import WebKit

/// Built-in ad and tracker blocking: EasyList, EasyPrivacy and EasyList China, converted to WebKit's own content-blocker
/// rules when the app is built (scripts/update_blocklists.sh) and matched natively as pages load, with no
/// extension and no JavaScript per request. What those rules can't reach (YouTube's ads, mostly) the community lists'
/// site filters do (AdFilters.swift), which update on their own. On by default; can be turned off for everything, or
/// allowed on a site.
enum ContentBlocker {
    /// The bundled lists, compiled: what pages may not load, then what's hidden on them. The last version's while new
    /// ones compile after an update; empty until the very first compile finishes.
    private(set) static var ruleLists: [WKContentRuleList] = []
    /// The last version's, once replaced: open pages may still have them.
    private static var earlierLists: [WKContentRuleList] = []
    /// A short list of well-known ad and tracking services, used until the full lists are ready.
    private(set) static var fallbackList: WKContentRuleList?
    /// Fires when the lists or the settings change, so open tabs can pick it up.
    static let changed = Signal<Void>()

    private static let enabledKey = "BlockAdsAndTrackers"
    private static let allowedKey = "AdsAllowedSites"
    private static let lastUsedKey = "BlocklistsLastUsed"

    static var isEnabled: Bool {
        get { UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey); changed.send() }
    }

    /// Sites where the person chose to allow ads, by host without "www.".
    static var allowedSites: Set<String> {
        get { Set(UserDefaults.standard.stringArray(forKey: allowedKey) ?? []) }
        set { UserDefaults.standard.set(Array(newValue).sorted(), forKey: allowedKey); changed.send() }
    }

    static func site(of url: URL?) -> String? {
        SiteIdentity(url: url)?.displayHost
    }

    static func isAllowed(on url: URL?) -> Bool {
        guard let site = site(of: url) else { return false }
        let allowed = allowedSites
        // Allowing a site covers its subdomains too.
        return allowed.contains { site == $0 || site.hasSuffix("." + $0) }
    }

    /// Whether a site goes without ad blocking, on for the others or not: it's allowed, or in compatibility mode (#497).
    static func isOff(for url: URL?) -> Bool { isAllowed(on: url) || SiteCompatibility.isOn(for: url) }

    /// Whether a page is blocked.
    static func blocks(on url: URL?) -> Bool { isEnabled && !isOff(for: url) }

    static func setAllowed(_ allowed: Bool, on url: URL?) {
        guard let site = site(of: url) else { return }
        var sites = allowedSites
        if allowed { sites.insert(site) } else { sites = sites.filter { !(site == $0 || site.hasSuffix("." + $0)) } }
        allowedSites = sites
    }

    // MARK: Compiling

    /// A list in the app: its file, and the start of its compiled name. Hiding is apart because the exception that lets
    /// pages themselves open cancels every rule before it in its list.
    nonisolated struct Bundled {
        let file: String
        let prefix: String

        static let blocking = Bundled(file: "blocklist.json", prefix: "zigzag-blocklist-")
        static let hiding = Bundled(file: "blocklist.hiding.json", prefix: "zigzag-hiding-")

        /// The list's rules, as JSON. Slow: about 14 MB once decompressed.
        func rules() -> String? {
            guard let url = Bundle.main.url(forResource: file, withExtension: "lzfse"), let compressed = try? NSData(contentsOf: url),
                  let json = try? compressed.decompressed(using: .lzfse) else { return nil }
            return String(data: json as Data, encoding: .utf8)
        }
    }

    /// The bundled lists' version. It's in their compiled names, so an app update with new lists compiles them once.
    private static let version: String? = Bundle.main.url(forResource: "blocklist.info", withExtension: "json")
        .flatMap { try? Data(contentsOf: $0) }.map { String($0.hashValueStable, radix: 36) }

    private static let fallbackID = "zigzag-trackers-" + String(Data(fallbackJSON.utf8).hashValueStable, radix: 36)

    /// Looks up the compiled lists, compiling the bundled ones if this version hasn't been compiled yet.
    static func prepare() {
        AdEngine.shared.onChange = { DispatchQueue.main.async { changed.send() } }
        AdEngine.shared.start()
        let store = WKContentRuleListStore.default()!
        // The small built-in list, until the full one is ready: compiled once per version, then looked up. Compiling
        // it on every launch held the main thread for a few hundred milliseconds as Zigzag started (#89).
        let useFallback: @MainActor (WKContentRuleList?) -> Void = { list in
            fallbackList = list
            if ruleLists.isEmpty, list != nil { changed.send() }
        }
        store.lookUpContentRuleList(forIdentifier: fallbackID) { list, _ in
            MainActor.assumeIsolated {
                if let list { useFallback(list); return }
                store.compileContentRuleList(forIdentifier: fallbackID, encodedContentRuleList: fallbackJSON) { list, _ in
                    MainActor.assumeIsolated {
                        useFallback(list)
                        // Earlier versions' copies of it (and the one every launch used to rewrite) go.
                        removeOld(withPrefix: "zigzag-trackers-", keeping: fallbackID)
                    }
                }
            }
        }
        guard let version else { return }
        Task { await load(version: version, in: store) { $0.rules() } }
    }

    /// Blocks with a version's bundled lists, looked up, or compiled if they haven't been yet. While they compile after
    /// an update, the last version's do the blocking.
    static func load(version: String, in store: WKContentRuleListStore, rules: @escaping @Sendable (Bundled) -> String?) async {
        let bundled = [Bundled.blocking, .hiding]
        var lists: [WKContentRuleList?] = []
        for list in bundled { lists.append(try? await store.contentRuleList(forIdentifier: list.prefix + version)) }
        let missing = lists.indices.filter { lists[$0] == nil }
        if !missing.isEmpty {
            let compiled = await store.availableIdentifiers() ?? []
            for index in missing {
                for name in compiled where lists[index] == nil && name.hasPrefix(bundled[index].prefix) {
                    lists[index] = try? await store.contentRuleList(forIdentifier: name)
                }
            }
        }
        // Hiding alone would take the short list's place.
        if lists[0] != nil { use(lists.compactMap { $0 }) }
        guard !missing.isEmpty else { return }
        for index in missing {
            let list = bundled[index]
            guard let json = await Task.detached(priority: .utility, operation: { rules(list) }).value else { continue }
            if let new = try? await store.compileContentRuleList(forIdentifier: list.prefix + version, encodedContentRuleList: json) { lists[index] = new }
        }
        guard lists[0] != nil else { return }
        use(lists.compactMap { $0 })
        for (list, kept) in zip(bundled, lists) {
            if let kept { removeOld(withPrefix: list.prefix, keeping: kept.identifier, in: store) }
        }
    }

    /// Open pages follow on their next load.
    static func use(_ lists: [WKContentRuleList]) {
        earlierLists = (earlierLists + ruleLists).filter { !lists.contains($0) }
        ruleLists = lists
        UserDefaults.standard.set(lists.compactMap(\.identifier), forKey: lastUsedKey)
        changed.send()
    }

    /// Removes compiled lists with `prefix` except `current`; versions are in the name, so each change leaves the old
    /// one behind.
    static func removeOld(withPrefix prefix: String, keeping current: String, in store: WKContentRuleListStore = WKContentRuleListStore.default()) {
        store.getAvailableContentRuleListIdentifiers { identifiers in
            MainActor.assumeIsolated {
                for id in identifiers ?? [] where id.hasPrefix(prefix) && id != current {
                    store.removeContentRuleList(forIdentifier: id) { _ in }
                }
            }
        }
    }

    // MARK: Applying

    /// The lists a page should be blocked with right now, if any.
    static var activeLists: [WKContentRuleList] { ruleLists.isEmpty ? [fallbackList].compactMap { $0 } : ruleLists }

    /// Every list a web view may have from Zigzag.
    private static var everyList: [WKContentRuleList] { ruleLists + earlierLists + [fallbackList].compactMap { $0 } }

    /// The names of Zigzag's lists, those still compiling and those yet to be looked up at launch too: a page left
    /// without them stays so when they're ready.
    private static var listNames: Set<String> {
        let compiling = version.map { [Bundled.blocking.prefix + $0, Bundled.hiding.prefix + $0] } ?? []
        let lastUsed = UserDefaults.standard.stringArray(forKey: lastUsedKey) ?? []
        return Set(everyList.compactMap(\.identifier) + [fallbackID] + compiling + lastUsed)
    }

    // MARK: Site filters

    /// The ad blocker extension that blocks ads for this web view's pages, if one does; with a document, the one that
    /// may run in it. In a private window, only one allowed there; else it's Zigzag.
    static func extensionBlocker(for webView: WKWebView, on document: URL? = nil) -> String? {
        let configuration = webView.configuration
        if #available(macOS 15.4, *), configuration.webExtensionController == nil { return nil }
        let store = configuration.websiteDataStore
        if !store.isPersistent {
            guard let profile = (webView as? BrowserWebView)?.owner?.profile else { return nil }
            return AdBlockers.active(in: profile, inPrivate: true, on: document)
        }
        guard let profile = Profiles.shared.opened.first(where: { $0.storeIfMade === store }) else { return nil }
        return AdBlockers.active(in: profile, on: document)
    }

    /// Whether a document, the `page` or a frame in it, gets the community lists' site filters (AdFilters.swift): when
    /// blocking is on, the page's site isn't one you allow ads on, and no ad blocker extension runs the same lists in
    /// the document already.
    static func filtersWanted(in webView: WKWebView, for document: URL?, on page: URL?) -> Bool {
        blocks(on: page) && extensionBlocker(for: webView, on: document) == nil
    }

    /// Readies a document's site filters before it starts loading: the page's, or a frame's, which follows the page it's in.
    static func prepareFilters(in webView: WKWebView, for url: URL, mainFrame: Bool) async {
        let page = mainFrame ? url : webView.url
        await PageFilters.prepare(webView.configuration.userContentController, for: url, mainFrame: mainFrame,
                                  wanted: filtersWanted(in: webView, for: url, on: page))
    }

    /// Takes the site filters out of a web view where they're no longer wanted (blocking turned off, the site
    /// allowed, an ad blocker extension turned on). Pages see it from their next load.
    static func applyFilters(to webView: WKWebView, for url: URL?) {
        if !filtersWanted(in: webView, for: url, on: url) { PageFilters.clear(webView.configuration.userContentController) }
    }

    static func attach(to configuration: WKWebViewConfiguration) {
        let lists = activeLists
        guard isEnabled, !lists.isEmpty else { return }
        for list in lists { configuration.userContentController.add(list) }
        BlockedScriptStandIns.apply(true, to: configuration.userContentController)
    }

    /// Readies a web view for the page it's going to: the full lists (or the short one until they're ready), or none
    /// for that page alone if its site is allowed. The page it's on, which may stay (a download), and other tabs with
    /// the same lists (a page's new window has its opener's) keep what they have. True when it goes without for that
    /// load, redirects included.
    @discardableResult
    static func prepare(_ webView: WKWebView, for url: URL, preferences: WKWebpagePreferences) -> Bool {
        guard WebKitPrivateAPI.canLeaveOutRuleLists else {
            apply(to: webView, for: url)
            return false
        }
        // With blocking off for everything too: it may be turned on while the page is open.
        let leavesOut = isOff(for: url)
        if leavesOut { leaveOut(of: preferences) }
        guard isEnabled else {
            apply(to: webView, for: url)
            return leavesOut
        }
        if !leavesOut { put(activeLists, on: webView) }
        applyScripts(to: webView, for: url, lists: !leavesOut && !activeLists.isEmpty)
        return leavesOut
    }

    /// Loads one page without the lists its web view has; extensions' rules stay.
    static func leaveOut(of preferences: WKWebpagePreferences) {
        WebKitPrivateAPI.leaveOutRuleLists(listNames, of: preferences)
    }

    /// Puts the right lists on a web view for the page it shows: none if blocking is off or the site is allowed,
    /// unless another tab with the same lists still needs them.
    static func apply(to webView: WKWebView, for url: URL?) {
        let blocked = blocks(on: url)
        put(blocked || isNeededByOthers(webView) ? activeLists : [], on: webView)
        applyScripts(to: webView, for: url, lists: blocked && !activeLists.isEmpty)
    }

    /// A page left without the lists has arrived: they come off, so a blank window it opens goes without them too.
    static func pageArrived(in webView: WKWebView, at url: URL?) {
        guard !blocks(on: url), !isNeededByOthers(webView) else { return }
        put([], on: webView)
    }

    private static func put(_ lists: [WKContentRuleList], on webView: WKWebView) {
        let controller = webView.configuration.userContentController
        for list in everyList where !lists.contains(list) { controller.remove(list) }
        for list in lists { controller.add(list) }
    }

    /// Whether another tab with this web view's lists shows, or is going to, a page that's blocked. Without WebKit's
    /// choice per page, the page loading decides for them all.
    private static func isNeededByOthers(_ webView: WKWebView) -> Bool {
        WebKitPrivateAPI.canLeaveOutRuleLists && PageImages.sharing(with: webView).contains { other in
            blocks(on: other.url) || blocks(on: WebKitPrivateAPI.committedURL(of: other) ?? other.url)
        }
    }

    private static func applyScripts(to webView: WKWebView, for url: URL?, lists: Bool) {
        // A library the lists stop that a site needs to start gets a harmless stand-in, where they're on.
        BlockedScriptStandIns.apply(lists, to: webView.configuration.userContentController)
        applyFilters(to: webView, for: url)
    }

    // MARK: Fallback

    /// Ad networks and cross-site trackers. Kept short and well known on purpose: nothing that sites
    /// commonly depend on to work (no CDNs, no sign-in providers, no payment or captcha services).
    private static let fallbackDomains = [
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "google-analytics.com", "adservice.google.com",
        "googletagservices.com", "2mdn.net", "adnxs.com", "adsrvr.org", "advertising.com", "amazon-adsystem.com",
        "criteo.com", "criteo.net", "taboola.com", "outbrain.com", "scorecardresearch.com", "quantserve.com",
        "quantcount.com", "moatads.com", "pubmatic.com", "rubiconproject.com", "openx.net", "casalemedia.com",
        "bidswitch.net", "smartadserver.com", "teads.tv", "yieldmo.com", "sharethrough.com", "33across.com",
        "media.net", "contextweb.com", "lijit.com", "sovrn.com", "indexww.com", "adform.net", "serving-sys.com",
        "zedo.com", "revcontent.com", "mgid.com", "zemanta.com", "hotjar.com", "mouseflow.com", "fullstory.com",
        "crazyegg.com", "luckyorange.com", "clarity.ms", "mixpanel.com", "amplitude.com", "segment.io",
        "segment.com", "heap.io", "heapanalytics.com", "kissmetrics.com", "chartbeat.com", "chartbeat.net",
        "newrelic.com", "nr-data.net", "bluekai.com", "krxd.net", "exelator.com", "demdex.net", "everesttech.net",
        "omtrdc.net", "2o7.net", "adsymptotic.com", "tapad.com", "agkn.com", "rlcdn.com", "liadm.com",
        "pippio.com", "addthis.com", "sharethis.com", "branch.io", "app-measurement.com", "bat.bing.com",
        "ads-twitter.com", "ads.linkedin.com", "analytics.tiktok.com", "ads.yahoo.com", "adroll.com",
        "perfectaudience.com", "steelhousemedia.com", "yandex.ru/metrika", "mc.yandex.ru", "top-fwz1.mail.ru",
    ]

    private static var fallbackJSON: String {
        let rules = fallbackDomains.map { domain -> String in
            let parts = domain.split(separator: "/", maxSplits: 1)
            let host = String(parts[0]).replacingOccurrences(of: ".", with: "\\\\.")
            let path = parts.count > 1 ? "/" + parts[1] : "[/:?]"
            return #"{"trigger":{"url-filter":"^https?://([^/]+\\.)?\#(host)\#(path)","load-type":["third-party"]},"action":{"type":"block"}}"#
        }
        return "[" + rules.joined(separator: ",") + "]"
    }
}

/// Ad blocker extensions. Where one is installed and on, and may run on YouTube, it runs the community lists' scriptlets
/// itself and Zigzag's site filters step aside, so two blockers never change the same page: in that profile, since
/// each profile has its own extensions. Zigzag's blocklists stay on beside it, as browsers' built-in blockers do beside
/// one: both only stop what their lists name, and a site you allow ads on in Zigzag is still allowed in Zigzag's lists.
/// On a site it's kept from, Zigzag's site filters run.
enum AdBlockers {
    /// Each by the ID the Chrome Web Store gives it, with the name people know it by.
    static let known: [String: String] = [
        "ddkjiahejlhfcafbddmgiahcphecmpfh": "uBlock Origin Lite",
        "cjpalhdlnbpafiamejdnhcphjbkeiagm": "uBlock Origin",
        "bgnkhhnnamicmpeenaelnjfhikgbkllg": "AdGuard",
        "gighmmpiobklfepjocnamgkkbiglidom": "AdBlock",
        "cfhdojbkjhnklbpkdaibdccddilifddb": "Adblock Plus",
        "mlomiejdfkolichcflejclcbmpeaniij": "Ghostery",
    ]

    /// The ad blocker installed, on and allowed on YouTube in a profile, by name; with a document, one that may run in
    /// it too. Read from what the profile has installed, not from what's running, as for password managers: pages
    /// restored at launch already get it right.
    static func active(in profile: Profile, inPrivate: Bool = false, on document: URL? = nil) -> String? {
        guard #available(macOS 15.4, *) else { return nil }
        let installs = profile.installs
        let blockers = installs.enabledAdBlockers
        guard !blockers.isEmpty else { return nil }
        let offSites = ExtensionStore.extensionsOffSitesInEffect(in: profile)
        return active(among: blockers.filter { id in
            guard PrivateAccess.sees(isPrivate: inPrivate, allowed: installs.allowsPrivate(id)) else { return false }
            return reachesYouTube(access: installs.siteAccess(id), approved: installs.state(id)?.grantedMatchPatterns,
                                  sites: installs.accessSites(id), excluded: installs.excludedSites(id), offSites: offSites)
                && !isKept(id, from: document, in: installs, offSites: offSites)
        })
    }

    /// Whether an extension is kept from a document's site: extensions are off there, it's off there itself, or On
    /// Specific Sites leaves the site out.
    private static func isKept(_ id: String, from document: URL?, in installs: ExtensionInstalls, offSites: Set<String>) -> Bool {
        guard let document, let site = ContentBlocker.site(of: document) else { return false }
        if ExtensionInstalls.covers(site, in: Array(offSites) + installs.offSites(id) + installs.excludedSites(id)) { return true }
        return installs.siteAccess(id) == .sites && !ExtensionInstalls.covers(site, in: installs.accessSites(id))
            && !installs.allowedPatterns(id).contains { (try? WKWebExtension.MatchPattern(string: $0))?.matches(document) == true }
    }

    /// With several on, the first by name, so the answer doesn't change from one time to the next.
    static func active(among ids: [String]) -> String? { ids.compactMap { known[$0] }.sorted().first }

    /// Whether an extension may run on YouTube as its site access stands: everywhere it was approved for (nil until
    /// its first load records that, when it gets all it asks for), or only the sites listed; a click reaches one tab
    /// only. A site where extensions are off, or one the person excluded it from, is off for it too (On Specific Sites
    /// ignores exclusions, as its own list says where it runs).
    static func reachesYouTube(access: ExtensionInstalls.SiteAccess, approved: [String]?, sites: [String],
                               excluded: [String] = [], offSites: Set<String>) -> Bool {
        let youTube: Set<String> = ["youtube.com", "www.youtube.com", "m.youtube.com"]
        if !offSites.isDisjoint(with: youTube) { return false }
        if access != .sites, ExtensionInstalls.covers("youtube.com", in: excluded) { return false }
        switch access {
        case .all: return approved.map { $0.contains(where: coversYouTube) } ?? true
        case .click: return false
        case .sites: return !youTube.isDisjoint(with: sites)
        }
    }

    /// Whether a match pattern ("<all_urls>", "*://*/*", "https://*.youtube.com/*") takes in YouTube's pages.
    static func coversYouTube(_ pattern: String) -> Bool {
        if pattern == "<all_urls>" { return true }
        guard let schemeEnd = pattern.range(of: "://") else { return false }
        let scheme = pattern[..<schemeEnd.lowerBound]
        guard scheme == "*" || scheme == "https" else { return false }
        let host = pattern[schemeEnd.upperBound...].prefix { $0 != "/" }
        return host == "*" || host == "*.youtube.com" || host == "www.youtube.com"
    }
}

extension Data {
    /// FNV-1a, stable across launches unlike `hashValue`. Puts the rules' version in a compiled list's name.
    var hashValueStable: UInt64 {
        var hash: UInt64 = 0xcbf29ce484222325
        for byte in self { hash = (hash ^ UInt64(byte)) &* 0x100000001b3 }
        return hash
    }
}
