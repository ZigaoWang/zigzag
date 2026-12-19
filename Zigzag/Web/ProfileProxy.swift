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
        var applied: String?
        init(profile: UUID, isPrivate: Bool) {
            self.profile = profile
            self.isPrivate = isPrivate
        }
    }

    private static let followed = NSMapTable<WKWebsiteDataStore, Followed>.weakToStrongObjects()

    /// A profile's store, as it's made, or a private window's, for the profile of the space it shows. Extensions
    /// never reach a private window's.
    static func follow(_ store: WKWebsiteDataStore, profile: UUID, isPrivate: Bool = false) {
        if let known = followed.object(forKey: store), known.profile == profile { return }
        let entry = Followed(profile: profile, isPrivate: isPrivate)
        if let old = followed.object(forKey: store) {
            entry.fromExtension = old.fromExtension
            entry.extensionKey = old.extensionKey
            entry.extensionName = old.extensionName
            entry.applied = old.applied
        }
        followed.setObject(entry, forKey: store)
        apply(store, entry)
    }

    /// What the extension in control of a store's proxy set, or nil once none is. `key` is the same when they are.
    static func extensionSet(_ configurations: [ProxyConfiguration]?, key: String, by name: String?, in store: WKWebsiteDataStore, profile: UUID) {
        let entry = followed.object(forKey: store) ?? {
            let made = Followed(profile: profile, isPrivate: false)
            followed.setObject(made, forKey: store)
            return made
        }()
        entry.fromExtension = configurations
        entry.extensionKey = key
        entry.extensionName = configurations == nil ? nil : name
        apply(store, entry)
        ProxySettings.changed.send(entry.profile)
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
        let made: (configurations: [ProxyConfiguration], key: String)
        if let fromExtension = entry.fromExtension, !entry.isPrivate {
            made = (fromExtension, "extension \(entry.extensionKey)")
        } else {
            // The Keychain is read only for a server that may want a sign-in.
            let setting = ProxySettings.setting(for: entry.profile)
            made = configurations(for: setting, signIn: setting.mode == .manual ? ProxySignIns.signIn(for: entry.profile) : nil)
        }
        // Changing WebKit's proxies can break loads under way: the same again changes nothing.
        guard made.key != entry.applied else { return }
        entry.applied = made.key
        store.proxyConfigurations = made.configurations
    }

    /// WebKit's proxies for a setting, and a key that's the same when they are.
    static func configurations(for setting: ProxySetting, signIn: ProxySignIns.SignIn?) -> (configurations: [ProxyConfiguration], key: String) {
        switch setting.mode {
        case .system:
            return ([], "system")
        case .direct:
            guard let tunnel = directTunnel() else { return ([], "system") }
            var configuration = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(tunnel.port)) ?? .any))
            configuration.excludedDomains = ProxyRules.implicitlyExcluded
            configuration.allowFailover = false
            configuration.applyCredential(username: tunnel.username, password: tunnel.password)
            return ([configuration], "direct \(tunnel.port)")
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

    /// No proxy, whatever the Mac's settings. WebKit sends an address its own proxy doesn't take by the Mac's
    /// settings, so Direct is Zigzag's proxy on loopback, shared by every store that's on Direct: it connects each
    /// address itself, with the Mac's proxies left aside. Nil when it can't start; pages then use the Mac's settings.
    private static var tunnel: ProxyTunnel?

    private static func directTunnel() -> ProxyTunnel? {
        if let tunnel { return tunnel }
        let stopped = ProxyBox<ObjectIdentifier>()
        let made = try? ProxyTunnel(source: PacSource(data: "function FindProxyForURL(url, host) { return 'DIRECT'; }", url: nil, mandatory: false),
                                    onStopped: { Task { @MainActor in if let id = stopped.value { restartDirect(id) } } },
                                    ignoringSystemProxies: true)
        if let made { _ = stopped.set(ObjectIdentifier(made)) }
        tunnel = made
        return made
    }

    /// The direct tunnel stopped on its own: a new one takes its place in every store on Direct.
    private static func restartDirect(_ stopped: ObjectIdentifier) {
        guard let tunnel, ObjectIdentifier(tunnel) == stopped else { return }
        self.tunnel = nil
        for store in followed.keyEnumerator().allObjects.compactMap({ $0 as? WKWebsiteDataStore }) {
            guard let entry = followed.object(forKey: store) else { continue }
            apply(store, entry)
        }
    }

    #if DEBUG
    /// Tests: the direct tunnel's port, once it runs.
    static var debugDirectPort: Int? { tunnel?.port }
    #endif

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
        guard let entry = followed.object(forKey: store), entry.isPrivate || entry.fromExtension == nil else { return nil }
        return ProxySettings.setting(for: entry.profile)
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
