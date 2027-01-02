import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Clicked links to a site installed as an app (#1116): which links open in the app, the site's permission for them,
/// the prompt asking, and the setting that turns it on.
@MainActor
@Suite(.serialized)
struct InstalledAppLinkTests {
    private let profile = Profile.defaultID

    private func app(_ id: String, _ name: String, _ url: String, profile: UUID = Profile.defaultID) -> WebApp {
        WebApp(id: id, name: name, url: URL(string: url)!, profileID: profile, spaceID: profile, bundlePath: "/x.app", created: Date())
    }

    private func withDefaults(_ body: () async throws -> Void) async throws {
        try await withIsolatedSitePermissions {
            let siteSuite = "zigzag-installed-links-site-\(UUID().uuidString)"
            let linksSuite = "zigzag-installed-links-flag-\(UUID().uuidString)"
            let site = try #require(UserDefaults(suiteName: siteSuite))
            let links = try #require(UserDefaults(suiteName: linksSuite))
            let oldSite = SitePermissions.defaults, oldLinks = InstalledAppLinks.defaults
            SitePermissions.defaults = site
            InstalledAppLinks.defaults = links
            defer {
                SitePermissions.defaults = oldSite
                InstalledAppLinks.defaults = oldLinks
                site.removeScratchSuite(siteSuite)
                links.removeScratchSuite(linksSuite)
            }
            try await body()
        }
    }

    private func askRoute(_ app: WebApp, _ origin: String, tab: Tab, host: PromptHost?) async -> InstalledAppLinks.Outcome {
        await InstalledAppLinks.route(for: app, target: URL(string: "\(origin)/page")!,
                                      tab: tab, host: host, profile: app.profileID)
    }

    // MARK: Matching and eligibility

    @Test func matchingNeedsAnAvailableAppOnTheSameHostProfileAndPort() {
        let available: (WebApp) -> Bool = { _ in true }
        let example = app("aaaaaaaaaaaaaaaa", "Example", "https://example.com/")
        let www = app("bbbbbbbbbbbbbbbb", "WWW", "https://www.example.com/app")
        let ported = app("cccccccccccccccc", "Ported", "https://example.com:8443/")
        let http = app("dddddddddddddddd", "HTTP", "http://example.com:80/")
        let apps = [example, www, ported, http]
        func match(_ text: String, profile id: UUID = Profile.defaultID, apps: [WebApp] = apps,
                   available ready: @escaping (WebApp) -> Bool = available) -> WebApp? {
            InstalledAppLinks.matchedApp(for: URL(string: text)!, profile: id, apps: apps, available: ready)
        }
        // Case and one leading www. don't matter.
        #expect(match("https://example.com/page") == example)
        #expect(match("https://WWW.EXAMPLE.COM/page") == example)
        #expect(match("https://example.com/app/inner") == www)
        // A default port is the same as none; another port is another site and must match exactly.
        #expect(match("https://example.com:443/page") == example)
        #expect(match("https://example.com:8443/page") == ported)
        #expect(match("https://example.com:8444/page") == nil)
        #expect(InstalledAppLinks.matchedApp(for: URL(string: "https://example.com/page")!, profile: Profile.defaultID,
                                             apps: [ported], available: available) == nil)
        #expect(match("http://example.com/page") == http)
        #expect(match("http://example.com:80/page") == http)
        // Only on the app's own profile.
        #expect(match("https://example.com/page", profile: UUID()) == nil)
        // Only while its bundle is there.
        #expect(match("https://example.com/page", apps: [example], available: { _ in false }) == nil)
        // Only web addresses, and only apps installed from one.
        for text in ["mailto:someone@example.com", "file:///tmp/page.html", "about:blank", "javascript:void(0)"] {
            #expect(InstalledAppLinks.matchedApp(for: URL(string: text)!, profile: Profile.defaultID, apps: apps, available: available) == nil, "\(text)")
        }
        let odd = app("eeeeeeeeeeeeeeee", "Odd", "ftp://example.com/")
        #expect(match("https://example.com/page", apps: [odd]) == nil)
    }

    @Test func matchingChecksTheUrlBeforeLookingUpWhetherAnAppIsInstalled() {
        let example = app("aaaaaaaaaaaaaaaa", "Example", "https://example.com/")
        let docs = app("bbbbbbbbbbbbbbbb", "Docs", "https://example.com/docs")
        let other = app("cccccccccccccccc", "Other", "https://other.example/")
        var lookedUp: [String] = []
        let found = InstalledAppLinks.matchedApp(for: URL(string: "https://example.com/docs/page")!, profile: profile, apps: [other, docs, example],
                                                 available: { lookedUp.append($0.name); return true })
        #expect(found == docs)
        #expect(lookedUp == ["Docs", "Example"])
        lookedUp.removeAll()
        #expect(InstalledAppLinks.matchedApp(for: URL(string: "https://unrelated.example/page")!, profile: profile, apps: [other, docs, example],
                                             available: { lookedUp.append($0.name); return true }) == nil)
        #expect(lookedUp.isEmpty)
    }

    @Test func onlyAPlainLeftClickInABrowserTabToAnotherSiteIsEligible() {
        let available: (WebApp) -> Bool = { _ in true }
        let example = app("aaaaaaaaaaaaaaaa", "Example", "https://example.com/")
        let login = app("bbbbbbbbbbbbbbbb", "Login", "https://login.example.com/")
        let apps = [example, login]
        let source = URL(string: "https://source.example/")!, targetURL = URL(string: "https://example.com/page")!
        func target(_ url: URL = targetURL, from source: URL? = source, targetFrameIsMainFrame: Bool = true, isBrowserWindow: Bool = true,
                    isPrivate: Bool = false, navigationType: WKNavigationType = .linkActivated, modifiers: NSEvent.ModifierFlags = [],
                    buttonNumber: Int = 1, userInitiated: Bool = true, signsIn: Bool = false, hasPendingDisposition: Bool = false,
                    profile id: UUID = Profile.defaultID, enabled: Bool = true) -> WebApp? {
            InstalledAppLinks.target(for: url, from: source, targetFrameIsMainFrame: targetFrameIsMainFrame, isBrowserWindow: isBrowserWindow,
                                     isPrivate: isPrivate, navigationType: navigationType, modifiers: modifiers, buttonNumber: buttonNumber,
                                     userInitiated: userInitiated, signsIn: signsIn, hasPendingDisposition: hasPendingDisposition,
                                     profile: id, enabled: enabled, apps: apps, available: available)
        }
        #expect(target() == example)
        #expect(target(enabled: false) == nil)
        #expect(target(targetFrameIsMainFrame: false) == nil)
        #expect(target(isBrowserWindow: false) == nil)
        #expect(target(isPrivate: true) == nil)
        for type: WKNavigationType in [.other, .formSubmitted, .backForward, .reload, .formResubmitted] {
            #expect(target(navigationType: type) == nil, "\(type.rawValue)")
        }
        for modifiers: NSEvent.ModifierFlags in [.command, .shift, .option, .control] {
            #expect(target(modifiers: modifiers) == nil, "\(modifiers.rawValue)")
        }
        #expect(target(buttonNumber: 4) == nil)
        #expect(target(buttonNumber: 0) == nil)
        #expect(target(buttonNumber: 2) == nil)
        #expect(target(userInitiated: false) == nil)
        #expect(target(signsIn: true) == nil)
        #expect(target(hasPendingDisposition: true) == nil)
        // Same site stays in the browser.
        #expect(target(from: URL(string: "https://www.example.com/other")!) == nil)
        #expect(target(from: URL(string: "https://example.com/start")!) == nil)
        // With no page address yet, there's no site it's the same as.
        #expect(target(from: nil) == example)
        // A sign-in page stays in the browser.
        #expect(target(URL(string: "https://login.example.com/oauth")!) == nil)
        // An AI app's page isn't yours to leave.
        let library = Library.shared, hadHeadless = library.directory.headless != nil
        let headless = library.profileID(ofSpace: library.headlessSpace().id)
        defer {
            if !hadHeadless {
                _ = library.removeProfile(headless)
                library.finishedRemovingProfile(headless)
            }
        }
        let theirs = app("cccccccccccccccc", "Their App", "https://example.com/", profile: headless)
        #expect(InstalledAppLinks.target(for: targetURL, from: source, targetFrameIsMainFrame: true, isBrowserWindow: true, isPrivate: false,
                                         navigationType: .linkActivated, modifiers: [], buttonNumber: 1, userInitiated: true, signsIn: false,
                                         hasPendingDisposition: false, profile: headless, enabled: true, apps: [theirs], available: available) == nil)
    }

    @Test func theLongestMatchingPathWinsAndTiesBreakByName() {
        let available: (WebApp) -> Bool = { _ in true }
        let root = app("1111111111111111", "Root", "https://example.com/")
        let docs = app("2222222222222222", "Docs", "https://example.com/docs")
        let api = app("3333333333333333", "API", "https://example.com/docs/api")
        let apps = [api, root, docs]
        func match(_ path: String, apps: [WebApp] = apps) -> WebApp? {
            InstalledAppLinks.matchedApp(for: URL(string: "https://example.com\(path)")!, profile: profile, apps: apps, available: available)
        }
        #expect(match("/docs/api/v1") == api)
        #expect(match("/docs/api") == api)
        #expect(match("/docs/intro") == docs)
        #expect(match("/docs") == docs)
        // A path is a whole piece: /docs is not a prefix of /docs2.
        #expect(match("/docs2") == root)
        #expect(match("/") == root)
        #expect(match("/docs?tab=1") == docs)
        #expect(match("/docs#top") == docs)
        // The same path on two apps: the address, then the name, then the id.
        let bare = app("4444444444444444", "News", "https://example.com/news")
        let www = app("5555555555555555", "News", "https://www.example.com/news")
        #expect(match("/news/1", apps: [www, bare]) == bare)
        let zed = app("6666666666666666", "Zed", "https://example.com/store")
        let amy = app("7777777777777777", "Amy", "https://example.com/store")
        #expect(match("/store/1", apps: [zed, amy]) == amy)
        let later = app("9999999999999999", "Amy", "https://example.com/store")
        #expect(match("/store/1", apps: [later, amy]) == amy)
    }

    // MARK: Permission and prompt

    @Test func theInstalledAppPermissionOffersAskAllowAndBlockOnly() async throws {
        try await withDefaults {
            let permission = SitePermission.installedApp
            #expect(SitePermission(rawValue: "installedApp") == .installedApp)
            #expect(permission.kinds == ["installedApp"])
            #expect(permission.primaryKind == "installedApp")
            #expect(PermissionSubject.installedApp == "installedApp")
            #expect(permission.title == "Open in installed app")
            #expect(permission.choices == [.ask, .allow, .block])
            #expect(permission.rowChoices() == [.ask, .allow, .block])
            #expect(!permission.supportsOneDay)
            #expect(!permission.inPrivate)
            #expect(!LivePermissions.cutsLive(.installedApp))
            #expect(PermissionToast.symbol(PermissionSubject.installedApp) == "arrow.up.forward.app")

            let origin = "https://installed.example"
            SitePermissions.noteAsked(permission, origin: origin, isPrivate: false, profile: profile)
            #expect(SitePermissions.shown(origin: origin, isPrivate: false, profile: profile) == [.installedApp])
            #expect(SitePermissions.shown(origin: origin, isPrivate: true, profile: profile).isEmpty)
            SitePermissions.setChoice(.allow, for: permission, origin: origin, profile: profile)
            #expect(SitePermissions.choice(permission, origin: origin, profile: profile) == .allow)
            #expect(SitePermissions.actions(origin: origin, profile: profile) == ["installedApp": "allow"])
            #expect(SitePermissions.rows(origin: origin, recentlyChanged: [], profile: profile) == [.installedApp])
            SitePermissions.setChoice(.block, for: permission, origin: origin, profile: profile)
            #expect(SitePermissions.choice(permission, origin: origin, profile: profile) == .block)
            SitePermissions.setChoice(.ask, for: permission, origin: origin, profile: profile)
            #expect(SitePermissions.choice(permission, origin: origin, profile: profile) == .ask)
            #expect(!SitePermissions.hasDecision(permission, origin: origin, profile: profile))
            #expect(SitePermissions.actions(origin: origin, profile: profile).isEmpty)
        }
    }

    @Test func siteControlsAndSettingsShareTheInstalledAppChoice() async throws {
        try await withDefaults {
            let origin = "https://installed-row.example"
            SitePermissions.setChoice(.allow, for: .installedApp, origin: origin, profile: profile)
            #expect(SitePermissions.shown(origin: origin, isPrivate: false, profile: profile) == [.installedApp])
            #expect(SitePermissions.choices(origin: origin, profile: profile) == ["installedApp": true])
            let settings = SettingsView(pane: .privacy)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            settings.debugReadNow()
            #expect(settings.debugSiteRows.contains("installed-row.example"))
            #expect(settings.debugSiteRows.contains("Open in installed app: Allow"))
            settings.debugChooseSitePermission("Open in installed app", "Block")
            #expect(SitePermissions.choice(.installedApp, origin: origin, profile: profile) == .block)
            #expect(settings.debugSiteRows.contains("Open in installed app: Block"))
            settings.debugChooseSitePermission("Open in installed app", "Allow")
            #expect(SitePermissions.choice(.installedApp, origin: origin, profile: profile) == .allow)
            SitePermissions.setChoice(.block, for: .installedApp, origin: origin, profile: profile)
            #expect(settings.debugSiteRows.contains("Open in installed app: Block"))
        }
    }

    @Test func aFirstClickAsksToOpenInTheAppAndCanBeRemembered() async throws {
        try await withDefaults {
            let origin = "https://example.com"
            let example = app("aaaaaaaaaaaaaaaa", "Example", origin + "/")
            let tab = Tab(url: URL(string: origin), spaceID: UUID())
            let host = PromptTestHost(tab: tab)
            defer { host.close() }
            let asked = Task { await askRoute(example, origin, tab: tab, host: host) }
            #expect(await promptWaitForShowing(in: host))
            #expect(PermissionPrompt.debugShowing(in: host) == "Open in Example? example.com")
            #expect(PermissionPrompt.debugButtons(in: host) == ["Don’t Allow", "Open in Example"])
            #expect(PermissionPrompt.debugScopeTitles(in: host) == ["This time", "Always on this site"])
            #expect(PermissionPrompt.debugSelectedScope(in: host) == .site)
            #expect(!PermissionPrompt.debugRememberVisible(in: host))
            try await Task.sleep(for: .milliseconds(600))
            let pressed = PermissionPrompt.debugPress("Open in Example", in: host)
            #expect(pressed?.action == "allow")
            #expect(pressed?.scope == .site)
            #expect(pressed?.remember == true)
            #expect(await asked.value == .open)
            #expect(SitePermissions.action(PermissionSubject.installedApp, origin: origin, profile: profile) == "allow")
            #expect(SitePermissions.choice(.installedApp, origin: origin, profile: profile) == .allow)
        }
    }

    @Test func denyStaysInTheBrowserWhileDismissingCancelsTheClick() async throws {
        try await withDefaults {
            let origin = "https://deny.example"
            let denyApp = app("aaaaaaaaaaaaaaaa", "Deny", origin + "/")
            let tab = Tab(url: URL(string: origin), spaceID: UUID())
            let host = PromptTestHost(tab: tab)
            defer { host.close() }
            let denied = Task { await askRoute(denyApp, origin, tab: tab, host: host) }
            #expect(await promptWaitForShowing(in: host))
            #expect(PermissionPrompt.debugSelectScope(.page, in: host))
            #expect(PermissionPrompt.debugPress("Don’t Allow", in: host)?.action == "deny")
            #expect(await denied.value == .stay)
            #expect(SitePermissions.action(PermissionSubject.installedApp, origin: origin, profile: profile) == nil)
            #expect(tab.permissionAnswers.action(key: origin, kind: PermissionSubject.installedApp) == nil)

            let again = Tab(url: URL(string: origin), spaceID: UUID())
            let dismissHost = PromptTestHost(tab: again)
            defer { dismissHost.close() }
            let dismissed = Task { await askRoute(denyApp, origin, tab: again, host: dismissHost) }
            #expect(await promptWaitForShowing(in: dismissHost))
            #expect(PermissionPrompt.debugFinish(nil, in: dismissHost) == nil)
            #expect(await dismissed.value == .cancel)
            #expect(SitePermissions.action(PermissionSubject.installedApp, origin: origin, profile: profile) == nil)
            #expect(again.permissionAnswers.action(key: origin, kind: PermissionSubject.installedApp) == nil)

            // Always deny (the default scope) keeps the site in the browser, now and next time.
            let keptOrigin = "https://always-deny.example"
            let keptApp = app("bbbbbbbbbbbbbbbb", "Kept", keptOrigin + "/")
            let first = Tab(url: URL(string: keptOrigin), spaceID: UUID())
            let keptHost = PromptTestHost(tab: first)
            defer { keptHost.close() }
            let always = Task { await askRoute(keptApp, keptOrigin, tab: first, host: keptHost) }
            #expect(await promptWaitForShowing(in: keptHost))
            #expect(PermissionPrompt.debugPress("Don’t Allow", in: keptHost)?.scope == .site)
            #expect(await always.value == .stay)
            #expect(SitePermissions.action(PermissionSubject.installedApp, origin: keptOrigin, profile: profile) == "deny")
            let next = Tab(url: URL(string: keptOrigin), spaceID: UUID())
            #expect(await askRoute(keptApp, keptOrigin, tab: next, host: nil) == .stay)
        }
    }

    @Test func thisTimeOpensOnlyOneOfTwoPendingLinks() async throws {
        try await withDefaults {
            let origin = "https://example.com"
            let example = app("aaaaaaaaaaaaaaaa", "Example", origin + "/")
            let tab = Tab(url: URL(string: "https://source.example/"), spaceID: UUID())
            let host = PromptTestHost(tab: tab)
            defer { host.close() }
            let first = Task { await askRoute(example, origin, tab: tab, host: host) }
            try #require(await promptWaitForShowing(in: host))
            let second = Task { await askRoute(example, origin, tab: tab, host: host) }
            for _ in 0..<250 where PermissionPrompt.questionsWaiting(in: host) < 2 {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(PermissionPrompt.questionsWaiting(in: host) == 2)
            PermissionPrompt.debugFinish(PermissionAnswer(action: "allow", remember: false, scope: .page), in: host)
            #expect(await first.value == .open)
            try #require(await promptWaitForShowing(in: host))
            PermissionPrompt.debugFinish(nil, in: host)
            #expect(await second.value == .cancel)
            #expect(SitePermissions.action(PermissionSubject.installedApp, origin: origin, profile: profile) == nil)
        }
    }

    @Test func thisTimeAppliesWithoutSiteMemoryAndAlwaysKeepsPerSiteAndProfile() async throws {
        try await withDefaults {
            let origin = "https://example.com"
            let example = app("aaaaaaaaaaaaaaaa", "Example", origin + "/")
            let otherProfile = UUID()

            // This time opens the page in the app for one click, keeps nothing for the site or page, and the next click
            // on the same unchanged page asks again.
            let first = Tab(url: URL(string: origin), spaceID: UUID())
            let firstHost = PromptTestHost(tab: first)
            defer { firstHost.close() }
            let one = Task { await askRoute(example, origin, tab: first, host: firstHost) }
            #expect(await promptWaitForShowing(in: firstHost))
            #expect(PermissionPrompt.debugSelectScope(.page, in: firstHost))
            try await Task.sleep(for: .milliseconds(600))
            #expect(PermissionPrompt.debugPress("Open in Example", in: firstHost)?.scope == .page)
            #expect(await one.value == .open)
            #expect(SitePermissions.action(PermissionSubject.installedApp, origin: origin, profile: profile) == nil)
            #expect(first.permissionAnswers.action(key: origin, kind: PermissionSubject.installedApp) == nil)

            let secondHost = PromptTestHost(tab: first)
            defer { secondHost.close() }
            let two = Task { await askRoute(example, origin, tab: first, host: secondHost) }
            #expect(await promptWaitForShowing(in: secondHost))
            #expect(PermissionPrompt.debugFinish(nil, in: secondHost) == nil)
            #expect(await two.value == .cancel)

            // Always keeps it for the destination site on this profile only.
            let third = Tab(url: URL(string: origin), spaceID: UUID())
            let thirdHost = PromptTestHost(tab: third)
            defer { thirdHost.close() }
            let always = Task { await askRoute(example, origin, tab: third, host: thirdHost) }
            #expect(await promptWaitForShowing(in: thirdHost))
            #expect(PermissionPrompt.debugSelectedScope(in: thirdHost) == .site)
            try await Task.sleep(for: .milliseconds(600))
            #expect(PermissionPrompt.debugPress("Open in Example", in: thirdHost)?.scope == .site)
            #expect(await always.value == .open)
            #expect(SitePermissions.action(PermissionSubject.installedApp, origin: origin, profile: profile) == "allow")
            #expect(SitePermissions.choice(.installedApp, origin: origin, profile: profile) == .allow)
            let fourth = Tab(url: URL(string: origin), spaceID: UUID())
            #expect(await askRoute(example, origin, tab: fourth, host: nil) == .open)
            #expect(SitePermissions.action(PermissionSubject.installedApp, origin: origin, profile: otherProfile) == nil)
            #expect(SitePermissions.action(PermissionSubject.installedApp, origin: "https://other.example", profile: profile) == nil)
            #expect(SitePermissions.choice(.installedApp, origin: origin, profile: otherProfile) == .ask)
            #expect(SitePermissions.choice(.installedApp, origin: origin, profile: profile) == .allow)

            // Ask forgets the kept choice and the next click asks again.
            SitePermissions.setChoice(.ask, for: .installedApp, origin: origin, profile: profile)
            #expect(SitePermissions.action(PermissionSubject.installedApp, origin: origin, profile: profile) == nil)
            #expect(await askRoute(example, origin, tab: fourth, host: nil) == .stay)
            let fifth = Tab(url: URL(string: origin), spaceID: UUID())
            let fifthHost = PromptTestHost(tab: fifth)
            defer { fifthHost.close() }
            let again = Task { await askRoute(example, origin, tab: fifth, host: fifthHost) }
            #expect(await promptWaitForShowing(in: fifthHost))
            #expect(PermissionPrompt.debugFinish(nil, in: fifthHost) == nil)
            #expect(await again.value == .cancel)
        }
    }

    // MARK: Settings

    @Test func optInIsOffUntilChosenAndAlwaysShownInSettings() async throws {
        try await withDefaults {
            #expect(!InstalledAppLinks.isEnabled)
            let title = "Open clicked links in installed apps"
            let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 1040, height: 776), styleMask: [.borderless],
                                  backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let settings = SettingsView(pane: .general)
            window.contentView = settings
            settings.debugReadNow()
            #expect(settings.debugHeadings(of: .general).contains("Installed Apps"))
            #expect(settings.debugFound.contains(title))
            let row = try #require(settings.debugInstalledAppLinksRow)
            #expect(row.debugTitle == title)
            #expect(row.detailText == "Links you click open in the site’s installed app after you allow it. Private windows and new tabs stay in Zigzag.")
            let toggle = settings.debugInstalledAppLinksToggle
            #expect(!toggle.isOn)
            #expect(toggle.accessibilityPerformPress())
            #expect(InstalledAppLinks.isEnabled)
            #expect(toggle.isOn)

            let reopened = SettingsView(pane: .general)
            reopened.debugReadNow()
            #expect(reopened.debugInstalledAppLinksToggle.isOn)

            // A change made in another window shows once this window is in front again.
            InstalledAppLinks.isEnabled = false
            NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            #expect(!toggle.isOn)
            #expect(!InstalledAppLinks.isEnabled)

            for words in ["web app", "dock", "clicked link", "install application"] {
                settings.debugFind(words)
                #expect(settings.debugFound.contains(title), "“\(words)” should find \(title)")
            }
            #expect(ZigzagBackup.settingKeys.contains(InstalledAppLinks.defaultsKey))
            #expect(!SyncPreferences.owner(InstalledAppLinks.defaultsKey).carried)
        }
    }
}
