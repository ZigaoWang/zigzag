import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Tracking prevention (#801): on for every profile, third-party cookies only on a site you've used, and never a
/// store-wide off switch.
@MainActor
@Suite(.serialized)
struct CrossSiteCookiesTests {
    /// WebKit's own switch, read back through the same private name it's set by.
    private func trackingPreventionIsOn(_ store: WKWebsiteDataStore) -> Bool? {
        let name = NSSelectorFromString("_resourceLoadStatisticsEnabled")
        guard store.responds(to: name) else { return nil }
        typealias Get = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(store.method(for: name), to: Get.self)(store, name)
    }

    /// The mode WebKit blocks third-party cookies in, as WebKit names it.
    private func thirdPartyCookieBlocking(_ store: WKWebsiteDataStore) -> String? {
        let name = NSSelectorFromString("_thirdPartyCookieBlockingModeForTesting")
        return store.perform(name)?.takeUnretainedValue() as? String
    }

    @Test func trackingPreventionStaysOnAndOnlyRelaxesOnSitesYouveUsed() throws {
        let store = WKWebsiteDataStore.nonPersistent()
        // WebKit starts stricter than Zigzag needs: every third-party cookie blocked.
        let wasOn = try #require(trackingPreventionIsOn(store))
        let wasBlocking = try #require(thirdPartyCookieBlocking(store))
        #expect(wasOn)
        #expect(wasBlocking == "All")
        WebKitSetup.scopeCrossSiteCookies(in: store)
        #expect(trackingPreventionIsOn(store) == true)
        // The exception is the site's own user interaction, not a store-wide allow.
        #expect(thirdPartyCookieBlocking(store) == "AllOnSitesWithoutUserInteraction")
    }

    @Test func tellingAStoreAgainChangesNothing() throws {
        let store = WKWebsiteDataStore.nonPersistent()
        guard thirdPartyCookieBlocking(store) != nil else { return }
        WebKitSetup.scopeCrossSiteCookies(in: store)
        let once = try #require(thirdPartyCookieBlocking(store))
        WebKitSetup.scopeCrossSiteCookies(in: store)
        #expect(thirdPartyCookieBlocking(store) == once)
        #expect(trackingPreventionIsOn(store) == true)
    }
}

@MainActor
private final class PageLoad: NSObject, WKNavigationDelegate {
    private var done: CheckedContinuation<Void, Never>?

    func load(_ url: URL, in webView: WKWebView) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            done = continuation
            webView.navigationDelegate = self
            webView.load(URLRequest(url: url))
        }
    }

    private func finish() {
        done?.resume()
        done = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { finish() }
}

nonisolated private final class TestPort: @unchecked Sendable {
    var value: UInt16 = 0
}

extension CrossSiteCookiesTests {
    /// Scratch policy defaults and seams, restored after `body`.
    private func withScratchPolicy(_ body: (_ profile: UUID) async throws -> Void) async throws {
        let suite = "CrossSiteCookiesTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let savedDefaults = SiteCookiePolicy.defaults, savedRuleStore = SiteCookiePolicy.ruleStore
        let savedLog = SiteCookiePolicy.logInteraction, savedClear = SiteCookiePolicy.clearStatistics
        let savedOpen = SiteCookiePolicy.openTopSites, savedStoreIfMade = SiteCookiePolicy.storeIfMade
        let savedRevoke = SiteCookiePolicy.storeForRevoke
        SiteCookiePolicy.defaults = defaults
        SiteCookiePolicy.ruleStore = nil
        SiteCookiePolicy.storeIfMade = { _ in nil }
        SiteCookiePolicy.storeForRevoke = { _ in nil }
        SiteCookiePolicy.logInteraction = { _, _, done in done() }
        SiteCookiePolicy.clearStatistics = { _ in }
        SiteCookiePolicy.openTopSites = { _ in [] }
        defer {
            SiteCookiePolicy.defaults = savedDefaults
            SiteCookiePolicy.ruleStore = savedRuleStore
            SiteCookiePolicy.logInteraction = savedLog
            SiteCookiePolicy.clearStatistics = savedClear
            SiteCookiePolicy.openTopSites = savedOpen
            SiteCookiePolicy.storeIfMade = savedStoreIfMade
            SiteCookiePolicy.storeForRevoke = savedRevoke
            defaults.removeScratchSuite(suite)
        }
        try await body(UUID())
    }

    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    private func cookieNames(in store: WKWebsiteDataStore) async -> [String] {
        await store.httpCookieStore.allCookies().map(\.name).sorted()
    }

    private func waitForCookieNames(in store: WKWebsiteDataStore, until condition: @escaping (Set<String>) -> Bool,
                                    timeout: TimeInterval = 5) async -> [String] {
        let end = Date().addingTimeInterval(timeout)
        var names: [String] = []
        while Date() < end {
            names = await cookieNames(in: store)
            if condition(Set(names)) { return names }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return names
    }

    private func clearCookies(in store: WKWebsiteDataStore) async {
        for cookie in await store.httpCookieStore.allCookies() {
            await store.httpCookieStore.deleteCookie(cookie)
        }
    }

    private func waitForFrames(_ count: Int, in webView: WKWebView, timeout: TimeInterval = 5) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if let text = (try? await webView.evaluateJavaScript("String(window.frameReady || 0)")) as? String,
               let ready = Int(text), ready >= count { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    private func configuredWebView(store: WKWebsiteDataStore, profile: UUID) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = store
        SiteCookiePolicy.attach(to: configuration, profile: profile)
        return WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
    }

    private func startRuntimePages() async throws -> (server: LocalPageServer, port: UInt16) {
        let port = TestPort()
        let server = try LocalPageServer { _, path in
            let p = port.value
            switch path {
            case "/top":
                return .init(headers: ["Content-Type": "text/html", "Set-Cookie": "top=1; Path=/"], body: Data("""
                <!doctype html><script>
                window.frameReady = 0;
                addEventListener('message', e => { if (e.data === 'ready') window.frameReady++ });
                document.cookie = 'topjs=1';
                </script>
                <iframe src="http://127.0.0.1:\(p)/frame"></iframe>
                <iframe src="http://localhost:\(p)/same"></iframe>
                """.utf8))
            case "/frame":
                return .init(headers: ["Content-Type": "text/html", "Set-Cookie": "frame=1; Path=/"], body: Data("""
                <!doctype html><script>document.cookie = 'js=1'; top.postMessage('ready', '*');</script>
                <iframe src="http://127.0.0.1:\(p)/nested"></iframe>
                """.utf8))
            case "/nested":
                return .init(headers: ["Content-Type": "text/html", "Set-Cookie": "nested=1; Path=/"], body: Data("""
                <!doctype html><script>document.cookie = 'nestedjs=1'; top.postMessage('ready', '*');</script>
                """.utf8))
            case "/same":
                return .init(headers: ["Content-Type": "text/html", "Set-Cookie": "same=1; Path=/"], body: Data("""
                <!doctype html><script>document.cookie = 'samejs=1'; top.postMessage('ready', '*');</script>
                """.utf8))
            case "/reverse":
                return .init(headers: ["Content-Type": "text/html", "Set-Cookie": "retop=1; Path=/"], body: Data("""
                <!doctype html><script>
                window.frameReady = 0;
                addEventListener('message', e => { if (e.data === 'ready') window.frameReady++ });
                document.cookie = 'retopjs=1';
                </script>
                <iframe src="http://localhost:\(p)/reverse-frame"></iframe>
                """.utf8))
            case "/reverse-frame":
                return .init(headers: ["Content-Type": "text/html", "Set-Cookie": "reverseframe=1; Path=/"], body: Data("""
                <!doctype html><script>document.cookie = 'reversejs=1'; top.postMessage('ready', '*');</script>
                """.utf8))
            default:
                return .html("")
            }
        }
        let base = try await server.start()
        port.value = UInt16(try #require(base.port))
        return (server, port.value)
    }

    @Test func prepareRulesWaitsForQueuedAllowanceLog() async throws {
        try await withScratchPolicy { profile in
            let store = WKWebsiteDataStore.nonPersistent()
            var pending: [(URL, () -> Void)] = []
            SiteCookiePolicy.logInteraction = { url, _, done in pending.append((url, done)) }
            #expect(SiteCookiePolicy.set(.allowSignIn, forSite: "login.example.com", in: profile))
            SiteCookiePolicy.applyAllowances(to: store, in: profile)
            let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 100, height: 100), configuration: WKWebViewConfiguration())
            var finished = false
            let run = Task { @MainActor in
                await SiteCookiePolicy.prepareRules(in: webView, profile: profile)
                finished = true
            }
            #expect(await until { pending.count == 1 })
            try? await Task.sleep(for: .milliseconds(50))
            #expect(!finished)
            #expect(pending.first?.0.absoluteString == "https://login.example.com")
            pending.removeFirst().1()
            await run.value
            #expect(finished)
        }
    }

    @Test func forgettingBlockOnlyChoicesDoesNotClearStatistics() async throws {
        try await withScratchPolicy { profile in
            let store = WKWebsiteDataStore.nonPersistent()
            var cleared = 0
            SiteCookiePolicy.storeForRevoke = { _ in store }
            SiteCookiePolicy.clearStatistics = { _ in cleared += 1 }
            #expect(SiteCookiePolicy.set(.blockThirdParty, forSite: "example.com", in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            #expect(SiteCookiePolicy.forgetAll(in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            #expect(cleared == 0)
        }
    }

    @Test func topSitesKeepsOnlyHTTPPagesOfTheProfile() throws {
        let space = UUID()
        let example = Tab(url: URL(string: "https://example.com/")!, title: "Example", spaceID: space)
        let sub = Tab(url: URL(string: "http://sub.example.com/")!, title: "Sub", spaceID: space)
        let settings = Tab(url: URL(string: "zigzag://settings")!, title: "Settings", spaceID: space)
        let privateTab = Tab(url: URL(string: "https://example.com/")!, title: "Private", spaceID: space)
        privateTab.privateStore = .nonPersistent()
        defer { [example, sub, settings, privateTab].forEach { $0.close() } }
        let sites = SiteCookiePolicy.topSites(of: [example, sub, settings, privateTab], profile: Profile.defaultID)
        #expect(sites.map(\.absoluteString) == ["https://example.com/", "http://sub.example.com/"])
    }

    @Test func settingTheSameChoiceDoesNothing() async throws {
        try await withScratchPolicy { profile in
            let store = WKWebsiteDataStore.nonPersistent()
            var logged: [String] = [], cleared = 0
            SiteCookiePolicy.storeIfMade = { _ in store }
            SiteCookiePolicy.storeForRevoke = { _ in store }
            SiteCookiePolicy.logInteraction = { url, _, done in logged.append(url.absoluteString); done() }
            SiteCookiePolicy.clearStatistics = { _ in cleared += 1 }
            #expect(SiteCookiePolicy.set(.allowSignIn, forSite: "login.example.com", in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            let loggedAfterAllow = logged
            #expect(!SiteCookiePolicy.set(.allowSignIn, forSite: "login.example.com", in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            #expect(logged == loggedAfterAllow)
            #expect(SiteCookiePolicy.set(.blockThirdParty, forSite: "login.example.com", in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            let clearedAfterBlock = cleared
            #expect(!SiteCookiePolicy.set(.blockThirdParty, forSite: "login.example.com", in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            #expect(cleared == clearedAfterBlock)
        }
    }

    @Test func inheritedNormalizesHost() async throws {
        try await withScratchPolicy { profile in
            #expect(SiteCookiePolicy.set(.blockThirdParty, forSite: "example.com", in: profile))
            #expect(SiteCookiePolicy.inherited(forSite: "www.Example.COM", in: profile) == .blockThirdParty)
            #expect(SiteCookiePolicy.inherited(forSite: "sub.example.com", in: profile) == .blockThirdParty)
            #expect(SiteCookiePolicy.inherited(forSite: "not a host", in: profile) == nil)
        }
    }

    @Test func backupCarriesThirdPartyCookieChoicesAndSyncDoesNot() async throws {
        try await withScratchPolicy { profile in
            let defaults = SiteCookiePolicy.defaults
            #expect(SiteCookiePolicy.set(.blockThirdParty, forSite: "example.com", in: Profile.defaultID))
            #expect(SiteCookiePolicy.set(.allowSignIn, forSite: "login.example.com", in: profile))
            let settings = ZigzagBackup.settings(from: defaults, profiles: [Profile.defaultID, profile])
            let key = ProfileKey.crossSiteCookieSites.name(in: profile)
            #expect(settings.values[key] == .dictionary(["login.example.com": .string("allowSignIn")]))

            let targetSuite = "CrossSiteCookiesTests-\(UUID().uuidString)"
            let target = try #require(UserDefaults(suiteName: targetSuite))
            defer { target.removeScratchSuite(targetSuite) }
            ZigzagBackup.apply(settings, to: target, profiles: [Profile.defaultID, profile])
            #expect(target.dictionary(forKey: key) as? [String: String] == ["login.example.com": "allowSignIn"])
            #expect(SyncPreferences.read(from: defaults, profiles: [Profile.defaultID, profile])[key] == nil)
            #expect(!SyncPreferences.owner(key).carried)
        }
    }

    @Test func unknownStoredChoicesAreDropped() async throws {
        try await withScratchPolicy { profile in
            SiteCookiePolicy.defaults.set(["example.com": "bogus", "other.com": "blockThirdParty"],
                                          forKey: ProfileKey.crossSiteCookieSites.name(in: profile))
            #expect(SiteCookiePolicy.all(in: profile) == ["other.com": .blockThirdParty])
        }
    }

    @Test func cleanedRejectsSchemesAndPaths() {
        #expect(SiteCookiePolicy.cleaned("http://example.com") == nil)
        #expect(SiteCookiePolicy.cleaned("example.com/path") == nil)
        #expect(SiteCookiePolicy.cleaned("example.com.") == "example.com")
    }

    @Test func webKitPrivateAPIFallsBackWhenSelectorsAreGone() async throws {
        let store = WKWebsiteDataStore.nonPersistent()
        var done = false
        try await WebKitPrivateAPI.$debugUnavailable.withValue(["_logUserInteraction:completionHandler:"]) {
            WebKitPrivateAPI.logUserInteraction(for: URL(string: "https://example.com")!, in: store) { done = true }
        }
        #expect(done)
        try await WebKitPrivateAPI.$debugUnavailable.withValue(["_clearResourceLoadStatistics:"]) {
            await WebKitPrivateAPI.clearResourceLoadStatistics(in: store)
        }
    }

    @Test func ipv6SiteURLIsBracketed() throws {
        #expect(SiteCookiePolicy.url(forSite: "::1")?.absoluteString == "https://[::1]")
        #expect(SiteCookiePolicy.url(forSite: "2001:db8::1")?.absoluteString == "https://[2001:db8::1]")
        #expect(SiteCookiePolicy.url(forSite: "example.com")?.absoluteString == "https://example.com")
        #expect(SiteCookiePolicy.url(forSite: "not a host") == nil)
        #expect(SiteCookiePolicy.url(forSite: "bad:key") == nil)
        #expect(SiteCookiePolicy.url(forSite: "example.com:443") == nil)
    }

    @Test func defaultChoiceTitleIsDefault() {
        #expect(SiteCookiePolicy.title(for: nil) == "Default")
    }

    @Test func ipv6AllowLogsBracketedURLAndRevokes() async throws {
        try await withScratchPolicy { profile in
            let store = WKWebsiteDataStore.nonPersistent()
            var logged: [String] = [], cleared = 0
            SiteCookiePolicy.storeIfMade = { _ in store }
            SiteCookiePolicy.storeForRevoke = { _ in store }
            SiteCookiePolicy.logInteraction = { url, _, done in logged.append(url.absoluteString); done() }
            SiteCookiePolicy.clearStatistics = { _ in cleared += 1 }
            SiteCookiePolicy.openTopSites = { _ in [] }
            #expect(SiteCookiePolicy.set(.allowSignIn, forSite: "::1", in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            #expect(SiteCookiePolicy.set(.allowSignIn, forSite: "2001:db8::1", in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            #expect(logged == ["https://[::1]", "https://[2001:db8::1]"])
            logged.removeAll()
            #expect(SiteCookiePolicy.clear(forSite: "::1", in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            #expect(cleared == 1)
            #expect(logged == ["https://[2001:db8::1]"])
        }
    }

    @Test func choicesAreKeptPerProfileAndCoverSubdomains() throws {
        let suite = "CrossSiteCookiesTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let saved = SiteCookiePolicy.defaults
        SiteCookiePolicy.defaults = defaults
        let oldStoreIfMade = SiteCookiePolicy.storeIfMade, oldStoreForRevoke = SiteCookiePolicy.storeForRevoke
        SiteCookiePolicy.storeIfMade = { _ in nil }
        SiteCookiePolicy.storeForRevoke = { _ in nil }
        defer {
            SiteCookiePolicy.defaults = saved
            SiteCookiePolicy.storeIfMade = oldStoreIfMade
            SiteCookiePolicy.storeForRevoke = oldStoreForRevoke
            defaults.removeScratchSuite(suite)
        }

        let work = UUID()
        #expect(SiteCookiePolicy.cleaned("www.Example.COM") == "example.com")
        #expect(SiteCookiePolicy.cleaned("not a host") == nil)
        #expect(SiteCookiePolicy.set(.blockThirdParty, forSite: "www.example.com", in: work))
        #expect(SiteCookiePolicy.all(in: work) == ["example.com": .blockThirdParty])
        #expect(SiteCookiePolicy.choice(for: URL(string: "https://sub.example.com/a"), in: work) == .blockThirdParty)
        #expect(SiteCookiePolicy.set(.allowSignIn, forSite: "app.example.com", in: work))
        #expect(SiteCookiePolicy.inherited(forSite: "sub.app.example.com", in: work) == .allowSignIn)
        #expect(SiteCookiePolicy.inherited(forSite: "other.example.com", in: work) == .blockThirdParty)
        #expect(SiteCookiePolicy.strictSites(in: work) == ["example.com"])
        #expect(SiteCookiePolicy.allowSites(in: work) == ["app.example.com"])
        #expect(SiteCookiePolicy.all(in: Profile.defaultID).isEmpty)
        #expect(SiteCookiePolicy.choice(forSite: "example.com") == nil)
        #expect(SiteCookiePolicy.clear(forSite: "www.example.com", in: work))
        #expect(SiteCookiePolicy.choice(forSite: "example.com", in: work) == nil)
        #expect(SiteCookiePolicy.inherited(forSite: "sub.example.com", in: work) == nil)
        #expect(SiteCookiePolicy.inherited(forSite: "x.app.example.com", in: work) == .allowSignIn)
        let backup = ZigzagBackup.settingOwner(ProfileKey.crossSiteCookieSites.name(in: work))
        #expect(backup.carried && backup.profile == work)
        #expect(!SyncPreferences.owner(ProfileKey.crossSiteCookieSites.name(in: work)).carried)
        SiteCookiePolicy.forgetAll(in: work)
        #expect(SiteCookiePolicy.sites(in: work).isEmpty)
        #expect(!SiteCookiePolicy.set(.allowSignIn, forSite: "", in: work))
    }

    @Test func strictRulesCarryAllowExceptionsAndScriptReadsPolicies() throws {
        let choices: [String: SiteCookiePolicy.Choice] = [
            "example.com": .blockThirdParty,
            "app.example.com": .allowSignIn,
            "teams.microsoft.com": .blockThirdParty,
        ]
        let json = try #require(SiteCookiePolicy.rulesJSON(for: choices))
        let rules = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]])
        #expect(rules.count == 2)
        let examplePattern = try #require(PageImages.topURL(for: "example.com"))
        let appPattern = try #require(PageImages.topURL(for: "app.example.com"))
        let teamsPattern = try #require(PageImages.topURL(for: "teams.microsoft.com"))
        let example = try #require(rules.first { ($0["trigger"] as? [String: Any])?["if-top-url"] as? [String] == [examplePattern] })
        let exampleTrigger = try #require(example["trigger"] as? [String: Any])
        #expect(exampleTrigger["unless-top-url"] as? [String] == [appPattern])
        #expect(exampleTrigger["load-type"] as? [String] == ["third-party"])
        #expect(exampleTrigger["url-filter"] as? String == ".*")
        #expect((example["action"] as? [String: Any])?["type"] as? String == "block-cookies")
        let teams = try #require(rules.first { ($0["trigger"] as? [String: Any])?["if-top-url"] as? [String] == [teamsPattern] })
        #expect((teams["trigger"] as? [String: Any])?["unless-top-url"] == nil)
        #expect(SiteCookiePolicy.rulesJSON(for: ["example.com": .allowSignIn]) == nil)

        let script = try #require(SiteCookiePolicy.scriptSource(for: choices))
        #expect(script.hasPrefix(SiteCookiePolicy.scriptMarker))
        #expect(script.contains(#""choice":"block""#))
        #expect(script.contains(#""scope":"example.com""#))
        #expect(script.contains(#""site":"app.example.com""#))
        #expect(SiteCookiePolicy.scriptSource(for: ["example.com": .allowSignIn]) == nil)
    }

    @Test func exceptionsLogInteractionAndRemovalRelogsWhatRemains() async throws {
        let suite = "CrossSiteCookiesTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let saved = SiteCookiePolicy.defaults
        let oldLog = SiteCookiePolicy.logInteraction, oldClear = SiteCookiePolicy.clearStatistics
        let oldOpen = SiteCookiePolicy.openTopSites, oldStoreIfMade = SiteCookiePolicy.storeIfMade
        let oldRevoke = SiteCookiePolicy.storeForRevoke
        let store = WKWebsiteDataStore.nonPersistent()
        var logged: [String] = [], cleared = 0
        SiteCookiePolicy.defaults = defaults
        SiteCookiePolicy.storeIfMade = { _ in store }
        SiteCookiePolicy.storeForRevoke = { _ in store }
        SiteCookiePolicy.logInteraction = { url, _, done in logged.append(url.host ?? url.absoluteString); done() }
        SiteCookiePolicy.clearStatistics = { _ in cleared += 1 }
        SiteCookiePolicy.openTopSites = { _ in [URL(string: "https://open.example/")!] }
        defer {
            SiteCookiePolicy.defaults = saved
            SiteCookiePolicy.storeIfMade = oldStoreIfMade
            SiteCookiePolicy.storeForRevoke = oldRevoke
            SiteCookiePolicy.logInteraction = oldLog
            SiteCookiePolicy.clearStatistics = oldClear
            SiteCookiePolicy.openTopSites = oldOpen
            defaults.removeScratchSuite(suite)
        }

        let profile = UUID()
        SiteCookiePolicy.set(.allowSignIn, forSite: "login.example.com", in: profile)
        await SiteCookiePolicy.waitUntilApplied(profile: profile)
        #expect(logged == ["login.example.com"])
        SiteCookiePolicy.set(.allowSignIn, forSite: "auth.other.com", in: profile)
        await SiteCookiePolicy.waitUntilApplied(profile: profile)
        #expect(logged == ["login.example.com", "auth.other.com"])
        logged.removeAll()
        SiteCookiePolicy.set(.blockThirdParty, forSite: "login.example.com", in: profile)
        await SiteCookiePolicy.waitUntilApplied(profile: profile)
        #expect(cleared == 1)
        #expect(logged == ["auth.other.com", "open.example"])
        logged.removeAll()
        SiteCookiePolicy.forgetAll(in: profile)
        await SiteCookiePolicy.waitUntilApplied(profile: profile)
        #expect(cleared == 2)
        #expect(logged == ["open.example"])
    }

    /// The whole path: default blocks a third-party frame; Allow embedded sign-in lets its HTTP and script cookies
    /// through; Block all stops both (the content rule stops HTTP and the script takes document.cookie away); Allow
    /// again removes the rule; forgetting the exception clears the interaction and default blocks again.
    @Test func perSiteChoicesBlockAndAllowRealFrameCookies() async throws {
        let port = TestPort()
        let server = try LocalPageServer { _, path in
            let p = port.value
            switch path {
            case "/top":
                return .init(headers: ["Content-Type": "text/html", "Set-Cookie": "top=1; Path=/"], body: Data("""
                <!doctype html><script>document.cookie='topjs=1'</script>
                <iframe src="http://127.0.0.1:\(p)/frame"></iframe>
                <iframe src="http://localhost:\(p)/same"></iframe>
                """.utf8))
            case "/frame":
                return .init(headers: ["Content-Type": "text/html", "Set-Cookie": "frame=1; Path=/"], body: Data("""
                <script>document.cookie='js=1'</script>frame
                <iframe src="http://127.0.0.1:\(p)/nested"></iframe>
                """.utf8))
            case "/nested":
                return .init(headers: ["Content-Type": "text/html", "Set-Cookie": "nested=1; Path=/"], body: Data("<script>document.cookie='nestedjs=1'</script>nested".utf8))
            case "/same":
                return .init(headers: ["Content-Type": "text/html", "Set-Cookie": "same=1; Path=/"], body: Data("<script>document.cookie='samejs=1'</script>same".utf8))
            default: return .html("")
            }
        }
        let base = try await server.start()
        defer { server.stop() }
        let number = try #require(base.port)
        port.value = UInt16(number)
        let top = try #require(URL(string: "http://localhost:\(number)/top"))

        let storeID = UUID()
        let store = WKWebsiteDataStore(forIdentifier: storeID)
        defer { Task { try? await WKWebsiteDataStore.remove(forIdentifier: storeID) } }
        WebKitSetup.scopeCrossSiteCookies(in: store)
        try? await Task.sleep(for: .milliseconds(300))

        let suite = "CrossSiteCookiesTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("CrossSiteCookiesTests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let rulesStore = try #require(WKContentRuleListStore(url: folder))
        let savedDefaults = SiteCookiePolicy.defaults, savedRuleStore = SiteCookiePolicy.ruleStore
        let savedLog = SiteCookiePolicy.logInteraction, savedClear = SiteCookiePolicy.clearStatistics
        let savedOpen = SiteCookiePolicy.openTopSites, savedStoreIfMade = SiteCookiePolicy.storeIfMade
        let savedRevoke = SiteCookiePolicy.storeForRevoke
        SiteCookiePolicy.defaults = defaults
        SiteCookiePolicy.ruleStore = rulesStore
        SiteCookiePolicy.logInteraction = { url, store, done in WebKitPrivateAPI.logUserInteraction(for: url, in: store, completion: done) }
        SiteCookiePolicy.clearStatistics = { store in await WebKitPrivateAPI.clearResourceLoadStatistics(in: store) }
        SiteCookiePolicy.openTopSites = { _ in [] }
        SiteCookiePolicy.storeIfMade = { _ in store }
        SiteCookiePolicy.storeForRevoke = { _ in store }
        defer {
            SiteCookiePolicy.defaults = savedDefaults
            SiteCookiePolicy.ruleStore = savedRuleStore
            SiteCookiePolicy.logInteraction = savedLog
            SiteCookiePolicy.clearStatistics = savedClear
            SiteCookiePolicy.openTopSites = savedOpen
            SiteCookiePolicy.storeIfMade = savedStoreIfMade
            SiteCookiePolicy.storeForRevoke = savedRevoke
            defaults.removeScratchSuite(suite)
        }

        let profile = UUID()
        let thirdPartyOnly = ["frame", "js", "nested", "nestedjs"]
        let localOnly = ["same", "samejs", "top", "topjs"]
        func clearCookies() async {
            for cookie in await store.httpCookieStore.allCookies() {
                await store.httpCookieStore.deleteCookie(cookie)
            }
        }
        func loadCookieNames() async -> [String] {
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = store
            SiteCookiePolicy.attach(to: configuration, profile: profile)
            let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300), configuration: configuration)
            let load = PageLoad()
            await load.load(top, in: webView)
            try? await Task.sleep(for: .milliseconds(700))
            return await store.httpCookieStore.allCookies().map(\.name).sorted()
        }

        // Tracking prevention as Zigzag sets it: third-party frame cookies stay blocked until the site is used.
        #expect(await loadCookieNames() == localOnly)
        await clearCookies()

        // Allow embedded sign-in: WebKit hears the site was used and lets its frames set cookies.
        SiteCookiePolicy.set(.allowSignIn, forSite: "localhost", in: profile)
        await SiteCookiePolicy.waitUntilApplied(profile: profile)
        let allowed = await loadCookieNames()
        #expect(Set(allowed) == Set(localOnly + thirdPartyOnly), "\(allowed)")
        await clearCookies()

        // Block all: the content rule stops HTTP cookies and the page script stops document.cookie.
        SiteCookiePolicy.set(.blockThirdParty, forSite: "localhost", in: profile)
        await SiteCookiePolicy.waitUntilApplied(profile: profile)
        // Even after the user has used the site, which lets WebKit's tracking prevention allow third-party
        // cookies, Block all's rule and script keep both HTTP and script cookies out.
        WebKitPrivateAPI.logUserInteraction(for: URL(string: "https://localhost")!, in: store)
        try? await Task.sleep(for: .milliseconds(400))
        let blocked = await loadCookieNames()
        #expect(blocked == localOnly, "\(blocked)")
        #expect(!blocked.contains("frame") && !blocked.contains("js"))
        await clearCookies()

        // Allow again: the rule and script leave, and the site's interaction is logged again.
        SiteCookiePolicy.set(.allowSignIn, forSite: "localhost", in: profile)
        await SiteCookiePolicy.waitUntilApplied(profile: profile)
        let allowedAgain = await loadCookieNames()
        #expect(Set(allowedAgain) == Set(localOnly + thirdPartyOnly), "\(allowedAgain)")
        await clearCookies()

        // Forget the exception: interaction is cleared and default tracking prevention blocks again.
        SiteCookiePolicy.forgetAll(in: profile)
        await SiteCookiePolicy.waitUntilApplied(profile: profile)
        try? await Task.sleep(for: .milliseconds(300))
        let defaultAgain = await loadCookieNames()
        #expect(defaultAgain == localOnly, "\(defaultAgain)")
    }

    @Test func blockedFrameCookieGuardReadsAsNative() async throws {
        try await withScratchPolicy { profile in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("CrossSiteCookiesTests-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            SiteCookiePolicy.ruleStore = try #require(WKContentRuleListStore(url: folder))
            let storeID = UUID()
            let store = WKWebsiteDataStore(forIdentifier: storeID)
            defer { Task { try? await WKWebsiteDataStore.remove(forIdentifier: storeID) } }
            WebKitSetup.scopeCrossSiteCookies(in: store)
            try? await Task.sleep(for: .milliseconds(200))
            let port = TestPort()
            let server = try LocalPageServer { _, path in
                let p = port.value
                switch path {
                case "/top":
                    return .init(headers: ["Content-Type": "text/html"], body: Data("""
                    <!doctype html><script>addEventListener('message', e => { if (e.data.startsWith('{')) window.guard = e.data })</script>
                    <iframe src="http://127.0.0.1:\(p)/frame"></iframe>
                    """.utf8))
                case "/frame":
                    return LocalPageServer.Reply.html("""
                    <!doctype html><script>
                    (() => {
                      const proto = Object.getOwnPropertyDescriptor(Document.prototype, 'cookie')?.get ? Document.prototype
                        : (Object.getOwnPropertyDescriptor(HTMLDocument.prototype, 'cookie')?.get ? HTMLDocument.prototype : document);
                      const d = Object.getOwnPropertyDescriptor(proto, 'cookie') || {};
                      const getter = d.get, setter = d.set;
                      const text = (f) => f ? Function.prototype.toString.call(f) : '';
                      const nl = String.fromCharCode(10);
                      const nativeCookie = 'function cookie() {' + nl + '    [native code]' + nl + '}';
                      const nativeToString = 'function toString() {' + nl + '    [native code]' + nl + '}';
                      const info = {
                        has: !!getter && !!setter,
                        native: getter ? getter.name === 'get cookie' && getter.length === 0 && text(getter) === nativeCookie && String(getter) === text(getter) : false,
                        name: getter ? getter.name : '',
                        length: getter ? getter.length : -1,
                        setterNative: setter ? setter.name === 'set cookie' && setter.length === 1 && text(setter) === nativeCookie && String(setter) === text(setter) : false,
                        setterName: setter ? setter.name : '',
                        setterLength: setter ? setter.length : -1,
                        toStringNative: Function.prototype.toString.name === 'toString' && text(Function.prototype.toString) === nativeToString
                      };
                      parent.postMessage(JSON.stringify(info), '*');
                    })();
                    </script>
                    """)
                default:
                    return .html("")
                }
            }
            let base = try await server.start()
            defer { server.stop() }
            let number = UInt16(try #require(base.port))
            port.value = number
            #expect(SiteCookiePolicy.set(.blockThirdParty, forSite: "localhost", in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            let webView = configuredWebView(store: store, profile: profile)
            let load = PageLoad()
            await load.load(try #require(URL(string: "http://localhost:\(number)/top")), in: webView)
            var json: String?
            let end = Date().addingTimeInterval(5)
            while Date() < end {
                if let value = (try? await webView.evaluateJavaScript("window.guard || ''")) as? String, !value.isEmpty {
                    json = value
                    break
                }
                try? await Task.sleep(for: .milliseconds(50))
            }
            let data = try #require(json?.data(using: .utf8))
            let info = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
            #expect(info["has"] as? Bool == true)
            #expect(info["name"] as? String == "get cookie")
            #expect((info["length"] as? NSNumber)?.intValue == 0)
            #expect(info["setterName"] as? String == "set cookie")
            #expect((info["setterLength"] as? NSNumber)?.intValue == 1)
            #expect(info["native"] as? Bool == true, "\(info)")
            #expect(info["setterNative"] as? Bool == true, "\(info)")
            #expect(info["toStringNative"] as? Bool == true)
        }
    }

    @Test func moreSpecificAllowBeneathStrictParentWorks() async throws {
        try await withScratchPolicy { profile in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("CrossSiteCookiesTests-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            SiteCookiePolicy.ruleStore = try #require(WKContentRuleListStore(url: folder))
            let storeID = UUID()
            let store = WKWebsiteDataStore(forIdentifier: storeID)
            defer { Task { try? await WKWebsiteDataStore.remove(forIdentifier: storeID) } }
            SiteCookiePolicy.storeIfMade = { _ in store }
            SiteCookiePolicy.storeForRevoke = { _ in store }
            SiteCookiePolicy.logInteraction = { url, store, done in
                WebKitPrivateAPI.logUserInteraction(for: url, in: store, completion: done)
            }
            SiteCookiePolicy.openTopSites = { _ in [] }
            WebKitSetup.scopeCrossSiteCookies(in: store)
            try? await Task.sleep(for: .milliseconds(300))
            let (server, number) = try await startRuntimePages()
            defer { server.stop() }
            #expect(SiteCookiePolicy.set(.blockThirdParty, forSite: "localhost", in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            #expect(SiteCookiePolicy.set(.allowSignIn, forSite: "sub.localhost", in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            let localOnly: Set<String> = ["same", "samejs", "top", "topjs"]
            let all: Set<String> = ["frame", "js", "nested", "nestedjs", "same", "samejs", "top", "topjs"]
            @MainActor func loadNames(host: String, frames: Int, expected: Set<String>) async throws -> [String] {
                let webView = configuredWebView(store: store, profile: profile)
                let load = PageLoad()
                await load.load(try #require(URL(string: "http://\(host):\(number)/top")), in: webView)
                #expect(await waitForFrames(frames, in: webView))
                _ = await waitForCookieNames(in: store, until: { $0.isSuperset(of: expected) })
                try? await Task.sleep(for: .milliseconds(200))
                return await cookieNames(in: store)
            }
            let blocked = try await loadNames(host: "localhost", frames: 3, expected: localOnly)
            #expect(Set(blocked) == localOnly, "\(blocked)")
            await clearCookies(in: store)
            let allowed = try await loadNames(host: "sub.localhost", frames: 3, expected: all)
            #expect(Set(allowed) == all, "\(allowed)")
        }
    }

    @Test func defaultAfterInteractionAllowsNonTrackerFrames() async throws {
        try await withScratchPolicy { profile in
            let storeID = UUID()
            let store = WKWebsiteDataStore(forIdentifier: storeID)
            defer { Task { try? await WKWebsiteDataStore.remove(forIdentifier: storeID) } }
            WebKitSetup.scopeCrossSiteCookies(in: store)
            try? await Task.sleep(for: .milliseconds(300))
            let (server, number) = try await startRuntimePages()
            defer { server.stop() }
            let localOnly: Set<String> = ["same", "samejs", "top", "topjs"]
            let all: Set<String> = ["frame", "js", "nested", "nestedjs", "same", "samejs", "top", "topjs"]
            @MainActor func loadNames(expected: Set<String>) async -> [String] {
                let webView = configuredWebView(store: store, profile: profile)
                let load = PageLoad()
                await load.load(URL(string: "http://localhost:\(number)/top")!, in: webView)
                #expect(await waitForFrames(3, in: webView))
                _ = await waitForCookieNames(in: store, until: { $0.isSuperset(of: expected) }, timeout: 4)
                try? await Task.sleep(for: .milliseconds(200))
                return await cookieNames(in: store)
            }
            let blocked = await loadNames(expected: localOnly)
            #expect(Set(blocked) == localOnly, "\(blocked)")
            await clearCookies(in: store)
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                WebKitPrivateAPI.logUserInteraction(for: URL(string: "https://localhost")!, in: store) { done.resume() }
            }
            try? await Task.sleep(for: .milliseconds(300))
            let allowed = await loadNames(expected: all)
            #expect(Set(allowed) == all, "\(allowed)")
        }
    }

    @Test func allowSignInLetsNestedFramesAndLeavesOtherSitesAlone() async throws {
        try await withScratchPolicy { profile in
            let storeID = UUID()
            let store = WKWebsiteDataStore(forIdentifier: storeID)
            defer { Task { try? await WKWebsiteDataStore.remove(forIdentifier: storeID) } }
            SiteCookiePolicy.storeIfMade = { _ in store }
            SiteCookiePolicy.storeForRevoke = { _ in store }
            SiteCookiePolicy.logInteraction = { url, store, done in
                WebKitPrivateAPI.logUserInteraction(for: url, in: store, completion: done)
            }
            SiteCookiePolicy.openTopSites = { _ in [] }
            WebKitSetup.scopeCrossSiteCookies(in: store)
            try? await Task.sleep(for: .milliseconds(300))
            let (server, number) = try await startRuntimePages()
            defer { server.stop() }
            #expect(SiteCookiePolicy.set(.allowSignIn, forSite: "localhost", in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            let all: Set<String> = ["frame", "js", "nested", "nestedjs", "same", "samejs", "top", "topjs"]
            let reverseTop: Set<String> = ["retop", "retopjs"]
            @MainActor func loadNames(host: String, path: String, frames: Int, expected: Set<String>) async -> [String] {
                let webView = configuredWebView(store: store, profile: profile)
                let load = PageLoad()
                await load.load(URL(string: "http://\(host):\(number)/\(path)")!, in: webView)
                #expect(await waitForFrames(frames, in: webView))
                _ = await waitForCookieNames(in: store, until: { $0.isSuperset(of: expected) }, timeout: 4)
                try? await Task.sleep(for: .milliseconds(200))
                return await cookieNames(in: store)
            }
            let allowed = await loadNames(host: "localhost", path: "top", frames: 3, expected: all)
            #expect(Set(allowed) == all, "\(allowed)")
            await clearCookies(in: store)
            let other = await loadNames(host: "127.0.0.1", path: "reverse", frames: 1, expected: reverseTop)
            #expect(Set(other) == reverseTop, "\(other)")
        }
    }

    @Test func privatePagesDetachRulesAndScript() async throws {
        try await withScratchPolicy { _ in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("CrossSiteCookiesTests-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            SiteCookiePolicy.ruleStore = try #require(WKContentRuleListStore(url: folder))
            let profile = Profile.defaultID
            defer { SiteCookiePolicy.forgetAll(in: profile) }
            #expect(SiteCookiePolicy.set(.blockThirdParty, forSite: "example.com", in: profile))
            await SiteCookiePolicy.waitUntilApplied(profile: profile)
            let configuration = WKWebViewConfiguration()
            configuration.websiteDataStore = .nonPersistent()
            SiteCookiePolicy.attach(to: configuration, profile: profile)
            let controller = configuration.userContentController
            let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 200), configuration: configuration)
            SiteCookiePolicy.apply(to: webView, profile: profile)
            @MainActor func hasScript(_ controller: WKUserContentController) -> Bool {
                controller.userScripts.contains { $0.source.hasPrefix(SiteCookiePolicy.scriptMarker) }
            }
            #expect(hasScript(controller) && SiteCookiePolicy.debugRuleInstalled(on: controller))
            SiteCookiePolicy.detach(from: controller)
            #expect(!hasScript(controller) && !SiteCookiePolicy.debugRuleInstalled(on: controller))

            let tab = Tab(url: URL(string: "https://example.com/")!, title: "Example", spaceID: UUID())
            defer { tab.close() }
            _ = tab.ensureWebView()
            let everydayController = try #require(tab.webView?.configuration.userContentController)
            #expect(hasScript(everydayController) && SiteCookiePolicy.debugRuleInstalled(on: everydayController))

            let privateTab = Tab(url: URL(string: "https://example.com/")!, title: "Private", spaceID: UUID())
            privateTab.privateStore = .nonPersistent()
            defer { privateTab.close() }
            _ = privateTab.ensureWebView()
            let privateController = try #require(privateTab.webView?.configuration.userContentController)
            #expect(!hasScript(privateController) && !SiteCookiePolicy.debugRuleInstalled(on: privateController))
        }
    }
}
