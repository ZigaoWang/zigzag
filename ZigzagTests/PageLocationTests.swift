import Foundation
import Testing
import WebKit
@testable import Zigzag

@MainActor @Suite(.serialized) struct PageLocationTests {
    @Test func aOneDayGrantRestoresLocationGuard() async throws {
        try await withIsolatedSitePermissions {
            let suite = "zigzag-page-location-\(UUID().uuidString)"
            let defaults = try #require(UserDefaults(suiteName: suite))
            let was = SitePermissions.defaults
            SitePermissions.defaults = defaults
            defer {
                SitePermissions.defaults = was
                defaults.removeScratchSuite(suite)
            }
            let start = Date(timeIntervalSince1970: 1_800_000_000), site = "https://maps.example.com"
            SitePermissions.now = { start }
            #expect(SitePermissions.rememberTemporary("allow", subject: "location", origin: site, profile: Profile.defaultID))
            #expect(PageLocation.restoring(allowed: LivePermissions.isAllowedNow(.location, origin: site, profile: Profile.defaultID),
                                           frame: site, site: site, profile: Profile.defaultID) == .allowLocation)
            SitePermissions.now = { start.addingTimeInterval(SitePermissions.temporaryLifetime) }
            SitePermissions.expireTemporaryGrants()
            #expect(PageLocation.restoring(allowed: LivePermissions.isAllowedNow(.location, origin: site, profile: Profile.defaultID),
                                           frame: site, site: site, profile: Profile.defaultID) == .askLocation)
        }
    }
    /// macOS WebKit has no location source of its own; without the C API a page never gets a position.
    @Test func webKitHasTheLocationAPI() {
        #expect(PageLocation.isAvailable)
    }

    /// Every tab shares the one process pool, which gets the source once; attaching makes no pool (#653).
    @Test func eachPoolGetsTheSourceOnce() {
        let first = WKWebView(frame: .zero, configuration: WebKitSetup.newConfiguration())
        let second = WKWebView(frame: .zero, configuration: WebKitSetup.newConfiguration())
        let pools = ProcessPoolTests.livePools()
        PageLocation.attach(toPoolOf: first)
        let attached = PageLocation.attachedPools
        #expect(attached >= 1)
        PageLocation.attach(toPoolOf: first)
        PageLocation.attach(toPoolOf: second)
        #expect(PageLocation.attachedPools == attached)
        #expect(ProcessPoolTests.livePools() == pools)
        #expect((first.configuration.value(forKey: "processPool") as AnyObject) === WebKitSetup.processPool)
    }

    /// Location Services off for the whole Mac: macOS would never ask, so the page gets an error rather than waiting.
    @Test func locationServicesOffForTheMacAnswersWithAnError() {
        #expect(PageLocation.answer(servicesOn: false, status: .notDetermined) == .fail)
        #expect(PageLocation.answer(servicesOn: false, status: .authorizedAlways) == .fail)
        #expect(PageLocation.answer(servicesOn: true, status: .notDetermined) == .ask)
        #expect(PageLocation.answer(servicesOn: true, status: .denied) == .fail)
        #expect(PageLocation.answer(servicesOn: true, status: .restricted) == .fail)
        #expect(PageLocation.answer(servicesOn: true, status: .authorizedAlways) == .update)
    }
}
