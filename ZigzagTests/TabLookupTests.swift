import Foundation
import Testing
@testable import Zigzag

/// Tabs found by id (`TabManager.tab(with:)`), kept right as the list changes.
@MainActor struct TabLookupTests {
    private var space: UUID { Library.shared.spaces[0].id }

    @Test func tabsAreFoundByIDAsTheListChanges() throws {
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let one = manager.newTab(url: nil, spaceID: space, select: false)
        #expect(manager.tab(with: one.id) === one)
        let two = manager.newTab(url: nil, spaceID: space, select: false)
        #expect(manager.tab(with: two.id) === two)
        #expect(manager.tab(with: one.id) === one)
        manager.move(two, to: 0)
        #expect(manager.tab(with: two.id) === two)
        manager.close(one)
        #expect(manager.tab(with: one.id) == nil)
        #expect(manager.tab(with: two.id) === two)
        let back = try #require(manager.reopenClosedTab(one.id, select: false))
        #expect(manager.tab(with: back.id) === back)
        #expect(manager.tab(with: UUID()) == nil)
    }

    @Test func aTabInAListComesBeforeAPinnedPageWithItsID() {
        let store = TabStore()
        let id = UUID()
        let listed = Tab(id: id, url: nil, spaceID: space)
        let pinned = Tab(id: id, url: nil, spaceID: space)
        store.bookmarkTabs[UUID()] = pinned
        #expect(store.tab(with: id) === pinned)
        store.tabsBySpace[space] = [listed]
        #expect(store.tab(with: id) === listed)
        store.tabsBySpace[space] = []
        #expect(store.tab(with: id) === pinned)
    }
}
