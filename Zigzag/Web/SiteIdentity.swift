import Foundation

/// One address's site, worked out once in one place: the host in normalized DNS spelling (lowercase, "xn--" for
/// international labels, no trailing dot or IPv6 brackets), its registrable domain by the Public Suffix List, its
/// origin, the host Zigzag shows (without "www.") and the key its icon is kept under. A page address has one site
/// whatever feature asks; a per-site store or cache takes the property it needs from here.
nonisolated struct SiteIdentity: Equatable, Sendable {
    /// The host in normalized DNS spelling: lowercase, no trailing dot, IPv6 without brackets.
    let host: String
    /// The host as the address spells it, lowercase and IPv6 without brackets, a trailing dot kept: stored keys use it.
    let exactHost: String
    /// The address's scheme, lowercased. Nil for an identity made from a bare host.
    let scheme: String?
    /// The address's port, when it names one.
    let port: Int?
    /// The address, read for the icon key only when it's asked for; nil for a bare host.
    private let url: URL?

    /// The host's registrable domain by the Public Suffix List; nil for an IP address, a bare public suffix, a
    /// single label, or a host without a list.
    var registrableDomain: String? { PublicSuffix.registrableDomain(host) }

    /// The site itself: the registrable domain, or the host where there is none (an IP address, localhost, a bare
    /// suffix).
    var site: String { registrableDomain ?? host }

    /// The host as Zigzag shows and compares it, without a leading "www.".
    var displayHost: String { Self.withoutWWW(host) }

    /// The origin, scheme://host[:port], with the port only when it isn't the scheme's own and IPv6 in brackets.
    var origin: String? {
        guard let scheme else { return nil }
        let authority = exactHost.contains(":") ? "[\(exactHost)]" : exactHost
        if let port, port > 0, port != Self.defaultPort(for: scheme) { return "\(scheme)://\(authority):\(port)" }
        return "\(scheme)://\(authority)"
    }

    /// The key a site's icons are kept under: the host without "www.", a non-default port kept apart (one address can
    /// host two services) and Google's separate apps kept apart under their own paths.
    var iconKey: String {
        var key = exactHost.hasPrefix("www.") ? String(exactHost.dropFirst(4)) : exactHost
        if let port, port > 0, port != Self.defaultPort(for: scheme) { key += ":\(port)" }
        // Google runs separate apps under one host, each with its own icon: Maps mustn't become Search's icon.
        if key == "google.com" || key.hasPrefix("google.com:"),
           let app = url?.pathComponents.dropFirst().first?.lowercased(), Self.googleApps.contains(app) {
            return key + "/" + app
        }
        return key
    }

    static func == (a: SiteIdentity, b: SiteIdentity) -> Bool {
        a.exactHost == b.exactHost && a.scheme == b.scheme && a.port == b.port && a.iconKey == b.iconKey
    }

    /// The identity of a page's address, or nil when it has no host (file:, data:, about:).
    init?(url: URL?) {
        guard let url else { return nil }
        self.init(scheme: url.scheme, host: url.host(percentEncoded: false), port: url.port, url: url)
    }

    /// The identity of a bare host, as a stored site list or a WebKit data record names it.
    init?(host: String) {
        self.init(scheme: nil, host: host, port: nil, url: nil)
    }

    /// The identity of a host and origin's parts, as a WebKit security origin gives them.
    init?(scheme: String, host: String, port: Int? = nil) {
        guard !scheme.isEmpty else { return nil }
        self.init(scheme: scheme, host: host, port: port, url: nil)
    }

    private init?(scheme: String?, host: String?, port: Int?, url: URL?) {
        guard var exact = host?.lowercased() else { return nil }
        if exact.hasPrefix("["), exact.hasSuffix("]") { exact = String(exact.dropFirst().dropLast()) }
        var normalized = exact
        if normalized.hasSuffix(".") { normalized.removeLast() }
        // No spaces, control characters, "|", "/" or brackets; checked by byte, as this runs for every address.
        guard !normalized.isEmpty, !normalized.hasPrefix("."), !normalized.utf8.contains(where: {
            $0 <= 0x20 || $0 == 0x7F || $0 == UInt8(ascii: "|") || $0 == UInt8(ascii: "/") || $0 == UInt8(ascii: "[") || $0 == UInt8(ascii: "]")
        }) else { return nil }
        self.host = normalized
        self.exactHost = exact
        self.scheme = scheme.flatMap { $0.isEmpty ? nil : $0.lowercased() }
        self.port = port
        self.url = url
    }

    private static func withoutWWW(_ host: String) -> String {
        host.hasPrefix("www.") && host.count > 4 ? String(host.dropFirst(4)) : host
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
