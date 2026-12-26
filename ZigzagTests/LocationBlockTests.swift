import Foundation
import Testing
import JavaScriptCore
import WebKit
@testable import Zigzag

/// A site's location, taken away from a page that is open now (#545). WebKit asks Zigzag whether to grant it when the
/// page asks; a page already watching keeps receiving positions until something stops it. A Block does: a request from
/// that page then fails at once with the web platform's permission error, and a reload asks again, where the kept Block
/// refuses it without a question.
@MainActor
@Suite(.serialized)
struct LocationBlockTests {
    private let site = "https://maps.example.com"

    @Test func theGuardStopsAPagesWatch() async throws {
        // A real tab's own web view, so the page goes through the same setup the app gives it.
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        let webView = tab.ensureWebView()
        let token = UUID().uuidString
        webView.loadHTMLString("<p id='\(token)'>hi</p>", baseURL: URL(string: site + "/"))
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            if (try? await webView.evaluateJavaScript("!!document.getElementById('\(token)')")) as? Bool == true { break }
        }

        // A Block, as LivePermissions delivers it to an open page.
        PageLocation.shared.block(in: webView)

        // A request from that page now fails at once, with the permission error the web platform uses, rather than
        // waiting on a prompt or a watch that will never answer.
        _ = try? await webView.evaluateJavaScript("""
        window.zigzagAsked = 'none';
        navigator.geolocation.getCurrentPosition(
          function () { window.zigzagAsked = 'position'; },
          function (e) { window.zigzagAsked = 'error:' + e.code; });
        """)
        var answer = "none"
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(50))
            answer = (try? await webView.evaluateJavaScript("window.zigzagAsked")) as? String ?? "none"
            if answer != "none" { break }
        }
        #expect(answer == "error:1", "got \(answer)")
    }

    /// The other direction: a site switched to Allow gets its location back on the page that is open, without a
    /// reload. This is what the guard must undo — a page that was refused on an earlier answer would otherwise stay
    /// refused until it reloaded, which is the complaint this change answers.
    @Test func theGuardComesOffAgainForAnAllowedSite() async throws {
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        let webView = tab.ensureWebView()
        let token = UUID().uuidString
        webView.loadHTMLString("<p id='\(token)'>hi</p>", baseURL: URL(string: site + "/"))
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            if (try? await webView.evaluateJavaScript("!!document.getElementById('\(token)')")) as? Bool == true { break }
        }

        PageLocation.shared.block(in: webView)
        // The guard is on the prototype, not a copy on the page's object it could delete.
        let own = (try? await webView.evaluateJavaScript(
            "Object.prototype.hasOwnProperty.call(navigator.geolocation, 'getCurrentPosition')")) as? Bool
        #expect(own == false)

        PageLocation.shared.restore(in: webView, allowed: true, site: site, profile: Profile.defaultID)

        // And it works: a watch started after the Allow is a real watch, not the guard's immediate refusal. The
        // position itself may never arrive without Core Location, so this asserts only that no permission error did.
        _ = try? await webView.evaluateJavaScript("""
        window.zigzagWatch = 'none';
        navigator.geolocation.watchPosition(
          function () { window.zigzagWatch = 'position'; },
          function (e) { window.zigzagWatch = 'error:' + e.code; });
        """)
        var answer = "none"
        for _ in 0..<20 {
            try await Task.sleep(for: .milliseconds(50))
            answer = (try? await webView.evaluateJavaScript("window.zigzagWatch")) as? String ?? "none"
            if answer != "none" { break }
        }
        #expect(answer != "error:1", "a watch after an Allow must not be refused as blocked")
    }

    /// The page's guard over a stand-in for WebKit's Geolocation, whose watch ids are random and can't be guessed:
    /// `reached` counts the requests that got to it, `send` is a command from Zigzag.
    private func standIn() throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript("""
        var window = this, cleared = [], errors = [], reached = 0;
        function setTimeout(f) { f(); }
        var listeners = {};
        function addEventListener(type, f) { listeners[type] = f; }
        function send(command) { listeners[key + command]({ stopImmediatePropagation() {} }); }
        function Geolocation() {}
        Geolocation.prototype.getCurrentPosition = function () { reached++; };
        Geolocation.prototype.watchPosition = function () { return 7041; };
        Geolocation.prototype.clearWatch = function (id) { cleared.push(id); };
        """)
        context.setObject(PageGuard.key, forKeyedSubscript: "key" as NSString)
        context.evaluateScript(PageLocation.watchTracker)
        context.evaluateScript("var geolocation = new Geolocation();")
        return context
    }

    /// Block, then Ask: a page that hasn't used your location asks again without a reload.
    @Test func askAfterABlockLetsThePageAskAgain() throws {
        let context = try standIn()
        context.evaluateScript("""
        const locate = () => geolocation.getCurrentPosition(function () {}, function (e) { errors.push(e.code); });
        send('blockLocation');
        locate();
        """)
        #expect(context.evaluateScript("reached + ':' + errors.join()")?.toString() == "0:1")
        context.evaluateScript("send('askLocation'); locate();")
        #expect(context.evaluateScript("reached + ':' + errors.join()")?.toString() == "1:1")
    }

    /// Block, then Ask, on a page that asked before: it stays refused until it loads again or the site is allowed, so an
    /// earlier Allow never comes back without a question.
    @Test func askAfterABlockNeverBringsBackAnEarlierAllow() throws {
        for request in ["getCurrentPosition", "watchPosition"] {
            let context = try standIn()
            context.evaluateScript("""
            geolocation.\(request)(function () {}, function () {});
            reached = 0;
            send('blockLocation'); send('askLocation');
            geolocation.getCurrentPosition(function () {}, function (e) { errors.push(e.code); });
            """)
            #expect(context.evaluateScript("reached + ':' + errors[errors.length - 1]")?.toString() == "0:1", "\(request)")
            context.evaluateScript("send('allowLocation'); geolocation.getCurrentPosition(function () {}, function () {});")
            #expect(context.evaluateScript("reached")?.toInt32() == 1, "\(request)")
        }
    }

    /// The site's Allow or Ask lifts the refusal in every frame, except one from another site with a No kept for it.
    @Test func aFrameFromElsewhereGoesByItsOwnAnswer() throws {
        let suite = "zigzag-location-block-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let was = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = was
            defaults.removePersistentDomain(forName: suite)
        }
        let profile = Profile.defaultID, frame = "https://tiles.example.net"
        let key = try #require(SitePermissions.answerKey(frame: frame, page: site))
        #expect(PageLocation.restoring(allowed: true, frame: site, site: site, profile: profile) == .allowLocation)
        #expect(PageLocation.restoring(allowed: nil, frame: site, site: site, profile: profile) == .askLocation)
        for elsewhere in [frame, nil] {
            #expect(PageLocation.restoring(allowed: true, frame: elsewhere, site: site, profile: profile) == .allowLocation)
            #expect(PageLocation.restoring(allowed: nil, frame: elsewhere, site: site, profile: profile) == .askLocation)
        }
        SitePermissions.remember("deny", subject: PermissionSubject.location, origin: key, profile: profile)
        #expect(PageLocation.restoring(allowed: true, frame: frame, site: site, profile: profile) == nil)
        SitePermissions.remember("allow", subject: PermissionSubject.location, origin: key, profile: profile)
        #expect(PageLocation.restoring(allowed: true, frame: frame, site: site, profile: profile) == .allowLocation)
    }

    /// A watch already running when the Block comes ends with the permission error, rather than going on getting
    /// positions.
    @Test func aBlockEndsAWatchThatIsRunning() throws {
        let context = try standIn()
        context.evaluateScript("""
        var id = geolocation.watchPosition(function () {}, function (e) { errors.push(e.code); });
        send('blockLocation');
        """)
        #expect(context.evaluateScript("id")?.toInt32() == 7041)
        #expect(context.evaluateScript("cleared.join()")?.toString() == "7041")
        #expect(context.evaluateScript("errors.join()")?.toString() == "1")
        // A watch the page cleared itself is not ended again.
        context.evaluateScript("""
        cleared = []; errors = [];
        send('allowLocation');
        geolocation.clearWatch(geolocation.watchPosition(function () {}, function (e) { errors.push(e.code); }));
        cleared = [];
        send('blockLocation');
        """)
        #expect(context.evaluateScript("cleared.length")?.toInt32() == 0)
        #expect(context.evaluateScript("errors.length")?.toInt32() == 0)
    }

    @Test func aOneDayGrantExpiryEndsALocationWatch() async throws {
        try await withIsolatedSitePermissions {
            let suite = "zigzag-location-block-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let was = SitePermissions.defaults
            SitePermissions.defaults = defaults
            defer {
                SitePermissions.defaults = was
                defaults.removeScratchSuite(suite)
            }
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
            let webView = tab.ensureWebView()
            let token = UUID().uuidString
            webView.loadHTMLString("<p id='\(token)'>hi</p>", baseURL: URL(string: site + "/"))
            for _ in 0..<100 {
                try await Task.sleep(for: .milliseconds(50))
                if (try? await webView.evaluateJavaScript("!!document.getElementById('\(token)')")) as? Bool == true { break }
            }
            #expect(SitePermissions.rememberTemporary("allow", subject: "location", origin: site, profile: Profile.defaultID))
            #expect(LivePermissions.isAllowedNow(.location, origin: site, profile: Profile.defaultID) == true)
            // The page asks while the one-day grant is active, so its guard remembers it asked.
            _ = try? await webView.evaluateJavaScript("navigator.geolocation.getCurrentPosition(function () {}, function () {}); 1")
            let page = try #require(LivePermissions.Page(tab: tab))
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            SitePermissions.expireTemporaryGrants()
            LivePermissions.temporaryEnded(.location, origin: site, profile: Profile.defaultID, pages: [page])
            _ = try? await webView.evaluateJavaScript("""
            window.zigzagExpiry = 'none';
            navigator.geolocation.getCurrentPosition(
              function () { window.zigzagExpiry = 'position'; },
              function (e) { window.zigzagExpiry = 'error:' + e.code; });
            """)
            var answer = "none"
            for _ in 0..<40 {
                try await Task.sleep(for: .milliseconds(50))
                answer = (try? await webView.evaluateJavaScript("window.zigzagExpiry")) as? String ?? "none"
                if answer != "none" { break }
            }
            #expect(answer == "error:1", "got \(answer)")
            #expect(PageLocation.restoring(allowed: LivePermissions.isAllowedNow(.location, origin: site, profile: Profile.defaultID),
                                           frame: site, site: site, profile: Profile.defaultID) == .askLocation)
        }
    }
}
