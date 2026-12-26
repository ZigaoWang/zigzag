import AppKit
import Testing
@testable import Zigzag

/// Picking folders with the other rows, and carrying them: the rows a picked folder takes with it, the order a whole
/// selection lands in, and the one place transaction that moves it. The cases are the ones in
/// docs/plans/sidebar-bulk-folders.md, without a window or a pointer.
@MainActor
struct FolderSelectionTests {
    // MARK: Selection

    /// A folder is a row that can be picked, and it is still not a page: the numbers and ⌘1–⌘9 count pages only.
    @Test func aFolderIsPickableButNotAPageRow() {
        let folder = SidebarItem.folder(UUID())
        #expect(folder.isPickable)
        #expect(!folder.isPageRow)
        #expect(SidebarItem.bookmark(UUID()).isPickable)
        #expect(SidebarItem.tab(UUID()).isPickable)
        #expect(!SidebarItem.header.isPickable)
        #expect(!SidebarItem.newTab.isPickable)
    }

    /// The carried badge shows the count alone, with no type words to translate, including one and past single digits.
    @Test func theCarriedBadgeShowsOnlyTheCount() {
        #expect(CarriedCopy.stackText(for: .init(total: 1)) == "1")
        #expect(CarriedCopy.stackText(for: .init(total: 12)) == "12")
        #expect(CarriedCopy.stackText(for: .init(total: 120)) == "120")
    }

    /// The count pill is the space's accent under its own ink, readable in both appearances, and the deck takes the
    /// space's tint and edge.
    @Test func theCarriedBadgeTakesTheSpaceAccent() {
        var theme = Brand.Theme(hue: 0.58)
        theme.frameGrounds = [Tokens.Color.hex(0x6948A8)]
        for dark in [false, true] {
            let appearance = NSAppearance(named: dark ? .darkAqua : .aqua)!
            let colors = CarriedCopy.badgeColors(for: theme, appearance: appearance)
            let deck = CarriedCopy.deckColors(for: theme, appearance: appearance)
            var accent = theme.accent, onAccent = theme.onAccent
            var themeFill = theme.frameGrounds.first ?? theme.panel
            var themeEdge = theme.accent.withAlphaComponent(0.45)
            appearance.performAsCurrentDrawingAppearance {
                accent = theme.accent.usingColorSpace(.sRGB) ?? accent
                onAccent = theme.onAccent.usingColorSpace(.sRGB) ?? onAccent
                themeFill = themeFill.usingColorSpace(.sRGB) ?? themeFill
                themeEdge = theme.accent.withAlphaComponent(0.45).usingColorSpace(.sRGB) ?? themeEdge
            }
            #expect(colors.fill == accent)
            #expect(colors.ink == onAccent)
            #expect(Brand.contrast(colors.fill, colors.ink) >= 3)
            #expect(deck.fill == themeFill)
            #expect(deck.edge == themeEdge)
        }
    }

    /// A tinted space keeps its sidebar tint in the theme after `Theme.of` builds it from its hue.
    @Test func aTintedSpaceThemeKeepsItsFrameTint() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let id = Library.shared.addSpace(name: "Tint Test", color: .pink).id
        Library.shared.setHue(0.58, intensity: 0.8, for: id)
        let space = try #require(Library.shared.space(id))
        let theme = Brand.Theme.of(space)
        let appearance = NSAppearance(named: .aqua)!
        var background = space.background, stored = theme.frameTint
        appearance.performAsCurrentDrawingAppearance {
            background = space.background.usingColorSpace(.sRGB) ?? background
            stored = theme.frameTint?.usingColorSpace(.sRGB)
        }
        #expect(stored == background)
    }

    /// ⇧-click over folders and pages keeps the list's order, and a picked folder leaves its own pages and subfolders
    /// out of the selection: the folder carries them.
    @Test func shiftClickKeepsListOrderAndLeavesAFoldersRowsToIt() throws {
        let tree = PinnedDropFixture.standard()
        let all = tree.rows.map(\.item)
        let empty = SidebarItem.folder(try tree.folderID("Empty"))
        let work = SidebarItem.folder(try tree.folderID("Work"))
        let reading = SidebarItem.folder(try tree.folderID("Reading"))
        let shut = SidebarItem.folder(try tree.folderID("Shut"))
        let f = SidebarItem.bookmark(try tree.pageID("F"))
        let a = SidebarItem.bookmark(try tree.pageID("A"))

        let picked = SidebarListView.markedRows([], clicking: f, anchor: empty, extending: true, all: all, folders: tree.folders)
        #expect(picked == [empty, work, reading, shut, f])
        #expect(!picked.contains(a))
        for offset in 1..<picked.count {
            let previous = try #require(all.firstIndex(of: picked[offset - 1]))
            let next = try #require(all.firstIndex(of: picked[offset]))
            #expect(previous < next)
        }
    }
    /// A ⇧-click over a range with some rows already picked marks the whole range.
    @Test func shiftClickingAPartlyMarkedRowRangeCompletesIt() throws {
        let tree = PinnedDropFixture.standard()
        let all = tree.rows.map(\.item)
        let empty = SidebarItem.folder(try tree.folderID("Empty"))
        let work = SidebarItem.folder(try tree.folderID("Work"))
        let reading = SidebarItem.folder(try tree.folderID("Reading"))
        let shut = SidebarItem.folder(try tree.folderID("Shut"))
        let f = SidebarItem.bookmark(try tree.pageID("F"))
        let marked = SidebarListView.markedRows([shut], clicking: f, anchor: empty, extending: true,
                                                all: all, folders: tree.folders)
        #expect(marked == [empty, work, reading, shut, f])
    }
    /// Picking a folder takes its pages and subfolders out of the carried rows, at any depth, and keeps the rest in
    /// list order.
    @Test func aPickedFolderRemovesItsPagesAndSubfolders() throws {
        let tree = PinnedDropFixture.standard()
        let work = SidebarItem.folder(try tree.folderID("Work"))
        let docs = SidebarItem.folder(try tree.folderID("Docs"))
        let a = SidebarItem.bookmark(try tree.pageID("A"))
        let b = SidebarItem.bookmark(try tree.pageID("B"))
        let f = SidebarItem.bookmark(try tree.pageID("F"))

        let picked = PickedRows.normalized([work, a, docs, b, f], folders: tree.folders)
        #expect(picked == [work, f])
    }

    /// A page picked inside a picked folder is carried by the folder, so it leaves the selection.
    @Test func aPickedPageInsideAPickedFolderIsRemoved() throws {
        let tree = PinnedDropFixture.standard()
        let work = SidebarItem.folder(try tree.folderID("Work"))
        let a = SidebarItem.bookmark(try tree.pageID("A"))
        #expect(PickedRows.normalized([work, a], folders: tree.folders) == [work])
    }
    /// Around the row under the pointer: the rows above it, nearest first, and the rows below, nearest first.
    @Test func theRowsAroundThePrimaryKeepTheirOrder() throws {
        let tree = PinnedDropFixture.standard()
        let work = SidebarItem.folder(try tree.folderID("Work"))
        let a = SidebarItem.bookmark(try tree.pageID("A"))
        let f = SidebarItem.bookmark(try tree.pageID("F"))
        let reading = SidebarItem.folder(try tree.folderID("Reading"))
        let picked = [work, a, f, reading]

        let (before, after) = PickedRows.around(picked, primary: f)
        #expect(before == [a, work])
        #expect(after == [reading])
    }

    // MARK: Moving

    /// A folder never lands in itself. The one place transaction refuses it and leaves the tree as it was.
    @Test func aFolderDroppedIntoItselfIsRefused() throws {
        var tree = PinnedDropFixture()
        let a = tree.page("A")
        let folder = tree.folder("Folder", holding: [a])
        let place = tree.place
        let drop = SidebarDrop(section: .bookmarks, index: 0, folder: folder, place: .onto(.folder(folder)))
        #expect(place.moved(.folder(folder), to: drop) == nil)
        #expect(place == tree.place)
    }

    /// A folder or a page dropped into a folder deleted meanwhile stays where it was.
    @Test func aDropIntoADeletedFolderIsRefused() throws {
        var tree = PinnedDropFixture()
        let a = tree.page("A"), b = tree.page("B")
        let folder = tree.folder("Folder", holding: [a])
        let gone = UUID()
        let drop = SidebarDrop(section: .bookmarks, index: 0, folder: gone, place: .onto(.folder(gone)))
        for item in [SidebarItem.folder(folder), .bookmark(a), .bookmark(b)] {
            #expect(tree.place.moved(item, to: drop) == nil)
        }
        #expect(tree.place.moved([.folder(folder), .bookmark(b)], around: .bookmark(b), to: drop) == nil)
    }

    /// A picked folder whose destination is inside it is skipped, and the rest of the selection still moves.
    @Test func aFolderIntoItsSubfolderIsSkippedAndTheRestMoves() throws {
        var tree = PinnedDropFixture()
        let a = tree.page("A")
        let folder = tree.folder("Folder", holding: [a])
        let sub = tree.folder("Sub", parent: folder)
        let p = tree.page("P")
        let place = tree.place
        let drop = SidebarDrop(section: .bookmarks, index: place.pages.count, folder: sub, place: .onto(.folder(sub)))

        let after = try #require(place.moved([.folder(folder), .bookmark(p)], around: .bookmark(p), to: drop))
        #expect(after.folders.first { $0.id == folder }?.parentID == nil)
        #expect(after.line.folder(containing: p) == sub)
        #expect(after.pages.contains(p))
        #expect(after.pages.contains(a))
    }

    /// A picked folder moves with every page inside it and every folder inside it, as one block.
    @Test func aFolderMovesWithItsWholeSubtree() throws {
        var tree = PinnedDropFixture()
        let x = tree.page("X"), y = tree.page("Y"), z = tree.page("Z")
        let folder = tree.folder("Folder", holding: [x, y])
        let sub = tree.folder("Sub", parent: folder, holding: [z])
        let p = tree.page("P")
        // The folder's row sits above its pages; P is below the whole block.
        #expect(tree.names() == ["[Folder]", "X", "Y", "[Sub]", "Z", "P"])

        #expect(tree.apply(.folder(folder), at: try tree.point(in: .bookmark(p), .below, x: 0)))
        #expect(tree.names() == ["P", "[Folder]", "X", "Y", "[Sub]", "Z"])
        #expect(tree.folders.first { $0.id == sub }?.parentID == folder)
        #expect(Set(tree.folders.pages(in: folder)) == [x, y, z])
    }

    /// One folder through the bulk transaction is the ordinary single move: it lands at the drop, not nothing. The
    /// cross-window path uses this call for a lone folder.
    @Test func oneFolderMovesThroughTheBulkTransaction() throws {
        var tree = PinnedDropFixture()
        let a = tree.page("A"), p = tree.page("P")
        let folder = tree.folder("Folder", holding: [a])
        let place = tree.place
        let drop = SidebarDrop(section: .bookmarks, index: place.pages.count, folder: nil,
                               place: .gap(above: place.line.children(of: nil).last, below: nil, depth: 0))
        let after = try #require(place.moved([.folder(folder)], around: .folder(folder), to: drop))
        #expect(after.pages.count == place.pages.count)
        #expect(after.line.children(of: nil).last == .folder(folder))
        #expect(after.line.folder(containing: a) == folder)
    }

    /// A picked split lands beside the row it follows, not at the end of the list.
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

    /// A picked set into an empty folder keeps sidebar order, with the rows below the dragged row still after it.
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

    /// A picked folder and a picked page land in the order the sidebar draws them, around the row under the pointer.
    @Test func aFolderAndAPageLandInListOrderAroundThePrimary() throws {
        var tree = PinnedDropFixture()
        let a = tree.page("A"), b = tree.page("B"), p = tree.page("P")
        let folder = tree.folder("Folder", holding: [a])
        tree.folder("Target", holding: [b])
        let target = try tree.folderID("Target")
        #expect(tree.names() == ["[Folder]", "A", "[Target]", "B", "P"])

        let place = tree.place
        let drop = SidebarDrop(section: .bookmarks, index: 2, folder: target, place: .onto(.folder(target)))
        let after = try #require(place.moved([.folder(folder), .bookmark(p)], around: .bookmark(p), to: drop))
        let children = after.line.children(of: target)
        // The folder is above the page in the selection, so it goes just before it, still one block with A.
        #expect(children.count == 3)
        #expect(children[1] == .folder(folder))
        #expect(children[2] == .bookmark(p))
        #expect(after.line.folder(containing: a) == folder)
    }
}

/// The library's own bulk move: one snapshot takes back every picked row, page and folder.
@MainActor
struct FolderSelectionLibraryTests {
    @Test func oneSnapshotRestoresEveryPickedRow() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Folder Selection").id
        let other = Library.shared.addSpace(name: "Folder Selection Other").id
        let pages = Library.shared.appendBookmarks(
            [
                (URL(string: "http://127.0.0.1:9/a")!, "A"),
                (URL(string: "http://127.0.0.1:9/b")!, "B"),
                (URL(string: "http://127.0.0.1:9/c")!, "C"),
                (URL(string: "http://127.0.0.1:9/d")!, "D"),
                (URL(string: "http://127.0.0.1:9/e")!, "E"),
                (URL(string: "http://127.0.0.1:9/f")!, "F"),
            ],
            to: space,
            folders: [["Box"], ["Target"], ["Box"], ["Target"], [], []])
        let box = try #require(Library.shared.folders(in: space).first { $0.name == "Box" })
        let target = try #require(Library.shared.folders(in: space).first { $0.name == "Target" })
        let a = pages[0].id, c = pages[2].id
        #expect(Set(Library.shared.allBookmarkIDs(inFolder: box.id)) == [a, c])
        let p = pages[4].id
        let beforeSpace = try #require(Library.shared.space(space))
        let beforeOther = try #require(Library.shared.space(other))
        // The snapshot just before the move: restoring it is what one undo does, with every picked row in it.
        let beforeMove = Library.shared.snapshot

        let drop = SidebarDrop(section: .bookmarks, index: 0, folder: target.id, place: .onto(.folder(target.id)))
        #expect(Library.shared.movePicked([.folder(box.id), .bookmark(p)], around: .bookmark(p), to: drop, in: space))
        let moved = try #require(Library.shared.space(space))
        #expect(moved != beforeSpace)
        #expect(Library.shared.allBookmarkIDs(inFolder: box.id) == [a, c])
        #expect(Library.shared.folder(box.id)?.parentID == target.id)
        #expect(Library.shared.folderID(containing: p) == target.id)
        #expect(Library.shared.space(other) == beforeOther)

        Library.shared.restore(beforeMove)
        #expect(Library.shared.space(space) == beforeSpace)
    }
}

/// The folder row's own click: ⌘-click and ⇧-click pick it, a plain click still opens or shuts it. The selection rules
/// above can be right while the row never asks them, so this drives the row's closure as a click does.
@MainActor
struct FolderRowClickTests {
    private final class Host: SidebarListDelegate {
        let tabManager: TabManager
        init(_ manager: TabManager) { tabManager = manager }
        func listSelect(_ tab: Tab) {}
        func listOpenBookmark(_ bookmark: Bookmark) {}
        func listRenameBookmark(_ id: UUID, to name: String) {}
        func listClose(_ tab: Tab) {}
        func listClose(_ tabs: [Tab]) {}
        func listRemove(_ items: [SidebarItem]) {}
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
        func listMovePicked(_ items: [SidebarItem], around dragged: SidebarItem, to drop: SidebarDrop, in spaceID: UUID, from originSpace: UUID?) {}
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

    private func commandClick() -> NSEvent {
        NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: .command, timestamp: 0,
                           windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    @Test func commandClickingFolderRowsPicksThem() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Folder Row Click").id
        _ = Library.shared.appendBookmarks(
            [(URL(string: "http://127.0.0.1:9/one")!, "One page"),
             (URL(string: "http://127.0.0.1:9/two")!, "Two page"),
             (URL(string: "http://127.0.0.1:9/three")!, "Three page")],
            to: space, folders: [["One"], ["Two"], []])
        let one = try #require(Library.shared.folders(in: space).first { $0.name == "One" }?.id)
        let two = try #require(Library.shared.folders(in: space).first { $0.name == "Two" }?.id)
        let oneWasOpen = Library.shared.folder(one)?.isOpen
        let twoWasOpen = Library.shared.folder(two)?.isOpen
        // The page you're on is not picked by a command-click.
        let manager = TabManager(spaceID: space)
        let tab = manager.newTab(url: nil, spaceID: space, select: true)
        defer { tab.close(); manager.invalidate() }
        let host = Host(manager)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let list = SidebarListView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
        window.contentView?.addSubview(list)
        list.delegate = host
        list.reload(animated: false)

        let first = try #require(list.folderRow(one) as? FolderRowView)
        first.onClick?(commandClick())
        #expect(list.marked.contains(.folder(one)))
        #expect(!list.marked.contains(.tab(tab.id)), "the first ⌘-click picks only the clicked row")
        #expect((list.folderRow(one) as? FolderRowView)?.isMarked == true)
        let second = try #require(list.folderRow(two) as? FolderRowView)
        second.onClick?(commandClick())
        #expect(list.marked.contains(.folder(one)))
        #expect(list.marked.contains(.folder(two)))
        #expect(!list.marked.contains(.tab(tab.id)))
        // The rows draw the mark, not only the selection holding them.
        #expect((list.folderRow(one) as? FolderRowView)?.isMarked == true)
        #expect((list.folderRow(two) as? FolderRowView)?.isMarked == true)
        // The click picked the folders; it did not open or shut them.
        #expect(Library.shared.folder(one)?.isOpen == oneWasOpen)
        #expect(Library.shared.folder(two)?.isOpen == twoWasOpen)
    }

    /// ⌘A picks a folder without the pages in it: the folder carries them, as after a ⇧-click.
    @Test func selectAllPicksAnOpenFolderWithoutItsPages() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Select All Folder").id
        let pages = Library.shared.appendBookmarks(
            [(URL(string: "http://127.0.0.1:9/in/one")!, "In one"),
             (URL(string: "http://127.0.0.1:9/in/two")!, "In two"),
             (URL(string: "http://127.0.0.1:9/loose")!, "Loose")],
            to: space, folders: [["Work"], ["Work"], []])
        let work = try #require(Library.shared.folders(in: space).first { $0.name == "Work" }?.id)
        Library.shared.setFolderOpen(work, true)
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let host = Host(manager)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let list = SidebarListView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
        window.contentView?.addSubview(list)
        list.delegate = host
        list.reload(animated: false)
        #expect(list.itemOrder().contains(.bookmark(pages[0].id)), "the folder is open")

        list.mark(pins: [pages[2].id])
        list.selectAll(nil)
        #expect(Set(list.marked) == [.folder(work), .bookmark(pages[2].id)])
        // From a page in it, too.
        list.clearMarks()
        list.mark(pins: [pages[0].id])
        list.selectAll(nil)
        #expect(Set(list.marked) == [.folder(work), .bookmark(pages[2].id)])
    }

    /// A group joins a pick with ⌘. Plain and secondary clicks still act on the group alone.
    @Test func aClickOnAGroupsRowLetsGoOfPickedRows() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Group Row Click").id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<4).map { Tab(url: nil, title: "\($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let group = try #require(manager.makeGroup(with: [tabs[2], tabs[3]], name: "Group"))
        let host = Host(manager)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let list = SidebarListView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
        window.contentView?.addSubview(list)
        list.delegate = host
        list.reload(animated: false)
        let plain = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                       windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        let row = try #require(list.groupRow(group) as? FolderRowView)

        list.mark(pages: [tabs[0], tabs[1]])
        row.onClick?(commandClick())
        #expect(Set(list.marked) == [.tab(tabs[0].id), .tab(tabs[1].id), .tabGroup(group)])
        row.onClick?(plain)
        #expect(list.marked.isEmpty)
        list.mark(pages: [tabs[0], tabs[1]])
        _ = row.onRightClick?(plain)
        #expect(list.marked.isEmpty)
        list.mark(pages: [tabs[0]], groups: [group])
        #expect(list.marked.count == 2)
        _ = row.onRightClick?(plain)
        #expect(list.marked.isEmpty)
    }

    /// A ⌘-click on a tab row marks only the clicked row, not the current page, and toggles it again.
    @Test func commandClickingATabRowMarksItOnTheFirstClick() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Tab Row Click").id
        let manager = TabManager(spaceID: space)
        let tab = manager.newTab(url: nil, spaceID: space, select: true)
        let other = manager.newTab(url: nil, spaceID: space, select: false)
        defer { tab.close(); other.close(); manager.invalidate() }
        let host = Host(manager)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let list = SidebarListView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
        window.contentView?.addSubview(list)
        list.delegate = host
        list.reload(animated: false)

        let row = try #require(list.tabRow(other.id) as? TabRowView)
        row.onClick?(commandClick())
        #expect(list.marked == [.tab(other.id)])
        #expect(row.isMarked)
        row.onClick?(commandClick())
        #expect(list.marked.isEmpty)
        #expect(!row.isMarked)
    }

    /// Single-clicking the current tab, then ⌘-clicking two live tabs, picks only those two, and a single mark stays
    /// marked and clears with Esc.
    @Test func commandClickPicksOnlyClickedRowsAndEscClearsASinglePick() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Live Row Pick").id
        let manager = TabManager(spaceID: space)
        let active = manager.newTab(url: nil, spaceID: space, select: true)
        let first = manager.newTab(url: nil, spaceID: space, select: false)
        let second = manager.newTab(url: nil, spaceID: space, select: false)
        defer { active.close(); first.close(); second.close(); manager.invalidate() }
        let host = Host(manager)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let list = SidebarListView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
        window.contentView?.addSubview(list)
        list.delegate = host
        list.reload(animated: false)

        let plain = NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                       windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        let activeRow = try #require(list.tabRow(active.id) as? TabRowView)
        activeRow.onClick?(plain)
        #expect(manager.selectedTab === active)
        #expect(list.marked.isEmpty)
        // A ⌘-click on the active tab marks that row itself, and a second ⌘-click takes the mark off.
        activeRow.onClick?(commandClick())
        #expect(list.marked == [.tab(active.id)])
        #expect(activeRow.isMarked)
        activeRow.onClick?(commandClick())
        #expect(list.marked.isEmpty)
        #expect(!activeRow.isMarked)
        let firstRow = try #require(list.tabRow(first.id) as? TabRowView)
        firstRow.onClick?(commandClick())
        #expect(list.marked == [.tab(first.id)])
        #expect(firstRow.isMarked)
        #expect(!activeRow.isMarked)
        let secondRow = try #require(list.tabRow(second.id) as? TabRowView)
        secondRow.onClick?(commandClick())
        #expect(list.marked == [.tab(first.id), .tab(second.id)])
        #expect(!list.marked.contains(.tab(active.id)))
        let esc = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                   context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}",
                                   isARepeat: false, keyCode: 53)!
        list.keyDown(with: esc)
        #expect(list.marked.isEmpty)
        firstRow.onClick?(commandClick())
        #expect(list.marked == [.tab(first.id)])
        list.keyDown(with: esc)
        #expect(list.marked.isEmpty)
    }
    /// A pinned page and a folder from elsewhere resolve against this list's pinned rows, the line's value and the
    /// drop's value being the one `SidebarDrop`.
    @Test func aPinnedPageAndAFolderFromElsewhereResolveInThisList() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "External Hover").id
        let pages = Library.shared.appendBookmarks(
            [(URL(string: "http://127.0.0.1:9/hover/a")!, "A"),
             (URL(string: "http://127.0.0.1:9/hover/b")!, "B")],
            to: space, folders: [["Work"], []])
        let work = try #require(Library.shared.folders(in: space).first { $0.name == "Work" }?.id)
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let host = Host(manager)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let list = SidebarListView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
        window.contentView?.addSubview(list)
        list.delegate = host
        list.reload(animated: false)

        func screenPoint(of view: NSView, y: CGFloat? = nil) -> NSPoint {
            window.convertPoint(toScreen: view.convert(NSPoint(x: 20, y: y ?? view.bounds.midY), to: nil))
        }

        // A page at the top level is always a row: a shut folder can hide the one inside it. The gap above the row
        // is the seam to aim at: the row's own middle is where the carried row sits, and takes nothing.
        let pageRow = try #require(list.bookmarkRow(pages[1].id))
        let page = list.externalHover(at: screenPoint(of: pageRow, y: -2), allowsPinned: true, carrying: .bookmark(pages[1].id))
        #expect(page?.section == .bookmarks)
        #expect(list.externalDropTarget == page)
        list.externalHover(at: nil)

        let folderRow = try #require(list.folderRow(work))
        let folder = list.externalHover(at: screenPoint(of: folderRow, y: -2), allowsPinned: true, carrying: .folder(work))
        #expect(folder?.section == .bookmarks)
        #expect(list.externalDropTarget == folder)
        list.externalHover(at: nil)
    }

    /// A pinned page this list shows too, dragged down from another window, lands on the line: its own row isn't counted.
    @Test func aPinnedPageDraggedDownFromElsewhereLandsOnTheLine() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Down").id
        let pages = Library.shared.appendBookmarks(
            (0..<3).map { (URL(string: "http://127.0.0.1:9/down/\($0)")!, "Page \($0)") }, to: space, folders: [[], [], []])
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let host = Host(manager)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let list = SidebarListView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
        window.contentView?.addSubview(list)
        list.delegate = host
        list.reload(animated: false)

        let last = try #require(list.bookmarkRow(pages[2].id))
        let point = window.convertPoint(toScreen: last.convert(NSPoint(x: 20, y: -2), to: nil))
        let drop = try #require(list.externalHover(at: point, allowsPinned: true, carrying: .bookmark(pages[0].id)))
        list.externalHover(at: nil)
        Library.shared.moveBookmark(pages[0].id, to: drop.index, in: space, folder: .some(drop.folder))
        #expect(Library.shared.bookmarks(in: space).map(\.id) == [pages[1].id, pages[0].id, pages[2].id])
    }

    /// Something carried from elsewhere taps the trackpad at each new place that takes it, as a row of this list does.
    @Test func eachNewTargetTapsForSomethingFromElsewhere() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Taps").id
        let pages = Library.shared.appendBookmarks(
            (0..<3).map { (URL(string: "http://127.0.0.1:9/taps/\($0)")!, "Page \($0)") }, to: space, folders: [[], [], []])
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let host = Host(manager)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 400), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let list = SidebarListView(frame: NSRect(x: 0, y: 0, width: 240, height: 400))
        window.contentView?.addSubview(list)
        list.delegate = host
        list.reload(animated: false)
        SidebarDragTiming.reset()
        SidebarDragTiming.measured = true
        defer { SidebarDragTiming.measured = false; SidebarDragTiming.reset() }

        let carried = TabManager.RowPage.pinned(pages[2].id)
        func hover(over index: Int) throws {
            let row = try #require(list.bookmarkRow(pages[index].id))
            let point = window.convertPoint(toScreen: row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil))
            list.externalHover(at: point, allowsPinned: true, carrying: .bookmark(pages[2].id), joining: carried)
        }
        try hover(over: 0)
        #expect(SidebarDragTiming.taps == 1)
        try hover(over: 0)
        #expect(SidebarDragTiming.taps == 1)
        try hover(over: 1)
        #expect(SidebarDragTiming.taps == 2)
        list.externalHover(at: nil)
    }
}
