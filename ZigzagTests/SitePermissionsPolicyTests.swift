import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

private actor SitePermissionsIsolationGate {
    private var held = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func acquire() async {
        if !held {
            held = true
            return
        }
        await withCheckedContinuation { waiting.append($0) }
    }

    func release() {
        if waiting.isEmpty { held = false }
        else { waiting.removeFirst().resume() }
    }
}

private let sitePermissionsIsolationGate = SitePermissionsIsolationGate()

/// Serializes async tests that touch the shared permission clock or defaults, restoring both when done.
func withIsolatedSitePermissions<T>(_ body: () async throws -> T) async rethrows -> T {
    await sitePermissionsIsolationGate.acquire()
    let beforeDefaults = SitePermissions.defaults
    let beforeNow = SitePermissions.now
    defer {
        SitePermissions.defaults = beforeDefaults
        SitePermissions.now = beforeNow
        Task { await sitePermissionsIsolationGate.release() }
    }
    return try await body()
}

@Suite(.serialized) struct SitePermissionsPolicyTests {
    private func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let suite = "SitePermissionsPolicyTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = before
            defaults.removeScratchSuite(suite)
        }
        try body(defaults)
    }

    /// Async variant.
    private func withDefaultsAsync(_ body: () async throws -> Void) async throws {
        try await withIsolatedSitePermissions {
            let suite = "SitePermissionsPolicyTests-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let before = SitePermissions.defaults
            SitePermissions.defaults = defaults
            defer {
                SitePermissions.defaults = before
                defaults.removeScratchSuite(suite)
            }
            try await body()
        }
    }

    @Test func remembersAnActionPerSubjectAndOrigin() throws {
        try withDefaults { _ in
            SitePermissions.remember("mini", subject: PermissionSubject.popups, origin: "https://example.com", profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://example.com", profile: Profile.defaultID) == "mini")
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://other.com", profile: Profile.defaultID) == nil)
        }
    }

    @Test func forgetForgetsOnlyThatSubject() throws {
        try withDefaults { _ in
            SitePermissions.remember("deny", subject: PermissionSubject.location, origin: "https://example.com", profile: Profile.defaultID)
            SitePermissions.remember("allow", subject: PermissionSubject.notifications, origin: "https://example.com", profile: Profile.defaultID)
            SitePermissions.remember(nil, subject: PermissionSubject.location, origin: "https://example.com", profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.location, origin: "https://example.com", profile: Profile.defaultID) == nil)
            #expect(SitePermissions.action(PermissionSubject.notifications, origin: "https://example.com", profile: Profile.defaultID) == "allow")
        }
    }

    /// The tab sleep check asks about every tab's site: read once for the pass, the answers are the same and the
    /// pass doesn't read the whole store again for each tab. Counted, not timed: per-profile stores add one lookup per
    /// tab, which says nothing about how many times the store was read, and a wall-clock ratio only says how fast this
    /// machine's debug build is.
    @MainActor @Test func aPassOverEveryTabReadsTheStoreOnce() throws {
        let suite = "SitePermissionsPolicyTests-\(UUID().uuidString)"
        let defaults = try #require(CountingDefaults(suiteName: suite))
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = before
            defaults.removeScratchSuite(suite)
        }
        do {
            // 500 kept answers, as a long-used profile has, and 300 tabs.
            var simple: [String: Bool] = [:], rich: [String: String] = [:]
            for i in 0..<400 { simple["https://site\(i).com|\(i % 2 == 0 ? PermissionSubject.notifications : PermissionSubject.location)"] = i % 3 == 0 }
            for i in 0..<100 { rich["https://site\(i).com|\(PermissionSubject.popups)"] = "mini" }
            defaults.set(simple, forKey: "SitePermissions")
            defaults.set(rich, forKey: "SitePermissionActions")
            let origins = (0..<300).map { "https://site\($0).com" }
            func pass() -> [Bool?] { origins.map { SitePermissions.notifications(origin: $0, profile: Profile.defaultID) } }
            let start = defaults.reads
            let each = pass()
            // Outside a pass the profile's merged store is cached (#778): its three keys are read once, not per tab.
            #expect(defaults.reads - start <= 3)
            let readOnceFrom = defaults.reads
            let once = SitePermissions.reading { pass() }
            #expect(each == once)
            #expect(defaults.reads == readOnceFrom, "a pass reads the store once, not for each tab")
            // A change made during the pass is seen in it, and stays after it.
            SitePermissions.reading {
                SitePermissions.setNotifications(true, origin: "https://new.com", profile: Profile.defaultID)
                #expect(SitePermissions.notifications(origin: "https://new.com", profile: Profile.defaultID) == true)
            }
            #expect(SitePermissions.notifications(origin: "https://new.com", profile: Profile.defaultID) == true)
            // After the pass, a change made elsewhere is read again.
            defaults.set(["https://later.com|\(PermissionSubject.notifications)": true], forKey: "SitePermissions")
            #expect(SitePermissions.notifications(origin: "https://later.com", profile: Profile.defaultID) == true)
        }
    }

    /// Checking sites again and again reads the kept answers once, and a write made elsewhere is still seen.
    @MainActor @Test func repeatedChecksReadTheStoreOnceUntilItChanges() throws {
        let suite = "SitePermissionsPolicyTests-\(UUID().uuidString)"
        let defaults = try #require(CountingDefaults(suiteName: suite))
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = before
            defaults.removeScratchSuite(suite)
        }
        SitePermissions.setNotifications(true, origin: "https://a.com", profile: Profile.defaultID)
        #expect(SitePermissions.notifications(origin: "https://a.com", profile: Profile.defaultID) == true)
        let reads = defaults.reads
        for _ in 0..<10 { #expect(SitePermissions.notifications(origin: "https://a.com", profile: Profile.defaultID) == true) }
        #expect(defaults.reads == reads)
        defaults.set(["https://b.com|\(PermissionSubject.notifications)": false], forKey: "SitePermissions")
        #expect(SitePermissions.notifications(origin: "https://b.com", profile: Profile.defaultID) == false)
        #expect(SitePermissions.notifications(origin: "https://a.com", profile: Profile.defaultID) == nil)
    }

    /// Reset all clears both stores, including destinations.
    @Test func forgetAllClearsBothStores() throws {
        try withDefaults { defaults in
            SitePermissions.remember("deny", subject: PermissionSubject.location, origin: "https://example.com", profile: Profile.defaultID)
            SitePermissions.remember("mini", subject: PermissionSubject.popups, origin: "https://example.com", profile: Profile.defaultID)
            SitePermissions.forgetAll(profile: Profile.defaultID)
            #expect(defaults.dictionary(forKey: "SitePermissions") == nil)
            #expect(defaults.dictionary(forKey: "SitePermissionActions") == nil)
            #expect(SitePermissions.action(PermissionSubject.location, origin: "https://example.com", profile: Profile.defaultID) == nil)
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://example.com", profile: Profile.defaultID) == nil)
        }
    }

    @Test func migratesOldBoolsOnce() throws {
        try withDefaults { defaults in
            defaults.set(["https://example.com|camera": true, "https://example.com|popups": false,
                          "https://example.com|app:zoommtg": true], forKey: "SitePermissions")
            SitePermissions.migrateAnswersToActions(profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.media(.camera), origin: "https://example.com", profile: Profile.defaultID) == "allow")
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://example.com", profile: Profile.defaultID) == "deny")
            #expect(SitePermissions.action(PermissionSubject.app("zoommtg"), origin: "https://example.com", profile: Profile.defaultID) == "allow")
        }
    }

    @Test func siteWideAppDenyWinsOverAPerAppAllow() throws {
        try withDefaults { _ in
            SitePermissions.remember("allow", subject: PermissionSubject.app("zoommtg"), origin: "https://example.com", profile: Profile.defaultID)
            SitePermissions.remember("deny", subject: PermissionSubject.apps, origin: "https://example.com", profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.app("zoommtg"), origin: "https://example.com", profile: Profile.defaultID) == "deny")
        }
    }

    @Test func aPerAppDenyBlocksOnlyThatApp() throws {
        try withDefaults { _ in
            SitePermissions.remember("deny", subject: PermissionSubject.app("zoommtg"), origin: "https://example.com", profile: Profile.defaultID)
            #expect(SitePermissions.appDecision(origin: "https://example.com", scheme: "zoommtg", profile: Profile.defaultID) == false)
            #expect(SitePermissions.appDecision(origin: "https://example.com", scheme: "itms-apps", profile: Profile.defaultID) == nil)
        }
    }

    @Test func alwaysStoresAndThisTimeDoesNot() throws {
        try withDefaults { _ in
            let remember = SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: true),
                                                          subject: PermissionSubject.location, origin: "https://a.com",
                                                          tab: nil, isPrivate: false, profile: Profile.defaultID)
            #expect(remember == true)
            #expect(SitePermissions.action(PermissionSubject.location, origin: "https://a.com", profile: Profile.defaultID) == "allow")
            _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "deny", remember: false),
                                               subject: PermissionSubject.notifications, origin: "https://b.com",
                                               tab: nil, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.notifications, origin: "https://b.com", profile: Profile.defaultID) == nil)
        }
    }

    /// "This time" holds for the asking page; private tabs keep nothing even if the caller doesn't say private.
    @Test func thisTimeHoldsForThePageAndAPrivateTabKeepsNothing() throws {
        try withDefaults { _ in
            let tab = Tab(url: URL(string: "https://a.com"), spaceID: UUID())
            _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "screen", remember: false),
                                               subject: PermissionSubject.screen, origin: "https://a.com",
                                               tab: tab, isPrivate: false, profile: Profile.defaultID)
            #expect(tab.permissionAnswers.action(key: "https://a.com", kind: PermissionSubject.screen) == "screen")
            #expect(SitePermissions.action(PermissionSubject.screen, origin: "https://a.com", profile: Profile.defaultID) == nil)

            let privateTab = Tab(url: URL(string: "https://a.com"), spaceID: UUID())
            privateTab.privateStore = WKWebsiteDataStore.nonPersistent()
            _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: true),
                                               subject: PermissionSubject.location, origin: "https://a.com",
                                               tab: privateTab, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.location, origin: "https://a.com", profile: Profile.defaultID) == nil)
            #expect(privateTab.permissionAnswers.answer(key: "https://a.com", kind: "location") == true)
        }
    }

    // MARK: Downloads: whether a site may save files at all

    /// Asking before downloads is off by default, like Chrome and Arc.
    @Test func askingBeforeADownloadIsOffByDefault() throws {
        #expect(!SitePermissions.asksBeforeDownloadsByDefault)
        try withDefaults { _ in
            #expect(!SitePermissions.asksBeforeDownloads)
        }
    }

    /// With asking off, unanswered sites download as before; a stored Block still wins, and turning asking on asks again.
    @Test func aTurnedOffSettingAnswersYesWithoutAsking() async throws {
        try await withDefaultsAsync {
            SitePermissions.asksBeforeDownloads = false
            #expect(SitePermissions.downloads(origin: "https://files.example", profile: Profile.defaultID) == nil)
            #expect(await SitePermissions.downloadsAllowed(origin: "https://files.example", window: nil, isPrivate: false, tab: nil, profile: Profile.defaultID))

            // Asking on asks again regardless of the default.
            SitePermissions.asksBeforeDownloads = true
            #expect(await !SitePermissions.downloadsAllowed(origin: "https://files.example", window: nil, isPrivate: false, tab: nil, profile: Profile.defaultID))
        }
    }

    /// A page without a site (about:blank popup) downloads as before with asking off; with it on it's refused. Local files always save.
    @Test func aPageWithoutASiteSavesAsBeforeWithAskingOff() throws {
        try withDefaults { _ in
            SitePermissions.asksBeforeDownloads = false
            #expect(SitePermissions.pageWithoutSiteMayDownload(isFile: false))
            #expect(SitePermissions.pageWithoutSiteMayDownload(isFile: true))
            SitePermissions.asksBeforeDownloads = true
            #expect(!SitePermissions.pageWithoutSiteMayDownload(isFile: false))
            #expect(SitePermissions.pageWithoutSiteMayDownload(isFile: true))
        }
    }

    /// Asking on: the first download asks and the Allow is kept, so the next one doesn't.
    @Test func askingOnceKeepsTheAnswerForTheSite() async throws {
        try await withDefaultsAsync {
            let origin = "https://files.example"
            SitePermissions.asksBeforeDownloads = true
            #expect(SitePermissions.asksBeforeDownloads)
            #expect(SitePermissions.downloads(origin: origin, profile: Profile.defaultID) == nil)
            _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: true),
                                               subject: PermissionSubject.downloads, origin: origin,
                                               tab: nil, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.downloads(origin: origin, profile: Profile.defaultID) == true)
            #expect(await SitePermissions.downloadsAllowed(origin: origin, window: nil, isPrivate: false, tab: nil, profile: Profile.defaultID))
        }
    }

    /// A stored site Block, or a page "This time" block, refuses even with asking off.
    @Test func aStoredBlockWinsWithTheSettingOff() async throws {
        try await withDefaultsAsync {
            SitePermissions.asksBeforeDownloads = false
            SitePermissions.remember("deny", subject: PermissionSubject.downloads, origin: "https://files.example", profile: Profile.defaultID)
            #expect(await !SitePermissions.downloadsAllowed(origin: "https://files.example", window: nil, isPrivate: false, tab: nil, profile: Profile.defaultID))

            let tab = Tab(url: URL(string: "https://page.example"), spaceID: UUID())
            tab.permissionAnswers.note("deny", key: "https://page.example", kind: PermissionSubject.downloads)
            #expect(await !SitePermissions.downloadsAllowed(origin: "https://page.example", window: nil, isPrivate: false, tab: tab, profile: Profile.defaultID))
        }
    }

    /// Page-started downloads go through the flow policy, never the site question; the permission layer allows them without a card unless the site is blocked.
    @MainActor @Test func aPageStartedDownloadNeverAsks() async throws {
        try await withDefaultsAsync {
            for asking in [true, false] {
                SitePermissions.asksBeforeDownloads = asking
                let policy = DownloadPolicy()
                let now = Date()
                #expect(policy.decide(shouldDownload: true, clicked: false, isMainFrame: true, now: now) == .download)
                #expect(policy.decide(shouldDownload: true, clicked: false, isMainFrame: true,
                                      now: now.addingTimeInterval(1)) == .cancel)
            }

            let origin = "https://page.example"
            #expect(await SitePermissions.downloadsAllowed(origin: origin, window: nil, isPrivate: false, tab: nil,
                                                           asking: false, profile: Profile.defaultID))
            SitePermissions.remember("deny", subject: PermissionSubject.downloads, origin: origin, profile: Profile.defaultID)
            #expect(await !SitePermissions.downloadsAllowed(origin: origin, window: nil, isPrivate: false, tab: nil,
                                                            asking: false, profile: Profile.defaultID))
        }
    }

    /// A stored download answer is used without asking.
    @Test func aStoredDownloadAnswerIsUsedWithoutAskingAnything() async throws {
        try await withDefaultsAsync {
            // Asking on: unanswered sites would be refused, so stored answers decide.
            SitePermissions.asksBeforeDownloads = true
            SitePermissions.remember("allow", subject: PermissionSubject.downloads, origin: "https://files.example", profile: Profile.defaultID)
            #expect(SitePermissions.downloads(origin: "https://files.example", profile: Profile.defaultID) == true)
            #expect(await SitePermissions.downloadsAllowed(origin: "https://files.example", window: nil, isPrivate: false, tab: nil, profile: Profile.defaultID))

            SitePermissions.remember("deny", subject: PermissionSubject.downloads, origin: "https://files.example", profile: Profile.defaultID)
            #expect(SitePermissions.downloads(origin: "https://files.example", profile: Profile.defaultID) == false)
            #expect(await !SitePermissions.downloadsAllowed(origin: "https://files.example", window: nil, isPrivate: false, tab: nil, profile: Profile.defaultID))

            // Unanswered with nowhere to ask: refused, not saved silently.
            #expect(SitePermissions.downloads(origin: "https://other.example", profile: Profile.defaultID) == nil)
            #expect(await !SitePermissions.downloadsAllowed(origin: "https://other.example", window: nil, isPrivate: false, tab: nil, profile: Profile.defaultID))
        }
    }

    /// "This time" belongs to the page; another tab is asked.
    @Test func thisTimeDownloadAnswerHoldsForThePageNotTheSite() throws {
        try withDefaults { _ in
            let tab = Tab(url: URL(string: "https://files.example"), spaceID: UUID())
            _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: false),
                                               subject: PermissionSubject.downloads, origin: "https://files.example",
                                               tab: tab, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.downloads(origin: "https://files.example", tab: tab, profile: Profile.defaultID) == true)
            #expect(SitePermissions.action(PermissionSubject.downloads, origin: "https://files.example", profile: Profile.defaultID) == nil)
            #expect(SitePermissions.downloads(origin: "https://files.example", profile: Profile.defaultID) == nil)
        }
    }

    /// Allow Once on a blocked download's notice is kept for the page, like "This time", never for the site.
    @Test func allowOnceOnANoticeHoldsForThePage() throws {
        try withDefaults { _ in
            let tab = Tab(url: URL(string: "https://files.example"), spaceID: UUID())
            _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "deny", remember: false),
                                               subject: PermissionSubject.downloads, origin: "https://files.example",
                                               tab: tab, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.downloads(origin: "https://files.example", tab: tab, profile: Profile.defaultID) == false)

            SitePermissions.allowThisDownload(origin: "https://files.example", tab: tab)
            #expect(SitePermissions.downloads(origin: "https://files.example", tab: tab, profile: Profile.defaultID) == true)
            #expect(SitePermissions.action(PermissionSubject.downloads, origin: "https://files.example", profile: Profile.defaultID) == nil)

            // A blocked site stays blocked: one file at a time.
            _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "deny", remember: true),
                                               subject: PermissionSubject.downloads, origin: "https://files.example",
                                               tab: nil, isPrivate: false, profile: Profile.defaultID)
            SitePermissions.allowThisDownload(origin: "https://files.example", tab: tab)
            #expect(SitePermissions.downloads(origin: "https://files.example", tab: tab, profile: Profile.defaultID) == false)

            // No page (tab gone): nothing written.
            SitePermissions.remember(nil, subject: PermissionSubject.downloads, origin: "https://files.example", profile: Profile.defaultID)
            SitePermissions.allowThisDownload(origin: "https://files.example", tab: nil)
            #expect(SitePermissions.downloads(origin: "https://files.example", profile: Profile.defaultID) == nil)
        }
    }

    /// "Always" keeps a deny for the site; private windows keep nothing.
    @Test func aDownloadDenyIsKeptForTheSiteAndAPrivateTabKeepsNothing() throws {
        try withDefaults { _ in
            _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "deny", remember: true),
                                               subject: PermissionSubject.downloads, origin: "https://files.example",
                                               tab: nil, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.downloads(origin: "https://files.example", profile: Profile.defaultID) == false)

            let privateTab = Tab(url: URL(string: "https://files.example"), spaceID: UUID())
            privateTab.privateStore = WKWebsiteDataStore.nonPersistent()
            SitePermissions.remember(nil, subject: PermissionSubject.downloads, origin: "https://files.example", profile: Profile.defaultID)
            _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: true),
                                               subject: PermissionSubject.downloads, origin: "https://files.example",
                                               tab: privateTab, isPrivate: false, profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.downloads, origin: "https://files.example", profile: Profile.defaultID) == nil)
            #expect(privateTab.permissionAnswers.answer(key: "https://files.example", kind: "downloads") == true)
            #expect(SitePermissions.downloads(origin: "https://files.example", tab: privateTab, profile: Profile.defaultID) == true)
        }
    }

    /// The question and the Site Controls row write the same answer.
    @Test func theSiteControlsDownloadRowIsTheSameAnswerAsTheQuestion() throws {
        try withDefaults { _ in
            SitePermissions.setChoice(.block, for: .downloads, origin: "https://files.example", profile: Profile.defaultID)
            #expect(SitePermissions.downloads(origin: "https://files.example", profile: Profile.defaultID) == false)
            SitePermissions.setChoice(.allow, for: .downloads, origin: "https://files.example", profile: Profile.defaultID)
            #expect(SitePermissions.downloads(origin: "https://files.example", profile: Profile.defaultID) == true)
            SitePermissions.setChoice(.ask, for: .downloads, origin: "https://files.example", profile: Profile.defaultID)
            #expect(SitePermissions.downloads(origin: "https://files.example", profile: Profile.defaultID) == nil)
        }
    }

    /// The row appears once the site has an answer, in private windows too, with the usual three choices.
    @Test func downloadsAreARowInSiteControlsOnceTheSiteHasAnAnswer() throws {
        #expect(SitePermission.downloads.kinds == ["downloads"])
        #expect(SitePermission.downloads.choices == PermissionChoice.allCases)
        #expect(SitePermission.downloads.inPrivate, "a private window still asks")
        try withDefaults { _ in
            SitePermissions.remember("deny", subject: PermissionSubject.downloads, origin: "https://files.example", profile: Profile.defaultID)
            #expect(SitePermissions.shown(origin: "https://files.example", isPrivate: false, profile: Profile.defaultID).contains(.downloads))
            #expect(SitePermissions.shown(origin: "https://files.example", isPrivate: true, profile: Profile.defaultID).contains(.downloads))
        }
    }

    @Test func alwaysStoresADenyToo() throws {
        try withDefaults { _ in
            let remembers = SitePermissions.rememberAnswer(PermissionAnswer(action: "deny", remember: true),
                                                           subject: PermissionSubject.media(.camera), origin: "https://a.com",
                                                           tab: nil, isPrivate: false, profile: Profile.defaultID)
            #expect(remembers == false)
            #expect(SitePermissions.action(PermissionSubject.media(.camera), origin: "https://a.com", profile: Profile.defaultID) == "deny")
        }
    }

    /// Private windows ask but never store, even if told to.
    @Test func aPrivateWindowKeepsNothing() throws {
        try withDefaults { _ in
            let allowed = SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: true),
                                                         subject: PermissionSubject.location, origin: "https://a.com",
                                                         tab: nil, isPrivate: true, profile: Profile.defaultID)
            #expect(allowed == true)
            #expect(SitePermissions.action(PermissionSubject.location, origin: "https://a.com", profile: Profile.defaultID) == nil)
            _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "deny", remember: true),
                                               subject: PermissionSubject.notifications, origin: "https://a.com",
                                               tab: nil, isPrivate: true, profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.notifications, origin: "https://a.com", profile: Profile.defaultID) == nil)
        }
    }

    /// WebKit's three answers and how each is stored; no, display and window are all keepable now.
    @Test func screenSharingOffersThreeActionsAndKeepsThem() {
        #expect(DisplayCaptureChoice.actions.map(\.id) == ["deny", "screen", "allow"])
        #expect(DisplayCaptureChoice.actions.last?.isProminent == true)
        for choice in DisplayCaptureChoice.allCases {
            #expect(DisplayCaptureChoice(action: choice.action) == choice)
        }
        // A kept "allow" is Share Window… (the default button).
        #expect(DisplayCaptureChoice(action: "allow") == .window)
        #expect(DisplayCaptureChoice(action: "toast") == nil)
    }

    /// Screen-sharing buttons map to WebKit's three answers; nothing else is a yes.
    @Test func screenSharingMapsItsActions() {
        #expect(DisplayCaptureChoice(PermissionAnswer(action: "screen", remember: false)) == .screen)
        #expect(DisplayCaptureChoice(PermissionAnswer(action: "allow", remember: false)) == .window)
        #expect(DisplayCaptureChoice(PermissionAnswer(action: "deny", remember: false)) == .deny)
        #expect(DisplayCaptureChoice(nil) == .deny)
    }

    /// Page answers keep their action, not just yes/no, so a handoff's "browser" isn't asked twice.
    @Test func aPageAnswerKeepsItsActionAndItsYesOrNo() {
        var page = PagePermissionAnswers()
        let kind = "handoff:\(UUID().uuidString)"
        page.note("browser", key: "https://a.com", kind: kind)
        #expect(page.action(key: "https://a.com", kind: kind) == "browser")
        #expect(page.answer(key: "https://a.com", kind: kind) == false)
        #expect(page.action(key: "https://a.com", kind: "handoff:other") == nil)

        page.note(true, key: "https://a.com", kind: "location")
        #expect(page.action(key: "https://a.com", kind: "location") == "allow")
        #expect(page.answer(key: "https://a.com", kind: "location") == true)

        // A pre-split combined answer isn't read as either.
        page.note("deny", key: "https://a.com", kind: "cameraAndMicrophone")
        #expect(page.answer(key: "https://a.com", kind: "camera") == nil)
        #expect(page.answer(key: "https://a.com", kind: "microphone") == nil)

        page.forget()
        #expect(page.isEmpty)
        #expect(page.action(key: "https://a.com", kind: kind) == nil)
    }

    /// App answers are kept only for secure pages and never for cross-site frames.
    @Test func anHttpPageCannotRememberAnAppQuestion() {
        #expect(ExternalLinks.canRemember(url: URL(string: "http://example.com"), foreign: false) == false)
        #expect(ExternalLinks.canRemember(url: URL(string: "https://example.com"), foreign: false) == true)
        #expect(ExternalLinks.canRemember(url: URL(string: "https://example.com"), foreign: true) == false)
    }

    /// Stored answers are honored as is; whether one may be written is `saves`, so `verdict` never overrides an http Allow from Site Controls.
    @Test func aStoredAllowSkipsTheQuestionAndABlockStopsIt() {
        #expect(ExternalLinks.verdict(byYou: false, clickedHere: false, scheme: "zoommtg", stored: "allow") == .open)
        #expect(ExternalLinks.verdict(byYou: false, clickedHere: false, scheme: "zoommtg", stored: "deny") == .block)
        #expect(ExternalLinks.verdict(byYou: false, clickedHere: false, scheme: "zoommtg", stored: nil) == .ask)
    }

    @Test func aForeignFrameNeverSeesThePagesAllow() {
        #expect(ExternalLinks.decision(page: "https://zoom.us", foreign: true, stored: "allow") == nil)
        #expect(ExternalLinks.decision(page: "https://zoom.us", foreign: true, stored: "deny") == "deny")
    }

    @Test func aStoredPopupDestinationIsUsedWithoutAsking() throws {
        try withDefaults { _ in
            SitePermissions.remember("newTab", subject: PermissionSubject.popups, origin: "https://example.com", profile: Profile.defaultID)
            #expect(PopupNotice.storedAction(origin: "https://example.com", profile: Profile.defaultID) == "newTab")
            #expect(PopupNotice.storedAction(origin: nil, profile: Profile.defaultID) == nil)
            #expect(PopupNotice.storedAction(origin: "https://other.example", profile: Profile.defaultID) == nil)
        }
    }

    @Test func everyPopupActionIsADistinctStandingAnswer() throws {
        try withDefaults { _ in
            for action in ["mini", "thisTab", "newTab", "deny"] {
                SitePermissions.remember(action, subject: PermissionSubject.popups, origin: "https://example.com", profile: Profile.defaultID)
                #expect(PopupNotice.storedAction(origin: "https://example.com", profile: Profile.defaultID) == action)
            }
        }
    }

    /// Every popup value has a destination; unknown ones (an older "allow") use ordinary routing instead of opening nothing.
    @Test func everyPopupValueHasADestination() {
        #expect(PopupNotice.destination(for: "deny") == .deny)
        #expect(PopupNotice.destination(for: "thisTab") == .thisTab)
        #expect(PopupNotice.destination(for: "newTab") == .newTab)
        #expect(PopupNotice.destination(for: "mini") == .viewer)
        #expect(PopupNotice.destination(for: "automatic") == .automatic)
        #expect(PopupNotice.destination(for: "allow") == .automatic)
        #expect(PopupNotice.destination(for: "") == .viewer)
    }

    /// Mini keeps WebKit's offered popup so sign-ins can return results; This Tab and New Tab close it; the ordinary yes keeps it only for real popups.
    @Test func theOfferedPopUpIsKeptForMiniAndDroppedOtherwise() {
        #expect(PopupNotice.heldOutcome(for: "mini", sized: true) == .reveal)
        #expect(PopupNotice.heldOutcome(for: "mini", sized: false) == .reveal)
        #expect(PopupNotice.heldOutcome(for: "automatic", sized: true) == .reveal)
        #expect(PopupNotice.heldOutcome(for: "automatic", sized: false) == .discardAndOpen)
        #expect(PopupNotice.heldOutcome(for: "thisTab", sized: true) == .discardAndOpen)
        #expect(PopupNotice.heldOutcome(for: "newTab", sized: true) == .discardAndOpen)
        #expect(PopupNotice.heldOutcome(for: "deny", sized: true) == .discard)
    }

    /// A pop-up within a second of your own input in its page, window key, main frame, counts as clicked.
    @Test func aPopUpRightAfterYourInputCountsAsClicked() {
        #expect(PopupNotice.countsAsClicked(sinceInput: 0.3, windowIsKey: true, fromMainFrame: true))
        #expect(PopupNotice.countsAsClicked(sinceInput: 1, windowIsKey: true, fromMainFrame: true))
        #expect(!PopupNotice.countsAsClicked(sinceInput: 1.5, windowIsKey: true, fromMainFrame: true))
        #expect(!PopupNotice.countsAsClicked(sinceInput: nil, windowIsKey: true, fromMainFrame: true))
        #expect(!PopupNotice.countsAsClicked(sinceInput: -0.1, windowIsKey: true, fromMainFrame: true))
        #expect(!PopupNotice.countsAsClicked(sinceInput: 0.3, windowIsKey: false, fromMainFrame: true))
        #expect(!PopupNotice.countsAsClicked(sinceInput: 0.3, windowIsKey: true, fromMainFrame: false))
        #expect(PopupNotice.countedNote(sinceInput: 0.34) == "counted as clicked: input 0.3 s before")
    }

    /// A notification or WebRTC question follows your own click or key in that page, within five seconds. Input in
    /// another page doesn't count, an older one doesn't, and the page's own word for a gesture never does.
    @MainActor @Test func aQuestionNeedsRecentInputInItsOwnPage() {
        let used = WKWebView(), other = WKWebView()
        PopupNotice.noteInput(in: used, at: 100)
        #expect(PageInput.isRecent(in: used, now: 100.1))
        #expect(PageInput.isRecent(in: used, now: 104.9))
        #expect(!PageInput.isRecent(in: used, now: 105))
        #expect(!PageInput.isRecent(in: used, now: 99.9))
        #expect(!PageInput.isRecent(in: other, now: 100.1))
        #expect(!PageInput.isRecent(in: WKWebView(), now: 100.1))
    }

    /// Input is kept per page: a click in one doesn't count for another's pop-up.
    @MainActor @Test func yourInputCountsOnlyForItsOwnPage() throws {
        let clicked = WKWebView(), other = WKWebView()
        PopupNotice.noteInput(in: clicked, at: 100)
        let since = try #require(PopupNotice.sinceInput(in: clicked, now: 100.4))
        #expect(abs(since - 0.4) < 0.001)
        #expect(PopupNotice.sinceInput(in: other, now: 100.4) == nil)
        #expect(!PopupNotice.countsAsClicked(sinceInput: PopupNotice.sinceInput(in: other, now: 100.4), windowIsKey: true, fromMainFrame: true))
    }

    /// One click or key counts for one pop-up; the next click counts again.
    @MainActor @Test func oneInputCountsForOnePopUp() throws {
        let webView = WKWebView()
        PopupNotice.noteInput(in: webView, at: 100)
        #expect(PopupNotice.sinceUnspentInput(in: webView, now: 100.2) != nil)
        PopupNotice.spendInput(in: webView)
        #expect(PopupNotice.sinceUnspentInput(in: webView, now: 100.3) == nil)
        // The page's own downloads still see the click.
        #expect(PopupNotice.sinceInput(in: webView, now: 100.3) != nil)
        PopupNotice.noteInput(in: webView, at: 101)
        let since = try #require(PopupNotice.sinceUnspentInput(in: webView, now: 101.5))
        #expect(abs(since - 0.5) < 0.001)
    }

    /// Esc, which puts the pop-up question away, never counts as input for the page's next pop-up.
    @Test func escIsNeverCountedAsInput() {
        #expect(PopupNotice.countsAsInput(.leftMouseDown, keyCode: nil))
        #expect(PopupNotice.countsAsInput(.leftMouseUp, keyCode: nil))
        #expect(PopupNotice.countsAsInput(.keyDown, keyCode: 0))
        #expect(!PopupNotice.countsAsInput(.keyDown, keyCode: 53))
        #expect(!PopupNotice.countsAsInput(.mouseMoved, keyCode: nil))
        #expect(!PopupNotice.countsAsInput(.scrollWheel, keyCode: nil))
    }

    /// A key with ⌘ or ⌃ held is a browser shortcut and doesn't count; plain typing, ⇧, ⌥ and Return do.
    @Test func shortcutsAreNeverCountedAsInput() {
        #expect(!PopupNotice.countsAsInput(.keyDown, keyCode: 37, modifiers: .command))
        #expect(!PopupNotice.countsAsInput(.keyDown, keyCode: 17, modifiers: [.command, .shift]))
        #expect(!PopupNotice.countsAsInput(.keyDown, keyCode: 48, modifiers: .control))
        #expect(PopupNotice.countsAsInput(.keyDown, keyCode: 0, modifiers: .shift))
        #expect(PopupNotice.countsAsInput(.keyDown, keyCode: 0, modifiers: .option))
        #expect(PopupNotice.countsAsInput(.keyDown, keyCode: 36, modifiers: []))
        #expect(PopupNotice.countsAsInput(.leftMouseDown, keyCode: nil, modifiers: .command))
    }

    /// A click on one page doesn't count for the next page's pop-up in the same web view.
    @MainActor @Test func aNewPageDoesntCountInputOnThePageBefore() {
        let webView = WKWebView()
        PopupNotice.noteInput(in: webView, at: 100)
        PopupNotice.forgetInput(in: webView)
        #expect(PopupNotice.sinceInput(in: webView, now: 100.4) == nil)
    }

    /// The diagnostics line for an unclicked pop-up says where it was and whether you had just used a page.
    @Test func anUnclickedPopUpNotesWhereAndYourLastInput() {
        #expect(PopupNotice.unclickedNote(inMini: true, sinceInput: 0.34) == "in Zigzag Mini, a click or key in a page 0.3 s before")
        #expect(PopupNotice.unclickedNote(inMini: false, sinceInput: 12) == "in a window, no click or key in a page for 5 s")
        #expect(PopupNotice.unclickedNote(inMini: false, sinceInput: -1) == "in a window, no click or key in a page for 5 s")
    }

    /// A legacy popup `true` becomes "automatic", not the viewer; other subjects' `true` is "allow".
    @Test func aLegacyPopupYesKeepsTheOrdinaryRouting() throws {
        try withDefaults { defaults in
            defaults.set(["https://example.com|popups": true, "https://example.com|camera": true], forKey: "SitePermissions")
            SitePermissions.migrateAnswersToActions(profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://example.com", profile: Profile.defaultID) == "automatic")
            #expect(SitePermissions.action(PermissionSubject.media(.camera), origin: "https://example.com", profile: Profile.defaultID) == "allow")
        }
    }

    /// Allowing popups stores the routing, so nothing writes a bare "allow" that opens nothing.
    @Test func allowingPopupsKeepsTheOrdinaryRouting() throws {
        try withDefaults { _ in
            SitePermissions.setPopups(true, origin: "https://example.com", profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://example.com", profile: Profile.defaultID) == "automatic")
            #expect(SitePermissions.popups(origin: "https://example.com", profile: Profile.defaultID) == true)
            SitePermissions.setPopups(false, origin: "https://example.com", profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://example.com", profile: Profile.defaultID) == "deny")
            SitePermissions.setPopups(nil, origin: "https://example.com", profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://example.com", profile: Profile.defaultID) == nil)
        }
    }

    /// Site Controls on the unified store: Allow is the ordinary yes (ordinary routing for popups), Block is deny, Ask removes it.
    @Test func siteControlsStillReadTheUnifiedAnswers() throws {
        try withDefaults { _ in
            SitePermissions.remember("newTab", subject: PermissionSubject.popups, origin: "https://a.com", profile: Profile.defaultID)
            #expect(SitePermissions.choice(.popups, origin: "https://a.com", profile: Profile.defaultID) == .allow)
            SitePermissions.setChoice(.block, for: .popups, origin: "https://a.com", profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://a.com", profile: Profile.defaultID) == "deny")
            SitePermissions.setChoice(.allow, for: .popups, origin: "https://a.com", profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://a.com", profile: Profile.defaultID) == "automatic")
            SitePermissions.setChoice(.ask, for: .popups, origin: "https://a.com", profile: Profile.defaultID)
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://a.com", profile: Profile.defaultID) == nil)
        }
    }

    /// This Tab / New Tab popups open through the asking tab's host; Mini and web app windows aren't `BrowserWindowController`s, and casting to one lost their popups. "Don't Allow" opens nothing.
    @Test func aPopUpGoesThroughTheTabThatAskedNotABrowserWindow() {
        let host = QuestionHostStub()
        let recorder = RecordingTabHost()
        let tab = Tab(url: URL(string: "https://example.com/"), spaceID: UUID())
        tab.host = recorder
        let popup = URL(string: "https://example.com/pop-up")!

        PopupNotice.open(popup, action: "thisTab", from: tab, in: host)
        #expect(recorder.opened.first?.tab === tab, "the asking tab, not whichever pane is selected")
        #expect(recorder.opened.map { $0.url } == [popup.absoluteString])
        #expect(recorder.opened.map { $0.disposition } == ["currentTab"])

        recorder.opened.removeAll()
        PopupNotice.open(popup, action: "newTab", from: tab, in: host)
        #expect(recorder.opened.first?.tab === tab)
        #expect(recorder.opened.map { $0.disposition } == ["foregroundTab"])

        recorder.opened.removeAll()
        PopupNotice.open(popup, action: "deny", from: tab, in: host)
        #expect(recorder.opened.isEmpty, "a refused pop-up opens nowhere")
    }

    /// The answer the popup question writes is what the next ask reads, keyed by URL through the same path as `ask`.
    @Test func thePopUpAnswerAskWritesIsTheOneReadBack() {
        let origin = "https://example.com"
        let tab = Tab(url: URL(string: origin + "/"), spaceID: UUID())
        let popup = URL(string: origin + "/pop-up")!
        PopupNotice.remember(PermissionAnswer(action: "mini", remember: false), url: popup, key: origin,
                             tab: tab, isPrivate: false, profile: Profile.defaultID)
        #expect(PopupNotice.pageAction(tab: tab, origin: origin, url: popup, isPrivate: false) == "mini")
        #expect(tab.permissionAnswers.action(key: origin, kind: PermissionSubject.popups) == nil,
                "the page answer is keyed by the request, not by the bare subject")
    }

    /// A page asking again for the same URL gets its "this time" answer; nothing is read in private windows or without a site.
    @Test func aPagesOwnThisTimePopUpAnswerIsReadBack() {
        let origin = "https://example.com"
        let tab = Tab(url: URL(string: origin + "/"), spaceID: UUID())
        let popup = URL(string: "https://example.com/pop-up")!
        #expect(PopupNotice.pageAction(tab: tab, origin: origin, url: popup, isPrivate: false) == nil, "nothing answered yet")
        tab.permissionAnswers.note("mini", key: origin, kind: PopupNotice.requestKind(popup))
        #expect(PopupNotice.pageAction(tab: tab, origin: origin, url: popup, isPrivate: false) == "mini")
        // Page-scoped: another site on it is asked separately.
        #expect(PopupNotice.pageAction(tab: tab, origin: "https://other.com", url: popup, isPrivate: false) == nil)
        // Private windows, pages without a site, or no tab: nothing kept.
        #expect(PopupNotice.pageAction(tab: tab, origin: origin, url: popup, isPrivate: true) == nil)
        #expect(PopupNotice.pageAction(tab: tab, origin: nil, url: popup, isPrivate: false) == nil)
        #expect(PopupNotice.pageAction(tab: nil, origin: origin, url: popup, isPrivate: false) == nil)
    }

    /// "This time" covers one request; a popup to another URL is a new question.
    @Test func aThisTimePopUpAnswerCoversOneRequest() {
        let origin = "https://example.com"
        let tab = Tab(url: URL(string: origin + "/"), spaceID: UUID())
        let first = URL(string: "https://example.com/first")!
        let second = URL(string: "https://example.com/second")!
        tab.permissionAnswers.note("newTab", key: origin, kind: PopupNotice.requestKind(first))
        #expect(PopupNotice.pageAction(tab: tab, origin: origin, url: first, isPrivate: false) == "newTab")
        #expect(PopupNotice.pageAction(tab: tab, origin: origin, url: second, isPrivate: false) == nil)
        // The same URL keeps its answer, so a retry doesn't ask.
        #expect(PopupNotice.pageAction(tab: tab, origin: origin, url: first, isPrivate: false) == "newTab")
    }

    /// Only main-frame popups to web URLs or about:blank are asked about; frame, data:, script, file and blob popups are blocked silently.
    @Test func onlyThePagesOwnWebPopupIsAskedAbout() {
        #expect(PopupNotice.mayAsk(url: URL(string: "https://example.com/x"), fromMainFrame: true))
        #expect(PopupNotice.mayAsk(url: URL(string: "http://example.com/x"), fromMainFrame: true))
        #expect(PopupNotice.mayAsk(url: URL(string: "about:blank"), fromMainFrame: true))
        #expect(PopupNotice.mayAsk(url: URL(string: "https://example.com/x"), fromMainFrame: false) == false)
        #expect(PopupNotice.mayAsk(url: URL(string: "about:blank"), fromMainFrame: false) == false)
        #expect(PopupNotice.mayAsk(url: URL(string: "data:text/html,<p>hi</p>"), fromMainFrame: true) == false)
        #expect(PopupNotice.mayAsk(url: URL(string: "javascript:alert(1)"), fromMainFrame: true) == false)
        #expect(PopupNotice.mayAsk(url: URL(string: "file:///tmp/index.html"), fromMainFrame: true) == false)
        #expect(PopupNotice.mayAsk(url: URL(string: "blob:https://example.com/abc"), fromMainFrame: true) == false)
        #expect(PopupNotice.mayAsk(url: nil, fromMainFrame: true) == false)

        // Kept destinations route the same: web URLs open, app links ask, the rest go nowhere.
        #expect(PopupNotice.route(URL(string: "https://example.com/x")!, from: nil) == .open)
        #expect(PopupNotice.route(URL(string: "about:blank")!, from: nil) == .open)
        #expect(PopupNotice.route(URL(string: "zoommtg://zoom.us/join")!, from: nil) == .app)
        #expect(PopupNotice.route(URL(string: "data:text/html,<p>hi</p>")!, from: nil) == .refuse)
        #expect(PopupNotice.route(URL(string: "file:///tmp/index.html")!, from: nil) == .refuse)
        #expect(PopupNotice.route(URL(string: "file:///tmp/index.html")!, from: URL(string: "file:///tmp/page.html")) == .open)
    }

    /// `window.open('')` reaches the delegate as a schemeless URL, not nil, so empty or schemeless is about:blank and opens for allowed sites.
    @Test func aBlankPopupIsTheBlankPageNotARefusal() {
        let blank = URL(string: "about:blank")!
        let empty = PopupNotice.popupTarget(nil)
        #expect(empty.url == blank)
        #expect(empty.isBlank)
        let schemeLess = PopupNotice.popupTarget(URL(string: "no-scheme"))
        #expect(schemeLess.url == blank)
        #expect(schemeLess.isBlank)
        let aboutBlank = PopupNotice.popupTarget(blank)
        #expect(aboutBlank.url == blank)
        #expect(aboutBlank.isBlank)

        let named = PopupNotice.popupTarget(URL(string: "https://example.com/x"))
        #expect(named.url == URL(string: "https://example.com/x")!)
        #expect(named.isBlank == false)
        #expect(PopupNotice.route(empty.url, from: nil) == .open)

        // An allowed site's blank popup may open; blank or frame popups can't use This Tab or New Tab, which would navigate without a click.
        #expect(PopupNotice.storedDestinationMayOpen(.automatic, forBlankOrFrame: true))
        #expect(PopupNotice.storedDestinationMayOpen(.viewer, forBlankOrFrame: true))
        #expect(PopupNotice.storedDestinationMayOpen(.thisTab, forBlankOrFrame: true) == false)
        #expect(PopupNotice.storedDestinationMayOpen(.newTab, forBlankOrFrame: true) == false)
        #expect(PopupNotice.storedDestinationMayOpen(.deny, forBlankOrFrame: true) == false)
        #expect(PopupNotice.storedDestinationMayOpen(.thisTab, forBlankOrFrame: false))
        #expect(PopupNotice.storedDestinationMayOpen(.newTab, forBlankOrFrame: false))
    }

    /// The old store stays [String: Bool] for older builds; destinations and handoff choices use a separate key.
    @Test func simpleAnswersStayReadableToAnOlderBuild() throws {
        try withDefaults { defaults in
            SitePermissions.remember("allow", subject: PermissionSubject.media(.camera), origin: "https://a.com", profile: Profile.defaultID)
            SitePermissions.remember("deny", subject: PermissionSubject.location, origin: "https://a.com", profile: Profile.defaultID)
            SitePermissions.setPopups(true, origin: "https://a.com", profile: Profile.defaultID)
            let raw = try #require(defaults.dictionary(forKey: "SitePermissions"))
            #expect(raw["https://a.com|camera"] as? Bool == true)
            #expect(raw["https://a.com|location"] as? Bool == false)
            #expect(raw["https://a.com|popups"] as? Bool == true)
            #expect(defaults.dictionary(forKey: "SitePermissions") as? [String: Bool] ==
                    ["https://a.com|camera": true, "https://a.com|location": false, "https://a.com|popups": true])

            // Destinations and handoff choices keep their id under the separate key.
            SitePermissions.remember("mini", subject: PermissionSubject.popups, origin: "https://b.com", profile: Profile.defaultID)
            SitePermissions.remember("handOff", subject: "handoff:\(UUID().uuidString)", origin: "https://b.com", profile: Profile.defaultID)
            #expect(defaults.dictionary(forKey: "SitePermissions") as? [String: Bool] ==
                    ["https://a.com|camera": true, "https://a.com|location": false, "https://a.com|popups": true])
            let actions = try #require(defaults.dictionary(forKey: "SitePermissionActions"))
            #expect(actions["https://b.com|popups"] as? String == "mini")
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://b.com", profile: Profile.defaultID) == "mini")
            #expect(SitePermissions.action(PermissionSubject.media(.camera), origin: "https://a.com", profile: Profile.defaultID) == "allow")
            #expect(SitePermissions.action(PermissionSubject.location, origin: "https://a.com", profile: Profile.defaultID) == "deny")

            // A one-day grant lives under its own key and leaves both older stores readable.
            #expect(SitePermissions.rememberTemporary("allow", subject: "notifications", origin: "https://a.com",
                                                      profile: Profile.defaultID))
            #expect(defaults.dictionary(forKey: "SitePermissions") as? [String: Bool] ==
                    ["https://a.com|camera": true, "https://a.com|location": false, "https://a.com|popups": true])
            #expect(defaults.dictionary(forKey: "SitePermissionActions")?["https://b.com|popups"] as? String == "mini")
            #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID))?["https://a.com|notifications"] != nil)
        }
    }

    /// Stores from the first card build, with actions mixed into the Bool store, are split at launch; every action is still read.
    @Test func aMixedStoreIsSplitForOlderBuilds() throws {
        try withDefaults { defaults in
            defaults.set(["https://a.com|camera": true,
                          "https://b.com|popups": "mini",
                          "https://c.com|handoff:1": "browser"], forKey: "SitePermissions")
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://b.com", profile: Profile.defaultID) == "mini")
            SitePermissions.migrateAnswersToActions(profile: Profile.defaultID)
            #expect(defaults.dictionary(forKey: "SitePermissions") as? [String: Bool] ==
                    ["https://a.com|camera": true])
            let actions = try #require(defaults.dictionary(forKey: "SitePermissionActions"))
            #expect(actions["https://b.com|popups"] as? String == "mini")
            #expect(actions["https://c.com|handoff:1"] as? String == "browser")
            #expect(SitePermissions.action(PermissionSubject.popups, origin: "https://b.com", profile: Profile.defaultID) == "mini")
        }
    }

    /// A page's "this time" app answer covers one launch; scripted repeats are throttled like questions.
    @Test func aPagesAppAnswerSpeedsNoRunOfLaunches() {
        var asked = ExternalLinks.Asked()
        let key = "https://zoom.us|zoommtg"
        let now = Date()
        let first = asked.mayOpenAgain(key, now: now)
        #expect(first)
        let secondsLater = asked.mayOpenAgain(key, now: now.addingTimeInterval(1))
        #expect(secondsLater == false)
        let justBefore = asked.mayOpenAgain(key, now: now.addingTimeInterval(ExternalLinks.Asked.repeatGap - 1))
        #expect(justBefore == false)
        let afterTheGap = asked.mayOpenAgain(key, now: now.addingTimeInterval(ExternalLinks.Asked.repeatGap))
        #expect(afterTheGap)
        // Other sites aren't throttled by this one.
        let elsewhere = asked.mayOpenAgain("https://meet.example|zoommtg", now: now.addingTimeInterval(1))
        #expect(elsewhere)
        // The launch the answer itself made counts as the first.
        asked.noteOpened("https://join.example|zoommtg", now: now)
        let afterTheAnswer = asked.mayOpenAgain("https://join.example|zoommtg", now: now.addingTimeInterval(1))
        #expect(!afterTheAnswer)
    }

    /// Popup questions use the same throttle: no second card right after one, and a dismissed one isn't shown again immediately.
    @Test func aPageAskingAgainIsHeldToItsFewSeconds() {
        let origin = "https://example.com"
        let now = Date()
        PopupNotice.forgetAnswers(origin: origin)
        #expect(PopupNotice.mayAsk(origin: origin, now: now))
        PopupNotice.noteAsked(origin: origin, now: now)
        #expect(PopupNotice.mayAsk(origin: origin, now: now.addingTimeInterval(1)) == false)
        #expect(PopupNotice.mayAsk(origin: origin, now: now.addingTimeInterval(PopupNotice.unaskedGap)))
        PopupNotice.noteSetAside(origin: origin, now: now)
        #expect(PopupNotice.mayAsk(origin: origin, now: now.addingTimeInterval(PopupNotice.unaskedGap)) == false)
        #expect(PopupNotice.mayAsk(origin: origin, now: now.addingTimeInterval(PopupNotice.putOffGap)))
        PopupNotice.forgetAnswers(origin: origin)
    }

    /// Settings › Downloads groups answered sites by answer, in the question's order, omitting empty groups.
    @Test func theDownloadsListGroupsSitesByTheirAnswer() throws {
        try withDefaults { _ in
            let rule = UUID()
            SitePermissions.remember("handOff", subject: PermissionSubject.handoff(rule), origin: "https://a.com", profile: Profile.defaultID)
            SitePermissions.remember("deny", subject: PermissionSubject.handoff(rule), origin: "https://b.com", profile: Profile.defaultID)
            SitePermissions.remember("handOff", subject: PermissionSubject.handoff(rule), origin: "https://c.com", profile: Profile.defaultID)
            SitePermissions.remember("browser", subject: PermissionSubject.handoff(rule), origin: "https://d.com", profile: Profile.defaultID)
            let decided = SitePermissions.decisions(prefix: PermissionSubject.handoff(rule), profile: Profile.defaultID)
            #expect(decided.map(\.origin) == ["https://a.com", "https://b.com", "https://c.com", "https://d.com"])
            let groups = SettingsView.handoffAnswerGroups(decided)
            #expect(groups.map(\.sites) == [["https://a.com", "https://c.com"], ["https://d.com"], ["https://b.com"]])
            // Titles match the question's button labels.
            #expect(groups.map(\.title) == ["Hand Off", "Open in Browser", "Don’t Allow"])
            #expect(SettingsView.handoffAnswerGroups([]).isEmpty)
        }
    }

    /// A kept answer row is titled with the rule, with the answer and site in the detail.
    @Test func aKeptAnswersRowNamesItsRuleAndSite() {
        let row = SettingsView.handoffAnswerRow(ruleNamed: "YouTube", answer: "Hand Off", sites: "youtube.com")
        #expect(row.title == "YouTube")
        #expect(row.detail.contains("Hand Off"))
        #expect(row.detail.contains("youtube.com"))
        // Unnamed rules read as a rule, never an empty row.
        #expect(SettingsView.handoffAnswerRow(ruleNamed: "  ", answer: "Hand Off", sites: "youtube.com").title == "Untitled Rule")
    }

    /// #802: a site's answers belong to the profile that gave them. The question path reads each profile's own
    /// answer, and the first profile keeps the plain key Zigzag always used.
    @Test func eachProfileKeepsItsOwnAnswers() throws {
        try withDefaults { defaults in
            let work = UUID()
            SitePermissions.remember("allow", subject: PermissionSubject.media(.camera), origin: "https://meet.example",
                                     profile: Profile.defaultID)
            SitePermissions.remember("deny", subject: PermissionSubject.notifications, origin: "https://meet.example",
                                     profile: work)
            #expect(SitePermissions.decision(origin: "https://meet.example", type: .camera, profile: Profile.defaultID) == true)
            #expect(SitePermissions.decision(origin: "https://meet.example", type: .camera, profile: work) == nil)
            #expect(SitePermissions.notifications(origin: "https://meet.example", profile: work) == false)
            #expect(SitePermissions.notifications(origin: "https://meet.example", profile: Profile.defaultID) == nil)
            #expect(defaults.dictionary(forKey: ProfileKey.sitePermissions.name(in: Profile.defaultID)) != nil)
            #expect(defaults.dictionary(forKey: ProfileKey.sitePermissions.name(in: work)) != nil)
        }
    }

    @Test func resettingOneProfileLeavesAnothersAnswers() throws {
        try withDefaults { _ in
            let work = UUID(), origin = "https://meet.example"
            SitePermissions.setChoice(.allow, for: .camera, origin: origin, profile: Profile.defaultID)
            SitePermissions.setChoice(.allow, for: .camera, origin: origin, profile: work)
            SitePermissions.noteAsked(.location, origin: origin, isPrivate: false, profile: work)
            SitePermissions.reset(origin: origin, profile: work, tabs: [])
            #expect(SitePermissions.choice(.camera, origin: origin, profile: Profile.defaultID) == .allow)
            #expect(SitePermissions.choice(.camera, origin: origin, profile: work) == .ask)
            #expect(!SitePermissions.hasAsked(.location, origin: origin, profile: work))
        }
    }

    /// A backup restores each profile's site answers, as it did when they were one store; certificates stay out, as
    /// before.
    @Test func aBackupCarriesEachProfilesSiteAnswers() {
        let work = UUID()
        let permissions = ZigzagBackup.settingOwner(ProfileKey.sitePermissions.name(in: work))
        #expect(permissions.carried && permissions.profile == work)
        let actions = ZigzagBackup.settingOwner(ProfileKey.sitePermissionActions.name(in: work))
        #expect(actions.carried && actions.profile == work)
        #expect(!ZigzagBackup.settingOwner(ProfileKey.clientCertificateChoices.name(in: work)).carried)
        #expect(!ZigzagBackup.settingOwner(ProfileKey.clientCertificateChoices.rawValue).carried)
    }

    /// #802: answers kept when every profile shared them stay with every profile there was, so nobody is asked again.
    @Test func answersKeptBeforeStayWithEveryExistingProfile() throws {
        try withDefaults { defaults in
            let work = UUID(), own = UUID(), later = UUID(), site = "https://meet.example"
            // As an older build kept them: one Bool store and one actions store for every profile.
            defaults.set(["\(site)|camera": true, "\(site)|notifications": false], forKey: "SitePermissions")
            defaults.set(["\(site)|popups": "mini"], forKey: "SitePermissionActions")
            SitePermissions.remember("allow", subject: PermissionSubject.location, origin: site, profile: own)
            SitePermissions.shareOldAnswers(with: [Profile.defaultID, work, own])
            for profile in [Profile.defaultID, work] {
                #expect(SitePermissions.decision(origin: site, type: .camera, profile: profile) == true)
                #expect(SitePermissions.notifications(origin: site, profile: profile) == false)
                #expect(PopupNotice.storedAction(origin: site, profile: profile) == "mini")
            }
            // A profile that already has its own answers keeps them as they are.
            #expect(SitePermissions.decision(origin: site, type: .camera, profile: own) == nil)
            #expect(SitePermissions.location(origin: site, profile: own) == true)
            // Once only: a profile made later starts with none, and one changed since isn't filled again.
            SitePermissions.forgetAll(profile: work)
            SitePermissions.shareOldAnswers(with: [Profile.defaultID, work, own, later])
            #expect(SitePermissions.sites(profile: later).isEmpty)
            #expect(SitePermissions.sites(profile: work).isEmpty)
            #expect(SitePermissions.decision(origin: site, type: .camera, profile: Profile.defaultID) == true)
        }
    }

    @Test func migrationAndDeletionWorkOnTheProfileThatNamesTheStore() throws {
        try withDefaults { defaults in
            let work = UUID(), rule = UUID(), origin = "https://video.example"
            // An older build's combined answer in the second profile migrates in place, without touching the first's.
            defaults.set(["https://meet.example|cameraAndMicrophone": true],
                         forKey: ProfileKey.sitePermissions.name(in: work))
            SitePermissions.migrateAnswersToActions(profile: work)
            #expect(SitePermissions.action(PermissionSubject.media(.camera), origin: "https://meet.example", profile: work) == "allow")
            #expect(SitePermissions.action(PermissionSubject.media(.camera), origin: "https://meet.example", profile: Profile.defaultID) == nil)
            // A rule's kept answers go with the rule, in every profile that answered it.
            for profile in [Profile.defaultID, work] {
                SitePermissions.remember("handOff", subject: PermissionSubject.handoff(rule), origin: origin, profile: profile)
            }
            SitePermissions.forgetAnswers(prefix: PermissionSubject.handoff(rule))
            #expect(SitePermissions.decisions(prefix: PermissionSubject.handoff(rule), profile: Profile.defaultID).isEmpty)
            #expect(SitePermissions.decisions(prefix: PermissionSubject.handoff(rule), profile: work).isEmpty)
            #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionActions.name(in: work)) == nil)
        }
    }

    // MARK: One-day grants

    @Test func aOneDayGrantAllowsForTwentyFourHoursThenAsks() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let origin = "https://meet.example.com"
                let allowed = SitePermissions.rememberAnswer(
                    PermissionAnswer(action: "allow", remember: false, scope: .oneDay),
                    subject: PermissionSubject.media(.camera), origin: origin, tab: nil, isPrivate: false,
                    profile: Profile.defaultID)
                #expect(allowed)
                #expect(SitePermissions.decision(origin: origin, type: .camera, profile: Profile.defaultID) == true)
                #expect(SitePermissions.action(PermissionSubject.media(.camera), origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID)?.expiresAt
                        == start.addingTimeInterval(24 * 60 * 60))
                // Recheck/duplicate rememberAnswer preserves the existing expiry.
                SitePermissions.now = { start.addingTimeInterval(3600) }
                _ = SitePermissions.rememberAnswer(
                    PermissionAnswer(action: "allow", remember: false, scope: .oneDay),
                    subject: PermissionSubject.media(.camera), origin: origin, tab: nil, isPrivate: false,
                    profile: Profile.defaultID)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID)?.expiresAt
                        == start.addingTimeInterval(24 * 60 * 60))
                SitePermissions.now = { start.addingTimeInterval(24 * 60 * 60 - 1) }
                #expect(SitePermissions.decision(origin: origin, type: .camera, profile: Profile.defaultID) == true)
                SitePermissions.now = { start.addingTimeInterval(24 * 60 * 60) }
                #expect(SitePermissions.decision(origin: origin, type: .camera, profile: Profile.defaultID) == nil)
                SitePermissions.expireTemporaryGrants()
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.choice(.camera, origin: origin, profile: Profile.defaultID) == .ask)
            }
        }
    }

    @Test func aOneDayGrantNeverOverridesAKepBlockOrPromotesToPermanentAllow() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { defaults in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let origin = "https://blocked.example"
                SitePermissions.remember("deny", subject: PermissionSubject.media(.camera), origin: origin, profile: Profile.defaultID)
                #expect(!SitePermissions.rememberTemporary("allow", subject: PermissionSubject.media(.camera), origin: origin,
                                                            profile: Profile.defaultID))
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.decision(origin: origin, type: .camera, profile: Profile.defaultID) == false)
                #expect(SitePermissions.choice(.camera, origin: origin, profile: Profile.defaultID) == .block)
                #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID)) == nil)

                // The prompt path refuses too and never turns the temporary answer into a kept Allow.
                let tab = Tab(url: URL(string: origin), spaceID: UUID())
                for scope in [PermissionScope.page, .oneDay, .site] {
                    let allowed = SitePermissions.rememberAnswer(
                        PermissionAnswer(action: "allow", remember: scope == .site, scope: scope),
                        subject: PermissionSubject.media(.camera), origin: origin,
                        tab: tab, isPrivate: false, profile: Profile.defaultID)
                    #expect(!allowed)
                    #expect(tab.permissionAnswers.answer(key: origin, kind: "camera") == nil)
                }
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.action(PermissionSubject.media(.camera), origin: origin, profile: Profile.defaultID) == "deny")

                // A kept Allow also wins, and no permanent Allow is written by a temporary answer.
                let allowedOrigin = "https://allowed.example"
                SitePermissions.remember("allow", subject: PermissionSubject.location, origin: allowedOrigin, profile: Profile.defaultID)
                #expect(!SitePermissions.rememberTemporary("allow", subject: PermissionSubject.location, origin: allowedOrigin,
                                                            profile: Profile.defaultID))
                #expect(SitePermissions.temporaryGrant(for: .location, origin: allowedOrigin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.location(origin: allowedOrigin, profile: Profile.defaultID) == true)
                #expect(SitePermissions.action(PermissionSubject.location, origin: allowedOrigin, profile: Profile.defaultID) == "allow")

                // A stale raw temp beside a kept Block still loses to the Block.
                defaults.set(["\(origin)|camera": ["action": "allow", "expiresAt": start.addingTimeInterval(600).timeIntervalSince1970]],
                             forKey: ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID))
                #expect(SitePermissions.decision(origin: origin, type: .camera, profile: Profile.defaultID) == false)
                #expect(SitePermissions.rowChoice(.camera, origin: origin, profile: Profile.defaultID) == .block)
            }
        }
    }

    @Test func aOneDayDenyStoresNoTemporaryGrant() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { defaults in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let origin = "https://denied.example"
                let tab = Tab(url: URL(string: origin), spaceID: UUID())
                let allowed = SitePermissions.rememberAnswer(
                    PermissionAnswer(action: "deny", remember: false, scope: .oneDay),
                    subject: PermissionSubject.media(.camera), origin: origin, tab: tab, isPrivate: false, profile: Profile.defaultID)
                #expect(!allowed)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.temporaryAction("camera", origin: origin, profile: Profile.defaultID) == nil)
                #expect(tab.permissionAnswers.answer(key: origin, kind: "camera") == false)
                #expect(SitePermissions.choice(.camera, origin: origin, profile: Profile.defaultID) == .ask)
                #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID)) == nil)

                // On another page, "For One Day" + Deny asks again.
                #expect(SitePermissions.rememberAnswer(PermissionAnswer(action: "deny", remember: false, scope: .oneDay),
                                                       subject: PermissionSubject.media(.camera), origin: origin,
                                                       tab: nil, isPrivate: false, profile: Profile.defaultID) == false)
                #expect(SitePermissions.decision(origin: origin, type: .camera, profile: Profile.defaultID) == nil)
            }
        }
    }

    @Test func aOneDayGrantExpiresAtTheBoundaryAndPurges() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { defaults in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let origin = "https://boundary.example"
                let lifetime = SitePermissions.temporaryLifetime
                #expect(lifetime == 24 * 60 * 60)
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: origin, profile: Profile.defaultID))
                SitePermissions.now = { start.addingTimeInterval(lifetime - 0.001) }
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) != nil)
                SitePermissions.now = { start.addingTimeInterval(lifetime) }
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.temporaryAction("camera", origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.decision(origin: origin, type: .camera, profile: Profile.defaultID) == nil)

                // Malformed entries are ignored on read and pruned with expired entries, keeping valid future grants.
                var raw: [String: Any] = [
                    "\(origin)|camera": ["action": "allow", "expiresAt": start.addingTimeInterval(lifetime + 60).timeIntervalSince1970],
                    "\(origin)|microphone": ["action": "allow", "expiresAt": start.addingTimeInterval(lifetime - 1).timeIntervalSince1970],
                    "https://missing-action.example|camera": ["expiresAt": start.addingTimeInterval(lifetime + 60).timeIntervalSince1970],
                    "https://string-date.example|camera": ["action": "allow", "expiresAt": "tomorrow"],
                    "https://bool-date.example|camera": ["action": "allow", "expiresAt": true],
                    "https://zero-date.example|camera": ["action": "allow", "expiresAt": 0],
                    "https://bad-action.example|camera": ["action": "block", "expiresAt": start.addingTimeInterval(lifetime + 60).timeIntervalSince1970],
                    "https://unsupported.example|downloads": ["action": "allow", "expiresAt": start.addingTimeInterval(lifetime + 60).timeIntervalSince1970],
                ]
                defaults.set(raw, forKey: ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID))
                SitePermissions.now = { start.addingTimeInterval(lifetime + 0.5) }
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID)?.expiresAt
                        == start.addingTimeInterval(lifetime + 60))
                #expect(SitePermissions.temporaryGrant(for: .microphone, origin: origin, profile: Profile.defaultID) == nil)
                SitePermissions.expireTemporaryGrants()
                raw = try #require(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID)))
                #expect(Set(raw.keys) == ["\(origin)|camera"])
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) != nil)

                // The parser accepts NSNumber/Int/Double and rejects malformed values and non-finite/zero/negative times.
                #expect(TemporaryGrant(dictionary: ["action": "allow", "expiresAt": 1_800_000_000]) != nil)
                #expect(TemporaryGrant(dictionary: ["action": "allow", "expiresAt": 1_800_000_000.75])?.expiresAt.timeIntervalSince1970 == 1_800_000_000.75)
                #expect(TemporaryGrant(dictionary: ["action": "allow", "expiresAt": NSNumber(value: 1_800_000_000)]) != nil)
                #expect(TemporaryGrant(dictionary: ["action": "", "expiresAt": 1_800_000_000]) == nil)
                #expect(TemporaryGrant(dictionary: ["expiresAt": 1_800_000_000]) == nil)
                #expect(TemporaryGrant(dictionary: ["action": "allow", "expiresAt": "tomorrow"]) == nil)
                #expect(TemporaryGrant(dictionary: ["action": "allow", "expiresAt": true]) == nil)
                #expect(TemporaryGrant(dictionary: ["action": "allow", "expiresAt": NSNumber(value: true)]) == nil)
                #expect(TemporaryGrant(dictionary: ["action": "allow", "expiresAt": 0]) == nil)
                #expect(TemporaryGrant(dictionary: ["action": "allow", "expiresAt": -1]) == nil)
                #expect(TemporaryGrant(dictionary: ["action": "allow", "expiresAt": Double.infinity]) == nil)
                #expect(TemporaryGrant(dictionary: ["action": "allow", "expiresAt": Double.nan]) == nil)
            }
        }
    }

    @Test func aOneDayGrantIsPerProfileAndPerOrigin() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { defaults in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let work = UUID()
                let origin = "https://a.example"
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: origin, profile: Profile.defaultID))
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) != nil)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: work) == nil)
                #expect(SitePermissions.temporaryAction("camera", origin: "http://a.example", profile: Profile.defaultID) == nil)
                #expect(SitePermissions.temporaryAction("camera", origin: "https://a.example:8443", profile: Profile.defaultID) == nil)
                #expect(SitePermissions.temporaryAction("camera", origin: "https://b.example", profile: Profile.defaultID) == nil)
                #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID)) != nil)
                #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: work)) == nil)

                #expect(SitePermissions.rememberTemporary("allow", subject: "location", origin: origin, profile: work))
                #expect(SitePermissions.temporaryGrant(for: .location, origin: origin, profile: work) != nil)
                #expect(SitePermissions.temporaryGrant(for: .location, origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.sites(profile: Profile.defaultID).contains(origin))
                #expect(SitePermissions.sites(profile: work).contains(origin))
                SitePermissions.forgetEverything(origin: origin, profile: work)
                #expect(SitePermissions.temporaryGrant(for: .location, origin: origin, profile: work) == nil)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) != nil)
            }
        }
    }

    @Test func aPrivateWindowKeepsNoOneDayGrant() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { defaults in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let origin = "https://private.example"
                let privateTab = Tab(url: URL(string: origin), spaceID: UUID())
                privateTab.privateStore = WKWebsiteDataStore.nonPersistent()
                #expect(privateTab.isPrivate)
                _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: false, scope: .oneDay),
                                                   subject: PermissionSubject.media(.camera), origin: origin,
                                                   tab: privateTab, isPrivate: false, profile: Profile.defaultID)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.action(PermissionSubject.media(.camera), origin: origin, profile: Profile.defaultID) == nil)
                #expect(privateTab.permissionAnswers.answer(key: origin, kind: "camera") == true)
                #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID)) == nil)

                _ = SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: true, scope: .oneDay),
                                                   subject: PermissionSubject.media(.microphone), origin: origin,
                                                   tab: nil, isPrivate: true, profile: Profile.defaultID)
                #expect(SitePermissions.temporaryGrant(for: .microphone, origin: origin, profile: Profile.defaultID) == nil)
                SitePermissions.setRowChoice(.oneDay, for: .location, origin: origin, profile: Profile.defaultID, isPrivate: true)
                #expect(SitePermissions.temporaryGrant(for: .location, origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.temporaryKeys(for: .camera, on: origin, profile: Profile.defaultID, includeExpired: true).isEmpty)
            }
        }
    }

    @Test func aOneDayScreenGrantKeepsItsAction() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let origin = "https://screen.example"
                let allowed = SitePermissions.rememberAnswer(PermissionAnswer(action: "screen", remember: false, scope: .oneDay),
                                                              subject: PermissionSubject.screen, origin: origin,
                                                              tab: nil, isPrivate: false, profile: Profile.defaultID)
                #expect(allowed)
                #expect(SitePermissions.temporaryGrant(for: .screen, origin: origin, profile: Profile.defaultID)?.action == "screen")
                #expect(SitePermissions.temporaryAction(PermissionSubject.screen, origin: origin, profile: Profile.defaultID) == "screen")
                #expect(SitePermissions.effectiveAction(PermissionSubject.screen, origin: origin, profile: Profile.defaultID) == "screen")
                #expect(DisplayCaptureChoice(action: SitePermissions.effectiveAction(PermissionSubject.screen, origin: origin,
                                                                                    profile: Profile.defaultID)) == .screen)
                #expect(SitePermissions.action(PermissionSubject.screen, origin: origin, profile: Profile.defaultID) == nil)
            }
        }
    }

    @Test func aDuplicateOneDayAnswerPreservesExpiry() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let origin = "https://duplicate.example"
                let lifetime = SitePermissions.temporaryLifetime
                let subjects: [(SitePermission, String, String)] = [
                    (.camera, "camera", "allow"), (.microphone, "microphone", "allow"),
                    (.location, "location", "allow"), (.notifications, "notifications", "allow"),
                    (.screen, "screen", "screen"),
                ]
                for (_, subject, action) in subjects {
                    #expect(SitePermissions.rememberAnswer(PermissionAnswer(action: action, remember: false, scope: .oneDay),
                                                           subject: subject, origin: origin, tab: nil, isPrivate: false,
                                                           profile: Profile.defaultID))
                }
                for (permission, _, _) in subjects {
                    #expect(SitePermissions.temporaryGrant(for: permission, origin: origin, profile: Profile.defaultID)?.expiresAt
                            == start.addingTimeInterval(lifetime))
                }
                SitePermissions.now = { start.addingTimeInterval(3600) }
                for (permission, subject, action) in subjects {
                    #expect(SitePermissions.rememberAnswer(PermissionAnswer(action: action, remember: false, scope: .oneDay),
                                                           subject: subject, origin: origin, tab: nil, isPrivate: false,
                                                           profile: Profile.defaultID))
                    #expect(SitePermissions.temporaryGrant(for: permission, origin: origin, profile: Profile.defaultID)?.expiresAt
                            == start.addingTimeInterval(lifetime))
                }
                // Re-selecting For One Day keeps expiry; changing the action also keeps it.
                SitePermissions.setTemporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID, now: start.addingTimeInterval(7200))
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID)?.expiresAt
                        == start.addingTimeInterval(lifetime))
                SitePermissions.setTemporaryGrant(for: .screen, origin: origin, profile: Profile.defaultID, action: "allow",
                                                  now: start.addingTimeInterval(7200))
                #expect(SitePermissions.temporaryGrant(for: .screen, origin: origin, profile: Profile.defaultID)?.expiresAt
                        == start.addingTimeInterval(lifetime))
                #expect(SitePermissions.temporaryGrant(for: .screen, origin: origin, profile: Profile.defaultID)?.action == "allow")
                SitePermissions.setRowChoice(.oneDay, for: .microphone, origin: origin, profile: Profile.defaultID,
                                             now: start.addingTimeInterval(7200))
                #expect(SitePermissions.temporaryGrant(for: .microphone, origin: origin, profile: Profile.defaultID)?.expiresAt
                        == start.addingTimeInterval(lifetime))

                // After expiry a new grant gets a fresh 24 hours.
                let late = start.addingTimeInterval(lifetime + 123)
                SitePermissions.now = { late }
                #expect(SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: false, scope: .oneDay),
                                                       subject: "camera", origin: origin, tab: nil, isPrivate: false,
                                                       profile: Profile.defaultID))
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID)?.expiresAt
                        == late.addingTimeInterval(lifetime))
            }
        }
    }

    @Test func aPermanentHelpersIgnoreTemporaryGrant() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let origin = "https://effective.example"
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: origin, profile: Profile.defaultID))
                #expect(SitePermissions.rememberTemporary("allow", subject: "location", origin: origin, profile: Profile.defaultID))
                #expect(SitePermissions.rememberTemporary("allow", subject: "notifications", origin: origin, profile: Profile.defaultID))
                #expect(SitePermissions.rememberTemporary("screen", subject: "screen", origin: origin, profile: Profile.defaultID))
                #expect(SitePermissions.permanentDecision(origin: origin, type: .camera, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.permanentLocation(origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.permanentNotifications(origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.permanentScreenAction(origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.decision(origin: origin, type: .camera, profile: Profile.defaultID) == true)
                #expect(SitePermissions.location(origin: origin, profile: Profile.defaultID) == true)
                #expect(SitePermissions.notifications(origin: origin, profile: Profile.defaultID) == true)
                #expect(SitePermissions.effectiveAction(PermissionSubject.screen, origin: origin, profile: Profile.defaultID) == "screen")
                #expect(SitePermissions.action(PermissionSubject.screen, origin: origin, profile: Profile.defaultID) == nil)

                // Permanent answers still win over a temporary grant.
                SitePermissions.remember("deny", subject: "camera", origin: origin, profile: Profile.defaultID)
                SitePermissions.remember("deny", subject: "location", origin: origin, profile: Profile.defaultID)
                SitePermissions.remember("deny", subject: "notifications", origin: origin, profile: Profile.defaultID)
                SitePermissions.remember("screen", subject: "screen", origin: origin, profile: Profile.defaultID)
                #expect(SitePermissions.permanentDecision(origin: origin, type: .camera, profile: Profile.defaultID) == false)
                #expect(SitePermissions.permanentLocation(origin: origin, profile: Profile.defaultID) == false)
                #expect(SitePermissions.permanentNotifications(origin: origin, profile: Profile.defaultID) == false)
                #expect(SitePermissions.permanentScreenAction(origin: origin, profile: Profile.defaultID) == "screen")
                #expect(SitePermissions.decision(origin: origin, type: .camera, profile: Profile.defaultID) == false)
                #expect(SitePermissions.location(origin: origin, profile: Profile.defaultID) == false)
                #expect(SitePermissions.notifications(origin: origin, profile: Profile.defaultID) == false)
                #expect(SitePermissions.effectiveAction(PermissionSubject.screen, origin: origin, profile: Profile.defaultID) == "screen")
            }
        }
    }

    @Test func aOneDayGrantIsBackedUpAndLeavesExistingStoresReadable() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { defaults in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let work = UUID(), origin = "https://meet.example"
                SitePermissions.remember("allow", subject: PermissionSubject.media(.camera), origin: origin, profile: Profile.defaultID)
                SitePermissions.remember("mini", subject: PermissionSubject.popups, origin: origin, profile: Profile.defaultID)
                #expect(SitePermissions.rememberTemporary("allow", subject: "location", origin: origin, profile: Profile.defaultID))
                #expect(SitePermissions.rememberTemporary("screen", subject: "screen", origin: origin, profile: work))
                let simple = try #require(defaults.dictionary(forKey: "SitePermissions"))
                let actions = try #require(defaults.dictionary(forKey: "SitePermissionActions"))
                #expect(simple["\(origin)|camera"] as? Bool == true)
                #expect(actions["\(origin)|popups"] as? String == "mini")
                #expect(!(simple.keys.contains { $0.contains("location") || $0.contains("screen") }))
                #expect(!(actions.keys.contains { $0.contains("location") || $0.contains("screen") }))
                #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID))?["\(origin)|location"] != nil)
                #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: work))?["\(origin)|screen"] != nil)

                let plain = ZigzagBackup.settingOwner(ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID))
                #expect(plain.carried && plain.profile == nil)
                let perProfile = ZigzagBackup.settingOwner(ProfileKey.sitePermissionTemporary.name(in: work))
                #expect(perProfile.carried && perProfile.profile == work)
                #expect(ZigzagBackup.settingOwner(ProfileKey.sitePermissionTemporary.name(in: work)).carried)
            }
        }
    }

    @Test func restoringPermissionsEndsOnlyTheGrantsThatWereRemoved() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { defaults in
                SitePermissions.now = { Date(timeIntervalSince1970: 1_800_000_000) }
                let profile = Profile.defaultID, other = UUID()
                let origin = "https://call.example"
                SitePermissions.setTemporaryGrant(for: .microphone, origin: origin, profile: profile)
                let backup = ZigzagBackup.settings(from: defaults, profiles: [profile])
                SitePermissions.setTemporaryGrant(for: .camera, origin: origin, profile: profile)
                SitePermissions.setTemporaryGrant(for: .camera, origin: origin, profile: other)
                var ended: [(SitePermission, String, UUID)] = []
                let token = SitePermissions.temporaryEnded.observe { ended.append($0) }
                defer { token.cancel() }

                let before = SitePermissions.answers(in: [profile, other])
                ZigzagBackup.apply(backup, to: defaults, profiles: [profile, other])
                SitePermissions.answersReplaced(since: before)
                #expect(ended.map { $0.0 } == [.camera])
                #expect(ended.map { $0.1 } == [origin])
                #expect(ended.map { $0.2 } == [profile])
                #expect(SitePermissions.temporaryGrant(for: .microphone, origin: origin, profile: profile) != nil)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: other) != nil)

                let unchanged = SitePermissions.answers(in: [profile, other])
                ZigzagBackup.apply(backup, to: defaults, profiles: [profile, other])
                SitePermissions.answersReplaced(since: unchanged)
                #expect(ended.count == 1)
            }
        }
    }

    @Test func aOneDayGrantBackupRoundTripKeepsIntegerAndFractionalEpochs() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { source in
                let before = SitePermissions.now
                SitePermissions.now = { Date(timeIntervalSince1970: 1_700_000_000) }
                defer { SitePermissions.now = before }
                let valid: [String: Any] = [
                    "https://int.example|camera": ["action": "allow", "expiresAt": 1_800_086_400],
                    "https://frac.example|microphone": ["action": "allow", "expiresAt": 1_800_086_400.75],
                ]
                var raw = valid
                raw["https://missing.example|camera"] = ["expiresAt": 1_800_086_400]
                raw["https://string.example|camera"] = ["action": "allow", "expiresAt": "tomorrow"]
                raw["https://bool.example|camera"] = ["action": "allow", "expiresAt": true]
                raw["https://unknown.example|camera"] = ["action": "block", "expiresAt": 1_800_086_400]
                raw["https://unsupported.example|downloads"] = ["action": "allow", "expiresAt": 1_800_086_400]
                source.set(raw, forKey: ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID))
                let settings = ZigzagBackup.settings(from: source, profiles: [Profile.defaultID])
                let data = try JSONEncoder().encode(settings)
                let decoded = try JSONDecoder().decode(ZigzagBackup.Settings.self, from: data)
                let suite = "SitePermissionsPolicyTests-roundtrip-\(UUID().uuidString)"
                let destination = try #require(UserDefaults(suiteName: suite))
                defer { destination.removeScratchSuite(suite) }
                _ = ZigzagBackup.apply(decoded, to: destination, profiles: [Profile.defaultID])
                let beforeDefaults = SitePermissions.defaults
                SitePermissions.defaults = destination
                defer { SitePermissions.defaults = beforeDefaults }
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: "https://int.example", profile: Profile.defaultID)?.expiresAt
                            .timeIntervalSince1970 == 1_800_086_400)
                #expect(SitePermissions.temporaryGrant(for: .microphone, origin: "https://frac.example", profile: Profile.defaultID)?.expiresAt
                            .timeIntervalSince1970 == 1_800_086_400.75)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: "https://missing.example", profile: Profile.defaultID) == nil)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: "https://string.example", profile: Profile.defaultID) == nil)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: "https://bool.example", profile: Profile.defaultID) == nil)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: "https://unknown.example", profile: Profile.defaultID) == nil)
                #expect(SitePermissions.temporaryGrant(for: .downloads, origin: "https://unsupported.example", profile: Profile.defaultID) == nil)
                // Expiry prunes malformed entries and keeps the still-active valid ones.
                SitePermissions.expireTemporaryGrants()
                let stored = try #require(destination.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID)))
                #expect(Set(stored.keys) == Set(valid.keys))
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: "https://int.example", profile: Profile.defaultID) != nil)
                #expect(SitePermissions.temporaryGrant(for: .microphone, origin: "https://frac.example", profile: Profile.defaultID) != nil)
            }
        }
    }

    @Test func aOneDayGrantRevokeReturnsToAskAndSignals() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let origin = "https://revoke.example"
                var ended: [(SitePermission, String, UUID)] = []
                let token = SitePermissions.temporaryEnded.observe { ended.append(($0, $1, $2)) }
                defer { token.cancel() }
                var changed = 0
                let changedToken = SitePermissions.changed.observe { changed += 1 }
                defer { changedToken.cancel() }
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: origin, profile: Profile.defaultID))
                #expect(SitePermissions.rememberTemporary("allow", subject: "microphone", origin: origin, profile: Profile.defaultID))
                changed = 0
                SitePermissions.revokeTemporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.temporaryGrant(for: .microphone, origin: origin, profile: Profile.defaultID) != nil)
                #expect(SitePermissions.choice(.camera, origin: origin, profile: Profile.defaultID) == .ask)
                #expect(SitePermissions.decision(origin: origin, type: .camera, profile: Profile.defaultID) == nil)
                #expect(ended.map { $0.0 } == [.camera])
                #expect(ended.map { $0.1 } == [origin])
                #expect(ended.map { $0.2 } == [Profile.defaultID])
                #expect(changed == 1)
                // Nothing left to revoke: no signal or change this time.
                ended.removeAll()
                changed = 0
                SitePermissions.revokeTemporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID)
                #expect(ended.isEmpty)
                #expect(changed == 0)
            }
        }
    }

    @Test func aFreshScreenGrantDoesNotReuseAnExpiredFullScreenChoice() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                let host = "https://call.example"
                let profile = Profile.defaultID
                try #require(SitePermissions.rememberTemporary("screen", subject: "screen", origin: host, profile: profile))
                SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
                SitePermissions.setRowChoice(.oneDay, for: .screen, origin: host, profile: profile)
                #expect(SitePermissions.temporaryAction("screen", origin: host, profile: profile) == "allow")
            }
        }
    }

    @Test func aNewSiteChoiceDoesNotRenewAnExpiredEmbeddedGrant() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let profile = Profile.defaultID
                for choice in [PermissionRowChoice.oneDay, .allow] {
                    SitePermissions.now = { start }
                    let host = choice == .oneDay ? "https://day.example" : "https://always.example"
                    let embed = host + "|embed:https://call.example"
                    try #require(SitePermissions.rememberTemporary("allow", subject: "camera", origin: embed, profile: profile))
                    SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
                    SitePermissions.setRowChoice(choice, for: .camera, origin: host, profile: profile)
                    #expect(SitePermissions.effectiveAction("camera", origin: host, profile: profile) == "allow")
                    #expect(SitePermissions.effectiveAction("camera", origin: embed, profile: profile) == nil)
                }
            }
        }
    }

    @Test func aNewPromptGrantEndsThePreviousCaptureBeforeItsTimerFires() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                let host = "https://call.example"
                let profile = Profile.defaultID
                SitePermissions.setTemporaryGrant(for: .camera, origin: host, profile: profile)
                var ended = 0
                let token = SitePermissions.temporaryEnded.observe { signal in
                    if signal.0 == .camera && signal.1 == host && signal.2 == profile { ended += 1 }
                }
                defer { token.cancel() }
                SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
                try #require(SitePermissions.rememberTemporary("allow", subject: "camera", origin: host, profile: profile))
                #expect(ended == 1)
                SitePermissions.expireTemporaryGrants()
                #expect(ended == 1)
                #expect(SitePermissions.temporaryAction("camera", origin: host, profile: profile) == "allow")
            }
        }
    }

    @Test func revokingADueGrantBeforeItsTimerFiresEndsCaptureOnce() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                SitePermissions.now = { start }
                let origin = "https://call.example"
                let profile = Profile.defaultID
                SitePermissions.setTemporaryGrant(for: .camera, origin: origin, profile: profile)
                // Rescheduling after the first removal expires every other due grant immediately.
                // Give each action its own cutoff so both remove a grant before its timer fires.
                let secondStart = start.addingTimeInterval(60)
                SitePermissions.now = { secondStart }
                SitePermissions.setTemporaryGrant(for: .microphone, origin: origin, profile: profile)
                var ended: [SitePermission] = []
                let token = SitePermissions.temporaryEnded.observe { signal in
                    if signal.1 == origin && signal.2 == profile { ended.append(signal.0) }
                }
                defer { token.cancel() }

                SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
                SitePermissions.revokeTemporaryGrant(for: .camera, origin: origin, profile: profile)
                #expect(ended == [.camera])
                SitePermissions.now = { secondStart.addingTimeInterval(SitePermissions.temporaryLifetime) }
                SitePermissions.setRowChoice(.ask, for: .microphone, origin: origin, profile: profile)
                #expect(ended == [.camera, .microphone])
                SitePermissions.expireTemporaryGrants()
                #expect(ended == [.camera, .microphone])
            }
        }
    }

    @Test func aOneDayGrantExpirySignalsAndClearsPageAnswers() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let origin = "https://expire-signal.example"
                let lifetime = SitePermissions.temporaryLifetime
                var ended: [(SitePermission, String, UUID)] = []
                let token = SitePermissions.temporaryEnded.observe { ended.append(($0, $1, $2)) }
                defer { token.cancel() }
                var changed = 0
                let changedToken = SitePermissions.changed.observe { changed += 1 }
                defer { changedToken.cancel() }
                #expect(SitePermissions.rememberTemporary("allow", subject: "notifications", origin: origin, profile: Profile.defaultID))
                changed = 0
                SitePermissions.now = { start.addingTimeInterval(lifetime) }
                SitePermissions.expireTemporaryGrants()
                #expect(SitePermissions.temporaryGrant(for: .notifications, origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.choice(.notifications, origin: origin, profile: Profile.defaultID) == .ask)
                #expect(ended.count == 1)
                #expect(ended.map { $0.0 } == [.notifications])
                #expect(ended.map { $0.1 } == [origin])
                #expect(ended.map { $0.2 } == [Profile.defaultID])
                #expect(changed == 1)
                // A second pass finds nothing and does not signal again.
                ended.removeAll()
                changed = 0
                SitePermissions.expireTemporaryGrants()
                #expect(ended.isEmpty)
                #expect(changed == 0)

                // Exact-key page clear touches only that embedded permission, not the host page or another permission.
                let embedded = "\(origin)|embed:https://call.example"
                var page = PagePermissionAnswers()
                page.note("allow", key: origin, kind: "camera")
                page.note("allow", key: embedded, kind: "camera")
                page.note("allow", key: embedded, kind: "location")
                page.forget(kind: "camera", key: embedded)
                #expect(page.action(key: origin, kind: "camera") == "allow")
                #expect(page.action(key: embedded, kind: "camera") == nil)
                #expect(page.action(key: embedded, kind: "location") == "allow")
            }
        }
    }

    @Test func aOneDayGrantIsIgnoredForUnsupportedPermissions() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { defaults in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let origin = "https://unsupported.example"
                #expect(!SitePermissions.rememberTemporary("allow", subject: "downloads", origin: origin, profile: Profile.defaultID))
                #expect(!SitePermissions.rememberTemporary("allow", subject: "apps", origin: origin, profile: Profile.defaultID))
                #expect(!SitePermissions.rememberTemporary("allow", subject: "popups", origin: origin, profile: Profile.defaultID))
                #expect(!SitePermissions.rememberTemporary("allow", subject: "webRTC", origin: origin, profile: Profile.defaultID))
                #expect(!SitePermissions.rememberTemporary("allow", subject: PermissionSubject.app("zoommtg"), origin: origin,
                                                            profile: Profile.defaultID))
                #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID)) == nil)

                let tab = Tab(url: URL(string: origin), spaceID: UUID())
                for subject in ["downloads", "apps", "popups", "webRTC"] {
                    #expect(SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: false, scope: .oneDay),
                                                           subject: subject, origin: origin, tab: tab, isPrivate: false,
                                                           profile: Profile.defaultID))
                    #expect(SitePermissions.temporaryAction(subject, origin: origin, profile: Profile.defaultID) == nil)
                    #expect(tab.permissionAnswers.answer(key: origin, kind: subject) == true)
                }
                let appTab = Tab(url: URL(string: origin), spaceID: UUID())
                #expect(SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: false, scope: .oneDay),
                                                       subject: PermissionSubject.app("zoommtg"), origin: origin, tab: appTab,
                                                       isPrivate: false, profile: Profile.defaultID))
                #expect(appTab.permissionAnswers.answer(key: origin, kind: PermissionSubject.app("zoommtg")) == true)
                #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: Profile.defaultID)) == nil)

                // Row choices and setTemporaryGrant do not touch unsupported permissions or their kept answers.
                SitePermissions.remember("allow", subject: "downloads", origin: origin, profile: Profile.defaultID)
                SitePermissions.setTemporaryGrant(for: .downloads, origin: origin, profile: Profile.defaultID)
                SitePermissions.setRowChoice(.oneDay, for: .downloads, origin: origin, profile: Profile.defaultID)
                #expect(SitePermissions.action("downloads", origin: origin, profile: Profile.defaultID) == "allow")
                #expect(SitePermissions.temporaryGrant(for: .downloads, origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.rowChoice(.downloads, origin: origin, profile: Profile.defaultID) == .allow)
                #expect(!SitePermissions.rememberTemporary("allow", subject: "downloads", origin: "https://other.example",
                                                            profile: Profile.defaultID))
            }
        }
    }

    @Test func aHeadlessProfileDoesNotReadTemporaryGrant() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { defaults in
                let library = Library.shared
                let space = library.headlessSpace()
                let profile = try #require(library.directory.headless)
                defer {
                    _ = library.removeProfile(profile.id)
                    library.finishedRemovingProfile(profile.id)
                }
                #expect(Profiles.shared.profile(profile.id).getsYourData == false)
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let origin = "https://headless.example"
                defaults.set(["\(origin)|camera": ["action": "allow", "expiresAt": start.addingTimeInterval(3600).timeIntervalSince1970]],
                             forKey: ProfileKey.sitePermissionTemporary.name(in: profile.id))
                #expect(SitePermissions.temporaryAction("camera", origin: origin, profile: profile.id) == nil)
                #expect(SitePermissions.effectiveAction("camera", origin: origin, profile: profile.id) == nil)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: profile.id) == nil)
                #expect(SitePermissions.temporaryKeys(for: .camera, on: origin, profile: profile.id, includeExpired: true).isEmpty)
                #expect(SitePermissions.rowChoice(.camera, origin: origin, profile: profile.id) == .ask)
                #expect(SitePermissions.choice(.camera, origin: origin, profile: profile.id) == .ask)
                #expect(!SitePermissions.hasDecision(.camera, origin: origin, profile: profile.id))
                #expect(!SitePermissions.sites(profile: profile.id).contains(origin))

                #expect(!SitePermissions.rememberTemporary("allow", subject: "camera", origin: "https://new.example", profile: profile.id))
                SitePermissions.setTemporaryGrant(for: .camera, origin: "https://new.example", profile: profile.id)
                SitePermissions.setRowChoice(.oneDay, for: .camera, origin: "https://new.example", profile: profile.id)
                #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: profile.id))?["https://new.example|camera"] == nil)

                // Page-only fallback still works on a headless tab, writing no temp.
                let tab = Tab(url: URL(string: origin), spaceID: space.id)
                #expect(tab.profile.getsYourData == false)
                #expect(SitePermissions.rememberAnswer(PermissionAnswer(action: "allow", remember: false, scope: .oneDay),
                                                       subject: "camera", origin: "https://fallback.example", tab: tab, isPrivate: false,
                                                       profile: profile.id))
                #expect(tab.permissionAnswers.answer(key: "https://fallback.example", kind: "camera") == true)
                #expect(defaults.dictionary(forKey: ProfileKey.sitePermissionTemporary.name(in: profile.id))?["https://fallback.example|camera"] == nil)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: profile.id) == nil)
            }
        }
    }

    @Test func aPrivateRowCannotOverwriteAGrantMadeWhileItsMenuWasOpen() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let host = "https://meet.example", frame = "\(host)|embed:https://call.example"
                let profile = Profile.defaultID
                SitePermissions.remember("deny", subject: "camera", origin: frame, profile: profile)
                try #require(SitePermissions.rememberTemporary("allow", subject: "camera", origin: host, profile: profile))
                let grant = try #require(SitePermissions.temporaryGrant(for: .camera, origin: host, profile: profile))
                for choice in [PermissionRowChoice.ask, .block, .allow, .oneDay] {
                    SitePermissions.setRowChoice(choice, for: .camera, origin: host, profile: profile, isPrivate: true)
                    #expect(SitePermissions.temporaryGrant(for: .camera, origin: host, profile: profile) == grant)
                    #expect(SitePermissions.action("camera", origin: host, profile: profile) == nil)
                    #expect(SitePermissions.action("camera", origin: frame, profile: profile) == "deny")
                }
            }
        }
    }

    @Test func aEmbeddedTempGrantShowsInHostRowAndRevokes() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let host = "https://meet.example"
                let embed = "\(host)|embed:https://call.example"
                let embedKey = "\(embed)|camera"
                let siteKey = "\(host)|camera"
                var ended: [(SitePermission, String, UUID)] = []
                let token = SitePermissions.temporaryEnded.observe { ended.append(($0, $1, $2)) }
                defer { token.cancel() }

                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: embed, profile: Profile.defaultID))
                #expect(SitePermissions.temporaryKeys(for: .camera, on: host, profile: Profile.defaultID, includeExpired: true) == [embedKey])
                #expect(SitePermissions.hasDecision(.camera, origin: host, profile: Profile.defaultID))
                #expect(SitePermissions.shown(origin: host, isPrivate: false, profile: Profile.defaultID).contains(.camera))
                #expect(SitePermissions.sites(profile: Profile.defaultID).contains(host))
                #expect(SitePermissions.choice(.camera, origin: host, profile: Profile.defaultID) == .allow)
                #expect(SitePermissions.rowChoice(.camera, origin: host, profile: Profile.defaultID) == .oneDay)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: host, profile: Profile.defaultID)?.expiresAt
                        == start.addingTimeInterval(SitePermissions.temporaryLifetime))

                // A site key and an embedded key keep their own expiry and action when For One Day is re-selected.
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: host, profile: Profile.defaultID,
                                                           now: start.addingTimeInterval(1200)))
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: host, profile: Profile.defaultID)?.expiresAt
                        == start.addingTimeInterval(SitePermissions.temporaryLifetime))
                let siteExpiry = start.addingTimeInterval(SitePermissions.temporaryLifetime + 1200)
                let embedExpiry = start.addingTimeInterval(SitePermissions.temporaryLifetime)
                SitePermissions.setTemporaryGrant(for: .camera, origin: host, profile: Profile.defaultID, now: start.addingTimeInterval(5000))
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: host, profile: Profile.defaultID)?.expiresAt == embedExpiry)
                #expect(SitePermissions.temporaryKeys(for: .camera, on: host, profile: Profile.defaultID, includeExpired: true).sorted() == [siteKey, embedKey].sorted())
                // Verify both keys kept their expiry through a re-select.
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: embed, profile: Profile.defaultID)?.expiresAt == embedExpiry)

                // Screen sharing keeps each key's action on a re-select with no explicit action.
                let screenEmbed = "\(embed)|screen"
                let screenSite = "\(host)|screen"
                #expect(SitePermissions.rememberTemporary("screen", subject: "screen", origin: host, profile: Profile.defaultID))
                #expect(SitePermissions.rememberTemporary("allow", subject: "screen", origin: embed, profile: Profile.defaultID))
                SitePermissions.setTemporaryGrant(for: .screen, origin: host, profile: Profile.defaultID, now: start.addingTimeInterval(5000))
                #expect(SitePermissions.temporaryAction("screen", origin: host, profile: Profile.defaultID) == "screen")
                #expect(SitePermissions.temporaryAction("screen", origin: embed, profile: Profile.defaultID) == "allow")
                #expect(SitePermissions.temporaryGrant(for: .screen, origin: host, profile: Profile.defaultID) != nil)

                // Revoking removes every site + embedded camera temp key and signals per exact key.
                ended.removeAll()
                SitePermissions.revokeTemporaryGrant(for: .camera, origin: host, profile: Profile.defaultID)
                #expect(SitePermissions.temporaryKeys(for: .camera, on: host, profile: Profile.defaultID, includeExpired: true).isEmpty)
                #expect(ended.map { $0.0 } == [.camera, .camera])
                #expect(ended.map { $0.1 } == [host, embed])
                #expect(SitePermissions.choice(.camera, origin: host, profile: Profile.defaultID) == .ask)

                // Ask clears embedded temps and signals with the embedded key origin.
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: embed, profile: Profile.defaultID))
                ended.removeAll()
                SitePermissions.setRowChoice(.ask, for: .camera, origin: host, profile: Profile.defaultID)
                #expect(SitePermissions.temporaryKeys(for: .camera, on: host, profile: Profile.defaultID, includeExpired: true).isEmpty)
                #expect(ended.map { $0.1 } == [embed])

                // Allow writes permanent to the site key and a temp-only embedded key, with no expiry signal.
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: embed, profile: Profile.defaultID))
                ended.removeAll()
                SitePermissions.setRowChoice(.allow, for: .camera, origin: host, profile: Profile.defaultID)
                #expect(SitePermissions.temporaryKeys(for: .camera, on: host, profile: Profile.defaultID, includeExpired: true).isEmpty)
                #expect(ended.isEmpty)
                #expect(SitePermissions.action("camera", origin: embed, profile: Profile.defaultID) == "allow")
                #expect(SitePermissions.action("camera", origin: host, profile: Profile.defaultID) == "allow")
                #expect(SitePermissions.rowChoice(.camera, origin: host, profile: Profile.defaultID) == .allow)
                _ = (screenEmbed, screenSite)
            }
        }
    }

    @Test func aTemporaryEndedPerRemovedKeyUsesExactPermanentCheck() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { defaults in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let host = "https://host.example"
                let embed = "\(host)|embed:https://frame.example"
                let profile = Profile.defaultID
                var ended: [(SitePermission, String, UUID)] = []
                let token = SitePermissions.temporaryEnded.observe { ended.append((($0.0), $0.1, $0.2)) }
                defer { token.cancel() }
                let tempKey = ProfileKey.sitePermissionTemporary.name(in: profile)
                func rawTemps(_ entries: [String: [String: Any]]) {
                    defaults.set(entries, forKey: tempKey)
                }
                func grant(_ origin: String, _ subject: String, _ expiry: Date) -> [String: Any] {
                    ["action": "allow", "expiresAt": expiry.timeIntervalSince1970]
                }

                // Expiry: exact key with a permanent answer is dropped silently; host permanent doesn't cover an embedded key.
                SitePermissions.remember("allow", subject: "camera", origin: host, profile: profile)
                rawTemps([
                    "\(host)|camera": grant(host, "camera", start.addingTimeInterval(100)),
                    "\(embed)|camera": grant(embed, "camera", start.addingTimeInterval(100)),
                ])
                SitePermissions.expireTemporaryGrants(now: start.addingTimeInterval(100))
                #expect(ended.map { $0.1 } == [embed])
                #expect(ended.map { $0.0 } == [.camera])
                #expect(SitePermissions.action("camera", origin: host, profile: profile) == "allow")

                // Expiry deterministic order when both go and neither key has a permanent answer.
                SitePermissions.forgetEverything(origin: host, profile: profile)
                ended.removeAll()
                rawTemps([
                    "\(host)|camera": grant(host, "camera", start.addingTimeInterval(100)),
                    "\(embed)|camera": grant(embed, "camera", start.addingTimeInterval(100)),
                ])
                SitePermissions.expireTemporaryGrants(now: start.addingTimeInterval(100))
                #expect(ended.map { $0.1 } == [host, embed])

                // Revoke with an exact permanent answer on the embedded key: only the unbacked site key signals.
                SitePermissions.remember("allow", subject: "microphone", origin: embed, profile: profile)
                rawTemps([
                    "\(host)|microphone": grant(host, "microphone", start.addingTimeInterval(500)),
                    "\(embed)|microphone": grant(embed, "microphone", start.addingTimeInterval(500)),
                ])
                ended.removeAll()
                SitePermissions.revokeTemporaryGrant(for: .microphone, origin: host, profile: profile)
                #expect(ended.map { $0.1 } == [host])

                // Asking again revokes both camera grants. Rescheduling also ends the overdue
                // location grant, even if no earlier test has started the expiry timer.
                SitePermissions.startTemporaryGrantExpiry()
                SitePermissions.forgetEverything(origin: host, profile: profile)
                SitePermissions.remember("allow", subject: "camera", origin: host, profile: profile)
                rawTemps([
                    "\(host)|camera": grant(host, "camera", start.addingTimeInterval(500)),
                    "\(embed)|camera": grant(embed, "camera", start.addingTimeInterval(500)),
                    "\(host)|location": grant(host, "location", start.addingTimeInterval(-10)),
                ])
                ended.removeAll()
                SitePermissions.setRowChoice(.ask, for: .camera, origin: host, profile: profile)
                #expect(ended.map { $0.1 } == [host, host, embed])
                #expect(ended.map { $0.0 } == [.location, .camera, .camera])

                // Forget clears only camera/microphone temps, leaving notifications alone.
                SitePermissions.forgetEverything(origin: host, profile: profile)
                rawTemps([
                    "\(host)|camera": grant(host, "camera", start.addingTimeInterval(500)),
                    "\(embed)|camera": grant(embed, "camera", start.addingTimeInterval(500)),
                    "\(embed)|microphone": grant(embed, "microphone", start.addingTimeInterval(500)),
                    "\(host)|notifications": grant(host, "notifications", start.addingTimeInterval(500)),
                ])
                ended.removeAll()
                SitePermissions.forget(origin: host, profile: profile)
                #expect(ended.map { $0.1 } == [host, embed, embed])
                #expect(ended.map { $0.0 } == [.camera, .camera, .microphone])
                #expect(SitePermissions.temporaryGrant(for: .notifications, origin: host, profile: profile) != nil)
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: host, profile: profile) == nil)

                // Reset clears all permissions for the site and signals every removed active temp.
                SitePermissions.forgetEverything(origin: host, profile: profile)
                rawTemps([
                    "\(host)|camera": grant(host, "camera", start.addingTimeInterval(500)),
                    "\(embed)|location": grant(embed, "location", start.addingTimeInterval(500)),
                ])
                ended.removeAll()
                SitePermissions.reset(origin: host, profile: profile, tabs: [])
                #expect(ended.map { $0.0 } == [.camera, .location])
                #expect(ended.map { $0.1 } == [host, embed])
                #expect(SitePermissions.sites(profile: profile).isEmpty)

                // Allow/Block writes permanent to site + embedded target keys, so removing temps signals nothing.
                SitePermissions.forgetEverything(origin: host, profile: profile)
                rawTemps([
                    "\(embed)|camera": grant(embed, "camera", start.addingTimeInterval(500)),
                ])
                ended.removeAll()
                SitePermissions.setRowChoice(.allow, for: .camera, origin: host, profile: profile)
                #expect(ended.isEmpty)
                #expect(SitePermissions.action("camera", origin: embed, profile: profile) == "allow")
                #expect(SitePermissions.action("camera", origin: host, profile: profile) == "allow")
                SitePermissions.remember("deny", subject: "location", origin: host, profile: profile)
                rawTemps(["\(embed)|location": grant(embed, "location", start.addingTimeInterval(500))])
                ended.removeAll()
                SitePermissions.setChoice(.block, for: .location, origin: host, profile: profile)
                #expect(ended.isEmpty)
                #expect(SitePermissions.action("location", origin: embed, profile: profile) == "deny")
                #expect(SitePermissions.action("location", origin: host, profile: profile) == "deny")
            }
        }
    }

    @Test func aOneDayGrantIsInNotificationAndLocationDecisions() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let before = SitePermissions.now
                SitePermissions.now = { start }
                defer { SitePermissions.now = before }
                let origin = "https://decisions.example"
                #expect(SitePermissions.rememberTemporary("allow", subject: "notifications", origin: origin, profile: Profile.defaultID))
                #expect(SitePermissions.rememberTemporary("allow", subject: "location", origin: origin, profile: Profile.defaultID))
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: origin, profile: Profile.defaultID))
                #expect(SitePermissions.notifications(origin: origin, profile: Profile.defaultID) == true)
                #expect(SitePermissions.location(origin: origin, profile: Profile.defaultID) == true)
                #expect(SitePermissions.notificationDecisions(profile: Profile.defaultID)[origin] == true)
                #expect(SitePermissions.locationDecisions(origin: origin, profile: Profile.defaultID) == [true])
                #expect(SitePermissions.mediaDecisions(origin: origin, profile: Profile.defaultID) == [true])

                SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
                #expect(SitePermissions.notifications(origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.location(origin: origin, profile: Profile.defaultID) == nil)
                #expect(SitePermissions.notificationDecisions(profile: Profile.defaultID)[origin] == nil)
                #expect(SitePermissions.locationDecisions(origin: origin, profile: Profile.defaultID).isEmpty)
                #expect(SitePermissions.mediaDecisions(origin: origin, profile: Profile.defaultID).isEmpty)
                SitePermissions.expireTemporaryGrants()
                #expect(SitePermissions.sites(profile: Profile.defaultID).isEmpty)
            }
        }
    }

    @Test func aOneDayGrantKnownAnswerKeepsItsScope() {
        let tempOnly = SitePermissions.knownAnswer(site: nil, page: nil, temporary: true)
        #expect(tempOnly?.action == "allow")
        #expect(tempOnly?.remember == false)
        #expect(tempOnly?.scope == .oneDay)
        let tempBeatsPage = SitePermissions.knownAnswer(site: nil, page: false, temporary: true)
        #expect(tempBeatsPage?.action == "allow")
        #expect(tempBeatsPage?.scope == .oneDay)
        #expect(tempBeatsPage?.remember == false)
        let page = SitePermissions.knownAnswer(site: nil, page: true, temporary: false)
        #expect(page?.action == "allow")
        #expect(page?.scope == .page)
        #expect(page?.remember == false)
        #expect(SitePermissions.knownAnswer(site: nil, page: nil, temporary: false) == nil)
    }

    @Test func aKnownAnswerSiteWinsOverTemporaryAndPage() {
        let siteAllow = SitePermissions.knownAnswer(site: true, page: false, temporary: true)
        #expect(siteAllow?.action == "allow")
        #expect(siteAllow?.remember == true)
        #expect(siteAllow?.scope == .site)
        let siteDeny = SitePermissions.knownAnswer(site: false, page: true, temporary: true)
        #expect(siteDeny?.action == "deny")
        #expect(siteDeny?.remember == true)
        #expect(siteDeny?.scope == .site)
        let tempOnly = SitePermissions.knownAnswer(site: nil, page: false, temporary: true)
        #expect(tempOnly?.action == "allow")
        #expect(tempOnly?.remember == false)
        #expect(tempOnly?.scope == .oneDay)
        let pageOnly = SitePermissions.knownAnswer(site: nil, page: true, temporary: false)
        #expect(pageOnly?.action == "allow")
        #expect(pageOnly?.remember == false)
        #expect(pageOnly?.scope == .page)
    }

    @Test func aTemporaryExpiryUsesEarliestGrantAcrossProfiles() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let lifetime = SitePermissions.temporaryLifetime
                let previousScheduler = SitePermissions.temporaryExpiryScheduler
                var requested: [Date] = []
                var cancels = 0
                SitePermissions.temporaryExpiryScheduler = { date, _ in
                    requested.append(date)
                    return { cancels += 1 }
                }
                defer {
                    SitePermissions.rescheduleTemporaryExpiry(now: start)
                    SitePermissions.temporaryExpiryScheduler = previousScheduler
                }
                SitePermissions.startTemporaryGrantExpiry()
                requested.removeAll()
                let a = Profile.defaultID, b = UUID()
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: "https://a.example", profile: b, now: start))
                #expect(requested.last == start.addingTimeInterval(lifetime))
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: "https://a.example", profile: a,
                                                           now: start.addingTimeInterval(3600)))
                #expect(requested.last == start.addingTimeInterval(lifetime))
                #expect(SitePermissions.nextTemporaryExpiry(now: start) == start.addingTimeInterval(lifetime))

                let beforeRevokeCancels = cancels
                SitePermissions.revokeTemporaryGrant(for: .camera, origin: "https://a.example", profile: b, now: start)
                #expect(requested.last == start.addingTimeInterval(lifetime + 3600))
                #expect(cancels > beforeRevokeCancels)

                #expect(SitePermissions.rememberTemporary("allow", subject: "location", origin: "https://a.example", profile: a,
                                                           now: start.addingTimeInterval(1800)))
                #expect(requested.last == start.addingTimeInterval(lifetime + 1800))
                SitePermissions.expireTemporaryGrants(now: start.addingTimeInterval(lifetime + 1800))
                #expect(SitePermissions.temporaryGrant(for: .location, origin: "https://a.example", profile: a) == nil)
                #expect(requested.last == start.addingTimeInterval(lifetime + 3600))
                SitePermissions.expireTemporaryGrants(now: start.addingTimeInterval(lifetime + 3600))
                #expect(requested.last == start.addingTimeInterval(lifetime + 3600))
                #expect(SitePermissions.nextTemporaryExpiry(now: start.addingTimeInterval(lifetime + 3600)) == nil)
            }
        }
    }

    @Test func editingAnotherGrantExpiresTheOneAlreadyDue() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let lifetime = SitePermissions.temporaryLifetime
                let previousScheduler = SitePermissions.temporaryExpiryScheduler
                let beforeNow = SitePermissions.now
                var requested: [Date] = []
                SitePermissions.now = { start }
                SitePermissions.temporaryExpiryScheduler = { date, _ in
                    requested.append(date)
                    return {}
                }
                defer {
                    SitePermissions.now = beforeNow
                    SitePermissions.rescheduleTemporaryExpiry(now: start)
                    SitePermissions.temporaryExpiryScheduler = previousScheduler
                }
                var ended: [(SitePermission, String, UUID)] = []
                let token = SitePermissions.temporaryEnded.observe { ended.append(($0, $1, $2)) }
                defer { token.cancel() }
                SitePermissions.startTemporaryGrantExpiry()
                let profile = Profile.defaultID
                let first = "https://first.example"
                let second = "https://second.example"
                #expect(SitePermissions.rememberTemporary("allow", subject: "location", origin: first, profile: profile))
                let due = start.addingTimeInterval(lifetime)
                #expect(requested.last == due)

                // The first grant is due, but its timer hasn't fired; editing another site must still expire it.
                let editAt = due.addingTimeInterval(1)
                SitePermissions.now = { editAt }
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: second, profile: profile))
                #expect(ended.map { $0.0 } == [.location])
                #expect(ended.map { $0.1 } == [first])
                #expect(SitePermissions.temporaryKeys(for: .location, on: first, profile: profile, includeExpired: true).isEmpty)
                #expect(SitePermissions.temporaryAction("location", origin: first, profile: profile) == nil)
                #expect(requested.last == editAt.addingTimeInterval(lifetime))
            }
        }
    }

    @Test func aTemporaryExpiryWakeOrClockChangeExpiresAndReschedules() async throws {
        try await withIsolatedSitePermissions {
            try withDefaults { _ in
                let start = Date(timeIntervalSince1970: 1_800_000_000)
                let lifetime = SitePermissions.temporaryLifetime
                let previousScheduler = SitePermissions.temporaryExpiryScheduler
                var requested: [Date] = []
                var cancels = 0
                SitePermissions.temporaryExpiryScheduler = { date, _ in
                    requested.append(date)
                    return { cancels += 1 }
                }
                let beforeNow = SitePermissions.now
                SitePermissions.now = { start }
                defer {
                    SitePermissions.now = beforeNow
                    SitePermissions.rescheduleTemporaryExpiry(now: start)
                    SitePermissions.temporaryExpiryScheduler = previousScheduler
                }
                var ended: [(SitePermission, String, UUID)] = []
                let token = SitePermissions.temporaryEnded.observe { ended.append(($0, $1, $2)) }
                defer { token.cancel() }
                SitePermissions.startTemporaryGrantExpiry()
                requested.removeAll()
                let origin = "https://wake.example"
                #expect(SitePermissions.rememberTemporary("allow", subject: "camera", origin: origin, profile: Profile.defaultID))
                #expect(requested.last == start.addingTimeInterval(lifetime))

                // Forward clock / wake past expiry: expire at once, signal, and reschedule.
                SitePermissions.now = { start.addingTimeInterval(lifetime + 5) }
                let beforeHandleCancels = cancels
                SitePermissions.handleTemporaryExpiryWakeOrClockChange()
                #expect(SitePermissions.temporaryGrant(for: .camera, origin: origin, profile: Profile.defaultID) == nil)
                #expect(ended.map { $0.0 } == [.camera])
                #expect(cancels > beforeHandleCancels)

                let grantAt = start.addingTimeInterval(lifetime + 10)
                #expect(SitePermissions.rememberTemporary("allow", subject: "location", origin: origin, profile: Profile.defaultID,
                                                           now: grantAt))
                let expiry = grantAt.addingTimeInterval(lifetime)
                #expect(requested.last == expiry)
                // Backward clock: still active, rescheduled with a fresh timer for the same absolute expiry.
                SitePermissions.now = { start }
                let beforeBackwardCancels = cancels
                let beforeBackwardRequests = requested.count
                SitePermissions.handleTemporaryExpiryWakeOrClockChange()
                #expect(SitePermissions.temporaryGrant(for: .location, origin: origin, profile: Profile.defaultID) != nil)
                #expect(cancels > beforeBackwardCancels)
                #expect(requested.count == beforeBackwardRequests + 1)
                #expect(requested.last == expiry)
                #expect(SitePermissions.nextTemporaryExpiry(now: start) == expiry)
            }
        }
    }
}

/// The tab that asked a popup question, recording what its host was told to open.
@MainActor
private final class RecordingTabHost: TabHost {
    var opened: [(tab: Tab, url: String, disposition: String, sender: Tab.LoadSender)] = []
    var hostWindow: NSWindow? { nil }
    func tab(_ tab: Tab, openURL url: URL, disposition: OpenDisposition, by sender: Tab.LoadSender) {
        opened.append((tab, url.absoluteString, "\(disposition)", sender))
    }
    func tab(_ tab: Tab, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction,
             features: WKWindowFeatures) -> WKWebView? { nil }
    func tabDidRequestClose(_ tab: Tab) {}
    func tabWantsToReturnToOpener(_ tab: Tab) {}
    func tab(_ tab: Tab, hoveringLink url: URL?) {}
    func tabWantsToBeShown(_ tab: Tab) {}
}

/// A non-browser window that can show questions; it's untouched for the two tab-routed destinations.
@MainActor
private final class QuestionHostStub: PromptHost {
    var window: NSWindow? { nil }
    var promptOverlay: NSView { NSView() }
    func pageFrame(showing tab: Tab) -> NSRect? { nil }
    var focusedPaneFrame: NSRect { .zero }
    var promptFrontTab: Tab? { nil }
    func promptHolds(_ tab: Tab) -> Bool { false }
    func promptShows(_ tab: Tab) -> Bool { false }
    var promptIsPrivate: Bool { false }
    var promptAccent: NSColor { .controlAccentColor }
    func observePromptTabs(_ body: @escaping () -> Void) -> SignalToken? { nil }
    var promptPageViews: [NSView] { [] }
    func clearForPrompt() {}
    var promptIsCovered: Bool { false }
    var promptAnchor: NSView? { nil }
    func promptToast(_ text: String, symbol: String, duration: TimeInterval) {}
}

/// Counts reads of the permission stores.
private nonisolated final class CountingDefaults: UserDefaults, @unchecked Sendable {
    var reads = 0
    override func dictionary(forKey defaultName: String) -> [String: Any]? {
        reads += 1
        return super.dictionary(forKey: defaultName)
    }
}
