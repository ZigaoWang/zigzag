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
            tab.close()
        }
    }

    @Test func slackIsToldSafari26AtLeast() throws {
        let signIn = URL(string: "https://slack.com/signin")
        let today = day(2026, 12, 7)
        let builtIn = try #require(SiteUserAgents.builtIn(for: signIn, safari: "18.6", on: today))
        #expect(builtIn.agent.hasSuffix("Version/27.1 Safari/605.1.15") && builtIn.agent.hasPrefix("Mozilla/5.0 (Macintosh;"))
        #expect(builtIn.shown == "Safari 27.1")
        #expect(builtIn.note == "Slack turns away older Safari, so Zigzag tells it Safari 27.1.")
        // Its workspaces too, but no other site and never a Safari Slack takes: the newest major or the one before.
        #expect(SiteUserAgents.builtIn(for: URL(string: "https://acme.slack.com/"), safari: "18.6", on: today) == builtIn)
        #expect(SiteUserAgents.builtIn(for: URL(string: "https://notslack.com/"), safari: "18.6", on: today) == nil)
        #expect(SiteUserAgents.builtIn(for: URL(string: "https://slack.com.example.org/"), safari: "18.6", on: today) == nil)
        for safari in ["26.0", "26.7", "27.0", "27.3"] { #expect(SiteUserAgents.builtIn(for: signIn, safari: safari, on: today) == nil, "\(safari)") }
        // It moves on with Safari's releases.
        #expect(SiteUserAgents.builtIn(for: signIn, safari: "18.6", on: day(2027, 1, 1))?.shown == "Safari 27.2")
        #expect(SiteUserAgents.builtIn(for: signIn, safari: "26.7", on: day(2027, 9, 20))?.shown == "Safari 28.0")
        #expect(SiteUserAgents.builtIn(for: signIn, safari: "27.3", on: day(2027, 9, 20)) == nil)
        #expect(SiteUserAgents.builtIn(for: signIn, safari: DeveloperState.UserAgent.safari()) == nil)
        let old = try #require(SiteUserAgents.builtIn(for: signIn, safari: "18.6")?.agent)
        // A kept choice wins.
        try withDefaults {
            #expect(SiteUserAgents.agent(for: signIn, safari: "18.6") == old)
            SiteUserAgents.set(.chrome, forSite: "slack.com")
            #expect(SiteUserAgents.agent(for: signIn, safari: "18.6") == chrome)
        }
    }

    /// Runs with this Safari version taken as installed.
    private func withSafari(_ version: String, _ body: () throws -> Void) rethrows {
        let before = SiteUserAgents.installedSafari
        SiteUserAgents.installedSafari = version
        defer { SiteUserAgents.installedSafari = before }
        try body()
    }

    /// Whatever a site is sent, the row says it and each choice in its menu is what the site is then sent (#715).
    @Test func whatSlackIsSentIsShownAndReplaceable() throws {
        let url = URL(string: "https://app.slack.com/client")
        for safari in ["18.6", DeveloperState.UserAgent.safari()] {
            try withSafari(safari) {
                try withDefaults {
                    let builtIn = SiteUserAgents.builtIn(for: url)
                    #expect((builtIn != nil) == (safari == "18.6"))
                    let choices = SiteUserAgents.offered(with: nil, builtIn: builtIn)
                    let titles = choices.map { SiteUserAgents.option($0, builtIn: builtIn).title }
                    if let builtIn {
                        #expect(titles == ["Recommended for Slack", SiteUserAgents.ownTitle, "Safari", "Safari (Latest)", "Chrome", "Firefox"])
                        #expect(SiteUserAgents.option(nil, builtIn: builtIn).closedTitle == "Safari \(SiteUserAgents.latestSafari())")
                        #expect(SiteUserAgents.sent(for: url) == .builtIn(builtIn))
                        #expect(SiteUserAgents.agent(for: url) == builtIn.agent)
                    } else {
                        #expect(titles == [SiteUserAgents.defaultTitle, "Chrome", "Firefox"])
                        #expect(SiteUserAgents.sent(for: url) == .own)
                        #expect(SiteUserAgents.agent(for: url) == nil)
                    }
                    for choice in choices {
                        SiteUserAgents.choose(choice, for: url, in: nil)
                        #expect(SiteUserAgents.choice(for: url) == choice)
                        let expected: String? = switch choice {
                        case nil: builtIn?.agent
                        case .own?: nil
                        case let chosen?: chosen.string
                        }
                        #expect(SiteUserAgents.agent(for: url) == expected, "\(safari) \(String(describing: choice))")
                        // The panel's menu still holds what's chosen, so the row can say it.
                        #expect(SiteUserAgents.offered(with: choice, builtIn: builtIn).contains(choice))
                    }
                    // A typed one is shown and sent too, and Recommended goes back to the built-in.
                    SiteUserAgents.choose(.custom("Agent/1.0"), for: url, in: nil)
                    #expect(SiteUserAgents.agent(for: url) == "Agent/1.0")
                    #expect(SiteUserAgents.offered(with: .custom("Agent/1.0"), builtIn: builtIn).last == .custom("Agent/1.0"))
                    SiteUserAgents.choose(nil, for: url, in: nil)
                    #expect(SiteUserAgents.all.isEmpty)
                    #expect(SiteUserAgents.agent(for: url) == builtIn?.agent)
                }
            }
        }
    }

    @Test func zigzagsOwnOnSlackSurvivesRelaunch() throws {
        try withSafari("18.6") {
            try withDefaults {
                let url = URL(string: "http://localhost:1/")
                let slack = try #require(URL(string: "https://slack.com/"))
                let tab = Tab(url: url, spaceID: UUID())
                defer { tab.close() }
                #expect(tab.userAgent(at: slack) == SiteUserAgents.builtIn(for: slack)?.agent)
                SiteUserAgents.choose(.own, for: slack, in: nil)
                #expect(tab.userAgent(at: slack) == nil)
                let raw = SiteUserAgents.defaults.dictionary(forKey: "UserAgentSites") as? [String: String]
                #expect(raw == ["slack.com": "own"])
                // Read back as a fresh launch would.
                #expect(SiteUserAgents.all == ["slack.com": .own])
                #expect(SiteUserAgents.agent(for: slack) == nil)
                #expect(SiteUserAgents.sent(for: slack) == .saved(.own))
                // Settings' Forget All: back to the built-in.
                SiteUserAgents.forgetAll()
                #expect(SiteUserAgents.agent(for: slack) == SiteUserAgents.builtIn(for: slack)?.agent)
                // Other hosts keep today's menu and Default.
                #expect(SiteUserAgents.builtIn(for: url) == nil)
                #expect(SiteUserAgents.offered(with: nil, builtIn: nil) == [nil, .safariLatest, .chrome, .firefox])
                #expect(SiteUserAgents.option(nil, builtIn: nil).closedTitle == SiteUserAgents.defaultTitle)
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

    /// Settings › Privacy › Sites lists what Slack is sent like a choice, and its menu changes it (#715).
    @Test func settingsListsTheBuiltInAndChangesIt() throws {
        try withSafari("18.6") {
            try withDefaults {
                @MainActor func privacy() -> SettingsView {
                    let settings = SettingsView(pane: .privacy)
                    settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
                    settings.debugReadNow()
                    return settings
                }
                let slack = try #require(URL(string: "https://slack.com/"))
                var settings = privacy()
                #expect(settings.debugSiteRows.contains("slack.com"))
                #expect(settings.debugSiteRows.contains("\(SiteUserAgents.title): Recommended for Slack"))
                let row = try #require(settings.debugSiteFormRows.first { $0.debugTitle == SiteUserAgents.title })
                #expect(row.debugDetail.stringValue == SiteUserAgents.builtIn(for: slack)?.note)
                let stack = try #require(row.control as? NSStackView)
                #expect((stack.arrangedSubviews.first as? DropdownButton)?.accessibilityValue() as? String == "Safari \(SiteUserAgents.latestSafari())")
                // No × while nothing is kept: the menu changes it.
                #expect(stack.arrangedSubviews.last?.isHidden == true)
                settings.debugChooseSitePermission(SiteUserAgents.title, SiteUserAgents.ownTitle)
                #expect(SiteUserAgents.all == ["slack.com": .own])
                #expect(SiteUserAgents.agent(for: slack) == nil)
                settings = privacy()
                #expect(settings.debugSiteRows.contains("\(SiteUserAgents.title): \(SiteUserAgents.ownTitle)"))
                // × forgets it, which is the built-in again.
                let kept = try #require(settings.debugSiteFormRows.first { $0.debugTitle == SiteUserAgents.title })
                let x = try #require((kept.control as? NSStackView)?.arrangedSubviews.last as? IconButton)
                #expect(!x.isHidden)
                _ = x.accessibilityPerformPress()
                #expect(SiteUserAgents.all.isEmpty)
                #expect(SiteUserAgents.agent(for: slack) == SiteUserAgents.builtIn(for: slack)?.agent)
            }
        }
        // With the newest major installed there's nothing to list.
        try withSafari(DeveloperState.UserAgent.safari()) {
            try withDefaults {
                let settings = SettingsView(pane: .privacy)
                settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
                settings.debugReadNow()
                #expect(!settings.debugSiteRows.contains("slack.com"))
            }
        }
        // Safari (Latest) kept for a site is listed and in its menu.
        try withDefaults {
            SiteUserAgents.set(.safariLatest, forSite: "example.com")
            let settings = SettingsView(pane: .privacy)
            settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
            settings.debugReadNow()
            #expect(settings.debugSiteRows.contains("\(SiteUserAgents.title): Safari (Latest)"))
            let row = try #require(settings.debugSiteFormRows.first { $0.debugTitle == SiteUserAgents.title })
            let dropdown = try #require((row.control as? NSStackView)?.arrangedSubviews.first as? DropdownButton)
            #expect(dropdown.options.map(\.title) == [SiteUserAgents.defaultTitle, "Safari (Latest)", "Chrome", "Firefox"])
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
