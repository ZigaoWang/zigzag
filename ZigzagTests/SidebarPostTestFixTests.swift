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

    /// Picked tabs dropped in another window's tabs land together where its line was, in their own order: before a tab,
    /// after the last and at the top. One ⌘Z sends them back.
    @Test func pickedTabsLandWhereTheOtherWindowsLineWas() throws {
        let before = Library.shared.snapshot
        let space = Library.shared.spaces[0].id
        clearPinned(in: space)
        defer { Library.shared.restore(before) }
        for (index, expected) in [(2, ["A", "B", "X", "Y", "C"]), (3, ["A", "B", "C", "X", "Y"]), (0, ["X", "Y", "A", "B", "C"])] {
            let a = TabManager(spaceID: space), b = TabManager(spaceID: space)
            defer { a.invalidate(); b.invalidate() }
            func tab(_ title: String, in manager: TabManager) -> Tab { Tab(url: URL(string: "https://example.com/\(title)"), title: title, spaceID: space) }
            let picked = ["X", "Y"].map { tab($0, in: a) }
            a.adopt([tab("Stays", in: a)] + picked, in: space)
            b.adopt(["A", "B", "C"].map { tab($0, in: b) }, in: space)
            let aw = BrowserWindowController(tabManager: a, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
            let bw = BrowserWindowController(tabManager: b, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
            defer { aw.window?.close(); bw.window?.close() }
            let drop = SidebarDrop(section: .tabs, index: index, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
            _ = bw.listMovePickedToWindow(picked.map { .tab($0.id) }, around: .tab(picked[0].id), to: drop, from: aw)
            #expect(b.tabs(in: space).map(\.displayTitle) == expected, "\(index)")
            #expect(a.tabs(in: space).map(\.displayTitle) == ["Stays"])
            bw.sidebarUndo.undo()
            #expect(b.tabs(in: space).map(\.displayTitle) == ["A", "B", "C"], "\(index)")
            #expect(a.tabs(in: space).map(\.displayTitle) == ["Stays", "X", "Y"], "\(index)")
        }
    }

    /// A tab and a pinned page picked together keep their order where the line was.
    @Test func aPickedTabAndPinnedPageLandTogetherInTheOtherWindow() throws {
        let before = Library.shared.snapshot
        let space = Library.shared.spaces[0].id
        clearPinned(in: space)
        defer { Library.shared.restore(before) }
        let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin")!, title: "Pin", to: space))
        let a = TabManager(spaceID: space), b = TabManager(spaceID: space)
        defer { a.invalidate(); b.invalidate() }
        func tab(_ title: String) -> Tab { Tab(url: URL(string: "https://example.com/\(title)"), title: title, spaceID: space) }
        let picked = tab("X")
        a.adopt([tab("Stays"), picked], in: space)
        b.adopt(["A", "B", "C"].map { tab($0) }, in: space)
        let aw = BrowserWindowController(tabManager: a, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        let bw = BrowserWindowController(tabManager: b, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
        defer { aw.window?.close(); bw.window?.close() }
        let drop = SidebarDrop(section: .tabs, index: 2, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
        _ = bw.listMovePickedToWindow([.bookmark(pin.id), .tab(picked.id)], around: .tab(picked.id), to: drop, from: aw)
        #expect(b.tabs(in: space).map(\.displayTitle) == ["A", "B", "Pin", "X", "C"])
        #expect(Library.shared.bookmark(pin.id) == nil)
    }

    /// Windows that share their tabs (#162): tabs picked in one and dropped in the other's list land at the line in their
    /// order, further down or up, and one ⌘Z puts them back.
    @Test(arguments: [(["A", "B"], 3, ["C", "A", "B", "D"]), (["C", "D"], 1, ["A", "C", "D", "B"]), (["A", "C"], 4, ["B", "D", "A", "C"])])
    func pickedTabsLandAtTheLineInAWindowSharingThem(picked: [String], line: Int, after: [String]) throws {
        let before = Library.shared.snapshot
        let space = Library.shared.spaces[0].id
        defer { Library.shared.restore(before) }
        let a = TabManager(spaceID: space), b = TabManager(spaceID: space)
        defer { a.invalidate(); b.invalidate() }
        TabStore.share([a, b])
        let tabs = ["A", "B", "C", "D"].map { Tab(url: URL(string: "https://example.com/\($0)"), title: $0, spaceID: space) }
        a.adopt(tabs, in: space)
        let aw = BrowserWindowController(tabManager: a, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        let bw = BrowserWindowController(tabManager: b, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
        defer { aw.window?.close(); bw.window?.close() }
        let rows = tabs.filter { picked.contains($0.displayTitle) }.map { SidebarItem.tab($0.id) }
        let drop = SidebarDrop(section: .tabs, index: line, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
        _ = bw.listMovePickedToWindow(rows, around: rows[0], to: drop, from: aw)
        #expect(b.tabs(in: space).map(\.displayTitle) == after)
        bw.sidebarUndo.undo()
        #expect(b.tabs(in: space).map(\.displayTitle) == ["A", "B", "C", "D"])
    }

    /// How a picked set goes to another space.
    enum WayThere: String, CaseIterable {
        case dot, menu, menuWithMore

        @MainActor func send(_ items: [SidebarItem], to space: UUID, in controller: BrowserWindowController) {
            switch self {
            case .dot: controller.listMovePickedToSpace(items, spaceID: space)
            case .menu: controller.moveMarked(items, to: space)
            case .menuWithMore: controller.movePickedSidebarSet(items, to: space)
            }
        }
    }

    /// Where the tabs that aren't picked are.
    enum Staying: String, CaseIterable { case below, above, nowhere }

    /// tabs.md: many picked tabs sent to another space with the one you're on, and an unloaded pinned page. The window
    /// goes straight on to the next tab that stays, or to none, and none of the others loads, there or back with ⌘Z.
    @Test(arguments: WayThere.allCases, Staying.allCases)
    func pickedTabsGoToAnotherSpaceWithoutOpeningOnTheWay(way: WayThere, staying: Staying) throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let other = Library.shared.addSpace(name: "Sent").id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        let tabs = try (0..<24).map { i in Tab(url: try #require(URL(string: "http://127.0.0.1:9/sent/\(i)")), title: "Sent \(i)", spaceID: space) }
        manager.adopt(tabs, in: space)
        let address = try #require(URL(string: "http://127.0.0.1:9/sent/pinned"))
        let mark = try #require(Library.shared.addBookmark(url: address, title: "Pinned", to: space))
        let pinned = Tab(url: mark.url, title: mark.title, spaceID: space)
        manager.adoptBookmarkTab(pinned, bookmarkID: mark.id)
        manager.select(tabs[12])
        let picked: [Tab], next: Tab?
        switch staying {
        case .below: (picked, next) = (Array(tabs[4..<20]), tabs[20])
        case .above: (picked, next) = (Array(tabs[4...]), tabs[3])
        case .nowhere: (picked, next) = (tabs, nil)
        }
        let undo = controller.sidebarUndo
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        way.send([.bookmark(mark.id)] + picked.map { .tab($0.id) }, to: other, in: controller)
        undo.endUndoGrouping()

        #expect(manager.tabs(in: other).map(\.id) == picked.map(\.id), "all there, in order")
        #expect(manager.tabs(in: space).map(\.id) == tabs.filter { !picked.contains($0) }.map(\.id))
        #expect(pinned.spaceID == other)
        #expect(manager.currentSpaceID == space && manager.selectedTab === next)
        func loaded() -> Set<UUID> { Set((tabs + [pinned]).filter { $0.webView != nil }.map(\.id)) }
        let shown = Set([tabs[12], next].compactMap { $0?.id })
        #expect(loaded() == shown, "only the one you were on and the one you're on now")
        undo.undo()
        #expect(manager.tabs(in: space).map(\.id) == tabs.map(\.id))
        #expect(manager.selectedTab === tabs[12] && pinned.spaceID == space)
        #expect(loaded() == shown)
    }

    /// A tab and the pinned page beside it, both picked: both go, and the window stays in its space, on the next tab.
    @Test(arguments: WayThere.allCases, [true, false])
    func aTabAndThePinnedPageBesideItGoTogether(way: WayThere, onThePinnedPage: Bool) throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let other = Library.shared.addSpace(name: "Sent beside").id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        let address = try #require(URL(string: "http://127.0.0.1:9/beside"))
        let tabs = (0..<4).map { i in Tab(url: address.appendingPathComponent("\(i)"), title: "Beside \(i)", spaceID: space) }
        manager.adopt(tabs, in: space)
        let mark = try #require(Library.shared.addBookmark(url: address.appendingPathComponent("pinned"), title: "Pinned", to: space))
        let pinned = manager.pageTab(for: mark)
        manager.makeSplit(tabs[1], with: pinned)
        manager.select(onThePinnedPage ? pinned : tabs[1])
        #expect(manager.split(for: tabs[1])?.contains(pinned.id) == true)
        way.send([.bookmark(mark.id), .tab(tabs[1].id)], to: other, in: controller)
        #expect(tabs[1].spaceID == other && pinned.spaceID == other)
        #expect(manager.currentSpaceID == space && manager.selectedTab === tabs[2])
        #expect(tabs[0].webView == nil && tabs[3].webView == nil)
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
        #expect(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.isEmpty, "nothing loaded, nothing asked")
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
        #expect(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.isEmpty, "nothing loaded, nothing asked")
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
        #expect(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.isEmpty, "nothing loaded, nothing asked")
        #expect(manager.tabs(in: other).map(\.title) == ["Tabs First", "Tabs Second"])
        #expect(Library.shared.bookmarks(in: space).isEmpty)
        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
    }

    /// Picked pinned pages alone keep Unpin and have no second Move to Tabs; it turns them into tabs in one undo.
    @Test func rightClickUnpinTakesThePickedPinnedRows() throws {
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
        #expect(!menu.items.contains { $0.title == "Move to Tabs" })
        let unpin = try #require(menu.items.first { $0.title == "Unpin 3 Tabs" })
        runMenu(unpin)
        #expect(manager.tabs(in: space).map(\.title) == pins.map(\.title))
        #expect(Library.shared.bookmarks(in: space).isEmpty)
        controller.sidebarUndo.undo()
        #expect(Library.shared.bookmarks(in: space).map(\.title) == pins.map(\.title))
        #expect(manager.tabs(in: space).isEmpty)
    }


    /// A picked folder and page dropped on another profile's pinned rows after the dot switch land like the
    /// cross-window set, with the same order and subtree, and one undo; with nothing loaded, nothing asks.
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
        #expect(target1.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.isEmpty)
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
        #expect(source2.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.isEmpty)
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

    /// Right-click Move to Space moves an unloaded picked set to another profile without asking: nothing loaded
    /// carries over. One undo puts both back.
    @Test func rightClickMoveToSpaceAcrossProfilesMovesAnUnloadedPickedSetAtOnce() throws {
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
        #expect(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.isEmpty, "only loaded pages ask")
        #expect(Library.shared.spaceID(ofFolder: folder.id) == other)
        #expect(Library.shared.spaceID(ofBookmark: page.id) == other)
        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
    }

    /// A plain drag of one unmarked row is carried as before: no count, no deck.
    @Test func anUnmarkedSingleRowDragShowsNoCount() throws {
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
        #expect(list.debugCarriedBadgeText == nil)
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

    /// Nor does it split a tab's or a pinned page's row: on the row's middle the line shows, and the whole set lands
    /// there.
    @Test(arguments: [false, true])
    func aPickedTabSetDroppedOnARowsMiddleLandsThereWhole(onAPin: Bool) throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = false
        let space = Library.shared.spaces[0].id
        clearPinned(in: space)
        let pins = try ["P1", "P2"].map { try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/picked-middle-\($0)")!, title: $0, to: space)) }
        let manager = TabManager(spaceID: space)
        let tabs = (0..<4).map { Tab(url: URL(string: "https://example.com/picked-middle-\($0)")!, title: "T\($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        defer { tabs.forEach { $0.close() }; manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        controller.sidebar.reloadSpaces(current: space)
        controller.sidebar.layoutSubtreeIfNeeded()
        let list = controller.sidebar.list
        list.layoutSubtreeIfNeeded()
        let target = try #require(onAPin ? list.row(forBookmark: pins[0].id) : list.tabRow(tabs[0].id))
        let middle = target.convert(NSPoint(x: target.bounds.midX, y: target.bounds.midY), to: nil)
        // Just under the row's middle line, where one tab alone would be offered its half.
        let point = NSPoint(x: middle.x, y: middle.y - 2)
        list.mark(pages: [tabs[2], tabs[3]])
        #expect(list.marked.count == 2)
        let (finger, start) = try beginRowDrag(try #require(list.tabRow(tabs[2].id)), in: try #require(controller.window))
        defer { TouchCarry.starting = nil }
        finger.move(to: start)
        finger.move(to: point)
        #expect(list.debugSplitCandidate == nil && list.debugInsertionLine != nil, "the line, not half the row")
        finger.release(at: point)
        #expect(tabs.allSatisfy { manager.split(for: $0) == nil } && Library.shared.pinnedSplits(in: space).isEmpty, "nothing is split")
        if onAPin {
            #expect(Library.shared.bookmarks(in: space).map { Optional($0.id) } == [pins[0].id, tabs[2].bookmarkID, tabs[3].bookmarkID, pins[1].id])
        } else {
            #expect(manager.tabs(in: space).map(\.id) == [tabs[0].id, tabs[2].id, tabs[3].id, tabs[1].id])
        }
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


    /// A folder with no loaded page moves into another profile's window at once. With a loaded page inside, the
    /// window asks first, and Cancel leaves it where it was.
    @Test func aFolderIntoAnotherProfileWindowAsksOnlyForALoadedPage() async throws {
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
        func sheets() -> [ConfirmSheet] { target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet } }

        _ = target.listMovePickedToWindow([.folder(folder.id)], around: .folder(folder.id), to: drop, from: source)
        #expect(sheets().isEmpty, "nothing loaded, nothing asked")
        #expect(Library.shared.spaceID(ofFolder: folder.id) == other)
        #expect(Library.shared.allBookmarkIDs(inFolder: folder.id) == [page.id])

        target.sidebarUndo.undo()
        #expect(Library.shared.spaceID(ofFolder: folder.id) == personal)
        let tab = Tab(url: page.url, title: page.title, spaceID: personal)
        sourceManager.adoptBookmarkTab(tab, bookmarkID: page.id)
        tab.ensureWebView()
        defer { tab.close() }
        _ = target.listMovePickedToWindow([.folder(folder.id)], around: .folder(folder.id), to: drop, from: source)
        let sheet = try #require(sheets().last, "a loaded page inside asks first")
        #expect(Library.shared.spaceID(ofFolder: folder.id) == personal, "nothing moves before the answer")
        sheet.debugCancel()
        #expect(Library.shared.spaceID(ofFolder: folder.id) == personal, "cancel leaves it in its profile")
        try await until { sheets().isEmpty }
    }

    /// A folder row dragged with the pointer from one profile's window into another profile's pinned rows lands in
    /// the target window's profile; with nothing loaded, nothing asks.
    @Test func aFolderDraggedWithThePointerToAnotherProfileWindowLands() throws {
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
        // The target in front: on a small screen the two are moved over each other, all but the row that's dragged.
        sourceWindow.orderFrontRegardless()
        targetWindow.orderFrontRegardless()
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
        #expect(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.isEmpty, "nothing loaded, nothing asked")
        #expect(Library.shared.spaceID(ofFolder: folder.id) == other)
        #expect(Library.shared.allBookmarkIDs(inFolder: folder.id) == [p1.id])
        #expect(Library.shared.bookmarks(in: other).contains { $0.id == t1.id || $0.id == t2.id || $0.id == t0.id })
    }

    /// Waits up to two seconds for a sheet's fade-out to take it away.
    private func until(_ condition: () -> Bool) async throws {
        let deadline = Date().addingTimeInterval(2)
        while !condition(), Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
    }
}


extension SidebarPostTestFixTests {
    /// With Pinned tabs as tiles on, the pinned tiles grid lives inside the favorites scroll view, and its visible
    /// rect reaches over the favorites above it. A picked set of pinned rows dropped on a favorite card must go the
    /// favorite's way, not the pinned tiles'.
    @MainActor @Test func aPickedPinnedSetDroppedOnAFavoriteIsNotTakenByAShownPinnedTile() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let space = Library.shared.spaces[0].id
        clearPinned(in: space)
        let profile = Library.shared.profileID(ofSpace: space)
        let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/one-favorite")!,
                                                  title: "One Favorite", in: profile)
        let a = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin-a")!, title: "Pin A", to: space))
        let b = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin-b")!, title: "Pin B", to: space))
        let folder = try #require(Library.shared.addFolder(named: "Pinned Folder", with: [a.id, b.id], in: space))
        Library.shared.setFolderOpen(folder.id, true)
        _ = Library.shared.addBookmark(url: URL(string: "https://example.com/a-tile")!, title: "A Tile", to: space)
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        controller.sidebar.reloadSpaces(current: space)
        controller.sidebar.layoutSubtreeIfNeeded()
        let list = controller.sidebar.list
        list.layoutSubtreeIfNeeded()
        let grid = controller.sidebar.favorites
        grid.layoutSubtreeIfNeeded()
        let tiles = controller.sidebar.pinnedTiles
        tiles.layoutSubtreeIfNeeded()
        let tile = try #require(grid.tile(for: favorite.id))
        let point = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
        list.mark(pins: [a.id, b.id])
        #expect(list.marked.count == 2)
        let row = try #require(list.bookmarkRow(a.id) as? InteractiveView)
        let window = try #require(controller.window)
        let start = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [],
                                                   timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                   clickCount: 1, pressure: 1))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { TouchCarry.starting = nil }
        #expect(row.onDragStart?(down) == true)
        finger.move(to: start)
        finger.move(to: point)
        #expect(!tiles.isHidden, "a top-level tile shows")
        #expect(grid.isDropTarget, "the favorite grid takes the point, not the pinned tiles")
        #expect(!tiles.isDropTarget, "the pinned tiles must not take the favorite card's point")
        finger.release(at: point)
        #expect(Library.shared.favorites(in: profile).count == 3)
        #expect(Library.shared.isFavorite(a.id) && Library.shared.isFavorite(b.id))
    }
}

extension SidebarPostTestFixTests {
    /// Opens and loads a kept page, so a cross-profile move asks the profile question.
    private func loadPage(_ bookmark: Bookmark, in manager: TabManager) {
        manager.openBookmark(bookmark)
        _ = manager.bookmarkTab(for: bookmark.id)?.ensureWebView()
    }

    /// Starts a card drag through its tile's own drag start, with a touch carry that lets the test move and release it.
    private func beginCardDrag(_ tile: FavoriteTile, in window: NSWindow) throws -> (TouchCarry, NSPoint) {
        let start = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [],
                                                   timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                   clickCount: 1, pressure: 1))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(tile.onDragStart?(down) == true, "the card is picked up")
        return (finger, start)
    }


    /// The vertical seam between two cards in a grid, in window points.
    private func cardSeam(between first: UUID, and second: UUID, in grid: FavoritesView) throws -> NSPoint {
        let left = try #require(grid.tile(for: first))
        let right = try #require(grid.tile(for: second))
        let leftFrame = left.convert(left.bounds, to: grid)
        let rightFrame = right.convert(right.bounds, to: grid)
        return grid.convert(NSPoint(x: (leftFrame.maxX + rightFrame.minX) / 2, y: leftFrame.midY), to: nil)
    }


    /// Lets a space switch's animated list hand-off finish, so the list shows the new space's rows.
    private func settleHandOff(_ controller: BrowserWindowController) async throws {
        for _ in 0..<200 where controller.sidebar.debugIsHandingOff {
            try await Task.sleep(for: .milliseconds(20))
        }
        controller.sidebar.layoutSubtreeIfNeeded()
    }



    /// A favorite from one profile lands on another profile's Favorites grid: one question, then it is that
    /// profile's favorite at the slot it was dropped on.
    @Test func aFavoriteMovesIntoAnotherProfilesFavoritesAtTheSlot() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let personal = Library.shared.spaces[0].id
        let personalProfile = Library.shared.profileID(ofSpace: personal)
        let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/cross-fav")!, title: "Cross Fav", in: personalProfile)
        let otherProfile = Library.shared.addProfile(name: "Cross favorite profile")
        let other = Library.shared.addSpace(name: "Cross favorite space", profile: otherProfile.id).id
        let sourceManager = TabManager(spaceID: personal)
        let targetManager = TabManager(spaceID: other)
        defer { sourceManager.invalidate(); targetManager.invalidate() }
        let source = BrowserWindowController(tabManager: sourceManager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
        defer { source.window?.close(); target.window?.close() }
        source.window?.orderFront(nil)
        target.window?.orderFront(nil)
        target.sidebar.favorites.isDropTarget = true
        target.sidebar.favorites.reload(favorites: [], selectedID: nil, tabs: [:])
        loadPage(favorite, in: sourceManager)
        _ = target.takeFavorite(favorite, from: source, at: .zero)
        let sheet = try #require(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "the cross-profile favorite asks once")
        sheet.debugConfirm()
        #expect(Library.shared.isFavorite(favorite.id))
        #expect(Library.shared.profileID(ofFavorite: favorite.id) == otherProfile.id,
                "the favorite belongs to the target profile")
        #expect(Library.shared.favorites(in: otherProfile.id).contains { $0.id == favorite.id })
    }


    /// A pinned tile from another profile dropped on the target window's tiled pinned section asks once, then
    /// lands in the target space without a second sheet.
    @Test func aPinnedTileFromAnotherProfileAsksOnceAndLands() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let personal = Library.shared.spaces[0].id
        let page = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/cross-tile")!, title: "Cross Tile", to: personal))
        let otherProfile = Library.shared.addProfile(name: "Cross tile profile")
        let other = Library.shared.addSpace(name: "Cross tile space", profile: otherProfile.id).id
        let sourceManager = TabManager(spaceID: personal)
        let targetManager = TabManager(spaceID: other)
        defer { sourceManager.invalidate(); targetManager.invalidate() }
        let source = BrowserWindowController(tabManager: sourceManager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
        defer { source.window?.close(); target.window?.close() }
        source.window?.orderFront(nil)
        target.window?.orderFront(nil)
        target.sidebar.pinnedTiles.isDropTarget = true
        loadPage(page, in: sourceManager)
        _ = target.takePinned(page.id, from: source, at: .zero)
        let sheet = try #require(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "the first profile question is asked")
        sheet.debugConfirm()
        #expect(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.allSatisfy { $0 === sheet },
                "no second profile question appears after confirming")
        #expect(Library.shared.spaceID(ofBookmark: page.id) == other, "the tile lands in the target space")
    }


    /// A favorite let go on another profile's pinned tiles after the dot switch asks once and lands as a tile.
    @Test func aFavoriteDroppedOnAnotherProfilesPinnedTilesAsksOnce() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let personal = Library.shared.spaces[0].id
        let personalProfile = Library.shared.profileID(ofSpace: personal)
        let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/fav-to-tile")!, title: "Fav To Tile", in: personalProfile)
        let otherProfile = Library.shared.addProfile(name: "Fav tile profile")
        let other = Library.shared.addSpace(name: "Fav tile space", profile: otherProfile.id).id
        let manager = TabManager(spaceID: personal)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        controller.sidebar.reloadSpaces(current: personal)
        controller.sidebar.layoutSubtreeIfNeeded()
        let grid = controller.sidebar.favorites
        loadPage(favorite, in: manager)
        _ = grid.onDragMove?(favorite, .zero)
        controller.listSwitchSpaceDuringDrag(other)
        controller.sidebar.reloadSpaces(current: other)
        controller.sidebar.layoutSubtreeIfNeeded()
        controller.sidebar.pinnedTiles.isDropTarget = true
        _ = grid.onDrop?(favorite, .zero)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "the cross-profile drop asks once")
        #expect(Library.shared.isFavorite(favorite.id), "nothing moves before the answer")
        sheet.debugConfirm()
        #expect(Library.shared.spaceID(ofBookmark: favorite.id) == other)
        #expect(Library.shared.isPinnedTile(favorite.id))
    }


    /// A favorite let go on another profile's Tabs after the dot switch asks once and becomes a tab there.
    @Test func aFavoriteDroppedOnAnotherProfilesTabsAsksOnce() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let personal = Library.shared.spaces[0].id
        let personalProfile = Library.shared.profileID(ofSpace: personal)
        let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/fav-to-tab")!, title: "Fav To Tab", in: personalProfile)
        let otherProfile = Library.shared.addProfile(name: "Fav tab profile")
        let other = Library.shared.addSpace(name: "Fav tab space", profile: otherProfile.id).id
        let manager = TabManager(spaceID: personal)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        controller.sidebar.reloadSpaces(current: personal)
        controller.sidebar.layoutSubtreeIfNeeded()
        let grid = controller.sidebar.favorites
        loadPage(favorite, in: manager)
        _ = grid.onDragMove?(favorite, .zero)
        controller.listSwitchSpaceDuringDrag(other)
        let drop = SidebarDrop(section: .tabs, index: 0, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
        _ = controller.dropFavorite(favorite, at: .zero, to: drop)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "the cross-profile tab drop asks once")
        #expect(Library.shared.isFavorite(favorite.id), "nothing moves before the answer")
        sheet.debugConfirm()
        #expect(!Library.shared.isFavorite(favorite.id))
        #expect(manager.tabs(in: other).contains { $0.displayTitle == "Fav To Tab" })
    }



    /// A favorite carried to another profile's space dot, switched there, and let go on a seam of that profile's
    /// Favorites grid lands at the seam, asks once and takes one undo back.
    @Test func aFavoriteDroppedOnAnotherProfilesFavoritesSeamAfterTheDotSwitchMovesThere() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        let personalProfile = Library.shared.profileID(ofSpace: personal)
        let fa = Library.shared.addFavorite(url: URL(string: "https://example.com/dot-seam-fa")!, title: "FA", in: personalProfile)
        let fb = Library.shared.addFavorite(url: URL(string: "https://example.com/dot-seam-fb")!, title: "FB", in: personalProfile)
        let fc = Library.shared.addFavorite(url: URL(string: "https://example.com/dot-seam-fc")!, title: "FC", in: personalProfile)
        let otherProfile = Library.shared.addProfile(name: "Dot seam favorite profile")
        let other = Library.shared.addSpace(name: "Dot seam favorite space", profile: otherProfile.id).id
        let ofa = Library.shared.addFavorite(url: URL(string: "https://example.com/dot-seam-ofa")!, title: "OFA", in: otherProfile.id)
        let ofb = Library.shared.addFavorite(url: URL(string: "https://example.com/dot-seam-ofb")!, title: "OFB", in: otherProfile.id)
        let manager = TabManager(spaceID: personal)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        let starting = Library.shared.snapshot
        let window = try #require(controller.window)
        window.orderFrontRegardless()
        controller.sidebar.reloadSpaces(current: personal)
        controller.sidebar.layoutSubtreeIfNeeded()
        let grid = controller.sidebar.favorites
        #expect(grid.tileIDs == [fa.id, fb.id, fc.id])
        loadPage(fa, in: manager)
        let faTile = try #require(grid.tile(for: fa.id) as? FavoriteTile)
        let (finger, start) = try beginCardDrag(faTile, in: window)
        defer { TouchCarry.starting = nil }
        finger.move(to: start)
        let dot = try #require(controller.sidebar.dot(for: other))
        let dotPoint = dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil)
        finger.move(to: dotPoint)
        controller.listSwitchSpaceDuringDrag(other)
        controller.sidebar.reloadSpaces(current: other)
        controller.sidebar.layoutSubtreeIfNeeded()
        #expect(manager.currentSpaceID == other)
        #expect(grid.tileIDs == [ofa.id, ofb.id], "the grid shows the target profile's favorites")
        let seam = try cardSeam(between: ofa.id, and: ofb.id, in: grid)
        finger.move(to: seam)
        #expect(grid.dropIndex == 1)
        #expect(grid.debugDropState().contains("barHidden=false"), "the seam line shows")
        finger.release(at: seam)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "moving a favorite across profiles asks once")
        #expect(controller.root.overlay.subviews.filter { $0 is ConfirmSheet }.count == 1)
        #expect(Library.shared.profileID(ofFavorite: fa.id) == personalProfile, "nothing moves before the answer")
        sheet.debugConfirm()
        #expect(Library.shared.profileID(ofFavorite: fa.id) == otherProfile.id)
        #expect(Library.shared.favorites(in: otherProfile.id).map(\.id) == [ofa.id, fa.id, ofb.id])
        #expect(Library.shared.favorites(in: personalProfile).map(\.id) == [fb.id, fc.id])
        #expect(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.allSatisfy { $0 === sheet },
                "no second profile question")
        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting, "one undo puts the favorite back")
    }


    /// A pinned tile carried to another profile's space dot, switched there, and let go on a seam of that space's
    /// pinned-tile grid lands at the seam as a tile, asks once and takes one undo back.
    @Test func aPinnedTileDroppedOnAnotherProfilesPinnedTilesSeamAfterTheDotSwitchMovesThere() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        let f = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/dot-seam-tile-f")!, title: "F", to: personal))
        let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/dot-seam-tile-g")!, title: "G", to: personal))
        let otherProfile = Library.shared.addProfile(name: "Dot seam tile profile")
        let other = Library.shared.addSpace(name: "Dot seam tile space", profile: otherProfile.id).id
        let o1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/dot-seam-tile-o1")!, title: "O1", to: other))
        let o2 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/dot-seam-tile-o2")!, title: "O2", to: other))
        let manager = TabManager(spaceID: personal)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        let starting = Library.shared.snapshot
        let window = try #require(controller.window)
        window.orderFrontRegardless()
        controller.reloadPinnedTiles()
        controller.sidebar.reloadSpaces(current: personal)
        controller.sidebar.layoutSubtreeIfNeeded()
        let grid = controller.sidebar.pinnedTiles
        #expect(grid.tileIDs == [f.id, g.id])
        loadPage(f, in: manager)
        let fTile = try #require(grid.tile(for: f.id) as? FavoriteTile)
        let (finger, start) = try beginCardDrag(fTile, in: window)
        defer { TouchCarry.starting = nil }
        finger.move(to: start)
        let dot = try #require(controller.sidebar.dot(for: other))
        let dotPoint = dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil)
        finger.move(to: dotPoint)
        controller.listSwitchSpaceDuringDrag(other)
        controller.sidebar.reloadSpaces(current: other)
        controller.sidebar.layoutSubtreeIfNeeded()
        #expect(manager.currentSpaceID == other)
        #expect(grid.tileIDs == [o1.id, o2.id], "the grid shows the target space's pinned tiles")
        let seam = try cardSeam(between: o1.id, and: o2.id, in: grid)
        finger.move(to: seam)
        #expect(grid.dropIndex == 1)
        #expect(grid.debugDropState().contains("barHidden=false"), "the seam line shows")
        finger.release(at: seam)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "moving a tile across profiles asks once")
        #expect(controller.root.overlay.subviews.filter { $0 is ConfirmSheet }.count == 1)
        #expect(Library.shared.spaceID(ofBookmark: f.id) == personal, "nothing moves before the answer")
        sheet.debugConfirm()
        #expect(Library.shared.spaceID(ofBookmark: f.id) == other)
        #expect(Library.shared.bookmarks(in: other).map(\.id) == [o1.id, f.id, o2.id])
        #expect(Library.shared.isPinnedTile(f.id), "the pinned page stays a tile")
        #expect(Library.shared.bookmarks(in: personal).map(\.id) == [g.id])
        #expect(grid.tileIDs == [o1.id, f.id, o2.id])
        #expect(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.allSatisfy { $0 === sheet },
                "no second profile question")
        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting, "one undo puts the tile back")
    }


    /// A favorite and a pinned tile dropped on another window's card-grid seam land as the same dot-switch drops do,
    /// with one profile question, the same slot and one undo.
    @Test func crossWindowCardGridSeamDropsMatchDotSwitchDrops() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        let personalProfile = Library.shared.profileID(ofSpace: personal)
        let fa = Library.shared.addFavorite(url: URL(string: "https://example.com/cross-seam-fa")!, title: "FA", in: personalProfile)
        let fb = Library.shared.addFavorite(url: URL(string: "https://example.com/cross-seam-fb")!, title: "FB", in: personalProfile)
        let f = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/cross-seam-f")!, title: "F", to: personal))
        let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/cross-seam-g")!, title: "G", to: personal))
        let otherProfile = Library.shared.addProfile(name: "Cross seam profile")
        let other = Library.shared.addSpace(name: "Cross seam space", profile: otherProfile.id).id
        let ofa = Library.shared.addFavorite(url: URL(string: "https://example.com/cross-seam-ofa")!, title: "OFA", in: otherProfile.id)
        let ofb = Library.shared.addFavorite(url: URL(string: "https://example.com/cross-seam-ofb")!, title: "OFB", in: otherProfile.id)
        let o1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/cross-seam-o1")!, title: "O1", to: other))
        let o2 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/cross-seam-o2")!, title: "O2", to: other))
        let sourceManager = TabManager(spaceID: personal)
        let targetManager = TabManager(spaceID: other)
        defer { sourceManager.invalidate(); targetManager.invalidate() }
        let source = BrowserWindowController(tabManager: sourceManager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
        defer { source.window?.close(); target.window?.close() }
        let starting = Library.shared.snapshot
        let targetWindow = try #require(target.window)
        targetWindow.orderFrontRegardless()
        target.reloadPinnedTiles()
        target.sidebar.reloadSpaces(current: other)
        target.sidebar.layoutSubtreeIfNeeded()
        let favorites = target.sidebar.favorites
        #expect(favorites.tileIDs == [ofa.id, ofb.id])
        let favSeam = try cardSeam(between: ofa.id, and: ofb.id, in: favorites)
        let favScreen = targetWindow.convertPoint(toScreen: favSeam)
        let side = TabManager.RowPage.pinned(fa.id)
        #expect(target.hoverCardTargets(at: favScreen, carrying: side))
        #expect(favorites.dropIndex == 1)
        loadPage(fa, in: sourceManager)
        _ = target.takeFavorite(fa, from: source, at: favScreen)
        let favSheet = try #require(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last)
        #expect(target.root.overlay.subviews.filter { $0 is ConfirmSheet }.count == 1)
        favSheet.debugConfirm()
        #expect(Library.shared.favorites(in: otherProfile.id).map(\.id) == [ofa.id, fa.id, ofb.id])
        #expect(Library.shared.profileID(ofFavorite: fa.id) == otherProfile.id)
        target.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
        // Now the pinned tile across the target's pinned-tile seam.
        let tiles = target.sidebar.pinnedTiles
        #expect(tiles.tileIDs == [o1.id, o2.id])
        let tileSeam = try cardSeam(between: o1.id, and: o2.id, in: tiles)
        let tileScreen = targetWindow.convertPoint(toScreen: tileSeam)
        let pinnedSide = TabManager.RowPage.pinned(f.id)
        #expect(target.hoverCardTargets(at: tileScreen, carrying: pinnedSide))
        #expect(tiles.dropIndex == 1)
        loadPage(f, in: sourceManager)
        _ = target.takePinned(f.id, from: source, at: tileScreen)
        let tileSheet = try #require(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last)
        #expect(tileSheet !== favSheet)
        #expect(target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.allSatisfy { $0 === favSheet || $0 === tileSheet })
        tileSheet.debugConfirm()
        #expect(Library.shared.bookmarks(in: other).map(\.id) == [o1.id, f.id, o2.id])
        #expect(Library.shared.isPinnedTile(f.id))
        target.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
    }


    /// A favorite dropped on another profile's pinned-tile seam after the dot switch keeps the target slot, asks once
    /// and takes one undo back.
    @Test func aFavoriteDroppedOnAnotherProfilesPinnedTilesSeamAfterTheDotSwitchLandsAtTheSeam() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        let personalProfile = Library.shared.profileID(ofSpace: personal)
        let fa = Library.shared.addFavorite(url: URL(string: "https://example.com/fav-pin-seam")!, title: "FA", in: personalProfile)
        let fb = Library.shared.addFavorite(url: URL(string: "https://example.com/fav-pin-seam-fb")!, title: "FB", in: personalProfile)
        let otherProfile = Library.shared.addProfile(name: "Fav pin seam profile")
        let other = Library.shared.addSpace(name: "Fav pin seam space", profile: otherProfile.id).id
        let o1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/fav-pin-seam-o1")!, title: "O1", to: other))
        let o2 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/fav-pin-seam-o2")!, title: "O2", to: other))
        let manager = TabManager(spaceID: personal)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        let starting = Library.shared.snapshot
        let window = try #require(controller.window)
        window.orderFrontRegardless()
        controller.reloadPinnedTiles()
        controller.sidebar.reloadSpaces(current: personal)
        controller.sidebar.layoutSubtreeIfNeeded()
        let favorites = controller.sidebar.favorites
        loadPage(fa, in: manager)
        let faTile = try #require(favorites.tile(for: fa.id) as? FavoriteTile)
        let (finger, start) = try beginCardDrag(faTile, in: window)
        defer { TouchCarry.starting = nil }
        finger.move(to: start)
        let dot = try #require(controller.sidebar.dot(for: other))
        finger.move(to: dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil))
        controller.listSwitchSpaceDuringDrag(other)
        controller.sidebar.reloadSpaces(current: other)
        controller.sidebar.layoutSubtreeIfNeeded()
        let tiles = controller.sidebar.pinnedTiles
        #expect(tiles.tileIDs == [o1.id, o2.id])
        let seam = try cardSeam(between: o1.id, and: o2.id, in: tiles)
        finger.move(to: seam)
        #expect(tiles.isDropTarget)
        #expect(tiles.dropIndex == 1)
        finger.release(at: seam)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last,
                                 "moving a favorite onto another profile's pinned tiles asks once")
        #expect(controller.root.overlay.subviews.filter { $0 is ConfirmSheet }.count == 1)
        sheet.debugConfirm()
        #expect(Library.shared.bookmarks(in: other).map(\.id) == [o1.id, fa.id, o2.id])
        #expect(!Library.shared.isFavorite(fa.id))
        #expect(Library.shared.isPinnedTile(fa.id))
        #expect(Library.shared.favorites(in: personalProfile).map(\.id) == [fb.id])
        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
    }


    /// A pinned tile dropped on another profile's pinned rows after the dot switch lands as a row at the line, asks
    /// once, takes one undo back and cancels to the source space.
    @Test func aPinnedTileDroppedOnAnotherProfilesPinnedRowsAfterTheDotSwitchLandsAtTheLine() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        let f = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tile-row-f")!, title: "F", to: personal))
        let otherProfile = Library.shared.addProfile(name: "Tile row profile")
        let other = Library.shared.addSpace(name: "Tile row space", profile: otherProfile.id).id
        let o1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tile-row-o1")!, title: "O1", to: other))
        let o2 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tile-row-o2")!, title: "O2", to: other))
        Library.shared.showAsTile(false, [o1.id, o2.id])
        let manager = TabManager(spaceID: personal)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        let starting = Library.shared.snapshot
        let window = try #require(controller.window)
        window.orderFrontRegardless()
        controller.reloadPinnedTiles()
        controller.sidebar.reloadSpaces(current: personal)
        controller.sidebar.layoutSubtreeIfNeeded()
        let tiles = controller.sidebar.pinnedTiles
        loadPage(f, in: manager)
        let fTile = try #require(tiles.tile(for: f.id) as? FavoriteTile)
        let (finger, start) = try beginCardDrag(fTile, in: window)
        defer { TouchCarry.starting = nil }
        finger.move(to: start)
        let dot = try #require(controller.sidebar.dot(for: other))
        finger.move(to: dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil))
        controller.listSwitchSpaceDuringDrag(other)
        controller.sidebar.reloadSpaces(current: other)
        try await settleHandOff(controller)
        let list = controller.sidebar.list
        list.layoutSubtreeIfNeeded()
        let seam = try rowGapPoint(in: list, above: "pin:O1", below: "pin:O2", x: 30)
        finger.move(to: seam)
        #expect(list.debugExternalState().contains("section=bookmarks index=1"), "the line resolves between O1 and O2")
        finger.release(at: seam)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last)
        #expect(controller.root.overlay.subviews.filter { $0 is ConfirmSheet }.count == 1)
        sheet.debugConfirm()
        #expect(Library.shared.bookmarks(in: other).map(\.id) == [o1.id, f.id, o2.id])
        #expect(Library.shared.spaceID(ofBookmark: f.id) == other)
        #expect(!Library.shared.isPinnedTile(f.id), "a tile among the rows lands as a row")
        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
    }


    /// A pinned tile dropped on another profile's Tabs after the dot switch becomes a tab at the line, asks once and
    /// takes one undo back.
    @Test func aPinnedTileDroppedOnAnotherProfilesTabsAfterTheDotSwitchBecomesATab() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        let personal = Library.shared.spaces[0].id
        clearPinned(in: personal)
        let f = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tile-tab-f")!, title: "F", to: personal))
        let otherProfile = Library.shared.addProfile(name: "Tile tab profile")
        let other = Library.shared.addSpace(name: "Tile tab space", profile: otherProfile.id).id
        let o1 = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/tile-tab-o1")!, title: "O1", to: other))
        Library.shared.showAsTile(false, [o1.id])
        let manager = TabManager(spaceID: personal)
        defer { manager.invalidate() }
        _ = manager.newTab(url: URL(string: "https://example.com/tile-tab-existing")!, spaceID: other, select: false, title: "OTab")
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        let starting = Library.shared.snapshot
        let window = try #require(controller.window)
        window.orderFrontRegardless()
        controller.reloadPinnedTiles()
        controller.sidebar.reloadSpaces(current: personal)
        controller.sidebar.layoutSubtreeIfNeeded()
        let tiles = controller.sidebar.pinnedTiles
        loadPage(f, in: manager)
        let fTile = try #require(tiles.tile(for: f.id) as? FavoriteTile)
        let (finger, start) = try beginCardDrag(fTile, in: window)
        defer { TouchCarry.starting = nil }
        finger.move(to: start)
        let dot = try #require(controller.sidebar.dot(for: other))
        finger.move(to: dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil))
        controller.listSwitchSpaceDuringDrag(other)
        controller.sidebar.reloadSpaces(current: other)
        try await settleHandOff(controller)
        let list = controller.sidebar.list
        list.layoutSubtreeIfNeeded()
        let tabRow = try #require(list.debugRows().map(\.0).first { $0.hasPrefix("tab:") }, "an existing tab row")
        let seam = try rowGapPoint(in: list, above: tabRow, below: "newtab", x: 100)
        finger.move(to: seam)
        #expect(list.debugExternalState().contains("section=tabs"), "the tile over the Tabs section resolves as tabs")
        finger.release(at: seam)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.last)
        #expect(controller.root.overlay.subviews.filter { $0 is ConfirmSheet }.count == 1)
        sheet.debugConfirm()
        #expect(Library.shared.spaceID(ofBookmark: f.id) == nil)
        #expect(manager.tabs(in: other).contains { $0.displayTitle == "F" })
        controller.sidebarUndo.undo()
        #expect(Library.shared.snapshot == starting)
    }

}
