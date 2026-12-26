import Foundation
import Network
import WebKit

/// A profile's Secure DNS in Settings › Network (#996): off, a known DNS over HTTPS resolver, or one you enter.
nonisolated struct SecureDNSSetting: Codable, Equatable, Sendable {
    enum Mode: String, Codable, CaseIterable, Sendable { case off, cloudflare, google, quad9, custom }
    var mode: Mode = .off
    /// Custom's address, kept only once it's one Zigzag can use.
    var custom = ""

    init(mode: Mode = .off, custom: String = "") {
        self.mode = mode
        self.custom = custom
    }

    /// One written by a later Zigzag that keeps more, or with a mode this one doesn't know, still reads.
    init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        mode = (try? values.decodeIfPresent(String.self, forKey: .mode)).flatMap { Mode(rawValue: $0 ?? "") } ?? .off
        custom = (try? values.decodeIfPresent(String.self, forKey: .custom)) ?? ""
    }

    func encode(to encoder: any Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(mode.rawValue, forKey: .mode)
        try values.encode(custom, forKey: .custom)
    }

    private enum CodingKeys: String, CodingKey { case mode, custom }

    /// The resolver it names: nil while it's off, or Custom has no address yet.
    var resolver: SecureDNSResolver? {
        switch mode {
        case .off: nil
        case .cloudflare: .cloudflare
        case .google: .google
        case .quad9: .quad9
        // An address as the host is also where it's reached.
        case .custom: Self.validURL(custom).map { url in
            let host = url.host(percentEncoded: false) ?? ""
            return SecureDNSResolver(url: url, addresses: IPv4Address(host) != nil || IPv6Address(host) != nil ? [host] : [])
        }
        }
    }

    /// The server as pages name it: Custom's host only, never its whole address.
    var serverName: String {
        switch mode {
        case .off: ""
        case .cloudflare: "Cloudflare"
        case .google: "Google"
        case .quad9: "Quad9"
        case .custom: Self.validURL(custom)?.host(percentEncoded: false) ?? ""
        }
    }

    /// An https address with a host Zigzag can use, and no sign-in or fragment.
    static func validURL(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: trimmed), parts.scheme?.lowercased() == "https",
              let host = parts.host, ProxySetting.validHost(host) != nil,
              parts.user == nil, parts.password == nil, parts.fragment == nil,
              parts.port.map(ProxySetting.isValidPort) ?? true, let url = parts.url else { return nil }
        return url
    }
}

/// A DNS over HTTPS resolver, and the addresses it's known at, so reaching it needs no plain lookup.
nonisolated struct SecureDNSResolver: Equatable, Hashable, Sendable {
    var url: URL
    var addresses: [String]

    static let cloudflare = SecureDNSResolver(url: URL(string: "https://cloudflare-dns.com/dns-query")!,
                                              addresses: ["1.1.1.1", "1.0.0.1", "2606:4700:4700::1111", "2606:4700:4700::1001"])
    static let google = SecureDNSResolver(url: URL(string: "https://dns.google/dns-query")!,
                                          addresses: ["8.8.8.8", "8.8.4.4", "2001:4860:4860::8888", "2001:4860:4860::8844"])
    static let quad9 = SecureDNSResolver(url: URL(string: "https://dns.quad9.net/dns-query")!,
                                         addresses: ["9.9.9.9", "149.112.112.112", "2620:fe::fe", "2620:fe::9"])

    /// Network.framework's form of it.
    var configuration: NWParameters.PrivacyContext.ResolverConfiguration {
        let port = NWEndpoint.Port(rawValue: UInt16(url.port ?? 443)) ?? .https
        let endpoints: [NWEndpoint] = addresses.compactMap { address in
            if let v4 = IPv4Address(address) { return .hostPort(host: .ipv4(v4), port: port) }
            if let v6 = IPv6Address(address) { return .hostPort(host: .ipv6(v6), port: port) }
            return nil
        }
        return .https(url, serverAddresses: endpoints)
    }

    /// Lookups only through this resolver, never plain; the Mac's own encrypted DNS takes its place if set.
    func privacyContext() -> NWParameters.PrivacyContext {
        let context = NWParameters.PrivacyContext(description: "Zigzag Secure DNS")
        context.requireEncryptedNameResolution(true, fallbackResolver: configuration)
        return context
    }
}

/// Profile routes for fetches made without a page, readable from any thread.
nonisolated enum SecureDNSRoutes {
    struct Route {
        let key: String
        let proxies: [ProxyConfiguration]
        let secureDNS: Bool
    }
    private static let lock = NSLock()
    nonisolated(unsafe) private static var normalRoutes: [UUID: Route] = [:]
    nonisolated(unsafe) private static var privateRoutes: [UUID: Route] = [:]
    nonisolated(unsafe) private static var sessions: [String: URLSession] = [:]

    static func set(for profile: UUID, isPrivate: Bool, own: Route?, normal: Route?) {
        let gone: [URLSession] = lock.withLock {
            privateRoutes[profile] = own
            guard !isPrivate, normalRoutes[profile]?.key != normal?.key else { return [] }
            normalRoutes[profile] = normal
            let keys = Set(normalRoutes.values.map(\.key))
            let stale = sessions.filter { !keys.contains($0.key) }
            for key in stale.keys { sessions[key] = nil }
            return Array(stale.values)
        }
        gone.forEach { $0.finishTasksAndInvalidate() }
    }

    /// The profile's Secure DNS route, nil when name resolution is left to the Mac or a proxy.
    static func proxies(for profile: UUID?) -> [ProxyConfiguration]? {
        guard let route = fetchRoute(for: profile), route.secureDNS else { return nil }
        return route.proxies
    }

    static func fetchRoute(for profile: UUID?, isPrivate: Bool = false) -> Route? {
        guard let profile else { return nil }
        return lock.withLock { isPrivate ? privateRoutes[profile] : normalRoutes[profile] }
    }

    static func cookielessSession(for profile: UUID?) -> URLSession {
        guard let profile else { return .cookieless }
        return lock.withLock {
            guard let route = normalRoutes[profile] else { return .cookieless }
            if let made = sessions[route.key] { return made }
            let configuration = URLSessionConfiguration.cookieless
            configuration.proxyConfigurations = route.proxies
            let made = URLSession(configuration: configuration)
            sessions[route.key] = made
            return made
        }
    }
}

/// The way Zigzag fetches what a page names: its icons, a style sheet for Dark Pages, a notification's picture. Made by
/// `ProfileProxy.pageFetchRoute`.
nonisolated struct PageFetchRoute: Sendable {
    /// Empty: by the Mac's settings.
    var proxies: [ProxyConfiguration] = []
    /// Through Secure DNS's tunnel, which looks up each name and opens only public addresses: no name is looked up here.
    var secureDNS = false
}

nonisolated extension URLSessionConfiguration {
    /// Uses the profile's route when the caller hasn't set one.
    func followsSecureDNS(of profile: UUID?) {
        guard proxyConfigurations.isEmpty, let route = SecureDNSRoutes.fetchRoute(for: profile) else { return }
        proxyConfigurations = route.proxies
    }
}

@MainActor extension URLSessionConfiguration {
    /// Goes the way the page's store goes (an extension's proxy, Manual, Direct or Secure DNS). A private window's with
    /// no proxy goes by the Mac's settings, as its page did, never through its profile's extension.
    func followsProxies(of store: WKWebsiteDataStore) {
        if proxyConfigurations.isEmpty { proxyConfigurations = store.proxyConfigurations }
    }
}
