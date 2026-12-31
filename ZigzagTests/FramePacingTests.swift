import Foundation
import JavaScriptCore
import Testing
import WebKit
@testable import Zigzag

/// Pages draw at the display's full rate; one that misses too many of its frames while scrolling is held near 60 fps
/// until its tab goes to another site (#394).
@MainActor
@Suite(.serialized)
struct FramePacingTests {
    private typealias Judge = FramePacing.Judge
    private static let at120 = 1000.0 / 120

    /// One page's judge, fed at 120 Hz unless told otherwise.
    private final class Page {
        var judge: Judge
        init(_ site: String) { judge = Judge(site: site) }
        func add(_ gaps: [Double], interval: Double = FramePacingTests.at120, reason: Judge.Reason = .scrolling) -> Bool {
            judge.add(gaps, interval: interval, reason: reason)
        }
        func visit(_ site: String) -> Bool { judge.visit(site) }
        func answered(_ late: Double...) -> Bool { judge.addAnswers(late) }
        func answeredHeld(_ late: Double...) -> FramePacing.Judge.Verdict? { judge.addHeldAnswers(late) }
    }

    /// A little over a second of frames, each `ms` apart.
    private func frames(_ ms: Double) -> [Double] { Array(repeating: ms, count: Int((1050 / ms).rounded(.up))) }

    /// What #394 measured on signed-in GitHub with the flag off: 82 frames of 8.3 ms, 89 of 16.7, 9 of 25.
    private static let heavy = Array(repeating: 8.3, count: 82) + Array(repeating: 16.7, count: 89) + Array(repeating: 25.0, count: 9)
    private static let at60 = 1000.0 / 60

    /// A fake frame clock for a page whose frames take `work` ms each: at the full rate WebKit starts the next frame
    /// as one ends, never faster than the display; held near 60, a frame waits for the next 16.7 ms beat.
    private static func clock(_ work: [Double], near60: Bool) -> [Double] {
        work.map { near60 ? ($0 / at60 - 0.001).rounded(.up) * at60 : max($0, at120) }
    }

    /// The bilibili home page of #602: 2 to 5 ms over a 120 Hz frame, and a spike of 35 ms now and then. About 69 fps
    /// at the full rate, 49 held near 60.
    private static let overByAFew = (0..<8).flatMap { _ in Array(repeating: 12.0, count: 8) + [35.0] }

    @Test func aPageKeepingUpStaysAtTheFullRate() {
        let page = Page("example.com")
        // On the display's beat, give or take a millisecond either way.
        let steady = (0..<130).map { [7.4, 9.3, 8.1, 8.5][$0 % 4] }
        for _ in 0..<6 { #expect(!page.add(steady)) }
        // At 100 fps a sixth of the frames bring nothing new: not enough.
        for _ in 0..<6 { #expect(!page.add(frames(10))) }
        #expect(!page.judge.held && page.judge.judged == 12)
        #expect(Judge.missed(steady, interval: Self.at120) < 0.01)
    }

    @Test func aPageThatCantKeepUpIsHeldNear60() {
        let page = Page("github.com")
        #expect(Judge.missed(Self.heavy, interval: Self.at120) > 0.35)
        // One slow spell is not enough; a second one holds it.
        #expect(!page.add(Self.heavy))
        #expect(page.add(Self.heavy))
        #expect(page.judge.held)
        // Held, it stays held, however it goes after.
        for _ in 0..<5 { #expect(!page.add(frames(Self.at120))) }
        #expect(page.judge.held)
    }

    @Test func aRenderingUpdateLongerThanAFrameIsSlow() {
        // WebKit starts the next update as soon as one ends: a 14 ms page runs at 71 fps, not in 16.7 ms steps.
        let page = Page("example.com")
        #expect(!page.add(frames(14)))
        #expect(page.add(frames(14)))
    }

    @Test func oneSlowSpellAmongSteadyOnesHoldsNothing() {
        let page = Page("example.com")
        let steady = frames(Self.at120)
        for gaps in [Self.heavy, steady, steady, Self.heavy] { #expect(!page.add(gaps)) }
        #expect(!page.judge.held)
        // Two of the last three are slow.
        #expect(page.add(Self.heavy))
    }

    @Test func pausesAreNotThePagesPace() {
        let page = Page("example.com")
        // Half a second of frames around a long pause: not yet a window.
        let gaps = Array(repeating: Self.at120, count: 31) + [400] + Array(repeating: Self.at120, count: 31)
        #expect(!page.add(gaps))
        #expect(page.judge.windows.isEmpty)
        #expect(!page.add(gaps))
        #expect(page.judge.windows.count == 1 && page.judge.windows[0] < 0.01)
    }

    @Test func atSixtyHertzSixtyIsNoMiss() {
        #expect(Judge.missed(frames(1000.0 / 60), interval: 1000.0 / 60) < 0.01)
    }

    /// Held near 60, a page is measured again: one that draws fewer frames there than at the full rate, and fewer
    /// than 60, is let go back to the full rate and not held on that site again (#602).
    @Test func aHoldThatSlowsThePageIsLetGo() {
        let page = Page("bilibili.com")
        let full = Self.clock(Self.overByAFew, near60: false)
        let held = Self.clock(Self.overByAFew, near60: true)
        #expect(!page.add(full))
        #expect(page.add(full))
        #expect(page.judge.held)
        #expect(abs((page.judge.fullRate ?? 0) - 68.5) < 2)
        #expect(page.judge.addHeld(held) == nil)
        #expect(page.judge.addHeld(held) == .slower)
        #expect(!page.judge.held && page.judge.released)
        // Let go, it isn't held again on this site, however it scrolls.
        for _ in 0..<4 { #expect(!page.add(full)) }
        #expect(!page.judge.held)
        // Another site starts over.
        #expect(page.visit("example.com"))
        #expect(!page.judge.released)
    }

    /// A page held near 60 that keeps up there, as GitHub does (#394), stays held, and is measured no more.
    @Test func aHoldThatHelpsStays() {
        let page = Page("github.com")
        _ = page.add(Self.heavy)
        #expect(page.add(Self.heavy))
        #expect(page.judge.addHeld(frames(Self.at60)) == nil)
        #expect(page.judge.addHeld(frames(Self.at60)) == .helps)
        #expect(page.judge.held && !page.judge.released)
        #expect(page.judge.addHeld(Self.clock(Self.overByAFew, near60: true)) == nil)
        #expect(page.judge.held)
    }

    /// Held from an earlier launch with no full-rate count to compare, a page that can't keep up with 60 either is
    /// let go to be measured at the full rate again, not marked as let go for good.
    @Test func aHoldFromBeforeWithNothingToCompareIsMeasuredAgain() {
        let page = Page("bilibili.com")
        page.judge.hold(fullRate: nil)
        let held = Self.clock(Self.overByAFew, near60: true)
        _ = page.judge.addHeld(held)
        #expect(page.judge.addHeld(held) == .slower)
        #expect(!page.judge.held && !page.judge.released)
        let full = Self.clock(Self.overByAFew, near60: false)
        _ = page.add(full)
        #expect(page.add(full))
        #expect(page.judge.fullRate != nil)
    }

    /// A page busy on its own, as a playing video's can be (#687): measured for a second after each click or key,
    /// it's held just as one that can't keep up while it scrolls, and the hold says why.
    @Test func aPageThatCantKeepUpAfterClicksIsHeldNear60() {
        let page = Page("youtube.com")
        #expect(!page.add(Self.heavy, reason: .input))
        #expect(page.add(Self.heavy, reason: .input))
        #expect(page.judge.held && page.judge.reason == .input)
    }

    @Test func aPageKeepingUpAfterClicksStaysAtTheFullRate() {
        let page = Page("example.com")
        for _ in 0..<6 { #expect(!page.add(frames(Self.at120), reason: .input)) }
        #expect(!page.judge.held && page.judge.reason == nil)
    }

    @Test func anotherSiteStartsOver() {
        let page = Page("github.com")
        _ = page.add(Self.heavy)
        _ = page.add(Self.heavy)
        #expect(page.judge.held)
        // Another page of the same site stays held.
        #expect(!page.visit("github.com"))
        #expect(page.judge.held)
        // Another site: nothing held, nothing measured yet.
        #expect(page.visit("example.com"))
        #expect(page.judge == Judge(site: "example.com"))
        #expect(!page.add(Self.heavy))
        #expect(!page.judge.held)
    }

    // MARK: Pages

    private static let key = "PreferPageRenderingUpdatesNear60FPSEnabled"

    // MARK: Late answers (#687)

    private static let at160 = 1000.0 / 160

    /// The page of #687 on a 160 Hz display: it draws on the display's beat, yet its clicks wait a second. Two late
    /// answers of three hold it, whatever its frames say.
    @Test func aPageAnsweringLateIsHeldThoughItsFramesKeepUp() {
        let page = Page("youtube.com")
        for _ in 0..<4 { #expect(!page.add(frames(Self.at160), interval: Self.at160, reason: .input)) }
        #expect(!page.answered(1200))
        #expect(!page.answered(30))
        #expect(page.answered(1100))
        #expect(page.judge.held && page.judge.reason == .answers && page.judge.answersDecide)
        #expect(abs((page.judge.fullAnswer ?? 0) - 776.7) < 1)
        // Held for answers, its frames don't judge it.
        #expect(page.judge.addHeld(Self.clock(Self.overByAFew, near60: true)) == nil)
        #expect(page.judge.addHeld(Self.clock(Self.overByAFew, near60: true)) == nil)
        #expect(page.judge.held)
    }

    /// A site let go once for scrolling slower held is still held when it answers clicks late (#687), and held again
    /// at its next page.
    @Test func aSiteLetGoForScrollingIsHeldForLateAnswers() {
        let page = Page("youtube.com")
        page.judge.release()
        #expect(page.judge.released)
        #expect(!page.answered(1200))
        #expect(page.answered(1100))
        #expect(page.judge.held && page.judge.reason == .answers)
        var held = FramePacing.HeldSites()
        held.release("youtube.com")
        #expect(held.isReleased("youtube.com"))
        held.insert("youtube.com", reason: .answers)
        #expect(held.contains("youtube.com") && !held.isReleased("youtube.com"))
        // Held for scrolling, a let-go site stays let go.
        held.release("example.com")
        held.insert("example.com", reason: .scrolling)
        #expect(held.isReleased("example.com"))
    }

    @Test func clicksAnsweredInTimeHoldNothing() {
        let page = Page("example.com")
        for answer in [20.0, 99, 150, 40, 60, 30] { #expect(!page.answered(answer)) }
        #expect(!page.judge.held && page.judge.answers == [40, 60, 30])
    }

    /// Held for late answers, a page answering in time near 60 stays held; one answering no quicker is let go, to be
    /// judged by its frames only, and its site isn't let go for good.
    @Test func aHoldForLateAnswersStaysOnlyWhenItHelps() {
        let helped = Page("youtube.com")
        _ = helped.answered(900, 1000)
        #expect(helped.answeredHeld(20) == nil)
        #expect(helped.answeredHeld(35) == .helps)
        #expect(helped.judge.held && !helped.judge.measuresHeld)

        let busy = Page("busy.example")
        _ = busy.answered(300, 320)
        #expect(busy.answeredHeld(310) == nil)
        #expect(busy.answeredHeld(290) == .slower)
        #expect(!busy.judge.held && !busy.judge.released && busy.judge.answersOff)
        #expect(!busy.answered(400, 400, 400))
        // Its frames still hold it.
        #expect(!busy.add(Self.heavy))
        #expect(busy.add(Self.heavy))
        #expect(busy.judge.reason == .scrolling)
    }

    /// Held for late answers in an earlier launch, with nothing to compare: still late near 60, it's measured at the
    /// full rate again.
    @Test func aHoldForAnswersFromBeforeIsMeasuredAgain() {
        let page = Page("youtube.com")
        page.judge.hold(fullRate: nil, reason: .answers)
        #expect(page.judge.answersDecide)
        _ = page.answeredHeld(500)
        #expect(page.answeredHeld(600) == .slower)
        #expect(!page.judge.held && !page.judge.answersOff)
        _ = page.answered(500)
        #expect(page.answered(700))
    }

    /// A window moved to a display at another rate: the gaps measured before it aren't judged at the new one's rate.
    @Test func framesFromAnotherDisplayAreNotMixedIn() {
        let page = Page("example.com")
        let half = Array(repeating: Self.at120, count: 70)
        #expect(!page.add(half, interval: Self.at120))
        #expect(!page.add(Array(repeating: Self.at160, count: 90), interval: Self.at160))
        #expect(page.judge.windows.isEmpty)
        #expect(!page.add(Array(repeating: Self.at160, count: 80), interval: Self.at160))
        #expect(page.judge.windows.count == 1 && page.judge.windows[0] < 0.01)
    }

    /// Fresh choices, WebKit's real flags.
    private func with(_ body: () throws -> Void) rethrows {
        let name = "FramePacingTests-\(UUID().uuidString)"
        let saved = (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults)
        let defaults = UserDefaults(suiteName: name)!
        FeatureFlags.defaults = defaults
        DeveloperTools.defaults = defaults
        FeatureFlags.engine = WebKitFeatures()
        let (throttled, held) = (FramePacing.throttled, FramePacing.held)
        FramePacing.throttled = { false }
        FramePacing.held = FramePacing.HeldSites()
        defer {
            defaults.removeScratchSuite(name)
            (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults) = saved
            FramePacing.throttled = throttled
            FramePacing.held = held
        }
        try body()
    }

    /// A page made as Zigzag makes a tab's.
    private func page() -> WKWebView {
        WKWebView(frame: .zero, configuration: WebKitSetup.makeConfiguration(for: Profiles.shared.profile(Profile.defaultID)))
    }

    private func near60(_ preferences: WKPreferences) throws -> Bool {
        let feature = try #require(((WKPreferences.self as AnyObject).perform(WebKitFeatures.listSelector)?.takeUnretainedValue() as? [NSObject])?
            .first { $0.value(forKey: "key") as? String == Self.key })
        let isEnabled = NSSelectorFromString("_isEnabledForFeature:")
        typealias IsEnabled = @convention(c) (AnyObject, Selector, AnyObject) -> Bool
        return unsafeBitCast(preferences.method(for: isEnabled), to: IsEnabled.self)(preferences, isEnabled, feature)
    }

    private func sixtyFlag() throws -> FeatureFlags.Flag {
        try #require(FeatureFlags.flags?.first { $0.key == Self.key })
    }

    @Test func everyPageStartsAtTheChosenRate() throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true else { return }
        try with {
            // A tab's, Mini's and a web app's page; a pop-up's or a page's new window, even from a page held near 60;
            // Reader; an extension's pages.
            #expect(try !near60(WebKitSetup.makeConfiguration(for: Profiles.shared.profile(Profile.defaultID)).preferences))
            let opened = WKWebViewConfiguration()
            FeatureFlags.engine.set(true, key: Self.key, in: opened.preferences)
            WebKitSetup.separatePreferences(of: opened)
            #expect(try !near60(opened.preferences))
            #expect(try !near60(ReaderView.configuration(store: .nonPersistent()).preferences))
            if #available(macOS 15.4, *) {
                #expect(try !near60(Profiles.shared.profile(Profile.defaultID).extensions.controller.configuration.webViewConfiguration.preferences))
            }
            // Held near 60 in Settings: every one of them starts there.
            FeatureFlags.set(true, for: try sixtyFlag())
            #expect(try near60(WebKitSetup.makeConfiguration(for: Profiles.shared.profile(Profile.defaultID)).preferences))
            let another = WKWebViewConfiguration()
            WebKitSetup.separatePreferences(of: another)
            #expect(try near60(another.preferences))
            #expect(try near60(ReaderView.configuration(store: .nonPersistent()).preferences))
        }
    }

    @Test func theSwitchHoldsEveryPageAndNothingIsMeasured() throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true else { return }
        try with {
            let webView = WKWebView()
            // At the full rate a page measures; held near 60 in Settings, none does, and none is changed.
            #expect(FramePacing.received([:], site: "example.com", from: webView) == .measure)
            FeatureFlags.set(true, for: try sixtyFlag())
            #expect(FramePacing.received([:], site: "example.com", from: webView) == .stop)
            #expect(FramePacing.received(["gaps": Self.heavy + Self.heavy], site: "example.com", from: webView, rate: 120) == .stop)
            #expect(!FramePacing.holds(webView))
            // A page with no site measures nothing.
            FeatureFlags.set(false, for: try sixtyFlag())
            #expect(FramePacing.received([:], site: "", from: webView) == .stop)
        }
    }

    @Test func aHeldPageChangesRateOnlyOnceScrollingStops() throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true else { return }
        try with { () throws in
            let webView = page()
            #expect(FramePacing.received([:], site: "github.com", from: webView) == .measure)
            #expect(FramePacing.received(["gaps": Self.heavy], site: "github.com", from: webView, rate: 120) == .measure)
            // Judged too heavy mid-scroll: nothing changes yet, and the page is asked to say when it's still.
            #expect(FramePacing.received(["gaps": Self.heavy], site: "github.com", from: webView, rate: 120) == .settle)
            #expect(!FramePacing.holds(webView))
            #expect(try !near60(webView.configuration.preferences))
            // Held, it's measured again near 60, to tell whether holding helped.
            #expect(FramePacing.received(["still": true], site: "github.com", from: webView) == .measure)
            #expect(FramePacing.holds(webView))
            #expect(try near60(webView.configuration.preferences))
            // Or at its next page, should scrolling never be said to stop.
            let other = page()
            _ = FramePacing.received([:], site: "example.com", from: other)
            _ = FramePacing.received(["gaps": Self.heavy], site: "example.com", from: other, rate: 120)
            #expect(FramePacing.received(["gaps": Self.heavy], site: "example.com", from: other, rate: 120) == .settle)
            #expect(FramePacing.received([:], site: "example.com", from: other) == .measure)
            #expect(FramePacing.holds(other))
        }
    }

    @Test func aPageHeldAfterClicksIsKeptWithItsReason() throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true else { return }
        try with { () throws in
            let webView = page()
            #expect(FramePacing.received([:], site: "youtube.com", from: webView) == .measure)
            #expect(FramePacing.received(["gaps": Self.heavy, "why": "input"], site: "youtube.com", from: webView, rate: 120) == .measure)
            #expect(FramePacing.received(["gaps": Self.heavy, "why": "input"], site: "youtube.com", from: webView, rate: 120) == .settle)
            #expect(FramePacing.received(["still": true], site: "youtube.com", from: webView) == .measure)
            #expect(FramePacing.holds(webView))
            #expect(FramePacing.held.contains("youtube.com") && FramePacing.held.reason("youtube.com") == .input)
            FramePacing.reloadHeld()
            #expect(FramePacing.held.reason("youtube.com") == .input)
            // Scrolling says so too; a list from before has no reasons.
            FramePacing.held.insert("github.com", reason: .scrolling)
            #expect(FramePacing.held.reason("github.com") == .scrolling)
            FramePacing.held.release("youtube.com")
            #expect(FramePacing.held.reason("youtube.com") == nil)
        }
    }

    @Test func aSiteHeldBeforeStartsHeld() throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true else { return }
        try with { () throws in
            FramePacing.held.insert("github.com", fullRate: 75)
            let webView = page()
            // Held as the page starts, before any scroll, and measured near 60 until that's shown to help.
            #expect(FramePacing.received([:], site: "github.com", from: webView) == .measure)
            #expect(FramePacing.holds(webView))
            #expect(try near60(webView.configuration.preferences))
            #expect(FramePacing.received(["gaps": frames(Self.at60)], site: "github.com", from: webView, rate: 120) == .measure)
            #expect(FramePacing.received(["gaps": frames(Self.at60)], site: "github.com", from: webView, rate: 120) == .stop)
            #expect(FramePacing.holds(webView))
            // Another site goes back to the full rate and measures.
            #expect(FramePacing.received([:], site: "example.com", from: webView) == .measure)
            #expect(!FramePacing.holds(webView))
        }
    }

    /// The page of #602: held near 60 it scrolls slower than at the full rate, so it goes back there once scrolling
    /// stops, and its site starts at the full rate after a relaunch too, measured no more.
    @Test func aPageSlowerHeldGoesBackToTheFullRate() throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true else { return }
        try with { () throws in
            let webView = page()
            let full = Self.clock(Self.overByAFew, near60: false)
            let held = Self.clock(Self.overByAFew, near60: true)
            #expect(FramePacing.received([:], site: "bilibili.com", from: webView) == .measure)
            #expect(FramePacing.received(["gaps": full], site: "bilibili.com", from: webView, rate: 120) == .measure)
            #expect(FramePacing.received(["gaps": full], site: "bilibili.com", from: webView, rate: 120) == .settle)
            #expect(FramePacing.received(["still": true], site: "bilibili.com", from: webView) == .measure)
            #expect(try near60(webView.configuration.preferences))
            #expect(FramePacing.received(["gaps": held], site: "bilibili.com", from: webView, rate: 120) == .measure)
            // Slower held: back to the full rate once scrolling stops, and measured no more.
            #expect(FramePacing.received(["gaps": held], site: "bilibili.com", from: webView, rate: 120) == .settle)
            #expect(FramePacing.held.isReleased("bilibili.com") && !FramePacing.held.contains("bilibili.com"))
            #expect(FramePacing.received(["still": true], site: "bilibili.com", from: webView) == .stop)
            #expect(!FramePacing.holds(webView))
            #expect(try !near60(webView.configuration.preferences))
            // After a relaunch the site starts at the full rate, and nothing runs in it.
            FramePacing.reloadHeld()
            let again = page()
            #expect(FramePacing.received([:], site: "bilibili.com", from: again) == .stop)
            #expect(!FramePacing.holds(again))
            // Clearing the site's data forgets that too.
            FramePacing.forget(site: "bilibili.com")
            #expect(!FramePacing.held.isReleased("bilibili.com"))
        }
    }

    @Test func heldSitesAreKeptAcrossLaunchesForAMonth() throws {
        try with { () throws in
            let now = Date()
            FramePacing.held.insert("github.com", now: now)
            FramePacing.reloadHeld()
            #expect(FramePacing.held.contains("github.com"))
            #expect(!FramePacing.held.contains("example.com"))
            // A month on, it's let go.
            #expect(!FramePacing.held.contains("github.com", now: now.addingTimeInterval(FramePacing.HeldSites.keptFor + 1)))
            // Clearing the site's data, or History since before it was held, forgets it.
            FramePacing.forget(site: "github.com")
            FramePacing.reloadHeld()
            #expect(!FramePacing.held.contains("github.com"))
            FramePacing.held.insert("github.com", now: now)
            FramePacing.forget(since: now.addingTimeInterval(-60))
            #expect(!FramePacing.held.contains("github.com"))
        }
    }

    @Test func heldSitesKeepTheLatestFew() {
        var held = FramePacing.HeldSites()
        let start = Date()
        for i in 0..<(FramePacing.HeldSites.maxSites + 5) { held.insert("site\(i).com", now: start.addingTimeInterval(Double(i))) }
        #expect(held.sites.count == FramePacing.HeldSites.maxSites)
        #expect(!held.contains("site0.com", now: start.addingTimeInterval(300)))
        #expect(held.contains("site\(FramePacing.HeldSites.maxSites + 4).com", now: start.addingTimeInterval(300)))
        // Ones held over a month ago go as another is held.
        held.insert("new.com", now: start.addingTimeInterval(FramePacing.HeldSites.keptFor + 500))
        #expect(held.sites.keys.sorted() == ["new.com"])
    }

    @Test func inLowPowerModePagesStartNear60AndAreStillJudged() throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true else { return }
        try with { () throws in
            FramePacing.throttled = { true }
            let configuration = WebKitSetup.makeConfiguration(for: Profiles.shared.profile(Profile.defaultID))
            #expect(try near60(configuration.preferences))
            let opened = WKWebViewConfiguration()
            WebKitSetup.separatePreferences(of: opened)
            #expect(try near60(opened.preferences))
            let webView = WKWebView(frame: .zero, configuration: configuration)
            #expect(FramePacing.received([:], site: "example.com", from: webView) == .measure)
            #expect(FramePacing.holds(webView))
            // Judged at the 60 it's held to: steady there is keeping up.
            let sixty = frames(1000.0 / 60)
            for _ in 0..<3 { #expect(FramePacing.received(["gaps": sixty], site: "example.com", from: webView, rate: 120) == .measure) }
            // Out of Low Power Mode, its next page is at the full rate again.
            FramePacing.throttled = { false }
            #expect(FramePacing.received([:], site: "example.com", from: webView) == .measure)
            #expect(!FramePacing.holds(webView))
            #expect(try !near60(WebKitSetup.makeConfiguration(for: Profiles.shared.profile(Profile.defaultID)).preferences))
        }
    }

    /// The same page, its clicks answered a second late and its frames on the beat, on displays of each rate: held on
    /// 160 Hz and 120 Hz, never judged on 60 Hz, where pages already draw near 60. A page drawing 100 fps misses too
    /// many of a 160 Hz display's frames, while one on its beat keeps up.
    @Test func theRuleOnA160A120AndA60HzDisplay() throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true else { return }
        try with { () throws in
            for (rate, holds) in [(160, true), (120, true), (60, false)] {
                let webView = page()
                let site = "rate\(rate).example"
                let beat = frames(1000 / Double(rate))
                #expect(FramePacing.received([:], site: site, from: webView) == .measure)
                #expect(FramePacing.received(["gaps": beat, "answers": [1200], "why": "input"], site: site, from: webView, rate: rate) == .measure)
                let reply = FramePacing.received(["gaps": beat, "answers": [1100], "why": "input"], site: site, from: webView, rate: rate)
                #expect(reply == (holds ? .settle : .measure), "\(rate) Hz")
                _ = FramePacing.received(["still": true], site: site, from: webView)
                #expect(FramePacing.holds(webView) == holds, "\(rate) Hz")
                #expect(try near60(webView.configuration.preferences) == holds, "\(rate) Hz")
                #expect(FramePacing.held.contains(site) == holds && (!holds || FramePacing.held.reason(site) == .answers))
            }
            let steady = page()
            _ = FramePacing.received([:], site: "steady.example", from: steady)
            for _ in 0..<3 { #expect(FramePacing.received(["gaps": frames(Self.at160)], site: "steady.example", from: steady, rate: 160) == .measure) }
            let slow = page()
            _ = FramePacing.received([:], site: "slow.example", from: slow)
            #expect(FramePacing.received(["gaps": frames(10)], site: "slow.example", from: slow, rate: 160) == .measure)
            #expect(FramePacing.received(["gaps": frames(10)], site: "slow.example", from: slow, rate: 160) == .settle)
        }
    }

    /// A window on a 60 Hz display moved to a 160 Hz one: judged once it's there, held, and its setting follows.
    @Test func aWindowMovedToAFasterDisplayIsJudgedThere() throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true else { return }
        try with { () throws in
            let webView = page()
            #expect(FramePacing.received([:], site: "youtube.com", from: webView) == .measure)
            for _ in 0..<3 {
                #expect(FramePacing.received(["gaps": frames(Self.at60), "answers": [1200], "why": "input"], site: "youtube.com", from: webView, rate: 60) == .measure)
            }
            #expect(!FramePacing.holds(webView) && FramePacing.judge(of: webView)?.answers.isEmpty == true)
            #expect(try !near60(webView.configuration.preferences))
            // Moved to the 160 Hz display.
            #expect(FramePacing.received(["gaps": frames(Self.at160), "answers": [1200], "why": "input"], site: "youtube.com", from: webView, rate: 160) == .measure)
            #expect(FramePacing.received(["gaps": frames(Self.at160), "answers": [900], "why": "input"], site: "youtube.com", from: webView, rate: 160) == .settle)
            #expect(FramePacing.received(["still": true], site: "youtube.com", from: webView) == .measure)
            #expect(FramePacing.holds(webView))
            #expect(try near60(webView.configuration.preferences))
            // Near 60 it answers in time: kept, and measured no more.
            #expect(FramePacing.received(["gaps": frames(Self.at60), "answers": [25]], site: "youtube.com", from: webView, rate: 160) == .measure)
            #expect(FramePacing.received(["gaps": frames(Self.at60), "answers": [30]], site: "youtube.com", from: webView, rate: 160) == .stop)
            #expect(FramePacing.holds(webView))
            // After a relaunch it starts held, and is judged by its answers.
            FramePacing.reloadHeld()
            let again = page()
            #expect(FramePacing.received([:], site: "youtube.com", from: again) == .measure)
            #expect(FramePacing.holds(again) && FramePacing.judge(of: again)?.answersDecide == true)
        }
    }

    /// Holding a page changes only that page's setting: other pages, new ones, and Zigzag's own drawing (sidebar,
    /// swipes, animations), which never goes through it, keep the display's full rate.
    @Test func holdingAPageLeavesZigzagAtTheFullRate() throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true else { return }
        try with { () throws in
            let held = page(), other = page()
            _ = FramePacing.received([:], site: "youtube.com", from: held)
            _ = FramePacing.received([:], site: "example.com", from: other)
            _ = FramePacing.received(["gaps": [Double](), "answers": [1200, 1100]], site: "youtube.com", from: held, rate: 160)
            _ = FramePacing.received(["still": true], site: "youtube.com", from: held)
            #expect(FramePacing.holds(held) && !FramePacing.holds(other))
            #expect(held.configuration.preferences !== other.configuration.preferences)
            #expect(try near60(held.configuration.preferences))
            #expect(try !near60(other.configuration.preferences))
            #expect(try !near60(WebKitSetup.makeConfiguration(for: Profiles.shared.profile(Profile.defaultID)).preferences))
            #expect(!FeatureFlags.pagesStartNear60FPS)
        }
    }

    // MARK: A real page

    /// A page that works for `work` ms in each animation frame, with a button whose click it answers in a task of its
    /// own, as video players do; `video` plays a small muted video drawn 30 times a second.
    private static func busyPage(work: Int, video: Bool) -> String {
        """
        <!doctype html><html><head><meta charset="utf-8"><style>.c{display:inline-block;width:90px;height:20px;margin:1px;font:10px sans-serif}
        .hot{color:#c00;background:#eee}#play{position:fixed;left:10px;top:10px;width:120px;height:40px}</style></head>
        <body><button id="play">play</button><div id="app"></div><script>
        const app = document.getElementById('app'), button = document.getElementById('play'), clicks = [];
        for (let i = 0; i < 3000; i++) { const d = document.createElement('div'); d.className = 'c'; d.textContent = 'cell ' + i; app.appendChild(d); }
        let tick = 0;
        const step = () => {
          tick++;
          const end = performance.now() + \(work);
          while (performance.now() < end) {}
          for (let k = 0; k < \(work > 2 ? 50 : 0); k++) { const c = app.children[(tick * 131 + k * 17) % 3000]; c.classList.toggle('hot'); c.textContent = 'x' + tick; }
          requestAnimationFrame(step);
        };
        requestAnimationFrame(step);
        button.addEventListener('click', (e) => { const at = e.timeStamp; setTimeout(() => { clicks.push(performance.now() - at); button.classList.toggle('hot'); }, 0); });
        if (\(video)) {
          const canvas = document.createElement('canvas'); canvas.width = 320; canvas.height = 180;
          const g = canvas.getContext('2d'); let n = 0;
          setInterval(() => { g.fillStyle = 'hsl(' + (n++ * 7 % 360) + ',60%,50%)'; g.fillRect(0, 0, 320, 180); }, 33);
          const v = document.createElement('video'); v.muted = true; v.width = 320; v.height = 180; v.srcObject = canvas.captureStream(30);
          document.body.prepend(v); v.play();
        }
        window.__page = {
          rect() { const r = button.getBoundingClientRect(); return [r.left, r.top, r.width, r.height]; },
          take() { const out = clicks.slice(); clicks.length = 0; return out; },
          playing() { const v = document.querySelector('video'); return !!v && !v.paused && v.readyState >= 2; },
        };
        </script></body></html>
        """
    }

    @Test(arguments: [true, false], [true, false])
    func hidingWhileWaitingForTheRateReply(hidden: Bool, playedInMainFrame: Bool) throws {
        let context = try #require(JSContext())
        context.evaluateScript("""
        var window = this, top = this, handlers = {}, frame, timer, reply, stillCount = 0;
        var queries = 0, presses = 0, document = {readyState: 'complete', hidden: false, querySelectorAll() { queries++; return []; }};
        var performance = {now: () => 1}, __zigzagMedia = {played: \(playedInMainFrame)};
        function addEventListener(type, handler) { handlers[type] = handler; }
        function removeEventListener(type) { delete handlers[type]; }
        function requestAnimationFrame(f) { frame = f; }
        function setTimeout(f) { timer = f; }
        function clearTimeout() { timer = null; }
        var webkit = {messageHandlers: {\(FramePacing.messageName): {postMessage(body) {
            if (body.pressed) presses++;
            return {then(f) {
                if (body.still) { stillCount++; reply = f; }
                else f(body.gaps ? 'settle' : true);
            }};
        }}}};
        """)
        context.evaluateScript(FramePacing.script.source)
        context.evaluateScript("""
        handlers.scroll();
        frame(20);
        frame(1020);
        timer();
        document.hidden = \(hidden);
        reply('wait');
        if (timer) { timer(); reply('wait'); }
        """)
        try #require(context.exception == nil)
        #expect(context.evaluateScript("stillCount").toInt32() == (hidden ? 2 : 1))
        #expect(context.evaluateScript("timer === null").toBool())

        // WebKit can confirm playback the main frame can't see. No more searches or playback queries.
        context.evaluateScript("document.hidden = false; handlers.scroll(); timer(); reply('wait');")
        try #require(context.exception == nil)
        #expect(context.evaluateScript("stillCount").toInt32() == (hidden ? 3 : 2))
        #expect(context.evaluateScript("queries").toInt32() == (playedInMainFrame ? 0 : 1))
        #expect(context.evaluateScript("timer === null").toBool())
        context.evaluateScript("handlers.pointerdown({type: 'pointerdown', isTrusted: true}); handlers.pointerup(); timer(); reply('wait');")
        try #require(context.exception == nil)
        #expect(context.evaluateScript("presses").toInt32() == 0)
        #expect(context.evaluateScript("timer === null").toBool())
    }

    /// A feed has already reported playback, then removed the clip. Press and settle without
    /// asking about playback again or walking the whole document to find that clip (#1019).
    @Test(arguments: [true, false]) func aKnownPlayerNeedsNoFurtherSearch(played: Bool) throws {
        let context = try #require(JSContext())
        context.evaluateScript("""
        var window = this, top = this, handlers = {}, posted = [], queries = 0, frame, timer;
        var document = {readyState: 'complete', querySelectorAll() { queries++; return []; }};
        var performance = {now: () => 1};
        function addEventListener(type, handler) { handlers[type] = handler; }
        function removeEventListener(type) { delete handlers[type]; }
        function requestAnimationFrame(f) { frame = f; }
        function setTimeout(f) { timer = f; }
        function clearTimeout() {}
        var webkit = {messageHandlers: {\(FramePacing.messageName): {postMessage(body) {
            posted.push(body);
            return {then(f) { f(body.gaps ? 'settle' : !body.pressed); }, catch() {}};
        }}}};
        """)
        context.evaluateScript(FramePacing.script.source)
        context.evaluateScript(FramePacing.frameScript.source)
        if played { context.evaluateScript("handlers.playing()") }
        context.evaluateScript("""
        handlers.pointerdown({type: 'pointerdown', isTrusted: true});
        handlers.pointerup();
        frame(20);
        frame(1020);
        timer();
        """)
        try #require(context.exception == nil)
        #expect(context.evaluateScript("posted.some(m => m.pressed)").toBool() == !played)
        #expect(context.evaluateScript("queries").toInt32() == (played ? 0 : 1))
        try #require(context.evaluateScript("posted.some(m => m.still)").toBool())
        #expect(context.evaluateScript("posted.find(m => m.still).playing").toBool() == played)
    }

    private final class Loaded: NSObject, WKNavigationDelegate {
        var done = false
        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { done = true }
    }

    /// A tab's page in a window on the main display, loaded with `html` as `site`.
    private func shown(_ html: String, site: String) async throws -> (WKWebView, NSWindow) {
        let webView = page()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1000, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 1000, height: 700))
        window.contentView = content
        webView.frame = content.bounds
        content.addSubview(webView)
        window.orderFrontRegardless()
        let loaded = Loaded()
        webView.navigationDelegate = loaded
        webView.loadHTMLString(html, baseURL: URL(string: "https://\(site)/"))
        for _ in 0..<200 where !loaded.done { try await Task.sleep(for: .milliseconds(50)) }
        webView.navigationDelegate = nil
        try await Task.sleep(for: .milliseconds(800))
        return (webView, window)
    }

    /// Clicks the page's button `count` times, 300 ms apart; what each took to be answered, in ms.
    private func click(_ webView: WKWebView, _ window: NSWindow, count: Int) async throws -> [Double] {
        let rect = try #require(try await webView.callAsyncJavaScript("return window.__page.rect()", contentWorld: .page) as? [Double])
        window.makeFirstResponder(webView)
        let point = webView.convert(NSPoint(x: rect[0] + rect[2] / 2, y: webView.isFlipped ? rect[1] + rect[3] / 2 : webView.bounds.height - rect[1] - rect[3] / 2), to: nil)
        _ = try await webView.callAsyncJavaScript("return window.__page.take()", contentWorld: .page)
        for i in 0..<count {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                            windowNumber: window.windowNumber, context: nil, eventNumber: i, clickCount: 1, pressure: 1))
                if type == .leftMouseDown { webView.mouseDown(with: event) } else { webView.mouseUp(with: event) }
            }
            try await Task.sleep(for: .milliseconds(300))
        }
        try await Task.sleep(for: .milliseconds(200))
        return try await webView.callAsyncJavaScript("return window.__page.take()", contentWorld: .page) as? [Double] ?? []
    }

    private func mean(_ values: [Double]) -> Double { values.isEmpty ? .infinity : values.reduce(0, +) / Double(values.count) }

    /// The page of #687 on a display faster than 60: one that works 12 ms in each frame misses about 40% of a 120 Hz
    /// display's frames. Clicked, it's held near 60, draws there and answers clicks no later; a light page playing a
    /// video, clicked the same, stays at the full rate.
    @Test func aHeavyPageIsHeldAfterClicks() async throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true,
              (NSScreen.main?.maximumFramesPerSecond ?? 60) > 60 else { return }
        let name = "FramePacingTests-\(UUID().uuidString)"
        let saved = (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults)
        let defaults = UserDefaults(suiteName: name)!
        FeatureFlags.defaults = defaults
        DeveloperTools.defaults = defaults
        FeatureFlags.engine = WebKitFeatures()
        let (throttled, held) = (FramePacing.throttled, FramePacing.held)
        FramePacing.throttled = { false }
        FramePacing.held = FramePacing.HeldSites()
        defer {
            defaults.removeScratchSuite(name)
            (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults) = saved
            FramePacing.throttled = throttled
            FramePacing.held = held
        }

        // Let the 12 ms animation and its window go before measuring the light page.
        try await checkHeavyPageAfterClicks()

        let (light, lightWindow) = try await shown(Self.busyPage(work: 1, video: true), site: "light-687.test")
        defer { lightWindow.orderOut(nil) }
        #expect(try await light.callAsyncJavaScript("return window.__page.playing()", contentWorld: .page) as? Bool == true)
        _ = try await click(light, lightWindow, count: 8)
        try await Task.sleep(for: .milliseconds(800))
        #expect((FramePacing.judge(of: light)?.judged ?? 0) >= 2)
        #expect(!FramePacing.holds(light) && !FramePacing.held.contains("light-687.test"),
                "light page frame rates: \(FramePacing.judge(of: light)?.fullRates ?? [])")
    }

    private func checkHeavyPageAfterClicks() async throws {
        let (heavy, heavyWindow) = try await shown(Self.busyPage(work: 12, video: false), site: "heavy-687.test")
        defer { heavyWindow.orderOut(nil) }
        #expect(!FramePacing.holds(heavy))
        // A few clicks at the full rate: each measures a second of frames, and two slow seconds hold the page once
        // the clicks stop.
        let full = try await click(heavy, heavyWindow, count: 12)
        try await Task.sleep(for: .milliseconds(800))
        #expect(FramePacing.holds(heavy))
        #expect(FramePacing.judge(of: heavy)?.reason == .input)
        #expect(FramePacing.held.reason("heavy-687.test") == .input)
        // Held, it draws near 60 and the same clicks are answered no later, so the hold is kept.
        let near60 = try await click(heavy, heavyWindow, count: 12)
        try await Task.sleep(for: .milliseconds(800))
        let judge = FramePacing.judge(of: heavy)
        #expect(judge?.verdict == .helps && judge?.released == false)
        #expect(judge?.heldRates.allSatisfy { $0 < 66 } == true, "\(judge?.heldRates ?? [])")
        #expect(mean(near60) <= mean(full) + 5, "full rate \(full), near 60 \(near60)")
    }

    /// A page held while a field in it has the keyboard changes its rate only once the field loses focus: the hide and
    /// show that changes it would take the field's focus mid-typing (#687).
    @Test func aHeldPageWaitsForItsFieldToLoseFocus() async throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true,
              (NSScreen.main?.maximumFramesPerSecond ?? 60) > 60 else { return }
        let name = "FramePacingTests-\(UUID().uuidString)"
        let saved = (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults)
        let defaults = UserDefaults(suiteName: name)!
        FeatureFlags.defaults = defaults
        DeveloperTools.defaults = defaults
        FeatureFlags.engine = WebKitFeatures()
        let (throttled, held) = (FramePacing.throttled, FramePacing.held)
        FramePacing.throttled = { false }
        FramePacing.held = FramePacing.HeldSites()
        defer {
            defaults.removeScratchSuite(name)
            (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults) = saved
            FramePacing.throttled = throttled
            FramePacing.held = held
        }

        // Clicking the button leaves the field focused, as a page's own buttons beside a search field can.
        let html = Self.busyPage(work: 12, video: false).replacingOccurrences(of: "</script></body>", with: """
        const field = document.createElement('input'); document.body.prepend(field);
        button.addEventListener('mousedown', (e) => e.preventDefault());
        window.__field = { focus() { field.focus(); return document.activeElement === field; }, focused() { return document.activeElement === field; }, blur() { field.blur(); } };
        </script></body>
        """)
        let (heavy, window) = try await shown(html, site: "field-687.test")
        defer { window.orderOut(nil) }
        #expect(try await heavy.callAsyncJavaScript("return window.__field.focus()", contentWorld: .page) as? Bool == true)
        _ = try await click(heavy, window, count: 12)
        #expect(FramePacing.judge(of: heavy)?.held == true)
        try await Task.sleep(for: .milliseconds(800))
        #expect(!FramePacing.holds(heavy))
        #expect(try await heavy.callAsyncJavaScript("return window.__field.focused()", contentWorld: .page) as? Bool == true)
        _ = try await heavy.callAsyncJavaScript("window.__field.blur()", contentWorld: .page)
        for _ in 0..<40 where !FramePacing.holds(heavy) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(FramePacing.holds(heavy))
    }

    /// A real page whose frames keep up but whose own press handler works 160 ms, so a task queued at the press runs
    /// that late: its frames never hold it (a gap that long is a pause), its answers do. Held, it answers no quicker,
    /// so it goes back to the full rate, and its site isn't let go for good.
    @Test func aRealPageAnsweringLateIsHeldByItsAnswers() async throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true,
              (NSScreen.main?.maximumFramesPerSecond ?? 60) > 60 else { return }
        let name = "FramePacingTests-\(UUID().uuidString)"
        let saved = (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults)
        let defaults = UserDefaults(suiteName: name)!
        FeatureFlags.defaults = defaults
        DeveloperTools.defaults = defaults
        FeatureFlags.engine = WebKitFeatures()
        let (throttled, held) = (FramePacing.throttled, FramePacing.held)
        FramePacing.throttled = { false }
        FramePacing.held = FramePacing.HeldSites()
        defer {
            defaults.removeScratchSuite(name)
            (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults) = saved
            FramePacing.throttled = throttled
            FramePacing.held = held
        }

        let html = Self.busyPage(work: 1, video: false).replacingOccurrences(of: "</script></body>", with: """
        button.addEventListener('pointerdown', () => { const end = performance.now() + 160; while (performance.now() < end) {} });
        </script></body>
        """)
        let (late, window) = try await shown(html, site: "late-687.test")
        defer { window.orderOut(nil) }
        _ = try await click(late, window, count: 3)
        for _ in 0..<60 where !FramePacing.holds(late) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(FramePacing.holds(late))
        #expect(FramePacing.judge(of: late)?.reason == .answers)
        #expect(FramePacing.held.reason("late-687.test") == .answers)
        _ = try await click(late, window, count: 4)
        for _ in 0..<60 where FramePacing.holds(late) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!FramePacing.holds(late))
        #expect(FramePacing.judge(of: late)?.answersOff == true)
        #expect(!FramePacing.held.contains("late-687.test") && !FramePacing.held.isReleased("late-687.test"))
    }

    /// The hide and show that changes a page's rate pauses its video and drops a click that lands meanwhile, so a page
    /// that played in sight waits, its video stopped too: it takes the rate once it's out of sight (#1019).
    @Test func aPagePlayingInSightIsNeverHiddenForItsRate() async throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true,
              (NSScreen.main?.maximumFramesPerSecond ?? 60) > 60 else { return }
        let name = "FramePacingTests-\(UUID().uuidString)"
        let saved = (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults)
        let defaults = UserDefaults(suiteName: name)!
        FeatureFlags.defaults = defaults
        DeveloperTools.defaults = defaults
        FeatureFlags.engine = WebKitFeatures()
        let (throttled, held) = (FramePacing.throttled, FramePacing.held)
        FramePacing.throttled = { false }
        FramePacing.held = FramePacing.HeldSites()
        defer {
            defaults.removeScratchSuite(name)
            (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults) = saved
            FramePacing.throttled = throttled
            FramePacing.held = held
        }

        let html = Self.busyPage(work: 12, video: true).replacingOccurrences(of: "</script></body>", with: """
        const seen = []; document.addEventListener('visibilitychange', () => seen.push(document.visibilityState));
        document.querySelector('video').addEventListener('pause', () => seen.push('pause'));
        window.__seen = { take() { const out = seen.join(' '); seen.length = 0; return out; }, stop() { document.querySelector('video').pause(); } };
        </script></body>
        """)
        let (heavy, window) = try await shown(html, site: "video-1019.test")
        defer { window.orderOut(nil) }
        #expect(try await heavy.callAsyncJavaScript("return window.__page.playing()", contentWorld: .page) as? Bool == true)
        _ = try await heavy.callAsyncJavaScript("return window.__seen.take()", contentWorld: .page)
        // Judged too heavy after clicks, it's held, but its rate waits while the video plays: never hidden, nothing paused.
        _ = try await click(heavy, window, count: 12)
        try await Task.sleep(for: .milliseconds(800))
        #expect(FramePacing.judge(of: heavy)?.held == true)
        #expect(!FramePacing.holds(heavy))
        #expect(try await heavy.callAsyncJavaScript("return window.__seen.take()", contentWorld: .page) as? String == "")
        // Clicks meanwhile are all answered.
        #expect(try await click(heavy, window, count: 3).count == 3)
        #expect(!FramePacing.holds(heavy))
        // Its video stopped, it still waits: a click may play it again.
        _ = try await heavy.callAsyncJavaScript("window.__seen.stop()", contentWorld: .page)
        #expect(try await click(heavy, window, count: 3).count == 3)
        try await Task.sleep(for: .milliseconds(800))
        #expect(!FramePacing.holds(heavy))
        #expect(try await heavy.callAsyncJavaScript("return window.__seen.take()", contentWorld: .page) as? String == "pause")
        try await takesItsRateOutOfSight(heavy, window)
    }

    /// The same for a video in an embed of another origin: the page's own script can't see it (#1019).
    @Test func aPageWithAnEmbeddedVideoPlayingIsNeverHiddenForItsRate() async throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true,
              (NSScreen.main?.maximumFramesPerSecond ?? 60) > 60 else { return }
        let name = "FramePacingTests-\(UUID().uuidString)"
        let saved = (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults)
        let defaults = UserDefaults(suiteName: name)!
        FeatureFlags.defaults = defaults
        DeveloperTools.defaults = defaults
        FeatureFlags.engine = WebKitFeatures()
        let (throttled, held) = (FramePacing.throttled, FramePacing.held)
        FramePacing.throttled = { false }
        FramePacing.held = FramePacing.HeldSites()
        defer {
            defaults.removeScratchSuite(name)
            (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults) = saved
            FramePacing.throttled = throttled
            FramePacing.held = held
        }

        // A sandboxed srcdoc frame has its own opaque origin, so it's cross-origin to the page.
        let embed = """
        <body><script>
        const canvas = document.createElement('canvas'); canvas.width = 160; canvas.height = 90;
        const g = canvas.getContext('2d'); let n = 0;
        setInterval(() => { g.fillStyle = 'hsl(' + (n++ * 7 % 360) + ',60%,50%)'; g.fillRect(0, 0, 160, 90); }, 33);
        const v = document.createElement('video'); v.muted = true; v.srcObject = canvas.captureStream(30);
        document.body.append(v); v.play();
        addEventListener('message', () => v.pause());
        </script></body>
        """.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;")
        let html = Self.busyPage(work: 12, video: false).replacingOccurrences(of: "</script></body>", with: """
        const seen = []; document.addEventListener('visibilitychange', () => seen.push(document.visibilityState));
        window.__seen = { take() { const out = seen.join(' '); seen.length = 0; return out; }, stop() { document.querySelector('iframe').contentWindow.postMessage('stop', '*'); } };
        </script><iframe sandbox="allow-scripts" width="160" height="90" style="position:fixed;right:10px;top:10px" srcdoc="\(embed)"></iframe></body>
        """)
        let (heavy, window) = try await shown(html, site: "embed-1019.test")
        defer { window.orderOut(nil) }
        for _ in 0..<40 where !FramePacing.played(heavy) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(FramePacing.played(heavy))
        _ = try await heavy.callAsyncJavaScript("return window.__seen.take()", contentWorld: .page)
        _ = try await click(heavy, window, count: 12)
        try await Task.sleep(for: .milliseconds(800))
        #expect(FramePacing.judge(of: heavy)?.held == true)
        #expect(!FramePacing.holds(heavy))
        #expect(try await heavy.callAsyncJavaScript("return window.__seen.take()", contentWorld: .page) as? String == "")
        #expect(try await click(heavy, window, count: 3).count == 3)
        #expect(!FramePacing.holds(heavy))
        // The embed stopped, the page still waits.
        _ = try await heavy.callAsyncJavaScript("window.__seen.stop()", contentWorld: .page)
        #expect(try await click(heavy, window, count: 3).count == 3)
        try await Task.sleep(for: .milliseconds(800))
        #expect(!FramePacing.holds(heavy))
        #expect(try await heavy.callAsyncJavaScript("return window.__seen.take()", contentWorld: .page) as? String == "")
        try await takesItsRateOutOfSight(heavy, window)
    }

    /// Hidden from sight, a waiting page takes its rate.
    private func takesItsRateOutOfSight(_ webView: WKWebView, _ window: NSWindow) async throws {
        window.orderOut(nil)
        for _ in 0..<60 where !FramePacing.holds(webView) { try await Task.sleep(for: .milliseconds(50)) }
        #expect(FramePacing.holds(webView))
    }

    /// Fresh choices and WebKit's real flags around a real page's test.
    private func live(_ body: () async throws -> Void) async rethrows {
        let name = "FramePacingTests-\(UUID().uuidString)"
        let saved = (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults)
        let defaults = UserDefaults(suiteName: name)!
        FeatureFlags.defaults = defaults
        DeveloperTools.defaults = defaults
        FeatureFlags.engine = WebKitFeatures()
        let (throttled, held) = (FramePacing.throttled, FramePacing.held)
        FramePacing.throttled = { false }
        FramePacing.held = FramePacing.HeldSites()
        defer {
            defaults.removeScratchSuite(name)
            (FeatureFlags.defaults, FeatureFlags.engine, DeveloperTools.defaults) = saved
            FramePacing.throttled = throttled
            FramePacing.held = held
        }
        try await body()
    }

    private var livePages: Bool {
        WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true && (NSScreen.main?.maximumFramesPerSecond ?? 60) > 60
    }

    /// The heavy page with a reel open over it, as Instagram shows one: a muted looping video recorded on the page, from
    /// a blob or a media source (`stream`), in a dialog over the page, in a closed shadow root if `shadow`, under a
    /// clear layer whose clicks pause and play it if `layer`, which the clicks then land on.
    private static func reelPage(stream: Bool, shadow: Bool, layer: Bool) -> String {
        busyPage(work: 12, video: false).replacingOccurrences(of: "</script></body>", with: """
        const seen = []; document.addEventListener('visibilitychange', () => seen.push(document.visibilityState));
        const dialog = document.createElement('div'); dialog.setAttribute('role', 'dialog');
        dialog.style.cssText = 'position:fixed;left:0;right:0;top:60px;bottom:0;background:rgba(0,0,0,.6)';
        const host = document.createElement('div'); host.style.cssText = 'position:absolute;left:300px;top:100px;width:320px;height:180px';
        dialog.append(host); document.body.append(dialog);
        const v = document.createElement('video'); v.muted = true; v.loop = true; v.width = 320; v.height = 180;
        v.addEventListener('pause', () => seen.push('pause'));
        (\(shadow) ? host.attachShadow({ mode: 'closed' }) : host).append(v);
        if (\(layer)) {
          const cover = document.createElement('div'); cover.style.cssText = 'position:absolute;left:300px;top:100px;width:320px;height:180px';
          cover.addEventListener('click', (e) => { const at = e.timeStamp; if (v.paused) v.play(); else v.pause(); setTimeout(() => clicks.push(performance.now() - at), 0); });
          dialog.append(cover);
          window.__page.rect = () => { const r = cover.getBoundingClientRect(); return [r.left, r.top, r.width, r.height]; };
        }
        const drawn = document.createElement('canvas'); drawn.width = 160; drawn.height = 90;
        const pen = drawn.getContext('2d'); let hue = 0;
        setInterval(() => { pen.fillStyle = 'hsl(' + (hue++ * 7 % 360) + ',60%,50%)'; pen.fillRect(0, 0, 160, 90); }, 33);
        const recorder = new MediaRecorder(drawn.captureStream(30), { mimeType: 'video/webm;codecs=vp8' }), parts = [];
        recorder.ondataavailable = (e) => parts.push(e.data);
        recorder.onstop = async () => {
          const blob = new Blob(parts, { type: recorder.mimeType });
          if (\(stream)) {
            const source = new MediaSource(); v.src = URL.createObjectURL(source);
            await new Promise((done) => source.addEventListener('sourceopen', done, { once: true }));
            const buffer = source.addSourceBuffer('video/webm;codecs="vp8"');
            buffer.appendBuffer(await blob.arrayBuffer());
            await new Promise((done) => buffer.addEventListener('updateend', done, { once: true }));
            source.endOfStream();
          } else {
            v.src = URL.createObjectURL(blob);
          }
          v.play();
        };
        recorder.start(); setTimeout(() => recorder.stop(), 1000);
        window.__page.playing = () => !v.paused && v.readyState >= 2;
        window.__seen = { take() { const out = seen.join(' '); seen.length = 0; return out; } };
        window.__reel = {
          paused() { return v.paused; },
          close(path) { dialog.remove(); history.pushState({}, '', path); return location.pathname; },
          open(path) { history.pushState({}, '', path); document.body.append(dialog); v.play(); return location.pathname; },
        };
        </script></body>
        """)
    }

    private func reelPlaying(_ webView: WKWebView) async throws -> Bool {
        for _ in 0..<80 {
            if try await webView.callAsyncJavaScript("return window.__page.playing()", contentWorld: .page) as? Bool == true { return true }
            try await Task.sleep(for: .milliseconds(50))
        }
        return false
    }

    /// A reel's video in a dialog over the page, from a media source, in a closed shadow root the page's script can't
    /// see into: WebKit says it plays, so the page is never hidden for its rate (#1019).
    @Test func aVideoInADialogFromAMediaSourceKeepsThePageInSight() async throws {
        guard livePages else { return }
        try await live {
            let (heavy, window) = try await shown(Self.reelPage(stream: true, shadow: true, layer: false), site: "dialog-1019.test")
            defer { window.orderOut(nil) }
            #expect(try await reelPlaying(heavy))
            _ = try await heavy.callAsyncJavaScript("return window.__seen.take()", contentWorld: .page)
            _ = try await click(heavy, window, count: 12)
            try await Task.sleep(for: .milliseconds(800))
            #expect(FramePacing.judge(of: heavy)?.held == true)
            #expect(FramePacing.played(heavy))
            #expect(!FramePacing.holds(heavy))
            #expect(try await click(heavy, window, count: 3).count == 3)
            #expect(try await heavy.callAsyncJavaScript("return window.__seen.take()", contentWorld: .page) as? String == "")
            try await takesItsRateOutOfSight(heavy, window)
        }
    }

    /// Instagram's reel: clicks land on a clear layer over a blob video and pause and play it. A click that pauses it
    /// never leads to a hide, so the click that plays it again is answered at once (#1019).
    @Test func aClickThatPausesTheVideoNeverHidesThePage() async throws {
        guard livePages else { return }
        try await live {
            let (heavy, window) = try await shown(Self.reelPage(stream: false, shadow: false, layer: true), site: "layer-1019.test")
            defer { window.orderOut(nil) }
            #expect(try await reelPlaying(heavy))
            _ = try await heavy.callAsyncJavaScript("return window.__seen.take()", contentWorld: .page)
            // Twelve clicks pause and play it six times; the page is held, its rate waiting.
            #expect(try await click(heavy, window, count: 12).count == 12)
            for _ in 0..<40 where FramePacing.judge(of: heavy)?.held != true { try await Task.sleep(for: .milliseconds(50)) }
            #expect(FramePacing.judge(of: heavy)?.held == true)
            // One more pauses it, and the page stays as it is.
            #expect(try await click(heavy, window, count: 1).count == 1)
            #expect(try await heavy.callAsyncJavaScript("return window.__reel.paused()", contentWorld: .page) as? Bool == true)
            try await Task.sleep(for: .milliseconds(800))
            #expect(!FramePacing.holds(heavy))
            #expect(try await heavy.callAsyncJavaScript("return window.__seen.take()", contentWorld: .page) as? String == Array(repeating: "pause", count: 7).joined(separator: " "))
            // The next plays it.
            #expect(try await click(heavy, window, count: 1).count == 1)
            #expect(try await heavy.callAsyncJavaScript("return window.__reel.paused()", contentWorld: .page) as? Bool == false)
            #expect(!FramePacing.holds(heavy))
            try await takesItsRateOutOfSight(heavy, window)
        }
    }

    /// A reel closed and opened by address changes within the page: the page is the same one, its judge goes on, and it
    /// still waits with the reel closed (#1019).
    @Test func aRouteChangeKeepsThePageWaiting() async throws {
        guard livePages else { return }
        try await live {
            let (heavy, window) = try await shown(Self.reelPage(stream: true, shadow: false, layer: false), site: "route-1019.test")
            defer { window.orderOut(nil) }
            #expect(try await reelPlaying(heavy))
            _ = try await click(heavy, window, count: 12)
            try await Task.sleep(for: .milliseconds(800))
            #expect(FramePacing.judge(of: heavy)?.held == true)
            _ = try await heavy.callAsyncJavaScript("return window.__seen.take()", contentWorld: .page)
            #expect(try await heavy.callAsyncJavaScript("return window.__reel.close('/')", contentWorld: .page) as? String == "/")
            #expect(try await click(heavy, window, count: 3).count == 3)
            try await Task.sleep(for: .milliseconds(800))
            #expect(FramePacing.judge(of: heavy)?.held == true && FramePacing.judge(of: heavy)?.site == "route-1019.test")
            #expect(FramePacing.played(heavy) && !FramePacing.holds(heavy))
            #expect(try await heavy.callAsyncJavaScript("return window.__reel.open('/reel/2/')", contentWorld: .page) as? String == "/reel/2/")
            #expect(try await reelPlaying(heavy))
            #expect(try await click(heavy, window, count: 3).count == 3)
            try await Task.sleep(for: .milliseconds(800))
            #expect(!FramePacing.holds(heavy))
            let seen = try await heavy.callAsyncJavaScript("return window.__seen.take()", contentWorld: .page) as? String
            #expect(seen?.contains("hidden") == false, "\(seen ?? "")")
            try await takesItsRateOutOfSight(heavy, window)
        }
    }

    @Test func aStillPagePlayingInSightWaitsAndOneOutOfSightTakesItsRate() throws {
        guard WebKitFeatures().flags?.contains(where: { $0.key == Self.key }) == true else { return }
        try with { () throws in
            let webView = page()
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = webView
            window.orderFrontRegardless()
            defer { window.orderOut(nil) }
            _ = FramePacing.received([:], site: "youtube.com", from: webView)
            _ = FramePacing.received(["gaps": Self.heavy, "why": "input"], site: "youtube.com", from: webView, rate: 120)
            #expect(FramePacing.received(["gaps": Self.heavy, "why": "input"], site: "youtube.com", from: webView, rate: 120) == .settle)
            if window.occlusionState.contains(.visible) {
                #expect(FramePacing.received(["still": true, "playing": true], site: "youtube.com", from: webView) == .wait)
                #expect(!FramePacing.holds(webView) && !webView.isHidden)
            }
            // Played once, it waits with nothing playing; a new page starts afresh.
            if window.occlusionState.contains(.visible) {
                #expect(FramePacing.received(["still": true, "playing": false], site: "youtube.com", from: webView) == .wait)
                #expect(!FramePacing.holds(webView) && FramePacing.played(webView))
            }
            // Out of sight, hiding it shows nothing: it takes the rate.
            window.orderOut(nil)
            webView.removeFromSuperview()
            #expect(FramePacing.received(["still": true, "playing": true], site: "youtube.com", from: webView) == .measure)
            #expect(FramePacing.holds(webView))
            _ = FramePacing.received([:], site: "youtube.com", from: webView)
            #expect(!FramePacing.played(webView))
        }
    }
}
