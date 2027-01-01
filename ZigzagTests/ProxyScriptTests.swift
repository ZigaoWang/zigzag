import Foundation
import Network
import Testing
import WebKit
@testable import Zigzag

/// Extensions' PAC scripts (#701): run off the main thread, answers read as Chrome reads them.
struct ProxyScriptTests {
    private func hops(_ script: String, url: String = "https://a.example/", host: String = "a.example") async -> Result<[ProxyHop], ProxyFailure> {
        await ProxyScript(source: script).hops(url: url, host: host)
    }

    @Test func answersReadAsChromeReadsThem() {
        #expect(ProxyScript.parse("PROXY p.example:8080; SOCKS5 127.0.0.1:1080; HTTPS s.example; SOCKS q.example:9; DIRECT") == [
            .http(host: "p.example", port: 8080), .socks5(host: "127.0.0.1", port: 1080), .https(host: "s.example", port: 443),
            .socks4(host: "q.example", port: 9), .direct,
        ])
        #expect(ProxyScript.parse("PROXY [::1]:3128") == [.http(host: "::1", port: 3128)])
        #expect(ProxyScript.parse("proxy p.example") == [.http(host: "p.example", port: 80)])
        // Nothing readable is DIRECT, as in Chrome.
        #expect(ProxyScript.parse("") == [.direct])
        #expect(ProxyScript.parse("QUIC q.example:443; PROXY") == [.direct])
    }

    @Test func theStandardHelpersAnswer() async throws {
        let script = """
        function FindProxyForURL(url, host) {
          var checks = [
            isPlainHostName('intranet'), !isPlainHostName('a.example'), dnsDomainIs('www.example.com', '.example.com'),
            !dnsDomainIs('example.org', '.example.com'), dnsDomainLevels('a.b.example') == 2, shExpMatch(url, '*://*.example/*'),
            !shExpMatch('http://x.org/', '*.example*'), localHostOrDomainIs('www', 'www.example.com'),
            isInNet('10.1.2.3', '10.0.0.0', '255.0.0.0'), !isInNet('11.1.2.3', '10.0.0.0', '255.0.0.0'),
            isInNet('127.0.0.1', '127.0.0.0', '255.0.0.0'), dnsResolve('127.0.0.1') == '127.0.0.1', isResolvable('localhost'),
            typeof myIpAddress() == 'string', typeof weekdayRange('MON', 'SUN') == 'boolean', dateRange('JAN', 'DEC'),
            typeof timeRange(0, 23) == 'boolean',
          ];
          var failed = checks.indexOf(false);
          return failed == -1 ? 'DIRECT' : 'PROXY failed-' + failed + ':1';
        }
        """
        #expect(try await hops(script, url: "https://a.example/", host: "a.example").get() == [.direct])
    }

    /// A script that guards a helper only some browsers define and lists HTTPS proxies, as Browsec's does.
    @Test func aGuardedChromeOnlyHelperStillRoutesBrowsecLikeScripts() async throws {
        let script = #"""
        function FindProxyForURL(url, host) {
          host = host.toLowerCase();
          const directCondition = (() => {
            if (isPlainHostName(host)) return true;
            if (typeof isInNetEx !== 'undefined') {
              if (isInNetEx(host, 'fc00::/7') || isInNetEx(host, 'fe80::/10')) return true;
            }
            if (!/^\d{1,3}(\.\d{1,3}){3}$/.test(host)) return false;
            return isInNet(host, '192.168.0.0', '255.255.0.0');
          })();
          if (directCondition) return 'DIRECT';
          return 'HTTPS us1.proxy.example:443; HTTPS us2.proxy.example:8443';
        }
        """#
        #expect(try await hops(script, url: "https://universalcinemas.com/browsing/", host: "universalcinemas.com").get() == [
            .https(host: "us1.proxy.example", port: 443), .https(host: "us2.proxy.example", port: 8443),
        ])
        #expect(try await hops(script, url: "https://192.168.1.5/", host: "192.168.1.5").get() == [.direct])
        #expect(try await hops(script, url: "http://intranet/", host: "intranet").get() == [.direct])
    }

    @Test func aScriptErrorIsReportedWithItsLine() async {
        #expect(await hops("function FindProxyForURL(url, host) {\n  return missing(host);\n}") ==
                .failure(.script("line: 2: Uncaught ReferenceError: Can't find variable: missing")))
        #expect(await hops("function FindProxyForURL(url, host) { return 7; }") == .failure(.script("FindProxyForURL() did not return a string.")))
        #expect(await hops("var nothing = 1;") == .failure(.script("FindProxyForURL() is undefined")))
        guard case .failure(let failure) = await hops("function FindProxyForURL( {") else { Issue.record("compiled"); return }
        #expect(failure.error == "net::ERR_PAC_SCRIPT_FAILED" && !failure.fatal && failure.details.hasPrefix("line: 1: Uncaught SyntaxError"))
    }

    /// A script that never returns is stopped at its time limit; the main thread keeps running meanwhile, and the
    /// next address is answered.
    @Test @MainActor func aScriptThatNeverReturnsIsStoppedOffTheMainThread() async throws {
        let script = ProxyScript(source: "function FindProxyForURL(url, host) { if (host == 'loop.example') { for (;;) {} } return 'DIRECT'; }")
        var ticks = 0
        let ticker = Task { @MainActor in
            while !Task.isCancelled { ticks += 1; try? await Task.sleep(for: .milliseconds(50)) }
        }
        let started = Date()
        let result = await script.hops(url: "https://loop.example/", host: "loop.example")
        ticker.cancel()
        let elapsed = Date().timeIntervalSince(started)
        #expect(elapsed < ProxyScript.timeLimit + 1.5)
        #expect(ticks >= Int(elapsed * 10))
        guard case .failure(let failure) = result else { Issue.record("answered \(result)"); return }
        #expect(failure.error == "net::ERR_PAC_SCRIPT_FAILED")
        #expect(try await script.hops(url: "https://fine.example/", host: "fine.example").get() == [.direct])
    }

    /// A name lookup that hangs is null after a second, and calls waiting behind it still get their answers.
    @Test func aSlowLookupIsNullAndDoesntFailTheCallsBehindIt() async throws {
        let source = "function FindProxyForURL(url, host) { return isInNet(host, '10.0.0.0', '255.0.0.0') ? 'PROXY p.example:1' : 'DIRECT'; }"
        let script = ProxyScript(source: source) { host, _ in
            if host.hasPrefix("slow") { Thread.sleep(forTimeInterval: 4) }
            return ["10.0.0.1"]
        }
        let started = Date()
        async let one = script.hops(url: "https://slow1.example/", host: "slow1.example")
        async let two = script.hops(url: "https://slow2.example/", host: "slow2.example")
        async let three = script.hops(url: "https://fast.example/", host: "fast.example")
        let answers = await [one, two, three]
        #expect(Date().timeIntervalSince(started) < 3 * ProxyScript.lookupLimit + 1.5)
        #expect(try answers[0].get() == [.direct] && answers[1].get() == [.direct])
        #expect(try answers[2].get() == [.http(host: "p.example", port: 1)])
    }

    @Test func answersAreKeptPerAddress() async throws {
        let script = ProxyScript(source: "var n = 0; function FindProxyForURL(url, host) { n++; return 'PROXY p' + n + '.example:1'; }")
        let first = try await script.hops(url: "https://a.example/", host: "a.example").get()
        #expect(try await script.hops(url: "https://a.example/", host: "a.example").get() == first)
        #expect(script.cachedHops(url: "https://a.example/", host: "a.example") == first)
        #expect(try await script.hops(url: "https://b.example/", host: "b.example").get() != first)
    }
}

/// The loopback proxy that runs the script, with real local proxies and a site (#701).
@MainActor
@Suite(.serialized)
struct ProxyTunnelTests {
    /// A SOCKS5 proxy without sign-in that is also the site: it answers the request with a page titled "socks".
    nonisolated final class LocalSocks: @unchecked Sendable {
        private let listener: NWListener
        private let queue = DispatchQueue(label: "zigzag-test-socks")
        private let lock = NSLock()
        private var seen: [String] = []
        private(set) var port = 0

        init() async throws {
            let listener = try NWListener(using: .tcp, on: .any)
            self.listener = listener
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else { return }
                connection.start(queue: self.queue)
                let link = ProxyLink(connection, queue: self.queue)
                Task.detached { await self.serve(link) }
            }
            let ready = AsyncStream<Int> { continuation in
                listener.stateUpdateHandler = { [listener] state in
                    if case .ready = state { continuation.yield(Int(listener.port?.rawValue ?? 0)); continuation.finish() }
                    if case .failed = state { continuation.yield(0); continuation.finish() }
                }
            }
            listener.start(queue: queue)
            for await given in ready { port = given }
            guard port > 0 else { throw URLError(.cannotConnectToHost) }
        }

        /// The host:port of every tunnel it was asked for.
        var targets: [String] { lock.withLock { seen } }

        func stop() { listener.cancel() }

        private func serve(_ link: ProxyLink) async {
            defer { link.cancel() }
            guard (try? await link.read(3)) == Data([5, 1, 0]) else { return }
            try? await link.send(Data([5, 0]))
            guard let request = try? await link.read(4) else { return }
            let target: String
            switch request[3] {
            case 1: guard let raw = try? await link.read(4), let address = IPv4Address(raw) else { return }; target = "\(address)"
            case 4: guard let raw = try? await link.read(16), let address = IPv6Address(raw) else { return }; target = "[\(address)]"
            case 3:
                guard let length = try? await link.read(1), let name = try? await link.read(Int(length[0])) else { return }
                target = String(decoding: name, as: UTF8.self)
            default: return
            }
            guard let port = try? await link.read(2) else { return }
            lock.withLock { seen.append("\(target):\(Int(port[0]) << 8 | Int(port[1]))") }
            try? await link.send(Data([5, 0, 0, 1, 0, 0, 0, 0, 0, 0]))
            guard (try? await link.readHead()) != nil else { return }
            let body = "<!doctype html><title>socks</title>"
            try? await link.send(Data("HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)".utf8))
        }
    }

    /// Serves a PAC script over HTTP, answering 503 to the first `failing` requests, and sends /old on to /proxy.pac.
    nonisolated final class PacServer: @unchecked Sendable {
        private let listener: NWListener
        private let queue = DispatchQueue(label: "zigzag-test-pac")
        private let lock = NSLock()
        private var served = 0
        private let failing: Int
        private let script: String
        private(set) var port = 0

        init(script: String, failing: Int) async throws {
            self.script = script
            self.failing = failing
            let listener = try NWListener(using: .tcp, on: .any)
            self.listener = listener
            listener.newConnectionHandler = { [weak self] connection in
                guard let self else { return }
                connection.start(queue: self.queue)
                let link = ProxyLink(connection, queue: self.queue)
                Task.detached { await self.serve(link) }
            }
            let ready = AsyncStream<Int> { continuation in
                listener.stateUpdateHandler = { [listener] state in
                    if case .ready = state { continuation.yield(Int(listener.port?.rawValue ?? 0)); continuation.finish() }
                    if case .failed = state { continuation.yield(0); continuation.finish() }
                }
            }
            listener.start(queue: queue)
            for await given in ready { port = given }
            guard port > 0 else { throw URLError(.cannotConnectToHost) }
        }

        var requests: Int { lock.withLock { served } }
        private var asked: [String] = []
        /// Each request's first line.
        var lines: [String] { lock.withLock { asked } }

        func stop() { listener.cancel() }

        private func serve(_ link: ProxyLink) async {
            defer { link.cancel() }
            guard let (head, _) = try? await link.readHead() else { return }
            if head.hasPrefix("GET /old ") {
                try? await link.send(Data("HTTP/1.1 302 Found\r\nLocation: /proxy.pac?v=2\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8))
                return
            }
            let count = lock.withLock { served += 1; asked.append(head.components(separatedBy: "\r\n")[0]); return served }
            let reply = count <= failing ? "HTTP/1.1 503 Busy\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                : "HTTP/1.1 200 OK\r\nContent-Type: application/x-ns-proxy-autoconfig\r\nContent-Length: \(script.utf8.count)\r\nConnection: close\r\n\r\n\(script)"
            try? await link.send(Data(reply.utf8))
        }
    }

    nonisolated final class Failures: @unchecked Sendable {
        private let lock = NSLock()
        private var list: [ProxyFailure] = []
        func add(_ failure: ProxyFailure) { lock.withLock { list.append(failure) } }
        var all: [ProxyFailure] { lock.withLock { list } }
    }

    /// A request for http://target/ through the tunnel, as WebKit makes it: the tunnel's status line, and the site's
    /// answer when the tunnel opened.
    /// `eager`: the page's request goes with the CONNECT, before the tunnel answers.
    nonisolated private func fetch(_ target: String, through tunnel: ProxyTunnel, signedIn: Bool = true, eager: Bool = false) async throws -> (String, String) {
        let link = ProxyLink(NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(tunnel.port))!, using: .tcp), queue: DispatchQueue(label: "zigzag-test-client"))
        defer { link.cancel() }
        try await link.open(timeout: 5)
        let auth = signedIn ? "Proxy-Authorization: Basic \(Data("\(tunnel.username):\(tunnel.password)".utf8).base64EncodedString())\r\n" : ""
        let get = "GET / HTTP/1.1\r\nHost: \(target)\r\nConnection: close\r\n\r\n"
        try await link.send(Data(("CONNECT \(target) HTTP/1.1\r\nHost: \(target)\r\n\(auth)\r\n" + (eager ? get : "")).utf8))
        let (head, early) = try await link.readHead()
        let status = head.components(separatedBy: "\r\n").first ?? ""
        guard status.contains(" 200 ") else { return (status, "") }
        if !eager { try await link.send(Data(get.utf8)) }
        var page = early
        while true {
            guard let (data, done) = try? await link.receive() else { break }
            if let data { page += data }
            if done || data == nil { break }
        }
        return (status, String(decoding: page, as: UTF8.self))
    }

    @Test func eachHostGoesWhereTheScriptSays() async throws {
        let a = try await ProfileProxyTests.LocalProxy(), b = try await ProfileProxyTests.LocalProxy()
        let socks = try await LocalSocks(), site = try await ProfileProxyTests.LocalProxy()
        defer { a.stop(); b.stop(); socks.stop(); site.stop() }
        let script = """
        function FindProxyForURL(url, host) {
          if (host == 'a.zigzag-test.invalid') return 'PROXY 127.0.0.1:\(a.port)';
          if (host == 'b.zigzag-test.invalid') return 'PROXY 127.0.0.1:\(b.port)';
          if (host == 's.zigzag-test.invalid') return 'SOCKS5 127.0.0.1:\(socks.port)';
          if (host == 'f.zigzag-test.invalid') return 'PROXY 127.0.0.1:9; PROXY 127.0.0.1:\(b.port)';
          return 'DIRECT';
        }
        """
        let failures = Failures()
        let tunnel = try ProxyTunnel(source: PacSource(data: script, url: nil, mandatory: false), onFailure: { failures.add($0) })
        defer { tunnel.stop() }

        #expect(try await fetch("a.zigzag-test.invalid:80", through: tunnel).1.contains("<title>through</title>"))
        #expect(a.requests.contains("CONNECT a.zigzag-test.invalid:80 HTTP/1.1") && !b.requests.contains { $0.contains("a.zigzag-test") })
        #expect(try await fetch("b.zigzag-test.invalid:80", through: tunnel).1.contains("<title>through</title>"))
        #expect(b.requests.contains("CONNECT b.zigzag-test.invalid:80 HTTP/1.1") && !a.requests.contains { $0.contains("b.zigzag-test") })
        #expect(try await fetch("s.zigzag-test.invalid:80", through: tunnel).1.contains("<title>socks</title>"))
        #expect(socks.targets == ["s.zigzag-test.invalid:80"])
        // A proxy that's down: the next in the list carries it.
        #expect(try await fetch("f.zigzag-test.invalid:80", through: tunnel).1.contains("<title>through</title>"))
        #expect(b.requests.contains("CONNECT f.zigzag-test.invalid:80 HTTP/1.1"))
        // DIRECT: straight to the site, no proxy hears of it.
        let before = a.requests.count + b.requests.count
        #expect(try await fetch("127.0.0.1:\(site.port)", through: tunnel).1.contains("<title>through</title>"))
        #expect(site.requests == ["GET / HTTP/1.1"])
        #expect(a.requests.count + b.requests.count == before)
        #expect(failures.all.map(\.error) == [])
        // Without Zigzag's password, nothing.
        #expect(try await fetch("127.0.0.1:\(site.port)", through: tunnel, signedIn: false).0.contains(" 407 "))
    }

    @Test func aFailingScriptGoesDirectUnlessMandatoryAndIsReported() async throws {
        let site = try await ProfileProxyTests.LocalProxy()
        defer { site.stop() }
        let broken = "function FindProxyForURL(url, host) { return nope(); }"
        let failures = Failures()
        let tunnel = try ProxyTunnel(source: PacSource(data: broken, url: nil, mandatory: false), onFailure: { failures.add($0) }, bypassingLoopback: false)
        defer { tunnel.stop() }
        #expect(try await fetch("127.0.0.1:\(site.port)", through: tunnel).1.contains("<title>through</title>"))
        #expect(failures.all == [.script("line: 1: Uncaught ReferenceError: Can't find variable: nope")])

        tunnel.use(PacSource(data: broken, url: nil, mandatory: true))
        #expect(try await fetch("127.0.0.1:\(site.port)", through: tunnel).0.contains(" 502 "))
        #expect(site.requests.count == 1)

        // Every proxy down: the page fails, and that's reported as Chrome reports it.
        tunnel.use(PacSource(data: "function FindProxyForURL() { return 'PROXY 127.0.0.1:9'; }", url: nil, mandatory: false))
        #expect(try await fetch("x.zigzag-test.invalid:80", through: tunnel).0.contains(" 502 "))
        #expect(failures.all.last.map { $0.error == "net::ERR_PROXY_CONNECTION_FAILED" && $0.fatal } == true)
    }

    /// A proxy that opens the tunnel and then drops it: the page's connection ends there, the proxy isn't marked
    /// as down, and the next one in the list never hears of it.
    @Test func aTunnelThatDropsAfterOpeningIsNotRetried() async throws {
        let a = try await ProfileProxyTests.LocalProxy(failing: .dropsAfterTunnel), b = try await ProfileProxyTests.LocalProxy()
        defer { a.stop(); b.stop() }
        let script = "function FindProxyForURL() { return 'PROXY 127.0.0.1:\(a.port); PROXY 127.0.0.1:\(b.port); DIRECT'; }"
        let tunnel = try ProxyTunnel(source: PacSource(data: script, url: nil, mandatory: false))
        defer { tunnel.stop() }
        let (status, page) = try await fetch("d.zigzag-test.invalid:80", through: tunnel, eager: true)
        #expect(status.contains(" 200 ") && !page.contains("through"))
        #expect(a.requests == ["CONNECT d.zigzag-test.invalid:80 HTTP/1.1"])
        #expect(b.requests.isEmpty)
        #expect(tunnel.debugBadHops.isEmpty)
    }

    /// A proxy that answers but won't open the tunnel isn't down: it stays first, and the next isn't tried.
    @Test func aProxyThatRefusesTheSiteIsNotMarkedDown() async throws {
        let a = try await ProfileProxyTests.LocalProxy(failing: .refusesTunnel), b = try await ProfileProxyTests.LocalProxy()
        defer { a.stop(); b.stop() }
        let script = "function FindProxyForURL() { return 'PROXY 127.0.0.1:\(a.port); PROXY 127.0.0.1:\(b.port)'; }"
        let failures = Failures()
        let tunnel = try ProxyTunnel(source: PacSource(data: script, url: nil, mandatory: false), onFailure: { failures.add($0) })
        defer { tunnel.stop() }
        #expect(try await fetch("r.zigzag-test.invalid:80", through: tunnel).0.contains(" 502 "))
        #expect(b.requests.isEmpty && tunnel.debugBadHops.isEmpty)
        #expect(failures.all.map(\.error) == ["net::ERR_TUNNEL_CONNECTION_FAILED"])
        // A proxy that can't be reached is.
        let down = "function FindProxyForURL() { return 'PROXY 127.0.0.1:9; PROXY 127.0.0.1:\(b.port)'; }"
        tunnel.use(PacSource(data: down, url: nil, mandatory: false))
        #expect(try await fetch("r.zigzag-test.invalid:80", through: tunnel).1.contains("<title>through</title>"))
        #expect(tunnel.debugBadHops == [.http(host: "127.0.0.1", port: 9)])
    }

    /// A proxy the script names that wants a sign-in: the extension is asked, and its answer is sent. With no answer
    /// the page fails, and the proxy isn't marked as down.
    @Test func aProxyThatWantsASignInIsAskedAbout() async throws {
        let a = try await ProfileProxyTests.LocalProxy(failing: .wantsPassword)
        defer { a.stop() }
        let script = "function FindProxyForURL() { return 'PROXY 127.0.0.1:\(a.port)'; }"
        let asked = ProxyBox<ProxyServer>()
        let holder = ProxyBox<ProxyTunnel>()
        let tunnel = try ProxyTunnel(source: PacSource(data: script, url: nil, mandatory: false), onSignIn: { server in
            _ = asked.set(server)
            holder.value?.setSignIn(server, username: "me", password: "secret")
        })
        _ = holder.set(tunnel)
        defer { tunnel.stop() }
        #expect(try await fetch("p.zigzag-test.invalid:80", through: tunnel).1.contains("<title>through</title>"))
        #expect(asked.value == ProxyServer(kind: .http, host: "127.0.0.1", port: a.port))
        #expect(a.requests.filter { $0.hasPrefix("CONNECT ") }.count == 2)

        let b = try await ProfileProxyTests.LocalProxy(failing: .wantsPassword)
        defer { b.stop() }
        let unanswered = try ProxyTunnel(source: PacSource(data: "function FindProxyForURL() { return 'PROXY 127.0.0.1:\(b.port)'; }", url: nil, mandatory: false))
        defer { unanswered.stop() }
        #expect(try await fetch("p.zigzag-test.invalid:80", through: unanswered).0.contains(" 502 "))
        #expect(unanswered.debugBadHops.isEmpty)
    }

    /// A script at a URL that fails to load is fetched again after a wait, and then used.
    @Test func aScriptThatFailedToFetchIsFetchedAgain() async throws {
        let a = try await ProfileProxyTests.LocalProxy(), site = try await ProfileProxyTests.LocalProxy()
        defer { a.stop(); site.stop() }
        let pac = try await PacServer(script: "function FindProxyForURL(url, host) { return host == '127.0.0.1' ? 'DIRECT' : 'PROXY 127.0.0.1:\(a.port)'; }", failing: 1)
        defer { pac.stop() }
        let failures = Failures()
        let url = try #require(URL(string: "http://127.0.0.1:\(pac.port)/proxy.pac"))
        let tunnel = try ProxyTunnel(source: PacSource(data: nil, url: url, mandatory: false), onFailure: { failures.add($0) }, retryDelay: 0.5,
                                     bypassingLoopback: false)
        defer { tunnel.stop() }
        #expect(try await fetch("127.0.0.1:\(site.port)", through: tunnel).1.contains("<title>through</title>"))
        #expect(failures.all.map(\.details) == ["Couldn't fetch the PAC script: HTTP 503"])
        // Within the wait: not fetched again.
        _ = try await fetch("127.0.0.1:\(site.port)", through: tunnel)
        #expect(pac.requests == 1)
        try await Task.sleep(for: .milliseconds(700))
        #expect(try await fetch("u.zigzag-test.invalid:80", through: tunnel).1.contains("<title>through</title>"))
        #expect(pac.requests == 2 && a.requests.contains("CONNECT u.zigzag-test.invalid:80 HTTP/1.1"))
    }

    /// A connection that sends nothing is closed after the time limit, and past the cap new ones are closed at once.
    @Test func idleAndExtraConnectionsAreClosed() async throws {
        let site = try await ProfileProxyTests.LocalProxy()
        defer { site.stop() }
        let tunnel = try ProxyTunnel(source: PacSource(data: "function FindProxyForURL() { return 'DIRECT'; }", url: nil, mandatory: false),
                                     headTimeLimit: 1, maxConnections: 2)
        defer { tunnel.stop() }
        let queue = DispatchQueue(label: "zigzag-test-idle")
        func connect() async throws -> ProxyLink {
            let link = ProxyLink(NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(tunnel.port))!, using: .tcp), queue: queue)
            try await link.open(timeout: 5)
            return link
        }
        /// Seconds until the tunnel closes the link.
        func closed(_ link: ProxyLink) async -> TimeInterval {
            let started = Date()
            while let (data, done) = try? await link.receive(), !done, data?.isEmpty == false {}
            return Date().timeIntervalSince(started)
        }
        let first = try await connect(), second = try await connect()
        defer { first.cancel(); second.cancel() }
        try await Task.sleep(for: .milliseconds(100))
        let third = try await connect()
        defer { third.cancel() }
        #expect(await closed(third) < 0.5)
        let idle = await closed(first)
        #expect(idle > 0.5 && idle < 2)
        _ = await closed(second)
        #expect(try await fetch("127.0.0.1:\(site.port)", through: tunnel).1.contains("<title>through</title>"))
    }

    /// Loopback goes directly, whatever the script says, as in Chrome.
    @Test func loopbackGoesDirectly() async throws {
        let site = try await ProfileProxyTests.LocalProxy()
        defer { site.stop() }
        let tunnel = try ProxyTunnel(source: PacSource(data: "function FindProxyForURL() { return 'PROXY 127.0.0.1:9'; }", url: nil, mandatory: true))
        defer { tunnel.stop() }
        #expect(try await fetch("127.0.0.1:\(site.port)", through: tunnel).1.contains("<title>through</title>"))
        #expect(tunnel.debugBadHops.isEmpty)
        for host in ["localhost", "app.localhost", "127.0.0.1", "127.8.9.10", "::1", "[::1]", "::ffff:127.0.0.1"] {
            #expect(ProxyTunnel.isLoopback(host), "\(host)")
        }
        for host in ["localhost.example", "128.0.0.1", "10.0.0.1", "::2", "example.com"] {
            #expect(!ProxyTunnel.isLoopback(host), "\(host)")
        }
    }

    /// A script at a URL over 8 MB is refused, and pages go directly.
    @Test func aScriptOverTheLimitIsRefused() async throws {
        let site = try await ProfileProxyTests.LocalProxy()
        defer { site.stop() }
        let large = "function FindProxyForURL() { return 'PROXY 127.0.0.1:9'; }\n//" + String(repeating: "x", count: ProxyTunnel.maxScriptSize)
        let pac = try await PacServer(script: large, failing: 0)
        defer { pac.stop() }
        let failures = Failures()
        let url = try #require(URL(string: "http://127.0.0.1:\(pac.port)/proxy.pac"))
        let tunnel = try ProxyTunnel(source: PacSource(data: nil, url: url, mandatory: false), onFailure: { failures.add($0) }, bypassingLoopback: false)
        defer { tunnel.stop() }
        #expect(try await fetch("127.0.0.1:\(site.port)", through: tunnel).1.contains("<title>through</title>"))
        #expect(failures.all.map(\.details) == ["The PAC script is over 8 MB"])
    }

    /// A SOCKS5 proxy is given an address as an address, IPv4 or IPv6, and a name as a name.
    @Test func socks5GetsAddressesAsAddresses() async throws {
        let socks = try await LocalSocks()
        defer { socks.stop() }
        let tunnel = try ProxyTunnel(source: PacSource(data: "function FindProxyForURL() { return 'SOCKS5 127.0.0.1:\(socks.port)'; }", url: nil, mandatory: false),
                                     bypassingLoopback: false)
        defer { tunnel.stop() }
        for target in ["[2001:db8::1]:80", "192.0.2.1:80", "n.zigzag-test.invalid:80"] {
            #expect(try await fetch(target, through: tunnel).1.contains("<title>socks</title>"))
        }
        #expect(socks.targets == ["[2001:db8::1]:80", "192.0.2.1:80", "n.zigzag-test.invalid:80"])
    }

    @Test func aScriptFetchedFromAURLRuns() async throws {
        let a = try await ProfileProxyTests.LocalProxy()
        defer { a.stop() }
        let script = "function FindProxyForURL(url, host) { return 'PROXY 127.0.0.1:\(a.port)'; }"
        let url = try #require(URL(string: "data:application/x-ns-proxy-autoconfig;base64," + Data(script.utf8).base64EncodedString()))
        let tunnel = try ProxyTunnel(source: PacSource(data: nil, url: url, mandatory: false))
        defer { tunnel.stop() }
        #expect(try await fetch("u.zigzag-test.invalid:80", through: tunnel).1.contains("<title>through</title>"))
        #expect(a.requests.contains("CONNECT u.zigzag-test.invalid:80 HTTP/1.1"))
    }

    /// A script at a plain http address, which the app's own rules keep URLSession from, is read whole and as it is, a
    /// redirect followed; an answer that isn't one, or is cut short, is a failure.
    @Test func aScriptAtAPlainHTTPAddressIsRead() async throws {
        let script = "function FindProxyForURL() { return 'DIRECT'; } // é"
        let pac = try await PacServer(script: script, failing: 0), busy = try await PacServer(script: script, failing: 1)
        defer { pac.stop(); busy.stop() }
        let old = try #require(URL(string: "http://127.0.0.1:\(pac.port)/old"))
        guard case .moved(let next) = try await ProxyTunnel.plainAnswer(from: old) else { Issue.record("not sent on"); return }
        #expect(next.absoluteString == "http://127.0.0.1:\(pac.port)/proxy.pac?v=2")
        #expect(try await ProxyTunnel.plainAnswer(from: next) == .body(Data(script.utf8)))
        #expect(pac.lines == ["GET /proxy.pac?v=2 HTTP/1.0"])
        await #expect(throws: ProxyFailure.script("Couldn't fetch the PAC script: HTTP 503")) {
            try await ProxyTunnel.plainAnswer(from: URL(string: "http://127.0.0.1:\(busy.port)/")!)
        }
        // From the start, through the tunnel.
        let a = try await ProfileProxyTests.LocalProxy()
        defer { a.stop() }
        let routed = try await PacServer(script: "function FindProxyForURL() { return 'PROXY 127.0.0.1:\(a.port)'; }", failing: 0)
        defer { routed.stop() }
        let tunnel = try ProxyTunnel(source: PacSource(data: nil, url: URL(string: "http://127.0.0.1:\(routed.port)/old"), mandatory: false))
        defer { tunnel.stop() }
        #expect(try await fetch("u.zigzag-test.invalid:80", through: tunnel).1.contains("<title>through</title>"))
        #expect(a.requests.contains("CONNECT u.zigzag-test.invalid:80 HTTP/1.1"))
    }

    /// A proxy that couldn't be reached is tried first again once the network changed, as after waking the Mac.
    @Test func aNetworkChangeGivesAProxyAnotherChance() async throws {
        let b = try await ProfileProxyTests.LocalProxy()
        defer { b.stop() }
        let script = "function FindProxyForURL() { return 'PROXY 127.0.0.1:9; PROXY 127.0.0.1:\(b.port)'; }"
        let tunnel = try ProxyTunnel(source: PacSource(data: script, url: nil, mandatory: false))
        defer { tunnel.stop() }
        #expect(try await fetch("n.zigzag-test.invalid:80", through: tunnel).1.contains("<title>through</title>"))
        #expect(tunnel.debugBadHops == [.http(host: "127.0.0.1", port: 9)])
        tunnel.debugNetworkChanged()
        #expect(tunnel.debugBadHops.isEmpty)
    }

    @Test func directExchangesBytesWithTheResolvedPeer() async throws {
        let site = try await PacServer(script: "", failing: 0)
        defer { site.stop() }
        let port = try #require(NWEndpoint.Port(rawValue: UInt16(site.port)))
        let queue = DispatchQueue(label: "zigzag-test-direct")
        #expect(ProxyLink(direct: "127.0.0.1\0.invalid", port: port, queue: queue) == nil)
        let link = try #require(ProxyLink(direct: "127.0.0.1", port: port, queue: queue))
        defer { link.cancel() }
        try await link.open(timeout: 5)
        #expect(link.remoteAddress == "127.0.0.1")
        try await link.send(Data("GET / HTTP/1.0\r\n\r\n".utf8))
        #expect(try await link.readHead().0.hasPrefix("HTTP/1.1 200 OK"))
        link.cancel()
        await #expect(throws: (any Error).self) { try await link.send(Data([1])) }
    }

    @Test func encryptedResolversAcceptOnlyNumericBootstrapAddresses() throws {
        for resolver in [SecureDNSResolver.cloudflare, .google, .quad9] {
            _ = try resolver.privacyContext()
        }
        let invalid = SecureDNSResolver(url: SecureDNSResolver.google.url, addresses: ["dns.example"])
        #expect(throws: URLError.self) { _ = try invalid.privacyContext() }
    }

    /// A site's connection left without a network for a moment ends, so the page connects again; one whose network
    /// comes back in that time carries on.
    @Test func aConnectionWithoutANetworkEnds() async throws {
        let site = try await PacServer(script: "", failing: 0)
        defer { site.stop() }
        let queue = DispatchQueue(label: "zigzag-test-viability")
        func connect() async throws -> ProxyLink {
            let link = ProxyLink(NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(site.port))!, using: .tcp), queue: queue)
            try await link.open(timeout: 5)
            return link
        }
        let lost = try await connect(), back = try await connect()
        defer { back.cancel() }
        queue.sync { lost.viabilityChanged(false, grace: 0.2); back.viabilityChanged(false, grace: 0.2); back.viabilityChanged(true, grace: 0.2) }
        try await Task.sleep(for: .milliseconds(500))
        await #expect(throws: (any Error).self) { try await lost.send(Data("GET / HTTP/1.0\r\n\r\n".utf8)) }
        try await back.send(Data("GET / HTTP/1.0\r\n\r\n".utf8))
        #expect(try await back.readHead().0.hasPrefix("HTTP/1.1 200 OK"))
    }

    /// An extension's PAC script carries its profile's pages: each host through the proxy the script names, and
    /// a script error goes to the extension as proxy.onProxyError.
    @Test func anExtensionsScriptRoutesItsProfilesPages() async throws {
        let a = try await ProfileProxyTests.LocalProxy(), b = try await ProfileProxyTests.LocalProxy()
        defer { a.stop(); b.stop() }
        let work = try await ProfileProxyTests.Workspace()
        defer { work.cleanUp() }
        let proxy = work.profile.extensions.bridge.proxy
        let script = """
        function FindProxyForURL(url, host) {
          if (dnsDomainIs(host, '.a.zigzag-test.invalid')) return 'PROXY 127.0.0.1:\(a.port)';
          if (host == 'broken.zigzag-test.invalid') throw new Error('broken');
          return 'PROXY 127.0.0.1:\(b.port)';
        }
        """
        let value: [String: Any] = ["mode": "pac_script", "pacScript": ["data": script]]
        _ = try await proxy.call("settings.set", args: [["value": value]], extensionID: work.id)
        #expect(work.profile.store.proxyConfigurations.count == 1)
        #expect(Profiles.shared.default.store.proxyConfigurations.isEmpty)

        #expect(try await title(loading: URL(string: "http://www.a.zigzag-test.invalid/")!, in: work.profile.store) == "through")
        #expect(try await title(loading: URL(string: "http://other.zigzag-test.invalid/")!, in: work.profile.store) == "through")
        #expect(a.requests.contains { $0.contains("www.a.zigzag-test.invalid") } && !a.requests.contains { $0.contains("other.zigzag-test") })
        #expect(b.requests.contains { $0.contains("other.zigzag-test.invalid") } && !b.requests.contains { $0.contains("www.a.zigzag-test") })
        let name = work.profile.extensions.displayName(for: work.id)
        #expect(ProxyCheck.route(for: URL(string: "http://www.a.zigzag-test.invalid/")!, in: work.profile.store) == .fromExtension(name: name, server: "127.0.0.1:\(a.port)"))
        #expect(proxy.summary == "\(name), proxy script")

        _ = try await title(loading: URL(string: "http://broken.zigzag-test.invalid/")!, in: work.profile.store)
        #expect(proxy.debugReported.contains { $0.error == "net::ERR_PAC_SCRIPT_FAILED" && $0.details.contains("broken") })

        // Kept for the next launch, and gone with the extension.
        #expect(FileManager.default.fileExists(atPath: work.proxyFile.path))
        work.profile.installs.setEnabled(work.id, false)
        #expect(work.profile.store.proxyConfigurations.isEmpty)
    }

    /// The tunnel's listener stopping by itself: a new tunnel takes over and pages still go through the script.
    @Test func aStoppedTunnelIsReplaced() async throws {
        let a = try await ProfileProxyTests.LocalProxy()
        defer { a.stop() }
        let work = try await ProfileProxyTests.Workspace()
        defer { work.cleanUp() }
        let proxy = work.profile.extensions.bridge.proxy
        let value: [String: Any] = ["mode": "pac_script", "pacScript": ["data": "function FindProxyForURL() { return 'PROXY 127.0.0.1:\(a.port)'; }"]]
        _ = try await proxy.call("settings.set", args: [["value": value]], extensionID: work.id)
        let first = try #require(proxy.debugTunnel)
        first.debugFail()
        for _ in 0..<100 where proxy.debugTunnel === first { try await Task.sleep(for: .milliseconds(20)) }
        let second = try #require(proxy.debugTunnel)
        #expect(second !== first)
        #expect(try await title(loading: URL(string: "http://r.zigzag-test.invalid/")!, in: work.profile.store) == "through")
        #expect(a.requests.contains("CONNECT r.zigzag-test.invalid:80 HTTP/1.1"))
    }

    /// A set still checking its script when the extension sets something else, clears it or is turned off: the
    /// later change stands.
    @Test func aSetOvertakenWhileCheckingChangesNothing() async throws {
        let work = try await ProfileProxyTests.Workspace()
        defer { work.cleanUp() }
        let proxy = work.profile.extensions.bridge.proxy
        let slow: [String: Any] = ["mode": "pac_script", "pacScript": ["data": "var t = Date.now(); while (Date.now() - t < 600) {} function FindProxyForURL() { return 'DIRECT'; }"]]
        let fixed: [String: Any] = ["mode": "fixed_servers", "rules": ["singleProxy": ["host": "127.0.0.1", "port": 9]]]

        let overtaken = Task { _ = try await proxy.call("settings.set", args: [["value": slow]], extensionID: work.id) }
        try await Task.sleep(for: .milliseconds(150))
        _ = try await proxy.call("settings.set", args: [["value": fixed]], extensionID: work.id)
        try await overtaken.value
        #expect(proxy.summary?.contains("127.0.0.1:9") == true && proxy.debugTunnel == nil)

        let cleared = Task { _ = try await proxy.call("settings.set", args: [["value": slow]], extensionID: work.id) }
        try await Task.sleep(for: .milliseconds(150))
        _ = try await proxy.call("settings.clear", args: [[:]], extensionID: work.id)
        try await cleared.value
        #expect(work.profile.store.proxyConfigurations.isEmpty && proxy.debugTunnel == nil)

        let turnedOff = Task { _ = try await proxy.call("settings.set", args: [["value": slow]], extensionID: work.id) }
        try await Task.sleep(for: .milliseconds(150))
        work.profile.installs.setEnabled(work.id, false)
        try await turnedOff.value
        #expect(work.profile.store.proxyConfigurations.isEmpty && proxy.debugTunnel == nil)
    }

    /// A given script that doesn't load: the set fails with why, and the proxy set before stays.
    @Test func aScriptThatDoesntLoadKeepsTheProxyBefore() async throws {
        let work = try await ProfileProxyTests.Workspace()
        defer { work.cleanUp() }
        let proxy = work.profile.extensions.bridge.proxy
        let fixed: [String: Any] = ["mode": "fixed_servers", "rules": ["singleProxy": ["host": "127.0.0.1", "port": 9]]]
        _ = try await proxy.call("settings.set", args: [["value": fixed]], extensionID: work.id)
        let before = proxy.summary
        #expect(before?.contains("127.0.0.1:9") == true)
        let broken: [String: Any] = ["mode": "pac_script", "pacScript": ["data": "function FindProxyForURL( {"]]
        do {
            _ = try await proxy.call("settings.set", args: [["value": broken]], extensionID: work.id)
            Issue.record("a broken script was set")
        } catch let error as BridgeError {
            #expect(error.message.hasPrefix("The PAC script didn't load: line: 1: Uncaught SyntaxError"))
        }
        #expect(work.profile.store.proxyConfigurations.count == 1)
        #expect(proxy.summary == before)
    }

    private func title(loading url: URL, in store: WKWebsiteDataStore) async throws -> String? {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        let page = WKWebView(frame: .zero, configuration: configuration)
        page.load(URLRequest(url: url))
        for _ in 0..<200 where page.title != "through" {
            try await Task.sleep(for: .milliseconds(50))
            // WebKit can publish the title after progress reaches 1. Only stop early if no page arrived.
            if !page.isLoading, page.url == nil, page.estimatedProgress >= 1 { break }
        }
        return page.title
    }
}
