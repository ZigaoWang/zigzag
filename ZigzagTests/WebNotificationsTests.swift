import Foundation
import Testing
import UserNotifications
import WebKit
@testable import Zigzag

/// The page script that stands in for web notifications.
@MainActor
@Suite(.serialized)
struct WebNotificationsTests {
    private final class Loading: NSObject, WKNavigationDelegate {
        var done: CheckedContinuation<Void, Never>?
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done?.resume(); done = nil }
    }

    /// Notes each uncaught error in a frame's window, where it lasts from one document to the next.
    private static let errors = WKUserScript(source: """
    window.__errors = window.__errors || [];
    window.addEventListener('error', (e) => window.__errors.push(e.message));
    """, injectionTime: .atDocumentStart, forMainFrameOnly: false, in: .page)

    private func page(_ html: String) async -> (WKWebView, Loading) {
        let configuration = WKWebViewConfiguration()
        configuration.userContentController.addUserScript(Self.errors)
        WebNotifications.attach(to: configuration, alwaysDenies: false, profile: Profile.defaultID)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString(html, baseURL: URL(string: "https://example.com/"))
        }
        return (webView, loading)
    }

    /// A frame written with document.open() (Cloudflare's Turnstile does) gets a new document in the same window,
    /// and WebKit runs the script there again: it leaves what it set up alone instead of failing on it, which the
    /// diagnostics showed as "Script error." every time such a frame loaded.
    @Test func aFrameWrittenAgainKeepsNotificationsWithoutAnError() async throws {
        let (webView, _) = await page("""
        <iframe></iframe>
        <script>
          const doc = frames[0].document;
          doc.open(); doc.write('<p>written</p>'); doc.close();
        </script>
        """)
        let errors = try await webView.evaluateJavaScript("frames[0].__errors") as? [String]
        #expect(errors == [])
        let found = "(() => { const asked = { name: 'notification' }; frames[0].dispatchEvent(new frames[0].CustomEvent('\(PageCalls.event)', { detail: asked })); return typeof asked.found; })()"
        let kind = try await webView.evaluateJavaScript("typeof frames[0].Notification + ' ' + \(found)") as? String
        #expect(kind == "function function")
    }

    /// A page knows its own answer before scripts run, and nothing about other sites; answers stay in Zigzag's content world.
    @Test func aPageKnowsOnlyItsOwnAnswer() async throws {
        let decisions = ["https://example.com": true, "https://secret.example": true, "https://blocked.example": false]
        #expect(!WebNotifications.pageSource(alwaysDenies: false).contains("secret.example"))
        let configuration = WKWebViewConfiguration()
        let controller = configuration.userContentController
        controller.addUserScript(WKUserScript(source: WebNotifications.answerSource(decisions: decisions), injectionTime: .atDocumentStart,
                                              forMainFrameOnly: false, in: WebNotifications.world))
        controller.addUserScript(WKUserScript(source: WebNotifications.pageSource(alwaysDenies: false), injectionTime: .atDocumentStart,
                                              forMainFrameOnly: false, in: .page))
        controller.addScriptMessageHandler(WebNotifications.shared, contentWorld: .page, name: WebNotifications.messageName)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString("<script>window.first = Notification.permission;</script>", baseURL: URL(string: "https://example.com/"))
        }
        let seen = try await webView.evaluateJavaScript("[window.first, typeof window.__zigzagNotificationAnswers, document.documentElement.outerHTML.includes('secret')]") as? [Any]
        #expect(seen?[0] as? String == "granted")
        #expect(seen?[1] as? String == "undefined")
        #expect(seen?[2] as? Bool == false)
        withExtendedLifetime(loading) {}
    }

    /// Asking (`Notification.requestPermission()`) returns a promise instead of throwing, as app.zoom.us does on load (#551).
    @Test func askingReturnsAPromise() async throws {
        let configuration = WKWebViewConfiguration()
        WebNotifications.attach(to: configuration, alwaysDenies: false, profile: Profile.defaultID)
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 800, height: 600), configuration: configuration)
        let loading = Loading()
        webView.navigationDelegate = loading
        await withCheckedContinuation { done in
            loading.done = done
            webView.loadHTMLString("<title>page</title>", baseURL: URL(string: "https://example.com/"))
        }
        let asked = try await webView.callAsyncJavaScript("""
            try { return typeof Notification.requestPermission().then; } catch (e) { return e.message; }
            """, contentWorld: .page) as? String
        #expect(asked == "function")
        withExtendedLifetime(loading) {}
    }

    @Test func aOneDayGrantIsKnownAtLoadAndExpires() async throws {
        try await withIsolatedSitePermissions {
            let suite = "zigzag-web-notifications-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let was = SitePermissions.defaults
            SitePermissions.defaults = defaults
            defer {
                SitePermissions.defaults = was
                defaults.removeScratchSuite(suite)
            }
            let start = Date(timeIntervalSince1970: 1_800_000_000), origin = "https://example.com"
            SitePermissions.now = { start }
            #expect(SitePermissions.rememberTemporary("allow", subject: "notifications", origin: origin, profile: Profile.defaultID))
            #expect(SitePermissions.notificationDecisions(profile: Profile.defaultID)[origin] == true)
            let (webView, loading) = await page("<script>window.first = Notification.permission;</script>")
            let seen = try await webView.evaluateJavaScript("window.first") as? String
            #expect(seen == "granted")
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            SitePermissions.expireTemporaryGrants()
            #expect(SitePermissions.notificationDecisions(profile: Profile.defaultID)[origin] == nil)
            withExtendedLifetime(loading) {}
        }
    }

    private func withGrant(_ body: (Tab, WKWebView, String, Date) async throws -> Void) async throws {
        try await withIsolatedSitePermissions {
            let suite = "zigzag-notification-delivery-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            SitePermissions.defaults = defaults
            defer { defaults.removeScratchSuite(suite) }
            let start = Date(timeIntervalSince1970: 1_800_000_000)
            SitePermissions.now = { start }
            let site = "https://messages.example"
            let tab = Tab(url: nil, spaceID: UUID())
            let page = tab.ensureWebView()
            try #require(SitePermissions.rememberTemporary("allow", subject: "notifications", origin: site, profile: tab.profile.id))
            try await body(tab, page, site, start.addingTimeInterval(SitePermissions.temporaryLifetime))
        }
    }

    @Test(arguments: ["authorization", "icon", "submission"])
    func aGrantMustStillBeCurrentWhenTheNotificationArrives(stage: String) async throws {
        try await withGrant { tab, page, site, expiry in
            var removed: [String] = [], submitted: [String] = []
            let notifications = WebNotifications(withdraw: { removed += $0 })
            let delivered = await notifications.deliver(id: "1", tag: "", origin: site, tab: tab, webView: page, frame: nil,
                                                        authorize: {
                if stage == "authorization" { SitePermissions.now = { expiry } }
                return true
            }, content: {
                if stage == "icon" { SitePermissions.now = { expiry } }
                return UNMutableNotificationContent()
            }, submit: { request in
                submitted.append(request.identifier)
                if stage == "submission" { SitePermissions.now = { expiry } }
            })
            #expect(!delivered)
            #expect(submitted.count == (stage == "submission" ? 1 : 0))
            #expect(removed == submitted)
        }
    }

    @Test func aReplacedNotificationCannotClearItsSuccessor() async throws {
        try await withGrant { tab, page, site, _ in
            var removed: [String] = [], sent: [String] = []
            let notifications = WebNotifications(withdraw: { removed += $0 })
            let first = await notifications.deliver(id: "1", tag: "mail", origin: site, tab: tab, webView: page, frame: nil,
                                                    authorize: { true }, content: { UNMutableNotificationContent() }) { request in
                let second = await notifications.deliver(id: "2", tag: "mail", origin: site, tab: tab, webView: page, frame: nil,
                                                          authorize: { true }, content: { UNMutableNotificationContent() }) {
                    sent.append($0.identifier)
                }
                #expect(second)
                let attempt = try #require(request.content.userInfo["zigzagAttempt"] as? String)
                notifications.answered(key: request.identifier, dismissed: true, attempt: attempt)
                throw CancellationError()
            }
            #expect(!first)
            #expect(removed.isEmpty)
            notifications.removeAll(origin: site, profile: tab.profile.id)
            #expect(sent.count == 1 && removed == sent)
        }
    }

    @Test func aPrivateTabNeverStartsNotificationDelivery() async throws {
        try await withGrant { tab, _, site, _ in
            let privateTab = Tab(url: nil, spaceID: tab.spaceID)
            privateTab.privateStore = WKWebsiteDataStore.nonPersistent()
            let page = privateTab.ensureWebView()
            try #require(privateTab.profile.id == tab.profile.id)
            let notifications = WebNotifications(withdraw: { _ in Issue.record("Unexpected withdrawal") })
            let delivered = await notifications.deliver(id: "1", tag: "", origin: site, tab: privateTab, webView: page,
                                                        frame: nil, authorize: {
                Issue.record("A private tab asked macOS for notification access")
                return true
            }, content: { UNMutableNotificationContent() }, submit: { _ in Issue.record("Unexpected delivery") })
            #expect(!delivered)
        }
    }

    @Test func expiryWithdrawsNotificationsEvenAfterTheLastPageCloses() async throws {
        try await withGrant { tab, page, site, expiry in
            var withdrawn: [String] = [], sent: [String] = []
            let notifications = WebNotifications(withdraw: { withdrawn += $0 })
            let profile = tab.profile.id
            let shown = await notifications.deliver(id: "1", tag: "", origin: site, tab: tab, webView: page, frame: nil,
                                                    authorize: { true }, content: { UNMutableNotificationContent() }) {
                sent.append($0.identifier)
            }
            try #require(shown && sent.count == 1)
            LivePermissions.temporaryEnded(.notifications, origin: site, profile: UUID(), pages: [], notifications: notifications)
            LivePermissions.temporaryEnded(.notifications, origin: "https://other.example", profile: profile,
                                           pages: [], notifications: notifications)
            LivePermissions.temporaryEnded(.notifications, origin: site + "|embed:https://other.example", profile: profile,
                                           pages: [], notifications: notifications)
            LivePermissions.temporaryEnded(.camera, origin: site, profile: profile, pages: [], notifications: notifications)
            #expect(withdrawn.isEmpty)

            SitePermissions.now = { expiry }
            SitePermissions.expireTemporaryGrants()
            LivePermissions.temporaryEnded(.notifications, origin: site, profile: profile, pages: [], notifications: notifications)
            #expect(withdrawn == sent)
        }
    }

    @Test func launchWithdrawsNotificationsWhoseGrantExpiredWhileClosed() async throws {
        try await withGrant { tab, _, site, expiry in
            let profile = tab.profile.id
            let old = "\(UUID())|\(profile)|\(site)|tag:mail"
            let other = "\(UUID())|\(UUID())|\(site)|tag:mail"
            var withdrawn: [String] = []
            let notifications = WebNotifications(systemKeys: { [old, other] }, withdraw: { withdrawn += $0 })
            SitePermissions.now = { expiry }
            let token = LivePermissions.startTemporaryGrants(notifications: notifications)
            defer { token.cancel() }
            #expect(SitePermissions.temporaryKeys(for: .notifications, on: site, profile: profile, includeExpired: true).isEmpty)
            let deadline = Date().addingTimeInterval(1)
            while withdrawn.isEmpty, Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
            #expect(withdrawn == [old])
        }
    }

    @Test func revocationFindsNotificationsFromBeforeRestartOnlyForTheExactSiteAndProfile() async {
        let profile = UUID(), tab = UUID(), site = "https://messages.example"
        let target = "\(tab)|\(profile)|\(site)|tag:mail|today"
        let keys: Set<String> = [target, "\(tab)|\(UUID())|\(site)|id:1", "\(tab)|\(profile)|\(site):8443|id:2",
                                 "extension|\(profile)|\(site)|tag:mail", "\(tab)|tag:mail|\(profile)|\(site)|id:3"]
        var withdrawn: [String] = []
        let notifications = WebNotifications(systemKeys: { keys }, withdraw: { withdrawn += $0 })
        await notifications.removeAll(origin: site, profile: profile)?.value
        #expect(withdrawn == [target])
    }

    @Test func revocationAlsoWithdrawsNotificationsTrimmedFromTheClickHistory() async throws {
        try await withGrant { tab, page, site, _ in
            var visible: Set<String> = []
            let notifications = WebNotifications(systemKeys: { visible }, withdraw: { visible.subtract($0) })
            for index in 0...200 {
                let shown = await notifications.deliver(id: String(index), tag: "", origin: site, tab: tab, webView: page,
                                                        frame: nil, authorize: { true }, content: { UNMutableNotificationContent() }) {
                    visible.insert($0.identifier)
                }
                try #require(shown)
            }
            try #require(visible.count == 201)
            await notifications.removeAll(origin: site, profile: tab.profile.id)?.value
            #expect(visible.isEmpty)
        }
    }

    @Test func aReusedTagSurvivesAnOutstandingNotificationCenterLookup() async throws {
        try await withGrant { tab, page, site, _ in
            let profile = tab.profile.id
            var removed: [String] = [], replacement: String?
            weak var sender: WebNotifications?
            let notifications = WebNotifications(systemKeys: {
                guard let sender else { return [] }
                #expect(SitePermissions.rememberTemporary("allow", subject: "notifications", origin: site, profile: profile))
                let shown = await sender.deliver(id: "2", tag: "mail", origin: site, tab: tab, webView: page, frame: nil,
                                                        authorize: { true }, content: { UNMutableNotificationContent() }) {
                    replacement = $0.identifier
                }
                #expect(shown)
                return ["\(tab.id)|\(profile)|\(site)|tag:mail"]
            }, withdraw: { removed += $0 })
            sender = notifications
            SitePermissions.revokeTemporaryGrant(for: .notifications, origin: site, profile: profile)
            await notifications.removeAll(origin: site, profile: profile)?.value
            #expect(replacement == "\(tab.id)|\(profile)|\(site)|tag:mail")
            #expect(removed.isEmpty)
        }
    }

    @Test func aNewGrantDoesNotReviveARevokedNotification() async throws {
        try await withGrant { tab, page, site, _ in
            let notifications = WebNotifications(withdraw: { _ in Issue.record("Nothing has been submitted yet") })
            let profile = tab.profile.id
            let shown = await notifications.deliver(id: "1", tag: "", origin: site, tab: tab, webView: page, frame: nil,
                                                    authorize: { true }, content: {
                SitePermissions.revokeTemporaryGrant(for: .notifications, origin: site, profile: profile)
                LivePermissions.temporaryEnded(.notifications, origin: site, profile: profile, pages: [], notifications: notifications)
                #expect(SitePermissions.rememberTemporary("allow", subject: "notifications", origin: site, profile: profile))
                return UNMutableNotificationContent()
            }, submit: { _ in Issue.record("A revoked request reached macOS") })
            #expect(!shown)
        }
    }

    // MARK: macOS's own answer

    /// What System Settings › Notifications says of Zigzag, and what macOS's own question comes back with.
    private final class SystemAnswer {
        var status: UNAuthorizationStatus
        var allowsWhenAsked = false
        var asked = 0
        init(_ status: UNAuthorizationStatus) { self.status = status }

        func lets(_ notifications: WebNotifications) async -> Bool {
            await notifications.mayNotify(status: { status }, ask: { asked += 1; return allowsWhenAsked })
        }
    }

    /// macOS said no once, then Zigzag was turned on in System Settings: the next one shows, with no relaunch (#1057).
    @Test func turnedOnInSystemSettingsTheyShowAgain() async {
        let notifications = WebNotifications(), system = SystemAnswer(.denied)
        let refused = await system.lets(notifications)
        #expect(!refused)
        system.status = .authorized
        let allowed = await system.lets(notifications)
        #expect(allowed)
        system.status = .denied
        let offAgain = await system.lets(notifications)
        #expect(!offAgain)
        #expect(system.asked == 0)
    }

    /// The first one asks macOS, and shows once that's allowed.
    @Test func allowedWhenMacOSAsksTheyShow() async {
        let notifications = WebNotifications(), system = SystemAnswer(.notDetermined)
        system.allowsWhenAsked = true
        let allowed = await system.lets(notifications)
        #expect(allowed)
        #expect(system.asked == 1)
    }

    /// macOS's question put away without an answer isn't asked again for every message, and its answer counts once
    /// it's given (#1057).
    @Test func macOSAsksOnceUntilAnswered() async {
        let notifications = WebNotifications(), system = SystemAnswer(.notDetermined)
        for _ in 0..<2 {
            let shows = await system.lets(notifications)
            #expect(!shows)
        }
        #expect(system.asked == 1)
        system.status = .authorized
        let allowed = await system.lets(notifications)
        #expect(allowed)
        #expect(system.asked == 1)
    }

    // MARK: A click on one

    /// The notification of `tab`'s page clicked, or swiped away.
    private func answer(_ tab: Tab, dismissed: Bool = false) {
        WebNotifications.shared.answered(key: "\(tab.id.uuidString)|id:1", dismissed: dismissed)
    }

    private func inWindow(_ body: (BrowserWindowController, NSWindow) throws -> Void) throws {
        let controller = WindowManager.shared.newWindow(spaceID: Library.shared.spaces[0].id, showCommandBar: false, placement: .behind)
        defer { controller.window?.close() }
        try body(controller, #require(controller.window))
    }

    private let blank = URL(string: "about:blank")!

    @Test func aClickShowsTheTabInItsWindow() throws {
        try inWindow { controller, window in
            let tabs = controller.tabManager
            let tab = tabs.newTab(url: blank, spaceID: tabs.currentSpaceID)
            tabs.select(tabs.newTab(url: blank, spaceID: tabs.currentSpaceID))
            window.orderOut(nil)
            answer(tab)
            #expect(window.isVisible)
            #expect(tabs.selectedTab === tab)
        }
    }

    /// An installed app's window comes up for its own notification, not whichever window was last in front (#1057).
    @Test func aClickShowsTheInstalledAppsWindow() throws {
        let space = Library.shared.spaces[0].id
        let app = WebApp(id: UUID().uuidString, name: "Chat", url: blank, profileID: Library.shared.profileID(ofSpace: space),
                         spaceID: space, bundlePath: "/nonexistent/Chat.app", created: Date())
        WebAppWindowController.show(app)
        let controller = try #require(WebAppWindowController.controller(for: app.id))
        let window = try #require(controller.window)
        defer { window.close() }
        window.orderOut(nil)
        answer(controller.tab, dismissed: true)
        #expect(!window.isVisible)
        answer(controller.tab)
        #expect(window.isVisible)
    }

    /// So does Zigzag Mini, and the browser window under one that's in a page (#1057).
    @Test(arguments: [false, true]) func aClickShowsTheMini(docked: Bool) throws {
        try inWindow { controller, browser in
            let mini = MiniWindowController.open(fromPage: blank, configuration: nil, opener: nil, in: controller, dockedIn: docked ? controller : nil)
            defer { mini.window?.close() }
            #expect(mini.isDockedInPage == docked)
            let window = try docked ? browser : #require(mini.window)
            window.orderOut(nil)
            answer(mini.tab)
            #expect(window.isVisible)
        }
    }
}
