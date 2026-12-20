import AppKit
import Foundation
import Testing
@testable import Zigzag

/// What a page carried over the page area does beside what's on screen, and which tabs ride in another's row.
@MainActor @Suite(.serialized) struct SplitDropTests {
    private let right = TabManager.DropSpot.area(.place(region: .right, regions: [.left]))

    private func withTabs(_ count: Int, _ body: (TabManager, [Tab], UUID) throws -> Void) rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<count).map { Tab(url: URL(string: "https://example.com/drop/\($0)")!, title: "T\($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        try body(manager, tabs, space)
    }

    /// Beside a page alone: two tabs split; a tab and a kept page, either way round, are only shown together, a
    /// favorite as a pinned page; two kept pages are a split kept where the one on screen is.
    @Test func whatOpensSideBySide() throws {
        try withTabs(2) { manager, tabs, space in
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/drop/pin")!, title: "Pin", to: space))
            let other = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/drop/other")!, title: "Other", to: space))
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/drop/fav")!, title: "Fav", in: Library.shared.profileID(ofSpace: space))
            #expect(manager.middleDrop(.tab(tabs[1].id), onto: .tab(tabs[0].id), at: right) == .pair(onRight: true))
            let stacked = TabManager.DropSpot.area(.place(region: .top, regions: [.bottom]))
            #expect(manager.middleDrop(.tab(tabs[1].id), onto: .tab(tabs[0].id), at: stacked) == .pair(onRight: false, stacked: true))
            for kept in [pin.id, favorite.id] {
                #expect(manager.middleDrop(.pinned(kept), onto: .tab(tabs[0].id), at: right) == .shown(.place(region: .right, regions: [.left])))
                #expect(manager.middleDrop(.tab(tabs[0].id), onto: .pinned(kept), at: right) == .shown(.place(region: .right, regions: [.left])))
                #expect(manager.middleDrop(.pinned(other.id), onto: .pinned(kept), at: right) == .pair(onRight: true))
            }
            // Shown, nothing kept changes.
            let snapshot = Library.shared.snapshot
            manager.dropOnMiddle(.pinned(favorite.id), onto: .tab(tabs[0].id), at: right)
            let live = try #require(manager.bookmarkTab(for: favorite.id))
            #expect(manager.split(for: tabs[0])?.ids == [tabs[0].id, live.id])
            #expect(Library.shared.snapshot == snapshot && tabs[0].bookmarkID == nil)
        }
    }

    /// A page of a split is never carried into another, and a split of tabs takes no kept page among its own.
    @Test func aSplitIsNeverBrokenByADrop() throws {
        try withTabs(3) { manager, tabs, space in
            manager.makeSplit(tabs[0], with: tabs[1])
            for spot in [right, .half(onRight: true), .half(onRight: false)] {
                #expect(manager.middleDrop(.tab(tabs[0].id), onto: .tab(tabs[2].id), at: spot) == nil)
                #expect(manager.middleDrop(.tab(tabs[1].id), onto: .tab(tabs[2].id), at: spot) == nil)
            }
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/drop/pin")!, title: "Pin", to: space))
            let third = try #require(TileShape.joining([.left, .right], onRight: true))
            #expect(manager.middleDrop(.pinned(pin.id), onto: .tab(tabs[0].id), at: .area(third)) == nil)
            #expect(manager.middleDrop(.tab(tabs[2].id), onto: .tab(tabs[0].id), at: .area(third)) == .grow(third))
            #expect(manager.split(for: tabs[0])?.ids == [tabs[0].id, tabs[1].id])
        }
    }

    /// A tab and a kept page shown together take no third page; a page of its own kind takes one's place.
    @Test func thePairOnScreenOnlyTakesNoThird() throws {
        try withTabs(2) { manager, tabs, space in
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/drop/pin")!, title: "Pin", to: space))
            let other = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/drop/other")!, title: "Other", to: space))
            manager.dropOnMiddle(.pinned(pin.id), onto: .tab(tabs[0].id), at: right)
            let third = try #require(TileShape.joining([.left, .right], onRight: true))
            for target in [TabManager.RowPage.tab(tabs[0].id), .pinned(pin.id)] {
                #expect(manager.middleDrop(.tab(tabs[1].id), onto: target, at: .area(third)) == nil)
                #expect(manager.middleDrop(.tab(tabs[1].id), onto: target, at: .half(onRight: true)) == nil)
                #expect(manager.middleDrop(.tab(tabs[1].id), onto: target, at: .area(.replace(0))) == .shown(.replace(0)))
                #expect(manager.middleDrop(.tab(tabs[1].id), onto: target, at: .area(.replace(1))) == nil)
                #expect(manager.middleDrop(.pinned(other.id), onto: target, at: .area(.replace(1))) == .shown(.replace(1)))
                #expect(manager.middleDrop(.pinned(other.id), onto: target, at: .area(.replace(0))) == nil)
            }
            let snapshot = Library.shared.snapshot
            manager.dropOnMiddle(.pinned(other.id), onto: .tab(tabs[0].id), at: .area(.replace(1)))
            #expect(manager.split(for: tabs[0])?.ids == [tabs[0].id, try #require(manager.bookmarkTab(for: other.id)).id])
            #expect(Library.shared.snapshot == snapshot)
        }
    }

    /// A tab with no page yet has nothing to show beside another.
    @Test func aBlankTabDoesntSplit() throws {
        try withTabs(1) { manager, tabs, space in
            let blank = Tab(url: nil, title: "New", spaceID: space)
            manager.adopt([blank], in: space)
            for spot in [right, .half(onRight: true)] {
                #expect(manager.middleDrop(.tab(blank.id), onto: .tab(tabs[0].id), at: spot) == nil)
                #expect(manager.middleDrop(.tab(tabs[0].id), onto: .tab(blank.id), at: spot) == nil)
            }
        }
    }

    /// A split shows in one row: a pinned page split beside a tab carries it in its own row, so neither page shows twice.
    @Test func aSplitShowsInOneRow() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID(), pin = UUID()
        // Two tabs: the right one rides in the left one's row.
        #expect(SidebarListView.ridingTabs(tabs: [a, b], splits: [(a, b)], pinned: []) == [b])
        // A pinned page beside a tab, either side: the tab rides in the pinned row.
        #expect(SidebarListView.ridingTabs(tabs: [c], splits: [(pin, c)], pinned: [pin]) == [c])
        #expect(SidebarListView.ridingTabs(tabs: [c], splits: [(c, pin)], pinned: [pin]) == [c])
        // Tabs on their own keep their rows.
        #expect(SidebarListView.ridingTabs(tabs: [a, b, d], splits: [], pinned: []).isEmpty)
        // A right half whose left half isn't in this list keeps a row of its own.
        #expect(SidebarListView.ridingTabs(tabs: [b], splits: [(a, b)], pinned: []).isEmpty)
        // Beside a favorite or a pinned tile, which has no row here, the tab keeps its own.
        #expect(SidebarListView.ridingTabs(tabs: [c], splits: [(pin, c)], pinned: []).isEmpty)
    }
}
