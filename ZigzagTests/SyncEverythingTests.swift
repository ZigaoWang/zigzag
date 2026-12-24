import AppKit
import Testing
@testable import Zigzag

/// Choosing what syncs, open tabs and the extension list (#595), between two simulated Macs on the stand-in for
/// iCloud. specs/sync.md.
@MainActor struct SyncEverythingTests {
    // MARK: Macs with open tabs

    private func tab(_ path: String, at date: Date, id: UUID = UUID()) -> SyncTab {
        SyncTab(id: id, url: URL(string: "https://example.com/\(path)")!, title: path, modified: date)
    }

    private func library(tabs: [String] = [], clock: Date = Date(timeIntervalSince1970: 1_800_000_000), choices: SyncChoices? = nil) -> SyncLibrary {
        var library = Sample.library([Sample.space("Personal", [Sample.page("pinned")])])
        var all = SyncChoices()
        all.openTabs = true
        all.extensions = true
        library.choices = choices ?? all
        let space = library.contents.spaces[0].id
        library.openTabs = SyncTabsHere(spaces: [space: tabs.map { tab($0, at: clock) }], ordered: [space: clock])
        library.extensions = SyncExtensionsHere()
        return library
    }

    /// The same with a second space, Work, that has a tab of its own.
    private func libraryWithWork(tabs: [String]) -> SyncLibrary {
        var mine = library(tabs: tabs)
        let work = Sample.space("Work"), date = Date(timeIntervalSince1970: 1_800_000_000)
        mine.contents.spaces.append(work)
        mine.openTabs?.spaces[work.id] = [tab("w", at: date)]
        mine.openTabs?.ordered[work.id] = date
        return mine
    }

    /// A on its own first, then B joins with its own library, as two Macs turning sync on one after the other.
    private func twoMacs(_ a: SyncLibrary, _ b: SyncLibrary? = nil) -> (FakeCloud, FakeMac, FakeMac) {
        let cloud = FakeCloud()
        let first = FakeMac(cloud, a)
        first.sync()
        let second = FakeMac(cloud, b ?? library(), clock: first.clock)
        second.sync()
        first.sync()
        second.sync()
        return (cloud, first, second)
    }

    /// Whether the Macs come to rest: a few syncs on, neither has anything left to send.
    private func settle(_ macs: [FakeMac]) -> Bool {
        for _ in 0..<4 { macs.forEach { $0.sync() } }
        let sent = macs.map(\.sent)
        macs.forEach { $0.sync() }
        return macs.map(\.sent) == sent
    }

    @Test func newKindsStartOffAndTheOthersOn() {
        let choices = SyncChoices()
        #expect(choices.spaces && choices.favorites && choices.settings)
        #expect(!choices.openTabs && !choices.extensions)
        let defaults = UserDefaults(suiteName: "SyncEverythingTests.\(UUID().uuidString)")!
        #expect(SyncChoices.read(from: defaults) == SyncChoices())
        SyncChoices.write(.openTabs, true, to: defaults)
        #expect(SyncChoices.read(from: defaults).openTabs)
        // Never one of the preferences sync carries.
        for kind in SyncChoices.Kind.allCases { #expect(!SyncPreferences.owner(kind.key).carried) }
    }

    @Test func openTabsAndExtensionsOffSendNothingOfThem() {
        var mine = library(tabs: ["a", "b"])
        mine.choices = SyncChoices()
        let cloud = FakeCloud()
        let a = FakeMac(cloud, mine)
        a.sync()
        #expect(!cloud.records.keys.contains { $0.hasPrefix("tabs.") || $0 == SyncName.extensions })
        #expect(cloud.records.keys.contains { $0.hasPrefix("page.") })
    }

    /// iCloud without the OpenTabs type yet (#646): pins and spaces still go up and the other Mac joins; the first
    /// Mac's claim is marked complete with its open tabs still waiting.
    @Test func aKindICloudDoesntHaveYetLeavesTheRestSyncing() throws {
        let cloud = FakeCloud()
        cloud.missingTypes = [SyncOpenTabs.type]
        let a = FakeMac(cloud, library(tabs: ["a", "b"]))
        a.session.onTypeMissing = { a.session.heldTypes.insert($0) }
        a.sync()
        #expect(a.session.heldTypes == [SyncOpenTabs.type] && !a.session.heldNames.isEmpty)
        #expect(!cloud.records.values.contains { $0.type == SyncOpenTabs.type })
        let claim = try #require(cloud.records[SyncName.claim])
        #expect(try SyncBody.decoder().decode(SyncSession.SyncClaim.self, from: claim.payload).complete)
        let b = FakeMac(cloud, library(), clock: a.clock)
        b.sync()
        #expect(b.library.titles(in: "Personal") == ["pinned"])
        // The type deployed: what waited goes up with the next sync.
        cloud.missingTypes = []
        a.session.heldTypes = []
        a.session.requeue()
        a.sync(); b.sync()
        #expect(b.tabs("Personal").map(\.title) == ["a", "b"])
    }

    @Test func openTabsArriveOnTheOtherMacInTheirOrder() {
        let (_, a, b) = twoMacs(library(tabs: ["a", "b", "c"]))
        let tabs = b.tabs("Personal")
        #expect(tabs.map(\.title) == ["a", "b", "c"])
        #expect(tabs.map(\.id) == a.tabs("Personal").map(\.id))
        // Pinned pages aren't open tabs: they sync on their own, once.
        #expect(b.library.titles(in: "Personal") == ["pinned"])
    }

    @Test func twoMacsWithDifferentTabsBothKeepTheirs() {
        let (_, a, b) = twoMacs(library(tabs: ["a", "b"]), library(tabs: ["c"]))
        for mac in [a, b] { #expect(Set(mac.tabs("Personal").map(\.title)) == ["a", "b", "c"]) }
    }

    @Test func aTabClosedOnOneMacClosesOnTheOther() {
        let (_, a, b) = twoMacs(library(tabs: ["a", "b", "c"]))
        a.closeTab("b")
        a.sync(); b.sync()
        #expect(b.tabs("Personal").map(\.title) == ["a", "c"])
        #expect(a.tabs("Personal").map(\.title) == ["a", "c"])
    }

    @Test func aTabMissingWithoutACloseComesBackFromICloud() {
        let (_, a, b) = twoMacs(library(tabs: ["a", "b"]))
        // A's session didn't come back: no tab was closed.
        a.edit { $0.openTabs?.spaces[$0.contents.spaces[0].id] = [] }
        a.sync(); b.sync()
        // As at a launch, once the windows are up: what iCloud has is laid out.
        a.session.layOutAgain()
        a.sync()
        #expect(b.tabs("Personal").map(\.title) == ["a", "b"])
        #expect(a.tabs("Personal").map(\.title) == ["a", "b"])
    }

    @Test func aTabOnScreenIsntClosedFromAnotherMac() {
        let (_, a, b) = twoMacs(library(tabs: ["a", "b"]))
        let shown = b.tabs("Personal")[1].id
        b.edit { $0.openTabs?.protected = [shown] }
        a.closeTab("b")
        a.sync(); b.sync(); a.sync()
        #expect(b.tabs("Personal").map(\.title) == ["a", "b"])
        // Not sent back: it stays closed on A.
        #expect(a.tabs("Personal").map(\.title) == ["a"])
    }

    @Test func theLaterChangeToATabWinsAndOneUsedAfterItsCloseComesBack() {
        let (_, a, b) = twoMacs(library(tabs: ["a"]))
        a.changeTab("a") { $0.url = URL(string: "https://example.com/from-a")!; $0.title = "from A" }
        b.clock = a.clock + 10
        b.changeTab("a") { $0.url = URL(string: "https://example.com/from-b")!; $0.title = "from B" }
        a.sync(); b.sync(); a.sync()
        for mac in [a, b] { #expect(mac.tabs("Personal").map(\.title) == ["from B"]) }
        // Closed on A, then used on B later: it's open again on both.
        a.closeTab("from B")
        b.clock = a.clock + 10
        b.changeTab("from B") { $0.title = "used" }
        a.sync(); b.sync(); a.sync()
        for mac in [a, b] { #expect(mac.tabs("Personal").map(\.title) == ["used"]) }
    }

    @Test(arguments: [true, false])
    func aTabThatCameBackAfterACloseClosesAgainFromEitherMac(onTheFirst: Bool) {
        let (_, a, b) = twoMacs(library(tabs: ["a", "b"]))
        // Closed on A, used on B later: open again on both.
        a.closeTab("a")
        b.clock = a.clock + 10
        b.changeTab("a") { $0.title = "used" }
        a.sync(); b.sync(); a.sync()
        for mac in [a, b] { #expect(mac.tabs("Personal").map(\.title) == ["used", "b"]) }
        let closing = onTheFirst ? a : b
        closing.clock = max(a.clock, b.clock) + 10
        closing.closeTab("used")
        #expect(settle([a, b]))
        for mac in [a, b] { #expect(mac.tabs("Personal").map(\.title) == ["b"]) }
    }

    @Test func aTabStillPinnedHereAndUsedLaterElsewhereIsntClosedThereAgain() throws {
        let (_, a, b) = twoMacs(library(tabs: ["a", "b"]))
        a.closeTab("a")
        b.clock = a.clock + 10
        b.changeTab("a") { $0.title = "used" }
        a.sync(); b.sync(); a.sync()
        // Pinned on A, it isn't laid out among its tabs.
        let space = try #require(a.personal)
        a.edit { $0.openTabs?.spaces[space]?.removeAll { $0.title == "used" } }
        let sent = a.sent
        a.sync(); b.sync()
        #expect(a.sent == sent)
        #expect(b.tabs("Personal").map(\.title) == ["used", "b"])
    }

    @Test func aTabOnScreenMovedToAnotherSpaceElsewhereIsntSentBack() {
        let (_, a, b) = twoMacs(libraryWithWork(tabs: ["a", "x", "b"]))
        let shown = b.tabs("Personal")[1].id
        b.edit { $0.openTabs?.protected = [shown] }
        a.clock = b.clock + 10
        a.moveTabs(["x"], to: "Work")
        #expect(settle([a, b]))
        #expect(a.tabs("Personal").map(\.title) == ["a", "b"])
        #expect(a.tabs("Work").map(\.title) == ["w", "x"])
        #expect(b.tabs("Personal").map(\.title).sorted() == ["a", "b", "x"])
        #expect(b.tabs("Work").map(\.title) == ["w"])
        // Once B leaves it, it moves there too.
        b.edit { $0.openTabs?.protected = [] }
        b.session.layOutAgain()
        #expect(b.tabs("Personal").map(\.title) == ["a", "b"])
        #expect(b.tabs("Work").map(\.title) == ["w", "x"])
    }

    @Test func aTabOnScreenMovedToAnotherSpaceElsewhereKeepsItsPlace() {
        let (_, a, b) = twoMacs(libraryWithWork(tabs: ["x", "a"]))
        let shown = b.tabs("Personal")[0].id
        b.edit { $0.openTabs?.protected = [shown] }
        a.clock = b.clock + 10
        a.moveTabs(["x"], to: "Work")
        a.sync(); b.sync()
        #expect(b.tabs("Personal").map(\.title) == ["x", "a"])
    }

    @Test func aTabOnScreenMovedThenClosedElsewhereIsntSentBack() {
        let (_, a, b) = twoMacs(libraryWithWork(tabs: ["a", "x"]))
        let shown = b.tabs("Personal")[1].id
        b.edit { $0.openTabs?.protected = [shown] }
        a.clock = b.clock + 10
        a.moveTabs(["x"], to: "Work")
        a.sync()
        a.closeTab("x", in: "Work")
        a.sync()
        let sent = b.sent
        b.sync()
        #expect(b.sent == sent)
        #expect(b.tabs("Personal").map(\.title).sorted() == ["a", "x"])
    }

    @Test func aTabOnScreenThatLeftAndCameBackElsewhereStaysOpenThere() throws {
        let (_, a, b) = twoMacs(library(tabs: ["a", "b"]))
        var back = b.tabs("Personal")[0]
        let shown = back.id, space = try #require(a.personal)
        b.edit { $0.openTabs?.protected = [shown] }
        // Pinned on A, then back among its tabs.
        a.closeTab("a")
        a.sync(); b.sync()
        a.clock += 10
        back.modified = a.clock
        a.edit { $0.openTabs?.spaces[space]?.insert(back, at: 0) }
        #expect(settle([a, b]))
        for mac in [a, b] { #expect(mac.tabs("Personal").map(\.title) == ["a", "b"]) }
    }

    /// A tab with one under it, on screen on B, both moved to Work on A: B has the one under it there, on its own.
    private func movedWithOneUnderIt() -> (cloud: FakeCloud, a: FakeMac, b: FakeMac, top: UUID) {
        let (cloud, a, b) = twoMacs(libraryWithWork(tabs: ["x", "under"]))
        let top = a.tabs("Personal")[0].id
        a.changeTab("under") { $0.parent = top }
        a.sync(); b.sync()
        b.edit { $0.openTabs?.protected = [top] }
        a.clock = b.clock + 10
        a.moveTabs(["x", "under"], to: "Work")
        #expect(settle([a, b]))
        #expect(b.tabs("Personal").map(\.title) == ["x"])
        #expect(b.tabs("Work").map(\.title) == ["w", "under"])
        #expect(b.tabs("Work").last?.parent == nil)
        return (cloud, a, b, top)
    }

    @Test func tabsMovedWithOneOnScreenElsewhereStayNestedUnderIt() {
        let (cloud, a, b, top) = movedWithOneUnderIt()
        // As iCloud has them: a third Mac gets both, nested.
        let c = FakeMac(cloud, library(), clock: a.clock)
        c.sync()
        #expect(c.tabs("Work").map(\.title) == ["w", "x", "under"])
        #expect(c.tabs("Work").last?.parent == top)
        // Once B leaves it, there too, and one that changes there stays under it everywhere.
        b.edit { $0.openTabs?.protected = [] }
        b.session.layOutAgain()
        #expect(b.tabs("Work").map(\.title) == ["w", "x", "under"])
        #expect(b.tabs("Work").last?.parent == top)
        b.clock = a.clock + 10
        b.changeTab("under", in: "Work") { $0.title = "next" }
        #expect(settle([a, b]))
        for mac in [a, b] {
            #expect(mac.tabs("Work").map(\.title) == ["w", "x", "next"])
            #expect(mac.tabs("Work").last?.parent == top)
        }
        // Taken out from under it on B, it's out on A.
        b.changeTab("next", in: "Work") { $0.parent = nil }
        #expect(settle([a, b]))
        for mac in [a, b] { #expect(mac.tabs("Work").last?.parent == nil) }
    }

    @Test func aNestedTabChangedBeforeItsParentFollowsStaysNested() {
        let (_, a, b, top) = movedWithOneUnderIt()
        // A date finer than a record holds, as real ones are: it reads back a little earlier.
        b.clock = a.clock + 10 + 1.0 / 8_388_608
        b.changeTab("under", in: "Work") { $0.title = "next" }
        #expect(settle([a, b]))
        #expect(a.tabs("Work").map(\.title) == ["w", "x", "next"])
        #expect(a.tabs("Work").last?.parent == top)
        b.edit { $0.openTabs?.protected = [] }
        b.session.layOutAgain()
        #expect(b.tabs("Work").map(\.title) == ["w", "x", "next"])
        #expect(b.tabs("Work").last?.parent == top)
    }

    @Test func aNestedTabOnScreenAsItsParentFollowsIsNestedOnceYouLeaveIt() {
        let (_, a, b, top) = movedWithOneUnderIt()
        let under = b.tabs("Work")[1].id
        b.edit { $0.openTabs?.protected = [under] }
        b.session.layOutAgain()
        #expect(b.tabs("Work").map(\.title) == ["w", "x", "under"])
        #expect(b.tabs("Work").last?.parent == nil)
        #expect(settle([a, b]))
        #expect(a.tabs("Work").last?.parent == top)
        b.edit { $0.openTabs?.protected = [] }
        b.session.layOutAgain()
        #expect(b.tabs("Work").last?.parent == top)
    }

    @Test func aMoveOnOneMacReordersTheOther() {
        let (_, a, b) = twoMacs(library(tabs: ["a", "b", "c"]))
        a.edit { library in
            let space = library.contents.spaces[0].id
            var list = library.openTabs?.spaces[space] ?? []
            list.insert(list.removeLast(), at: 0)
            library.openTabs?.spaces[space] = list
            library.openTabs?.ordered[space] = a.clock
        }
        a.sync(); b.sync()
        #expect(b.tabs("Personal").map(\.title) == ["c", "a", "b"])
    }

    @Test func nestingGroupsAndSplitsTravel() {
        let (_, a, b) = twoMacs(library(tabs: ["a", "b", "c"]))
        let group = TabGroup(name: "Trip")
        a.edit { library in
            let space = library.contents.spaces[0].id
            guard var list = library.openTabs?.spaces[space] else { return }
            list[1].parent = list[0].id
            list[1].modified = a.clock
            list[2].group = group.id
            list[2].modified = a.clock
            library.openTabs?.spaces[space] = list
            library.openTabs?.groups = [group.id: group]
            library.openTabs?.splits = [TabManager.SplitPair(left: list[0].id, right: list[2].id)]
            library.openTabs?.ordered[space] = a.clock
        }
        a.sync(); b.sync()
        let tabs = b.tabs("Personal")
        #expect(tabs[1].parent == tabs[0].id)
        #expect(tabs[2].group == group.id)
        #expect(b.library.openTabs?.groups[group.id]?.name == "Trip")
        #expect(b.library.openTabs?.splits.map(SyncOpenTabs.splitKey) == [SyncOpenTabs.splitKey(TabManager.SplitPair(left: tabs[0].id, right: tabs[2].id))])
    }

    @Test func aSpaceRemovedTakesItsTabsWithIt() {
        var mine = library(tabs: ["a"])
        mine.contents.spaces.append(Sample.space("Work"))
        let work = mine.contents.spaces[1].id
        mine.openTabs?.spaces[work] = [tab("w", at: Date(timeIntervalSince1970: 1_800_000_000))]
        let (cloud, a, _) = twoMacs(mine)
        #expect(cloud.records[SyncName.tabs(work)] != nil)
        a.edit { library in
            library.contents.spaces.removeAll { $0.id == work }
            library.openTabs?.spaces[work] = nil
        }
        a.sync()
        #expect(cloud.records[SyncName.tabs(work)] == nil)
    }

    @Test func aNewSpaceComesWithItsTabsInOneSync() {
        let (_, a, b) = twoMacs(library(tabs: ["a"]))
        a.edit { library in
            library.contents.spaces.append(Sample.space("Work"))
            guard let work = library.contents.spaces.last?.id else { return }
            library.openTabs?.spaces[work] = [self.tab("w", at: a.clock)]
        }
        a.sync(); b.sync()
        #expect(b.tabs("Work").map(\.title) == ["w"])
    }

    @Test func aSplitStaysWhileTheOtherMacShowsOneOfItsTabs() {
        let (_, a, b) = twoMacs(library(tabs: ["a", "b", "c"]))
        let ids = a.tabs("Personal").map(\.id)
        func split(_ mac: FakeMac, _ splits: [TabManager.SplitPair]) {
            mac.edit { library in
                library.openTabs?.splits = splits
                library.openTabs?.ordered[library.contents.spaces[0].id] = mac.clock
            }
        }
        // Split on A while B shows one of its tabs: B doesn't undo it.
        b.edit { $0.openTabs?.protected = [ids[0]] }
        split(a, [TabManager.SplitPair(left: ids[0], right: ids[1])])
        a.sync(); b.sync(); a.sync()
        #expect(a.library.openTabs?.splits.count == 1)
        // B gets it once it leaves the tab; then A undoes it while B shows it again: B doesn't send it back.
        b.edit { $0.openTabs?.protected = [] }
        b.session.layOutAgain()
        #expect(b.library.openTabs?.splits.count == 1)
        b.edit { $0.openTabs?.protected = [ids[0]] }
        split(a, [])
        a.sync(); b.sync(); a.sync()
        #expect(a.library.openTabs?.splits.isEmpty == true)
    }

    @Test func theSamePageOpenOnBothMacsBeforeTheyMeetIsOneTab() {
        let (_, a, b) = twoMacs(library(tabs: ["a", "b"]), library(tabs: ["b", "c"]))
        for mac in [a, b] { #expect(mac.tabs("Personal").map(\.title).sorted() == ["a", "b", "c"]) }
        // Opened again later, a second one is a tab of its own.
        a.openTab("b")
        a.sync(); b.sync()
        #expect(b.tabs("Personal").filter { $0.title == "b" }.count == 2)
    }

    @Test func turningOpenTabsOnOnASecondMacAddsItsTabsAndClosesNothing() {
        var off = library(tabs: ["mine"])
        off.choices.openTabs = false
        let (_, a, b) = twoMacs(library(tabs: ["a"]), off)
        // While off, neither Mac's tabs reach the other.
        #expect(a.tabs("Personal").map(\.title) == ["a"])
        #expect(b.tabs("Personal").map(\.title) == ["mine"])
        b.library.choices.openTabs = true
        b.session.kindTurnedOn()
        b.sync(); a.sync()
        for mac in [a, b] { #expect(Set(mac.tabs("Personal").map(\.title)) == ["a", "mine"]) }
    }

    @Test func twoOpenTabsRecordsMeetAsAUnion() {
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let shared = tab("shared", at: date)
        var edited = shared
        edited.title = "newer"
        edited.modified = date + 5
        let mine = SyncOpenTabs(tabs: [edited, tab("mine", at: date)], closed: [:])
        let gone = tab("gone", at: date)
        let theirs = SyncOpenTabs(tabs: [shared, gone, tab("theirs", at: date)], closed: [:])
        var closing = mine
        closing.closed[gone.id] = date + 1
        let merged = SyncOpenTabs.merged(closing, theirs, ancestor: nil)
        #expect(Set(merged.tabs.map(\.title)) == ["newer", "mine", "theirs"])
        #expect(merged.closed[gone.id] == date + 1)
        // Read back as written.
        let item = SyncItem(.openTabs(merged), modified: date)
        guard case .openTabs(let read) = item.body else { Issue.record("not read back"); return }
        #expect(Set(read.tabs.map(\.id)) == Set(merged.tabs.map(\.id)))
        #expect(read.closed == merged.closed)
    }

    @Test func onlyWebPagesAreOpenTabsThatTravel() {
        #expect(SyncTabsHost.syncs(URL(string: "https://example.com")))
        #expect(!SyncTabsHost.syncs(URL(string: "file:///Users/me/a.pdf")))
        #expect(!SyncTabsHost.syncs(URL(string: "zigzag://settings")))
        #expect(!SyncTabsHost.syncs(nil))
    }

    // MARK: Turning a kind off

    @Test func favoritesTurnedOffNeitherGoUpNorComeDown() {
        var mine = library()
        mine.contents.favorites = [Sample.page("fav-a")]
        let (_, a, b) = twoMacs(mine)
        #expect(b.library.contents.favorites.map(\.title) == ["fav-a"])
        b.library.choices.favorites = false
        a.edit { $0.contents.favorites.append(Sample.page("fav-new")) }
        b.edit { $0.contents.favorites = [] }
        a.sync(); b.sync(); a.sync()
        // B's removal didn't go up, and A's new favorite didn't come down.
        #expect(a.library.contents.favorites.map(\.title) == ["fav-a", "fav-new"])
        #expect(b.library.contents.favorites.isEmpty)
        // Pinned tabs still sync.
        a.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("more")) } }
        a.sync(); b.sync()
        #expect(b.library.urls(in: "Personal") == ["pinned", "more"])
        // Turned on again: merged, nothing removed.
        b.library.choices.favorites = true
        b.session.kindTurnedOn()
        b.sync(); a.sync()
        #expect(b.library.contents.favorites.map(\.title) == ["fav-a", "fav-new"])
        #expect(a.library.contents.favorites.map(\.title) == ["fav-a", "fav-new"])
    }

    /// A Mac that joined with a library of its own has its items under other IDs. A favorite removed elsewhere while
    /// favorites were off here goes here too once they're on again.
    @Test func aFavoriteRemovedWhileTheyWereOffStaysRemoved() {
        var mine = library(), theirs = library()
        mine.contents.favorites = [Sample.page("mail"), Sample.page("news")]
        theirs.contents.favorites = [Sample.page("mail"), Sample.page("news")]
        let (_, a, b) = twoMacs(mine, theirs)
        #expect(a.library.contents.favorites.count == 2 && b.library.contents.favorites.count == 2)
        #expect(Set(a.library.contents.favorites.map(\.id)).isDisjoint(with: b.library.contents.favorites.map(\.id)))
        b.library.choices.favorites = false
        a.edit { $0.contents.favorites.removeAll { $0.title == "mail" } }
        a.sync(); b.sync()
        b.library.choices.favorites = true
        b.session.kindTurnedOn()
        b.sync(); a.sync(); b.sync()
        for mac in [a, b] { #expect(mac.library.contents.favorites.map(\.title) == ["news"]) }
    }

    /// Two kinds off, then on one after the other: the first doesn't forget what the second was matched to, so a space
    /// renamed elsewhere meanwhile is still the same space.
    @Test func turningOneKindOnKeepsTheMatchesOfAnother() {
        var mine = library(), theirs = library()
        mine.contents.favorites = [Sample.page("mail")]
        theirs.contents.favorites = [Sample.page("mail")]
        let (_, a, b) = twoMacs(mine, theirs)
        #expect(a.library.contents.spaces[0].id != b.library.contents.spaces[0].id)
        b.library.choices.favorites = false
        b.library.choices.spaces = false
        a.edit { $0.contents.spaces[0].name = "Home" }
        a.sync(); b.sync()
        #expect(b.library.contents.spaces.map(\.name) == ["Personal"])
        b.library.choices.favorites = true
        b.session.kindTurnedOn()
        b.sync()
        b.library.choices.spaces = true
        b.session.kindTurnedOn()
        b.sync(); a.sync(); b.sync()
        for mac in [a, b] {
            #expect(mac.library.contents.spaces.map(\.name) == ["Home"])
            #expect(mac.library.urls(in: "Home") == ["pinned"])
            #expect(mac.library.contents.favorites.map(\.title) == ["mail"])
        }
    }

    /// A page too big for iCloud doesn't hold up the first sync: it's done once everything else is up, and a second Mac
    /// gets the rest at once.
    @Test func aPageTooBigForICloudDoesntHoldUpTheFirstSync() throws {
        let big = Bookmark(url: try #require(URL(string: "data:text/plain," + String(repeating: "a", count: SyncSession.largestPayload + 10))), title: "big")
        let mine = Sample.library([Sample.space("Personal", [Sample.page("a"), big, Sample.page("b")])])
        let cloud = FakeCloud(), a = FakeMac(cloud, mine)
        // A few at a time, so the last part may be the big one alone.
        a.fetch()
        for _ in 0..<40 where !a.saves.isEmpty { a.send(first: 1); a.fetch() }
        #expect(a.session.tooBigNames == [SyncName.page(big.id)])
        let claim = try #require(cloud.records[SyncName.claim])
        #expect(try SyncBody.decoder().decode(SyncSession.SyncClaim.self, from: claim.payload).complete)
        let sent = a.sent
        a.sync()
        #expect(a.sent == sent, "the claim isn't sent again")
        let b = FakeMac(cloud, Sample.library([Sample.space("Personal")]), clock: a.clock)
        b.sync()
        #expect(b.session.state.merged && b.library.urls(in: "Personal") == ["a", "b"])
        #expect(a.library.contents.spaces[0].bookmarks.count == 3)
    }

    @Test func aPageOnlyHereStaysInItsFolderWhenSpacesAreTurnedOnAgain() {
        let page = Sample.page("f")
        let folder = BookmarkFolder(name: "F", bookmarkIDs: [page.id])
        let (_, a, b) = twoMacs(Sample.library([Sample.space("One", [Sample.page("o"), page], folders: [folder]), Sample.space("Two", [Sample.page("t")])]))
        // With spaces off, B pins a page in the folder, and A moves the folder to another space.
        b.library.choices.spaces = false
        b.edit { $0.pin(Sample.page("mine"), inFolder: "F", of: "One") }
        a.edit { $0.moveFolder("F", from: "One", to: "Two") }
        a.sync(); b.sync()
        #expect(b.library.titles(inFolder: "F", of: "One") == ["f", "mine"])
        b.library.choices.spaces = true
        b.session.kindTurnedOn()
        b.sync(); a.sync()
        for (n, mac) in [("a", a), ("b", b)] {
            #expect(mac.library.titles(inFolder: "F", of: "Two") == ["f", "mine"], "\(n)")
            #expect(mac.library.urls(in: "One") == ["o"], "\(n)")
        }
    }

    @Test func settingsTurnedOffStayOnEachMac() {
        let (_, a, b) = twoMacs(library())
        b.library.choices.settings = false
        a.edit { $0.settings["VimKeys"] = .bool(true) }
        b.edit { $0.settings["ReduceMotion"] = .bool(true) }
        a.sync(); b.sync(); a.sync()
        #expect(b.library.settings["VimKeys"] == nil)
        #expect(a.library.settings["ReduceMotion"] == nil)
    }

    @Test func spacesTurnedOffKeepThisMacsPinsAndItsTabs() {
        let (_, a, b) = twoMacs(library(tabs: ["a"]))
        b.library.choices.spaces = false
        a.edit { $0.editSpace("Personal") { $0.bookmarks.append(Sample.page("new pin")) } }
        a.openTab("new tab")
        a.sync(); b.sync()
        #expect(b.library.urls(in: "Personal") == ["pinned"])
        // Open tabs need spaces.
        #expect(b.tabs("Personal").map(\.title) == ["a"])
        #expect(!b.library.choices.syncsOpenTabs)
    }

    // MARK: Extensions

    private func ext(_ id: String, _ name: String, enabled: Bool = true, profile: UUID = Profile.defaultID) -> SyncExtension {
        SyncExtension(id: id, kind: ExtensionKind.chromium.rawValue, name: name, enabled: enabled, profile: profile, modified: .distantPast)
    }

    private let ublock = String(repeating: "a", count: 32)
    private let dark = String(repeating: "b", count: 32)

    @Test func anExtensionMissingOnAMacIsOfferedNotInstalledAndNeverTakenOff() {
        var mine = library()
        mine.extensions?.installed = [ext(ublock, "uBlock Origin").key: ext(ublock, "uBlock Origin")]
        let (cloud, _, b) = twoMacs(mine)
        #expect(b.library.extensions?.installed.isEmpty == true)
        #expect(b.library.extensions?.offers.map(\.name) == ["uBlock Origin"])
        // B not having it never takes it off the list.
        b.sync()
        guard case .extensions(let record)? = cloud.records[SyncName.extensions].map({ SyncBody.decode(type: $0.type, payload: $0.payload) }) else {
            Issue.record("no extensions record"); return
        }
        #expect(record.entries.values.map(\.name) == ["uBlock Origin"])
        #expect(record.entries.values.allSatisfy { !$0.isRemoved })
    }

    @Test func anOfferIsMadeOnceAndAStorePageIsWhereItInstalls() {
        var here = SyncExtensionsHere()
        let entry = ext(ublock, "uBlock Origin")
        let items = [SyncName.extensions: SyncItem(.extensions(SyncExtensions(entries: [entry.key: entry])), modified: .distantPast)]
        let directory = ProfileDirectory()
        #expect(SyncExtensions.lay(items, onto: here, aliases: SyncAliases(), kept: [], directory: directory).offers.count == 1)
        here.asked = [entry.key]
        #expect(SyncExtensions.lay(items, onto: here, aliases: SyncAliases(), kept: [], directory: directory).offers.isEmpty)
        #expect(entry.storePage?.absoluteString == "https://chromewebstore.google.com/detail/\(ublock)")
        var firefox = entry
        firefox.kind = ExtensionKind.firefox.rawValue
        firefox.firefoxID = "uBlock0@raymondhill.net"
        #expect(firefox.storePage?.host() == "addons.mozilla.org")
        // One no store has (loaded from a folder) is never offered.
        var folder = entry
        folder.id = "not-a-store-id"
        #expect(folder.storePage == nil)
        let toast = SyncExtensionsHost.offerToast([entry])
        #expect(toast.text.contains("uBlock Origin"))
    }

    @Test func anOfferWithNoWindowToShowItWaitsForOne() {
        guard #available(macOS 15.4, *) else { return }
        let defaults = UserDefaults(suiteName: "SyncExtensionsHost.\(UUID().uuidString)")!
        let notifications = NotificationCenter()
        let host = SyncExtensionsHost(defaults: defaults, notifications: notifications)
        var shown: [[String]] = []
        var window = false
        host.present = { offers, done in shown.append(offers.map(\.name)); done(window) }
        var target = SyncExtensionsHere()
        target.offers = [ext(ublock, "uBlock Origin")]
        host.write(target, over: SyncExtensionsHere())
        #expect(shown == [["uBlock Origin"]])
        #expect(defaults.stringArray(forKey: SyncExtensionsHost.askedKey) == nil)
        // A second layout meanwhile doesn't show it twice.
        host.write(target, over: SyncExtensionsHere())
        #expect(shown.count == 1)
        window = true
        notifications.post(name: NSWindow.didBecomeKeyNotification, object: nil)
        #expect(shown == [["uBlock Origin"], ["uBlock Origin"]])
        #expect(defaults.stringArray(forKey: SyncExtensionsHost.askedKey) == [target.offers[0].key])
        host.write(target, over: SyncExtensionsHere())
        #expect(shown.count == 2)
    }

    @Test func manyOffersAreOneListEachWithGet() throws {
        let offers = [ext(ublock, "uBlock Origin"), ext(dark, "Dark Reader")]
        // One: Get opens its store page. More: Show lists them, never a tab for each at once.
        #expect(SyncExtensionsHost.offerToast([offers[0]]).action == SyncExtensionsHost.getTitle)
        #expect(SyncExtensionsHost.offerToast(offers).action != SyncExtensionsHost.getTitle)
        #expect(SyncExtensionsHost.listLabel(offers[0], among: offers) == "uBlock Origin")
        for text in [SyncExtensionsHost.listTitle, SyncExtensionsHost.listMessage] { #expect(!text.isEmpty) }
        // Each row's Get gets that one.
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        guard let host = window.contentView else { return }
        var got: [String] = []
        let sheet = SyncExtensionsHost.showList(offers, in: host) { got.append($0.name) }
        let buttons = sheet.selfAndDescendants(of: PillButton.self).filter { $0.title == SyncExtensionsHost.getTitle }
        #expect(buttons.count == 2)
        let click = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        buttons.last?.onClick?(click)
        #expect(got == ["Dark Reader"])
        // Opened says so, never faded, and opens it again.
        #expect(buttons.last?.title == SyncExtensionsHost.openedTitle)
        #expect(buttons.last?.isEnabled == true)
        buttons.last?.onClick?(click)
        #expect(got == ["Dark Reader", "Dark Reader"])
        // Without an icon of its own: the puzzle piece, the same size for every row.
        let icons = sheet.selfAndDescendants(of: OfferRow.self).map(\.icon)
        #expect(icons.allSatisfy { $0.image != nil && $0.frame.size == NSSize(width: OfferRow.iconSide, height: OfferRow.iconSide) })
        // With ZIGZAG_SYNC_SHOTS set to a folder: a picture of it.
        if let folder = ProcessInfo.processInfo.environment["ZIGZAG_SYNC_SHOTS"] {
            sheet.alphaValue = 1
            sheet.layoutSubtreeIfNeeded()
            if let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) {
                host.cacheDisplay(in: host.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: folder).appendingPathComponent("extension-list.png"))
            }
        }
    }

    @Test func anOfferRowsNameIsCenteredOnItsButtonByCaps() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 80), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: .aqua)
        defer { window.close() }
        for (name, action) in [("DARK READER", "GET"), ("HTTPS EVERYWHERE", "HEN")] {
            let row = OfferRow(name: name, icon: nil, action: action)
            row.frame = NSRect(x: 0, y: 0, width: 400, height: Tokens.Metric.controlHeight)
            window.contentView?.addSubview(row)
            defer { row.removeFromSuperview() }
            row.layoutSubtreeIfNeeded()
            let rep = try #require(row.bitmapImageRepForCachingDisplay(in: row.bounds))
            row.cacheDisplay(in: row.bounds, to: rep)
            let scale = CGFloat(rep.pixelsHigh) / row.bounds.height
            /// The rows of dark ink between two x's, top and bottom, in points.
            func ink(_ from: CGFloat, _ to: CGFloat) -> (top: CGFloat, bottom: CGFloat)? {
                var rows: [Int] = []
                for y in 0..<rep.pixelsHigh {
                    for x in Int(from * scale)..<Int(to * scale) {
                        if let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceGray), color.whiteComponent < 0.4 { rows.append(y); break }
                    }
                }
                guard let first = rows.first, let last = rows.last else { return nil }
                return (CGFloat(first) / scale, CGFloat(last + 1) / scale)
            }
            let text = try #require(ink(row.name.frame.minX, row.name.frame.minX + 60))
            let button = try #require(ink(row.button.frame.minX + 12, row.button.frame.maxX - 12))
            // Caps only on both sides, so the ink is the caps: their middles line up to the pixel.
            #expect(abs((text.top + text.bottom) / 2 - (button.top + button.bottom) / 2) <= 1 / scale, "\(name): \(text) against \(button)")
        }
    }

    @Test func turningAnExtensionOffOnOneMacTurnsItOffOnTheOther() {
        var mine = library()
        mine.extensions?.installed = [ext(ublock, "uBlock Origin").key: ext(ublock, "uBlock Origin")]
        let (_, a, b) = twoMacs(mine, {
            var theirs = library()
            theirs.extensions?.installed = [ext(ublock, "uBlock Origin").key: ext(ublock, "uBlock Origin")]
            return theirs
        }())
        a.edit { $0.extensions?.installed[ext(ublock, "").key]?.enabled = false }
        a.sync(); b.sync()
        #expect(b.library.extensions?.installed[ext(ublock, "").key]?.enabled == false)
    }

    @Test func removedFromAllMacsRemovesItEverywhereAndFromThisMacOnlyKeepsItElsewhere() {
        let both: [String: SyncExtension] = [ext(ublock, "uBlock Origin").key: ext(ublock, "uBlock Origin"), ext(dark, "Dark Reader").key: ext(dark, "Dark Reader")]
        var mine = library()
        mine.extensions?.installed = both
        var theirs = library()
        theirs.extensions?.installed = both
        let (_, a, b) = twoMacs(mine, theirs)
        // uBlock removed from all Macs; Dark Reader from this Mac only.
        a.edit { library in
            library.extensions?.installed = [:]
            library.extensions?.removedEverywhere = [self.ext(self.ublock, "").key: a.clock]
            library.extensions?.asked = [self.ext(self.dark, "").key]
        }
        a.sync(); b.sync(); a.sync()
        #expect(b.library.extensions?.installed.keys.sorted() == [ext(dark, "").key])
        // Not offered back on A.
        #expect(a.library.extensions?.offers.isEmpty == true)
    }

    /// Installed from a file on one Mac: not listed or offered there, and the store's entry stays as it was for the
    /// other Macs; back from the store, it syncs again.
    @Test func aFileInstallStaysOnItsMacAndTakesNothingOffTheOthers() {
        let key = ext(ublock, "").key
        var mine = library()
        mine.extensions?.installed = [key: ext(ublock, "uBlock Origin")]
        var theirs = library()
        theirs.extensions?.installed = [key: ext(ublock, "uBlock Origin")]
        let (cloud, a, b) = twoMacs(mine, theirs)
        a.edit { library in
            library.extensions?.installed = [:]
            library.extensions?.local = [key]
        }
        a.sync(); b.sync(); a.sync()
        #expect(b.library.extensions?.installed[key]?.enabled == true)
        #expect(a.library.extensions?.offers.isEmpty == true)
        guard case .extensions(let record)? = cloud.records[SyncName.extensions].map({ SyncBody.decode(type: $0.type, payload: $0.payload) }) else {
            Issue.record("no extensions record"); return
        }
        #expect(record.entries.values.allSatisfy { !$0.isRemoved })
        // From the store again, turned off there: the other Mac follows.
        a.edit { library in
            library.extensions?.local = []
            library.extensions?.installed = [key: self.ext(self.ublock, "uBlock Origin", enabled: false)]
        }
        a.sync(); b.sync()
        #expect(b.library.extensions?.installed[key]?.enabled == false)
    }

    @Test func anExtensionNamedDifferentlyOnEachMacIsntSentBackAndForth() {
        var mine = library()
        mine.extensions?.installed = [ext(ublock, "uBlock Origin").key: ext(ublock, "uBlock Origin")]
        var theirs = library()
        // Its name in another language, or before its own name could be read.
        theirs.extensions?.installed = [ext(ublock, "uBlock Origin (Deutsch)").key: ext(ublock, "uBlock Origin (Deutsch)")]
        let (_, a, b) = twoMacs(mine, theirs)
        a.sync(); b.sync()
        let sent = a.sent + b.sent
        for _ in 0..<3 { a.sync(); b.sync() }
        #expect(a.sent + b.sent == sent)
    }

    // MARK: Clocks

    @Test func tabsAndExtensionsDatedAheadOfICloudCountFromWhenItSavedThem() {
        let saved = Date(timeIntervalSince1970: 1_800_000_000)
        let ahead = saved + 400 * 24 * 3600
        let closed = UUID()
        let tabs = SyncOpenTabs(tabs: [tab("a", at: ahead)], closed: [closed: ahead], ordered: ahead)
        guard case .openTabs(let read) = SyncSession.clamped(SyncItem(.openTabs(tabs), modified: ahead), savedAt: saved).body else {
            Issue.record("not open tabs"); return
        }
        #expect(read.tabs.map(\.modified) == [saved])
        #expect(read.closed[closed] == saved)
        #expect(read.ordered == saved)
        var entry = ext(ublock, "uBlock Origin")
        entry.modified = ahead
        let list = SyncExtensions(entries: [entry.key: entry])
        guard case .extensions(let readList) = SyncSession.clamped(SyncItem(.extensions(list), modified: ahead), savedAt: saved).body else {
            Issue.record("not extensions"); return
        }
        #expect(readList.entries[entry.key]?.modified == saved)
    }

    @Test func tabsChangedOnAMacWhoseClockIsBehindComeAfterWhatItLastSaw() {
        let (_, a, _) = twoMacs(library(tabs: ["a"]))
        let seen = a.clock + 600
        a.session.updateState { $0.lastServerSave = seen }
        #expect(a.session.tabsNow() == seen)
        a.session.updateState { $0.lastServerSave = a.clock - 10 }
        #expect(a.session.tabsNow() == a.clock)
    }

    // MARK: Settings

    @Test func whatSyncsShowsWhileSyncIsOn() {
        let settings = SyncSettingsRows()
        settings.show(.off, isOn: false, hasCopy: false)
        #expect(settings.choiceRows.allSatisfy { !$0.isAvailable })
        settings.show(.synced(Date()), isOn: true, hasCopy: true)
        #expect(settings.choiceRows.count == SyncChoices.Kind.allCases.count)
        #expect(settings.choiceRows.allSatisfy { $0.isAvailable })
        for kind in SyncChoices.Kind.allCases { #expect(!SyncSettingsRows.choiceWords(kind).title.isEmpty) }
    }
}

extension FakeMac {
    var personal: UUID? { library.contents.spaces.first { $0.name == "Personal" }?.id }

    func tabs(_ space: String) -> [SyncTab] {
        guard let id = library.contents.spaces.first(where: { $0.name == space })?.id else { return [] }
        return library.openTabs?.spaces[id] ?? []
    }

    func openTab(_ path: String) {
        guard let space = personal else { return }
        edit { $0.openTabs?.spaces[space, default: []].append(SyncTab(id: UUID(), url: URL(string: "https://example.com/\(path)")!, title: path, modified: clock)) }
    }

    func closeTab(_ title: String, in name: String = "Personal") {
        guard let space = library.contents.spaces.first(where: { $0.name == name })?.id, let tab = tabs(name).first(where: { $0.title == title }) else { return }
        edit { library in
            library.openTabs?.spaces[space]?.removeAll { $0.id == tab.id }
            library.openTabs?.closed[tab.id] = clock
        }
    }

    /// Tabs of the first space into another, at its end.
    func moveTabs(_ titles: [String], to name: String) {
        guard let from = personal, let to = library.contents.spaces.first(where: { $0.name == name })?.id else { return }
        edit { library in
            var moving = (library.openTabs?.spaces[from] ?? []).filter { titles.contains($0.title) }
            for i in moving.indices { moving[i].modified = clock }
            library.openTabs?.spaces[from]?.removeAll { titles.contains($0.title) }
            library.openTabs?.spaces[to, default: []] += moving
        }
    }

    func changeTab(_ title: String, in name: String = "Personal", _ change: (inout SyncTab) -> Void) {
        guard let space = library.contents.spaces.first(where: { $0.name == name })?.id, let i = tabs(name).firstIndex(where: { $0.title == title }) else { return }
        edit { library in
            change(&library.openTabs!.spaces[space]![i])
            library.openTabs!.spaces[space]![i].modified = clock
        }
    }
}
