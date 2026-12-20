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

    private func inWindow(_ body: (BrowserWindowController, UUID) throws -> Void) rethrows {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        try body(controller, space)
    }

    private func address(_ name: String, _ i: Int) -> URL { URL(string: "https://example.com/item/\(name)/\(i)")! }

    /// An item of `count` pages kept at `place`, not open unless it's tabs; its pages in order.
    private func make(_ count: Int, at place: Place, named name: String, in controller: BrowserWindowController, _ space: UUID) throws -> [TabManager.RowPage] {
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
    private func item(of page: TabManager.RowPage, in controller: BrowserWindowController, _ space: UUID) -> (pages: [URL], place: Place)? {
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
    private func find(_ url: URL, in controller: BrowserWindowController, _ space: UUID) -> TabManager.RowPage? {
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

    /// A favorite group grown to four by drops is written and read back, travels by sync and comes back from a backup
    /// with every page and line, in the records there already were.
    @Test func aFavoriteGroupGrownToFourIsKeptSyncedAndBackedUp() throws {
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

            // Written and read as a relaunch does.
            let stored = Library.Stored(spaces: contents.spaces, favorites: contents.favorites, siteRoutes: nil, favoriteSplits: contents.favoriteSplits,
                                        searchEngine: .google, importedFromArc: nil)
            let bytes = try #require(JSONStore.encode(stored))
            let read = try #require(JSONStore.decode(Library.Stored.self, from: bytes))
            let (favorites, splits) = Library.tidied(read.favorites ?? [], splits: read.favoriteSplits ?? [], directory: contents.directory)
            let kept = try #require(splits.first { $0.contains(lead) })
            #expect(kept.ids == group.ids && kept.shape == group.shape)
            #expect(favorites.filter { group.contains($0.id) }.map(\.id) == group.ids)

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
}
