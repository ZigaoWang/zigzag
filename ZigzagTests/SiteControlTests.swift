import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Holds an async side effect open until `open()`, for tests about ordering.
@MainActor
private final class EffectGate {
    private(set) var started = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        started = true
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in waiting.append(done) }
    }

    func open() {
        let pending = waiting
        waiting = []
        for done in pending { done.resume() }
    }
}

/// Counts cleared tracking statistics for prompt tests.
@MainActor
private final class PromptCleared {
    private(set) var value = 0
    func bump() { value += 1 }
}

/// One per-site control model (#860): Site Controls and Settings › Privacy › Sites share each control's availability,
/// titles, value, write side effects and clearing.
@MainActor
@Suite(.serialized)
struct SiteControlTests {
    private let url = URL(string: "https://www.example.com/page")!
    private let otherURL = URL(string: "https://other.com/")!
    private let site = "example.com"

    @Test func clearingCookiesReloadsThePageThatAskedEvenAfterSwitchingTabs() async throws {
        let server = try LocalPageServer { _, _ in .init(body: Data("<title>ready</title>".utf8)) }
        let site = try await server.start()
        defer { server.stop() }
        let window = WindowManager.shared.newWindow(showCommandBar: false, isPrivate: true, placement: .behind)
        defer { window.window?.close() }
        let manager = window.tabManager
        try #require(manager.privateStore != nil)
        let other = manager.newTab(url: site.appendingPathComponent("other"))
        let original = manager.newTab(url: site.appendingPathComponent("original"))
        _ = other.ensureWebView()
        _ = original.ensureWebView()
        for _ in 0..<500 {
            if [original, other].allSatisfy({ $0.webView?.title == "ready" && $0.webView?.isLoading == false }) { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require([original, other].allSatisfy { $0.webView?.title == "ready" && $0.webView?.isLoading == false })
        let first = original.documentCommits, second = other.documentCommits
        window.confirmClearCookies()
        let sheet = try #require(window.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last)
        sheet.debugConfirm()
        manager.select(other)
        for _ in 0..<500 {
            if original.documentCommits != first || other.documentCommits != second { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(original.documentCommits == first + 1)
        #expect(other.documentCommits == second)
    }

    @Test func clearingOneSiteDoesNotReopenAClosedTab() async throws {
        let tab = Tab(url: url, spaceID: UUID())
        tab.privateStore = .nonPersistent()
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        var finished = false
        BrowserWindowController.confirmClear(.cookies, of: tab, over: host) { _ in finished = true }
        let sheet = try #require(host.subviews.compactMap { $0 as? ConfirmSheet }.last)
        sheet.debugConfirm()
        tab.close()
        for _ in 0..<500 where !finished { try await Task.sleep(for: .milliseconds(20)) }
        try #require(finished)
        #expect(tab.webView == nil)
    }

    private func withStores(_ body: () throws -> Void) throws {
        let suite = "zigzag-site-control-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let pages = DarkPages.defaults, awake = KeepAwake.defaults, fullScreen = PageFullScreen.defaults
        let agents = SiteUserAgents.defaults, banners = CookieBanners.defaults, boosts = SiteBoosts.defaults
        let policyDefaults = SiteCookiePolicy.defaults, ruleStore = SiteCookiePolicy.ruleStore
        let storeIfMade = SiteCookiePolicy.storeIfMade, storeForRevoke = SiteCookiePolicy.storeForRevoke
        let logInteraction = SiteCookiePolicy.logInteraction, clearStatistics = SiteCookiePolicy.clearStatistics
        let blocking = ContentBlocker.isEnabled, allowed = ContentBlocker.allowedSites
        let tabs = SiteControl.openTabs, reload = SiteControl.reload
        DarkPages.defaults = defaults
        SiteCookiePolicy.defaults = defaults
        SiteCookiePolicy.ruleStore = nil
        SiteCookiePolicy.storeIfMade = { _ in nil }
        SiteCookiePolicy.storeForRevoke = { _ in nil }
        SiteCookiePolicy.logInteraction = { _, _, done in done() }
        SiteCookiePolicy.clearStatistics = { _, _ in }
        KeepAwake.defaults = defaults
        PageFullScreen.defaults = defaults
        SiteUserAgents.defaults = defaults
        CookieBanners.defaults = defaults
        SiteBoosts.defaults = defaults
        ContentBlocker.isEnabled = true
        ContentBlocker.allowedSites = []
        SiteControl.openTabs = { [] }
        SiteControl.reload = { _ in }
        defer {
            SiteControl.openTabs = tabs
            SiteControl.reload = reload
            DarkPages.defaults = pages
            KeepAwake.defaults = awake
            PageFullScreen.defaults = fullScreen
            SiteUserAgents.defaults = agents
            CookieBanners.defaults = banners
            SiteBoosts.defaults = boosts
            SiteCookiePolicy.defaults = policyDefaults
            SiteCookiePolicy.ruleStore = ruleStore
            SiteCookiePolicy.storeIfMade = storeIfMade
            SiteCookiePolicy.storeForRevoke = storeForRevoke
            SiteCookiePolicy.logInteraction = logInteraction
            SiteCookiePolicy.clearStatistics = clearStatistics
            ContentBlocker.isEnabled = blocking
            ContentBlocker.allowedSites = allowed
            defaults.removeScratchSuite(suite)
        }
        try body()
    }

    private func pageContext(_ address: URL? = nil, isPrivate: Bool = false) -> SiteControl.Context {
        let resolved = address ?? url
        var page = SitePanelRows.Context()
        page.isPrivate = isPrivate
        page.siteChoices = !isPrivate
        return .siteControls(site: ContentBlocker.site(of: resolved) ?? "", url: resolved, profileID: Profile.defaultID,
                             isPrivate: isPrivate, page: page)
    }

    private func settingsContext(_ site: String? = nil, url address: URL? = nil) -> SiteControl.Context {
        let name = site ?? self.site
        return .settings(site: name, url: address ?? URL(string: "https://\(name)"), profileID: Profile.defaultID)
    }

    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// Both pages offer a control exactly when Site Controls' row builder does, and Settings lists it only while the
    /// site has a kept choice of its own.
    @Test func availabilityIsSharedAcrossTheSurfaces() throws {
        try withStores {
            var c = SitePanelRows.Context()
            @MainActor func check() {
                let context = SiteControl.Context.page(c)
                let rows = SitePanelRows.rows(c)
                #expect(SiteControl.darkPage.isAvailable(in: context) == rows.contains(.darkPage))
                #expect(SiteControl.keepAwake.isAvailable(in: context) == rows.contains(.keepAwake))
                #expect(SiteControl.fullScreenFills.isAvailable(in: context) == rows.contains(.fullScreenFills))
                #expect(SiteControl.userAgent.isAvailable(in: context) == rows.contains(.userAgent))
                #expect(SiteControl.crossSiteCookies.isAvailable(in: context) == rows.contains(.crossSiteCookies))
                #expect(SiteControl.adBlocking.isAvailable(in: context) == rows.contains(.adBlocking))
                #expect(SiteControl.cookieBanners.isAvailable(in: context) == rows.contains(.cookieBanners))
                #expect(SiteControl.compatibility.isAvailable(in: context) == rows.contains(.compatibility))
            }
            check()
            c.cookieBanners = true
            c.fullScreen = true
            check()
            c.adBlocking = false
            c.siteChoices = false
            c.userAgent = false
            check()
            c = SitePanelRows.Context()
            c.cookieBanners = true
            c.fullScreen = true
            c.isPrivate = true
            c.siteChoices = false
            check()
            c = SitePanelRows.Context()
            c.isWeb = false
            c.cookieBanners = true
            c.fullScreen = true
            c.compatible = true
            check()

            let settings = settingsContext()
            for control in SiteControl.allCases { #expect(!control.isAvailable(in: settings)) }
            DarkPages.setSiteChoice(.off, for: url)
            KeepAwake.set(true, for: url)
            PageFullScreen.fill = .screen
            PageFullScreen.setChoice(.page, for: url)
            SiteUserAgents.keep(.chrome, forSite: site)
            SiteCookiePolicy.set(.blockThirdParty, forSite: site)
            ContentBlocker.setAllowed(true, on: url)
            CookieBanners.setChoice(false, for: url)
            SiteCompatibility.set(true, for: url)
            for control in SiteControl.allCases { #expect(control.isAvailable(in: settings), "\(control)") }
        }
    }

    /// Every control reads the site's value, writes it with the same effects from either surface, and clears it.
    @Test func everyControlReadsWritesAndClearsFromBothSurfaces() throws {
        try withStores {
            let contexts = [("Site Controls", pageContext()), ("Settings", settingsContext())]
            for (surface, context) in contexts {
                let dark = SiteControl.darkPage
                #expect(dark.currentValue(in: context) == .darkPage(.automatic))
                dark.write(.darkPage(.on), in: context)
                #expect(DarkPages.siteChoice(for: url) == .on)
                #expect(dark.currentValue(in: context) == .darkPage(.on))
                #expect(dark.isAvailable(in: settingsContext()), "\(surface)")
                dark.clear(in: context)
                #expect(DarkPages.siteChoice(for: url) == .automatic)
                #expect(!dark.isAvailable(in: settingsContext()), "\(surface)")

                let awake = SiteControl.keepAwake
                #expect(!awake.isOn(in: context))
                awake.write(.keepAwake(true), in: context)
                #expect(KeepAwake.sites == [site])
                #expect(awake.currentValue(in: context) == .keepAwake(true))
                #expect(awake.isAvailable(in: settingsContext()), "\(surface)")
                awake.clear(in: context)
                #expect(KeepAwake.sites.isEmpty)
                #expect(!awake.isAvailable(in: settingsContext()), "\(surface)")

                let fullScreen = SiteControl.fullScreenFills
                PageFullScreen.fill = .screen
                #expect(fullScreen.currentValue(in: context) == .fullScreenFills(.screen))
                fullScreen.write(.fullScreenFills(.page), in: context)
                #expect(PageFullScreen.choice(for: url) == .page)
                #expect(fullScreen.currentValue(in: context) == .fullScreenFills(.page))
                #expect(fullScreen.isAvailable(in: settingsContext()), "\(surface)")
                fullScreen.clear(in: context)
                #expect(PageFullScreen.choice(for: url) == nil)
                #expect(!fullScreen.isAvailable(in: settingsContext()), "\(surface)")

                let agent = SiteControl.userAgent
                #expect(agent.currentValue(in: context) == .userAgent(nil))
                agent.write(.userAgent(.chrome), in: context)
                #expect(SiteUserAgents.choice(for: url) == .chrome)
                #expect(agent.currentValue(in: context) == .userAgent(.chrome))
                #expect(agent.isAvailable(in: settingsContext()), "\(surface)")
                agent.clear(in: context)
                #expect(SiteUserAgents.choice(for: url) == nil)
                #expect(!agent.isAvailable(in: settingsContext()), "\(surface)")

                let policy = SiteControl.crossSiteCookies
                #expect(policy.currentValue(in: context) == .crossSiteCookies(nil))
                policy.write(.crossSiteCookies(.blockThirdParty), in: context)
                #expect(SiteCookiePolicy.choice(forSite: site) == .blockThirdParty)
                #expect(policy.currentValue(in: context) == .crossSiteCookies(.blockThirdParty))
                #expect(policy.isAvailable(in: settingsContext()), "\(surface)")
                policy.clear(in: context)
                #expect(SiteCookiePolicy.choice(forSite: site) == nil)
                #expect(!policy.isAvailable(in: settingsContext()), "\(surface)")

                let ads = SiteControl.adBlocking
                #expect(ads.isOn(in: context))
                ads.write(.adBlocking(false), in: context)
                #expect(ContentBlocker.isAllowed(on: url))
                #expect(ads.currentValue(in: context) == .adBlocking(false))
                #expect(ads.isAvailable(in: settingsContext()), "\(surface)")
                ads.clear(in: context)
                #expect(!ContentBlocker.isAllowed(on: url))
                #expect(!ads.isAvailable(in: settingsContext()), "\(surface)")

                let cookies = SiteControl.cookieBanners
                CookieBanners.mode = .reject
                #expect(cookies.isOn(in: context))
                cookies.write(.cookieBanners(false), in: context)
                #expect(CookieBanners.choice(for: url) == false)
                #expect(cookies.currentValue(in: context) == .cookieBanners(false))
                #expect(cookies.isAvailable(in: settingsContext()), "\(surface)")
                cookies.clear(in: context)
                #expect(CookieBanners.choice(for: url) == nil)
                #expect(!cookies.isAvailable(in: settingsContext()), "\(surface)")

                let compatibility = SiteControl.compatibility
                #expect(!compatibility.isOn(in: context))
                compatibility.write(.compatibility(true), in: context)
                #expect(SiteCompatibility.isOn(for: url))
                #expect(compatibility.currentValue(in: context) == .compatibility(true))
                #expect(compatibility.isAvailable(in: settingsContext()), "\(surface)")
                compatibility.clear(in: context)
                #expect(!SiteCompatibility.isOn(for: url))
                #expect(!compatibility.isAvailable(in: settingsContext()), "\(surface)")
            }
        }
    }

    /// User agent and cookie changes reload the open everyday tabs of the site and its subdomains, never another site's
    /// or a private window's; the other controls reach open pages on their next load.
    @Test func settingsWritesReachTheOpenTabsOfTheSite() throws {
        try withStores {
            let tab = Tab(url: url, title: "Example", spaceID: UUID())
            let sub = Tab(url: URL(string: "https://sub.example.com/page")!, title: "Sub", spaceID: UUID())
            let other = Tab(url: otherURL, title: "Other", spaceID: UUID())
            let privateTab = Tab(url: url, title: "Private", spaceID: UUID())
            privateTab.privateStore = .nonPersistent()
            defer { [tab, sub, other, privateTab].forEach { $0.close() } }
            _ = tab.ensureWebView()
            _ = sub.ensureWebView()
            _ = other.ensureWebView()
            _ = privateTab.ensureWebView()
            SiteControl.openTabs = { [tab, sub, other, privateTab] }
            var reloaded: [Tab] = []
            SiteControl.reload = { reloaded.append($0) }
            // Cookie reloads are grouped by tab in a dictionary. Check every target exactly once in either order.
            let expected = [ObjectIdentifier(tab), ObjectIdentifier(sub)].sorted()
            func ids() -> [ObjectIdentifier] { reloaded.map(ObjectIdentifier.init).sorted() }
            let context = settingsContext()

            let writes: [(SiteControl, SiteControl.Value)] = [
                (SiteControl.adBlocking, .adBlocking(false)),
                (.cookieBanners, .cookieBanners(false)),
                (.compatibility, .compatibility(true)),
                (.userAgent, .userAgent(.chrome)),
                (.crossSiteCookies, .crossSiteCookies(.blockThirdParty)),
            ]
            for (control, value) in writes {
                let reaches = control == .userAgent || control == .crossSiteCookies ? expected : []
                reloaded = []
                control.write(value, in: context)
                #expect(ids() == reaches, "\(control)")
                reloaded = []
                control.clear(in: context)
                #expect(ids() == reaches, "\(control) clear")
            }
        }
    }

    @Test func resettingAllThirdPartyCookieChoicesReloadsOpenTabs() throws {
        try withStores {
            let tab = Tab(url: url, title: "Example", spaceID: UUID())
            let sub = Tab(url: URL(string: "https://sub.example.com/page")!, title: "Sub", spaceID: UUID())
            let other = Tab(url: otherURL, title: "Other", spaceID: UUID())
            let privateTab = Tab(url: url, title: "Private", spaceID: UUID())
            privateTab.privateStore = .nonPersistent()
            defer { [tab, sub, other, privateTab].forEach { $0.close() } }
            _ = tab.ensureWebView()
            _ = sub.ensureWebView()
            _ = other.ensureWebView()
            _ = privateTab.ensureWebView()
            SiteControl.openTabs = { [tab, sub, other, privateTab] }
            var reloaded: [Tab] = []
            SiteControl.reload = { reloaded.append($0) }
            #expect(SiteCookiePolicy.set(.blockThirdParty, forSite: "example.com"))
            #expect(SiteCookiePolicy.set(.allowSignIn, forSite: "other.com"))
            SiteControl.forgetAllCrossSiteCookies(in: Profile.defaultID)
            #expect(SiteCookiePolicy.sites(in: Profile.defaultID).isEmpty)
            #expect(Set(reloaded.map(ObjectIdentifier.init)) == Set([tab, sub, other].map(ObjectIdentifier.init)))
            reloaded = []
            SiteControl.forgetAllCrossSiteCookies(in: Profile.defaultID)
            #expect(reloaded.isEmpty)
        }
    }

    @Test func siteControlsWriteReloadsThePage() throws {
        try withStores {
            let tab = Tab(url: url, title: "Example", spaceID: UUID())
            defer { tab.close() }
            _ = tab.ensureWebView()
            var reloaded: [Tab] = []
            SiteControl.reload = { reloaded.append($0) }
            SiteControl.crossSiteCookies.write(.crossSiteCookies(.allowSignIn), in: pageContext(), tab: tab)
            #expect(SiteCookiePolicy.choice(forSite: site) == .allowSignIn)
            #expect(reloaded.map(ObjectIdentifier.init) == [ObjectIdentifier(tab)])
            reloaded = []
            SiteControl.crossSiteCookies.write(.crossSiteCookies(.allowSignIn), in: pageContext(), tab: tab)
            #expect(reloaded.isEmpty)
        }
    }

    @Test func reloadWaitsForQueuedEffectsAndSkipsOtherProfiles() async throws {
        let library = Library.shared
        let snapshot = library.snapshot
        let otherProfile = library.addProfile(name: "Third-party cookies other profile")
        let otherSpace = library.addSpace(name: "Third-party cookies other space", profile: otherProfile.id).id
        defer {
            _ = library.removeProfile(otherProfile.id)
            library.finishedRemovingProfile(otherProfile.id)
            library.restore(snapshot)
        }
        let suite = "zigzag-site-control-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let savedPolicyDefaults = SiteCookiePolicy.defaults, savedRuleStore = SiteCookiePolicy.ruleStore
        let savedIfMade = SiteCookiePolicy.storeIfMade, savedRevoke = SiteCookiePolicy.storeForRevoke
        let savedLog = SiteCookiePolicy.logInteraction, savedClear = SiteCookiePolicy.clearStatistics
        let savedTabs = SiteControl.openTabs, savedReload = SiteControl.reload
        let storeID = UUID()
        let store = WKWebsiteDataStore(forIdentifier: storeID)
        var pendingLogs: [(URL, () -> Void)] = []
        let clearGate = EffectGate()
        SiteCookiePolicy.defaults = defaults
        SiteCookiePolicy.ruleStore = nil
        SiteCookiePolicy.storeIfMade = { _ in store }
        SiteCookiePolicy.storeForRevoke = { _ in store }
        SiteCookiePolicy.logInteraction = { url, _, done in pendingLogs.append((url, done)) }
        SiteCookiePolicy.clearStatistics = { _, _ in await clearGate.wait() }
        defer {
            SiteCookiePolicy.defaults = savedPolicyDefaults
            SiteCookiePolicy.ruleStore = savedRuleStore
            SiteCookiePolicy.storeIfMade = savedIfMade
            SiteCookiePolicy.storeForRevoke = savedRevoke
            SiteCookiePolicy.logInteraction = savedLog
            SiteCookiePolicy.clearStatistics = savedClear
            SiteControl.openTabs = savedTabs
            SiteControl.reload = savedReload
            defaults.removeScratchSuite(suite)
            Task { try? await WKWebsiteDataStore.remove(forIdentifier: storeID) }
        }

        func page(_ address: URL, in space: UUID = UUID(), isPrivate: Bool = false) -> Tab {
            let tab = Tab(url: nil, spaceID: space)
            if isPrivate { tab.privateStore = .nonPersistent() }
            tab.ensureWebView()
            tab.debugShow(address)
            return tab
        }
        let tab = page(url)
        let sub = page(URL(string: "https://sub.example.com/page")!)
        let other = page(otherURL)
        let privateTab = page(url, isPrivate: true)
        let otherProfileTab = page(url, in: otherSpace)
        let closed = page(url), navigated = page(url), replaced = page(url), moved = page(url)
        let tabs = [tab, sub, other, privateTab, otherProfileTab, closed, navigated, replaced, moved]
        defer { tabs.filter { !$0.isClosed }.forEach { $0.close() } }
        #expect(otherProfileTab.profile.id == otherProfile.id)
        SiteControl.openTabs = { tabs }
        var reloaded: [Tab] = []
        SiteControl.reload = { reloaded.append($0) }

        SiteControl.crossSiteCookies.write(.crossSiteCookies(.allowSignIn), in: settingsContext(), tab: nil)
        #expect(await until { pendingLogs.count == 1 })
        // A second change affecting only the subdomain should not reload its page twice.
        SiteControl.crossSiteCookies.write(.crossSiteCookies(.blockThirdParty), in: settingsContext("sub.example.com"))
        closed.close()
        navigated.debugShow(URL(string: "https://www.example.com/next")!)
        replaced.webView(replaced.ensureWebView(), didCommit: nil)
        replaced.debugShow(url)
        moved.debugSleepNow()
        moved.setSpace(otherSpace)
        #expect(moved.profile.id == otherProfile.id)
        #expect(reloaded.isEmpty)
        pendingLogs.removeFirst().1()
        #expect(await until { reloaded.count == 2 })
        #expect(Set(reloaded.map(ObjectIdentifier.init)) == Set([tab, sub].map(ObjectIdentifier.init)))
        #expect(!reloaded.contains { $0 === other || $0 === privateTab || $0 === otherProfileTab })
        reloaded = []

        #expect(!clearGate.started)
        SiteControl.crossSiteCookies.clear(in: settingsContext(), tab: nil)
        #expect(await until { clearGate.started })
        navigated.webView(navigated.ensureWebView(), didStartProvisionalNavigation: nil)
        replaced.debugSleepNow()
        #expect(reloaded.isEmpty)
        clearGate.open()
        #expect(await until { reloaded.count == 2 })
        #expect(Set(reloaded.map(ObjectIdentifier.init)) == Set([tab, sub].map(ObjectIdentifier.init)))
        #expect(!reloaded.contains { $0 === other || $0 === privateTab || $0 === otherProfileTab })
    }

    /// Off in Settings for a subdomain listed on its own leaves its parent site's compatibility mode on, as before.
    @Test func compatibilityOffInSettingsLeavesTheParentsOn() throws {
        try withStores {
            SiteCompatibility.set(true, forSite: site)
            SiteCompatibility.set(true, forSite: "sub.\(site)")
            SiteControl.compatibility.write(.compatibility(false), in: settingsContext("sub.\(site)"))
            #expect(SiteBoosts.all["sub.\(site)"]?.compatible != true)
            #expect(SiteBoosts.all[site]?.compatible == true)
        }
    }

    /// Forget on a subdomain's row takes its own choices only, one kept for its parent site too or not; the parent's
    /// stay kept and cover the subdomain again.
    @Test func forgetOnASubdomainLeavesTheParentsChoices() throws {
        try withStores {
            let sub = "news.\(site)", parent = try #require(URL(string: "https://\(site)")), child = try #require(URL(string: "https://\(sub)"))
            PageFullScreen.fill = .screen
            let choose = { (url: URL, dark: DarkPages.SiteChoice) in
                DarkPages.setSiteChoice(dark, for: url)
                PageFullScreen.setChoice(.page, for: url)
                CookieBanners.setChoice(false, for: url)
            }
            @MainActor func check() {
                for control in SiteControl.allCases { control.clear(in: settingsContext(sub)) }
                #expect(DarkPages.sitesOff == [site])
                #expect(DarkPages.sitesOn.isEmpty && DarkPages.sitesForced.isEmpty)
                #expect(DarkPages.siteChoice(for: child) == .off)
                #expect(PageFullScreen.pageSites == [site])
                #expect(CookieBanners.sitesLeft == [site])
                #expect(CookieBanners.choice(for: child) == false)
            }
            // The subdomain's first: a choice takes the place of the ones covering it.
            choose(child, .force)
            choose(parent, .off)
            #expect(DarkPages.sitesForced == [sub] && PageFullScreen.pageSites == [site, sub] && CookieBanners.sitesLeft == [site, sub])
            check()
            // Nothing of its own left to forget.
            check()
        }
    }

    /// Automatic on a subdomain's Dark page row in Settings goes back to the parent site's choice.
    @Test func automaticInSettingsLeavesTheParentsDarkPageChoice() throws {
        try withStores {
            DarkPages.sitesOn = ["news.\(site)"]
            DarkPages.sitesOff = [site]
            SiteControl.darkPage.write(.darkPage(.automatic), in: settingsContext("news.\(site)"))
            #expect(DarkPages.sitesOn.isEmpty)
            #expect(DarkPages.sitesOff == [site])
        }
    }

    /// A private page keeps nothing and clears nothing, even when handed a tab; a private tab refuses writes from an
    /// otherwise everyday context.
    @Test func privateWindowsKeepAndClearNothing() throws {
        try withStores {
            let privateTab = Tab(url: url, title: "Private", spaceID: UUID())
            privateTab.privateStore = .nonPersistent()
            defer { privateTab.close() }
            _ = privateTab.ensureWebView()
            var reloaded: [Tab] = []
            SiteControl.reload = { reloaded.append($0) }

            let privateContext = pageContext(url, isPrivate: true)
            SiteControl.darkPage.write(.darkPage(.force), in: privateContext)
            SiteControl.keepAwake.write(.keepAwake(true), in: privateContext)
            SiteControl.fullScreenFills.write(.fullScreenFills(.page), in: privateContext)
            SiteControl.userAgent.write(.userAgent(.chrome), in: privateContext)
            SiteControl.crossSiteCookies.write(.crossSiteCookies(.blockThirdParty), in: privateContext)
            SiteControl.adBlocking.write(.adBlocking(false), in: privateContext)
            SiteControl.cookieBanners.write(.cookieBanners(false), in: privateContext)
            SiteControl.compatibility.write(.compatibility(true), in: privateContext)
            #expect(DarkPages.siteChoice(for: url) == .automatic)
            #expect(KeepAwake.sites.isEmpty)
            #expect(PageFullScreen.pageSites.isEmpty && PageFullScreen.screenSites.isEmpty)
            #expect(SiteUserAgents.all.isEmpty)
            #expect(SiteCookiePolicy.choice(forSite: site) == nil)
            #expect(!ContentBlocker.isAllowed(on: url))
            #expect(CookieBanners.sitesHandled.isEmpty && CookieBanners.sitesLeft.isEmpty)
            #expect(!SiteCompatibility.isOn(for: url))
            #expect(reloaded.isEmpty)

            // Kept from an everyday page and tab: a private window neither changes nor clears them.
            let publicContext = pageContext()
            PageFullScreen.fill = .screen
            SiteControl.darkPage.write(.darkPage(.on), in: publicContext, tab: privateTab)
            #expect(DarkPages.siteChoice(for: url) == .automatic)
            SiteControl.darkPage.write(.darkPage(.on), in: publicContext)
            SiteControl.keepAwake.write(.keepAwake(true), in: publicContext)
            SiteControl.fullScreenFills.write(.fullScreenFills(.page), in: publicContext)
            SiteControl.userAgent.write(.userAgent(.chrome), in: publicContext)
            SiteControl.crossSiteCookies.write(.crossSiteCookies(.blockThirdParty), in: publicContext)
            SiteControl.adBlocking.write(.adBlocking(false), in: publicContext)
            SiteControl.cookieBanners.write(.cookieBanners(false), in: publicContext)
            SiteControl.compatibility.write(.compatibility(true), in: publicContext)
            reloaded = []
            for control in SiteControl.allCases { control.clear(in: privateContext) }
            #expect(DarkPages.siteChoice(for: url) == .on)
            #expect(KeepAwake.isOn(for: url))
            #expect(PageFullScreen.choice(for: url) == .page)
            #expect(SiteUserAgents.choice(for: url) == .chrome)
            #expect(SiteCookiePolicy.choice(forSite: site) == .blockThirdParty)
            #expect(ContentBlocker.isAllowed(on: url))
            #expect(CookieBanners.choice(for: url) == false)
            #expect(SiteCompatibility.isOn(for: url))
            #expect(reloaded.isEmpty)
        }
    }

    /// A page a blocker stopped names the Ad blocking switch only where it's on and Site Controls has it.
    @Test func aBlockedPageNamesAdBlockingWhereItsSwitchIs() throws {
        try withStores {
            let blank = URL(string: "about:blank")!
            let everyday = Tab(url: blank, title: "Everyday", spaceID: UUID()), privateTab = Tab(url: blank, title: "Private", spaceID: UUID())
            privateTab.privateStore = .nonPersistent()
            defer { everyday.close(); privateTab.close() }
            let blocked = NSError(domain: "WebKitErrorDomain", code: 104)
            @MainActor func message(_ tab: Tab) -> String {
                ErrorPage.describe(blocked, url: url, adBlocking: ErrorPage.adBlocking(on: url, in: tab.ensureWebView())).1
            }
            @MainActor func namesIt(_ tab: Tab) -> Bool { message(tab).contains(SiteControl.adBlocking.title) }
            #expect(namesIt(everyday))
            // An extension may be what stopped it.
            #expect(message(everyday).contains("allow the site in the extension"))
            #expect(!namesIt(privateTab))
            SiteControl.adBlocking.write(.adBlocking(false), in: pageContext())
            #expect(!namesIt(everyday))
        }
    }

    /// Settings' rows show the same names and values, and changing them there goes through the same model.
    @Test func settingsRowsShareNamesValuesAndWrites() throws {
        try withStores {
            DarkPages.setSiteChoice(.off, for: url)
            KeepAwake.set(true, for: url)
            PageFullScreen.fill = .screen
            PageFullScreen.setChoice(.page, for: url)
            SiteUserAgents.keep(.chrome, forSite: site)
            SiteCookiePolicy.set(.blockThirdParty, forSite: site)
            ContentBlocker.setAllowed(true, on: url)
            CookieBanners.setChoice(false, for: url)
            SiteCompatibility.set(true, for: url)
            let settings = SettingsView(pane: .privacy)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            settings.debugReadNow()
            let rows = settings.debugSiteFormRows
            for control in SiteControl.allCases {
                #expect(rows.contains { $0.debugTitle == control.title }, "\(control)")
            }
            @MainActor func controlView(_ control: SiteControl) -> NSView? {
                guard let row = rows.first(where: { $0.debugTitle == control.title }) else { return nil }
                return (row.control as? NSStackView)?.arrangedSubviews.first
            }
            #expect((controlView(.keepAwake) as? Toggle)?.isOn == true)
            #expect((controlView(.fullScreenFills) as? Toggle)?.isOn == true)
            #expect((controlView(.adBlocking) as? Toggle)?.isOn == false)
            #expect((controlView(.cookieBanners) as? Toggle)?.isOn == false)
            #expect((controlView(.compatibility) as? Toggle)?.isOn == true)
            let darkChoices = DarkPages.SiteChoice.allCases
            #expect((controlView(.darkPage) as? DropdownButton)?.selectedIndex == darkChoices.firstIndex(of: .off))
            let agent = try #require(controlView(.userAgent) as? DropdownButton)
            #expect(agent.options[agent.selectedIndex].title == SiteUserAgents.Choice.chrome.title)
            let cookieChoice = try #require(controlView(.crossSiteCookies) as? DropdownButton)
            #expect(cookieChoice.options[cookieChoice.selectedIndex].title == SiteCookiePolicy.title(for: .blockThirdParty))

            // A toggle in Settings writes through the shared control and reloads the rows.
            let ads = try #require(controlView(.adBlocking) as? Toggle)
            #expect(ads.accessibilityPerformPress())
            #expect(!ContentBlocker.isAllowed(on: url))
            #expect(!settings.debugSiteFormRows.contains { $0.debugTitle == SiteControl.adBlocking.title })
            // So does a menu.
            settings.debugChooseSitePermission(SiteControl.darkPage.title, SitePanel.title(of: .on))
            #expect(DarkPages.siteChoice(for: url) == .on)
            settings.debugChooseSitePermission(SiteControl.crossSiteCookies.title, SiteCookiePolicy.title(for: .allowSignIn))
            #expect(SiteCookiePolicy.choice(forSite: site) == .allowSignIn)
        }
    }
}

/// User-triggered per-site third-party cookie prompt (#801): an explicit Site Controls action opens the existing
/// PermissionPrompt, answers map to persistent per-site choices, and a toast confirms while rows stay the source of
/// truth and revocation UI.
@MainActor
@Suite(.serialized)
struct SiteCookiePromptTests {
    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    private func context(isPrivate: Bool = false) -> SiteControl.Context {
        var page = SitePanelRows.Context()
        page.isWeb = true
        page.siteChoices = true
        return .siteControls(site: "example.com", url: URL(string: "https://example.com/")!,
                             profileID: Profile.defaultID, isPrivate: isPrivate, page: page)
    }

    /// Scratch policy defaults, seams, a window, and an adopted selected tab on example.com, all restored after.
    private func withPrompt(_ isPrivate: Bool = false,
                            _ body: (UserDefaults, WKWebsiteDataStore, BrowserWindowController, Tab) async throws -> Void) async throws {
        let suite = "zigzag-site-cookie-prompt-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let savedDefaults = SiteCookiePolicy.defaults, savedRuleStore = SiteCookiePolicy.ruleStore
        let savedIfMade = SiteCookiePolicy.storeIfMade, savedRevoke = SiteCookiePolicy.storeForRevoke
        let savedLog = SiteCookiePolicy.logInteraction, savedClear = SiteCookiePolicy.clearStatistics
        let savedTabs = SiteControl.openTabs, savedReload = SiteControl.reload
        let savedToast = SiteCookiePrompt.presentToast
        let storeID = UUID()
        let store = WKWebsiteDataStore(forIdentifier: storeID)
        SiteCookiePolicy.defaults = defaults
        SiteCookiePolicy.ruleStore = nil
        SiteCookiePolicy.storeIfMade = { _ in nil }
        SiteCookiePolicy.storeForRevoke = { _ in nil }
        SiteCookiePolicy.logInteraction = { _, _, done in done() }
        SiteCookiePolicy.clearStatistics = { _, _ in }
        SiteControl.openTabs = { [] }
        SiteControl.reload = { _ in }
        SiteCookiePrompt.presentToast = { _, _, _ in }
        defer {
            SiteCookiePolicy.defaults = savedDefaults
            SiteCookiePolicy.ruleStore = savedRuleStore
            SiteCookiePolicy.storeIfMade = savedIfMade
            SiteCookiePolicy.storeForRevoke = savedRevoke
            SiteCookiePolicy.logInteraction = savedLog
            SiteCookiePolicy.clearStatistics = savedClear
            SiteControl.openTabs = savedTabs
            SiteControl.reload = savedReload
            SiteCookiePrompt.presentToast = savedToast
            defaults.removeScratchSuite(suite)
            Task { try? await WKWebsiteDataStore.remove(forIdentifier: storeID) }
        }
        let before = Library.shared.snapshot
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        let tab = Tab(url: nil, title: "Example", spaceID: space)
        manager.adopt([tab], in: space)
        manager.restoreSelection([space: tab.id], currentSpaceID: space)
        tab.ensureWebView()
        tab.debugShow(URL(string: "https://example.com/")!)
        defer {
            controller.window?.close()
            manager.invalidate()
            Library.shared.restore(before)
        }
        try await body(defaults, store, controller, tab)
    }

    @Test func promptOffersChoicesWithoutRemember() {
        let q = SiteCookiePrompt.question(forSite: "example.com")
        #expect(q.canRemember == false)
        #expect(q.title == "Third-party cookies on this site")
        #expect(q.detail.contains("example.com") && q.detail.contains("same domain"))
        let ordered = PermissionPrompt.actions(for: q.actions)
        #expect(ordered.map(\.title) == ["Not now", "Block all", "Allow embedded sign-in"])
        #expect(ordered.first?.isCancel == true)
        #expect(ordered.last?.isProminent == true)
    }

    @Test func promptAnswerMapsToPersistentChoice() {
        #expect(SiteCookiePrompt.choice(for: PermissionAnswer(action: "allowSignIn", remember: false)) == .allowSignIn)
        #expect(SiteCookiePrompt.choice(for: PermissionAnswer(action: "blockThirdParty", remember: false)) == .blockThirdParty)
        #expect(SiteCookiePrompt.choice(for: nil) == nil)
        #expect(SiteCookiePrompt.choice(for: PermissionAnswer(action: "cancel", remember: false)) == nil)
        #expect(SiteCookiePrompt.choice(for: PermissionAnswer(action: "unknown", remember: false)) == nil)
    }

    @Test func promptAllowWritesChoiceReloadsAndToasts() async throws {
        try await withPrompt { _, _, controller, tab in
            var reloaded: [Tab] = []
            SiteControl.reload = { reloaded.append($0) }
            var toasts: [SiteCookiePolicy.Choice] = []
            SiteCookiePrompt.presentToast = { choice, _, _ in toasts.append(choice) }
            let context = context()
            let task = Task { @MainActor in await SiteCookiePrompt.ask(in: context, tab: tab, host: controller) }
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            #expect(PermissionPrompt.debugButtons(in: controller) == ["Not now", "Block all", "Allow embedded sign-in"])
            #expect(await until {
                PermissionPrompt.debugAnswer(PermissionAnswer(action: "allowSignIn", remember: false), in: controller)
                return SiteCookiePolicy.choice(forSite: "example.com", in: Profile.defaultID) == .allowSignIn
            })
            #expect(await task.value == .allowSignIn)
            #expect(SiteCookiePolicy.choice(forSite: "example.com", in: Profile.defaultID) == .allowSignIn)
            #expect(await until { reloaded.map(ObjectIdentifier.init) == [ObjectIdentifier(tab)] })
            #expect(toasts == [.allowSignIn])
            #expect(SiteCookiePrompt.toastLine(for: .allowSignIn).contains("Site Controls"))
        }
    }

    @Test func promptCancelLeavesChoiceUnchangedAndNoToast() async throws {
        try await withPrompt { _, _, controller, tab in
            var reloaded: [Tab] = []
            SiteControl.reload = { reloaded.append($0) }
            var toasts: [SiteCookiePolicy.Choice] = []
            SiteCookiePrompt.presentToast = { choice, _, _ in toasts.append(choice) }
            #expect(SiteCookiePolicy.set(.blockThirdParty, forSite: "example.com", in: Profile.defaultID))
            let context = context()
            let task = Task { @MainActor in await SiteCookiePrompt.ask(in: context, tab: tab, host: controller) }
            #expect(await until { PermissionPrompt.isShowing(in: controller) })
            PermissionPrompt.debugAnswer(nil, in: controller)
            #expect(await task.value == nil)
            #expect(SiteCookiePolicy.choice(forSite: "example.com", in: Profile.defaultID) == .blockThirdParty)
            #expect(reloaded.isEmpty)
            #expect(toasts.isEmpty)
        }
    }

    @Test func promptPrivateWindowDoesNotAskOrWrite() async throws {
        try await withPrompt(true) { _, _, controller, tab in
            var reloaded: [Tab] = []
            SiteControl.reload = { reloaded.append($0) }
            var toasts: [SiteCookiePolicy.Choice] = []
            SiteCookiePrompt.presentToast = { choice, _, _ in toasts.append(choice) }
            let context = context(isPrivate: true)
            #expect(tab.isPrivate && controller.promptIsPrivate)
            #expect(!SiteCookiePrompt.canAsk(in: context, tab: tab, host: controller))
            #expect(await SiteCookiePrompt.ask(in: context, tab: tab, host: controller) == nil)
            #expect(!PermissionPrompt.isShowing(in: controller))
            #expect(PermissionPrompt.questionsWaiting(in: controller) == 0)
            #expect(SiteCookiePolicy.choice(forSite: "example.com", in: Profile.defaultID) == nil)
            #expect(reloaded.isEmpty)
            #expect(toasts.isEmpty)
        }
    }

    @Test func promptBlockAllRevokesAllowAndRowsStillClear() async throws {
        try await withPrompt { _, store, controller, tab in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SiteCookiePromptTests-\(UUID().uuidString)")
            defer { try? FileManager.default.removeItem(at: folder) }
            SiteCookiePolicy.ruleStore = try #require(WKContentRuleListStore(url: folder))
            let cleared = PromptCleared()
            SiteCookiePolicy.storeIfMade = { _ in store }
            SiteCookiePolicy.storeForRevoke = { _ in store }
            SiteCookiePolicy.logInteraction = { _, _, done in done() }
            SiteCookiePolicy.clearStatistics = { _, _ in await cleared.bump() }
            var reloaded: [Tab] = []
            SiteControl.reload = { reloaded.append($0) }
            var toasts: [SiteCookiePolicy.Choice] = []
            SiteCookiePrompt.presentToast = { choice, _, _ in toasts.append(choice) }
            let context = context()
            @MainActor func answer(_ action: String) async -> SiteCookiePolicy.Choice? {
                let expected = SiteCookiePrompt.choice(for: PermissionAnswer(action: action, remember: false))
                let task = Task { @MainActor in await SiteCookiePrompt.ask(in: context, tab: tab, host: controller) }
                #expect(await until { PermissionPrompt.isShowing(in: controller) })
                #expect(await until {
                    PermissionPrompt.debugAnswer(PermissionAnswer(action: action, remember: false), in: controller)
                    return SiteCookiePolicy.choice(forSite: "example.com", in: Profile.defaultID) == expected
                })
                return await task.value
            }

            #expect(await answer("allowSignIn") == .allowSignIn)
            #expect(cleared.value == 0)
            #expect(await until { reloaded.map(ObjectIdentifier.init) == [ObjectIdentifier(tab)] })
            reloaded = []

            #expect(await answer("blockThirdParty") == .blockThirdParty)
            #expect(await until { cleared.value == 1 })
            #expect(await until { reloaded.map(ObjectIdentifier.init) == [ObjectIdentifier(tab)] })
            #expect(toasts.last == .blockThirdParty)
            reloaded = []

            SiteControl.crossSiteCookies.clear(in: context, tab: tab)
            #expect(await until { SiteCookiePolicy.choice(forSite: "example.com", in: Profile.defaultID) == nil })
            try? await Task.sleep(for: .milliseconds(50))
            #expect(cleared.value == 1)
            #expect(await until { reloaded.map(ObjectIdentifier.init) == [ObjectIdentifier(tab)] })
            reloaded = []

            SiteControl.crossSiteCookies.write(.crossSiteCookies(.allowSignIn), in: context, tab: tab)
            #expect(await until { SiteCookiePolicy.choice(forSite: "example.com", in: Profile.defaultID) == .allowSignIn })
            #expect(await until { reloaded.map(ObjectIdentifier.init) == [ObjectIdentifier(tab)] })
            #expect(cleared.value == 1)
            reloaded = []

            SiteControl.crossSiteCookies.clear(in: context, tab: tab)
            #expect(await until { SiteCookiePolicy.choice(forSite: "example.com", in: Profile.defaultID) == nil })
            #expect(await until { cleared.value == 2 })
            #expect(await until { reloaded.map(ObjectIdentifier.init) == [ObjectIdentifier(tab)] })
            #expect(SiteCookiePrompt.toastLine(for: .blockThirdParty).contains("Site Controls"))
        }
    }
}
