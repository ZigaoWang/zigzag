import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// A user agent kept for a site (#392): the choices, matching, what a page is sent, removal, storage and typed agents.
@MainActor
@Suite(.serialized)
struct SiteUserAgentsTests {
    private func withDefaults(_ body: () throws -> Void) throws {
        let suite = "zigzag-user-agent-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = SiteUserAgents.defaults
        SiteUserAgents.defaults = defaults
        defer {
            SiteUserAgents.defaults = before
            defaults.removeScratchSuite(suite)
        }
        try body()
    }

    private let chrome = DeveloperState.UserAgent.chrome.string

    @Test func theChoicesAreDefaultSafariChromeFirefox() {
        // An older Safari: Default names it, and Safari (Latest) sends something else, so it's offered (#720).
        withSafari("18.6") {
            #expect(SiteUserAgents.defaultTitle == "Default (Safari 18.6)")
            #expect(SiteUserAgents.offered(with: nil) == [nil, .safariLatest, .chrome, .firefox])
            #expect(SiteUserAgents.offered(with: .chrome) == [nil, .safariLatest, .chrome, .firefox])
            #expect(SiteUserAgents.offered(with: .custom("Agent/1.0")) == [nil, .safariLatest, .chrome, .firefox, .custom("Agent/1.0")])
            #expect(SiteUserAgents.offered(with: nil).map { $0?.title ?? SiteUserAgents.defaultTitle }
                    == ["Default (Safari 18.6)", "Safari (Latest)", "Chrome", "Firefox"])
        }
        // The newest Safari: Safari and Safari (Latest) would both send what Default does, so neither is offered twice.
        let newest = DeveloperState.UserAgent.safari()
        withSafari(newest) {
            #expect(SiteUserAgents.offered(with: nil) == [nil, .chrome, .firefox])
            #expect(SiteUserAgents.offered(with: nil).map { $0?.title ?? SiteUserAgents.defaultTitle }
                    == ["Default (Safari \(newest))", "Chrome", "Firefox"])
        }
        // Safari's is Zigzag's own, Safari (Latest) the newest Safari; the others name their browser on a Mac.
        #expect(SiteUserAgents.Choice.safari.string == WebKitSetup.userAgent)
        #expect(SiteUserAgents.Choice.safariLatest.string == WebKitSetup.userAgent(safari: SiteUserAgents.latestSafari()))
        #expect(SiteUserAgents.Choice.chrome.string.contains("Macintosh") && SiteUserAgents.Choice.chrome.string.contains("Chrome/"))
        #expect(SiteUserAgents.Choice.firefox.string.contains("Macintosh") && SiteUserAgents.Choice.firefox.string.contains("Firefox/"))
    }

    @Test func aKeptChoiceIsSentFromTheFirstLoad() throws {
        try withDefaults {
            SiteUserAgents.set(.chrome, for: URL(string: "http://localhost:1/"))
            let tab = Tab(url: URL(string: "http://localhost:1/page"), spaceID: UUID())
            let webView = tab.ensureWebView()
            #expect(webView.customUserAgent == chrome)
            #expect(tab.userAgent(at: URL(string: "http://localhost:1/other")) == chrome)
            tab.close()
        }
    }

    @Test func aNewWindowStartsWithTheSitesChoice() throws {
        try withDefaults {
            SiteUserAgents.set(.firefox, forSite: "example.com")
            let made = WKWebView()
            SiteUserAgents.prepare(made, for: URL(string: "https://example.com/sign-in"))
            #expect(made.customUserAgent == DeveloperState.UserAgent.firefox.string)
            // Elsewhere it starts as Zigzag.
            let other = WKWebView()
            SiteUserAgents.prepare(other, for: URL(string: "https://example.org"))
            #expect((other.customUserAgent ?? "").isEmpty)
        }
    }

    @Test func aSiteCoversItsSubdomainsAndTheMostSpecificWins() throws {
        try withDefaults {
            SiteUserAgents.set(.firefox, for: URL(string: "https://www.example.com/a"))
            #expect(SiteUserAgents.choice(forSite: "example.com") == .firefox)
            #expect(SiteUserAgents.choice(for: URL(string: "https://example.com")) == .firefox)
            #expect(SiteUserAgents.choice(for: URL(string: "https://shop.example.com/b")) == .firefox)
            SiteUserAgents.set(.chrome, forSite: "shop.example.com")
            #expect(SiteUserAgents.choice(for: URL(string: "https://shop.example.com/b")) == .chrome)
            #expect(SiteUserAgents.choice(for: URL(string: "https://example.org")) == nil)
            // Default under the parent's choice is Zigzag's own, kept as Safari.
            SiteUserAgents.choose(nil, for: URL(string: "https://shop.example.com/b"), in: nil)
            #expect(SiteUserAgents.choice(forSite: "shop.example.com") == .safari)
            #expect(SiteUserAgents.agent(for: URL(string: "https://shop.example.com/b")) == WebKitSetup.userAgent)
            // Only web pages.
            #expect(SiteUserAgents.choice(for: URL(string: "zigzag://settings")) == nil)
        }
    }

    @Test func nothingChosenLeavesZigzagsOwn() throws {
        try withDefaults {
            let tab = Tab(url: URL(string: "http://localhost:1/"), spaceID: UUID())
            let webView = tab.ensureWebView()
            #expect((webView.customUserAgent ?? "").isEmpty)
            #expect(tab.userAgent(at: URL(string: "https://example.com")) == nil)
            tab.close()
        }
    }

    @Test func removalRestoresTheDefault() throws {
        try withDefaults {
            let url = URL(string: "http://localhost:1/")
            SiteUserAgents.set(.chrome, for: url)
            let tab = Tab(url: url, spaceID: UUID())
            let webView = tab.ensureWebView()
            #expect(webView.customUserAgent == chrome)
            SiteUserAgents.choose(nil, for: url, in: tab)
            #expect(SiteUserAgents.sites.isEmpty)
            #expect(tab.userAgent(at: url) == nil)
            #expect((webView.customUserAgent ?? "").isEmpty)
            // Settings' ×.
            SiteUserAgents.set(.firefox, for: url)
            SiteUserAgents.forget(site: "localhost")
            #expect(SiteUserAgents.agent(for: url) == nil)
            tab.close()
        }
    }

    @Test func choicesReadBack() throws {
        try withDefaults {
            SiteUserAgents.set(.chrome, forSite: "example.com")
            SiteUserAgents.set(.custom("Agent/1.0"), forSite: "bank.com")
            let raw = SiteUserAgents.defaults.dictionary(forKey: "UserAgentSites") as? [String: String]
            #expect(raw == ["example.com": "chrome", "bank.com": "custom:Agent/1.0"])
            #expect(SiteUserAgents.all == ["example.com": .chrome, "bank.com": .custom("Agent/1.0")])
            SiteUserAgents.set(.safariLatest, forSite: "slack.com")
            #expect((SiteUserAgents.defaults.dictionary(forKey: "UserAgentSites") as? [String: String])?["slack.com"] == "safari-latest")
            #expect(SiteUserAgents.all["slack.com"] == .safariLatest)
            SiteUserAgents.forget(site: "slack.com")
            for choice in SiteUserAgents.Choice.presets + [.custom("X")] { #expect(SiteUserAgents.Choice(stored: choice.stored) == choice) }
            // Something unknown is skipped, not misread.
            SiteUserAgents.defaults.set(["example.com": "chrome", "odd.com": "netscape"], forKey: "UserAgentSites")
            #expect(SiteUserAgents.all == ["example.com": .chrome])
            SiteUserAgents.forget(site: "example.com")
            #expect(SiteUserAgents.sites.isEmpty)
            SiteUserAgents.set(.firefox, forSite: "a.com")
            SiteUserAgents.forgetAll()
            #expect(SiteUserAgents.all.isEmpty)
        }
    }

    @Test func aTypedAgentIsTrimmedAndNeverEmpty() {
        #expect(SiteUserAgents.cleaned("  Agent/1.0 \n") == "Agent/1.0")
        #expect(SiteUserAgents.cleaned("Agent\n1.0") == "Agent 1.0")
        #expect(SiteUserAgents.cleaned("Agent\t1.0") == "Agent 1.0")
        #expect(SiteUserAgents.cleaned("   ") == nil)
        #expect(SiteUserAgents.cleaned("\n") == nil)
        #expect(SiteUserAgents.cleaned("Agent/1.0 (Mac…)") == nil)
        #expect(SiteUserAgents.cleaned(String(repeating: "a", count: SiteUserAgents.maxLength + 1)) == nil)
        #expect(SiteUserAgents.Choice(stored: "custom:   ") == nil)
        #expect(SiteUserAgents.Choice(stored: "custom: Agent ") == .custom("Agent"))
    }

    @Test func browserVersionsMoveOn() {
        let start = Date(timeIntervalSince1970: 1_795_219_200)
        #expect(DeveloperState.UserAgent.major(157, on: start) == 157)
        #expect(DeveloperState.UserAgent.major(157, on: start.addingTimeInterval(27 * 86_400)) == 157)
        #expect(DeveloperState.UserAgent.major(157, on: start.addingTimeInterval(28 * 86_400)) == 158)
        #expect(DeveloperState.UserAgent.major(157, on: start.addingTimeInterval(365 * 86_400)) == 170)
        // A clock set back never names an older one.
        #expect(DeveloperState.UserAgent.major(157, on: start.addingTimeInterval(-100 * 86_400)) == 157)
    }

    /// 2026-12-07 at noon UTC and other days, for Safari's versions.
    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12))!
    }

    @Test func safariVersionsMoveOnWithItsReleases() {
        let safari = DeveloperState.UserAgent.safari(on:)
        #expect(safari(day(2024, 1, 1)) == "26.0")
        #expect(safari(day(2025, 9, 15)) == "26.0")
        #expect(safari(day(2025, 11, 2)) == "26.0")
        #expect(safari(day(2025, 11, 3)) == "26.1")
        #expect(safari(day(2026, 9, 14)) == "26.7")
        #expect(safari(day(2026, 9, 15)) == "27.0")
        #expect(safari(day(2026, 12, 7)) == "27.1")
        #expect(safari(day(2027, 1, 1)) == "27.2")
        #expect(safari(day(2027, 9, 15)) == "28.0")
        // Never lower than the installed Safari, compared as numbers.
        let latest = DeveloperState.UserAgent.latestSafari
        #expect(latest("18.6", day(2026, 12, 7)) == "27.1")
        #expect(latest("27.3", day(2026, 12, 7)) == "27.3")
        #expect(latest("27.10", day(2027, 1, 1)) == "27.10")
        #expect(latest("26.10", day(2026, 8, 1)) == "26.10")
        #expect(latest("27", day(2026, 12, 7)) == "27.1")
        // The iPhone and iPad presets name it too.
        #expect(DeveloperState.UserAgent.iPhone.string?.contains("Version/\(safari(Date())) Mobile/") == true)
        #expect(DeveloperState.UserAgent.iPad.string?.contains("Version/\(safari(Date())) Mobile/") == true)
    }

    @Test func privateWindowsFollowKeptChoicesWithoutTheRow() throws {
        try withDefaults {
            var c = SitePanelRows.Context()
            #expect(SitePanelRows.rows(c).contains(.userAgent))
            c.isPrivate = true
            c.siteChoices = false
            #expect(!SitePanelRows.rows(c).contains(.userAgent))
            var page = SitePanelRows.Context()
            page.isWeb = false
            #expect(!SitePanelRows.rows(page).contains(.userAgent))
            var store = SitePanelRows.Context()
            store.userAgent = false
            #expect(!SitePanelRows.rows(store).contains(.userAgent))

            let url = URL(string: "http://localhost:1/")
            SiteUserAgents.set(.chrome, for: url)
            let tab = Tab(url: url, spaceID: UUID())
            tab.privateStore = .nonPersistent()
            let webView = tab.ensureWebView()
            #expect(webView.customUserAgent == chrome)
            // Nothing is kept from a private window.
            SiteUserAgents.choose(.firefox, for: url, in: tab)
            #expect(SiteUserAgents.all == ["localhost": .chrome])
            tab.close()
        }
    }

    @Test func theAddonsStoreIsStillAskedForAsFirefox() throws {
        try withDefaults {
            let store = try #require(URL(string: "https://addons.mozilla.org/en-US/firefox/"))
            SiteUserAgents.set(.chrome, for: store)
            let tab = Tab(url: URL(string: "http://localhost:1/"), spaceID: UUID())
            #expect(tab.userAgent(at: store) == DeveloperState.UserAgent.firefox.string)
            #expect(SiteUserAgents.agent(for: store) == DeveloperState.UserAgent.firefox.string)
            // It is the only site Zigzag sends an agent to by itself; every other site gets a choice or Zigzag's own.
            #expect(SiteUserAgents.agent(for: URL(string: "https://slack.com/")) == nil)
            #expect(SiteUserAgents.agent(for: URL(string: "https://example.com/")) == nil)
            tab.close()
        }
    }

    /// Slack used to be told the newest Safari on an older install (#708), which made a browser that can't exist
    /// (#805, #817). It now gets Zigzag's own, the installed Safari's, like every other site.
    @Test func noSiteIsToldANewerSafariThanInstalledByZigzag() throws {
        try withSafari("18.6") {
            try withDefaults {
                let slack = try #require(URL(string: "https://slack.com/signin"))
                #expect(SiteUserAgents.agent(for: slack) == nil)
                #expect(SiteUserAgents.choice(for: slack) == nil)
                #expect(SiteUserAgents.Choice.safari.string.hasSuffix("Version/18.6 Safari/605.1.15"))
                #expect(SiteUserAgents.offered(with: nil) == [nil, .safariLatest, .chrome, .firefox])
                // Only a choice someone makes sends another browser: here Chrome, then Safari (Latest).
                SiteUserAgents.set(.chrome, forSite: "slack.com")
                #expect(SiteUserAgents.agent(for: slack) == chrome)
                SiteUserAgents.set(.safariLatest, forSite: "slack.com")
                #expect(SiteUserAgents.agent(for: slack) == WebKitSetup.userAgent(safari: SiteUserAgents.latestSafari()))
            }
        }
    }

    /// Runs with this Safari version taken as installed.
    private func withSafari(_ version: String, _ body: () throws -> Void) rethrows {
        let before = SiteUserAgents.installedSafari
        SiteUserAgents.installedSafari = version
        defer { SiteUserAgents.installedSafari = before }
        try body()
    }

    /// Each choice in the menu is what the site is then sent, and a typed one is shown and sent too.
    @Test func eachChoiceIsWhatTheSiteIsSent() throws {
        try withSafari("18.6") {
            try withDefaults {
                let url = try #require(URL(string: "https://example.com/"))
                let choices = SiteUserAgents.offered(with: nil)
                for choice in choices {
                    SiteUserAgents.choose(choice, for: url, in: nil)
                    #expect(SiteUserAgents.choice(for: url) == choice)
                    #expect(SiteUserAgents.agent(for: url) == choice?.agent)
                    // The panel's menu still holds what's chosen, so the row can say it.
                    #expect(SiteUserAgents.offered(with: choice).contains(choice))
                }
                SiteUserAgents.choose(.custom("Agent/1.0"), for: url, in: nil)
                #expect(SiteUserAgents.agent(for: url) == "Agent/1.0")
                #expect(SiteUserAgents.offered(with: .custom("Agent/1.0")).last == .custom("Agent/1.0"))
                SiteUserAgents.choose(nil, for: url, in: nil)
                #expect(SiteUserAgents.all.isEmpty)
                #expect(SiteUserAgents.agent(for: url) == nil)
            }
        }
    }

    /// A stored value a build doesn't know, from a newer one or synced, is dropped rather than read as another choice.
    @Test func unknownStoredValuesAreDropped() throws {
        try withDefaults {
            #expect(SiteUserAgents.Choice(stored: "own") == .own)
            #expect(SiteUserAgents.Choice(stored: "safari-latest") == .safariLatest)
            for odd in ["Own", "own:", "owned", "custom", "builtin", "", "Safari-Latest", "safari-latest:", "safari_latest"] { #expect(SiteUserAgents.Choice(stored: odd) == nil, "\(odd)") }
            SiteUserAgents.defaults.set(["a.com": "own", "b.com": "later-kind", "c.com": "custom:Agent/1.0"], forKey: "UserAgentSites")
            #expect(SiteUserAgents.all == ["a.com": .own, "c.com": .custom("Agent/1.0")])
            // A build before Safari (Latest) read only these and custom:, so it drops the new value too.
            let older = ["safari", "chrome", "firefox", "own"]
            #expect(!older.contains(SiteUserAgents.Choice.safariLatest.stored) && !SiteUserAgents.Choice.safariLatest.stored.hasPrefix("custom:"))
            // Not a dictionary of strings at all.
            SiteUserAgents.defaults.set(["a.com": 3], forKey: "UserAgentSites")
            #expect(SiteUserAgents.all.isEmpty)
        }
    }

    /// Settings › Privacy › Sites lists a kept choice, with its menu, and × forgets it.
    @Test func settingsListsKeptChoicesAndForgetsThem() throws {
        try withSafari("18.6") {
            try withDefaults {
                @MainActor func privacy() -> SettingsView {
                    let settings = SettingsView(pane: .privacy)
                    settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
                    settings.debugReadNow()
                    return settings
                }
                // A kept choice is listed and in its menu.
                SiteUserAgents.set(.safariLatest, forSite: "example.com")
                let settings = privacy()
                #expect(settings.debugSiteRows.contains("\(SiteUserAgents.title): Safari (Latest)"))
                let row = try #require(settings.debugSiteFormRows.first { $0.debugTitle == SiteUserAgents.title })
                let stack = try #require(row.control as? NSStackView)
                let dropdown = try #require(stack.arrangedSubviews.first as? DropdownButton)
                #expect(dropdown.options.map(\.title) == [SiteUserAgents.defaultTitle, "Safari (Latest)", "Chrome", "Firefox"])
                #expect(dropdown.selectedIndex == 1)
                // × forgets it.
                let x = try #require(stack.arrangedSubviews.last as? IconButton)
                #expect(!x.isHidden)
                _ = x.accessibilityPerformPress()
                #expect(SiteUserAgents.all.isEmpty)
                #expect(!privacy().debugSiteRows.contains("example.com"))
            }
        }
    }

    /// A site whose kept choice sends what Default sends still shows it, chosen, so Default can't quietly replace it (#720).
    @Test func aChoiceThatSendsWhatDefaultSendsStaysChosen() throws {
        try withSafari(DeveloperState.UserAgent.safari()) {
            try withDefaults {
                #expect(SiteUserAgents.offered(with: .safari) == [nil, .safari, .chrome, .firefox])
                #expect(SiteUserAgents.offered(with: .safariLatest) == [nil, .safariLatest, .chrome, .firefox])
                SiteUserAgents.set(.safari, forSite: "example.com")
                let settings = SettingsView(pane: .privacy)
                settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
                settings.debugReadNow()
                #expect(settings.debugSiteRows.contains("\(SiteUserAgents.title): Safari"))
                let row = try #require(settings.debugSiteFormRows.first { $0.debugTitle == SiteUserAgents.title })
                let dropdown = try #require((row.control as? NSStackView)?.arrangedSubviews.first as? DropdownButton)
                #expect(dropdown.options.map(\.title) == [SiteUserAgents.defaultTitle, "Safari", "Chrome", "Firefox"])
                #expect(dropdown.selectedIndex == 1)
            }
        }
    }

    /// Default from Settings under a parent domain's choice is Zigzag's own, as it is from Site Controls.
    @Test func defaultFromSettingsUnderAParentIsZigzagsOwn() throws {
        try withDefaults {
            SiteUserAgents.set(.chrome, forSite: "example.com")
            SiteUserAgents.set(.firefox, forSite: "app.example.com")
            SiteUserAgents.keep(nil, forSite: "app.example.com")
            #expect(SiteUserAgents.choice(forSite: "app.example.com") == .safari)
            #expect(SiteUserAgents.agent(for: URL(string: "https://app.example.com/")) == SiteUserAgents.Choice.own.string)
            // Without a parent's choice it's simply forgotten.
            SiteUserAgents.keep(nil, forSite: "example.com")
            #expect(SiteUserAgents.choice(forSite: "example.com") == nil)
        }
    }
}
