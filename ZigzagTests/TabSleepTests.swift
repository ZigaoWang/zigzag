import Foundation
import WebKit
import Testing
@testable import Zigzag

/// A background tab sleeps only once it's been out of sight a long while, sooner only when lots are awake or the Mac is
/// short of memory, and never with something you typed in it. A page that stops says why.
struct TabSleepTests {
    private let minute: TimeInterval = 60

    private func tab(_ unseen: TimeInterval, mustStay: Bool = false, typed: Bool = false) -> TabSleep.Candidate {
        TabSleep.Candidate(id: UUID(), unseen: unseen, mustStay: mustStay, hasTypedText: typed)
    }

    @Test func aTabUnseenForLessThanAnHourStaysAwake() {
        // Fifteen minutes put it to sleep before: a forum you went back to was loading again every time.
        #expect(TabSleep.sleepers([tab(16 * minute), tab(59 * minute)], awake: 3, memory: .normal).isEmpty)
    }

    @Test func aTabUnseenForAnHourSleeps() {
        let old = tab(61 * minute)
        #expect(TabSleep.sleepers([old, tab(10 * minute)], awake: 3, memory: .normal) == [old.id])
    }

    @Test func manyAwakeSleepsTheLongestUnseenUntilBackToTheCrowd() {
        let tabs = (0..<24).map { tab(TimeInterval(16 + $0) * minute) }
        let slept = TabSleep.sleepers(tabs, awake: 24, memory: .normal)
        // Down to 20 awake, oldest first.
        #expect(slept == tabs.sorted { $0.unseen > $1.unseen }.prefix(4).map(\.id))
    }

    @Test func manyAwakeStillLeavesOnesYouJustLeft() {
        let tabs = (0..<30).map { _ in tab(10 * minute) }
        #expect(TabSleep.sleepers(tabs, awake: 30, memory: .normal).isEmpty)
    }

    @Test func lowOnMemorySleepsTabsUnseenForFiveMinutes() {
        let away = tab(6 * minute), recent = tab(2 * minute)
        #expect(TabSleep.sleepers([away, recent], awake: 3, memory: .low) == [away.id])
    }

    @Test func typedTextAndTabsInUseNeverSleep() {
        let tabs = [tab(5 * 60 * minute, typed: true), tab(5 * 60 * minute, mustStay: true)]
        #expect(TabSleep.sleepers(tabs, awake: 40, memory: .low).isEmpty)
    }

    @Test func aChosenFileStaysAwakeToo() {
        // A file picked into a page, uploading or waiting to be sent: a sleep reloads the page and cuts it short (#877).
        var uploading = tab(5 * 60 * minute)
        uploading.hasChosenFile = true
        let other = tab(5 * 60 * minute)
        #expect(TabSleep.sleepers([uploading], awake: 40, memory: .normal).isEmpty)
        #expect(TabSleep.sleepers([uploading, other], awake: 40, memory: .normal) == [other.id])
        // Memory running short still puts it to sleep.
        #expect(TabSleep.sleepers([uploading], awake: 3, memory: .low) == [uploading.id])
        #expect(TabSleep.sleepers([uploading], awake: 3, memory: .critical) == [uploading.id])
    }

    @Test func aChosenFileHoldsATabForHalfAnHourAtMost() {
        let now = TabSleep.uptime
        #expect(TabSleep.holdsChosenFile(seenAt: now, now: now))
        #expect(TabSleep.holdsChosenFile(seenAt: now - 29 * minute, now: now))
        #expect(!TabSleep.holdsChosenFile(seenAt: now - 31 * minute, now: now))
        #expect(!TabSleep.holdsChosenFile(seenAt: nil, now: now))
        #expect(TabSleep.chosenFileStay == 30 * minute)
    }

    @Test func onlyAPageThatComesBackOnItsOwnStartsQuietly() {
        #expect(TabSleep.startsQuietly(restored: true, asleep: false, openedByPage: false))
        #expect(TabSleep.startsQuietly(restored: false, asleep: true, openedByPage: false))
        // A page you open, or one a page opened (a ⌘-clicked link's), autoplays as before.
        #expect(!TabSleep.startsQuietly(restored: false, asleep: false, openedByPage: false))
        #expect(!TabSleep.startsQuietly(restored: false, asleep: false, openedByPage: true))
    }

    @Test func aClickEndsAQuietStart() {
        #expect(TabSleep.autoplaysWithoutSound(startsQuietly: true, userInitiated: false))
        #expect(!TabSleep.autoplaysWithoutSound(startsQuietly: true, userInitiated: true))
        #expect(!TabSleep.autoplaysWithoutSound(startsQuietly: false, userInitiated: false))
    }

    @Test func aPageOnItsWayIsLetArriveFirst() {
        // Sleeping a tab mid-redirect after wake crashed WebKit committing the new page (#305).
        var loading = tab(5 * 60 * minute)
        loading.isLoading = true
        let other = tab(5 * 60 * minute)
        #expect(TabSleep.sleepers([loading, other], awake: 40, memory: .critical) == [other.id])
    }

    @Test func aFavoriteStaysAwakeHoweverLongUnseenOrManyAwake() {
        let favorite = TabSleep.Candidate(id: UUID(), unseen: 5 * 60 * minute, mustStay: false, hasTypedText: false, isFavorite: true)
        #expect(TabSleep.sleepers([favorite], awake: 40, memory: .normal).isEmpty)
    }

    @Test func aFavoriteStaysAwakeOnMacOSFirstMemoryWarning() {
        // macOS warns often in everyday use: one warning put every favorite left five minutes ago to sleep at once.
        let favorite = TabSleep.Candidate(id: UUID(), unseen: 30 * minute, mustStay: false, hasTypedText: false, isFavorite: true)
        let other = tab(30 * minute)
        #expect(TabSleep.sleepers([favorite, other], awake: 3, memory: .low) == [other.id])
    }

    @Test func aFavoriteSleepsOnlyWhenMemoryIsCritical() {
        let away = TabSleep.Candidate(id: UUID(), unseen: 30 * minute, mustStay: false, hasTypedText: false, isFavorite: true)
        let recent = TabSleep.Candidate(id: UUID(), unseen: 2 * minute, mustStay: false, hasTypedText: false, isFavorite: true)
        let typed = TabSleep.Candidate(id: UUID(), unseen: 30 * minute, mustStay: false, hasTypedText: true, isFavorite: true)
        #expect(TabSleep.sleepers([away, recent, typed], awake: 3, memory: .critical) == [away.id])
    }

    // MARK: Put tabs to sleep after (#725)

    @Test func eachChoiceSleepsATabUnseenForItsTime() {
        let times: [(TabSleep.After, TimeInterval)] = [(.fifteenMinutes, 15), (.thirtyMinutes, 30), (.hour, 60), (.twoHours, 120), (.fourHours, 240)]
        for (after, minutes) in times {
            let before = tab((minutes - 1) * minute), past = tab((minutes + 1) * minute)
            #expect(TabSleep.sleepers([before, past], awake: 3, memory: .normal, after: after) == [past.id], "\(after)")
            #expect(after.idle == minutes * minute)
        }
    }

    @Test func anHourIsTodaysRule() {
        #expect(TabSleep.After.hour.idle == TabSleep.idle)
        #expect(TabSleep.After.hour.crowdedIdle == TabSleep.crowdedIdle)
        let tabs = (0..<24).map { tab(TimeInterval(16 + $0) * minute) }
        #expect(TabSleep.sleepers(tabs, awake: 24, memory: .normal, after: .hour) == TabSleep.sleepers(tabs, awake: 24, memory: .normal))
    }

    @Test func manyAwakeWaitAQuarterOfTheChoiceButNeverUnderAQuarterHour() {
        #expect(TabSleep.After.fifteenMinutes.crowdedIdle == 15 * minute)
        #expect(TabSleep.After.thirtyMinutes.crowdedIdle == 15 * minute)
        #expect(TabSleep.After.twoHours.crowdedIdle == 30 * minute)
        #expect(TabSleep.After.fourHours.crowdedIdle == 60 * minute)
        #expect(TabSleep.After.never.crowdedIdle == 60 * minute)
        let tabs = (0..<24).map { _ in tab(40 * minute) }
        #expect(TabSleep.sleepers(tabs, awake: 24, memory: .normal, after: .twoHours).count == 4)
        #expect(TabSleep.sleepers(tabs, awake: 24, memory: .normal, after: .fourHours).isEmpty)
    }

    @Test func neverSleepsNoTabForTimeButMemoryAndCrowdsStillDo() {
        let old = tab(48 * 60 * minute)
        #expect(TabSleep.After.never.idle == nil)
        #expect(TabSleep.sleepers([old], awake: 3, memory: .normal, after: .never).isEmpty)
        #expect(TabSleep.sleepers([old], awake: 3, memory: .low, after: .never) == [old.id])
        #expect(TabSleep.sleepers([old], awake: 3, memory: .critical, after: .never) == [old.id])
        let crowd = (0..<22).map { _ in tab(2 * 60 * minute) }
        #expect(TabSleep.sleepers(crowd, awake: 22, memory: .normal, after: .never).count == 2)
    }

    // MARK: A site kept awake (#91)

    private func kept(_ unseen: TimeInterval, favorite: Bool = false, typed: Bool = false) -> TabSleep.Candidate {
        TabSleep.Candidate(id: UUID(), unseen: unseen, mustStay: false, hasTypedText: typed, isFavorite: favorite, keptAwake: true)
    }

    @Test func aSiteKeptAwakeNeverSleepsForBeingIdleOrOneOfMany() {
        let tabs = (0..<30).map { kept(TimeInterval(2 + $0) * 60 * minute) }
        #expect(TabSleep.sleepers(tabs, awake: 40, memory: .normal).isEmpty)
        #expect(TabSleep.sleepers([kept(5 * 60 * minute, favorite: true)], awake: 40, memory: .normal).isEmpty)
    }

    @Test func aSiteKeptAwakeStaysAwakeOnMacOSFirstMemoryWarning() {
        let awake = kept(30 * minute), other = tab(30 * minute)
        #expect(TabSleep.sleepers([awake, other], awake: 3, memory: .low) == [other.id])
    }

    @Test func atCriticalMemoryASiteKeptAwakeWaitsForEverythingElse() {
        let awake = kept(3 * 60 * minute), other = tab(30 * minute)
        let favorite = TabSleep.Candidate(id: UUID(), unseen: 30 * minute, mustStay: false, hasTypedText: false, isFavorite: true)
        // Others first, favorites among them, however much longer the kept one has been unseen.
        #expect(TabSleep.sleepers([awake, other, favorite], awake: 3, memory: .critical) == [other.id, favorite.id])
    }

    @Test func atCriticalMemoryASiteKeptAwakeGoesOneAtATimeLongestUnseenFirst() {
        let older = kept(2 * 60 * minute), newer = kept(60 * minute, favorite: true)
        let recent = kept(2 * minute), typed = kept(3 * 60 * minute, typed: true)
        let onScreen = TabSleep.Candidate(id: UUID(), unseen: 4 * 60 * minute, mustStay: true, hasTypedText: false, keptAwake: true)
        let tabs = [newer, recent, typed, older, onScreen]
        #expect(TabSleep.sleepers(tabs, awake: 5, memory: .critical) == [older.id])
        #expect(TabSleep.sleepers(tabs.filter { $0.id != older.id }, awake: 4, memory: .critical) == [newer.id])
        // Left a moment ago, typed in or on screen: stays, as for any tab.
        #expect(TabSleep.sleepers([recent, typed, onScreen], awake: 3, memory: .critical).isEmpty)
    }

    @Test func aBusyTabKeptAwakeIsOnlyPointedOut() {
        #expect(!EnergyWatch.staysAwake(extensionPage: false, playing: false, inUse: false, notifies: false, favorite: false, keptAwake: false, typed: false))
        #expect(EnergyWatch.staysAwake(extensionPage: false, playing: false, inUse: false, notifies: false, favorite: false, keptAwake: true, typed: false))
        #expect(EnergyWatch.staysAwake(extensionPage: false, playing: false, inUse: false, notifies: false, favorite: true, keptAwake: false, typed: false))
        #expect(EnergyWatch.staysAwake(extensionPage: false, playing: false, inUse: false, notifies: false, favorite: false, keptAwake: false, typed: false, chosenFile: true))
    }

    /// Work done for a page you can see, in a window, a Mini or an app's own, is never blamed on a tab beside it.
    @Test func workYouCanSeeIsNobodysFault() {
        #expect(!EnergyWatch.excuses(seen: false, playing: false, inUse: false))
        #expect(EnergyWatch.excuses(seen: true, playing: false, inUse: false))
        #expect(EnergyWatch.excuses(seen: false, playing: true, inUse: false))
        #expect(EnergyWatch.excuses(seen: false, playing: false, inUse: true))
    }

    // MARK: From when a tab counts as unseen (#1057)

    /// A window of blank tabs with their pages loaded, the first in front.
    private func inWindow(_ count: Int, _ body: (TabManager, [Tab]) throws -> Void) rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let tabs = (0..<count).map { _ in manager.newTab(url: nil, select: false) }
        tabs.forEach { $0.ensureWebView() }
        manager.select(tabs[0])
        try body(manager, tabs)
    }

    /// Whether the window's next look for tabs to sleep picks this one. It stays awake either way.
    private func isPicked(_ tab: Tab, in manager: TabManager) -> Bool {
        manager.sleepIdleTabs()
        defer { TabSleep.queue.remove(tab.id) }
        return TabSleep.queue.pending.contains(tab.id)
    }

    @Test func busyTabsAreCheckedAgainWhenTheirTurnToSleepComes() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let front = manager.newTab(url: nil)
        let visited = manager.newTab(url: nil, select: false)
        let heard = manager.newTab(url: nil, select: false)
        let moved = manager.newTab(url: nil, select: false)
        let favorite = manager.newTab(url: nil, select: false)
        let idle = manager.newTab(url: nil, select: false)
        let tabs = [visited, heard, moved, favorite, idle]
        let pages = tabs.map { $0.ensureWebView() }
        for page in pages { page.loadHTMLString("<title>Ready</title>", baseURL: nil) }
        for _ in 0..<200 where pages.contains(where: { $0.title != "Ready" || $0.isLoading }) {
            try await Task.sleep(for: .milliseconds(20))
        }
        try #require(pages.allSatisfy { $0.title == "Ready" })
        var slept: [UUID] = []
        for (index, tab) in tabs.enumerated() {
            tab.lastActivated = Date().addingTimeInterval(-10 * minute)
            let pid = try #require(EnergyWatch.processID(of: pages[index]))
            try #require(pid > 0)
            EnergyWatch.shared.queueSleep(tab, process: tab === moved ? pid + 1 : pid) { slept.append($0.id) }
        }
        manager.select(visited)
        manager.select(front)
        heard.debugShowSound(playing: true, muted: false)
        heard.debugShowSound(playing: false, muted: false)
        favorite.isFavorite = true
        for _ in 0..<250 where !idle.isSuspended { try await Task.sleep(for: .milliseconds(20)) }
        try #require(idle.isSuspended)
        #expect(visited.webView === pages[0])
        #expect(heard.webView === pages[1])
        #expect(moved.webView === pages[2])
        #expect(favorite.webView === pages[3])
        #expect(slept == [idle.id])
    }

    @Test func aQueuedSleepRespectsAVisitOrPlaybackSinceTheIdleCheck() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let front = manager.newTab(url: nil)
        let visited = manager.newTab(url: nil, select: false)
        let heard = manager.newTab(url: nil, select: false)
        let idle = manager.newTab(url: nil, select: false)
        let visitedPage = visited.ensureWebView(), heardPage = heard.ensureWebView()
        idle.ensureWebView()
        for (index, tab) in [visited, heard, idle].enumerated() {
            tab.lastActivated = Date().addingTimeInterval(-Double(123 - index) * minute)
        }
        manager.sleepIdleTabs()
        try #require([visited, heard, idle].allSatisfy { TabSleep.queue.pending.contains($0.id) })

        // Both are back in the background and silent by the time the queue starts.
        manager.select(visited)
        manager.select(front)
        heard.debugShowSound(playing: true, muted: false)
        heard.debugShowSound(playing: false, muted: false)
        for _ in 0..<200 where !idle.isSuspended { try await Task.sleep(for: .milliseconds(20)) }
        try #require(idle.isSuspended)
        #expect(visited.webView === visitedPage)
        #expect(heard.webView === heardPage)
    }

    @Test func aQueuedSleepRespectsNewSiteAndFavoriteChoices() async throws {
        let name = "QueuedSleep-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        let saved = (KeepAwake.defaults, SitePermissions.defaults)
        KeepAwake.defaults = defaults
        SitePermissions.defaults = defaults
        defer {
            (KeepAwake.defaults, SitePermissions.defaults) = saved
            defaults.removeScratchSuite(name)
        }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let front = manager.newTab(url: nil)
        let kept = manager.newTab(url: nil, select: false)
        let favorite = manager.newTab(url: nil, select: false)
        let notifying = manager.newTab(url: nil, select: false)
        let idle = manager.newTab(url: nil, select: false)
        let tabs = [kept, favorite, notifying, idle]
        let pages = tabs.map { $0.ensureWebView() }
        front.debugShow(URL(string: "https://video.example.com/one")!)
        kept.debugShow(URL(string: "https://video.example.com/two")!)
        notifying.debugShow(URL(string: "https://chat.example.org/")!)
        for (index, tab) in tabs.enumerated() {
            tab.lastActivated = Date().addingTimeInterval(-Double(124 - index) * minute)
        }
        manager.sleepIdleTabs()
        try #require(tabs.allSatisfy { TabSleep.queue.pending.contains($0.id) })

        // A choice made in another tab applies before the next idle check.
        KeepAwake.set(true, for: front.url)
        favorite.isFavorite = true
        SitePermissions.setNotifications(true, origin: "https://chat.example.org", profile: notifying.profile.id)
        try #require(notifying.notifiesUser)
        for _ in 0..<200 where !idle.isSuspended { try await Task.sleep(for: .milliseconds(20)) }
        try #require(idle.isSuspended)
        #expect(kept.webView === pages[0])
        #expect(favorite.webView === pages[1])
        #expect(notifying.webView === pages[2])
    }

    enum Leaving: CaseIterable { case toATab, toASpace, dragToASpace, separating }

    /// Leaves the split `tab` is in; `other` is a tab outside it.
    private func leave(_ tab: Tab, for other: Tab, by leaving: Leaving, in manager: TabManager) {
        switch leaving {
        case .toATab: manager.select(other)
        case .toASpace: manager.switchToSpace(Library.shared.addSpace(name: "Sleep test").id)
        case .dragToASpace:
            manager.showSpaceKeepingPage(Library.shared.addSpace(name: "Sleep test").id)
            manager.settleInShownSpace()
        case .separating: manager.unsplit(tab)
        }
    }

    /// Two pages side by side for two hours, only one of them clicked: both were in sight until you left.
    @Test(arguments: Leaving.allCases)
    func everyPageOfASplitYouLeaveWasJustSeen(_ leaving: Leaving) {
        inWindow(4) { manager, tabs in
            let read = tabs[1], written = tabs[2], away = tabs[3]
            manager.makeSplit(read, with: written)
            for tab in [read, written, away] { tab.lastActivated = Date().addingTimeInterval(-120 * minute) }
            #expect(isPicked(away, in: manager) && !isPicked(read, in: manager))
            leave(written, for: tabs[0], by: leaving, in: manager)
            #expect(!manager.shows(read) && manager.shows(written) == (leaving == .separating))
            #expect(!isPicked(read, in: manager) && !isPicked(written, in: manager))
            // The Archive and Clear go by this one.
            #expect(Date().timeIntervalSince(read.lastActivated) < minute)
        }
    }

    @Test(arguments: [Leaving.toATab, .toASpace, .dragToASpace])
    func thePageYouWereOnInASplitStaysTheLastUsed(_ leaving: Leaving) {
        inWindow(3) { manager, tabs in
            manager.makeSplit(tabs[1], with: tabs[2])
            for tab in tabs { tab.lastActivated = Date().addingTimeInterval(-120 * minute) }
            leave(tabs[2], for: tabs[0], by: leaving, in: manager)
            #expect(tabs[1].lastActivated < tabs[2].lastActivated)
            #expect(leaving != .toATab || tabs[2].lastActivated <= tabs[0].lastActivated)
        }
    }

    @Test func theMacsOwnSleepIsntTimeAway() {
        inWindow(2) { manager, tabs in
            // Left ten hours ago, the lid closed for all but the last two minutes.
            tabs[1].lastActivated = Date().addingTimeInterval(-600 * minute)
            tabs[1].lastSeen = TabSleep.uptime - 2 * minute
            #expect(!isPicked(tabs[1], in: manager))
            // An hour out of sight with the Mac awake.
            tabs[1].lastSeen = TabSleep.uptime - 61 * minute
            #expect(isPicked(tabs[1], in: manager))
            tabs[1].markActivated()
            #expect(!isPicked(tabs[1], in: manager))
        }
    }

    @Test func automaticSleepSkipsAnExtensionProtectedTab() {
        inWindow(2) { manager, tabs in
            let tab = tabs[1]
            tab.lastSeen = TabSleep.uptime - 61 * minute
            tab.autoDiscardable = false
            #expect(!isPicked(tab, in: manager))
            tab.autoDiscardable = true
            #expect(isPicked(tab, in: manager))
        }
    }

    @Test func aTabHeardUntilNowWasntLeftAlone() {
        inWindow(2) { manager, tabs in
            tabs[1].lastActivated = Date().addingTimeInterval(-120 * minute)
            tabs[1].debugShowSound(playing: true, muted: false)
            #expect(!isPicked(tabs[1], in: manager))
            tabs[1].debugShowSound(playing: false, muted: false)
            #expect(!isPicked(tabs[1], in: manager))
            // An hour of silence.
            tabs[1].lastSeen -= 61 * minute
            #expect(isPicked(tabs[1], in: manager))
        }
    }

    @Test func webKitReasonsAreToldApart() {
        #expect(PageStop(webKitReason: 0, lowOnMemoryAgo: nil) == .pageMemory)
        #expect(PageStop(webKitReason: 1, lowOnMemoryAgo: nil) == .processor)
        #expect(PageStop(webKitReason: 3, lowOnMemoryAgo: nil) == .crash)
        // The public callback, with no reason.
        #expect(PageStop(webKitReason: nil, lowOnMemoryAgo: nil) == .crash)
        // A reason a later WebKit adds is a crash, as WebKit's own mapping does.
        #expect(PageStop(webKitReason: 9, lowOnMemoryAgo: nil) == .crash)
    }

    @Test func aCrashWhileTheMacIsShortOfMemoryIsPutDownToIt() {
        #expect(PageStop(webKitReason: 3, lowOnMemoryAgo: 30) == .macMemory)
        #expect(PageStop(webKitReason: nil, lowOnMemoryAgo: 30) == .macMemory)
        #expect(PageStop(webKitReason: 3, lowOnMemoryAgo: 10 * minute) == .crash)
        // WebKit's own memory limit stays its own, whatever the Mac says.
        #expect(PageStop(webKitReason: 0, lowOnMemoryAgo: 30) == .pageMemory)
    }

    @Test func onlyMemoryReloadsAreSaid() {
        #expect(PageStop.pageMemory.reloadedText != nil)
        #expect(PageStop.macMemory.reloadedText != nil)
        #expect(PageStop.crash.reloadedText == nil)
        #expect(PageStop.processor.reloadedText == nil)
        #expect(PageStop.macMemory.detail == "Mac low on memory")
    }

    @Test func pageStateReadsWhatThePageSays() throws {
        let url = try #require(URL(string: "https://linux.do/t/topic/123"))
        let result: [String: Any] = ["x": 0.0, "y": 4200.0, "fields": [["#reply", "half written"]], "typed": false, "manual": false]
        let state = try #require(PageState(result, url: url))
        #expect(state.scroll.y == 4200)
        #expect(state.fields == [PageState.Field(selector: "#reply", value: "half written")])
        // A field you typed in counts as typed text, so the tab stays awake.
        #expect(state.hasTypedText)
        #expect(!state.hasChosenFile)
        #expect(PageState(nil, url: url) == nil)
        #expect(PageState(result, url: nil) == nil)
    }

    @Test func pageStateReadsAPickedFile() throws {
        let url = try #require(URL(string: "https://example.com/upload"))
        let result: [String: Any] = ["x": 0.0, "y": 0.0, "fields": [], "typed": false, "file": true, "manual": false]
        let state = try #require(PageState(result, url: url))
        #expect(state.hasChosenFile)
        #expect(!state.hasTypedText)
    }

    @Test func aPageThatPlacesItselfIsGivenTheChanceFirst() throws {
        // A Discourse topic list says it scrolls itself but comes back at the top after a reload: its place is still
        // passed, so it's put back once the page has had its moment and stayed at the top.
        let url = try #require(URL(string: "https://meta.discourse.org/latest"))
        let state = PageState(url: url, scroll: CGPoint(x: 0, y: 9000), placesItself: true)
        #expect(state.restoreArguments["y"] as? Double == 9000)
        #expect(state.restoreArguments["waits"] as? Bool == true)
        #expect(!state.hasTypedText)
        #expect(PageState(url: url, scroll: CGPoint(x: 0, y: 9000)).restoreArguments["waits"] as? Bool == false)
    }

    @Test func pageStateBelongsToTheSamePageOnly() throws {
        let state = PageState(url: try #require(URL(string: "https://example.com/a?b=1#top")), scroll: .zero)
        #expect(state.belongs(to: URL(string: "https://example.com/a?b=1")))
        #expect(state.belongs(to: URL(string: "https://example.com/a?b=1#end")))
        #expect(!state.belongs(to: URL(string: "https://example.com/a?b=2")))
        #expect(!state.belongs(to: nil))
    }
}

/// The sites kept awake in their site controls: kept, covering subdomains, forgotten, and never chosen in a private
/// window (#91).
@MainActor
@Suite(.serialized)
struct KeepAwakeTests {
    private func withDefaults(_ body: () throws -> Void) rethrows {
        let name = "KeepAwakeTests-\(UUID().uuidString)"
        let saved = KeepAwake.defaults
        KeepAwake.defaults = UserDefaults(suiteName: name)!
        defer {
            KeepAwake.defaults.removeScratchSuite(name)
            KeepAwake.defaults = saved
        }
        try body()
    }

    @Test func aSiteKeptAwakeIsKeptAndCoversItsSubdomains() {
        withDefaults {
            KeepAwake.set(true, for: URL(string: "https://www.example.com/inbox"))
            #expect(KeepAwake.sites == ["example.com"])
            #expect(KeepAwake.defaults.stringArray(forKey: "KeepAwakeSites") == ["example.com"])
            #expect(KeepAwake.isOn(for: URL(string: "https://example.com/")))
            #expect(KeepAwake.isOn(for: URL(string: "https://mail.example.com/")))
            #expect(!KeepAwake.isOn(for: URL(string: "https://example.org/")))
            #expect(!KeepAwake.isOn(for: URL(string: "https://notexample.com/")))
            #expect(!KeepAwake.isOn(for: nil))
        }
    }

    @Test func turningItOffOnASubdomainTakesAwayWhatCoveredIt() {
        withDefaults {
            KeepAwake.set(true, for: URL(string: "https://example.com/"))
            KeepAwake.set(true, for: URL(string: "https://other.org/"))
            KeepAwake.set(false, for: URL(string: "https://mail.example.com/"))
            #expect(KeepAwake.sites == ["other.org"])
            #expect(!KeepAwake.isOn(for: URL(string: "https://example.com/")))
        }
    }

    @Test func turningItOnTwiceKeepsOneEntry() {
        withDefaults {
            KeepAwake.set(true, for: URL(string: "https://example.com/a"))
            KeepAwake.set(true, for: URL(string: "https://www.example.com/b"))
            #expect(KeepAwake.sites == ["example.com"])
        }
    }

    @Test func aPrivateWindowIsNotOfferedTheChoice() {
        let page = URL(string: "https://example.com/")
        #expect(KeepAwake.isOffered(for: page, isPrivate: false))
        #expect(!KeepAwake.isOffered(for: page, isPrivate: true))
        #expect(KeepAwake.isOffered(for: URL(string: "http://localhost:3000/"), isPrivate: false))
        #expect(!KeepAwake.isOffered(for: URL(string: "webkit-extension://abc/popup.html"), isPrivate: false))
        #expect(!KeepAwake.isOffered(for: nil, isPrivate: false))
    }
}

/// A released web view outlives the callback and is freed on the next main loop turn (#305).
@MainActor
struct PageRetirementTests {
    @Test func aRetiredWebViewGoesOnlyAtTheNextTurn() async {
        weak var gone: WKWebView?
        do {
            let webView = WKWebView(frame: .zero)
            gone = webView
            PageRetirement.retire(webView)
        }
        // Still alive inside the callback.
        #expect(gone != nil)
        for _ in 0..<50 where gone != nil {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(gone == nil)
    }

    @Test func severalRetiredTogetherAllGo() async {
        weak var first: WKWebView?
        weak var second: WKWebView?
        do {
            let a = WKWebView(frame: .zero), b = WKWebView(frame: .zero)
            first = a
            second = b
            PageRetirement.retire(a)
            PageRetirement.retire(b)
        }
        #expect(first != nil && second != nil)
        for _ in 0..<50 where first != nil || second != nil {
            try? await Task.sleep(for: .milliseconds(20))
        }
        #expect(first == nil && second == nil)
    }

    /// Records where WebKit's Screen Time teardown runs; `throws`: raises there once, as macOS's Screen Time can.
    private final class ScreenTimePage: WKWebView {
        var stoppedAt: [String]?
        var throwsOnce = false

        @objc(_uninstallScreenTimeWebpageController) func stopScreenTime() {
            if stoppedAt == nil { stoppedAt = Thread.callStackSymbols }
            if throwsOnce {
                throwsOnce = false
                NSException(name: .internalInconsistencyException, reason: "Cannot remove an observer", userInfo: nil).raise()
            }
            let selector = #selector(stopScreenTime)
            typealias Call = @convention(c) (AnyObject, Selector) -> Void
            unsafeBitCast(class_getMethodImplementation(WKWebView.self, selector), to: Call.self)(self, selector)
        }

        var screenTimeObserver: AnyObject? {
            guard let ivar = class_getInstanceVariable(WKWebView.self, "_screenTimeConfigurationObserver") else { return nil }
            let base = Unmanaged.passUnretained(self).toOpaque()
            return base.load(fromByteOffset: ivar_getOffset(ivar), as: AnyObject?.self)
        }
    }

    private func shownPage() async throws -> (ScreenTimePage, NSWindow) {
        let webView = ScreenTimePage(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let window = NSWindow(contentRect: webView.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = webView
        webView.loadHTMLString("<p>page", baseURL: URL(string: "https://example.com/"))
        for _ in 0..<150 where webView.screenTimeObserver == nil {
            try? await Task.sleep(for: .milliseconds(20))
        }
        return (webView, window)
    }

    @Test func aRetiredPageStopsScreenTimeOutsideASwiftJobBeforeItGoes() async throws {
        let (webView, window) = try await shownPage()
        defer { window.close() }
        #expect(webView.screenTimeObserver != nil, "WebKit didn't start Screen Time for a page in a window")
        window.contentView = nil
        PageRetirement.retire(webView)
        for _ in 0..<50 where webView.stoppedAt == nil {
            try? await Task.sleep(for: .milliseconds(20))
        }
        // Still held here, so this was PageRetirement, not WebKit's dealloc.
        let stack = try #require(webView.stoppedAt)
        #expect(webView.screenTimeObserver == nil)
        #expect(!stack.contains { $0.contains("swift_job_run") })
    }

    @Test func aThrowWhileStoppingScreenTimeIsCaughtAndNoted() async throws {
        let started = Date()
        defer { Diagnostics.forget(since: started) }
        weak var next: WKWebView?
        let window: NSWindow
        do {
            let (page, shown) = try await shownPage()
            window = shown
            page.throwsOnce = true
            window.contentView = nil
            let other = WKWebView(frame: .zero)
            next = other
            PageRetirement.retire(page)
            PageRetirement.retire(other)
        }
        defer { window.close() }
        for _ in 0..<50 where next != nil {
            try? await Task.sleep(for: .milliseconds(20))
        }
        // The thrower itself stays held: its throw here unwinds this file's Swift override.
        #expect(next == nil, "a throw kept the web views retired after it")
        let note = Diagnostics.events.last { $0.kind == "Screen Time failed as a page closed" && $0.date >= started }
        #expect(note?.detail?.hasPrefix("NSInternalInconsistencyException: Cannot remove an observer") == true)
    }
}

/// Put tabs to sleep after, in Settings › Tabs: kept, an hour until chosen, and found by its words (#725).
@MainActor
@Suite(.serialized)
struct TabSleepSettingTests {
    private func withDefaults(_ body: () throws -> Void) rethrows {
        let name = "TabSleepSettingTests-\(UUID().uuidString)"
        let saved = TabSleep.defaults
        TabSleep.defaults = UserDefaults(suiteName: name)!
        defer {
            TabSleep.defaults.removeScratchSuite(name)
            TabSleep.defaults = saved
        }
        try body()
    }

    @Test func anHourUntilChosen() {
        withDefaults { #expect(TabSleep.after == .hour) }
    }

    @Test func theChoiceIsKeptAndReadBack() {
        withDefaults {
            for after in TabSleep.After.allCases {
                TabSleep.after = after
                #expect(TabSleep.after == after)
                #expect(TabSleep.defaults.string(forKey: "TabSleepAfter") == after.rawValue)
            }
        }
    }

    @Test func theRowIsInTabsAndFoundByItsWords() {
        withDefaults {
            TabSleep.after = .twoHours
            let settings = SettingsView(pane: .tabs)
            // Settings reads every choice as it goes into a window.
            let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 820, height: 700), styleMask: [.borderless], backing: .buffered, defer: true)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.contentView = settings
            #expect(settings.debugSleepAfter.options.count == TabSleep.After.allCases.count)
            #expect(settings.debugSleepAfter.selectedIndex == TabSleep.After.allCases.firstIndex(of: .twoHours))
            settings.debugSleepAfter.onSelect?(TabSleep.After.allCases.firstIndex(of: .never)!)
            #expect(TabSleep.after == .never)
            for words in ["sleep", "suspend", "memory", "unload", "discard"] {
                settings.debugFind(words)
                #expect(settings.debugFound.contains("Put tabs to sleep after"), "“\(words)” should find Put tabs to sleep after")
            }
        }
    }
}
