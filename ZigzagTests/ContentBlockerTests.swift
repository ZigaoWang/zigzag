import Foundation
import os
import Testing
import WebKit
@testable import Zigzag

/// A small list in place of the bundled ones, which the test host doesn't compile: it stops /ads/ and hides .ad.
@MainActor
enum TestLists {
    nonisolated static let rules = """
    [{"trigger": {"url-filter": "/ads/"}, "action": {"type": "block"}},
     {"trigger": {"url-filter": ".*"}, "action": {"type": "css-display-none", "selector": ".ad"}}]
    """

    static func compiled(_ name: String, in store: WKContentRuleListStore) async throws -> WKContentRuleList {
        try #require(try await store.compileContentRuleList(forIdentifier: name, encodedContentRuleList: rules))
    }

    /// A rule list store of the test's own.
    static func withStore(_ body: (WKContentRuleListStore) async throws -> Void) async throws {
        let folder = try FileManager.default.scratchFolder("zigzag-lists")
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(try #require(WKContentRuleListStore(url: folder)))
    }

    /// Ad blocking on with that list, except on the `allowed` sites.
    static func using(allowed: Set<String>, _ body: () async throws -> Void) async throws {
        try await withStore { store in
            let list = try await compiled("zigzag-test-list", in: store)
            let lists = ContentBlocker.ruleLists, enabled = ContentBlocker.isEnabled, sites = ContentBlocker.allowedSites
            defer {
                ContentBlocker.use(lists)
                ContentBlocker.isEnabled = enabled
                ContentBlocker.allowedSites = sites
            }
            ContentBlocker.use([list])
            ContentBlocker.isEnabled = true
            ContentBlocker.allowedSites = allowed
            try await body()
        }
    }

    /// An address on the same server under its other name, another site to Zigzag, that sends the page on to `url`.
    static func sending(to url: URL) throws -> URL {
        let port = try #require(url.port), other = url.host() == "localhost" ? "127.0.0.1" : "localhost"
        return try #require(URL(string: "http://\(other):\(port)/to?\(url.absoluteString)"))
    }

    /// The server's answer at such an address.
    nonisolated static func sendingOn(_ path: String) -> LocalPageServer.Reply? {
        guard path.hasPrefix("/to?") else { return nil }
        return LocalPageServer.Reply(status: "302 Found", headers: ["Location": String(path.dropFirst("/to?".count))])
    }

    /// Whether a request the list stops gets through.
    static func loadsAds(in page: WKWebView) async throws -> Bool {
        try await page.callAsyncJavaScript("return await fetch('/ads/' + Math.random()).then(() => true, () => false)", contentWorld: .page) as? Bool == true
    }
}

/// The ad and tracker lists in the app (scripts/update_blocklists.sh): what they stop, and that pages themselves open;
/// and each page's own ad blocking.
@MainActor
@Suite(.serialized)
struct ContentBlockerTests {
    private typealias Rule = [String: [String: Any]]

    private static func rules(_ list: ContentBlocker.Bundled) throws -> [Rule] {
        let json = try #require(list.rules())
        return try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [Rule])
    }

    private static func kind(_ rule: Rule) -> String? { rule["action"]?["type"] as? String }
    private static func types(_ rule: Rule) -> [String]? { rule["trigger"]?["resource-type"] as? [String] }
    private static func context(_ rule: Rule) -> [String]? { rule["trigger"]?["load-context"] as? [String] }
    /// The exception every page opens by.
    private static func opensPages(_ rule: Rule) -> Bool {
        kind(rule) == "ignore-previous-rules" && rule["trigger"]?["url-filter"] as? String == ".*"
            && types(rule) == ["document"] && context(rule) == ["top-frame"]
    }

    @Test func onlyRulesMeantForPagesStopAPage() throws {
        let rules = try Self.rules(.blocking)
        let opening = try #require(rules.firstIndex(where: Self.opensPages))
        #expect(opening > 100_000)
        let stopping = rules[(opening + 1)...].filter {
            Self.kind($0) == "block" && Self.context($0) != ["child-frame"] && Self.types($0)?.contains("document") != false
        }
        #expect(!stopping.isEmpty)
        #expect(stopping.allSatisfy { Self.types($0) == ["document"] })
    }

    /// The exception that opens pages would cancel the hiding rules too, were they in its list.
    @Test func hidingRulesHaveAListOfTheirOwnWithTheSameExceptions() throws {
        let blocking = try Self.rules(.blocking), hiding = try Self.rules(.hiding)
        #expect(!blocking.contains { Self.kind($0) == "css-display-none" })
        #expect(hiding.contains { Self.kind($0) == "css-display-none" })
        #expect(!hiding.contains { Self.kind($0) == "block" || Self.opensPages($0) })
        let exceptions = blocking.filter { Self.kind($0) == "ignore-previous-rules" && !Self.opensPages($0) }
        #expect(exceptions.count > 1_000)
        #expect(Array(hiding.suffix(exceptions.count)) as NSArray == exceptions as NSArray)
    }

    /// A newsletter's link: its click tracker sends you on to the article, and the article's own requests to the
    /// tracker stay blocked.
    @Test func aLinkThroughAClickTrackerOpensThePage() async throws {
        let asked = OSAllocatedUnfairLock<[String]>(initialState: [])
        let server = try LocalPageServer { _, path in
            asked.withLock { $0.append(path) }
            switch path {
            case "/track/click": return .init(status: "302 Found", headers: ["Location": "/article"])
            case "/article":
                return .html("""
                <!doctype html><div class="ad">Ad</div><img src="/track/open.gif"><iframe src="/track/frame"></iframe><img src="/photo.gif">
                """)
            default: return .html("")
            }
        }
        let address = try await server.start()
        defer { server.stop() }

        let opening = try #require(try Self.rules(.blocking).first(where: Self.opensPages))
        let tracker: Rule = ["trigger": ["url-filter": "/track/"], "action": ["type": "block"]]
        let popUp: Rule = ["trigger": ["url-filter": "/popup/", "resource-type": ["document"]], "action": ["type": "block"]]
        let ad: Rule = ["trigger": ["url-filter": ".*"], "action": ["type": "css-display-none", "selector": ".ad"]]
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("ContentBlockerTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = try #require(WKContentRuleListStore(url: folder))
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        for (name, rules) in [("blocking", [tracker, opening, popUp]), ("hiding", [ad])] {
            let json = String(decoding: try JSONSerialization.data(withJSONObject: rules), as: UTF8.self)
            configuration.userContentController.add(try #require(try await store.compileContentRuleList(forIdentifier: name, encodedContentRuleList: json)))
        }
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)

        #expect(await Loading.load(address.appending(path: "track/click"), in: webView) == nil)
        #expect(webView.url?.path() == "/article")
        #expect(asked.withLock { $0.contains("/photo.gif") && !$0.contains("/track/open.gif") && !$0.contains("/track/frame") })
        #expect(try await webView.evaluateJavaScript("getComputedStyle(document.querySelector('.ad')).display") as? String == "none")
        // A rule meant for pages still stops one.
        let stopped = await Loading.load(address.appending(path: "popup/ad"), in: webView)
        #expect(stopped?.domain == "WebKitErrorDomain" && stopped?.code == 104)
    }

    // MARK: An update's new lists

    /// After an update, the last version's lists block until the new ones are compiled; then they go, from the open
    /// pages and the store.
    @Test func theLastVersionsListsServeWhileNewOnesCompile() async throws {
        let server = try Self.pages()
        let site = try await server.start()
        defer { server.stop() }
        try await TestLists.using(allowed: []) {
            try await TestLists.withStore { store in
                for name in ["zigzag-blocklist-old", "zigzag-hiding-old"] { _ = try await TestLists.compiled(name, in: store) }
                var used: [[String]] = []
                let token = ContentBlocker.changed.observe { used.append(ContentBlocker.ruleLists.compactMap(\.identifier)) }
                defer { token.cancel() }
                await ContentBlocker.load(version: "new", in: store) { _ in nil }
                #expect(used.first == ["zigzag-blocklist-old", "zigzag-hiding-old"])
                let configuration = WebKitPrivateAPITests.ephemeralConfiguration()
                ContentBlocker.attach(to: configuration)
                let page = WKWebView(frame: .zero, configuration: configuration)
                page.load(URLRequest(url: site.appending(path: "page")))
                try await Self.arrived(site.appending(path: "page"), in: page)
                #expect(try await TestLists.loadsAds(in: page) == false)

                // The new lists stop something else.
                await ContentBlocker.load(version: "new", in: store) { _ in TestLists.rules.replacingOccurrences(of: "/ads/", with: "/other/") }
                #expect(used.last == ["zigzag-blocklist-new", "zigzag-hiding-new"])
                ContentBlocker.apply(to: page, for: page.url)
                #expect(try await TestLists.loadsAds(in: page))
                var kept: [String]?
                for _ in 0..<100 {
                    kept = await store.availableIdentifiers()
                    if kept?.count == 2 { break }
                    try await Task.sleep(for: .milliseconds(50))
                }
                #expect(kept?.sorted() == ["zigzag-blocklist-new", "zigzag-hiding-new"])

                // Compiled already: looked up, nothing read.
                used = []
                await ContentBlocker.load(version: "new", in: store) { _ in nil }
                #expect(used == [["zigzag-blocklist-new", "zigzag-hiding-new"]])
            }
        }
    }

    /// The first launch after an update can load a page before the last version's lists are looked up: one without ad
    /// blocking goes without those too.
    @Test func aPageLoadedBeforeTheLastListsAreFoundGoesWithoutThem() async throws {
        let server = try Self.pages()
        let site = try await server.start(), allowed = try Self.localhost(site)
        defer { server.stop() }
        try await TestLists.using(allowed: ["localhost"]) {
            try await TestLists.withStore { store in
                let last = try await TestLists.compiled("zigzag-blocklist-last", in: store)
                #expect(UserDefaults.standard.stringArray(forKey: "BlocklistsLastUsed") == ["zigzag-test-list"])
                UserDefaults.standard.set(["zigzag-blocklist-last"], forKey: "BlocklistsLastUsed")
                let app = try await Self.tab(at: allowed.appending(path: "app"))
                defer { app.close() }
                ContentBlocker.use([last])
                let opened = try await Self.tab(at: site.appending(path: "opened"), openedBy: app)
                defer { opened.close() }
                #expect(try await TestLists.loadsAds(in: opened.ensureWebView()) == false)
                #expect(try await TestLists.loadsAds(in: app.ensureWebView()))
            }
        }
    }

    // MARK: Each page's own

    private static func pages() throws -> LocalPageServer {
        try LocalPageServer { _, path in TestLists.sendingOn(path) ?? .html("<!doctype html><title>page</title>") }
    }

    /// The same server under another name, another site to Zigzag.
    private static func localhost(_ site: URL) throws -> URL {
        try #require(URL(string: site.absoluteString.replacingOccurrences(of: "127.0.0.1", with: "localhost")))
    }

    private static func arrived(_ url: URL, in page: WKWebView) async throws {
        for _ in 0..<200 where page.isLoading || page.title != "page" || page.url?.path != url.path { try await Task.sleep(for: .milliseconds(50)) }
        #expect(page.title == "page" && page.url?.path == url.path)
    }

    /// A tab with the page at `url`; with an opener, on its set of lists, as a page's new window is.
    private static func tab(at url: URL, openedBy opener: Tab? = nil) async throws -> Tab {
        let tab = Tab(url: nil, spaceID: UUID(), configuration: opener?.ensureWebView().configuration)
        tab.load(url)
        try await arrived(url, in: tab.ensureWebView())
        return tab
    }

    /// `blockingAtFirst`: whether ad blocking is on as the page loads, or turned on in Settings after it has.
    @Test(arguments: [true, false])
    func aTabAPageOpensLeavesThePagesOwnBlocking(blockingAtFirst: Bool) async throws {
        let server = try Self.pages()
        let site = try await server.start(), allowed = try Self.localhost(site)
        defer { server.stop() }
        try await TestLists.using(allowed: ["localhost"]) {
            ContentBlocker.isEnabled = blockingAtFirst
            let app = try await Self.tab(at: allowed.appending(path: "app"))
            defer { app.close() }
            ContentBlocker.isEnabled = true
            #expect(try await TestLists.loadsAds(in: app.ensureWebView()))
            let opened = try await Self.tab(at: site.appending(path: "opened"), openedBy: app)
            defer { opened.close() }
            #expect(try await TestLists.loadsAds(in: opened.ensureWebView()) == false)
            #expect(try await TestLists.loadsAds(in: app.ensureWebView()))
            // The first page loading again leaves the other's on.
            let again = allowed.appending(path: "again")
            app.load(again)
            try await Self.arrived(again, in: app.ensureWebView())
            #expect(try await TestLists.loadsAds(in: app.ensureWebView()))
            #expect(try await TestLists.loadsAds(in: opened.ensureWebView()) == false)
        }
    }

    private static func goTo(_ url: URL, in page: WKWebView) async throws {
        _ = try await page.callAsyncJavaScript("location.href = address", arguments: ["address": url.absoluteString], contentWorld: .page)
    }

    /// WebKit leaves the lists out of a load to its end: one an allowed site sends on to a blocked one is loaded again.
    @Test func aPageSentOnFollowsTheSiteItLandsOn() async throws {
        let server = try Self.pages()
        let site = try await server.start()
        defer { server.stop() }
        try await TestLists.using(allowed: ["localhost"]) {
            let tab = try await Self.tab(at: site.appending(path: "first"))
            defer { tab.close() }
            let page = tab.ensureWebView()
            // An address of yours, then a link in the page.
            let typed = site.appending(path: "typed"), linked = site.appending(path: "linked")
            tab.load(try TestLists.sending(to: typed), by: .you)
            try await Self.arrived(typed, in: page)
            #expect(tab.url == typed)
            #expect(try await TestLists.loadsAds(in: page) == false)
            try await Self.goTo(TestLists.sending(to: linked), in: page)
            try await Self.arrived(linked, in: page)
            #expect(tab.url == linked)
            #expect(try await TestLists.loadsAds(in: page) == false)
            #expect(page.backForwardList.backList.map(\.url.path) == ["/first", "/typed"])
            // The other way round.
            let allowed = try Self.localhost(site).appending(path: "allowed")
            tab.load(try TestLists.sending(to: allowed), by: .you)
            try await Self.arrived(allowed, in: page)
            #expect(try await TestLists.loadsAds(in: page))
        }
    }

    /// A window sent back from an allowed site keeps the page that opened it, which a sign-in talks to and loading it
    /// again would cut off. One opened without it is blocked.
    @Test(arguments: [true, false])
    func aWindowSentOnKeepsThePageThatOpenedIt(hasOpener: Bool) async throws {
        let server = try Self.pages()
        let site = try await server.start()
        defer { server.stop() }
        try await TestLists.using(allowed: ["localhost"]) {
            let host = WindowlessHost()
            let app = try await Self.tab(at: site.appending(path: "app"))
            app.host = host
            defer { (host.tabs + [app]).forEach { $0.close() } }
            let signIn = try Self.localhost(site).appending(path: "signin"), back = site.appending(path: "back")
            _ = try await app.ensureWebView().callAsyncJavaScript("window.open(address, '_blank', features)",
                arguments: ["address": signIn.absoluteString, "features": hasOpener ? "" : "noopener"], contentWorld: .page)
            let window = try #require(host.tabs.first).ensureWebView()
            try await Self.arrived(signIn, in: window)
            try await Self.goTo(TestLists.sending(to: back), in: window)
            try await Self.arrived(back, in: window)
            #expect(try await window.callAsyncJavaScript("return !!window.opener", contentWorld: .page) as? Bool == hasOpener)
            #expect(try await TestLists.loadsAds(in: window) == hasOpener)
        }
    }

    /// An allowed site and a blocked one that send each other on without end stop, as any two do.
    @Test func sitesThatSendEachOtherOnStillEnd() async throws {
        let asked = ProfileProxyTests.Counter(), port = OSAllocatedUnfairLock(initialState: 0)
        let server = try LocalPageServer { _, path in
            asked.add()
            let next = path == "/ping" ? "127.0.0.1:\(port.withLock { $0 })/pong" : "localhost:\(port.withLock { $0 })/ping"
            return LocalPageServer.Reply(status: "302 Found", headers: ["Location": "http://" + next])
        }
        let site = try await server.start()
        defer { server.stop() }
        port.withLock { $0 = site.port ?? 0 }
        try await TestLists.using(allowed: ["localhost"]) {
            let tab = Tab(url: nil, spaceID: UUID())
            defer { tab.close() }
            tab.load(try Self.localhost(site).appending(path: "ping"))
            let page = tab.ensureWebView()
            for _ in 0..<200 where !ErrorPage.mayReturn(to: page) { try await Task.sleep(for: .milliseconds(50)) }
            #expect(ErrorPage.mayReturn(to: page))
            #expect(asked.count < 100)
        }
    }

    /// Where WebKit has no choice per page, the lists still come off the web view for an allowed site.
    @Test func anAllowedSiteLoadsWithoutTheListsOnAnyWebKit() async throws {
        let server = try Self.pages()
        let site = try await server.start(), url = site.appending(path: "page")
        defer { server.stop() }
        try await TestLists.using(allowed: ["127.0.0.1"]) {
            let configuration = WebKitPrivateAPITests.ephemeralConfiguration()
            ContentBlocker.attach(to: configuration)
            let page = WKWebView(frame: .zero, configuration: configuration)
            WebKitPrivateAPI.$debugUnavailable.withValue(["_setContentRuleListsEnabled:exceptions:"]) {
                ContentBlocker.prepare(page, for: url, preferences: WKWebpagePreferences())
            }
            page.load(URLRequest(url: url))
            try await Self.arrived(url, in: page)
            #expect(try await TestLists.loadsAds(in: page))
        }
    }

    /// A pop-up window has no Site Controls of its own: it goes without ad blocking where its site does, and where the
    /// page that opened it does.
    @Test(arguments: [nil, "localhost", "127.0.0.1"])
    func aPopUpWindowFollowsItsSiteAndItsOpener(allowed: String?) async throws {
        let server = try Self.pages()
        let site = try await server.start(), pay = try Self.localhost(site).appending(path: "pay")
        defer { server.stop() }
        try await TestLists.using(allowed: Set([allowed].compactMap { $0 })) {
            let shop = try await Self.tab(at: site.appending(path: "shop"))
            defer { shop.close() }
            // The shop has a frame from the pop-up's site, with its site filters.
            let scripts = shop.ensureWebView().configuration.userContentController
            await PageFilters.prepare(scripts, for: pay, mainFrame: false, wanted: true)
            let page = PopupWindowController.open(configuration: shop.ensureWebView().configuration, features: WKWindowFeatures(),
                                                  parent: nil, opener: shop)
            let popup = try #require(PopupWindowController.all.first { $0.webView === page })
            defer { popup.window?.close() }
            page.load(URLRequest(url: pay))
            try await Self.arrived(pay, in: page)
            #expect(try await TestLists.loadsAds(in: page) == (allowed != nil))
            #expect(PageFilters.hosts(in: scripts).contains("localhost") == (allowed == nil))
            // The page behind keeps its own.
            #expect(try await TestLists.loadsAds(in: shop.ensureWebView()) == (allowed == "127.0.0.1"))
        }
    }

    /// A window that pop-up opens, a payment's bank, goes without it too, though its own site and the shop have it on.
    @Test func aPopUpsOwnPopUpGoesWithoutAsItDoes() async throws {
        let server = try Self.pages()
        let site = try await server.start(), pay = try Self.localhost(site).appending(path: "pay"), bank = site.appending(path: "bank")
        defer { server.stop() }
        try await TestLists.using(allowed: ["localhost"]) {
            let shop = try await Self.tab(at: site.appending(path: "shop"))
            defer { shop.close() }
            let configuration = shop.ensureWebView().configuration
            let page = PopupWindowController.open(configuration: configuration, features: WKWindowFeatures(), parent: nil, opener: shop)
            // They share the shop's page scripts.
            var popups: [PopupWindowController] {
                PopupWindowController.all.filter { $0.webView.configuration.userContentController === configuration.userContentController }
            }
            defer { popups.forEach { $0.window?.close() } }
            page.load(URLRequest(url: pay))
            try await Self.arrived(pay, in: page)
            _ = try await page.callAsyncJavaScript("window.open(address, '_blank', 'width=400,height=300')",
                                                   arguments: ["address": bank.absoluteString], contentWorld: .page)
            let opened = try #require(popups.first { $0.webView !== page }).webView
            try await Self.arrived(bank, in: opened)
            #expect(try await TestLists.loadsAds(in: opened))
            #expect(try await TestLists.loadsAds(in: shop.ensureWebView()) == false)
        }
    }

    /// The lists reach people only with a release, so scripts/release.sh warns when they're over two weeks old.
    @Test func aReleaseHearsOfOldLists() throws {
        let repo = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("ContentBlockerTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: copy) }
        let scripts = copy.appending(path: "scripts"), lists = copy.appending(path: "Zigzag/Resources/Blocklists")
        for folder in [scripts, lists] { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) }
        let script = scripts.appending(path: "update_blocklists.sh")
        try FileManager.default.copyItem(at: repo.appending(path: "scripts/update_blocklists.sh"), to: script)

        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = .gmt
        format.dateFormat = "yyyyMMddHHmm"
        func passes(daysOld: Double) throws -> Bool {
            let made = format.string(from: Date(timeIntervalSinceNow: -daysOld * 86_400))
            try Data(#"{"easylist": "\#(made)"}"#.utf8).write(to: lists.appending(path: "blocklist.info.json"))
            let check = Process()
            check.executableURL = URL(fileURLWithPath: "/bin/zsh")
            check.arguments = [script.path, "--check"]
            check.standardOutput = FileHandle.nullDevice
            try check.run()
            check.waitUntilExit()
            return check.terminationStatus == 0
        }
        #expect(try passes(daysOld: 1))
        #expect(try passes(daysOld: 13))
        #expect(try !passes(daysOld: 16))
    }

    private final class Loading: NSObject, WKNavigationDelegate {
        private var done: CheckedContinuation<NSError?, Never>?

        /// Loads a page to its end; the error if it didn't come.
        static func load(_ url: URL, in webView: WKWebView) async -> NSError? {
            let loading = Loading()
            webView.navigationDelegate = loading
            let error = await withCheckedContinuation { done in
                loading.done = done
                webView.load(URLRequest(url: url))
            }
            withExtendedLifetime(loading) {}
            return error
        }

        private func finish(_ error: NSError?) { done?.resume(returning: error); done = nil }
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish(nil) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish(error as NSError) }
        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish(error as NSError) }
    }
}
