import Foundation

/// One address's site, worked out once in one place: the host in normalized DNS spelling (lowercase, "xn--" for
/// international labels, no trailing dot or IPv6 brackets), its registrable domain by the Public Suffix List, its
/// origin, the host Zigzag shows (without "www.") and the key its icon is kept under. A page address has one site
/// whatever feature asks; a per-site store or cache takes the property it needs from here.
nonisolated struct SiteIdentity: Equatable, Sendable {
    /// The host in normalized DNS spelling: lowercase, no trailing dot, IPv6 without brackets.
    let host: String
    /// The address's scheme, lowercased. Nil for an identity made from a bare host.
    let scheme: String?
    /// The address's port, when it names one.
    let port: Int?
    /// The host's registrable domain by the Public Suffix List; nil for an IP address, a bare public suffix, a
    /// single label, or a host without a list.
    let registrableDomain: String?

    /// The site itself: the registrable domain, or the display host where there is none (an IP address, localhost,
    /// a bare suffix).
    var site: String { registrableDomain ?? displayHost }

    /// The host as Zigzag shows and compares it, without a leading "www.".
    var displayHost: String { Self.withoutWWW(host) }

    /// The origin, scheme://host[:port], with the port only when it isn't the scheme's own and IPv6 in brackets.
    var origin: String? {
        guard let scheme else { return nil }
        let authority = host.contains(":") ? "[\(host)]" : host
        if let port, port > 0, port != Self.defaultPort(for: scheme) { return "\(scheme)://\(authority):\(port)" }
        return "\(scheme)://\(authority)"
    }

    /// The key a site's icons are kept under: the display host, a non-default port kept apart (one address can host
    /// two services) and Google's separate apps kept apart under their own paths.
    let iconKey: String

    /// The identity of a page's address, or nil when it has no host (file:, data:, about:).
    init?(url: URL?) {
        guard let url else { return nil }
        self.init(scheme: url.scheme, host: url.host(percentEncoded: false), port: url.port,
                  firstPathComponent: url.pathComponents.dropFirst().first?.lowercased())
    }

    /// The identity of a bare host, as a stored site list or a WebKit data record names it.
    init?(host: String) {
        self.init(scheme: nil, host: host, port: nil, firstPathComponent: nil)
    }

    /// The identity of a host and origin's parts, as a WebKit security origin gives them.
    init?(scheme: String, host: String, port: Int? = nil) {
        guard !scheme.isEmpty else { return nil }
        self.init(scheme: scheme, host: host, port: port, firstPathComponent: nil)
    }

    private init?(scheme: String?, host: String?, port: Int?, firstPathComponent: String?) {
        guard let host, let normalized = Self.normalizedHost(host) else { return nil }
        let scheme = scheme.flatMap { $0.isEmpty ? nil : $0.lowercased() }
        self.host = normalized
        self.scheme = scheme
        self.port = port
        self.registrableDomain = PublicSuffix.registrableDomain(normalized)
        self.iconKey = Self.makeIconKey(host: normalized, scheme: scheme, port: port, firstPathComponent: firstPathComponent)
    }

    private static func normalizedHost(_ raw: String) -> String? {
        var host = raw.lowercased()
        while host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
        guard !host.isEmpty, !host.hasPrefix("."), !host.contains(where: \.isWhitespace),
              !host.contains("|"), !host.contains("/"), !host.contains("["), !host.contains("]") else { return nil }
        return host
    }

    private static func withoutWWW(_ host: String) -> String {
        host.hasPrefix("www.") && host.count > 4 ? String(host.dropFirst(4)) : host
    }

    private static func makeIconKey(host: String, scheme: String?, port: Int?, firstPathComponent: String?) -> String {
        var key = withoutWWW(host)
        if let port, port > 0, port != defaultPort(for: scheme) { key += ":\(port)" }
        // Google runs separate apps under one host, each with its own icon: Maps mustn't become Search's icon.
        if let app = firstPathComponent, (key == "google.com" || key.hasPrefix("google.com:")), googleApps.contains(app) {
            return key + "/" + app
        }
        return key
    }

    private static func defaultPort(for scheme: String?) -> Int? {
        switch scheme {
        case "http": return 80
        case "https": return 443
        default: return nil
        }
    }

    private static let googleApps: Set<String> = ["maps", "travel", "flights", "finance", "shopping", "books", "earth"]
}
