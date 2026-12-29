import Foundation
import WebKit

/// Third-party cookies for one site, per profile (#801). WebKit's tracking prevention stays on: every site starts
/// blocking third-party cookies until you've used it, then WebKit's tracker list decides. A site here can instead
/// let embedded sign-in frames use cookies as Chrome does (`allowSignIn`), or block every third-party cookie,
/// including ones from sites never classified as trackers (`blockThirdParty`). Chosen in Site Controls and listed
/// in Settings › Privacy › Sites; private windows follow no profile's choices.
@MainActor
enum SiteCookiePolicy {
    enum Choice: String, CaseIterable, Sendable {
        /// Logs the site's user interaction and lets WebKit's per-site policy decide.
        case allowSignIn
        /// Blocks third-party cookies on the site, including script-written cookies in third-party frames.
        case blockThirdParty

        var stored: String { rawValue }

        /// What the page script sees: Block's content rule and script speak the same word.
        var scriptChoice: String {
            switch self {
            case .allowSignIn: "allow"
            case .blockThirdParty: "block"
            }
        }

        var title: String {
            switch self {
            case .allowSignIn:
                String(localized: "Allow embedded sign-in", comment: "Choice for Third-party cookies for one site in Site Controls and Settings › Privacy › Sites: embedded sign-in frames may use their cookies on this site.")
            case .blockThirdParty:
                String(localized: "Block all", comment: "Choice for Third-party cookies for one site in Site Controls and Settings › Privacy › Sites: every third-party cookie is blocked on this site.")
            }
        }

        var detail: String {
            switch self {
            case .allowSignIn:
                String(localized: "Embedded sign-in can use cookies here. Other subdomains may share this access.", comment: "Explains the scope of allowing cookies for embedded sign-in in Site Controls and Settings.")
            case .blockThirdParty:
                String(localized: "Block all third-party cookies on this site.", comment: "Under Third-party cookies for one site in Settings › Privacy › Sites: every third-party cookie is blocked.")
            }
        }
    }

    /// Tests use their own.
    static var defaults: UserDefaults = .standard
    /// Tests use their own rule store.
    static var ruleStore: WKContentRuleListStore? = .default()
    /// Where a log of user interaction reaches this profile's existing store; tests use their own.
    static var storeIfMade: (UUID) -> WKWebsiteDataStore? = { Profiles.shared.listed($0)?.storeIfMade }
    /// Where clearing an old allow exception reaches the profile's store, making one if needed; tests use their own.
    static var storeForRevoke: (UUID) -> WKWebsiteDataStore? = { id in
        guard let profile = Profiles.shared.listed(id) else { return nil }
        return profile.storeIfMade ?? profile.store
    }
    /// What logs a site as used, calling `completion` once applied; tests use their own.
    static var logInteraction: (URL, WKWebsiteDataStore, @escaping () -> Void) -> Void = { url, store, done in
        WebKitPrivateAPI.logUserInteraction(for: url, in: store, completion: done)
    }
    /// Tests substitute a recorder for the store operation.
    static var clearStatistics: (WKWebsiteDataStore, Set<String>) async -> Void = { store, domains in
        await WebKitPrivateAPI.clearResourceLoadStatistics(in: store, domains: domains)
    }
#if DEBUG
    /// Tests use their own to make a replacement rule list fail to compile.
    static var debugCompileRuleList: (@MainActor (WKContentRuleListStore, String, String) async -> WKContentRuleList?)?
#endif

    /// A profile's choices changed, from Site Controls or Settings.
    static let changed = Signal<UUID>()

    // MARK: Choices

    /// The site key: a host without "www.", as other per-site choices store it.
    nonisolated static func cleaned(_ site: String) -> String? {
        SiteIdentity(host: site)?.displayHost
    }

    private static func key(in profile: UUID) -> String {
        ProfileKey.crossSiteCookieSites.name(in: profile)
    }

    /// Every site with its own choice, keyed as stored.
    static func all(in profile: UUID) -> [String: Choice] {
        (defaults.dictionary(forKey: key(in: profile)) as? [String: String] ?? [:]).compactMapValues(Choice.init(rawValue:))
    }

    private static func save(_ choices: [String: Choice], in profile: UUID) {
        if choices.isEmpty { defaults.removeObject(forKey: key(in: profile)) }
        else { defaults.set(choices.mapValues(\.stored), forKey: key(in: profile)) }
    }

    static var sites: Set<String> { Set(all(in: Profile.defaultID).keys) }
    static func sites(in profile: UUID) -> Set<String> { Set(all(in: profile).keys) }

    static func allowSites(in profile: UUID) -> Set<String> {
        Set(all(in: profile).filter { $0.value == .allowSignIn }.keys)
    }

    static func strictSites(in profile: UUID) -> Set<String> {
        Set(all(in: profile).filter { $0.value == .blockThirdParty }.keys)
    }

    /// Only the choice under this exact name, for Settings › Privacy › Sites.
    static func choice(forSite site: String) -> Choice? { all(in: Profile.defaultID)[site] }
    static func choice(forSite site: String, in profile: UUID) -> Choice? { all(in: profile)[site] }

    /// The most specific choice covering a site, parent domains included.
    static func inherited(forSite rawSite: String, in profile: UUID = Profile.defaultID) -> Choice? {
        guard let site = cleaned(rawSite) else { return nil }
        return inherited(forSite: site, choices: all(in: profile))
    }

    private static func inherited(forSite site: String, choices: [String: Choice]) -> Choice? {
        choices[site] ?? parent(of: site, in: choices)?.value
    }

    private static func parent(of site: String, in choices: [String: Choice]) -> (key: String, value: Choice)? {
        choices.lazy.filter { site.hasSuffix("." + $0.key) }.max { $0.key.count < $1.key.count }
    }

    /// The checkmark belongs to the choice saved on this host. Removing it restores the nearest parent's rule.
    static func menu(forSite site: String, in profile: UUID) -> (titles: [String], selected: Int, fallback: Choice?) {
        let saved = all(in: profile)
        let parent = parent(of: site, in: saved)
        var titles = choices.map { title(for: $0) }
        if let parent {
            titles[0] = String(localized: "Use setting from \(parent.key)", comment: "Third-party cookie menu. Remove the local override and use the setting from the parent domain named by the placeholder.")
        }
        return (titles, choices.firstIndex(of: saved[site]) ?? 0, parent?.value)
    }

    /// The https address used to tell WebKit a site was used, with IPv6 literals bracketed and invalid keys rejected.
    static func url(forSite rawSite: String) -> URL? {
        guard let site = cleaned(rawSite) else { return nil }
        let hasColon = site.contains(":")
        var bytes = in6_addr()
        let isIPv6 = hasColon && inet_pton(AF_INET6, site, &bytes) == 1
        guard !hasColon || isIPv6 else { return nil }
        var components = URLComponents()
        components.scheme = "https"
        components.percentEncodedHost = isIPv6 ? "[\(site)]" : site
        return components.url
    }

    static func choice(for url: URL?, in profile: UUID = Profile.defaultID) -> Choice? {
        guard let site = ContentBlocker.site(of: url) else { return nil }
        return inherited(forSite: site, in: profile)
    }

    static func title(for choice: Choice?) -> String {
        choice?.title ?? String(localized: "site-cookies.default", defaultValue: "Default", comment: "Choice for Third-party cookies for one site in Site Controls and Settings › Privacy › Sites: follows tracking prevention, blocking third-party cookies until the site has been used.")
    }

    static func detail(for choice: Choice?) -> String {
        choice?.detail ?? String(localized: "Third-party cookies are blocked until you've used this site; after that, known trackers are blocked.", comment: "Under Third-party cookies for one site in Settings › Privacy › Sites when it follows the default: third-party cookies are blocked until the site has been used, then tracking prevention's own list decides.")
    }

    /// The menu's choices, Default first.
    static let choices: [Choice?] = [nil] + Choice.allCases.map(Optional.some)

    /// Stores a site's choice; nil follows the parent site or the default. Logs a new sign-in exception, revokes one
    /// that's removed, and refreshes this profile's strict rules.
    @discardableResult
    static func set(_ choice: Choice?, forSite rawSite: String, in profile: UUID = Profile.defaultID) -> Bool {
        guard let site = cleaned(rawSite) else { return false }
        var choices = all(in: profile)
        let old = choices[site]
        if old == choice { return false }
        if let choice { choices[site] = choice } else { choices.removeValue(forKey: site) }
        save(choices, in: profile)
        if old == .allowSignIn, choice != .allowSignIn {
            revokeAllowances(for: [site], in: profile)
        } else if old != .allowSignIn, choice == .allowSignIn, let store = storeIfMade(profile),
                  let url = url(forSite: site) {
            enqueueEffect(profile) { await waitForLog(url, in: store) }
        }
        updateScripts(for: profile)
        changed.send(profile)
        refreshRules(for: profile)
        return true
    }

    @discardableResult
    static func clear(forSite site: String, in profile: UUID = Profile.defaultID) -> Bool {
        set(nil, forSite: site, in: profile)
    }

    /// Settings › Privacy › Sites › Reset All. Clears the profile's choices, revoking an allow exception if there
    /// was one, and refreshes its rules.
    @discardableResult
    static func forgetAll(in profile: UUID = Profile.defaultID) -> Bool {
        let choices = all(in: profile)
        guard !choices.isEmpty else { return false }
        let allowed = Set(choices.filter { $0.value == .allowSignIn }.keys)
        defaults.removeObject(forKey: key(in: profile))
        revokeAllowances(for: allowed, in: profile)
        updateScripts(for: profile)
        changed.send(profile)
        refreshRules(for: profile)
        return true
    }

    /// A backup writes the whole profile at once. Compare against the final choices so an exception
    /// moving between sibling hosts never clears their shared interaction record.
    static func choicesRestored(from previous: [String: Choice], in profile: UUID) -> Set<String> {
        let current = all(in: profile)
        let sites = Set(previous.keys).union(current.keys).filter { previous[$0] != current[$0] }
        guard !sites.isEmpty else { return [] }
        let added = sites.filter { current[$0] == .allowSignIn }.sorted()
        // Revoking may create the store, which already logs all the restored allowances on creation.
        let store = storeIfMade(profile)
        revokeAllowances(for: sites.filter { previous[$0] == .allowSignIn }, in: profile)
        if let store, !added.isEmpty {
            enqueueEffect(profile) {
                for site in added { await logSite(site, in: store) }
            }
        }
        updateScripts(for: profile)
        changed.send(profile)
        refreshRules(for: profile)
        return sites
    }

    // MARK: WebKit side effects

    /// Tells the store about sites whose sign-in exception is on. Called when a profile's store is first made.
    static func applyAllowances(to store: WKWebsiteDataStore, in profile: UUID) {
        let sites = allowSites(in: profile).sorted()
        if !sites.isEmpty {
            enqueueEffect(profile) {
                for site in sites { await logSite(site, in: store) }
            }
        }
        refreshRules(for: profile)
    }

    private static func logSite(_ site: String, in store: WKWebsiteDataStore) async {
        guard let url = url(forSite: site) else { return }
        await waitForLog(url, in: store)
    }

    private static func waitForLog(_ url: URL, in store: WKWebsiteDataStore) async {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            logInteraction(url, store) { done.resume() }
        }
    }

    private static var effectTasks: [UUID: Task<Void, Never>] = [:]
    private static var effectGenerations: [UUID: Int] = [:]

    /// Queues an effect after the previous one for the profile, so a log, a clear and the logs after it stay in order.
    private static func enqueueEffect(_ profile: UUID, _ effect: @escaping @MainActor () async -> Void) {
        let generation = (effectGenerations[profile] ?? 0) + 1
        effectGenerations[profile] = generation
        let previous = effectTasks[profile]
        effectTasks[profile] = Task { @MainActor in
            await previous?.value
            await effect()
            if effectGenerations[profile] == generation { effectTasks[profile] = nil }
        }
    }

    /// Sibling hosts share one interaction record. Removing the last allowance on that domain
    /// retires its record without clearing or logging interactions on other domains.
    private static func revokeAllowances(for sites: Set<String>, in profile: UUID) {
        var domains = Set(sites.compactMap { SiteIdentity(host: $0)?.site })
        guard !domains.isEmpty else { return }
        domains.subtract(allowSites(in: profile).compactMap { SiteIdentity(host: $0)?.site })
        guard !domains.isEmpty, let store = storeForRevoke(profile) else { return }
        enqueueEffect(profile) { [domains] in
            await clearStatistics(store, domains)
            refreshRules(for: profile)
        }
    }

    /// Waits for queued interaction logging, strict-rule compilation and allow-exception revocation for the profile.
    static func waitUntilApplied(profile: UUID) async {
        while true {
            let effects = effectTasks[profile], rules = ruleTasks[profile]
            guard effects != nil || rules != nil else { return }
            await effects?.value
            await rules?.value
        }
    }

    /// Runs `action` once this profile's latest interaction log, rules and revocation are in place, or at once when
    /// none is pending. Site Controls reloads the page through this so choices apply to that load.
    static func whenApplied(profile: UUID, _ action: @escaping @MainActor () -> Void) {
        let effects = effectTasks[profile], rules = ruleTasks[profile]
        guard effects != nil || rules != nil else { action(); return }
        Task { @MainActor in
            await waitUntilApplied(profile: profile)
            action()
        }
    }

    // MARK: Strict rules and script

    /// SiteIdentity stores DNS names without their final dot. WebKit matches the full URL,
    /// where the dot can still precede a port or path. IPv6 keeps its bracketed spelling.
    static func topURL(for site: String) -> String? {
        if site.contains(":") { return PageImages.topURL(for: site) }
        guard !site.isEmpty, site.allSatisfy({ $0.isASCII && ($0.isLowercase || $0.isNumber || "._-".contains($0)) }) else { return nil }
        let escaped = site.replacingOccurrences(of: ".", with: "\\.")
        return #"^https?://([^/]*\.)?\#(escaped)\.?[:/]"#
    }

    /// JSON for the content blocker's cookie rules: third-party cookies are blocked under each strict site, with a
    /// more specific allow exception after it as `ignore-previous-rules`, and any stricter site beneath that exception
    /// after the exception so it still blocks. Separate rules are needed because WebKit rejects a trigger carrying both
    /// `if-top-url` and `unless-top-url`. Nil when no site is strict.
    static func rulesJSON(for choices: [String: Choice]) -> String? {
        var rules: [[String: Any]] = []
        let ordered = choices.keys.sorted { a, b in
            let depthA = a.split(separator: ".").count, depthB = b.split(separator: ".").count
            return depthA == depthB ? a < b : depthA < depthB
        }
        for site in ordered {
            guard let choice = choices[site], let top = topURL(for: site) else { continue }
            switch choice {
            case .blockThirdParty:
                rules.append([
                    "trigger": ["url-filter": ".*", "load-type": ["third-party"], "if-top-url": [top]],
                    "action": ["type": "block-cookies"],
                ])
            case .allowSignIn:
                guard choices.contains(where: { name, choice in
                    choice == .blockThirdParty && site.hasSuffix("." + name)
                }) else { continue }
                rules.append([
                    "trigger": ["url-filter": ".*", "load-type": ["third-party"], "if-top-url": [top]],
                    "action": ["type": "ignore-previous-rules"],
                ])
            }
        }
        guard !rules.isEmpty, let data = try? JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys]) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    /// The source of the page script that takes `document.cookie` away from third-party frames under a strict
    /// site. WebKit's content blocker blocks the HTTP side; this closes the script side. The top origin comes from
    /// `location.ancestorOrigins`, whose last entry is the top-level page. Nil without a strict site.
    static func scriptSource(for choices: [String: Choice]) -> String? {
        guard choices.values.contains(.blockThirdParty) else { return nil }
        let entries: [[String: String]] = choices.sorted { $0.key < $1.key }.compactMap { site, choice in
            guard let identity = SiteIdentity(host: site) else { return nil }
            return ["site": identity.host, "scope": identity.site, "choice": choice.scriptChoice]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: entries, options: [.sortedKeys]) else { return nil }
        let list = String(decoding: data, as: UTF8.self)
        return """
        \(scriptMarker)
        (() => {
          const policies = \(list);
          const host = name => name.toLowerCase().replace(/^\\[|\\]$|\\.$/g, '');
          const ancestors = location.ancestorOrigins;
          if (!ancestors || !ancestors.length) return;
          let topHost;
          try {
            const top = new URL(ancestors[ancestors.length - 1]);
            if (top.protocol !== 'http:' && top.protocol !== 'https:') return;
            topHost = host(top.hostname);
          } catch (e) { return; }
          if (!topHost) return;
          const covers = (host, site) => host === site || host.endsWith('.' + site);
          let active = null;
          for (const policy of policies) {
            if (!covers(topHost, policy.site)) continue;
            if (!active || policy.site.length > active.site.length) active = policy;
          }
          if (!active || active.choice !== 'block') return;
          const ownHost = host(location.hostname);
          if (covers(ownHost, active.scope)) return;
          \(PageGuard.nativeLook)
          const getter = function () { return ''; };
          const setter = function (value) {};
          Object.defineProperty(getter, 'name', { configurable: true, value: 'get cookie' });
          Object.defineProperty(setter, 'name', { configurable: true, value: 'set cookie' });
          let proto = typeof Document !== 'undefined' ? Document.prototype : document;
          let original = Object.getOwnPropertyDescriptor(proto, 'cookie');
          if (!original && typeof HTMLDocument !== 'undefined' && HTMLDocument.prototype) {
            const html = Object.getOwnPropertyDescriptor(HTMLDocument.prototype, 'cookie');
            if (html) { proto = HTMLDocument.prototype; original = html; }
          }
          if (!original) { proto = document; original = Object.getOwnPropertyDescriptor(proto, 'cookie'); }
          const noCookie = { configurable: original ? original.configurable : true, enumerable: original ? original.enumerable : true, get: getter, set: setter };
          if (original && original.get) looksNative(getter, original.get);
          if (original && original.set) looksNative(setter, original.set);
          try { Object.defineProperty(proto, 'cookie', noCookie); }
          catch (e) { try { Object.defineProperty(document, 'cookie', noCookie); } catch (e2) {} }
        })();
        """
    }

    static let scriptMarker = "/* zigzag-cross-site-cookies */"

    private static func scriptSource(for profile: UUID) -> String? {
        scriptSource(for: all(in: profile))
    }

    private struct Compiled {
        let choices: [String: Choice]
        let rules: String
        let list: WKContentRuleList
    }

    private static var compiled: [UUID: Compiled] = [:]
    private static var ruleTasks: [UUID: Task<Void, Never>] = [:]
    private static var wantedRules: [UUID: String] = [:]
    private static let installed = NSMapTable<WKUserContentController, WKContentRuleList>.weakToStrongObjects()

    private static func identifier(for rules: String, profile: UUID) -> String {
        "zigzag-site-cookies-\(profile.uuidString)-\(String(Data(rules.utf8).hashValueStable, radix: 36))"
    }

    /// Starts compiling or looking up the strict rule list for a profile, if its choices changed. Cached lists are
    /// reused on the next page.
    static func refreshRules(for profile: UUID) {
        let choices = all(in: profile)
        let rules = rulesJSON(for: choices)
        if rules != wantedRules[profile] {
            ruleTasks[profile]?.cancel()
            ruleTasks[profile] = nil
            wantedRules[profile] = rules
        }
        guard let rules else {
            if compiled[profile] != nil { compiled[profile] = nil; updateRules(for: profile) }
            return
        }
        guard compiled[profile]?.rules != rules, ruleTasks[profile] == nil, let store = ruleStore else { return }
        let id = identifier(for: rules, profile: profile)
        let task = Task { @MainActor in
            let list: WKContentRuleList?
            if let found = try? await store.contentRuleList(forIdentifier: id) {
                list = found
            } else {
                #if DEBUG
                if let compile = debugCompileRuleList {
                    list = await compile(store, id, rules)
                } else {
                    list = try? await store.compileContentRuleList(forIdentifier: id, encodedContentRuleList: rules)
                }
                #else
                list = try? await store.compileContentRuleList(forIdentifier: id, encodedContentRuleList: rules)
                #endif
            }
            guard !Task.isCancelled, wantedRules[profile] == rules else { return }
            ruleTasks[profile] = nil
            guard let list else {
                // Retain the working list and retry on the next navigation. Never log the rule text or hosts.
                Diagnostics.note("Cookie rule compilation failed")
                return
            }
            compiled[profile] = Compiled(choices: choices, rules: rules, list: list)
            updateRules(for: profile)
            let prefix = "zigzag-site-cookies-\(profile.uuidString)-"
            store.getAvailableContentRuleListIdentifiers { identifiers in
                MainActor.assumeIsolated {
                    guard wantedRules[profile] == rules else { return }
                    for old in identifiers ?? [] where old.hasPrefix(prefix) && old != id {
                        store.removeContentRuleList(forIdentifier: old) { _ in }
                    }
                }
            }
        }
        ruleTasks[profile] = task
    }

    /// Starts compiling rules for every profile with choices, at launch.
    static func prepare() {
        var ids = Set(Profiles.shared.all.map(\.id))
        ids.insert(Profile.defaultID)
        for id in ids.sorted(by: { $0.uuidString < $1.uuidString }) where !all(in: id).isEmpty {
            refreshRules(for: id)
        }
    }

    // MARK: Applying to pages

    /// Adds this profile's strict rules and cookie script to a new page's configuration. Called from
    /// `WebKitSetup.configure`.
    static func attach(to configuration: WKWebViewConfiguration, profile: UUID) {
        let controller = configuration.userContentController
        register(controller, profile: profile)
        refreshRules(for: profile)
    }

    // A popup may keep its opener's controller after the tab closes. Follow the controller itself
    // so shared scripts and rules change once, including in Minis and installed web apps.
    private static let profiles = NSMapTable<WKUserContentController, NSUUID>.weakToStrongObjects()

    private static func register(_ controller: WKUserContentController, profile: UUID) {
        profiles.setObject(profile as NSUUID, forKey: controller)
        attachScript(to: controller, source: scriptSource(for: profile))
        syncRules(on: controller, profile: profile)
    }

    private static func controllers(for profile: UUID) -> [WKUserContentController] {
        profiles.keyEnumerator().allObjects.compactMap { item in
            guard let controller = item as? WKUserContentController,
                  profiles.object(forKey: controller) == (profile as NSUUID) else { return nil }
            return controller
        }
    }

    private static func updateScripts(for profile: UUID) {
        let source = scriptSource(for: profile)
        for controller in controllers(for: profile) { attachScript(to: controller, source: source) }
    }

    private static func updateRules(for profile: UUID) {
        for controller in controllers(for: profile) { syncRules(on: controller, profile: profile) }
    }

    private static func attachScript(to controller: WKUserContentController, source: String?) {
        OwnScripts.remove(from: controller) { $0.source.hasPrefix(scriptMarker) }
        guard let source else { return }
        controller.addUserScript(WKUserScript(source: source, injectionTime: .atDocumentStart,
                                              forMainFrameOnly: false, in: .page))
    }

    private static func syncRules(on controller: WKUserContentController, profile: UUID) {
        // The last list that compiled stays installed while its replacement is being compiled, and if it fails.
        let want: WKContentRuleList? = compiled[profile]?.list
        let have = installed.object(forKey: controller)
        guard have !== want else { return }
        if let have { controller.remove(have) }
        if let want { controller.add(want); installed.setObject(want, forKey: controller) }
        else { installed.removeObject(forKey: controller) }
    }

    /// A failed replacement can still protect existing sites. Only stop a load if the working list
    /// and the saved choices disagree on whether this page needs third-party cookies blocked.
    static func rulesCover(_ topURL: URL?, profile: UUID) -> Bool {
        let current = compiled[profile]
        guard current?.rules != wantedRules[profile], let site = ContentBlocker.site(of: topURL) else { return true }
        let blocks = inherited(forSite: site, choices: current?.choices ?? [:]) == .blockThirdParty
        return blocks == (inherited(forSite: site, in: profile) == .blockThirdParty)
    }

    /// Readies an open page's strict rules before a navigation starts. Unlike the blocklist's bundled lists, they may
    /// still be compiling the first time a choice is used; the load waits so a strict site's first frame is blocked.
    static func prepareRules(in webView: WKWebView, profile: UUID) async {
        let controller = webView.configuration.userContentController
        if profiles.object(forKey: controller) == nil {
            register(controller, profile: profile)
        }
        refreshRules(for: profile)
        await waitUntilApplied(profile: profile)
    }

    static func allowsLoad(in webView: WKWebView, profile: UUID, url: URL?, mainFrame: Bool) async -> Bool {
        await prepareRules(in: webView, profile: profile)
        let controller = webView.configuration.userContentController
        if profiles.object(forKey: controller) == (profile as NSUUID),
           rulesCover(mainFrame ? url : webView.url, profile: profile) { return true }
        if mainFrame, let host = webView.window?.windowController as? PageOverlay {
            let text = String(localized: "Couldn’t apply your cookie settings. Try loading the page again.", comment: "A page load stopped because WebKit could not prepare its third-party cookie rules.")
            host.promptToast(text, symbol: "exclamationmark.shield", duration: 6, closes: true)
        }
        return false
    }

    /// Takes Zigzag's strict rules and cookie script out of a private page's controller. Private windows keep their
    /// own store and follow no profile's per-site choices.
    static func detach(from controller: WKUserContentController) {
        profiles.removeObject(forKey: controller)
        OwnScripts.remove(from: controller) { $0.source.hasPrefix(scriptMarker) }
        if let have = installed.object(forKey: controller) {
            controller.remove(have)
            installed.removeObject(forKey: controller)
        }
    }

    #if DEBUG
    /// For tests: whether `controller` has this policy's compiled strict rule installed.
    static func debugRuleInstalled(on controller: WKUserContentController) -> Bool {
        installed.object(forKey: controller) != nil
    }
    #endif
}
