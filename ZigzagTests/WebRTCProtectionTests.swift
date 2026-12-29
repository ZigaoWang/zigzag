import Foundation
import Testing
import WebKit
@testable import Zigzag

/// WebRTC IP protection (#229): which pages get WebRTC, the Site Controls row, private window choices, WebKit's switch,
/// and what happens when a WebKit update takes it away (#812).
@MainActor
@Suite(.serialized)
struct WebRTCProtectionTests {
    private let site = "https://meet.example.com"

    private func withDefaults(_ body: () async throws -> Void) async throws {
        let suite = "zigzag-webrtc-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        SitePermissions.forgetAsked()
        defer {
            SitePermissions.defaults = before
            SitePermissions.forgetAsked()
            defaults.removeScratchSuite(suite)
        }
        try await body()
    }

    @Test func theDecision() {
        // Off (default): every site has it.
        #expect(WebRTCProtection.allows(protectionOn: false, kept: nil, here: nil))
        // On: none have it unless allowed.
        #expect(!WebRTCProtection.allows(protectionOn: true, kept: nil, here: nil))
        #expect(WebRTCProtection.allows(protectionOn: true, kept: true, here: nil))
        // A blocked site stays off with the setting off.
        #expect(!WebRTCProtection.allows(protectionOn: false, kept: false, here: nil))
        // A tab's own choice comes first, except over a kept Block.
        #expect(!WebRTCProtection.allows(protectionOn: true, kept: false, here: true))
        #expect(WebRTCProtection.allows(protectionOn: true, kept: nil, here: true))
        #expect(!WebRTCProtection.allows(protectionOn: false, kept: true, here: false))
        // Without WebKit's switch nothing can be allowed, so on means none anywhere; off still means all.
        #expect(!WebRTCProtection.allows(protectionOn: true, kept: true, here: true, supported: false))
        #expect(WebRTCProtection.allows(protectionOn: false, kept: false, here: false, supported: false))
    }

    @Test func offUnlessTurnedOn() async throws {
        try await withDefaults {
            #expect(!WebRTCProtection.isOn)
            #expect(WebRTCProtection.allows(URL(string: site), in: nil))
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID).isEmpty)
            WebRTCProtection.isOn = true
            #expect(WebRTCProtection.isOn)
            #expect(!WebRTCProtection.allows(URL(string: site), in: nil))
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID) == (WebRTCProtection.isAvailable ? [.webRTC] : []))
        }
    }

    @Test func withoutWebKitsSwitchProtectionIsUnsupported() async throws {
        #if DEBUG
        guard WebRTCProtection.isAvailable else { return }
        WebRTCProtection.debugAvailability = false
        defer { WebRTCProtection.debugAvailability = nil }
        try await withDefaults {
            WebRTCProtection.isOn = true
            // The switch going away doesn't turn a stored on into off.
            #expect(WebRTCProtection.isOn)
            #expect(!WebRTCProtection.isAvailable)
            #expect(!WebRTCProtection.allows(URL(string: site), in: nil))
            #expect(WebRTCProtection.choice(origin: site, in: nil, profile: Profile.defaultID) == .block)
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID).isEmpty)
            // Off, as it was before the switch went away, leaves every page as it was.
            WebRTCProtection.isOn = false
            #expect(!WebRTCProtection.isOn)
            #expect(WebRTCProtection.allows(URL(string: site), in: nil))
        }
        #endif
    }

    @Test func withoutTheSwitchPagesHaveNoPeerConnection() async throws {
        #if DEBUG
        guard WebRTCProtection.isAvailable else { return }
        WebRTCProtection.debugAvailability = false
        defer { WebRTCProtection.debugAvailability = nil }
        try await withDefaults {
            WebRTCProtection.isOn = true
            let configuration = WKWebViewConfiguration()
            // The page would have WebRTC without the fallback.
            configuration.preferences.setValue(true, forKey: "peerConnectionEnabled")
            WebRTCProtection.attach(to: configuration)
            let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 200), configuration: configuration)
            let blocked = try await Self.peerConnectionType(in: webView)
            #expect(blocked == "undefined")
        }
        #endif
    }

    @Test func withoutTheSwitchSettingsSaysSo() async throws {
        #if DEBUG
        guard WebRTCProtection.isAvailable else { return }
        WebRTCProtection.debugAvailability = false
        defer { WebRTCProtection.debugAvailability = nil }
        try await withDefaults {
            WebRTCProtection.isOn = true
            let settings = SettingsView(pane: .privacy)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            settings.debugReadNow()
            let row = try #require(settings.debugBlockingFormRows.first { $0.debugTitle == "Protect IP address from WebRTC" })
            #expect(row.debugDetail.stringValue.contains("WebRTC is blocked everywhere"))
            // The switch stays, so protection can still be turned off and calls work again.
            let toggle = try #require(row.control as? Toggle)
            #expect(toggle.isOn)
            toggle.onChange?(false)
            #expect(!WebRTCProtection.isOn)
            #expect(WebRTCProtection.allows(URL(string: site), in: nil))
        }
        #endif
    }

    @Test func onBlocksAllButSitesAllowed() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = true
            #expect(!WebRTCProtection.allows(URL(string: site + "/abc"), in: nil))
            // Pages without a site follow the setting.
            #expect(!WebRTCProtection.allows(URL(string: "about:blank"), in: nil))
            WebRTCProtection.choose(true, origin: site, in: nil, profile: Profile.defaultID)
            #expect(WebRTCProtection.allows(URL(string: site + "/abc"), in: nil))
            // Another origin on the host is a separate site.
            #expect(!WebRTCProtection.allows(URL(string: "http://meet.example.com"), in: nil))
            #expect(SitePermissions.webRTC(origin: site, profile: Profile.defaultID) == true)
        }
    }

    @Test func itsRowInSiteControls() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            #expect(SitePermission.camera.choices == PermissionChoice.allCases)
            // On: every site shows the row, Ask until chosen, with Ask among its choices like every other permission.
            WebRTCProtection.isOn = true
            #expect(SitePermission.webRTC.choices == PermissionChoice.allCases)
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID) == [.webRTC])
            #expect(SitePermissions.shown(origin: site, isPrivate: true, profile: Profile.defaultID) == [.webRTC])
            #expect(SitePermissions.choice(.webRTC, origin: site, profile: Profile.defaultID) == .ask)
            SitePermissions.setChoice(.allow, for: .webRTC, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.choice(.webRTC, origin: site, profile: Profile.defaultID) == .allow)
            // Off: only sites with a kept choice show the row.
            WebRTCProtection.isOn = false
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID) == [.webRTC])
            #expect(SitePermissions.shown(origin: "https://other.example.com", isPrivate: false, profile: Profile.defaultID).isEmpty)
            // Reset Permissions returns it to the setting.
            SitePermissions.reset(origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.webRTC(origin: site, profile: Profile.defaultID) == nil)
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID).isEmpty)
        }
    }

    @Test func theSettingAloneIsNotTheSitesChoice() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            // On: every site has the row so calls can be allowed in advance, but the setting's Block isn't a site answer: not counted, nothing to reset.
            WebRTCProtection.isOn = true
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID) == [.webRTC])
            #expect(!SitePermissions.isOwn(.webRTC, origin: site, profile: Profile.defaultID))
            // A private tab's choice counts as the site's there.
            #expect(SitePermissions.isOwn(.webRTC, origin: site, here: true, profile: Profile.defaultID))
            // Asked (a call tried to start) or chosen: the site's own.
            SitePermissions.noteAsked(.webRTC, origin: site, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.isOwn(.webRTC, origin: site, profile: Profile.defaultID))
            SitePermissions.forgetAsked()
            SitePermissions.setChoice(.allow, for: .webRTC, origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.isOwn(.webRTC, origin: site, profile: Profile.defaultID))
            // Reset returns it to the setting.
            SitePermissions.reset(origin: site, profile: Profile.defaultID)
            #expect(!SitePermissions.isOwn(.webRTC, origin: site, profile: Profile.defaultID))
            #expect(SitePermissions.shown(origin: site, isPrivate: false, profile: Profile.defaultID) == [.webRTC])
        }
    }

    @Test func aPrivateWindowKeepsNothing() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = true
            let tab = Tab(url: URL(string: site), title: "Meet", spaceID: UUID())
            tab.privateStore = .nonPersistent()
            WebRTCProtection.choose(true, origin: site, in: tab, profile: Profile.defaultID)
            #expect(WebRTCProtection.allows(URL(string: site), in: tab))
            #expect(WebRTCProtection.choice(origin: site, in: tab, profile: Profile.defaultID) == .allow)
            // Nothing kept for the site or other tabs.
            #expect(SitePermissions.webRTC(origin: site, profile: Profile.defaultID) == nil)
            #expect(!WebRTCProtection.allows(URL(string: site), in: Tab(url: URL(string: site), spaceID: UUID())))
            // Follows choices kept for other sites.
            SitePermissions.setChoice(.allow, for: .webRTC, origin: "https://call.example.com", profile: Profile.defaultID)
            #expect(WebRTCProtection.allows(URL(string: "https://call.example.com"), in: tab))
        }
    }

    /// A private tab's popup keeps the tab's choices after it closes (`PopupWindowController.webRTCChoices`), as a copy.
    @Test func aPopUpKeepsItsPrivateOpenersChoice() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = true
            var tab: Tab? = Tab(url: URL(string: site), title: "Meet", spaceID: UUID())
            tab?.privateStore = .nonPersistent()
            WebRTCProtection.choose(true, origin: site, in: tab, profile: Profile.defaultID)
            let kept = tab?.webRTCHere
            tab = nil
            #expect(WebRTCProtection.allows(URL(string: site + "/call"), here: kept, profile: Profile.defaultID))
            #expect(!WebRTCProtection.allows(URL(string: site + "/call"), here: nil, profile: Profile.defaultID))
            let page = WKWebView(frame: .zero, configuration: WKWebViewConfiguration())
            WebRTCProtection.apply(to: page, for: URL(string: site), here: kept, profile: Profile.defaultID)
            #expect(page.configuration.preferences.value(forKey: "peerConnectionEnabled") as? Bool == true)
        }
    }

    @Test func aNewWindowGetsItsOwnSwitch() throws {
        guard WebRTCProtection.isAvailable else { return }
        let configuration = WKWebViewConfiguration()
        let opener = WKWebView(frame: .zero, configuration: configuration)
        WebKitSetup.separatePreferences(of: configuration)
        let popup = WKWebView(frame: .zero, configuration: configuration)
        #expect(opener.configuration.preferences !== popup.configuration.preferences)
        popup.configuration.preferences.setValue(false, forKey: "peerConnectionEnabled")
        #expect(opener.configuration.preferences.value(forKey: "peerConnectionEnabled") as? Bool == true)
    }

    @Test func pagesHaveNoPeerConnectionWhenBlocked() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = true
            let configuration = WKWebViewConfiguration()
            WebRTCProtection.attach(to: configuration)
            let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 200), configuration: configuration)
            WebRTCProtection.apply(to: webView, for: URL(string: site), in: nil)
            let blocked = try await Self.peerConnectionType(in: webView)
            #expect(blocked == "undefined")
            WebRTCProtection.choose(true, origin: site, in: nil, profile: Profile.defaultID)
            WebRTCProtection.apply(to: webView, for: URL(string: site), in: nil)
            let allowed = try await Self.peerConnectionType(in: webView)
            #expect(allowed == "function")
        }
    }

    // MARK: A page that tries on its own (#276)

    @Test func whenTheNoticeShows() {
        // Blocked, unchosen, main frame, first time: notice.
        #expect(WebRTCProtection.notices(allowed: false, chosen: nil, isMainFrame: true, noticedHere: false, askedHere: false, putAway: false))
        // Allowed: no notice.
        #expect(!WebRTCProtection.notices(allowed: true, chosen: nil, isMainFrame: true, noticedHere: false, askedHere: false, putAway: false))
        #expect(!WebRTCProtection.notices(allowed: true, chosen: true, isMainFrame: true, noticedHere: false, askedHere: false, putAway: false))
        // Blocked by choice: silent.
        #expect(!WebRTCProtection.notices(allowed: false, chosen: false, isMainFrame: true, noticedHere: false, askedHere: false, putAway: false))
        // A subframe (an ad's): silent.
        #expect(!WebRTCProtection.notices(allowed: false, chosen: nil, isMainFrame: false, noticedHere: false, askedHere: false, putAway: false))
        // Once per page, and not after asking.
        #expect(!WebRTCProtection.notices(allowed: false, chosen: nil, isMainFrame: true, noticedHere: true, askedHere: false, putAway: false))
        #expect(!WebRTCProtection.notices(allowed: false, chosen: nil, isMainFrame: true, noticedHere: false, askedHere: true, putAway: false))
        // Dismissed this session: not again.
        #expect(!WebRTCProtection.notices(allowed: false, chosen: nil, isMainFrame: true, noticedHere: false, askedHere: false, putAway: true))
    }

    @Test func theNoticeShowsOnceAPage() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            let origin = "https://once-\(UUID().uuidString.lowercased()).example.com"
            let tab = Tab(url: URL(string: origin + "/call"), title: "Call", spaceID: UUID())
            // Off: every site has WebRTC, no notice.
            #expect(!WebRTCProtection.notice(in: tab, isMainFrame: true))
            WebRTCProtection.isOn = true
            #expect(!WebRTCProtection.notice(in: tab, isMainFrame: false))
            #expect(WebRTCProtection.notice(in: tab, isMainFrame: true))
            #expect(!WebRTCProtection.notice(in: tab, isMainFrame: true))
            // The next load shows it again.
            tab.permissionAnswers.forget()
            #expect(WebRTCProtection.notice(in: tab, isMainFrame: true))
        }
    }

    @Test func allowFromTheNoticeKeepsItForTheSite() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = true
            let origin = "https://allow-\(UUID().uuidString.lowercased()).example.com"
            let tab = Tab(url: URL(string: origin), title: "Call", spaceID: UUID())
            #expect(WebRTCProtection.notice(in: tab, isMainFrame: true))
            // Allow for This Site: kept for the site, shown in Site Controls.
            WebRTCProtection.choose(true, origin: origin, in: tab, profile: Profile.defaultID)
            #expect(SitePermissions.webRTC(origin: origin, profile: Profile.defaultID) == true)
            #expect(SitePermissions.choice(.webRTC, origin: origin, profile: Profile.defaultID) == .allow)
            tab.permissionAnswers.forget()
            #expect(!WebRTCProtection.notice(in: tab, isMainFrame: true))
            // In a private window: for that tab only.
            let other = "https://private-\(UUID().uuidString.lowercased()).example.com"
            let privateTab = Tab(url: URL(string: other), title: "Call", spaceID: UUID())
            privateTab.privateStore = .nonPersistent()
            #expect(WebRTCProtection.notice(in: privateTab, isMainFrame: true))
            WebRTCProtection.choose(true, origin: other, in: privateTab, profile: Profile.defaultID)
            #expect(SitePermissions.webRTC(origin: other, profile: Profile.defaultID) == nil)
            #expect(privateTab.webRTCHere[other] == true)
            privateTab.permissionAnswers.forget()
            #expect(!WebRTCProtection.notice(in: privateTab, isMainFrame: true))
        }
    }

    private func until(_ done: () -> Bool) async throws -> Bool {
        for _ in 0..<200 where !done() { try await Task.sleep(for: .milliseconds(25)) }
        return done()
    }

    @Test(arguments: [false, true])
    func aBlockSavedWhileTheQuestionIsOpenWins(remember: Bool) async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = true
            let server = try LocalPageServer { _, _ in .html("<title>Call</title>") }
            let url = try await server.start()
            defer { server.stop() }
            let origin = try #require(SiteOrigin.of(url))
            let space = Library.shared.spaces[0].id
            let controller = WindowManager.shared.newWindow(spaceID: space, showCommandBar: false, placement: .behind)
            defer {
                controller.window?.close()
                WindowManager.shared.forgetClosedForTesting()
            }
            let tab = controller.tabManager.newTab(url: url, spaceID: space)
            try #require(try await until { tab.title == "Call" })
            let question = Task { await WebRTCProtection.offer(in: tab) }
            try #require(try await until { PermissionPrompt.debugShowing(in: controller) != nil })
            SitePermissions.setChoice(.block, for: .webRTC, origin: origin, profile: tab.profile.id)
            let allow = PermissionAnswer(action: "allow", remember: remember)
            for _ in 0..<100 where PermissionPrompt.debugShowing(in: controller) != nil {
                PermissionPrompt.debugAnswer(allow, in: controller)
                try await Task.sleep(for: .milliseconds(20))
            }
            try #require(PermissionPrompt.debugShowing(in: controller) == nil)
            #expect(await question.value == false)
            #expect(SitePermissions.webRTC(origin: origin, profile: tab.profile.id) == false)
            #expect(tab.webRTCHere[origin] == nil)
        }
    }

    /// An ad's frame is named on the card, its answer can't be remembered, and what you say to it isn't said to the
    /// site; a reset lets both ask again.
    @Test func aFrameFromAnotherSiteAsksAsItself() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = true
            let server = try LocalPageServer { _, _ in .html("<!doctype html><title>news</title>") }
            let site = try await server.start()
            defer { server.stop() }
            let origin = try #require(SiteOrigin.of(site)), space = Library.shared.spaces[0].id, profile = Profile.defaultID
            let controller = WindowManager.shared.newWindow(spaceID: space, showCommandBar: false, placement: .behind)
            defer {
                controller.window?.close()
                WindowManager.shared.forgetClosedForTesting()
            }
            let tab = controller.tabManager.newTab(url: site, spaceID: space)
            #expect(try await until { tab.title == "news" })
            /// Asks, checks the card's words and answers it.
            @MainActor func card(for frame: String?, answer: PermissionAnswer?) async throws -> String {
                let asked = Task { await WebRTCProtection.offer(in: tab, frame: frame) }
                #expect(try await until { PermissionPrompt.debugShowing(in: controller) != nil })
                let words = PermissionPrompt.debugShowing(in: controller) ?? ""
                PermissionPrompt.debugAnswer(answer, in: controller)
                #expect(await asked.value == false)
                #expect(try await until { PermissionPrompt.debugShowing(in: controller) == nil })
                return words
            }
            let ad = "https://ads.example"
            #expect(try await card(for: ad, answer: PermissionAnswer(action: "deny", remember: false)).contains("ads.example"))
            // Neither that ad nor another asks again here, on the next page either, and the site has no answer from it.
            tab.permissionAnswers.forget()
            #expect(await WebRTCProtection.offer(in: tab, frame: "https://other.example") == false)
            #expect(SitePermissions.webRTC(origin: origin, profile: profile) == nil && tab.webRTCHere[origin] == nil)
            // The site's own question still comes, and one put away stays away until you reset it.
            #expect(try await !card(for: nil, answer: nil).contains("ads.example"))
            tab.permissionAnswers.forget()
            #expect(await WebRTCProtection.offer(in: tab, frame: origin) == false)
            SitePermissions.reset(origin: origin, profile: profile, tabs: [])
            #expect(try await !card(for: origin, answer: nil).contains("ads.example"))
            #expect(try await card(for: ad, answer: nil).contains("ads.example"))
        }
    }

    /// Loads a fresh page and reads `typeof RTCPeerConnection`.
    private static func peerConnectionType(in webView: WKWebView) async throws -> String? {
        let token = UUID().uuidString
        webView.loadHTMLString("<p id='\(token)'>hi</p>", baseURL: URL(string: "https://meet.example.com/"))
        for _ in 0..<100 {
            try await Task.sleep(for: .milliseconds(50))
            if (try? await webView.evaluateJavaScript("!!document.getElementById('\(token)')")) as? Bool == true { break }
        }
        return try await webView.evaluateJavaScript("typeof RTCPeerConnection") as? String
    }
}
