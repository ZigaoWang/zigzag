import AppKit
import Testing
@testable import Zigzag

/// Picked tabs and pinned rows land whole on another window's card grids, and a tab and a favourite pick together.
/// PR 11, option A.
@MainActor
struct PickedRowsToCardGridsTests {
    private func withLibrary(_ body: () throws -> Void) rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        try body()
    }

    private func click(_ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: flags, timestamp: 0,
                           windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func window(_ manager: TabManager, at x: CGFloat = 0) -> BrowserWindowController {
        let frame = NSRect(x: x, y: 0, width: 640, height: 620)
        let controller = BrowserWindowController(tabManager: manager, frame: frame)
        controller.window?.setFrame(frame, display: false)
        controller.window?.orderFront(nil)
        controller.sidebar.favorites.columnsOverride = 3
        controller.sidebar.pinnedTiles.columnsOverride = 3
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.layoutSubtreeIfNeeded()
        return controller
    }

    private func titles(_ manager: TabManager) -> [String] {
        manager.tabs(in: manager.currentSpaceID).map(\.displayTitle)
    }

    /// A tab whose title is stable in a test: a page title only arrives from WebKit.
    private func tab(_ title: String, _ path: String, in space: UUID, of manager: TabManager) -> Tab {
        let tab = Tab(url: URL(string: "https://example.com/\(path)")!, title: title, spaceID: space)
        manager.adopt([tab], in: space)
        return tab
    }

    @Test func pickedTabsBecomeFavoritesInAnotherWindow() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            let one = tab("One", "one", in: space, of: sourceManager)
            let two = tab("Two", "two", in: space, of: sourceManager)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            target.sidebar.favorites.isDropTarget = true
            target.sidebar.favorites.debugSetDrop(0)
            #expect(target.listFavoritePickedInWindow([.tab(one.id), .tab(two.id)], from: source))
            let order = Library.shared.favoriteTiles(in: profile).map(\.0.title)
            #expect(order == ["One", "Two"])
            #expect(titles(sourceManager).isEmpty)
        }
    }

    @Test func pickedTabsLandOnAnotherWindowsTileRow() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let lead = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/lead")!, title: "Lead", to: space))
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            let one = tab("One", "one", in: space, of: sourceManager)
            let two = tab("Two", "two", in: space, of: sourceManager)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            target.reloadPinnedTiles()
            target.sidebar.layoutSubtreeIfNeeded()
            target.sidebar.pinnedTiles.isDropTarget = true
            target.sidebar.pinnedTiles.debugSetDrop(0)
            #expect(target.listPinPickedInWindowToTiles([.tab(one.id), .tab(two.id)], from: source))
            let order = Library.shared.bookmarks(in: space).map(\.title)
            #expect(order == ["One", "Two", "Lead"])
            #expect(order.last == lead.title)
        }
    }

    @Test func pickedPinnedRowsLandOnAnotherWindowsTileRow() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let lead = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/lead")!, title: "Lead", to: space))
            let one = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/one")!, title: "One", to: space))
            let two = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/two")!, title: "Two", to: space))
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            target.reloadPinnedTiles()
            target.sidebar.layoutSubtreeIfNeeded()
            target.sidebar.pinnedTiles.isDropTarget = true
            target.sidebar.pinnedTiles.debugSetDrop(0)
            #expect(target.listPinPickedInWindowToTiles([.bookmark(one.id), .bookmark(two.id)], from: source))
            #expect(Library.shared.bookmarks(in: space).map(\.title) == ["One", "Two", "Lead"])
            #expect(Library.shared.bookmarks(in: space).last?.id == lead.id)
        }
    }

    @Test func aPickedSetOnAnotherWindowsTileRowTakesOneUndo() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let lead = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/lead")!, title: "Lead", to: space))
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            let one = tab("One", "one", in: space, of: sourceManager)
            let two = tab("Two", "two", in: space, of: sourceManager)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            target.reloadPinnedTiles()
            target.sidebar.layoutSubtreeIfNeeded()
            target.sidebar.pinnedTiles.isDropTarget = true
            target.sidebar.pinnedTiles.debugSetDrop(0)
            _ = target.listPinPickedInWindowToTiles([.tab(one.id), .tab(two.id)], from: source)
            #expect(Library.shared.bookmarks(in: space).map(\.title) == ["One", "Two", "Lead"])
            #expect(titles(sourceManager).isEmpty)
            // One ⌘Z in the target puts both tabs back in the source, before Lead, and unpins them.
            target.sidebarUndo.undo()
            #expect(titles(sourceManager) == ["One", "Two"])
            #expect(Library.shared.bookmarks(in: space).map(\.id) == [lead.id])
            let after = target.sidebarUndo.canUndo
            if after { target.sidebarUndo.undo() }
            #expect(Library.shared.bookmarks(in: space).map(\.id) == [lead.id])
        }
    }

    @Test func aTabAndAFavoriteCardPickTogether() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/fav")!, title: "Fav", in: profile)
            let manager = TabManager(spaceID: space)
            let tab = tab("Tab", "tab", in: space, of: manager)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.layoutSubtreeIfNeeded()
            let row = try #require(controller.sidebar.list.tabRow(tab.id) as? TabRowView)
            row.onClick?(click(.command))
            #expect(controller.sidebar.list.marked.contains(.tab(tab.id)))
            let card = try #require(controller.sidebar.favorites.tile(for: favorite.id) as? FavoriteTile)
            card.onClick?(click(.command))
            #expect(controller.cardPick.ids == [favorite.id])
            // Option A: the card pick did not clear the row pick.
            #expect(controller.sidebar.list.marked.contains(.tab(tab.id)))
        }
    }

    @Test func aPickedTabAndFavoriteCardLandOnTheTileRowInOrder() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/fav")!, title: "Fav", in: profile)
            let manager = TabManager(spaceID: space)
            let tab = tab("Tab", "tab", in: space, of: manager)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.sidebar.list.mark(pages: [tab])
            let card = try #require(controller.sidebar.favorites.tile(for: favorite.id) as? FavoriteTile)
            card.onClick?(click(.command))
            let grid = controller.sidebar.favorites
            grid.draggingIDs = [favorite.id]
            controller.sidebar.pinnedTiles.isDropTarget = true
            controller.sidebar.pinnedTiles.debugSetDrop(nil)
            let dropped = grid.onDrop?(favorite, .zero)
            #expect(dropped?.handled == true)
            let order = Library.shared.bookmarks(in: space).map(\.title)
            #expect(order == ["Fav", "Tab"])
            #expect(Library.shared.isFavorite(favorite.id) == false)
            #expect(tab.bookmarkID != nil)
        }
    }

    @Test func aPickedTabAndFavoriteAskOneProfileQuestion() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let personalProfile = Library.shared.profileID(ofSpace: personal)
            let profile = Library.shared.addProfile(name: "Mixed other")
            let other = Library.shared.addSpace(name: "Mixed other space", profile: profile.id).id
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/fav")!, title: "Fav", in: personalProfile)
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            let tab = self.tab("Tab", "tab", in: personal, of: sourceManager)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            _ = tab.ensureWebView()
            target.sidebar.favorites.isDropTarget = true
            target.sidebar.favorites.debugSetDrop(0)
            _ = target.takeCardSet([.bookmark(favorite.id), .tab(tab.id)], from: source, at: .zero)
            let sheets = target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "one profile question, got \(sheets.count)")
            sheets.first?.debugConfirm()
            #expect(Library.shared.favoriteTiles(in: profile.id).map(\.0.title) == ["Fav", "Tab"])
        }
    }

    @Test func aPickedTabAndFavoriteTakeOneUndo() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/fav")!, title: "Fav", in: profile)
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            let tab = tab("Tab", "tab", in: space, of: sourceManager)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            target.reloadPinnedTiles()
            target.sidebar.layoutSubtreeIfNeeded()
            target.sidebar.pinnedTiles.isDropTarget = true
            target.sidebar.pinnedTiles.debugSetDrop(nil)
            _ = target.takeCardSet([.bookmark(favorite.id), .tab(tab.id)], from: source, at: .zero)
            #expect(Library.shared.bookmarks(in: space).map(\.title) == ["Fav", "Tab"])
            target.sidebarUndo.undo()
            #expect(Library.shared.isFavorite(favorite.id))
            #expect(sourceManager.tab(with: tab.id) === tab)
            #expect(Library.shared.bookmarks(in: space).isEmpty)
        }
    }

    @Test func favoritesAndPinnedTilesAndATabLandOnTheTileRow() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/fav-mix")!, title: "Fav", in: profile)
            let pinned = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin-mix")!, title: "Pin", to: space))
            let manager = TabManager(spaceID: space)
            let tab = tab("Tab", "tab-mix", in: space, of: manager)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let card = try #require(controller.sidebar.favorites.tile(for: favorite.id) as? FavoriteTile)
            card.onClick?(click(.command))
            let tile = try #require(controller.sidebar.pinnedTiles.tile(for: pinned.id) as? FavoriteTile)
            tile.onClick?(click(.command))
            let row = try #require(controller.sidebar.list.tabRow(tab.id) as? TabRowView)
            row.onClick?(click(.command))
            #expect(controller.cardPick.favorites == [favorite.id])
            #expect(controller.cardPick.pinned == [pinned.id])
            #expect(controller.sidebar.list.marked.contains(.tab(tab.id)))
            controller.sidebar.pinnedTiles.isDropTarget = true
            controller.sidebar.pinnedTiles.debugSetDrop(nil)
            controller.sidebar.pinnedTiles.draggingIDs = [pinned.id]
            _ = controller.sidebar.pinnedTiles.onDrop?(pinned, .zero)
            #expect(!Library.shared.isFavorite(favorite.id))
            #expect(tab.bookmarkID != nil)
            let titles = Library.shared.bookmarks(in: space).map(\.title)
            #expect(Set(titles).isSuperset(of: ["Fav", "Pin", "Tab"]))
            controller.sidebarUndo.undo()
            #expect(Library.shared.isFavorite(favorite.id))
            #expect(manager.tab(with: tab.id) === tab)
        }
    }

    @Test func aPrivateWindowRefusesTheMixedTabAndFavoriteSet() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/fav")!, title: "Fav", in: profile)
            let sourceManager = TabManager(spaceID: space)
            let privateManager = TabManager(spaceID: space, isPrivate: true)
            let tab = tab("Tab", "tab", in: space, of: sourceManager)
            defer { sourceManager.invalidate(); privateManager.invalidate() }
            let source = window(sourceManager)
            let secret = window(privateManager, at: 700)
            defer { source.window?.close(); secret.window?.close() }
            secret.sidebar.favorites.isDropTarget = true
            #expect(secret.takeCardSet([.bookmark(favorite.id), .tab(tab.id)], from: source, at: .zero) == nil)
            #expect(Library.shared.isFavorite(favorite.id))
            #expect(sourceManager.tab(with: tab.id) === tab)
        }
    }
}
