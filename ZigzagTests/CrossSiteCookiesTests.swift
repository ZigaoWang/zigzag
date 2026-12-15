import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Tracking prevention (#801): on for every profile, third-party cookies only on a site you've used, and never a
/// store-wide off switch.
@MainActor
@Suite(.serialized)
struct CrossSiteCookiesTests {
    /// WebKit's own switch, read back through the same private name it's set by.
    private func trackingPreventionIsOn(_ store: WKWebsiteDataStore) -> Bool? {
        let name = NSSelectorFromString("_resourceLoadStatisticsEnabled")
        guard store.responds(to: name) else { return nil }
        typealias Get = @convention(c) (AnyObject, Selector) -> Bool
        return unsafeBitCast(store.method(for: name), to: Get.self)(store, name)
    }

    /// The mode WebKit blocks third-party cookies in, as WebKit names it.
    private func thirdPartyCookieBlocking(_ store: WKWebsiteDataStore) -> String? {
        let name = NSSelectorFromString("_thirdPartyCookieBlockingModeForTesting")
        return store.perform(name)?.takeUnretainedValue() as? String
    }

    @Test func trackingPreventionStaysOnAndOnlyRelaxesOnSitesYouveUsed() throws {
        let store = WKWebsiteDataStore.nonPersistent()
        // WebKit starts stricter than Zigzag needs: every third-party cookie blocked.
        let wasOn = try #require(trackingPreventionIsOn(store))
        let wasBlocking = try #require(thirdPartyCookieBlocking(store))
        #expect(wasOn)
        #expect(wasBlocking == "All")
        WebKitSetup.scopeCrossSiteCookies(in: store)
        #expect(trackingPreventionIsOn(store) == true)
        // The exception is the site's own user interaction, not a store-wide allow.
        #expect(thirdPartyCookieBlocking(store) == "AllOnSitesWithoutUserInteraction")
    }

    @Test func tellingAStoreAgainChangesNothing() throws {
        let store = WKWebsiteDataStore.nonPersistent()
        guard thirdPartyCookieBlocking(store) != nil else { return }
        WebKitSetup.scopeCrossSiteCookies(in: store)
        let once = try #require(thirdPartyCookieBlocking(store))
        WebKitSetup.scopeCrossSiteCookies(in: store)
        #expect(thirdPartyCookieBlocking(store) == once)
        #expect(trackingPreventionIsOn(store) == true)
    }
}
