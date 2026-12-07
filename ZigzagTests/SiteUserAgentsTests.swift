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
        #expect(SiteUserAgents.offered(with: nil) == [nil, .safari(nil), .chrome, .firefox])
        #expect(SiteUserAgents.offered(with: .chrome) == [nil, .safari(nil), .chrome, .firefox])
        #expect(SiteUserAgents.offered(with: .custom("Agent/1.0")) == [nil, .safari(nil), .chrome, .firefox, .custom("Agent/1.0")])
        #expect(SiteUserAgents.offered(with: nil).map { $0?.title ?? SiteUserAgents.defaultTitle } == [SiteUserAgents.defaultTitle, SiteUserAgents.defaultTitle, "Chrome", "Firefox"])
        // Safari (Latest) sits beside Safari only while this Safari is behind it, and names its version (#719).
        #expect(SiteUserAgents.offered(with: nil, latest: "26.7") == [nil, .safari("26.7"), .chrome, .firefox])
        // A kept Safari version stays in the menu even when it isn't the newest, so the row can say it.
        #expect(SiteUserAgents.offered(with: .safari("26.7")).last == .safari("26.7"))
        #expect(SiteUserAgents.offered(with: nil, latest: nil).contains { $0?.isAheadOfInstalled == true } == false)
        // Safari's is Zigzag's own; the others name their browser on a Mac.
        #expect(SiteUserAgents.Choice.safari(nil).string == WebKitSetup.userAgent)
        #expect(SiteUserAgents.Choice.safari("26.7").string.hasSuffix("Version/26.7 Safari/605.1.15"))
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
            #expect(SiteUserAgents.choice(forSite: "shop.example.com") == .safari(nil))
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

    /// Runs with this Safari version taken as installed.
    private func withSafari(_ version: String, _ body: () throws -> Void) rethrows {
        let before = SiteUserAgents.installedSafari
        SiteUserAgents.installedSafari = version
        defer { SiteUserAgents.installedSafari = before }
        try body()
    }

    /// The newest Safari is the newest macOS in Apple's public set, as Safari's version (#719).
    @Test func theNewestSafariComesFromApplesPublicSet() throws {
        let json = """
        {"PublicAssetSets":{"macOS":[
          {"ProductVersion":"27.2.1"},{"ProductVersion":"26.7.3"},
          {"ProductVersion":"15.8.3"},{"ProductVersion":"14.8.9"}]},
         "AssetSets":{"macOS":[{"ProductVersion":"99.0.1"}]}}
        """
        let data = try #require(json.data(using: .utf8))
        // Only the public set, and the newest of it.
        #expect(LatestSafari.safari(in: data) == "27.2")
        // A minor carries into the version, and 26.10 is newer than 26.7.
        #expect(LatestSafari.safariVersion(fromMacOS: "26.7.3") == "26.7")
        #expect(LatestSafari.safariVersion(fromMacOS: "27") == "27.0")
        #expect(LatestSafari.compare("26.10", "26.7") > 0)
        #expect(LatestSafari.newest("26.7", "27.3") == "27.3")
        // Nothing usable is nil, never a guess.
        #expect(LatestSafari.safari(in: Data("not json".utf8)) == nil)
        // With no list, the year in September's numbering: the major macOS ships with, never a typed number (#719).
        func at(_ year: Int, _ month: Int) -> String {
            LatestSafari.estimated(on: DateComponents(calendar: .current, year: year, month: month, day: 15).date!,
                                   calendar: .current)
        }
        #expect(at(2026, 1) == "26.0")
        #expect(at(2026, 9) == "27.0")
        #expect(at(2027, 1) == "27.0")
        #expect(at(2027, 10) == "28.0")
        // The estimate never sends an older Safari than the Mac's.
        #expect(LatestSafari.newest(LatestSafari.estimated(on: DateComponents(calendar: .current, year: 2026, month: 1, day: 1).date!, calendar: .current), "27.3") == "27.3")
        #expect(LatestSafari.safari(in: try #require(#"{"PublicAssetSets":{"macOS":[]}}"#.data(using: .utf8))) == nil)
    }

    /// What Safari (Latest) sends, and that it never reports an older Safari than the Mac's (#719).
    @Test func latestSafariNeverGoesBelowTheInstalledOne() throws {
        try withSafari("18.6") {
            try withDefaults {
                #expect(SiteUserAgents.Choice.latest("26.7") == .safari("26.7"))
                #expect(SiteUserAgents.Choice.latest("26.7").string.hasSuffix("Version/26.7 Safari/605.1.15"))
                #expect(SiteUserAgents.Choice.latest("26.7").isAheadOfInstalled)
                // A newer Mac keeps its own Safari rather than an older published one.
                #expect(SiteUserAgents.Choice.latest("17.2") == .safari(nil))
                #expect(!SiteUserAgents.Choice.safari(nil).isAheadOfInstalled)
                // A typed version keeps its first two parts.
                #expect(SiteUserAgents.Choice.latest("26.7.3") == .safari("26.7"))
                for good in ["26.7", "27.0", "10.15"] { #expect(SiteUserAgents.isSafariVersion(good), "\(good)") }
                for odd in ["", "26", "26.", ".7", "26.7.3", "v26.7", "-26.7"] { #expect(!SiteUserAgents.isSafariVersion(odd), "\(odd)") }
            }
        }
    }

    /// A choice set to Safari (Latest) is sent from the first load, and reads back as the same version.
    @Test func aNewerSafariIsSentFromTheFirstLoad() throws {
        try withDefaults {
            SiteUserAgents.set(.safari("26.7"), for: URL(string: "http://localhost:1/"))
            let tab = Tab(url: URL(string: "http://localhost:1/page"), spaceID: UUID())
            let webView = tab.ensureWebView()
            #expect(webView.customUserAgent?.hasSuffix("Version/26.7 Safari/605.1.15") == true)
            #expect(SiteUserAgents.choice(forSite: "localhost") == .safari("26.7"))
            tab.close()
            // Reads back as a fresh launch would, and the menu keeps it while it has the site's choice.
            #expect(SiteUserAgents.Choice(stored: "safari:26.7") == .safari("26.7"))
            #expect(SiteUserAgents.offered(with: .safari("26.7")).contains(.safari("26.7")))
        }
    }

    /// A stored value a build doesn't know, from a newer one or synced, is dropped rather than read as another choice.
    @Test func unknownStoredValuesAreDropped() throws {
        try withDefaults {
            // "own" was a build's opt-out of a built-in agent; with none left it is Safari's own, which is what it sent (#719).
            #expect(SiteUserAgents.Choice(stored: "own") == .safari(nil))
            for odd in ["Own", "own:", "owned", "custom", "builtin", "", "safari:26", "safari:x.y", "safari:26.7.3"] {
                #expect(SiteUserAgents.Choice(stored: odd) == nil, "\(odd)")
            }
            #expect(SiteUserAgents.Choice(stored: "safari:26.7") == .safari("26.7"))
            // Zigzag's Own was only a way out of a built-in agent, which no longer exists: it reads as Safari's own (#719).
            SiteUserAgents.defaults.set(["a.com": "own", "b.com": "later-kind", "c.com": "custom:Agent/1.0"], forKey: "UserAgentSites")
            #expect(SiteUserAgents.all == ["a.com": .safari(nil), "c.com": .custom("Agent/1.0")])
            // Not a dictionary of strings at all.
            SiteUserAgents.defaults.set(["a.com": 3], forKey: "UserAgentSites")
            #expect(SiteUserAgents.all.isEmpty)
        }
    }

    /// Settings › Privacy › Sites lists a site told a newer Safari, with why, and its menu changes it (#719).
    @Test func settingsListsANewerSafariAndChangesIt() throws {
        try withSafari("18.6") {
            try withDefaults {
                @MainActor func privacy() -> SettingsView {
                    let settings = SettingsView(pane: .privacy)
                    settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 776)
                    settings.debugReadNow()
                    return settings
                }
                let slack = try #require(URL(string: "https://slack.com/"))
                SiteUserAgents.set(.safari("26.7"), forSite: "slack.com")
                #expect(SiteUserAgents.agent(for: slack)?.hasSuffix("Version/26.7 Safari/605.1.15") == true)
                #expect(SiteUserAgents.sent(for: slack) == .saved(.safari("26.7")))
                let settings = privacy()
                #expect(settings.debugSiteRows.contains("slack.com"))
                #expect(settings.debugSiteRows.contains("\(SiteUserAgents.title): \(SiteUserAgents.latestSafariTitle("26.7"))"))
                let row = try #require(settings.debugSiteFormRows.first { $0.debugTitle == SiteUserAgents.title })
                #expect(row.debugDetail.stringValue == SiteUserAgents.newerSafariNote)
                let stack = try #require(row.control as? NSStackView)
                #expect((stack.arrangedSubviews.first as? DropdownButton)?.accessibilityValue() as? String == "Safari 26.7")
                // × forgets it, which is Default, so Zigzag's own.
                let x = try #require(stack.arrangedSubviews.last as? IconButton)
                #expect(!x.isHidden)
                _ = x.accessibilityPerformPress()
                #expect(SiteUserAgents.all.isEmpty)
                #expect(SiteUserAgents.agent(for: slack) == nil)
            }
        }
    }

}
