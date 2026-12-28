import Foundation
import JavaScriptCore
import Network
import Testing
import WebKit
@testable import Zigzag

@Suite("LocalReceivers")
struct LocalReceiversTests {
    private let page = "https://creator.zerowork.io"
    private var site: LocalReceivers.Identity { .site(origin: page) }
    private var answerURL: URL { URL(string: "http://localhost:9990/callback")! }

    @Test func onlyThisMacIsLoopback() {
        for address in ["http://localhost:9990", "http://app.localhost:9990/x", "http://127.0.0.1:9990",
                        "http://127.42.0.9:1", "ws://[::1]:9990", "http://localhost.:9990"] {
            #expect(LocalReceivers.isLoopback(URL(string: address)!), "\(address) is this Mac")
        }
        for address in ["https://example.com", "http://192.168.1.1", "http://10.0.0.1",
                        "http://127.0.0.1.example.com", "http://localhost.example.com",
                        "https://localhost:9990", "wss://localhost:9990"] {
            #expect(!LocalReceivers.isLoopback(URL(string: address)!), "\(address) is not caught")
        }
    }

    @Test func aJSONPostAsksTheHelperFirst() {
        let post = LocalReceivers.Request(url: answerURL, method: "POST",
                                          headers: ["Content-Type": "application/json"], body: Data("{}".utf8))
        #expect(LocalReceivers.needsPreflight(post))
        #expect(LocalReceivers.preflightHeaderNames(post) == ["content-type"])

        let form = LocalReceivers.Request(url: answerURL, method: "POST",
                                          headers: ["Content-Type": "application/x-www-form-urlencoded; charset=utf-8"],
                                          body: Data("a=1".utf8))
        #expect(!LocalReceivers.needsPreflight(form))

        let plain = LocalReceivers.Request(url: answerURL, headers: ["Accept": "application/json"])
        #expect(!LocalReceivers.needsPreflight(plain))

        let token = LocalReceivers.Request(url: answerURL, headers: ["X-Token": "secret"])
        #expect(LocalReceivers.needsPreflight(token))
        #expect(LocalReceivers.preflightHeaderNames(token) == ["x-token"])
    }

    @Test func aCallerPresentsItsOwnOrigin() {
        var spoofed = LocalReceivers.Request(url: answerURL)
        spoofed.headers["Origin"] = "https://evil.example"
        let built = LocalReceivers.urlRequest(for: spoofed, as: site)
        #expect(built.value(forHTTPHeaderField: "Origin") == page)
        #expect(built.value(forHTTPHeaderField: "Sec-Fetch-Site") == "cross-site")
        #expect(built.value(forHTTPHeaderField: "Sec-Fetch-Mode") == "cors")
        #expect(built.value(forHTTPHeaderField: "Referer") == page + "/")

        let extensionRequest = LocalReceivers.urlRequest(for: spoofed, as: .webExtension(id: "abc123"))
        #expect(extensionRequest.value(forHTTPHeaderField: "Origin") == "chrome-extension://abc123")
        #expect(extensionRequest.value(forHTTPHeaderField: "Sec-Fetch-Site") == "none")
        #expect(extensionRequest.value(forHTTPHeaderField: "Referer") == nil)
    }

    @Test func aReplyMustAllowTheCaller() {
        let request = LocalReceivers.Request(url: answerURL)
        let other = LocalReceivers.Response(url: answerURL, status: 200,
                                            headers: ["access-control-allow-origin": "https://other.example"], body: Data())
        #expect(!LocalReceivers.allowsRead(other, for: request, as: site))

        let own = LocalReceivers.Response(url: answerURL, status: 200,
                                          headers: ["access-control-allow-origin": page], body: Data())
        #expect(LocalReceivers.allowsRead(own, for: request, as: site))

        let none = LocalReceivers.Response(url: answerURL, status: 200, headers: [:], body: Data())
        #expect(!LocalReceivers.allowsRead(none, for: request, as: site))
    }

    @Test func aStarDoesNotStandForCookies() {
        let request = LocalReceivers.Request(url: answerURL)
        let star = LocalReceivers.Response(url: answerURL, status: 200,
                                           headers: ["access-control-allow-origin": "*"], body: Data())
        #expect(LocalReceivers.allowsRead(star, for: request, as: site))

        var withCookies = request
        withCookies.credentials = .include
        #expect(!LocalReceivers.allowsRead(star, for: withCookies, as: site))

        let named = LocalReceivers.Response(url: answerURL, status: 200,
                                            headers: ["access-control-allow-origin": page,
                                                      "access-control-allow-credentials": "true"], body: Data())
        #expect(LocalReceivers.allowsRead(named, for: withCookies, as: site))

        let namedWithoutPermission = LocalReceivers.Response(url: answerURL, status: 200,
                                                             headers: ["access-control-allow-origin": page],
                                                             body: Data())
        #expect(!LocalReceivers.allowsRead(namedWithoutPermission, for: withCookies, as: site))
    }

    @Test func aPreflightMustAllowTheMethodAndHeaders() {
        let post = LocalReceivers.Request(url: answerURL, method: "POST",
                                          headers: ["Content-Type": "application/json"], body: Data("{}".utf8))
        let allowed = LocalReceivers.Response(url: answerURL, status: 204,
                                              headers: ["access-control-allow-origin": page,
                                                        "access-control-allow-methods": "POST",
                                                        "access-control-allow-headers": "content-type"], body: Data())
        #expect(LocalReceivers.allowsPreflight(allowed, for: post, as: site))

        let wrongMethod = LocalReceivers.Response(url: answerURL, status: 204,
                                                  headers: ["access-control-allow-origin": page,
                                                            "access-control-allow-methods": "GET",
                                                            "access-control-allow-headers": "content-type"],
                                                  body: Data())
        // GET, HEAD and POST pass unlisted, as browsers have it; any other method has to be there.
        #expect(LocalReceivers.allowsPreflight(wrongMethod, for: post, as: site))
        let put = LocalReceivers.Request(url: answerURL, method: "PUT", headers: ["Content-Type": "application/json"], body: Data("{}".utf8))
        #expect(!LocalReceivers.allowsPreflight(wrongMethod, for: put, as: site))

        let missingHeader = LocalReceivers.Response(url: answerURL, status: 204,
                                                    headers: ["access-control-allow-origin": page,
                                                              "access-control-allow-methods": "POST"],
                                                    body: Data())
        #expect(!LocalReceivers.allowsPreflight(missingHeader, for: post, as: site))

        let refused = LocalReceivers.Response(url: answerURL, status: 403,
                                              headers: ["access-control-allow-origin": page,
                                                        "access-control-allow-methods": "POST",
                                                        "access-control-allow-headers": "content-type"],
                                              body: Data())
        #expect(!LocalReceivers.allowsPreflight(refused, for: post, as: site))
    }

    @Test func anExtensionIsNotHeldToCORS() {
        let extensionIdentity = LocalReceivers.Identity.webExtension(id: "abc123")
        let bare = LocalReceivers.Response(url: answerURL, status: 200, headers: [:], body: Data())
        #expect(LocalReceivers.allowsRead(bare, for: LocalReceivers.Request(url: answerURL), as: extensionIdentity))
        #expect(LocalReceivers.allowsPreflight(bare, for: LocalReceivers.Request(url: answerURL), as: extensionIdentity))
    }

    @Test func aNativeRequestSendsThePreflightAndTheCall() async throws {
        let recorder = Recorder()
        let transport: LocalReceivers.Transport = { request in
            await recorder.record(request)
            if request.httpMethod == "OPTIONS" {
                return (Data(), HTTPURLResponse(url: request.url!, statusCode: 204, httpVersion: "HTTP/1.1",
                                                headerFields: ["Access-Control-Allow-Origin": self.page,
                                                               "Access-Control-Allow-Methods": "POST",
                                                               "Access-Control-Allow-Headers": "content-type"])!)
            }
            return (Data(#"{"ok":true}"#.utf8),
                    HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                    headerFields: ["Access-Control-Allow-Origin": self.page])!)
        }
        let post = LocalReceivers.Request(url: answerURL, method: "POST",
                                          headers: ["Content-Type": "application/json"], body: Data("{}".utf8))
        let answer = try await LocalReceivers.send(post, as: site, transport: transport)
        #expect(answer.status == 200)
        #expect(String(data: answer.body, encoding: .utf8) == #"{"ok":true}"#)

        let requests = await recorder.all()
        #expect(requests.count == 2)
        #expect(requests[0].httpMethod == "OPTIONS")
        #expect(requests[0].value(forHTTPHeaderField: "Origin") == page)
        #expect(requests[0].value(forHTTPHeaderField: "Access-Control-Request-Method") == "POST")
        #expect(requests[0].value(forHTTPHeaderField: "Access-Control-Request-Headers") == "content-type")
        #expect(requests[1].httpMethod == "POST")
        #expect(requests[1].value(forHTTPHeaderField: "Origin") == page)
    }

    @Test func aReplyThatDoesNotAllowTheCallerFails() async {
        let transport: LocalReceivers.Transport = { request in
            (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                     headerFields: ["Access-Control-Allow-Origin": "https://other.example"])!)
        }
        let answer = LocalReceivers.Request(url: answerURL)
        await expect(.cors("the helper's reply does not allow \(page)")) {
            _ = try await LocalReceivers.send(answer, as: site, transport: transport)
        }
    }

    @Test func aRedirectOffThisMacIsRefused() async {
        let transport: LocalReceivers.Transport = { request in
            (Data(), HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: "HTTP/1.1",
                                     headerFields: ["Location": "https://example.com/"])!)
        }
        let answer = LocalReceivers.Request(url: answerURL)
        await expect(.refused("the helper redirected off this Mac")) {
            _ = try await LocalReceivers.send(answer, as: site, transport: transport)
        }
    }

    @Test func anAddressThatIsNotLoopbackNeverLeaves() async {
        let recorder = Recorder()
        let transport: LocalReceivers.Transport = { request in
            await recorder.record(request)
            return (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                            headerFields: [:])!)
        }
        let elsewhere = LocalReceivers.Request(url: URL(string: "https://example.com/")!)
        await expect(.notLoopback) {
            _ = try await LocalReceivers.send(elsewhere, as: site, transport: transport)
        }
        #expect(await recorder.all().isEmpty)
    }

    @Test func theSiteDoorNeedsBothSwitches() {
        let name = "LocalReceiversTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        let master = LocalReceivers.isEnabled
        // The switch is put back before the store is: writing it after would land in the real defaults.
        defer {
            LocalReceivers.isEnabled = master
            SitePermissions.defaults = before
            defaults.removeScratchSuite(name)
        }
        let origin = "https://creator.zerowork.io"

        LocalReceivers.isEnabled = false
        SitePermissions.setLocalReceivers(true, origin: origin, profile: Profile.defaultID)
        #expect(!LocalReceivers.allowsSite(origin: origin, profile: Profile.defaultID), "off for every site, even where the site said yes")

        LocalReceivers.isEnabled = true
        #expect(LocalReceivers.allowsSite(origin: origin, profile: Profile.defaultID))

        SitePermissions.setLocalReceivers(false, origin: origin, profile: Profile.defaultID)
        #expect(!LocalReceivers.allowsSite(origin: origin, profile: Profile.defaultID))
    }

    /// A helper must not be able to move a call off this Mac with a redirect. The transport refuses to follow one,
    /// so what comes back is the helper's 302 itself, and that is refused before its body reaches anyone.
    @Test func aRedirectIsRefusedRatherThanFollowed() async {
        let url = answerURL
        let sent: @Sendable (String) -> (Data, URLResponse) = { location in
            (Data(), HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": location])!)
        }
        await expect(.refused("the helper redirected off this Mac")) {
            _ = try await LocalReceivers.send(LocalReceivers.Request(url: url), as: site,
                                              transport: { _ in sent("http://192.168.1.20/steal") })
        }
        // One that stays on this Mac is refused too: the door answers where it is, never by following.
        await expect(.refused("the helper redirected")) {
            _ = try await LocalReceivers.send(LocalReceivers.Request(url: url), as: site,
                                              transport: { _ in sent("http://localhost:9990/elsewhere") })
        }
    }

    /// The whole door is shut while the Settings switch is off, whatever a site was allowed before.
    @Test func theMasterSwitchShutsEverySiteDoor() {
        let name = "LocalReceiversTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        let master = LocalReceivers.isEnabled
        // Restore the store first, then the switch: writing through the suite after restoring it is what leaked
        // into the real defaults before.
        defer {
            LocalReceivers.isEnabled = master
            SitePermissions.defaults = before
            defaults.removeScratchSuite(name)
        }
        let origin = "https://creator.zerowork.io"
        SitePermissions.setLocalReceivers(true, origin: origin, profile: Profile.defaultID)
        LocalReceivers.isEnabled = false
        #expect(!LocalReceiverShim.serves(origin: origin, profile: Profile.defaultID))
        LocalReceivers.isEnabled = true
        #expect(LocalReceiverShim.serves(origin: origin, profile: Profile.defaultID))
        #expect(!LocalReceiverShim.serves(origin: "https://elsewhere.example", profile: Profile.defaultID))
    }

    /// A page that isn't allowed keeps WebKit's own fetch, XHR and WebSocket: its own dev server works as before.
    @Test func aPageWithoutItsSwitchGetsTheScriptOnlyWhenAllowed() {
        let name = "LocalReceiversTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        let master = LocalReceivers.isEnabled
        defer {
            LocalReceivers.isEnabled = master
            SitePermissions.defaults = before
            defaults.removeScratchSuite(name)
        }
        let allowed = "https://creator.zerowork.io"
        let localhostPage = "http://localhost:3000"
        LocalReceivers.isEnabled = true
        SitePermissions.setLocalReceivers(true, origin: allowed, profile: Profile.defaultID)
        #expect(LocalReceiverShim.serves(origin: allowed, profile: Profile.defaultID))
        #expect(!LocalReceiverShim.serves(origin: localhostPage, profile: Profile.defaultID), "a local dev page keeps its own fetch and HMR socket")
        LocalReceivers.isEnabled = false
        #expect(!LocalReceiverShim.serves(origin: allowed, profile: Profile.defaultID))
    }

    @Test func theSiteDoorIsOffUntilItIsTurnedOn() {
        let name = "LocalReceiversTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        let master = LocalReceivers.isEnabled
        // The switch is put back before the store is: writing it after would land in the real defaults.
        defer {
            LocalReceivers.isEnabled = master
            SitePermissions.defaults = before
            defaults.removeScratchSuite(name)
        }
        #expect(!LocalReceivers.isEnabled)
        LocalReceivers.isEnabled = true
        #expect(LocalReceivers.isEnabled)
        LocalReceivers.isEnabled = false
    }

    // MARK: Leaving a site

    /// The script names the origin it was put in for, and installs nowhere else: one left in a tab that has moved on,
    /// or handed to a page opened for another, leaves that page's own fetch, XHR and WebSocket alone.
    @MainActor @Test func theScriptIsForOneOriginOnly() {
        let script = LocalReceiverShim.source(for: "https://creator.zerowork.io")
        #expect(script.contains("if (location.origin !== \"https://creator.zerowork.io\") return;"))
        #expect(script != LocalReceiverShim.source(for: "http://localhost:3000"))
        #expect(script.hasPrefix("/* zigzag local receivers */"))
    }

    /// A tab that leaves the site it was allowed on has the script and the handler taken out before the next page
    /// starts, and a private tab never gets either. Going to another allowed site swaps the script rather than
    /// piling one up per site.
    @MainActor @Test func leavingAnAllowedSiteTakesTheDoorOut() {
        let name = "LocalReceiversTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        let master = LocalReceivers.isEnabled
        defer {
            LocalReceivers.isEnabled = master
            SitePermissions.defaults = before
            defaults.removeScratchSuite(name)
        }
        let first = "https://creator.zerowork.io"
        let second = "https://second.example"
        LocalReceivers.isEnabled = true
        SitePermissions.setLocalReceivers(true, origin: first, profile: Profile.defaultID)
        SitePermissions.setLocalReceivers(true, origin: second, profile: Profile.defaultID)

        let controller = WKUserContentController()
        LocalReceiverShim.sync(controller: controller, tab: nil, origin: first, isPrivate: false)
        #expect(controller.userScripts.count == 1, "the allowed site gets the door")

        // Another allowed site: one script, for the page that is coming, not one per site visited.
        LocalReceiverShim.sync(controller: controller, tab: nil, origin: second, isPrivate: false)
        #expect(controller.userScripts.count == 1)
        #expect(controller.userScripts.first?.source == LocalReceiverShim.source(for: second))

        // A site without its switch: nothing of the door is left in the tab.
        LocalReceiverShim.sync(controller: controller, tab: nil, origin: "https://elsewhere.example", isPrivate: false)
        #expect(controller.userScripts.isEmpty)

        // A private tab keeps WebKit's own networking, even where the site is allowed.
        LocalReceiverShim.sync(controller: controller, tab: nil, origin: first, isPrivate: true)
        #expect(controller.userScripts.isEmpty)
    }

    /// A page can post to the handler directly, so the door itself refuses what WebKit's fetch would never send.
    @Test func aMalformedRequestNeverLeaves() async {
        #expect(LocalReceivers.isWellFormed(LocalReceivers.Request(url: answerURL, method: "POST", headers: ["X-Token": "abc"])))
        #expect(!LocalReceivers.isWellFormed(LocalReceivers.Request(url: answerURL, method: "GET\r\nX: y", headers: [:])))
        #expect(!LocalReceivers.isWellFormed(LocalReceivers.Request(url: answerURL, method: "TRACE", headers: [:])))
        #expect(!LocalReceivers.isWellFormed(LocalReceivers.Request(url: answerURL, headers: ["Origin ": "https://evil.example"])))
        #expect(!LocalReceivers.isWellFormed(LocalReceivers.Request(url: answerURL, headers: ["X-A": "1\r\nOrigin: https://evil.example"])))
        await expect(.refused("the request is malformed")) {
            _ = try await LocalReceivers.send(LocalReceivers.Request(url: answerURL, headers: ["X-A": "1\nB: 2"]), as: site,
                                              transport: { _ in Issue.record("sent"); throw URLError(.cancelled) })
        }
    }

    /// The ports browsers never load from stay shut through the door, for sites and extensions alike.
    @Test func aBlockedPortNeverLeaves() async {
        #expect(LocalReceivers.blockedPort(of: URL(string: "http://localhost:25/")!) == 25)
        #expect(LocalReceivers.blockedPort(of: URL(string: "ws://127.0.0.1:6667/")!) == 6667)
        #expect(LocalReceivers.blockedPort(of: URL(string: "http://localhost/")!) == nil)
        #expect(LocalReceivers.blockedPort(of: URL(string: "http://localhost:6379/")!) == nil, "not on the spec's list")
        for identity in [site, LocalReceivers.Identity.webExtension(id: "abc")] {
            await expect(.blockedPort(587)) {
                _ = try await LocalReceivers.send(LocalReceivers.Request(url: URL(string: "http://localhost:587/")!), as: identity,
                                                  transport: { _ in Issue.record("sent"); throw URLError(.cancelled) })
            }
        }
        #expect(LocalReceivers.Failure.blockedPort(22).errorDescription == "Port 22 is blocked, as browsers block it.")
    }

    /// A site's call is cross-site: SameSite cookies stay behind, as WebKit leaves them; an extension's carry them.
    @Test func aSiteCallLeavesSameSiteCookiesBehind() throws {
        func cookie(_ name: String, sameSite: HTTPCookieStringPolicy?) throws -> HTTPCookie {
            var properties: [HTTPCookiePropertyKey: Any] = [.name: name, .value: "1", .domain: "localhost", .path: "/"]
            if let sameSite { properties[.sameSitePolicy] = sameSite }
            return try #require(HTTPCookie(properties: properties))
        }
        let cookies = [try cookie("none", sameSite: nil), try cookie("lax", sameSite: .sameSiteLax),
                       try cookie("strict", sameSite: .sameSiteStrict)]
        #expect(LocalReceivers.sendable(cookies, to: answerURL, crossSite: true).map(\.name) == ["none"])
        #expect(LocalReceivers.sendable(cookies, to: answerURL, crossSite: false).map(\.name) == ["none", "lax", "strict"])
    }

    /// A cookie's path covers its own path and what's below it, never a sibling that only starts the same (#821).
    @Test func aCookiePathStopsAtTheSlash() throws {
        func cookie(_ path: String) throws -> HTTPCookie {
            try #require(HTTPCookie(properties: [.name: path, .value: "1", .domain: "localhost", .path: path]))
        }
        let cookies = [try cookie("/a"), try cookie("/a/"), try cookie("/")]
        func sent(_ path: String) -> [String] {
            LocalReceivers.sendable(cookies, to: URL(string: "http://localhost:9\(path)")!, crossSite: false).map(\.name)
        }
        #expect(sent("/abc") == ["/"])
        #expect(sent("/a") == ["/a", "/"])
        #expect(sent("/a/b") == ["/a", "/a/", "/"])
    }

    /// The answer is read a chunk at a time: the chunk that would pass the limit is refused, not kept.
    @Test func aBodyIsReadUnderItsBudget() {
        var budget = LocalReceivers.BodyBudget(limit: 6)
        let first = budget.add(Data("abc".utf8))
        let second = budget.add(Data("def".utf8))
        #expect(first)
        #expect(second, "an answer exactly at the limit is whole")
        #expect(budget.body.count == 6)
        let past = budget.add(Data("g".utf8))
        #expect(!past)
        #expect(budget.body.count == 6, "nothing past the limit is kept")
    }

    /// Headers are held to their own, much smaller budget: a reply cannot arrive with an answer's worth of them.
    @Test func anAnswerWithHugeHeadersIsRefused() async {
        let transport: LocalReceivers.Transport = { request in
            (Data(), HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: "HTTP/1.1",
                                     headerFields: ["Access-Control-Allow-Origin": self.page,
                                                    "X-Big": String(repeating: "a", count: LocalReceivers.headerLimit)])!)
        }
        await expect(.tooLarge) {
            _ = try await LocalReceivers.send(LocalReceivers.Request(url: answerURL), as: site, transport: transport)
        }
    }

    /// A helper that never finishes its answer is cut off at the limit while it arrives, not after the whole of it
    /// has been held in memory: the call fails with `tooLarge` while the helper is still sending.
    @Test func aReplyThatNeverEndsIsCutOff() async throws {
        let origin = page
        let chunk = Data(repeating: 0x61, count: 64 * 1024)
        let server = try LocalPageServer { _, _ in
            LocalPageServer.Reply(headers: ["Access-Control-Allow-Origin": origin], body: chunk, endless: true)
        }
        let base = try await server.start()
        defer { server.stop() }
        await expect(.tooLarge) {
            _ = try await LocalReceivers.send(LocalReceivers.Request(url: base.appendingPathComponent("stream")), as: site)
        }
    }

    /// The helper's cookies are never the page's to read, even when it lists them as exposed.
    @MainActor @Test func aPageNeverReadsTheHelpersCookies() {
        let answer = LocalReceivers.Response(url: answerURL, status: 200,
                                             headers: ["content-type": "text/plain", "set-cookie": "s=1", "x-id": "7",
                                                       "access-control-expose-headers": "Set-Cookie, X-Id"],
                                             body: Data())
        let headers = (LocalReceiverMessages.reply(answer, to: LocalReceivers.Request(url: answerURL))["headers"] as? [[String]]) ?? []
        let names = Set(headers.map { $0[0] })
        #expect(names.contains("x-id"))
        #expect(names.contains("content-type"))
        #expect(!names.contains("set-cookie"))
    }

    /// Leaving an allowed site ends the sockets its page opened, before the next page can hear from them.
    @MainActor @Test func leavingAnAllowedSiteEndsItsSockets() {
        let name = "LocalReceiversTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        let master = LocalReceivers.isEnabled
        defer {
            LocalReceivers.isEnabled = master
            SitePermissions.defaults = before
            defaults.removeScratchSuite(name)
        }
        let allowed = "https://creator.zerowork.io"
        LocalReceivers.isEnabled = true
        SitePermissions.setLocalReceivers(true, origin: allowed, profile: Profile.defaultID)

        let controller = WKUserContentController()
        let messages = LocalReceiverMessages(tab: Tab(url: nil, spaceID: UUID()))
        messages.track(LocalReceiverSocket(id: "a", url: URL(string: "ws://127.0.0.1:9")!, protocols: [], origin: allowed,
                                           webView: nil, reply: { _, _ in }), id: "a")
        #expect(messages.openSocketCount == 1)
        // Asked to leave isn't gone: the link may be a download, or the load stopped.
        #expect(LocalReceiverShim.sync(controller: controller, tab: nil, origin: "https://elsewhere.example", isPrivate: false,
                                       current: messages, leaving: true) === messages)
        #expect(messages.openSocketCount == 1 && controller.userScripts.isEmpty)
        let left = LocalReceiverShim.sync(controller: controller, tab: nil, origin: "https://elsewhere.example",
                                          isPrivate: false, current: messages)
        #expect(left == nil)
        #expect(messages.openSocketCount == 0)
    }

    /// A page can't take over an id still in use, nor open sockets without end.
    @MainActor @Test func socketIdsAreNotReusedAndCapped() {
        let messages = LocalReceiverMessages(tab: Tab(url: nil, spaceID: UUID()))
        defer { messages.pageLeft() }
        func socket(_ id: String) -> LocalReceiverSocket {
            LocalReceiverSocket(id: id, url: URL(string: "ws://127.0.0.1:9")!, protocols: [], origin: "https://creator.zerowork.io",
                                webView: nil, reply: { _, _ in })
        }
        #expect(messages.admits("a"))
        messages.track(socket("a"), id: "a")
        #expect(!messages.admits("a") && messages.admits("b"))
        for n in 1..<LocalReceiverMessages.maxSockets { messages.track(socket("\(n)"), id: "\(n)") }
        #expect(messages.openSocketCount == LocalReceiverMessages.maxSockets)
        #expect(!messages.admits("one more"))
        messages.pageLeft()
        #expect(messages.openSocketCount == 0 && messages.admits("a"))
    }

    /// A socket id with a line break or quote still reaches the page as written, and the script still runs (#879).
    @MainActor @Test func aSocketIdIsQuotedIntoTheScript() throws {
        let context = try #require(JSContext())
        context.evaluateScript("""
            function CustomEvent(type, init) { this.detail = init.detail; }
            var window = { dispatchEvent(e) { e.detail.found = (id, event) => { globalThis.got = [id, event.type]; }; } };
            """)
        let id = "a\nb\r\"c\\\u{0}\u{2028}</script>"
        context.evaluateScript(LocalReceiverSocket.delivery(id: id, event: #"{"type":"open"}"#))
        #expect(context.exception == nil)
        #expect(context.evaluateScript("got[0]")?.toString() == id)
        #expect(context.evaluateScript("got[1]")?.toString() == "open")
    }

    /// A local model can think for minutes before its first word.
    @Test func aSlowAppHasMinutesToAnswer() {
        #expect(LocalReceivers.urlRequest(for: LocalReceivers.Request(url: answerURL), as: site).timeoutInterval >= 300)
        #expect(LocalReceivers.totalLimit > LocalReceivers.idleLimit)
    }

    private func expect(_ failure: LocalReceivers.Failure, _ body: () async throws -> Void) async {
        do {
            try await body()
            Issue.record("the request was not refused")
        } catch let thrown as LocalReceivers.Failure {
            #expect(thrown == failure)
        } catch {
            Issue.record("an unexpected failure: \(error)")
        }
    }
}

private actor Recorder {
    private var requests: [URLRequest] = []

    func record(_ request: URLRequest) { requests.append(request) }
    func all() -> [URLRequest] { requests }
}

/// A page allowed to talk to an app on this Mac, as its own scripts see it.
@MainActor
@Suite(.serialized)
struct LocalAppPageTests {
    private let origin = "https://creator.zerowork.io"

    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// Both switches on for `origins`, kept apart from the real ones.
    private func withSwitches(on origins: [String], _ body: () async throws -> Void) async throws {
        let name = "LocalAppPageTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = before
            defaults.removeScratchSuite(name)
        }
        LocalReceivers.isEnabled = true
        for origin in origins { SitePermissions.setLocalReceivers(true, origin: origin, profile: Profile.defaultID) }
        try await body()
    }

    private func withPage(_ body: (WKWebView, LocalReceiverMessages) async throws -> Void) async throws {
        try await withSwitches(on: [origin]) {
            let tab = Tab(url: nil, spaceID: UUID())
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            let messages = try #require(LocalReceiverShim.sync(controller: configuration.userContentController, tab: tab, origin: origin, isPrivate: false))
            let page = WKWebView(frame: .zero, configuration: configuration)
            defer {
                messages.pageLeft()
                configuration.userContentController.removeAllScriptMessageHandlers()
            }
            page.loadHTMLString("<title>page</title>", baseURL: URL(string: origin + "/"))
            #expect(await until { page.title == "page" && !page.isLoading })
            try await body(page, messages)
            withExtendedLifetime(tab) {}
        }
    }

    private func run(_ script: String, in page: WKWebView, _ arguments: [String: Any] = [:]) async throws -> [AnyHashable] {
        let result = try await page.callAsyncJavaScript(script, arguments: arguments, contentWorld: .page)
        return try #require(result as? [AnyHashable])
    }

    /// Opens `window.ws` to `port` and keeps what it hears in `window.heard`.
    private static let open = """
        window.heard = [];
        window.ws = new WebSocket(`ws://127.0.0.1:${port}/`);
        for (const type of ['open', 'message', 'error', 'close']) {
          ws.addEventListener(type, (event) => heard.push(type === 'close' ? `close ${event.code}` : type));
        }
        """

    private func heard(in page: WKWebView) async throws -> [AnyHashable] { try await run("return heard;", in: page) }

    /// What a page sends arrives in the order it was sent, whatever took longer to read, and before the close.
    @Test func whatIsSentBeforeACloseArrives() async throws {
        let server = try LocalSocketServer(), port = try await server.start()
        defer { server.stop() }
        try await withPage { page, messages in
            let end = try await run("""
                const ws = new WebSocket(`ws://127.0.0.1:${port}/`);
                await new Promise((done) => { ws.onopen = done; ws.onerror = done; });
                ws.send(new Blob(['first']));
                ws.send('second');
                ws.send('last');
                ws.close(4001, 'bye');
                const end = await new Promise((done) => { ws.onclose = done; });
                return [end.code, end.reason, end.wasClean, ws.readyState];
                """, in: page, ["port": port])
            #expect(end == [4001, "bye", true, 3])
            #expect(await until { server.heard.count == 4 })
            #expect(server.heard == ["data first", "text second", "text last", "close 4001"])
            #expect(messages.openSocketCount == 0)
        }
    }

    /// A page that gives up while still connecting hears it's over, and the connection is never made.
    @Test func aSocketClosedWhileItConnectsNeverOpens() async throws {
        let server = try LocalSocketServer(), port = try await server.start()
        defer { server.stop() }
        try await withPage { page, messages in
            _ = try await run(Self.open + "ws.close(); return [];", in: page, ["port": port])
            #expect(await until { messages.openSocketCount == 0 })
            try await Task.sleep(for: .milliseconds(300))
            #expect(try await heard(in: page) == ["error", "close 1006"])
            #expect(server.heard.allSatisfy { !$0.hasPrefix("text") })
        }
    }

    /// The native close can arrive before the promise for socket-open settles.
    @Test func closingWhileConnectingWinsEvenWhenTheServerAlreadyAccepted() async throws {
        let server = try LocalSocketServer(), port = try await server.start()
        defer { server.stop() }
        try await withPage { page, messages in
            let events = try await run(Self.open + """
                ws.close();
                ws.dispatch({type: 'close', code: 1000, reason: 'done', clean: true});
                return heard;
                """, in: page, ["port": port])
            #expect(events == ["error", "close 1006"])
            #expect(await until { messages.openSocketCount == 0 })
            #expect(try await heard(in: page) == events)
        }
    }

    /// The socket and its events are what a page expects of WebKit's: the constants on the socket, a target, `once`
    /// and an object with `handleEvent`.
    @Test func aSocketsEventsAreRealOnes() async throws {
        let server = try LocalSocketServer(echoes: true), port = try await server.start()
        defer { server.stop() }
        try await withPage { page, _ in
            let result = try await run("""
                const ws = new WebSocket(`ws://127.0.0.1:${port}/`), seen = [];
                let once = 0;
                ws.addEventListener('message', () => { once += 1; }, { once: true });
                await new Promise((done) => {
                  ws.addEventListener('message', { handleEvent(event) { seen.push(event.data); if (seen.length === 2) done(); } });
                  ws.onopen = (event) => {
                    if (event.target.readyState !== event.target.OPEN) return done();
                    event.target.send('a');
                    event.target.send('b');
                  };
                });
                return [once, ...seen, ws.CLOSED];
                """, in: page, ["port": port])
            #expect(result == [1, "a", "b", 3])
        }
    }

    /// Either switch turned off ends what a page has open there and then, and the page hears so.
    @Test func turningASwitchOffEndsWhatIsOpen() async throws {
        let server = try LocalSocketServer(), port = try await server.start()
        defer { server.stop() }
        let web = try LocalPageServer { _, _ in LocalPageServer.Reply(delay: 30) }
        let base = try await web.start()
        defer { web.stop() }
        try await withPage { page, messages in
            let origin = origin
            let switches: [(Bool) -> Void] = [{ SitePermissions.setLocalReceivers($0, origin: origin, profile: Profile.defaultID) },
                                              { LocalReceivers.isEnabled = $0 }]
            for turn in switches {
                _ = try await run(Self.open + "window.call = fetch(slow).then(() => 'answered', () => 'failed'); return [];", in: page,
                                  ["port": port, "slow": base.absoluteString])
                #expect(await until { messages.openSocketCount == 1 && messages.openCallCount == 1 })
                for _ in 0..<200 where try await heard(in: page).isEmpty { try await Task.sleep(for: .milliseconds(20)) }
                #expect(try await heard(in: page) == ["open"])
                turn(false)
                #expect(await until { messages.openSocketCount == 0 && messages.openCallCount == 0 })
                #expect(try await run("return [await call];", in: page) == ["failed"])
                #expect(try await heard(in: page) == ["open", "close 1006"])
                turn(true)
            }
        }
    }

    /// A page gets its way to this Mac's apps as it loads, so turning its site's switch on loads it again.
    @Test func turningASiteOnLoadsItsPageAgain() async throws {
        let web = try LocalPageServer { _, _ in .html("<title>page</title>") }
        let base = try await web.start()
        defer { web.stop() }
        try await withSwitches(on: []) {
            let origin = try #require(SiteOrigin.of(base))
            let tab = Tab(url: base, title: "page", spaceID: Library.shared.spaces[0].id)
            defer { tab.close() }
            let page = tab.ensureWebView()
            #expect(await until { page.title == "page" && !page.isLoading })
            _ = try await page.callAsyncJavaScript("window.before = true; return 0;", contentWorld: .page)
            let panel = try #require(SitePanel.forTesting(tab: tab))
            defer { panel.close() }
            panel.debugPage("morepage")
            panel.debugChooseRow("1 \(SitePanel.localAppsTitle)")
            #expect(SitePermissions.localReceivers(origin: origin, profile: Profile.defaultID))
            var fresh = false
            for _ in 0..<500 where !fresh {
                fresh = (try? await page.callAsyncJavaScript("return window.before !== true && document.title === 'page';", contentWorld: .page) as? Bool) ?? false
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(fresh)
        }
    }

    /// Back on a page WebKit kept: its socket ended as it left, and it hears so, to connect again.
    @Test func aPageComeBackToHearsItsSocketEnded() async throws {
        let server = try LocalSocketServer(), port = try await server.start()
        defer { server.stop() }
        try await withPage { page, messages in
            _ = try await run(Self.open + "await new Promise((done) => ws.addEventListener('open', done)); return [];", in: page, ["port": port])
            messages.pageLeft()
            #expect(try await heard(in: page) == ["open"])
            _ = try await run("window.dispatchEvent(new PageTransitionEvent('pageshow', { persisted: true })); return [];", in: page)
            #expect(try await heard(in: page) == ["open", "error", "close 1006"])
        }
    }

    /// A page that stops waiting hears so at once, with its own reason, and the call to the app ends.
    @Test func aPageCanStopWaitingForAnApp() async throws {
        let web = try LocalPageServer { _, _ in LocalPageServer.Reply(delay: 30) }
        let base = try await web.start()
        defer { web.stop() }
        try await withPage { page, messages in
            let result = try await run("""
                const why = [];
                try { await fetch(url, { signal: AbortSignal.timeout(200) }); } catch (error) { why.push(error.name); }
                const stop = new AbortController();
                setTimeout(() => stop.abort('enough'), 100);
                try { await fetch(url, { signal: stop.signal }); } catch (error) { why.push(error); }
                const xhr = new XMLHttpRequest();
                xhr.open('GET', url);
                xhr.timeout = 100;
                xhr.send();
                why.push(await new Promise((done) => { xhr.onloadend = xhr.ontimeout = (event) => done(event.type); }));
                return why;
                """, in: page, ["url": base.absoluteString])
            #expect(result == ["TimeoutError", "enough", "timeout"])
            #expect(await until(3) { messages.openCallCount == 0 })
        }
    }

    /// One request object used again: only the answer to its last request is its own, and a type chosen before `open`
    /// counts.
    @Test func aRequestUsedAgainGetsItsOwnAnswer() async throws {
        let origin = origin
        let web = try LocalPageServer { _, path in
            LocalPageServer.Reply(headers: ["Access-Control-Allow-Origin": origin, "Content-Type": "application/json"],
                                  body: Data(#"{"path":"\#(path)"}"#.utf8), delay: path == "/slow" ? 0.6 : 0)
        }
        let base = try await web.start()
        defer { web.stop() }
        try await withPage { page, _ in
            let result = try await run("""
                const xhr = new XMLHttpRequest(), got = [];
                const wait = (ms) => new Promise((done) => setTimeout(done, ms));
                xhr.onload = (event) => got.push(event.target.response.path);
                xhr.onabort = () => got.push('abort');
                xhr.responseType = 'json';
                xhr.open('GET', new URL('/slow', url));
                xhr.send();
                await wait(100);
                xhr.abort();
                xhr.open('GET', new URL('/next', url));
                xhr.send();
                await wait(1200);
                return got;
                """, in: page, ["url": base.absoluteString])
            #expect(result == ["abort", "/next"])
        }
    }

    /// A link that turns out to be a download, or a load that's stopped, leaves the page and its socket as they are;
    /// a page that takes its place ends it.
    @Test func onlyAPageThatLeavesLosesItsSocket() async throws {
        let server = try LocalSocketServer(), port = try await server.start()
        defer { server.stop() }
        let web = try LocalPageServer { _, path in
            var reply = LocalPageServer.Reply.html("<!doctype html><title>\(path)</title>")
            if path == "/never" { reply.delay = 30 }
            return reply
        }
        let base = try await web.start()
        defer { web.stop() }
        var parts = try #require(URLComponents(url: base, resolvingAgainstBaseURL: false))
        // The same server by its other name: another site.
        parts.host = parts.host == "localhost" ? "127.0.0.1" : "localhost"
        let elsewhere = try #require(parts.url)
        try await withSwitches(on: [try #require(SiteOrigin.of(base))]) {
            let manager = TabManager(spaceID: Library.shared.spaces[0].id)
            defer { manager.invalidate() }
            let tab = manager.newTab(url: base.appendingPathComponent("first"), select: true)
            let page = tab.ensureWebView()
            #expect(await until { page.title == "/first" && !page.isLoading })
            _ = try await run(Self.open + "await new Promise((done) => ws.addEventListener('open', done)); return [];", in: page, ["port": port])
            page.load(URLRequest(url: elsewhere.appendingPathComponent("never")))
            try await Task.sleep(for: .milliseconds(400))
            _ = try await run("ws.send('leaving'); return [];", in: page)
            page.stopLoading()
            #expect(await until { !page.isLoading })
            _ = try await run("ws.send('stayed'); return [];", in: page)
            #expect(await until { server.heard == ["text leaving", "text stayed"] }, "\(server.heard)")
            #expect(try await heard(in: page) == ["open"])
            page.load(URLRequest(url: elsewhere.appendingPathComponent("second")))
            #expect(await until { page.title == "/second" })
            #expect(await until { server.heard.count == 3 }, "the connection ended with its page")
        }
    }
}

/// An app on this Mac with a WebSocket: what it heard, in order, and how each connection ended.
nonisolated private final class LocalSocketServer: @unchecked Sendable {
    private let listener: NWListener
    private let echoes: Bool
    private let queue = DispatchQueue(label: "zigzag.tests.local-socket-server")
    private let lock = NSLock()
    private var connections: [NWConnection] = []
    private var notes: [String] = []

    var heard: [String] { lock.withLock { notes } }

    init(echoes: Bool = false) throws {
        self.echoes = echoes
        let parameters = NWParameters.tcp
        parameters.defaultProtocolStack.applicationProtocols.insert(NWProtocolWebSocket.Options(), at: 0)
        listener = try NWListener(using: parameters, on: .any)
        listener.newConnectionHandler = { [weak self] connection in
            guard let self else { return }
            lock.withLock { connections.append(connection) }
            connection.start(queue: queue)
            next(on: connection)
        }
    }

    func start() async throws -> Int {
        listener.start(queue: queue)
        for _ in 0..<250 {
            if let port = listener.port?.rawValue, port != 0 { return Int(port) }
            try await Task.sleep(for: .milliseconds(20))
        }
        throw CocoaError(.fileNoSuchFile)
    }

    func stop() {
        listener.cancel()
        lock.withLock { connections }.forEach { $0.cancel() }
    }

    private func next(on connection: NWConnection) {
        connection.receiveMessage { [weak self] data, context, _, error in
            guard let self else { return }
            let metadata = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
            guard error == nil, let metadata else { return note("gone") }
            let text = String(decoding: data ?? Data(), as: UTF8.self)
            switch metadata.opcode {
            case .text:
                note("text \(text)")
                if echoes {
                    let context = NWConnection.ContentContext(identifier: "echo", metadata: [NWProtocolWebSocket.Metadata(opcode: .text)])
                    connection.send(content: data, contentContext: context, isComplete: true, completion: .contentProcessed { _ in })
                }
            case .binary: note("data \(text)")
            case .close: return note("close \(Self.number(of: metadata.closeCode))")
            default: break
            }
            next(on: connection)
        }
    }

    private static func number(of code: NWProtocolWebSocket.CloseCode) -> Int {
        switch code {
        case .protocolCode(let code): Int(code.rawValue)
        case .applicationCode(let code), .privateCode(let code): Int(code)
        @unknown default: 0
        }
    }

    private func note(_ text: String) { lock.withLock { notes.append(text) } }
}
