import AppKit
import Testing
import WebKit
@testable import Zigzag

/// ⌘⌫ deletes the picked cards, rows, folders and live folders, only while they hold the keys; plain ⌫ changes
/// nothing for a pick, and a plain click never gives the list the keys, so Delete in the page stays the page's (#375).
@MainActor
struct SidebarDeleteKeyTests {
    private final class Host: SidebarListDelegate {
        let tabManager: TabManager
        init(_ manager: TabManager) { tabManager = manager }
        func listSelect(_ tab: Tab) {}
        func listOpenBookmark(_ bookmark: Bookmark) {}
        func listRenameBookmark(_ id: UUID, to name: String) {}
        func listClose(_ tab: Tab) {}
        func listClose(_ tabs: [Tab]) {}
        var deleted: [[SidebarItem]] = []
        func listDelete(_ items: [SidebarItem]) { deleted.append(items) }
        func listNewTab() {}
        func listClearTabs() {}
        func listSetFolderOpen(_ id: UUID, _ open: Bool) {}
        func listSetGroupOpen(_ id: UUID, _ open: Bool) {}
        func listRenameGroup(_ id: UUID, to name: String) {}
        func listMoveGroup(_ id: UUID, to index: Int, in spaceID: UUID) {}
        func listPinGroup(_ id: UUID, at index: Int, in spaceID: UUID, folder: UUID?) {}
        func listAddToGroup(_ tabs: [Tab], group: UUID) {}
        func listRenameFolder(_ id: UUID, to name: String) {}
        func listAsOne(_ name: String, _ body: @escaping () -> Void) { body() }
        func listMovePinned(_ item: SidebarItem, to drop: SidebarDrop, in spaceID: UUID) {}
        func listMoveFolder(_ id: UUID, to index: Int, in spaceID: UUID, parent: UUID?) {}
        func listHover(_ tab: Tab?, row: NSView?, bookmark: Bookmark?) {}
        func listMenu(for item: SidebarItem) -> NSMenu? { nil }
        func listMenu(forMarked items: [SidebarItem]) -> NSMenu? { nil }
        func listDragHoverSpace(at windowPoint: NSPoint) -> UUID? { nil }
        func listDragEnded() {}
        func listDropFinished() {}
        func listSetNestedTabsCollapsed(_ tab: Tab, _ collapsed: Bool) {}
        func listSwitchSpaceDuringDrag(_ spaceID: UUID) {}
        func listDropOutside(_ page: TabManager.RowPage, tabs: [Tab], group: UUID?, at screenPoint: NSPoint) -> Bool { false }
        func listMoveToWindow(_ tabs: [Tab], controller: BrowserWindowController, index: Int, joining group: UUID?) -> Bool { false }
        func listMovePinnedToWindow(_ bookmarkID: UUID, controller: BrowserWindowController, to drop: SidebarDrop?, at screenPoint: NSPoint) -> NSView? { nil }
        func listDragOverFavorites(at windowPoint: NSPoint?, carrying: TabManager.RowPage?) -> Bool { false }
        func listDropOnMiddle(_ page: TabManager.RowPage, onto target: TabManager.RowPage, onRight: Bool) {}
        func listZoomPane(_ tab: Tab) {}
        func listDropOnFavorites(_ items: [SidebarItem], dragged: SidebarItem) -> Bool { false }
        func listFavoriteTile(for bookmarkID: UUID) -> NSView? { nil }
        func listDragOverPage(at windowPoint: NSPoint?, item: SidebarItem) {}
        func listDropOnPage(_ item: SidebarItem) -> Bool { false }
    }

    private func key(_ code: UInt16, _ flags: NSEvent.ModifierFlags = [], repeat isRepeat: Bool = false) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                         characters: "\u{7F}", charactersIgnoringModifiers: "\u{7F}", isARepeat: isRepeat, keyCode: code)!
    }

    private func mouse(_ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: flags, timestamp: 0,
                           windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func window(in space: UUID, isPrivate: Bool = false) -> (BrowserWindowController, TabManager) {
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        controller.window?.orderFront(nil)
        return (controller, manager)
    }

    /// A window over its own manager with these tabs, the first one selected and the list ready to pick.
    private func tabWindow(_ titles: [String], in space: UUID,
                           isPrivate: Bool = false) -> (BrowserWindowController, TabManager, [Tab]) {
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
        let tabs = titles.enumerated().map { i, title in
            Tab(url: URL(string: "https://example.com/delete/tab/\(i)/\(UUID().uuidString)")!, title: title, spaceID: space)
        }
        manager.adopt(tabs, in: space)
        if let first = tabs.first { manager.select(first) }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        controller.window?.orderFront(nil)
        controller.sidebar.list.reload(animated: false)
        return (controller, manager, tabs)
    }

    /// ⌘⌫ on one picked pinned row deletes it, with no tab left behind.
    @Test func commandDeleteDeletesASinglePickedCard() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/single")!, title: "Single", to: space))
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.list.mark(pins: [pin.id])

        controller.sidebar.list.keyDown(with: key(51, .command))
        #expect(Library.shared.bookmark(pin.id) == nil)
        #expect(manager.tabs(in: space).isEmpty)
    }

    /// ⌘⌫ deletes a picked favorite card and a picked pinned row together, in one undo.
    @Test func commandDeleteDeletesEveryPickedCard() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let profile = Library.shared.profileID(ofSpace: space)
        let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/delete/every-fav")!, title: "Every Fav", in: profile)
        let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/every-pin")!, title: "Every Pin", to: space))
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.sidebar.favorites.reload(favorites: Library.shared.favoriteTiles(in: profile), selectedID: nil)
        controller.reloadPinnedTiles()
        controller.sidebar.layoutSubtreeIfNeeded()
        controller.sidebar.list.reload(animated: false)
        _ = controller.cardClicked(isFavorite: true, id: favorite.id, event: mouse(.command))
        controller.sidebar.list.mark(pins: [pin.id])

        controller.sidebar.list.keyDown(with: key(51, .command))
        #expect(!Library.shared.isFavorite(favorite.id))
        #expect(Library.shared.bookmark(pin.id) == nil)
        #expect(manager.tabs(in: space).isEmpty)
        #expect(controller.sidebarUndo.undoActionName == "Delete 2 Cards")
    }

    /// ⌘⌫ deletes a picked folder with its pages and every folder inside it.
    @Test func commandDeleteDeletesAPickedFolder() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let space = Library.shared.spaces[0].id
        let page = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/folder-page")!, title: "Folder Page", to: space))
        let deeper = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/folder-deeper")!, title: "Deeper", to: space))
        let outer = try #require(Library.shared.addFolder(named: "Outer", with: [page.id], in: space))
        let inner = try #require(Library.shared.addFolder(named: "Inner", with: [deeper.id], in: space, parent: .some(outer.id)))
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.list.mark(folders: [outer.id])

        controller.sidebar.list.keyDown(with: key(51, .command))
        #expect(Library.shared.folder(outer.id) == nil)
        #expect(Library.shared.folder(inner.id) == nil)
        #expect(Library.shared.bookmark(page.id) == nil)
        #expect(Library.shared.bookmark(deeper.id) == nil)
        #expect(manager.tabs(in: space).isEmpty)
        #expect(controller.sidebarUndo.undoActionName == "Delete Folder")
    }

    @Test func undoRestoresMoreOpenPinsThanTheDefaultClosedTabLimit() throws {
        let library = Library.shared
        let original = library.snapshot
        defer { library.restore(original) }
        let space = library.spaces[0].id
        let pins = try (0..<51).map { i in
            try #require(library.addBookmark(url: URL(string: "https://example.com/delete/large/\(i)")!, title: "Pin \(i)", to: space))
        }
        let folder = try #require(library.addFolder(named: "Large", with: pins.map(\.id), in: space))
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        manager.together { for pin in pins { _ = manager.pageTab(for: pin) } }
        #expect(pins.allSatisfy { manager.bookmarkTab(for: $0.id) != nil })

        controller.listDelete([.folder(folder.id)])
        #expect(library.folder(folder.id) == nil)
        #expect(pins.allSatisfy { manager.bookmarkTab(for: $0.id) == nil })

        controller.sidebarUndo.undo()
        #expect(library.folder(folder.id)?.bookmarkIDs == folder.bookmarkIDs)
        #expect(pins.allSatisfy { manager.bookmarkTab(for: $0.id)?.url == $0.url })
    }

    @Test func undoDoesNotPartiallyRestoreADeleteAfterOneTabWasReopened() throws {
        let space = Library.shared.spaces[0].id
        let (controller, manager, tabs) = tabWindow(["A", "B", "C"], in: space)
        defer { controller.window?.close(); manager.invalidate() }

        controller.listDelete([.tab(tabs[1].id), .tab(tabs[2].id)])
        #expect(manager.tabs(in: space).map(\.title) == ["A"])
        _ = try #require(manager.reopenClosedTab(tabs[1].id, select: false))
        controller.sidebarUndo.undo()
        #expect(manager.tabs(in: space).map(\.title) == ["A", "B"])
    }

    @Test func undoKeepsUnrelatedFolderFoldsAndRedoDeletesOnlyTheOriginalPick() throws {
        let library = Library.shared
        let original = library.snapshot
        defer { library.restore(original) }
        let space = library.spaces[0].id
        let folder = try #require(library.addFolder(named: "Other", with: [], in: space))
        library.setFolderOpen(folder.id, true)
        let pin = try #require(library.addBookmark(url: URL(string: "https://example.com/delete/fold")!, title: "Pin", to: space))
        let (controller, manager, tabs) = tabWindow(["A", "B"], in: space)
        defer { controller.window?.close(); manager.invalidate() }

        controller.listDelete([.bookmark(pin.id)])
        #expect(library.bookmark(pin.id) == nil)
        library.setFolderOpen(folder.id, false)
        controller.sidebarUndo.undo()
        #expect(library.bookmark(pin.id) != nil)
        #expect(library.folder(folder.id)?.isOpen == false)

        controller.listDelete([.tab(tabs[1].id)])
        #expect(manager.tabs(in: space).map(\.title) == ["A"])
        library.setFolderOpen(folder.id, true)
        controller.sidebarUndo.undo()
        #expect(manager.tabs(in: space).map(\.title) == ["A", "B"])
        #expect(library.folder(folder.id)?.isOpen == true)
        library.renameFolder(folder.id, to: "Renamed")
        controller.sidebarUndo.redo()
        #expect(manager.tabs(in: space).map(\.title) == ["A"])
        #expect(library.folder(folder.id)?.name == "Renamed")
    }

    /// ⌘⌫ with nothing picked changes nothing.
    @Test func commandDeleteWithNoPickDoesNothing() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let space = Library.shared.spaces[0].id
        let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/no-pick")!, title: "Keep", to: space))
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.sidebar.list.reload(animated: false)
        let before = Library.shared.snapshot
        let tabs = manager.tabs(in: space).map(\.id)

        controller.sidebar.list.keyDown(with: key(51, .command))
        #expect(Library.shared.bookmark(pin.id) != nil)
        #expect(Library.shared.snapshot == before)
        #expect(manager.tabs(in: space).map(\.id) == tabs)
    }

    /// Plain ⌫ changes nothing for picked pinned rows, and leaves no undo step.
    @Test func plainDeleteChangesNothingForPickedRows() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let first = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/plain1")!, title: "Plain 1", to: space))
        let second = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/plain2")!, title: "Plain 2", to: space))
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.list.mark(pins: [first.id, second.id])
        let picked = Library.shared.snapshot
        let tabs = manager.tabs(in: space).map(\.id)

        controller.sidebar.list.keyDown(with: key(51))
        #expect(Library.shared.bookmark(first.id) != nil)
        #expect(Library.shared.bookmark(second.id) != nil)
        #expect(Library.shared.snapshot == picked)
        #expect(manager.tabs(in: space).map(\.id) == tabs)
        #expect((controller.sidebarUndo.undoActionName ?? "").isEmpty)
    }

    /// Plain ⌫ changes nothing for picked pinned tiles either.
    @Test func plainDeleteChangesNothingForPickedTiles() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let space = Library.shared.spaces[0].id
        for id in Library.shared.bookmarks(in: space).map(\.id) { Library.shared.removeBookmark(id) }
        let first = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/plain-tile1")!, title: "Plain Tile 1", to: space))
        let second = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/plain-tile2")!, title: "Plain Tile 2", to: space))
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.reloadPinnedTiles()
        controller.sidebar.layoutSubtreeIfNeeded()
        _ = controller.cardClicked(isFavorite: false, id: first.id, event: mouse(.command))
        _ = controller.cardClicked(isFavorite: false, id: second.id, event: mouse(.command))
        #expect(controller.cardPick.pinned == [first.id, second.id])
        let picked = Library.shared.snapshot
        let tabs = manager.tabs(in: space).map(\.id)

        controller.sidebar.list.keyDown(with: key(51))
        #expect(Library.shared.bookmark(first.id) != nil)
        #expect(Library.shared.bookmark(second.id) != nil)
        #expect(Library.shared.snapshot == picked)
        #expect(manager.tabs(in: space).map(\.id) == tabs)
        #expect((controller.sidebarUndo.undoActionName ?? "").isEmpty)
    }

    /// ⌘⌫ on every pinned tile and one ⌘Z brings every card back, in its place.
    @Test func undoAfterDeletingEveryPinnedTileRestoresEveryCard() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let space = Library.shared.spaces[0].id
        for id in Library.shared.bookmarks(in: space).map(\.id) { Library.shared.removeBookmark(id) }
        let pins = try (0..<4).map { i in
            try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/every-tile/\(i)")!, title: "Tile \(i)", to: space))
        }
        let setup = Library.shared.snapshot
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.reloadPinnedTiles()
        controller.sidebar.layoutSubtreeIfNeeded()
        let tiles = controller.sidebar.pinnedTiles.tileIDs
        #expect(tiles == pins.map(\.id))
        for id in tiles { _ = controller.cardClicked(isFavorite: false, id: id, event: mouse(.command)) }

        controller.sidebar.list.keyDown(with: key(51, .command))
        #expect(Library.shared.bookmarks(in: space).isEmpty)

        controller.sidebarUndo.undo()
        #expect(Library.shared.bookmarks(in: space).map(\.id) == pins.map(\.id))
        #expect(Library.shared.snapshot == setup)
    }

    /// The open pages of every deleted pinned tile come back open after one undo.
    @Test func undoAfterDeletingEveryPinnedTileRestoresItsOpenPages() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let space = Library.shared.spaces[0].id
        for id in Library.shared.bookmarks(in: space).map(\.id) { Library.shared.removeBookmark(id) }
        let pins = try (0..<3).map { i in
            try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/open-tile/\(i)")!, title: "Open \(i)", to: space))
        }
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.reloadPinnedTiles()
        controller.sidebar.layoutSubtreeIfNeeded()
        for pin in pins { manager.openBookmark(pin) }
        let openBefore = pins.compactMap { manager.bookmarkTab(for: $0.id)?.url }
        #expect(openBefore.count == pins.count)
        let regularBefore = manager.tabs(in: space).map(\.url)
        for id in controller.sidebar.pinnedTiles.tileIDs { _ = controller.cardClicked(isFavorite: false, id: id, event: mouse(.command)) }

        controller.sidebar.list.keyDown(with: key(51, .command))
        #expect(pins.allSatisfy { manager.bookmarkTab(for: $0.id) == nil })

        controller.sidebarUndo.undo()
        #expect(pins.compactMap { manager.bookmarkTab(for: $0.id)?.url } == openBefore)
        #expect(manager.tabs(in: space).map(\.url) == regularBefore)
    }

    /// A pinned split among the deleted tiles returns as one card, with its shape and its pages.
    @Test func undoAfterDeletingEveryPinnedTileRestoresPinnedSplitsAndTheirPlaces() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let space = Library.shared.spaces[0].id
        for id in Library.shared.bookmarks(in: space).map(\.id) { Library.shared.removeBookmark(id) }
        let before = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/split-before")!, title: "Before", to: space))
        let left = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/split-left")!, title: "Left", to: space))
        let right = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/split-right")!, title: "Right", to: space))
        let after = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/split-after")!, title: "After", to: space))
        let shape = TileShape(regions: [.left, .right], column: 0.4)
        let layout = try #require(PinnedSplit([left.id, right.id], as: TabManager.SplitPair(ids: [left.id, right.id], shape: shape)!))
        Library.shared.addPinnedSplit([left, right], as: layout, to: space)
        let setup = Library.shared.snapshot
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.reloadPinnedTiles()
        controller.sidebar.layoutSubtreeIfNeeded()
        for pin in [before, left, right, after] { manager.openBookmark(pin) }
        let tiles = controller.sidebar.pinnedTiles.tileIDs
        #expect(tiles.count == 3, "\(tiles)")
        for id in tiles { _ = controller.cardClicked(isFavorite: false, id: id, event: mouse(.command)) }

        controller.sidebar.list.keyDown(with: key(51, .command))
        #expect(Library.shared.bookmarks(in: space).isEmpty)

        controller.sidebarUndo.undo()
        #expect(Library.shared.bookmarks(in: space).map(\.id) == [before.id, left.id, right.id, after.id])
        let restored = try #require(Library.shared.pinnedSplit(containing: left.id))
        #expect(restored.ids == [left.id, right.id])
        #expect(restored.shape == shape)
        let reopenedLeft = try #require(manager.bookmarkTab(for: left.id))
        let reopenedRight = try #require(manager.bookmarkTab(for: right.id))
        let split = try #require(manager.split(for: reopenedLeft))
        #expect(split.ids == [reopenedLeft.id, reopenedRight.id])
        #expect(split.shape == shape)
        #expect([before, left, right, after].allSatisfy { manager.bookmarkTab(for: $0.id) != nil })
    }

    /// The delete's own page closes and reselection do not refuse the undo it registered.
    @Test func undoAfterDeletingEveryPinnedTileIsNotRefusedAfterItsOwnTabCloses() async throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let space = Library.shared.spaces[0].id
        for id in Library.shared.bookmarks(in: space).map(\.id) { Library.shared.removeBookmark(id) }
        let pins = try (0..<3).map { i in
            try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/not-refused/\(i)")!, title: "Kept \(i)", to: space))
        }
        let setup = Library.shared.snapshot
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.reloadPinnedTiles()
        controller.sidebar.layoutSubtreeIfNeeded()
        // Open and load their pages, as the Open pages whose close the undo must tolerate.
        for pin in pins {
            manager.openBookmark(pin)
            manager.bookmarkTab(for: pin.id)?.ensureWebView()
        }
        await Task.yield()
        for id in controller.sidebar.pinnedTiles.tileIDs { _ = controller.cardClicked(isFavorite: false, id: id, event: mouse(.command)) }

        controller.sidebar.list.keyDown(with: key(51, .command))
        // The close it made settles on the run loop before ⌘Z is pressed.
        await Task.yield()
        #expect(controller.sidebarUndo.canUndo)
        let name = controller.sidebarUndo.undoActionName

        controller.sidebarUndo.undo()
        #expect(controller.sidebarUndo.undoActionName != name)
        #expect(Library.shared.snapshot == setup)
        #expect(pins.allSatisfy { manager.bookmarkTab(for: $0.id) != nil })
    }

    /// ⌘⌫ deletes a picked live folder and its feed pages, in one undo.
    @Test func commandDeleteDeletesALiveFolderAndItsFeedPages() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let space = Library.shared.spaces[0].id
        let (folder, pages) = try liveFolder(["One", "Two"], in: space)
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.list.mark(folders: [folder.id])

        controller.sidebar.list.keyDown(with: key(51, .command))
        #expect(Library.shared.folder(folder.id) == nil)
        #expect(pages.allSatisfy { Library.shared.bookmark($0) == nil })
        #expect(controller.sidebarUndo.undoActionName == "Delete Live Folder")
    }

    /// ⌘⌫ deletes several picked live folders, each with its feed, in one undo.
    @Test func commandDeleteDeletesSeveralLiveFoldersInOneUndo() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let space = Library.shared.spaces[0].id
        let (first, firstPages) = try liveFolder(["A1", "A2"], in: space)
        let (second, secondPages) = try liveFolder(["B1"], in: space)
        let setup = Library.shared.snapshot
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.list.mark(folders: [first.id, second.id])

        controller.sidebar.list.keyDown(with: key(51, .command))
        #expect(Library.shared.folder(first.id) == nil)
        #expect(Library.shared.folder(second.id) == nil)
        #expect((firstPages + secondPages).allSatisfy { Library.shared.bookmark($0) == nil })
        #expect(controller.sidebarUndo.undoActionName == "Delete 2 Live Folders")

        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == setup)
        #expect(Library.shared.folder(first.id)?.bookmarkIDs == firstPages)
        #expect(Library.shared.folder(second.id)?.bookmarkIDs == secondPages)
    }

    /// A live folder in `space` with a page per title, each new to the folder.
    private func liveFolder(_ titles: [String], in space: UUID) throws -> (folder: BookmarkFolder, pages: [UUID]) {
        let source = LiveSource.feed(URL(string: "https://example.com/delete/live/\(UUID().uuidString)")!)
        let folder = try #require(Library.shared.addLiveFolder(named: "Live", source: source, limit: 25, namedByFeed: false, in: space))
        LiveFolders.shared.apply(.entries(titles.enumerated().map { i, title in
            LiveFeed.Entry(key: "page-\(i)", url: URL(string: "https://example.com/delete/live/\(folder.id)/\(i)")!, title: title)
        }, title: nil, feed: nil, validators: .init()), to: folder.id)
        let shown = try #require(Library.shared.folder(folder.id))
        return (shown, shown.bookmarkIDs)
    }

    /// ⌘⌫ closes picked regular tabs as ⌘W or their × does, in one change.
    @Test func commandDeleteClosesPickedRegularTabs() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let space = Library.shared.spaces[0].id
        let (controller, manager, tabs) = tabWindow(["A", "B", "C"], in: space)
        defer { controller.window?.close(); manager.invalidate() }

        controller.sidebar.list.mark(pages: [tabs[0], tabs[1]])
        controller.sidebar.list.keyDown(with: key(51, .command))

        #expect(tabs[0].isClosed)
        #expect(tabs[1].isClosed)
        #expect(manager.tabs(in: space).map(\.id) == [tabs[2].id])
        #expect(controller.sidebarUndo.undoActionName == "Delete 2 Tabs")
    }

    /// ⌘⌫ on a split row closes both pages and counts once.
    @Test func commandDeleteClosesASplitRowOnceLikeItsX() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let space = Library.shared.spaces[0].id
        let (controller, manager, tabs) = tabWindow(["A", "B", "C"], in: space)
        defer { controller.window?.close(); manager.invalidate() }
        manager.makeSplit(tabs[0], with: tabs[1])
        controller.sidebar.list.reload(animated: false)

        controller.sidebar.list.mark(pages: [tabs[0]])
        let picked = controller.pickedDeleteCards(in: controller.sidebar.list.marked)
        #expect(picked.count == 1, "\(picked)")
        controller.sidebar.list.keyDown(with: key(51, .command))

        #expect(tabs[0].isClosed)
        #expect(tabs[1].isClosed)
        #expect(manager.tabs(in: space).map(\.id) == [tabs[2].id])
        #expect(controller.sidebarUndo.undoActionName == "Delete Tab")
    }

    /// One undo after deleting regular tabs puts each back in its place and selects the tab you were on.
    @Test func undoAfterDeletingRegularTabsRestoresThemInTheirPlaces() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let space = Library.shared.spaces[0].id
        let (controller, manager, tabs) = tabWindow(["A", "B", "C"], in: space)
        defer { controller.window?.close(); manager.invalidate() }
        manager.select(tabs[1])

        controller.sidebar.list.mark(pages: [tabs[1]])
        controller.sidebar.list.keyDown(with: key(51, .command))
        #expect(manager.tabs(in: space).map(\.title) == ["A", "C"])

        controller.sidebarUndo.undo()
        #expect(manager.tabs(in: space).map(\.title) == ["A", "B", "C"])
        #expect(manager.selectedTab?.title == "B")
    }

    /// A mixed pick of tabs and cards closes and deletes everything in one undo.
    @Test func aMixedDeleteOfTabsAndCardsUsesOneUndo() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let space = Library.shared.spaces[0].id
        let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/mixed-tab-pin")!, title: "Pin", to: space))
        let (controller, manager, tabs) = tabWindow(["A", "B", "C"], in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.sidebar.list.reload(animated: false)

        controller.sidebar.list.mark(pages: [tabs[1]], pins: [pin.id])
        let picked = controller.pickedDeleteCards(in: controller.sidebar.list.marked)
        #expect(picked.count == 2, "\(picked)")
        controller.sidebar.list.keyDown(with: key(51, .command))

        #expect(Library.shared.bookmark(pin.id) == nil)
        #expect(tabs[1].isClosed)
        #expect(manager.tabs(in: space).map(\.id) == [tabs[0].id, tabs[2].id])
        #expect(controller.sidebarUndo.undoActionName == "Delete 2 items")
    }

    /// One undo after a mixed tab and card Delete brings back every tab and card.
    @Test func undoAfterAMixedTabAndCardDeleteRestoresEveryTabAndCard() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let space = Library.shared.spaces[0].id
        let profile = Library.shared.profileID(ofSpace: space)
        let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/delete/mixed-undo-fav")!, title: "Fav", in: profile)
        let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/mixed-undo-pin")!, title: "Pin", to: space))
        let (controller, manager, tabs) = tabWindow(["A", "B", "C"], in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.sidebar.favorites.reload(favorites: Library.shared.favoriteTiles(in: profile), selectedID: nil)
        controller.reloadPinnedTiles()
        controller.sidebar.layoutSubtreeIfNeeded()
        controller.sidebar.list.reload(animated: false)
        let setup = Library.shared.snapshot

        _ = controller.cardClicked(isFavorite: true, id: favorite.id, event: mouse(.command))
        controller.sidebar.list.mark(pages: [tabs[1]], pins: [pin.id])
        controller.sidebar.list.keyDown(with: key(51, .command))

        #expect(!Library.shared.isFavorite(favorite.id))
        #expect(Library.shared.bookmark(pin.id) == nil)
        #expect(tabs[1].isClosed)
        #expect(controller.sidebarUndo.undoActionName == "Delete 3 items")

        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == setup)
        #expect(Library.shared.isFavorite(favorite.id))
        #expect(Library.shared.bookmark(pin.id) != nil)
        #expect(manager.tabs(in: space).map(\.title) == ["A", "B", "C"])
    }

    /// Plain ⌫ changes nothing for picked tabs, and leaves no undo step.
    @Test func plainDeleteChangesNothingForPickedTabs() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let space = Library.shared.spaces[0].id
        let (controller, manager, tabs) = tabWindow(["A", "B", "C"], in: space)
        defer { controller.window?.close(); manager.invalidate() }
        let before = manager.tabs(in: space).map(\.id)

        controller.sidebar.list.mark(pages: [tabs[0], tabs[1]])
        controller.sidebar.list.keyDown(with: key(51))

        #expect(!tabs[0].isClosed)
        #expect(!tabs[1].isClosed)
        #expect(manager.tabs(in: space).map(\.id) == before)
        #expect((controller.sidebarUndo.undoActionName ?? "").isEmpty)
    }

    /// A private window closes its own picked tabs and leaves every shared card alone.
    @Test func aPrivateWindowDeletesOnlyItsOwnTabs() throws {
        let original = Library.shared.snapshot
        defer { Library.shared.restore(original) }
        let space = Library.shared.spaces[0].id
        let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/private-pin")!, title: "Shared", to: space))
        let (controller, manager, tabs) = tabWindow(["A", "B"], in: space, isPrivate: true)
        defer { controller.window?.close(); manager.invalidate() }
        let setup = Library.shared.snapshot

        controller.listDelete([.bookmark(pin.id), .tab(tabs[0].id)])

        #expect(tabs[0].isClosed)
        #expect(Library.shared.bookmark(pin.id) != nil)
        #expect(Library.shared.snapshot == setup)
        #expect(manager.tabs(in: space).map(\.id) == [tabs[1].id])
        #expect(controller.sidebarUndo.undoActionName == "Delete Tab")
    }

    @Test func deleteClosesPickedRowsOnceAndOnlyWhilePicked() {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tabs = (0..<3).map { _ in manager.newTab(url: nil, spaceID: space, select: false) }
        defer { tabs.forEach { $0.close() }; manager.invalidate() }
        let host = Host(manager)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let list = SidebarListView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
        window.contentView?.addSubview(list)
        list.delegate = host
        list.reload(animated: false)

        // Nothing picked: a click or Tab never gives the list the keys.
        #expect(!list.acceptsFirstResponder)
        #expect(!list.marksHaveFocus)

        list.mark(pages: [tabs[0], tabs[1]])
        #expect(list.marked.count == 2, "\(list.marked) of \(tabs.map(\.id))")
        #expect(list.marksHaveFocus)
        // Plain Delete on a pick changes nothing.
        list.keyDown(with: key(51))
        #expect(host.deleted.isEmpty)
        // Held down, it still does nothing.
        list.keyDown(with: key(51, repeat: true))
        #expect(host.deleted.isEmpty)
        // Forward Delete too.
        list.keyDown(with: key(117))
        #expect(host.deleted.isEmpty)
        // ⌘⌫ deletes the pick instead.
        list.keyDown(with: key(51, .command))
        #expect(host.deleted.count == 1)
        // ⌥⌫ isn't Delete here.
        list.keyDown(with: key(51, .option))
        #expect(host.deleted.count == 1)
    }

    /// Picked rows come out once each and in list order, whatever order or repeats they were picked in.
    @Test func pickedRowsKeepListOrderOnce() {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tabs = (0..<3).map { _ in manager.newTab(url: nil, spaceID: space, select: false) }
        defer { tabs.forEach { $0.close() }; manager.invalidate() }
        let host = Host(manager)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let list = SidebarListView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
        window.contentView?.addSubview(list)
        list.delegate = host
        list.reload(animated: false)
        list.mark(pages: [tabs[2], tabs[0], tabs[2]])
        let picked = Set([tabs[0].id, tabs[2].id])
        let inOrder = manager.tabs(in: space).filter { picked.contains($0.id) }.map { SidebarItem.tab($0.id) }
        #expect(list.marked == inOrder)
        // A reload keeps them as they were.
        list.reload(animated: false)
        #expect(list.marked == inOrder)
    }

    @Test func escLetsGoOfPickedRows() {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tabs = (0..<3).map { _ in manager.newTab(url: nil, spaceID: space, select: false) }
        defer { tabs.forEach { $0.close() }; manager.invalidate() }
        let host = Host(manager)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let list = SidebarListView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
        window.contentView?.addSubview(list)
        list.delegate = host
        list.reload(animated: false)
        list.mark(pages: [tabs[0], tabs[1]])
        #expect(list.marksHaveFocus)
        list.keyDown(with: key(53))
        #expect(list.marked.isEmpty)
        #expect(!list.marksHaveFocus)
        #expect(host.deleted.isEmpty)
    }

    @Test func theRestOfTheDeletePressIsHeldBack() {
        func back(_ type: NSEvent.EventType, _ code: UInt16, _ isRepeat: Bool = false, holding: Bool = true) -> (Bool, Bool) {
            let r = BrowserWindow.holdsBack(type, keyCode: code, isRepeat: isRepeat, holding: holding)
            return (r.drop, r.keep)
        }
        // Repeats of Delete go nowhere, until the key comes up.
        #expect(back(.keyDown, 51, true) == (true, true))
        #expect(back(.keyDown, 117, true) == (true, true))
        #expect(back(.keyUp, 51) == (true, false))
        // A fresh press or another key reaches the page as always.
        #expect(back(.keyDown, 51) == (false, false))
        #expect(back(.keyDown, 0) == (false, false))
        #expect(back(.keyUp, 0) == (false, true))
        #expect(back(.keyDown, 51, true, holding: false) == (false, false))
    }

    /// A two-page pinned split tile's × unloads both pages and keeps the pin.
    @Test func aPinnedSplitTilesXUnloadsBothPagesAndKeepsThePin() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let space = Library.shared.spaces[0].id
        let (controller, manager, tabs) = tabWindow(["0", "1"], in: space)
        defer { controller.window?.close(); manager.invalidate() }
        manager.makeSplit(tabs[0], with: tabs[1])
        manager.bookmarkTab(tabs[0], in: space)
        let marks = tabs.compactMap(\.bookmarkID)
        #expect(marks.count == 2)
        controller.reloadPinnedTiles()
        controller.sidebar.layoutSubtreeIfNeeded()

        let tile = try #require(controller.sidebar.pinnedTiles.tile(for: marks[0]) as? FavoriteTile)
        tile.onClose?()

        #expect(marks.allSatisfy { manager.bookmarkTab(for: $0) == nil })
        #expect(Library.shared.pinnedSplit(containing: marks[0])?.ids == marks)
    }

    /// Picking a card gives the list the keys; once focus moves to a field or page, ⌘⌫ is not the sidebar's.
    @Test func pickingACardGivesTheListTheKeysAndFocusLeavingStopsCommandDelete() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/delete/focus-pin")!, title: "Focus Pin", to: space))
        let (controller, manager) = window(in: space)
        defer { controller.window?.close(); manager.invalidate() }
        controller.sidebar.list.reload(animated: false)

        controller.sidebar.list.mark(pins: [pin.id])
        #expect(controller.window?.firstResponder === controller.sidebar.list)
        let editor = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 120))
        controller.window?.contentView?.addSubview(editor)
        controller.window?.makeFirstResponder(editor)
        #expect(controller.window?.firstResponder === editor)
        controller.sidebar.list.keyDown(with: key(51, .command))
        #expect(Library.shared.bookmark(pin.id) != nil)
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        field.isEditable = true
        controller.window?.contentView?.addSubview(field)
        controller.window?.makeFirstResponder(field)
        controller.sidebar.list.keyDown(with: key(51, .command))
        #expect(Library.shared.bookmark(pin.id) != nil)
        controller.window?.makeFirstResponder(controller.sidebar.list)
        controller.sidebar.list.keyDown(with: key(51, .command))
        #expect(Library.shared.bookmark(pin.id) == nil)
    }
}
