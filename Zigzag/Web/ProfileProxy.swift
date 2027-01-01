import CFNetwork
import Foundation
import Network
import Security
import WebKit

/// A profile's own proxy, chosen in Settings › Network (#996): the Mac's settings, none, or one server.
nonisolated struct ProxySetting: Codable, Equatable, Sendable {
    enum Mode: String, Codable, CaseIterable, Sendable { case system, direct, manual }
    var mode: Mode = .system
    /// The server's kind, as `ProxyServer.Kind` names it: http, https or socks5.
    var kind: ProxyServer.Kind = .http
    var host = ""
    var port: Int?
    /// Addresses that go around the server, in Chrome's bypass rules (`ProxyRules.excludedDomains`).
    var bypass: [String] = []

    init(mode: Mode = .system, kind: ProxyServer.Kind = .http, host: String = "", port: Int? = nil, bypass: [String] = []) {
        self.mode = mode
        self.kind = kind
        self.host = host
        self.port = port
        self.bypass = bypass
    }

    /// One written by a later Zigzag that keeps more, or with a kind this one doesn't know, still reads.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        mode = (try? values.decodeIfPresent(Mode.self, forKey: .mode)) ?? .system
        kind = (try? values.decodeIfPresent(String.self, forKey: .kind)).flatMap { ProxyServer.Kind(rawValue: $0 ?? "") } ?? .http
        host = (try? values.decodeIfPresent(String.self, forKey: .host)) ?? ""
        port = try? values.decodeIfPresent(Int.self, forKey: .port)
        bypass = (try? values.decodeIfPresent([String].self, forKey: .bypass)) ?? []
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(mode, forKey: .mode)
        try values.encode(kind.rawValue, forKey: .kind)
        try values.encode(host, forKey: .host)
        try values.encodeIfPresent(port, forKey: .port)
        try values.encode(bypass, forKey: .bypass)
    }

    private enum CodingKeys: String, CodingKey { case mode, kind, host, port, bypass }

    /// The server it names, when its host and port are ones Zigzag can use.
    var server: ProxyServer? {
        guard let port, Self.isValidPort(port), let host = Self.validHost(host) else { return nil }
        return ProxyServer(kind: kind, host: host, port: port)
    }

    /// A host name or an IP address, with no scheme, path or port; an IPv6 address may come in brackets.
    static func validHost(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let bare = trimmed.hasPrefix("[") && trimmed.hasSuffix("]") ? String(trimmed.dropFirst().dropLast()) : trimmed
        guard !bare.isEmpty, bare.count <= 253 else { return nil }
        if IPv4Address(bare) != nil || IPv6Address(bare) != nil { return bare }
        let labels = bare.split(separator: ".", omittingEmptySubsequences: false)
        let allowed = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_")
        guard labels.allSatisfy({ label in
            !label.isEmpty && label.count <= 63 && !label.hasPrefix("-") && !label.hasSuffix("-")
                && label.unicodeScalars.allSatisfy(allowed.contains)
        }) else { return nil }
        return bare.lowercased()
    }

    static func isValidPort(_ port: Int) -> Bool { (1...65_535).contains(port) }

    /// Bypass rules as typed: separated by commas, spaces or lines.
    static func bypassRules(from text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace }).map(String.init)
    }
}

/// A profile's proxy setting, kept in this Mac's settings under the profile. Never synced or backed up: a proxy is
/// about this Mac's network, and its sign-in is in this Mac's Keychain only (`ProxySignIns`).
@MainActor
enum ProxySettings {
    static var defaults: UserDefaults = .standard
    /// Fires with the profile whose setting changed, or whose extension took or gave up the proxy.
    static let changed = Signal<UUID>()

    static func setting(for profile: UUID) -> ProxySetting {
        guard let data = defaults.data(forKey: ProfileKey.proxy.name(in: profile)),
              let setting = try? JSONDecoder().decode(ProxySetting.self, from: data) else { return ProxySetting() }
        return setting
    }

    /// Keeps it and puts it to use at once, in the profile's pages and its private windows'.
    static func set(_ setting: ProxySetting, for profile: UUID) {
        guard setting != self.setting(for: profile) else { return }
        if setting == ProxySetting() {
            defaults.removeObject(forKey: ProfileKey.proxy.name(in: profile))
        } else if let data = try? JSONEncoder().encode(setting) {
            defaults.set(data, forKey: ProfileKey.proxy.name(in: profile))
        }
        ProfileProxy.refresh(profile: profile)
    }

    /// The sign-in changed: the stores using the setting take it.
    static func signInChanged(for profile: UUID) {
        ProfileProxy.refresh(profile: profile)
    }

    static func secureDNS(for profile: UUID) -> SecureDNSSetting {
        guard let data = defaults.data(forKey: ProfileKey.secureDNS.name(in: profile)),
              let setting = try? JSONDecoder().decode(SecureDNSSetting.self, from: data) else { return SecureDNSSetting() }
        return setting
    }

    /// Keeps it and puts it to use at once, as `set` does.
    static func setSecureDNS(_ setting: SecureDNSSetting, for profile: UUID) {
        guard setting != secureDNS(for: profile) else { return }
        if setting == SecureDNSSetting() {
            defaults.removeObject(forKey: ProfileKey.secureDNS.name(in: profile))
        } else if let data = try? JSONEncoder().encode(setting) {
            defaults.set(data, forKey: ProfileKey.secureDNS.name(in: profile))
        }
        ProfileProxy.refresh(profile: profile)
    }
}

/// The name and password a profile's manual proxy signs in with, in the Keychain: only this Mac's, never synced,
/// and never in a backup. Debug copies on a test vault keep them apart from yours.
nonisolated enum ProxySignIns {
    struct SignIn: Codable, Equatable, Sendable {
        var username: String
        var password: String
    }

    private static var service: String {
        #if DEBUG
        if let label = PasswordStore.testVaultLabel { return "app.zigzag.proxy-sign-in \(label)" }
        #endif
        return "app.zigzag.proxy-sign-in"
    }

    #if DEBUG
    /// The memory test vault: held for this run, never the Keychain.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var memory: [UUID: SignIn] = [:]
    private static var inMemory: Bool { PasswordStore.testVaultLabel == "Zigzag Test memory" }
    #endif

    static func signIn(for profile: UUID) -> SignIn? {
        #if DEBUG
        if inMemory { return lock.withLock { memory[profile] } }
        #endif
        var query = query(profile)
        query[kSecReturnData] = true
        query[kSecMatchLimit] = kSecMatchLimitOne
        var found: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &found) == errSecSuccess, let data = found as? Data else { return nil }
        return try? JSONDecoder().decode(SignIn.self, from: data)
    }

    /// Keeps it, or removes it when there's no name. False when the Keychain refused.
    @discardableResult
    static func set(_ signIn: SignIn?, for profile: UUID) -> Bool {
        let signIn = signIn.flatMap { $0.username.isEmpty ? nil : $0 }
        #if DEBUG
        if inMemory { lock.withLock { memory[profile] = signIn }; return true }
        #endif
        guard let signIn, let data = try? JSONEncoder().encode(signIn) else {
            let status = SecItemDelete(query(profile) as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
        var status = SecItemUpdate(query(profile) as CFDictionary, [kSecValueData: data] as CFDictionary)
        if status == errSecItemNotFound {
            var item = query(profile)
            item[kSecValueData] = data
            // Only this Mac: a proxy's password never travels with iCloud Keychain or a backup.
            item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            item[kSecAttrSynchronizable] = false
            status = SecItemAdd(item as CFDictionary, nil)
        }
        return status == errSecSuccess
    }

    private static func query(_ profile: UUID) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword,
         kSecAttrService: service,
         kSecAttrAccount: profile.uuidString,
         kSecUseDataProtectionKeychain: true,
         kSecAttrAccessGroup: PasswordStore.accessGroup]
    }
}

/// What a store's pages go through: an extension's proxy while one is in control (`BridgeProxy`), as in Chrome,
/// else its profile's setting. Zigzag's own fetches for a page read the store's proxies, so they go the same way.
@MainActor
enum ProfileProxy {
    private final class Followed {
        let profile: UUID
        let isPrivate: Bool
        /// What the extension in control set, while one is: nil when none is.
        var fromExtension: [ProxyConfiguration]?
        var extensionKey = ""
        var extensionName: String?
        /// Whether an extension's `regular` proxy setting is inherited by private windows: the extension is allowed in
        /// private windows. A `regular_only` setting is not.
        var inheritsPrivate = false
        /// The resolver its pages look names up with, while Secure DNS is in use.
        var resolver: SecureDNSResolver?
        var applied: String?
        init(profile: UUID, isPrivate: Bool) {
            self.profile = profile
            self.isPrivate = isPrivate
        }
        /// Whether the extension's proxy applies to this store's pages.
        var extensionControls: Bool { fromExtension != nil && (!isPrivate || inheritsPrivate) }
        func copyExtension(from other: Followed) {
            fromExtension = other.fromExtension
            extensionKey = other.extensionKey
            extensionName = other.extensionName
            inheritsPrivate = other.inheritsPrivate
        }
    }

    private static let followed = NSMapTable<WKWebsiteDataStore, Followed>.weakToStrongObjects()

    private static var followedStores: [(store: WKWebsiteDataStore, entry: Followed)] {
        followed.keyEnumerator().allObjects.compactMap { $0 as? WKWebsiteDataStore }.compactMap { store in
            followed.object(forKey: store).map { (store, $0) }
        }
    }

    /// A profile's store, as it's made, or a private window's, for the profile of the space it shows. A private
    /// window gets the profile's extension proxy while the extension is allowed there and its scope is `regular`.
    static func follow(_ store: WKWebsiteDataStore, profile: UUID, isPrivate: Bool = false) {
        if let known = followed.object(forKey: store), known.profile == profile { return }
        let entry = Followed(profile: profile, isPrivate: isPrivate)
        if let old = followed.object(forKey: store) {
            entry.copyExtension(from: old)
            entry.applied = old.applied
        } else if isPrivate, let source = followedStores.first(where: { $0.entry.profile == profile && !$0.entry.isPrivate && $0.entry.fromExtension != nil })?.entry {
            entry.copyExtension(from: source)
        }
        followed.setObject(entry, forKey: store)
        apply(store, entry)
    }

    /// The private window stores following `profile`.
    static func privateStores(for profile: UUID) -> [WKWebsiteDataStore] {
        followedStores.filter { $0.entry.isPrivate && $0.entry.profile == profile }.map(\.store)
    }

    /// Whether an extension's proxy applies to `store`.
    static func extensionControls(_ store: WKWebsiteDataStore) -> Bool {
        followed.object(forKey: store)?.extensionControls ?? false
    }

    /// The profile's regular store, while it follows `profile`.
    static func normalStore(for profile: UUID) -> WKWebsiteDataStore? {
        followedStores.first { $0.entry.profile == profile && !$0.entry.isPrivate }?.store
    }

    /// A profile nothing has opened since launch has no store, and so no way of its own to fetch by: one with a proxy or
    /// Secure DNS set gets its store made first.
    static func ready(_ profile: UUID) {
        guard ProxySettings.setting(for: profile).mode != .system || ProxySettings.secureDNS(for: profile).mode != .off,
              let known = Profiles.shared.listed(profile), known.storeIfMade == nil else { return }
        _ = known.store
    }

    /// What the extension in control of a store's proxy set, or nil once none is. `key` is the same when they are.
    /// `inheritsPrivate`: the extension is allowed in private windows and its scope is `regular`, so they take it too.
    static func extensionSet(_ configurations: [ProxyConfiguration]?, key: String, by name: String?, in store: WKWebsiteDataStore,
                             profile: UUID, inheritsPrivate: Bool = false) {
        if followed.object(forKey: store) == nil {
            followed.setObject(Followed(profile: profile, isPrivate: false), forKey: store)
        }
        let extensionName = configurations == nil ? nil : name
        for (eachStore, entry) in followedStores where entry.profile == profile && (eachStore === store || entry.isPrivate) {
            entry.fromExtension = configurations
            entry.extensionKey = key
            entry.extensionName = extensionName
            entry.inheritsPrivate = inheritsPrivate
            apply(eachStore, entry)
        }
        ProxySettings.changed.send(profile)
    }

    /// The profile's setting changed: every store following it takes it.
    static func refresh(profile: UUID) {
        for store in followed.keyEnumerator().allObjects.compactMap({ $0 as? WKWebsiteDataStore }) {
            guard let entry = followed.object(forKey: store), entry.profile == profile else { continue }
            apply(store, entry)
        }
        ProxySettings.changed.send(profile)
    }

    private static func apply(_ store: WKWebsiteDataStore, _ entry: Followed) {
        let setting = ProxySettings.setting(for: entry.profile)
        let resolver = secureDNSResolver(for: entry.profile, setting: setting)
        let signIn = setting.mode == .manual && setting.server != nil ? ProxySignIns.signIn(for: entry.profile) : nil
        let made = configurations(for: setting, signIn: signIn, secureDNS: resolver)
        let own = made.configurations.isEmpty ? nil : SecureDNSRoutes.Route(key: made.key, proxies: made.configurations, secureDNS: resolver != nil)
        let extensionRoute = entry.fromExtension.map { SecureDNSRoutes.Route(key: "extension \(entry.extensionKey)", proxies: $0, secureDNS: false) }
        // A private window takes the extension's route while it is allowed there and the scope is `regular`; otherwise
        // both kinds of window take the profile's own route.
        let route: SecureDNSRoutes.Route?
        if entry.extensionControls, let extensionRoute {
            route = extensionRoute
            entry.resolver = nil
        } else {
            route = own
            entry.resolver = resolver
        }
        let privateRoute: SecureDNSRoutes.Route?
        if entry.isPrivate {
            privateRoute = route
        } else if entry.inheritsPrivate {
            privateRoute = extensionRoute ?? own
        } else {
            privateRoute = own
        }
        SecureDNSRoutes.set(for: entry.profile, isPrivate: entry.isPrivate, privateRoute: privateRoute, normal: route)
        // Changing WebKit's proxies can break loads under way: the same again changes nothing.
        let key = "\(route?.key ?? made.key) private:\(entry.inheritsPrivate)"
        guard key != entry.applied else { return }
        entry.applied = key
        store.proxyConfigurations = route?.proxies ?? []
    }

    /// WebKit's proxies for a setting, and a key that's the same when they are.
    /// `secureDNS`: the resolver pages look names up with, when Secure DNS is in use (`secureDNSResolver`).
    static func configurations(for setting: ProxySetting, signIn: ProxySignIns.SignIn?,
                               secureDNS: SecureDNSResolver? = nil) -> (configurations: [ProxyConfiguration], key: String) {
        switch setting.mode {
        case .system where secureDNS == nil:
            return ([], "system")
        case .system, .direct:
            return tunneled(directTunnel(secureDNS), resolver: secureDNS)
        case .manual where setting.server == nil && secureDNS != nil:
            return tunneled(directTunnel(secureDNS), resolver: secureDNS)
        case .manual:
            // A manual setting with no server it can use yet leaves pages on the Mac's settings.
            guard let server = setting.server else { return ([], "system") }
            var configuration = BridgeProxy.configuration(for: server)
            let excluded = ProxyRules.excludedDomains(setting.bypass)
            configuration.excludedDomains = excluded
            // A proxy that's down fails the page, rather than leave by your own address.
            configuration.allowFailover = false
            if let signIn { configuration.applyCredential(username: signIn.username, password: signIn.password) }
            return ([configuration], "\(server) \(excluded) \(signIn.map { "\($0.username) \($0.password)" } ?? "")")
        }
    }

    /// Pages through Zigzag's direct tunnel, looking names up with `resolver` when there's one.
    static func tunneled(_ tunnel: ProxyTunnel?, resolver: SecureDNSResolver?) -> (configurations: [ProxyConfiguration], key: String) {
        // An empty list would send Direct pages through the Mac's proxy and Secure DNS lookups to the Mac's resolver.
        guard let tunnel else { return ([closed], resolver == nil ? "direct unavailable" : "secure dns unavailable") }
        return ([configuration(through: tunnel, username: tunnel.username)], resolver.map { "secure dns \($0.url) \(tunnel.port)" } ?? "direct \(tunnel.port)")
    }

    private static func configuration(through tunnel: ProxyTunnel, username: String) -> ProxyConfiguration {
        var configuration = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(tunnel.port)) ?? .any))
        configuration.excludedDomains = ProxyRules.implicitlyExcluded
        configuration.allowFailover = false
        configuration.applyCredential(username: username, password: tunnel.password)
        return configuration
    }

    /// A proxy that's never there, so nothing leaves.
    private static var closed: ProxyConfiguration {
        var closed = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: .any))
        closed.allowFailover = false
        return closed
    }

    /// The way Zigzag fetches what a page in a store names: as its pages go, but with Secure DNS the tunnel opens only
    /// public addresses for it. `page`: the page it's for, when its own site's icons may be on this network with it.
    static func pageFetchRoute(in store: WKWebsiteDataStore, for page: URL? = nil) -> PageFetchRoute {
        guard let resolver = followed.object(forKey: store)?.resolver else { return PageFetchRoute(proxies: store.proxyConfigurations) }
        return pageFetchRoute(through: resolver, for: page)
    }

    /// The same with only the profile to go by: the way the profile's own fetches go (`SecureDNSRoutes.fetchRoute`).
    static func pageFetchRoute(profile: UUID, for page: URL? = nil) -> PageFetchRoute {
        guard let route = SecureDNSRoutes.fetchRoute(for: profile) else { return PageFetchRoute() }
        guard route.secureDNS, let resolver = ProxySettings.secureDNS(for: profile).resolver else {
            return PageFetchRoute(proxies: route.proxies)
        }
        return pageFetchRoute(through: resolver, for: page)
    }

    private static func pageFetchRoute(through resolver: SecureDNSResolver, for page: URL?) -> PageFetchRoute {
        guard let tunnel = tunnels[resolver.url.absoluteString] else { return PageFetchRoute(proxies: [closed], secureDNS: true) }
        // A page on this Mac or its network, by its address as written, may have its icons anywhere (`FaviconStore.mayFetch`).
        let username = page.map(IconAddress.isLocal) == true ? tunnel.username : ProxyTunnel.publicUsername(for: page?.host(percentEncoded: false))
        return PageFetchRoute(proxies: [configuration(through: tunnel, username: username)], secureDNS: true)
    }

    /// No proxy, whatever the Mac's settings. WebKit sends an address its own proxy doesn't take by the Mac's
    /// settings, so Direct is Zigzag's proxy on loopback, shared by every store that's on Direct: it connects each
    /// address itself, with the Mac's proxies left aside.
    /// Secure DNS has one per resolver, keyed by its address; plain Direct's key is "".
    private static var tunnels: [String: ProxyTunnel] = [:]

    private static func directTunnel(_ resolver: SecureDNSResolver? = nil) -> ProxyTunnel? {
        let key = resolver?.url.absoluteString ?? ""
        if let tunnel = tunnels[key] { return tunnel }
        let stopped = ProxyBox<ObjectIdentifier>()
        let made = try? ProxyTunnel(source: PacSource(data: "function FindProxyForURL(url, host) { return 'DIRECT'; }", url: nil, mandatory: false),
                                    onStopped: { Task { @MainActor in if let id = stopped.value { restartDirect(id) } } },
                                    ignoringSystemProxies: true, resolver: resolver)
        if let made { _ = stopped.set(ObjectIdentifier(made)) }
        tunnels[key] = made
        return made
    }

    /// A direct tunnel stopped on its own: a new one takes its place in every store using it.
    private static func restartDirect(_ stopped: ObjectIdentifier) {
        guard let key = tunnels.first(where: { ObjectIdentifier($0.value) == stopped })?.key else { return }
        tunnels[key] = nil
        for store in followed.keyEnumerator().allObjects.compactMap({ $0 as? WKWebsiteDataStore }) {
            guard let entry = followed.object(forKey: store) else { continue }
            apply(store, entry)
        }
    }

    #if DEBUG
    /// Tests: the direct tunnel's port, once it runs.
    static var debugDirectPort: Int? { tunnels[""]?.port }
    /// Tests: the resolver of the tunnel on a port.
    static func debugResolver(port: Int) -> SecureDNSResolver? { tunnels.values.first { $0.port == port }?.resolver }
    #endif

    // MARK: Secure DNS

    /// The Mac's proxy settings; tests set their own.
    static var systemProxySettings: () -> [String: Any] = { CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] ?? [:] }

    /// Whether the Mac's settings send pages through a proxy, which then looks names up itself.
    static var macHasProxy: Bool {
        let settings = systemProxySettings()
        return ProxyCheck.anyProxy(in: settings, scheme: "https") || ProxyCheck.anyProxy(in: settings, scheme: "http")
    }

    /// The resolver a profile's pages look names up with: nil when Secure DNS is off, or a proxy looks them up.
    static func secureDNSResolver(for profile: UUID, setting: ProxySetting) -> SecureDNSResolver? {
        guard let resolver = ProxySettings.secureDNS(for: profile).resolver else { return nil }
        switch setting.mode {
        case .direct: return resolver
        case .manual where setting.server != nil: return nil
        case .system, .manual: return macHasProxy ? nil : resolver
        }
    }

    /// Where Secure DNS stands in a profile, for Settings and the report.
    enum SecureDNSState: Equatable {
        case off
        /// Custom, with no address yet.
        case noAddress
        case inUse
        case macProxy
        case manualProxy
        case extensionProxy(String)
    }

    static func secureDNSState(of profile: UUID) -> SecureDNSState {
        let dns = ProxySettings.secureDNS(for: profile)
        guard dns.mode != .off else { return .off }
        guard dns.resolver != nil else { return .noAddress }
        if let name = controllingExtension(of: profile) { return .extensionProxy(name) }
        let setting = ProxySettings.setting(for: profile)
        if setting.mode == .manual, setting.server != nil { return .manualProxy }
        return secureDNSResolver(for: profile, setting: setting) == nil ? .macProxy : .inUse
    }

    /// The Mac's proxy settings changed: profiles on System with Secure DNS on check whether it still applies.
    static func macSettingsChanged() {
        let profiles = Set(followed.objectEnumerator()?.allObjects.compactMap { ($0 as? Followed)?.profile } ?? [])
        for profile in profiles where ProxySettings.secureDNS(for: profile).mode != .off { refresh(profile: profile) }
    }

    /// Every profile's Secure DNS for Help › Report a Problem, never a custom address or a profile's name.
    static func secureDNSReport(profiles: [UUID]) -> String {
        func line(_ id: UUID) -> String {
            let mode = ProxySettings.secureDNS(for: id).mode.rawValue
            return switch secureDNSState(of: id) {
            case .off: "off"
            case .noAddress: "custom, no address yet (off)"
            case .inUse: mode
            case .macProxy: "\(mode), not in use: the Mac's proxy"
            case .manualProxy: "\(mode), not in use: the manual proxy"
            case .extensionProxy: "\(mode), not in use: an extension's proxy"
            }
        }
        let others = profiles.filter { $0 != Profile.defaultID }.filter { ProxySettings.secureDNS(for: $0).mode != .off }
        return ([line(Profile.defaultID)] + others.map { "another profile \(line($0))" }).joined(separator: "; ")
    }

    /// The profile a store follows, a private window's too.
    static func profile(of store: WKWebsiteDataStore) -> UUID? { followed.object(forKey: store)?.profile }

    /// Whether an extension's proxy is in control of the profile's pages, and its name.
    static func controllingExtension(of profile: UUID) -> String? {
        for store in followed.keyEnumerator().allObjects.compactMap({ $0 as? WKWebsiteDataStore }) {
            guard let entry = followed.object(forKey: store), entry.profile == profile, !entry.isPrivate, entry.fromExtension != nil else { continue }
            return entry.extensionName ?? ""
        }
        return nil
    }

    /// What applies to a store's pages from its profile's setting: nil while an extension is in control, or for a
    /// store that follows none.
    static func ownSetting(of store: WKWebsiteDataStore) -> ProxySetting? {
        guard let entry = followed.object(forKey: store), !entry.extensionControls else { return nil }
        return ProxySettings.setting(for: entry.profile)
    }

    /// The Secure DNS server a page at `url` looks its name up with, by its name, when it couldn't be reached last time.
    static func unreachableSecureDNS(for url: URL, in store: WKWebsiteDataStore) -> String? {
        guard let entry = followed.object(forKey: store), !entry.extensionControls,
              let host = url.host(percentEncoded: false), ProxyTunnel.usesSecureDNS(host),
              let resolver = secureDNSResolver(for: entry.profile, setting: ProxySettings.setting(for: entry.profile)),
              tunnels[resolver.url.absoluteString]?.resolverDown == true else { return nil }
        return ProxySettings.secureDNS(for: entry.profile).serverName
    }

    /// The manual proxy a page at `url` goes through, for its error page; nil when it goes around it or there's none.
    static func route(for url: URL, in store: WKWebsiteDataStore) -> ProxyCheck.Route? {
        guard let setting = ownSetting(of: store), setting.mode == .manual, let server = setting.server,
              let host = url.host(), !ProxyRules.excludes(ProxyRules.excludedDomains(setting.bypass), host: host) else { return nil }
        return .manual(server: ProxyCheck.address(server.host, port: server.port))
    }

    /// Every profile's setting in a line, for Help › Report a Problem: the first profile's, then any other's that
    /// isn't System, never their names.
    static func report(profiles: [UUID]) -> String {
        func line(_ id: UUID) -> String {
            let setting = ProxySettings.setting(for: id)
            let summary = summary(of: setting, hasSignIn: setting.mode == .manual && ProxySignIns.signIn(for: id) != nil)
            return controllingExtension(of: id) == nil ? summary : summary + " (an extension's proxy in control)"
        }
        let others = profiles.filter { $0 != Profile.defaultID }.filter { ProxySettings.setting(for: $0).mode != .system }
        return ([line(Profile.defaultID)] + others.map { "another profile \(line($0))" }).joined(separator: "; ")
    }

    /// A profile's setting in a line, for Help › Report a Problem. A server elsewhere is only "elsewhere".
    static func summary(of setting: ProxySetting, hasSignIn: Bool) -> String {
        switch setting.mode {
        case .system: return "system"
        case .direct: return "direct"
        case .manual:
            guard let server = setting.server else { return "manual, no server yet (system in use)" }
            let place = ProxyCheck.isOnThisMac(server.host) ? ProxyCheck.address(server.host, port: server.port) : "elsewhere"
            return "manual \(server.kind.rawValue) \(place), \(setting.bypass.count) bypass rules" + (hasSignIn ? ", with sign-in" : "")
        }
    }
}
