import Foundation
import Testing
@testable import Zigzag

/// The global default user agent (#720): what a site with no choice of its own is sent, which is what makes Default a
/// different entry from Safari.
@MainActor
@Suite struct DefaultUserAgentTests {
    private func withStores(_ body: () throws -> Void) rethrows {
        let before = SiteUserAgents.defaults
        let suite = "zigzag-default-agent-\(UUID().uuidString)"
        SiteUserAgents.defaults = UserDefaults(suiteName: suite)!
        defer {
            SiteUserAgents.defaults.removePersistentDomain(forName: suite)
            SiteUserAgents.defaults = before
        }
        try body()
    }

    private func site(_ host: String) -> URL { URL(string: "https://\(host)/")! }

    /// Nothing set: Zigzag's own, as any site, which is Safari's.
    @Test func nothingSetLeavesZigzagsOwn() throws {
        try withStores {
            #expect(SiteUserAgents.globalDefault == nil)
            #expect(SiteUserAgents.agent(for: site("example.com")) == nil)
            #expect(SiteUserAgents.defaultTitle(forSite: nil) == "Default (Safari \(SiteUserAgents.installedSafari))")
            #expect(SiteUserAgents.offered(with: nil, site: nil).first == .some(nil))
        }
    }

    /// Set: every site without a choice of its own is sent it from the first load.
    @Test func theDefaultCoversSitesWithoutAChoice() throws {
        try withStores {
            SiteUserAgents.globalDefault = .chrome
            #expect(SiteUserAgents.agent(for: site("example.com")) == SiteUserAgents.Choice.chrome.string)
            #expect(SiteUserAgents.sent(for: site("example.com")) == .saved(.chrome))
            // A site's own choice still wins, in both directions.
            SiteUserAgents.set(.firefox, forSite: "example.com")
            #expect(SiteUserAgents.agent(for: site("example.com")) == SiteUserAgents.Choice.firefox.string)
            SiteUserAgents.set(.safariLatest, forSite: "other.com")
            #expect(SiteUserAgents.agent(for: site("other.com")) == SiteUserAgents.Choice.safariLatest.string)
        }
    }

    /// The built-in still wins over the default: Slack's own agent is about Slack, not about the global choice.
    @Test func aBuiltInStillWinsOverTheDefault() throws {
        try withStores {
            let safari = SiteUserAgents.installedSafari
            SiteUserAgents.installedSafari = "18.6"
            defer { SiteUserAgents.installedSafari = safari }
            SiteUserAgents.globalDefault = .firefox
            let slack = URL(string: "https://slack.com/signin")!
            #expect(SiteUserAgents.agent(for: slack) == SiteUserAgents.builtIn(for: slack)?.agent)
            #expect(SiteUserAgents.agent(for: site("example.com")) == SiteUserAgents.Choice.firefox.string)
        }
    }

    /// It reads back as a fresh launch would, and forgets cleanly.
    @Test func theDefaultSurvivesRelaunch() throws {
        try withStores {
            SiteUserAgents.globalDefault = .safariLatest
            #expect(SiteUserAgents.defaults.string(forKey: "UserAgentDefault") == "safari-latest")
            #expect(SiteUserAgents.globalDefault == .safariLatest)
            SiteUserAgents.globalDefault = .custom("Agent/1.0")
            #expect(SiteUserAgents.defaults.string(forKey: "UserAgentDefault") == "custom:Agent/1.0")
            #expect(SiteUserAgents.globalDefault == .custom("Agent/1.0"))
            SiteUserAgents.globalDefault = nil
            #expect(SiteUserAgents.defaults.string(forKey: "UserAgentDefault") == nil)
            #expect(SiteUserAgents.globalDefault == nil)
        }
    }

    /// The first entry names what it sends, by name and version, so "Default" never hides a duplicate (#720).
    @Test func defaultNamesTheAgentItSends() throws {
        try withStores {
            let installed = SiteUserAgents.installedSafari
            #expect(SiteUserAgents.defaultTitle(forSite: "example.com") == "Default (Safari \(installed))")
            SiteUserAgents.globalDefault = .chrome
            #expect(SiteUserAgents.defaultTitle(forSite: "example.com") == "Default (Chrome)")
            SiteUserAgents.globalDefault = .custom("Agent/1.0")
            #expect(SiteUserAgents.defaultTitle(forSite: "example.com") == "Default (Custom)")
            // A choice higher up is what Default means on the site, and it's named too.
            SiteUserAgents.set(.firefox, forSite: "parent.com")
            #expect(SiteUserAgents.defaultTitle(forSite: "parent.com") == "Default (Firefox)")
        }
    }

    /// The menu is Default, Chrome, Firefox, with Safari's versions in one group (#720).
    @Test func theMenuGroupsSafarisVersions() throws {
        try withStores {
            #expect(SiteUserAgents.offered(with: nil, site: nil) == [nil, .chrome, .firefox])
            // On a Mac already on the newest Safari there's one version to offer, and Default sends it, so the group is
            // Custom… alone: nothing in it would change what the page is sent.
            #expect(SiteUserAgents.safariGroup(with: nil, site: nil).map(\.title) == [SiteUserAgents.customTitle])
            #expect(SiteUserAgents.safariChoice(at: 0, site: nil) == nil)
        }
    }

    /// Whichever version Default already sends drops out of the group, so nothing is offered twice.
    @Test func theGroupLeavesOutWhatDefaultAlreadySends() throws {
        try withStores {
            // A default of Chrome leaves Safari's one version in the group, and Chrome out of the list.
            SiteUserAgents.globalDefault = .chrome
            #expect(SiteUserAgents.offered(with: nil, site: nil) == [nil, .firefox, .safariLatest])
            #expect(SiteUserAgents.safariGroup(with: nil, site: nil).map(\.title)
                    == [SiteUserAgents.safariTitle(SiteUserAgents.installedSafari), SiteUserAgents.customTitle])
            #expect(SiteUserAgents.safariChoice(at: 0, site: nil) == .safari)
            // A typed default is no preset, so Chrome stays listed and the group is whole.
            SiteUserAgents.globalDefault = .custom("Agent/1.0")
            #expect(SiteUserAgents.offered(with: nil, site: nil) == [nil, .chrome, .firefox, .safariLatest])
            #expect(SiteUserAgents.safariGroup(with: nil, site: nil).count == 2)
        }
    }

    /// An older Safari has two versions to offer, because then Default and the newest differ.
    @Test func anOlderSafariKeepsBothVersions() throws {
        try withStores {
            let before = SiteUserAgents.installedSafari
            SiteUserAgents.installedSafari = "18.6"
            defer { SiteUserAgents.installedSafari = before }
            // Default sends the Mac's own Safari, so that version is the one left out and only the newest is offered.
            #expect(SiteUserAgents.safariGroup(with: nil, site: nil).map(\.title)
                    == [SiteUserAgents.safariTitle(SiteUserAgents.latestSafari()), SiteUserAgents.customTitle])
            #expect(SiteUserAgents.safariChoice(at: 0, site: nil) == .safariLatest)
            #expect(SiteUserAgents.safariChoice(at: 1, site: nil) == nil)
            // With the newest Safari as the default, the Mac's own is offered instead.
            SiteUserAgents.globalDefault = .safariLatest
            #expect(SiteUserAgents.safariGroup(with: nil, site: nil).map(\.title)
                    == [SiteUserAgents.safariTitle("18.6"), SiteUserAgents.customTitle])
            #expect(SiteUserAgents.safariChoice(at: 0, site: nil) == .safari)
            #expect(SiteUserAgents.defaultTitle(forSite: nil) == "Default (Safari \(SiteUserAgents.latestSafari()))")
            #expect(SiteUserAgents.Choice.safari.title == "Safari 18.6")
        }
    }

    /// The group shows which version is the one sent, so the row and the menu agree — and a version that's chosen is
    /// always in it, even where it sends what Default sends (#720).
    @Test func theGroupChecksWhatIsSent() throws {
        try withStores {
            let before = SiteUserAgents.installedSafari
            SiteUserAgents.installedSafari = "18.6"
            defer { SiteUserAgents.installedSafari = before }
            // Default is the Mac's own, so choosing that version shows it checked rather than hiding it.
            #expect(SiteUserAgents.safariGroup(with: .safari, site: nil).first?.title == SiteUserAgents.safariTitle("18.6"))
            #expect(SiteUserAgents.safariGroup(with: .safari, site: nil).first?.isChecked == true)
            #expect(SiteUserAgents.safariGroup(with: .safariLatest, site: nil)[0].isChecked == true)
            #expect(SiteUserAgents.safariGroup(with: .custom("A/1"), site: nil).last?.isChecked == true)
            #expect(SiteUserAgents.safariGroup(with: .chrome, site: nil).contains { $0.isChecked } == false)
            // With the newest Safari as the default, the Mac's own is offered too, unchecked.
            SiteUserAgents.globalDefault = .safariLatest
            #expect(SiteUserAgents.safariGroup(with: .safari, site: nil).map(\.title)
                    == [SiteUserAgents.safariTitle("18.6"), SiteUserAgents.customTitle])
            #expect(SiteUserAgents.safariGroup(with: .safari, site: nil).first?.isChecked == true)
            // Nothing chosen and nothing inherited: the newest is offered, and only it, since Default sends 18.6 here.
            SiteUserAgents.globalDefault = nil
            #expect(SiteUserAgents.safariGroup(with: nil, site: nil).map(\.title)
                    == [SiteUserAgents.safariTitle(SiteUserAgents.latestSafari()), SiteUserAgents.customTitle])
        }
    }

    /// A choice kept for a parent domain is what a subdomain inherits, so Default says it and the menu shows it — hiding
    /// it would let Default overwrite it (#720).
    @Test func aParentDomainsChoiceIsWhatDefaultMeansOnASubdomain() throws {
        try withStores {
            SiteUserAgents.set(.chrome, forSite: "example.com")
            let site = "app.example.com"
            #expect(SiteUserAgents.defaultAgent(forSite: site) == SiteUserAgents.Choice.chrome.string)
            #expect(SiteUserAgents.defaultTitle(forSite: site) == "Default (Chrome)")
            // The site's own choice still wins over the parent's.
            SiteUserAgents.set(.firefox, forSite: site)
            #expect(SiteUserAgents.defaultAgent(forSite: site) == SiteUserAgents.Choice.firefox.string)
        }
    }

    /// A value a newer build stored, or a synced one, is dropped rather than read as another choice.
    @Test func unknownStoredValuesAreDropped() throws {
        try withStores {
            SiteUserAgents.defaults.set("later-kind", forKey: "UserAgentDefault")
            #expect(SiteUserAgents.globalDefault == nil)
        }
    }
}
