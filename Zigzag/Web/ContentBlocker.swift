import WebKit

/// Built-in ad and tracker blocking: EasyList, EasyPrivacy and EasyList China, converted to WebKit's own content-blocker
/// rules when the app is built (scripts/update_blocklists.sh) and matched natively as pages load, with no
/// extension and no JavaScript per request. What those rules can't reach (YouTube's ads, mostly) the community lists'
/// site filters do (AdFilters.swift), which update on their own. On by default; can be turned off for everything, or
/// allowed on a site.
enum ContentBlocker {
    /// The bundled lists, compiled: what pages may not load, then what's hidden on them. Empty until the first compile
    /// finishes (once per list version).
    private(set) static var ruleLists: [WKContentRuleList] = []
    /// A short list of well-known ad and tracking services, used until the full lists are ready.
    private(set) static var fallbackList: WKContentRuleList?
    /// Fires when the lists or the settings change, so open tabs can pick it up.
    static let changed = Signal<Void>()

    private static let enabledKey = "BlockAdsAndTrackers"
    private static let allowedKey = "AdsAllowedSites"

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

    /// Whether a page is blocked: blocking on, the site not allowed, and not in compatibility mode (#497).
    static func blocks(on url: URL?) -> Bool {
        isEnabled && !isAllowed(on: url) && !SiteCompatibility.isOn(for: url)
    }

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

    /// Looks up the compiled lists, compiling the bundled ones if this version hasn't been compiled yet.
    static func prepare() {
        AdEngine.shared.onChange = { DispatchQueue.main.async { changed.send() } }
        AdEngine.shared.start()
        let store = WKContentRuleListStore.default()!
        // The small built-in list, until the full one is ready: compiled once per version, then looked up. Compiling
        // it on every launch held the main thread for a few hundred milliseconds as Zigzag started (#89).
        let fallbackID = "zigzag-trackers-" + String(Data(fallbackJSON.utf8).hashValueStable, radix: 36)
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
        guard let info = Bundle.main.url(forResource: "blocklist.info", withExtension: "json"),
              let infoData = try? Data(contentsOf: info) else { return }
        // The identifiers carry the lists' version, so an app update with new lists compiles them once.
        let version = String(infoData.hashValueStable, radix: 36)
        Task {
            guard let blocking = await compiled(.blocking, version: version) else { return }
            let hiding = await compiled(.hiding, version: version)
            ruleLists = [blocking, hiding].compactMap { $0 }
            changed.send()
        }
    }

    /// A bundled list, looked up, or compiled if this version hasn't been yet.
    private static func compiled(_ bundled: Bundled, version: String) async -> WKContentRuleList? {
        let store = WKContentRuleListStore.default()!
        let identifier = bundled.prefix + version
        if let list = try? await store.contentRuleList(forIdentifier: identifier) { return list }
        guard let rules = await Task.detached(priority: .utility, operation: { bundled.rules() }).value,
              let list = try? await store.compileContentRuleList(forIdentifier: identifier, encodedContentRuleList: rules) else { return nil }
        removeOld(withPrefix: bundled.prefix, keeping: identifier)
        return list
    }

    /// Removes compiled lists with `prefix` except `current`; versions are in the name, so each change leaves the old
    /// one behind.
    static func removeOld(withPrefix prefix: String, keeping current: String) {
        let store = WKContentRuleListStore.default()!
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

    // MARK: Site filters

    /// The ad blocker extension that blocks ads for this web view's pages, if one does. In a private window, only one
    /// allowed there; else it's Zigzag.
    static func extensionBlocker(for webView: WKWebView) -> String? {
        let configuration = webView.configuration
        if #available(macOS 15.4, *), configuration.webExtensionController == nil { return nil }
        let store = configuration.websiteDataStore
        if !store.isPersistent {
            guard let profile = (webView as? BrowserWebView)?.owner?.profile else { return nil }
            return AdBlockers.active(in: profile, inPrivate: true)
        }
        guard let profile = Profiles.shared.opened.first(where: { $0.storeIfMade === store }) else { return nil }
        return AdBlockers.active(in: profile)
    }

    /// Whether pages in a web view get the community lists' site filters (AdFilters.swift): when blocking is on, the
    /// page's site isn't one you allow ads on, and no ad blocker extension runs the same lists there already.
    static func filtersWanted(in webView: WKWebView, on page: URL?) -> Bool {
        blocks(on: page) && extensionBlocker(for: webView) == nil
    }

    /// Readies a document's site filters before it starts loading: the page's, or a frame's, which follows the page it's in.
    static func prepareFilters(in webView: WKWebView, for url: URL, mainFrame: Bool) async {
        let page = mainFrame ? url : webView.url
        await PageFilters.prepare(webView.configuration.userContentController, for: url, mainFrame: mainFrame,
                                  wanted: filtersWanted(in: webView, on: page))
    }

    /// Takes the site filters out of a web view where they're no longer wanted (blocking turned off, the site
    /// allowed, an ad blocker extension turned on). Pages see it from their next load.
    static func applyFilters(to webView: WKWebView, for url: URL?) {
        if !filtersWanted(in: webView, on: url) { PageFilters.clear(webView.configuration.userContentController) }
    }

    static func attach(to configuration: WKWebViewConfiguration) {
        let lists = activeLists
        guard isEnabled, !lists.isEmpty else { return }
        for list in lists { configuration.userContentController.add(list) }
        BlockedScriptStandIns.apply(true, to: configuration.userContentController)
    }

    /// Puts the right lists on a page's web view for where it's going: none if blocking is off or the site
    /// is allowed, otherwise the full ones (or the short one until they're ready).
    static func apply(to webView: WKWebView, for url: URL?) {
        let controller = webView.configuration.userContentController
        let wanted = blocks(on: url) ? activeLists : []
        for list in ruleLists + [fallbackList].compactMap({ $0 }) where !wanted.contains(list) {
            controller.remove(list)
        }
        for list in wanted { controller.add(list) }
        // A library the lists stop that a site needs to start gets a harmless stand-in, where they're on.
        BlockedScriptStandIns.apply(!wanted.isEmpty, to: controller)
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

    /// The ad blocker installed, on and allowed on YouTube in a profile, by name. Read from what the profile has
    /// installed, not from what's running, as for password managers: pages restored at launch already get it right.
    static func active(in profile: Profile, inPrivate: Bool = false) -> String? {
        guard #available(macOS 15.4, *) else { return nil }
        let installs = profile.installs
        let offSites = ExtensionStore.extensionsOffSitesInEffect(in: profile)
        return active(among: known.keys.filter { id in
            guard installs.isEnabled(id), installs.isInstalled(id),
                  PrivateAccess.sees(isPrivate: inPrivate, allowed: installs.allowsPrivate(id)) else { return false }
            return reachesYouTube(access: installs.siteAccess(id), approved: installs.state(id)?.grantedMatchPatterns,
                                  sites: installs.accessSites(id), excluded: installs.excludedSites(id), offSites: offSites)
        })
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
