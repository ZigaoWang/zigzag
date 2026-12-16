import Foundation
import JavaScriptCore
import Testing
@testable import Zigzag

/// One table of hosts, and every loopback decision in the app rooted at `LocalAddress` / `Loopback`.
@MainActor
@Suite("Loopback")
struct LoopbackTests {
    private static let loopbackHosts = [
        "localhost", "localhost.", "LOCALHOST.", "foo.localhost", "my_app.localhost", "foo.localhost.", "a.b.localhost.",
        "127.0.0.1", "127.0.0.2", "127.8.9.10", "127.255.255.254", "127.0.0.1.", "127.42.0.9",
        "::1", "[::1]", "0:0:0:0:0:0:0:1", "[0:0:0:0:0:0:0:1]", "::1%lo0", "[::1%25lo0]",
        "::ffff:127.0.0.1", "[::ffff:127.0.0.1]", "::ffff:127.0.0.2", "::ffff:127.255.0.1", "::ffff:7f00:1",
        "0:0:0:0:0:ffff:7f00:1", "::127.0.0.1", "::7f00:2",
    ]

    private static let remoteHosts = [
        "example.com", "localhost.example.com", "foo.localhost.example", "notlocalhost", "localhost.localdomain",
        "127.0.0.1.example.com", "127.example.com", "127.0.0.999", "128.0.0.1", "10.0.0.1", "192.168.1.1",
        "::2", "::", "fe80::1", "fe80::1%lo0", "::ffff:128.0.0.1", "::ffff:192.168.1.1", "127.0.0.1:80",
        "::1%lo0%extra", "::1%lo 0", "[::1%lo0/lo1]", String(repeating: "a", count: 64) + ".localhost",
        "", " ", "[localhost]", "[127.0.0.1]", "localhost..", ".localhost", "foo..localhost",
    ]

    @Test func addressesParseIntoTheirForms() {
        #expect(LocalAddress("127.0.0.2")?.kind == .ipv4([127, 0, 0, 2]))
        #expect(LocalAddress("127.0.0.2.")?.kind == .ipv4([127, 0, 0, 2]))
        #expect(LocalAddress("FOO.LocalHost.")?.kind == .name("foo.localhost"))
        #expect(LocalAddress("FOO.LocalHost.")?.host == "foo.localhost")
        #expect(LocalAddress("::ffff:127.0.0.1")?.kind == .ipv6([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0xff, 0xff, 127, 0, 0, 1]))
        #expect(LocalAddress("[::1]")?.kind == .ipv6([0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1]))
        #expect(LocalAddress("::1%lo0")?.host == "::1")
        #expect(LocalAddress("127.0.0.999") == nil)
        #expect(LocalAddress("not a host") == nil)
        #expect(LocalAddress(" ") == nil)
    }

    @Test func defaultPortsComeFromTheOneTable() {
        #expect(LocalAddress.defaultPort(for: "http") == 80)
        #expect(LocalAddress.defaultPort(for: "HTTP") == 80)
        #expect(LocalAddress.defaultPort(for: "https") == 443)
        #expect(LocalAddress.defaultPort(for: "ws") == 80)
        #expect(LocalAddress.defaultPort(for: "wss") == 443)
        #expect(LocalAddress.defaultPort(for: "socks5") == 1080)
        #expect(LocalAddress.defaultPort(for: "PROXY") == 80)
        #expect(LocalAddress.defaultPort(for: "socks4a") == nil)
        #expect(LocalAddress.defaultPort(for: "ftp") == nil)
        #expect(LocalAddress.defaultPort(for: nil) == nil)
        #expect(Loopback.defaultPort(for: "https") == 443)
    }

    @Test func theHostPredicateAgreesAcrossEveryCopy() {
        for host in Self.loopbackHosts {
            #expect(LocalAddress(host)?.isLoopback == true, "\(host) parses as loopback")
            #expect(Loopback.isLoopback(host: host), "\(host) Loopback")
            #expect(LocalReceivers.isLoopback(host: host), "\(host) LocalReceivers")
            #expect(ProxyTunnel.isLoopback(host), "\(host) ProxyTunnel")
            #expect(WebSocketBridge.isLoopback(host), "\(host) WebSocketBridge")
            #expect(ProxyCheck.isOnThisMac(host), "\(host) ProxyCheck")
            #expect(ProxyRules.excludes(Loopback.excludedDomains, host: host), "\(host) ProxyRules")
        }
        for host in Self.remoteHosts {
            #expect(LocalAddress(host)?.isLoopback != true, "\(host) is not loopback")
            #expect(!Loopback.isLoopback(host: host), "\(host) Loopback")
            #expect(!LocalReceivers.isLoopback(host: host), "\(host) LocalReceivers")
            #expect(!ProxyTunnel.isLoopback(host), "\(host) ProxyTunnel")
            #expect(!WebSocketBridge.isLoopback(host), "\(host) WebSocketBridge")
            #expect(!ProxyCheck.isOnThisMac(host), "\(host) ProxyCheck")
            // WebKit's bypass list matches names by suffix, so only hosts that parse are this predicate's to answer.
            if LocalAddress(host) != nil {
                #expect(!ProxyRules.excludes(Loopback.excludedDomains, host: host), "\(host) ProxyRules")
            }
        }
    }

    @Test func theURLPredicatesAgree() throws {
        let urls: [(String, Bool)] = [
            ("http://localhost:9990/callback", true),
            ("http://localhost.:9990", true),
            ("http://foo.localhost:9990/x", true),
            ("http://foo.localhost.:9990/x", true),
            ("ws://foo.localhost:9990/socket", true),
            ("http://127.0.0.2:9990", true),
            ("http://127.8.9.10/", true),
            ("http://[::1]:9990/", true),
            ("http://[::ffff:127.0.0.1]:9990/", true),
            ("http://[::1%25lo0]:9990/", true),
            ("http://[0:0:0:0:0:0:0:1]/", true),
            ("https://example.com/", false),
            ("http://127.0.0.1.example.com/", false),
            ("http://127.0.0.999/", false),
            ("http://128.0.0.1/", false),
            ("http://192.168.1.1/", false),
        ]
        for (text, expected) in urls {
            let url = try #require(URL(string: text), "\(text)")
            #expect(Loopback.isLoopback(url) == expected, "\(text) Loopback")
            #expect(ExtensionFetchRequests.isLoopback(url) == expected, "\(text) ExtensionFetchRequests")
            #expect(LocalReceivers.isLoopback(url) == expected, "\(text) LocalReceivers")
            #expect(ErrorPage.isOnThisMac(url) == expected, "\(text) ErrorPage")
            #expect(DownloadHandoff.serviceIsOnThisMac(text) == expected, "\(text) DownloadHandoff")
        }
        // The local-receiver door catches http and ws only, not the schemes WebKit doesn't block.
        #expect(LocalReceivers.isLoopback(try #require(URL(string: "ws://localhost:9990"))))
        #expect(!LocalReceivers.isLoopback(try #require(URL(string: "https://localhost:9990"))))
        #expect(!LocalReceivers.isLoopback(try #require(URL(string: "wss://localhost:9990"))))
        #expect(ExtensionFetchRequests.isLoopback(try #require(URL(string: "https://127.0.0.2:9990"))))
    }

    @Test func theMCPChecksAgree() {
        func authority(_ host: String) -> String {
            host.contains(":") && !host.hasPrefix("[") ? "[\(host)]" : host
        }
        for host in Self.loopbackHosts {
            #expect(MCPAccess.hostAllowed("\(authority(host)):39217"), "\(host) Host")
            #expect(MCPAccess.originAllowed("http://\(authority(host)):39217"), "\(host) Origin")
            #expect(MCPAccess.originAllowed("https://\(authority(host))"), "\(host) Origin on 443")
        }
        for host in Self.remoteHosts {
            #expect(!MCPAccess.hostAllowed("\(authority(host)):39217"), "\(host) Host")
            #expect(!MCPAccess.originAllowed("http://\(authority(host)):39217"), "\(host) Origin")
            #expect(!MCPAccess.originAllowed("https://\(authority(host))"), "\(host) Origin on 443")
        }
    }

    @Test func theBypassListIsBuiltFromTheRegistry() {
        #expect(Loopback.excludedDomains == ["localhost", "127.0.0.1", "::1"])
        #expect(ProxyRules.implicitlyExcluded == Loopback.excludedDomains)
        #expect(ProxyRules.excludedDomains([]) == Loopback.excludedDomains)
        #expect(ProxyRules.excludedDomains(["<-loopback>", "localhost"]) == ["localhost"])
        #expect(!ProxyRules.excludes(["127.0.0.1"], host: "127.0.0.2"))
        #expect(ProxyRules.excludes(["127.0.0.1"], host: "127.0.0.1"))
        #expect(!ProxyRules.excludes(["localhost"], host: "127.0.0.2"))
    }

    @Test func theScriptRuleMatchesTheParsedPredicate() throws {
        let context = try #require(JSContext())
        context.evaluateScript(Loopback.jsSource)
        #expect(context.exception == nil)
        for (host, expected) in Self.loopbackHosts.map({ ($0, true) }) + Self.remoteHosts.map({ ($0, false) }) {
            let data = try JSONSerialization.data(withJSONObject: [host], options: [])
            let array = String(decoding: data, as: UTF8.self)
            let literal = String(array.dropFirst().dropLast())
            let value = context.evaluateScript("__zigzagLoopbackHost(\(literal))")
            #expect(context.exception == nil, "\(host) script error: \(String(describing: context.exception))")
            #expect(value?.toBool() == expected, "\(host) script predicate")
        }
    }

    @Test func bothScriptsCarryTheSharedRule() {
        let bridge = ExtensionBridgeScript.source
        #expect(bridge.contains("__zigzagLoopbackHost = (host)"))
        #expect(!bridge.contains("__ZIGZAG_LOOPBACK__"))
        #expect(bridge.contains("const localLoopback = (url) => url.protocol === 'http:' && __zigzagLoopbackHost(url.hostname)"))
        let shim = LocalReceiverShim.source(for: "https://creator.zerowork.io")
        #expect(shim.contains("__zigzagLoopbackHost = (host)"))
        #expect(!shim.contains("__ZIGZAG_LOOPBACK__"))
        #expect(shim.contains("const isLoopback = (url) => url.protocol === 'http:' && __zigzagLoopbackHost(url.hostname)"))
    }
}
