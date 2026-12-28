import AppKit
import Testing
@testable import Zigzag

/// A picked card set drags as one stack, lands whole on the tiles, the pinned rows, the tabs and another
/// window's grids, and takes one undo. PR 11, option A.
@MainActor
struct CardSetDragTests {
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
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.layoutSubtreeIfNeeded()
        return controller
    }

    private func screenPoint(_ topLeft: NSPoint, in window: NSWindow) -> NSPoint {
        window.convertPoint(toScreen: NSPoint(x: topLeft.x, y: window.frame.height - topLeft.y))
    }

    private func rows(_ list: SidebarListView) -> [String: NSRect] {
        Dictionary(uniqueKeysWithValues: list.debugRows().map { ($0.0, $0.1) })
    }

    private func makeFavorite(_ title: String, in profile: UUID) -> Bookmark {
        Library.shared.addFavorite(url: URL(string: "https://example.com/\(title.lowercased())")!, title: title, in: profile)
    }

    private func tab(_ title: String, _ path: String, in space: UUID, of manager: TabManager) -> Tab {
        let tab = Tab(url: URL(string: "https://example.com/\(path)")!, title: title, spaceID: space)
        manager.adopt([tab], in: space)
        return tab
    }

    /// Opens and loads a kept page, so a cross-profile move of it asks the profile question.
    private func load(_ bookmark: Bookmark, in manager: TabManager) {
        manager.openBookmark(bookmark)
        _ = manager.bookmarkTab(for: bookmark.id)?.ensureWebView()
    }

    private func pick(_ grid: FavoritesView, _ ids: [UUID]) throws {
        for (i, id) in ids.enumerated() {
            let tile = try #require(grid.tile(for: id) as? FavoriteTile)
            tile.onClick?(click(i == 0 ? .command : .command.union(.shift)))
        }
        grid.draggingIDs = grid.markedIDs
    }

    @Test func aPickedFavoriteSetDragsAsOneStack() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = (0..<3).map { makeFavorite("F\($0)", in: profile) }
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let grid = controller.sidebar.favorites
            try pick(grid, favorites.map(\.id))
            #expect(grid.markedIDs == favorites.map(\.id))
            #expect(grid.draggingIDs == favorites.map(\.id))
            let stack = try #require(FavoritesView.carriedStack(count: grid.draggingIDs.count))
            #expect(stack.total == 3)
        }
    }

    @Test func aPickedPinnedTileSetDragsAsOneStack() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let pins = (0..<3).map {
                Library.shared.addBookmark(url: URL(string: "https://example.com/p\($0)")!, title: "P\($0)", to: space)!
            }
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.pinnedTiles
            try pick(grid, pins.map(\.id))
            #expect(grid.markedIDs == pins.map(\.id))
            let stack = try #require(FavoritesView.carriedStack(count: grid.draggingIDs.count))
            #expect(stack.total == 3)
        }
    }

    /// A picked group is one row carrying its tabs: the badge says how many tabs move, not one for the row.
    @Test func aPickedGroupDragBadgeCountsItsTabs() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tabs = (0..<3).map {
                manager.newTab(url: URL(string: "https://example.com/group-badge/\($0)")!, spaceID: space, select: false)
            }
            let group = try #require(manager.makeGroup(with: [tabs[0], tabs[1]], name: "Badge Group"))
            let controller = window(manager)
            defer { controller.window?.close() }
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            controller.sidebar.layoutSubtreeIfNeeded()
            list.mark(groups: [group])
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(list.debugBeginDrag("group:Badge Group"))
            #expect(list.debugDragBadgeTotal() == 2, "actual \(list.debugDragBadgeTotal() ?? -1)")
        }
    }

    @Test func aFavoriteAndAGroupCountEveryTabAndStayTogetherOverTiles() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let favorite = makeFavorite("First", in: manager.profile.id)
            let tabs = (0..<2).map { tab("Tab \($0)", "group/\($0)", in: space, of: manager) }
            let group = try #require(manager.makeGroup(with: tabs, name: "Together"))
            let controller = window(manager)
            defer { controller.window?.close() }
            let grid = controller.sidebar.favorites
            controller.sidebar.list.mark(groups: [group])
            try pick(grid, [favorite.id])
            let extra = try #require(grid.additionalPick?())
            #expect(extra.count + grid.markedIDs.count == 3)
            #expect(!extra.canLandOnGrid)
            controller.sidebar.pinnedTiles.isDropTarget = true
            let drop = try #require(grid.onDrop?(favorite, .zero))
            #expect(!drop.handled)
            #expect(!controller.sidebar.pinnedTiles.isDropTarget)
            #expect(Library.shared.isFavorite(favorite.id))
            #expect(manager.tabs(inGroup: group).map(\.id) == tabs.map(\.id))
        }
    }

    @Test func aFolderAndATabCannotPartlyLandInEitherWindowsGrids() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            let other = TabManager(spaceID: space)
            defer { manager.invalidate(); other.invalidate() }
            let page = tab("Page", "folder-pick", in: space, of: manager)
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin")!, title: "Pin", to: space))
            let folder = try #require(Library.shared.addFolder(named: "Work", with: [pin.id], in: space))
            let source = window(manager), target = window(other, at: 700)
            defer { source.window?.close(); target.window?.close() }
            let items: [SidebarItem] = [.folder(folder.id), .tab(page.id)]
            source.sidebar.favorites.isDropTarget = true
            #expect(!source.listDropOnFavorites(items, dragged: .tab(page.id)))
            target.sidebar.favorites.isDropTarget = true
            #expect(!target.listFavoritePickedInWindow(items, from: source))
            target.sidebar.favorites.isDropTarget = false
            target.sidebar.pinnedTiles.isDropTarget = true
            #expect(!target.listPinPickedInWindowToTiles(items, from: source))
            _ = target.takeCardSet(items, from: source, at: .zero)
            #expect(!target.sidebar.pinnedTiles.isDropTarget)
            #expect(page.bookmarkID == nil)
            #expect(manager.tab(with: page.id) === page)
            #expect(Library.shared.folderID(containing: pin.id) == folder.id)
        }
    }

    @Test func pickedFavoriteCardsReorderAsOneSet() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = (0..<3).map { makeFavorite("F\($0)", in: profile) }
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let grid = controller.sidebar.favorites
            try pick(grid, [favorites[1].id, favorites[2].id])
            grid.onReorderSet?([favorites[1].id, favorites[2].id], 0)
            #expect(Library.shared.favoriteTiles(in: profile).map(\.0.id) == [favorites[1].id, favorites[2].id, favorites[0].id])
            controller.sidebarUndo.undo()
            #expect(Library.shared.favoriteTiles(in: profile).map(\.0.id) == favorites.map(\.id))
            #expect(controller.cardPick.ids.isEmpty, "undo lets the card marks go")
            #expect(grid.markedIDs.isEmpty)
        }
    }

    @Test func aCardSetShowsItsLineOnAnotherWindowsList() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = makeFavorite("F", in: profile)
            let secondFavorite = makeFavorite("F2", in: profile)
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin")!, title: "Pin", to: space))
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager, at: 0)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            target.sidebar.list.reload(animated: false)
            target.sidebar.list.layoutSubtreeIfNeeded()
            let row = try #require(target.sidebar.list.debugRows().first { $0.0.hasPrefix("pin:") }?.1)
            let point = screenPoint(NSPoint(x: row.midX, y: row.midY), in: try #require(target.window))
            let grid = source.sidebar.favorites
            grid.draggingIDs = [favorite.id, secondFavorite.id]
            _ = grid.onDragMove?(favorite, point)
            #expect(target.sidebar.list.externalDropTarget != nil, "the target list resolves a place")
            #expect(target.sidebar.list.debugInsertionLineInWindow() != nil, "the line shows in the target list")
            _ = pin
        }
    }

    @Test func aCarriedFavoriteShowsItsLineOnAnotherWindowsList() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = makeFavorite("F", in: profile)
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin")!, title: "Pin", to: space))
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager, at: 0)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            target.sidebar.list.reload(animated: false)
            target.sidebar.list.layoutSubtreeIfNeeded()
            let row = try #require(target.sidebar.list.debugRows().first { $0.0.hasPrefix("pin:") }?.1)
            let targetPoint = screenPoint(NSPoint(x: row.midX, y: row.midY), in: try #require(target.window))
            let card = try #require(source.sidebar.favorites.tile(for: favorite.id) as? FavoriteTile)
            let sourceWindow = try #require(source.window)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown,
                                                      location: card.convert(NSPoint(x: card.bounds.midX, y: card.bounds.midY), to: nil),
                                                      modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: sourceWindow.windowNumber,
                                                      context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(card.onDragStart?(down) == true)
            finger.move(to: sourceWindow.convertPoint(fromScreen: targetPoint))
            #expect(target.sidebar.list.externalDropTarget != nil, "the target list resolves a place for a carried card")
            #expect(target.sidebar.list.debugInsertionLineInWindow() != nil, "the line shows for a carried card")
            finger.release(at: sourceWindow.convertPoint(fromScreen: targetPoint))
            #expect(Library.shared.spaceID(ofBookmark: favorite.id) == space)
            _ = pin
        }
    }

    @Test func aCarriedFavoriteSetShowsItsLineOnAnotherWindowsList() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = (0..<2).map { makeFavorite("F\($0)", in: profile) }
            _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin")!, title: "Pin", to: space))
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager, at: 0)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            target.sidebar.list.reload(animated: false)
            target.sidebar.list.layoutSubtreeIfNeeded()
            let row = try #require(target.sidebar.list.debugRows().first { $0.0.hasPrefix("pin:") }?.1)
            let targetPoint = screenPoint(NSPoint(x: row.midX, y: row.midY), in: try #require(target.window))
            for favorite in favorites {
                let card = try #require(source.sidebar.favorites.tile(for: favorite.id) as? FavoriteTile)
                card.onClick?(click(.command))
            }
            let card = try #require(source.sidebar.favorites.tile(for: favorites[0].id) as? FavoriteTile)
            let sourceWindow = try #require(source.window)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown,
                                                      location: card.convert(NSPoint(x: card.bounds.midX, y: card.bounds.midY), to: nil),
                                                      modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: sourceWindow.windowNumber,
                                                      context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(card.onDragStart?(down) == true)
            finger.move(to: sourceWindow.convertPoint(fromScreen: targetPoint))
            #expect(target.sidebar.list.externalDropTarget != nil, "the target list resolves a place for a carried set")
            #expect(target.sidebar.list.debugInsertionLineInWindow() != nil, "the line shows for a carried set")
            finger.release(at: sourceWindow.convertPoint(fromScreen: targetPoint))
        }
    }

    @Test func aCardSetShowsItsBarOnPinnedTiles() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = (0..<2).map { makeFavorite("F\($0)", in: profile) }
            _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin")!, title: "Pin", to: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let tiles = controller.sidebar.pinnedTiles
            let pin = try #require(tiles.tileIDs.first)
            let tile = try #require(tiles.tile(for: pin))
            let point = controller.window!.convertPoint(toScreen: tile.convert(NSPoint(x: 2, y: tile.bounds.midY), to: nil))
            let grid = controller.sidebar.favorites
            grid.draggingIDs = favorites.map(\.id)
            _ = grid.onDragMove?(favorites[0], point)
            #expect(tiles.isDropTarget, "the tile row takes the set")
            #expect(!tiles.debugDropState().contains("barHidden=true"), "the tile bar shows: \(tiles.debugDropState())")
        }
    }

    @Test func aMixedCardSetLandsOnAnotherWindowsPins() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = makeFavorite("F", in: profile)
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin")!, title: "Pin", to: space))
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager, at: 0)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            _ = targetManager.newTab(url: URL(string: "https://example.com/target-tab")!, spaceID: space, select: false)
            target.sidebar.list.reload(animated: false)
            target.sidebar.list.layoutSubtreeIfNeeded()
            let row = try #require(target.sidebar.list.debugRows().first { $0.0.hasPrefix("tab:") }?.1)
            let targetPoint = screenPoint(NSPoint(x: row.midX, y: row.midY), in: try #require(target.window))
            let fCard = try #require(source.sidebar.favorites.tile(for: favorite.id) as? FavoriteTile)
            let pCard = try #require(source.sidebar.pinnedTiles.tile(for: pin.id) as? FavoriteTile)
            fCard.onClick?(click(.command))
            pCard.onClick?(click(.command))
            let sourceWindow = try #require(source.window)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown,
                                                      location: fCard.convert(NSPoint(x: fCard.bounds.midX, y: fCard.bounds.midY), to: nil),
                                                      modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: sourceWindow.windowNumber,
                                                      context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(fCard.onDragStart?(down) == true)
            finger.move(to: sourceWindow.convertPoint(fromScreen: targetPoint))
            #expect(target.sidebar.list.externalDropTarget != nil, "a mixed set resolves a place")
            #expect(target.sidebar.list.debugInsertionLineInWindow() != nil, "a mixed set shows its line")
            finger.release(at: sourceWindow.convertPoint(fromScreen: targetPoint))
            #expect(!Library.shared.isFavorite(favorite.id), "the favourite lands as a tab")
            #expect(targetManager.tabs(in: space).contains { $0.displayTitle == "F" })
        }
    }

    @Test func aCardSetMovesToAnotherWindowsSpace() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let targetProfile = Library.shared.addProfile(name: "Card space target profile")
            let other = Library.shared.addSpace(name: "Card space target", profile: targetProfile.id).id
            let profile = Library.shared.profileID(ofSpace: personal)
            let favorite = makeFavorite("F", in: profile)
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager, at: 0)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            load(favorite, in: sourceManager)
            target.moveCardSet([.bookmark(favorite.id)], toSpace: other, from: source)
            let sheets = target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "one profile question, got \(sheets.count)")
            sheets.first?.debugConfirm()
            #expect(Library.shared.profileID(ofFavorite: favorite.id) == targetProfile.id)
            #expect(Library.shared.favoriteTiles(in: targetProfile.id).contains { $0.0.id == favorite.id })
            #expect(targetManager.tabs(in: other).isEmpty, "a favorite is not turned into a tab")
            target.sidebarUndo.undo()
            #expect(Library.shared.isFavorite(favorite.id))
            #expect(Library.shared.profileID(ofFavorite: favorite.id) == profile)
        }
    }

    @Test func aDropOnAnotherWindowsSpaceDotNeverLoadsInTheVisibleProfile() throws {
        try withLibrary {
            let home = Library.shared.spaces[0].id
            let personal = Library.shared.profileID(ofSpace: home)
            let destination = Library.shared.addSpace(name: "Later", profile: personal).id
            let work = Library.shared.addProfile(name: "Work")
            let visible = Library.shared.addSpace(name: "Work tabs", profile: work.id).id
            let favorite = makeFavorite("Favorite", in: personal)
            let sourceManager = TabManager(spaceID: home)
            let targetManager = TabManager(spaceID: visible)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            _ = tab("Stays", "stays", in: home, of: sourceManager)
            let moving = tab("Moves", "moves", in: home, of: sourceManager)
            let page = moving.ensureWebView()
            target.moveCardSet([.bookmark(favorite.id), .tab(moving.id)], toSpace: destination, from: source)
            #expect(!target.root.overlay.subviews.contains { $0 is ConfirmSheet })
            #expect(targetManager.currentSpaceID == visible)
            #expect(targetManager.tabs(in: destination).contains { $0 === moving })
            #expect(moving.webView === page)
            #expect(Library.shared.profileID(ofFavorite: favorite.id) == personal)

            // Undo belongs to the original space even if the source window has switched profiles.
            sourceManager.switchToSpace(visible)
            target.sidebarUndo.undo()
            #expect(sourceManager.tabs(in: home).contains { $0 === moving })
            #expect(moving.webView === page)
        }
    }

    @Test func aCarriedFavoriteSetLandsOnAnotherProfilesFavorites() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let personalProfile = Library.shared.profileID(ofSpace: personal)
            let profile = Library.shared.addProfile(name: "Card target")
            let other = Library.shared.addSpace(name: "Card target space", profile: profile.id).id
            let favorites = (0..<2).map { makeFavorite("F\($0)", in: personalProfile) }
            let targetFav = try #require(Library.shared.addFavorite(url: URL(string: "https://example.com/target")!, title: "Target", in: profile.id) as Bookmark?)
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager, at: 0)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            load(favorites[0], in: sourceManager)
            for favorite in favorites {
                let card = try #require(source.sidebar.favorites.tile(for: favorite.id) as? FavoriteTile)
                card.onClick?(click(.command))
            }
            let card = try #require(source.sidebar.favorites.tile(for: favorites[0].id) as? FavoriteTile)
            let sourceWindow = try #require(source.window)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown,
                                                      location: card.convert(NSPoint(x: card.bounds.midX, y: card.bounds.midY), to: nil),
                                                      modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: sourceWindow.windowNumber,
                                                      context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let targetCard = try #require(target.sidebar.favorites.tile(for: targetFav.id))
            let targetPoint = try #require(target.window).convertPoint(toScreen: targetCard.convert(
                NSPoint(x: 2, y: targetCard.bounds.midY), to: nil))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(card.onDragStart?(down) == true)
            finger.move(to: sourceWindow.convertPoint(fromScreen: targetPoint))
            #expect(target.sidebar.favorites.isDropTarget, "the target favourites grid takes the set")
            #expect(target.sidebar.list.debugInsertionLine == nil,
                    "no list line beside the favourites bar: \(String(describing: target.sidebar.list.debugInsertionLine))")
            #expect(!target.sidebar.favorites.debugDropState().contains("barHidden=true"),
                    "the favourites bar shows: \(target.sidebar.favorites.debugDropState())")
            finger.release(at: sourceWindow.convertPoint(fromScreen: targetPoint))
            #expect(target.sidebar.favorites.debugDropState().contains("barHidden=true"), "the bar goes on release")
            #expect(target.sidebar.list.debugInsertionLine == nil, "the list line goes on release")
            #expect(source.cardPick.ids.isEmpty, "the moved cards let their marks go")
            let sheets = target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "one profile question, got \(sheets.count)")
            sheets.first?.debugConfirm()
            #expect(favorites.allSatisfy { Library.shared.profileID(ofFavorite: $0.id) == profile.id })
        }
    }

    @Test(arguments: [false, true])
    func pickedFavoritesAskBeforePinningInAnotherProfileInTheSameWindow(confirm: Bool) throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let home = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: home)
            let work = Library.shared.addProfile(name: "Work")
            let target = Library.shared.addSpace(name: "Work tabs", profile: work.id).id
            let favorites = [makeFavorite("First", in: profile), makeFavorite("Second", in: profile)]
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/base")!, title: "Base", to: target))
            let manager = TabManager(spaceID: home)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            load(favorites[0], in: manager)
            let grid = controller.sidebar.favorites
            try pick(grid, favorites.map(\.id))
            grid.onDragBegin?(favorites[0], .zero)
            controller.listSwitchSpaceDuringDrag(target)
            controller.reloadPinnedTiles()
            let tiles = controller.sidebar.pinnedTiles
            tiles.isDropTarget = true
            tiles.debugSetDrop(0)
            let point = try #require(controller.window).convertPoint(toScreen: NSPoint(x: 100, y: 300))
            let drop = grid.onDrop?(favorites[0], point)
            #expect(drop?.handled == true)
            grid.onDragEnd?(false)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            try #require(sheets.count == 1)
            #expect(favorites.allSatisfy { Library.shared.profileID(ofFavorite: $0.id) == profile })
            #expect(Library.shared.bookmarks(in: target).map(\.id) == [pin.id])
            if confirm {
                sheets[0].debugConfirm()
                #expect(Library.shared.bookmarks(in: target).map(\.id) == favorites.map(\.id) + [pin.id])
                controller.sidebarUndo.undo()
            } else {
                sheets[0].debugCancel()
                #expect(manager.currentSpaceID == home)
            }
            #expect(favorites.allSatisfy { Library.shared.profileID(ofFavorite: $0.id) == profile })
            #expect(Library.shared.bookmarks(in: target).map(\.id) == [pin.id])
        }
    }

    @Test func aCarriedPinnedSetLandsOnAnotherSpaceTiles() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let personal = Library.shared.spaces[0].id
            let other = Library.shared.addSpace(name: "Tile space target").id
            let pins = (0..<2).map {
                Library.shared.addBookmark(url: URL(string: "https://example.com/from\($0)")!, title: "From\($0)", to: personal)!
            }
            let targetPin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/to")!, title: "To", to: other))
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager, at: 0)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            source.reloadPinnedTiles(); target.reloadPinnedTiles()
            source.sidebar.layoutSubtreeIfNeeded(); target.sidebar.layoutSubtreeIfNeeded()
            for pin in pins {
                let card = try #require(source.sidebar.pinnedTiles.tile(for: pin.id) as? FavoriteTile)
                card.onClick?(click(.command))
            }
            let card = try #require(source.sidebar.pinnedTiles.tile(for: pins[0].id) as? FavoriteTile)
            let sourceWindow = try #require(source.window)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown,
                                                      location: card.convert(NSPoint(x: card.bounds.midX, y: card.bounds.midY), to: nil),
                                                      modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                      windowNumber: sourceWindow.windowNumber,
                                                      context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let targetCard = try #require(target.sidebar.pinnedTiles.tile(for: targetPin.id))
            let targetPoint = try #require(target.window).convertPoint(toScreen: targetCard.convert(
                NSPoint(x: 2, y: targetCard.bounds.midY), to: nil))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(card.onDragStart?(down) == true)
            finger.move(to: sourceWindow.convertPoint(fromScreen: targetPoint))
            #expect(target.sidebar.pinnedTiles.isDropTarget, "the target tile row takes the set")
            #expect(target.sidebar.list.debugInsertionLine == nil,
                    "no list line beside the tile bar: \(String(describing: target.sidebar.list.debugInsertionLine))")
            #expect(!target.sidebar.pinnedTiles.debugDropState().contains("barHidden=true"),
                    "the tile bar shows: \(target.sidebar.pinnedTiles.debugDropState())")
            let listPoint = try #require(target.window).convertPoint(toScreen: target.sidebar.list.convert(
                NSPoint(x: 30, y: target.sidebar.list.bounds.midY), to: nil))
            finger.move(to: sourceWindow.convertPoint(fromScreen: listPoint))
            #expect(target.sidebar.pinnedTiles.debugDropState().contains("barHidden=true"),
                    "the tile bar goes when the list takes the pointer: \(target.sidebar.pinnedTiles.debugDropState())")
            #expect(target.sidebar.list.debugInsertionLine != nil, "the list line shows")
            finger.move(to: sourceWindow.convertPoint(fromScreen: targetPoint))
            #expect(target.sidebar.list.debugInsertionLine == nil, "the list line goes when the tiles take the pointer")
            #expect(!target.sidebar.pinnedTiles.debugDropState().contains("barHidden=true"),
                    "the tile bar returns: \(target.sidebar.pinnedTiles.debugDropState())")
            finger.release(at: sourceWindow.convertPoint(fromScreen: targetPoint))
            #expect(target.sidebar.pinnedTiles.debugDropState().contains("barHidden=true"), "the tile bar goes on release")
            #expect(target.sidebar.list.debugInsertionLine == nil, "the list line goes on release")
            #expect(pins.allSatisfy { Library.shared.spaceID(ofBookmark: $0.id) == other })
        }
    }

    @Test func aPickedPinnedTileSetNeverOffersASplit() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let pins = (0..<3).map {
                Library.shared.addBookmark(url: URL(string: "https://example.com/p\($0)")!, title: "P\($0)", to: space)!
            }
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.pinnedTiles
            let a = try #require(grid.tile(for: pins[0].id) as? FavoriteTile)
            let b = try #require(grid.tile(for: pins[1].id) as? FavoriteTile)
            let middle = b.convert(NSPoint(x: b.bounds.midX, y: b.bounds.midY), to: grid)
            let carried = TabManager.RowPage.pinned(pins[0].id)
            // One card still offers the split on the tile's middle.
            grid.debugAim(at: middle, carrying: carried, moving: a, multiple: false)
            #expect(grid.splitTarget?.id == pins[1].id)
            // A picked set never does: it takes the gap on the tile's near side instead.
            grid.debugSetDrop(nil)
            grid.debugAim(at: middle, carrying: carried, moving: a, multiple: true)
            #expect(grid.splitTarget == nil, "a set never shows a split ring")
            #expect(grid.dropIndex == 1)
        }
    }

    @Test func aMultiFavoriteSetShowsNoSplitOnATile() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = (0..<2).map { makeFavorite("F\($0)", in: profile) }
            let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/g")!, title: "G", to: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let tile = try #require(controller.sidebar.pinnedTiles.tile(for: g.id))
            let point = controller.window!.convertPoint(toScreen: tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil))
            let grid = controller.sidebar.favorites
            grid.draggingIDs = favorites.map(\.id)
            _ = grid.onDragMove?(favorites[0], point)
            #expect(controller.sidebar.pinnedTiles.splitTarget == nil, "two cards never offer a split")
            // One card still does.
            controller.sidebar.pinnedTiles.isDropTarget = false
            grid.draggingIDs = [favorites[0].id]
            _ = grid.onDragMove?(favorites[0], point)
            #expect(controller.sidebar.pinnedTiles.splitTarget?.id == g.id)
        }
    }

    @Test func aFavoriteAndPinnedCardDragTogetherOntoATile() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = makeFavorite("F", in: profile)
            let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/g")!, title: "G", to: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let tiles = controller.sidebar.pinnedTiles
            let favorites = controller.sidebar.favorites
            let fCard = try #require(favorites.tile(for: favorite.id) as? FavoriteTile)
            let gCard = try #require(tiles.tile(for: g.id) as? FavoriteTile)
            fCard.onClick?(click(.command))
            gCard.onClick?(click(.command))
            #expect(controller.cardPick.ids == [favorite.id, g.id])
            favorites.draggingIDs = [favorite.id]
            let point = controller.window!.convertPoint(toScreen: gCard.convert(NSPoint(x: gCard.bounds.midX, y: gCard.bounds.midY), to: nil))
            _ = favorites.onDragMove?(favorite, point)
            #expect(tiles.splitTarget == nil, "the whole set never offers a split")
            _ = favorites.onDrop?(favorite, point)
            #expect(!Library.shared.isFavorite(favorite.id))
            #expect(Library.shared.bookmarks(in: space).contains { $0.id == favorite.id })
            #expect(Library.shared.bookmarks(in: space).contains { $0.id == g.id })
        }
    }

    @Test func pickedCardsLandOnPinnedRowsAsOneUndo() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = (0..<3).map { makeFavorite("F\($0)", in: profile) }
            let a = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/a")!, title: "A", to: space))
            let b = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/b")!, title: "B", to: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let frames = rows(list)
            let rowA = try #require(frames["pin:A"]), rowB = try #require(frames["pin:B"])
            let point = screenPoint(NSPoint(x: rowA.midX, y: rowA.minY + 2), in: try #require(controller.window))
            let grid = controller.sidebar.favorites
            try pick(grid, favorites.map(\.id))
            let dropped = grid.onDrop?(favorites[0], point)
            #expect(dropped?.handled == true)
            // Every card is a pinned row now, above A, in grid order.
            #expect(favorites.allSatisfy { !Library.shared.isFavorite($0.id) })
            let order = Library.shared.bookmarks(in: space).map(\.id)
            #expect(Array(order.prefix(3)) == favorites.map(\.id))
            #expect(order.dropFirst(3).prefix(2) == [a.id, b.id])
            // One undo puts the three cards back and takes the pins away.
            controller.sidebarUndo.undo()
            #expect(favorites.allSatisfy { Library.shared.isFavorite($0.id) })
            #expect(Library.shared.bookmarks(in: space).map(\.id) == [a.id, b.id])
        }
    }

    @Test func pickedCardsBecomeTabsInOrder() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = [makeFavorite("One", in: profile), makeFavorite("Two", in: profile)]
            let manager = TabManager(spaceID: space)
            let existing = manager.newTab(url: URL(string: "https://example.com/existing")!, spaceID: space, select: false)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let tabRow = try #require(rows(list).keys.first { $0.hasPrefix("tab:") }.flatMap { rows(list)[$0] })
            let point = screenPoint(NSPoint(x: tabRow.midX, y: tabRow.midY), in: try #require(controller.window))
            let grid = controller.sidebar.favorites
            try pick(grid, favorites.map(\.id))
            _ = grid.onDrop?(favorites[0], point)
            #expect(favorites.allSatisfy { !Library.shared.isFavorite($0.id) })
            let titles = manager.tabs(in: space).map(\.displayTitle)
            #expect(titles.contains("One") && titles.contains("Two"))
            #expect(titles.firstIndex(of: "One")! < titles.firstIndex(of: "Two")!)
            #expect(titles.contains(existing.displayTitle))
        }
    }

    @Test func pickedCardsMoveToAnotherWindowsFavorites() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = (0..<3).map { makeFavorite("F\($0)", in: profile) }
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager, at: 0)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            load(favorites[0], in: sourceManager)
            target.sidebar.favorites.isDropTarget = true
            target.sidebar.favorites.debugSetDrop(0)
            _ = target.takeCardSet(favorites.map { .bookmark($0.id) }, from: source, at: .zero)
            let order = Library.shared.favoriteTiles(in: profile).map(\.0.id)
            #expect(Array(order.prefix(3)) == favorites.map(\.id))
        }
    }

    @Test func pickedTilesMoveToAnotherWindowsPinnedTiles() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let lead = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/lead")!, title: "Lead", to: space))
            let pins = (0..<3).map {
                Library.shared.addBookmark(url: URL(string: "https://example.com/p\($0)")!, title: "P\($0)", to: space)!
            }
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager, at: 0)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            source.reloadPinnedTiles(); target.reloadPinnedTiles()
            source.sidebar.layoutSubtreeIfNeeded(); target.sidebar.layoutSubtreeIfNeeded()
            target.sidebar.pinnedTiles.isDropTarget = true
            target.sidebar.pinnedTiles.debugSetDrop(0)
            _ = target.takeCardSet(pins.map { .bookmark($0.id) }, from: source, at: .zero)
            #expect(Array(Library.shared.bookmarks(in: space).map(\.id).prefix(3)) == pins.map(\.id))
            #expect(Library.shared.bookmarks(in: space).map(\.id).last == lead.id)
        }
    }

    @Test func aPinnedSplitCountsAsOneCard() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let a = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/a")!, title: "A", to: space))
            let b = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/b")!, title: "B", to: space))
            let c = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/c")!, title: "C", to: space))
            Library.shared.joinPinned(b.id, beside: a.id, onRight: true)
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.pinnedTiles
            #expect(grid.tileIDs == [a.id, c.id])
            grid.onReorderSet?([a.id], 2)
            #expect(Library.shared.bookmarks(in: space).map(\.id) == [c.id, a.id, b.id])
        }
    }

    @Test func pickedCardsAcrossProfilesAskOnceAndUndoOnce() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let personalProfile = Library.shared.profileID(ofSpace: personal)
            let profile = Library.shared.addProfile(name: "Card set other")
            let other = Library.shared.addSpace(name: "Card set other space", profile: profile.id).id
            let favorites = [makeFavorite("One", in: personalProfile), makeFavorite("Two", in: personalProfile)]
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager, at: 0)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            target.sidebar.favorites.isDropTarget = true
            target.sidebar.favorites.debugSetDrop(0)
            load(favorites[0], in: sourceManager)
            _ = target.takeCardSet(favorites.map { .bookmark($0.id) }, from: source, at: .zero)
            let sheets = target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "one profile question, got \(sheets.count)")
            sheets.first?.debugConfirm()
            #expect(Array(Library.shared.favorites(in: profile.id).map(\.id).prefix(2)) == favorites.map(\.id))
            // One undo in the target puts both back in the first profile.
            target.sidebarUndo.undo()
            #expect(Array(Library.shared.favorites(in: personalProfile).map(\.id).suffix(2)) == favorites.map(\.id))
            #expect(Library.shared.favorites(in: profile.id).isEmpty)
                    }
    }

    @Test func aPrivateWindowNeitherTakesNorGivesPickedCards() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = [makeFavorite("One", in: profile), makeFavorite("Two", in: profile)]
            let normalManager = TabManager(spaceID: space)
            let privateManager = TabManager(spaceID: space, isPrivate: true)
            defer { normalManager.invalidate(); privateManager.invalidate() }
            let normal = window(normalManager, at: 0)
            let secret = window(privateManager, at: 700)
            defer { normal.window?.close(); secret.window?.close() }
            // A normal window's picked cards do not land in the private one.
            secret.sidebar.favorites.isDropTarget = true
            #expect(secret.takeCardSet(favorites.map { .bookmark($0.id) }, from: normal, at: .zero) == nil)
            #expect(favorites.allSatisfy { Library.shared.isFavorite($0.id) })
            // The private one gives none either.
            secret.sidebar.favorites.draggingIDs = favorites.map(\.id)
            let dropped = secret.sidebar.favorites.onDrop?(favorites[0], .zero)
            #expect(dropped?.handled != true)
            #expect(favorites.allSatisfy { Library.shared.isFavorite($0.id) })
        }
    }

    // MARK: Follow-up after the first manual pass

    private func menuItem(_ title: String, in menu: NSMenu) -> NSMenuItem? {
        menu.items.first { $0.title == title }
    }

    private func choose(_ item: NSMenuItem) {
        (item.representedObject as? SidebarMenus.Handler)?.run()
    }

    private func rgba(_ color: NSColor, in appearance: NSAppearance) -> [CGFloat] {
        var c = color
        appearance.performAsCurrentDrawingAppearance { c = color.usingColorSpace(.sRGB) ?? color }
        return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent]
    }

    private func rgba(_ color: CGColor?) -> [CGFloat] {
        let c = color.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) } ?? .clear
        return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent]
    }

    private func close(_ a: [CGFloat], _ b: [CGFloat]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) < 0.01 } }

    /// A window with a tree taller than its room: `tabs` regular tabs.
    private func tallWindow(_ manager: TabManager, tabs: Int, height: CGFloat = 520) throws -> (BrowserWindowController, NSWindow) {
        _ = (0..<tabs).map {
            manager.newTab(url: URL(string: "https://example.com/scroll/\($0)")!, spaceID: manager.currentSpaceID, select: false)
        }
        let controller = window(manager)
        let window = try #require(controller.window)
        window.setFrame(NSRect(x: 0, y: 0, width: 640, height: height), display: false)
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.layoutSubtreeIfNeeded()
        return (controller, window)
    }

    /// Starts the card's own drag and returns the finger that drives it.
    private func beginCardDrag(_ grid: FavoritesView, _ id: UUID) throws -> TouchCarry {
        let card = try #require(grid.tile(for: id) as? FavoriteTile)
        let window = try #require(card.window)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown,
                                                  location: card.convert(NSPoint(x: card.bounds.midX, y: card.bounds.midY), to: nil),
                                                  modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                  clickCount: 1, pressure: 1))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(card.onDragStart?(down) == true)
        return finger
    }

    private func point(_ row: NSRect, x: CGFloat? = nil, y: CGFloat? = nil, in window: NSWindow) -> NSPoint {
        screenPoint(NSPoint(x: x ?? row.midX, y: y ?? row.midY), in: window)
    }


    @Test func aPickedSplitGoesBesideTheRowItFollows() {
        let fa = UUID(), s1 = UUID(), s2 = UUID(), article = UUID(), a = UUID()
        let place = PinnedPlace(pages: [fa, article, a, s1, s2], folders: [],
                                splits: [PinnedSplit(left: s1, right: s2)])
        let drop = SidebarDrop(section: .bookmarks, index: 0, folder: nil,
                               place: .gap(above: nil, below: nil, depth: 0))
        let moved = place.moved([.bookmark(fa), .bookmark(s1), .bookmark(article), .bookmark(a)],
                                around: .bookmark(fa), to: drop)
        #expect(moved?.pages == [fa, s1, s2, article, a], "actual \(String(describing: moved?.pages))")
    }

    @Test func aPickedSetIntoAnEmptyFolderKeepsSidebarOrder() {
        let fa = UUID(), s1 = UUID(), s2 = UUID(), article = UUID(), a = UUID(), e = UUID(), away = UUID()
        var folder = BookmarkFolder(name: "Away")
        folder.id = away
        let place = PinnedPlace(pages: [fa, s1, s2, article, a, e], folders: [folder],
                                splits: [PinnedSplit(left: s1, right: s2)])
        let drop = SidebarDrop(section: .bookmarks, index: 0, folder: away, place: .onto(.folder(away)))
        let moved = place.moved([.bookmark(fa), .bookmark(s1), .bookmark(article), .bookmark(a), .bookmark(e)],
                                around: .bookmark(a), to: drop)
        #expect(moved?.pages == [fa, s1, s2, article, a, e], "actual \(String(describing: moved?.pages))")
        #expect(moved?.folders.first?.bookmarkIDs == [fa, s1, s2, article, a, e],
                "actual \(String(describing: moved?.folders.first?.bookmarkIDs))")
    }

    @Test func aMixedCardAndRowSetLandsInOrderOnPinnedRows() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let other = Library.shared.addSpace(name: "Order target").id
            let favorite = makeFavorite("Order FA", in: profile)
            let s1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/order/s1")!, title: "S1", to: space))
            let s2 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/order/s2")!, title: "S2", to: space))
            Library.shared.joinPinned(s2.id, beside: s1.id, onRight: true)
            let article = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/order/article")!, title: "Article", to: space))
            let a = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/order/a")!, title: "A", to: space))
            let feed = try #require(Library.shared.addFolder(named: "Feed", with: [article.id], in: space))
            Library.shared.setFolderOpen(feed.id, true)
            let work = try #require(Library.shared.addFolder(named: "Work", with: [a.id], in: space))
            Library.shared.setFolderOpen(work.id, true)
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager, at: 0)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            let drop = SidebarDrop(section: .bookmarks, index: 0, folder: nil,
                                   place: .gap(above: nil, below: nil, depth: 0))
            // Selected out of visual order: A before S1 and the article.
            _ = target.listMovePickedToWindow([.bookmark(favorite.id), .bookmark(a.id), .bookmark(s1.id), .bookmark(article.id)],
                                              around: .bookmark(favorite.id), to: drop, from: source)
            let landed = Library.shared.bookmarks(in: other).map(\.id)
            #expect(landed == [favorite.id, s1.id, s2.id, article.id, a.id],
                    "actual \(Library.shared.bookmarks(in: other).map(\.title))")
            _ = s2
        }
    }

    @Test func aSameWindowSetLandsInSidebarOrderOnPinnedRows() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = makeFavorite("Same FA", in: profile)
            let s1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/same/s1")!, title: "Same S1", to: space))
            let s2 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/same/s2")!, title: "Same S2", to: space))
            Library.shared.joinPinned(s2.id, beside: s1.id, onRight: true)
            let article = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/same/article")!, title: "Same Article", to: space))
            let a = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/same/a")!, title: "Same A", to: space))
            let feed = try #require(Library.shared.addFolder(named: "Same Feed", with: [article.id], in: space))
            Library.shared.setFolderOpen(feed.id, true)
            let work = try #require(Library.shared.addFolder(named: "Same Work", with: [a.id], in: space))
            Library.shared.setFolderOpen(work.id, true)
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let drop = SidebarDrop(section: .bookmarks, index: 0, folder: nil,
                                   place: .gap(above: nil, below: nil, depth: 0))
            // Clicked out of visual order: A before S1 and the article.
            controller.listMovePicked([.bookmark(favorite.id), .bookmark(a.id), .bookmark(s1.id), .bookmark(article.id)],
                                      around: .bookmark(favorite.id), to: drop, in: space)
            let selected = Set([favorite.id, s1.id, s2.id, article.id, a.id])
            let landed = Library.shared.bookmarks(in: space).map(\.id).filter { selected.contains($0) }
            #expect(landed == [favorite.id, s1.id, s2.id, article.id, a.id],
                    "actual \(Library.shared.bookmarks(in: space).map(\.title))")
        }
    }

    @Test func aMixedCardAndRowSetLandsInSidebarOrderInsideAFolder() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let other = Library.shared.addSpace(name: "Folder order target", profile: profile).id
            let favorite = makeFavorite("Folder FA", in: profile)
            let s1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/folder/s1")!, title: "Folder S1", to: space))
            let s2 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/folder/s2")!, title: "Folder S2", to: space))
            Library.shared.joinPinned(s2.id, beside: s1.id, onRight: true)
            let article = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/folder/article")!, title: "Folder Article", to: space))
            let a = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/folder/a")!, title: "Folder A", to: space))
            let e = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/folder/e")!, title: "Folder E", to: space))
            let feed = try #require(Library.shared.addFolder(named: "Folder Feed", with: [article.id], in: space))
            Library.shared.setFolderOpen(feed.id, true)
            let work = try #require(Library.shared.addFolder(named: "Folder Work", with: [a.id, e.id], in: space))
            Library.shared.setFolderOpen(work.id, true)
            let away = try #require(Library.shared.addFolder(named: "Folder Away", with: [], in: other))
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager, at: 0)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            source.reloadPinnedTiles()
            source.sidebar.layoutSubtreeIfNeeded()
            let list = source.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let grid = source.sidebar.favorites
            let tiles = source.sidebar.pinnedTiles
            #expect(tiles.tileIDs.contains(s1.id), "the split card shows among the pinned tiles")
            try #require(grid.tile(for: favorite.id) as? FavoriteTile).onClick?(click(.command))
            try #require(tiles.tile(for: s1.id) as? FavoriteTile).onClick?(click(.command))
            list.mark(pins: [article.id, a.id, e.id])
            #expect(list.marked == [.bookmark(article.id), .bookmark(a.id), .bookmark(e.id)],
                    "actual \(list.marked)")
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(list.debugBeginDrag("pin:Folder A"), "the marked row starts the set's drag")
            let carried = list.debugDragTogether().compactMap { item -> UUID? in
                if case .bookmark(let id) = item { id } else { nil }
            }
            #expect(carried == [favorite.id, s1.id, article.id, a.id, e.id],
                    "the carried stack is in sidebar order, actual \(list.debugDragTogether())")
            finger.cancel()
            target.sidebar.list.reload(animated: false)
            target.sidebar.list.layoutSubtreeIfNeeded()
            let shuffled: [SidebarItem] = [.bookmark(e.id), .bookmark(favorite.id), .bookmark(article.id),
                                           .bookmark(a.id), .bookmark(s1.id)]
            #expect(source.sidebar.favorites.tileIDs == [favorite.id],
                    "favorites tiles \(source.sidebar.favorites.tileIDs)")
            #expect(source.sidebar.pinnedTiles.tileIDs == [s1.id],
                    "pinned tiles \(source.sidebar.pinnedTiles.tileIDs)")
            let ordered = source.sidebar.list.sidebarOrdered(shuffled)
            #expect(ordered == [.bookmark(favorite.id), .bookmark(s1.id), .bookmark(article.id), .bookmark(a.id), .bookmark(e.id)],
                    "source order \(ordered), items \(source.sidebar.list.itemOrder())")
            let drop = SidebarDrop(section: .bookmarks, index: 0, folder: away.id, place: .onto(.folder(away.id)))
            // Dropped as clicked: the set's order must come from the source sidebar, not from this array.
            _ = target.listMovePickedToWindow(shuffled, around: .bookmark(a.id), to: drop, from: source)
            let landed = Library.shared.folder(away.id)?.bookmarkIDs ?? []
            #expect(landed == [favorite.id, s1.id, s2.id, article.id, a.id, e.id],
                    "the folder holds the set in sidebar order, actual \(landed.map { Library.shared.bookmark($0)?.title ?? "?" })")
        }
    }

    @Test func aPickedSetFollowsTheSidebarOrderNotTheClickOrder() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = makeFavorite("Order Card", in: profile)
            let tileA = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/order/a")!, title: "Tile A", to: space))
            let tileB = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/order/b")!, title: "Tile B", to: space))
            Library.shared.joinPinned(tileB.id, beside: tileA.id, onRight: true)
            let rowOne = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/order/one")!, title: "Order One", to: space))
            let rowTwo = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/order/two")!, title: "Order Two", to: space))
            let folder = try #require(Library.shared.addFolder(named: "Rows", with: [rowOne.id, rowTwo.id], in: space))
            Library.shared.setFolderOpen(folder.id, true)
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let favorites = controller.sidebar.favorites
            let tiles = controller.sidebar.pinnedTiles
            // Picked in reverse of the sidebar's order.
            try #require(tiles.tile(for: tileA.id) as? FavoriteTile).onClick?(click(.command))
            try #require(favorites.tile(for: favorite.id) as? FavoriteTile).onClick?(click(.command))
            list.mark(pins: [rowTwo.id, rowOne.id])
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(list.debugBeginDrag("pin:Order Two"))
            let order = list.debugDragTogether().compactMap { item -> UUID? in
                if case .bookmark(let id) = item { id } else { nil }
            }
            #expect(order == [favorite.id, tileA.id, rowOne.id, rowTwo.id],
                    "actual \(order)")
        }
    }

    @Test func aMixedCardAndRowSetMovesToASpace() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let other = Library.shared.addSpace(name: "Mixed space target").id
            let favorite = makeFavorite("Mixed Card", in: profile)
            let splitA = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/mixed/a")!, title: "Split A", to: space))
            let splitB = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/mixed/b")!, title: "Split B", to: space))
            Library.shared.joinPinned(splitB.id, beside: splitA.id, onRight: true)
            let rowOne = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/mixed/one")!, title: "Row One", to: space))
            let rowTwo = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/mixed/two")!, title: "Row Two", to: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.listMovePickedToSpace([.bookmark(favorite.id), .bookmark(splitA.id), .bookmark(rowOne.id), .bookmark(rowTwo.id)],
                                             spaceID: other, from: nil, at: Int.max, select: false)
            #expect(Library.shared.isFavorite(favorite.id), "a space in the same profile already has the favorite")
            #expect(!manager.tabs(in: other).contains { $0.displayTitle == "Mixed Card" },
                    "the favorite is not turned into a tab, actual \(manager.tabs(in: other).map(\.displayTitle))")
            #expect(Library.shared.spaceID(ofBookmark: splitA.id) == other && Library.shared.spaceID(ofBookmark: splitB.id) == other,
                    "both pages of the split card move")
            #expect(Library.shared.spaceID(ofBookmark: rowOne.id) == other && Library.shared.spaceID(ofBookmark: rowTwo.id) == other)
            controller.sidebarUndo.undo()
            #expect(Library.shared.isFavorite(favorite.id))
        }
    }

    @Test func aDroppedRowSetReleasesItsMarks() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let pins = (0..<3).map {
                Library.shared.addBookmark(url: URL(string: "https://example.com/marks/\($0)")!, title: "Mark \($0)", to: space)!
            }
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let list = controller.sidebar.list
            let window = try #require(controller.window)
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            list.mark(pins: [pins[0].id, pins[1].id])
            #expect(list.marked.count == 2)
            let frames = rows(list)
            let startFrame = try #require(frames["pin:Mark 0"])
            let endFrame = try #require(frames["pin:Mark 2"])
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(list.debugBeginDrag("pin:Mark 0"))
            let point = window.convertPoint(fromScreen: screenPoint(NSPoint(x: endFrame.midX, y: endFrame.maxY + 6), in: window))
            finger.move(to: point)
            finger.release(at: point)
            #expect(list.marked.isEmpty, "the dropped rows let their marks go")
            _ = startFrame
        }
    }

    @Test func aFavoriteCardSetScrollsTheTreeWhileCarried() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = [makeFavorite("Scroll A", in: profile), makeFavorite("Scroll B", in: profile)]
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let (controller, window) = try tallWindow(manager, tabs: 40)
            defer { controller.window?.close() }
            let list = controller.sidebar.list
            let grid = controller.sidebar.favorites
            try pick(grid, favorites.map(\.id))
            let finger = try beginCardDrag(grid, favorites[0].id)
            defer { finger.cancel() }
            let middle = list.convert(NSPoint(x: 30, y: list.visibleRect.midY), to: nil)
            finger.move(to: middle)
            #expect(list.debugInsertionLine != nil, "the carried set is over the tree")
            #expect(SidebarListView.list(at: window.convertPoint(toScreen: middle)) != nil, "the tree is found")
            #expect(list.bounds.height > (list.enclosingScrollView?.contentView.bounds.height ?? 0), "the tree is taller than its room")
            let before = try #require(list.debugDragClipOffset())
            finger.scroll(by: -120)
            let after = try #require(list.debugDragClipOffset())
            #expect(after > before, "a carried favourite set scrolls the tree: \(before) -> \(after)")
        }
    }

    @Test func aPinnedCardSetScrollsTheTreeWhileCarried() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let pins = (0..<2).map {
                Library.shared.addBookmark(url: URL(string: "https://example.com/scroll/p\($0)")!, title: "P\($0)", to: space)!
            }
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let (controller, window) = try tallWindow(manager, tabs: 40)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let list = controller.sidebar.list
            let grid = controller.sidebar.pinnedTiles
            try pick(grid, pins.map(\.id))
            let finger = try beginCardDrag(grid, pins[0].id)
            defer { finger.cancel() }
            let middle = list.convert(NSPoint(x: 30, y: list.visibleRect.midY), to: nil)
            finger.move(to: middle)
            #expect(list.debugInsertionLine != nil, "the carried set is over the tree")
            #expect(SidebarListView.list(at: window.convertPoint(toScreen: middle)) != nil, "the tree is found")
            #expect(list.bounds.height > (list.enclosingScrollView?.contentView.bounds.height ?? 0), "the tree is taller than its room")
            let before = try #require(list.debugDragClipOffset())
            finger.scroll(by: -120)
            let after = try #require(list.debugDragClipOffset())
            #expect(after > before, "a carried pinned set scrolls the tree: \(before) -> \(after)")
        }
    }

    @Test func aCardSetInsertsUnderTheMainParentOfANestedTab() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = [makeFavorite("Nested One", in: profile), makeFavorite("Nested Two", in: profile)]
            let manager = TabManager(spaceID: space)
            let parent = tab("Parent", "nested/parent", in: space, of: manager)
            let child = tab("Child", "nested/child", in: space, of: manager)
            #expect(manager.nest(child, deeper: true))
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let list = controller.sidebar.list
            let window = try #require(controller.window)
            let grid = controller.sidebar.favorites
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            try pick(grid, favorites.map(\.id))
            let childRow = try #require(rows(list)["tab:" + child.displayTitle])
            let underParent = point(childRow, x: SidebarListView.indent(depth: 1) + 2, y: childRow.minY + 2, in: window)
            _ = grid.onDragMove?(favorites[0], underParent)
            let drop = try #require(list.externalDropTarget)
            #expect(drop.folder == parent.id, "the set goes under the nested tab's parent")
            let nestedDrop = grid.onDrop?(favorites[0], underParent)
            #expect(nestedDrop?.handled == true)
            let landed = manager.tabs(in: space).filter { $0.title == "Nested One" || $0.title == "Nested Two" }
            #expect(landed.count == 2, "both cards became tabs")
            #expect(landed.allSatisfy { $0.parentID == parent.id },
                    "actual \(landed.map { "\($0.displayTitle):\(String(describing: $0.parentID))" })")
            #expect(landed.map(\.title) == ["Nested One", "Nested Two"], "in set order")
        }
    }

    @Test func aPrivateWindowLeavesNoInsertionLineAfterACardDrag() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = [makeFavorite("Private One", in: profile), makeFavorite("Private Two", in: profile)]
            let normalManager = TabManager(spaceID: space)
            let privateManager = TabManager(spaceID: space, isPrivate: true)
            defer { normalManager.invalidate(); privateManager.invalidate() }
            let normal = window(normalManager, at: 0)
            let secret = window(privateManager, at: 700)
            defer { normal.window?.close(); secret.window?.close() }
            secret.sidebar.list.reload(animated: false)
            secret.sidebar.layoutSubtreeIfNeeded()
            let secretWindow = try #require(secret.window)
            let target = try #require(normal.window).convertPoint(fromScreen: screenPoint(NSPoint(x: 30, y: secret.sidebar.list.bounds.midY), in: secretWindow))
            let grid = normal.sidebar.favorites
            try pick(grid, favorites.map(\.id))

            func expectNoAim(_ note: String) {
                #expect(secret.sidebar.list.debugInsertionLine == nil, "no list line \(note)")
                #expect(secret.sidebar.list.externalDropTarget == nil, "no list target \(note)")
                #expect(secret.sidebar.favorites.debugDropState().contains("barHidden=true"), "no card bar \(note)")
                #expect(secret.sidebar.pinnedTiles.debugDropState().contains("barHidden=true"), "no tile bar \(note)")
                #expect(secret.sidebar.favorites.splitTarget == nil && secret.sidebar.pinnedTiles.splitTarget == nil,
                        "no split \(note)")
            }

            let finger = try beginCardDrag(grid, favorites[0].id)
            defer { finger.cancel() }
            finger.move(to: target)
            expectNoAim("while carried over the private window")
            finger.release(at: target)
            expectNoAim("after the release")
            #expect(favorites.allSatisfy { Library.shared.isFavorite($0.id) }, "nothing moved")

            let escape = try beginCardDrag(grid, favorites[0].id)
            escape.move(to: target)
            escape.cancel()
            expectNoAim("after Esc")
        }
    }

    @Test func rightClickMoveToTabsMovesThePickedCardSet() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = (0..<3).map { makeFavorite("Menu Tab \($0)", in: profile) }
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let grid = controller.sidebar.favorites
            try pick(grid, favorites.map(\.id))
            let menu = try #require(SidebarMenus.favoriteMenu(for: favorites[0], controller: controller))
            let move = try #require(menuItem("Move to Tabs", in: menu))
            choose(move)
            #expect(favorites.allSatisfy { !Library.shared.isFavorite($0.id) })
            #expect(manager.tabs(in: space).map(\.title) == favorites.map(\.title),
                    "actual \(manager.tabs(in: space).map(\.displayTitle))")
            controller.sidebarUndo.undo()
            #expect(favorites.allSatisfy { Library.shared.isFavorite($0.id) })
        }
    }

    @Test func rightClickMoveToSpaceOnAFavouriteCardMovesThePickedSet() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = (0..<3).map { makeFavorite("Menu Space \($0)", in: profile) }
            let targetProfile = Library.shared.addProfile(name: "Menu favorite profile")
            let targetSpace = Library.shared.addSpace(name: "Menu favorite space", profile: targetProfile.id).id
            let existing = try #require(Library.shared.addFavorite(url: URL(string: "https://example.com/menu/target")!,
                                                                  title: "Target Favorite", in: targetProfile.id) as Bookmark?)
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            load(favorites[0], in: manager)
            let grid = controller.sidebar.favorites
            try pick(grid, favorites.map(\.id))
            let menu = try #require(SidebarMenus.favoriteMenu(for: favorites[0], controller: controller))
            let move = try #require(menuItem("Move to Space", in: menu))
            let target = try #require(move.submenu.flatMap { menuItem("Menu favorite space", in: $0) })
            choose(target)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "one profile question, got \(sheets.count)")
            sheets.first?.debugConfirm()
            let tiles = Library.shared.favoriteTiles(in: targetProfile.id).map { $0.0.id }
            #expect(tiles == [existing.id] + favorites.map(\.id), "actual \(tiles)")
            #expect(manager.tabs(in: targetSpace).isEmpty, "favorites are not turned into tabs")
            controller.sidebarUndo.undo()
            #expect(favorites.allSatisfy { Library.shared.isFavorite($0.id) })
            #expect(Library.shared.profileID(ofFavorite: favorites[0].id) == profile)
        }
    }

    @Test func rightClickMoveToSpaceOnPickedPinnedCardsMovesThePickedSet() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let pins = (0..<3).map {
                Library.shared.addBookmark(url: URL(string: "https://example.com/menu/pin\($0)")!, title: "Pin \($0)", to: space)!
            }
            let targetSpace = Library.shared.addSpace(name: "Menu pinned space").id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.pinnedTiles
            try pick(grid, pins.map(\.id))
            let menu = try #require(SidebarMenus.bookmarkMenu(for: pins[0], controller: controller))
            let move = try #require(menuItem("Move to Space", in: menu))
            let target = try #require(move.submenu.flatMap { menuItem("Menu pinned space", in: $0) })
            choose(target)
            #expect(Library.shared.bookmarks(in: targetSpace).map(\.title) == pins.map(\.title),
                    "actual \(Library.shared.bookmarks(in: targetSpace).map(\.title))")
            controller.sidebarUndo.undo()
            #expect(Library.shared.bookmarks(in: space).map(\.title) == pins.map(\.title))
            // The pinned set's Move to Tabs takes every picked card too, in order, as one undo.
            try pick(grid, pins.map(\.id))
            let tabsMenu = try #require(SidebarMenus.bookmarkMenu(for: pins[0], controller: controller))
            let tabsItem = try #require(menuItem("Move to Tabs", in: tabsMenu))
            choose(tabsItem)
            #expect(manager.tabs(in: space).map(\.title) == pins.map(\.title),
                    "actual \(manager.tabs(in: space).map(\.displayTitle))")
            controller.sidebarUndo.undo()
            #expect(Library.shared.bookmarks(in: space).map(\.title) == pins.map(\.title))
        }
    }

    /// The dot's own switch must not move the profile question's source: the set still belongs to the space the
    /// drag began in, not the one the hover switched to.
    @Test func aPickedTabSetToAnotherProfilesDotAsksAfterTheSwitch() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let otherProfile = Library.shared.addProfile(name: "Dot switch profile")
            let other = Library.shared.addSpace(name: "Dot switch space", profile: otherProfile.id).id
            let manager = TabManager(spaceID: personal)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let first = tab("Switch Tab A", "switch/a", in: personal, of: manager)
            let second = tab("Switch Tab B", "switch/b", in: personal, of: manager)
            _ = first.ensureWebView()
            controller.sidebar.reloadSpaces(current: personal)
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.sidebar.list.mark(pages: [first, second])
            #expect(controller.sidebar.list.marked.count == 2)
            let dot = try #require(controller.sidebar.dot(for: other))
            let window = try #require(controller.window)
            let point = dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil)
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(controller.sidebar.list.debugBeginDrag("tab:Switch Tab A"))
            finger.move(to: point)
            controller.listSwitchSpaceDuringDrag(other)
            #expect(manager.currentSpaceID == other, "the dot switches before the release")
            finger.release(at: point)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "the profile question is asked, got \(sheets.count)")
            #expect(manager.tabs(in: personal).contains { $0 === first } && manager.tabs(in: personal).contains { $0 === second },
                    "nothing moves before the answer")
            sheets.first?.debugConfirm()
            #expect(manager.tabs(in: other).contains { $0 === first } && manager.tabs(in: other).contains { $0 === second },
                    "both tabs move after the answer")
        }
    }

    @Test func aPickedCardSetToAnotherProfilesDotAsksAfterTheSwitch() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: personal)
            let otherProfile = Library.shared.addProfile(name: "Dot card profile")
            let other = Library.shared.addSpace(name: "Dot card space", profile: otherProfile.id).id
            let favorites = [makeFavorite("Dot Card A", in: profile), makeFavorite("Dot Card B", in: profile)]
            let manager = TabManager(spaceID: personal)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            load(favorites[0], in: manager)
            controller.sidebar.reloadSpaces(current: personal)
            controller.sidebar.layoutSubtreeIfNeeded()
            let dot = try #require(controller.sidebar.dot(for: other))
            let window = try #require(controller.window)
            let point = dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil)
            let grid = controller.sidebar.favorites
            try pick(grid, favorites.map(\.id))
            let finger = try beginCardDrag(grid, favorites[0].id)
            defer { finger.cancel() }
            finger.move(to: point)
            controller.listSwitchSpaceDuringDrag(other)
            #expect(manager.currentSpaceID == other)
            finger.release(at: point)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "the profile question is asked, got \(sheets.count)")
            #expect(favorites.allSatisfy { Library.shared.isFavorite($0.id) }, "nothing moves before the answer")
            sheets.first?.debugConfirm()
            let targetProfile = Library.shared.profileID(ofSpace: other)
            #expect(Library.shared.favoriteTiles(in: targetProfile).map { $0.0.id } == favorites.map(\.id),
                    "actual \(Library.shared.favoriteTiles(in: targetProfile).map { $0.0.id })")
            #expect(manager.tabs(in: other).isEmpty, "favorites are not turned into tabs")
        }
    }

    @Test func aMixedCardAndRowSetToAnotherProfilesDotAsksOnceInOrder() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: personal)
            let otherProfile = Library.shared.addProfile(name: "Dot mixed profile")
            let other = Library.shared.addSpace(name: "Dot mixed space", profile: otherProfile.id).id
            let favorite = makeFavorite("Dot Mixed FA", in: profile)
            let s1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/dotmix/s1")!, title: "Dot Mixed S1", to: personal))
            let s2 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/dotmix/s2")!, title: "Dot Mixed S2", to: personal))
            Library.shared.joinPinned(s2.id, beside: s1.id, onRight: true)
            let michael = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/dotmix/m")!, title: "Michael Caine Dies at 93", to: personal))
            let a = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/dotmix/a")!, title: "A", to: personal))
            let feed = try #require(Library.shared.addFolder(named: "Daring Fireball", with: [michael.id], in: personal))
            Library.shared.setFolderOpen(feed.id, true)
            let work = try #require(Library.shared.addFolder(named: "Work", with: [a.id], in: personal))
            Library.shared.setFolderOpen(work.id, true)
            let manager = TabManager(spaceID: personal)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.layoutSubtreeIfNeeded()
            controller.sidebar.reloadSpaces(current: personal)
            controller.sidebar.layoutSubtreeIfNeeded()
            load(favorite, in: manager)
            let grid = controller.sidebar.favorites
            let tiles = controller.sidebar.pinnedTiles
            try #require(grid.tile(for: favorite.id) as? FavoriteTile).onClick?(click(.command))
            try #require(tiles.tile(for: s1.id) as? FavoriteTile).onClick?(click(.command))
            controller.sidebar.list.mark(pins: [michael.id, a.id])
            #expect(controller.sidebar.list.marked == [.bookmark(michael.id), .bookmark(a.id)],
                    "actual \(controller.sidebar.list.marked)")
            let dot = try #require(controller.sidebar.dot(for: other))
            let window = try #require(controller.window)
            let point = dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil)
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(controller.sidebar.list.debugBeginDrag("pin:A"))
            #expect(controller.sidebar.list.debugDragTogether().count == 4,
                    "actual \(controller.sidebar.list.debugDragTogether())")
            finger.move(to: point)
            controller.listSwitchSpaceDuringDrag(other)
            #expect(manager.currentSpaceID == other)
            finger.release(at: point)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "one profile question, got \(sheets.count)")
            #expect(Library.shared.bookmarks(in: personal).contains { $0.id == a.id }, "nothing moves before the answer")
            let question = try #require(sheets.first)
            question.debugConfirm()
            #expect(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.allSatisfy { $0 === question },
                    "one answer moves the whole set, no second question")
            let targetProfile = Library.shared.profileID(ofSpace: other)
            #expect(Library.shared.favoriteTiles(in: targetProfile).contains { $0.0.id == favorite.id },
                    "the favorite joins the target profile")
            #expect(manager.tabs(in: other).isEmpty, "the favorite is not turned into a tab")
            let pins = Library.shared.bookmarks(in: other).map(\.title)
            #expect(pins == ["Dot Mixed S1", "Dot Mixed S2", "Michael Caine Dies at 93", "A"],
                    "the pinned rows keep the source order, actual \(pins)")
        }
    }

    @Test func aMixedCardAndRowCardSetToAnotherProfilesDotAsksOnceInOrder() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: personal)
            let otherProfile = Library.shared.addProfile(name: "Card dot profile")
            let other = Library.shared.addSpace(name: "Card dot space", profile: otherProfile.id).id
            let favorite = makeFavorite("Card Dot FA", in: profile)
            let s1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/carddot/s1")!, title: "Card Dot S1", to: personal))
            let s2 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/carddot/s2")!, title: "Card Dot S2", to: personal))
            Library.shared.joinPinned(s2.id, beside: s1.id, onRight: true)
            let michael = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/carddot/m")!, title: "Card Dot Michael", to: personal))
            let a = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/carddot/a")!, title: "Card Dot A", to: personal))
            let feed = try #require(Library.shared.addFolder(named: "Card Dot Feed", with: [michael.id], in: personal))
            Library.shared.setFolderOpen(feed.id, true)
            let work = try #require(Library.shared.addFolder(named: "Card Dot Work", with: [a.id], in: personal))
            Library.shared.setFolderOpen(work.id, true)
            let manager = TabManager(spaceID: personal)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.layoutSubtreeIfNeeded()
            controller.sidebar.reloadSpaces(current: personal)
            controller.sidebar.layoutSubtreeIfNeeded()
            load(favorite, in: manager)
            let grid = controller.sidebar.favorites
            let tiles = controller.sidebar.pinnedTiles
            try #require(grid.tile(for: favorite.id) as? FavoriteTile).onClick?(click(.command))
            try #require(tiles.tile(for: s1.id) as? FavoriteTile).onClick?(click(.command))
            controller.sidebar.list.mark(pins: [michael.id, a.id])
            let dot = try #require(controller.sidebar.dot(for: other))
            let window = try #require(controller.window)
            let point = dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil)
            let finger = try beginCardDrag(grid, favorite.id)
            defer { finger.cancel() }
            finger.move(to: point)
            #expect(controller.debugCardDragItems().compactMap { item -> UUID? in
                if case .bookmark(let id) = item { id } else { nil }
            } == [favorite.id, s1.id, michael.id, a.id], "the set is frozen in source order, actual \(controller.debugCardDragItems())")
            controller.listSwitchSpaceDuringDrag(other)
            #expect(manager.currentSpaceID == other)
            finger.release(at: point)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "one profile question, got \(sheets.count)")
            #expect(Library.shared.bookmarks(in: personal).contains { $0.id == a.id }, "nothing moves before the answer")
            let question = try #require(sheets.first)
            question.debugConfirm()
            #expect(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.allSatisfy { $0 === question },
                    "one answer moves the whole set, no second question")
            let targetProfile = Library.shared.profileID(ofSpace: other)
            #expect(Library.shared.favoriteTiles(in: targetProfile).map { $0.0.id } == [favorite.id],
                    "actual \(Library.shared.favoriteTiles(in: targetProfile).map { $0.0.id })")
            #expect(manager.tabs(in: other).isEmpty, "the favorite is not turned into a tab")
            let pins = Library.shared.bookmarks(in: other).map(\.title)
            #expect(pins == ["Card Dot S1", "Card Dot S2", "Card Dot Michael", "Card Dot A"],
                    "the pinned rows keep the source order, actual \(pins)")
        }
    }

    @Test func aSingleFavouriteDroppedOnAnotherProfilesTabsAsksOnce() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: personal)
            let otherProfile = Library.shared.addProfile(name: "Tabs card profile")
            let other = Library.shared.addSpace(name: "Tabs card space", profile: otherProfile.id).id
            let favorite = makeFavorite("Tabs Card FA", in: profile)
            let manager = TabManager(spaceID: personal)
            let targetTab = tab("Tabs Card Target", "tabscard/target", in: other, of: manager)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            load(favorite, in: manager)
            controller.sidebar.reloadSpaces(current: personal)
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.favorites
            let finger = try beginCardDrag(grid, favorite.id)
            defer { finger.cancel() }
            controller.listSwitchSpaceDuringDrag(other)
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.layoutSubtreeIfNeeded()
            let row = try #require(rows(controller.sidebar.list)["newtab"])
            let window = try #require(controller.window)
            let point = window.convertPoint(fromScreen: screenPoint(NSPoint(x: row.midX, y: row.midY), in: window))
            finger.move(to: point)
            finger.release(at: point)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "one profile question, got \(sheets.count)")
            #expect(Library.shared.isFavorite(favorite.id), "nothing moves before the answer")
            sheets.first?.debugConfirm()
            #expect(manager.tabs(in: other).contains { $0.displayTitle == favorite.title },
                    "actual \(manager.tabs(in: other).map(\.displayTitle))")
            _ = targetTab
        }
    }

    @Test func aPinnedCardDroppedOnAnotherProfilesTabsAsksOnce() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let personal = Library.shared.spaces[0].id
            let otherProfile = Library.shared.addProfile(name: "Tabs pin profile")
            let other = Library.shared.addSpace(name: "Tabs pin space", profile: otherProfile.id).id
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tabspin/p")!, title: "Tabs Pin P", to: personal))
            let manager = TabManager(spaceID: personal)
            let targetTab = tab("Tabs Pin Target", "tabspin/target", in: other, of: manager)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            load(pin, in: manager)
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.sidebar.reloadSpaces(current: personal)
            controller.sidebar.layoutSubtreeIfNeeded()
            let tiles = controller.sidebar.pinnedTiles
            let finger = try beginCardDrag(tiles, pin.id)
            defer { finger.cancel() }
            controller.listSwitchSpaceDuringDrag(other)
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.layoutSubtreeIfNeeded()
            let row = try #require(rows(controller.sidebar.list)["newtab"])
            let window = try #require(controller.window)
            let point = window.convertPoint(fromScreen: screenPoint(NSPoint(x: row.midX, y: row.midY), in: window))
            finger.move(to: point)
            finger.release(at: point)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "one profile question, got \(sheets.count)")
            #expect(Library.shared.bookmarks(in: personal).contains { $0.id == pin.id }, "nothing moves before the answer")
            sheets.first?.debugConfirm()
            #expect(manager.tabs(in: other).contains { $0.displayTitle == pin.title },
                    "actual \(manager.tabs(in: other).map(\.displayTitle))")
            _ = targetTab
        }
    }

    @Test func aCardSetDroppedOnAnotherProfilesTabsAsksOnce() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: personal)
            let otherProfile = Library.shared.addProfile(name: "Tabs set profile")
            let other = Library.shared.addSpace(name: "Tabs set space", profile: otherProfile.id).id
            let favorite = makeFavorite("Tabs Set FA", in: profile)
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tabsset/p")!, title: "Tabs Set P", to: personal))
            let manager = TabManager(spaceID: personal)
            let targetTab = tab("Tabs Set Target", "tabsset/target", in: other, of: manager)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            load(favorite, in: manager)
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.favorites
            let tiles = controller.sidebar.pinnedTiles
            try #require(grid.tile(for: favorite.id) as? FavoriteTile).onClick?(click(.command))
            try #require(tiles.tile(for: pin.id) as? FavoriteTile).onClick?(click(.command))
            let finger = try beginCardDrag(grid, favorite.id)
            defer { finger.cancel() }
            controller.listSwitchSpaceDuringDrag(other)
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.layoutSubtreeIfNeeded()
            let row = try #require(rows(controller.sidebar.list)["newtab"])
            let window = try #require(controller.window)
            let point = window.convertPoint(fromScreen: screenPoint(NSPoint(x: row.midX, y: row.midY), in: window))
            finger.move(to: point)
            finger.release(at: point)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "one profile question, got \(sheets.count)")
            #expect(Library.shared.isFavorite(favorite.id), "nothing moves before the answer")
            #expect(Library.shared.bookmarks(in: personal).contains { $0.id == pin.id }, "nothing moves before the answer")
            sheets.first?.debugConfirm()
            let titles = manager.tabs(in: other).map(\.displayTitle)
            #expect(titles.contains("Tabs Set FA") && titles.contains("Tabs Set P"), "actual \(titles)")
            _ = targetTab
        }
    }

    @Test func aCardDragKeepsItsSourceWhenTheSpaceSwitchesBeforeTheFirstMove() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: personal)
            let otherProfile = Library.shared.addProfile(name: "Swipe first profile")
            let other = Library.shared.addSpace(name: "Swipe first space", profile: otherProfile.id).id
            let favorite = makeFavorite("Swipe First FA", in: profile)
            let manager = TabManager(spaceID: personal)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            load(favorite, in: manager)
            controller.sidebar.reloadSpaces(current: personal)
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.favorites
            let finger = try beginCardDrag(grid, favorite.id)
            defer { finger.cancel() }
            // The swipe changes the space before the pointer's first move, as a trackpad swipe can.
            controller.listSwitchSpaceDuringDrag(other)
            #expect(manager.currentSpaceID == other)
            controller.sidebar.reloadSpaces(current: other)
            controller.sidebar.layoutSubtreeIfNeeded()
            let dot = try #require(controller.sidebar.dot(for: other))
            let window = try #require(controller.window)
            let point = dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil)
            finger.move(to: point)
            finger.release(at: point)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "the profile question is asked, got \(sheets.count)")
            #expect(Library.shared.isFavorite(favorite.id), "nothing moves before the answer")
        }
    }

    @Test func aMixedSetDroppedOnTheTabsAfterTheDotSwitchAsksOnceInOrder() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: personal)
            let otherProfile = Library.shared.addProfile(name: "Tabs drop profile")
            let other = Library.shared.addSpace(name: "Tabs drop space", profile: otherProfile.id).id
            let favorite = makeFavorite("Tabs Drop FA", in: profile)
            let s1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tabsdrop/s1")!, title: "Tabs Drop S1", to: personal))
            let s2 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tabsdrop/s2")!, title: "Tabs Drop S2", to: personal))
            Library.shared.joinPinned(s2.id, beside: s1.id, onRight: true)
            let michael = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tabsdrop/m")!, title: "Tabs Drop Michael", to: personal))
            let a = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tabsdrop/a")!, title: "Tabs Drop A", to: personal))
            let feed = try #require(Library.shared.addFolder(named: "Tabs Drop Feed", with: [michael.id], in: personal))
            Library.shared.setFolderOpen(feed.id, true)
            let work = try #require(Library.shared.addFolder(named: "Tabs Drop Work", with: [a.id], in: personal))
            Library.shared.setFolderOpen(work.id, true)
            let manager = TabManager(spaceID: personal)
            let targetTab = tab("Tabs Drop Target", "tabsdrop/target", in: other, of: manager)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.layoutSubtreeIfNeeded()
            controller.sidebar.reloadSpaces(current: personal)
            controller.sidebar.layoutSubtreeIfNeeded()
            load(favorite, in: manager)
            let grid = controller.sidebar.favorites
            let tiles = controller.sidebar.pinnedTiles
            try #require(grid.tile(for: favorite.id) as? FavoriteTile).onClick?(click(.command))
            try #require(tiles.tile(for: s1.id) as? FavoriteTile).onClick?(click(.command))
            controller.sidebar.list.mark(pins: [michael.id, a.id])
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(controller.sidebar.list.debugBeginDrag("pin:Tabs Drop A"))
            controller.listSwitchSpaceDuringDrag(other)
            #expect(manager.currentSpaceID == other)
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.layoutSubtreeIfNeeded()
            let targetRow = try #require(rows(controller.sidebar.list)["tab:Tabs Drop Target"])
            let window = try #require(controller.window)
            let point = window.convertPoint(fromScreen: screenPoint(NSPoint(x: targetRow.midX, y: targetRow.midY), in: window))
            finger.move(to: point)
            finger.release(at: point)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "one profile question, got \(sheets.count)")
            sheets.first?.debugConfirm()
            #expect(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.allSatisfy { $0 === sheets.first },
                    "one answer moves the whole set")
            let titles = manager.tabs(in: other).map(\.displayTitle)
            #expect(titles.contains("Tabs Drop FA") && titles.contains("Tabs Drop Michael") && titles.contains("Tabs Drop A"),
                    "the whole set becomes tabs, actual \(titles)")
        }
    }

    @Test func aFolderToAnotherProfilesDotAsksAfterTheSwitch() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let otherProfile = Library.shared.addProfile(name: "Dot folder profile")
            let other = Library.shared.addSpace(name: "Dot folder space", profile: otherProfile.id).id
            let page = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/dotfolder/p")!, title: "Dot Folder Page", to: personal))
            let folder = try #require(Library.shared.addFolder(named: "Dot Folder", with: [page.id], in: personal))
            let manager = TabManager(spaceID: personal)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            load(page, in: manager)
            controller.listSwitchSpaceDuringDrag(other)
            #expect(manager.currentSpaceID == other)
            controller.listMoveFolder(folder.id, to: Int.max, in: other, parent: nil)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "the profile question is asked, got \(sheets.count)")
            #expect(Library.shared.spaceID(ofFolder: folder.id) == personal, "nothing moves before the answer")
        }
    }

    @Test func rightClickMoveToSpaceTakesTheMixedPickedSet() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let target = Library.shared.addSpace(name: "Mixed menu space", profile: profile).id
            let favorite = makeFavorite("Mixed Menu Card", in: profile)
            let pinned = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/menu/mixed")!, title: "Mixed Menu Pin", to: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let grid = controller.sidebar.favorites
            try #require(grid.tile(for: favorite.id) as? FavoriteTile).onClick?(click(.command))
            controller.sidebar.list.mark(pins: [pinned.id])
            let menu = try #require(SidebarMenus.favoriteMenu(for: favorite, controller: controller))
            let move = try #require(menuItem("Move to Space", in: menu))
            let targetItem = try #require(move.submenu.flatMap { menuItem("Mixed menu space", in: $0) })
            choose(targetItem)
            #expect(Library.shared.isFavorite(favorite.id), "a space in the same profile already has the favorite")
            #expect(Library.shared.favoriteTiles(in: profile).contains { $0.0.id == favorite.id })
            #expect(manager.tabs(in: target).isEmpty, "the card is not turned into a tab")
            #expect(Library.shared.spaceID(ofBookmark: pinned.id) == target, "the picked row goes too")
            controller.sidebarUndo.undo()
            #expect(Library.shared.isFavorite(favorite.id))
            #expect(Library.shared.spaceID(ofBookmark: pinned.id) == space)
        }
    }

    /// Right-click Move to Space on a mixed pick carries every picked card, tile, foldered page and tab: the
    /// favorites join the target profile, the pinned pages reach the target root as a tile and a row, and the tab
    /// moves, with one profile question and one undo.
    @Test func rightClickMoveToSpaceOnAMixedPickedSetMovesCardsTilesAndTabs() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let targetProfile = Library.shared.addProfile(name: "Mixed set profile")
            let target = Library.shared.addSpace(name: "Mixed set target", profile: targetProfile.id).id
            let favorites = [makeFavorite("Mixed Set Card A", in: profile), makeFavorite("Mixed Set Card B", in: profile)]
            let tile = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/mixed-set/tile")!,
                                                              title: "Mixed Set Tile", to: space))
            let page = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/mixed-set/page")!,
                                                              title: "Mixed Set Page", to: space))
            _ = try #require(Library.shared.addFolder(named: "Mixed Set Work", with: [page.id], in: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            load(favorites[0], in: manager)
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let list = controller.sidebar.list
            let tabG = tab("Mixed Set Tab G", "mixed-set/g", in: space, of: manager)
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let favoriteGrid = controller.sidebar.favorites
            let tileGrid = controller.sidebar.pinnedTiles
            #expect(tileGrid.tileIDs == [tile.id], "the root page is a tile, got \(tileGrid.tileIDs)")
            try pick(favoriteGrid, favorites.map(\.id))
            try pick(tileGrid, [tile.id])
            list.mark(pages: [tabG], pins: [page.id])
            #expect(controller.cardPick.ids.count == 3, "two cards and a tile, got \(controller.cardPick.ids)")
            #expect(controller.cardPick.favorites.count == 2)
            #expect(controller.cardPick.pinned == [tile.id])
            #expect(list.marked.count == 2, "the page in Work and the tab, got \(list.marked)")
            let starting = Library.shared.snapshot
            let menu = try #require(SidebarMenus.markedMenu(for: list.marked, controller: controller))
            let move = try #require(menuItem("Move 5 to Space", in: menu))
            let targetItem = try #require(move.submenu.flatMap { menuItem("Mixed set target", in: $0) })
            choose(targetItem)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "the profile question is asked, got \(sheets.count)")
            #expect(favorites.allSatisfy { Library.shared.profileID(ofFavorite: $0.id) == profile }, "nothing moves before the answer")
            #expect(Library.shared.spaceID(ofBookmark: tile.id) == space)
            #expect(Library.shared.spaceID(ofBookmark: page.id) == space)
            #expect(manager.tabs(in: target).isEmpty, "the tab waits for the answer")
            sheets.first?.debugConfirm()
            let movedCards = Library.shared.favoriteTiles(in: targetProfile.id).map { $0.0.id }
            #expect(movedCards == favorites.map(\.id), "the favorites join the target profile in order, got \(movedCards)")
            #expect(favorites.allSatisfy { Library.shared.profileID(ofFavorite: $0.id) == targetProfile.id })
            #expect(Library.shared.spaceID(ofBookmark: tile.id) == target)
            #expect(Library.shared.folderID(containing: tile.id) == nil)
            #expect(Library.shared.bookmark(tile.id)?.tile == nil, "the tile still follows the setting")
            #expect(Library.shared.spaceID(ofBookmark: page.id) == target)
            #expect(Library.shared.folderID(containing: page.id) == nil, "the page leaves its folder")
            #expect(manager.tabs(in: target).contains { $0 === tabG }, "the tab goes to the target space")
            #expect(!manager.tabs(in: space).contains { $0 === tabG })
            controller.sidebarUndo.undo()
            #expect(Library.shared.snapshot == starting)
            #expect(manager.tabs(in: space).contains { $0 === tabG })
            #expect(manager.tabs(in: target).isEmpty)
        }
    }

    @Test func rightClickMoveToSpaceOnAMarkedTabTakesThePickedCard() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let target = Library.shared.addSpace(name: "Tab menu space", profile: profile).id
            let favorite = makeFavorite("Tab Menu Card", in: profile)
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let page = tab("Tab Menu Page", "tab/menu", in: space, of: manager)
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.favorites
            try #require(grid.tile(for: favorite.id) as? FavoriteTile).onClick?(click(.command))
            controller.sidebar.list.mark(pages: [page])
            #expect(controller.cardPick.ids.contains(favorite.id), "the card is picked")
            #expect(controller.sidebar.list.marked == [.tab(page.id)], "the tab is picked")
            let menu = try #require(SidebarMenus.tabMenu(for: page, controller: controller))
            let move = try #require(menuItem(SidebarMenus.moveToTitle, in: menu))
            let targetItem = try #require(move.submenu.flatMap { menuItem("Tab menu space", in: $0) })
            choose(targetItem)
            #expect(manager.tabs(in: target).contains { $0 === page }, "the tab goes")
            #expect(Library.shared.isFavorite(favorite.id), "a space in the same profile already has the favorite")
            #expect(!manager.tabs(in: target).contains { $0.displayTitle == favorite.title },
                    "the card is not turned into a tab, actual \(manager.tabs(in: target).map(\.displayTitle))")
            controller.sidebarUndo.undo()
            #expect(Library.shared.isFavorite(favorite.id))
            #expect(manager.tabs(in: space).contains { $0 === page })
        }
    }

    @Test func rightClickMoveToSpaceOnAMarkedTabSetAsksOnce() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let otherProfile = Library.shared.addProfile(name: "Marked tabs profile")
            let other = Library.shared.addSpace(name: "Marked tabs space", profile: otherProfile.id).id
            let manager = TabManager(spaceID: personal)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let first = tab("Marked Tab A", "marked/a", in: personal, of: manager)
            let second = tab("Marked Tab B", "marked/b", in: personal, of: manager)
            _ = first.ensureWebView()
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.layoutSubtreeIfNeeded()
            controller.sidebar.list.mark(pages: [first, second])
            let menu = try #require(controller.listMenu(forMarked: [.tab(first.id), .tab(second.id)]))
            let move = try #require(menu.items.first { $0.submenu != nil && $0.title.hasPrefix("Move ") })
            let target = try #require(move.submenu.flatMap { menuItem("Marked tabs space", in: $0) })
            choose(target)
            let sheets = controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "the menu asks once, got \(sheets.count)")
            #expect(manager.tabs(in: personal).contains { $0 === first } && manager.tabs(in: personal).contains { $0 === second },
                    "nothing moves before the answer")
            sheets.first?.debugConfirm()
            #expect(manager.tabs(in: other).contains { $0 === first } && manager.tabs(in: other).contains { $0 === second })
        }
    }

    @Test func rightClickMoveToTabsOnAMarkedTabTakesThePickedCard() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = makeFavorite("Tab Tabs Card", in: profile)
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let page = tab("Tab Tabs Page", "tab/tabs", in: space, of: manager)
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.favorites
            try #require(grid.tile(for: favorite.id) as? FavoriteTile).onClick?(click(.command))
            controller.sidebar.list.mark(pages: [page])
            let menu = try #require(SidebarMenus.tabMenu(for: page, controller: controller))
            let move = try #require(menuItem("Move to Tabs", in: menu), "the mixed pick offers Move to Tabs")
            choose(move)
            #expect(Set(manager.tabs(in: space).map(\.title)) == ["Tab Tabs Page", "Tab Tabs Card"],
                    "actual \(manager.tabs(in: space).map(\.displayTitle))")
            controller.sidebarUndo.undo()
            #expect(Library.shared.isFavorite(favorite.id))
        }
    }

    @Test func aCardRingKeepsItsOwnWindowsSpaceAccent() throws {
        try withLibrary {
            let profile = Library.shared.addProfile(name: "Ring profile")
            let first = Library.shared.addSpace(name: "Ring first", color: .sky, profile: profile.id).id
            let second = Library.shared.addSpace(name: "Ring second", color: .sage, profile: profile.id).id
            let favorite = makeFavorite("Ring card", in: profile.id)
            let firstManager = TabManager(spaceID: first)
            let secondManager = TabManager(spaceID: second)
            defer { firstManager.invalidate(); secondManager.invalidate() }
            let firstWindow = window(firstManager, at: 0)
            let secondWindow = window(secondManager, at: 700)
            defer { firstWindow.window?.close(); secondWindow.window?.close() }
            secondWindow.window?.makeKey()
            let firstTile = try #require(firstWindow.sidebar.favorites.tile(for: favorite.id) as? FavoriteTile)
            let secondTile = try #require(secondWindow.sidebar.favorites.tile(for: favorite.id) as? FavoriteTile)
            firstTile.onClick?(click(.command))
            secondTile.onClick?(click(.command))
            #expect(firstTile.isMarked && secondTile.isMarked)
            let firstAccent = rgba(Brand.Theme.for(firstTile).accent, in: firstTile.effectiveAppearance)
            let secondAccent = rgba(Brand.Theme.for(secondTile).accent, in: secondTile.effectiveAppearance)
            #expect(!close(firstAccent, secondAccent), "the two spaces have different accents")
            #expect(close(rgba(firstTile.layer?.borderColor), firstAccent),
                    "the first window's ring keeps its own space: \(rgba(firstTile.layer?.borderColor)) vs \(firstAccent)")
            #expect(close(rgba(secondTile.layer?.borderColor), secondAccent),
                    "the second window's ring keeps its own space")
        }
    }

    @Test func pickedPinnedTilesReorderAsOneSet() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let pins = try (0..<4).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/reorder/p\(i)")!,
                                                        title: "P\(i)", to: space))
            }
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.pinnedTiles
            @MainActor func ids() -> [UUID] { Library.shared.bookmarks(in: space).map(\.id) }
            grid.onReorderSet?([pins[1].id, pins[2].id], 0)
            #expect(ids() == [pins[1].id, pins[2].id, pins[0].id, pins[3].id], "to the front: \(ids())")
            controller.sidebarUndo.undo()
            #expect(ids() == pins.map(\.id))
            grid.onReorderSet?([pins[0].id, pins[1].id], 1)
            #expect(ids() == [pins[2].id, pins[0].id, pins[1].id, pins[3].id], "to the middle: \(ids())")
            controller.sidebarUndo.undo()
            #expect(ids() == pins.map(\.id))
            grid.onReorderSet?([pins[0].id, pins[1].id], 2)
            #expect(ids() == [pins[2].id, pins[3].id, pins[0].id, pins[1].id], "to the end: \(ids())")
        }
    }

    @Test func aMixedCardAndRowSetDroppedOnItsOwnFavoriteGridLandsWhole() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = (0..<3).map { makeFavorite("Own F\($0)", in: profile) }
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let grid = controller.sidebar.favorites
            let list = controller.sidebar.list
            let row = tab("Own Mixed Row", "own-mixed/row", in: space, of: manager)
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            controller.sidebar.layoutSubtreeIfNeeded()
            try pick(grid, [favorites[1].id])
            list.mark(pages: [row])
            let finger = try beginCardDrag(grid, favorites[1].id)
            defer { finger.cancel() }
            let tile = try #require(grid.tile(for: favorites[2].id) as? FavoriteTile)
            let point = grid.convert(NSPoint(x: tile.frame.minX + 1, y: tile.frame.midY), to: nil)
            finger.move(to: point)
            finger.release(at: point)
            let titles = Library.shared.favorites(in: profile).map(\.title)
            #expect(titles == ["Own F0", "Own F1", "Own Mixed Row", "Own F2"], "actual \(titles)")
            #expect(row.isFavorite, "the picked tab became a favorite")
        }
    }

    @Test func aMixedCardAndRowSetDroppedOnItsOwnPinnedGridLandsWhole() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let pins = try (0..<3).map { i in
                try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/own-pin/p\(i)")!,
                                                        title: "P\(i)", to: space))
            }
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.pinnedTiles
            let list = controller.sidebar.list
            let row = tab("Own Pin Row", "own-pin/row", in: space, of: manager)
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            try pick(grid, [pins[1].id])
            list.mark(pages: [row])
            let finger = try beginCardDrag(grid, pins[1].id)
            defer { finger.cancel() }
            let tile = try #require(grid.tile(for: pins[2].id) as? FavoriteTile)
            let point = grid.convert(NSPoint(x: tile.frame.minX + 1, y: tile.frame.midY), to: nil)
            finger.move(to: point)
            finger.release(at: point)
            let titles = Library.shared.bookmarks(in: space).map(\.title)
            #expect(titles == ["P0", "P1", "Own Pin Row", "P2"], "actual \(titles)")
            controller.sidebarUndo.undo()
            #expect(Library.shared.bookmarks(in: space).map(\.id) == pins.map(\.id))
            #expect(manager.tab(with: row.id) === row, "undo puts the pinned tab back in the list")
        }
    }

    @Test func markedMenuCountsPickedCardsWithMarkedRows() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            _ = Library.shared.addSpace(name: "Menu count target", profile: profile)
            let favorite = makeFavorite("Menu Count Fav", in: profile)
            let tile = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/menu-count/tile")!,
                                                              title: "Menu Count Tile", to: space))
            let row = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/menu-count/row")!,
                                                              title: "Menu Count Row", to: space))
            Library.shared.showAsTile(false, [row.id])
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let pinnedTab = tab("Menu Count Tab", "menu-count/tab", in: space, of: manager)
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let favoritesGrid = controller.sidebar.favorites
            let tileGrid = controller.sidebar.pinnedTiles
            #expect(tileGrid.tileIDs == [tile.id], "actual \(tileGrid.tileIDs)")
            try pick(favoritesGrid, [favorite.id])
            try pick(tileGrid, [tile.id])
            list.mark(pages: [pinnedTab], pins: [row.id])
            let menu = try #require(SidebarMenus.markedMenu(for: list.marked, controller: controller))
            let titles = menu.items.map(\.title)
            #expect(titles.contains("Unpin 2 Tabs"), "picked tile and pinned row: \(titles)")
            #expect(titles.contains("Add 3 to Favorites"), "picked tile, pinned row and tab: \(titles)")
            #expect(titles.contains("Add 3 to New Folder"), "picked tile, pinned row and tab: \(titles)")
            #expect(titles.contains("Move 4 to Space"), "all four picked items: \(titles)")
            let add = try #require(menu.items.first { $0.title == "Add 3 to Favorites" })
            choose(add)
            let favorites = Library.shared.favorites(in: profile)
            #expect(Set(favorites.map(\.title)) == Set(["Menu Count Fav", "Menu Count Tile", "Menu Count Row", "Menu Count Tab"]),
                    "actual \(favorites.map(\.title))")
            #expect(favorites.count == 4, "no duplicate favorite: \(favorites.map(\.title))")
            #expect(Library.shared.bookmarks(in: space).isEmpty, "the pinned tile and row became favorites")
        }
    }

    @Test func crossWindowCardSetUndoRefusesAfterALaterLibraryChange() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let personalProfile = Library.shared.profileID(ofSpace: personal)
            let profile = Library.shared.addProfile(name: "Stale library profile")
            let other = Library.shared.addSpace(name: "Stale library space", profile: profile.id).id
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/stale-lib/fav")!,
                                                      title: "Stale Lib Fav", in: personalProfile)
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            let tab = tab("Stale Lib Tab", "stale-lib/tab", in: personal, of: sourceManager)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager)
            let target = window(targetManager, at: 700)
            defer { source.window?.close(); target.window?.close() }
            _ = tab.ensureWebView()
            target.sidebar.favorites.isDropTarget = true
            target.sidebar.favorites.debugSetDrop(0)
            _ = target.takeCardSet([.bookmark(favorite.id), .tab(tab.id)], from: source, at: .zero)
            let sheet = try #require(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last)
            sheet.debugConfirm()
            #expect(Library.shared.profileID(ofFavorite: favorite.id) == profile.id)
            let later = Library.shared.addFavorite(url: URL(string: "https://example.com/stale-lib/later")!,
                                                   title: "Stale Lib Later", in: profile.id)
            target.sidebarUndo.undo()
            #expect(Library.shared.profileID(ofFavorite: favorite.id) == profile.id, "the move stays")
            #expect(Library.shared.favoriteTiles(in: profile.id).contains { $0.0.id == later.id }, "the later favorite stays")
            #expect(Library.shared.favoriteTiles(in: personalProfile).isEmpty)
        }
    }

    @Test func crossWindowCardSetUndoRefusesAfterEitherWindowsTabsChange() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let personalProfile = Library.shared.profileID(ofSpace: personal)
            for changeTarget in [false, true] {
                let suffix = changeTarget ? "target" : "source"
                let profile = Library.shared.addProfile(name: "Stale tabs profile \(suffix)")
                let other = Library.shared.addSpace(name: "Stale tabs space \(suffix)", profile: profile.id).id
                let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/stale-tabs/\(suffix)/fav")!,
                                                          title: "Stale Tabs Fav \(suffix)", in: personalProfile)
                let sourceManager = TabManager(spaceID: personal)
                let targetManager = TabManager(spaceID: other)
                let movedTab = tab("Stale Tabs Tab \(suffix)", "stale-tabs/\(suffix)/tab", in: personal, of: sourceManager)
                let sourceStay = tab("Stale Tabs Stay Source \(suffix)", "stale-tabs/\(suffix)/stay-source",
                                     in: personal, of: sourceManager)
                let targetStay = tab("Stale Tabs Stay Target \(suffix)", "stale-tabs/\(suffix)/stay-target",
                                     in: other, of: targetManager)
                defer { sourceManager.invalidate(); targetManager.invalidate() }
                let source = window(sourceManager)
                let target = window(targetManager, at: 700)
                defer { source.window?.close(); target.window?.close() }
                _ = movedTab.ensureWebView()
                target.sidebar.favorites.isDropTarget = true
                target.sidebar.favorites.debugSetDrop(0)
                _ = target.takeCardSet([.bookmark(favorite.id), .tab(movedTab.id)], from: source, at: .zero)
                let sheet = try #require(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last)
                sheet.debugConfirm()
                let moved = ["Stale Tabs Fav \(suffix)", "Stale Tabs Tab \(suffix)"]
                #expect(Library.shared.favoriteTiles(in: profile.id).map(\.0.title) == moved)
                if changeTarget {
                    targetManager.close(targetStay)
                } else {
                    sourceManager.close(sourceStay)
                }
                target.sidebarUndo.undo()
                #expect(Library.shared.favoriteTiles(in: profile.id).map(\.0.title) == moved,
                        "\(suffix): the move stays after the other window's tabs changed")
            }
        }
    }
}

private extension Library {
    /// Test spelling of joining a pinned page to another page's split.
    func joinPinned(_ id: UUID, beside targetID: UUID, onRight: Bool) {
        guard let page = bookmark(id) else { return }
        joinKept(page, onto: targetID, .pair(onRight: onRight))
    }
}
