import Foundation
import Network
import Testing
import WebKit
@testable import Zigzag

/// How `chrome.proxy.settings.set` values read as the proxies WebKit takes.
@MainActor
struct ProxyRulesTests {
    private func fixed(_ rules: [String: Any]) throws -> ProxyRules.Parsed {
        try ProxyRules.parse(["mode": "fixed_servers", "rules": rules])
    }

    @Test func singleProxyAsFoxyProxySetsIt() throws {
        let parsed = try fixed(["singleProxy": ["scheme": "http", "host": "proxy.example.net", "port": 3128], "bypassList": ["localhost", "*.corp.example"]])
        #expect(parsed == .fixed(ProxyServer(kind: .http, host: "proxy.example.net", port: 3128), excluded: ["localhost", "127.0.0.1", "::1", "corp.example"]))
    }

    @Test func schemesMapToWebKitsProxies() throws {
        #expect(try ProxyRules.server(["scheme": "https", "host": "p.example"]) == ProxyServer(kind: .https, host: "p.example", port: 443))
        #expect(try ProxyRules.server(["scheme": "SOCKS5", "host": "127.0.0.1", "port": 9050]) == ProxyServer(kind: .socks5, host: "127.0.0.1", port: 9050))
        // No scheme is http, on its own port.
        #expect(try ProxyRules.server(["host": "p.example"]) == ProxyServer(kind: .http, host: "p.example", port: 80))
        #expect(try ProxyRules.server(["scheme": "socks5", "host": "[::1]"]) == ProxyServer(kind: .socks5, host: "::1", port: 1080))
        // WebKit has no SOCKS4 or QUIC proxies: said, not quietly changed.
        #expect(throws: BridgeError.self) { try ProxyRules.server(["scheme": "socks4", "host": "p.example", "port": 1080]) }
        #expect(throws: BridgeError.self) { try ProxyRules.server(["scheme": "quic", "host": "p.example"]) }
        #expect(throws: BridgeError.self) { try ProxyRules.server(["scheme": "http", "host": ""]) }
        #expect(throws: BridgeError.self) { try ProxyRules.server(["scheme": "http", "host": "p.example", "port": 70_000]) }
    }

    @Test func perSchemeServersMustBeOne() throws {
        let server: [String: Any] = ["scheme": "http", "host": "p.example", "port": 8080]
        #expect(try fixed(["proxyForHttp": server, "proxyForHttps": server]) == .fixed(ProxyServer(kind: .http, host: "p.example", port: 8080), excluded: ["localhost", "127.0.0.1", "::1"]))
        #expect(throws: BridgeError.self) { try fixed(["proxyForHttp": server, "proxyForHttps": ["host": "other.example", "port": 8080]]) }
        #expect(throws: BridgeError.self) { try fixed([:]) }
    }

    @Test func modesWebKitCantFollowAreRefused() throws {
        #expect(throws: BridgeError.self) { try ProxyRules.parse(["mode": "pac_script", "pacScript": [:]]) }
        #expect(throws: BridgeError.self) { try ProxyRules.parse(["mode": "pac_script", "pacScript": ["url": "chrome-extension://abc/proxy.pac"]]) }
        #expect(throws: BridgeError.self) { try ProxyRules.parse(["mode": "pac_script", "pacScript": ["url": "file:///etc/hosts"]]) }
        #expect(throws: BridgeError.self) { try ProxyRules.parse(["mode": "auto_detect"]) }
        #expect(throws: BridgeError.self) { try ProxyRules.parse(["mode": "nonsense"]) }
        #expect(try ProxyRules.parse(["mode": "system"]) == .system)
        #expect(try ProxyRules.parse(["mode": "direct"]) == .system)
    }

    /// A PAC script, given or at an address (#701).
    @Test func pacScriptsAreRead() throws {
        let data = "function FindProxyForURL() { return 'DIRECT'; }"
        #expect(try ProxyRules.parse(["mode": "pac_script", "pacScript": ["data": data]]) == .script(PacSource(data: data, url: nil, mandatory: false)))
        #expect(try ProxyRules.parse(["mode": "pac_script", "pacScript": ["url": "http://wpad/wpad.dat", "mandatory": true]])
                == .script(PacSource(data: nil, url: URL(string: "http://wpad/wpad.dat"), mandatory: true)))
        let kept = try #require(BridgeProxy.setting(from: Data(#"{"mode":"pac_script","pacScript":{"url":"http://wpad/wpad.dat"}}"#.utf8)))
        #expect(try ProxyRules.parse(kept) == .script(PacSource(data: nil, url: URL(string: "http://wpad/wpad.dat"), mandatory: false)))
    }

    @Test func bypassListBecomesExcludedDomains() {
        let domains = ProxyRules.excludedDomains([
            "<local>", "*.example.com", ".example.org", "example.net:8080", "https://secure.example", "192.168.1.1",
            "10.0.0.5/32", "10.0.0.0/8", "[fe80::1]", "fe80::2", "foo*bar.com", "  Mixed.Case  ", "",
        ])
        #expect(domains == ["localhost", "127.0.0.1", "::1", "local", "example.com", "example.org", "example.net", "secure.example",
                            "192.168.1.1", "10.0.0.5", "fe80::1", "fe80::2", "mixed.case"])
        // Loopback goes through the proxy only when the list says so.
        #expect(ProxyRules.excludedDomains(["<-loopback>", "localhost"]) == ["localhost"])
        #expect(ProxyRules.excludedDomains(["127.0.0.1"]) == ["localhost", "127.0.0.1", "::1"])
    }

    /// What's kept for the next launch reads back as the same proxy, and only a setting WebKit can follow is put back.
    @Test func keptSettingsReadBack() throws {
        let value: [String: Any] = ["mode": "fixed_servers", "rules": ["singleProxy": ["scheme": "socks5", "host": "127.0.0.1", "port": 9050], "bypassList": ["*.lan"]]]
        let kept = try #require(BridgeProxy.setting(from: JSONSerialization.data(withJSONObject: value)))
        #expect(try ProxyRules.parse(kept) == ProxyRules.parse(value))
        #expect(BridgeProxy.setting(from: Data(#"{"mode":"auto_detect"}"#.utf8)) == nil)
        #expect(BridgeProxy.setting(from: Data(#"{"mode":"fixed_ser"#.utf8)) == nil)
    }

    @Test func onlyAnExplicitSavedRegularScopeCanReachPrivateWindows() throws {
        for raw in [
            #"{"mode":"system"}"#,
            #"{"mode":"system","scope":"regular"}"#,
            #"{"value":{"mode":"system"}}"#,
            #"{"value":{"mode":"system"},"scope":true}"#,
            #"{"value":{"mode":"system"},"scope":"unknown"}"#
        ] {
            let saved = try #require(BridgeProxy.kept(from: Data(raw.utf8)))
            #expect(saved.scope == "regular_only")
        }
        #expect(throws: BridgeError.self) { try BridgeProxy.setting(in: ["value": ["mode": "system"], "scope": false]) }
    }

    @Test func whatABypassListCantSayIsNamed() {
        #expect(ProxyRules.unusable(["localhost", "<local>", "<-loopback>", "192.168.1.1", "10.0.0.1/32", "[::1]:80", "*.Example.com", "example.com:8080"]) == [])
        #expect(ProxyRules.unusable(["10.0.0.0/8", "example.com", "192.168.*", "Fe80::/10"]) == ["10.0.0.0/8", "192.168.*", "Fe80::/10"])
    }
}

/// Whose proxy pages use (#647): the Mac's own unless an extension that's on sets one, and never one left behind.
@MainActor
@Suite(.serialized)
struct ProfileProxyTests {
    /// A one-reply HTTP proxy on loopback: answers every request, CONNECT tunnels too, with a page titled "through".
    /// `failing`: what it does instead, as a proxy app does when it can't reach the site or wants a password.
    nonisolated final class LocalProxy: @unchecked Sendable {
        enum Failing { case none, closes, refusesTunnel, wantsPassword, dropsAfterTunnel }
        private let failing: Failing
        private let listener: NWListener
        private let queue = DispatchQueue(label: "zigzag-test-proxy")
        private let lock = NSLock()
        private var seen: [String] = []
        private(set) var port = 0

        init(failing: Failing = .none) async throws {
            self.failing = failing
            let listener = try NWListener(using: .tcp, on: .any)
            self.listener = listener
            listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
            let ready = AsyncStream<Int> { continuation in
                listener.stateUpdateHandler = { [listener] state in
                    if case .ready = state { continuation.yield(Int(listener.port?.rawValue ?? 0)); continuation.finish() }
                    if case .failed = state { continuation.yield(0); continuation.finish() }
                }
            }
            listener.start(queue: queue)
            var port = 0
            for await given in ready { port = given }
            guard port > 0 else { throw URLError(.cannotConnectToHost) }
            self.port = port
        }

        /// The first line of every request it was sent.
        var requests: [String] { lock.withLock { seen } }

        func stop() { listener.cancel() }

        private func serve(_ connection: NWConnection) {
            connection.start(queue: queue)
            read(connection)
        }

        private func read(_ connection: NWConnection) {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, done, _ in
                guard let self, let data, !data.isEmpty else { connection.cancel(); return }
                let text = String(decoding: data, as: UTF8.self)
                let line = text.components(separatedBy: "\r\n").first ?? ""
                self.lock.withLock { self.seen.append(line) }
                switch self.failing {
                case .closes:
                    connection.cancel()
                    return
                case .refusesTunnel:
                    connection.send(content: Data("HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8), completion: .contentProcessed { _ in connection.cancel() })
                    return
                case .wantsPassword where line.hasPrefix("CONNECT ") && !text.contains("Proxy-Authorization: Basic \(Data("me:secret".utf8).base64EncodedString())"):
                    let ask = "HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"test\"\r\nContent-Length: 0\r\n\r\n"
                    connection.send(content: Data(ask.utf8), completion: .contentProcessed { _ in self.read(connection) })
                    return
                case .dropsAfterTunnel where line.hasPrefix("CONNECT "):
                    connection.send(content: Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8), completion: .contentProcessed { _ in connection.cancel() })
                    return
                case .none, .wantsPassword, .dropsAfterTunnel: break
                }
                if line.hasPrefix("CONNECT ") {
                    connection.send(content: Data("HTTP/1.1 200 Connection Established\r\n\r\n".utf8), completion: .contentProcessed { _ in self.read(connection) })
                    return
                }
                let body = "<!doctype html><title>through</title>"
                let reply = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
                if done { connection.cancel() }
            }
        }
    }

    /// An extension folder and a profile no list knows, with an installed extension that may set the proxy.
    final class Workspace {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-profile-proxy-\(UUID().uuidString)")
        let profile = Profile(id: UUID())
        private(set) var id = ""

        private static func manifest(_ version: String, permissions: [String] = ["proxy"], hosts: [String] = []) -> [String: Any] {
            ["manifest_version": 3, "name": "Proxy setter", "version": version,
             "browser_specific_settings": ["gecko": ["id": "proxy-setter@example.com"]],
             "permissions": permissions, "host_permissions": hosts, "background": ["service_worker": "bg.js"]]
        }

        init(hosts: [String] = []) async throws {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("Extensions"), withIntermediateDirectories: true)
            ExtensionStore.rootOverride = folder.appendingPathComponent("Extensions", isDirectory: true)
            ExtensionStore.forgetWhatWasRead()
            while !profile.extensions.finishedLoading { await Task.yield() }
            let manifest = Self.manifest("1.0", hosts: hosts)
            guard case .success(let prepared) = await ExtensionStore.prepareInstallXPI(data: try XPIArchive.xpi(manifest, files: ["bg.js": Data("// none".utf8)])) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            guard case .success = await ExtensionStore.finishInstall(prepared, in: profile) else { throw CocoaError(.fileWriteUnknown) }
            id = prepared.id
        }

        var proxyFile: URL { profile.installs.folder(for: id).appendingPathComponent("proxy.json") }
        /// Whether its proxy carries the profile's pages and is kept for the next launch.
        var isProxied: Bool { profile.store.proxyConfigurations.count == 1 && FileManager.default.fileExists(atPath: proxyFile.path) }

        /// Another version beside the current one, as an update's download is. `broken`: one WebKit can't load.
        func stage(_ version: String, permissions: [String] = ["proxy"], broken: Bool = false) throws {
            let package = ExtensionStore.folder(for: id).appendingPathComponent("versions/\(version)", isDirectory: true)
            try FileManager.default.createDirectory(at: package, withIntermediateDirectories: true)
            try Data("// none".utf8).write(to: package.appendingPathComponent("bg.js"))
            let manifest = broken ? Data("broken".utf8) : try XPIArchive.json(Self.manifest(version, permissions: permissions))
            try manifest.write(to: package.appendingPathComponent("manifest.json"))
            ExtensionStore.forgetWhatWasRead()
        }

        func set(port: Int, scope: String = "regular") async throws {
            let value: [String: Any] = ["mode": "fixed_servers", "rules": ["singleProxy": ["scheme": "http", "host": "127.0.0.1", "port": port]]]
            _ = try await profile.extensions.bridge.proxy.call("settings.set", args: [["value": value, "scope": scope]], extensionID: id)
        }

        /// As at launch: its kept proxy applied before it has loaded.
        func restoredWithoutLoading(port: Int, scope: String? = nil) async throws {
            try await set(port: port, scope: scope ?? "regular")
            let saved = try Data(contentsOf: proxyFile)
            profile.extensions.unload(id)
            if scope == nil {
                // Earlier versions wrote only the extension's proxy value.
                let value = try #require(BridgeProxy.setting(from: saved))
                try JSONSerialization.data(withJSONObject: value).write(to: proxyFile)
            } else {
                try saved.write(to: proxyFile)
            }
            profile.extensions.bridge.proxy.restore()
        }

        func cleanUp() {
            for id in profile.installs.installedIDs { profile.extensions.unload(id) }
            ExtensionStore.rootOverride = nil
            ExtensionStore.forgetWhatWasRead()
            try? FileManager.default.removeItem(at: folder)
            try? FileManager.default.removeItem(at: profile.folder)
        }
    }

    /// Loads an address no DNS knows in the store's page; its title, or nil when it didn't load.
    private func title(loading url: URL, in store: WKWebsiteDataStore) async throws -> String? {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        let page = WKWebView(frame: .zero, configuration: configuration)
        page.load(URLRequest(url: url))
        for _ in 0..<100 where page.title != "through" {
            try await Task.sleep(for: .milliseconds(50))
            // Failed: no page came. One that came gets its title a moment after it has loaded.
            if !page.isLoading, page.url == nil, page.estimatedProgress >= 1 { break }
        }
        return page.title
    }

    @Test func withNoExtensionEveryStoreUsesTheMacsProxy() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        // Installed with the permission but never set: nothing changes.
        #expect(work.profile.store.proxyConfigurations.isEmpty)
        #expect(Profiles.shared.default.store.proxyConfigurations.isEmpty)
        #expect(try #require(TabStore(isPrivate: true).privateStore).proxyConfigurations.isEmpty)
        let hadHeadless = Library.shared.directory.headless != nil
        let headless = Profiles.shared.profile(Library.shared.profileID(ofSpace: Library.shared.headlessSpace().id))
        #expect(headless.isHeadless)
        _ = headless.extensions
        #expect(headless.store.proxyConfigurations.isEmpty)
        if !hadHeadless {
            #expect(Library.shared.removeProfile(headless.id))
            Library.shared.finishedRemovingProfile(headless.id)
        }
    }

    /// A private window takes the extension's proxy while the extension is allowed there and the setting's scope is
    /// `regular`; `regular_only` stays out, and turning the permission off returns it to the profile's own setting.
    @Test func privateWindowsInheritAnExtensionsProxyWhileAllowed() async throws {
        let proxy = try await LocalProxy()
        defer { proxy.stop() }
        let work = try await Workspace()
        defer { work.cleanUp() }
        let privateStore = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(privateStore, profile: work.profile.id, isPrivate: true)
        let url = URL(string: "http://private-proxied.zigzag-test.invalid/")!

        try await work.set(port: proxy.port)
        #expect(work.profile.store.proxyConfigurations.count == 1)
        #expect(privateStore.proxyConfigurations.isEmpty)

        work.profile.installs.setAllowsPrivate(work.id, true)
        #expect(privateStore.proxyConfigurations.map(\.debugDescription) == work.profile.store.proxyConfigurations.map(\.debugDescription))
        #expect(try await title(loading: url, in: privateStore) == "through")
        #expect(proxy.requests.contains { $0.contains("private-proxied.zigzag-test.invalid") })
        #expect(SecureDNSRoutes.fetchRoute(for: work.profile.id, isPrivate: true)?.proxies.map(\.debugDescription)
                == work.profile.store.proxyConfigurations.map(\.debugDescription))
        if case .some(.fromExtension(name: _, server: _)) = ProxyCheck.route(for: url, in: privateStore) {} else { Issue.record("private error page doesn't name the extension proxy") }

        // `regular_only` never reaches private windows.
        try await work.set(port: proxy.port, scope: "regular_only")
        #expect(work.profile.store.proxyConfigurations.count == 1)
        #expect(privateStore.proxyConfigurations.isEmpty)
        #expect(SecureDNSRoutes.fetchRoute(for: work.profile.id, isPrivate: true) == nil)

        // Back to `regular`, then Allow in private windows off: private falls back to the profile's own setting.
        try await work.set(port: proxy.port)
        #expect(privateStore.proxyConfigurations.count == 1)
        work.profile.installs.setAllowsPrivate(work.id, false)
        #expect(privateStore.proxyConfigurations.isEmpty)
        #expect(SecureDNSRoutes.fetchRoute(for: work.profile.id, isPrivate: true) == nil)
    }

    /// Browsec's kind of proxy, a PAC script, reaches a private window too while it is allowed there.
    @Test func privateWindowsInheritAnExtensionsPACProxyWhileAllowed() async throws {
        let proxy = try await LocalProxy()
        defer { proxy.stop() }
        let work = try await Workspace()
        defer { work.cleanUp() }
        let privateStore = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(privateStore, profile: work.profile.id, isPrivate: true)
        work.profile.installs.setAllowsPrivate(work.id, true)
        let script = "function FindProxyForURL() { return 'PROXY 127.0.0.1:\(proxy.port)'; }"
        let value: [String: Any] = ["mode": "pac_script", "pacScript": ["data": script]]
        _ = try await work.profile.extensions.bridge.proxy.call("settings.set", args: [["value": value]], extensionID: work.id)
        let url = URL(string: "http://private-pac.zigzag-test.invalid/")!
        #expect(try await title(loading: url, in: privateStore) == "through")
        #expect(proxy.requests.contains { $0.contains("private-pac.zigzag-test.invalid") })
    }

    @Test(arguments: [false, true])
    func aMissingPACRunnerBlocksNormalAndPrivateTraffic(restoring: Bool) async throws {
        let server = try await LocalProxy()
        defer { server.stop() }
        let work = try await Workspace()
        defer { work.cleanUp() }
        let proxy = work.profile.extensions.bridge.proxy
        let privateStore = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(privateStore, profile: work.profile.id, isPrivate: true)
        work.profile.installs.setAllowsPrivate(work.id, true)
        let script = "function FindProxyForURL() { return 'PROXY 127.0.0.1:\(server.port)'; }"
        let value: [String: Any] = ["mode": "pac_script", "pacScript": ["data": script]]
        proxy.debugFailTunnelStart = true
        if restoring {
            let saved: [String: Any] = ["value": value, "scope": "regular"]
            try JSONSerialization.data(withJSONObject: saved).write(to: work.proxyFile)
            proxy.restore()
        } else {
            _ = try await proxy.call("settings.set", args: [["value": value]], extensionID: work.id)
        }
        #expect(proxy.debugTunnel == nil)
        #expect(proxy.debugReported.contains { $0.fatal && $0.error == "net::ERR_PROXY_CONNECTION_FAILED" })
        for store in [work.profile.store, privateStore] {
            let blocked = try #require(store.proxyConfigurations.first)
            #expect(!blocked.allowFailover)
            let route = try #require(SecureDNSRoutes.fetchRoute(for: work.profile.id, isPrivate: store === privateStore))
            #expect(route.proxies.map(\.debugDescription) == store.proxyConfigurations.map(\.debugDescription))
        }

        proxy.debugFailTunnelStart = false
        _ = try await proxy.call("settings.set", args: [["value": value]], extensionID: work.id)
        let url = URL(string: "http://recovered.zigzag-test.invalid/")!
        #expect(try await title(loading: url, in: privateStore) == "through")
        #expect(server.requests.contains { $0.contains("recovered.zigzag-test.invalid") })
    }

    @Test(arguments: ["regular_only", "legacy", "regular"])
    func restoredProxyRespectsItsSavedScope(scope: String) async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        work.profile.installs.setAllowsPrivate(work.id, true)
        try await work.restoredWithoutLoading(port: 9, scope: scope == "legacy" ? nil : scope)
        let privateStore = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(privateStore, profile: work.profile.id, isPrivate: true)
        #expect(work.profile.store.proxyConfigurations.count == 1)
        #expect(privateStore.proxyConfigurations.count == (scope == "regular" ? 1 : 0))
    }

    @Test func aPrivateStoreFollowsOnlyItsCurrentProfilesProxy() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let store = WKWebsiteDataStore.nonPersistent()
        let first = work.profile.id, other = UUID()
        let url = URL(string: "https://private.zigzag-test.invalid/")!
        ProfileProxy.follow(store, profile: first, isPrivate: true)
        work.profile.installs.setAllowsPrivate(work.id, true)
        try await work.set(port: 9)
        #expect(store.proxyConfigurations.count == 1)

        ProfileProxy.follow(store, profile: other, isPrivate: true)
        #expect(store.proxyConfigurations.isEmpty)
        #expect(SecureDNSRoutes.fetchRoute(for: other, isPrivate: true) == nil)
        if case .fromExtension = ProxyCheck.route(for: url, in: store) { Issue.record("Still using the first profile's proxy") }

        ProfileProxy.follow(store, profile: first, isPrivate: true)
        #expect(store.proxyConfigurations.count == 1)
        #expect(SecureDNSRoutes.fetchRoute(for: first, isPrivate: true)?.proxies.count == 1)
        if case .fromExtension = ProxyCheck.route(for: url, in: store) {} else { Issue.record("Missing the first profile's proxy") }
    }

    @Test func privateProxyQueriesOnlyDescribeAnInheritedSetting() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let proxy = work.profile.extensions.bridge.proxy
        func setting(incognito: Bool) async throws -> [String: Any] {
            let result = try await proxy.call("settings.get", args: [["incognito": incognito]], extensionID: work.id)
            return try #require(result as? [String: Any])
        }
        try await work.set(port: 9)
        await #expect(throws: BridgeError.self) { _ = try await setting(incognito: true) }
        work.profile.installs.setAllowsPrivate(work.id, true)
        let inherited = try await setting(incognito: true)
        #expect(inherited["levelOfControl"] as? String == "controlled_by_this_extension")
        #expect(inherited["incognitoSpecific"] as? Bool == false)
        try await work.set(port: 9, scope: "regular_only")
        let regular = try await setting(incognito: false)
        let excluded = try await setting(incognito: true)
        #expect((regular["value"] as? [String: Any])?["mode"] as? String == "fixed_servers")
        #expect((excluded["value"] as? [String: Any])?["mode"] as? String == "system")
    }

    @Test func anExtensionsProxyCarriesPagesUntilItsTurnedOff() async throws {
        let proxy = try await LocalProxy()
        defer { proxy.stop() }
        let work = try await Workspace()
        defer { work.cleanUp() }
        let url = URL(string: "http://proxied.zigzag-test.invalid/")!
        try await work.set(port: proxy.port)
        #expect(work.profile.store.proxyConfigurations.count == 1)
        #expect(try await title(loading: url, in: work.profile.store) == "through")
        #expect(proxy.requests.contains { $0.contains("proxied.zigzag-test.invalid") })
        // Another profile's pages never go through it.
        #expect(Profiles.shared.default.store.proxyConfigurations.isEmpty)

        work.profile.installs.setEnabled(work.id, false)
        #expect(work.profile.store.proxyConfigurations.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: work.proxyFile.path))
        let before = proxy.requests.count
        #expect(try await title(loading: URL(string: "http://after.zigzag-test.invalid/")!, in: work.profile.store) != "through")
        #expect(proxy.requests.count == before)
    }

    @Test func aKeptProxyGoesWhenItsExtensionIsTurnedOffBeforeLoading() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        try await work.restoredWithoutLoading(port: 9)
        #expect(work.profile.extensions.context(for: work.id) == nil)
        #expect(work.profile.store.proxyConfigurations.count == 1)
        work.profile.installs.setEnabled(work.id, false)
        #expect(work.profile.store.proxyConfigurations.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: work.proxyFile.path))
    }

    @Test func aKeptProxyGoesWhenItsExtensionIsRemovedBeforeLoading() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        try await work.restoredWithoutLoading(port: 9)
        #expect(work.profile.store.proxyConfigurations.count == 1)
        ExtensionStore.uninstall(work.id, from: work.profile)
        #expect(work.profile.store.proxyConfigurations.isEmpty)
    }

    /// Its background here never sets the proxy again, as one that sets it only when you click Connect.
    @Test func anExtensionsProxyStaysOnThroughItsUpdate() async throws {
        let work = try await Workspace()
        defer { work.cleanUp() }
        let host = work.profile.extensions, profile = work.profile.id
        #expect(await host.load(work.id) != nil)
        try await work.set(port: 9)
        #expect(work.isProxied)
        var changes = 0
        let token = ProxySettings.changed.observe { if $0 == profile { changes += 1 } }
        defer { token.cancel() }

        try work.stage("1.1")
        #expect(await ExtensionStore.switchVersion(of: work.id, to: "1.1", in: [work.profile]))
        #expect(host.context(for: work.id)?.webExtension.version == "1.1")
        #expect(work.isProxied)
        // A version that doesn't load gives way to the one before, which has its proxy still.
        try work.stage("1.2", broken: true)
        #expect(await !ExtensionStore.switchVersion(of: work.id, to: "1.2", in: [work.profile]))
        #expect(host.context(for: work.id)?.webExtension.version == "1.1")
        #expect(work.isProxied)
        // Never off in between.
        #expect(changes == 0)

        // A version that no longer asks for the permission has none.
        try work.stage("1.3", permissions: [])
        #expect(await ExtensionStore.switchVersion(of: work.id, to: "1.3", in: [work.profile]))
        #expect(work.profile.store.proxyConfigurations.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: work.proxyFile.path))
    }

    @Test func anExtensionsProxyStaysOnWhenItsAccessChanges() async throws {
        let work = try await Workspace(hosts: ["https://a.example/*"])
        defer { work.cleanUp() }
        let host = work.profile.extensions
        #expect(await host.load(work.id) != nil)
        try await work.set(port: 9)
        // Each stops it at once and starts it again.
        let restarts: [() -> Void] = [{ work.profile.installs.setAllowsPrivate(work.id, true) },
                                      { work.profile.installs.setSiteAccess(work.id, .sites, sites: []) }]
        for restart in restarts {
            restart()
            #expect(host.context(for: work.id) == nil)
            #expect(work.isProxied)
            let started = try await eventually { host.context(for: work.id) != nil }
            #expect(started)
            #expect(work.isProxied)
        }
        // Turned off, it still goes at once.
        work.profile.installs.setEnabled(work.id, false)
        #expect(work.profile.store.proxyConfigurations.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: work.proxyFile.path))
    }

    // MARK: The profile's own setting (#996)

    /// A SOCKS5 proxy on loopback: opens the way to any address and answers it with a page titled "through".
    /// `signIn`: the username and password it wants, which it then takes in place of no sign-in.
    nonisolated final class LocalSocks: @unchecked Sendable {
        private let listener: NWListener
        private let queue = DispatchQueue(label: "zigzag-test-socks")
        private let lock = NSLock()
        private let signIn: (String, String)?
        private var seen: [String] = []
        private(set) var port = 0

        init(signIn: (String, String)? = nil) async throws {
            self.signIn = signIn
            let listener = try NWListener(using: .tcp, on: .any)
            self.listener = listener
            listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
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

        /// The hosts it opened the way to.
        var targets: [String] { lock.withLock { seen } }

        func stop() { listener.cancel() }

        private func read(_ connection: NWConnection, _ count: Int, _ then: @escaping (Data) -> Void) {
            connection.receive(minimumIncompleteLength: count, maximumLength: count) { data, _, _, _ in
                guard let data, data.count == count else { connection.cancel(); return }
                then(data)
            }
        }

        private func send(_ connection: NWConnection, _ bytes: [UInt8], _ then: @escaping () -> Void) {
            connection.send(content: Data(bytes), completion: .contentProcessed { _ in then() })
        }

        private func serve(_ connection: NWConnection) {
            connection.start(queue: queue)
            read(connection, 2) { head in
                self.read(connection, Int(head[1])) { methods in
                    if let signIn = self.signIn {
                        guard methods.contains(2) else { self.send(connection, [5, 0xFF]) { connection.cancel() }; return }
                        self.send(connection, [5, 2]) { self.checkSignIn(connection, signIn) }
                    } else {
                        self.send(connection, [5, 0]) { self.request(connection) }
                    }
                }
            }
        }

        private func checkSignIn(_ connection: NWConnection, _ expected: (String, String)) {
            read(connection, 2) { head in
                self.read(connection, Int(head[1])) { name in
                    self.read(connection, 1) { length in
                        self.read(connection, Int(length[0])) { password in
                            let ok = String(decoding: name, as: UTF8.self) == expected.0 && String(decoding: password, as: UTF8.self) == expected.1
                            self.send(connection, [1, ok ? 0 : 1]) { if ok { self.request(connection) } else { connection.cancel() } }
                        }
                    }
                }
            }
        }

        private func request(_ connection: NWConnection) {
            read(connection, 4) { head in
                let finish: (String) -> Void = { host in
                    self.read(connection, 2) { _ in
                        self.lock.withLock { self.seen.append(host) }
                        self.send(connection, [5, 0, 0, 1, 0, 0, 0, 0, 0, 0]) { self.answer(connection) }
                    }
                }
                switch head[3] {
                case 3: self.read(connection, 1) { length in self.read(connection, Int(length[0])) { finish(String(decoding: $0, as: UTF8.self)) } }
                case 4: self.read(connection, 16) { _ in finish("ipv6") }
                default: self.read(connection, 4) { finish($0.map(String.init).joined(separator: ".")) }
                }
            }
        }

        private func answer(_ connection: NWConnection) {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { _, _, _, _ in
                let body = "<!doctype html><title>through</title>"
                let reply = "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nContent-Length: \(body.utf8.count)\r\nConnection: close\r\n\r\n\(body)"
                connection.send(content: Data(reply.utf8), completion: .contentProcessed { _ in connection.cancel() })
            }
        }
    }

    /// Settings in a scratch suite, never the shared dev defaults; a profile's sign-in only in the memory test vault.
    /// The Mac's proxy settings are none here, whatever this Mac's are.
    private final class Scratch {
        let suite = "ProfileProxyTests-\(UUID().uuidString)"
        let saved = ProxySettings.defaults
        let savedMac = ProfileProxy.systemProxySettings
        init() {
            ProxySettings.defaults = UserDefaults(suiteName: suite)!
            ProfileProxy.systemProxySettings = { [:] }
        }
        func done(_ profiles: UUID...) {
            for id in profiles {
                ProxySignIns.set(nil, for: id)
                ProxySettings.setSecureDNS(SecureDNSSetting(), for: id)
            }
            ProxySettings.defaults.removeScratchSuite(suite)
            ProxySettings.defaults = saved
            ProfileProxy.systemProxySettings = savedMac
        }
    }

    /// A DNS over HTTPS server's address on loopback that notes each connection and its first bytes, then closes it:
    /// a lookup sent to it fails.
    nonisolated final class LocalResolver: @unchecked Sendable {
        private let listener: NWListener
        private let queue = DispatchQueue(label: "zigzag-test-resolver")
        private let lock = NSLock()
        private var first: [UInt8] = []
        private var count = 0
        private(set) var port = 0

        init() async throws {
            let parameters = NWParameters.tcp
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            let listener = try NWListener(using: parameters)
            self.listener = listener
            listener.newConnectionHandler = { [weak self] connection in self?.serve(connection) }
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

        /// Connections made to it so far.
        var connections: Int { lock.withLock { count } }
        /// The first byte each sent: 0x16 opens TLS, as DNS over HTTPS does.
        var firstBytes: [UInt8] { lock.withLock { first } }

        func stop() { listener.cancel() }

        private func serve(_ connection: NWConnection) {
            lock.withLock { count += 1 }
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, _, _ in
                if let byte = data?.first { self?.lock.withLock { self?.first.append(byte) } }
                connection.cancel()
            }
        }
    }

    /// Waits up to 5 seconds for `condition`.
    private func eventually(_ condition: () -> Bool) async throws -> Bool {
        for _ in 0..<100 where !condition() { try await Task.sleep(for: .milliseconds(50)) }
        return condition()
    }

    /// A CONNECT through `tunnel` to host:port: the status it answered, 0 when it closed without one.
    private func connect(through tunnel: ProxyTunnel, to target: String, as user: String? = nil) async throws -> Int {
        let link = ProxyLink(NWConnection(host: "127.0.0.1", port: NWEndpoint.Port(rawValue: UInt16(tunnel.port))!, using: .tcp), queue: .global())
        defer { link.cancel() }
        try await link.open(timeout: 5)
        let auth = Data("\(user ?? tunnel.username):\(tunnel.password)".utf8).base64EncodedString()
        try await link.send(Data("CONNECT \(target) HTTP/1.1\r\nHost: \(target)\r\nProxy-Authorization: Basic \(auth)\r\n\r\n".utf8))
        guard let (head, _) = try? await link.readHead() else { return 0 }
        return head.split(separator: " ").dropFirst().first.flatMap { Int($0) } ?? 0
    }

    /// A name no one has, which only the resolver asked could answer.
    private func unknownName() -> String { "zz-\(UUID().uuidString.lowercased()).example.com" }

    private func manual(_ kind: ProxyServer.Kind, port: Int, bypass: [String] = []) -> ProxySetting {
        ProxySetting(mode: .manual, kind: kind, host: "127.0.0.1", port: port, bypass: bypass)
    }

    @Test func systemLeavesTheStoresProxiesEmpty() async throws {
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        #expect(ProxySettings.setting(for: profile) == ProxySetting())
        #expect(store.proxyConfigurations.isEmpty)
        // Manual with no server yet leaves pages on the Mac's settings too.
        ProxySettings.set(ProxySetting(mode: .manual), for: profile)
        #expect(store.proxyConfigurations.isEmpty)
        ProxySettings.set(manual(.http, port: 9), for: profile)
        #expect(store.proxyConfigurations.count == 1)
        // Back to System: nothing of its own again.
        ProxySettings.set(ProxySetting(mode: .system, kind: .http, host: "127.0.0.1", port: 9), for: profile)
        #expect(store.proxyConfigurations.isEmpty)
    }

    @Test func aMissingTunnelNeverSelectsTheSystemRoute() throws {
        for resolver in [nil, SecureDNSResolver.cloudflare] {
            let route = ProfileProxy.tunneled(nil, resolver: resolver)
            #expect(route.key != "system")
            let proxy = try #require(route.configurations.first)
            #expect(!proxy.allowFailover)
        }
    }

    /// The private data-store proxy dictionary is a second per-store route, not a system setting.
    /// Exercise a real change of route on the same store and require both failed loads to finish.
    @Test func switchingToDirectDoesNotRetryThroughThePreviousProxy() async throws {
        let proxy = try await LocalProxy()
        defer { proxy.stop() }
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        ProxySettings.set(manual(.http, port: proxy.port), for: profile)
        let control = URL(string: "http://control.zigzag-test.invalid/")!
        try #require(try await title(loading: control, in: store) == "through")
        try #require(proxy.requests.contains { $0.contains("control.zigzag-test.invalid") })
        let before = proxy.requests.count

        ProxySettings.set(ProxySetting(mode: .direct), for: profile)
        #expect(store.proxyConfigurations.count == 1)
        for scheme in ["http", "https"] {
            let url = URL(string: "\(scheme)://direct-\(scheme).zigzag-test.invalid/")!
            let (_, result) = try await ProxyFailureTests().load(url, in: store)
            #expect(result.error != nil && !result.finished)
            #expect(proxy.requests.count == before)
            #expect(ProxyCheck.route(for: url, in: store) == nil)
        }
    }

    @Test func manualHTTPAndSOCKS5CarryPages() async throws {
        let http = try await LocalProxy()
        defer { http.stop() }
        let socks = try await LocalSocks()
        defer { socks.stop() }
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)

        ProxySettings.set(manual(.http, port: http.port), for: profile)
        #expect(try await title(loading: URL(string: "http://manual.zigzag-test.invalid/")!, in: store) == "through")
        #expect(http.requests.contains { $0.contains("manual.zigzag-test.invalid") })
        // Its error page names it.
        #expect(ProxyCheck.route(for: URL(string: "https://manual.zigzag-test.invalid/")!, in: store) == .manual(server: "127.0.0.1:\(http.port)"))

        ProxySettings.set(manual(.socks5, port: socks.port), for: profile)
        #expect(try await title(loading: URL(string: "http://socks.zigzag-test.invalid/")!, in: store) == "through")
        #expect(socks.targets.contains("socks.zigzag-test.invalid"))
    }

    @Test func bypassedAddressesGoAroundTheProxy() async throws {
        let http = try await LocalProxy()
        defer { http.stop() }
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        ProxySettings.set(manual(.http, port: http.port, bypass: ProxySetting.bypassRules(from: "*.bypass.invalid, intranet.invalid")), for: profile)
        let around = URL(string: "http://www.bypass.invalid/")!
        _ = try await title(loading: around, in: store)
        _ = try await title(loading: URL(string: "http://intranet.invalid/")!, in: store)
        #expect(!http.requests.contains { $0.contains("bypass.invalid") || $0.contains("intranet.invalid") })
        // And the error page doesn't blame it.
        #expect(ProxyCheck.route(for: around, in: store) == nil)
        #expect(try await title(loading: URL(string: "http://kept.zigzag-test.invalid/")!, in: store) == "through")
    }

    @Test func theSignInComesFromTheKeychainTestVault() async throws {
        #expect(PasswordStore.testVaultLabel == "Zigzag Test memory")
        let http = try await LocalProxy(failing: .wantsPassword)
        defer { http.stop() }
        let socks = try await LocalSocks(signIn: ("me", "secret"))
        defer { socks.stop() }
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        #expect(ProxySignIns.set(ProxySignIns.SignIn(username: "me", password: "secret"), for: profile))
        #expect(ProxySignIns.signIn(for: profile) == ProxySignIns.SignIn(username: "me", password: "secret"))
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        ProxySettings.set(manual(.http, port: http.port), for: profile)
        #expect(try await title(loading: URL(string: "http://signed.zigzag-test.invalid/")!, in: store) == "through")
        ProxySettings.set(manual(.socks5, port: socks.port), for: profile)
        #expect(try await title(loading: URL(string: "http://signed-socks.zigzag-test.invalid/")!, in: store) == "through")
        // An empty username removes it.
        ProxySignIns.set(ProxySignIns.SignIn(username: "", password: "x"), for: profile)
        #expect(ProxySignIns.signIn(for: profile) == nil)
    }

    @Test func anExtensionsProxyWinsOverTheProfiles() async throws {
        let fromExtension = try await LocalProxy()
        defer { fromExtension.stop() }
        let own = try await LocalProxy()
        defer { own.stop() }
        let scratch = Scratch()
        let work = try await Workspace()
        defer { work.cleanUp(); scratch.done(work.profile.id) }
        ProxySettings.set(manual(.http, port: own.port), for: work.profile.id)
        #expect(try await title(loading: URL(string: "http://own.zigzag-test.invalid/")!, in: work.profile.store) == "through")
        #expect(ProfileProxy.controllingExtension(of: work.profile.id) == nil)

        try await work.set(port: fromExtension.port)
        #expect(ProfileProxy.controllingExtension(of: work.profile.id) != nil)
        // A load that starts as WebKit swaps one proxy for another may fail once; the next goes through.
        var loaded = try await title(loading: URL(string: "http://ext.zigzag-test.invalid/")!, in: work.profile.store)
        if loaded != "through" { loaded = try await title(loading: URL(string: "http://ext.zigzag-test.invalid/")!, in: work.profile.store) }
        #expect(loaded == "through")
        #expect(fromExtension.requests.contains { $0.contains("ext.zigzag-test.invalid") })
        #expect(!own.requests.contains { $0.contains("ext.zigzag-test.invalid") })

        // Turned off, the profile's own setting is back.
        work.profile.installs.setEnabled(work.id, false)
        #expect(ProfileProxy.controllingExtension(of: work.profile.id) == nil)
        #expect(try await title(loading: URL(string: "http://back.zigzag-test.invalid/")!, in: work.profile.store) == "through")
        #expect(own.requests.contains { $0.contains("back.zigzag-test.invalid") })
    }

    @Test func zigzagsOwnFetchesFollowTheSetting() async throws {
        let http = try await LocalProxy()
        defer { http.stop() }
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        ProxySettings.set(manual(.http, port: http.port), for: profile)
        // Icons, dark pages, certificates, site apps and extensions' requests all take the store's proxies.
        let session = URLSession(configuration: FaviconStore.makeConfiguration(proxies: store.proxyConfigurations))
        defer { session.invalidateAndCancel() }
        // The test proxy can't speak TLS: the fetch fails after the proxy is asked to open the way.
        _ = try? await session.data(from: URL(string: "https://icon.zigzag-test.invalid/favicon.ico")!)
        #expect(http.requests.contains("CONNECT icon.zigzag-test.invalid:443 HTTP/1.1"))
    }

    @Test func aPDFRefetchGoesThroughTheProfilesProxy() async throws {
        let http = try await LocalProxy()
        defer { http.stop() }
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        let page = WKWebView(frame: .zero, configuration: configuration)
        let url = URL(string: "https://pdf.zigzag-test.invalid/a.pdf")!
        // No proxy set: the fetch never reaches it.
        _ = await PDFViewerView.fetch(url, from: page, userAgent: nil, limit: 1_000_000)
        #expect(http.requests.isEmpty)
        // Manual: the fetch arrives at the proxy.
        ProxySettings.set(manual(.http, port: http.port), for: profile)
        _ = await PDFViewerView.fetch(url, from: page, userAgent: nil, limit: 1_000_000)
        #expect(http.requests.contains { $0.contains("pdf.zigzag-test.invalid") })
    }

    @Test func anExtensionsProxyCarriesAPDFRefetch() async throws {
        let http = try await LocalProxy()
        defer { http.stop() }
        let scratch = Scratch()
        let work = try await Workspace()
        defer { work.cleanUp(); scratch.done(work.profile.id) }
        try await work.set(port: http.port)
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = work.profile.store
        let page = WKWebView(frame: .zero, configuration: configuration)
        _ = await PDFViewerView.fetch(URL(string: "https://ext-pdf.zigzag-test.invalid/a.pdf")!, from: page, userAgent: nil, limit: 1_000_000)
        #expect(http.requests.contains { $0.contains("ext-pdf.zigzag-test.invalid") })
    }

    @Test func privatePDFRefetchesFollowExtensionAccess() async throws {
        let http = try await LocalProxy()
        defer { http.stop() }
        let scratch = Scratch()
        let work = try await Workspace()
        defer { work.cleanUp(); scratch.done(work.profile.id) }
        try await work.set(port: http.port)
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: work.profile.id, isPrivate: true)
        let refetch = URLSessionConfiguration.ephemeral
        refetch.followsProxies(of: store)
        #expect(refetch.proxyConfigurations.isEmpty)
        // With a proxy of the profile's own, it goes that way.
        ProxySettings.set(manual(.socks5, port: 9), for: work.profile.id)
        refetch.followsProxies(of: store)
        #expect(refetch.proxyConfigurations.map(\.debugDescription) == store.proxyConfigurations.map(\.debugDescription) && !refetch.proxyConfigurations.isEmpty)
        let own = refetch.proxyConfigurations.map(\.debugDescription)
        work.profile.installs.setAllowsPrivate(work.id, true)
        let allowed = URLSessionConfiguration.ephemeral
        allowed.followsProxies(of: store)
        #expect(allowed.proxyConfigurations.map(\.debugDescription) == work.profile.store.proxyConfigurations.map(\.debugDescription))
        #expect(allowed.proxyConfigurations.map(\.debugDescription) != own)
        work.profile.installs.setAllowsPrivate(work.id, false)
        let revoked = URLSessionConfiguration.ephemeral
        revoked.followsProxies(of: store)
        #expect(revoked.proxyConfigurations.map(\.debugDescription) == own)
    }

    /// A live folder refreshes soon after launch, before anything in its profile has opened.
    @Test func aLiveFolderTakesItsProfilesProxyBeforeAnythingOpensThere() throws {
        let scratch = Scratch()
        let info = Library.shared.addProfile(name: "Unopened")
        defer {
            scratch.done(info.id)
            _ = Library.shared.removeProfile(info.id)
            Library.shared.finishedRemovingProfile(info.id)
        }
        let profile = try #require(Profiles.shared.listed(info.id))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-unopened-live-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let live = LiveFolders(file: file, library: .shared)
        // On the usual settings it needs no store.
        #expect(live.fetcher(for: info.id) === live.fetcher && profile.storeIfMade == nil)
        ProxySettings.set(manual(.socks5, port: 9), for: info.id)
        #expect(profile.storeIfMade == nil)
        let route = live.fetcher(for: info.id).session.configuration.proxyConfigurations.map(\.debugDescription)
        #expect(!route.isEmpty && route == profile.store.proxyConfigurations.map(\.debugDescription))
    }

    @Test func anExtensionsProxyCarriesAProfilesOwnFetches() async throws {
        let http = try await LocalProxy()
        defer { http.stop() }
        let scratch = Scratch()
        let work = try await Workspace()
        defer { work.cleanUp(); scratch.done(work.profile.id) }
        let fetcher = SuggestionFetcher()
        fetcher.profile = work.profile.id
        #expect(fetcher.debugSessionProxies.isEmpty)
        try await work.set(port: http.port)
        let route = work.profile.store.proxyConfigurations.map(\.debugDescription)
        #expect(!route.isEmpty)
        #expect(fetcher.debugSessionProxies.map(\.debugDescription) == route)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-ext-live-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: folder) }
        let live = LiveFolders(file: folder, library: .shared)
        let session = live.fetcher(for: work.profile.id).session
        #expect(session.configuration.proxyConfigurations.map(\.debugDescription) == route)
        _ = try? await session.data(for: URLRequest(url: URL(string: "https://ext-live.zigzag-test.invalid/feed")!, timeoutInterval: 3))
        #expect(http.requests.contains { $0.contains("ext-live.zigzag-test.invalid") })
        _ = await SiteSearchLearning.fetch(URL(string: "https://ext-learn.zigzag-test.invalid/opensearch.xml")!, profile: work.profile.id)
        #expect(http.requests.contains { $0.contains("ext-learn.zigzag-test.invalid") })
    }

    @Test func privateSuggestionsFollowExtensionAccess() async throws {
        let http = try await LocalProxy()
        defer { http.stop() }
        let scratch = Scratch()
        let work = try await Workspace()
        defer { work.cleanUp(); scratch.done(work.profile.id) }
        try await work.set(port: http.port)
        let fetcher = SuggestionFetcher()
        fetcher.profile = work.profile.id
        fetcher.isPrivate = true
        #expect(fetcher.debugSessionProxies.isEmpty)
        #expect(SecureDNSRoutes.fetchRoute(for: work.profile.id, isPrivate: true) == nil)
        // Its profile's own setting still applies.
        ProxySettings.set(manual(.socks5, port: 9), for: work.profile.id)
        let own = try #require(SecureDNSRoutes.fetchRoute(for: work.profile.id, isPrivate: true)).proxies.map(\.debugDescription)
        #expect(fetcher.debugSessionProxies.map(\.debugDescription) == own)
        #expect(own != work.profile.store.proxyConfigurations.map(\.debugDescription))
        work.profile.installs.setAllowsPrivate(work.id, true)
        #expect(fetcher.debugSessionProxies.map(\.debugDescription) == work.profile.store.proxyConfigurations.map(\.debugDescription))
        work.profile.installs.setAllowsPrivate(work.id, false)
        #expect(fetcher.debugSessionProxies.map(\.debugDescription) == own)
    }

    @Test func privateSuggestionsUseSecureDNSWhenTheExtensionIsNotAllowed() async throws {
        let http = try await LocalProxy()
        defer { http.stop() }
        let resolver = try await LocalResolver()
        defer { resolver.stop() }
        let scratch = Scratch()
        let work = try await Workspace()
        defer { work.cleanUp(); scratch.done(work.profile.id) }
        let id = work.profile.id
        ProfileProxy.systemProxySettings = { [:] }
        defer { ProfileProxy.systemProxySettings = { [:] } }
        ProxySettings.setSecureDNS(SecureDNSSetting(mode: .custom, custom: "https://127.0.0.1:\(resolver.port)/dns-query"), for: id)
        try await work.set(port: http.port)
        let extensionRoute = work.profile.store.proxyConfigurations.map(\.debugDescription)
        let fetcher = SuggestionFetcher()
        fetcher.profile = id
        fetcher.isPrivate = true
        let tunnel = try #require(SecureDNSRoutes.fetchRoute(for: id, isPrivate: true)).proxies.map(\.debugDescription)
        #expect(!tunnel.isEmpty)
        #expect(tunnel != extensionRoute)
        #expect(fetcher.debugSessionProxies.map(\.debugDescription) == tunnel)
        // Pages in a normal window still take the extension's, and its fetches too.
        #expect(SecureDNSRoutes.fetchRoute(for: id)?.proxies.map(\.debugDescription) == extensionRoute)
    }

    @Test func fetchesGoBackToTheProfilesSettingWhenTheExtensionIsOff() async throws {
        let http = try await LocalProxy()
        defer { http.stop() }
        let scratch = Scratch()
        let work = try await Workspace()
        defer { work.cleanUp(); scratch.done(work.profile.id) }
        try await work.set(port: http.port)
        #expect(SecureDNSRoutes.fetchRoute(for: work.profile.id) != nil)
        work.profile.installs.setEnabled(work.id, false)
        #expect(SecureDNSRoutes.fetchRoute(for: work.profile.id) == nil)
        ProxySettings.set(manual(.socks5, port: 9), for: work.profile.id)
        let own = try #require(SecureDNSRoutes.fetchRoute(for: work.profile.id)).proxies.map(\.debugDescription)
        #expect(own == work.profile.store.proxyConfigurations.map(\.debugDescription))
        let before = http.requests.count
        _ = await SiteSearchLearning.fetch(URL(string: "https://ext-off.zigzag-test.invalid/opensearch.xml")!, profile: work.profile.id)
        #expect(http.requests.count == before)
    }

    @Test func directAlsoAppliesToFetchesWithoutAPage() throws {
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        ProxySettings.set(ProxySetting(mode: .direct), for: profile)
        let direct = store.proxyConfigurations.map(\.debugDescription)
        try #require(!direct.isEmpty)
        let fetcher = SuggestionFetcher()
        fetcher.profile = profile
        #expect(fetcher.debugSessionProxies.map(\.debugDescription) == direct)
        let route = ProfileProxy.pageFetchRoute(profile: profile)
        #expect(route.proxies.map(\.debugDescription) == direct)
        #expect(!route.secureDNS)
        fetcher.isPrivate = true
        #expect(fetcher.debugSessionProxies.map(\.debugDescription) == direct)
        ProxySettings.set(ProxySetting(), for: profile)
        #expect(fetcher.debugSessionProxies.isEmpty)
        #expect(SecureDNSRoutes.fetchRoute(for: profile) == nil)
    }

    @Test func privateSuggestionsStayDirectWhenAnExtensionControlsOtherWindows() async throws {
        let scratch = Scratch()
        let work = try await Workspace()
        defer { work.cleanUp(); scratch.done(work.profile.id) }
        let id = work.profile.id
        ProxySettings.set(ProxySetting(mode: .direct), for: id)
        let direct = work.profile.store.proxyConfigurations.map(\.debugDescription)
        try #require(!direct.isEmpty)
        try await work.set(port: 7890)
        let normal = work.profile.store.proxyConfigurations.map(\.debugDescription)
        #expect(normal != direct)
        let fetcher = SuggestionFetcher()
        fetcher.profile = id
        #expect(fetcher.debugSessionProxies.map(\.debugDescription) == normal)
        fetcher.isPrivate = true
        #expect(fetcher.debugSessionProxies.map(\.debugDescription) == direct)
        work.profile.installs.setEnabled(work.id, false)
        fetcher.isPrivate = false
        #expect(fetcher.debugSessionProxies.map(\.debugDescription) == direct)
    }

    @Test func aProfilesOwnFetchesTakeItsManualProxy() async throws {
        let http = try await LocalProxy()
        defer { http.stop() }
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        let fetcher = SuggestionFetcher()
        fetcher.profile = profile
        let before = URLSessionConfiguration.ephemeral
        before.followsSecureDNS(of: profile)
        #expect(before.proxyConfigurations.isEmpty && fetcher.debugSessionProxies.isEmpty)
        ProxySettings.set(manual(.http, port: http.port), for: profile)
        let route = store.proxyConfigurations.map(\.debugDescription)
        #expect(!route.isEmpty)
        #expect(fetcher.debugSessionProxies.map(\.debugDescription) == route)
        #expect(SecureDNSRoutes.fetchRoute(for: profile)?.proxies.map(\.debugDescription) == route)
        // Site search descriptions, with no page, arrive at the proxy.
        _ = await SiteSearchLearning.fetch(URL(string: "https://learn.zigzag-test.invalid/opensearch.xml")!, profile: profile)
        #expect(http.requests.contains { $0.contains("learn.zigzag-test.invalid") })
        // Back to System: nothing is kept.
        ProxySettings.set(ProxySetting(), for: profile)
        #expect(SecureDNSRoutes.fetchRoute(for: profile) == nil)
    }

    /// Suggestions that can't be fetched, here through a proxy that's down, are none, so the last text's go. A fetch
    /// another one took over says nothing (#1057).
    @Test func suggestionsThatCantBeFetchedAreNone() async throws {
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        ProxySettings.set(manual(.http, port: 9), for: profile)
        let fetcher = SuggestionFetcher()
        fetcher.profile = profile
        try #require(!fetcher.debugSessionProxies.isEmpty)
        try #require(SuggestionFetcher.url(for: "zqcat", engine: Library.shared.searchEngine, isOn: SuggestionFetcher.isOn) != nil)
        var answers: [[String]] = []
        fetcher.fetch("zqcat") { _ in answers.append(["replaced"]) }
        fetcher.fetch("zqcats") { answers.append($0) }
        for _ in 0..<200 where answers.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        #expect(answers == [[]])
    }

    @Test func privateWindowsUseTheirProfilesSetting() async throws {
        let scratch = Scratch()
        defer { scratch.done(Profile.defaultID) }
        let window = TabManager(isPrivate: true)
        defer { window.invalidate() }
        let store = try #require(window.privateStore)
        #expect(store.proxyConfigurations.isEmpty)
        ProxySettings.set(manual(.socks5, port: 9), for: window.profile.id)
        #expect(store.proxyConfigurations.count == 1)
        ProxySettings.set(ProxySetting(), for: window.profile.id)
        #expect(store.proxyConfigurations.isEmpty)
    }

    @Test func theSettingSurvivesARelaunch() throws {
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let setting = manual(.https, port: 8443, bypass: ["localhost", "*.corp.example"])
        ProxySettings.set(setting, for: profile)
        // Read back as a new launch reads it: from the file, by a defaults object of its own.
        ProxySettings.defaults.synchronize()
        let again = try #require(UserDefaults(suiteName: scratch.suite))
        let data = try #require(again.data(forKey: ProfileKey.proxy.name(in: profile)))
        #expect(try JSONDecoder().decode(ProxySetting.self, from: data) == setting)
        // A fresh store for the profile takes it before any page loads.
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        #expect(store.proxyConfigurations.count == 1)
        // A file from a later Zigzag, with more in it, still reads.
        let later = Data(#"{"mode":"manual","kind":"quic","host":"proxy.example","port":1080,"bypass":[],"more":1}"#.utf8)
        #expect(try JSONDecoder().decode(ProxySetting.self, from: later) == ProxySetting(mode: .manual, kind: .http, host: "proxy.example", port: 1080))
    }

    @Test func hostsAndPortsAreChecked() {
        #expect(ProxySetting.validHost("proxy.example.com") == "proxy.example.com")
        #expect(ProxySetting.validHost(" 127.0.0.1 ") == "127.0.0.1")
        #expect(ProxySetting.validHost("[::1]") == "::1")
        for bad in ["", "http://proxy.example", "proxy example", "proxy.example:8080", "-bad.example", "a..b", "proxy/example"] {
            #expect(ProxySetting.validHost(bad) == nil, "\(bad)")
        }
        #expect(ProxySetting.isValidPort(1) && ProxySetting.isValidPort(65_535))
        #expect(!ProxySetting.isValidPort(0) && !ProxySetting.isValidPort(65_536))
        #expect(ProxySetting(mode: .manual, host: "proxy.example", port: 70_000).server == nil)
        #expect(ProxySetting.bypassRules(from: "localhost, *.example.com\n10.0.0.1") == ["localhost", "*.example.com", "10.0.0.1"])
    }

    @Test func theReportSaysWhichModeIsOn() {
        let scratch = Scratch()
        let other = UUID()
        defer { scratch.done(other) }
        #expect(ProfileProxy.report(profiles: [Profile.defaultID, other]) == "system")
        ProxySettings.set(ProxySetting(mode: .direct), for: Profile.defaultID)
        ProxySettings.set(ProxySetting(mode: .manual, kind: .socks5, host: "proxy.corp.example", port: 1080, bypass: ["a"]), for: other)
        ProxySignIns.set(ProxySignIns.SignIn(username: "me", password: "secret"), for: other)
        let report = ProfileProxy.report(profiles: [Profile.defaultID, other])
        #expect(report == "direct; another profile manual socks5 elsewhere, 1 bypass rules, with sign-in")
        // Never the server's name or the sign-in.
        #expect(!report.contains("corp") && !report.contains("secret"))
        ProxySettings.set(ProxySetting(mode: .manual, kind: .http, host: "127.0.0.1", port: 7890), for: Profile.defaultID)
        #expect(ProfileProxy.report(profiles: [Profile.defaultID]) == "manual http 127.0.0.1:7890, 0 bypass rules")
        ProxySignIns.set(nil, for: Profile.defaultID)
    }

    // MARK: Secure DNS (#996)

    @Test func secureDNSAsksOnlyItsResolverAndFailsClosed() async throws {
        let resolver = try await LocalResolver()
        defer { resolver.stop() }
        // As the services are given: a name, and the addresses it's known at.
        let given = SecureDNSResolver(url: URL(string: "https://doh.zigzag-test.example:\(resolver.port)/dns-query")!, addresses: ["127.0.0.1"])
        let tunnel = try ProxyTunnel(source: PacSource(data: "function FindProxyForURL() { return 'DIRECT'; }", url: nil, mandatory: false),
                                     bypassingLoopback: false, ignoringSystemProxies: true, resolver: given)
        defer { tunnel.stop() }
        // The name is asked of the resolver, over TLS; it gives no answer, so the page fails rather than look it up plainly.
        #expect(try await connect(through: tunnel, to: "\(unknownName()):443") == 502)
        #expect(resolver.connections > 0)
        #expect(resolver.firstBytes.allSatisfy { $0 == 0x16 } && !resolver.firstBytes.isEmpty)

        // With none, the same tunnel kind never asks it.
        let before = resolver.connections
        let plain = try ProxyTunnel(source: PacSource(data: "function FindProxyForURL() { return 'DIRECT'; }", url: nil, mandatory: false),
                                    bypassingLoopback: false, ignoringSystemProxies: true)
        defer { plain.stop() }
        _ = try await connect(through: plain, to: "\(unknownName()):443")
        #expect(resolver.connections == before)
        // This Mac's names, .local ones and addresses are never asked of it.
        for host in ["localhost", "printer.local", "Printer.Local.", "192.168.1.1", "::1"] { #expect(!ProxyTunnel.usesSecureDNS(host), "\(host)") }
        #expect(ProxyTunnel.usesSecureDNS("example.com"))
    }

    @Test func secureDNSCarriesThePagesOnSystemAndDirect() async throws {
        let resolver = try await LocalResolver()
        defer { resolver.stop() }
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        ProxySettings.setSecureDNS(SecureDNSSetting(mode: .custom, custom: "https://127.0.0.1:\(resolver.port)/dns-query"), for: profile)
        // System, with no proxy in the Mac's settings: through the tunnel.
        #expect(ProfileProxy.secureDNSState(of: profile) == .inUse)
        #expect(store.proxyConfigurations.count == 1)
        #expect(try await title(loading: URL(string: "http://\(unknownName())/")!, in: store) != "through")
        #expect(try await eventually { resolver.connections > 0 })

        ProxySettings.set(ProxySetting(mode: .direct), for: profile)
        #expect(ProfileProxy.secureDNSState(of: profile) == .inUse)
        let before = resolver.connections
        #expect(try await title(loading: URL(string: "http://\(unknownName())/")!, in: store) != "through")
        #expect(try await eventually { resolver.connections > before })
        // No proxy to blame; this resolver can't answer, so the error page names it.
        #expect(ProxyCheck.route(for: URL(string: "https://example.com/")!, in: store) == .secureDNS(server: "127.0.0.1"))
    }

    @Test func offLeavesPagesAsTheyWere() async throws {
        let resolver = try await LocalResolver()
        defer { resolver.stop() }
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        #expect(ProxySettings.secureDNS(for: profile) == SecureDNSSetting())
        #expect(ProfileProxy.secureDNSState(of: profile) == .off)
        #expect(store.proxyConfigurations.isEmpty)
        #expect(SecureDNSRoutes.proxies(for: profile) == nil)
        // Custom with no address yet is off too.
        ProxySettings.setSecureDNS(SecureDNSSetting(mode: .custom), for: profile)
        #expect(ProfileProxy.secureDNSState(of: profile) == .noAddress)
        #expect(store.proxyConfigurations.isEmpty)
        // On, then off again: nothing of its own, and nothing kept.
        ProxySettings.setSecureDNS(SecureDNSSetting(mode: .custom, custom: "https://127.0.0.1:\(resolver.port)/dns-query"), for: profile)
        #expect(store.proxyConfigurations.count == 1)
        ProxySettings.setSecureDNS(SecureDNSSetting(), for: profile)
        #expect(store.proxyConfigurations.isEmpty)
        #expect(SecureDNSRoutes.proxies(for: profile) == nil)
        #expect(ProxySettings.defaults.object(forKey: ProfileKey.secureDNS.name(in: profile)) == nil)
        // Direct is the plain direct tunnel, as before: the resolver is never asked.
        ProxySettings.set(ProxySetting(mode: .direct), for: profile)
        #expect(store.proxyConfigurations.count == 1)
        let before = resolver.connections
        _ = try await title(loading: URL(string: "http://\(unknownName())/")!, in: store)
        #expect(resolver.connections == before)
        #expect(ProfileProxy.configurations(for: ProxySetting(mode: .direct), signIn: nil).key.hasPrefix("direct "))
        #expect(ProfileProxy.configurations(for: ProxySetting(), signIn: nil).key == "system")
    }

    @Test func aProxyThatLooksNamesUpTakesOver() async throws {
        let http = try await LocalProxy()
        defer { http.stop() }
        let scratch = Scratch()
        let work = try await Workspace()
        defer { work.cleanUp(); scratch.done(work.profile.id) }
        let id = work.profile.id
        let store = work.profile.store
        ProxySettings.setSecureDNS(SecureDNSSetting(mode: .quad9), for: id)
        #expect(ProfileProxy.secureDNSState(of: id) == .inUse)
        let rows = ProxySettingsRows()
        rows.show(profile: id)
        #expect(!rows.dnsRow.detailText.contains("doesn’t apply"))

        // The Mac's own proxy, on System: it looks names up, and nothing is tunneled.
        ProfileProxy.systemProxySettings = { ["HTTPSEnable": 1, "HTTPSProxy": "127.0.0.1", "HTTPSPort": 7890] }
        ProfileProxy.macSettingsChanged()
        #expect(ProfileProxy.secureDNSState(of: id) == .macProxy)
        #expect(store.proxyConfigurations.isEmpty)
        #expect(SecureDNSRoutes.proxies(for: id) == nil)
        #expect(rows.dnsRow.detailText.contains("doesn’t apply"))
        ProfileProxy.systemProxySettings = { [:] }
        ProfileProxy.macSettingsChanged()
        #expect(store.proxyConfigurations.count == 1)

        // Manual: the server looks names up.
        ProxySettings.set(manual(.http, port: http.port), for: id)
        #expect(ProfileProxy.secureDNSState(of: id) == .manualProxy)
        #expect(SecureDNSRoutes.proxies(for: id) == nil)
        #expect(rows.dnsRow.detailText.contains("doesn’t apply"))
        #expect(try await title(loading: URL(string: "http://manual-dns.zigzag-test.invalid/")!, in: store) == "through")

        // An extension's proxy in control: the same.
        ProxySettings.set(ProxySetting(mode: .direct), for: id)
        try await work.set(port: http.port)
        guard case .extensionProxy = ProfileProxy.secureDNSState(of: id) else { Issue.record("not the extension's"); return }
        #expect(SecureDNSRoutes.proxies(for: id) == nil)
        #expect(rows.dnsRow.detailText.contains("doesn’t apply"))
        work.profile.installs.setEnabled(work.id, false)
        #expect(ProfileProxy.secureDNSState(of: id) == .inUse)
    }

    @Test func zigzagsOwnFetchesTakeSecureDNS() async throws {
        let resolver = try await LocalResolver()
        defer { resolver.stop() }
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        let fetcher = SuggestionFetcher()
        fetcher.profile = profile
        #expect(fetcher.debugSessionProxies.isEmpty)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-dns-live-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: folder) }
        let live = LiveFolders(file: folder, library: .shared)
        #expect(live.fetcher(for: profile) === live.fetcher)
        let unchanged = URLSessionConfiguration.ephemeral
        unchanged.followsSecureDNS(of: profile)
        #expect(unchanged.proxyConfigurations.isEmpty)
        #expect(SecureDNSRoutes.cookielessSession(for: profile) === URLSession.cookieless)

        ProxySettings.setSecureDNS(SecureDNSSetting(mode: .custom, custom: "https://127.0.0.1:\(resolver.port)/dns-query"), for: profile)
        let route = try #require(SecureDNSRoutes.proxies(for: profile)).map(\.debugDescription)
        #expect(route == store.proxyConfigurations.map(\.debugDescription))
        // Suggestions, a private window's too, live folders, and every session that takes the profile's route.
        #expect(fetcher.debugSessionProxies.map(\.debugDescription) == route)
        fetcher.isPrivate = true
        #expect(fetcher.debugSessionProxies.map(\.debugDescription) == route)
        #expect(live.fetcher(for: profile).session.configuration.proxyConfigurations.map(\.debugDescription) == route)
        let configuration = URLSessionConfiguration.ephemeral
        configuration.followsSecureDNS(of: profile)
        #expect(configuration.proxyConfigurations.map(\.debugDescription) == route)
        // A fetch's name goes to the resolver, and fails with it.
        _ = try? await SecureDNSRoutes.cookielessSession(for: profile).data(for: URLRequest(url: URL(string: "https://\(unknownName())/")!, timeoutInterval: 3))
        #expect(try await eventually { resolver.connections > 0 })
        // Icons, dark pages and the rest take the store's proxies: the same route.
        let before = resolver.connections
        let icons = URLSession(configuration: FaviconStore.makeConfiguration(proxies: store.proxyConfigurations))
        defer { icons.invalidateAndCancel() }
        _ = try? await icons.data(for: URLRequest(url: URL(string: "https://\(unknownName())/favicon.ico")!, timeoutInterval: 3))
        #expect(try await eventually { resolver.connections > before })
    }

    /// An icon, a style sheet or a notification's picture through Secure DNS: neither its name nor its page's is looked
    /// up by this Mac (#1057).
    @Test func whatAPageNamesIsNeverLookedUpPlainly() async throws {
        let resolver = try await LocalResolver()
        defer { resolver.stop() }
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        let page = URL(string: "https://\(unknownName())/")!
        // Off, and with a Manual proxy: the page's own way, as before.
        #expect(!ProfileProxy.pageFetchRoute(in: store, for: page).secureDNS && ProfileProxy.pageFetchRoute(in: store, for: page).proxies.isEmpty)
        ProxySettings.set(manual(.http, port: 9), for: profile)
        #expect(!ProfileProxy.pageFetchRoute(in: store, for: page).secureDNS && !ProfileProxy.pageFetchRoute(profile: profile, for: page).secureDNS)
        #expect(ProfileProxy.pageFetchRoute(profile: profile, for: page).proxies.map(\.debugDescription) == store.proxyConfigurations.map(\.debugDescription))
        ProxySettings.set(ProxySetting(), for: profile)

        ProxySettings.setSecureDNS(SecureDNSSetting(mode: .custom, custom: "https://127.0.0.1:\(resolver.port)/dns-query"), for: profile)
        #expect(ProfileProxy.pageFetchRoute(profile: profile, for: page).secureDNS)
        let icon = URL(string: "https://\(unknownName())/favicon.ico")!, style = URL(string: "https://\(unknownName())/a.css")!
        let picture = URL(string: "https://\(unknownName())/picture.png")!
        let route = ProfileProxy.pageFetchRoute(in: store, for: page)
        #expect(route.secureDNS && route.proxies.count == 1)
        #expect(await FaviconStore.download(icon, for: page, configuration: FaviconStore.makeConfiguration(proxies: route.proxies),
                                            secureDNS: route.secureDNS) == nil)
        #expect(try await eventually { resolver.connections > 0 })
        let before = resolver.connections
        #expect(await DarkPages.fetch(style, route: ProfileProxy.pageFetchRoute(in: store)) == nil)
        #expect(try await eventually { resolver.connections > before })
        #expect(await IconAddress.mayFetch(picture, secureDNS: true))
        // An answer kept from a lookup would be given here instead.
        for url in [page, icon, style, picture] {
            let answer = await IconAddress.addresses(of: url.host()!, resolver: { _ in [[10, 0, 0, 1]] })
            #expect(answer == [[10, 0, 0, 1]], "\(url)")
        }
        // An address as written is still refused, for a page on the web.
        for address in ["http://192.168.1.1/i.png", "http://127.0.0.1./i.png", "http://localhost/i.png", "http://printer.local/i.png", "file:///etc/hosts"] {
            let url = URL(string: address)!
            #expect(await !FaviconStore.mayFetch(url, for: page, secureDNS: true), "\(address)")
            #expect(await !DarkPages.fetchable(url, proxied: true, secureDNS: true), "\(address)")
            #expect(await !IconAddress.mayFetch(url, secureDNS: true), "\(address)")
        }
    }

    /// A tab closed before its page said which icons it has: they're still asked for through Secure DNS (#1057).
    @Test func aClosedTabsIconIsNeverLookedUpPlainly() async throws {
        let resolver = try await LocalResolver()
        defer { resolver.stop() }
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        ProfileProxy.follow(configuration.websiteDataStore, profile: profile)
        ProxySettings.setSecureDNS(SecureDNSSetting(mode: .custom, custom: "https://127.0.0.1:\(resolver.port)/dns-query"), for: profile)
        let page = URL(string: "https://\(unknownName())/")!
        let tab = Tab(url: nil, spaceID: UUID(), configuration: configuration)
        let webView = tab.ensureWebView()
        webView.loadHTMLString("<p>Hi</p>", baseURL: page)
        #expect(webView.url == page)
        // Nothing has answered yet, so every answer comes after the close.
        tab.pageIconsChanged()
        tab.close()
        #expect(tab.webView == nil)
        #expect(try await eventually { resolver.connections > 0 })
        let answer = await IconAddress.addresses(of: page.host()!, resolver: { _ in [[10, 0, 0, 1]] })
        #expect(answer == [[10, 0, 0, 1]])
    }

    /// With no lookup here, the tunnel checks where a name leads: `localhost` answers this Mac, as a name on the web may.
    @Test func whatAPageNamesIsOpenedOnlyAtAPublicAddress() async throws {
        let site = try await LocalProxy()
        defer { site.stop() }
        let resolver = SecureDNSResolver(url: URL(string: "https://127.0.0.1:9/dns-query")!, addresses: ["127.0.0.1"])
        let tunnel = try ProxyTunnel(source: PacSource(data: "function FindProxyForURL() { return 'DIRECT'; }", url: nil, mandatory: false),
                                     bypassingLoopback: false, ignoringSystemProxies: true, resolver: resolver)
        defer { tunnel.stop() }
        let named = "localhost:\(site.port)", elsewhere = ProxyTunnel.publicUsername(for: "www.example.com")
        let intranet = ProxyTunnel.publicUsername(for: "localhost")
        #expect(try await connect(through: tunnel, to: named, as: ProxyTunnel.publicUsername()) == 502)
        #expect(try await connect(through: tunnel, to: named, as: elsewhere) == 502)
        #expect(try await connect(through: tunnel, to: "127.0.0.1:\(site.port)", as: elsewhere) == 502)
        // A page there too has its own site's, never another's.
        #expect(try await connect(through: tunnel, to: named, as: intranet) == 200)
        #expect(try await connect(through: tunnel, to: named) == 200)
        #expect(try await connect(through: tunnel, to: named, as: intranet) == 200)
        #expect(try await connect(through: tunnel, to: "127.0.0.1:\(site.port)", as: intranet) == 502)
        #expect(try await connect(through: tunnel, to: named, as: elsewhere) == 502)
        // No other name has the tunnel's password.
        #expect(try await connect(through: tunnel, to: named, as: "someone") == 407)
        #expect(ProxyTunnel.publicUsername(for: "2606:2800::1") == ProxyTunnel.publicUsername())
    }

    /// An intranet page's own site on its network, as `FaviconSourceTests.anIntranetPageGetsItsOwnSitesIconsFromItsNetwork`.
    @Test func onlyAnIntranetPagesOwnSiteIsOpenedOnItsNetwork() {
        #expect(ProxyTunnel.isOwn("jira.corp-x.com", of: "jira.corp-x.com", pageOnNetwork: true))
        #expect(ProxyTunnel.isOwn("assets.corp-x.com", of: "jira.corp-x.com", pageOnNetwork: true))
        #expect(!ProxyTunnel.isOwn("nas.other-x.com", of: "jira.corp-x.com", pageOnNetwork: true))
        // A page on the web can't point at its own site's name on the network, nor at its own name once that moves there.
        #expect(!ProxyTunnel.isOwn("lan.web-x.com", of: "www.web-x.com", pageOnNetwork: false))
        #expect(!ProxyTunnel.isOwn("www.web-x.com", of: "www.web-x.com", pageOnNetwork: false))
        // A saved page not opened yet has the icon at its own name.
        #expect(ProxyTunnel.isOwn("jira.corp-x.com", of: "jira.corp-x.com", pageOnNetwork: nil))
        #expect(!ProxyTunnel.isOwn("assets.corp-x.com", of: "jira.corp-x.com", pageOnNetwork: nil))
        #expect(!ProxyTunnel.isOwn("jira.corp-x.com", of: "", pageOnNetwork: nil))
    }

    @Test func theSecureDNSSettingSurvivesARelaunch() throws {
        let scratch = Scratch()
        let profile = UUID()
        defer { scratch.done(profile) }
        let setting = SecureDNSSetting(mode: .custom, custom: "https://dns.example/dns-query")
        ProxySettings.setSecureDNS(setting, for: profile)
        ProxySettings.defaults.synchronize()
        let again = try #require(UserDefaults(suiteName: scratch.suite))
        let data = try #require(again.data(forKey: ProfileKey.secureDNS.name(in: profile)))
        #expect(try JSONDecoder().decode(SecureDNSSetting.self, from: data) == setting)
        // A fresh store for the profile takes it before any page loads.
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        #expect(store.proxyConfigurations.count == 1)
        // One from a later Zigzag, with a mode this one doesn't know, reads as off.
        let later = Data(#"{"mode":"odoh","custom":"","more":1}"#.utf8)
        #expect(try JSONDecoder().decode(SecureDNSSetting.self, from: later) == SecureDNSSetting())
    }

    @Test func customAddressesAreChecked() {
        #expect(SecureDNSSetting.validURL("https://dns.example/dns-query")?.absoluteString == "https://dns.example/dns-query")
        #expect(SecureDNSSetting.validURL(" https://127.0.0.1:8443/dns-query ") != nil)
        for bad in ["", "dns.example", "http://dns.example/dns-query", "https://", "https://me:pw@dns.example/", "https://dns example/", "https://dns.example:99999/"] {
            #expect(SecureDNSSetting.validURL(bad) == nil, "\(bad)")
        }
        #expect(SecureDNSSetting(mode: .custom, custom: "http://dns.example").resolver == nil)
        #expect(SecureDNSSetting(mode: .cloudflare).resolver == .cloudflare)
        #expect(SecureDNSResolver.cloudflare.addresses.contains("1.1.1.1"))
    }

    /// Counts calls from any thread.
    nonisolated final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        var count: Int { lock.withLock { value } }
        func add() { lock.withLock { value += 1 } }
    }

    @Test func anUnreachableResolverFailsInSeconds() async throws {
        // Nothing listens on the discard port.
        let given = SecureDNSResolver(url: URL(string: "https://127.0.0.1:9/dns-query")!, addresses: ["127.0.0.1"])
        let checks = Counter()
        let tunnel = try ProxyTunnel(source: PacSource(data: "function FindProxyForURL() { return 'DIRECT'; }", url: nil, mandatory: false),
                                     bypassingLoopback: false, ignoringSystemProxies: true, resolver: given,
                                     resolverCheck: { checks.add(); return await ProxyTunnel.reaches($0) })
        defer { tunnel.stop() }
        let started = Date()
        // A page's many connections at once: one check, and they all fail with it.
        var statuses: [Int] = []
        await withTaskGroup(of: Int.self) { group in
            for name in (0..<6).map({ _ in unknownName() }) {
                group.addTask { (try? await self.connect(through: tunnel, to: "\(name):443")) ?? -1 }
            }
            for await status in group { statuses.append(status) }
        }
        #expect(statuses == Array(repeating: 502, count: 6))
        #expect(Date().timeIntervalSince(started) < 5)
        #expect(checks.count == 1)
        #expect(tunnel.resolverDown)
        #expect(!(await ProxyTunnel.reaches(given)))
    }

    @Test func aResolverThatCanBeReachedKeepsTheNormalTimeout() async throws {
        let resolver = try await LocalResolver()
        defer { resolver.stop() }
        let given = SecureDNSResolver(url: URL(string: "https://127.0.0.1:\(resolver.port)/dns-query")!, addresses: ["127.0.0.1"])
        let tunnel = try ProxyTunnel(source: PacSource(data: "function FindProxyForURL() { return 'DIRECT'; }", url: nil, mandatory: false),
                                     bypassingLoopback: false, ignoringSystemProxies: true, resolver: given, resolverCheck: { _ in true })
        // A slow lookup with the resolver up is left to the 30 second timeout, as for any slow site.
        let answered = ProxyBox<Int>()
        let name = unknownName()
        Task { _ = answered.set((try? await connect(through: tunnel, to: "\(name):443")) ?? -1) }
        try await Task.sleep(for: .seconds(4))
        #expect(answered.value == nil)
        #expect(!tunnel.resolverDown)
        tunnel.stop()
    }

    @Test func theReportSaysTheSecureDNSModeNeverTheAddress() {
        let scratch = Scratch()
        let other = UUID()
        defer { scratch.done(Profile.defaultID, other) }
        #expect(ProfileProxy.secureDNSReport(profiles: [Profile.defaultID, other]) == "off")
        ProxySettings.setSecureDNS(SecureDNSSetting(mode: .cloudflare), for: Profile.defaultID)
        ProxySettings.setSecureDNS(SecureDNSSetting(mode: .custom, custom: "https://dns.corp.example/dns-query"), for: other)
        ProxySettings.set(manual(.http, port: 7890), for: other)
        let report = ProfileProxy.secureDNSReport(profiles: [Profile.defaultID, other])
        #expect(report == "cloudflare; another profile custom, not in use: the manual proxy")
        #expect(!report.contains("corp"))
        ProxySettings.set(ProxySetting(), for: other)
    }
}

/// What a page's error page says when a proxy is in the way (#697), with real failures from local proxies.
@MainActor
@Suite(.serialized)
struct ProxyFailureTests {
    /// Follows one load: its error, or its title once it finished. Sign-ins go to Zigzag's own prompt, in `window`.
    fileprivate final class Load: NSObject, WKNavigationDelegate {
        var error: NSError?
        var finished = false
        let window: NSWindow?
        init(window: NSWindow? = nil) { self.window = window }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finished = true }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { self.error = error as NSError }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { self.error = error as NSError }
        func webView(_ webView: WKWebView, respondTo challenge: URLAuthenticationChallenge) async -> (URLSession.AuthChallengeDisposition, URLCredential?) {
            await AuthenticationPrompt.respond(to: challenge, window: window, store: webView.configuration.websiteDataStore, page: webView)
        }
    }

    fileprivate func load(_ url: URL, in store: WKWebsiteDataStore, window: NSWindow? = nil, while waiting: (() -> Void)? = nil) async throws -> (WKWebView, Load) {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
        let load = Load(window: window)
        page.navigationDelegate = load
        window?.contentView = page
        page.load(URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10))
        for _ in 0..<300 where load.error == nil && !load.finished {
            waiting?()
            try await Task.sleep(for: .milliseconds(50))
        }
        return (page, load)
    }

    /// An extension's proxy that's down, cuts the connection or can't open the way: never "offline" or "a typo",
    /// and the page names the extension and its proxy.
    @Test func aFailingExtensionProxyIsNamed() async throws {
        let work = try await ProfileProxyTests.Workspace()
        defer { work.cleanUp() }
        let url = URL(string: "https://proxied.zigzag-test.invalid/")!
        let name = work.profile.extensions.displayName(for: work.id)
        let closes = try await ProfileProxyTests.LocalProxy(failing: .closes), refuses = try await ProfileProxyTests.LocalProxy(failing: .refusesTunnel)
        defer { closes.stop(); refuses.stop() }
        // Port 9 (discard) has nothing listening.
        for port in [9, closes.port, refuses.port] {
            try await work.set(port: port)
            let (_, load) = try await load(url, in: work.profile.store)
            let error = try #require(load.error, "\(port)")
            let route = ProxyCheck.route(for: url, in: work.profile.store)
            #expect(route == .fromExtension(name: name, server: "127.0.0.1:\(port)"), "\(port) \(error.code)")
            #expect(ErrorPage.blamesProxy(error, url: url), "\(port) \(error.code)")
            #expect(ErrorPage.kind(of: error, url: url, proxy: route) == .proxy, "\(port) \(error.code)")
            let (title, message) = ErrorPage.describe(error, url: url, proxy: route)
            #expect(title == "Can’t open this site" && message.contains(name) && message.contains("127.0.0.1:\(port)"), "\(port)")
        }
        // An address the extension sends around its proxy isn't blamed on it.
        let value: [String: Any] = ["mode": "fixed_servers", "rules": ["singleProxy": ["host": "127.0.0.1", "port": 9], "bypassList": ["*.zigzag-test.invalid"]]]
        _ = try await work.profile.extensions.bridge.proxy.call("settings.set", args: [["value": value]], extensionID: work.id)
        #expect(ProxyCheck.route(for: url, in: work.profile.store) == nil)
    }

    /// A proxy setting Zigzag can't follow (auto-detection): the failed set is named on the page until the extension sets one it can, clears
    /// it, or is turned off.
    @Test func aProxyZigzagCantUseIsNamed() async throws {
        let work = try await ProfileProxyTests.Workspace()
        defer { work.cleanUp() }
        let url = URL(string: "https://example.zigzag-test.invalid/")!
        let proxy = work.profile.extensions.bridge.proxy
        let name = work.profile.extensions.displayName(for: work.id)
        let pac: [String: Any] = ["mode": "auto_detect"]
        await #expect(throws: BridgeError.self) { _ = try await proxy.call("settings.set", args: [["value": pac]], extensionID: work.id) }
        #expect(work.profile.store.proxyConfigurations.isEmpty)
        let route = ProxyCheck.route(for: url, in: work.profile.store)
        #expect(route == .refusedFromExtension(name: name))
        let failure = NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)
        #expect(ErrorPage.describe(failure, url: url, proxy: route).1.contains("\(name) set a kind of proxy Zigzag can’t use yet"))
        #expect(proxy.summary == "\(name) set one Zigzag can't use")
        try await work.set(port: 9)
        #expect(ProxyCheck.route(for: url, in: work.profile.store) == .fromExtension(name: name, server: "127.0.0.1:9"))
        await #expect(throws: BridgeError.self) { _ = try await proxy.call("settings.set", args: [["value": pac]], extensionID: work.id) }
        _ = try await proxy.call("settings.clear", args: [[:]], extensionID: work.id)
        #expect(ProxyCheck.route(for: url, in: work.profile.store) != .refusedFromExtension(name: name))
        await #expect(throws: BridgeError.self) { _ = try await proxy.call("settings.set", args: [["value": pac]], extensionID: work.id) }
        work.profile.installs.setEnabled(work.id, false)
        #expect(ProxyCheck.route(for: url, in: work.profile.store) != .refusedFromExtension(name: name))
    }

    /// An extension's proxy that wants a password its extension didn't give: Zigzag asks for it, as Chrome does,
    /// rather than refusing, and the page loads through the proxy with it.
    @Test func aProxyThatWantsAPasswordIsAskedFor() async throws {
        let proxy = try await ProfileProxyTests.LocalProxy(failing: .wantsPassword)
        defer { proxy.stop() }
        let work = try await ProfileProxyTests.Workspace()
        defer { work.cleanUp() }
        try await work.set(port: proxy.port)
        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderBack(nil)
        defer { window.orderOut(nil) }
        let space = URLProtectionSpace(proxyHost: "127.0.0.1", port: proxy.port, type: NSURLProtectionSpaceHTTPSProxy, realm: "test",
                                       authenticationMethod: NSURLAuthenticationMethodHTTPBasic)
        let key = AuthenticationPrompt.proxyKey(space, store: work.profile.store)
        var answered = 0
        let (page, load) = try await load(URL(string: "http://signed-in.zigzag-test.invalid/")!, in: work.profile.store, window: window) {
            if PageDialogSheet.answer(tag: key, with: ["me", "secret"]) { answered += 1 }
        }
        // One sheet, however many connections to the proxy ask.
        #expect(answered == 1)
        #expect(load.error == nil && load.finished, "\(proxy.requests) \(String(describing: load.error))")
        let title = try await page.evaluateJavaScript("document.title") as? String
        #expect(title == "through")
    }

    /// With no one to ask (no window), a proxy's sign-in is left to the system rather than refused outright.
    @Test func aProxySignInWithNoWindowIsLeftToTheSystem() async throws {
        let space = URLProtectionSpace(proxyHost: "127.0.0.1", port: 7890, type: NSURLProtectionSpaceHTTPSProxy, realm: nil,
                                       authenticationMethod: NSURLAuthenticationMethodHTTPBasic)
        final class Sender: NSObject, URLAuthenticationChallengeSender {
            func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
            func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
            func cancel(_ challenge: URLAuthenticationChallenge) {}
        }
        let challenge = URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil, previousFailureCount: 0, failureResponse: nil, error: nil, sender: Sender())
        let page = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        page.loadHTMLString("<p>x</p>", baseURL: URL(string: "https://elsewhere.example/"))
        let answer = await AuthenticationPrompt.respond(to: challenge, window: nil, store: page.configuration.websiteDataStore, page: page)
        #expect(answer.0 == .performDefaultHandling)
    }

    /// A profile's Secure DNS server that can't be reached: the page fails in seconds and names the server, never its
    /// whole address.
    @Test func anUnreachableSecureDNSServerIsNamed() async throws {
        let saved = (ProxySettings.defaults, ProfileProxy.systemProxySettings)
        let suite = "ProxyFailureTests-\(UUID().uuidString)"
        ProxySettings.defaults = try #require(UserDefaults(suiteName: suite))
        ProfileProxy.systemProxySettings = { [:] }
        let profile = UUID()
        defer {
            ProxySettings.setSecureDNS(SecureDNSSetting(), for: profile)
            ProxySettings.defaults.removeScratchSuite(suite)
            ProxySettings.defaults = saved.0
            ProfileProxy.systemProxySettings = saved.1
        }
        let store = WKWebsiteDataStore.nonPersistent()
        ProfileProxy.follow(store, profile: profile)
        // Nothing listens on the discard port.
        ProxySettings.setSecureDNS(SecureDNSSetting(mode: .custom, custom: "https://127.0.0.1:9/dns-query"), for: profile)
        let url = URL(string: "https://zz-\(UUID().uuidString.lowercased()).example.com/")!
        let started = Date()
        let (_, load) = try await load(url, in: store)
        let error = try #require(load.error)
        #expect(Date().timeIntervalSince(started) < 5, "\(error)")
        let route = ProxyCheck.route(for: url, in: store)
        #expect(route == .secureDNS(server: "127.0.0.1"))
        #expect(ErrorPage.blamesProxy(error, url: url), "\(error.code)")
        #expect(ErrorPage.kind(of: error, url: url, proxy: route) == .proxy)
        let (_, message) = ErrorPage.describe(error, url: url, proxy: route)
        #expect(message.contains("Secure DNS server 127.0.0.1") && message.contains("Settings › Network"), "\(message)")
        #expect(!message.contains("dns-query") && !message.contains(":9"))
        #expect(route?.summary.contains("127.0.0.1") == false)
        // The known servers by name, and Custom by its host alone.
        #expect(SecureDNSSetting(mode: .quad9).serverName == "Quad9")
        #expect(SecureDNSSetting(mode: .custom, custom: "https://dns.example:8443/dns-query").serverName == "dns.example")
        // A site at an address looks no name up, so its failures aren't the server's.
        #expect(ProxyCheck.route(for: URL(string: "https://192.0.2.1/")!, in: store) == nil)
    }

    /// Pages in a store with the Mac's kind of proxy settings (WebKit's own, as System Settings gives them) go as
    /// Safari's do: through the HTTP or SOCKS proxy, around it for the bypass list, and by a PAC file. Zigzag's stores
    /// set none of their own (ProfileProxyTests), so this is what its pages do with the Mac's settings.
    @Test func theMacsKindOfSettingsRouteAsInSafari() async throws {
        let http = try await ProfileProxyTests.LocalProxy()
        defer { http.stop() }
        func store(_ settings: [String: Any]) throws -> WKWebsiteDataStore {
            let type = try #require(NSClassFromString("_WKWebsiteDataStoreConfiguration") as? NSObject.Type)
            let made = try #require(type.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject)
            let configuration = try #require(made.perform(NSSelectorFromString("initNonPersistentConfiguration"))?.takeUnretainedValue() as? NSObject)
            configuration.setValue(settings, forKey: "proxyConfiguration")
            let blank = try #require(WKWebsiteDataStore.perform(NSSelectorFromString("alloc"))?.takeUnretainedValue() as? NSObject)
            return try #require(blank.perform(NSSelectorFromString("_initWithConfiguration:"), with: configuration)?.takeUnretainedValue() as? WKWebsiteDataStore)
        }
        let url = URL(string: "http://site.zigzag-test.invalid/")!
        let settings: [String: Any] = ["HTTPEnable": 1, "HTTPProxy": "127.0.0.1", "HTTPPort": http.port, "HTTPSEnable": 1, "HTTPSProxy": "127.0.0.1",
                                       "HTTPSPort": http.port, "ExceptionsList": ["*.bypass.invalid"]]
        func checkRoute(_ address: URL, using settings: [String: Any]) async throws {
            let (page, result) = try await load(address, in: try store(settings))
            try #require(result.finished, "Proxy load failed for \(address): \(String(describing: result.error))")
            #expect(http.requests.contains { $0.contains(address.absoluteString) })
            let title = try await page.evaluateJavaScript("document.title") as? String
            #expect(title == "through")
        }
        try await checkRoute(url, using: settings)
        #expect(ProxyCheck.localProxy(in: settings, for: url) == "127.0.0.1:\(http.port)")
        // Around the proxy: it never hears of the address, and the error page doesn't blame it.
        let around = URL(string: "http://www.bypass.invalid/")!
        let before = http.requests.count
        _ = try await load(around, in: try store(settings))
        #expect(http.requests.count == before)
        #expect(ProxyCheck.localProxy(in: settings, for: around) == nil)
        // A PAC file: its answer for each address.
        let pac = "function FindProxyForURL(url, host) { return dnsDomainIs(host, '.bypass.invalid') ? 'DIRECT' : 'PROXY 127.0.0.1:\(http.port)'; }"
        let auto: [String: Any] = ["ProxyAutoConfigEnable": 1, "ProxyAutoConfigJavaScript": pac]
        try await checkRoute(URL(string: "http://paced.zigzag-test.invalid/")!, using: auto)
        let counted = http.requests.count
        _ = try await load(around, in: try store(auto))
        #expect(http.requests.count == counted)
        // SOCKS alone carries both kinds of address.
        #expect(ProxyCheck.localProxy(in: ["SOCKSEnable": 1, "SOCKSProxy": "127.0.0.1", "SOCKSPort": 7891], for: URL(string: "https://x.example/")!) == "127.0.0.1:7891")
    }
}
