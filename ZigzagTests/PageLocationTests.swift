import Testing
import WebKit
@testable import Zigzag

@MainActor struct PageLocationTests {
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
