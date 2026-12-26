import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Tab groups (#209): a folder over one contiguous run of tabs that stays intact, collapses, restores with the session, and is cleared as one.
struct TabGroupRulesTests {
    let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID()
    let g = UUID(), h = UUID()

    private func node(_ id: UUID, _ parent: UUID? = nil) -> TabTree.Node { TabTree.Node(id: id, parent: parent) }

    @Test func aNestedTabIsInItsParentsGroup() {
        let nodes = [node(a), node(b, a), node(c)]
        let settled = TabGroups.settled(nodes, groups: [a: g], riders: [:], known: [g])
        #expect(settled == [a: g, b: g])
    }

    @Test func aTabPutDownAmongAGroupsTabsJoinsIt() {
        let nodes = [node(a), node(b), node(c), node(d)]
        let settled = TabGroups.settled(nodes, groups: [a: g, c: g], riders: [:], known: [g])
        #expect(settled == [a: g, b: g, c: g])
    }

    @Test func aGroupInTwoRunsKeepsTheLongerOne() {
        let nodes = [node(a), node(b), node(c), node(d)]
        // d is in g but separated by h's tab: it leaves g.
        let settled = TabGroups.settled(nodes, groups: [a: g, b: g, c: h, d: g], riders: [:], known: [g, h])
        #expect(settled == [a: g, b: g, c: h])
    }

    @Test func aGroupThatsGoneHoldsNoTabs() {
        let settled = TabGroups.settled([node(a), node(b)], groups: [a: g, b: h], riders: [:], known: [h])
        #expect(settled == [b: h])
    }

    @Test func aSplitsOtherPageIsInItsRowsGroup() {
        // b rides in a's row; c rides in a pinned page's row, in no group.
        let nodes = [node(b), node(a), node(d), node(c)]
        let riders: [UUID: UUID?] = [b: a, c: nil]
        let settled = TabGroups.settled(nodes, groups: [a: g, d: g, c: g], riders: riders, known: [g])
        #expect(settled == [a: g, b: g, d: g])
    }

    @Test func aGroupMovesWholeAndNeverIntoAnother() {
        let nodes = [node(a), node(b), node(c), node(d, c), node(e)]
        let groups = [a: g, b: g]
        // Moving between c and its child: placed after both.
        let moved = TabGroups.moving([a, b], to: 1, in: nodes, groups: groups)
        #expect(moved.map(\.id) == [c, d, a, b, e])
        // Into another group's tabs: after them.
        let other = [node(a), node(b), node(c), node(d), node(e)]
        let pushed = TabGroups.moving([e], to: 2, in: other, groups: [a: g, b: g, c: g, e: h])
        #expect(pushed.map(\.id) == [a, b, c, e, d])
    }

    @Test func clearKeepsOrClosesAGroupAsOne() {
        let nodes = [node(a), node(b), node(c), node(d)]
        let parents = TabGroups.clearParents([:], nodes: nodes, groups: [c: g, d: g])
        #expect(parents == [d: c])
        let units = TabManager.units([a, b, c, d], groups: [], parents: parents)
        #expect(units == [[a], [b], [c, d]])
        // c seen just now, d long ago: the group stays whole; only b goes.
        let minutes: [UUID: TimeInterval] = [a: 0, b: 400 * 60, c: 1 * 60, d: 500 * 60]
        let kept = TabManager.clearing([a, b, c, d], current: a, groups: [], parents: parents, busy: [], ages: minutes)
        #expect(kept.ids == [b])
        // Both stale: they go together.
        let old: [UUID: TimeInterval] = [a: 0, b: 60, c: 400 * 60, d: 500 * 60]
        let gone = TabManager.clearing([a, b, c, d], current: a, groups: [], parents: parents, busy: [], ages: old)
        #expect(gone.ids == [c, d])
    }
}

@MainActor struct TabGroupsTests {
    private var space: UUID { Library.shared.spaces[0].id }

    /// A window with tabs a–e, closed after the test.
    private func window(_ body: (TabManager, [Tab]) throws -> Void) rethrows {
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<5).map { Tab(url: URL(string: "https://example.com/\($0)"), title: "\($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        try body(manager, tabs)
    }

    private func order(_ manager: TabManager) -> [UUID] { manager.tabs(in: space).map(\.id) }

    @Test func groupingPutsTheTabsTogetherWhereTheFirstIs() throws {
        try window { manager, t in
            let id = try #require(manager.makeGroup(with: [t[3], t[1]], name: "Reading"))
            #expect(order(manager) == [t[0], t[1], t[3], t[2], t[4]].map(\.id))
            #expect(manager.tabs(inGroup: id).map(\.id) == [t[1].id, t[3].id])
            #expect(manager.group(id)?.name == "Reading")
            #expect(manager.group(id)?.isOpen == true)
            #expect(manager.groups(in: space).map(\.id) == [id])
        }
    }

    @Test func tabsGoInAndOut() throws {
        try window { manager, t in
            let id = try #require(manager.makeGroup(with: [t[0], t[1]], name: "G"))
            manager.setGroup(of: t[4], to: id)
            #expect(order(manager) == [t[0], t[1], t[4], t[2], t[3]].map(\.id))
            #expect(manager.tabs(inGroup: id).count == 3)
            manager.setGroup(of: t[0], to: nil)
            // Out, just after the group.
            #expect(order(manager) == [t[1], t[4], t[0], t[2], t[3]].map(\.id))
            #expect(t[0].groupID == nil)
            // Moving out of the group leaves it; moving within stays.
            manager.move(t[1], to: 1)
            #expect(t[1].groupID == id)
            manager.move(t[4], to: 4)
            #expect(t[4].groupID == nil)
            #expect(manager.tabs(inGroup: id).map(\.id) == [t[1].id])
        }
    }

    @Test func aTabOpenedFromTheGroupsLastTabIsInIt() throws {
        let place = TabManager.newTabPlace
        defer { TabManager.newTabPlace = place }
        TabManager.newTabPlace = .next
        try window { manager, t in
            let id = try #require(manager.makeGroup(with: [t[0], t[1]], name: "G"))
            let opened = manager.newTab(url: nil, spaceID: space, select: false, opener: t[1])
            #expect(order(manager)[2] == opened.id)
            #expect(opened.groupID == id)
            // Opened from an outside tab next to it: not in the group.
            let other = manager.newTab(url: nil, spaceID: space, select: false, opener: t[4])
            #expect(other.groupID == nil)
        }
    }

    @Test func foldingAndRenaming() throws {
        try window { manager, t in
            let id = try #require(manager.makeGroup(with: [t[2]], name: "G"))
            manager.setGroupOpen(id, false)
            #expect(manager.group(id)?.isOpen == false)
            manager.renameGroup(id, to: "  Work ")
            #expect(manager.group(id)?.name == "Work")
            manager.renameGroup(id, to: " ")
            #expect(manager.group(id)?.name == "Work")
        }
    }

    @Test func aGroupWithNoTabsGoesAndComesBackWithThem() throws {
        try window { manager, t in
            let id = try #require(manager.makeGroup(with: [t[1], t[2]], name: "Trip"))
            manager.setGroupOpen(id, false)
            let closed = manager.close([t[1], t[2]])
            #expect(manager.group(id) == nil)
            #expect(manager.groups(in: space).isEmpty)
            // Undo Close Tabs restores each tab and the group with its name and collapse state.
            manager.together { for tab in closed.reversed() { manager.reopenClosedTab(tab, select: false) } }
            #expect(manager.group(id)?.name == "Trip")
            #expect(manager.group(id)?.isOpen == false)
            #expect(manager.tabs(inGroup: id).map(\.displayTitle) == ["1", "2"])
            #expect(manager.tabs(in: space).map(\.displayTitle) == ["0", "1", "2", "3", "4"])
        }
    }

    @Test func ungroupingLeavesTheTabsWhereTheyAre() throws {
        try window { manager, t in
            let id = try #require(manager.makeGroup(with: [t[1], t[2]], name: "G"))
            manager.ungroup(id)
            #expect(manager.group(id) == nil)
            #expect(order(manager) == t.map(\.id))
            #expect(t.allSatisfy { $0.groupID == nil })
            // Deleted: reopening one of its tabs doesn't restore it.
            manager.close(t[1])
            let back = manager.reopenClosedTab(select: false)
            #expect(back?.groupID == nil)
        }
    }

    @Test func undoPutsTheGroupsBack() throws {
        try window { manager, t in
            let before = manager.arrangement
            let id = try #require(manager.makeGroup(with: [t[3], t[4]], name: "G"))
            let after = manager.arrangement
            #expect(!before.isSame(as: after))
            manager.restore(before, undoing: after)
            #expect(manager.group(id) == nil)
            #expect(order(manager) == t.map(\.id))
            // And again.
            manager.restore(after, undoing: before)
            #expect(manager.tabs(inGroup: id).map(\.id) == [t[3].id, t[4].id])
            // Renames are undoable.
            let named = manager.arrangement
            manager.renameGroup(id, to: "H")
            #expect(!named.isSame(as: manager.arrangement))
        }
    }

    @Test func aGroupMovesWhole() throws {
        try window { manager, t in
            let id = try #require(manager.makeGroup(with: [t[0], t[1]], name: "G"))
            manager.moveGroup(id, to: 2)
            #expect(order(manager) == [t[2], t[3], t[0], t[1], t[4]].map(\.id))
            #expect(manager.tabs(inGroup: id).count == 2)
        }
    }

    @Test func aTabMovedToAnotherSpaceLeavesItsGroup() throws {
        guard Library.shared.spaces.count > 1 else { return }
        let other = Library.shared.spaces[1].id
        try window { manager, t in
            let id = try #require(manager.makeGroup(with: [t[0], t[1]], name: "G"))
            manager.moveTabToSpace(t[1], spaceID: other)
            #expect(t[1].groupID == nil)
            #expect(manager.tabs(inGroup: id).map(\.id) == [t[0].id])
            manager.moveTabToSpace(t[0], spaceID: other)
            #expect(manager.group(id) == nil)
        }
    }

    @Test func groupsComeBackWithTheSession() throws {
        let group = TabGroup(name: "Saved", isOpen: false)
        var tab = SessionState.TabState(id: UUID(), url: URL(string: "https://example.com"), title: "x", lastActivated: Date(), createdAt: Date())
        tab.groupID = group.id
        let window = SessionState.WindowState(frame: [0, 0, 800, 600], sidebarVisible: true, sidebarWidth: 240, currentSpaceID: space,
                                              spaces: [SessionState.SpaceTabs(spaceID: space, tabs: [tab], selectedTabID: nil)],
                                              bookmarkTabs: [], isFullScreen: nil, splits: nil, tabGroups: [group])
        let data = try JSONEncoder().encode(SessionState(windows: [window]))
        let read = try JSONDecoder().decode(SessionState.self, from: data)
        #expect(read.windows[0].tabGroups == [group])
        #expect(read.windows[0].spaces[0].tabs[0].groupID == group.id)
        // Restored like at launch: groups first, then tabs.
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        manager.restoreGroups(read.windows[0].tabGroups ?? [])
        let restored = Tab(id: tab.id, url: tab.url, title: tab.title, spaceID: space)
        read.windows[0].spaces[0].tabs[0].apply(to: restored)
        manager.adopt([restored], in: space)
        manager.structureChanged()
        #expect(manager.group(group.id) == group)
        #expect(manager.tabs(inGroup: group.id).map(\.id) == [restored.id])
        // Pre-group sessions have none.
        let old = #"{"windows":[{"frame":[0,0,1,1],"sidebarVisible":true,"sidebarWidth":240,"currentSpaceID":"\#(space.uuidString)","spaces":[],"bookmarkTabs":[]}]}"#
        #expect(try JSONDecoder().decode(SessionState.self, from: Data(old.utf8)).windows[0].tabGroups == nil)
    }
}

/// Which tab shows after closing the one you're on (#412), as in Chrome.
@MainActor @Suite(.serialized) struct TabCloseSelectionTests {
    private var space: UUID { Library.shared.spaces[0].id }

    /// A window with tabs 0–4, links opening next to the tab they came from.
    private func window(_ body: (TabManager, [Tab]) throws -> Void) rethrows {
        let place = TabManager.newTabPlace, nests = TabManager.nestsOpenedLinks
        TabManager.newTabPlace = .next
        TabManager.nestsOpenedLinks = false
        defer { TabManager.newTabPlace = place; TabManager.nestsOpenedLinks = nests }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<5).map { Tab(url: nil, title: "\($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        try body(manager, tabs)
    }

    @Test func closingGoesToTheTabBelowNotTheOneYouWereOnBefore() {
        window { manager, t in
            manager.select(t[4])
            manager.select(t[2])
            manager.close(t[2])
            #expect(manager.selectedTab === t[3])
            // The last one goes up.
            manager.select(t[4])
            manager.close(t[4])
            #expect(manager.selectedTab === t[3])
        }
    }

    @Test func closingAfterSwitchingBackSkipsASleepingNeighbor() throws {
        try window { manager, t in
            t[3].ensureWebView()
            t[3].suspend(because: "test", chosen: true)
            try #require(t[3].isAsleep)
            manager.select(t[2])
            manager.select(t[0])
            manager.select(t[2])
            manager.close(t[2])
            #expect(manager.selectedTab === t[0])
            #expect(t[3].isAsleep)
        }
    }

    @Test func closingDoesNotWakeASleepingSplitPartner() throws {
        try window { manager, t in
            manager.makeSplit(t[3], with: t[4])
            t[3].ensureWebView()
            manager.select(t[0])
            manager.select(t[2])
            t[4].suspend(because: "test", chosen: true)
            try #require(t[4].isAsleep && t[3].isLoaded)
            manager.close(t[2])
            #expect(manager.selectedTab === t[0])
            #expect(t[4].isAsleep)
        }
    }

    @Test func closingStillUsesTheNeighborWhenNoOtherPageIsAwake() throws {
        try window { manager, t in
            manager.select(t[3])
            manager.select(t[2])
            t[3].suspend(because: "test", chosen: true)
            try #require(t[3].isAsleep)
            manager.close(t[2])
            #expect(manager.selectedTab === t[3])
        }
    }

    @Test func aNewTabClosesBackToTheTabYouWereOn() {
        window { manager, t in
            manager.select(t[1])
            let opened = manager.newTab(url: nil, spaceID: space, select: true)
            manager.close(opened)
            #expect(manager.selectedTab === t[1])
            // Switched away and back first: an ordinary close, to the tab below.
            manager.select(t[3])
            let again = manager.newTab(url: nil, spaceID: space, select: true)
            manager.select(t[0])
            manager.select(again)
            let index = manager.tabs(in: space).firstIndex { $0 === again } ?? 0
            manager.close(again)
            let list = manager.tabs(in: space)
            #expect(manager.selectedTab === list[min(index, list.count - 1)])
        }
    }

    /// ⇧⌘T is no switch of yours either: closed one after another, a pinned page and a tab it brought back over a new
    /// tab lead back to that tab, then to the one you were on.
    @Test func reopenedTabsKeepWhereTheNewTabBeforeThemCameFrom() throws {
        let library = Library.shared.snapshot
        defer { Library.shared.restore(library) }
        try window { manager, t in
            manager.select(t[1])
            manager.close(t[4])
            manager.bookmarkTab(t[3])
            manager.close(t[3])
            let opened = manager.newTab(url: nil, spaceID: space, select: true)
            let page = try #require(manager.reopenClosedTab())
            #expect(page.bookmarkID != nil && manager.selectedTab === page)
            let tab = try #require(manager.reopenClosedTab())
            #expect(tab.bookmarkID == nil && manager.selectedTab === tab)
            manager.close(tab)
            #expect(manager.selectedTab === page)
            manager.close(page)
            #expect(manager.selectedTab === opened)
            manager.close(opened)
            #expect(manager.selectedTab === t[1])
        }
    }

    /// Closing the half of a split you're in keeps only as many closed tabs as closing any other tab does.
    @Test func closingASplitsHalfKeepsToTheClosedTabLimit() {
        window { manager, t in
            for _ in 0..<60 {
                let half = manager.newTab(url: nil, spaceID: space, select: false)
                manager.makeSplit(t[0], with: half)
                manager.select(half)
                manager.close(half)
                #expect(manager.selectedTab === t[0])
            }
            #expect(manager.closedTabRecords.count == 50)
        }
    }

    @Test func aLinkOpenedInFrontClosesBackToItsPage() {
        window { manager, t in
            manager.select(t[1])
            let opened = manager.newTab(url: nil, spaceID: space, select: true, opener: t[1])
            manager.close(opened)
            #expect(manager.selectedTab === t[1])
        }
    }

    @Test func linksOpenedBehindKeepTheirOrderAndCloseToTheNextOne() {
        window { manager, t in
            manager.select(t[1])
            let links = (0..<3).map { _ in manager.newTab(url: nil, spaceID: space, select: false, opener: t[1]) }
            #expect(Array(manager.tabs(in: space)[2...4]).map(\.id) == links.map(\.id))
            // Opened in front after them: closing it goes to the last link the page opened, then up the row.
            let front = manager.newTab(url: nil, spaceID: space, select: true, opener: t[1])
            manager.close(front)
            #expect(manager.selectedTab === links[2])
        }
    }

    /// A link opened in front from a page of a split takes that page's pane. Closed after clicking into the other page
    /// and back, it gives the pane back and you're on the page it came from, the split still on screen.
    @Test func aLinksPageInASplitClosesBackToTheSplit() {
        window { manager, t in
            manager.makeSplit(t[0], with: t[1])
            let link = manager.newTab(url: nil, spaceID: space, select: true, opener: t[1])
            #expect(manager.panes(of: link).map(\.id) == [t[0].id, link.id])
            manager.select(t[0])
            manager.select(link)
            manager.close(link)
            #expect(link.isClosed)
            #expect(manager.selectedTab === t[1])
            #expect(manager.panes(of: t[1]).map(\.id) == [t[0].id, t[1].id])
        }
    }

    /// From a pinned page or a favorite they go in at the top of the tabs, in the order they were opened; so do the
    /// tabs an extension opens behind while it's the page you're on.
    @Test func linksOpenedBehindFromAPinnedPageOrFavoriteKeepTheirOrder() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        try window { manager, _ in
            let pinned = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/links/pinned")!, title: "Pinned", to: space))
            let favorite = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/links/favorite")!, title: "Favorite",
                                                      in: Library.shared.profileID(ofSpace: space))
            for mark in [pinned, favorite] {
                let already = manager.tabs(in: space).map(\.id)
                manager.openBookmark(mark)
                let page = try #require(manager.bookmarkTab(for: mark.id))
                let links = (0..<3).map { _ in manager.newTab(url: nil, spaceID: space, select: false, opener: page).id }
                #expect(manager.tabs(in: space).map(\.id) == links + already, "\(mark.title)")
                let others = (0..<3).map { _ in manager.newTab(url: nil, spaceID: space, select: false).id }
                #expect(manager.tabs(in: space).map(\.id) == others + links + already, "\(mark.title)")
            }
        }
    }

    @Test func switchingTabsYourselfForgetsTheOpener() {
        window { manager, t in
            manager.select(t[1])
            let links = (0..<3).map { _ in manager.newTab(url: nil, spaceID: space, select: false, opener: t[1]) }
            // Reading the results one by one: each ⌘W lands on the next, not back on the page they came from.
            manager.select(links[0])
            manager.close(links[0])
            #expect(manager.selectedTab === links[1])
            manager.close(links[1])
            #expect(manager.selectedTab === links[2])
            // Opened in front, then left and come back to: it closes to the tab below, not its page.
            let opened = manager.newTab(url: nil, spaceID: space, select: true, opener: t[0])
            manager.select(t[4])
            manager.select(opened)
            manager.close(opened)
            #expect(manager.selectedTab === t[1])
        }
    }

    @Test func aTabInAShutGroupBelowIsPassedOver() throws {
        try window { manager, t in
            let id = try #require(manager.makeGroup(with: [t[3], t[4]], name: "G"))
            manager.setGroupOpen(id, false)
            manager.select(t[2])
            manager.close(t[2])
            #expect(manager.selectedTab === t[1])
        }
    }

    /// A window over a manager of its own, with the library put back afterwards.
    private func inWindow(_ titles: [String], _ body: (BrowserWindowController, [Tab]) throws -> Void) rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = titles.map { Tab(url: nil, title: $0, spaceID: space) }
        manager.adopt(tabs, in: space)
        if let first = tabs.first { manager.select(first) }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        try body(controller, tabs)
    }

    /// ⌘W on a pinned page or a favorite unloads it and keeps it; opened again, it's a fresh page at its saved address.
    @Test func closingAPinnedPageOrFavoriteUnloadsItAndKeepsIt() throws {
        try inWindow(["Tab"]) { controller, tabs in
            let manager = controller.tabManager
            let pinned = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/close/pinned")!, title: "Pinned", to: space))
            let favorite = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/close/favorite")!, title: "Favorite",
                                                      in: Library.shared.profileID(ofSpace: space))
            for mark in [pinned, favorite] {
                manager.openBookmark(mark)
                let page = try #require(manager.bookmarkTab(for: mark.id))
                #expect(manager.selectedTab === page)
                controller.closeTab(nil)
                #expect(page.isClosed, "\(mark.title)")
                #expect(manager.bookmarkTab(for: mark.id) == nil, "\(mark.title)")
                #expect(Library.shared.bookmark(mark.id) != nil, "\(mark.title)")
                #expect(manager.tabs(in: space).map(\.id) == [tabs[0].id])
                manager.openBookmark(mark)
                let again = try #require(manager.bookmarkTab(for: mark.id))
                #expect(again !== page)
                #expect(again.url == mark.url)
                controller.closeTab(nil)
            }
        }
    }

    /// What the sidebar lists once it has caught up: pinned rows and favorite tiles by title.
    private func sidebarShows(_ controller: BrowserWindowController) -> [String] {
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        controller.sidebar.layoutSubtreeIfNeeded()
        let pins = controller.sidebar.list.debugItems.compactMap { item -> String? in
            guard case .bookmark(let id) = item else { return nil }
            return Library.shared.bookmark(id).map { "pin:" + $0.title }
        }
        return pins + controller.sidebar.favorites.debugTiles().map(\.0)
    }

    /// ⌘W or the row's × on a pinned page or favorite, selected or not, with other tabs or none: the sidebar keeps it.
    @Test func aClosedPinnedPageOrFavoriteStaysInTheSidebar() throws {
        for others in [["Tab"], []] {
            try inWindow(others) { controller, tabs in
                let manager = controller.tabManager
                let pinned = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/stays/pinned")!, title: "Pinned", to: space))
                let favorite = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/stays/favorite")!, title: "Favorite",
                                                          in: Library.shared.profileID(ofSpace: space))
                let both = ["pin:Pinned", "fav:Favorite"]
                #expect(both.allSatisfy(sidebarShows(controller).contains))
                for mark in [pinned, favorite] {
                    for selected in [true, false] where selected || !tabs.isEmpty {
                        manager.openBookmark(mark)
                        let page = try #require(manager.bookmarkTab(for: mark.id))
                        if selected { controller.closeTab(nil) } else { manager.select(tabs[0]); controller.listClose(page) }
                        #expect(page.isClosed)
                        let shown = sidebarShows(controller)
                        #expect(both.allSatisfy(shown.contains), "\(mark.title) selected=\(selected) others=\(others.count): \(shown)")
                    }
                }
            }
        }
    }

    /// A pinned page in an open folder or in a pinned split, closed with ⌘W: its row stays.
    @Test func aClosedPinnedPageInAFolderOrSplitStaysInTheSidebar() throws {
        try inWindow(["Tab"]) { controller, _ in
            let manager = controller.tabManager
            let filed = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/stays/filed")!, title: "Filed", to: space))
            let folder = try #require(Library.shared.addFolder(named: "Folder", with: [filed.id], in: space))
            Library.shared.setFolderOpen(folder.id, true)
            manager.openBookmark(filed)
            controller.closeTab(nil)
            #expect(sidebarShows(controller).contains("pin:Filed"))
            let left = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/stays/left")!, title: "Left", to: space))
            let right = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/stays/right")!, title: "Right", to: space))
            controller.dropOnMiddle(.pinned(right.id), onto: .pinned(left.id), onRight: true)
            #expect(Library.shared.pinnedSplit(containing: left.id) != nil)
            let page = try #require(manager.bookmarkTab(for: left.id))
            manager.select(page)
            controller.closeTab(nil)
            #expect(sidebarShows(controller).contains("pin:Left"))
            #expect(Library.shared.pinnedSplit(containing: left.id) != nil)
        }
    }

    /// ⌘T then ⌘W from a pinned page, a favorite, a pin in a folder or a page in a split goes back to that page,
    /// not to a regular tab.
    @Test func aNewTabClosesBackToThePinOrFavoriteYouWereOn() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            let pinned = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/back/pinned")!, title: "Pinned", to: space))
            let favorite = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/back/favorite")!, title: "Favorite",
                                                      in: Library.shared.profileID(ofSpace: space))
            let filed = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/back/filed")!, title: "Filed", to: space))
            let folder = try #require(Library.shared.addFolder(named: "Folder", with: [filed.id], in: space))
            Library.shared.setFolderOpen(folder.id, true)
            for mark in [pinned, favorite, filed] {
                manager.select(tabs[2])
                manager.openBookmark(mark)
                let page = try #require(manager.bookmarkTab(for: mark.id))
                #expect(manager.selectedTab === page)
                let opened = manager.newTab(url: nil, spaceID: space, select: true)
                controller.closeTab(nil)
                #expect(opened.isClosed)
                #expect(manager.selectedTab === page, "\(mark.title): \(manager.selectedTab?.title ?? "none")")
            }
            // A pinned split: back to the half you were on.
            let left = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/back/left")!, title: "Left", to: space))
            let right = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/back/right")!, title: "Right", to: space))
            controller.dropOnMiddle(.pinned(right.id), onto: .pinned(left.id), onRight: true)
            let half = try #require(manager.bookmarkTab(for: right.id))
            manager.select(tabs[2])
            manager.select(half)
            let opened = manager.newTab(url: nil, spaceID: space, select: true)
            controller.closeTab(nil)
            #expect(opened.isClosed)
            #expect(manager.selectedTab === half)
            // A split of regular tabs: back to the half you were on.
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[2])
            manager.select(tabs[1])
            let again = manager.newTab(url: nil, spaceID: space, select: true)
            controller.closeTab(nil)
            #expect(again.isClosed)
            #expect(manager.selectedTab === tabs[1])
        }
    }

    /// The tab beside a pinned page moved to another space leaves alone: the pinned page stays on screen, whichever of
    /// the two you were on.
    @Test(arguments: [true, false]) func movingTheTabBesideAPinnedPageKeepsThatPageOnScreen(onThePinnedPage: Bool) throws {
        try inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            let other = Library.shared.addSpace(name: "Other").id
            let pinned = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/move/beside")!, title: "Pinned", to: space))
            manager.openBookmark(pinned)
            let page = try #require(manager.bookmarkTab(for: pinned.id))
            manager.makeSplit(page, with: tabs[1])
            if onThePinnedPage { manager.select(page) }
            manager.moveTabToSpace(tabs[1], spaceID: other)
            #expect(manager.tabs(in: other).map(\.id) == [tabs[1].id])
            #expect(manager.currentSpaceID == space)
            #expect(manager.selectedTab === page)
            #expect(manager.panes(of: page).count == 1)
        }
    }

    /// A favorite open here and removed in another window or on another Mac stays as a tab of its space like any other:
    /// picked from another space it takes you back to its own, and ⌘W closes it.
    @Test func aFavoriteRemovedElsewhereIsATabLikeAnyOther() throws {
        try inWindow(["A"]) { controller, tabs in
            let manager = controller.tabManager
            let other = Library.shared.addSpace(name: "Other").id
            let favorite = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/removed/favorite")!, title: "Favorite",
                                                      in: Library.shared.profileID(ofSpace: space))
            manager.openBookmark(favorite)
            let page = try #require(manager.bookmarkTab(for: favorite.id))
            Library.shared.removeBookmark(favorite.id)
            #expect(manager.tabs(in: space).contains { $0 === page })
            #expect(page.bookmarkID == nil && !page.isFavorite)
            manager.switchToSpace(other)
            manager.select(page)
            #expect(manager.currentSpaceID == space && page.spaceID == space)
            controller.closeTab(nil)
            #expect(page.isClosed)
            #expect(manager.tabs(in: space).map(\.id) == [tabs[0].id])
        }
    }

    /// What happens to a tab after the pin its page was in left the library.
    enum SinceThePinLeft: String, CaseIterable, Sendable { case nothing, moved, nested, grouped, split }

    /// A pinned page and a favorite open in two windows, taken out in one and put back with ⌘Z: the page the other window
    /// kept as a tab goes back in it, unless that tab was moved, nested, grouped or split since. That one stays a tab,
    /// loose again and the library changed later too.
    @Test(arguments: SinceThePinLeft.allCases) func aPinPutBackTakesItsPageBackInTheOtherWindow(since: SinceThePinLeft) throws {
        try inWindow(["A"]) { controller, _ in
            let there = TabManager(spaceID: space), stays = since != .nothing
            defer { there.invalidate() }
            let other = Tab(url: nil, title: "X", spaceID: space)
            there.adopt([other], in: space)
            let pinned = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/back/pinned")!, title: "Pinned", to: space))
            let favorite = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/back/favorite")!, title: "Favorite",
                                                      in: Library.shared.profileID(ofSpace: space))
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            defer { undo.groupsByEvent = true }
            for mark in [pinned, favorite] {
                controller.tabManager.openBookmark(mark)
                there.openBookmark(mark)
                let page = try #require(there.bookmarkTab(for: mark.id))
                undo.beginUndoGrouping()
                controller.removeKept(.pinned(mark.id))
                undo.endUndoGrouping()
                #expect(there.currentTabs.first === page && page.bookmarkID == nil, "\(mark.title)")
                switch since {
                case .nothing: break
                case .moved: there.move(page, to: 1)
                case .nested:
                    there.move(other, to: 0)
                    #expect(there.nest(page, deeper: true), "\(mark.title)")
                case .grouped: there.makeGroup(with: [page], name: "Group")
                case .split: there.makeSplit(other, with: page)
                }
                undo.undo()
                #expect(controller.tabManager.bookmarkTab(for: mark.id) != nil, "\(mark.title)")
                #expect(there.bookmarkTab(for: mark.id) === (stays ? nil : page), "\(mark.title)")
                #expect(there.currentTabs.contains(where: { $0 === page }) == stays, "\(mark.title)")
                #expect(there.selectedTab === page && page.isFavorite == (!stays && mark.id == favorite.id), "\(mark.title)")
                switch since {
                case .nothing, .moved: break
                case .nested: there.nest(page, deeper: false)
                case .grouped: there.setGroup(of: page, to: nil)
                case .split: there.unsplit(page)
                }
                #expect(page.parentID == nil && page.groupID == nil && (!stays || there.split(for: page) == nil), "\(mark.title)")
                Library.shared.addFolder(named: "Later", with: [], in: space)
                #expect(there.bookmarkTab(for: mark.id) === (stays ? nil : page), "\(mark.title), later")
            }
        }
    }

    enum SinceThePinnedSplitLeft: String, CaseIterable, Sendable { case nothing, moved, swapped }

    /// The same with a pinned split: both pages go back in it, still side by side, or both stay tabs if it was moved or
    /// they traded places since.
    @Test(arguments: SinceThePinnedSplitLeft.allCases) func aPinnedSplitPutBackIsWholeInTheOtherWindow(since: SinceThePinnedSplitLeft) throws {
        try inWindow(["A"]) { controller, _ in
            let there = TabManager(spaceID: space)
            defer { there.invalidate() }
            let marks = try ["a", "b"].map { try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/back/\($0)")!, title: $0, to: space)) }
            let layout = try #require(TabManager.SplitPair(ids: marks.map(\.id), shape: TileShape(regions: [.left, .right], column: 0.5)))
            Library.shared.addPinnedSplits([PinnedSplit(layout: layout)], in: space)
            there.openBookmark(marks[0])
            let pages = try marks.map { try #require(there.bookmarkTab(for: $0.id)) }
            controller.removeKept(.pinned(marks[0].id))
            #expect(there.currentTabs.count == 2 && there.split(for: pages[0])?.ids == pages.map(\.id))
            switch since {
            case .nothing: break
            case .moved: there.move(pages[0], to: 1)
            case .swapped: there.swapSplit(for: pages[0])
            }
            controller.sidebarUndo.undo()
            if since == .swapped { there.swapSplit(for: pages[0]) }
            Library.shared.addFolder(named: "Later", with: [], in: space)
            #expect(there.currentTabs.count == (since == .nothing ? 0 : 2) && there.split(for: pages[0])?.ids == pages.map(\.id))
            #expect(zip(marks, pages).allSatisfy { there.bookmarkTab(for: $0.id) === (since == .nothing ? $1 : nil) })
        }
    }

    /// Move to Space on the pinned page you're on: the window stays in the space and goes on as when the page closes, to
    /// the tab beside it, else the page you were on before. One ⌘Z brings it back in front.
    @Test(arguments: [true, false]) func movingThePinnedPageYouAreOnToAnotherSpaceGoesOnAsClosingItDoes(besideATab: Bool) throws {
        try inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            let other = Library.shared.addSpace(name: "Other").id
            let pinned = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/move/pinned")!, title: "Pinned", to: space))
            manager.openBookmark(pinned)
            let page = try #require(manager.bookmarkTab(for: pinned.id))
            if besideATab { manager.makeSplit(page, with: tabs[2]) }
            manager.select(tabs[1])
            manager.select(page)
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            defer { undo.groupsByEvent = true }
            undo.beginUndoGrouping()
            controller.moveToSpace(.pinned(pinned.id), with: [], to: other)
            undo.endUndoGrouping()
            #expect(page.spaceID == other && !page.isClosed)
            #expect(manager.currentSpaceID == space)
            #expect(manager.selectedTab === (besideATab ? tabs[2] : tabs[1]))
            #expect(manager.panes(of: page).count == 1)
            undo.undo()
            #expect(page.spaceID == space)
            #expect(manager.selectedTab === page)
            #expect(manager.panes(of: page).count == (besideATab ? 2 : 1))
        }
    }

    /// Move to Space in a pinned page's menu and in a group's says where it went, with Undo, as a tab's does. Dropped on
    /// a space's dot, it says nothing.
    @Test func movingAPinnedPageOrAGroupFromItsMenuSaysWhere() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            let other = Library.shared.addSpace(name: "Other").id
            let group = try #require(manager.makeGroup(with: [tabs[0], tabs[1]], name: "Two"))
            let pinned = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/move/said")!, title: "Said", to: space))
            func toasts() -> [String] { controller.root.overlay.subviews.compactMap { ($0 as? ToastView)?.label.stringValue } }
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            defer { undo.groupsByEvent = true }
            func step(_ change: () -> Void) {
                undo.beginUndoGrouping()
                change()
                undo.endUndoGrouping()
            }
            step { controller.listMoveGroup(group, to: Int.max, in: other) }
            #expect(tabs[0].spaceID == other && toasts().isEmpty)
            undo.undo()
            step { controller.moveGroupToSpace(group, to: other) }
            #expect(tabs[0].spaceID == other && tabs[1].spaceID == other && toasts() == ["Moved to Other"])
            #expect(undo.undoActionName == "Move to Space")
            undo.undo()
            #expect(tabs[0].spaceID == space)
            for toast in controller.root.overlay.subviews where toast is ToastView { toast.removeFromSuperview() }
            step { controller.moveToSpace(.pinned(pinned.id), with: [], to: other) }
            #expect(Library.shared.spaceID(ofBookmark: pinned.id) == other && toasts() == ["Moved to Other"])
            #expect(undo.undoActionName == "Move to Space")
            undo.undo()
            #expect(Library.shared.spaceID(ofBookmark: pinned.id) == space)
        }
    }

    /// Remove from Split View on a split you aren't on leaves you where you are; on the one on screen, the rest of it
    /// stays there.
    @Test func removingFromASplitBehindKeepsThePageYouAreOn() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[2])
            controller.leaveSplit(.tab(tabs[0].id))
            #expect(manager.split(for: tabs[0]) == nil && manager.selectedTab === tabs[2])
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[0])
            controller.leaveSplit(.tab(tabs[0].id))
            #expect(manager.split(for: tabs[0]) == nil && manager.selectedTab === tabs[1])
        }
    }

    /// The tab a space was on, closed or moved away while you're in another space (by sync, an extension, an AI app, a
    /// drag, or a favorite closed there): the space goes on to its most recent tab, not the empty page.
    @Test func aSpaceWhoseTabLeftWhileYouWereElsewhereShowsItsMostRecent() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            let other = Library.shared.addSpace(name: "Other").id
            manager.select(tabs[2])
            manager.select(tabs[1])
            manager.switchToSpace(other)
            manager.close(tabs[1])
            #expect(manager.currentSpaceID == other && manager.selectedTab == nil)
            #expect(manager.selectedTab(in: space) === tabs[2])
            // A favorite chosen in both spaces, closed in the other one.
            manager.switchToSpace(space)
            let favorite = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/elsewhere/favorite")!, title: "Favorite",
                                                      in: Library.shared.profileID(ofSpace: space))
            manager.openBookmark(favorite)
            manager.switchToSpace(other)
            manager.openBookmark(favorite)
            controller.closeTab(nil)
            #expect(manager.currentSpaceID == other && manager.selectedTab == nil)
            #expect(manager.selectedTab(in: space) === tabs[2])
            // Carried by a drag to the space it opened.
            manager.moveTabToSpace(tabs[2], spaceID: other)
            #expect(manager.selectedTab(in: space) === tabs[0])
            manager.switchToSpace(space)
            #expect(manager.selectedTab === tabs[0])
        }
    }

    /// A favorite chosen in two spaces belongs to the one you're in, however you got there: ⌘T then ⌘W comes back to
    /// it, and ⌘W on it stays in the space.
    @Test(arguments: [true, false]) func aFavoriteUsedInTwoSpacesClosesInTheSpaceYouAreIn(byDrag: Bool) throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager
            let other = Library.shared.addSpace(name: "Other").id
            manager.adopt([Tab(url: nil, title: "C", spaceID: other)], in: other)
            let favorite = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/two/favorite")!, title: "Favorite",
                                                      in: Library.shared.profileID(ofSpace: space))
            manager.openBookmark(favorite)
            let page = try #require(manager.bookmarkTab(for: favorite.id))
            manager.switchToSpace(other)
            manager.openBookmark(favorite)
            #expect(manager.currentSpaceID == other && page.spaceID == other)
            // Back by a switch, or by a drag that opened the space and was dropped in it.
            if byDrag {
                manager.showSpaceKeepingPage(space)
                controller.listDropFinished()
            } else {
                manager.switchToSpace(space)
            }
            #expect(manager.selectedTab === page && page.spaceID == space)
            let opened = manager.newTab(url: nil, spaceID: space, select: true)
            controller.closeTab(nil)
            #expect(opened.isClosed)
            #expect(manager.selectedTab === page)
            controller.closeTab(nil)
            #expect(page.isClosed)
            #expect(manager.currentSpaceID == space)
            #expect(manager.selectedTab === tabs[0])
        }
    }

    /// ⌘Z of a change made in another space leaves the favorite you're on in the space you're in: ⌘W on it stays there.
    @Test func undoLeavesTheFavoriteYouAreOnInTheSpace() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager
            let other = Library.shared.addSpace(name: "Other").id
            let favorite = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/two/undo")!, title: "Favorite",
                                                      in: Library.shared.profileID(ofSpace: space))
            manager.openBookmark(favorite)
            let page = try #require(manager.bookmarkTab(for: favorite.id))
            let before = manager.arrangement
            manager.move(tabs[1], to: 0)
            let after = manager.arrangement
            manager.switchToSpace(other)
            manager.openBookmark(favorite)
            manager.restore(before, undoing: after)
            #expect(manager.tabs(in: space).map(\.id) == tabs.map(\.id))
            #expect(manager.currentSpaceID == other && manager.selectedTab === page)
            controller.closeTab(nil)
            #expect(page.isClosed && manager.currentSpaceID == other)
        }
    }

    /// A split kept in Favorites, opened in another space than it was open in, stays side by side there when the library
    /// changes.
    @Test func aSplitFavoriteStaysWholeInAnotherSpace() throws {
        try inWindow(["A"]) { controller, _ in
            let manager = controller.tabManager
            let other = Library.shared.addSpace(name: "Other").id
            let marks = ["left", "right"].map { Bookmark(url: URL(string: "http://127.0.0.1:9/two/split/\($0)")!, title: $0) }
            Library.shared.addFavoriteSplit(marks, as: PinnedSplit(left: marks[0].id, right: marks[1].id), in: Library.shared.profileID(ofSpace: space))
            manager.openBookmark(marks[0])
            let page = try #require(manager.bookmarkTab(for: marks[0].id))
            let pair = manager.panes(of: page).map(\.id)
            #expect(pair.count == 2)
            manager.switchToSpace(other)
            manager.openBookmark(marks[0])
            Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/two/pinned")!, title: "Pinned", to: other)
            #expect(manager.selectedTab === page && manager.panes(of: page).map(\.id) == pair)
        }
    }

    /// A favorite shown beside a tab of one space comes alone to another space, whether that space already had it chosen or
    /// it's clicked there, and is beside the tab again back in the tab's space, whichever of the two you were on.
    @Test(arguments: [true, false]) func aFavoriteBesideATabComesAloneToAnotherSpace(clicked: Bool) throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager
            let other = Library.shared.addSpace(name: "Other").id
            let favorite = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/two/pair")!, title: "Favorite",
                                                      in: Library.shared.profileID(ofSpace: space))
            if !clicked {
                manager.switchToSpace(other)
                manager.openBookmark(favorite)
                manager.switchToSpace(space)
            }
            manager.openBookmark(favorite)
            let page = try #require(manager.bookmarkTab(for: favorite.id))
            manager.makeSplit(page, with: tabs[1])
            let pair = [page.id, tabs[1].id]
            #expect(manager.panes(of: page).map(\.id) == pair)
            for front in [page, tabs[1]] {
                manager.select(front)
                manager.switchToSpace(other)
                if clicked { manager.openBookmark(favorite) }
                #expect(manager.selectedTab === page && manager.panes(of: page).count == 1)
                #expect(manager.tabs(in: space).map(\.id) == tabs.map(\.id))
                // As a swipe shows them, before you're there.
                #expect(manager.split(for: page, in: space)?.ids == pair)
                Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/two/pinned")!, title: "Pinned", to: other)
                manager.switchToSpace(space)
                #expect(manager.selectedTab === front)
                #expect(manager.panes(of: page).map(\.id) == pair && manager.panes(of: tabs[1]).map(\.id) == pair)
            }
            // Closed in the other space, it's gone from beside the tab too.
            manager.switchToSpace(other)
            controller.closeTab(nil)
            #expect(page.isClosed && manager.currentSpaceID == other)
            manager.switchToSpace(space)
            #expect(manager.selectedTab === tabs[1] && manager.split(for: tabs[1]) == nil)
        }
    }

    /// A favorite put beside a tab here leaves the one it was beside in another space. The space of the tab it's beside,
    /// removed by a change elsewhere, leaves it on its own.
    @Test func aFavoriteIsBesideOneTabAtATime() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager
            let other = Library.shared.addSpace(name: "Other").id
            let elsewhere = Tab(url: nil, title: "C", spaceID: other)
            manager.adopt([elsewhere], in: other)
            let favorite = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/two/one")!, title: "Favorite",
                                                      in: Library.shared.profileID(ofSpace: space))
            manager.openBookmark(favorite)
            let page = try #require(manager.bookmarkTab(for: favorite.id))
            manager.makeSplit(page, with: tabs[1])
            manager.switchToSpace(other)
            manager.openBookmark(favorite)
            manager.makeSplit(page, with: elsewhere)
            #expect(manager.panes(of: page).map(\.id) == [page.id, elsewhere.id])
            manager.switchToSpace(space)
            #expect(manager.split(for: tabs[1]) == nil)
            manager.openBookmark(favorite)
            #expect(manager.panes(of: page).count == 1)
            Library.shared.removeSpace(other)
            #expect(elsewhere.isClosed && !page.isClosed)
            #expect(manager.selectedTab === page && manager.split(for: page) == nil)
        }
    }

    /// ⇧⌘T on a pinned page that was unpinned since it closed: back as a tab where a new tab opens, not at the top.
    @Test func aClosedPinUnpinnedSinceReopensWhereANewTabWould() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            let pinned = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/reopen/pinned")!, title: "Pinned", to: space))
            manager.openBookmark(pinned)
            controller.closeTab(nil)
            Library.shared.removeBookmark(pinned.id)
            manager.select(tabs[1])
            let back = try #require(manager.reopenClosedTab())
            #expect(back.bookmarkID == nil && back.url == pinned.url)
            #expect(manager.selectedTab === back)
            // Where a new tab from B goes, as Settings › Tabs places it, read rather than set.
            let at = try #require(manager.tabs(in: space).firstIndex { $0 === back })
            if TabManager.newTabPlace != .top { #expect(at != 0) }
            manager.close(back)
            manager.select(tabs[1])
            let probe = manager.newTab(url: nil, spaceID: space, select: true)
            #expect(manager.tabs(in: space).firstIndex { $0 === probe } == at)
        }
    }

    /// ⌘W on the space's last tab goes to the page you were on before it in the space; with none, the space is empty.
    @Test func closingTheLastTabGoesToTheSpacesRecentPageElseEmpty() throws {
        try inWindow(["Last"]) { controller, tabs in
            let manager = controller.tabManager
            let pinned = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/close/recent")!, title: "Recent", to: space))
            manager.openBookmark(pinned)
            let page = try #require(manager.bookmarkTab(for: pinned.id))
            manager.select(tabs[0])
            controller.closeTab(nil)
            #expect(manager.tabs(in: space).isEmpty)
            #expect(manager.selectedTab === page)
        }
        try inWindow(["Only"]) { controller, _ in
            let manager = controller.tabManager
            controller.closeTab(nil)
            #expect(manager.tabs(in: space).isEmpty)
            #expect(manager.selectedTab == nil)
            #expect(manager.currentSpaceID == space)
        }
    }
}

/// ⇧⌘T brings back the latest closed tab or window across the app (#411), never a private tab into an everyday window.
@MainActor @Suite(.serialized) struct ReopenLastClosedTests {
    private var space: UUID { Library.shared.spaces[0].id }

    private func manager(isPrivate: Bool = false) -> (TabManager, [Tab]) {
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
        let tabs = (0..<3).map { Tab(url: nil, title: "\($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        return (manager, tabs)
    }

    @Test func theLatestClosedComesBackFirst() {
        let early = Date(timeIntervalSince1970: 1), late = Date(timeIntervalSince1970: 2)
        #expect(WindowManager.lastClosed(tab: early, tabOfClosedWindow: nil, window: late) == .window)
        #expect(WindowManager.lastClosed(tab: late, tabOfClosedWindow: nil, window: early) == .tab)
        #expect(WindowManager.lastClosed(tab: early, tabOfClosedWindow: late, window: nil) == .tabOfClosedWindow)
        #expect(WindowManager.lastClosed(tab: late, tabOfClosedWindow: late, window: late) == .tab)
        #expect(WindowManager.lastClosed(tab: nil, tabOfClosedWindow: nil, window: nil) == nil)
    }

    @Test func aClosedTabComesBackIntoItsWindow() {
        let (manager, t) = manager()
        defer { manager.invalidate() }
        manager.close(t[1])
        manager.close(t[2])
        #expect(manager.lastClosedTab?.id == t[2].id)
        #expect(WindowManager.shared.canReopenLastClosed(from: manager))
        WindowManager.shared.reopenLastClosed(from: manager)
        #expect(manager.tabs(in: space).map(\.displayTitle) == ["0", "2"])
    }

    /// A tab or pinned page you muted comes back muted, its page too; one you didn't comes back with its sound.
    @Test func aMutedTabComesBackMuted() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (manager, t) = manager()
        defer { manager.invalidate() }
        manager.bookmarkTab(t[2])
        let heard = manager.newTab(url: nil, spaceID: space, select: false)
        for tab in t[1...] { tab.setMuted(true) }
        for tab in [heard, t[2], t[1]] { manager.close(tab) }
        for muted in [true, true, false] {
            let back = try #require(manager.reopenClosedTab())
            #expect(back.isMuted == muted)
            #expect(back.webView?.pageMutedState.map(WKWebView.isAudioMuted) == muted)
        }
    }

    /// A tab back with ⇧⌘T is told to its extensions, as a new tab is (#738).
    @available(macOS 15.4, *)
    @Test func aReopenedTabIsToldToItsExtensions() throws {
        let (manager, t) = manager()
        defer { manager.invalidate() }
        manager.close(t[1])
        #expect(t[1].toldTo == nil)
        let back = try #require(manager.reopenClosedTab())
        #expect(back.toldTo != nil && back.toldTo === back.extensionHost)
    }

    @Test func aPrivateTabNeverComesBackInAnEverydayWindow() {
        let (secret, s) = manager(isPrivate: true)
        defer { secret.invalidate() }
        let (everyday, _) = manager()
        defer { everyday.invalidate() }
        // Reopen also looks at everyday windows closed by earlier tests.
        WindowManager.shared.forgetClosedForTesting()
        #expect(!WindowManager.shared.canReopenLastClosed(from: everyday))
        secret.close(s[1])
        #expect(!WindowManager.shared.canReopenLastClosed(from: everyday))
        WindowManager.shared.reopenLastClosed(from: everyday)
        #expect(everyday.tabs(in: space).count == 3)
        // In its own private window it comes back.
        #expect(WindowManager.shared.canReopenLastClosed(from: secret))
        WindowManager.shared.reopenLastClosed(from: secret)
        #expect(secret.tabs(in: space).map(\.displayTitle) == ["0", "1", "2"])
    }

    @Test func aTabOfAClosedWindowComesBackOnItsOwn() throws {
        let (closing, t) = manager()
        let group = try #require(closing.makeGroup(with: [t[1], t[2]], name: "G"))
        closing.close(t[1])
        let record = try #require(closing.closedTabRecords.last)
        #expect(record.groupID == group)
        closing.invalidate()
        let (other, _) = manager()
        defer { other.invalidate() }
        let back = try #require(other.reopenFromClosedWindow(record))
        #expect(back.groupID == nil && back.parentID == nil && back.spaceID == space)
        #expect(other.tabs(in: space).count == 4)
        #expect(other.selectedTab === back)
    }

    /// ⌘W unloads a pinned page and keeps its row; ⇧⌘T loads it again there, at the page and history it had (#549).
    @Test func aClosedPinnedPageComesBackInItsPlace() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let history = Data([1, 2, 3])
        let later = URL(string: "https://example.com/pinned/later")!
        let tabs = [Tab(url: URL(string: "https://example.com/a")!, title: "A", spaceID: space),
                    Tab(url: later, title: "Pinned", spaceID: space, interactionState: history)]
        manager.adopt(tabs, in: space)
        manager.bookmarkTab(tabs[1], in: space)
        let mark = try #require(tabs[1].bookmarkID)
        let pinned = try #require(manager.bookmarkTab(for: mark))
        manager.close(pinned)
        #expect(manager.bookmarkTab(for: mark) == nil)
        let closed = try #require(manager.lastClosedTab)
        #expect(closed.bookmarkID == mark && closed.interactionState == history)
        #expect(WindowManager.shared.canReopenLastClosed(from: manager))
        WindowManager.shared.reopenLastClosed(from: manager)
        let back = try #require(manager.bookmarkTab(for: mark))
        #expect(back.url == later)
        #expect(manager.selectedTab === back)
        #expect(manager.tabs(in: space).map(\.displayTitle) == ["A"])
        // Closed again, then opened from its row: it's back, so ⇧⌘T has nothing of it left.
        manager.close(back)
        manager.openBookmark(try #require(Library.shared.bookmark(mark)))
        #expect(manager.lastClosedTab == nil)
    }
}
