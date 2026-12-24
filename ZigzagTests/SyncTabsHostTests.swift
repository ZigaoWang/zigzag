import AppKit
import Foundation
import Testing
@testable import Zigzag

/// Open tabs from iCloud laid out on this Mac's real windows, and read back (#595). specs/sync.md.
@MainActor struct SyncTabsHostTests {
    private var space: UUID { Library.shared.spaces[0].id }
    private let date = Date(timeIntervalSince1970: 1_800_000_000)
    private var later: Date { date + 3600 }

    /// Windows with tabs of their own, read and changed by a host of their own, closed after the test.
    private func windows(_ count: Int = 1, _ body: (SyncTabsHost, [TabManager]) throws -> Void) rethrows {
        // A tab an AI app opened makes the AI Apps profile and its space: gone again after, for the suites that follow.
        let library = Library.shared, before = library.snapshot, hadAIApps = library.directory.headless != nil
        defer {
            if !hadAIApps, let made = library.directory.headless {
                _ = library.removeProfile(made.id)
                library.finishedRemovingProfile(made.id)
            }
            library.restore(before)
        }
        let managers = (0..<count).map { _ in TabManager(spaceID: space) }
        defer { managers.reversed().forEach { $0.invalidate() } }
        let host = SyncTabsHost()
        host.windows = { managers }
        host.waiting = { false }
        host.defaults = UserDefaults(suiteName: "SyncTabsHostTests.\(UUID().uuidString)")!
        try body(host, managers)
    }

    private func address(_ path: String) -> URL { URL(string: "https://example.com/\(path)")! }

    /// A tab not loaded yet, as one restored with the session.
    @discardableResult
    private func asleep(_ path: String, in manager: TabManager) -> Tab {
        let tab = Tab(url: address(path), title: path, spaceID: space)
        tab.isRestored = true
        manager.adopt([tab], in: space)
        return tab
    }

    private func entry(_ path: String, id: UUID = UUID(), at: Date? = nil) -> SyncTab {
        SyncTab(id: id, url: address(path), title: path, modified: at ?? date)
    }

    private func read(_ host: SyncTabsHost) -> SyncTabsHere { host.read(Library.shared.contents) ?? SyncTabsHere() }
    private func titles(_ manager: TabManager) -> [String] { manager.tabs(in: space).map(\.title) }

    // MARK: Laid out

    @Test func tabsFromAnotherMacComeInAsleepInTheFirstWindowInTheirPlaces() {
        windows(2) { host, w in
            asleep("mine", in: w[0])
            let before = read(host)
            var target = before
            let mine = before.spaces[space]?.first
            target.spaces[space] = [entry("a")] + [mine].compactMap { $0 } + [entry("b")]
            host.write(target, over: before)
            #expect(titles(w[0]) == ["a", "mine", "b"])
            #expect(w[1].tabs(in: space).isEmpty)
            #expect(w[0].tabs(in: space).allSatisfy { !$0.isLoaded })
        }
    }

    @Test func aTabClosedElsewhereGoesToRecentlyClosed() {
        windows { host, w in
            let a = asleep("a", in: w[0])
            asleep("b", in: w[0])
            let before = read(host)
            var target = before
            target.spaces[space]?.removeAll { $0.id == a.id }
            host.write(target, over: before)
            #expect(titles(w[0]) == ["b"])
            #expect(w[0].closedTabRecords.map(\.id) == [a.id])
            #expect(w[0].canReopenClosedTab)
        }
    }

    @Test func aTabOnScreenOrPlayingIsNeverClosedOrMovedFromAnotherMac() {
        windows { host, w in
            let shown = asleep("shown", in: w[0])
            let playing = asleep("playing", in: w[0])
            var before = read(host)
            before.protected = [shown.id, playing.id]
            var record = SyncOpenTabs(tabs: [entry("elsewhere", id: playing.id, at: later)], closed: [shown.id: later])
            record.ordered = later
            let items = [SyncName.tabs(space): SyncItem(.openTabs(record), modified: later)]
            let target = SyncOpenTabs.lay(items, onto: before, aliases: SyncAliases())
            host.write(target, over: before)
            #expect(titles(w[0]) == ["shown", "playing"])
            #expect(playing.url == address("playing"))
            #expect(!shown.isClosed)
        }
    }

    @Test func aTabWithTextTypedIsNeverClosedOrMovedFromAnotherMac() {
        windows { host, w in
            let closing = asleep("closing", in: w[0])
            let moving = asleep("moving", in: w[0])
            closing.debugTyped()
            moving.debugTyped()
            let before = read(host)
            #expect(before.protected.isSuperset(of: [closing.id, moving.id]))
            var record = SyncOpenTabs(tabs: [entry("elsewhere", id: moving.id, at: later)], closed: [closing.id: later])
            record.ordered = later
            let items = [SyncName.tabs(space): SyncItem(.openTabs(record), modified: later)]
            host.write(SyncOpenTabs.lay(items, onto: before, aliases: SyncAliases()), over: before)
            #expect(!closing.isClosed)
            #expect(moving.url == address("moving"))
        }
    }

    /// In a call with nobody talking, in the mini player or sharing the screen: closing it on another Mac doesn't end it.
    @Test func aTabInUseIsNeverClosedFromAnotherMac() {
        windows { host, w in
            let call = asleep("call", in: w[0])
            call.isInMiniPlayer = true
            defer { call.isInMiniPlayer = false }
            let before = read(host)
            #expect(before.protected.contains(call.id))
            var record = SyncOpenTabs(tabs: [], closed: [call.id: later])
            record.ordered = later
            let items = [SyncName.tabs(space): SyncItem(.openTabs(record), modified: later)]
            host.write(SyncOpenTabs.lay(items, onto: before, aliases: SyncAliases()), over: before)
            #expect(!call.isClosed)
        }
    }

    /// A group in the second window takes a name and a fold from another Mac, and neither is sent back as it was.
    @Test func aGroupInAnotherWindowIsRenamedAndFoldedThere() throws {
        try windows(2) { host, w in
            asleep("first", in: w[0])
            let tab = asleep("trip", in: w[1])
            let group = try #require(w[1].makeGroup(with: [tab], name: "Trip"))
            let before = read(host)
            #expect(before.groups[group]?.name == "Trip")
            var target = before
            target.groups[group]?.name = "Japan"
            target.groups[group]?.isOpen = false
            host.write(target, over: before)
            #expect(w[1].group(group)?.name == "Japan" && w[1].group(group)?.isOpen == false)
            #expect(w[0].group(group) == nil)
            let after = read(host).groups[group]
            #expect(after?.name == "Japan" && after?.isOpen == false)
        }
    }

    /// A tab that goes to another space with a new group there, moved on another Mac, is in that group here too.
    @Test func aTabMovedToAnotherSpaceArrivesInItsGroup() {
        windows { host, w in
            let other = Library.shared.addSpace(name: "Other").id
            asleep("stays", in: w[0])
            let tab = asleep("goes", in: w[0])
            let before = read(host)
            var target = before
            let group = TabGroup(name: "Trip")
            target.groups[group.id] = group
            var moved = entry("goes", id: tab.id, at: later)
            moved.group = group.id
            target.spaces[space]?.removeAll { $0.id == tab.id }
            target.spaces[other] = [moved]
            host.write(target, over: before)
            #expect(w[0].tabs(in: other).map(\.id) == [tab.id])
            #expect(w[0].tabs(inGroup: group.id).map(\.id) == [tab.id])
            #expect(w[0].group(group.id)?.name == "Trip")
        }
    }

    /// Tabs arriving in several spaces redraw the window once.
    @Test func tabsArrivingInSeveralSpacesRedrawTheWindowOnce() {
        windows { host, w in
            let spaces = [space] + (0..<4).map { Library.shared.addSpace(name: "Space \($0)").id }
            let before = read(host)
            var target = before
            for space in spaces { target.spaces[space] = [entry("one"), entry("two")] }
            var redraws = 0
            let token = w[0].changed.observe { change in
                if change == .structure, !w[0].isBatching { redraws += 1 }
            }
            defer { token.cancel() }
            host.write(target, over: before)
            #expect(spaces.allSatisfy { w[0].tabs(in: $0).count == 2 })
            #expect(redraws == 1)
        }
    }

    @Test func aTabAnAIAppOpenedNeverSyncs() {
        windows { host, w in
            let mine = asleep("mine", in: w[0])
            let theirs = asleep("theirs", in: w[0])
            theirs.keepsToAIApps = true
            let before = read(host)
            #expect(before.spaces[space]?.map(\.id) == [mine.id])
            host.write(before, over: before)
            #expect(!theirs.isClosed)
        }
    }

    @Test func whatsOnScreenIsReadAsProtected() {
        windows { host, w in
            let blank = w[0].newTab(url: nil, spaceID: space)
            #expect(read(host).protected.contains(blank.id))
        }
    }

    @Test func aMoveElsewhereReordersTheWindow() {
        windows { host, w in
            asleep("a", in: w[0]); asleep("b", in: w[0]); asleep("c", in: w[0])
            let before = read(host)
            var target = before
            target.spaces[space]?.reverse()
            target.ordered[space] = later
            host.write(target, over: before)
            #expect(titles(w[0]) == ["c", "b", "a"])
        }
    }

    @Test func nestingGroupsAndSplitsAreLaidOut() {
        windows { host, w in
            let tabs = ["a", "b", "c", "d", "e"].map { asleep($0, in: w[0]) }
            let before = read(host)
            var target = before
            let group = TabGroup(name: "Trip")
            target.spaces[space]?[1].parent = tabs[0].id
            target.spaces[space]?[2].group = group.id
            target.groups = [group.id: group]
            target.splits = [TabManager.SplitPair(left: tabs[3].id, right: tabs[4].id)]
            host.write(target, over: before)
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[2].groupID == group.id)
            #expect(w[0].group(group.id)?.name == "Trip")
            #expect(w[0].split(for: tabs[3]) == TabManager.SplitPair(left: tabs[3].id, right: tabs[4].id))
            // A split this Mac had of synced tabs that iCloud doesn't have any more ends.
            let now = read(host)
            var unsplit = now
            unsplit.splits = []
            host.write(unsplit, over: now)
            #expect(w[0].split(for: tabs[3]) == nil)
        }
    }

    @Test func aNewTabNestedUnderOneHereStaysUnderIt() {
        windows { host, w in
            let parent = asleep("parent", in: w[0])
            asleep("other", in: w[0])
            let before = read(host)
            var target = before
            var child = entry("child")
            child.parent = parent.id
            target.spaces[space]?.insert(child, at: 1)
            host.write(target, over: before)
            #expect(titles(w[0]) == ["parent", "child", "other"])
            #expect(w[0].tabs(in: space)[1].parentID == parent.id)
        }
    }

    @Test func manyTabsAtOnceComeInOnceEachInTheirOrder() {
        windows { host, w in
            let before = read(host)
            var target = before
            let many = (0..<600).map { entry("page-\($0)") }
            target.spaces[space] = many
            host.write(target, over: before)
            #expect(w[0].tabs(in: space).map(\.id) == many.map(\.id))
            // The same again makes no second copies.
            host.write(target, over: before)
            #expect(w[0].tabs(in: space).count == 600)
        }
    }

    @Test func tabsOfASpaceThatIsntHereArentMade() {
        windows { host, w in
            let before = read(host)
            var target = before
            target.spaces[UUID()] = [entry("nowhere")]
            host.write(target, over: before)
            #expect(w[0].allTabs.isEmpty)
        }
    }

    @Test func aSecondLayoutFromAnOlderReadNeitherDuplicatesNorClosesNewTabs() {
        windows { host, w in
            asleep("a", in: w[0])
            let before = read(host)
            var target = before
            target.spaces[space]?.append(entry("x"))
            host.write(target, over: before)
            // A tab opened meanwhile, then the same layout again from the read before it.
            asleep("new", in: w[0])
            host.write(target, over: before)
            #expect(titles(w[0]) == ["a", "x", "new"])
        }
    }

    // MARK: Read back, nothing sent back

    @Test func aNameFromAnotherMacIsTakenAndNotSentBackAsAChangeHere() {
        windows { host, w in
            let a = asleep("a", in: w[0])
            let before = read(host)
            var target = before
            target.spaces[space]?[0].title = "Renamed elsewhere"
            target.spaces[space]?[0].modified = later
            host.write(target, over: before)
            #expect(a.title == "Renamed elsewhere")
            #expect(read(host).spaces[space]?.first?.modified == later)
        }
    }

    @Test func twoWindowsReadBackLaidOutAsOfTheOtherMacsOrder() {
        windows(2) { host, w in
            let a = asleep("a", in: w[0])
            let b = asleep("b", in: w[1])
            let before = read(host)
            var target = before
            target.spaces[space] = [entry("x"), before.spaces[space]![1], before.spaces[space]![0]]
            target.ordered[space] = later
            host.write(target, over: before)
            #expect(titles(w[0]) == ["x", "a"])
            #expect(w[1].tabs(in: space).map(\.id) == [b.id])
            #expect(a.spaceID == space)
            // What the windows show now is what iCloud has: no new order of this Mac's to send.
            #expect(read(host).ordered[space] == later)
        }
    }

    @Test func aPageThatGoesOnAfterAnotherMacMovedItIsntSentBack() {
        windows { host, w in
            let a = asleep("a", in: w[0])
            let before = read(host)
            var target = before
            target.spaces[space]?[0].url = address("moved")
            target.spaces[space]?[0].title = "moved"
            target.spaces[space]?[0].modified = later
            host.write(target, over: before)
            #expect(a.url == address("moved"))
            // The page lands somewhere else (a redirect) without you.
            a.moveUnloaded(to: address("landed"), title: "landed")
            #expect(read(host).spaces[space]?.first?.modified == later)
            // A name you give it is yours: sent.
            a.customTitle = "Mine"
            #expect(read(host).spaces[space]?.first?.modified != later)
        }
    }

    /// A sleeping tab's row and card never show the page it was on before another Mac moved it: its picture goes with any
    /// other page, its icon with another site.
    @Test func aSleepingTabMovedFromAnotherMacDropsTheLastPagesPictureAndIcon() {
        windows { host, w in
            let a = asleep("a", in: w[0])
            defer { SnapshotStore.remove(a.id) }
            @MainActor func goes(to url: URL, title: String) {
                let before = read(host)
                var target = before
                target.spaces[space]?[0].url = url
                target.spaces[space]?[0].title = title
                target.spaces[space]?[0].modified = later
                host.write(target, over: before)
                #expect(a.url == url && a.title == title)
            }
            let image = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { NSColor.systemBlue.setFill(); $0.fill(); return true }
            a.debugUseFavicon(image)
            a.debugUseSnapshot(image)
            goes(to: address("a"), title: "Renamed")
            #expect(a.favicon === image && a.snapshot != nil)
            goes(to: address("b"), title: "b")
            #expect(a.favicon === image && a.snapshot == nil)
            a.debugUseSnapshot(image)
            goes(to: URL(string: "https://example.org/")!, title: "Other")
            #expect(a.favicon !== image && a.snapshot == nil)
        }
    }

    @Test func aSplitMadeHereChangesTheSpacesLayout() {
        windows { host, w in
            let tabs = ["a", "b"].map { asleep($0, in: w[0]) }
            let before = read(host).ordered[space]
            w[0].restoreSplits([TabManager.SplitPair(left: tabs[0].id, right: tabs[1].id)])
            #expect(read(host).ordered[space] != before)
        }
    }

    @Test func tabsFromAnotherMacCountAsSeenWhenTheyArrive() {
        windows { host, w in
            let before = read(host)
            var target = before
            target.spaces[space] = [entry("old", at: Date(timeIntervalSince1970: 1_700_000_000))]
            host.write(target, over: before)
            // Not archived at once for a date from another Mac.
            let made = w[0].tabs(in: space).first
            #expect(made.map { abs($0.lastActivated.timeIntervalSinceNow) < 60 } == true)
        }
    }

    @Test func aTabCountsFromItsSessionOnlyWhenItCameBackWithIt() {
        windows { host, w in
            let saved = Date(timeIntervalSince1970: 1_700_000_000)
            let session = asleep("session", in: w[0])
            // Reopen Last Session or a backup: an old tab, made again now, by you.
            let reopened = Tab(url: address("reopened"), title: "reopened", spaceID: space, createdAt: saved)
            reopened.isRestored = true
            w[0].adopt([reopened], in: space)
            host.noteRestored([session.id], saved: saved)
            let tabs = read(host).spaces[space] ?? []
            #expect(tabs.first { $0.id == session.id }?.modified == saved)
            #expect(tabs.first { $0.id == reopened.id }.map { abs($0.modified.timeIntervalSinceNow) < 60 } == true)
        }
    }

    @Test func tabsAreDatedByICloudsClock() {
        windows { host, w in
            let icloud = Date() + 3600
            host.clock = { icloud }
            let a = asleep("a", in: w[0])
            asleep("b", in: w[0])
            w[0].close([a])
            let here = read(host)
            #expect(here.spaces[space]?.first?.modified == icloud)
            #expect(here.closed[a.id].map { abs($0.timeIntervalSince(icloud)) < 60 } == true)
        }
    }

    @Test func tabsFromAnotherMacGoToAWindowThatCanShowTheirSpace() {
        let space = space
        let other = TabManager(spaceID: space, keepsToProfile: UUID())
        let open = TabManager(spaceID: space)
        defer { [other, open].forEach { $0.invalidate() } }
        let host = SyncTabsHost()
        host.windows = { [other, open] }
        host.waiting = { false }
        host.defaults = UserDefaults(suiteName: "SyncTabsHostTests.\(UUID().uuidString)")!
        let before = read(host)
        var target = before
        target.spaces[space] = [entry("arrived")]
        host.write(target, over: before)
        #expect(open.tabs(in: space).map(\.title) == ["arrived"])
        #expect(other.allTabs.isEmpty)
    }

    @Test func aPageChangingItsOwnTitleIsntAChangeToSend() {
        windows { host, w in
            let a = asleep("a", in: w[0])
            let first = read(host).spaces[space]?.first
            // "(3) Inbox", a countdown: the page's doing, not yours, and it mustn't outlast a close made elsewhere.
            a.moveUnloaded(to: address("a"), title: "(3) Inbox")
            let after = read(host).spaces[space]?.first
            #expect(after?.modified == first?.modified)
            a.moveUnloaded(to: address("elsewhere"), title: "(3) Inbox")
            #expect(read(host).spaces[space]?.first?.modified != first?.modified)
        }
    }

    @Test func aTabThatLeavesTheListIsClosedElsewhereAndNeverMadeAgainHere() {
        windows { host, w in
            let a = asleep("a", in: w[0])
            let b = asleep("b", in: w[0])
            let first = read(host)
            // Out of the list, its page still open (pinned, a favorite, Zigzag Mini).
            guard let place = w[0].release(a) else { Issue.record("not released"); return }
            let after = read(host)
            #expect(after.closed[a.id] != nil)
            var target = after
            target.spaces[space] = first.spaces[space]
            host.write(target, over: after)
            #expect(w[0].tabs(in: space).map(\.id) == [b.id])
            // Back in the list: open again, as a change made now.
            w[0].putBack(a, at: place)
            let back = read(host)
            let entry = back.spaces[space]?.first { $0.id == a.id }
            #expect(entry != nil)
            if let entry, let closed = after.closed[a.id] { #expect(entry.modified > closed) }
        }
    }

    @Test func everyCloseBetweenTwoReadsIsSentPastTheReopenLimit() {
        windows { host, w in
            let tabs = (0..<80).map { asleep("t\($0)", in: w[0]) }
            _ = read(host)
            tabs.forEach { w[0].close($0) }
            let after = read(host)
            #expect(tabs.allSatisfy { after.closed[$0.id] != nil })
            #expect(after.setAside.isEmpty)
        }
    }

    @Test func aTabArchivedHereStaysOpenElsewhereAndIsntLaidOutHereAgain() {
        windows { host, w in
            let a = asleep("a", in: w[0])
            let b = asleep("b", in: w[0])
            let first = read(host)
            // Archived: out of the list and closed, with no close of yours.
            w[0].release(a)
            a.close()
            let after = read(host)
            #expect(after.closed[a.id] == nil)
            #expect(after.setAside[a.id] != nil)
            // iCloud still has it, as it was: not laid out here again, this run or the next.
            let record = SyncOpenTabs(tabs: first.spaces[space] ?? [], ordered: date)
            let items = [SyncName.tabs(space): SyncItem(.openTabs(record), modified: date)]
            host.write(SyncOpenTabs.lay(items, onto: after, aliases: SyncAliases()), over: after)
            #expect(w[0].tabs(in: space).map(\.id) == [b.id])
            let relaunched = SyncTabsHost()
            relaunched.windows = host.windows
            relaunched.waiting = { false }
            relaunched.defaults = host.defaults
            let again = read(relaunched)
            relaunched.write(SyncOpenTabs.lay(items, onto: again, aliases: SyncAliases()), over: again)
            #expect(w[0].tabs(in: space).map(\.id) == [b.id])
            // Changed on another Mac since: back.
            var changed = record
            changed.tabs = changed.tabs.map { tab in var tab = tab; if tab.id == a.id { tab.modified = Date() + 60 }; return tab }
            let newer = [SyncName.tabs(space): SyncItem(.openTabs(changed), modified: date)]
            let now = read(relaunched)
            relaunched.write(SyncOpenTabs.lay(newer, onto: now, aliases: SyncAliases()), over: now)
            #expect(w[0].tabs(in: space).map(\.id).contains(a.id))
        }
    }

    @Test func aWindowAfterNoneHasICloudsTabsLaidOutAgain() {
        var open: [TabManager] = []
        let host = SyncTabsHost()
        host.windows = { open }
        host.waiting = { false }
        #expect(!host.windowsCameUp())
        let first = TabManager(spaceID: space)
        open = [first]
        #expect(host.windowsCameUp())
        #expect(!host.windowsCameUp())
        let second = TabManager(spaceID: space)
        open = [first, second]
        defer { second.invalidate() }
        #expect(!host.windowsCameUp())
        first.invalidate()
        second.invalidate()
        open = []
        #expect(!host.windowsCameUp())
        let next = TabManager(spaceID: space)
        defer { next.invalidate() }
        open = [next]
        #expect(host.windowsCameUp())
    }

    @Test func aClosedWindowsTabsArentClosesForTheOtherMacs() {
        let space = space
        let kept = TabManager(spaceID: space)
        let closing = TabManager(spaceID: space)
        defer { kept.invalidate() }
        var open = [kept, closing]
        let host = SyncTabsHost()
        host.windows = { open }
        host.waiting = { false }
        host.defaults = UserDefaults(suiteName: "SyncTabsHostTests.\(UUID().uuidString)")!
        let b = asleep("b", in: closing)
        #expect(read(host).spaces[space]?.map(\.id) == [b.id])
        closing.invalidate()
        open = [kept]
        #expect(read(host).closed[b.id] == nil)
    }

    /// A space deleted on another Mac, its tab moved out of it there first: the tab it closes here is for ⇧⌘T here only,
    /// never a close the other Macs act on.
    @Test func aSpaceRemovedElsewhereClosesItsTabsHereWithoutSendingCloses() {
        windows { host, w in
            let other = Library.shared.addSpace(name: "Removed elsewhere").id
            let tab = Tab(url: address("moved"), title: "moved", spaceID: other)
            tab.isRestored = true
            w[0].adopt([tab], in: other)
            #expect(read(host).spaces[other]?.map(\.id) == [tab.id])
            // Sync applies the delete.
            Library.shared.removeSpace(other)
            #expect(tab.isClosed)
            let after = read(host)
            #expect(after.closed[tab.id] == nil)
            #expect(w[0].store.closes[tab.id] == nil)
            // ⇧⌘T here still brings it back.
            #expect(w[0].reopenClosedTab()?.url == address("moved"))
        }
    }
}

