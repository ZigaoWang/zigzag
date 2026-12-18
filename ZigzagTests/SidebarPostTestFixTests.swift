import AppKit
import Testing
@testable import Zigzag

/// Bulk row picking and moving for the sidebar: pinned rows and folders, tabs and mixed sets, one undo per gesture.
@MainActor
struct SidebarPostTestFixTests {

    /// The space starts as the test expects: no pins, no folders and no favorites left by another suite.
    private func clearPinned(in space: UUID) {
        let profile = Library.shared.profileID(ofSpace: space)
        for favorite in Library.shared.favorites(in: profile) { Library.shared.removeBookmark(favorite.id) }
        for bookmark in Library.shared.bookmarks(in: space) { Library.shared.removeBookmark(bookmark.id) }
        for folder in Library.shared.folders(in: space) { Library.shared.removeFolder(folder.id) }
    }


    /// Starts a sidebar-row drag through its own drag start, with a touch carry that lets the test move and release it.
    private func beginRowDrag(_ row: NSView, in window: NSWindow) throws -> (TouchCarry, NSPoint) {
        let start = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [],
                                                   timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                   clickCount: 1, pressure: 1))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        let view = try #require(row as? InteractiveView)
        #expect(view.onDragStart?(down) == true, "the row is picked up")
        return (finger, start)
    }


    /// The gap between two row labels in the list, in window points.
    private func rowGapPoint(in list: SidebarListView, above upper: String, below lower: String, x: CGFloat) throws -> NSPoint {
        let frames = Dictionary(uniqueKeysWithValues: list.debugRows().map { ($0.0, $0.1) })
        let top = try #require(frames[upper], "row \(upper)")
        let bottom = try #require(frames[lower], "row \(lower)")
        let window = try #require(list.window)
        let y = (top.maxY + bottom.minY) / 2
        return NSPoint(x: x, y: window.frame.height - y)
    }


    /// The pinned rows and folders as the sidebar draws them, for comparing landings.
    private func pinnedTree(in space: UUID) -> String {
        let bookmarks = Library.shared.bookmarks(in: space)
        let folders = Library.shared.folders(in: space)
        let riders = Set(Library.shared.pinnedSplits(in: space).flatMap(\.riders))
        let line = PinnedLine(pages: bookmarks.map(\.id), folders: folders, riders: riders)
        var titles: [UUID: String] = [:]
        for bookmark in bookmarks { titles[bookmark.id] = bookmark.title }
        var names: [UUID: String] = [:]
        for folder in folders { names[folder.id] = folder.name }
        func render(_ parent: UUID?) -> [String] {
            line.children(of: parent).map { item in
                switch item {
                case .bookmark(let id): return "page:\(titles[id] ?? id.uuidString)"
                case .folder(let id): return "folder:\(names[id] ?? id.uuidString)(\(render(id).joined(separator: ",")))"
                default: return ""
                }
            }
        }
        return render(nil).joined(separator: "|")
    }


    private func runMenu(_ item: NSMenuItem) {
        NSApp.sendAction(item.action!, to: item.target, from: item)
    }

    /// Two picked pinned pages dropped in another window's Tabs section become regular tabs there, and their open
    /// pages leave the first window, so no page ends up as a tab in both.
    @Test func pickedPinnedPagesBecomeTabsInAnotherWindowWithoutCopies() throws {
        let before = Library.shared.snapshot
        let space = Library.shared.spaces[0].id
        clearPinned(in: space)
        defer { Library.shared.restore(before) }
        func page(_ title: String) throws -> Bookmark {
            try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/\(title.lowercased())")!, title: title, to: space))
        }
        let l = try page("L"), k = try page("K")
        _ = try #require(Library.shared.addFolder(named: "New Folder", with: [l.id, k.id], in: space))
        let a = TabManager(spaceID: space)
        let b = TabManager(spaceID: space)
        defer { a.invalidate(); b.invalidate() }
        let aw = BrowserWindowController(tabManager: a, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        let bw = BrowserWindowController(tabManager: b, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
        defer { aw.window?.close(); bw.window?.close() }
        aw.window?.orderFront(nil)
        bw.window?.orderFront(nil)
        // Both pinned pages open in the first window.
        for bookmark in [l, k] {
            let tab = Tab(url: bookmark.url, title: bookmark.title, spaceID: space)
            a.adoptBookmarkTab(tab, bookmarkID: bookmark.id)
        }
        #expect(a.tabs(in: space).isEmpty)
        #expect(a.bookmarkTab(for: l.id) != nil)
        let drop = SidebarDrop(section: .tabs, index: 0, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
        _ = bw.listMovePickedToWindow([.bookmark(l.id), .bookmark(k.id)], around: .bookmark(l.id), to: drop, from: aw)
        #expect(Library.shared.bookmark(l.id) == nil)
        #expect(Library.shared.bookmark(k.id) == nil)
        #expect(b.tabs(in: space).map(\.displayTitle) == ["L", "K"])
        #expect(a.tabs(in: space).isEmpty, "the open pages move over; none is left as a tab behind")
        #expect(a.bookmarkTab(for: l.id) == nil)
    }


    /// A picked set let go on another space's dot moves every folder there as one undoable change.
    @Test func aPickedSetDroppedOnAnotherSpaceDotMovesBothFoldersInOneUndo() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        clearPinned(in: space)
        let first = try #require(Library.shared.addFolder(named: "First", with: [], in: space))
        let second = try #require(Library.shared.addFolder(named: "Second", with: [], in: space))
        let otherProfile = Library.shared.addProfile(name: "Other set profile")
        let other = Library.shared.addSpace(name: "Other set space", profile: otherProfile.id).id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        let starting = Library.shared.snapshot
        manager.showSpaceKeepingPage(other)
        controller.listMovePickedToSpace([.folder(first.id), .folder(second.id)], spaceID: other)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "moving picked rows across profiles asks once")
        #expect(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.count == 1)
        #expect(Library.shared.spaceID(ofFolder: first.id) == space, "nothing moves before the answer")
        #expect(Library.shared.spaceID(ofFolder: second.id) == space)
        sheet.debugConfirm()
        #expect(Library.shared.spaceID(ofFolder: first.id) == other)
        #expect(Library.shared.spaceID(ofFolder: second.id) == other)
        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
    }

    /// Picked rows let go among another space's rows land in that space as one undoable change.
    @Test func pickedRowsDroppedOnAnotherSpaceLandTogether() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        clearPinned(in: space)
        let first = try #require(Library.shared.addFolder(named: "First", with: [], in: space))
        let second = try #require(Library.shared.addFolder(named: "Second", with: [], in: space))
        let otherProfile = Library.shared.addProfile(name: "Other rows profile")
        let other = Library.shared.addSpace(name: "Other rows space", profile: otherProfile.id).id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        let starting = Library.shared.snapshot
        manager.showSpaceKeepingPage(other)
        let drop = SidebarDrop(section: .bookmarks, index: 0, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
        controller.listMovePicked([.folder(first.id), .folder(second.id)], around: .folder(first.id), to: drop, in: other)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "picked rows across profiles ask first")
        #expect(Library.shared.folders(in: other).isEmpty, "nothing moves before the answer")
        sheet.debugConfirm()
        #expect(Library.shared.folders(in: other).map(\.id) == [first.id, second.id])
        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
    }

    /// A picked set let go in the Tabs section after the dot switched the window turns into tabs there, one undo.
    @Test func pickedRowsDroppedInTheTabsAfterTheDotSwitchBecomeTabs() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        clearPinned(in: space)
        let first = try #require(Library.shared.addBookmark(url: URL(string: "about:blank#tabs1")!, title: "Tabs First", to: space))
        let second = try #require(Library.shared.addBookmark(url: URL(string: "about:blank#tabs2")!, title: "Tabs Second", to: space))
        let otherProfile = Library.shared.addProfile(name: "Tabs drop profile")
        let other = Library.shared.addSpace(name: "Tabs drop space", profile: otherProfile.id).id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        let starting = Library.shared.snapshot
        manager.showSpaceKeepingPage(other)
        let items: [SidebarItem] = [.bookmark(first.id), .bookmark(second.id)]
        controller.listMovePickedToTabs(items, at: 0, in: other, from: space)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "picked rows turned into tabs across profiles ask first")
        #expect(Library.shared.bookmarks(in: space).count == 2, "nothing moves before the answer")
        sheet.debugConfirm()
        #expect(manager.tabs(in: other).map(\.title) == ["Tabs First", "Tabs Second"])
        #expect(Library.shared.bookmarks(in: space).isEmpty)
        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
    }

    /// The picked rows' menu turns every picked pinned row and folder into tabs in one undo.
    @Test func rightClickMoveToTabsTakesThePickedPinnedRows() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        clearPinned(in: space)
        let pins = try ["A", "B", "C"].map {
            try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/menu-tabs/\($0)")!, title: $0, to: space))
        }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        let items = pins.map { SidebarItem.bookmark($0.id) }
        let menu = try #require(controller.listMenu(forMarked: items))
        let toTabs = try #require(menu.items.first { $0.title == "Move to Tabs" }, "picked pinned rows offer Move to Tabs")
        runMenu(toTabs)
        #expect(manager.tabs(in: space).map(\.title) == pins.map(\.title))
        #expect(Library.shared.bookmarks(in: space).isEmpty)
        controller.sidebarUndo.undo()
        #expect(Library.shared.bookmarks(in: space).map(\.title) == pins.map(\.title))
        #expect(manager.tabs(in: space).isEmpty)
    }


    /// A picked folder and page dropped on another profile's pinned rows land like the cross-window set, with the
    /// same order and subtree, and one undo.
    @Test func aPickedFolderAndPageAfterTheDotSwitchLandLikeACrossWindowSet() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = false
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        func page(_ title: String, _ path: String, in space: UUID) throws -> Bookmark {
            try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/\(path)")!, title: title, to: space))
        }
        let s1 = try page("S1", "set-s1", in: personal), s2 = try page("S2", "set-s2", in: personal), s3 = try page("S3", "set-s3", in: personal)
        let s4 = try page("S4", "set-s4", in: personal)
        let sourceFolder = try #require(Library.shared.addFolder(named: "Source", with: [s1.id, s2.id], in: personal))
        _ = try #require(Library.shared.addFolder(named: "Sub", with: [s3.id], in: personal, parent: .some(sourceFolder.id)))
        let otherProfile = Library.shared.addProfile(name: "Set parity profile")
        let other = Library.shared.addSpace(name: "Set parity space", profile: otherProfile.id).id
        let t1 = try page("T1", "set-t1", in: other), t2 = try page("T2", "set-t2", in: other), t0 = try page("T0", "set-t0", in: other)
        _ = try #require(Library.shared.addFolder(named: "Target", with: [t1.id, t2.id], in: other))
        let starting = Library.shared.snapshot
        let items: [SidebarItem] = [.folder(sourceFolder.id), .bookmark(s4.id)]
        func makeWindows() -> (TabManager, TabManager, BrowserWindowController, BrowserWindowController) {
            let a = TabManager(spaceID: personal), b = TabManager(spaceID: other)
            let source = BrowserWindowController(tabManager: a, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
            let target = BrowserWindowController(tabManager: b, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
            return (a, b, source, target)
        }
        let (a1, b1, source1, target1) = makeWindows()
        defer { a1.invalidate(); b1.invalidate(); source1.window?.close(); target1.window?.close() }
        let window1 = try #require(target1.window)
        window1.orderFrontRegardless()
        target1.sidebar.reloadSpaces(current: other)
        target1.sidebar.layoutSubtreeIfNeeded()
        let list1 = target1.sidebar.list
        list1.layoutSubtreeIfNeeded()
        let seam1 = try rowGapPoint(in: list1, above: "pin:T2", below: "pin:T0", x: 2)
        let drop = try #require(list1.externalHover(at: window1.convertPoint(toScreen: seam1), allowsPinned: true,
                                                   carrying: .folder(sourceFolder.id)))
        _ = target1.listMovePickedToWindow(items, around: .folder(sourceFolder.id), to: drop, from: source1)
        let sheet1 = try #require(target1.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                  "a cross-window picked set across profiles asks once")
        sheet1.debugConfirm()
        let crossTree = pinnedTree(in: other)
        #expect(crossTree.contains("folder:Source"))
        #expect(crossTree.contains("page:S4"))
        target1.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
        let (a2, b2, source2, _) = makeWindows()
        defer { a2.invalidate(); b2.invalidate(); source2.window?.close() }
        let window2 = try #require(source2.window)
        window2.orderFrontRegardless()
        source2.sidebar.reloadSpaces(current: personal)
        source2.sidebar.layoutSubtreeIfNeeded()
        let sourceList = source2.sidebar.list
        sourceList.layoutSubtreeIfNeeded()
        sourceList.mark(pins: [s4.id], folders: [sourceFolder.id])
        #expect(sourceList.marked == items)
        let row = try #require(sourceList.folderRow(sourceFolder.id))
        let (finger, start) = try beginRowDrag(row, in: window2)
        defer { TouchCarry.starting = nil }
        finger.move(to: start)
        let dot = try #require(source2.sidebar.dot(for: other))
        finger.move(to: dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil))
        source2.listSwitchSpaceDuringDrag(other)
        source2.sidebar.reloadSpaces(current: other)
        source2.sidebar.layoutSubtreeIfNeeded()
        let targetList = source2.sidebar.list
        targetList.layoutSubtreeIfNeeded()
        let seam2 = try rowGapPoint(in: targetList, above: "pin:T2", below: "pin:T0", x: 2)
        finger.move(to: seam2)
        finger.release(at: seam2)
        let sheet2 = try #require(source2.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                  "a dot-switched picked set across profiles asks once")
        #expect(source2.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.count == 1)
        sheet2.debugConfirm()
        let dotTree = pinnedTree(in: other)
        #expect(dotTree == crossTree, "same landing, order and subtree as a cross-window picked set")
        source2.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
    }


    /// Right-click Move to Tabs and Move to Space on a marked folder and pinned page act on the whole set, one undo.
    @Test func rightClickMovesOnMarkedFolderAndRowsTakeTheWholeSet() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = false
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        let p1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/marked-p1")!, title: "P1", to: personal))
        let p2 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/marked-p2")!, title: "P2", to: personal))
        let p3 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/marked-p3")!, title: "P3", to: personal))
        let folder = try #require(Library.shared.addFolder(named: "Marked Folder", with: [p1.id, p2.id], in: personal))
        let other = Library.shared.addSpace(name: "Marked target").id
        let manager = TabManager(spaceID: personal)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        let starting = Library.shared.snapshot
        _ = controller.window
        controller.sidebar.reloadSpaces(current: personal)
        controller.sidebar.layoutSubtreeIfNeeded()
        let list = controller.sidebar.list
        list.layoutSubtreeIfNeeded()
        list.mark(pins: [p3.id], folders: [folder.id])
        #expect(list.marked == [.folder(folder.id), .bookmark(p3.id)])
        let menu = try #require(SidebarMenus.markedMenu(for: list.marked, controller: controller))
        let toTabs = try #require(menu.items.first { $0.title == "Move to Tabs" })
        runMenu(toTabs)
        #expect(Library.shared.folder(folder.id) == nil)
        #expect(manager.tabs(in: personal).map(\.displayTitle) == ["P1", "P2", "P3"])
        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
        controller.sidebar.reloadSpaces(current: personal)
        controller.sidebar.layoutSubtreeIfNeeded()
        list.reload(animated: false)
        list.layoutSubtreeIfNeeded()
        list.mark(pins: [p3.id], folders: [folder.id])
        let again = try #require(SidebarMenus.markedMenu(for: list.marked, controller: controller))
        let move = try #require(again.items.first { $0.title == "Move 2 to Space" })
        let targetItem = try #require(move.submenu?.items.first { $0.title == "Marked target" })
        runMenu(targetItem)
        #expect(Library.shared.spaceID(ofFolder: folder.id) == other)
        #expect(Library.shared.spaceID(ofBookmark: p3.id) == other)
        #expect(Library.shared.allBookmarkIDs(inFolder: folder.id) == [p1.id, p2.id])
        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
    }

    /// Right-click Move to Space asks once for an unloaded picked set on another profile. Nothing moves before the
    /// answer, confirming moves the whole set, and one undo puts both back.
    @Test func rightClickMoveToSpaceAcrossProfilesAsksForAnUnloadedPickedSet() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = false
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        let page = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/right-click-profile-page")!,
                                                           title: "Right Click Page", to: personal))
        let folder = try #require(Library.shared.addFolder(named: "Right Click Folder", with: [], in: personal))
        let otherProfile = Library.shared.addProfile(name: "Right-click move profile")
        let other = Library.shared.addSpace(name: "Right-click move space", profile: otherProfile.id).id
        let manager = TabManager(spaceID: personal)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        controller.sidebar.reloadSpaces(current: personal)
        controller.sidebar.layoutSubtreeIfNeeded()
        let list = controller.sidebar.list
        list.layoutSubtreeIfNeeded()
        list.mark(pins: [page.id], folders: [folder.id])
        #expect(list.marked == [.folder(folder.id), .bookmark(page.id)])
        let starting = Library.shared.snapshot
        let menu = try #require(SidebarMenus.markedMenu(for: list.marked, controller: controller))
        let move = try #require(menu.items.first { $0.title == "Move 2 to Space" })
        let target = try #require(move.submenu?.items.first { $0.title == "Right-click move space" })
        runMenu(target)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "an unloaded picked set moving to another profile asks first")
        #expect(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.count == 1)
        #expect(Library.shared.spaceID(ofFolder: folder.id) == personal, "nothing moves before the answer")
        #expect(Library.shared.spaceID(ofBookmark: page.id) == personal, "nothing moves before the answer")
        sheet.debugConfirm()
        #expect(Library.shared.spaceID(ofFolder: folder.id) == other)
        #expect(Library.shared.spaceID(ofBookmark: page.id) == other)
        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
    }

    /// The one pinned page's own right-click menu asks before moving an unloaded page to another profile. Cancel
    /// leaves it in its source space.
    @Test func rightClickMoveToSpaceAcrossProfilesAsksForOneUnloadedPinnedPage() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        let page = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/right-click-profile-single")!,
                                                           title: "Right Click Single Page", to: personal))
        let otherProfile = Library.shared.addProfile(name: "Single right-click move profile")
        let other = Library.shared.addSpace(name: "Single right-click move space", profile: otherProfile.id).id
        let manager = TabManager(spaceID: personal)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        let menu = SidebarMenus.bookmarkMenu(for: page, controller: controller)
        let move = try #require(menu.items.first { $0.title == "Move to Space" })
        let target = try #require(move.submenu?.items.first { $0.title == "Single right-click move space" })
        runMenu(target)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "an unloaded pinned page moving to another profile asks first")
        #expect(Library.shared.spaceID(ofBookmark: page.id) == personal, "nothing moves before the answer")
        sheet.debugCancel()
        #expect(Library.shared.spaceID(ofBookmark: page.id) == personal)
        #expect(other != personal)
    }

    /// A plain drag of one unmarked row carries the same one-count badge as a picked row.
    @Test func anUnmarkedSingleRowDragStillShowsAOneBadge() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = manager.newTab(url: URL(string: "https://example.com/single-badge")!, spaceID: space, select: true)
        defer { tab.close(); manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        controller.sidebar.reloadSpaces(current: space)
        controller.sidebar.layoutSubtreeIfNeeded()
        let list = controller.sidebar.list
        list.layoutSubtreeIfNeeded()
        let window = try #require(controller.window)
        let row = try #require(list.tabRow(tab.id))
        #expect(list.marked.isEmpty)
        let (finger, start) = try beginRowDrag(row, in: window)
        defer { TouchCarry.starting = nil }
        #expect(list.debugCarriedBadgeText == "1")
        let deck = CarriedCopy.deckColors(for: Brand.Theme.for(row), appearance: row.effectiveAppearance)
        #expect(list.debugCarriedDeckFill?.usingColorSpace(.sRGB) == deck.fill)
        #expect(list.debugCarriedDeckBorder?.usingColorSpace(.sRGB) == deck.edge)
        finger.release(at: start)
    }

    /// A picked set of two tabs cannot split one favorite. It lands as two separate favorites instead, so neither
    /// selected tab is dropped or turned into a partial favorite split.
    @Test func aPickedTabSetDroppedOnAFavoriteMakesTilesWithoutSplitting() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = false
        let space = Library.shared.spaces[0].id
        clearPinned(in: space)
        let profile = Library.shared.profileID(ofSpace: space)
        let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/one-favorite")!,
                                                  title: "One Favorite", in: profile)
        let manager = TabManager(spaceID: space)
        let tabs = ["first", "second"].map { name in
            manager.newTab(url: URL(string: "https://example.com/picked-favorite-\(name)")!, spaceID: space, select: false)
        }
        defer { tabs.forEach { $0.close() }; manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        controller.sidebar.reloadSpaces(current: space)
        controller.sidebar.layoutSubtreeIfNeeded()
        let list = controller.sidebar.list
        list.layoutSubtreeIfNeeded()
        let grid = controller.sidebar.favorites
        grid.layoutSubtreeIfNeeded()
        let tile = try #require(grid.tile(for: favorite.id))
        let point = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
        list.mark(pages: tabs)
        #expect(list.marked.count == 2)
        let row = try #require(list.tabRow(tabs[0].id))
        let (finger, start) = try beginRowDrag(row, in: try #require(controller.window))
        defer { TouchCarry.starting = nil }
        finger.move(to: start)
        finger.move(to: point)
        #expect(grid.isDropTarget)
        #expect(grid.splitTarget == nil, "a picked set does not offer to split one favorite")
        finger.release(at: point)
        #expect(Library.shared.favoriteSplits.allSatisfy { split in
            !split.ids.contains(tabs[0].id) && !split.ids.contains(tabs[1].id)
        })
        #expect(Library.shared.favorites(in: profile).count == 3)
        #expect(Library.shared.favorites(in: profile).contains { $0.id == favorite.id })
        #expect(tabs.allSatisfy { tab in
            tab.bookmarkID.map { Library.shared.isFavorite($0) } ?? false
        })
    }

    /// A lone pinned folder over another window's Tabs section shows no place there and does nothing on release.
    /// Main has no single-folder drop there, and the user asked for that no-op instead of dissolving the folder.
    @Test func aLoneFolderDroppedOnAnotherWindowsTabsStaysPut() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let sourceSpace = Library.shared.addSpace(name: "Folder tabs source").id
        let targetSpace = Library.shared.addSpace(name: "Folder tabs target").id
        let page = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/folder-tabs-page")!,
                                                           title: "Folder Tabs Page", to: sourceSpace))
        let folder = try #require(Library.shared.addFolder(named: "Folder Tabs", with: [page.id], in: sourceSpace))
        let sourceManager = TabManager(spaceID: sourceSpace)
        let targetManager = TabManager(spaceID: targetSpace)
        let targetTabs = ["a", "b"].map { name in
            targetManager.newTab(url: URL(string: "https://example.com/folder-tabs-\(name)")!,
                                 spaceID: targetSpace, select: false)
        }
        let targetOrder = targetManager.tabs(in: targetSpace).map(\.id)
        defer { targetTabs.forEach { $0.close() }; sourceManager.invalidate(); targetManager.invalidate() }
        let source = BrowserWindowController(tabManager: sourceManager, frame: NSRect(x: 0, y: 0, width: 640, height: 700))
        let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 640, y: 0, width: 640, height: 700))
        defer { source.window?.close(); target.window?.close() }
        let sourceWindow = try #require(source.window)
        let targetWindow = try #require(target.window)
        targetWindow.orderFrontRegardless()
        sourceWindow.orderFrontRegardless()
        source.sidebar.reloadSpaces(current: sourceSpace)
        source.sidebar.layoutSubtreeIfNeeded()
        target.sidebar.reloadSpaces(current: targetSpace)
        target.sidebar.layoutSubtreeIfNeeded()
        let sourceList = source.sidebar.list
        let targetList = target.sidebar.list
        sourceList.layoutSubtreeIfNeeded()
        targetList.layoutSubtreeIfNeeded()
        let row = try #require(sourceList.folderRow(folder.id))
        let tabRow = try #require(targetList.tabRow(targetTabs[0].id))
        let (finger, start) = try beginRowDrag(row, in: sourceWindow)
        defer { TouchCarry.starting = nil }
        finger.move(to: start)
        let targetPoint = tabRow.convert(NSPoint(x: tabRow.bounds.midX, y: tabRow.bounds.midY), to: nil)
        let sourcePoint = sourceWindow.convertPoint(fromScreen: targetWindow.convertPoint(toScreen: targetPoint))
        finger.move(to: sourcePoint)
        #expect(targetList.externalDropTarget == nil, "a single folder has no Tabs drop in another window")
        #expect(targetList.lineScreenRect == nil, "no line should invite that drop")
        finger.release(at: sourcePoint)
        #expect(Library.shared.spaceID(ofFolder: folder.id) == sourceSpace)
        #expect(Library.shared.allBookmarkIDs(inFolder: folder.id) == [page.id])
        #expect(targetManager.tabs(in: targetSpace).map(\.id) == targetOrder)
    }


    /// A folder dropped on another profile's space dot asks first, even when none of its pages is loaded. Cancel
    /// leaves it in its source profile and returns to its source space; confirm moves it.
    @Test func aFolderDroppedOnAnotherProfileSpaceDotAsksAndCancelReturnsToItsSpace() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        let work = try #require(Library.shared.addFolder(named: "Work", with: [], in: personal))
        let otherProfile = Library.shared.addProfile(name: "Folder dot profile")
        let other = Library.shared.addSpace(name: "Folder dot space", profile: otherProfile.id).id
        let manager = TabManager(spaceID: personal)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        manager.showSpaceKeepingPage(other)
        controller.listMoveFolder(work.id, to: Int.max, in: other, parent: nil)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "moving a folder across profiles asks first")
        #expect(Library.shared.spaceID(ofFolder: work.id) == personal, "nothing moves before the answer")
        #expect(Library.shared.folders(in: other).isEmpty)
        sheet.debugCancel()
        #expect(Library.shared.spaceID(ofFolder: work.id) == personal)
        #expect(manager.currentSpaceID == personal, "Cancel returns to the source space")

        controller.listMoveFolder(work.id, to: Int.max, in: other, parent: nil)
        let confirm = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last)
        confirm.debugConfirm()
        #expect(Library.shared.spaceID(ofFolder: work.id) == other)
    }

    /// A single folder dragged into another profile's window asks there, then lands in that window's profile. Cancel
    /// leaves it in its source window and profile.
    @Test func aFolderDraggedToAnotherProfileWindowAsksAndMovesOnce() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        let page = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/cross-window-folder")!,
                                                           title: "Cross Window Page", to: personal))
        let folder = try #require(Library.shared.addFolder(named: "Cross Window Folder", with: [page.id], in: personal))
        let otherProfile = Library.shared.addProfile(name: "Cross window folder profile")
        let other = Library.shared.addSpace(name: "Cross window folder space", profile: otherProfile.id).id
        let sourceManager = TabManager(spaceID: personal)
        let targetManager = TabManager(spaceID: other)
        defer { sourceManager.invalidate(); targetManager.invalidate() }
        let source = BrowserWindowController(tabManager: sourceManager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
        defer { source.window?.close(); target.window?.close() }
        source.window?.orderFront(nil)
        target.window?.orderFront(nil)
        let drop = SidebarDrop(section: .bookmarks, index: 0, folder: nil,
                               place: .gap(above: nil, below: nil, depth: 0))

        _ = target.listMovePickedToWindow([.folder(folder.id)], around: .folder(folder.id), to: drop, from: source)
        let sheet = try #require(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "the cross-profile folder drop asks once")
        #expect(Library.shared.spaceID(ofFolder: folder.id) == personal, "nothing moves before the answer")
        sheet.debugCancel()
        #expect(Library.shared.spaceID(ofFolder: folder.id) == personal, "cancel leaves it in its profile")
        #expect(Library.shared.folders(in: other).isEmpty)
        try await until { target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.isEmpty }

        _ = target.listMovePickedToWindow([.folder(folder.id)], around: .folder(folder.id), to: drop, from: source)
        let confirm = try #require(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last)
        confirm.debugConfirm()
        #expect(Library.shared.spaceID(ofFolder: folder.id) == other, "confirm moves it to the target profile")
        #expect(Library.shared.folders(in: other).map(\.id) == [folder.id])
        #expect(Library.shared.allBookmarkIDs(inFolder: folder.id) == [page.id])
    }

    /// A folder row dragged with the pointer from one profile's window into another profile's pinned rows asks there
    /// once, then lands in the target window's profile.
    @Test func aFolderDraggedWithThePointerToAnotherProfileWindowAsksAndLands() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = false
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        let p1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pointer-folder-1")!,
                                                         title: "P1", to: personal))
        let folder = try #require(Library.shared.addFolder(named: "Pointer Folder", with: [p1.id], in: personal))
        let otherProfile = Library.shared.addProfile(name: "Pointer folder profile")
        let other = Library.shared.addSpace(name: "Pointer folder space", profile: otherProfile.id).id
        let t1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pointer-target-1")!,
                                                         title: "T1", to: other))
        let t2 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pointer-target-2")!,
                                                         title: "T2", to: other))
        let t0 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pointer-target-0")!,
                                                         title: "T0", to: other))
        let sourceManager = TabManager(spaceID: personal)
        let targetManager = TabManager(spaceID: other)
        defer { sourceManager.invalidate(); targetManager.invalidate() }
        let source = BrowserWindowController(tabManager: sourceManager, frame: NSRect(x: 0, y: 0, width: 640, height: 700))
        let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 640, y: 0, width: 640, height: 700))
        defer { source.window?.close(); target.window?.close() }
        let sourceWindow = try #require(source.window)
        let targetWindow = try #require(target.window)
        targetWindow.orderFrontRegardless()
        sourceWindow.orderFrontRegardless()
        source.sidebar.reloadSpaces(current: personal)
        source.sidebar.layoutSubtreeIfNeeded()
        let sourceList = source.sidebar.list
        sourceList.layoutSubtreeIfNeeded()
        target.sidebar.reloadSpaces(current: other)
        target.sidebar.layoutSubtreeIfNeeded()
        let targetList = target.sidebar.list
        targetList.layoutSubtreeIfNeeded()
        let row = try #require(sourceList.folderRow(folder.id))
        let (finger, start) = try beginRowDrag(row, in: sourceWindow)
        defer { TouchCarry.starting = nil }
        finger.move(to: start)
        let seam = try rowGapPoint(in: targetList, above: "pin:T2", below: "pin:T0", x: 20)
        let targetScreen = targetWindow.convertPoint(toScreen: seam)
        let sourcePoint = sourceWindow.convertPoint(fromScreen: targetScreen)
        #expect(SidebarListView.list(at: targetScreen)?.0 === target, "the pointer is over the target window")
        finger.move(to: sourcePoint)
        #expect(targetList.lineScreenRect != nil, "the pinned line shows in the target window")
        finger.release(at: sourcePoint)
        let sheet = try #require(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "the cross-profile folder drag asks in the target window")
        sheet.debugConfirm()
        #expect(Library.shared.spaceID(ofFolder: folder.id) == other)
        #expect(Library.shared.allBookmarkIDs(inFolder: folder.id) == [p1.id])
        #expect(Library.shared.bookmarks(in: other).contains { $0.id == t1.id || $0.id == t2.id || $0.id == t0.id })
    }

    /// A pinned page whose page is loaded dragged into another profile's window asks the same profile question as a
    /// drop on its space dot. Cancel leaves it in its source window and profile; confirm moves it.
    @Test func aPinnedPageDraggedToAnotherProfileWindowAsksLikeTheSpaceDot() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        let page = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/cross-window-pin")!,
                                                           title: "Cross Window Pin", to: personal))
        let otherProfile = Library.shared.addProfile(name: "Cross window profile")
        let other = Library.shared.addSpace(name: "Cross window space", profile: otherProfile.id).id
        let sourceManager = TabManager(spaceID: personal)
        let targetManager = TabManager(spaceID: other)
        defer { sourceManager.invalidate(); targetManager.invalidate() }
        let tab = Tab(url: page.url, title: page.title, spaceID: personal)
        sourceManager.adoptBookmarkTab(tab, bookmarkID: page.id)
        tab.ensureWebView()
        defer { tab.close() }
        let source = BrowserWindowController(tabManager: sourceManager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
        defer { source.window?.close(); target.window?.close() }
        source.window?.orderFront(nil)
        target.window?.orderFront(nil)
        let drop = SidebarDrop(section: .bookmarks, index: 0, folder: nil,
                               place: .gap(above: nil, below: nil, depth: 0))

        _ = target.takePinned(page.id, from: source, to: drop, at: .zero)
        let sheet = try #require(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "the cross-profile window drop asks like the space dot")
        #expect(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.count == 1)
        #expect(Library.shared.spaceID(ofBookmark: page.id) == personal, "nothing moves before the answer")
        #expect(sourceManager.bookmarkTab(for: page.id) === tab)
        sheet.debugCancel()
        #expect(Library.shared.spaceID(ofBookmark: page.id) == personal, "cancel leaves it in its profile")
        #expect(sourceManager.bookmarkTab(for: page.id) === tab)
        #expect(targetManager.bookmarkTab(for: page.id) == nil)
        try await until { target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.isEmpty }
        #expect(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.isEmpty)

        _ = target.takePinned(page.id, from: source, to: drop, at: .zero)
        let confirm = try #require(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last)
        confirm.debugConfirm()
        #expect(Library.shared.spaceID(ofBookmark: page.id) == other, "confirm moves it to the target profile")
        #expect(targetManager.bookmarkTab(for: page.id) != nil)
        #expect(sourceManager.bookmarkTab(for: page.id) == nil)
    }

    /// Waits up to two seconds for a sheet's fade-out to take it away.
    private func until(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(2)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
    }

    /// A floating drag panel in front of the target window does not hide its sidebar list.
    @Test func aPanelInFrontOfTheTargetWindowDoesNotHideIt() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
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
