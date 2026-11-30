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
        #expect(throws: BridgeError.self) { try ProxyRules.parse(["mode": "pac_script", "pacScript": ["data": "function FindProxyForURL() { return 'DIRECT'; }"]]) }
        #expect(throws: BridgeError.self) { try ProxyRules.parse(["mode": "auto_detect"]) }
        #expect(throws: BridgeError.self) { try ProxyRules.parse(["mode": "nonsense"]) }
        #expect(try ProxyRules.parse(["mode": "system"]) == .system)
        #expect(try ProxyRules.parse(["mode": "direct"]) == .system)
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
        #expect(BridgeProxy.setting(from: Data(#"{"mode":"pac_script","pacScript":{"url":"http://wpad/wpad.dat"}}"#.utf8)) == nil)
        #expect(BridgeProxy.setting(from: Data(#"{"mode":"fixed_ser"#.utf8)) == nil)
    }
}

/// Whose proxy pages use (#647): the Mac's own unless an extension that's on sets one, and never one left behind.
@MainActor
@Suite(.serialized)
struct ProfileProxyTests {
    /// A one-reply HTTP proxy on loopback: answers every request, CONNECT tunnels too, with a page titled "through".
    nonisolated private final class LocalProxy: @unchecked Sendable {
        private let listener: NWListener
        private let queue = DispatchQueue(label: "zigzag-test-proxy")
        private let lock = NSLock()
        private var seen: [String] = []
        private(set) var port = 0

        init() async throws {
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
    private final class Workspace {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-profile-proxy-\(UUID().uuidString)")
        let profile = Profile(id: UUID())
        private(set) var id = ""

        init() async throws {
            try FileManager.default.createDirectory(at: folder.appendingPathComponent("Extensions"), withIntermediateDirectories: true)
            ExtensionStore.rootOverride = folder.appendingPathComponent("Extensions", isDirectory: true)
            ExtensionStore.forgetWhatWasRead()
            while !profile.extensions.finishedLoading { await Task.yield() }
            let manifest: [String: Any] = ["manifest_version": 3, "name": "Proxy setter", "version": "1.0",
                                           "browser_specific_settings": ["gecko": ["id": "proxy-setter@example.com"]],
                                           "permissions": ["proxy"], "background": ["service_worker": "bg.js"]]
            guard case .success(let prepared) = await ExtensionStore.prepareInstallXPI(data: try XPIArchive.xpi(manifest, files: ["bg.js": Data("// none".utf8)])) else {
                throw CocoaError(.fileReadCorruptFile)
            }
            guard case .success = await ExtensionStore.finishInstall(prepared, in: profile) else { throw CocoaError(.fileWriteUnknown) }
            id = prepared.id
        }

        var proxyFile: URL { profile.installs.folder(for: id).appendingPathComponent("proxy.json") }

        func set(port: Int) async throws {
            let value: [String: Any] = ["mode": "fixed_servers", "rules": ["singleProxy": ["scheme": "http", "host": "127.0.0.1", "port": port]]]
            _ = try await profile.extensions.bridge.proxy.call("settings.set", args: [["value": value]], extensionID: id)
        }

        /// As at launch: its kept proxy applied before it has loaded.
        func restoredWithoutLoading(port: Int) async throws {
            try await set(port: port)
            profile.extensions.unload(id)
            try JSONSerialization.data(withJSONObject: ["mode": "fixed_servers", "rules": ["singleProxy": ["scheme": "http", "host": "127.0.0.1", "port": port]]])
                .write(to: proxyFile)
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
            if !page.isLoading, page.title != "through", page.estimatedProgress >= 1 { break }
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
}
