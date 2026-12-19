import Foundation
import Testing
@testable import Zigzag

/// Telling a proxy on this Mac (Clash and the like) from the system's proxy settings, and what the error page says
/// when one is in the way.
struct ProxyCheckTests {
    private let clash: [String: Any] = ["HTTPEnable": 1, "HTTPProxy": "127.0.0.1", "HTTPPort": 7890,
                                        "HTTPSEnable": 1, "HTTPSProxy": "127.0.0.1", "HTTPSPort": 7890]

    @Test func aProxyOnThisMacIsFound() {
        #expect(ProxyCheck.localProxy(in: clash, for: URL(string: "https://x.example/")!) == "127.0.0.1:7890")
        #expect(ProxyCheck.localProxy(in: clash, for: URL(string: "http://x.example/")!) == "127.0.0.1:7890")
        #expect(ProxyCheck.localProxy(in: ["HTTPSEnable": true, "HTTPSProxy": "localhost", "HTTPSPort": 8080], for: URL(string: "https://x.example/")!) == "localhost:8080")
        #expect(ProxyCheck.localProxy(in: ["HTTPEnable": 1, "HTTPProxy": "::1", "HTTPPort": 7890], for: URL(string: "http://x.example/")!) == "[::1]:7890")
    }

    @Test func aProxyThatsOffOrElsewhereDoesntCount() {
        #expect(ProxyCheck.localProxy(in: [:], for: URL(string: "https://x.example/")!) == nil)
        #expect(ProxyCheck.localProxy(in: ["HTTPSEnable": 0, "HTTPSProxy": "127.0.0.1", "HTTPSPort": 7890], for: URL(string: "https://x.example/")!) == nil)
        #expect(ProxyCheck.localProxy(in: ["HTTPSEnable": 1, "HTTPSProxy": "proxy.corp.example", "HTTPSPort": 3128], for: URL(string: "https://x.example/")!) == nil)
        #expect(ProxyCheck.localProxy(in: ["HTTPSEnable": 1, "HTTPSProxy": "10.0.0.2", "HTTPSPort": 3128], for: URL(string: "https://x.example/")!) == nil)
        // Each scheme has its own proxy.
        #expect(ProxyCheck.localProxy(in: ["HTTPEnable": 1, "HTTPProxy": "127.0.0.1", "HTTPPort": 7890], for: URL(string: "https://x.example/")!) == nil)
        #expect(ProxyCheck.localProxy(in: clash, for: URL(string: "file://x.example/")!) == nil)
    }

    /// Any proxy, for the URL's scheme, SOCKS, or auto-configured.
    @Test func anyProxyIsFound() {
        #expect(ProxyCheck.anyProxy(in: clash, scheme: "https"))
        #expect(ProxyCheck.anyProxy(in: ["HTTPSEnable": 1, "HTTPSProxy": "proxy.corp.example", "HTTPSPort": 3128], scheme: "https"))
        #expect(ProxyCheck.anyProxy(in: ["SOCKSEnable": 1, "SOCKSProxy": "10.0.0.2"], scheme: "http"))
        #expect(ProxyCheck.anyProxy(in: ["ProxyAutoConfigEnable": 1, "ProxyAutoConfigURLString": "http://wpad/proxy.pac"], scheme: "https"))
        #expect(!ProxyCheck.anyProxy(in: [:], scheme: "https"))
        #expect(!ProxyCheck.anyProxy(in: ["HTTPSEnable": 0, "HTTPSProxy": "127.0.0.1"], scheme: "https"))
        #expect(!ProxyCheck.anyProxy(in: ["HTTPEnable": 1, "HTTPProxy": "127.0.0.1"], scheme: "https"))
    }

    @Test func aSOCKSProxyCountsForBoth() {
        let socks: [String: Any] = ["SOCKSEnable": 1, "SOCKSProxy": "127.0.0.1", "SOCKSPort": 7891]
        #expect(ProxyCheck.localProxy(in: socks, for: URL(string: "https://x.example/")!) == "127.0.0.1:7891")
        #expect(ProxyCheck.localProxy(in: socks, for: URL(string: "http://x.example/")!) == "127.0.0.1:7891")
        #expect(ProxyCheck.localProxy(in: ["SOCKSEnable": 1, "SOCKSProxy": "socks.example", "SOCKSPort": 1080], for: URL(string: "https://x.example/")!) == nil)
    }

    @Test func theErrorPageNamesTheProxy() throws {
        let site = try #require(URL(string: "https://www.not-a-real-site-zz.com/"))
        let plain = try #require(URL(string: "http://www.not-a-real-site-zz.com/"))
        let mac = ProxyCheck.Route.system("127.0.0.1:7890")
        // A proxy that cuts the connection instead of opening the way gets "connection lost" or "bad URL" from WebKit.
        for code in [NSURLErrorSecureConnectionFailed, NSURLErrorCannotConnectToHost, NSURLErrorTimedOut, NSURLErrorBadServerResponse,
                     NSURLErrorNetworkConnectionLost, NSURLErrorBadURL] {
            let error = NSError(domain: NSURLErrorDomain, code: code)
            #expect(ErrorPage.kind(of: error, url: site, proxy: mac) == .proxy, "\(code)")
            let (title, message) = ErrorPage.describe(error, url: site, proxy: mac)
            #expect(title == "Can’t open this site", "\(code)")
            #expect(message.contains("(127.0.0.1:7890)") && message.contains("proxy app is running") && message.hasSuffix("."), "\(code)")
            #expect(!message.contains("proxy off"))
            #expect(ErrorPage.describe(error, url: plain, proxy: mac).0 == "Can’t open this site")
            // Without a proxy, nothing changes.
            #expect(ErrorPage.describe(error, url: site).0 != "Can’t open this site", "\(code)")
            let named = ErrorPage.describe(error, url: site, proxy: .fromExtension(name: "SwitchyOmega", server: "127.0.0.1:1080")).1
            #expect(named.contains("set by SwitchyOmega (127.0.0.1:1080)") && named.hasSuffix("off in SwitchyOmega."))
        }
        // Through a proxy, a cut connection isn't offline: nothing waits for the network to come back.
        #expect(ErrorPage.kind(of: NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), url: site) == .offline)
        #expect(ErrorPage.actions(for: .proxy, canGoBack: false) == [.tryAgain])
        #expect(ErrorPage.describe(NSError(domain: NSURLErrorDomain, code: NSURLErrorSecureConnectionFailed), url: site).0 == "Can’t connect securely")
        // Other problems, and a server on this Mac, keep their own words.
        #expect(ErrorPage.describe(NSError(domain: NSURLErrorDomain, code: NSURLErrorNotConnectedToInternet), url: site, proxy: mac).0 == "You’re offline")
        #expect(ErrorPage.describe(NSError(domain: NSURLErrorDomain, code: NSURLErrorServerCertificateUntrusted), url: site, proxy: mac).0 == "This connection isn’t private")
        let local = try #require(URL(string: "http://localhost:5173/"))
        #expect(ErrorPage.describe(NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost), url: local, proxy: mac).1.contains("running"))
        #expect(!ErrorPage.blamesProxy(NSError(domain: NSURLErrorDomain, code: NSURLErrorNetworkConnectionLost), url: local))
        let page = ErrorPage.html(error: NSError(domain: NSURLErrorDomain, code: NSURLErrorSecureConnectionFailed), url: site, canGoBack: true,
                                  proceedLink: nil, proxy: mac, style: "", nonce: "n")
        #expect(page.contains("127.0.0.1:7890") && page.contains(#"data-action="try-again""#) && page.contains(#"data-action="go-back""#))
    }

    /// The Mac's bypass list and simple host names go around the proxy, so they're never blamed on it.
    @Test func theBypassListIsntBlamed() throws {
        var settings = clash
        settings["ExceptionsList"] = ["*.cn", "baidu.com", "192.168.0.0/16", "*.local"]
        settings["ExcludeSimpleHostnames"] = 1
        for address in ["https://www.example.cn/", "https://baidu.com/", "http://192.168.1.4/", "http://printer.local/", "http://intranet/"] {
            #expect(ProxyCheck.localProxy(in: settings, for: try #require(URL(string: address))) == nil, "\(address)")
        }
        #expect(ProxyCheck.localProxy(in: settings, for: try #require(URL(string: "https://x.com/"))) == "127.0.0.1:7890")
        // A PAC file isn't run here, so it names nothing.
        #expect(ProxyCheck.localProxy(in: ["ProxyAutoConfigEnable": 1, "ProxyAutoConfigURLString": "http://127.0.0.1:7890/pac"], for: try #require(URL(string: "https://x.com/"))) == nil)
    }

    /// A proxy that wants a name and password: said so, never a blank page or "something went wrong".
    @Test func aProxySignInIsSaidPlainly() throws {
        let url = try #require(URL(string: "http://www.not-a-real-site-zz.com/"))
        let asked = try #require(ErrorPage.emptyServerFailure(HTTPURLResponse(url: url, statusCode: 407, httpVersion: "HTTP/1.1", headerFields: ["Content-Length": "12"])!))
        #expect(ErrorPage.kind(of: asked, url: url) == .proxySignIn)
        #expect(ErrorPage.kind(of: NSError(domain: NSURLErrorDomain, code: NSURLErrorUserAuthenticationRequired), url: url) == .proxySignIn)
        let (title, message) = ErrorPage.describe(asked, url: url)
        #expect(title == "The proxy needs a password" && message.contains("System Settings › Network"))
    }

    /// Help › Report a Problem: which proxies are on, at which port on this Mac, never a proxy elsewhere by name.
    /// The proxy chosen in Settings › Network is named as the Mac's and an extension's are (#996).
    @Test func theManualProxyIsNamed() throws {
        let site = try #require(URL(string: "https://www.not-a-real-site-zz.com/"))
        let manual = ProxyCheck.Route.manual(server: "127.0.0.1:1080")
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotConnectToHost)
        #expect(ErrorPage.kind(of: error, url: site, proxy: manual) == .proxy)
        let (title, message) = ErrorPage.describe(error, url: site, proxy: manual)
        #expect(title == "Can’t open this site")
        #expect(message.contains("Settings › Network (127.0.0.1:1080)") && message.hasSuffix("."))
        #expect(manual.summary == "through the proxy set in Settings 127.0.0.1:1080")
        #expect(ProxyCheck.Route.manual(server: "proxy.corp.example:3128").summary == "through the proxy set in Settings elsewhere")
    }

    @Test func theReportSaysWhichProxiesAreOn() {
        #expect(ProxyCheck.summary(of: [:]) == "none")
        #expect(ProxyCheck.summary(of: clash) == "HTTP 127.0.0.1:7890, HTTPS 127.0.0.1:7890")
        let work: [String: Any] = ["HTTPSEnable": 1, "HTTPSProxy": "proxy.corp.example", "HTTPSPort": 3128, "ProxyAutoConfigEnable": 1,
                                   "ProxyAutoConfigURLString": "http://127.0.0.1:33331/commands/pac", "ExceptionsList": ["*.local", "10.0.0.0/8"]]
        #expect(ProxyCheck.summary(of: work) == "HTTPS elsewhere, auto-config on this Mac, 2 bypass rules")
        #expect(ProxyCheck.Route.fromExtension(name: "X", server: "vpn.example:443").summary == "through X's proxy elsewhere")
        #expect(ProxyCheck.Route.fromExtension(name: "X", server: "127.0.0.1:1080").summary == "through X's proxy 127.0.0.1:1080")
    }

    @Test func anEmptyServerErrorIsABrokenPage() throws {
        let url = try #require(URL(string: "http://www.not-a-real-site-zz.com/"))
        func response(_ status: Int, length: String?) -> HTTPURLResponse {
            HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: length.map { ["Content-Length": $0] } ?? [:])!
        }
        let failure = try #require(ErrorPage.emptyServerFailure(response(502, length: "0")))
        #expect(ErrorPage.kind(of: failure, url: url) == .broken)
        #expect(failure.userInfo[NSURLErrorFailingURLErrorKey] as? URL == url)
        #expect(ErrorPage.technical(failure, url: url).contains("502"))
        #expect(ErrorPage.emptyServerFailure(response(503, length: "0")) != nil)
        // A site's own error page, one of unknown length, or anything that isn't a server error, is shown as sent.
        #expect(ErrorPage.emptyServerFailure(response(502, length: "1234")) == nil)
        #expect(ErrorPage.emptyServerFailure(response(500, length: nil)) == nil)
        #expect(ErrorPage.emptyServerFailure(response(404, length: "0")) == nil)
        #expect(ErrorPage.emptyServerFailure(response(204, length: "0")) == nil)
        #expect(ErrorPage.emptyServerFailure(URLResponse(url: url, mimeType: "text/html", expectedContentLength: 0, textEncodingName: nil)) == nil)
    }
}
