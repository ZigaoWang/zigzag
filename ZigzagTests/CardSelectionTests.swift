import AppKit
import Testing
@testable import Zigzag

/// Picking cards: ⌘-click toggles one, ⇧-click takes a range in grid order, a plain click opens, and only one grid
/// holds a set at a time. PR 11, option A: a list row and a card pick together.
@MainActor
struct CardSelectionTests {
    private func withLibrary(_ body: () throws -> Void) rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        try body()
    }

    private func click(_ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: flags, timestamp: 0,
                           windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func escape() -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                         context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                         isARepeat: false, keyCode: 53)!
    }

    private struct Fixture {
        let space: UUID
        let profile: UUID
        let favorites: [Bookmark]
        let manager: TabManager
        let controller: BrowserWindowController
    }

    private func makeFavorites(_ count: Int, space: UUID) -> [Bookmark] {
        let profile = Library.shared.profileID(ofSpace: space)
        return (0..<count).map {
            Library.shared.addFavorite(url: URL(string: "https://example.com/fav\($0)")!, title: "Fav \($0)", in: profile)
        }
    }

    private func fixture(favorites count: Int) throws -> Fixture {
        let space = Library.shared.spaces[0].id
        let favorites = makeFavorites(count, space: space)
        let manager = TabManager(spaceID: space)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        controller.window?.orderFront(nil)
        // Three to a row, whatever the window's width: the range is the visual order.
        controller.sidebar.favorites.columnsOverride = 3
        controller.sidebar.pinnedTiles.columnsOverride = 3
        controller.sidebar.layoutSubtreeIfNeeded()
        return Fixture(space: space, profile: Library.shared.profileID(ofSpace: space),
                       favorites: favorites, manager: manager, controller: controller)
    }

    private func tile(_ grid: FavoritesView, _ id: UUID) throws -> FavoriteTile {
        try #require(grid.tile(for: id) as? FavoriteTile)
    }

    @Test func aCommandClickPicksAFavoriteCard() throws {
        try withLibrary {
            let f = try fixture(favorites: 3)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let grid = f.controller.sidebar.favorites
            try tile(grid, f.favorites[1].id).onClick?(click(.command))
            #expect(f.controller.cardPick.ids == [f.favorites[1].id])
            #expect(f.controller.cardPick.favorites == [f.favorites[1].id])
            #expect(try tile(grid, f.favorites[1].id).isMarked)
            // It picked; it did not open the page.
            #expect(f.manager.selectedTab == nil)
        }
    }

    @Test func aCommandClickTogglesAFavoriteCardOff() throws {
        try withLibrary {
            let f = try fixture(favorites: 2)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let grid = f.controller.sidebar.favorites
            let card = try tile(grid, f.favorites[0].id)
            card.onClick?(click(.command))
            #expect(f.controller.cardPick.ids == [f.favorites[0].id])
            card.onClick?(click(.command))
            #expect(f.controller.cardPick.ids.isEmpty)
            #expect(!card.isMarked)
        }
    }

    @Test func aShiftClickPicksAHorizontalRangeOfFavoriteCards() throws {
        try withLibrary {
            let f = try fixture(favorites: 4)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let grid = f.controller.sidebar.favorites
            #expect(grid.tileIDs == f.favorites.map(\.id))
            try tile(grid, f.favorites[0].id).onClick?(click(.command))
            try tile(grid, f.favorites[2].id).onClick?(click(.shift))
            // The first row only: the fourth card is on the next row.
            #expect(f.controller.cardPick.ids == Array(f.favorites.prefix(3)).map(\.id))
            #expect(!(try tile(grid, f.favorites[3].id).isMarked))
        }
    }

    @Test func aShiftClickPicksEveryCardBetweenRows() throws {
        try withLibrary {
            let f = try fixture(favorites: 5)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let grid = f.controller.sidebar.favorites
            try tile(grid, f.favorites[0].id).onClick?(click(.command))
            try tile(grid, f.favorites[4].id).onClick?(click(.shift))
            #expect(f.controller.cardPick.ids == f.favorites.map(\.id))
        }
    }

    @Test func shiftClickingAPartlyMarkedRangeCompletesIt() throws {
        try withLibrary {
            let f = try fixture(favorites: 4)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let grid = f.controller.sidebar.favorites
            try tile(grid, f.favorites[0].id).onClick?(click(.command))
            try tile(grid, f.favorites[2].id).onClick?(click(.shift))
            // Take the middle card out, so the range is marked at both ends only.
            try tile(grid, f.favorites[1].id).onClick?(click(.command))
            #expect(f.controller.cardPick.ids == [f.favorites[0].id, f.favorites[2].id])
            try tile(grid, f.favorites[2].id).onClick?(click(.shift))
            #expect(f.controller.cardPick.ids == Array(f.favorites.prefix(3)).map(\.id))
        }
    }

    @Test func commandShiftClickingAMarkedRangeStaysAdditive() throws {
        try withLibrary {
            let f = try fixture(favorites: 4)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let grid = f.controller.sidebar.favorites
            try tile(grid, f.favorites[0].id).onClick?(click(.command))
            try tile(grid, f.favorites[2].id).onClick?(click([.command, .shift]))
            let first = Array(f.favorites.prefix(3)).map(\.id)
            #expect(f.controller.cardPick.ids == first)
            try tile(grid, f.favorites[2].id).onClick?(click([.command, .shift]))
            #expect(f.controller.cardPick.ids == first, "⌘⇧-click adds a range and never clears it")
        }
    }

    @Test func aNewShiftClickAfterClearingStartsFromTheSameAnchor() throws {
        try withLibrary {
            let f = try fixture(favorites: 5)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let grid = f.controller.sidebar.favorites
            try tile(grid, f.favorites[0].id).onClick?(click(.command))
            try tile(grid, f.favorites[2].id).onClick?(click(.shift))
            f.controller.sidebar.list.keyDown(with: escape())
            #expect(f.controller.cardPick.ids.isEmpty)
            try tile(grid, f.favorites[4].id).onClick?(click(.shift))
            #expect(f.controller.cardPick.ids == f.favorites.map(\.id), "the new range starts at the same anchor")
        }
    }

    @Test func removingAPickedFavoriteMovesTheAnchorToASurvivingCard() throws {
        try withLibrary {
            let f = try fixture(favorites: 4)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let grid = f.controller.sidebar.favorites
            let ids = f.favorites.map(\.id)
            try tile(grid, ids[0]).onClick?(click(.command))
            try tile(grid, ids[1]).onClick?(click(.command))
            Library.shared.removeBookmark(ids[1])
            #expect(f.controller.cardPick.favoriteAnchor == ids[0])
            #expect(f.controller.cardPick.favorites == [ids[0]])
            #expect(grid.markedIDs == [ids[0]])
            try tile(grid, ids[3]).onClick?(click(.shift))
            #expect(f.controller.cardPick.favorites == [ids[0], ids[2], ids[3]])
        }
    }

    @Test func movingAPickedTileOutOfTheSpaceUpdatesOnlyTheLivePick() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let f = try fixture(favorites: 1)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let other = Library.shared.addSpace(name: "Other", color: .sky)
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin")!, title: "Pin", to: f.space))
            let sidebar = f.controller.sidebar
            let favorite = f.favorites[0]
            try tile(sidebar.favorites, favorite.id).onClick?(click(.command))
            try tile(sidebar.pinnedTiles, pin.id).onClick?(click(.command))
            sidebar.favorites.onDragBegin?(favorite, .zero)
            defer { sidebar.favorites.onDragEnd?(true) }
            Library.shared.moveBookmark(pin.id, to: 0, in: other.id)
            #expect(f.controller.cardPick.ids == [favorite.id])
            #expect(f.controller.cardPick.pinnedAnchor == nil)
            #expect(sidebar.pinnedTiles.markedIDs.isEmpty)
            #expect(sidebar.list.pickedCards?() == [favorite.id])
            #expect(f.controller.debugCardDragItems() == [.bookmark(favorite.id), .bookmark(pin.id)])
        }
    }

    @Test func aPlainClickClearsCardPicksAndOpens() throws {
        try withLibrary {
            let f = try fixture(favorites: 3)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let grid = f.controller.sidebar.favorites
            try tile(grid, f.favorites[0].id).onClick?(click(.command))
            let second = try tile(grid, f.favorites[1].id)
            second.onClick?(click([]))
            #expect(f.controller.cardPick.ids.isEmpty)
            #expect(f.manager.selectedTab?.bookmarkID == f.favorites[1].id)
        }
    }

    @Test func favoritesAndPinnedTilesPickTogether() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let f = try fixture(favorites: 2)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let pinned = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin")!, title: "Pin", to: f.space))
            f.controller.reloadPinnedTiles()
            f.controller.sidebar.layoutSubtreeIfNeeded()
            let favorites = f.controller.sidebar.favorites
            let tiles = f.controller.sidebar.pinnedTiles
            try tile(favorites, f.favorites[0].id).onClick?(click(.command))
            #expect(f.controller.cardPick.favorites == [f.favorites[0].id])
            try tile(tiles, pinned.id).onClick?(click(.command))
            #expect(f.controller.cardPick.favorites == [f.favorites[0].id])
            #expect(f.controller.cardPick.pinned == [pinned.id])
            #expect(favorites.markedIDs == [f.favorites[0].id])
            #expect(tiles.markedIDs == [pinned.id])
            #expect(try tile(favorites, f.favorites[0].id).isMarked)
            #expect(try tile(tiles, pinned.id).isMarked)
        }
    }

    @Test func aPlainClickOnARowLetsCardPicksGo() throws {
        try withLibrary {
            let f = try fixture(favorites: 2)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let tab = f.manager.newTab(url: nil, spaceID: f.space, select: false)
            f.controller.sidebar.list.reload(animated: false)
            f.controller.sidebar.layoutSubtreeIfNeeded()
            try tile(f.controller.sidebar.favorites, f.favorites[0].id).onClick?(click(.command))
            #expect(!f.controller.cardPick.ids.isEmpty)
            let row = try #require(f.controller.sidebar.list.tabRow(tab.id) as? TabRowView)
            let window = try #require(f.controller.window)
            let rowPoint = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: rowPoint, modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                       clickCount: 1, pressure: 1))
            row.onClick?(down)
            #expect(f.controller.cardPick.ids.isEmpty, "a plain click on a row lets the card picks go")
            #expect(f.manager.selectedTab === tab)
        }
    }

    @Test func aPageClickKeepsCardPicksButAnEmptySidebarClickLetsThemGo() throws {
        try withLibrary {
            let f = try fixture(favorites: 2)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let window = try #require(f.controller.window)
            let sidebar = f.controller.sidebar
            try tile(sidebar.favorites, f.favorites[0].id).onClick?(click(.command))
            #expect(f.controller.cardPick.ids == [f.favorites[0].id])
            // A click on the page keeps the picks, as it keeps picked rows in main.
            let page = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 800, y: 300),
                                                       modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                       clickCount: 1, pressure: 1))
            NSApp.sendEvent(page)
            #expect(f.controller.cardPick.ids == [f.favorites[0].id], "a page click keeps the card picks")
            // A plain click on empty sidebar space lets them go, like picked rows.
            let empty = sidebar.convert(NSPoint(x: sidebar.bounds.midX, y: sidebar.bounds.maxY - 12), to: nil)
            let blank = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: empty, modifierFlags: [],
                                                        timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                        clickCount: 1, pressure: 1))
            sidebar.letGoOfPickedRows(for: blank)
            #expect(f.controller.cardPick.ids.isEmpty, "empty sidebar space lets the card picks go")
            #expect(!(try tile(sidebar.favorites, f.favorites[0].id).isMarked))
        }
    }

    @Test func aMarkedRowDragCarriesTheBulkPickedCards() throws {
        try withLibrary {
            let f = try fixture(favorites: 2)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let pin = Library.shared.addBookmark(url: URL(string: "https://example.com/pick/drag")!, title: "Drag Pin", to: f.space)!
            f.controller.sidebar.list.reload(animated: false)
            f.controller.sidebar.layoutSubtreeIfNeeded()
            try tile(f.controller.sidebar.favorites, f.favorites[0].id).onClick?(click(.command))
            try tile(f.controller.sidebar.favorites, f.favorites[1].id).onClick?(click(.shift))
            f.controller.sidebar.list.mark(pins: [pin.id])
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(f.controller.sidebar.list.debugBeginDrag("pin:Drag Pin"))
            #expect(f.controller.cardPick.ids.count == 2, "the marked row keeps the picked cards")
            #expect(f.controller.sidebar.list.debugDragTogether().count == 3, "the drag carries both cards and the row")
        }
    }

    /// A drag from a marked row counts every picked item: two favorite cards, one pinned tile, the pinned row and
    /// the picked tab. Each picked item counts once, not once per kind.
    @Test func aMarkedRowDragBadgeCountsCardsTilesAndRows() throws {
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        try withLibrary {
            let f = try fixture(favorites: 2)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let pinTile = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pick/tile")!,
                                                                  title: "Tile Pin", to: f.space))
            let row = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pick/row")!,
                                                              title: "Row Pin", to: f.space))
            Library.shared.showAsTile(false, [row.id])
            let tab = f.manager.newTab(url: URL(string: "https://example.com/pick/tab")!, spaceID: f.space, select: false)
            let sidebar = f.controller.sidebar
            f.controller.reloadPinnedTiles()
            sidebar.list.reload(animated: false)
            sidebar.layoutSubtreeIfNeeded()
            let list = sidebar.list
            try tile(sidebar.favorites, f.favorites[0].id).onClick?(click(.command))
            try tile(sidebar.favorites, f.favorites[1].id).onClick?(click(.shift))
            try tile(sidebar.pinnedTiles, pinTile.id).onClick?(click(.command))
            list.mark(pages: [tab], pins: [row.id])
            #expect(f.controller.cardPick.ids.count == 3)
            #expect(list.marked.count == 2)
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(list.debugBeginDrag("pin:Row Pin"))
            #expect(list.debugDragTogether().count == 5)
            #expect(list.debugDragBadgeTotal() == 5)
            #expect(list.debugCarriedBadgeText == "5")
        }
    }

    /// Changing space trades in another list. The card picks, Esc and empty-sidebar clearing stay wired to the list
    /// on show, so a drag after a space switch still carries and counts the picked cards.
    @Test func aSpaceSwitchKeepsCardPicksWiredToTheActiveList() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let f = try fixture(favorites: 2)
        defer { f.controller.window?.close(); f.manager.invalidate() }
        let other = Library.shared.addSpace(name: "Switched card list", color: .sky).id
        let pinTile = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/switch/tile")!,
                                                              title: "Switch Tile", to: other))
        let row = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/switch/row")!,
                                                          title: "Switch Row", to: other))
        Library.shared.showAsTile(false, [row.id])
        let tab = f.manager.newTab(url: URL(string: "https://example.com/switch/tab")!, spaceID: other, select: false)
        let sidebar = f.controller.sidebar
        let oldList = sidebar.list
        f.manager.switchToSpace(other)
        for _ in 0..<250 where sidebar.debugIsHandingOff {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(!sidebar.debugIsHandingOff)
        #expect(sidebar.list !== oldList, "the space switch trades in that space's list")
        sidebar.list.reload(animated: false)
        sidebar.layoutSubtreeIfNeeded()
        let list = sidebar.list
        try tile(sidebar.favorites, f.favorites[0].id).onClick?(click(.command))
        try tile(sidebar.favorites, f.favorites[1].id).onClick?(click(.shift))
        try tile(sidebar.pinnedTiles, pinTile.id).onClick?(click(.command))
        list.mark(pages: [tab], pins: [row.id])
        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(list.debugBeginDrag("pin:Switch Row"))
        #expect(list.debugDragTogether().count == 5)
        #expect(list.debugDragBadgeTotal() == 5)
        #expect(list.debugCarriedBadgeText == "5")
        finger.cancel()
        #expect(f.controller.cardPick.ids.isEmpty, "the drag lets the card picks go on the list on show")
        // A plain click on empty sidebar space clears the picks too.
        try tile(sidebar.favorites, f.favorites[0].id).onClick?(click(.command))
        let window = try #require(f.controller.window)
        let empty = sidebar.convert(NSPoint(x: sidebar.bounds.midX, y: sidebar.bounds.maxY - 12), to: nil)
        let blank = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: empty, modifierFlags: [],
                                                    timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                    clickCount: 1, pressure: 1))
        sidebar.letGoOfPickedRows(for: blank)
        #expect(f.controller.cardPick.ids.isEmpty, "empty sidebar space lets the card picks go")
        // Esc from the list clears them as well.
        try tile(sidebar.favorites, f.favorites[0].id).onClick?(click(.command))
        list.keyDown(with: escape())
        #expect(f.controller.cardPick.ids.isEmpty, "Esc lets the card picks go on the list on show")
    }

    @Test func deselectingTheLastPickedRowKeepsThePickedCards() throws {
        try withLibrary {
            let f = try fixture(favorites: 2)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            _ = f.manager.newTab(url: nil, spaceID: f.space, select: false)
            f.controller.sidebar.list.reload(animated: false)
            try tile(f.controller.sidebar.favorites, f.favorites[0].id).onClick?(click(.command))
            try tile(f.controller.sidebar.favorites, f.favorites[1].id).onClick?(click(.shift))
            #expect(f.controller.cardPick.ids.count == 2)
            f.controller.sidebar.list.debugMark(0, shift: false)
            #expect(!f.controller.sidebar.list.marked.isEmpty)
            f.controller.sidebar.list.debugMark(0, shift: false)
            #expect(f.controller.sidebar.list.marked.isEmpty)
            #expect(f.controller.cardPick.ids.count == 2, "the last row's deselect keeps the cards")
            #expect(try tile(f.controller.sidebar.favorites, f.favorites[0].id).isMarked)
            #expect(try tile(f.controller.sidebar.favorites, f.favorites[1].id).isMarked)
        }
    }

    /// A favorite card, a pinned tile and a live folder row. CMD-clicking the live folder off takes only that row
    /// out of the pick; both cards stay picked.
    @Test func unselectingALiveFolderKeepsPickedFavoriteAndTile() throws {
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        try withLibrary {
            let f = try fixture(favorites: 2)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let favorite = f.favorites[0]
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pick/live-tile")!,
                                                              title: "Tile Pin", to: f.space))
            let live = try #require(Library.shared.addLiveFolder(named: "News",
                                                                 source: .feed(URL(string: "https://example.com/pick/live-feed")!),
                                                                 limit: 25, namedByFeed: false, in: f.space))
            let sidebar = f.controller.sidebar
            f.controller.reloadPinnedTiles()
            sidebar.list.reload(animated: false)
            sidebar.layoutSubtreeIfNeeded()
            let list = sidebar.list
            let pickable = list.debugItems.filter(\.isPickable)
            let row = try #require(pickable.firstIndex(of: .folder(live.id)))
            try tile(sidebar.favorites, favorite.id).onClick?(click(.command))
            try tile(sidebar.pinnedTiles, pin.id).onClick?(click(.command))
            list.debugMark(row, shift: false)
            #expect(list.marked == [.folder(live.id)])
            #expect(f.controller.cardPick.ids == [favorite.id, pin.id])
            list.debugMark(row, shift: false)
            #expect(list.marked.isEmpty)
            #expect(f.controller.cardPick.ids == [favorite.id, pin.id], "CMD-clicking the live folder off keeps both cards")
            #expect(try tile(sidebar.favorites, favorite.id).isMarked)
            #expect(try tile(sidebar.pinnedTiles, pin.id).isMarked)
        }
    }

    @Test func escClearsCardPicks() throws {
        try withLibrary {
            let f = try fixture(favorites: 2)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let grid = f.controller.sidebar.favorites
            try tile(grid, f.favorites[0].id).onClick?(click(.command))
            f.controller.sidebar.list.keyDown(with: escape())
            #expect(f.controller.cardPick.ids.isEmpty)
            #expect(!(try tile(grid, f.favorites[0].id).isMarked))
        }
    }

    @Test func escClearsBothTheCardAndTheRowPicks() throws {
        try withLibrary {
            let f = try fixture(favorites: 2)
            defer { f.controller.window?.close(); f.manager.invalidate() }
            let tab = f.manager.newTab(url: nil, spaceID: f.space, select: false)
            f.controller.sidebar.list.reload(animated: false)
            try tile(f.controller.sidebar.favorites, f.favorites[0].id).onClick?(click(.command))
            f.controller.sidebar.list.debugMark(0, shift: false)
            #expect(!f.controller.sidebar.list.marked.isEmpty)
            #expect(!f.controller.cardPick.ids.isEmpty)
            f.controller.sidebar.list.keyDown(with: escape())
            #expect(f.controller.sidebar.list.marked.isEmpty)
            #expect(f.controller.cardPick.ids.isEmpty)
            _ = tab
        }
    }
}
