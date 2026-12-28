import AppKit
import Testing
@testable import Zigzag

/// Settings › Appearance's switches from #537, #538 and #539: each keeps today's look until turned, and is kept.
@MainActor
struct AppearanceSwitchesTests {
    /// Runs `body` with `key` cleared, as on a new install, and puts back what was there.
    private func fresh(_ key: String, _ body: () throws -> Void) rethrows {
        let saved = UserDefaults.standard.object(forKey: key)
        defer { UserDefaults.standard.set(saved, forKey: key) }
        UserDefaults.standard.removeObject(forKey: key)
        try body()
    }

    // MARK: Show link address on hover (#537)

    @Test func theLinkAddressShowsUntilTurnedOff() {
        fresh(LinkStatusController.defaultsKey) {
            #expect(LinkStatusController.showsOnHover)
            let overlay = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
            let status = LinkStatusController(overlay: overlay)
            status.show(URL(string: "https://example.com/a"), in: overlay.bounds)
            #expect(status.isShowing)
            #expect(!overlay.subviews.isEmpty)
        }
    }

    @Test func offNoLinkAddressShowsAndTheChoiceIsKept() {
        fresh(LinkStatusController.defaultsKey) {
            LinkStatusController.showsOnHover = false
            #expect(UserDefaults.standard.object(forKey: LinkStatusController.defaultsKey) as? Bool == false)
            #expect(!LinkStatusController.showsOnHover)
            let overlay = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
            let status = LinkStatusController(overlay: overlay)
            status.show(URL(string: "https://example.com/a"), in: overlay.bounds)
            #expect(!status.isShowing)
            #expect(overlay.subviews.isEmpty)
            LinkStatusController.showsOnHover = true
            status.show(URL(string: "https://example.com/a"), in: overlay.bounds)
            #expect(status.isShowing)
        }
    }

    // MARK: Shorter floating sidebar (#538)

    @Test func theFloatingSidebarIsFullHeightUntilTurnedOn() {
        fresh(BrowserRootView.shortFloatingKey) {
            #expect(!BrowserRootView.shortFloatingSidebar)
            let bounds = NSRect(x: 0, y: 0, width: 1200, height: 900)
            let inset = Tokens.Metric.cardInset
            let out = BrowserRootView.sidebarFrame(in: bounds, width: 260, visible: false, revealed: true, onRight: false)
            #expect(out == NSRect(x: inset, y: inset, width: 260, height: 900 - inset * 2))
        }
    }

    @Test func onTheFloatingSidebarIsTwoThirdsHighInTheMiddle() {
        let bounds = NSRect(x: 0, y: 0, width: 1200, height: 900)
        let inset = Tokens.Metric.cardInset
        for onRight in [false, true] {
            let out = BrowserRootView.sidebarFrame(in: bounds, width: 260, visible: false, revealed: true, onRight: onRight, short: true)
            #expect(out.height == 600)
            #expect(out.minY == 150 && bounds.maxY - out.maxY == 150)
            #expect(onRight ? out.maxX == 1200 - inset : out.minX == inset)
            // Away past the edge it keeps the same height, so it slides straight in and out.
            let away = BrowserRootView.sidebarFrame(in: bounds, width: 260, visible: false, revealed: false, onRight: onRight, short: true)
            #expect(away.minY == out.minY && away.height == out.height)
        }
        // Docked, it runs the window's height as always.
        let docked = BrowserRootView.sidebarFrame(in: bounds, width: 260, visible: true, revealed: false, onRight: false, short: true)
        #expect(docked == NSRect(x: 0, y: 0, width: 260, height: 900))
    }

    @Test func theShorterFloatingSidebarIsKept() {
        fresh(BrowserRootView.shortFloatingKey) {
            BrowserRootView.shortFloatingSidebar = true
            #expect(UserDefaults.standard.bool(forKey: BrowserRootView.shortFloatingKey))
            #expect(BrowserRootView.shortFloatingSidebar)
            let bounds = NSRect(x: 0, y: 0, width: 1200, height: 600)
            #expect(BrowserRootView.sidebarFrame(in: bounds, width: 260, visible: false, revealed: true, onRight: false).height == 400)
        }
    }

    /// The shorter card comes out below the bar, and the lights stay in the bar (#542).
    @Test func theLightsStayInTheBarBesideTheShorterCard() throws {
        try fresh(BrowserRootView.shortFloatingKey) {
            BrowserRootView.shortFloatingSidebar = true
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
            defer { controller.window?.close() }
            let root = controller.root
            root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
            root.showsTopBar = true
            root.barHoldsAddress = true
            root.setSidebarVisible(false, animated: false)
            root.layoutSubtreeIfNeeded()
            controller.layoutTrafficLights()
            let close = try #require(controller.browserWindow.standardWindowButton(.closeButton))
            #expect(!close.isHidden)
            root.holdReveal = true
            defer { root.holdReveal = false }
            root.reveal(true)
            #expect(root.isSidebarFloatingVisible)
            controller.layoutTrafficLights()
            #expect(!close.isHidden, "the lights stay in the bar")
            #expect(root.topBar.trafficLightsWidth == controller.browserWindow.trafficLightsWidth)
            #expect(controller.sidebar.trafficLightsWidth == 0, "the card's own row keeps no room for them")
        }
    }

    // MARK: Favorites and pinned tabs in private windows (#885)

    /// On at first, a private window shows your favorites, pinned tabs and folders. Off, it shows none of them and
    /// ⌘1–⌘9 count only its own tabs; on again, they're back in the same window. A normal window shows them either way.
    @Test func aPrivateWindowLeavesOutYourPinsAndFavoritesWhenTurnedOff() throws {
        try fresh(SidebarView.privatePinsKey) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let space = Library.shared.spaces[0].id
            for folder in Library.shared.folders(in: space) { Library.shared.removeFolder(folder.id) }
            let marks = try ["A", "B"].map { title in
                try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/private-pins/\(title)")!, title: title, to: space))
            }
            let folder = try #require(Library.shared.addFolder(named: "Folder", with: [marks[1].id], in: space))
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/private-pins/favorite")!, title: "Favorite",
                                                      in: Library.shared.profileID(ofSpace: space))
            let hidden = TabManager(spaceID: space, isPrivate: true)
            defer { hidden.invalidate() }
            let own = Tab(url: URL(string: "about:blank#own")!, title: "Own", spaceID: space)
            hidden.adopt([own], in: space)
            hidden.select(own)
            let controller = BrowserWindowController(tabManager: hidden, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let normal = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { normal.window?.close() }

            #expect(SidebarView.pinsInPrivateWindows)
            #expect(rows(controller).contains(.bookmark(marks[0].id)))
            #expect(controller.sidebar.list.folderRow(folder.id) != nil)
            #expect(controller.sidebar.favorites.tileIDs.contains(favorite.id))

            SidebarView.pinsInPrivateWindows = false
            // The window follows at once, with no reload of its own.
            #expect(controller.sidebar.list.pageRows == [.tab(own.id)])
            #expect(controller.sidebar.list.folderRow(folder.id) == nil)
            #expect(controller.sidebar.favorites.tileIDs.isEmpty)
            #expect(controller.tabRowStops == [.tab(own.id)])
            for number in [1, 9] {
                let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.selectTabByNumber(_:)), keyEquivalent: "")
                item.tag = number
                controller.selectTabByNumber(item)
                #expect(hidden.selectedTab === own)
            }
            #expect(hidden.bookmarkTab(for: favorite.id) == nil && hidden.bookmarkTab(for: marks[0].id) == nil)
            // A normal window keeps them.
            #expect(rows(normal).contains(.bookmark(marks[0].id)))
            #expect(normal.sidebar.list.folderRow(folder.id) != nil)
            #expect(normal.sidebar.favorites.tileIDs.contains(favorite.id))

            SidebarView.pinsInPrivateWindows = true
            #expect(controller.sidebar.list.pageRows.contains(.bookmark(marks[0].id)))
            #expect(controller.sidebar.list.folderRow(folder.id) != nil)
            #expect(controller.sidebar.favorites.tileIDs.contains(favorite.id))
        }
    }

    // MARK: Pinned tabs as tiles (#539)

    /// A window over the first space with pinned pages A and B in no folder and C in a folder.
    private func pinned(_ body: (BrowserWindowController, [Bookmark], UUID) throws -> Void) throws {
        try fresh(SidebarView.pinnedTilesKey) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let space = Library.shared.spaces[0].id
            let marks = try ["A", "B", "C"].map { title in
                try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tiles/\(title)")!, title: title, to: space))
            }
            _ = try #require(Library.shared.addFolder(named: "Folder", with: [marks[2].id], in: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            try body(controller, marks, space)
        }
    }

    private func rows(_ controller: BrowserWindowController) -> [SidebarItem] {
        controller.sidebar.list.reload(animated: false)
        return controller.sidebar.list.pageRows
    }

    @Test func pinnedTabsAreRowsUntilTurnedOn() throws {
        try pinned { controller, marks, _ in
            #expect(!SidebarView.pinnedTabsAsTiles)
            #expect(rows(controller) == marks.map { .bookmark($0.id) })
            #expect(controller.sidebar.pinnedTiles.tileIDs.isEmpty)
            #expect(controller.sidebar.pinnedTiles.isHidden)
        }
    }

    /// A regular tab and a pinned row inside a folder offer to split a favorite in either pinned-tab layout. The
    /// pinned tile grid must not take a point in the favorites above it.
    @Test func aTabAndAPinnedRowSplitAFavoriteWithPinnedTabsAsTilesOnOrOff() throws {
        try fresh(SidebarView.pinnedTilesKey) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/parity-favorite")!,
                                                      title: "Parity Favorite", in: profile)
            let page = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/parity-folder-page")!,
                                                               title: "Parity Folder Page", to: space))
            _ = try #require(Library.shared.addFolder(named: "Parity Folder", with: [page.id], in: space))
            let manager = TabManager(spaceID: space)
            let tab = manager.newTab(url: URL(string: "https://example.com/parity-tab")!, spaceID: space, select: false)
            defer { tab.close(); manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
            defer { controller.window?.close() }
            controller.window?.orderFront(nil)
            let cases: [(String, TabManager.RowPage)] = [("regular tab", .tab(tab.id)), ("pinned row in a folder", .pinned(page.id))]
            for tiles in [false, true] {
                SidebarView.pinnedTabsAsTiles = tiles
                controller.sidebar.reloadSpaces(current: space)
                controller.sidebar.layoutSubtreeIfNeeded()
                let grid = controller.sidebar.favorites
                grid.layoutSubtreeIfNeeded()
                let tile = try #require(grid.tile(for: favorite.id), "favorite tile with tiles \(tiles)")
                let point = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
                for (name, side) in cases {
                    controller.listDragOverFavorites(at: nil, carrying: nil)
                    let over = controller.listDragOverFavorites(at: point, carrying: side)
                    #expect(over, "\(name) with tiles \(tiles) remains over Favorites")
                    #expect(grid.splitTarget?.id == favorite.id, "\(name) with tiles \(tiles) offers the favorite split")
                }
            }
        }
    }

    @Test func onPagesOutsideFoldersAreTilesUnderTheFavorites() throws {
        try pinned { controller, marks, _ in
            SidebarView.pinnedTabsAsTiles = true
            #expect(UserDefaults.standard.bool(forKey: SidebarView.pinnedTilesKey))
            // The folder's page stays a row; the others are tiles, in their order.
            #expect(rows(controller) == [.bookmark(marks[2].id)])
            #expect(controller.sidebar.pinnedTiles.tileIDs == [marks[0].id, marks[1].id])
            controller.sidebar.layoutSubtreeIfNeeded()
            #expect(!controller.sidebar.pinnedTiles.isHidden)
            // ⌘1 and the row keys count them after the favorites, before the rows.
            #expect(Array(controller.tabRowStops.prefix(3)) == [.bookmark(marks[0].id), .bookmark(marks[1].id), .bookmark(marks[2].id)])
            SidebarView.pinnedTabsAsTiles = false
            #expect(rows(controller) == marks.map { .bookmark($0.id) })
            #expect(controller.sidebar.pinnedTiles.tileIDs.isEmpty)
        }
    }

    /// Turning Pinned tabs as tiles on or off updates every open window, not only the one in front.
    @Test func togglingPinnedTilesUpdatesEveryWindow() throws {
        try fresh(SidebarView.pinnedTilesKey) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let space = Library.shared.spaces[0].id
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tiles/window")!,
                                                              title: "Window Tile", to: space))
            var managers: [TabManager] = []
            var controllers: [BrowserWindowController] = []
            defer {
                controllers.forEach { $0.window?.close() }
                managers.forEach { $0.invalidate() }
            }
            for index in 0..<2 {
                let manager = TabManager(spaceID: space)
                managers.append(manager)
                let controller = BrowserWindowController(tabManager: manager,
                                                         frame: NSRect(x: CGFloat(index) * 700, y: 0, width: 700, height: 600))
                controllers.append(controller)
                controller.window?.orderFront(nil)
                controller.sidebar.layoutSubtreeIfNeeded()
            }
            func waitUntil(_ condition: () -> Bool) {
                let deadline = Date().addingTimeInterval(2)
                while !condition() && Date() < deadline {
                    RunLoop.main.run(until: Date().addingTimeInterval(0.01))
                }
            }
            SidebarView.pinnedTabsAsTiles = true
            waitUntil { controllers.allSatisfy { $0.sidebar.pinnedTiles.tileIDs == [pin.id] } }
            #expect(controllers.allSatisfy { $0.sidebar.pinnedTiles.tileIDs == [pin.id] })
            SidebarView.pinnedTabsAsTiles = false
            waitUntil { controllers.allSatisfy { $0.sidebar.pinnedTiles.tileIDs.isEmpty } }
            #expect(controllers.allSatisfy { $0.sidebar.pinnedTiles.tileIDs.isEmpty })
        }
    }

    @Test func aTileOpensUnloadsAndHasThePinnedTabsMenu() throws {
        try pinned { controller, marks, _ in
            SidebarView.pinnedTabsAsTiles = true
            let grid = controller.sidebar.pinnedTiles
            grid.onOpen?(marks[0])
            let page = try #require(controller.tabManager.bookmarkTab(for: marks[0].id))
            #expect(controller.tabManager.selectedTab === page)
            let menu = try #require(grid.onMenu?(marks[0]))
            let pinnedMenu = SidebarMenus.itemMenu(for: .pinned((marks[0]).id), controller: controller)
            #expect(menu.items.map(\.title) == pinnedMenu.items.map(\.title))
            grid.onClosePage?(marks[0])
            #expect(controller.tabManager.bookmarkTab(for: marks[0].id) == nil)
            #expect(Library.shared.bookmark(marks[0].id) != nil)
        }
    }

    @Test func draggingATileReordersThePinnedPages() throws {
        try pinned { controller, marks, space in
            SidebarView.pinnedTabsAsTiles = true
            controller.sidebar.pinnedTiles.onReorder?(marks[1], 0)
            #expect(Library.shared.bookmarks(in: space).map(\.id) == [marks[1].id, marks[0].id, marks[2].id])
            #expect(Library.shared.folderID(containing: marks[1].id) == nil)
            #expect(controller.sidebar.pinnedTiles.tileIDs == [marks[1].id, marks[0].id])
            controller.sidebarUndo.undo()
            #expect(Library.shared.bookmarks(in: space).map(\.id) == marks.map(\.id))
        }
    }

    /// Aims the pinned tiles' drop bar just inside the first tile's leading edge.
    private func aimAtFirstTile(_ controller: BrowserWindowController) throws {
        let grid = controller.sidebar.pinnedTiles
        controller.sidebar.layoutSubtreeIfNeeded()
        let first = try #require(grid.tile(for: grid.tileIDs[0]))
        grid.isDropTarget = true
        grid.hoverDrop(at: first.convert(NSPoint(x: 1, y: first.bounds.midY), to: nil), carrying: nil)
        #expect(grid.dropIndex == 0)
    }

    @Test func aFoldersPageDroppedOnTheTilesIsPinnedThereOutOfItsFolder() throws {
        try pinned { controller, marks, space in
            SidebarView.pinnedTabsAsTiles = true
            try aimAtFirstTile(controller)
            #expect(controller.listDropOnFavorites([.bookmark(marks[2].id)], dragged: .bookmark(marks[2].id)))
            #expect(Library.shared.bookmarks(in: space).map(\.id) == [marks[2].id, marks[0].id, marks[1].id])
            #expect(Library.shared.folderID(containing: marks[2].id) == nil)
            #expect(controller.sidebar.pinnedTiles.tileIDs == [marks[2].id, marks[0].id, marks[1].id])
            #expect(!controller.sidebar.pinnedTiles.isDropTarget)
        }
    }

    @Test func aFavoriteDroppedOnTheTilesIsPinnedThereAndLeavesFavorites() throws {
        try pinned { controller, marks, space in
            SidebarView.pinnedTabsAsTiles = true
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/tiles/F")!, title: "F",
                                                      in: Library.shared.profileID(ofSpace: space))
            try aimAtFirstTile(controller)
            let dropped = controller.sidebar.favorites.onDrop?(favorite, NSPoint(x: -20000, y: -20000))
            #expect(dropped?.handled == true)
            #expect(!Library.shared.isFavorite(favorite.id))
            #expect(Library.shared.bookmarks(in: space).map(\.id).first == favorite.id)
            #expect(controller.sidebar.pinnedTiles.tileIDs.first == favorite.id)
        }
    }

    @Test func aPinnedSplitIsOneTileAndAFoldedSectionKeepsOnlyOpenOnes() throws {
        try pinned { controller, marks, space in
            SidebarView.pinnedTabsAsTiles = true
            Library.shared.joinKept(try #require(Library.shared.bookmark(marks[1].id)), onto: marks[0].id, .pair(onRight: true))
            controller.reloadPinnedTiles()
            #expect(controller.sidebar.pinnedTiles.tileIDs == [marks[0].id])
            #expect(controller.sidebar.tile(for: marks[1].id) === controller.sidebar.tile(for: marks[0].id))
            let saved = SidebarListView.debugCollapsed
            defer { SidebarListView.debugCollapsed = saved }
            SidebarListView.debugCollapsed = [space.uuidString]
            controller.reloadPinnedTiles()
            #expect(controller.sidebar.pinnedTiles.tileIDs.isEmpty)
        }
    }

    @Test func aTilesSlotIsAPlaceAmongThePinnedPages() {
        let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID()
        // C is in a folder, between the tiles; D and E are a split.
        let order = [a, c, b, d, e]
        let tiles = [[a], [b], [d, e]]
        #expect(Library.pinnedIndex(forTile: 0, tiles: tiles, order: order) == 0)
        #expect(Library.pinnedIndex(forTile: 1, tiles: tiles, order: order) == 2)
        #expect(Library.pinnedIndex(forTile: 2, tiles: tiles, order: order) == 3)
        #expect(Library.pinnedIndex(forTile: 3, tiles: tiles, order: order) == 5)
        #expect(Library.pinnedIndex(forTile: 0, tiles: [], order: order) == 0)
    }

    // MARK: One pinned tab as a tile (#670)

    private func runItem(_ title: String, for page: Bookmark, _ controller: BrowserWindowController) throws {
        let menu = SidebarMenus.itemMenu(for: .pinned((try #require(Library.shared.bookmark(page.id))).id), controller: controller)
        let item = try #require(menu.items.first { $0.title == title }, "\(menu.items.map(\.title))")
        (item.representedObject as? SidebarMenus.Handler)?.run()
    }

    private func titles(_ page: Bookmark, _ controller: BrowserWindowController) throws -> [String] {
        SidebarMenus.itemMenu(for: .pinned((try #require(Library.shared.bookmark(page.id))).id), controller: controller).items.map(\.title)
    }

    @Test func showAsTileMakesOnePinATileAndUndoes() throws {
        try pinned { controller, marks, _ in
            #expect(try titles(marks[0], controller).contains("Show as Tile"))
            try runItem("Show as Tile", for: marks[0], controller)
            #expect(Library.shared.bookmark(marks[0].id)?.tile == true)
            #expect(Library.shared.bookmark(marks[1].id)?.tile == nil, "a pin you didn't touch")
            #expect(rows(controller) == [.bookmark(marks[1].id), .bookmark(marks[2].id)])
            #expect(controller.sidebar.pinnedTiles.tileIDs == [marks[0].id])
            #expect(try titles(marks[0], controller).contains("Show as Row"))
            #expect(controller.sidebarUndo.undoActionName == "Show as Tile")
            controller.sidebarUndo.undo()
            #expect(Library.shared.bookmark(marks[0].id)?.tile == nil)
            #expect(rows(controller) == marks.map { .bookmark($0.id) })
            #expect(controller.sidebar.pinnedTiles.tileIDs.isEmpty)
        }
    }

    @Test func aPageInAFolderIsNeverOfferedAsATile() throws {
        try pinned { controller, marks, _ in
            let folder = try titles(marks[2], controller)
            #expect(!folder.contains("Show as Tile") && !folder.contains("Show as Row"))
            SidebarView.pinnedTabsAsTiles = true
            #expect(!(try titles(marks[2], controller)).contains("Show as Row"))
        }
    }

    @Test func oneTileCountsAfterTheFavoritesBeforeTheRows() throws {
        try pinned { controller, marks, _ in
            try runItem("Show as Tile", for: marks[1], controller)
            #expect(rows(controller) == [.bookmark(marks[0].id), .bookmark(marks[2].id)])
            #expect(Array(controller.tabRowStops.prefix(3)) == [.bookmark(marks[1].id), .bookmark(marks[0].id), .bookmark(marks[2].id)])
        }
    }

    @Test func withTheSettingOnAPinSetAsARowStaysARow() throws {
        try pinned { controller, marks, _ in
            SidebarView.pinnedTabsAsTiles = true
            try runItem("Show as Row", for: marks[0], controller)
            #expect(Library.shared.bookmark(marks[0].id)?.tile == false)
            #expect(rows(controller) == [.bookmark(marks[0].id), .bookmark(marks[2].id)])
            #expect(controller.sidebar.pinnedTiles.tileIDs == [marks[1].id])
            #expect(Array(controller.tabRowStops.prefix(3)) == [.bookmark(marks[1].id), .bookmark(marks[0].id), .bookmark(marks[2].id)])
            // Off, the pins never set are rows again; the one set stays a row either way.
            SidebarView.pinnedTabsAsTiles = false
            #expect(rows(controller) == marks.map { .bookmark($0.id) })
            SidebarView.pinnedTabsAsTiles = true
            #expect(controller.sidebar.pinnedTiles.tileIDs == [marks[1].id])
        }
    }

    @Test func aRowDroppedBetweenTilesBecomesATileInOneUndo() throws {
        try pinned { controller, marks, space in
            // Set without ⌘Z, which would group with the drop's in one event.
            Library.shared.showAsTile(true, [marks[0].id])
            try aimAtFirstTile(controller)
            #expect(controller.listDropOnFavorites([.bookmark(marks[1].id)], dragged: .bookmark(marks[1].id)))
            #expect(Library.shared.bookmarks(in: space).map(\.id) == [marks[1].id, marks[0].id, marks[2].id])
            #expect(controller.sidebar.pinnedTiles.tileIDs == [marks[1].id, marks[0].id])
            #expect(rows(controller) == [.bookmark(marks[2].id)])
            controller.sidebarUndo.undo()
            #expect(Library.shared.bookmark(marks[1].id)?.tile == nil)
            #expect(Library.shared.bookmarks(in: space).map(\.id) == marks.map(\.id))
            #expect(controller.sidebar.pinnedTiles.tileIDs == [marks[0].id])
        }
    }

    @Test func aTileDroppedAmongTheRowsBecomesARowInOneUndo() throws {
        try pinned { controller, marks, space in
            SidebarView.pinnedTabsAsTiles = true
            // The grid's drop among the rows, after C's folder.
            controller.move(.pinned(marks[0].id), to: .pinned, at: TabManager.ItemLanding(space: space, index: 3))
            #expect(Library.shared.bookmark(marks[0].id)?.tile == false)
            #expect(controller.sidebar.pinnedTiles.tileIDs == [marks[1].id])
            #expect(rows(controller) == [.bookmark(marks[2].id), .bookmark(marks[0].id)])
            controller.sidebarUndo.undo()
            #expect(Library.shared.bookmark(marks[0].id)?.tile == nil)
            #expect(controller.sidebar.pinnedTiles.tileIDs == [marks[0].id, marks[1].id])
        }
    }

    /// A tab, a favorite and a folder's page let go among the rows are rows there with the setting on and off, one ⌘Z
    /// each; the same ones pinned from a menu follow the setting.
    @Test(arguments: [false, true]) func whatIsDroppedAmongTheRowsIsARowWhateverTheSetting(_ setting: Bool) throws {
        try pinned { controller, marks, space in
            SidebarView.pinnedTabsAsTiles = setting
            Library.shared.showAsTile(false, [marks[0].id])
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/tiles/F")!, title: "F",
                                                      in: Library.shared.profileID(ofSpace: space))
            let tab = controller.tabManager.newTab(url: URL(string: "https://example.com/tiles/tab")!, spaceID: space, select: false)
            let other = controller.tabManager.newTab(url: URL(string: "https://example.com/tiles/other")!, spaceID: space, select: false)
            defer { tab.close(); other.close() }
            let before = Library.shared.snapshot
            let top = SidebarDrop(section: .bookmarks, index: 0, folder: nil, place: .gap(above: nil, below: .bookmark(marks[0].id), depth: 0))
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            @MainActor func dropped(_ page: TabManager.RowPage, _ landing: TabManager.ItemLanding, _ what: String) throws {
                undo.beginUndoGrouping()
                controller.move(page, to: .pinned, at: landing)
                undo.endUndoGrouping()
                let id = page.isTab ? try #require(tab.bookmarkID) : page.id
                #expect(rows(controller).contains(.bookmark(id)), "\(what), setting \(setting): a row")
                #expect(!controller.sidebar.pinnedTiles.tileIDs.contains(id), "\(what), setting \(setting): no tile")
                undo.undo()
                #expect(Library.shared.snapshot == before, "\(what): one undo")
            }
            try dropped(.tab(tab.id), TabManager.ItemLanding(space: space, index: 0, alone: true), "a tab")
            try dropped(.pinned(favorite.id), TabManager.ItemLanding(space: space, index: 0), "a favorite")
            try dropped(.pinned(marks[2].id), TabManager.ItemLanding(space: space, index: 0, gap: top), "a folder's page")
            undo.beginUndoGrouping()
            controller.move(.tab(other.id), to: .pinned)
            undo.endUndoGrouping()
            #expect(Library.shared.isPinnedTile(try #require(other.bookmarkID)) == setting, "from a menu it's as the setting says")
        }
    }

    /// Dropped on either side of a tile's or a row's middle, a page joins it as what it is, the setting on or off.
    @Test(arguments: [false, true]) func aPageDroppedOnAMiddleKeepsTheTileOrRow(_ setting: Bool) throws {
        for tile in [false, true] {
            for onRight in [false, true] {
                try pinned { controller, marks, space in
                    SidebarView.pinnedTabsAsTiles = setting
                    Library.shared.showAsTile(tile, [marks[0].id])
                    let tab = controller.tabManager.newTab(url: URL(string: "https://example.com/tiles/tab")!, spaceID: space, select: false)
                    defer { tab.close() }
                    controller.dropOnMiddle(.tab(tab.id), onto: .pinned(marks[0].id), onRight: onRight)
                    #expect(Library.shared.pinnedSplit(containing: marks[0].id) != nil)
                    #expect(Library.shared.isPinnedTile(marks[0].id) == tile, "setting \(setting), a \(tile ? "tile" : "row"), on the \(onRight ? "right" : "left")")
                }
            }
        }
    }

    @Test func aPinnedSplitIsATileOrARowAsOne() throws {
        try pinned { controller, marks, _ in
            Library.shared.joinKept(try #require(Library.shared.bookmark(marks[1].id)), onto: marks[0].id, .pair(onRight: true))
            try runItem("Show as Tile", for: marks[1], controller)
            #expect(Library.shared.bookmark(marks[0].id)?.tile == true && Library.shared.bookmark(marks[1].id)?.tile == true)
            controller.reloadPinnedTiles()
            #expect(controller.sidebar.pinnedTiles.tileIDs == [marks[0].id])
            #expect(rows(controller) == [.bookmark(marks[2].id)])
        }
    }

    @Test func theFavoritesKeepTheirLookWhateverTheSpacesTiles() throws {
        try fresh(SidebarView.pinnedTilesKey) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorites = ["F", "G"].map { Library.shared.addFavorite(url: URL(string: "https://example.com/fav/\($0)")!, title: $0, in: profile) }
            _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tiles/P0")!, title: "P0", to: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
            defer { controller.window?.close() }
            let sidebar = controller.sidebar
            let ids = [favorites[0].id, favorites[1].id]
            func frames() -> [NSRect] {
                sidebar.layoutSubtreeIfNeeded()
                var frames: [NSRect] = []
                for id in ids { if let tile = sidebar.favorites.tile(for: id) { frames.append(tile.frame) } }
                return frames
            }
            let alone = frames()
            #expect(alone.count == 2)
            SidebarView.pinnedTabsAsTiles = true
            #expect(frames() == alone, "one pinned tile")
            for i in 1..<6 { _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tiles/P\(i)")!, title: "P\(i)", to: space)) }
            controller.reloadPinnedTiles()
            #expect(sidebar.pinnedTiles.tileIDs.count >= 6)
            #expect(frames() == alone, "six pinned tiles")
            // The pinned tiles take their own columns from their own count.
            let pinned = sidebar.pinnedTiles
            let count = pinned.tileIDs.count
            let columns = max(2, min(FavoritesView.columns(for: pinned.bounds.width, count: count), count))
            let tops = Set(pinned.tileIDs.compactMap { pinned.tile(for: $0)?.frame.minY })
            #expect(tops.count == (count + columns - 1) / columns)
        }
    }
}
