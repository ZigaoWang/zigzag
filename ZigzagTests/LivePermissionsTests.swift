import Foundation
import Testing
@testable import Zigzag

/// A kept permission changing must reach the page that is open now: a Block cuts the right at once, and the stored
/// answer is what a reload reads. Which permissions can be cut live is decided in one place.
@MainActor
@Suite(.serialized)
struct LivePermissionsTests {
    private let site = "https://meet.example.com"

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

        let cut = LivePermissions.cutPages(for: .camera, origin: site, in: [here, elsewhere])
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

        SitePermissions.setChoice(.block, for: .camera, origin: site)
        SitePermissions.setChoice(.allow, for: .location, origin: site)
        SitePermissions.forget(origin: site)
        SitePermissions.reset(origin: site)

        #expect(heard.count >= 4)
        #expect(heard.contains { $0.0 == .camera && $0.1 == site })
        #expect(heard.contains { $0.0 == .location && $0.1 == site })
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
            SitePermissions.setChoice(.block, for: permission, origin: site)
            #expect(LivePermissions.isAllowedNow(permission, origin: site) == false)
            SitePermissions.setChoice(.allow, for: permission, origin: site)
            #expect(LivePermissions.isAllowedNow(permission, origin: site) == true)
            SitePermissions.setChoice(.ask, for: permission, origin: site)
            #expect(LivePermissions.isAllowedNow(permission, origin: site) == nil)
        }
        SitePermissions.setChoice(.block, for: .camera, origin: site)
        SitePermissions.reset(origin: site)
        #expect(LivePermissions.isAllowedNow(.camera, origin: site) == nil)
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

        WebRTCProtection.block(in: tab)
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
}
