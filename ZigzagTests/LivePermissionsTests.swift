import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// A kept permission changing must reach the page that is open now: a Block cuts the right at once, and the stored
/// answer is what a reload reads. Which permissions can be cut live is decided in one place.
@MainActor
@Suite(.serialized)
struct LivePermissionsTests {
    private let site = "https://meet.example.com"

    private func isolatedScratch(_ body: () async throws -> Void) async throws {
        try await withIsolatedSitePermissions {
            let suite = "zigzag-live-permissions-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let was = SitePermissions.defaults
            SitePermissions.defaults = defaults
            defer {
                SitePermissions.defaults = was
                defaults.removeScratchSuite(suite)
            }
            try await body()
        }
    }

    @Test func whatCanBeCutLive() {
        // A right the page holds for as long as it is open: cutting it is immediate.
        #expect(LivePermissions.cutsLive(.camera))
        #expect(LivePermissions.cutsLive(.microphone))
        #expect(LivePermissions.cutsLive(.location))
        #expect(LivePermissions.cutsLive(.webRTC))
        // Kept for the site and used at the moment of use: there is nothing held to take away, and saying otherwise
        // in the panel would be a lie. Notifications are live through the system, below.
        #expect(!LivePermissions.cutsLive(.popups))
        #expect(!LivePermissions.cutsLive(.apps))
        #expect(!LivePermissions.cutsLive(.downloads))
        #expect(!LivePermissions.cutsLive(.screen))
    }

    @Test func aBlockReachesThePagesOfThatSiteOnly() async throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let here = manager.newTab(url: URL(string: site), spaceID: space)
        let elsewhere = manager.newTab(url: URL(string: "https://other.example.com"), spaceID: space)
        here.ensureWebView()
        elsewhere.ensureWebView()

        let cut = LivePermissions.pages(of: site, in: [here, elsewhere].compactMap(LivePermissions.Page.init(tab:))).compactMap(\.tab)
        #expect(cut.map(\.id) == [here.id])
        #expect(!cut.contains { $0 === elsewhere })
    }

    @Test func changingAKeptAnswerSaysWhatChanged() async throws {
        let suite = "zigzag-live-permissions-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let was = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = was
            defaults.removePersistentDomain(forName: suite)
        }

        var heard: [(SitePermission, String)] = []
        let token = SitePermissions.choiceChanged.observe { heard.append(($0, $1)) }
        defer { token.cancel() }

        SitePermissions.setChoice(.block, for: .camera, origin: site, profile: Profile.defaultID)
        SitePermissions.setChoice(.allow, for: .location, origin: site, profile: Profile.defaultID)
        SitePermissions.forget(origin: site, profile: Profile.defaultID)
        SitePermissions.reset(origin: site, profile: Profile.defaultID)

        #expect(heard.count >= 4)
        #expect(heard.contains { $0.0 == .camera && $0.1 == site })
        #expect(heard.contains { $0.0 == .location && $0.1 == site })
    }

    /// Forget and Reset All… in Settings reach the open pages, as a change to Ask does.
    @Test func forgettingInSettingsReachesTheOpenPages() async throws {
        let suite = "zigzag-live-permissions-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let was = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = was
            defaults.removePersistentDomain(forName: suite)
        }
        for forget in [{ SitePermissions.forgetEverything(origin: site, profile: Profile.defaultID) },
                       { SitePermissions.forgetAll(profile: Profile.defaultID) }] {
            SitePermissions.setChoice(.block, for: .location, origin: site, profile: Profile.defaultID)
            var heard: [(SitePermission, String)] = []
            let token = SitePermissions.choiceChanged.observe { heard.append(($0, $1)) }
            defer { token.cancel() }
            forget()
            #expect(heard.contains { $0.0 == .location && $0.1 == site })
            #expect(LivePermissions.isAllowedNow(.location, origin: site, profile: Profile.defaultID) == nil)
        }
    }

    @Test func onlyABlockTakesSomethingAway() async throws {
        // Ask and Reset Permissions end nothing the page holds: it's asked on its next request. A Block cuts, an
        // Allow hands back.
        let suite = "zigzag-live-permissions-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let was = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = was
            defaults.removePersistentDomain(forName: suite)
        }
        for permission in [SitePermission.camera, .microphone, .location] {
            SitePermissions.setChoice(.block, for: permission, origin: site, profile: Profile.defaultID)
            #expect(LivePermissions.isAllowedNow(permission, origin: site, profile: Profile.defaultID) == false)
            SitePermissions.setChoice(.allow, for: permission, origin: site, profile: Profile.defaultID)
            #expect(LivePermissions.isAllowedNow(permission, origin: site, profile: Profile.defaultID) == true)
            SitePermissions.setChoice(.ask, for: permission, origin: site, profile: Profile.defaultID)
            #expect(LivePermissions.isAllowedNow(permission, origin: site, profile: Profile.defaultID) == nil)
        }
        SitePermissions.setChoice(.block, for: .camera, origin: site, profile: Profile.defaultID)
        SitePermissions.reset(origin: site, profile: Profile.defaultID)
        #expect(LivePermissions.isAllowedNow(.camera, origin: site, profile: Profile.defaultID) == nil)
    }

    /// An embedded frame's kept Don't Allow is its own: the site's Allow still reaches its pages as an Allow.
    @Test func anEmbeddedFramesNoLeavesTheSitesAllow() async throws {
        let suite = "zigzag-live-permissions-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let was = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = was
            defaults.removePersistentDomain(forName: suite)
        }
        let profile = Profile.defaultID, frame = site + "|embed:https://maps.example.net"
        for (permission, kind) in [(SitePermission.camera, "camera"), (.microphone, "microphone"), (.location, "location")] {
            SitePermissions.rememberAnswer(PermissionAnswer(action: "deny", remember: true), subject: kind, origin: frame,
                                           tab: nil, isPrivate: false, profile: profile)
            #expect(LivePermissions.isAllowedNow(permission, origin: site, profile: profile) == nil)
            SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: true), subject: kind, origin: site,
                                           tab: nil, isPrivate: false, profile: profile)
            #expect(LivePermissions.isAllowedNow(permission, origin: site, profile: profile) == true)
            #expect(SitePermissions.action(kind, origin: frame, profile: profile) == "deny")
            // Block in Site Controls is the site's own, and still cuts.
            SitePermissions.setChoice(.block, for: permission, origin: site, profile: profile)
            #expect(LivePermissions.isAllowedNow(permission, origin: site, profile: profile) == false)
        }
    }

    /// An Allow given for the page only, by it or by a frame on it, doesn't come back once the site was blocked.
    @Test func aBlockEndsTheAnswersGivenOnThePage() throws {
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        tab.ensureWebView()
        let frame = site + "|embed:https://call.example.net"
        for key in [site, frame] {
            tab.permissionAnswers.note(true, key: key, kind: "camera")
            tab.permissionAnswers.note(true, key: key, kind: "microphone")
        }
        LivePermissions.apply(.camera, origin: site, to: try #require(LivePermissions.Page(tab: tab)), allowed: false)
        for key in [site, frame] {
            #expect(tab.permissionAnswers.answer(key: key, kind: "camera") == nil)
            #expect(tab.permissionAnswers.answer(key: key, kind: "microphone") == true)
        }
    }

    @Test func aBlockClosesTheCallsThatAreUp() async throws {
        guard WebRTCProtection.isAvailable, !WebRTCProtection.isOn else { return }
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        let webView = tab.ensureWebView()
        let token = UUID().uuidString
        webView.loadHTMLString("<p id='\(token)'>call</p>", baseURL: URL(string: site + "/"))
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            if (try? await webView.evaluateJavaScript("!!document.getElementById('\(token)')")) as? Bool == true { break }
        }
        // A call library's view of the constructor is unchanged: its statics, instanceof and a subclass all work.
        let before = try await webView.evaluateJavaScript("""
        (() => {
          class Call extends RTCPeerConnection { tag() { return 'call'; } }
          const sub = new Call();
          window.zigzagPeer = new RTCPeerConnection();
          const ok = typeof RTCPeerConnection.generateCertificate === 'function'
            && window.zigzagPeer instanceof RTCPeerConnection && sub.tag() === 'call' && sub instanceof Call;
          sub.close();
          return ok + ':' + window.zigzagPeer.signalingState;
        })()
        """) as? String
        #expect(before == "true:stable")

        WebRTCProtection.block(webView)
        var after = ""
        for _ in 0..<40 {
            try await Task.sleep(for: .milliseconds(50))
            after = (try? await webView.evaluateJavaScript("""
            (() => {
              let another = true;
              try { new RTCPeerConnection(); } catch (e) { another = false; }
              return window.zigzagPeer.signalingState + ':' + another;
            })()
            """)) as? String ?? ""
            if after.hasPrefix("closed") { break }
        }
        #expect(after == "closed:false")
    }

    @Test func aOneDayGrantIsAllowedNowUntilExpiry() async throws {
        try await isolatedScratch {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: site, profile: Profile.defaultID))
            #expect(LivePermissions.isAllowedNow(.camera, origin: site, profile: Profile.defaultID) == true)
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            #expect(LivePermissions.isAllowedNow(.camera, origin: site, profile: Profile.defaultID) == nil)
        }
    }

    @Test func aOneDayGrantExpirySignalsOnlyItsProfileAndOrigin() async throws {
        try await isolatedScratch {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            let otherProfile = UUID()
            var ended: [(SitePermission, String, UUID)] = []
            let token = SitePermissions.temporaryEnded.observe { signal in ended.append((signal.0, signal.1, signal.2)) }
            defer { token.cancel() }
            #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: site, profile: Profile.defaultID, now: start))
            #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: "https://other.example", profile: otherProfile,
                                                       now: start.addingTimeInterval(100)))
            SitePermissions.expireTemporaryGrants(now: start.addingTimeInterval(SitePermissions.temporaryLifetime))
            #expect(ended.count == 1)
            #expect(ended.first?.0 == .camera)
            #expect(ended.first?.1 == site)
            #expect(ended.first?.2 == Profile.defaultID)
            SitePermissions.expireTemporaryGrants(now: start.addingTimeInterval(SitePermissions.temporaryLifetime + 200))
            #expect(ended.count == 2)
            #expect(ended.last?.1 == "https://other.example")
            #expect(ended.last?.2 == otherProfile)
        }
    }

    @Test func aOneDayGrantRevokeCutsActiveUse() async throws {
        try await isolatedScratch {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            var ended: [(SitePermission, String, UUID)] = []
            let token = SitePermissions.temporaryEnded.observe { signal in ended.append((signal.0, signal.1, signal.2)) }
            defer { token.cancel() }
            #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: site, profile: Profile.defaultID))
            #expect(LivePermissions.isAllowedNow(.camera, origin: site, profile: Profile.defaultID) == true)
            SitePermissions.revokeTemporaryGrant(for: .camera, origin: site, profile: Profile.defaultID)
            #expect(ended.count == 1)
            #expect(ended.first?.0 == .camera)
            #expect(ended.first?.1 == site)
            #expect(ended.first?.2 == Profile.defaultID)
            #expect(LivePermissions.isAllowedNow(.camera, origin: site, profile: Profile.defaultID) == nil)
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
            tab.ensureWebView()
            tab.permissionAnswers.note(true, key: site, kind: "camera")
            let pages = [LivePermissions.Page(tab: tab)].compactMap { $0 }
            LivePermissions.temporaryEnded(.camera, origin: site, profile: Profile.defaultID, pages: pages)
            #expect(tab.permissionAnswers.answer(key: site, kind: "camera") == nil)
        }
    }

    @Test func aTemporaryEndedPerKeySignalIsolation() async throws {
        try await isolatedScratch {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            let host = site, embed = site + "|embed:https://call.example"
            let tab = Tab(url: URL(string: host + "/"), spaceID: UUID())
            tab.ensureWebView()
            let page = try #require(LivePermissions.Page(tab: tab))
            tab.permissionAnswers.note(true, key: host, kind: "camera")
            tab.permissionAnswers.note(true, key: embed, kind: "camera")
            tab.permissionAnswers.note(true, key: embed, kind: "location")
            // An embedded key clears only its own permission page answer and cuts nothing live.
            LivePermissions.temporaryEnded(.camera, origin: embed, profile: Profile.defaultID, pages: [page])
            #expect(tab.permissionAnswers.answer(key: host, kind: "camera") == true)
            #expect(tab.permissionAnswers.answer(key: embed, kind: "camera") == nil)
            #expect(tab.permissionAnswers.answer(key: embed, kind: "location") == true)
            // A site key clears the permission's page answers on the host page and its embedded frames.
            tab.permissionAnswers.note(true, key: embed, kind: "camera")
            LivePermissions.temporaryEnded(.camera, origin: host, profile: Profile.defaultID, pages: [page])
            #expect(tab.permissionAnswers.answer(key: host, kind: "camera") == nil)
            #expect(tab.permissionAnswers.answer(key: embed, kind: "camera") == nil)
            #expect(tab.permissionAnswers.answer(key: embed, kind: "location") == true)

            var ended: [(SitePermission, String, UUID)] = []
            let token = SitePermissions.temporaryEnded.observe { signal in ended.append((signal.0, signal.1, signal.2)) }
            defer { token.cancel() }
            #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: host, profile: Profile.defaultID))
            #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: embed, profile: Profile.defaultID))
            SitePermissions.remember("allow", subject: "camera", origin: embed, profile: Profile.defaultID)
            ended.removeAll()
            // The embedded key has a permanent exact answer now; revoke signals only the site key.
            SitePermissions.revokeTemporaryGrant(for: .camera, origin: host, profile: Profile.defaultID)
            #expect(ended.map(\.1) == [host])
        }
    }

    @Test func aOneDayGrantExpiryForScreenDoesNotCutLive() async throws {
        try await isolatedScratch {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            #expect(!LivePermissions.cutsLive(.screen))
        #expect(SitePermissions.rememberTemporary("screen", subject: "screen", origin: site, profile: Profile.defaultID))
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
            tab.ensureWebView()
            tab.permissionAnswers.note("allow", key: site, kind: "screen")
            let page = try #require(LivePermissions.Page(tab: tab))
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            SitePermissions.expireTemporaryGrants()
            #expect(SitePermissions.temporaryGrant(for: .screen, origin: site, profile: Profile.defaultID) == nil)
            LivePermissions.temporaryEnded(.screen, origin: site, profile: Profile.defaultID, pages: [page])
            #expect(tab.permissionAnswers.action(key: site, kind: "screen") == nil)
            #expect(LivePermissions.isAllowedNow(.screen, origin: site, profile: Profile.defaultID) == nil)
        }
    }
}

/// What a Block reaches, and what it leaves on the page (#545).
@MainActor
@Suite(.serialized)
struct LiveBlockTests {
    private let site = "https://meet.example.com"

    private func scratch(_ body: () async throws -> Void) async throws {
        try await withIsolatedSitePermissions {
            let suite = "zigzag-live-block-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let was = SitePermissions.defaults
            SitePermissions.defaults = defaults
            defer {
                SitePermissions.defaults = was
                defaults.removeScratchSuite(suite)
            }
            try await body()
        }
    }

    /// Loads `html` in `tab`'s own web view, as the app sets it up, and waits for it.
    private func load(_ html: String, in tab: Tab, before: ((WKWebView) -> Void)? = nil) async throws -> WKWebView {
        let webView = tab.ensureWebView()
        before?(webView)
        webView.loadHTMLString("<p id='ready'></p>" + html, baseURL: URL(string: site + "/"))
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            if (try? await webView.evaluateJavaScript("!!document.getElementById('ready')")) as? Bool == true { break }
        }
        return webView
    }

    /// Runs `body` on the site's page in an installed app's window, one of the app's open pages, so a kept answer
    /// changing reaches it as it does in use.
    private func withInstalledApp(_ body: (Tab, WKWebView) async throws -> Void) async throws {
        try await scratch {
            LivePermissions.start()
            let space = Library.shared.spaces[0].id
            // Its own id: an app asked for again right after its window closed doesn't open.
            let app = WebApp(id: UUID().uuidString, name: "Meet", url: URL(string: site + "/")!,
                             profileID: Library.shared.profileID(ofSpace: space), spaceID: space, bundlePath: "/nonexistent/Meet.app", created: Date())
            WebAppWindowController.show(app)
            let controller = try #require(WebAppWindowController.controller(for: app.id))
            defer { controller.window?.close() }
            try await body(controller.tab, load("", in: controller.tab))
        }
    }

    /// Evaluates `script` until it gives `wanted`, or two seconds pass; returns the last answer.
    private func poll(_ script: String, in webView: WKWebView, until wanted: String) async throws -> String {
        var answer = ""
        for _ in 0..<40 {
            answer = (try? await webView.evaluateJavaScript(script)).map { "\($0)" } ?? "error"
            if answer == wanted { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        return answer
    }

    @Test func aKeptBlockBeatsATabsOwnWebRTCAnswer() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await scratch {
            WebRTCProtection.isOn = true
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
            tab.ensureWebView()
            tab.webRTCHere[site] = true
            SitePermissions.setChoice(.block, for: .webRTC, origin: site, profile: Profile.defaultID)
            #expect(!WebRTCProtection.allows(URL(string: site), in: tab))
            #expect(WebRTCProtection.choice(origin: site, in: tab, profile: Profile.defaultID) == .block)
            LivePermissions.apply(.webRTC, origin: site, allowed: false, to: [LivePermissions.Page(tab: tab)].compactMap { $0 })
            #expect(tab.webRTCHere[site] == nil)
        }
    }

    @Test func aBlockReachesEveryFrame() async throws {
        guard WebRTCProtection.isAvailable, !WebRTCProtection.isOn else { return }
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        let webView = try await load("<iframe id='f' srcdoc='<p>call</p>'></iframe>", in: tab)
        _ = try await poll("document.getElementById('f').contentDocument.readyState", in: webView, until: "complete")
        for _ in 0..<40 where PageGuard.shared.frames(of: webView).count < 2 { try await Task.sleep(for: .milliseconds(50)) }
        // A call made in the frame, by the frame's own script.
        let made = try await poll("""
        (() => { const w = document.getElementById('f').contentWindow;
                 if (!w.peer) w.eval('window.peer = new RTCPeerConnection()');
                 return w.peer.signalingState; })()
        """, in: webView, until: "stable")
        #expect(made == "stable")
        LivePermissions.apply(.webRTC, origin: site, allowed: false, to: [LivePermissions.Page(tab: tab)].compactMap { $0 })
        #expect(try await poll("document.getElementById('f').contentWindow.peer.signalingState", in: webView, until: "closed") == "closed")
        let another = try await webView.evaluateJavaScript("""
        (() => { try { document.getElementById('f').contentWindow.eval('new RTCPeerConnection()'); return 'made'; }
                 catch (e) { return e.name; } })()
        """) as? String
        #expect(another == "NotAllowedError")
    }

    @Test func aBlockReachesAPopUpsPage() async throws {
        guard WebRTCProtection.isAvailable, !WebRTCProtection.isOn else { return }
        let configuration = WKWebViewConfiguration()
        WebRTCProtection.attach(to: configuration)
        let webView = WKWebView(frame: .zero, configuration: configuration)
        webView.loadHTMLString("<p id='ready'></p>", baseURL: URL(string: site + "/"))
        #expect(try await poll("!!document.getElementById('ready')", in: webView, until: "1") == "1")
        _ = try await webView.evaluateJavaScript("window.peer = new RTCPeerConnection(); 1")
        LivePermissions.apply(.webRTC, origin: site, allowed: false, to: [LivePermissions.Page(webView: webView, opener: nil)])
        #expect(webView.configuration.preferences.value(forKey: "peerConnectionEnabled") as? Bool == false)
        #expect(try await poll("window.peer.signalingState", in: webView, until: "closed") == "closed")
    }

    @Test func aPrivatePopupKeepsItsPasswordProfileWhenItsOpenerMoves() throws {
        let library = Library.shared, before = library.snapshot
        defer { library.restore(before) }
        let original = library.addProfile(name: "Work").id
        let space = library.addSpace(profile: original).id
        let opener = Tab(url: nil, spaceID: space)
        defer { opener.close() }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        opener.privateStore = configuration.websiteDataStore
        try #require(opener.profile.id == original)
        let popup = PopupWindowController.asking(configuration: configuration, features: WKWindowFeatures(),
                                                 parent: nil, opener: opener)
        defer { popup.close() }
        try #require(popup.isPrivate && popup.passwordProfile.id == original)
        opener.setSpace(library.addSpace(profile: Profile.defaultID).id)
        try #require(opener.profile.id == Profile.defaultID)
        #expect(popup.passwordProfile.id == original)
    }

    @Test(arguments: [false, true])
    func aLivePopUpKeepsItsOriginalPermissionsAfterItsOpenerLeaves(closed: Bool) async throws {
        guard WebRTCProtection.isAvailable, !WebRTCProtection.isOn else { return }
        try await scratch {
            let library = Library.shared, before = library.snapshot
            defer { library.restore(before) }
            let other = library.addProfile(name: "Other").id
            let space = library.addSpace(profile: other).id
            let opener = Tab(url: nil, spaceID: UUID())
            let original = opener.profile.id
            let configuration = WKWebViewConfiguration()
            WebRTCProtection.attach(to: configuration)
            let popup = PopupWindowController.asking(configuration: configuration, features: WKWindowFeatures(),
                                                     parent: nil, opener: opener)
            defer { popup.close() }
            try #require(popup.revealHeldPage())
            let page = popup.webView
            page.loadHTMLString("<p id='ready'></p>", baseURL: URL(string: site + "/"))
            try #require(try await poll("!!document.getElementById('ready')", in: page, until: "1") == "1")
            _ = try await page.evaluateJavaScript("window.peer = new RTCPeerConnection(); 1")
            if closed {
                opener.close()
            } else {
                opener.setSpace(space)
                try #require(opener.profile.id == other)
                opener.webRTCHere[site] = true
                opener.javaScriptHere[site] = false
                #expect(popup.webRTCChoices[site] == nil && popup.javaScriptChoices[site] == nil)
            }
            let live = try #require(LivePermissions.openPages.first { $0.webView === page })
            #expect(live.profileID == original)
            #expect(live.tab == nil)
            SitePermissions.setChoice(.block, for: .webRTC, origin: site, profile: original)
            LivePermissions.keptAnswerChanged(.webRTC, origin: site)
            #expect(try await poll("window.peer.signalingState", in: page, until: "closed") == "closed")
            if !closed { #expect(opener.webRTCHere[site] == true) }
            withExtendedLifetime(opener) {}
        }
    }

    /// An installed app's window is reached by a kept Block as a tab is.
    @Test func aBlockReachesAnInstalledAppsPage() async throws {
        guard WebRTCProtection.isAvailable, !WebRTCProtection.isOn else { return }
        try await withInstalledApp { tab, webView in
            _ = try await webView.evaluateJavaScript("window.peer = new RTCPeerConnection(); 1")
            SitePermissions.setChoice(.block, for: .webRTC, origin: site, profile: tab.profile.id)
            #expect(try await poll("window.peer.signalingState", in: webView, until: "closed") == "closed")
        }
    }

    @Test func aRememberedDontAllowReachesOtherTabs() async throws {
        try await scratch {
            var heard: [(SitePermission, String)] = []
            let token = SitePermissions.choiceChanged.observe { heard.append(($0, $1)) }
            defer { token.cancel() }
            SitePermissions.rememberAnswer(PermissionAnswer(action: "deny", remember: true), subject: "camera", origin: site,
                                           tab: nil, isPrivate: false, profile: Profile.defaultID)
            #expect(heard.contains { $0.0 == .camera && $0.1 == site })
            // An embedded frame's answer reaches the pages it's on.
            heard = []
            SitePermissions.rememberAnswer(PermissionAnswer(action: "deny", remember: true), subject: "microphone",
                                           origin: site + "|embed:https://zoom.example.com", tab: nil, isPrivate: false, profile: Profile.defaultID)
            // An embedded frame's own answer ends nothing live: cutting the page would end the page's own call.
            #expect(heard.isEmpty)
        }
    }

    /// The open page's `Notification.permission` follows every change, so Ask after a Block lets it ask again.
    @Test func anOpenPageHearsItsNotificationAnswerChange() async throws {
        try await withInstalledApp { (tab, webView) async throws in
            #expect(try await poll("Notification.permission", in: webView, until: "default") == "default")
            for (choice, wanted) in [(PermissionChoice.block, "denied"), (.ask, "default"), (.allow, "granted")] {
                SitePermissions.setChoice(choice, for: .notifications, origin: site, profile: tab.profile.id)
                #expect(try await poll("Notification.permission", in: webView, until: wanted) == wanted)
            }
        }
    }

    /// A page that checks with `navigator.permissions` before it asks hears the answer kept for its site.
    @Test func aPageThatChecksFirstHearsTheKeptAnswer() async throws {
        try await scratch {
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID()), profile = tab.profile.id
            let webView = try await load("", in: tab)
            @MainActor func asked(_ name: String) async throws -> String {
                let answer = try await webView.callAsyncJavaScript("return (await navigator.permissions.query({ name })).state", arguments: ["name": name], contentWorld: .page)
                return answer as? String ?? ""
            }
            for name in ["geolocation", "camera", "microphone"] { #expect(try await asked(name) == "prompt", "\(name)") }
            for permission in [SitePermission.location, .camera, .microphone] { SitePermissions.setChoice(.allow, for: permission, origin: site, profile: profile) }
            for name in ["geolocation", "camera", "microphone"] { #expect(try await asked(name) == "granted", "\(name)") }
            #expect(!SitePermissions.hasAsked(.location, origin: site, profile: profile), "checking isn't asking")
        }
    }

    /// The answer a check gets is the one a request would, and only for the page's own site.
    @Test func aCheckIsAnsweredAsARequestWouldBe() throws {
        let defaults = try #require(UserDefaults(suiteName: "zigzag-permission-check-\(UUID().uuidString)")), was = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer { SitePermissions.defaults = was }
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID()), profile = tab.profile.id
        func state(_ name: String, page: String? = nil, tab: Tab?) -> WKPermissionDecision {
            SitePermissions.state(of: name, origin: site, page: page ?? site, tab: tab, profile: profile)
        }
        for name in ["camera", "microphone", "geolocation", "notifications"] { #expect(state(name, tab: tab) == .prompt, "\(name)") }
        SitePermissions.setChoice(.block, for: .camera, origin: site, profile: profile)
        SitePermissions.setChoice(.allow, for: .notifications, origin: site, profile: profile)
        #expect(state("camera", tab: tab) == .deny && state("camera", tab: nil) == .deny)
        #expect(state("notifications", tab: tab) == .grant && state("notifications", tab: nil) == .prompt)
        // An answer for this page alone counts on this page.
        tab.permissionAnswers.note(true, key: site, kind: "location")
        #expect(state("geolocation", tab: tab) == .grant && state("geolocation", tab: nil) == .prompt)
        #expect(state("camera", page: "https://other.example.com", tab: tab) == .prompt)
        #expect(state("screen-wake-lock", tab: tab) == .prompt)
    }

    /// A restored backup's answers reach the open pages as a choice made in Settings does; one that's the same as here
    /// says nothing.
    @Test func aRestoredBlockReachesTheOpenPage() async throws {
        let same = "https://same.example.com"
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("zigzag-permissions-\(UUID().uuidString).zigzagbackup")
        defer { try? FileManager.default.removeItem(at: file) }
        try await withInstalledApp { tab, webView in
            // A restore writes Zigzag's own settings, not the scratch ones.
            SitePermissions.defaults = .standard
            let profile = tab.profile.id, key = ProfileKey.sitePermissions.name(in: profile)
            let saved = UserDefaults.standard.object(forKey: key)
            defer { if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) } }
            SitePermissions.setChoice(.block, for: .camera, origin: same, profile: profile)
            SitePermissions.setChoice(.allow, for: .notifications, origin: site, profile: profile)
            #expect(try await poll("Notification.permission", in: webView, until: "granted") == "granted")

            var backup = ZigzagBackup()
            backup.settings = ZigzagBackup.Settings(values: [key: .dictionary(["\(same)|camera": .bool(false), "\(site)|notifications": .bool(false)])])
            try backup.encoded().write(to: file)
            var heard: [(SitePermission, String)] = [], listTold = 0
            let tokens = [SitePermissions.choiceChanged.observe { heard.append(($0, $1)) }, SitePermissions.changed.observe { listTold += 1 }]
            defer { tokens.forEach { $0.cancel() } }
            _ = await ZigzagBackup.restore(file, settings: true)
            #expect(try await poll("Notification.permission", in: webView, until: "denied") == "denied")
            #expect(heard.contains { $0.0 == .notifications && $0.1 == site })
            #expect(!heard.contains { $0.1 == same })
            #expect(listTold > 0)
        }
    }

    /// Reset Permissions after an answer given for the page only: the open page can ask again too.
    @Test func resetPermissionsLetsThePageAskForNotificationsAgain() async throws {
        try await withInstalledApp { tab, webView in
            let panel = try #require(SitePanel.forTesting(tab: tab))
            defer { panel.close() }
            for (allowed, told) in [(false, "denied"), (true, "granted")] {
                tab.permissionAnswers.note(allowed, key: site, kind: PermissionSubject.notifications)
                _ = try await webView.evaluateJavaScript("Notification.requestPermission(); 1")
                #expect(try await poll("Notification.permission", in: webView, until: told) == told)
                panel.debugPermissionRow("reset")
                #expect(try await poll("Notification.permission", in: webView, until: "default") == "default")
            }
        }
    }

    @Test func resetForgetsEveryTabsOwnWebRTCAnswer() async throws {
        try await scratch {
            let one = Tab(url: URL(string: site), spaceID: UUID()), two = Tab(url: URL(string: site), spaceID: UUID())
            one.webRTCHere[site] = true
            two.webRTCHere[site] = false
            SitePermissions.reset(origin: site, profile: Profile.defaultID, tabs: [one, two])
            #expect(one.webRTCHere[site] == nil && two.webRTCHere[site] == nil)
        }
    }

    /// The page's own names on `window`, for a page loaded as Zigzag loads it or in a bare web view.
    private func windowNames(_ webView: WKWebView) async throws -> Set<String> {
        let names = try await webView.evaluateJavaScript("Object.getOwnPropertyNames(window).join(' ')") as? String ?? ""
        return Set(names.split(separator: " ").map(String.init))
    }

    @Test func theGuardsAddNothingToWindow() async throws {
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        let ours = try await windowNames(try await load("", in: tab))
        let bare = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
        bare.loadHTMLString("<p id='ready'></p>", baseURL: URL(string: site + "/"))
        #expect(try await poll("!!document.getElementById('ready')", in: bare, until: "1") == "1")
        let theirs = try await windowNames(bare)
        #expect(ours.subtracting(theirs).sorted() == [])
    }

    @Test func theGuardedFunctionsReadAsNative() async throws {
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        let webView = try await load("", in: tab)
        let shape = try await webView.evaluateJavaScript("""
        (() => {
          const G = Geolocation.prototype, text = (f) => Function.prototype.toString.call(f);
          const native = (f, name) => f.name === name && text(f) === `function ${name}() {\\n    [native code]\\n}` &&
            String(f) === text(f);
          const parts = [G.getCurrentPosition.length, G.watchPosition.length, G.clearWatch.length,
                         native(G.getCurrentPosition, 'getCurrentPosition'), native(G.watchPosition, 'watchPosition'),
                         native(G.clearWatch, 'clearWatch'), native(Function.prototype.toString, 'toString')];
          if (window.RTCPeerConnection) parts.push(RTCPeerConnection.length, native(RTCPeerConnection, 'RTCPeerConnection'));
          return parts.join();
        })()
        """) as? String
        #expect(shape == "1,1,1,true,true,true,true,0,true" || shape == "1,1,1,true,true,true,true")
    }

    /// A page that hooks the built-ins the guards use can neither stop a Block nor watch the guards work.
    @Test func aPageHookingBuiltInsCantStopABlock() async throws {
        guard WebRTCProtection.isAvailable, !WebRTCProtection.isOn else { return }
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        let webView = try await load("", in: tab)
        _ = try await webView.evaluateJavaScript("""
        window.peer = new RTCPeerConnection();
        const fail = function () { throw new Error('hooked'); };
        Event.prototype.stopImmediatePropagation = fail;
        RTCPeerConnection.prototype.close = function () {};
        Reflect.apply = fail;
        Reflect.construct = fail;
        Function.prototype.call = fail;
        WeakMap.prototype.has = fail;
        WeakMap.prototype.get = fail;
        Map.prototype.set = fail;
        1
        """)
        LivePermissions.apply(.webRTC, origin: site, allowed: false, to: [LivePermissions.Page(tab: tab)].compactMap { $0 })
        LivePermissions.apply(.location, origin: site, allowed: false, to: [LivePermissions.Page(tab: tab)].compactMap { $0 })
        #expect(try await poll("window.peer.signalingState", in: webView, until: "closed") == "closed")
        let another = try await webView.evaluateJavaScript("""
        (() => { try { new RTCPeerConnection(); return 'made'; } catch (e) { return e.name; } })()
        """) as? String
        #expect(another == "NotAllowedError")
        _ = try await webView.evaluateJavaScript("""
        window.answer = 'none';
        try {
          navigator.geolocation.getCurrentPosition(() => { window.answer = 'position'; }, (e) => { window.answer = 'error:' + e.code; });
        } catch (e) { window.answer = 'threw'; }
        1
        """)
        #expect(try await poll("window.answer", in: webView, until: "error:1") == "error:1")
    }

    /// Hooks on WeakMap don't see the guard's toString at work, and don't change what it says.
    @Test func aPageHookingWeakMapSeesNothing() async throws {
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        let webView = try await load("", in: tab)
        let result = try await webView.evaluateJavaScript("""
        (() => {
          let seen = 0;
          const has = WeakMap.prototype.has, get = WeakMap.prototype.get;
          WeakMap.prototype.has = function (...a) { seen++; return Reflect.apply(has, this, a); };
          WeakMap.prototype.get = function (...a) { seen++; return Reflect.apply(get, this, a); };
          const text = Function.prototype.toString.call(Geolocation.prototype.getCurrentPosition);
          return seen + ':' + (text === 'function getCurrentPosition() {\\n    [native code]\\n}');
        })()
        """) as? String
        #expect(result == "0:true")
    }

    @Test func aFrameThatGoesAwayIsForgotten() async throws {
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        let webView = try await load("<iframe id='f' srcdoc='<p>in</p>'></iframe>", in: tab)
        for _ in 0..<40 where PageGuard.shared.frames(of: webView).count < 2 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(PageGuard.shared.frames(of: webView).count == 2)
        _ = try await webView.evaluateJavaScript("document.getElementById('f').remove(); 1")
        for _ in 0..<40 where PageGuard.shared.frames(of: webView).count > 1 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(PageGuard.shared.frames(of: webView).count == 1)
    }

    @Test func aNewWebViewForgetsYourMute() async throws {
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        tab.ensureWebView()
        tab.muteCamera(true)
        tab.muteMicrophone(true)
        #expect(tab.mutedByYou == (camera: true, microphone: true))
        tab.replaceWebViewForTesting()
        #expect(tab.mutedByYou == (camera: false, microphone: false))
    }

    /// Replacing a test page's web view runs the production detach, so the old page's delegates and owner let go.
    @Test func aReplacedWebViewLetsGoOfTheOldPage() {
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        let old = tab.ensureWebView()
        #expect(old.owner != nil && old.navigationDelegate != nil && old.uiDelegate != nil)
        tab.replaceWebViewForTesting()
        #expect(tab.webView !== old)
        #expect(old.owner == nil && old.navigationDelegate == nil && old.uiDelegate == nil)
    }

    @Test func aBlockedLocationAnswersLaterAndCantBeUndoneByThePage() async throws {
        let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
        let webView = try await load("", in: tab)
        LivePermissions.apply(.location, origin: site, allowed: false, to: [LivePermissions.Page(tab: tab)].compactMap { $0 })
        try await Task.sleep(for: .milliseconds(300))
        _ = try await webView.evaluateJavaScript("""
        window.answer = 'none';
        delete navigator.geolocation.getCurrentPosition;
        let now = true;
        navigator.geolocation.getCurrentPosition(() => { window.answer = 'position'; },
                                                 (e) => { window.answer = (now ? 'at once:' : 'later:') + e.code; });
        now = false;
        1
        """)
        #expect(try await poll("window.answer", in: webView, until: "later:1") == "later:1")
    }

    /// A page on screen, as capture needs: a small window of its own while the test runs.
    private func onScreen(_ webView: WKWebView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 150), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        window.orderFrontRegardless()
        return window
    }

    /// WebKit's stand-in camera, so nothing real is opened.
    private func mockCapture(_ webView: WKWebView) {
        let preferences = webView.configuration.preferences
        WebKitSetup.setIfAvailable(true, key: "mockCaptureDevicesEnabled", in: preferences)
        WebKitSetup.setIfAvailable(false, key: "mediaCaptureRequiresSecureConnection", in: preferences)
        WebKitSetup.setIfAvailable(false, key: "getUserMediaRequiresFocus", in: preferences)
    }

    private func askForCamera(in webView: WKWebView) async throws {
        _ = try await webView.evaluateJavaScript("""
        window.got = 'none';
        navigator.mediaDevices.getUserMedia({ video: true }).then((s) => { window.stream = s; window.got = 'stream'; },
                                                                  (e) => { window.got = 'error:' + e.name; });
        1
        """)
    }

    private func startCamera(in webView: WKWebView) async throws -> Bool {
        try await askForCamera(in: webView)
        for _ in 0..<60 where webView.cameraCaptureState != .active { try await Task.sleep(for: .milliseconds(50)) }
        return webView.cameraCaptureState == .active
    }

    private func startMicrophone(in webView: WKWebView) async throws -> Bool {
        _ = try await webView.evaluateJavaScript("""
        window.audioGot = 'none';
        navigator.mediaDevices.getUserMedia({ audio: true }).then((s) => { window.audioStream = s; window.audioGot = 'stream'; },
                                                                  (e) => { window.audioGot = 'error:' + e.name; });
        1
        """)
        for _ in 0..<60 where webView.microphoneCaptureState != .active { try await Task.sleep(for: .milliseconds(50)) }
        return webView.microphoneCaptureState == .active
    }

    /// A pop-up's page asks as its own site: Site Controls' Block refuses it, Allow gives it the camera.
    @Test func aPopUpsCameraFollowsSiteControls() async throws {
        try await scratch {
            for (choice, wanted) in [(PermissionChoice.block, false), (.allow, true)] {
                SitePermissions.setChoice(choice, for: .camera, origin: site, profile: Profile.defaultID)
                let popup = PopupWindowController.asking(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(),
                                                         parent: nil, opener: nil)
                defer { popup.close() }
                #expect(popup.revealHeldPage())
                let webView = popup.webView
                mockCapture(webView)
                webView.loadHTMLString("<p id='ready'></p>", baseURL: URL(string: site + "/"))
                #expect(try await poll("!!document.getElementById('ready')", in: webView, until: "1") == "1")
                let started = try await startCamera(in: webView)
                if wanted {
                    #expect(started)
                } else {
                    #expect(try await poll("window.got", in: webView, until: "error:NotAllowedError") == "error:NotAllowedError")
                }
            }
        }
    }

    @Test func aPopUpKeepsItsCameraGrantAndExpiryWhenItsOpenerChangesProfiles() async throws {
        try await scratch {
            let library = Library.shared, before = library.snapshot
            defer { library.restore(before) }
            let other = library.addProfile(name: "Other").id
            let space = library.addSpace(profile: other).id
            let opener = Tab(url: nil, spaceID: UUID())
            let original = opener.profile.id
            let start = Date()
            SitePermissions.now = { start }
            try #require(SitePermissions.rememberTemporary("allow", subject: "camera", origin: site, profile: original))
            SitePermissions.setChoice(.block, for: .camera, origin: site, profile: other)
            let popup = PopupWindowController.asking(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(),
                                                     parent: nil, opener: opener)
            defer { popup.close() }
            try #require(popup.revealHeldPage())
            let page = popup.webView
            mockCapture(page)
            page.loadHTMLString("<p id='ready'></p>", baseURL: URL(string: site + "/"))
            try #require(try await poll("!!document.getElementById('ready')", in: page, until: "1") == "1")
            opener.setSpace(space)
            try #require(opener.profile.id == other)
            opener.webRTCHere[site] = true
            opener.javaScriptHere[site] = false
            #expect(popup.permissionOpener == nil)
            #expect(popup.webRTCChoices[site] == nil && popup.javaScriptChoices[site] == nil)
            opener.permissionAnswers.note(true, key: site, kind: "camera")
            try #require(try await startCamera(in: page))
            let live = try #require(LivePermissions.openPages.first { $0.webView === page })
            #expect(live.profileID == original)
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            SitePermissions.expireTemporaryGrants()
            LivePermissions.temporaryEnded(.camera, origin: site, profile: original, pages: [live])
            #expect(try await poll("window.stream.getVideoTracks()[0].readyState", in: page, until: "ended") == "ended")
            #expect(opener.permissionAnswers.answer(key: site, kind: "camera") == true)
        }
    }

    /// An empty pop-up in front of the browser window that opened it.
    private func popUpInFront(_ body: (PopupWindowController, BrowserWindowController) async throws -> Void) async throws {
        try await scratch {
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
            WindowManager.shared.debugController = controller
            defer {
                WindowManager.shared.debugController = nil
                controller.window?.close()
            }
            manager.newTab(url: nil, spaceID: space)
            let popup = PopupWindowController.asking(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(),
                                                     parent: controller.window, opener: nil)
            defer { popup.close() }
            #expect(popup.revealHeldPage())
            popup.window?.makeKeyAndOrderFront(nil)
            #expect(StayBehind.madeKey === popup.window)
            try await body(popup, controller)
        }
    }

    /// Waits for a question up in `controller`'s window, `count` of them unanswered.
    private func waitForQuestion(in controller: BrowserWindowController, of count: Int = 1) async throws {
        func isUp() -> Bool { PermissionPrompt.isShowing(in: controller) && PermissionPrompt.questionsWaiting(in: controller) == count }
        for _ in 0..<100 where !isUp() { try await Task.sleep(for: .milliseconds(50)) }
        try #require(isUp())
    }

    /// A pop-up's question is in the window behind it, which comes forward to ask; answered, the pop-up is in front again.
    @Test func aPopUpsQuestionBringsTheWindowBehindItForward() async throws {
        try await popUpInFront { popup, controller in
            let webView = popup.webView
            mockCapture(webView)
            webView.loadHTMLString("<p id='ready'></p>", baseURL: URL(string: site + "/"))
            #expect(try await poll("!!document.getElementById('ready')", in: webView, until: "1") == "1")
            try await askForCamera(in: webView)
            try await waitForQuestion(in: controller)
            #expect(StayBehind.madeKey === controller.window)
            PermissionPrompt.debugAnswer(PermissionAnswer(action: "deny", remember: false), in: controller)
            #expect(try await poll("window.got", in: webView, until: "error:NotAllowedError") == "error:NotAllowedError")
            #expect(StayBehind.madeKey === popup.window)
        }
    }

    @Test(arguments: [false, true])
    func aPopUpNeedsTheCameraGrantWhenTheMicrophoneQuestionIsAnswered(expires: Bool) async throws {
        try await popUpInFront { popup, controller in
            let start = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded(.down)), profile = Profile.defaultID
            SitePermissions.now = { start }
            SitePermissions.setTemporaryGrant(for: .camera, origin: site, profile: profile)
            let request = Task {
                let subjects = SitePermissions.mediaTypes(for: .cameraAndMicrophone).map(PermissionSubject.media)
                return await popup.ask(frame: site, subjects: subjects) { window in
                    await SitePermissions.decide(frame: site, type: .cameraAndMicrophone, window: window,
                                                 isPrivate: false, tab: nil, profile: profile)
                }
            }
            try await waitForQuestion(in: controller)
            #expect(StayBehind.madeKey === controller.window)
            try #require(PermissionPrompt.debugShowing(in: controller)?.contains(String(localized: "Use your microphone")) == true)
            // The expiry timer need not have fired yet.
            let elapsed = SitePermissions.temporaryLifetime - (expires ? 0 : 1)
            SitePermissions.now = { start.addingTimeInterval(elapsed) }
            PermissionPrompt.debugFinish(PermissionAnswer(action: "allow", remember: false, scope: .page), in: controller)
            let decision = await request.value
            #expect(decision == (expires ? .deny : .grant))
            #expect(StayBehind.madeKey === popup.window)
        }
    }

    /// Two questions from one pop-up take turns in the window behind it, which stays in front until both are answered.
    @Test func aPopUpWithTwoQuestionsComesBackAfterTheLast() async throws {
        try await popUpInFront { popup, controller in
            func ask(for type: WKMediaCaptureType) -> Task<WKPermissionDecision, Never> {
                Task {
                    await popup.ask(frame: site, subjects: SitePermissions.mediaTypes(for: type).map(PermissionSubject.media)) { window in
                        await SitePermissions.decide(frame: site, type: type, window: window, isPrivate: false, tab: nil, profile: Profile.defaultID)
                    }
                }
            }
            let no = PermissionAnswer(action: "deny", remember: false)
            let first = ask(for: .camera)
            try await waitForQuestion(in: controller)
            let second = ask(for: .microphone)
            try await waitForQuestion(in: controller, of: 2)
            PermissionPrompt.debugAnswer(no, in: controller)
            #expect(await first.value == .deny)
            #expect(StayBehind.madeKey === controller.window)
            try await waitForQuestion(in: controller)
            PermissionPrompt.debugAnswer(no, in: controller)
            #expect(await second.value == .deny)
            #expect(StayBehind.madeKey === popup.window)
        }
    }

    /// The window behind a pop-up comes forward only for a question, never for a request a kept answer settles.
    @Test func aPopUpsKeptAnswerBringsNothingForward() async throws {
        try await scratch {
            let camera = PermissionSubject.media(.camera), microphone = PermissionSubject.media(.microphone), profile = Profile.defaultID
            @MainActor func asks(camera cameraAnswer: String?, microphone microphoneAnswer: String?) -> Bool {
                SitePermissions.remember(cameraAnswer, subject: camera, origin: site, profile: profile)
                SitePermissions.remember(microphoneAnswer, subject: microphone, origin: site, profile: profile)
                return PopupWindowController.willAsk([camera, microphone], key: site, profile: profile)
            }
            #expect(asks(camera: nil, microphone: nil))
            #expect(asks(camera: "allow", microphone: nil))
            #expect(!asks(camera: "allow", microphone: "allow"))
            // A no to either settles both.
            #expect(!asks(camera: nil, microphone: "deny"))
            #expect(!asks(camera: "deny", microphone: nil))
            // A page with no site to keep an answer for is asked every time.
            #expect(PopupWindowController.willAsk([camera], key: nil, profile: profile))
        }
    }

    @Test func aPopUpRaisesTheOpenerOnlyForUnansweredPermissions() async throws {
        try await scratch {
            let profile = Profile.defaultID
            let camera = PermissionSubject.media(.camera), microphone = PermissionSubject.media(.microphone)
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            SitePermissions.setTemporaryGrant(for: .camera, origin: site, profile: profile)
            #expect(!PopupWindowController.willAsk([camera], key: site, profile: profile))
            #expect(PopupWindowController.willAsk([camera, microphone], key: site, profile: profile))
            SitePermissions.remember("allow", subject: microphone, origin: site, profile: profile)
            #expect(!PopupWindowController.willAsk([camera, microphone], key: site, profile: profile))
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            #expect(PopupWindowController.willAsk([camera, microphone], key: site, profile: profile))
            SitePermissions.remember("deny", subject: microphone, origin: site, profile: profile)
            #expect(!PopupWindowController.willAsk([camera, microphone], key: site, profile: profile))
        }
    }

    /// Muting is the user's: the page asking for the camera again doesn't turn it back on.
    @Test func aMutedCameraStaysMutedWhenThePageAsksAgain() async throws {
        try await scratch {
            SitePermissions.setChoice(.allow, for: .camera, origin: site, profile: Profile.defaultID)
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
            let webView = try await load("", in: tab, before: mockCapture)
            let window = onScreen(webView)
            defer { window.close() }
            let started = try await startCamera(in: webView)
            let got = (try? await webView.evaluateJavaScript("window.got")) as? String ?? "?"
            #expect(started, "WebKit's stand-in camera didn't start here: \(got)")
            guard started else { return }
            tab.muteCamera(true)
            for _ in 0..<40 where webView.cameraCaptureState != .muted { try await Task.sleep(for: .milliseconds(50)) }
            #expect(webView.cameraCaptureState == .muted)
            _ = try await startCamera(in: webView)
            try await Task.sleep(for: .milliseconds(500))
            #expect(webView.cameraCaptureState == .muted, "the page turned the camera back on by asking again")
        }
    }

    /// A Block ends the capture for real: the page holds no camera afterwards.
    @Test func aBlockEndsTheCamera() async throws {
        try await scratch {
            SitePermissions.setChoice(.allow, for: .camera, origin: site, profile: Profile.defaultID)
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
            let webView = try await load("", in: tab, before: mockCapture)
            let window = onScreen(webView)
            defer { window.close() }
            let started = try await startCamera(in: webView)
            let got = (try? await webView.evaluateJavaScript("window.got")) as? String ?? "?"
            #expect(started, "WebKit's stand-in camera didn't start here: \(got)")
            guard started else { return }
            SitePermissions.setChoice(.block, for: .camera, origin: site, profile: Profile.defaultID)
            LivePermissions.apply(.camera, origin: site, allowed: false, to: [LivePermissions.Page(tab: tab)].compactMap { $0 })
            let track = try await poll("window.stream.getVideoTracks()[0].readyState", in: webView, until: "ended")
            // WebKit says so a few seconds after the stream ends.
            for _ in 0..<40 where webView.cameraCaptureState != .none { try await Task.sleep(for: .milliseconds(250)) }
            #expect(webView.cameraCaptureState == .none)
            #expect(track == "ended")
            // Asking again is refused by the kept Block, without a question.
            _ = try await startCamera(in: webView)
            #expect(try await poll("window.got", in: webView, until: "error:NotAllowedError") == "error:NotAllowedError")
        }
    }

    @Test func aOneDayGrantExpiryCutsTheCamera() async throws {
        try await scratch {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: site, profile: Profile.defaultID))
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
            let webView = try await load("", in: tab, before: mockCapture)
            let window = onScreen(webView)
            defer { window.close() }
            let started = try await startCamera(in: webView)
            #expect(started)
            guard started else { return }
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            SitePermissions.expireTemporaryGrants()
            let page = try #require(LivePermissions.Page(tab: tab))
            LivePermissions.temporaryEnded(.camera, origin: site, profile: Profile.defaultID, pages: [page])
            #expect(try await poll("window.stream.getVideoTracks()[0].readyState", in: webView, until: "ended") == "ended")
            for _ in 0..<40 where webView.cameraCaptureState != .none { try await Task.sleep(for: .milliseconds(250)) }
            #expect(webView.cameraCaptureState == .none)
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: site, profile: Profile.defaultID) == nil)
        }
    }

    @Test func aOneDayGrantExpiryCutsTheMicrophone() async throws {
        try await scratch {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            #expect(SitePermissions.rememberTemporary("allow", subject: "microphone", origin: site, profile: Profile.defaultID))
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
            let webView = try await load("", in: tab, before: mockCapture)
            let window = onScreen(webView)
            defer { window.close() }
            let started = try await startMicrophone(in: webView)
            #expect(started)
            guard started else { return }
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            SitePermissions.expireTemporaryGrants()
            let page = try #require(LivePermissions.Page(tab: tab))
            LivePermissions.temporaryEnded(.microphone, origin: site, profile: Profile.defaultID, pages: [page])
            #expect(try await poll("window.audioStream.getAudioTracks()[0].readyState", in: webView, until: "ended") == "ended")
            for _ in 0..<40 where webView.microphoneCaptureState != .none { try await Task.sleep(for: .milliseconds(250)) }
            #expect(webView.microphoneCaptureState == .none)
            #expect(SitePermissions.temporaryGrant(for: .microphone, origin: site, profile: Profile.defaultID) == nil)
        }
    }

    @Test func aOneDayGrantExpiryEndsNotifications() async throws {
        try await withInstalledApp { tab, webView in
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            #expect(SitePermissions.rememberTemporary("allow", subject: "notifications", origin: site, profile: tab.profile.id))
            #expect(try await poll("Notification.permission", in: webView, until: "granted") == "granted")
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            SitePermissions.expireTemporaryGrants()
            let page = try #require(LivePermissions.Page(tab: tab))
            LivePermissions.temporaryEnded(.notifications, origin: site, profile: tab.profile.id, pages: [page])
            #expect(try await poll("Notification.permission", in: webView, until: "default") == "default")
            #expect(SitePermissions.temporaryGrant(for: .notifications, origin: site, profile: tab.profile.id) == nil)
        }
    }

    @Test func aOneDayEmbeddedGrantExpiryClearsOnlyItsPageAnswerWithoutCuttingThePage() async throws {
        try await scratch {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            let embed = site + "|embed:https://call.example"
            SitePermissions.remember("allow", subject: "camera", origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: embed, profile: Profile.defaultID))
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
            let webView = try await load("", in: tab, before: mockCapture)
            let window = onScreen(webView)
            defer { window.close() }
            tab.permissionAnswers.note(true, key: site, kind: "camera")
            tab.permissionAnswers.note(true, key: embed, kind: "camera")
            let started = try await startCamera(in: webView)
            #expect(started)
            guard started else { return }
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            SitePermissions.expireTemporaryGrants()
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: embed, profile: Profile.defaultID) == nil)
            let page = try #require(LivePermissions.Page(tab: tab))
            LivePermissions.temporaryEnded(.camera, origin: embed, profile: Profile.defaultID, pages: [page])
            #expect(tab.permissionAnswers.answer(key: site, kind: "camera") == true)
            #expect(tab.permissionAnswers.answer(key: embed, kind: "camera") == nil)
            try await Task.sleep(for: .milliseconds(300))
            #expect(webView.cameraCaptureState == .active)
            #expect(try await poll("window.stream.getVideoTracks()[0].readyState", in: webView, until: "live") == "live")
        }
    }

    @Test func aOneDayEmbeddedGrantRevokeClearsOnlyItsPageAnswerWithoutCuttingThePage() async throws {
        try await scratch {
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            let embed = site + "|embed:https://call.example"
            SitePermissions.remember("allow", subject: "camera", origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: embed, profile: Profile.defaultID))
            let tab = Tab(url: URL(string: site + "/"), spaceID: UUID())
            let webView = try await load("", in: tab, before: mockCapture)
            let window = onScreen(webView)
            defer { window.close() }
            tab.permissionAnswers.note(true, key: site, kind: "camera")
            tab.permissionAnswers.note(true, key: embed, kind: "camera")
            let started = try await startCamera(in: webView)
            #expect(started)
            guard started else { return }
            var ended: [(SitePermission, String, UUID)] = []
            let token = SitePermissions.temporaryEnded.observe { signal in ended.append((signal.0, signal.1, signal.2)) }
            defer { token.cancel() }
            SitePermissions.revokeTemporaryGrant(for: .camera, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.temporaryGrant(for: .camera, origin: embed, profile: Profile.defaultID) == nil)
            #expect(ended.map(\.1) == [embed])
            let page = try #require(LivePermissions.Page(tab: tab))
            LivePermissions.temporaryEnded(.camera, origin: embed, profile: Profile.defaultID, pages: [page])
            #expect(tab.permissionAnswers.answer(key: site, kind: "camera") == true)
            #expect(tab.permissionAnswers.answer(key: embed, kind: "camera") == nil)
            try await Task.sleep(for: .milliseconds(300))
            #expect(webView.cameraCaptureState == .active)
            #expect(try await poll("window.stream.getVideoTracks()[0].readyState", in: webView, until: "live") == "live")
        }
    }
}

