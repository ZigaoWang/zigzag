import AppKit
import Testing
@testable import Zigzag

/// A tab nested at any level dragged to Favorites or the pinned tiles becomes one card for every tab in its subtree,
/// in list order. One undo puts every level back. PR 11, revised 1 December 2026.
@MainActor
struct NestedCardTests {
    private func withNested(_ body: (BrowserWindowController, TabManager, [Tab]) throws -> Void) rethrows {
        let saved = Library.shared.snapshot
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        // a, x, y under x, z under y, b: levels 0, 0, 1, 2, 0.
        let tabs = ["a", "x", "y", "z", "b"].map { title in
            Tab(url: URL(string: "https://example.com/nested-card/" + title)!, title: title, spaceID: space)
        }
        manager.adopt(tabs, in: space)
        // y under x, z under y: nest() would put z under x too, since both start at the top level.
        tabs[2].parentID = tabs[1].id
        tabs[3].parentID = tabs[2].id
        manager.structureChanged()
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        controller.window?.orderFront(nil)
        controller.sidebar.favorites.columnsOverride = 3
        controller.sidebar.pinnedTiles.columnsOverride = 3
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.layoutSubtreeIfNeeded()
        defer {
            controller.window?.close()
            manager.invalidate()
            Library.shared.restore(saved)
        }
        try body(controller, manager, tabs)
    }

    private func asFavorite(_ controller: BrowserWindowController, _ tabs: [Tab]) {
        controller.sidebar.favorites.isDropTarget = true
        controller.sidebar.favorites.debugSetDrop(nil)
        _ = controller.listDropOnFavorites(tabs.map { .tab($0.id) }, dragged: .tab(tabs[0].id))
    }

    private func asTile(_ controller: BrowserWindowController, _ tabs: [Tab]) {
        controller.sidebar.pinnedTiles.isDropTarget = true
        controller.sidebar.pinnedTiles.debugSetDrop(nil)
        _ = controller.listDropOnFavorites(tabs.map { .tab($0.id) }, dragged: .tab(tabs[0].id))
    }

    private func favoriteTitles(_ profile: UUID) -> [String] {
        Library.shared.favoriteTiles(in: profile).map { $0.0.title }
    }

    @Test func aNestedTabAtAnyLevelBecomesAFavoriteCard() throws {
        try withNested { controller, manager, tabs in
            let profile = manager.profile.id
            let space = manager.currentSpaceID
            // Level 1: y under x. y and the tab under it both become cards, in order.
            asFavorite(controller, [tabs[2]])
            #expect(favoriteTitles(profile) == ["y", "z"])
            #expect(tabs[2].bookmarkID != nil)
            #expect(tabs[3].bookmarkID != nil)
            #expect(!manager.tabs(in: space).contains { $0.id == tabs[3].id })
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: space).map(\.id) == tabs.map(\.id))
            // Level 2: z alone, now a tab again, becomes one card.
            asFavorite(controller, [tabs[3]])
            #expect(favoriteTitles(profile) == ["z"])
        }
    }

    @Test func aNestedTabAtAnyLevelBecomesAPinnedTile() throws {
        try withNested { controller, manager, tabs in
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = manager.currentSpaceID
            asTile(controller, [tabs[2]])
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let yMark = try #require(tabs[2].bookmarkID)
            let zMark = try #require(tabs[3].bookmarkID)
            #expect(controller.sidebar.pinnedTiles.tileIDs == [yMark, zMark])
            #expect(!manager.tabs(in: space).contains { $0.id == tabs[3].id })
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: space).map(\.id) == tabs.map(\.id))
            // A level-2 tab makes its own tile.
            asTile(controller, [tabs[3]])
            controller.reloadPinnedTiles()
            let zCard = try #require(tabs[3].bookmarkID)
            #expect(controller.sidebar.pinnedTiles.tileIDs == [zCard])
            #expect(Library.shared.bookmarks(in: space).count == 1)
        }
    }

    @Test func pickedNestedTabsBecomeSeparateCardsInOrder() throws {
        try withNested { controller, manager, tabs in
            let profile = manager.profile.id
            // x (level 0 with a child) and z (level 2): every tab under x comes too, once each.
            asFavorite(controller, [tabs[1], tabs[3]])
            #expect(favoriteTitles(profile) == ["x", "y", "z"])
        }
    }

    @Test func anAncestorAndItsDescendantAndTheSubtreeBecomeCardsInOrder() throws {
        try withNested { controller, manager, tabs in
            let profile = manager.profile.id
            asFavorite(controller, [tabs[1], tabs[2]])
            #expect(favoriteTitles(profile) == ["x", "y", "z"])
            // Each is its own card, never one split.
            #expect(Library.shared.favoriteTiles(in: profile).allSatisfy { $0.partners.isEmpty })
        }
    }

    @Test func undoAfterPinningNestedTabsRestoresTheirLevels() throws {
        try withNested { controller, manager, tabs in
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = manager.currentSpaceID
            asTile(controller, [tabs[1], tabs[3]])
            #expect(controller.sidebar.pinnedTiles.tileIDs.count == 3)
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: space).map(\.id) == tabs.map(\.id))
            #expect(tabs[2].parentID == tabs[1].id)
            #expect(tabs[3].parentID == tabs[2].id)
            #expect(tabs[1].bookmarkID == nil)
            #expect(tabs[3].bookmarkID == nil)
        }
    }

    @Test func aPickedParentsUnpickedChildComesAlongAsACard() throws {
        try withNested { controller, manager, tabs in
            let profile = manager.profile.id
            let space = manager.currentSpaceID
            asFavorite(controller, [tabs[1]])
            #expect(favoriteTitles(profile) == ["x", "y", "z"])
            // The tabs under x came with it, each as its own card.
            #expect(!manager.tabs(in: space).contains { $0.id == tabs[2].id })
            #expect(!manager.tabs(in: space).contains { $0.id == tabs[3].id })
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: space).map(\.id) == tabs.map(\.id))
            #expect(tabs[2].parentID == tabs[1].id)
            #expect(tabs[3].parentID == tabs[2].id)
        }
    }

    @Test func pickedNestedTabsLandOnAnotherWindowsCardGrids() throws {
        try withNested { source, sourceManager, tabs in
            let targetManager = TabManager(spaceID: sourceManager.currentSpaceID)
            let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 900, y: 0, width: 700, height: 700))
            target.window?.orderFront(nil)
            defer { targetManager.invalidate(); target.window?.close() }
            let profile = sourceManager.profile.id
            target.sidebar.favorites.isDropTarget = true
            target.sidebar.favorites.debugSetDrop(0)
            #expect(target.listFavoritePickedInWindow([.tab(tabs[1].id), .tab(tabs[3].id)], from: source))
            #expect(favoriteTitles(profile) == ["x", "y", "z"])
            // One undo in the target puts every tab back at its level in the source.
            target.sidebarUndo.undo()
            #expect(sourceManager.tabs(in: sourceManager.currentSpaceID).map(\.id) == tabs.map(\.id))
            #expect(tabs[2].parentID == tabs[1].id)
            #expect(tabs[3].parentID == tabs[2].id)
        }
    }
}
