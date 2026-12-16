import Foundation

/// Named groups of hosts and paths that more than one layer decides by: site icons, History and the redirect hops
/// beside them. Kept together so a new host or path changes one place and every layer agrees.
nonisolated enum SitePolicy {
    /// What a caller asks about a site.
    enum Subject {
        case host(String)
        case page(host: String, path: String)
    }

    /// The known site categories the browser's layers share.
    enum Category: Hashable {
        case googleApp
        case googleRedirect
        case youTubeRedirect
        case redirectHost
    }

    private struct Rule {
        enum Host {
            case exact(String)
            case domain(String)
            case prefix(String)
            case contains(String)

            func matches(_ host: String) -> Bool {
                switch self {
                case .exact(let name): host == name
                case .domain(let domain): host == domain || host.hasSuffix("." + domain)
                case .prefix(let prefix): host.hasPrefix(prefix)
                case .contains(let infix): host.contains(infix)
                }
            }
        }

        enum Path {
            case exact(String)
            case firstComponent(String)

            func matches(_ path: String) -> Bool {
                switch self {
                case .exact(let value): path == value
                case .firstComponent(let value): SitePolicy.firstPathComponent(of: path) == value.lowercased()
                }
            }
        }

        var hosts: [Host]
        var paths: [Path]

        init(hosts: [Host] = [], paths: [Path] = []) {
            self.hosts = hosts
            self.paths = paths
        }

        func matches(host: String? = nil, path: String? = nil) -> Bool {
            if !hosts.isEmpty {
                guard let host, hosts.contains(where: { $0.matches(host) }) else { return false }
            }
            if !paths.isEmpty {
                guard let path, paths.contains(where: { $0.matches(path) }) else { return false }
            }
            return !hosts.isEmpty || !paths.isEmpty
        }
    }

    private struct Entry {
        var rules: [Rule]
    }

    private static let googleAppPaths = ["maps", "travel", "flights", "finance", "shopping", "books", "earth"]
    private static let googleRedirectPaths = ["/url", "/aclk", "/imgres", "/sorry/index"]
    private static let redirectHosts = ["t.co", "l.facebook.com", "lm.facebook.com", "l.instagram.com", "l.messenger.com",
                                       "out.reddit.com", "link.zhihu.com", "weixin110.qq.com", "safelinks.protection.outlook.com"]

    private static let registry: [Category: Entry] = [
        .googleApp: Entry(rules: [Rule(hosts: [.exact("google.com")], paths: googleAppPaths.map { .firstComponent($0) })]),
        .googleRedirect: Entry(rules: [Rule(hosts: [.prefix("google."), .contains(".google.")],
                                           paths: googleRedirectPaths.map { .exact($0) })]),
        // History has always skipped only the bare host's redirect hop, not every YouTube site's.
        .youTubeRedirect: Entry(rules: [Rule(hosts: [.exact("youtube.com")], paths: [.exact("/redirect")])]),
        .redirectHost: Entry(rules: [Rule(hosts: redirectHosts.map { .domain($0) })]),
    ]

    /// Whether `subject` belongs to `category` by the registry's single matcher.
    static func matches(_ category: Category, _ subject: Subject) -> Bool {
        guard let entry = registry[category] else { return false }
        switch subject {
        case .host(let host):
            let host = normalizedHost(host)
            guard !host.isEmpty else { return false }
            return entry.rules.contains { $0.matches(host: host) }
        case .page(let host, let path):
            let host = normalizedHost(host)
            return entry.rules.contains { $0.matches(host: host.isEmpty ? nil : host, path: path.lowercased()) }
        }
    }

    /// Lowercase host with no trailing dot or port, so `google.com:8443` and `www.youtube.com.` compare as their hosts.
    private static func normalizedHost(_ host: String) -> String {
        var host = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if let colon = host.lastIndex(of: ":"), host.index(after: colon) < host.endIndex {
            let port = host[host.index(after: colon)...]
            if port.allSatisfy(\.isNumber) { host = String(host[..<colon]) }
        }
        if host.hasSuffix("."), host.count > 1 { host.removeLast() }
        return host
    }

    private static func firstPathComponent(of path: String) -> String? {
        let rest = path.drop { $0 == "/" }
        guard !rest.isEmpty else { return nil }
        return String(rest.prefix { $0 != "/" }).lowercased()
    }
}
