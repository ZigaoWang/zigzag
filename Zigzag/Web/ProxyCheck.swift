import CFNetwork
import Foundation
import WebKit

/// Whether pages go through a proxy on this Mac (Clash and the like, often at 127.0.0.1:7890) or one an extension set.
/// Such a proxy answers for every address, even one that doesn't exist, so its failures look like the network's or
/// the site's.
enum ProxyCheck {
    /// The proxy a page goes through, as its error page names it.
    enum Route: Equatable {
        /// The Mac's own proxy settings send it through a proxy on this Mac: host:port.
        case system(String)
        /// An extension's proxy carries its profile's pages (BridgeProxy): its name, and the server as host:port.
        case fromExtension(name: String, server: String)
        /// An extension asked for a proxy Zigzag can't use, so pages go by the Mac's own settings.
        case refusedFromExtension(name: String)
        /// The profile's own proxy, set in Settings › Network (`ProfileProxy`): the server as host:port.
        case manual(server: String)
        /// The profile's Secure DNS server couldn't be reached (`ProxyTunnel.resolverDown`): its name.
        case secureDNS(server: String)

        /// For Help › Report a Problem.
        var summary: String {
            switch self {
            case .system(let server): "through the Mac's proxy \(server)"
            // A server elsewhere can say where you are or work: only that it's elsewhere.
            case .fromExtension(let name, let server):
                "through \(name)'s proxy \(isOnThisMac(String(server[..<(server.lastIndex(of: ":") ?? server.endIndex)])) ? server : "elsewhere")"
            case .refusedFromExtension(let name): "\(name)'s proxy setting not in use"
            case .manual(let server):
                "through the proxy set in Settings \(isOnThisMac(String(server[..<(server.lastIndex(of: ":") ?? server.endIndex)])) ? server : "elsewhere")"
            // A custom server's name can say who you are: not named.
            case .secureDNS: "Secure DNS server not reached"
            }
        }
    }

    /// What a page at `url` in `store` goes through, when it's a proxy worth naming: an extension's first, as WebKit
    /// then leaves the Mac's settings aside, then the profile's own, else the Mac's.
    @MainActor
    static func route(for url: URL, in store: WKWebsiteDataStore) -> Route? {
        if let server = ProfileProxy.unreachableSecureDNS(for: url, in: store) { return .secureDNS(server: server) }
        // The profile's own setting, while no extension is in control: Direct names none.
        if let own = ProfileProxy.ownSetting(of: store) {
            switch own.mode {
            case .direct: return nil
            case .manual where own.server != nil: return ProfileProxy.route(for: url, in: store)
            default: break
            }
        }
        let normalProxy = ProfileProxy.extensionControls(store)
            ? ProfileProxy.profile(of: store).flatMap { ProfileProxy.normalStore(for: $0) }.flatMap { BridgeProxy.byStore.object(forKey: $0) }
            : nil
        let extensionProxy = BridgeProxy.byStore.object(forKey: store) ?? normalProxy
        if let proxy = extensionProxy {
            switch proxy.route(for: url) {
            case .some(let route): return route
            case .none where !store.proxyConfigurations.isEmpty: return nil
            case .none: break
            }
        }
        return store.proxyConfigurations.isEmpty ? localProxy(for: url).map(Route.system) : nil
    }

    /// The proxy on this Mac that a page at `url` goes through by the Mac's settings, as host:port, or nil when there's
    /// none. Reads the system's proxy settings, which is quick.
    static func localProxy(for url: URL) -> String? {
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else { return nil }
        return localProxy(in: settings, for: url)
    }

    /// The same, from the system's proxy settings (`CFNetworkCopySystemProxySettings`), read as WebKit reads them: the
    /// proxy for the address's scheme, else SOCKS, unless the address is on the bypass list. Only one on this Mac
    /// counts: a proxy elsewhere (at work) doesn't answer for every address. Auto-configuration (a PAC file) isn't
    /// run here, so it names nothing.
    static func localProxy(in settings: [String: Any], for url: URL) -> String? {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        let proxies = CFNetworkCopyProxiesForURL(url as CFURL, settings as CFDictionary).takeRetainedValue() as? [[String: Any]] ?? []
        guard let first = proxies.first, let type = first[kCFProxyTypeKey as String] as? String,
              [kCFProxyTypeHTTP, kCFProxyTypeHTTPS, kCFProxyTypeSOCKS].map({ $0 as String }).contains(type),
              let host = first[kCFProxyHostNameKey as String] as? String, isOnThisMac(host) else { return nil }
        return address(host, port: (first[kCFProxyPortNumberKey as String] as? NSNumber)?.intValue)
    }

    /// The Mac's proxy settings in a line, for Help › Report a Problem: which are on, at which port on this Mac, and
    /// how long the bypass list is. A proxy elsewhere is only "elsewhere": its name can say where you work.
    static func summary(of settings: [String: Any]) -> String {
        var parts: [String] = []
        for kind in ["HTTP", "HTTPS", "SOCKS"] where flag(settings["\(kind)Enable"]) {
            let host = settings["\(kind)Proxy"] as? String ?? ""
            parts.append("\(kind) " + (isOnThisMac(host) ? address(host, port: (settings["\(kind)Port"] as? NSNumber)?.intValue) : "elsewhere"))
        }
        if flag(settings["ProxyAutoConfigEnable"]) {
            let pac = (settings["ProxyAutoConfigURLString"] as? String).flatMap(URL.init(string:))
            parts.append("auto-config " + (pac?.host().map(isOnThisMac) == true ? "on this Mac" : "elsewhere"))
        }
        if flag(settings["ProxyAutoDiscoveryEnable"]) { parts.append("auto-discovery") }
        if let bypass = settings["ExceptionsList"] as? [Any], !bypass.isEmpty { parts.append("\(bypass.count) bypass rules") }
        return parts.isEmpty ? "none" : parts.joined(separator: ", ")
    }

    /// The same, for the settings now.
    static var summary: String {
        summary(of: CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] ?? [:])
    }

    /// host:port, an IPv6 address in brackets.
    static func address(_ host: String, port: Int?) -> String {
        let name = host.contains(":") ? "[\(host)]" : host
        return port.map { "\(name):\($0)" } ?? name
    }

    /// Whether the system proxies `url` in any way: a per-scheme proxy, SOCKS, or auto-configuration (PAC file or
    /// network discovery).
    nonisolated static func anyProxy(for url: URL) -> Bool {
        guard let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue() as? [String: Any] else { return false }
        return anyProxy(in: settings, scheme: url.scheme ?? "")
    }

    nonisolated static func anyProxy(in settings: [String: Any], scheme: String) -> Bool {
        let kinds = scheme.lowercased() == "https" ? ["HTTPS", "SOCKS"] : scheme.lowercased() == "http" ? ["HTTP", "SOCKS"] : []
        if kinds.contains(where: { flag(settings["\($0)Enable"]) && !((settings["\($0)Proxy"] as? String) ?? "").isEmpty }) { return true }
        return flag(settings["ProxyAutoConfigEnable"]) || flag(settings["ProxyAutoDiscoveryEnable"])
    }

    nonisolated private static func flag(_ value: Any?) -> Bool {
        (value as? NSNumber)?.boolValue ?? (value as? Bool) ?? false
    }

    static func isOnThisMac(_ host: String) -> Bool {
        Loopback.isLoopback(host: host)
    }
}
