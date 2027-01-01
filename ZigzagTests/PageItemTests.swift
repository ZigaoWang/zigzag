import AppKit
import Foundation
import Testing
@testable import Zigzag

/// A page is the same item wherever it sits (#1009): among the tabs, pinned, in a folder or a favorite, alone or in a
/// split or tile group of up to four. One rule decides what a drop on a middle does. Checked away from the saved library.
@MainActor @Suite(.serialized) struct PageItemTests {
    enum Place: String, CaseIterable, Sendable { case tabs, pinned, folder, favorites }

    nonisolated private static let shapes: [Int: TileShape] = [
        2: TileShape(regions: [.left, .right], column: 0.4),
        3: TileShape(regions: [.left, .topRight, .bottomRight], column: 0.35, row: 0.55),
        4: TileShape(regions: [.topLeft, .topRight, .bottomLeft, .bottomRight], column: 0.3, row: 0.7),
    ]

    func inWindow(_ body: (BrowserWindowController, UUID) throws -> Void) rethrows {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        try body(controller, space)
    }

    /// What a relaunch finds: Library.json as the library's own writer leaves it in the test data folder, read from
    /// the file and tidied the way launch does it.
    func relaunched() throws -> (spaces: [SpaceInfo], favorites: [Bookmark], favoriteSplits: [PinnedSplit]) {
        Library.shared.flush()
        let stored = try #require(Library.read(Paths.library).stored, "Library.json reads back")
        let directory = JSONStore.load(ProfileDirectory.self, from: Paths.profiles) ?? ProfileDirectory()
        let (favorites, splits) = Library.tidied(stored.favorites ?? [], splits: stored.favoriteSplits ?? [], directory: directory)
        return (Library.keepingDefaultColors(stored.spaces.map(\.upgraded)), favorites, splits)
    }

    func address(_ name: String, _ i: Int) -> URL { URL(string: "https://example.com/item/\(name)/\(i)")! }

    /// An item of `count` pages kept at `place`, not open unless it's tabs; its pages in order.
    func make(_ count: Int, at place: Place, named name: String, in controller: BrowserWindowController, _ space: UUID) throws -> [TabManager.RowPage] {
        let manager = controller.tabManager
        let shape = Self.shapes[count]
        switch place {
        case .tabs:
            let tabs = (0..<count).map { Tab(url: address(name, $0), title: "\(name)\($0)", spaceID: space) }
            manager.adopt(tabs, in: space)
            if let shape { manager.makeGroup(tabs, shape: shape) }
            return tabs.map { .tab($0.id) }
        case .pinned, .folder:
            let marks = try (0..<count).map { try #require(Library.shared.addBookmark(url: address(name, $0), title: "\(name)\($0)", to: space)) }
            if let shape {
                let pair = try #require(TabManager.SplitPair(ids: marks.map(\.id), shape: shape))
                Library.shared.addPinnedSplits([PinnedSplit(layout: pair)], in: space)
            }
            if place == .folder { _ = try #require(Library.shared.addFolder(named: "Folder \(name)", with: marks.map(\.id), in: space)) }
            return marks.map { .pinned($0.id) }
        case .favorites:
            let profile = Library.shared.profileID(ofSpace: space)
            let marks = (0..<count).map { Bookmark(url: address(name, $0), title: "\(name)\($0)") }
            if let shape {
                let pair = try #require(TabManager.SplitPair(ids: marks.map(\.id), shape: shape))
                Library.shared.addFavoriteSplit(marks, as: PinnedSplit(layout: pair), in: profile)
            } else {
                Library.shared.addFavorite(url: marks[0].url, title: marks[0].title, id: marks[0].id, in: profile)
            }
            return marks.map { .pinned($0.id) }
        }
    }

    /// The addresses of the item `page` is in, in its order, and where it's kept.
    func item(of page: TabManager.RowPage, in controller: BrowserWindowController, _ space: UUID) -> (pages: [URL], place: Place)? {
        let manager = controller.tabManager
        switch page {
        case .tab(let id):
            guard let tab = manager.tab(with: id), tab.bookmarkID == nil, manager.tabs(in: space).contains(where: { $0 === tab }) else { return nil }
            return (manager.panes(of: tab).compactMap(\.url), .tabs)
        case .pinned(let id):
            let ids = Library.shared.pinnedSplit(containing: id)?.ids ?? [id]
            let marks = ids.compactMap { Library.shared.bookmark($0) }
            guard marks.count == ids.count else { return nil }
            if ids.allSatisfy(Library.shared.isFavorite) { return (marks.map(\.url), .favorites) }
            guard ids.allSatisfy({ Library.shared.spaceID(ofBookmark: $0) == space && !Library.shared.isFavorite($0) }) else { return nil }
            let folders = Library.shared.folders(in: space)
            let inFolder = folders.contains { folder in ids.allSatisfy(folder.bookmarkIDs.contains) }
            let inNone = !folders.contains { folder in ids.contains(where: folder.bookmarkIDs.contains) }
            guard inFolder || inNone else { return nil }
            return (marks.map(\.url), inFolder ? .folder : .pinned)
        }
    }

    /// The page as it's named once it has moved: by its address.
    func find(_ url: URL, in controller: BrowserWindowController, _ space: UUID) -> TabManager.RowPage? {
        if let tab = controller.tabManager.tabs(in: space).first(where: { $0.url == url && $0.bookmarkID == nil }) { return .tab(tab.id) }
        let kept = Library.shared.bookmarks(in: space) + Library.shared.favorites(in: Library.shared.profileID(ofSpace: space))
        return kept.first { $0.url == url }.map { .pinned($0.id) }
    }

    /// A page alone, from any place, dropped on the middle of an item in any place: onto a page it makes a split,
    /// onto a split or group it joins, and four pages take no more. The result is kept where the target is, and one
    /// ⌘Z puts everything back.
    @Test(arguments: Place.allCases, Place.allCases) func aPageDroppedOnAMiddleJoinsWhateverIsThere(target: Place, carried: Place) throws {
        for count in 1...4 {
            try inWindow { controller, space in
                let manager = controller.tabManager
                let pages = try make(count, at: target, named: "t", in: controller, space)
                let page = try make(1, at: carried, named: "c", in: controller, space)[0]
                controller.sidebar.list.reload(animated: false)
                let onRight = count % 2 == 1
                let offer = manager.middleDrop(page, onto: pages[0], onRight: onRight)
                guard count < 4 else {
                    #expect(offer == nil, "\(carried) onto four \(target): full")
                    #expect(manager.middleDrop(page, onto: pages[0], onRight: !onRight) == nil)
                    return
                }
                #expect(offer != nil, "\(carried) onto \(count) \(target)")
                if count == 1 { #expect(offer == .pair(onRight: onRight)) }
                let before = Library.shared.snapshot, tabsBefore = manager.tabs(in: space).map(\.id)
                let undo = controller.sidebarUndo
                undo.groupsByEvent = false
                undo.beginUndoGrouping()
                controller.dropOnMiddle(page, onto: pages[0], onRight: onRight)
                undo.endUndoGrouping()
                let anchor = try #require(find(address("t", 0), in: controller, space))
                let joined = try #require(item(of: anchor, in: controller, space), "\(carried) onto \(count) \(target): one item")
                #expect(joined.place == target, "\(carried) onto \(count) \(target): kept where the target is")
                #expect(joined.pages.count == count + 1)
                #expect(Set(joined.pages) == Set((0..<count).map { address("t", $0) } + [address("c", 0)]))
                if count == 1 { #expect(joined.pages == (onRight ? [address("t", 0), address("c", 0)] : [address("c", 0), address("t", 0)])) }
                // The carried page is in one place only.
                let everywhere = manager.tabs(in: space).filter { $0.bookmarkID == nil }.compactMap(\.url)
                    + Library.shared.bookmarks(in: space).map(\.url) + Library.shared.favorites(in: Library.shared.profileID(ofSpace: space)).map(\.url)
                #expect(everywhere.filter { $0 == address("c", 0) }.count == 1)
                undo.undo()
                #expect(Library.shared.snapshot == before, "\(carried) onto \(count) \(target): ⌘Z puts the library back")
                #expect(manager.tabs(in: space).map(\.id) == tabsBefore)
                let back = try #require(item(of: pages[0], in: controller, space))
                #expect(back.pages == (0..<count).map { address("t", $0) } && back.place == target)
            }
        }
    }

    /// A pinned page of another space dropped on a pinned page's middle joins it, pinned in the space the page dropped
    /// on is in; one ⌘Z sends it back to its own.
    @Test func aPinnedPageOfAnotherSpaceJoinsAPinnedPage() throws {
        try inWindow { controller, space in
            let other = Library.shared.addSpace(name: "Other").id
            let target = try make(1, at: .pinned, named: "t", in: controller, space)[0]
            let carried = try #require(Library.shared.addBookmark(url: address("c", 0), title: "c0", to: other))
            #expect(controller.tabManager.middleDrop(.pinned(carried.id), onto: target, onRight: true) == .pair(onRight: true))
            let before = Library.shared.snapshot
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            controller.dropOnMiddle(.pinned(carried.id), onto: target, onRight: true)
            undo.endUndoGrouping()
            let joined = try #require(item(of: target, in: controller, space))
            #expect(joined.pages == [address("t", 0), address("c", 0)] && joined.place == .pinned)
            #expect(Library.shared.spaceID(ofBookmark: carried.id) == space && Library.shared.bookmarks(in: other).isEmpty)
            undo.undo()
            #expect(Library.shared.snapshot == before && Library.shared.spaceID(ofBookmark: carried.id) == other)
        }
    }

    /// A whole split never joins another, and a page never joins itself or its own split.
    @Test(arguments: Place.allCases) func aSplitIsNeverCarriedIntoAnother(place: Place) throws {
        try inWindow { controller, space in
            let manager = controller.tabManager
            let split = try make(2, at: place, named: "s", in: controller, space)
            for target in Place.allCases {
                let other = try make(1, at: target, named: "o\(target.rawValue)", in: controller, space)[0]
                #expect(manager.middleDrop(split[0], onto: other, onRight: true) == nil)
                #expect(manager.middleDrop(split[1], onto: other, onRight: false) == nil)
            }
            #expect(manager.middleDrop(split[0], onto: split[1], onRight: true) == nil)
            #expect(manager.middleDrop(split[0], onto: split[0], onRight: true) == nil)
        }
    }

    /// A tab row dragged by the list's own drag onto the middle of a split favorite's tile is its third page, and the
    /// next its fourth; the tile then shows four icons inside its frame, and a fifth tab is only offered the gaps.
    @Test func aRowDraggedOntoASplitFavoritesTileGrowsItToFour() throws {
        try inWindow { controller, space in
            let manager = controller.tabManager
            let window = try #require(controller.window)
            let split = try make(2, at: .favorites, named: "f", in: controller, space)
            let tabs = try make(1, at: .tabs, named: "a", in: controller, space) + make(1, at: .tabs, named: "b", in: controller, space)
                + make(1, at: .tabs, named: "c", in: controller, space)
            window.orderFront(nil)
            let grid = controller.sidebar.favorites
            for (step, page) in tabs.enumerated() {
                guard case .tab(let id) = page, case .pinned(let lead) = split[0] else { return }
                controller.sidebar.reloadSpaces(current: space)
                controller.sidebar.layoutSubtreeIfNeeded()
                controller.sidebar.list.reload(animated: false)
                controller.sidebar.list.layoutSubtreeIfNeeded()
                grid.layoutSubtreeIfNeeded()
                let tile = try #require(grid.tile(for: lead) as? FavoriteTile)
                let middle = tile.convert(NSPoint(x: tile.bounds.midX + 2, y: tile.bounds.midY), to: nil)
                let row = try #require(controller.sidebar.list.tabRow(id))
                let start = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
                let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                let finger = TouchCarry()
                TouchCarry.starting = finger
                defer { TouchCarry.starting = nil }
                #expect((row as? InteractiveView)?.onDragStart?(down) == true)
                finger.move(to: start)
                finger.move(to: middle)
                #expect(grid.isDropTarget)
                let pagesBefore = Library.shared.pinnedSplit(containing: lead)?.ids.count
                if step < 2 {
                    #expect(grid.splitTarget?.id == lead, "page \(step + 3) is offered the tile's middle")
                } else {
                    #expect(grid.splitTarget == nil, "four pages: the middle takes no more")
                }
                finger.release(at: middle)
                let group = try #require(Library.shared.pinnedSplit(containing: lead))
                if step < 2 {
                    #expect(group.ids.count == step + 3)
                    #expect(manager.tab(with: id)?.bookmarkID.map(group.contains) == true)
                } else {
                    #expect(group.ids.count == pagesBefore)
                }
            }
            controller.sidebar.reloadSpaces(current: space)
            controller.sidebar.layoutSubtreeIfNeeded()
            grid.layoutSubtreeIfNeeded()
            guard case .pinned(let lead) = split[0] else { return }
            let group = try #require(Library.shared.pinnedSplit(containing: lead))
            #expect(group.ids.count == 4 && group.shape.regions.count == 4)
            let tile = try #require(grid.tile(for: group.left) as? FavoriteTile)
            tile.layoutSubtreeIfNeeded()
            let icons = tile.subviews.compactMap { $0 as? FaviconView }.filter { !$0.isHidden }.map(\.frame)
            #expect(icons.count == 4)
            #expect(icons.allSatisfy { tile.bounds.contains($0) })
            #expect(Set(icons.map(\.midX)).count == 2 && Set(icons.map(\.midY)).count == 2)
        }
    }

    /// A favorite's tile and a pinned tile carried over the list are offered a row's middle, as a row carried there
    /// is: the row lights its half and the line hides; let go, the two are a split kept where the row is.
    @Test(arguments: [Place.favorites, .pinned], [Place.tabs, .pinned]) func aTileCarriedOverTheListIsOfferedARowsMiddle(tile place: Place, row target: Place) throws {
        try inWindow { controller, space in
            let window = try #require(controller.window)
            let carried = try make(1, at: place, named: "c", in: controller, space)[0]
            if place == .pinned { Library.shared.showAsTile(true, [carried.id]) }
            let onto = try make(1, at: target, named: "t", in: controller, space)[0]
            if target == .pinned { Library.shared.showAsTile(false, [onto.id]) }
            window.orderFront(nil)
            controller.sidebar.reloadSpaces(current: space)
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.sidebar.list.layoutSubtreeIfNeeded()
            let grid = place == .favorites ? controller.sidebar.favorites : controller.sidebar.pinnedTiles
            grid.layoutSubtreeIfNeeded()
            let tile = try #require(grid.tile(for: carried.id) as? FavoriteTile)
            let list = controller.sidebar.list
            let row = try #require((target == .tabs ? list.tabRow(onto.id) : list.bookmarkRow(onto.id)) as? TabRowView)
            let start = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
            let middle = row.convert(NSPoint(x: row.bounds.maxX - 30, y: row.bounds.midY), to: nil)
            let edge = row.convert(NSPoint(x: row.bounds.maxX - 30, y: row.isFlipped ? row.bounds.maxY - 1 : 1), to: nil)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { TouchCarry.starting = nil }
            #expect(tile.onDragStart?(down) == true)
            finger.move(to: start)
            // In the gap under the row: the line, and no half lit.
            finger.move(to: edge)
            #expect(row.splitDropSide == nil && list.lineScreenRect != nil, "\(place) over a gap by \(target): the line")
            finger.move(to: middle)
            #expect(row.splitDropSide == 1 && list.lineScreenRect == nil, "\(place) on a \(target) row's middle: its half lit, no line")
            let undo = controller.sidebarUndo
            let before = Library.shared.snapshot
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            finger.release(at: middle)
            undo.endUndoGrouping()
            #expect(row.splitDropSide == nil)
            let anchor = try #require(find(address("t", 0), in: controller, space))
            let joined = try #require(item(of: anchor, in: controller, space))
            #expect(joined.pages == [address("t", 0), address("c", 0)] && joined.place == target, "\(place) onto a \(target) row: a split kept where the row is")
            undo.undo()
            #expect(Library.shared.snapshot == before)
        }
    }

    /// A favorite's or a pinned tile let go on a closed folder's row goes into it, as a pinned row does; on a live
    /// folder, which fills itself, it goes back to its place.
    @Test(arguments: [Place.favorites, .pinned], [false, true]) func aTileLetGoOnAShutFolderGoesIn(tile place: Place, live: Bool) throws {
        try inWindow { controller, space in
            let window = try #require(controller.window), library = Library.shared
            let carried = try make(1, at: place, named: "c", in: controller, space)[0]
            if place == .pinned { library.showAsTile(true, [carried.id]) }
            let inside = try #require(library.addBookmark(url: address("in", 0), title: "In", to: space))
            library.showAsTile(false, [inside.id])
            let folder = live
                ? try #require(library.addLiveFolder(named: "Shut", source: .feed(address("feed", 0)), limit: 5, namedByFeed: false, in: space)).id
                : try #require(library.addFolder(named: "Shut", with: [inside.id], in: space)).id
            library.setFolderOpen(folder, false)
            window.orderFront(nil)
            controller.sidebar.reloadSpaces(current: space)
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.sidebar.list.layoutSubtreeIfNeeded()
            let grid = place == .favorites ? controller.sidebar.favorites : controller.sidebar.pinnedTiles
            grid.layoutSubtreeIfNeeded()
            let tile = try #require(grid.tile(for: carried.id) as? FavoriteTile)
            let row = try #require(controller.sidebar.list.folderRow(folder))
            func center(_ view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }
            let start = center(tile)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { TouchCarry.starting = nil }
            let before = library.snapshot, undo = controller.sidebarUndo
            #expect(tile.onDragStart?(down) == true)
            finger.move(to: start)
            finger.move(to: center(row))
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            finger.release(at: center(row))
            undo.endUndoGrouping()
            if live {
                #expect(library.snapshot == before)
            } else {
                #expect(library.folderID(containing: carried.id) == folder && !library.isFavorite(carried.id))
                undo.undo()
                #expect(library.snapshot == before)
            }
        }
    }

    /// A pinned tile let go on the page opens beside it, as its row does, and the place it would take shows meanwhile.
    @Test func aPinnedTileLetGoOnThePageOpensBesideIt() throws {
        try inWindow { controller, space in
            let window = try #require(controller.window), library = Library.shared, manager = controller.tabManager
            let carried = try make(1, at: .pinned, named: "c", in: controller, space)[0]
            library.showAsTile(true, [carried.id])
            let shown = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Shown")
            window.orderFront(nil)
            controller.sidebar.reloadSpaces(current: space)
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.root.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.pinnedTiles
            grid.layoutSubtreeIfNeeded()
            let tile = try #require(grid.tile(for: carried.id) as? FavoriteTile)
            let start = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
            let card = controller.root.card
            let edge = card.convert(NSPoint(x: card.bounds.maxX - 40, y: card.bounds.midY), to: nil)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { TouchCarry.starting = nil }
            #expect(tile.onDragStart?(down) == true)
            finger.move(to: start)
            finger.move(to: edge)
            #expect(controller.root.splitDropHint.isShowing)
            finger.release(at: edge)
            #expect(!controller.root.splitDropHint.isShowing)
            let kept = try #require(manager.bookmarkTab(for: carried.id))
            #expect(manager.split(for: shown)?.contains(kept.id) == true)
        }
    }

    /// A pinned tile carried to another space, opened meanwhile, lands among that space's tiles where the bar shows,
    /// and one ⌘Z brings it back.
    @Test func aPinnedTileCarriedIntoAnotherSpacesTilesLandsThere() throws {
        try inWindow { controller, space in
            let window = try #require(controller.window), library = Library.shared
            let carried = try make(1, at: .pinned, named: "c", in: controller, space)[0]
            library.showAsTile(true, [carried.id])
            let other = library.addSpace(name: "Tiles there").id
            let there = ["one", "two"].compactMap { library.addBookmark(url: URL(string: "https://example.com/\($0)")!, title: $0, to: other)?.id }
            library.showAsTile(true, there)
            window.orderFront(nil)
            let sidebar = controller.sidebar, grid = sidebar.pinnedTiles
            func settle(_ shown: UUID) {
                sidebar.reloadSpaces(current: shown)
                sidebar.layoutSubtreeIfNeeded()
                grid.layoutSubtreeIfNeeded()
            }
            settle(space)
            let tile = try #require(grid.tile(for: carried.id) as? FavoriteTile)
            func center(_ view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }
            let start = center(tile)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { TouchCarry.starting = nil }
            #expect(tile.onDragStart?(down) == true)
            finger.move(to: start)
            // Held on the other space's dot, it opens.
            controller.tabManager.showSpaceKeepingPage(other)
            settle(other)
            let first = try #require(grid.tile(for: there[0])), second = try #require(grid.tile(for: there[1]))
            #expect(grid.tile(for: carried.id) == nil)
            let between = NSPoint(x: (center(first).x + center(second).x) / 2, y: center(first).y)
            finger.move(to: between)
            #expect(grid.isDropTarget && grid.dropIndex == 1, "\(grid.dropIndex ?? -1)")
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            finger.release(at: between)
            undo.endUndoGrouping()
            #expect(!grid.isDropTarget)
            #expect(library.bookmarks(in: other).map(\.id) == [there[0], carried.id, there[1]])
            #expect(!library.bookmarks(in: space).contains { $0.id == carried.id })
            #expect(library.pinnedTiles(in: other).map(\.0.id) == [there[0], carried.id, there[1]], "a tile there too")
            undo.undo()
            #expect(library.bookmarks(in: space).contains { $0.id == carried.id } && library.bookmarks(in: other).map(\.id) == there)
        }
    }

    /// A favorite group grown to four by drops is written and read back, travels by sync and comes back from a backup
    /// with every page and line, in the records there already were.
    @Test func aFavoriteGroupGrownToFourIsKeptSyncedAndBackedUp() throws {
        // The file goes back to what the library holds once this is over.
        defer { Library.shared.flush() }
        try inWindow { controller, space in
            let split = try make(2, at: .favorites, named: "g", in: controller, space)
            for name in ["x", "y"] {
                let page = try make(1, at: .pinned, named: name, in: controller, space)[0]
                controller.dropOnMiddle(page, onto: split[0], onRight: true)
            }
            guard case .pinned(let lead) = split[0] else { return }
            let group = try #require(Library.shared.pinnedSplit(containing: lead))
            #expect(group.ids.count == 4)
            let contents = Library.shared.contents
            let pages = contents.favorites.filter { group.contains($0.id) }

            // Written to Library.json and read from it as a relaunch does.
            let read = try relaunched()
            let kept = try #require(read.favoriteSplits.first { $0.contains(lead) })
            #expect(kept.ids == group.ids && kept.shape == group.shape)
            #expect(read.favorites.filter { group.contains($0.id) }.map(\.id) == group.ids)

            // Sent and applied on a Mac with nothing.
            let library = SyncLibrary(contents: contents, searchEngine: .google, settings: [:])
            let export = SyncMapping.export(library, previous: [:], aliases: SyncAliases())
            let applied = SyncMapping.apply(export.items, onto: Sample.library([Sample.space("Home")]), aliases: SyncAliases()).library
            let synced = try #require(applied.contents.favoriteSplits.first { $0.ids.count == 4 })
            #expect(Set(synced.ids) == Set(group.ids) && synced.shape.regions == group.shape.regions)

            // Backed up and restored into an empty library.
            var backup = ZigzagBackup()
            backup.profiles = [ProfileInfo(id: Profile.defaultID)]
            backup.favorites = pages
            backup.favoriteSplits = [group]
            let restored = try ZigzagBackup.decode(try backup.encoded()).get()
            let empty = Library.Contents(spaces: [], favorites: [], favoriteSplits: [], siteRoutes: [], directory: ProfileDirectory())
            let merged = restored.merged(into: empty).contents
            let back = try #require(merged.favoriteSplits.first)
            #expect(back.ids.count == 4 && back.shape.regions == group.shape.regions)
            #expect(Set(merged.favorites.map(\.url)) == Set(pages.map(\.url)))
        }
    }

    // MARK: Menus

    private func titles(_ menu: NSMenu) -> [String] { menu.items.map { $0.isSeparatorItem ? "-" : $0.title } }

    private func run(_ title: String, in menu: NSMenu) throws {
        let item = try #require(menu.items.first { $0.title == title }, "\(title)")
        NSApp.sendAction(try #require(item.action), to: item.target, from: item)
    }

    /// A menu's items with the words that only name the place made one, and what only Pinned has (folders, spaces,
    /// tiles, a tab beside it) left out: what's left is the same list in the same order wherever the page is kept.
    private func shape(_ menu: NSMenu) -> [String] {
        let pinnedOnly: Set<String> = ["Add to New Folder", "Add to Folder", "Remove from Folder", "Move to Space", "Open in Split View",
                                       "Show as Tile", "Show as Row"]
        var list: [String] = []
        for title in titles(menu) where !pinnedOnly.contains(title) {
            let word: String
            switch title {
            case "Unpin Tab", "Unpin Split View", "Move to Tabs": word = "to tabs"
            case "Add to Favorites", "Move to Pinned": word = "to the other place"
            case "Remove from Favorites": word = "remove"
            case _ where title.hasPrefix("Remove") && title.contains("Pinned"): word = "remove"
            case "Delete Favorite", "Delete Pinned Page": word = "delete"
            default: word = title
            }
            if word == "-", list.last == "-" { continue }
            list.append(word)
        }
        return list
    }

    /// A pinned page's menu and a favorite's are one list in one order, for a page alone and for a page of a split or
    /// group: only the place's nouns differ.
    @Test(arguments: [1, 2, 3, 4]) func aKeptPagesMenuIsTheSameInPinnedAndFavorites(count: Int) throws {
        try inWindow { controller, space in
            let pinned = try make(count, at: .pinned, named: "p", in: controller, space)
            let favorites = try make(count, at: .favorites, named: "f", in: controller, space)
            for part in 0..<count {
                guard case .pinned(let a) = pinned[part], case .pinned(let b) = favorites[part] else { return }
                let one = SidebarMenus.itemMenu(for: .pinned((try #require(Library.shared.bookmark(a))).id), controller: controller)
                let other = SidebarMenus.itemMenu(for: .pinned((try #require(Library.shared.bookmark(b))).id), controller: controller)
                #expect(shape(one) == shape(other), "page \(part + 1) of \(count)")
                for menu in [one, other] {
                    #expect(titles(menu).contains("Rename") && titles(menu).contains(SidebarMenus.changeIconTitle) && titles(menu).contains("Copy Link"))
                    #expect(!titles(menu).contains("Rename…"))
                    #expect(titles(menu).contains("Separate Tabs") == (count > 1))
                    #expect(titles(menu).contains("Remove from Split View") == (count > 2))
                }
            }
        }
    }

    /// Rename in the menu of any page of a pinned split's row, the first or a later one, is typed in that page's own
    /// part of the row, never in the panel a favorite has; the name goes to that page alone.
    @Test(arguments: [Place.pinned, .folder], [0, 1, 2]) func renameIsTypedInThePagesOwnPartOfTheRow(place: Place, part: Int) throws {
        try inWindow { controller, space in
            let window = try #require(controller.window)
            let pages = try make(3, at: place, named: "n", in: controller, space)
            Library.shared.showAsTile(false, pages.map(\.id))
            window.orderFront(nil)
            controller.sidebar.reloadSpaces(current: space)
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.sidebar.list.layoutSubtreeIfNeeded()
            try run("Rename", in: SidebarMenus.itemMenu(for: pages[part], controller: controller))
            let row = try #require(controller.sidebar.list.bookmarkRow(pages[0].id) as? TabRowView)
            #expect(row.isRenaming && row.renamingPart == part, "typed in part \(part) of the row")
            #expect(!controller.root.overlay.subviews.contains { $0 is RenamePanel })
            let field = try #require(row.subviews.compactMap { $0 as? PlainTextField }.first)
            #expect(field.stringValue == "n\(part)")
            field.stringValue = "Renamed"
            row.controlTextDidEndEditing(Notification(name: NSControl.textDidEndEditingNotification, object: field))
            #expect(!row.isRenaming)
            #expect(pages.map { Library.shared.bookmark($0.id)?.title } == (0..<3).map { $0 == part ? "Renamed" : "n\($0)" })
        }
    }

    /// The window's list with every row laid out, to type names in.
    private func laidOutList(_ controller: BrowserWindowController, _ space: UUID) -> SidebarListView {
        controller.window?.orderFront(nil)
        controller.sidebar.reloadSpaces(current: space)
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.layoutSubtreeIfNeeded()
        controller.sidebar.list.layoutSubtreeIfNeeded()
        return controller.sidebar.list
    }

    private func descendants<T: NSView>(of view: NSView, _ kind: T.Type) -> [T] {
        view.subviews.flatMap { ($0 as? T).map { [$0] } ?? descendants(of: $0, kind) }
    }

    /// The field a row's name is being typed in, and its editor.
    private func typing(in row: NSView?) throws -> (field: PlainTextField, editor: NSTextView) {
        let field = try #require(row?.subviews.compactMap { $0 as? PlainTextField }.first)
        return (field, try #require(field.currentEditor() as? NSTextView))
    }

    /// Types `name` over the one there, or leaves it, and ends with `key`; nil: the keyboard goes elsewhere.
    private func finish(_ row: NSView?, typing name: String? = nil, key: Selector? = #selector(NSResponder.insertNewline(_:))) throws {
        let (field, editor) = try typing(in: row)
        if let name { editor.insertText(name, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length)) }
        if let key { editor.doCommand(by: key) } else { field.window?.makeFirstResponder(nil) }
        #expect(field.superview == nil)
    }

    /// A rename left as it was, with Return or for another view, renames nothing and gives ⌘Z nothing to do: a tab
    /// goes on following its page's title. Emptied, a renamed tab has its page's title again.
    @Test(arguments: [true, false]) func aNameLeftAsItWasRenamesNothing(byReturn: Bool) throws {
        try inWindow { controller, space in
            let undo = controller.sidebarUndo
            let tab = Tab(url: address("tab", 0), title: "Inbox (3)", spaceID: space)
            controller.tabManager.adopt([tab], in: space)
            let pin = try make(1, at: .pinned, named: "pin", in: controller, space)[0].id
            Library.shared.showAsTile(false, [pin])
            let folder = try #require(Library.shared.addFolder(named: "Folder", with: [], in: space)).id
            let favorite = try make(1, at: .favorites, named: "favorite", in: controller, space)[0].id
            let list = laidOutList(controller, space)
            undo.removeAllActions()
            let key: Selector? = byReturn ? #selector(NSResponder.insertNewline(_:)) : nil
            list.beginRenaming(tab: tab.id)
            try finish(list.row(for: tab), key: key)
            #expect(tab.customTitle == nil)
            #expect(list.beginRenaming(bookmark: pin))
            try finish(list.row(forBookmark: pin), key: key)
            list.renameFolder(folder)
            try finish(list.row(forFolder: folder), key: key)
            BookmarkEditor.edit(favorite, in: controller)
            let panel = try #require(controller.root.overlay.subviews.lazy.compactMap { $0 as? RenamePanel }.first)
            #expect(try #require(descendants(of: panel, PillButton.self).first).accessibilityPerformPress())
            #expect(!undo.canUndo)

            tab.customTitle = "Mine"
            list.beginRenaming(tab: tab.id)
            try finish(list.row(for: tab), typing: "", key: key)
            #expect(tab.customTitle == nil && tab.displayTitle == "Inbox (3)")
        }
    }

    /// Change Icon… on any page of a pinned split's row opens the grid; the command bar opening puts it, or a name being
    /// typed, away, so Return and Esc are the bar's.
    @Test func theCommandBarPutsTheIconGridAndRenameAway() throws {
        try inWindow { controller, space in
            let window = try #require(controller.window)
            let pages = try make(2, at: .pinned, named: "i", in: controller, space)
            let favorite = try #require(make(1, at: .favorites, named: "f", in: controller, space).first)
            Library.shared.showAsTile(false, pages.map(\.id))
            window.orderBack(nil)
            controller.sidebar.reloadSpaces(current: space)
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.sidebar.list.layoutSubtreeIfNeeded()
            for page in pages {
                controller.chooseIcon(for: page)
                #expect(IconPickerPanel.current?.window === window)
                controller.commandBar.show(mode: .newTab)
                #expect(IconPickerPanel.current == nil && controller.commandBar.isVisible)
                controller.commandBar.dismiss()
            }
            let mark = try #require(Library.shared.bookmark(favorite.id))
            BookmarkEditor.edit(mark.id, in: controller)
            let panel = try #require(RenamePanel.current)
            try #require(descendants(of: panel, NSTextField.self).first).stringValue = "Not yet"
            controller.commandBar.show(mode: .newTab)
            #expect(RenamePanel.current == nil && controller.commandBar.isVisible)
            #expect(Library.shared.bookmark(favorite.id)?.title == mark.title)
            controller.commandBar.dismiss()
        }
    }

    /// Rename on a pinned page that went elsewhere edits the pin's name, in its place in the row, never the title of the
    /// page it's on.
    @Test func renameOnAPinThatWentElsewhereEditsThePinsName() throws {
        try inWindow { controller, space in
            let manager = controller.tabManager
            let pin = try make(1, at: .pinned, named: "away", in: controller, space)[0].id
            Library.shared.showAsTile(false, [pin])
            manager.adoptBookmarkTab(Tab(url: address("elsewhere", 0), title: "Elsewhere", spaceID: space), bookmarkID: pin)
            #expect(manager.isAway(pin))
            let list = laidOutList(controller, space)
            let row = try #require(list.row(forBookmark: pin) as? TabRowView)
            @MainActor func shownNames() -> Set<String> {
                row.layoutSubtreeIfNeeded()
                return Set(row.subviews.compactMap { $0 as? Label }.filter { !$0.isHidden && $0.frame.width > 0 }.map(\.stringValue))
            }
            #expect(shownNames() == ["Elsewhere", "away0"])
            #expect(list.beginRenaming(bookmark: pin))
            let field = try typing(in: row).field
            #expect(field.stringValue == "away0")
            #expect(shownNames().isEmpty)
            #expect(field.frame.minX < row.title.frame.minX && field.frame.minX >= row.icon.frame.maxX)
            try finish(row)
            #expect(Library.shared.bookmark(pin)?.title == "away0")
            #expect(shownNames() == ["Elsewhere", "away0"])
            #expect(list.beginRenaming(bookmark: pin))
            try finish(row, typing: "Mine")
            #expect(Library.shared.bookmark(pin)?.title == "Mine")
        }
    }

    /// A name being typed for one page of a pinned split goes to that page even when the split ends or closes up meanwhile,
    /// and to none if the page is gone.
    @Test(arguments: [0, 1, 2]) func aNameGoesToThePageItWasBegunOnWhateverBecomesOfTheSplit(change: Int) throws {
        try inWindow { controller, space in
            let pages = try make(3, at: .pinned, named: "s", in: controller, space).map(\.id)
            Library.shared.showAsTile(false, pages)
            let list = laidOutList(controller, space)
            #expect(list.beginRenaming(bookmark: pages[1]))
            let row = try #require(list.row(forBookmark: pages[0]) as? TabRowView)
            #expect(row.renamingPart == 1)
            switch change {
            case 0: Library.shared.removePinnedSplit(containing: pages[1])
            case 1: Library.shared.removeFromPinnedSplit(pages[1])
            default: Library.shared.removeBookmark(pages[1])
            }
            list.reload(animated: false)
            controller.sidebarUndo.removeAllActions()
            try finish(row, typing: "Mine")
            #expect(pages.map { Library.shared.bookmark($0)?.title } == ["s0", change == 2 ? nil : "Mine", "s2"])
            #expect(controller.sidebarUndo.canUndo == (change != 2))
        }
    }

    /// A double-click on a live folder's page starts no rename, its feed names it; on any other pinned page it does.
    @Test func aDoubleClickNeverRenamesALiveFoldersPage() throws {
        try inWindow { controller, space in
            let window = try #require(controller.window)
            let folder = try #require(Library.shared.addLiveFolder(named: "News", source: .feed(URL(string: "https://example.com/item/feed")!), limit: 25,
                                                                   namedByFeed: false, in: space))
            LiveFolders.shared.apply(.entries([LiveFeed.Entry(key: "n1", url: address("feed", 0), title: "N1")], title: nil, feed: nil,
                                              validators: .init()), to: folder.id)
            Library.shared.setFolderOpen(folder.id, true)
            let live = try #require(Library.shared.folder(folder.id)?.bookmarkIDs.first)
            let pin = try make(1, at: .pinned, named: "p", in: controller, space)[0].id
            Library.shared.showAsTile(false, [pin])
            let list = laidOutList(controller, space)
            for (id, renames) in [(live, false), (pin, true)] {
                let row = try #require(list.row(forBookmark: id) as? TabRowView)
                let middle = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
                row.mouseDown(with: try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: middle, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 2, pressure: 1)))
                #expect(row.isRenaming == renames)
            }
        }
    }

    /// ⌘Z takes back a tab's new name and ⇧⌘Z gives it again, in its own row and beside a pinned page, also once the tab
    /// was closed and brought back.
    @Test(arguments: [false, true]) func renamingATabUndoes(besideAPin: Bool) throws {
        try inWindow { controller, space in
            let manager = controller.tabManager, undo = controller.sidebarUndo
            undo.groupsByEvent = false
            @MainActor func step(_ body: () throws -> Void) rethrows {
                undo.beginUndoGrouping()
                defer { undo.endUndoGrouping() }
                try body()
            }
            let tab = Tab(url: URL(string: "about:blank#tab")!, title: "Page", spaceID: space)
            manager.adopt([tab], in: space)
            if besideAPin {
                let pin = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/rename/pin")!, title: "Pin", to: space))
                Library.shared.showAsTile(false, [pin.id])
                manager.openBookmark(pin)
                manager.makeSplit(try #require(manager.bookmarkTab(for: pin.id)), with: tab)
            }
            let list = laidOutList(controller, space)
            try step {
                list.beginRenaming(tab: tab.id)
                try finish(list.row(for: tab), typing: "Mine")
            }
            #expect(tab.customTitle == "Mine")
            #expect(undo.undoActionName == "Rename Tab")
            undo.undo()
            #expect(tab.customTitle == nil)
            undo.redo()
            #expect(tab.customTitle == "Mine")
            guard !besideAPin else { return }

            step { controller.closeWithUndo(tab) }
            undo.undo()
            let back = try #require(manager.tabNow(tab.id))
            #expect(back !== tab && back.customTitle == "Mine")
            undo.undo()
            #expect(back.customTitle == nil && back.displayTitle == "Page")
        }
    }

    /// A tab closed while its name is typed: the name ends as its row goes, and the first ⌘Z still brings the tab back.
    @Test func aTabClosedWhileItsNameIsTypedIsBackWithOneUndo() throws {
        try inWindow { controller, space in
            let manager = controller.tabManager, undo = controller.sidebarUndo
            let tab = Tab(url: URL(string: "about:blank#closed")!, title: "Page", spaceID: space)
            manager.adopt([tab], in: space)
            let list = laidOutList(controller, space)
            list.beginRenaming(tab: tab.id)
            let row = try #require(list.row(for: tab) as? TabRowView)
            let editor = try typing(in: row).editor
            editor.insertText("Mine", replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
            undo.removeAllActions()
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            controller.closeWithUndo(tab)
            undo.endUndoGrouping()
            // A step made as the name ends opens a group of its own.
            undo.groupsByEvent = true
            #expect(tab.isClosed && row.isRenaming)
            controller.window?.makeFirstResponder(nil)
            #expect(!row.isRenaming)
            #expect(undo.undoActionName == "Close Tab")
            undo.undo()
            #expect(manager.tabNow(tab.id) != nil)
        }
    }

    /// The page has the keyboard again once a tab's or folder's name is typed, by Return, Esc or a click elsewhere, a
    /// favorite's is saved, or the icon choices close after typing in them; what takes the keyboard from a name being typed
    /// keeps it.
    @Test func thePageHasTheKeyboardAgainAfterARename() throws {
        try inWindow { controller, space in
            let window = try #require(controller.window)
            let tab = Tab(url: URL(string: "about:blank#page")!, title: "Page", spaceID: space)
            controller.tabManager.adopt([tab], in: space)
            controller.tabManager.select(tab)
            let folder = try #require(Library.shared.addFolder(named: "Folder", with: [], in: space)).id
            let favorite = try make(1, at: .favorites, named: "f", in: controller, space)[0].id
            let list = laidOutList(controller, space)
            let page = tab.ensureWebView()
            if page.window !== window { window.contentView?.addSubview(page) }
            #expect(controller.selectedWebView === page)
            for key in [#selector(NSResponder.insertNewline(_:)), #selector(NSResponder.cancelOperation(_:))] {
                list.beginRenaming(tab: tab.id)
                try finish(list.row(for: tab), typing: "Mine", key: key)
                #expect(window.firstResponder === page, "a tab, \(key)")
                list.renameFolder(folder)
                try finish(list.row(forFolder: folder), typing: "Mine", key: key)
                #expect(window.firstResponder === page, "a folder, \(key)")
            }
            // On the row of the tab you're on, beside the name: what the window does before the row gets the click.
            let row = try #require(list.row(for: tab) as? TabRowView), pressed = try #require((window as? BrowserWindow)?.eventInterceptor)
            list.beginRenaming(tab: tab.id)
            let beside = row.convert(NSPoint(x: 1, y: row.bounds.midY), to: nil)
            #expect(!pressed(try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: beside, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))))
            #expect(!row.isRenaming && window.firstResponder === page)
            BookmarkEditor.edit(favorite, in: controller)
            #expect(window.firstResponder !== page)
            let panel = try #require(controller.root.overlay.subviews.lazy.compactMap { $0 as? RenamePanel }.first)
            #expect(try #require(descendants(of: panel, PillButton.self).first).accessibilityPerformPress())
            #expect(window.firstResponder === page)

            controller.chooseIcon(for: tab)
            let picker = try #require(IconPickerPanel.current)
            let search = try #require(descendants(of: picker, FilledField.self).first?.field)
            #expect(window.makeFirstResponder(search) && search.currentEditor() != nil)
            picker.close()
            #expect(window.firstResponder === page)

            let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 100, height: 22))
            window.contentView?.addSubview(field)
            defer { field.removeFromSuperview() }
            list.beginRenaming(tab: tab.id)
            window.makeFirstResponder(field)
            #expect((list.row(for: tab) as? TabRowView)?.isRenaming == false && field.currentEditor() != nil)
        }
    }

    /// Remove from Split View takes out the page whose menu it is, in Pinned and in Favorites, and ⌘Z puts it back.
    @Test(arguments: [Place.pinned, .folder, .favorites], [0, 1, 2]) func removeFromSplitViewTakesOutThePageClicked(place: Place, part: Int) throws {
        try inWindow { controller, space in
            let pages = try make(3, at: place, named: "r", in: controller, space)
            let ids = pages.compactMap { page -> UUID? in if case .pinned(let id) = page { id } else { nil } }
            let before = Library.shared.snapshot
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            try run("Remove from Split View", in: SidebarMenus.itemMenu(for: .pinned((try #require(Library.shared.bookmark(ids[part]))).id), controller: controller))
            undo.endUndoGrouping()
            let rest = ids.filter { $0 != ids[part] }
            #expect(Library.shared.pinnedSplit(containing: ids[part]) == nil)
            #expect(Library.shared.pinnedSplit(containing: rest[0])?.ids == rest)
            // It stays where it was kept.
            #expect(item(of: .pinned(ids[part]), in: controller, space)?.place == place)
            undo.undo()
            #expect(Library.shared.snapshot == before)
        }
    }

    /// Add to Favorites in a pinned page's menu and Move to Pinned in a favorite's are each other's way back, a split whole,
    /// each one ⌘Z; Move to Tabs and Unpin Tab bring either down among the tabs.
    @Test(arguments: [1, 3]) func aKeptPageGoesBetweenPinnedAndFavoritesAndBackFromItsMenu(count: Int) throws {
        try inWindow { controller, space in
            let pages = try make(count, at: .pinned, named: "m", in: controller, space)
            guard case .pinned(let id) = pages[count - 1] else { return }
            let addresses = (0..<count).map { address("m", $0) }
            @MainActor func menu() throws -> NSMenu { SidebarMenus.itemMenu(for: .pinned((try #require(Library.shared.bookmark(id))).id), controller: controller) }
            // Each menu action is its own ⌘Z.
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            @MainActor func run(_ title: String, in menu: NSMenu) throws {
                undo.beginUndoGrouping()
                defer { undo.endUndoGrouping() }
                try self.run(title, in: menu)
            }
            try run("Add to Favorites", in: try menu())
            #expect(item(of: .pinned(id), in: controller, space)?.place == .favorites)
            #expect(item(of: .pinned(id), in: controller, space)?.pages == addresses)
            try run("Move to Pinned", in: try menu())
            #expect(item(of: .pinned(id), in: controller, space)?.place == .pinned)
            #expect(item(of: .pinned(id), in: controller, space)?.pages == addresses)
            try run("Add to Favorites", in: try menu())
            try run("Move to Tabs", in: try menu())
            let tab = try #require(find(addresses[0], in: controller, space))
            #expect(item(of: tab, in: controller, space)?.place == .tabs)
            #expect(item(of: tab, in: controller, space)?.pages == addresses)
            undo.undo()
            #expect(item(of: .pinned(id), in: controller, space)?.place == .favorites)
            undo.undo()
            #expect(item(of: .pinned(id), in: controller, space)?.place == .pinned)
        }
    }

    /// A tab beside a pinned page is only shown with it: Add to Favorites on either takes that page alone, and one ⌘Z
    /// puts both back side by side.
    @Test(arguments: [true, false]) func addToFavoritesOnATabBesideAPinnedPageTakesThatPageAlone(onTheTab: Bool) throws {
        try inWindow { controller, space in
            let manager = controller.tabManager
            let pinnedURL = URL(string: "http://127.0.0.1:9/beside/pinned")!, tabURL = URL(string: "http://127.0.0.1:9/beside/tab")!
            let mark = try #require(Library.shared.addBookmark(url: pinnedURL, title: "Pinned", to: space))
            let tab = Tab(url: tabURL, title: "Tab", spaceID: space)
            manager.adopt([tab], in: space)
            manager.openBookmark(mark)
            let pinned = try #require(manager.bookmarkTab(for: mark.id))
            manager.makeSplit(pinned, with: tab)
            #expect(manager.panes(of: tab).count == 2)
            let before = Library.shared.snapshot
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            undo.beginUndoGrouping()
            controller.move(onTheTab ? .tab(tab.id) : .pinned(mark.id), to: .favorites)
            undo.endUndoGrouping()
            let favorites = Library.shared.favorites(in: Library.shared.profileID(ofSpace: space)).map(\.url)
            #expect(favorites.contains(onTheTab ? tabURL : pinnedURL) && !favorites.contains(onTheTab ? pinnedURL : tabURL))
            if onTheTab {
                #expect(Library.shared.spaceID(ofBookmark: mark.id) == space, "still pinned")
                #expect(manager.panes(of: tab).count == 1 && manager.panes(of: pinned).count == 1)
            } else {
                #expect(tab.bookmarkID == nil && manager.tabs(in: space).contains { $0 === tab }, "still a tab")
                #expect(manager.panes(of: tab).count == 2, "and still beside it")
            }
            undo.undo()
            #expect(Library.shared.snapshot == before)
            #expect(tab.bookmarkID == nil && manager.panes(of: tab).map(\.id) == [pinned.id, tab.id])
        }
    }

    /// A right-click on a part of a favorite's tile, and on a part of a pinned split's row, opens that page's menu:
    /// the page its Remove from Split View takes out is the one under the pointer.
    @Test func aPartsMenuIsItsOwnOnATileAndOnARow() throws {
        try inWindow { controller, space in
            let window = try #require(controller.window)
            let favorites = try make(4, at: .favorites, named: "t", in: controller, space)
            let pinned = try make(3, at: .pinned, named: "w", in: controller, space)
            window.orderFront(nil)
            controller.sidebar.reloadSpaces(current: space)
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.layoutSubtreeIfNeeded()
            @MainActor func rightClick(at point: NSPoint) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            }
            // The tile's bottom right quarter.
            guard case .pinned(let lead) = favorites[0] else { return }
            let grid = controller.sidebar.favorites
            grid.layoutSubtreeIfNeeded()
            let tile = try #require(grid.tile(for: lead) as? FavoriteTile)
            let corner = NSPoint(x: tile.bounds.maxX - 4, y: tile.isFlipped ? tile.bounds.maxY - 4 : 4)
            let under = try #require(tile.page(at: corner))
            #expect(under.id != lead)
            let tileMenu = try #require(tile.onRightClick?(try rightClick(at: tile.convert(corner, to: nil))))
            try run("Remove from Split View", in: tileMenu)
            #expect(Library.shared.pinnedSplit(containing: under.id) == nil)
            #expect(Library.shared.pinnedSplit(containing: lead)?.ids.count == 3)
            // The row's last part, not open.
            guard !SidebarView.pinnedTabsAsTiles else { return }
            let ids = pinned.compactMap { page -> UUID? in if case .pinned(let id) = page { id } else { nil } }
            let row = try #require(controller.sidebar.list.bookmarkRow(ids[0]) as? TabRowView)
            row.layoutSubtreeIfNeeded()
            let last = NSPoint(x: row.bounds.maxX - 30, y: row.bounds.midY)
            #expect(row.half(at: last) == 2)
            let rowMenu = try #require(row.onRightClick?(try rightClick(at: row.convert(last, to: nil))))
            try run("Remove from Split View", in: rowMenu)
            #expect(Library.shared.pinnedSplit(containing: ids[2]) == nil)
            #expect(Library.shared.pinnedSplit(containing: ids[0])?.ids == [ids[0], ids[1]])
        }
    }
}
