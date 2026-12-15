import Foundation
import Testing
import WebKit
@testable import Zigzag

/// WebRTC as an ordinary permission (#545): Allow, Don't Allow, and Ask like every other kind. Before, its row offered
/// only Allow and Block, and once a choice was kept the site was never asked again for its whole life.
@MainActor
@Suite(.serialized)
struct WebRTCChoiceTests {
    private let site = "https://meet.example.com"

    private func withDefaults(_ body: () async throws -> Void) async throws {
        let suite = "zigzag-webrtc-choice-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        let before = SitePermissions.defaults
        SitePermissions.defaults = defaults
        defer {
            SitePermissions.defaults = before
            defaults.removePersistentDomain(forName: suite)
        }
        try await body()
    }

    @Test func itsRowOffersAskLikeEveryOtherPermission() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults { WebRTCProtection.isOn = true; #expect(SitePermission.webRTC.choices == PermissionChoice.allCases) }
        // The other kinds are unchanged.
        #expect(SitePermission.camera.choices == PermissionChoice.allCases)
    }

    @Test func aFreshSiteReadsAsk() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = true
            #expect(WebRTCProtection.choice(origin: site, in: nil, profile: Profile.defaultID) == .ask)
        }
    }

    @Test func aKeptChoiceReadsBack() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = true
            WebRTCProtection.choose(false, origin: site, in: nil, profile: Profile.defaultID)
            #expect(WebRTCProtection.choice(origin: site, in: nil, profile: Profile.defaultID) == .block)
            WebRTCProtection.choose(true, origin: site, in: nil, profile: Profile.defaultID)
            #expect(WebRTCProtection.choice(origin: site, in: nil, profile: Profile.defaultID) == .allow)
        }
    }

    @Test func backToAskForgetsTheKeptChoice() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = true
            WebRTCProtection.choose(true, origin: site, in: nil, profile: Profile.defaultID)
            #expect(SitePermissions.webRTC(origin: site, profile: Profile.defaultID) == true)
            // Ask forgets, so the next attempt asks again rather than being refused or allowed for good.
            WebRTCProtection.forget(origin: site, profile: Profile.defaultID)
            #expect(SitePermissions.webRTC(origin: site, profile: Profile.defaultID) == nil)
            #expect(WebRTCProtection.choice(origin: site, in: nil, profile: Profile.defaultID) == .ask)
        }
    }

    @Test func protectionOffReadsAllow() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = false
            #expect(SitePermissions.webRTC(origin: site, profile: Profile.defaultID) == nil)
            #expect(WebRTCProtection.choice(origin: site, in: nil, profile: Profile.defaultID) == .allow)
        }
    }

    @Test func allowWithoutRememberHoldsForTheTab() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = true
            let tab = Tab(url: URL(string: site), spaceID: UUID())
            WebRTCProtection.choose(true, origin: site, in: tab, remember: false, profile: Profile.defaultID)
            #expect(SitePermissions.webRTC(origin: site, profile: Profile.defaultID) == nil)
            #expect(tab.webRTCHere[site] == true)
            #expect(WebRTCProtection.allows(URL(string: site), in: tab))
            #expect(!WebRTCProtection.allows(URL(string: site), in: Tab(url: URL(string: site), spaceID: UUID())))
            // Kept for the site later: the tab's own answer gives way to it.
            WebRTCProtection.choose(false, origin: site, in: tab, profile: Profile.defaultID)
            #expect(tab.webRTCHere[site] == nil)
            #expect(SitePermissions.webRTC(origin: site, profile: Profile.defaultID) == false)
        }
    }

    @Test func aPrivateRowOffersOnlyBlockUnderAKeptBlock() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = true
            SitePermissions.setChoice(.block, for: .webRTC, origin: site, profile: Profile.defaultID)
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space, isPrivate: true)
            defer { manager.invalidate() }
            let tab = manager.newTab(url: URL(string: site), spaceID: space)
            // Its own Allow couldn't beat the kept Block, so it isn't offered.
            #expect(WebRTCProtection.choices(origin: site, in: tab) == [.block])
            let normal = Tab(url: URL(string: site), spaceID: space)
            #expect(WebRTCProtection.choices(origin: site, in: normal) == PermissionChoice.allCases)
        }
    }

    @Test func askInAPrivateWindowKeepsTheSitesAnswer() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            WebRTCProtection.isOn = true
            SitePermissions.setChoice(.allow, for: .webRTC, origin: site, profile: Profile.defaultID)
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space, isPrivate: true)
            defer { manager.invalidate() }
            let tab = manager.newTab(url: URL(string: site), spaceID: space)
            tab.webRTCHere[site] = false
            WebRTCProtection.ask(origin: site, in: tab)
            #expect(tab.webRTCHere[site] == nil)
            #expect(SitePermissions.webRTC(origin: site, profile: Profile.defaultID) == true)
        }
    }

    @Test func withProtectionOffItsRowHasNoAsk() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            // Every site has it then, so Ask would read back as Allow.
            WebRTCProtection.isOn = false
            #expect(SitePermission.webRTC.choices == [.allow, .block])
            WebRTCProtection.isOn = true
            #expect(SitePermission.webRTC.choices == PermissionChoice.allCases)
        }
    }

    @Test func aiAppsDontReadKeptAnswers() async throws {
        guard WebRTCProtection.isAvailable else { return }
        try await withDefaults {
            let library = Library.shared
            let space = library.headlessSpace()
            let profile = try #require(library.directory.headless)
            defer {
                _ = library.removeProfile(profile.id)
                library.finishedRemovingProfile(profile.id)
            }
            WebRTCProtection.isOn = true
            SitePermissions.setChoice(.allow, for: .webRTC, origin: site, profile: Profile.defaultID)
            let theirs = Tab(url: URL(string: site), spaceID: space.id), yours = Tab(url: URL(string: site), spaceID: library.spaces[0].id)
            #expect(theirs.profile.isHeadless)
            #expect(WebRTCProtection.allows(URL(string: site), in: yours))
            #expect(!WebRTCProtection.allows(URL(string: site), in: theirs))
        }
    }
}

