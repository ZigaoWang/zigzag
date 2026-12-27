import Darwin
import Foundation
import Network

/// A `pac_script` proxy setting: the script itself or where to fetch it, and whether a failing script stops pages.
nonisolated struct PacSource: Equatable, Sendable {
    var data: String?
    var url: URL?
    var mandatory: Bool
}

/// A proxy on loopback that runs an extension's PAC script for each connection and goes where it says.
///
/// WebKit only takes fixed proxies, and the system's PAC evaluator drops SOCKS5 and HTTPS entries, so the store's one
/// proxy is this: WebKit opens an HTTP CONNECT tunnel to it for every connection, it asks the script about the
/// address, and connects directly or through the named HTTP, HTTPS, SOCKS4 or SOCKS5 proxy, trying each entry in turn.
/// A proxy that fails is tried last for 5 minutes, as in Chrome. Only Zigzag can use it: it wants a random password.
///
/// The script sees `https://host/` for port 443 and `http://host[:port]/` otherwise, as WebKit's tunnel names only the
/// host and port; Chrome also gives a plain-HTTP page's path.
nonisolated final class ProxyTunnel: @unchecked Sendable {
    let port: Int
    let username = "zigzag"
    let password = UUID().uuidString
    /// A failure to report as `proxy.onProxyError`; called off the main thread.
    private let onFailure: @Sendable (ProxyFailure) -> Void
    /// Called once when the listener stops on its own; the tunnel is then of no use.
    private let onStopped: @Sendable () -> Void
    /// Asks the extension for an HTTP or HTTPS proxy's sign-in; the answer comes back through `setSignIn`.
    private let onSignIn: @Sendable (ProxyServer) -> Void
    /// Proxies' sign-ins by host:port, and when each was last asked for.
    private var signIns: [String: (username: String, password: String)] = [:]
    private var askedAt: [String: Date] = [:]

    private let listener: NWListener
    private let queue = DispatchQueue(label: "zigzag-proxy-tunnel", qos: .userInitiated)
    private let lock = NSLock()
    private var source: PacSource
    private var script: Task<Result<ProxyScript, ProxyFailure>, Never>
    private var bad: [ProxyHop: Date] = [:]
    /// How many times the network has changed: a proxy that failed across a change isn't marked for it.
    private var networkChanges = 0
    private var pathKnown = false
    /// A script at a URL that failed to load is fetched again from then on, waiting twice as long each time.
    private var retryAt: Date?
    private let firstRetry: TimeInterval
    private var retryDelay: TimeInterval
    /// How long a connection may take to send its request, and how many may be open at once.
    private let headTimeLimit: TimeInterval
    private let maxConnections: Int
    private var connections = 0
    /// Loopback goes directly without asking the script, as in Chrome; tests turn it off to reach a local site.
    private let bypassingLoopback: Bool
    /// Direct connections leave the Mac's own proxy settings aside: a profile's Direct setting (`ProfileProxy`).
    private let ignoringSystemProxies: Bool
    /// Secure DNS (#996): direct connections look names up only through this resolver.
    let resolver: SecureDNSResolver?
    private let privacy: nw_privacy_context_t?
    /// How long a lookup may take before the resolver itself is checked, and the check; tests give their own.
    private let lookupGrace: TimeInterval
    private let resolverCheck: @Sendable (SecureDNSResolver) async -> Bool
    /// The last check, shared by every connection that asks within 5 seconds of it.
    private var resolverChecking: (task: Task<Bool, Never>, at: Date)?
    private var resolverReached = true
    /// Names whose lookup just failed that way, and when.
    private var lookupsFailed: [String: Date] = [:]
    /// Secure DNS: whether each name a page last connected to was on this Mac or its network.
    private var onNetwork: [String: Bool] = [:]
    /// A network change fetches a failed script again at once, and gives every proxy another chance.
    private let path = NWPathMonitor()

    init(source: PacSource, onFailure: @escaping @Sendable (ProxyFailure) -> Void = { _ in }, onStopped: @escaping @Sendable () -> Void = {},
         onSignIn: @escaping @Sendable (ProxyServer) -> Void = { _ in }, retryDelay: TimeInterval = 5,
         headTimeLimit: TimeInterval = 10, maxConnections: Int = 512, bypassingLoopback: Bool = true, ignoringSystemProxies: Bool = false,
         resolver: SecureDNSResolver? = nil, lookupGrace: TimeInterval = 1.5,
         resolverCheck: @escaping @Sendable (SecureDNSResolver) async -> Bool = { await ProxyTunnel.reaches($0) }) throws {
        if (ignoringSystemProxies || resolver != nil) && !ZZDirectAvailable() {
            throw TunnelError("Direct connections unavailable")
        }
        self.resolver = resolver
        self.lookupGrace = lookupGrace
        self.resolverCheck = resolverCheck
        privacy = try resolver?.privacyContext()
        self.bypassingLoopback = bypassingLoopback
        self.ignoringSystemProxies = ignoringSystemProxies
        self.headTimeLimit = headTimeLimit
        self.maxConnections = maxConnections
        firstRetry = retryDelay
        self.retryDelay = retryDelay
        self.onFailure = onFailure
        self.onSignIn = onSignIn
        self.onStopped = onStopped
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        parameters.acceptLocalOnly = true
        let listener = try NWListener(using: parameters)
        self.listener = listener
        self.source = source
        script = Self.load(source)
        // The port is known once the listener is ready; loopback binds at once, so this waits only a moment.
        let ready = DispatchSemaphore(value: 0)
        let given = ProxyBox<Result<UInt16, Error>>()
        listener.stateUpdateHandler = { state in
            switch state {
            case .ready: if given.set(.success(listener.port?.rawValue ?? 0)) { ready.signal() }
            case .failed(let error): if given.set(.failure(error)) { ready.signal() }
            case .cancelled: if given.set(.failure(POSIXError(.ECANCELED))) { ready.signal() }
            default: break
            }
        }
        listener.newConnectionHandler = { connection in connection.cancel() }
        listener.start(queue: queue)
        guard ready.wait(timeout: .now() + 5) == .success, case .success(let bound) = given.value, bound > 0 else {
            listener.cancel()
            if case .failure(let error) = given.value { throw error }
            throw POSIXError(.ETIMEDOUT)
        }
        port = Int(bound)
        listener.stateUpdateHandler = { [weak self] state in
            if case .failed(let error) = state { self?.failed(error) }
        }
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { connection.cancel(); return }
            self.accept(connection)
        }
        path.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            // The first says how the network is, not that it changed.
            let first = self.lock.withLock { defer { self.pathKnown = true }; return !self.pathKnown }
            if !first, path.status == .satisfied { self.networkChanged() }
        }
        path.start(queue: queue)
    }

    private func networkChanged() {
        lock.withLock {
            networkChanges += 1
            bad.removeAll()
            if retryAt != nil { retryAt = .distantPast }
        }
    }

    private func failed(_ error: Error) {
        listener.cancel()
        onFailure(ProxyFailure(error: "net::ERR_PROXY_CONNECTION_FAILED", details: "Zigzag's proxy script runner stopped: \(error)", fatal: true))
        onStopped()
    }

    /// The extension's answer for a proxy that asked for a sign-in.
    func setSignIn(_ server: ProxyServer, username: String, password: String) {
        lock.withLock { signIns["\(server.host):\(server.port)"] = (username, password) }
    }

    /// Asks once per 10 seconds per proxy, then waits up to 5 seconds for a sign-in other than `previous`.
    private func askForSignIn(_ server: ProxyServer, previous: (username: String, password: String)?) async -> Bool {
        let key = "\(server.host):\(server.port)"
        let ask = lock.withLock {
            if let last = askedAt[key], Date().timeIntervalSince(last) < 10 { return false }
            askedAt[key] = Date()
            return true
        }
        if ask { onSignIn(server) }
        for _ in 0..<50 {
            let now = lock.withLock { signIns[key] }
            if let now, now.username != previous?.username || now.password != previous?.password { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return false
    }

    #if DEBUG
    /// Tests: the listener fails as if the system stopped it.
    func debugFail() { queue.async { self.failed(POSIXError(.ENETDOWN)) } }
    /// Tests: the Mac is on another network.
    func debugNetworkChanged() { networkChanged() }
    #endif

    /// A new setting from the extension: the script is loaded again.
    func use(_ source: PacSource) {
        lock.withLock {
            guard source != self.source else { return }
            self.source = source
            script = Self.load(source)
            loaded = nil
            bad.removeAll()
            retryAt = nil
            retryDelay = firstRetry
        }
    }

    func stop() {
        listener.cancel()
        path.cancel()
    }

    deinit {
        listener.cancel()
        path.cancel()
    }

    /// The script's kept answer for a page's address, without running it.
    func cachedHops(for url: URL) -> [ProxyHop]? {
        guard let host = url.host(percentEncoded: false), let script = lock.withLock({ loaded }) else { return nil }
        let port = url.port ?? LocalAddress.defaultPort(for: url.scheme) ?? 80
        return script.cachedHops(url: Self.address(host: host, port: port), host: host)
    }

    /// The script once loaded, when it has.
    private var loaded: ProxyScript?

    /// Whether Chrome sends `host` around every proxy: localhost and its subdomains, 127.0.0.0/8 and ::1.
    static func isLoopback(_ host: String) -> Bool {
        Loopback.isLoopback(host: host)
    }

    /// Names Secure DNS looks up: not this Mac's own, nor .local ones, which only the local network answers.
    static func usesSecureDNS(_ host: String) -> Bool {
        let name = host.lowercased().hasSuffix(".") ? String(host.lowercased().dropLast()) : host.lowercased()
        return !isLoopback(name) && !name.hasSuffix(".local") && IPv4Address(name) == nil && IPv6Address(name) == nil
    }

    /// The URL a PAC script is asked about for a tunnel to host:port.
    static func address(host: String, port: Int) -> String {
        let name = host.contains(":") ? "[\(host)]" : host
        return port == 443 ? "https://\(name)/" : port == 80 ? "http://\(name)/" : "http://\(name):\(port)/"
    }

    // MARK: Loading the script

    static let maxScriptSize = 8 << 20

    private static func load(_ source: PacSource) -> Task<Result<ProxyScript, ProxyFailure>, Never> {
        Task.detached {
            let text: String
            if let data = source.data {
                text = data
            } else if let url = source.url {
                do {
                    text = String(decoding: try await fetch(url), as: UTF8.self)
                } catch let failure as ProxyFailure {
                    return .failure(failure)
                } catch {
                    return .failure(.script("Couldn't fetch the PAC script: \(error.localizedDescription)"))
                }
            } else {
                return .failure(.script("No PAC script"))
            }
            let script = ProxyScript(source: text)
            if let failure = await script.check() { return .failure(failure) }
            return .success(script)
        }
    }

    private static let tooLarge = ProxyFailure.script("The PAC script is over 8 MB")
    private static func answered(_ status: Int) -> ProxyFailure { .script("Couldn't fetch the PAC script: HTTP \(status)") }

    /// The script at `url`. The app itself may load plain http only in pages and from this network (Info.plist), so a
    /// script there, a company's usual kind of address for one, is read over a connection of its own.
    private static func fetch(_ url: URL) async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 10
        configuration.timeoutIntervalForResource = 15
        var url = url
        for _ in 0..<10 {
            guard url.scheme?.lowercased() == "http" else {
                let session = URLSession(configuration: configuration)
                defer { session.finishTasksAndInvalidate() }
                let (bytes, response) = try await session.bytes(from: url)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) { throw answered(http.statusCode) }
                // Stopped as soon as it's over the limit, not after it has all arrived.
                guard response.expectedContentLength <= maxScriptSize else { bytes.task.cancel(); throw tooLarge }
                var body = Data()
                for try await byte in bytes {
                    body.append(byte)
                    if body.count > maxScriptSize { bytes.task.cancel(); throw tooLarge }
                }
                return body
            }
            switch try await plainAnswer(from: url) {
            case .body(let body): return body
            case .moved(let next): url = next
            }
        }
        throw URLError(.httpTooManyRedirects)
    }

    enum PlainAnswer: Equatable { case body(Data), moved(URL) }

    /// What a plain http address answers, asked as HTTP/1.0 so the body comes as it is, ending with the connection.
    static func plainAnswer(from url: URL, timeout: TimeInterval = 15) async throws -> PlainAnswer {
        guard let host = url.host(percentEncoded: false), !host.isEmpty,
              let port = NWEndpoint.Port(rawValue: UInt16(exactly: url.port ?? 80) ?? 0), port != 0 else { throw URLError(.badURL) }
        let queue = DispatchQueue(label: "zigzag-proxy-script-fetch", qos: .userInitiated)
        let link = ProxyLink(NWConnection(host: NWEndpoint.Host(host), port: port, using: .tcp), queue: queue)
        let late = ProxyOnce()
        queue.asyncAfter(deadline: .now() + timeout) { if late.claim() { link.cancel() } }
        defer { _ = late.claim(); link.cancel() }
        do {
            try await link.open(timeout: min(timeout, 10))
            let path = url.path(percentEncoded: true), query = url.query(percentEncoded: true).map { "?\($0)" } ?? ""
            let name = (host.contains(":") ? "[\(host)]" : host) + (url.port.map { ":\($0)" } ?? "")
            try await link.send(Data("GET \(path.isEmpty ? "/" : path)\(query) HTTP/1.0\r\nHost: \(name)\r\nAccept: */*\r\nConnection: close\r\n\r\n".utf8))
            var (head, body) = try await link.readHead()
            let lines = head.components(separatedBy: "\r\n")
            func field(_ name: String) -> String? {
                lines.dropFirst().first { $0.lowercased().hasPrefix(name + ":") }.map { $0.dropFirst(name.count + 1).trimmingCharacters(in: .whitespaces) }
            }
            let status = lines[0].split(separator: " ").dropFirst().first.flatMap { Int($0) } ?? 0
            if [301, 302, 303, 307, 308].contains(status), let next = field("location").flatMap({ URL(string: $0, relativeTo: url)?.absoluteURL }),
               ["http", "https"].contains(next.scheme?.lowercased()) { return .moved(next) }
            guard (200..<300).contains(status) else { throw answered(status) }
            let length = field("content-length").flatMap { Int($0) }
            guard length ?? 0 <= maxScriptSize else { throw tooLarge }
            while length.map({ body.count < $0 }) ?? true {
                let (data, done) = try await link.receive()
                if let data { body += data }
                guard body.count <= maxScriptSize else { throw tooLarge }
                if done || data == nil { break }
            }
            if let length, body.count < length { throw URLError(.networkConnectionLost) }
            return .body(length.map { Data(body.prefix($0)) } ?? body)
        } catch let failure as ProxyFailure {
            throw failure
        } catch {
            throw late.isClaimed ? URLError(.timedOut) : error
        }
    }

    // MARK: One connection

    private func accept(_ connection: NWConnection) {
        let allowed = lock.withLock {
            guard connections < maxConnections else { return false }
            connections += 1
            return true
        }
        guard allowed else { connection.cancel(); return }
        let client = ProxyLink(connection, queue: queue)
        connection.start(queue: queue)
        Task.detached {
            await self.serve(client)
            self.lock.withLock { self.connections -= 1 }
        }
    }

    private func serve(_ client: ProxyLink) async {
        defer { client.cancel() }
        // A connection that doesn't send its request in time is closed.
        let waiting = ProxyOnce()
        queue.asyncAfter(deadline: .now() + headTimeLimit) { if waiting.claim() { client.cancel() } }
        guard let (head, rest) = try? await client.readHead(), waiting.claim() else { return }
        let lines = head.components(separatedBy: "\r\n")
        let request = lines.first?.split(separator: " ") ?? []
        guard request.count == 3, request[0] == "CONNECT" else {
            try? await client.send(Data("HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8))
            return
        }
        let given = lines.dropFirst().first { $0.lowercased().hasPrefix("proxy-authorization:") }
            .map { $0.dropFirst("proxy-authorization:".count).split(separator: " ", omittingEmptySubsequences: true) }
        guard let given, given.count == 2, given[0].lowercased() == "basic", let user = user(signedInWith: given[1]) else {
            try? await client.send(Data("HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"Zigzag\"\r\nContent-Length: 0\r\n\r\n".utf8))
            return
        }
        guard let (host, port) = ProxyScript.hostPort(String(request[1]), defaultPort: 443) else {
            try? await client.send(Data("HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8))
            return
        }
        // Only opening a hop moves on to the next; once the tunnel is up, a failure just ends it.
        var lastFailure: ProxyFailure?
        var opened: (link: ProxyLink, early: Data)?
        let chosen = bypassingLoopback && Self.isLoopback(host) ? [.direct] : await hops(host: host, port: port)
        for hop in ordered(chosen) {
            let changes = lock.withLock { networkChanges }
            do {
                opened = try await open(hop, host: host, port: port)
                lock.withLock { _ = bad.removeValue(forKey: hop) }
                break
            } catch HopError.refused(let why) {
                // The proxy is up but won't reach the site: as in Chrome, no other hop is tried.
                let server = hop.server.map { "\($0.host):\($0.port)" } ?? ""
                lastFailure = ProxyFailure(error: "net::ERR_TUNNEL_CONNECTION_FAILED", details: "\(server): \(why)", fatal: false)
                break
            } catch {
                guard let server = hop.server else { continue }
                lock.withLock { if networkChanges == changes { bad[hop] = Date().addingTimeInterval(300) } }
                lastFailure = ProxyFailure(error: "net::ERR_PROXY_CONNECTION_FAILED", details: "\(server.host):\(server.port): \(error)", fatal: true)
            }
        }
        guard let (upstream, early) = opened else {
            if let lastFailure { onFailure(lastFailure) }
            try? await client.send(Data("HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8))
            return
        }
        defer { upstream.cancel() }
        upstream.endWhenNotViable()
        guard allows(host, at: upstream.remoteAddress, to: user) else {
            try? await client.send(Data("HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8))
            return
        }
        do {
            try await client.send(Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8))
            if !early.isEmpty { try await client.send(early) }
            if !rest.isEmpty { try await upstream.send(rest) }
        } catch {
            return
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await Self.pump(from: client, to: upstream) }
            group.addTask { await Self.pump(from: upstream, to: client) }
        }
    }

    /// What the script says for host:port; DIRECT when it fails, unless the setting is mandatory, which leaves none.
    private func hops(host: String, port: Int) async -> [ProxyHop] {
        let (task, mandatory, fetched) = lock.withLock {
            if let retryAt, retryAt <= Date() {
                self.retryAt = nil
                script = Self.load(source)
                loaded = nil
            }
            return (script, source.mandatory, source.url != nil)
        }
        let fallback: [ProxyHop] = mandatory ? [] : [.direct]
        switch await task.value {
        case .failure(let failure):
            if fetched {
                lock.withLock {
                    guard self.script == task, retryAt == nil else { return }
                    retryAt = Date().addingTimeInterval(retryDelay)
                    retryDelay = min(retryDelay * 2, 300)
                }
            }
            onFailure(failure)
            return fallback
        case .success(let script):
            lock.withLock {
                guard self.script == task else { return }
                loaded = script
                retryDelay = firstRetry
            }
            switch await script.hops(url: Self.address(host: host, port: port), host: host) {
            case .success(let hops): return hops
            case .failure(let failure):
                onFailure(failure)
                return fallback
            }
        }
    }

    #if DEBUG
    /// Tests: the hops tried last for now.
    var debugBadHops: Set<ProxyHop> { lock.withLock { Set(bad.filter { $0.value > Date() }.keys) } }
    #endif

    /// Proxies that failed lately go last, as in Chrome.
    private func ordered(_ hops: [ProxyHop]) -> [ProxyHop] {
        let now = Date()
        let failing = lock.withLock { bad.filter { $0.value > now } }
        return hops.filter { failing[$0] == nil } + hops.filter { failing[$0] != nil }
    }

    // MARK: Secure DNS

    /// Whether the resolver couldn't be reached when last checked, so pages failing now are its doing.
    var resolverDown: Bool { lock.withLock { !resolverReached } }

    /// Whether the resolver can be reached: checked once for all the connections asking within 5 seconds.
    private func resolverReachable(_ resolver: SecureDNSResolver) async -> Bool {
        let task = lock.withLock {
            if let resolverChecking, Date().timeIntervalSince(resolverChecking.at) < 5 { return resolverChecking.task }
            let made = Task { [resolverCheck] in await resolverCheck(resolver) }
            resolverChecking = (made, Date())
            return made
        }
        let reached = await task.value
        lock.withLock { if resolverChecking?.task == task { resolverReached = reached } }
        return reached
    }

    /// Whether `host`'s lookup failed for want of the resolver in the last 5 seconds, so another fails at once.
    private func lookupJustFailed(_ host: String) -> Bool {
        lock.withLock { !resolverReached && lookupsFailed[host].map { Date().timeIntervalSince($0) < 5 } == true }
    }

    private func noteLookupFailed(_ host: String) {
        let now = Date()
        lock.withLock {
            lookupsFailed = lookupsFailed.filter { now.timeIntervalSince($0.value) < 5 }
            lookupsFailed[host] = now
        }
    }

    /// Whether a TLS connection to the resolver opens within `timeout`, at any of its addresses, else at its name.
    static func reaches(_ resolver: SecureDNSResolver, timeout: TimeInterval = 3) async -> Bool {
        guard let name = resolver.url.host(percentEncoded: false), let port = NWEndpoint.Port(rawValue: UInt16(resolver.url.port ?? 443)) else { return false }
        let hosts = resolver.addresses.isEmpty ? [name] : resolver.addresses
        return await withTaskGroup(of: Bool.self) { group in
            for host in hosts {
                group.addTask {
                    guard let link = ProxyLink(direct: host, port: port, tlsName: name, queue: .global()) else { return false }
                    defer { link.cancel() }
                    return await withTaskCancellationHandler {
                        (try? await link.open(timeout: timeout)) != nil
                    } onCancel: {
                        link.abandon(CancellationError())
                    }
                }
            }
            for await reached in group where reached {
                group.cancelAll()
                return true
            }
            return false
        }
    }

    // MARK: What a page names

    private static let publicOnly = "public@"

    /// The username for what a page names and Zigzag fetches (an icon, a style sheet): only public addresses are opened
    /// for it, checked as it connects. `page`: the page's host, whose own site may be on this network with it.
    static func publicUsername(for page: String? = nil) -> String {
        // An address with colons can't be in a Basic username, and has no site of its own.
        publicOnly + (page.flatMap { $0.contains(":") ? nil : $0.lowercased() } ?? "")
    }

    /// The username given with this tunnel's password, when it's one of its own.
    private func user(signedInWith basic: Substring) -> String? {
        guard let text = Data(base64Encoded: String(basic)).map({ String(decoding: $0, as: UTF8.self) }),
              let colon = text.firstIndex(of: ":"), text[text.index(after: colon)...] == password else { return nil }
        let user = String(text[..<colon])
        return user == username || user.hasPrefix(Self.publicOnly) ? user : nil
    }

    /// Whether `user` may have the connection to `host` that opened at `remote`. Pages may have any.
    private func allows(_ host: String, at remote: String?, to user: String) -> Bool {
        let name = host.lowercased(), isPublic = remote.map(IconAddress.isPublicConnection) ?? false
        guard user.hasPrefix(Self.publicOnly) else {
            if resolver != nil {
                lock.withLock {
                    if onNetwork.count >= 1000 { onNetwork = onNetwork.filter(\.value) }
                    onNetwork[name] = remote == nil ? nil : !isPublic
                }
            }
            return true
        }
        let page = String(user.dropFirst(Self.publicOnly.count))
        return isPublic || Self.isOwn(name, of: page, pageOnNetwork: lock.withLock { onNetwork[page] })
    }

    /// Whether `host`, on this network, is `page`'s own site while the page is there too (an intranet's), as
    /// `FaviconStore.mayFetch` allows. `pageOnNetwork`: nil when no page connected to it yet: only its own name then.
    static func isOwn(_ host: String, of page: String, pageOnNetwork: Bool?) -> Bool {
        (pageOnNetwork ?? (host == page)) && IconAddress.sameSite(host, page)
    }

    // MARK: Reaching the site

    /// A connection to host:port by `hop`, ready for the page's bytes, and any bytes the site already sent.
    /// `askIfNeeded`: a proxy that wants a sign-in is asked about once, then tried again.
    private func open(_ hop: ProxyHop, host: String, port: Int, askIfNeeded: Bool = true) async throws -> (ProxyLink, Data) {
        let server = hop.server ?? (host, port)
        let secure = hop == .direct && Self.usesSecureDNS(host) ? resolver : nil
        // WebKit tries a failed connection again several times: those fail with the first.
        if secure != nil, lookupJustFailed(host) { throw SecureDNSUnreachable() }
        guard let endpointPort = NWEndpoint.Port(rawValue: UInt16(server.port)) else { throw POSIXError(.EINVAL) }
        let link: ProxyLink
        if hop == .direct && (ignoringSystemProxies || secure != nil) {
            guard let direct = ProxyLink(direct: server.host, port: endpointPort, privacy: secure == nil ? nil : privacy,
                                         queue: queue) else { throw TunnelError("Direct connections unavailable") }
            link = direct
        } else {
            let parameters: NWParameters = if case .https = hop { NWParameters(tls: NWProtocolTLS.Options()) } else { .tcp }
            link = ProxyLink(NWConnection(host: NWEndpoint.Host(server.host), port: endpointPort, using: parameters), queue: queue)
        }
        // Network.framework waits out a resolver that can't be reached: a lookup still under way is checked on.
        let watch = secure.map { resolver in
            Task { [weak self, lookupGrace] in
                try? await Task.sleep(for: .seconds(lookupGrace))
                guard !Task.isCancelled, link.isLookingUp, let self, await !self.resolverReachable(resolver) else { return }
                self.noteLookupFailed(host)
                link.abandon(SecureDNSUnreachable())
            }
        }
        defer { watch?.cancel() }
        do {
            try await link.open(timeout: hop == .direct ? 30 : 10)
            if secure != nil { lock.withLock { resolverReached = true } }
            switch hop {
            case .direct:
                return (link, Data())
            case .http, .https:
                let target = (host.contains(":") ? "[\(host)]" : host) + ":\(port)"
                let signIn = lock.withLock { signIns["\(server.host):\(server.port)"] }
                let authorization = signIn.map { "Proxy-Authorization: Basic \(Data("\($0.username):\($0.password)".utf8).base64EncodedString())\r\n" } ?? ""
                try await link.send(Data("CONNECT \(target) HTTP/1.1\r\nHost: \(target)\r\n\(authorization)\r\n".utf8))
                let (head, early) = try await link.readHead()
                let status = head.split(separator: " ").dropFirst().first.flatMap { Int($0) } ?? 0
                if status == 407 {
                    link.cancel()
                    let asked = ProxyServer(kind: hop == .https(host: server.host, port: server.port) ? .https : .http, host: server.host, port: server.port)
                    guard askIfNeeded, await askForSignIn(asked, previous: signIn) else { throw HopError.refused("the proxy wants a sign-in") }
                    return try await open(hop, host: host, port: port, askIfNeeded: false)
                }
                guard (200..<300).contains(status) else { throw HopError.refused("the proxy answered \(head.components(separatedBy: "\r\n").first ?? "")") }
                return (link, early)
            case .socks5:
                try await link.send(Data([5, 1, 0]))
                guard try await link.read(2) == Data([5, 0]) else { throw TunnelError("the SOCKS5 proxy wants a sign-in or isn't SOCKS5") }
                // An address as itself (type 1 or 4), a name for the proxy to look up (type 3).
                let target: [UInt8]
                if let address = IPv4Address(host) { target = [1] + Array(address.rawValue) }
                else if let address = IPv6Address(host) { target = [4] + Array(address.rawValue) }
                else { let name = Array(host.utf8.prefix(255)); target = [3, UInt8(name.count)] + name }
                try await link.send(Data([5, 1, 0] + target + [UInt8(port >> 8), UInt8(port & 0xff)]))
                let reply = try await link.read(4)
                guard reply[1] == 0 else { throw HopError.refused("the SOCKS5 proxy refused, code \(reply[1])") }
                var length = reply[3] == 1 ? 4 : 16
                if reply[3] == 3 { length = Int(try await link.read(1)[0]) }
                _ = try await link.read(length + 2)
                return (link, Data())
            case .socks4:
                // SOCKS4a: the proxy looks up the name.
                var request: [UInt8] = [4, 1, UInt8(port >> 8), UInt8(port & 0xff)]
                if let address = IPv4Address(host) { request += Array(address.rawValue) + [0] } else { request += [0, 0, 0, 1, 0] + Array(host.utf8) + [0] }
                try await link.send(Data(request))
                let reply = try await link.read(8)
                guard reply[1] == 0x5A else { throw HopError.refused("the SOCKS4 proxy refused, code \(reply[1])") }
                return (link, Data())
            }
        } catch let error as HopError {
            link.cancel()
            throw error
        } catch {
            // Reaching the proxy, or its handshake, failed: the proxy itself is down.
            link.cancel()
            throw hop == .direct ? error : HopError.down("\(error)")
        }
    }

    private static func pump(from source: ProxyLink, to destination: ProxyLink) async {
        while true {
            guard let (data, done) = try? await source.receive() else { break }
            if let data, !data.isEmpty { guard (try? await destination.send(data)) != nil else { break } }
            if done { break }
        }
        destination.finish()
    }
}

/// Why a proxy hop didn't open.
nonisolated enum HopError: Error, CustomStringConvertible {
    /// The proxy couldn't be reached or broke off its handshake.
    case down(String)
    /// The proxy answered but wouldn't reach the site.
    case refused(String)

    var description: String {
        switch self { case .down(let why), .refused(let why): why }
    }
}

/// Secure DNS's resolver couldn't be reached, so a name couldn't be looked up.
nonisolated struct SecureDNSUnreachable: Error {}

nonisolated struct TunnelError: Error, CustomStringConvertible {
    var description: String
    init(_ description: String) { self.description = description }
}

/// A value set once, from any thread.
nonisolated final class ProxyBox<T>: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: T?
    var value: T? { lock.withLock { stored } }
    /// False when already set.
    func set(_ value: T) -> Bool { lock.withLock { if stored != nil { return false }; stored = value; return true } }
}

/// The listening side and explicit proxy hops use NWConnection. Only Direct needs the C API's stricter routing.
nonisolated private enum ProxySocket: @unchecked Sendable {
    case network(NWConnection)
    case direct(nw_connection_t)

    func start(on queue: DispatchQueue, opened: @escaping @Sendable (Error?) -> Void) {
        switch self {
        case .network(let link):
            link.stateUpdateHandler = { state in
                switch state {
                case .ready: opened(nil)
                case .failed(let error), .waiting(let error): opened(error)
                case .cancelled: opened(POSIXError(.ECANCELED))
                default: break
                }
            }
            link.start(queue: queue)
        case .direct(let link):
            nw_connection_set_queue(link, queue)
            nw_connection_set_state_changed_handler(link) { state, error in
                switch state {
                case nw_connection_state_ready: opened(nil)
                case nw_connection_state_failed, nw_connection_state_waiting:
                    if let error { opened(nw_error_copy_cf_error(error).takeRetainedValue()) }
                    else { opened(POSIXError(.ECONNABORTED)) }
                case nw_connection_state_cancelled: opened(POSIXError(.ECANCELED))
                default: break
                }
            }
            nw_connection_start(link)
        }
    }

    var remoteAddress: String? {
        switch self {
        case .network(let link):
            guard case .hostPort(let host, _)? = link.currentPath?.remoteEndpoint else { return nil }
            if case .name = host { return nil }
            return "\(host)"
        case .direct(let link):
            guard let path = nw_connection_copy_current_path(link),
                  let remote = nw_path_copy_effective_remote_endpoint(path),
                  nw_endpoint_get_type(remote) == nw_endpoint_type_address else { return nil }
            let address = nw_endpoint_copy_address_string(remote)
            defer { free(address) }
            return String(cString: address)
        }
    }

    func watchViability(_ update: @escaping @Sendable (Bool) -> Void) {
        switch self {
        case .network(let link): link.viabilityUpdateHandler = update
        case .direct(let link): nw_connection_set_viability_changed_handler(link, update)
        }
    }

    func send(_ data: Data?, sent: @escaping @Sendable (Error?) -> Void) {
        switch self {
        case .network(let link):
            link.send(content: data, contentContext: data == nil ? .finalMessage : .defaultMessage, isComplete: true,
                      completion: .contentProcessed { sent($0) })
        case .direct(let link): ZZSendBytes(link, data) { sent($0) }
        }
    }

    func receive(_ received: @escaping @Sendable (Data?, Bool, Error?) -> Void) {
        switch self {
        case .network(let link):
            link.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { data, _, done, error in received(data, done, error) }
        case .direct(let link): ZZReceiveBytes(link) { received($0, $1, $2) }
        }
    }

    func cancel() {
        switch self {
        case .network(let link): link.cancel()
        case .direct(let link): nw_connection_cancel(link)
        }
    }
}

nonisolated final class ProxyLink: @unchecked Sendable {
    private let connection: ProxySocket
    private let queue: DispatchQueue
    /// Bytes read past what a caller asked for.
    private var buffer = Data()

    init(_ connection: NWConnection, queue: DispatchQueue) {
        self.connection = .network(connection)
        self.queue = queue
    }

    init?(direct host: String, port: NWEndpoint.Port, tlsName: String? = nil, privacy: nw_privacy_context_t? = nil, queue: DispatchQueue) {
        guard !host.isEmpty, !host.utf8.contains(0), tlsName?.utf8.contains(0) != true,
              let link = ZZDirectConnection(host, port.rawValue, tlsName, privacy) else { return nil }
        self.connection = .direct(link)
        self.queue = queue
    }

    /// Ends an open still under way with an error; called on `queue`.
    private var giveUp: ((Error) -> Void)?

    func open(timeout: TimeInterval) async throws {
        let once = ProxyOnce()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            giveUp = { [connection] error in
                guard once.claim() else { return }
                connection.cancel()
                continuation.resume(throwing: error)
            }
            connection.start(on: queue) { [connection] error in
                guard once.claim() else {
                    if error != nil { connection.cancel() }
                    return
                }
                if let error {
                    connection.cancel()
                    continuation.resume(throwing: error)
                } else { continuation.resume() }
            }
            queue.asyncAfter(deadline: .now() + timeout) { [connection] in
                guard once.claim() else { return }
                connection.cancel()
                continuation.resume(throwing: POSIXError(.ETIMEDOUT))
            }
        }
    }

    /// Whether the connection is still looking up its name: its remote end is a name, not yet an address.
    var isLookingUp: Bool { remoteAddress == nil }

    var remoteAddress: String? { connection.remoteAddress }

    /// How many times an open connection's network came or went.
    private var viabilityTurn = 0

    /// Once open: ends the connection when it has had no network for `grace` seconds. After a move to another network
    /// one can stay open with nothing arriving, and the page behind it would wait on it.
    func endWhenNotViable(for grace: TimeInterval = 2) {
        connection.watchViability { [weak self] viable in self?.viabilityChanged(viable, grace: grace) }
    }

    /// Called on `queue`.
    func viabilityChanged(_ viable: Bool, grace: TimeInterval) {
        viabilityTurn += 1
        guard !viable else { return }
        let turn = viabilityTurn
        queue.asyncAfter(deadline: .now() + grace) { [weak self] in
            guard let self, self.viabilityTurn == turn else { return }
            self.connection.cancel()
        }
    }

    /// Fails `open` with `error` if it hasn't finished yet.
    func abandon(_ error: Error) {
        queue.async { self.giveUp?(error) }
    }

    func send(_ data: Data) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(data) { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            }
        }
    }

    /// Closes the sending side.
    func finish() {
        connection.send(nil) { _ in }
    }

    /// The next bytes, and whether the other side is done sending.
    func receive() async throws -> (Data?, Bool) {
        if !buffer.isEmpty {
            let data = buffer
            buffer = Data()
            return (data, false)
        }
        return try await receiveMore()
    }

    /// Exactly `count` bytes.
    func read(_ count: Int) async throws -> Data {
        while buffer.count < count {
            let (data, done) = try await receiveMore()
            if let data { buffer += data }
            if done && buffer.count < count { throw TunnelError("the connection closed early") }
        }
        let data = buffer.prefix(count)
        buffer = Data(buffer.dropFirst(count))
        return Data(data)
    }

    /// An HTTP head (up to its blank line), and the bytes after it.
    func readHead() async throws -> (String, Data) {
        let end = Data("\r\n\r\n".utf8)
        while true {
            if let range = buffer.range(of: end) {
                let head = String(decoding: buffer[..<range.lowerBound], as: UTF8.self)
                let rest = Data(buffer[range.upperBound...])
                buffer = Data()
                return (head, rest)
            }
            guard buffer.count < 32_768 else { throw TunnelError("the request head is too long") }
            let (data, done) = try await receiveMore()
            if let data { buffer += data }
            if done && buffer.range(of: end) == nil { throw TunnelError("the connection closed early") }
        }
    }

    private func receiveMore() async throws -> (Data?, Bool) {
        try await withCheckedThrowingContinuation { continuation in
            connection.receive { data, done, error in
                if let error, data == nil { continuation.resume(throwing: error) } else { continuation.resume(returning: (data, done)) }
            }
        }
    }

    func cancel() {
        connection.cancel()
    }
}
