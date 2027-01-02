import Foundation
import Network
import WebKit

/// `chrome.proxy`, over WebKit's own proxies for your normal windows (WKWebsiteDataStore.proxyConfigurations).
///
/// WebKit takes fixed proxy servers: HTTP CONNECT (in the clear, or over TLS for Chrome's "https") and SOCKS5, one for
/// all of a store's traffic, with domains that go around it. So `fixed_servers` works, and `system` and `direct` hand
/// back to the Mac's own network settings (WebKit has no way to go around a proxy the Mac sets). A PAC script runs in
/// Zigzag's own proxy on loopback (ProxyTunnel), which WebKit is given as the store's one proxy. Auto-detection has
/// nothing in WebKit to run on, and says so; a page that then fails names the extension.
///
/// Private windows take the extension's proxy too while it is allowed in private windows and its setting's scope is
/// `regular`, as Chrome inherits a regular proxy setting into incognito. A `regular_only` setting stays out of them.
///
/// As in Chrome, the extension installed most recently among those that set one is the one in control. What each set
/// is kept beside it (Extensions/<id>/proxy.json), applied again at launch, and gone when it's turned off or removed.
@available(macOS 15.4, *)
@MainActor
final class BridgeProxy: BridgeNamespace {
    static let name = "proxy"
    static let permission = "proxy"
    /// The extensions it answers: one profile's.
    weak var host: ExtensionHost?
    /// The profile's store and extension settings, kept so a late call never needs the host.
    private let store: WKWebsiteDataStore
    private let installs: ExtensionInstalls
    init(host: ExtensionHost) {
        self.host = host
        store = host.store
        installs = host.installs
    }

    /// Each extension's setting, as it gave it.
    private var settings: [String: [String: Any]] = [:]
    /// The scope each setting was given with: `regular` (inherited by private windows when allowed) or `regular_only`.
    private var scopes: [String: String] = [:]
    /// Proxy sign-ins an extension's onAuthRequired listeners gave, by the extension and the server they're for.
    /// Never written down: the extension gives them again each time it starts.
    private var credentials: [String: (server: ProxyServer, username: String, password: String)] = [:]
    /// Questions to an extension's onAuthRequired listeners still waiting for an answer, by request ID.
    private var asking: [String: (extensionID: String, server: ProxyServer)] = [:]
    private var asked = 0
    /// What WebKit was last given, so the same again changes nothing.
    private var applied: String?
    /// Extensions whose last setting Zigzag couldn't follow (auto-detection), until they set one it can or clear theirs.
    private var refused: Set<String> = []
    /// Each extension's count of sets and clears, so a set that finishes after a later one changes nothing.
    private var changes: [String: Int] = [:]
    /// Runs the PAC script of the extension in control, while it has one.
    private var tunnel: ProxyTunnel?
    /// When each proxy error was last reported, so a failing script or proxy isn't reported for every connection.
    private var reported: [String: Date] = [:]
    #if DEBUG
    /// Tests: every proxy error reported.
    private(set) var debugReported: [ProxyFailure] = []
    /// Tests: the script tunnel running now.
    var debugTunnel: ProxyTunnel? { tunnel }
    #endif
    /// Each store's, once it has set or refused a proxy, for that store's error pages (`ProxyCheck.route`).
    static let byStore = NSMapTable<WKWebsiteDataStore, BridgeProxy>.weakToWeakObjects()

    func call(_ fn: String, args: [Any], extensionID: String) async throws -> Any? {
        let details = args.object(0)
        switch fn {
        case "settings.get":
            let incognito = details["incognito"] as? Bool == true
            guard !incognito || installs.allowsPrivate(extensionID) else {
                throw BridgeError("You do not have permission to access incognito preferences.")
            }
            var result = describe(for: extensionID, incognito: incognito)
            if incognito { result["incognitoSpecific"] = false }
            return result
        case "settings.set":
            // Read first: a setting WebKit can't follow changes nothing, as a failed set in Chrome. It's noted, so a
            // page that then fails can say which extension's proxy isn't in use.
            let value: [String: Any], parsed: ProxyRules.Parsed
            let scope = try Self.checkScope(details)
            let stamp = (changes[extensionID] ?? 0) + 1
            changes[extensionID] = stamp
            do { (value, parsed) = try Self.setting(in: details) } catch {
                refused.insert(extensionID)
                Self.byStore.setObject(self, forKey: store)
                throw error
            }
            // A given script that doesn't load leaves the proxy as it was, as a failed set.
            if case .script(let source) = parsed, let data = source.data {
                let failure = await ProxyScript(source: data).check()
                // Set or cleared again meanwhile, or turned off: this one is out of date.
                guard changes[extensionID] == stamp, installs.isEnabled(extensionID) else { return nil }
                guard let failure else { return finishSet(value, parsed: parsed, for: extensionID, scope: scope) }
                refused.insert(extensionID)
                Self.byStore.setObject(self, forKey: store)
                throw BridgeError("The PAC script didn't load: \(failure.details)")
            }
            return finishSet(value, parsed: parsed, for: extensionID, scope: scope)
        case "settings.clear":
            _ = try Self.checkScope(details)
            forget(extensionID)
            return nil
        case "authAnswer":
            // What the extension's onAuthRequired listeners said to a question asked below.
            guard let id = args.string(0), let question = asking.removeValue(forKey: id), question.extensionID == extensionID else { return nil }
            let answer = args.object(1)
            guard let username = answer.string("username"), !username.isEmpty else { return nil }
            credentials[extensionID] = (question.server, username, answer.string("password") ?? "")
            if holder == extensionID { tunnel?.setSignIn(question.server, username: username, password: answer.string("password") ?? "") }
            if holder == extensionID { apply() }
            return nil
        default:
            throw BridgeError.unsupported(Self.name, fn)
        }
    }

    private func finishSet(_ value: [String: Any], parsed: ProxyRules.Parsed, for extensionID: String, scope: String) -> Any? {
        refused.remove(extensionID)
        settings[extensionID] = value
        scopes[extensionID] = scope
        save(value, scope: scope, for: extensionID)
        if case .fixed(let server, _) = parsed, credentials[extensionID]?.server != server { credentials[extensionID] = nil }
        changed()
        askForSignIn(extensionID, again: true)
        return nil
    }

    /// A settings.set's value as Chrome reads it: one for the regular windows that WebKit can follow, else why not.
    static func setting(in details: [String: Any]) throws -> (value: [String: Any], parsed: ProxyRules.Parsed) {
        _ = try checkScope(details)
        guard let value = details["value"] as? [String: Any] else { throw BridgeError("Missing value") }
        return (value, try ProxyRules.parse(value))
    }

    /// Only the regular windows' setting: private windows aren't the extension's to change. Scope `regular` is inherited
    /// by private windows when the extension is allowed there; `regular_only` is not.
    private static func checkScope(_ details: [String: Any]) throws -> String {
        guard let supplied = details["scope"] else { return "regular" }
        guard let scope = supplied as? String else { throw BridgeError("Invalid scope") }
        guard scope == "regular" || scope == "regular_only" else {
            throw BridgeError(scope.hasPrefix("incognito") ? "You do not have permission to access incognito preferences." : "Invalid scope")
        }
        return scope
    }

    // MARK: Who's in control

    /// The extension whose setting applies: of those that set one, the one installed last.
    private var holder: String? {
        settings.keys.max { installed($0) < installed($1) || (installed($0) == installed($1) && $0 < $1) }
    }

    private func installed(_ id: String) -> Date {
        (try? installs.folder(for: id).resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }

    private var inheritsPrivate: Bool {
        guard let holder else { return false }
        return scopes[holder] == "regular" && installs.allowsPrivate(holder)
    }

    /// Chrome's answer to settings.get: what applies now, and whether it's this extension's to change.
    private func describe(for extensionID: String, incognito: Bool = false) -> [String: Any] {
        guard !incognito || inheritsPrivate, let holder, let value = settings[holder] else {
            return ["value": ["mode": "system"], "levelOfControl": "controllable_by_this_extension"]
        }
        if holder == extensionID { return ["value": value, "levelOfControl": "controlled_by_this_extension"] }
        // One installed later wins, as in Chrome; one installed earlier can't take it over.
        let level = installed(extensionID) > installed(holder) ? "controllable_by_this_extension" : "controlled_by_other_extensions"
        return ["value": value, "levelOfControl": level]
    }

    /// The proxy a page at `url` goes through, for its error page: the extension's in control, unless the address goes
    /// around it; else one whose setting couldn't be followed, so pages go by the Mac's settings. Nil when neither.
    func route(for url: URL) -> ProxyCheck.Route? {
        if let holder, let value = settings[holder], case .fixed(let server, let excluded) = try? ProxyRules.parse(value) {
            guard let address = url.host(), !ProxyRules.excludes(excluded, host: address) else { return nil }
            return .fromExtension(name: (host?.displayName(for: holder) ?? holder), server: ProxyCheck.address(server.host, port: server.port))
        }
        if let holder, let value = settings[holder], case .script = try? ProxyRules.parse(value) {
            // The script's answer for the address, when it gave one lately: its first proxy.
            guard !Loopback.isLoopback(url),
                  let server = tunnel?.cachedHops(for: url)?.first?.server else { return nil }
            return .fromExtension(name: (host?.displayName(for: holder) ?? holder), server: ProxyCheck.address(server.host, port: server.port))
        }
        let installs = installs
        guard let id = refused.sorted(by: { installed($0) > installed($1) }).first(where: { installs.isEnabled($0) }) else { return nil }
        return .refusedFromExtension(name: host?.displayName(for: id) ?? id)
    }

    /// The extension proxy in a line, for Help › Report a Problem; nil when no extension set one.
    var summary: String? {
        if let holder, let value = settings[holder], case .fixed(let server, let excluded) = try? ProxyRules.parse(value) {
            let place = ProxyCheck.isOnThisMac(server.host) ? ProxyCheck.address(server.host, port: server.port) : "elsewhere"
            return "\(host?.displayName(for: holder) ?? holder), \(server.kind.rawValue) \(place), \(excluded.count) bypass rules"
        }
        if let holder, let value = settings[holder], case .script = try? ProxyRules.parse(value) {
            return "\(host?.displayName(for: holder) ?? holder), proxy script"
        }
        if case .refusedFromExtension(let name) = route(for: URL(string: "https://example.com/")!) { return "\(name) set one Zigzag can't use" }
        return nil
    }

    // MARK: Applying

    /// Sets WebKit's proxies to what the extension in control asked for, and tells every extension listening.
    private func changed() {
        apply()
        for context in host?.contexts ?? [] {
            let id = context.uniqueIdentifier
            host?.bridge.emit("proxy.settings.onChange", [describe(for: id)], to: id)
        }
    }

    private func apply() {
        let holder = self.holder
        let inheritsPrivate = self.inheritsPrivate
        var configurations: [ProxyConfiguration] = []
        // None in control hands back to the profile's own setting; one asking for "system" keeps the Mac's.
        var key = holder == nil ? "none" : "system"
        if let holder, let value = settings[holder], case .fixed(let server, let excluded) = try? ProxyRules.parse(value) {
            var configuration = Self.configuration(for: server)
            configuration.excludedDomains = excluded
            // Chrome doesn't go around a proxy that's down: the page fails, rather than leave by your own address.
            configuration.allowFailover = false
            let signIn = credentials[holder].flatMap { $0.server == server ? $0 : nil }
            if let signIn { configuration.applyCredential(username: signIn.username, password: signIn.password) }
            configurations = [configuration]
            key = "\(server) \(excluded) \(signIn.map { "\($0.username) \($0.password)" } ?? "")"
        }
        if let holder, let value = settings[holder], case .script(let source) = try? ProxyRules.parse(value), let tunnel = runner(for: source) {
            var configuration = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(tunnel.port)) ?? .any))
            configuration.excludedDomains = ProxyRules.implicitlyExcluded
            configuration.allowFailover = false
            configuration.applyCredential(username: tunnel.username, password: tunnel.password)
            configurations = [configuration]
            key = "script \(tunnel.port)"
        } else {
            tunnel?.stop()
            tunnel = nil
        }
        // Changing WebKit's proxies can break loads under way: an extension setting the same again (FoxyProxy does
        // each time its background starts) changes nothing.
        let appliedKey = "\(key) private:\(inheritsPrivate)"
        guard appliedKey != applied else { return }
        applied = appliedKey
        // Its own profile's pages go through it, with private windows too while allowed; otherwise the profile's own
        // setting applies.
        ProfileProxy.extensionSet(holder == nil ? nil : configurations, key: key, by: holder.map { host?.displayName(for: $0) ?? $0 },
                                  in: store, profile: installs.profileID, inheritsPrivate: inheritsPrivate)
        // Private stores can change profiles. ProxyCheck looks up their current profile's regular store.
        Self.byStore.setObject(self, forKey: store)
    }

    /// The person allowed or stopped letting the extension in control into private windows.
    func privateAccessChanged() {
        apply()
    }

    /// The running tunnel, given the script to run; nil when it can't start.
    private func runner(for source: PacSource) -> ProxyTunnel? {
        if let tunnel {
            tunnel.use(source)
            return tunnel
        }
        do {
            let stopped = ProxyBox<ObjectIdentifier>()
            let made = try ProxyTunnel(source: source, onFailure: { [weak self] failure in
                Task { @MainActor in self?.report(failure) }
            }, onStopped: { [weak self] in
                Task { @MainActor in if let id = stopped.value { self?.restart(id) } }
            }, onSignIn: { [weak self] server in
                Task { @MainActor in self?.askForScriptSignIn(server) }
            })
            _ = stopped.set(ObjectIdentifier(made))
            tunnel = made
            return made
        } catch {
            report(ProxyFailure(error: "net::ERR_PROXY_CONNECTION_FAILED", details: "Zigzag couldn't start its proxy script runner: \(error)", fatal: true))
            return nil
        }
    }

    /// The tunnel stopped on its own: a new one takes its place.
    private func restart(_ stopped: ObjectIdentifier) {
        guard let tunnel, ObjectIdentifier(tunnel) == stopped else { return }
        self.tunnel = nil
        applied = nil
        apply()
    }

    /// `proxy.onProxyError` to the extension in control, as Chrome reports it; the same failure at most every 10 seconds.
    private func report(_ failure: ProxyFailure) {
        guard let holder else { return }
        let key = "\(holder) \(failure.error) \(failure.details)"
        let now = Date()
        if let last = reported[key], now.timeIntervalSince(last) < 10 { return }
        if reported.count > 200 { reported.removeAll() }
        reported[key] = now
        #if DEBUG
        debugReported.append(failure)
        #endif
        host?.bridge.emit("proxy.onProxyError", [["fatal": failure.fatal, "error": failure.error, "details": failure.details]], to: holder)
    }

    static func configuration(for server: ProxyServer) -> ProxyConfiguration {
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(server.host), port: NWEndpoint.Port(rawValue: UInt16(server.port)) ?? .http)
        switch server.kind {
        case .http: return ProxyConfiguration(httpCONNECTProxy: endpoint)
        case .https: return ProxyConfiguration(httpCONNECTProxy: endpoint, tlsOptions: NWProtocolTLS.Options())
        case .socks5: return ProxyConfiguration(socksv5Proxy: endpoint)
        }
    }

    // MARK: Proxy sign-in

    /// In Chrome, a proxy that asks for a password is answered by the extension's webRequest.onAuthRequired listeners
    /// (FoxyProxy keeps each proxy's sign-in there). WebKit never asks: it signs in with what it was given up front.
    /// So once an extension sets an HTTP proxy, its listeners are asked for that proxy as Chrome would ask them, and
    /// their answer goes with the proxy. SOCKS proxies aren't asked about, as in Chrome.
    /// `again`: asked even with an answer for this proxy already, as its sign-in may have changed.
    private func askForSignIn(_ extensionID: String, again: Bool = false) {
        guard holder == extensionID, let value = settings[extensionID], case .fixed(let server, _) = try? ProxyRules.parse(value),
              server.kind != .socks5, again || credentials[extensionID]?.server != server,
              host?.bridge.isListened("proxy.onAuthRequired", by: extensionID) == true else { return }
        ask(extensionID, about: server)
    }

    /// A proxy a PAC script named asked for a sign-in: the extension in control is asked as for a fixed proxy.
    private func askForScriptSignIn(_ server: ProxyServer) {
        guard let holder, let value = settings[holder], case .script = try? ProxyRules.parse(value),
              host?.bridge.isListened("proxy.onAuthRequired", by: holder) == true else { return }
        ask(holder, about: server, keepingOthers: true)
    }

    /// `keepingOthers`: questions about other proxies stay open, as a script names several.
    private func ask(_ extensionID: String, about server: ProxyServer, keepingOthers: Bool = false) {
        asked += 1
        let id = "zigzag-proxy-\(asked)"
        // Only the latest question counts; a proxy with no password is never answered.
        asking = asking.filter { $0.value.extensionID != extensionID || (keepingOthers && $0.value.server != server) }
        asking[id] = (extensionID, server)
        let details: [String: Any] = [
            "requestId": id, "url": "https://\(server.host)/", "method": "GET", "frameId": -1, "parentFrameId": -1, "tabId": -1,
            "type": "other", "timeStamp": Date().timeIntervalSince1970 * 1000, "isProxy": true, "scheme": "basic", "realm": "",
            "challenger": ["host": server.host, "port": server.port], "statusCode": 407, "statusLine": "HTTP/1.1 407 Proxy Authentication Required",
        ]
        host?.bridge.emit("proxy.onAuthRequired", [details], to: extensionID)
    }

    /// Its listeners may start listening after it set the proxy: they're asked then.
    func startEvents() {
        if let holder { askForSignIn(holder) }
    }

    // MARK: Keeping

    private func file(for id: String) -> URL { installs.folder(for: id).appendingPathComponent("proxy.json") }

    private func save(_ value: [String: Any], scope: String, for id: String) {
        let stored: [String: Any] = ["value": value, "scope": scope]
        guard let data = try? JSONSerialization.data(withJSONObject: stored) else { return }
        try? data.write(to: file(for: id), options: .atomic)
    }

    /// A kept setting, if it's one WebKit can still follow (a file cut short, or from a build that took more, isn't).
    static func setting(from data: Data) -> [String: Any]? {
        kept(from: data)?.value
    }

    /// Old files stored only the extension-supplied value, even for regular_only. Keep those out of private
    /// windows until the extension sets the proxy again. Only trust a scope stored outside the value.
    static func kept(from data: Data) -> (value: [String: Any], scope: String)? {
        guard let stored = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        if stored["mode"] != nil {
            guard (try? ProxyRules.parse(stored)) != nil else { return nil }
            return (stored, "regular_only")
        }
        guard let value = stored["value"] as? [String: Any] else { return nil }
        let scope = stored.string("scope") == "regular" ? "regular" : "regular_only"
        guard (try? ProxyRules.parse(value)) != nil else { return nil }
        return (value, scope)
    }

    private func forget(_ id: String) {
        changes[id, default: 0] += 1
        refused.remove(id)
        try? FileManager.default.removeItem(at: file(for: id))
        credentials[id] = nil
        scopes.removeValue(forKey: id)
        asking = asking.filter { $0.value.extensionID != id }
        guard settings.removeValue(forKey: id) != nil else { return }
        changed()
    }

    /// At launch, before any page loads: the settings of extensions still installed and on, as they left them.
    func restore() {
        for id in installs.installedIDs where installs.isEnabled(id) && installs.approves(Self.permission, for: id) {
            guard let data = try? Data(contentsOf: file(for: id)), let kept = Self.kept(from: data) else { continue }
            settings[id] = kept.value
            scopes[id] = kept.scope
        }
        if !settings.isEmpty { apply() }
    }

    /// Turned off or removed: its proxy goes with it. One starting again keeps it (ExtensionHost.loadAgain).
    func release(_ extensionID: String) {
        forget(extensionID)
    }
}

// MARK: - Reading Chrome's settings

/// One proxy server, as WebKit can use it.
nonisolated struct ProxyServer: Equatable, Sendable {
    enum Kind: String, Sendable { case http, https, socks5 }
    var kind: Kind
    var host: String
    var port: Int
}

/// A `chrome.proxy.settings` value (Chrome's ProxyConfig), read in what WebKit's proxies can do.
enum ProxyRules {
    enum Parsed: Equatable {
        /// The Mac's own network settings: `system`, and `direct`, which WebKit can't make go around them.
        case system
        /// One server for every address but the excluded domains.
        case fixed(ProxyServer, excluded: [String])
        /// A PAC script, run by Zigzag for each connection.
        case script(PacSource)
    }

    /// What Chrome never sends through a proxy: loopback.
    static let implicitlyExcluded = Loopback.excludedDomains

    static func parse(_ value: [String: Any]) throws -> Parsed {
        switch value.string("mode") {
        case "system", "direct":
            return .system
        case "fixed_servers":
            guard let rules = value["rules"] as? [String: Any] else { throw BridgeError("fixed_servers needs rules") }
            // One server for everything, as WebKit takes: singleProxy, or the same server named for each scheme.
            // (No FTP in WebKit, so proxyForFtp has nothing to apply to.)
            var servers: [ProxyServer] = []
            if let single = rules["singleProxy"] as? [String: Any] {
                servers = [try server(single)]
            } else {
                for key in ["proxyForHttp", "proxyForHttps", "fallbackProxy"] {
                    if let given = rules[key] as? [String: Any] { servers.append(try server(given)) }
                }
            }
            guard let first = servers.first else { throw BridgeError("fixed_servers needs a proxy server") }
            guard servers.allSatisfy({ $0 == first }) else {
                throw BridgeError("Zigzag uses one proxy server for all addresses: give singleProxy, or the same server for each scheme")
            }
            return .fixed(first, excluded: excludedDomains(rules["bypassList"] as? [String] ?? []))
        case "pac_script":
            guard let script = value["pacScript"] as? [String: Any] else { throw BridgeError("pac_script needs pacScript") }
            let mandatory = script["mandatory"] as? Bool ?? false
            if let data = script.string("data"), !data.isEmpty { return .script(PacSource(data: data, url: nil, mandatory: mandatory)) }
            if let text = script.string("url"), let url = URL(string: text), ["http", "https", "data"].contains(url.scheme?.lowercased() ?? "") {
                return .script(PacSource(data: nil, url: url, mandatory: mandatory))
            }
            throw BridgeError("pac_script needs pacScript.data, or a pacScript.url Zigzag can fetch (http, https or data)")
        case "auto_detect":
            throw BridgeError("Zigzag can't detect proxies on its own: use \"system\" for the Mac's network settings")
        default:
            throw BridgeError("Invalid proxy mode")
        }
    }

    /// Chrome's ProxyServer: a scheme (http when none), a host, and a port (the scheme's own when none).
    static func server(_ object: [String: Any]) throws -> ProxyServer {
        let scheme = (object.string("scheme") ?? "http").lowercased()
        guard let kind = ProxyServer.Kind(rawValue: scheme) else {
            throw BridgeError("Zigzag doesn't support \(scheme) proxies: use http, https or socks5")
        }
        let host = (object.string("host") ?? "").trimmingCharacters(in: .whitespaces)
        // An IPv6 address may come in brackets, as in an address.
        let bare = host.hasPrefix("[") && host.hasSuffix("]") ? String(host.dropFirst().dropLast()) : host
        guard !bare.isEmpty, !bare.contains(where: { $0.isWhitespace || $0 == "/" }) else { throw BridgeError("Invalid proxy host") }
        let port = object.number("port").map(Int.init(saturating:)) ?? LocalAddress.defaultPort(for: scheme) ?? 1080
        guard (1...65_535).contains(port) else { throw BridgeError("Invalid proxy port") }
        return ProxyServer(kind: kind, host: bare, port: port)
    }

    /// Chrome's bypass list, as the domains WebKit sends around the proxy. WebKit matches a domain and everything under
    /// it, so "example.com" and "*.example.com" both cover example.com and its subdomains. What it can't say is left
    /// out: address ranges wider than one address ("10.0.0.0/8"), wildcards inside a name ("*foo*"), a scheme or port
    /// (the host stays), and "<local>"'s names without a dot, of which only .local ones are sent around.
    /// Loopback goes around the proxy unless "<-loopback>" says otherwise, as in Chrome.
    static func excludedDomains(_ bypassList: [String]) -> [String] {
        var domains: [String] = []
        var loopback = true
        for rule in bypassList.map({ $0.trimmingCharacters(in: .whitespaces).lowercased() }) where !rule.isEmpty {
            switch rule {
            case "<-loopback>": loopback = false
            case "<local>": domains.append("local")
            default: if let domain = domain(rule) { domains.append(domain) }
            }
        }
        if loopback { domains = Loopback.excludedDomains + domains }
        var seen = Set<String>()
        return domains.filter { seen.insert($0).inserted }
    }

    /// The rules in a bypass list that can't be said to WebKit, as they were written.
    static func unusable(_ bypassList: [String]) -> [String] {
        bypassList.filter { !["<local>", "<-loopback>"].contains($0.lowercased()) && domain($0.lowercased()) == nil }
    }

    /// Whether WebKit sends `host` around the proxy: one of the excluded domains, or under one.
    static func excludes(_ domains: [String], host: String) -> Bool {
        let address = LocalAddress(host)
        let name = address?.host ?? host.lowercased()
        if address?.isLoopback == true, domains.starts(with: Loopback.excludedDomains) { return true }
        return domains.contains { name == $0 || name.hasSuffix("." + $0) }
    }

    private static func domain(_ rule: String) -> String? {
        var rule = Substring(rule)
        if let scheme = rule.range(of: "://") { rule = rule[scheme.upperBound...] }
        // An address range: only a single address can be said.
        if let slash = rule.firstIndex(of: "/") {
            let address = String(rule[..<slash]).trimmingCharacters(in: CharacterSet(charactersIn: "[]")), bits = Int(rule[rule.index(after: slash)...])
            if bits == 32, IPv4Address(address) != nil { return address }
            if bits == 128, IPv6Address(address) != nil { return address }
            return nil
        }
        if rule.hasPrefix("[") {
            guard let end = rule.firstIndex(of: "]") else { return nil }
            let address = String(rule[rule.index(after: rule.startIndex)..<end])
            return IPv6Address(address) != nil ? address : nil
        }
        if IPv6Address(String(rule)) != nil { return String(rule) }
        if let colon = rule.lastIndex(of: ":") {
            guard Int(rule[rule.index(after: colon)...]) != nil else { return nil }
            rule = rule[..<colon]
        }
        if rule.hasPrefix("*.") { rule = rule.dropFirst(2) } else if rule.hasPrefix(".") { rule = rule.dropFirst() }
        guard !rule.isEmpty, !rule.contains("*"), !rule.contains("/") else { return nil }
        return String(rule)
    }
}
