import AppKit
import Testing
@testable import Zigzag

/// The card and favorite drag fixes from the third hand test: one drop for the line and the landing, a card kept
/// at the top level or demoted inside a folder, cross-window grids, the shut folder's wait and flash, and the
/// favorites-only numbers.
@MainActor
struct SidebarCardDragTests {
    /// Runs `body` against a fresh library, putting the saved one back afterwards.
    private func withLibrary(_ body: () throws -> Void) rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        try body()
    }

    /// Opens and loads a kept page, so a cross-profile move asks the profile question.
    private func loadPage(_ bookmark: Bookmark, in manager: TabManager) {
        manager.openBookmark(bookmark)
        _ = manager.bookmarkTab(for: bookmark.id)?.ensureWebView()
    }

    private struct Tree {
        let space: UUID
        let a: Bookmark, b: Bookmark, c: Bookmark, d: Bookmark, e: Bookmark
        let work: BookmarkFolder, docs: BookmarkFolder, old: BookmarkFolder
    }

    private func makeTree() throws -> Tree {
        let space = Library.shared.spaces[0].id
        func page(_ title: String, _ path: String) throws -> Bookmark {
            try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/\(path)")!, title: title, to: space))
        }
        let a = try page("A", "a"), b = try page("B", "b"), c = try page("C", "c"), d = try page("D", "d"), e = try page("E", "e")
        let work = try #require(Library.shared.addFolder(named: "Work", with: [a.id, e.id], in: space))
        let docs = try #require(Library.shared.addFolder(named: "Docs", with: [b.id, c.id], in: space, parent: .some(work.id)))
        let old = try #require(Library.shared.addFolder(named: "Old", with: [d.id], in: space, parent: .some(work.id)))
        return Tree(space: space, a: a, b: b, c: c, d: d, e: e, work: work, docs: docs, old: old)
    }

    private func window(_ manager: TabManager) -> BrowserWindowController {
        BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
    }

    private func screenPoint(_ topLeft: NSPoint, in window: NSWindow) -> NSPoint {
        window.convertPoint(toScreen: NSPoint(x: topLeft.x, y: window.frame.height - topLeft.y))
    }

    /// The middle of a row as it is on screen now, after any layout that followed the first read.
    private func point(of row: NSView, in window: NSWindow) -> NSPoint {
        window.convertPoint(toScreen: row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil))
    }

    private func rows(_ list: SidebarListView) -> [String: NSRect] {
        Dictionary(uniqueKeysWithValues: list.debugRows().map { ($0.0, $0.1) })
    }

    /// X1 above Old: the line draws above Old and the drop lands above Old, inside Work.
    @Test func aFavoriteOverOldDrawsAndLandsAtTheSameGap() throws {
        try withLibrary {
            let tree = try makeTree()
            let profile = Library.shared.profileID(ofSpace: tree.space)
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/x1")!, title: "X1", in: profile)
            let manager = TabManager(spaceID: tree.space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.window?.orderFront(nil)
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let frames = rows(list)
            let old = try #require(frames["folder:Old"])
            let d = try #require(frames["pin:D"])
            let point = screenPoint(NSPoint(x: old.minX + 4, y: old.minY + 1), in: try #require(controller.window))
            let drop = list.externalHover(at: point, allowsPinned: true, carrying: .bookmark(favorite.id))
            let resolved = try #require(drop)
            #expect(resolved.folder == tree.work.id,
                    "actual folder \(String(describing: resolved.folder)) place \(resolved.place) index \(resolved.index)")
            #expect(resolved.index == Library.shared.bookmarks(in: tree.space).firstIndex { $0.id == tree.d.id })
            let line = try #require(list.debugInsertionLineInWindow())
            #expect(abs(line.midY - (old.minY - Tokens.Sidebar.rowGap / 2)) <= 1)
            #expect(abs(line.midY - (d.minY - Tokens.Sidebar.rowGap / 2)) > 1)
            _ = controller.dropFavorite(favorite, at: point, to: list.externalDropTarget)
            #expect(Library.shared.folderID(containing: favorite.id) == tree.work.id)
            let order = Library.shared.bookmarks(in: tree.space).map(\.id)
            #expect(order.firstIndex(of: favorite.id) == order.firstIndex(of: tree.d.id).map { $0 - 1 })
        }
    }

    /// X1 below Docs: the line and the landing are the gap above B, inside Docs.
    @Test func aFavoriteBelowDocsDrawsAndLandsAboveB() throws {
        try withLibrary {
            let tree = try makeTree()
            let profile = Library.shared.profileID(ofSpace: tree.space)
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/x1")!, title: "X1", in: profile)
            let manager = TabManager(spaceID: tree.space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.window?.orderFront(nil)
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let frames = rows(list)
            let docs = try #require(frames["folder:Docs"])
            let b = try #require(frames["pin:B"])
            let point = screenPoint(NSPoint(x: docs.midX, y: docs.maxY + 1), in: try #require(controller.window))
            let drop = list.externalHover(at: point, allowsPinned: true, carrying: .bookmark(favorite.id))
            let resolved = try #require(drop)
            #expect(resolved.folder == tree.docs.id)
            #expect(resolved.index == Library.shared.bookmarks(in: tree.space).firstIndex { $0.id == tree.b.id })
            let line = try #require(list.debugInsertionLineInWindow())
            #expect(abs(line.midY - (b.minY - Tokens.Sidebar.rowGap / 2)) <= 1)
            _ = controller.dropFavorite(favorite, at: point, to: list.externalDropTarget)
            #expect(Library.shared.folderID(containing: favorite.id) == tree.docs.id)
            let order = Library.shared.bookmarks(in: tree.space).map(\.id)
            #expect(order.firstIndex(of: favorite.id) == order.firstIndex(of: tree.b.id).map { $0 - 1 })
        }
    }

    /// A pinned card dropped at the top level becomes a root row; another dropped inside Work becomes a row there.
    @Test func aCardDroppedAtTheRootBecomesARootRowAndInsideAFolderARowThere() throws {
        try withLibrary {
            let tree = try makeTree()
            let f = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/f")!, title: "F", to: tree.space))
            let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/g")!, title: "G", to: tree.space))
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let manager = TabManager(spaceID: tree.space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.window?.orderFront(nil)
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let list = controller.sidebar.list
            let grid = controller.sidebar.pinnedTiles
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let frames = rows(list)
            let header = try #require(frames["header"])
            // The top-level gap is the top strip of Work's row, under the space's name.
            let top = screenPoint(NSPoint(x: header.midX, y: header.maxY + 2), in: try #require(controller.window))
            _ = grid.onDragMove?(f, top)
            let hovered = list.externalDropTarget
            _ = grid.onDrop?(f, top)
            #expect(Library.shared.folderID(containing: f.id) == nil, "hover \(String(describing: hovered))")
            #expect(Library.shared.bookmark(f.id)?.tile == false, "the top-level drop is a row, got tile \(String(describing: Library.shared.bookmark(f.id)?.tile)), hover \(String(describing: hovered))")
            #expect(!grid.tileIDs.contains(f.id), "not a tile, got \(grid.tileIDs)")
            #expect(list.debugRows().contains { $0.0 == "pin:F" })
            // Inside Work, in the gap above A, the other tile becomes a row there.
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let a = try #require(rows(list)["pin:A"])
            let inside = screenPoint(NSPoint(x: a.midX, y: a.minY - 1), in: try #require(controller.window))
            _ = grid.onDragMove?(g, inside)
            _ = grid.onDrop?(g, inside)
            #expect(Library.shared.folderID(containing: g.id) == tree.work.id)
            #expect(!grid.tileIDs.contains(g.id))
            #expect(list.debugRows().contains { $0.0 == "pin:G" })
        }
    }

    /// A pinned card and a tab cross into another window's grids, and a tab moves before it becomes a card.
    @Test func cardsAndTabsMoveIntoAnotherWindowsGrids() throws {
        try withLibrary {
            let tree = try makeTree()
            let f = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/f")!, title: "F", to: tree.space))
            let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/g")!, title: "G", to: tree.space))
            let sourceManager = TabManager(spaceID: tree.space)
            let targetManager = TabManager(spaceID: tree.space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = window(sourceManager)
            let target = window(targetManager)
            defer { source.window?.close(); target.window?.close() }
            source.window?.orderFront(nil)
            target.window?.orderFront(nil)
            // A pinned card to the other window's favorites.
            target.sidebar.favorites.isDropTarget = true
            _ = target.takePinned(f.id, from: source, at: .zero)
            #expect(Library.shared.isFavorite(f.id))
            // A pinned card to the other window's pinned cards.
            target.sidebar.favorites.isDropTarget = false
            target.sidebar.pinnedTiles.isDropTarget = true
            _ = target.takePinned(g.id, from: source, at: .zero)
            #expect(Library.shared.spaceID(ofBookmark: g.id) == tree.space)
            #expect(Library.shared.isFavorite(g.id) == false)
            // A tab to the other window's favorites, then another to its pinned cards.
            let tab = Tab(url: URL(string: "https://example.com/tab")!, title: "Tab", spaceID: tree.space)
            sourceManager.adopt([tab], in: tree.space)
            #expect(target.listFavoriteTabInWindow(tab, controller: source))
            #expect(targetManager.tab(with: tab.id) === tab || targetManager.bookmarkTab(for: tab.bookmarkID ?? UUID()) != nil)
            let tab2 = Tab(url: URL(string: "https://example.com/tab2")!, title: "Tab 2", spaceID: tree.space)
            sourceManager.adopt([tab2], in: tree.space)
            target.sidebar.favorites.isDropTarget = false
            target.sidebar.pinnedTiles.isDropTarget = true
            #expect(target.listPinTabInWindowToTiles(tab2, from: source))
            #expect(targetManager.bookmarkTab(for: tab2.bookmarkID ?? UUID()) != nil)
        }
    }


}

extension SidebarCardDragTests {
    /// A pinned page carried from one window into another's Tabs section lands as a regular tab there, not as a pin.
    @Test func aPinnedPageIntoAnotherWindowsTabsSectionBecomesATab() throws {
        try withLibrary {
            let tree = try makeTree()
            let other = Library.shared.addSpace(name: "Other window").id
            let sourceManager = TabManager(spaceID: tree.space)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            _ = targetManager.newTab(url: URL(string: "https://example.com/existing")!, spaceID: other, select: false)
            let source = BrowserWindowController(tabManager: sourceManager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
            let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 950, y: 0, width: 900, height: 700))
            defer { source.window?.close(); target.window?.close() }
            source.window?.orderFront(nil)
            target.window?.orderFront(nil)
            let sourceList = source.sidebar.list
            let targetList = target.sidebar.list
            sourceList.reload(animated: false)
            targetList.reload(animated: false)
            sourceList.layoutSubtreeIfNeeded()
            targetList.layoutSubtreeIfNeeded()

            let row = try #require(sourceList.bookmarkRow(tree.a.id) as? InteractiveView)
            let sourceWindow = try #require(source.window)
            let start = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: sourceWindow.windowNumber, context: nil, eventNumber: 0,
                                                       clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(row.onDragStart?(down) == true)

            let existing = try #require(targetList.debugRows().first { $0.0.hasPrefix("tab:") }?.1)
            let targetWindow = try #require(target.window)
            let inTabs = NSPoint(x: existing.midX, y: existing.minY - 2)
            let screen = sourceWindow.convertPoint(fromScreen: targetWindow.convertPoint(toScreen: NSPoint(x: inTabs.x, y: targetWindow.frame.height - inTabs.y)))
            finger.move(to: screen)
            finger.release(at: screen)
            target.sidebar.layoutSubtreeIfNeeded()

            #expect(targetList.debugRows().contains { $0.0 == "tab:A" }, "the pinned page is a regular tab in the other window")
            #expect(!targetList.debugRows().contains { $0.0 == "pin:A" }, "it is not a pin there")
            #expect(Library.shared.bookmark(tree.a.id) == nil, "it left Pinned")
        }
    }
}

extension SidebarCardDragTests {
    /// A pinned tile carried into another window's Tabs section lands as a regular tab there too.
    @Test func aPinnedTileIntoAnotherWindowsTabsSectionBecomesATab() throws {
        try withLibrary {
            let tree = try makeTree()
            let f = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/f")!, title: "F", to: tree.space))
            let other = Library.shared.addSpace(name: "Other tiled window").id
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let sourceManager = TabManager(spaceID: tree.space)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            _ = targetManager.newTab(url: URL(string: "https://example.com/existing")!, spaceID: other, select: false)
            let source = BrowserWindowController(tabManager: sourceManager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
            let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 950, y: 0, width: 900, height: 700))
            defer { source.window?.close(); target.window?.close() }
            source.window?.orderFront(nil)
            target.window?.orderFront(nil)
            source.reloadPinnedTiles()
            target.reloadPinnedTiles()
            source.sidebar.layoutSubtreeIfNeeded()
            let sourceGrid = source.sidebar.pinnedTiles
            let targetList = target.sidebar.list
            targetList.reload(animated: false)
            targetList.layoutSubtreeIfNeeded()

            let existing = try #require(targetList.debugRows().first { $0.0.hasPrefix("tab:") }?.1)
            let targetWindow = try #require(target.window)
            let inTabs = NSPoint(x: existing.midX, y: existing.minY - 2)
            let screen = targetWindow.convertPoint(toScreen: NSPoint(x: inTabs.x, y: targetWindow.frame.height - inTabs.y))
            _ = sourceGrid.onDragMove?(f, screen)
            _ = sourceGrid.onDrop?(f, screen)
            target.sidebar.layoutSubtreeIfNeeded()

            #expect(targetList.debugRows().contains { $0.0 == "tab:F" }, "the pinned tile is a regular tab in the other window")
            #expect(!targetList.debugRows().contains { $0.0 == "pin:F" }, "it is not a pin there")
            #expect(Library.shared.bookmark(f.id) == nil, "it left Pinned")
        }
    }
}

extension SidebarCardDragTests {
    /// With no tab rows in the other window, a pinned tile still goes into the Tabs section, not Pinned.
    @Test func aPinnedTileIntoAnotherWindowsEmptyTabsSectionBecomesATab() throws {
        try withLibrary {
            let tree = try makeTree()
            let f = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/f")!, title: "F", to: tree.space))
            let other = Library.shared.addSpace(name: "Other empty tabs").id
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let sourceManager = TabManager(spaceID: tree.space)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = BrowserWindowController(tabManager: sourceManager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
            let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 950, y: 0, width: 900, height: 700))
            defer { source.window?.close(); target.window?.close() }
            source.window?.orderFront(nil)
            target.window?.orderFront(nil)
            source.reloadPinnedTiles()
            target.reloadPinnedTiles()
            source.sidebar.layoutSubtreeIfNeeded()
            let sourceGrid = source.sidebar.pinnedTiles
            let targetList = target.sidebar.list
            targetList.reload(animated: false)
            targetList.layoutSubtreeIfNeeded()

            let newTab = try #require(targetList.debugRows().first { $0.0 == "newtab" }?.1)
            let targetWindow = try #require(target.window)
            let inTabs = NSPoint(x: newTab.midX, y: newTab.maxY + 4)
            let screen = targetWindow.convertPoint(toScreen: NSPoint(x: inTabs.x, y: targetWindow.frame.height - inTabs.y))
            _ = sourceGrid.onDragMove?(f, screen)
            #expect(targetList.externalDropTarget?.section == .tabs, "the target resolves the Tabs section")
            _ = sourceGrid.onDrop?(f, screen)
            target.sidebar.layoutSubtreeIfNeeded()

            #expect(targetList.debugRows().contains { $0.0 == "tab:F" }, "the pinned tile is a regular tab there")
            #expect(!targetList.debugRows().contains { $0.0 == "pin:F" }, "it is not a pin there")
        }
    }
}

extension SidebarCardDragTests {
    /// A picked set of pinned rows into another window's Tabs section becomes regular tabs there, not pins.
    @Test func aPickedPinnedSetIntoAnotherWindowsTabsSectionBecomesTabs() throws {
        try withLibrary {
            let tree = try makeTree()
            let other = Library.shared.addSpace(name: "Other picked tabs").id
            let sourceManager = TabManager(spaceID: tree.space)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = BrowserWindowController(tabManager: sourceManager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
            let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 950, y: 0, width: 900, height: 700))
            defer { source.window?.close(); target.window?.close() }
            source.window?.orderFront(nil)
            target.window?.orderFront(nil)
            let sourceList = source.sidebar.list
            let targetList = target.sidebar.list
            sourceList.reload(animated: false)
            targetList.reload(animated: false)
            sourceList.layoutSubtreeIfNeeded()
            targetList.layoutSubtreeIfNeeded()

            sourceList.mark(pins: [tree.a.id, tree.b.id])
            #expect(sourceList.marked.count == 2)

            let row = try #require(sourceList.bookmarkRow(tree.a.id) as? InteractiveView)
            let sourceWindow = try #require(source.window)
            let start = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: sourceWindow.windowNumber, context: nil, eventNumber: 0,
                                                       clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(row.onDragStart?(down) == true)

            // The empty Tabs section: the line under New Tab.
            let newTab = try #require(targetList.debugRows().first { $0.0 == "newtab" }?.1)
            let targetWindow = try #require(target.window)
            let inTabs = NSPoint(x: newTab.midX, y: newTab.maxY + 4)
            let screen = sourceWindow.convertPoint(fromScreen: targetWindow.convertPoint(toScreen: NSPoint(x: inTabs.x, y: targetWindow.frame.height - inTabs.y)))
            finger.move(to: screen)
            #expect(targetList.externalDropTarget?.section == .tabs, "the target resolves the Tabs section")
            finger.release(at: screen)
            target.sidebar.layoutSubtreeIfNeeded()

            #expect(targetList.debugRows().contains { $0.0 == "tab:A" }, "A is a regular tab there")
            #expect(targetList.debugRows().contains { $0.0 == "tab:B" }, "B is a regular tab there")
            #expect(!targetList.debugRows().contains { $0.0.hasPrefix("pin:") }, "nothing is pinned there")
            #expect(Library.shared.bookmark(tree.a.id) == nil && Library.shared.bookmark(tree.b.id) == nil, "both left Pinned")
        }
    }
}

extension SidebarCardDragTests {
    /// A pinned page from another window over the gap below a shut folder slides right inside it, as a drag in one
    /// window does. Before, the cross-window hover had no pick-up point and only offered the row's level.
    @Test func aPinnedPageFromAnotherWindowBelowAShutFolderSetsIn() throws {
        try withLibrary {
            let tree = try makeTree()
            Library.shared.setFolderOpen(tree.docs.id, false)
            let other = Library.shared.addSpace(name: "Other carrying page").id
            let carried = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/carried")!,
                                                                  title: "Carried", to: other))
            let manager = TabManager(spaceID: tree.space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.window?.orderFront(nil)
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let frames = rows(list)
            let docs = try #require(frames["folder:Docs"])
            let window = try #require(controller.window)
            let inside = screenPoint(NSPoint(x: SidebarListView.indent(depth: 2) + 2, y: docs.maxY - 1), in: window)
            let drop = try #require(list.externalHover(at: inside, allowsPinned: true, carrying: .bookmark(carried.id)))
            #expect(drop.folder == tree.docs.id, "sliding right goes inside the shut Docs")
            guard case .gap(_, _, let depth) = drop.place else {
                Issue.record("a gap, not \(drop.place)")
                return
            }
            #expect(depth == 2)
            let line = try #require(list.debugInsertionLineInWindow())
            #expect(abs(line.minX - (docs.minX + SidebarListView.folderIndent)) <= 1, "the short line is one step in")
        }
    }

    // MARK: The line above the carried copy

    /// Three tabs in a window laid out and on screen, with the first selected.
    private func withFlatTabs(_ body: (BrowserWindowController, [Tab]) throws -> Void) throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let tabs = (0..<3).map {
            Tab(url: URL(string: "https://example.com/drop-line/\($0)")!, title: "L\($0)", spaceID: space)
        }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = window(manager)
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.layoutSubtreeIfNeeded()
        try body(controller, tabs)
    }

    /// Carries the row named `title` to the gap above or below `anchor`, moved `dx` across. Returns the finger, held.
    private func hold(_ title: String, above: Bool, of anchor: String, dx: CGFloat = 0,
                      in controller: BrowserWindowController) throws -> (finger: TouchCarry, point: NSPoint) {
        let list = controller.sidebar.list
        let window = try #require(controller.window)
        let grabbed = try #require(rows(list)["tab:\(title)"])
        let row = try #require(rows(list)["tab:\(anchor)"])
        let y = above ? row.minY - 1 : row.maxY + 1
        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(list.debugBeginDrag("tab:\(title)"), "the row starts its drag")
        let point = NSPoint(x: grabbed.midX + dx, y: window.frame.height - y)
        finger.move(to: point)
        return (finger, point)
    }

    /// Carries the row named `title`, moved `dx` across and to the gap under the last tab.
    private func holdLine(_ title: String, dx: CGFloat = 0,
                          in controller: BrowserWindowController) throws -> (finger: TouchCarry, point: NSPoint) {
        try hold(title, above: false, of: "L2", dx: dx, in: controller)
    }

    /// A top-level line starts at the list's left edge, on screen as in the list.
    @Test func aTopLevelLineStartsAtTheListsLeftEdge() throws {
        try withFlatTabs { controller, _ in
            let list = controller.sidebar.list
            let window = try #require(controller.window)
            let held = try holdLine("L0", in: controller)
            defer { held.finger.cancel() }
            let inList = try #require(list.debugInsertionLine)
            #expect(inList.minX == 0, "a top-level line starts at the list's left edge")
            let line = try #require(list.lineScreenRect)
            let leftEdge = window.convertPoint(toScreen: list.convert(NSPoint.zero, to: nil)).x
            #expect(abs(line.minX - leftEdge) <= 1)
        }
    }

    /// A line set in a level keeps the list's own indent on screen, whatever the window's origin.
    @Test func aLineDeeperThanTheListStillShows() throws {
        try withFlatTabs { controller, _ in
            let list = controller.sidebar.list
            let window = try #require(controller.window)
            let held = try holdLine("L0", dx: SidebarListView.folderIndent, in: controller)
            defer { held.finger.cancel() }
            let inList = try #require(list.debugInsertionLine)
            #expect(inList.minX > 0, "the line is set in a level: \(inList)")
            let onScreen = window.convertToScreen(list.convert(inList, to: nil))
            let line = try #require(list.lineScreenRect)
            #expect(abs(line.minX - onScreen.minX) <= 1)
        }
    }

    /// The card's top sits at the cursor from the first frame, before any line shows.
    @Test func theCardTopSitsAtTheCursor() throws {
        try withFlatTabs { controller, _ in
            let list = controller.sidebar.list
            let window = try #require(controller.window)
            let row = try #require(rows(list)["tab:L0"])
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(list.debugBeginDrag("tab:L0"), "the row starts its drag")
            defer { finger.cancel() }
            let card = try #require(list.debugCarriedCardFrame)
            let pointer = window.convertPoint(toScreen: NSPoint(x: row.midX, y: window.frame.height - row.midY))
            #expect(abs(card.maxY - pointer.y) <= 2, "the card's top is at the cursor, card \(card) pointer \(pointer)")
        }
    }

    /// The line's left edge shows at the top level and one level in, with the card to its right.
    @Test func theLineLeftEdgeShowsAtEveryLevel() throws {
        try withFlatTabs { controller, _ in
            let list = controller.sidebar.list
            let top = try holdLine("L0", in: controller)
            let topLine = try #require(list.lineScreenRect, "the top-level line shows")
            let topCard = try #require(list.debugCarriedCardFrame)
            #expect(topCard.minX - topLine.minX >= 40, "top: card \(topCard) line \(topLine)")
            top.finger.cancel()
            let nested = try holdLine("L0", dx: SidebarListView.folderIndent, in: controller)
            defer { nested.finger.cancel() }
            let nestedLine = try #require(list.lineScreenRect, "the set-in line shows")
            let nestedCard = try #require(list.debugCarriedCardFrame)
            #expect(nestedCard.minX - nestedLine.minX >= 40, "nested: card \(nestedCard) line \(nestedLine)")
        }
    }

    /// The lead never changes as the line moves, so the card moves at the pointer's own step with no side switch.
    @Test func theLeadNeverChangesDuringTheDrag() throws {
        try withFlatTabs { controller, _ in
            let list = controller.sidebar.list
            let window = try #require(controller.window)
            let held = try holdLine("L0", in: controller)
            defer { held.finger.cancel() }
            let first = try #require(list.debugLead)
            let before = try #require(list.debugCarriedCardFrame)
            let aboveL1 = try #require(rows(list)["tab:L1"])
            let point = NSPoint(x: aboveL1.midX, y: window.frame.height - (aboveL1.maxY + 1))
            held.finger.move(to: point)
            let second = try #require(list.debugLead)
            #expect(abs(second - first) <= 0.5, "the lead stays put, was \(first) now \(second)")
            let pointer = window.convertPoint(toScreen: point)
            let after = try #require(list.debugCarriedCardFrame)
            let moved = window.convertPoint(toScreen: held.point).y - pointer.y
            #expect(abs((before.midY - after.midY) - moved) <= 1, "the card moved with the pointer")
        }
    }

}


extension SidebarCardDragTests {
    /// Two windows side by side, far enough apart that a point over one is not over the other.
    private func crossWindow(_ manager: TabManager, at x: CGFloat) -> BrowserWindowController {
        let frame = NSRect(x: x, y: 0, width: 700, height: 700)
        let controller = BrowserWindowController(tabManager: manager, frame: frame)
        controller.window?.setFrame(frame, display: false)
        controller.window?.orderFront(nil)
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.layoutSubtreeIfNeeded()
        return controller
    }

    private func middleOf(_ view: NSView, in window: NSWindow) -> NSPoint {
        window.convertPoint(toScreen: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))
    }

    private func profileSheets(_ controller: BrowserWindowController) -> [ConfirmSheet] {
        controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
    }

    private func tabRowName(_ list: SidebarListView) -> String? {
        rows(list).keys.first { $0.hasPrefix("tab:") }
    }

    /// A favorite card dragged to another profile's Favorites becomes that profile's favorite, where the card was.
    @Test func aFavoriteCardMovesToAnotherWindowsFavorites() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.addProfile(name: "Other favorites")
            let other = Library.shared.addSpace(name: "Other favorites space", profile: profile.id).id
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/fav")!, title: "Fav",
                                                      in: Library.shared.profileID(ofSpace: personal))
            let targetFav = Library.shared.addFavorite(url: URL(string: "https://example.com/target")!, title: "Target", in: profile.id)
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = crossWindow(sourceManager, at: 0)
            let target = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); target.window?.close() }
            loadPage(favorite, in: sourceManager)
            let tile = try #require(target.sidebar.favorites.tile(for: targetFav.id))
            let point = middleOf(tile, in: try #require(target.window))
            _ = source.sidebar.favorites.onDragMove?(favorite, point)
            #expect(target.sidebar.favorites.isDropTarget, "the target grid takes the card")
            _ = source.sidebar.favorites.onDrop?(favorite, point)
            let shown = profileSheets(target)
            #expect(shown.count == 1, "one profile question, got \(shown.count)")
            shown.first?.debugConfirm()
            #expect(Library.shared.favorites(in: profile.id).contains { $0.id == favorite.id }, "the favorite is the other profile's now")
            #expect(target.sidebar.favorites.tileIDs.contains(favorite.id), "its card is in the other grid")
        }
    }

    /// A tab that crosses another window's empty favorite slot and is let go among its tabs leaves no placeholder.
    @Test func aTabDroppedInAnotherWindowsTabsLeavesNoFavoritePlaceholder() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let other = Library.shared.addSpace(name: "Other empty favorites").id
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            _ = try #require(sourceManager.newTab(url: URL(string: "https://example.com/one")!, spaceID: personal, select: false))
            let existing = try #require(targetManager.newTab(url: URL(string: "https://example.com/existing")!, spaceID: other, select: false))
            let source = crossWindow(sourceManager, at: 0)
            let target = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); target.window?.close() }
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            target.sidebar.list.reload(animated: false)
            target.sidebar.list.layoutSubtreeIfNeeded()
            let favorites = target.sidebar.favorites
            favorites.layoutSubtreeIfNeeded()
            let slot = middleOf(favorites, in: try #require(target.window))
            let targetRow = try #require(target.sidebar.list.tabRow(existing.id))
            let tabs = middleOf(targetRow, in: try #require(target.window))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            let name = try #require(tabRowName(source.sidebar.list))
            #expect(source.sidebar.list.debugBeginDrag(name))
            finger.move(to: try #require(source.window).convertPoint(fromScreen: slot))
            finger.release(at: try #require(source.window).convertPoint(fromScreen: tabs))
            #expect(!favorites.isDropTarget, "the grid is not left lit")
        }
    }

    /// A pinned tile to another profile's pinned tiles asks the profile question once.
    @Test func aPinnedTileAcrossProfilesAsksOneProfileQuestion() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.addProfile(name: "Tile other")
            let other = Library.shared.addSpace(name: "Tile other space", profile: profile.id).id
            let f = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/f")!, title: "F", to: personal))
            let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/g")!, title: "G", to: other))
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = crossWindow(sourceManager, at: 0)
            let target = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); target.window?.close() }
            loadPage(f, in: sourceManager)
            source.reloadPinnedTiles()
            target.reloadPinnedTiles()
            source.sidebar.layoutSubtreeIfNeeded()
            target.sidebar.layoutSubtreeIfNeeded()
            let tile = try #require(target.sidebar.pinnedTiles.tile(for: g.id))
            let frame = tile.convert(tile.bounds, to: nil)
            // The tile's leading edge is the gap before it, not its middle: this is a move, not a split.
            let point = try #require(target.window).convertPoint(toScreen: NSPoint(x: frame.minX + 2, y: frame.midY))
            _ = source.sidebar.pinnedTiles.onDragMove?(f, point)
            #expect(target.sidebar.pinnedTiles.isDropTarget, "the target tiles take it")
            _ = source.sidebar.pinnedTiles.onDrop?(f, point)
            let shown = profileSheets(target)
            #expect(shown.count == 1, "one profile question, got \(shown.count)")
            shown.first?.debugConfirm()
            #expect(profileSheets(target).allSatisfy { $0 === shown.first }, "no second question")
            #expect(Library.shared.spaceID(ofBookmark: f.id) == other, "F moved to the other space")
        }
    }

    /// A favourite card from this window onto a pinned tile offers the split and lands it as one, one undo.
    @Test func aFavoriteCardOntoASinglePinnedTileMakesASplitInItsOwnWindow() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.profileID(ofSpace: space)
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/fav-tile")!, title: "Fav", in: profile)
            let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/g-tile")!, title: "G", to: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            // Drag routing uses the frontmost browser at the screen point.
            let controller = crossWindow(manager, at: 0)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let tile = try #require(controller.sidebar.pinnedTiles.tile(for: g.id))
            let point = middleOf(tile, in: try #require(controller.window))
            try #require(SidebarListView.list(at: point)?.0 === controller)
            let grid = controller.sidebar.favorites
            _ = grid.onDragMove?(favorite, point)
            #expect(controller.sidebar.pinnedTiles.splitTarget?.id == g.id, "the tile offers the split")
            _ = grid.onDrop?(favorite, point)
            #expect(Library.shared.pinnedSplit(containing: g.id)?.ids.contains(favorite.id) == true,
                    "the favorite landed in the split")
            #expect(!Library.shared.isFavorite(favorite.id), "it was pinned into the space")
            controller.sidebarUndo.undo()
            #expect(Library.shared.isFavorite(favorite.id), "one undo puts the favorite back")
            #expect(Library.shared.pinnedSplit(containing: g.id)?.ids.contains(favorite.id) != true)
        }
    }

    /// A regular tab onto another window's pinned tile makes the split its ring offered.
    @Test func aTabOntoAnotherWindowsPinnedTileMakesASplit() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.addProfile(name: "Split tile other")
            let other = Library.shared.addSpace(name: "Split tile other space", profile: profile.id).id
            let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/g")!, title: "G", to: other))
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let tab = try #require(sourceManager.newTab(url: URL(string: "https://example.com/one")!, spaceID: personal, select: false))
            _ = tab.ensureWebView()
            _ = Library.shared.addFavorite(url: URL(string: "https://example.com/fav")!, title: "Fav", in: profile.id)
            let source = crossWindow(sourceManager, at: 0)
            let target = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); target.window?.close() }
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            target.reloadPinnedTiles()
            target.sidebar.layoutSubtreeIfNeeded()
            let tile = try #require(target.sidebar.pinnedTiles.tile(for: g.id))
            let point = middleOf(tile, in: try #require(target.window))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            let name = try #require(tabRowName(source.sidebar.list))
            #expect(source.sidebar.list.debugBeginDrag(name))
            finger.move(to: try #require(source.window).convertPoint(fromScreen: point))
            #expect(target.sidebar.pinnedTiles.splitTarget != nil, "the tile offers the split")
            finger.release(at: try #require(source.window).convertPoint(fromScreen: point))
            #expect(source.sidebar.list.marked.isEmpty, "the moved rows let their marks go")
            let shown = profileSheets(target)
            #expect(shown.count == 1, "one profile question, got \(shown.count)")
            shown.first?.debugConfirm()
            let bookmarkID = try #require(tab.bookmarkID)
            #expect(Library.shared.pinnedSplit(containing: g.id)?.ids.contains(bookmarkID) == true,
                    "the tab landed in the split")
        }
    }

    /// A pinned row inside a folder, let go on another window's pinned tile, moves there and splits with it.
    @Test func aPinnedRowOntoAnotherWindowsPinnedTileMovesAndSplits() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.addProfile(name: "Folder row other")
            let other = Library.shared.addSpace(name: "Folder row other space", profile: profile.id).id
            let a = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/a")!, title: "A", to: personal))
            _ = try #require(Library.shared.addFolder(named: "Work", with: [a.id], in: personal))
            let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/g")!, title: "G", to: other))
            _ = Library.shared.addFavorite(url: URL(string: "https://example.com/fav")!, title: "Fav", in: profile.id)
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = crossWindow(sourceManager, at: 0)
            let target = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); target.window?.close() }
            loadPage(a, in: sourceManager)
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            target.reloadPinnedTiles()
            target.sidebar.layoutSubtreeIfNeeded()
            let tile = try #require(target.sidebar.pinnedTiles.tile(for: g.id))
            let point = middleOf(tile, in: try #require(target.window))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(source.sidebar.list.debugBeginDrag("pin:A"))
            finger.move(to: try #require(source.window).convertPoint(fromScreen: point))
            #expect(target.sidebar.pinnedTiles.splitTarget != nil, "the tile offers the split")
            finger.release(at: try #require(source.window).convertPoint(fromScreen: point))
            let shown = profileSheets(target)
            #expect(shown.count == 1, "one profile question, got \(shown.count)")
            shown.first?.debugConfirm()
            #expect(Library.shared.spaceID(ofBookmark: a.id) == other, "A moved to the other space")
            #expect(Library.shared.pinnedSplit(containing: g.id)?.ids.contains(a.id) == true, "A landed in the split")
        }
    }

    /// A favorite card onto a single pinned tile offers the split and lands it as one.
    @Test func aFavoriteOntoASinglePinnedTileMakesASplit() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.addProfile(name: "Fav tile other")
            let other = Library.shared.addSpace(name: "Fav tile other space", profile: profile.id).id
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/fav")!, title: "Fav",
                                                      in: Library.shared.profileID(ofSpace: personal))
            let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/g")!, title: "G", to: other))
            _ = Library.shared.addFavorite(url: URL(string: "https://example.com/target")!, title: "Target", in: profile.id)
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = crossWindow(sourceManager, at: 0)
            let target = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); target.window?.close() }
            loadPage(favorite, in: sourceManager)
            target.reloadPinnedTiles()
            target.sidebar.layoutSubtreeIfNeeded()
            let tile = try #require(target.sidebar.pinnedTiles.tile(for: g.id))
            let point = middleOf(tile, in: try #require(target.window))
            _ = source.sidebar.favorites.onDragMove?(favorite, point)
            #expect(target.sidebar.pinnedTiles.splitTarget != nil, "the tile offers the split")
            _ = source.sidebar.favorites.onDrop?(favorite, point)
            let shown = profileSheets(target)
            #expect(shown.count == 1, "one profile question, got \(shown.count)")
            shown.first?.debugConfirm()
            #expect(Library.shared.pinnedSplit(containing: g.id)?.ids.contains(favorite.id) == true,
                    "the favorite landed in the split")
            #expect(!Library.shared.isFavorite(favorite.id), "the favorite was pinned into the space")
        }
    }
}

extension SidebarCardDragTests {
    /// A selected tab from the right window, dropped on the left window's Favorites. It becomes a favorite there.
    @Test func aTabFromTheRightWindowBecomesAFavoriteOnTheLeft() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.addProfile(name: "Right to left favorite")
            let other = Library.shared.addSpace(name: "Right to left source", profile: profile.id).id
            let targetProfile = Library.shared.profileID(ofSpace: personal)
            _ = Library.shared.addFavorite(url: URL(string: "https://example.com/target")!, title: "Target", in: targetProfile)
            let targetManager = TabManager(spaceID: personal)
            let sourceManager = TabManager(spaceID: other)
            defer { targetManager.invalidate(); sourceManager.invalidate() }
            let tab = try #require(sourceManager.newTab(url: URL(string: "https://example.com/x1")!,
                                                        spaceID: other, select: true))
            _ = tab.ensureWebView()
            let target = crossWindow(targetManager, at: 0)
            let source = crossWindow(sourceManager, at: 720)
            defer { target.window?.close(); source.window?.close() }
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            target.sidebar.layoutSubtreeIfNeeded()
            let favoriteTile = try #require(target.sidebar.favorites.tileIDs.first.flatMap { target.sidebar.favorites.tile(for: $0) })
            let targetPoint = middleOf(favoriteTile, in: try #require(target.window))
            let point = try #require(source.window).convertPoint(fromScreen: targetPoint)
            let finger = TouchCarry()
            TouchCarry.starting = finger
            let name = try #require(tabRowName(source.sidebar.list))
            #expect(source.sidebar.list.debugBeginDrag(name))
            finger.move(to: point)
            #expect(target.sidebar.favorites.isDropTarget, "the favorites grid takes the tab")
            finger.release(at: point)
            let shown = profileSheets(target)
            #expect(shown.count == 1, "one profile question, got \(shown.count)")
            shown.first?.debugConfirm()
            #expect(tab.bookmarkID.flatMap(Library.shared.isFavorite) == true, "the tab is a favorite")
            #expect(Library.shared.favorites(in: targetProfile).contains { $0.id == tab.bookmarkID })
            #expect(!targetManager.tabs(in: personal).contains { $0 === tab }, "not a regular tab")
        }
    }

    /// A selected tab from the right window, dropped on the left window's pinned tile. It becomes a tile there.
    @Test func aTabFromTheRightWindowBecomesATileOnTheLeft() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.addProfile(name: "Right to left tile")
            let other = Library.shared.addSpace(name: "Right to left tile source", profile: profile.id).id
            let targetProfile = Library.shared.profileID(ofSpace: personal)
            _ = Library.shared.addFavorite(url: URL(string: "https://example.com/fav")!, title: "Fav", in: targetProfile)
            let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/g")!, title: "G", to: personal))
            let targetManager = TabManager(spaceID: personal)
            let sourceManager = TabManager(spaceID: other)
            defer { targetManager.invalidate(); sourceManager.invalidate() }
            let tab = try #require(sourceManager.newTab(url: URL(string: "https://example.com/x1")!,
                                                        spaceID: other, select: true))
            _ = tab.ensureWebView()
            let target = crossWindow(targetManager, at: 0)
            let source = crossWindow(sourceManager, at: 720)
            defer { target.window?.close(); source.window?.close() }
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            target.reloadPinnedTiles()
            target.sidebar.layoutSubtreeIfNeeded()
            let tile = try #require(target.sidebar.pinnedTiles.tile(for: g.id))
            let targetPoint = middleOf(tile, in: try #require(target.window))
            let point = try #require(source.window).convertPoint(fromScreen: targetPoint)
            let finger = TouchCarry()
            TouchCarry.starting = finger
            let name = try #require(tabRowName(source.sidebar.list))
            #expect(source.sidebar.list.debugBeginDrag(name))
            finger.move(to: point)
            #expect(target.sidebar.pinnedTiles.isDropTarget, "the pinned tiles take the tab")
            finger.release(at: point)
            let shown = profileSheets(target)
            #expect(shown.count == 1, "one profile question, got \(shown.count)")
            shown.first?.debugConfirm()
            let bookmarkID = try #require(tab.bookmarkID)
            #expect(Library.shared.spaceID(ofBookmark: bookmarkID) == personal, "the tab is pinned in the target space")
            #expect(target.sidebar.pinnedTiles.tileIDs.contains(bookmarkID), "it is a tile there")
            #expect(!targetManager.tabs(in: personal).contains { $0 === tab }, "not a regular tab")
        }
    }
}

extension SidebarCardDragTests {
    /// A local file tab from the right window, dropped on the left window's Favorites. A local page is a page too.
    @Test func aFileTabFromTheRightWindowBecomesAFavoriteOnTheLeft() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.addProfile(name: "Right to left file favorite")
            let other = Library.shared.addSpace(name: "Right to left file source", profile: profile.id).id
            let targetProfile = Library.shared.profileID(ofSpace: personal)
            _ = Library.shared.addFavorite(url: URL(string: "https://example.com/target")!, title: "Target", in: targetProfile)
            let page = FileManager.default.temporaryDirectory.appendingPathComponent("zz-right-left-x1.html")
            try "<!doctype html><html><head><title>X1</title></head><body>X1</body></html>".write(to: page, atomically: true, encoding: .utf8)
            defer { try? FileManager.default.removeItem(at: page) }
            let targetManager = TabManager(spaceID: personal)
            let sourceManager = TabManager(spaceID: other)
            defer { targetManager.invalidate(); sourceManager.invalidate() }
            let tab = try #require(sourceManager.newTab(url: page, spaceID: other, select: true))
            _ = tab.ensureWebView()
            #expect(tab.url?.isFileURL == true)
            let target = crossWindow(targetManager, at: 0)
            let source = crossWindow(sourceManager, at: 720)
            defer { target.window?.close(); source.window?.close() }
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            target.sidebar.layoutSubtreeIfNeeded()
            let favoriteTile = try #require(target.sidebar.favorites.tileIDs.first.flatMap { target.sidebar.favorites.tile(for: $0) })
            let targetPoint = middleOf(favoriteTile, in: try #require(target.window))
            let point = try #require(source.window).convertPoint(fromScreen: targetPoint)
            let finger = TouchCarry()
            TouchCarry.starting = finger
            let name = try #require(tabRowName(source.sidebar.list))
            #expect(source.sidebar.list.debugBeginDrag(name))
            finger.move(to: point)
            #expect(target.sidebar.favorites.isDropTarget, "the favorites grid takes the tab")
            finger.release(at: point)
            let shown = profileSheets(target)
            #expect(shown.count == 1, "one profile question, got \(shown.count)")
            shown.first?.debugConfirm()
            #expect(tab.bookmarkID.flatMap(Library.shared.isFavorite) == true, "the file tab is a favorite")
            #expect(!targetManager.tabs(in: personal).contains { $0 === tab }, "not a regular tab")
        }
    }
}

extension SidebarCardDragTests {
    /// A panel in front of the target, as the drag's carried copy is, must not hide the window behind it.
    @Test func aPanelBeforeTheTargetDoesNotHideIt() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = crossWindow(manager, at: 0)
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        controller.sidebar.layoutSubtreeIfNeeded()
        let window = try #require(controller.window)
        let screen = window.convertPoint(toScreen: controller.sidebar.list.convert(NSPoint(x: 60, y: 60), to: nil))
        let panel = NSPanel(contentRect: NSRect(x: screen.x - 20, y: screen.y - 20, width: 40, height: 40),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .red
        panel.contentView = NSView()
        panel.level = .floating
        panel.ignoresMouseEvents = true
        panel.orderFront(nil)
        defer { panel.orderOut(nil) }
        #expect(SidebarListView.list(at: screen, in: [panel, window])?.0 === controller)
    }
}

extension SidebarCardDragTests {
    /// The target's shape in the report: a folder at the top and tiles beside it. The source page is filed in another
    /// window's folder.
    private struct TileTarget {
        let space: UUID
        let a: Bookmark, b: Bookmark, f: Bookmark, g: Bookmark
        let work: BookmarkFolder
    }

    private func makeTileTarget() throws -> TileTarget {
        let space = Library.shared.spaces[0].id
        func page(_ title: String) throws -> Bookmark {
            try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tiles/\(title)")!, title: title, to: space))
        }
        let a = try page("A"), b = try page("B"), f = try page("F"), g = try page("G")
        let work = try #require(Library.shared.addFolder(named: "Work", with: [a.id, b.id], in: space))
        return TileTarget(space: space, a: a, b: b, f: f, g: g, work: work)
    }

    private func makeAwayPage(in space: UUID, _ title: String) throws -> Bookmark {
        try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/away/\(title)")!, title: title, to: space))
    }

    /// The point at the leading edge of a tile, in screen points.
    private func leadingEdge(of tile: NSView, in window: NSWindow) -> NSPoint {
        window.convertPoint(toScreen: tile.convert(NSPoint(x: 2, y: tile.bounds.midY), to: nil))
    }

    /// The point at the lower right of a tile's row, after it, in screen points.
    private func lowerEdge(of tile: NSView, in window: NSWindow) -> NSPoint {
        window.convertPoint(toScreen: tile.convert(NSPoint(x: tile.bounds.maxX - 2, y: tile.bounds.maxY - 1), to: nil))
    }

    /// P1 from Other's Away folder, dropped at the gap before the second tile: it must become a tile at that slot.
    @Test func aPinnedPageFromAFolderLandsAtTheTileSlot() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let target = try makeTileTarget()
            let other = Library.shared.addSpace(name: "Other away").id
            let p1 = try makeAwayPage(in: other, "P1"), p2 = try makeAwayPage(in: other, "P2")
            _ = try #require(Library.shared.addFolder(named: "Away", with: [p1.id, p2.id], in: other))
            let sourceManager = TabManager(spaceID: other)
            let targetManager = TabManager(spaceID: target.space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = crossWindow(sourceManager, at: 0)
            let targetWindow = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); targetWindow.window?.close() }
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            targetWindow.reloadPinnedTiles()
            targetWindow.sidebar.layoutSubtreeIfNeeded()
            let grid = targetWindow.sidebar.pinnedTiles
            let second = try #require(grid.tile(for: target.g.id))
            let point = try #require(source.window).convertPoint(fromScreen: leadingEdge(of: second, in: try #require(targetWindow.window)))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(source.sidebar.list.debugBeginDrag("pin:P1"))
            finger.move(to: point)
            #expect(grid.isDropTarget, "the tile row takes the point at the gap")
            #expect(grid.dropIndex == 1)
            finger.release(at: point)
            targetWindow.sidebar.layoutSubtreeIfNeeded()
            #expect(Library.shared.spaceID(ofBookmark: p1.id) == target.space, "P1 moved to the target space")
            #expect(Library.shared.folderID(containing: p1.id) == nil, "P1 is in no folder")
            #expect(grid.tileIDs == [target.f.id, p1.id, target.g.id], "P1 is the tile at the gap, got \(grid.tileIDs)")
            #expect(Library.shared.folder(target.work.id)?.bookmarkIDs == [target.a.id, target.b.id], "Work keeps its pages")
        }
    }

    /// P2 dropped at the lower edge of the last tile still lands at the end of the tile row.
    @Test func aPinnedPageDroppedAtTheBottomOfTheTileRowStaysATile() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let target = try makeTileTarget()
            let other = Library.shared.addSpace(name: "Other bottom").id
            let p2 = try makeAwayPage(in: other, "P2")
            _ = try #require(Library.shared.addFolder(named: "Away", with: [p2.id], in: other))
            let sourceManager = TabManager(spaceID: other)
            let targetManager = TabManager(spaceID: target.space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = crossWindow(sourceManager, at: 0)
            let targetWindow = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); targetWindow.window?.close() }
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            targetWindow.reloadPinnedTiles()
            targetWindow.sidebar.layoutSubtreeIfNeeded()
            let grid = targetWindow.sidebar.pinnedTiles
            let last = try #require(grid.tile(for: target.g.id))
            let point = try #require(source.window).convertPoint(fromScreen: lowerEdge(of: last, in: try #require(targetWindow.window)))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(source.sidebar.list.debugBeginDrag("pin:P2"))
            finger.move(to: point)
            #expect(grid.isDropTarget)
            #expect(grid.dropIndex == 2)
            finger.release(at: point)
            targetWindow.sidebar.layoutSubtreeIfNeeded()
            #expect(Library.shared.spaceID(ofBookmark: p2.id) == target.space)
            #expect(Library.shared.folderID(containing: p2.id) == nil)
            #expect(grid.tileIDs == [target.f.id, target.g.id, p2.id], "P2 stays a tile at the end, got \(grid.tileIDs)")
        }
    }

    /// P3 dropped just below the tiles and above the space name still lands at the end of the tile row.
    @Test func aPinnedPageDroppedInTheGapBelowTheTilesStaysATile() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let target = try makeTileTarget()
            let other = Library.shared.addSpace(name: "Other below").id
            let p3 = try makeAwayPage(in: other, "P3")
            _ = try #require(Library.shared.addFolder(named: "Away", with: [p3.id], in: other))
            let sourceManager = TabManager(spaceID: other)
            let targetManager = TabManager(spaceID: target.space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = crossWindow(sourceManager, at: 0)
            let targetWindow = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); targetWindow.window?.close() }
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            targetWindow.reloadPinnedTiles()
            targetWindow.sidebar.layoutSubtreeIfNeeded()
            let grid = targetWindow.sidebar.pinnedTiles
            let window = try #require(targetWindow.window)
            let gridFrame = grid.convert(grid.bounds, to: nil)
            // In the gap between the tiles and the space's name.
            let lastTile = try #require(grid.tile(for: target.g.id))
            let x = lastTile.convert(NSPoint(x: lastTile.bounds.maxX - 2, y: 0), to: nil).x
            let name = try #require(targetWindow.sidebar.list.headerView)
            let nameTop = name.convert(name.bounds, to: nil).maxY
            let point = try #require(source.window).convertPoint(fromScreen: window.convertPoint(toScreen: NSPoint(x: x, y: (gridFrame.minY + nameTop) / 2)))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(source.sidebar.list.debugBeginDrag("pin:P3"))
            finger.move(to: point)
            #expect(grid.isDropTarget, "the band reaches below the last tile")
            #expect(grid.dropIndex == 2)
            finger.release(at: point)
            targetWindow.sidebar.layoutSubtreeIfNeeded()
            #expect(Library.shared.spaceID(ofBookmark: p3.id) == target.space)
            #expect(Library.shared.folderID(containing: p3.id) == nil, "P3 is in no folder")
            #expect(grid.tileIDs == [target.f.id, target.g.id, p3.id], "P3 stays a tile at the end, got \(grid.tileIDs)")
        }
    }
}

extension SidebarCardDragTests {
    /// A screen point below the tiles' last row, in the gap above the space's name.
    private func pointBelowTiles(_ controller: BrowserWindowController, after lastID: UUID) throws -> NSPoint {
        let grid = controller.sidebar.pinnedTiles
        let gridFrame = grid.convert(grid.bounds, to: nil)
        let name = try #require(controller.sidebar.list.headerView)
        let nameTop = name.convert(name.bounds, to: nil).maxY
        let last = try #require(grid.tile(for: lastID))
        let x = last.convert(NSPoint(x: last.bounds.maxX - 2, y: 0), to: nil).x
        return try #require(controller.window).convertPoint(toScreen: NSPoint(x: x, y: (gridFrame.minY + nameTop) / 2))
    }

    /// A regular tab dropped at the tile row's end becomes a top-level tile there, not a row in a folder.
    @Test func aTabAtATileSlotLandsAtTheTopLevel() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let target = try makeTileTarget()
            let other = Library.shared.addSpace(name: "Other tab to tiles").id
            let sourceManager = TabManager(spaceID: other)
            let targetManager = TabManager(spaceID: target.space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let tab = sourceManager.newTab(url: URL(string: "https://example.com/tab-to-tiles")!,
                                           spaceID: other, select: false)
            let source = crossWindow(sourceManager, at: 0)
            let targetWindow = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); targetWindow.window?.close() }
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            targetWindow.reloadPinnedTiles()
            targetWindow.sidebar.layoutSubtreeIfNeeded()
            let grid = targetWindow.sidebar.pinnedTiles
            let point = try #require(source.window).convertPoint(fromScreen: try pointBelowTiles(targetWindow, after: target.g.id))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            let name = try #require(tabRowName(source.sidebar.list))
            #expect(source.sidebar.list.debugBeginDrag(name))
            finger.move(to: point)
            #expect(grid.isDropTarget, "the tile row takes the tab")
            finger.release(at: point)
            targetWindow.sidebar.layoutSubtreeIfNeeded()
            let bookmarkID = try #require(tab.bookmarkID)
            #expect(Library.shared.spaceID(ofBookmark: bookmarkID) == target.space)
            #expect(Library.shared.folderID(containing: bookmarkID) == nil, "the tab is in no folder")
            #expect(grid.tileIDs == [target.f.id, target.g.id, bookmarkID], "the tab is a tile at the end, got \(grid.tileIDs)")
            #expect(Library.shared.folder(target.work.id)?.bookmarkIDs == [target.a.id, target.b.id], "Work keeps its pages")
        }
    }

    /// A favorite dropped at the tile row's end becomes a top-level tile there and leaves Favorites.
    @Test func aFavoriteAtATileSlotLandsAtTheTopLevel() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let target = try makeTileTarget()
            let profile = Library.shared.profileID(ofSpace: target.space)
            let other = Library.shared.addSpace(name: "Other favorite to tiles").id
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/favorite-to-tiles")!,
                                                      title: "Fav", in: profile)
            let sourceManager = TabManager(spaceID: other)
            let targetManager = TabManager(spaceID: target.space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = crossWindow(sourceManager, at: 0)
            let targetWindow = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); targetWindow.window?.close() }
            targetWindow.reloadPinnedTiles()
            targetWindow.sidebar.layoutSubtreeIfNeeded()
            let grid = targetWindow.sidebar.pinnedTiles
            let point = try pointBelowTiles(targetWindow, after: target.g.id)
            _ = source.sidebar.favorites.onDragMove?(favorite, point)
            #expect(grid.isDropTarget, "the tile row takes the favorite")
            _ = source.sidebar.favorites.onDrop?(favorite, point)
            targetWindow.sidebar.layoutSubtreeIfNeeded()
            #expect(!Library.shared.isFavorite(favorite.id), "the favorite left Favorites")
            #expect(Library.shared.spaceID(ofBookmark: favorite.id) == target.space)
            #expect(Library.shared.folderID(containing: favorite.id) == nil, "the favorite is in no folder")
            #expect(grid.tileIDs == [target.f.id, target.g.id, favorite.id], "the favorite is a tile at the end, got \(grid.tileIDs)")
            #expect(Library.shared.folder(target.work.id)?.bookmarkIDs == [target.a.id, target.b.id], "Work keeps its pages")
        }
    }

    /// The slot after the last tile is the end of the tile row, not the end of every pinned page.
    @Test func aTileSlotAfterTheLastTileIsTheTileRowEnd() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            // The folder's pages come after the tiles in the page order.
            let f = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/end/F")!, title: "F", to: space))
            let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/end/G")!, title: "G", to: space))
            let a = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/end/A")!, title: "A", to: space))
            let b = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/end/B")!, title: "B", to: space))
            let work = try #require(Library.shared.addFolder(named: "Work", with: [a.id, b.id], in: space))
            let other = Library.shared.addSpace(name: "Other tile end").id
            let x = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/end/X")!, title: "X", to: other))
            let sourceManager = TabManager(spaceID: other)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = crossWindow(sourceManager, at: 0)
            let target = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); target.window?.close() }
            target.reloadPinnedTiles()
            target.sidebar.layoutSubtreeIfNeeded()
            let grid = target.sidebar.pinnedTiles
            let screen = try pointBelowTiles(target, after: g.id)
            let local = try #require(target.window).convertPoint(fromScreen: screen)
            #expect(target.dragOverPinnedTiles(at: local, carrying: nil))
            #expect(grid.dropIndex == 2)
            _ = target.takePinned(x.id, from: source, at: screen)
            target.sidebar.layoutSubtreeIfNeeded()
            #expect(Library.shared.spaceID(ofBookmark: x.id) == space)
            #expect(Library.shared.folderID(containing: x.id) == nil)
            #expect(grid.tileIDs == [f.id, g.id, x.id], "the page is the last tile, got \(grid.tileIDs)")
            // End of the tile row, before the folder's pages, not the end of every pinned page.
            #expect(Library.shared.bookmarks(in: space).map(\.id) == [f.id, g.id, x.id, a.id, b.id])
            #expect(Library.shared.folder(work.id)?.bookmarkIDs == [a.id, b.id])
        }
    }

    /// The band belongs to the whole visual tile row, and stops at the space's name.
    @Test func theTileBandReachesTheSpaceName() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let target = try makeTileTarget()
            let manager = TabManager(spaceID: target.space)
            defer { manager.invalidate() }
            let controller = crossWindow(manager, at: 0)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.pinnedTiles
            let gridFrame = grid.convert(grid.bounds, to: nil)
            let name = try #require(controller.sidebar.list.headerView)
            let nameFrame = name.convert(name.bounds, to: nil)
            #expect(nameFrame.maxY < gridFrame.minY, "there is a gap between the tiles and the name")
            #expect(controller.dragOverPinnedTiles(at: NSPoint(x: gridFrame.midX,
                                                               y: (gridFrame.minY + nameFrame.maxY) / 2),
                                                   carrying: nil),
                    "the gap below the tiles is the tile row")
            #expect(!controller.dragOverPinnedTiles(at: NSPoint(x: nameFrame.midX, y: nameFrame.midY), carrying: nil),
                    "the name strip is not the tile row")
            #expect(!grid.isDropTarget)
        }
    }

    /// The space's name is still the top of Pinned, not a tile.
    @Test func theSpaceNameStillTakesADropAtTheTopOfPinned() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let target = try makeTileTarget()
            let other = Library.shared.addSpace(name: "Other name strip").id
            let carried = try makeAwayPage(in: other, "Carried")
            let manager = TabManager(spaceID: target.space)
            defer { manager.invalidate() }
            let controller = crossWindow(manager, at: 0)
            defer { controller.window?.close() }
            controller.reloadPinnedTiles()
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.layoutSubtreeIfNeeded()
            let name = try #require(controller.sidebar.list.headerView)
            let nameFrame = name.convert(name.bounds, to: nil)
            let screen = try #require(controller.window).convertPoint(toScreen: NSPoint(x: nameFrame.midX, y: nameFrame.midY))
            let drop = try #require(controller.sidebar.list.externalHover(at: screen, allowsPinned: true,
                                                                          carrying: .bookmark(carried.id)))
            #expect(drop.section == .bookmarks)
            #expect(drop.folder == nil)
            #expect(drop.index == 0, "the name is the top of Pinned")
        }
    }
}


extension SidebarCardDragTests {
    /// A pinned page inside a folder, from another window's profile, dropped on the middle of the second tile in the
    /// target's tile row, makes a split there.
    @Test func aPinnedRowFromAFolderSplitsAnotherWindowsSecondTile() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let personal = Library.shared.spaces[0].id
            let a = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/split/a")!, title: "A", to: personal))
            let b = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/split/b")!, title: "B", to: personal))
            _ = try #require(Library.shared.addFolder(named: "Docs", with: [a.id, b.id], in: personal))
            let profile = Library.shared.addProfile(name: "Split second tile")
            let other = Library.shared.addSpace(name: "Split second tile space", profile: profile.id).id
            _ = Library.shared.addFavorite(url: URL(string: "https://example.com/split/fav")!, title: "Fav", in: profile.id)
            let live = try (1...10).map { n in
                try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/split/live/\(n)")!,
                                                         title: "Live \(n)", to: other))
            }
            _ = try #require(Library.shared.addFolder(named: "Daring Fireball", with: live.map(\.id), in: other))
            let q1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/split/q1")!, title: "Q1", to: other))
            let q2 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/split/q2")!, title: "Q2", to: other))
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = crossWindow(sourceManager, at: 0)
            let target = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); target.window?.close() }
            loadPage(b, in: sourceManager)
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            target.reloadPinnedTiles()
            target.sidebar.layoutSubtreeIfNeeded()
            #expect(target.sidebar.pinnedTiles.tileIDs.count == 2)
            let tile = try #require(target.sidebar.pinnedTiles.tile(for: q2.id))
            let point = middleOf(tile, in: try #require(target.window))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(source.sidebar.list.debugBeginDrag("pin:B"))
            // The pointer passes over the target's pinned rows before it reaches the tiles, so the grid keeps a
            // stale gap slot. The split must still name the tile under the pointer.
            let liveRow = try #require(target.sidebar.list.bookmarkRow(live[0].id))
            finger.move(to: try #require(source.window).convertPoint(fromScreen: middleOf(liveRow, in: try #require(target.window))))
            finger.move(to: try #require(source.window).convertPoint(fromScreen: point))
            #expect(target.sidebar.pinnedTiles.splitTarget?.id == q2.id, "the second tile offers the split")
            finger.release(at: try #require(source.window).convertPoint(fromScreen: point))
            let shown = profileSheets(target)
            #expect(shown.count == 1, "one profile question, got \(shown.count)")
            shown.first?.debugConfirm()
            #expect(Library.shared.spaceID(ofBookmark: b.id) == other, "B moved to the other space")
            #expect(Library.shared.pinnedSplit(containing: q2.id)?.ids.contains(b.id) == true,
                    "B joined the second tile's split")
            #expect(target.sidebar.pinnedTiles.tileIDs.count == 2, "the split stays one tile at Q2")
            #expect(target.sidebar.pinnedTiles.tileIDs.contains(q1.id))
            #expect(target.sidebar.pinnedTiles.tileIDs.contains { $0 == q2.id || $0 == b.id },
                    "the split's tile is at Q2's place")
        }
    }
}


extension SidebarCardDragTests {
    /// Three picked pinned pages dragged to another profile's Favorites become three favorites, not one.
    @Test func aPickedPinnedSetMakesEveryFavoriteInAnotherWindow() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let a = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/picked/a")!, title: "A", to: personal))
            let b = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/picked/b")!, title: "B", to: personal))
            let c = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/picked/c")!, title: "C", to: personal))
            let profile = Library.shared.addProfile(name: "Picked favorites")
            let other = Library.shared.addSpace(name: "Picked favorites space", profile: profile.id).id
            let targetFav = Library.shared.addFavorite(url: URL(string: "https://example.com/picked/target")!,
                                                       title: "Target", in: profile.id)
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let source = crossWindow(sourceManager, at: 0)
            let target = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); target.window?.close() }
            loadPage(a, in: sourceManager)
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            target.sidebar.favorites.layoutSubtreeIfNeeded()
            source.sidebar.list.mark(pins: [a.id, b.id, c.id])
            #expect(source.sidebar.list.marked.count == 3)
            let tile = try #require(target.sidebar.favorites.tile(for: targetFav.id))
            let point = try #require(source.window).convertPoint(fromScreen: leadingEdge(of: tile, in: try #require(target.window)))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(source.sidebar.list.debugBeginDrag("pin:A"))
            finger.move(to: point)
            #expect(target.sidebar.favorites.isDropTarget, "the target favorites take the set")
            finger.release(at: point)
            let shown = profileSheets(target)
            #expect(shown.count == 1, "one profile question, got \(shown.count)")
            shown.first?.debugConfirm()
            let favorites = Library.shared.favorites(in: profile.id).map(\.id)
            #expect(favorites.contains(a.id))
            #expect(favorites.contains(b.id))
            #expect(favorites.contains(c.id))
            #expect(target.sidebar.favorites.tileIDs.contains(a.id))
            #expect(target.sidebar.favorites.tileIDs.contains(b.id))
            #expect(target.sidebar.favorites.tileIDs.contains(c.id))
        }
    }
}


extension SidebarCardDragTests {
    /// A tab with tabs nested under it moves to another window with the whole hierarchy, not alone.
    @Test func aNestedTabMovesWithItsWholeHierarchyToAnotherWindow() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let other = Library.shared.addSpace(name: "Nested target").id
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            // New tabs go in at the top, so make them in reverse: the list ends K, N1, N2, then Keep. Keep holds
            // the source window open, so undo comes back to the same list.
            let keep = sourceManager.newTab(url: URL(string: "https://keep.example/")!, spaceID: personal, select: false)
            _ = keep
            let n2 = sourceManager.newTab(url: URL(string: "https://n2.example/")!, spaceID: personal, select: false)
            let n1 = sourceManager.newTab(url: URL(string: "https://n1.example/")!, spaceID: personal, select: false)
            let k = sourceManager.newTab(url: URL(string: "https://k.example/")!, spaceID: personal, select: false)
            n1.parentID = k.id
            n2.parentID = n1.id
            sourceManager.structureChanged()
            #expect(sourceManager.nestedTabs(under: k).count == 2)
            let existing = targetManager.newTab(url: URL(string: "https://example.com/nest/target")!, spaceID: other, select: false)
            let source = crossWindow(sourceManager, at: 0)
            let target = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); target.window?.close() }
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            target.sidebar.list.reload(animated: false)
            target.sidebar.list.layoutSubtreeIfNeeded()
            let row = try #require(target.sidebar.list.tabRow(existing.id))
            let point = try #require(source.window).convertPoint(fromScreen: middleOf(row, in: try #require(target.window)))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(source.sidebar.list.debugBeginDrag(k.displayTitle))
            finger.move(to: point)
            finger.release(at: point)
            target.sidebar.list.layoutSubtreeIfNeeded()
            let moved = targetManager.tabs(in: other)
            #expect(moved.contains { $0 === k })
            #expect(moved.contains { $0 === n1 })
            #expect(moved.contains { $0 === n2 })
            #expect(targetManager.tab(with: n1.id)?.parentID == k.id, "N1 stays under K")
            #expect(targetManager.tab(with: n2.id)?.parentID == n1.id, "N2 stays under N1")
            #expect(!sourceManager.tabs(in: personal).contains { $0 === k })
            #expect(target.sidebarUndo.canUndo)
            target.sidebarUndo.undo()
            // The source window is still open, so the run comes back to it.
            #expect(sourceManager.tab(with: k.id) === k)
            #expect(sourceManager.tab(with: n1.id)?.parentID == k.id, "undo puts N1 back under K")
            #expect(sourceManager.tab(with: n2.id)?.parentID == n1.id, "undo puts N2 back under N1")
        }
    }
}


extension SidebarCardDragTests {
    /// Two parents with every child picked move to another window with both hierarchies intact.
    @Test func pickedNestedTabsMoveWithEveryHierarchy() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let other = Library.shared.addSpace(name: "Picked nested target").id
            let sourceManager = TabManager(spaceID: personal)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            _ = sourceManager.newTab(url: URL(string: "https://keep.example/")!, spaceID: personal, select: false)
            let n4 = sourceManager.newTab(url: URL(string: "https://n4.example/")!, spaceID: personal, select: false)
            let n3 = sourceManager.newTab(url: URL(string: "https://n3.example/")!, spaceID: personal, select: false)
            let l = sourceManager.newTab(url: URL(string: "https://l.example/")!, spaceID: personal, select: false)
            let n2 = sourceManager.newTab(url: URL(string: "https://n2.example/")!, spaceID: personal, select: false)
            let n1 = sourceManager.newTab(url: URL(string: "https://n1.example/")!, spaceID: personal, select: false)
            let k = sourceManager.newTab(url: URL(string: "https://k.example/")!, spaceID: personal, select: false)
            n1.parentID = k.id
            n2.parentID = n1.id
            n3.parentID = l.id
            n4.parentID = n3.id
            sourceManager.structureChanged()
            let existing = targetManager.newTab(url: URL(string: "https://target.example/")!, spaceID: other, select: false)
            let source = crossWindow(sourceManager, at: 0)
            let target = crossWindow(targetManager, at: 720)
            defer { source.window?.close(); target.window?.close() }
            source.sidebar.list.reload(animated: false)
            source.sidebar.list.layoutSubtreeIfNeeded()
            target.sidebar.list.reload(animated: false)
            target.sidebar.list.layoutSubtreeIfNeeded()
            source.sidebar.list.mark(pages: [k, l, n1, n2, n3, n4])
            #expect(source.sidebar.list.marked.count == 6)
            let row = try #require(target.sidebar.list.tabRow(existing.id))
            let point = try #require(source.window).convertPoint(fromScreen: middleOf(row, in: try #require(target.window)))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(source.sidebar.list.debugBeginDrag(k.displayTitle))
            finger.move(to: point)
            finger.release(at: point)
            target.sidebar.list.layoutSubtreeIfNeeded()
            let moved = targetManager.tabs(in: other)
            for tab in [k, n1, n2, l, n3, n4] { #expect(moved.contains { $0 === tab }) }
            #expect(targetManager.tab(with: n1.id)?.parentID == k.id)
            #expect(targetManager.tab(with: n2.id)?.parentID == n1.id)
            #expect(targetManager.tab(with: n3.id)?.parentID == l.id)
            #expect(targetManager.tab(with: n4.id)?.parentID == n3.id)
        }
    }
}


extension SidebarCardDragTests {
    /// A source window with `titles` in list order, each tab's parent set by the pairs given, and a target window
    /// on another space with one tab to aim at. Both are drawn before `body` runs.
    private func nestedPair(_ titles: [String], parents: [Int: Int],
                            _ body: (BrowserWindowController, [Tab], BrowserWindowController, Tab) throws -> Void) throws {
        let personal = Library.shared.spaces[0].id
        let other = Library.shared.addSpace(name: "Nested pick target").id
        let sourceManager = TabManager(spaceID: personal)
        let targetManager = TabManager(spaceID: other)
        defer { sourceManager.invalidate(); targetManager.invalidate() }
        _ = sourceManager.newTab(url: URL(string: "https://keep.example/")!, spaceID: personal, select: false)
        // New tabs go in at the top, so make them in reverse: the list ends in `titles` order.
        let tabs: [Tab] = Array(titles.reversed().map {
            sourceManager.newTab(url: URL(string: "https://example.com/pick/\($0.lowercased())")!,
                                 spaceID: personal, select: false, title: $0)
        }.reversed())
        for (child, parent) in parents { tabs[child].parentID = tabs[parent].id }
        sourceManager.structureChanged()
        let existing = targetManager.newTab(url: URL(string: "https://example.com/pick/target")!, spaceID: other, select: false)
        let source = crossWindow(sourceManager, at: 0)
        let target = crossWindow(targetManager, at: 720)
        defer { source.window?.close(); target.window?.close() }
        source.sidebar.list.reload(animated: false)
        source.sidebar.list.layoutSubtreeIfNeeded()
        target.sidebar.list.reload(animated: false)
        target.sidebar.list.layoutSubtreeIfNeeded()
        try body(source, tabs, target, existing)
    }

    /// Carries the row named `title` from `source` and lets go on the row of `existing` in `target`.
    private func drag(_ title: String, from source: BrowserWindowController,
                      onto existing: Tab, in target: BrowserWindowController) throws {
        let row = try #require(target.sidebar.list.tabRow(existing.id))
        let point = try #require(source.window).convertPoint(fromScreen: middleOf(row, in: try #require(target.window)))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(source.sidebar.list.debugBeginDrag(title))
        finger.move(to: point)
        finger.release(at: point)
        target.sidebar.list.layoutSubtreeIfNeeded()
    }

    /// Every visible child is marked, and the whole run still crosses: a pick built row by row is still the run.
    @Test func aFullNestedPickMovesEveryChildAsBefore() throws {
        try withLibrary {
            try nestedPair(["P", "C", "G"], parents: [1: 0, 2: 1]) { source, tabs, target, existing in
                let targetManager = target.tabManager, sourceManager = source.tabManager
                source.sidebar.list.mark(pages: tabs)
                #expect(source.sidebar.list.marked.count == 3)
                try drag("P", from: source, onto: existing, in: target)
                let moved = targetManager.tabs(in: targetManager.currentSpaceID)
                for tab in tabs { #expect(moved.contains { $0 === tab }) }
                #expect(targetManager.tab(with: tabs[1].id)?.parentID == tabs[0].id)
                #expect(targetManager.tab(with: tabs[2].id)?.parentID == tabs[1].id)
                #expect(sourceManager.tabs(in: sourceManager.currentSpaceID).count == 1, "only the tab keeping the window open stays")
            }
        }
    }

    /// A parent and its last child picked: only those two cross. The children left behind stay, one level up, even
    /// a grandchild under the picked child.
    @Test func aPickedParentAndLastChildMoveOnlyThePickedSubsetToAnotherWindow() throws {
        try withLibrary {
            try nestedPair(["P", "A", "B", "C", "G"], parents: [1: 0, 2: 0, 3: 0, 4: 3]) { source, tabs, target, existing in
                let targetManager = target.tabManager, sourceManager = source.tabManager
                source.sidebar.list.mark(pages: [tabs[0], tabs[3]])
                #expect(source.sidebar.list.marked.count == 2)
                try drag("P", from: source, onto: existing, in: target)
                let space = targetManager.currentSpaceID
                let moved = targetManager.tabs(in: space)
                #expect(moved.contains { $0 === tabs[0] })
                #expect(moved.contains { $0 === tabs[3] }, "the picked child crosses with its parent")
                #expect(targetManager.tab(with: tabs[3].id)?.parentID == tabs[0].id, "it keeps its parent")
                #expect(!moved.contains { $0 === tabs[1] }, "an unmarked child stays behind")
                #expect(!moved.contains { $0 === tabs[2] }, "an unmarked child stays behind")
                #expect(!moved.contains { $0 === tabs[4] }, "the unmarked grandchild stays behind")
                let left = sourceManager.tabs(in: sourceManager.currentSpaceID)
                #expect(left.contains { $0 === tabs[1] }, "left: \(left.map(\.displayTitle))")
                #expect(left.contains { $0 === tabs[2] }, "left: \(left.map(\.displayTitle))")
                #expect(left.contains { $0 === tabs[4] }, "left: \(left.map(\.displayTitle))")
                #expect(sourceManager.tab(with: tabs[1].id)?.parentID == nil, "left behind, one level up")
                #expect(sourceManager.tab(with: tabs[2].id)?.parentID == nil, "left behind, one level up")
                #expect(sourceManager.tab(with: tabs[4].id)?.parentID == nil, "left behind, one level up")
            }
        }
    }

    /// The unmarked child of a moving parent stays in its old place and is no longer under a tab that has gone.
    @Test func anUnpickedNestedChildStaysBehindAndLosesItsParent() throws {
        try withLibrary {
            try nestedPair(["P", "B", "C"], parents: [1: 0, 2: 0]) { source, tabs, target, existing in
                let targetManager = target.tabManager, sourceManager = source.tabManager
                source.sidebar.list.mark(pages: [tabs[0], tabs[2]])
                try drag("P", from: source, onto: existing, in: target)
                let space = sourceManager.currentSpaceID
                let left = sourceManager.tabs(in: space)
                #expect(left.contains { $0 === tabs[1] })
                #expect(!left.contains { $0 === tabs[0] })
                #expect(sourceManager.tab(with: tabs[1].id)?.parentID == nil, "it loses the parent that moved")
                #expect(targetManager.tab(with: tabs[2].id)?.parentID == tabs[0].id)
            }
        }
    }

    /// A parent picked on its own, its children folded away: none is visible to pick or unmark, so its whole hidden
    /// run goes with it.
    @Test func aParentPickedWithoutChildrenStillMovesItsWholeRun() throws {
        try withLibrary {
            try nestedPair(["P", "C", "G"], parents: [1: 0, 2: 1]) { source, tabs, target, existing in
                let targetManager = target.tabManager, sourceManager = source.tabManager
                let list = source.sidebar.list
                sourceManager.setNestedTabsCollapsed(tabs[0], true)
                list.reload(animated: false)
                list.layoutSubtreeIfNeeded()
                commandClick(tabs[0], in: list)
                #expect(list.marked == [.tab(tabs[0].id)], "the folded row is the only visible pick")
                try drag("P", from: source, onto: existing, in: target)
                let moved = targetManager.tabs(in: targetManager.currentSpaceID)
                for tab in tabs { #expect(moved.contains { $0 === tab }) }
                #expect(targetManager.tab(with: tabs[1].id)?.parentID == tabs[0].id)
                #expect(targetManager.tab(with: tabs[2].id)?.parentID == tabs[1].id)
                #expect(sourceManager.tabs(in: sourceManager.currentSpaceID).count == 1)
            }
        }
    }

    /// The same subset dropped among its own window's tabs: the picked rows land together and the rest stay behind.
    @Test func aPickedParentAndLastChildMoveOnlyThePickedSubsetWithinTheWindow() throws {
        try withLibrary {
            try nestedPair(["P", "A", "B", "C"], parents: [1: 0, 2: 0, 3: 0]) { source, tabs, _, _ in
                let manager = source.tabManager, list = source.sidebar.list
                list.mark(pages: [tabs[0], tabs[3]])
                let last = try #require(list.debugRows().filter { $0.0.hasPrefix("tab:") }.map(\.1)
                    .max { $0.maxY < $1.maxY })
                let point = try #require(source.window).convertPoint(fromScreen: screenPoint(NSPoint(x: last.midX, y: last.maxY + 1), in: try #require(source.window)))
                let finger = TouchCarry()
                TouchCarry.starting = finger
                #expect(list.debugBeginDrag("P"))
                finger.move(to: point)
                finger.release(at: point)
                let order = manager.tabs(in: manager.currentSpaceID).map(\.displayTitle)
                #expect(order == ["A", "B", "keep.example", "P", "C"], "actual \(order)")
                #expect(manager.tab(with: tabs[3].id)?.parentID == tabs[0].id, "the picked child keeps its parent")
                #expect(manager.tab(with: tabs[1].id)?.parentID == nil, "left behind, one level up")
                #expect(manager.tab(with: tabs[2].id)?.parentID == nil, "left behind, one level up")
                source.sidebarUndo.undo()
                let back = manager.tabs(in: manager.currentSpaceID).map(\.displayTitle)
                #expect(back == ["P", "A", "B", "C", "keep.example"], "undo puts the run back, actual \(back)")
                #expect(manager.tab(with: tabs[1].id)?.parentID == tabs[0].id)
                #expect(manager.tab(with: tabs[3].id)?.parentID == tabs[0].id)
            }
        }
    }

    /// ⌘-clicks a row as the sidebar does, so the pick it starts is one the user built.
    private func commandClick(_ tab: Tab, in list: SidebarListView) {
        let pickable = list.debugItems.filter(\.isPickable)
        guard let index = pickable.firstIndex(of: .tab(tab.id)) else { return }
        list.debugMark(index, shift: false)
    }

    /// Picks `tab` up and lets it go below the last tab row, so it lands at the end of the list.
    private func dragToEndInSource(_ tab: Tab, in source: BrowserWindowController) throws {
        let list = source.sidebar.list
        let frames = rows(list).filter { $0.key.hasPrefix("tab:") }
        let last = try #require(frames.max { $0.value.maxY < $1.value.maxY }?.value)
        let point = try #require(source.window).convertPoint(fromScreen: screenPoint(NSPoint(x: last.midX, y: last.maxY + 4), in: try #require(source.window)))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(list.debugBeginDrag("tab:\(tab.displayTitle)"))
        finger.move(to: point)
        finger.release(at: point)
        list.layoutSubtreeIfNeeded()
    }

    /// J picked, T1 and T2 unmarked: only J moves, and the children stay behind one level up.
    @Test func aPickedParentWithUnmarkedChildrenMovesAlone() throws {
        try withLibrary {
            try nestedPair(["J", "T1", "T2"], parents: [1: 0, 2: 1]) { source, tabs, _, _ in
                let manager = source.tabManager, list = source.sidebar.list
                commandClick(tabs[0], in: list)
                commandClick(tabs[1], in: list)
                commandClick(tabs[2], in: list)
                #expect(list.marked == [.tab(tabs[0].id)], "only J is marked, actual \(list.marked)")
                try dragToEndInSource(tabs[0], in: source)
                let order = manager.tabs(in: manager.currentSpaceID)
                let run = order.map(\.id).filter { [tabs[0].id, tabs[1].id, tabs[2].id].contains($0) }
                #expect(run == [tabs[1].id, tabs[2].id, tabs[0].id], "actual \(order.map(\.displayTitle))")
                #expect(manager.tab(with: tabs[1].id)?.parentID == nil, "T1 stays, one level up")
                #expect(manager.tab(with: tabs[2].id)?.parentID == tabs[1].id, "T2 stays under T1")
            }
        }
    }

    /// A plain drag with no pick still takes the whole run, as it always did.
    @Test func aPlainDragOfAnUnmarkedParentStillMovesItsRun() throws {
        try withLibrary {
            try nestedPair(["P", "C", "G"], parents: [1: 0, 2: 1]) { source, tabs, target, existing in
                let targetManager = target.tabManager, sourceManager = source.tabManager
                #expect(source.sidebar.list.marked.isEmpty)
                try drag("P", from: source, onto: existing, in: target)
                let moved = targetManager.tabs(in: targetManager.currentSpaceID)
                for tab in tabs { #expect(moved.contains { $0 === tab }) }
                #expect(targetManager.tab(with: tabs[1].id)?.parentID == tabs[0].id)
                #expect(targetManager.tab(with: tabs[2].id)?.parentID == tabs[1].id)
                #expect(sourceManager.tabs(in: sourceManager.currentSpaceID).count == 1, "only the keep tab stays")
            }
        }
    }

    /// The picked parent into another window: only J crosses, and its children stay in the source, one level up.
    @Test func aPickedParentMovesAloneToAnotherWindow() throws {
        try withLibrary {
            try nestedPair(["J", "T1", "T2", "T3"], parents: [1: 0, 2: 1, 3: 2]) { source, tabs, target, existing in
                let sourceManager = source.tabManager, targetManager = target.tabManager
                let list = source.sidebar.list
                commandClick(tabs[0], in: list)
                commandClick(tabs[1], in: list)
                commandClick(tabs[2], in: list)
                commandClick(tabs[3], in: list)
                #expect(list.marked == [.tab(tabs[0].id)], "only J is marked, actual \(list.marked)")
                try drag("J", from: source, onto: existing, in: target)
                let moved = targetManager.tabs(in: targetManager.currentSpaceID)
                #expect(moved.map(\.id) == [tabs[0].id, existing.id],
                        "actual \(moved.map(\.displayTitle))")
                #expect(targetManager.tab(with: tabs[0].id)?.parentID == nil)
                let left = sourceManager.tabs(in: sourceManager.currentSpaceID)
                let run = left.map(\.id).filter { [tabs[1].id, tabs[2].id, tabs[3].id].contains($0) }
                #expect(run == [tabs[1].id, tabs[2].id, tabs[3].id], "actual \(left.map(\.displayTitle))")
                #expect(sourceManager.tab(with: tabs[1].id)?.parentID == nil, "T1 stays, one level up")
                #expect(sourceManager.tab(with: tabs[2].id)?.parentID == tabs[1].id)
                #expect(sourceManager.tab(with: tabs[3].id)?.parentID == tabs[2].id)
                target.sidebarUndo.undo()
                let back = sourceManager.tabs(in: sourceManager.currentSpaceID)
                let restored = back.map(\.id).filter { [tabs[0].id, tabs[1].id, tabs[2].id, tabs[3].id].contains($0) }
                #expect(restored == [tabs[0].id, tabs[1].id, tabs[2].id, tabs[3].id],
                        "undo restores the whole tree, actual \(back.map(\.displayTitle))")
                #expect(sourceManager.tab(with: tabs[1].id)?.parentID == tabs[0].id)
                #expect(sourceManager.tab(with: tabs[2].id)?.parentID == tabs[1].id)
                #expect(sourceManager.tab(with: tabs[3].id)?.parentID == tabs[2].id)
                #expect(targetManager.tabs(in: targetManager.currentSpaceID).map(\.id) == [existing.id])
            }
        }
    }

    /// One undo puts four levels back in the source window, parents and order, after J and T2 crossed.
    @Test func undoRestoresThreeLevelsAfterASubsetCrossesWindows() throws {
        try withLibrary {
            try nestedPair(["J", "T1", "T2", "T3"], parents: [1: 0, 2: 1, 3: 2]) { source, tabs, target, existing in
                let targetManager = target.tabManager, sourceManager = source.tabManager
                let keep = try #require(sourceManager.tabs(in: sourceManager.currentSpaceID).last)
                source.sidebar.list.mark(pages: [tabs[0], tabs[2]])
                try drag("J", from: source, onto: existing, in: target)
                let space = targetManager.currentSpaceID
                #expect(targetManager.tabs(in: space).map(\.id) == [tabs[0].id, tabs[2].id, existing.id],
                        "actual \(targetManager.tabs(in: space).map(\.displayTitle))")
                #expect(parents(targetManager, in: space) == [tabs[2].id: tabs[0].id])
                let left = sourceManager.tabs(in: sourceManager.currentSpaceID)
                #expect(left.map(\.id) == [tabs[1].id, tabs[3].id, keep.id],
                        "actual \(left.map(\.displayTitle))")
                target.sidebarUndo.undo()
                let back = sourceManager.tabs(in: sourceManager.currentSpaceID)
                #expect(back.map(\.displayTitle) == ["J", "T1", "T2", "T3", "keep.example"],
                        "actual \(back.map(\.displayTitle))")
                #expect(parents(sourceManager, in: sourceManager.currentSpaceID)
                        == [tabs[1].id: tabs[0].id, tabs[2].id: tabs[1].id, tabs[3].id: tabs[2].id])
                #expect(targetManager.tabs(in: space).map(\.id) == [existing.id])
            }
        }
    }

    /// Which tab each tab in a space is under, by id.
    private func parents(_ manager: TabManager, in space: UUID) -> [UUID: UUID] {
        Dictionary(manager.tabs(in: space).compactMap { tab in tab.parentID.map { (tab.id, $0) } },
                   uniquingKeysWith: { first, _ in first })
    }

    /// One, Two and Three, with Two under One and One and Two in a group.
    private func titledGroup(_ manager: TabManager, in space: UUID, name: String, open: Bool) throws -> UUID {
        let titles = ["One", "Two", "Three"]
        let tabs = titles.map { Tab(url: URL(string: "https://example.com/\($0.lowercased())")!, title: $0, spaceID: space) }
        manager.adopt(tabs, in: space)
        let group = try #require(manager.makeGroup(with: [tabs[0], tabs[1]], name: name))
        manager.move(tabs[1], to: 1, nesting: .under(tabs[0].id))
        manager.setGroupOpen(group, open)
        return group
    }

    /// Draws the spaces and the list, for the window on its current space.
    private func redraw(_ controller: BrowserWindowController) {
        controller.sidebar.reloadSpaces(current: controller.tabManager.currentSpaceID)
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.layoutSubtreeIfNeeded()
    }
}

extension SidebarCardDragTests {
    /// A tab dropped just below the space's name, with pinned pages as tiles, draws its line in the list under the
    /// name, and the tab lands there as the top pinned row.
    @Test func aTabBelowTheSpaceNameDrawsItsLineInTheList() throws {
        try withLibrary {
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let f = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tile-line/f")!,
                                                            title: "F", to: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = manager.newTab(url: URL(string: "https://example.com/tile-line/tab")!, spaceID: space, select: false)
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.window?.orderFront(nil)
            controller.reloadPinnedTiles()
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.pinnedTiles
            #expect(grid.tileIDs == [f.id], "one tile draws the line, got \(grid.tileIDs)")
            let header = try #require(rows(list)["header"])
            let point = try #require(controller.window).convertPoint(fromScreen: screenPoint(NSPoint(x: header.midX, y: header.maxY + 4),
                                    in: try #require(controller.window)))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(list.debugBeginDrag(try #require(tabRowName(list))))
            finger.move(to: point)
            let line = try #require(list.debugInsertionLineInWindow(), "the list draws the line under the name")
            #expect(line.midY > header.maxY, "the line sits below the space's name: \(line)")
            #expect(!grid.isDropTarget, "the tile grid does not draw the line: \(grid.debugDropState())")
            finger.release(at: point)
            controller.sidebar.layoutSubtreeIfNeeded()
            let bookmarkID = try #require(tab.bookmarkID)
            #expect(Library.shared.bookmarks(in: space).map(\.id).first == bookmarkID,
                    "the tab landed at the top of Pinned, got \(Library.shared.bookmarks(in: space).map(\.title))")
            #expect(Library.shared.bookmark(bookmarkID)?.tile == false, "below the space's name is among the rows, so a row")
        }
    }
}

extension SidebarCardDragTests {
    /// A root pinned tile carried from its grid to the top-level gap under the space's name lands as a root row,
    /// with the fixture's folders above and below it and the list scrolled to its start.
    @Test func aPinnedTileCarriedToTheTopLevelGapLandsAsARootRow() throws {
        try withLibrary {
            let space = Library.shared.addSpace(name: "Tile root drop").id
            @MainActor func page(_ title: String, _ path: String) throws -> Bookmark {
                try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/\(path)")!, title: title, to: space))
            }
            var news: [Bookmark] = []
            for i in 1...10 { news.append(try page("News \(i)", "news\(i)")) }
            let a = try page("A", "a"), b = try page("B", "b"), c = try page("C", "c")
            let d = try page("D", "d"), e = try page("E", "e"), f = try page("F", "f")
            var reading: [Bookmark] = []
            for i in 1...12 { reading.append(try page("R\(i)", "r\(i)")) }
            let s1 = try page("S1", "s1"), s2 = try page("S2", "s2")
            let work = try #require(Library.shared.addFolder(named: "Work", with: [a.id, e.id], in: space))
            let docs = try #require(Library.shared.addFolder(named: "Docs", with: [b.id, c.id], in: space, parent: .some(work.id)))
            let _ = try #require(Library.shared.addFolder(named: "Old", with: [d.id], in: space, parent: .some(docs.id)))
            let _ = try #require(Library.shared.addFolder(named: "Reading", with: reading.map(\.id), in: space))
            let _ = try #require(Library.shared.addFolder(named: "New Folder", with: [], in: space))
            let _ = try #require(Library.shared.addFolder(named: "Daring Fireball", with: news.map(\.id), in: space))
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.window?.orderFront(nil)
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.pinnedTiles
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            #expect(Set(grid.tileIDs).isSuperset(of: [f.id, s1.id, s2.id]), "root pages are tiles: \(grid.tileIDs)")
            let frames = rows(list)
            let header = try #require(frames["header"])
            let window = try #require(controller.window)
            let top = window.convertPoint(fromScreen: screenPoint(NSPoint(x: header.midX, y: header.maxY + 2), in: window))
            let tile = try #require(grid.tile(for: f.id) as? FavoriteTile)
            let start = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                       clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { TouchCarry.starting = nil; finger.cancel() }
            #expect(tile.onDragStart?(down) == true)
            finger.move(to: start)
            finger.move(to: top)
            let hover = list.externalDropTarget
            #expect(hover?.section == .bookmarks && hover?.folder == nil,
                    "top gap resolves to the root: \(String(describing: hover))")
            #expect(list.debugInsertionLineInWindow() != nil, "the list draws the top-level line")
            #expect(!grid.isDropTarget, "the tile grid does not take the line: \(grid.debugDropState())")
            finger.release(at: top)
            controller.sidebar.layoutSubtreeIfNeeded()
            list.layoutSubtreeIfNeeded()
            #expect(Library.shared.folderID(containing: f.id) == nil,
                    "F is at the root, in \(String(describing: Library.shared.folderID(containing: f.id)))")
            #expect(Library.shared.bookmark(f.id)?.tile == false,
                    "F lands as a row, tile \(String(describing: Library.shared.bookmark(f.id)?.tile)); rows \(list.debugRows().map(\.0))")
            #expect(!grid.tileIDs.contains(f.id), "F left the tile grid: \(grid.tileIDs)")
            let names = list.debugRows().map(\.0)
            #expect(names.contains("pin:F"), "F has a row at the root: \(names)")
            #expect(Library.shared.bookmarks(in: space).map(\.id).first == f.id,
                    "F moved to the top of the page order: \(Library.shared.bookmarks(in: space).map(\.title))")
        }
    }
}

extension SidebarCardDragTests {
    /// A tab carried above an empty folder at the top of Pinned lands above it, where the line shows.
    @Test func aTabCarriedAboveAnEmptyTopFolderLandsAboveIt() throws {
        try withLibrary {
            let space = Library.shared.addSpace(name: "Tab above empty folder").id
            let empty = try #require(Library.shared.addFolder(named: "New Folder", with: [], in: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tab = manager.newTab(url: URL(string: "https://example.com/empty-top/tab")!, spaceID: space,
                                     select: false, title: "Tab")
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.window?.orderFront(nil)
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let window = try #require(controller.window)
            let folderRow = try #require(rows(list)["folder:New Folder"])
            let above = window.convertPoint(fromScreen: screenPoint(
                NSPoint(x: folderRow.midX, y: folderRow.minY + 1), in: window))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { TouchCarry.starting = nil; finger.cancel() }
            #expect(list.debugBeginDrag(try #require(tabRowName(list))))
            finger.move(to: above)
            #expect(list.debugInsertionLineInWindow() != nil, "the list draws the line above the folder")
            finger.release(at: above)
            controller.sidebar.layoutSubtreeIfNeeded()
            list.layoutSubtreeIfNeeded()
            let bookmarkID = try #require(tab.bookmarkID)
            let after = rows(list)
            let tabRow = try #require(after.first { $0.key.hasPrefix("pin:") }?.value,
                                      "the tab has a pinned row: \(after.keys.sorted())")
            let folderRowAfter = try #require(after["folder:New Folder"])
            #expect(tabRow.minY < folderRowAfter.minY, "the tab lands above New Folder: \(tabRow) vs \(folderRowAfter)")
            #expect(Library.shared.folderID(containing: bookmarkID) == nil, "the tab is in no folder")
            #expect(Library.shared.folder(empty.id)?.bookmarkIDs == [], "New Folder stays empty")
        }
    }
}

extension SidebarCardDragTests {
    /// A favorite dropped above an empty folder at the top of Pinned lands above it, where the line shows.
    @Test func aFavoriteDroppedAboveAnEmptyTopFolderLandsAboveIt() throws {
        try withLibrary {
            let space = Library.shared.addSpace(name: "Favorite above empty folder").id
            let empty = try #require(Library.shared.addFolder(named: "New Folder", with: [], in: space))
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/empty-top/fav")!,
                                                      title: "Fav", in: Library.shared.profileID(ofSpace: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.window?.orderFront(nil)
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let window = try #require(controller.window)
            let folderRow = try #require(rows(list)["folder:New Folder"])
            let point = screenPoint(NSPoint(x: folderRow.midX, y: folderRow.minY + 1), in: window)
            let drop = try #require(list.externalHover(at: point, allowsPinned: true, carrying: .bookmark(favorite.id)))
            #expect(drop.folder == nil, "gap above the empty folder resolves to the root: \(drop)")
            #expect(list.debugInsertionLineInWindow() != nil, "the list draws the line above the folder")
            _ = controller.dropFavorite(favorite, at: point, to: drop)
            controller.sidebar.layoutSubtreeIfNeeded()
            list.layoutSubtreeIfNeeded()
            let after = rows(list)
            let favoriteRow = try #require(after["pin:Fav"], "the favorite has a pinned row: \(after.keys.sorted())")
            let folderRowAfter = try #require(after["folder:New Folder"])
            #expect(favoriteRow.minY < folderRowAfter.minY,
                    "the favorite lands above New Folder: \(favoriteRow) vs \(folderRowAfter)")
            #expect(Library.shared.folderID(containing: favorite.id) == nil, "the favorite is in no folder")
            #expect(Library.shared.folder(empty.id)?.bookmarkIDs == [], "New Folder stays empty")
        }
    }
}

extension SidebarCardDragTests {
    /// A root tile carried above an empty folder at the top of Pinned lands above it, where the line shows. Its page
    /// index already sits at the top, so dropping it there must still put its row before the folder.
    @Test func aPinnedTileCarriedAboveAnEmptyTopFolderLandsAboveIt() throws {
        try withLibrary {
            let space = Library.shared.addSpace(name: "Tile above empty folder").id
            let f = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/empty-top/f")!,
                                                            title: "F", to: space))
            let empty = try #require(Library.shared.addFolder(named: "New Folder", with: [], in: space))
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.window?.orderFront(nil)
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.pinnedTiles
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            #expect(grid.tileIDs == [f.id], "F is the one tile: \(grid.tileIDs)")
            let folderRow = try #require(rows(list)["folder:New Folder"])
            let window = try #require(controller.window)
            let above = window.convertPoint(fromScreen: screenPoint(
                NSPoint(x: folderRow.midX, y: folderRow.minY + 1), in: window))
            let tile = try #require(grid.tile(for: f.id) as? FavoriteTile)
            let start = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                       clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { TouchCarry.starting = nil; finger.cancel() }
            #expect(tile.onDragStart?(down) == true)
            finger.move(to: start)
            finger.move(to: above)
            let hover = list.externalDropTarget
            #expect(hover?.section == .bookmarks && hover?.folder == nil,
                    "gap above the empty folder resolves to the root: \(String(describing: hover))")
            #expect(list.debugInsertionLineInWindow() != nil, "the list draws the line above the folder")
            finger.release(at: above)
            controller.sidebar.layoutSubtreeIfNeeded()
            list.layoutSubtreeIfNeeded()
            let after = rows(list)
            let fRow = try #require(after["pin:F"], "F has a root row: \(after.keys.sorted())")
            let folderRowAfter = try #require(after["folder:New Folder"], "the folder row stays: \(after.keys.sorted())")
            #expect(fRow.minY < folderRowAfter.minY,
                    "F lands above New Folder: F \(fRow), folder \(folderRowAfter)")
            #expect(Library.shared.bookmark(f.id)?.tile == false, "F lands as a row")
            #expect(Library.shared.folderID(containing: f.id) == nil, "F is in no folder")
            #expect(Library.shared.folder(empty.id)?.bookmarkIDs == [], "New Folder stays empty")
        }
    }
}

extension SidebarCardDragTests {
    /// A root tile carried to the gap above Work, just below an open folder's last page, stays at the root
    /// instead of stepping into that open folder from the pointer's x.
    @Test func aPinnedTileCarriedToTheRootGapAboveWorkStaysAtRoot() throws {
        try withLibrary {
            let space = Library.shared.addSpace(name: "Tile above Work").id
            @MainActor func page(_ title: String, _ path: String) throws -> Bookmark {
                try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/\(path)")!, title: title, to: space))
            }
            let n1 = try page("N1", "n1"), n2 = try page("N2", "n2")
            let a = try page("A", "a"), e = try page("E", "e")
            let feed = try #require(Library.shared.addFolder(named: "Feed", with: [n1.id, n2.id], in: space))
            let _ = try #require(Library.shared.addFolder(named: "Work", with: [a.id, e.id], in: space))
            let f = try page("F", "f")
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            controller.window?.orderFront(nil)
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            let grid = controller.sidebar.pinnedTiles
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let original = Library.shared.snapshot
            let frames = rows(list)
            let work = try #require(frames["folder:Work"])
            let window = try #require(controller.window)
            let gap = try #require(frames["pin:N2"])
            let tile = try #require(grid.tile(for: f.id) as? FavoriteTile)
            let start = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
            // Drag straight down from the tile: no sideways move, so the seam stays at the root level.
            let top = window.convertPoint(fromScreen: screenPoint(NSPoint(x: start.x, y: gap.maxY + 1), in: window))
            let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                       clickCount: 1, pressure: 1))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { TouchCarry.starting = nil; finger.cancel() }
            #expect(tile.onDragStart?(down) == true)
            finger.move(to: start)
            finger.move(to: top)
            let hover = list.externalDropTarget
            #expect(hover?.folder == nil, "gap above Work resolves: \(String(describing: hover))")
            finger.release(at: top)
            controller.sidebar.layoutSubtreeIfNeeded()
            list.layoutSubtreeIfNeeded()
            #expect(Library.shared.bookmark(f.id)?.tile == false,
                    "tile \(String(describing: Library.shared.bookmark(f.id)?.tile)), folder \(String(describing: Library.shared.folderID(containing: f.id)))")
            #expect(Library.shared.folderID(containing: f.id) == nil,
                    "F is at the root, in \(String(describing: Library.shared.folderID(containing: f.id)))")
            #expect(list.debugRows().contains { $0.0 == "pin:F" }, "F has a root row: \(list.debugRows().map(\.0))")

            // A sideways move one indent to the right sets it in under the open folder above, as a row drag does.
            Library.shared.restore(original)
            controller.reloadPinnedTiles()
            controller.sidebar.layoutSubtreeIfNeeded()
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let framesAgain = rows(list)
            let gapAgain = try #require(framesAgain["pin:N2"])
            let tileAgain = try #require(grid.tile(for: f.id) as? FavoriteTile)
            let startAgain = tileAgain.convert(NSPoint(x: tileAgain.bounds.midX, y: tileAgain.bounds.midY), to: nil)
            let topAgain = window.convertPoint(fromScreen: screenPoint(
                NSPoint(x: startAgain.x + SidebarListView.folderIndent + 2, y: gapAgain.maxY + 1), in: window))
            let downAgain = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: startAgain, modifierFlags: [],
                                                            timestamp: ProcessInfo.processInfo.systemUptime,
                                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                            clickCount: 1, pressure: 1))
            let fingerAgain = TouchCarry()
            TouchCarry.starting = fingerAgain
            defer { TouchCarry.starting = nil; fingerAgain.cancel() }
            #expect(tileAgain.onDragStart?(downAgain) == true)
            fingerAgain.move(to: startAgain)
            fingerAgain.move(to: topAgain)
            let hoverAgain = list.externalDropTarget
            #expect(hoverAgain?.folder == feed.id, "shifted right into Feed: \(String(describing: hoverAgain))")
            fingerAgain.release(at: topAgain)
            controller.sidebar.layoutSubtreeIfNeeded()
            list.layoutSubtreeIfNeeded()
            #expect(Library.shared.folderID(containing: f.id) == feed.id,
                    "F is inside Feed, got \(String(describing: Library.shared.folderID(containing: f.id)))")
        }
    }
}
