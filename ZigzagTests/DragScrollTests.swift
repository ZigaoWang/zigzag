import AppKit
import Testing
@testable import Zigzag

/// Scrolling the sidebar tree with the wheel or a trackpad during a drag: the step and its clamps, the tall list
/// moving under the pointer, the cards' grid taking the wheel instead, and Esc leaving the tree where it was.
@MainActor
@Suite(.serialized)
struct DragScrollTests {
    private func scrollEvent(dy: CGFloat, dx: CGFloat = 0, precise: Bool = true) -> NSEvent {
        let units: CGScrollEventUnit = precise ? .pixel : .line
        let cg = CGEvent(scrollWheelEvent2Source: nil, units: units, wheelCount: 2,
                         wheel1: Int32(dy), wheel2: Int32(dx), wheel3: 0)!
        if precise {
            cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: Double(dy))
            cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: Double(dx))
        }
        return NSEvent(cgEvent: cg)!
    }

    /// No pins, folders or favorites left by another suite.
    private func clearPinned(in space: UUID) {
        let profile = Library.shared.profileID(ofSpace: space)
        for favorite in Library.shared.favorites(in: profile) { Library.shared.removeBookmark(favorite.id) }
        for bookmark in Library.shared.bookmarks(in: space) { Library.shared.removeBookmark(bookmark.id) }
        for folder in Library.shared.folders(in: space) { Library.shared.removeFolder(folder.id) }
    }

    private func window(_ manager: TabManager, height: CGFloat = 520) -> BrowserWindowController {
        BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: height))
    }

    /// A list taller than its room: count pinned pages, in the order they were added.
    private func tallList(_ count: Int = 60, height: CGFloat = 520) throws -> (BrowserWindowController, TabManager, UUID, [Bookmark]) {
        let space = Library.shared.spaces[0].id
        clearPinned(in: space)
        var pages: [Bookmark] = []
        for index in 0..<count {
            pages.append(try #require(Library.shared.addBookmark(
                url: URL(string: "https://example.com/p\(index)")!, title: "P\(index)", to: space)))
        }
        let manager = TabManager(spaceID: space)
        let controller = window(manager, height: height)
        controller.window?.orderFront(nil)
        let list = controller.sidebar.list
        list.reload(animated: false)
        list.layoutSubtreeIfNeeded()
        return (controller, manager, space, pages)
    }

    // MARK: The helper

    @Test func theHelperFollowsTheWheelAndTheTrackpadAndClamps() {
        // A trackpad's pixels as they come; a wheel's line at four points a line, the direction the space dots use.
        #expect(DragScroll.step(for: scrollEvent(dy: 7)) == 7)
        #expect(DragScroll.step(for: scrollEvent(dy: -7)) == -7)
        #expect(DragScroll.step(for: scrollEvent(dy: 3, precise: false)) == 48)
        #expect(DragScroll.step(for: scrollEvent(dy: -3, precise: false)) == -48)
        // A horizontal swipe and no movement are nothing.
        #expect(DragScroll.step(for: scrollEvent(dy: 0, dx: 20)) == 0)
        #expect(DragScroll.step(for: scrollEvent(dy: 2, dx: 20)) == 0)
        #expect(DragScroll.step(for: scrollEvent(dy: 0, dx: 0)) == 0)
        // A positive step moves the clip up; both ends stop at the list's own limits.
        #expect(DragScroll.offset(current: 100, delta: 7, limit: 500) == 93)
        #expect(DragScroll.offset(current: 3, delta: 7, limit: 500) == 0)
        #expect(DragScroll.offset(current: 497, delta: -7, limit: 500) == 500)
        #expect(DragScroll.offset(current: 100, delta: 7, limit: 0) == 0)
    }

    // MARK: The tall list

    @Test func aScrollMovesTheClipAndTheDropTogether() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _, _) = try tallList()
        defer { manager.invalidate(); controller.window?.close() }
        let list = controller.sidebar.list

        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { finger.cancel() }
        #expect(list.debugBeginDrag("pin:P3"))
        // The middle of its own row is home, which takes nothing. One step leaves it, then the drop has a place.
        list.debugDragScroll(by: -80)
        let clipBefore = try #require(list.debugDragClipOffset())
        let indexBefore = try #require(list.debugDragDropIndex())

        // Two more steps down the list: the pointer stays, the rows move under it.
        for _ in 0..<2 { list.debugDragScroll(by: -80) }

        let clipAfter = try #require(list.debugDragClipOffset())
        #expect(clipAfter > clipBefore, "the clip moved down the list")
        let indexAfter = try #require(list.debugDragDropIndex())
        #expect(indexAfter > indexBefore, "the drop followed the rows under the pointer, now further down")
        // The line is drawn at the gap the drop resolved, not the one it had before the scroll.
        let anchor = try #require(list.debugDragLine())
        let drawn = try #require(list.debugInsertionLine)
        #expect(abs(drawn.midY - round(anchor.x)) <= 1)
        #expect(drawn.minX == SidebarListView.indent(depth: Int(anchor.y)))
    }

    // MARK: The cards' grid

    @Test func aScrollOverTheFavoritesGridMovesTheGridAndNotTheList() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, space, _) = try tallList(60, height: 420)
        defer { manager.invalidate(); controller.window?.close() }
        let profile = Library.shared.profileID(ofSpace: space)
        for index in 0..<45 {
            _ = Library.shared.addFavorite(url: URL(string: "https://example.com/f\(index)")!, title: "F\(index)", in: profile)
        }
        let sidebar = controller.sidebar
        sidebar.favorites.reload(favorites: Library.shared.favoriteTiles(in: profile), selectedID: nil, tabs: [:])
        sidebar.layoutSubtreeIfNeeded()
        let list = sidebar.list
        let grid = sidebar.favorites
        let scroll = sidebar.favoritesScroll
        #expect(grid.bounds.height > scroll.contentView.bounds.height + 1, "the cards scroll in their own room")

        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { finger.cancel() }
        #expect(list.debugBeginDrag("pin:P0"))

        // The pointer goes over the cards, where the first favorite's slot and the tiles are.
        let shown = scroll.convert(scroll.contentView.bounds, to: nil)
        finger.move(to: NSPoint(x: shown.midX, y: shown.midY))
        let listBefore = try #require(list.debugDragClipOffset())
        let gridBefore = scroll.contentView.bounds.origin.y

        list.debugDragScroll(by: -80)

        let gridAfter = scroll.contentView.bounds.origin.y
        #expect(gridAfter > gridBefore,
                "the cards' grid moved: \(gridBefore) -> \(gridAfter), clip \(scroll.contentView.bounds.height) of \(scroll.documentView?.bounds.height ?? -1)")
        #expect(try #require(list.debugDragClipOffset()) == listBefore, "the list underneath stayed still")
        #expect(grid.isDropTarget || sidebar.pinnedTiles.isDropTarget, "the cards still take the point")
    }

    // MARK: Esc

    @Test func escAfterAScrollLeavesTheTreeAlone() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, space, pages) = try tallList()
        defer { manager.invalidate(); controller.window?.close() }
        let list = controller.sidebar.list
        let order = Library.shared.bookmarks(in: space).map(\.id)

        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(list.debugBeginDrag("pin:P3"))
        for _ in 0..<3 { list.debugDragScroll(by: -80) }
        #expect(try #require(list.debugDragClipOffset()) > 0)
        // Esc: the drag ends with no drop, as the mouse's loop gives nil.
        finger.cancel()

        #expect(!list.isDragging)
        #expect(Library.shared.bookmarks(in: space).map(\.id) == order, "nothing moved")
        #expect(pages.count == order.count)
        #expect(list.debugInsertionLine == nil, "the line is gone")
    }
}


extension DragScrollTests {
    /// A drag carried over another window's list scrolls that list, and its line follows. The edge does the same.
    @Test func aDragOverAnotherWindowScrollsThatWindow() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let personal = Library.shared.spaces[0].id
        let targetSpace = Library.shared.addSpace(name: "Scroll target").id
        for index in 0..<60 {
            _ = Library.shared.addBookmark(url: URL(string: "https://example.com/scroll/\(index)")!,
                                           title: "S\(index)", to: targetSpace)
        }
        let sourceManager = TabManager(spaceID: personal)
        let targetManager = TabManager(spaceID: targetSpace)
        defer { sourceManager.invalidate(); targetManager.invalidate() }
        let source = BrowserWindowController(tabManager: sourceManager, frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 920, y: 0, width: 900, height: 520))
        defer { source.window?.close(); target.window?.close() }
        source.window?.orderFront(nil)
        target.window?.orderFront(nil)
        let sourceList = source.sidebar.list
        let targetList = target.sidebar.list
        let tab = sourceManager.newTab(url: URL(string: "https://drag.example/")!, spaceID: personal, select: false)
        sourceList.reload(animated: false)
        sourceList.layoutSubtreeIfNeeded()
        targetList.reload(animated: false)
        targetList.layoutSubtreeIfNeeded()
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { finger.cancel() }
        #expect(sourceList.debugBeginDrag(tab.displayTitle))
        let targetWindow = try #require(target.window)
        let middle = targetList.convert(NSPoint(x: targetList.bounds.midX, y: targetList.bounds.midY), to: nil)
        let targetScreen = targetWindow.convertPoint(toScreen: middle)
        finger.move(to: targetScreen)
        _ = targetList.externalHover(at: targetScreen, allowsPinned: true, carrying: .tab(tab.id))
        let clipBefore = try #require(targetList.debugDragClipOffset())
        #expect(targetList.externalScroll(by: -80) != nil, "the carried row still has a target")
        #expect(try #require(targetList.debugDragClipOffset()) > clipBefore, "the target list scrolled")
        // Held still at its foot, it keeps scrolling and the drop follows, once the wheel has rested.
        let foot = targetWindow.convertPoint(toScreen: edgePoint(targetList, fromTop: targetList.visibleRect.height - 6))
        targetList.externalHover(at: foot, allowsPinned: true, carrying: .tab(tab.id))
        #expect(!targetList.debugOutsideScrolling, "the wheel's step comes first")
        let clipDown = try #require(targetList.debugDragClipOffset()), drop = targetList.externalDropTarget
        let offset = try await edgeOffset(in: targetList, after: clipDown) { targetList.externalDropTarget != drop }
        #expect(targetList.debugOutsideScrolling)
        #expect(offset > clipDown + 20, "held still, it kept scrolling")
        #expect(targetList.externalDropTarget != drop, "the drop follows the rows")
        targetList.externalHover(at: nil)
        #expect(!targetList.debugOutsideScrolling)
        finger.cancel()
    }

    /// The line just under an open group's name is set in: a favorite, or a tab from another window, let go there is the
    /// group's first tab, as a row of the same list is; ⌘Z puts each back.
    @Test func whatIsLetGoUnderAGroupsNameJoinsIt() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Grouped").id
        let manager = TabManager(spaceID: space), elsewhere = TabManager(spaceID: space)
        defer { manager.invalidate(); elsewhere.invalidate() }
        let target = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        let source = BrowserWindowController(tabManager: elsewhere, frame: NSRect(x: 920, y: 0, width: 900, height: 520))
        defer { source.window?.close(); target.window?.close() }
        source.window?.orderFront(nil)
        target.window?.orderFront(nil)
        let address = try #require(URL(string: "http://127.0.0.1:9/grouped"))
        let own = (0..<3).map { Tab(url: address.appending(path: "own\($0)"), title: "Own \($0)", spaceID: space) }
        manager.adopt(own, in: space)
        let group = try #require(manager.makeGroup(with: [own[1], own[2]], name: "Group"))
        let favorite = Library.shared.addFavorite(url: address.appending(path: "tile"), title: "Tile", in: manager.profile.id)
        let visitor = Tab(url: address.appending(path: "visitor"), title: "Visitor", spaceID: space)
        elsewhere.adopt([visitor], in: space)
        let list = target.sidebar.list, window = try #require(target.window)
        list.reload(animated: false)
        target.sidebar.layoutSubtreeIfNeeded()
        let name = try #require(list.debugFrame(of: .tabGroup(group)))
        let under = window.convertPoint(toScreen: list.convert(NSPoint(x: name.midX, y: name.maxY - 1), to: nil))

        let drop = try #require(list.externalHover(at: under, allowsPinned: false, carrying: .tab(visitor.id)))
        #expect(drop.section == .tabs && drop.group == group)
        list.externalHover(at: nil)
        #expect(source.listMoveToWindow([visitor], controller: target, index: drop.index, joining: drop.group))
        #expect(manager.tabs(inGroup: group).map(\.title) == ["Visitor", "Own 1", "Own 2"])
        target.sidebarUndo.undo()
        #expect(elsewhere.tabs(in: space).contains { $0 === visitor })
        #expect(manager.tabs(inGroup: group).map(\.title) == ["Own 1", "Own 2"])

        let grid = target.sidebar.favorites
        #expect(grid.onDragMove?(favorite, under) == true)
        #expect(list.externalDropTarget?.group == group)
        #expect(grid.onDrop?(favorite, under).handled == true)
        grid.onDragEnd?(false)
        #expect(Library.shared.bookmark(favorite.id) == nil)
        #expect(manager.tabs(inGroup: group).map(\.url) == [favorite.url, own[1].url, own[2].url])
        target.sidebarUndo.undo()
        #expect(Library.shared.isFavorite(favorite.id))
        #expect(manager.tabs(inGroup: group).map(\.title) == ["Own 1", "Own 2"])
    }

    /// A row held over a space on another profile opens it with that profile's favorites, so it's dropped among the
    /// ones you see.
    @Test func aSpaceOpenedWhileCarryingShowsItsOwnFavorites() throws {
        let library = Library.shared
        let before = library.snapshot
        let home = library.addSpace(name: "Home", ownProfile: true).id
        let work = library.addSpace(name: "Work", ownProfile: true).id
        let profiles = [home, work].map { library.profileID(ofSpace: $0) }
        defer {
            // A library snapshot restores space assignments but leaves the new profiles behind.
            library.restore(before)
            for id in profiles where library.removeProfile(id) {
                library.finishedRemovingProfile(id)
            }
        }
        let manager = TabManager(spaceID: home)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 520))
        defer { controller.window?.close() }
        let address = try #require(URL(string: "http://127.0.0.1:9/favorites"))
        let theirs = Library.shared.addFavorite(url: address.appending(path: "work"), title: "Work", in: Library.shared.profileID(ofSpace: work))
        let yours = Library.shared.addFavorite(url: address.appending(path: "home"), title: "Home", in: Library.shared.profileID(ofSpace: home))
        let grid = controller.sidebar.favorites
        #expect(grid.tile(for: yours.id) != nil && grid.tile(for: theirs.id) == nil)
        controller.listSwitchSpaceDuringDrag(work)
        #expect(grid.tile(for: theirs.id) != nil && grid.tile(for: yours.id) == nil)
        controller.listSwitchSpaceDuringDrag(home)
        #expect(grid.tile(for: yours.id) != nil && grid.tile(for: theirs.id) == nil)
        // Carried to another profile's space, the grid shows that profile's favorites, so the tile can be dropped
        // among them as on its own.
        grid.debugCarry(true)
        defer { grid.debugCarry(false) }
        controller.listSwitchSpaceDuringDrag(work)
        #expect(grid.tile(for: theirs.id) != nil && grid.tile(for: yours.id) == nil)
    }

    /// A favorite carried over the tab list: the wheel moves the list under it, and held at an edge it scrolls.
    @Test func aFavoriteCarriedOverTheListScrollsIt() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, space, _) = try tallList()
        defer { manager.invalidate(); controller.window?.close() }
        let profile = Library.shared.profileID(ofSpace: space)
        let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/tile")!, title: "Tile", in: profile)
        let sidebar = controller.sidebar, list = sidebar.list
        sidebar.favorites.reload(favorites: Library.shared.favoriteTiles(in: profile), selectedID: nil, tabs: [:])
        sidebar.layoutSubtreeIfNeeded()
        let grid = sidebar.favorites, window = try #require(controller.window)
        let middle = window.convertPoint(toScreen: edgePoint(list, fromTop: list.visibleRect.height / 2))
        #expect(grid.onDragMove?(favorite, middle) == true)
        #expect(!list.debugOutsideScrolling)
        let start = try #require(list.debugDragClipOffset())
        grid.onDragScroll?(-80)
        #expect(try #require(list.debugDragClipOffset()) == start + 80, "the wheel moves the list")
        hold(0.4)

        let foot = window.convertPoint(toScreen: edgePoint(list, fromTop: list.visibleRect.height - 6))
        _ = grid.onDragMove?(favorite, foot)
        #expect(list.debugOutsideScrolling)
        hold(0.3)
        #expect(try #require(list.debugDragClipOffset()) > start + 100, "held still at the foot, it kept scrolling")
        grid.onDragEnd?(true)
        #expect(!list.debugOutsideScrolling)
        let end = try #require(list.debugDragClipOffset())
        hold(0.2)
        #expect(try #require(list.debugDragClipOffset()) == end)
    }
}


extension DragScrollTests {
    /// The top edge is all rows once the list has scrolled down, and it still scrolls.
    @Test func theEdgeScrollWorksOverRowsAtTheTopAndBottom() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _, _) = try tallList()
        defer { manager.invalidate(); controller.window?.close() }
        let list = controller.sidebar.list
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { finger.cancel() }
        #expect(list.debugBeginDrag("pin:P3"))

        // Down the list, so there are rows above the visible top and none are the space's name.
        list.debugDragScroll(by: -300)
        Thread.sleep(forTimeInterval: 0.4)
        let atDown = try #require(list.debugDragClipOffset())
        func point(_ fromTop: CGFloat) -> NSPoint {
            let local = NSPoint(x: list.bounds.midX, y: list.visibleRect.minY + fromTop)
            // A finger moves in window points, not screen points.
            return list.convert(local, to: nil)
        }

        finger.move(to: point(10))
        let afterTop = try #require(list.debugDragClipOffset())
        #expect(afterTop < atDown, "the top edge scrolls up over a row: \(atDown) -> \(afterTop)")

        finger.move(to: point(list.visibleRect.height - 10))
        let afterBottom = try #require(list.debugDragClipOffset())
        #expect(afterBottom > afterTop, "the bottom edge scrolls down over a row: \(afterTop) -> \(afterBottom)")
    }
}


extension DragScrollTests {
    /// A wheel step reads the target as a move to the same place does, and back over the carried row takes nothing.
    @Test func aScrollResolvesAsAMoveToThePointerDoes() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, space, _) = try tallList()
        defer { manager.invalidate(); controller.window?.close() }
        let list = controller.sidebar.list
        let window = try #require(controller.window)
        let order = Library.shared.bookmarks(in: space).map(\.id)
        let row = try #require(list.debugRows().first { $0.0 == "pin:P3" })
        let home = NSPoint(x: row.1.midX, y: window.frame.height - row.1.midY)

        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { finger.cancel() }
        #expect(list.debugBeginDrag("pin:P3"))
        list.debugDragScroll(by: -80)
        let scrolled = (list.debugDragDropIndex(), list.debugDragSection(), list.debugInsertionLine)
        finger.move(to: home)
        #expect(list.debugDragDropIndex() == scrolled.0)
        #expect(list.debugDragSection() == scrolled.1)
        #expect(list.debugInsertionLine == scrolled.2)

        list.debugDragScroll(by: 80)
        #expect(list.debugDragDropIndex() == nil, "over the carried row nothing takes the drop")
        #expect(list.debugInsertionLine == nil)
        finger.release(at: home)
        #expect(Library.shared.bookmarks(in: space).map(\.id) == order, "nothing moved")
    }
}


extension DragScrollTests {
    /// Lets the run loop go on with no input, as a pointer or finger held still.
    private func hold(_ seconds: TimeInterval) {
        RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    }

    private func edgePoint(_ list: SidebarListView, fromTop: CGFloat) -> NSPoint {
        list.convert(NSPoint(x: list.bounds.midX, y: list.visibleRect.minY + fromTop), to: nil)
    }

    /// Held still at the bottom edge, the list goes on scrolling with no further moves, and stops once it leaves.
    @Test func aDragHeldAtTheEdgeKeepsScrollingUntilItLeaves() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _, _) = try tallList()
        defer { manager.invalidate(); controller.window?.close() }
        let list = controller.sidebar.list
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { finger.cancel() }
        #expect(list.debugBeginDrag("pin:P3"))

        finger.move(to: edgePoint(list, fromTop: list.visibleRect.height - 6))
        #expect(list.debugEdgeScrolling)
        let moved = try #require(list.debugDragClipOffset())
        hold(0.3)
        let held = try #require(list.debugDragClipOffset())
        #expect(held > moved + 20, "held still, it kept scrolling: \(moved) -> \(held)")
        #expect(list.debugDragDropIndex() != nil, "the drop follows the rows")

        // Back to the middle: the edge's scroll stops.
        finger.move(to: edgePoint(list, fromTop: list.visibleRect.height / 2))
        #expect(!list.debugEdgeScrolling)
        let left = try #require(list.debugDragClipOffset())
        hold(0.2)
        #expect(try #require(list.debugDragClipOffset()) == left)
    }

    /// Held at the top with the list already there, nothing scrolls and the scroll stops.
    @Test func theEdgeScrollStopsAtTheListsEnd() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _, _) = try tallList()
        defer { manager.invalidate(); controller.window?.close() }
        let list = controller.sidebar.list
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { finger.cancel() }
        #expect(list.debugBeginDrag("pin:P3"))
        #expect(try #require(list.debugDragClipOffset()) == 0)

        finger.move(to: edgePoint(list, fromTop: 6))
        hold(0.2)
        #expect(try #require(list.debugDragClipOffset()) == 0)
        #expect(!list.debugEdgeScrolling, "at the end it stops")
    }

    /// Let go or called off with Esc at the edge: the list stops where it is.
    @Test func theEdgeScrollEndsWithTheDrag() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, space, _) = try tallList()
        defer { manager.invalidate(); controller.window?.close() }
        let list = controller.sidebar.list
        let order = Library.shared.bookmarks(in: space).map(\.id)

        for esc in [true, false] {
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(list.debugBeginDrag("pin:P3"))
            let edge = edgePoint(list, fromTop: list.visibleRect.height - 6)
            finger.move(to: edge)
            hold(0.1)
            if esc { finger.cancel() } else { finger.release(at: edge) }
            #expect(!list.isDragging)
            #expect(!list.debugEdgeScrolling)
            let ended = try #require(list.debugDragClipOffset())
            hold(0.2)
            #expect(try #require(list.debugDragClipOffset()) == ended, "nothing scrolls after the drag")
        }
        #expect(Library.shared.bookmarks(in: space).count == order.count)
    }

    /// The wheel hands back to a view display link. A covered window can miss
    /// frames even after the main queue has restarted the link.
    private func edgeOffset(in list: SidebarListView, after start: CGFloat, ready: () -> Bool = { true }) async throws -> CGFloat {
        let deadline = Date().addingTimeInterval(2)
        var offset = try #require(list.debugDragClipOffset())
        while (offset <= start + 20 || !ready()) && Date() < deadline {
            try await Task.sleep(for: .milliseconds(20))
            offset = try #require(list.debugDragClipOffset())
        }
        return offset
    }

    /// A wheel step at the edge has the list for 0.3 seconds; then the edge's own scroll takes over again.
    @Test func theWheelHasTheEdgeForAMoment() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _, _) = try tallList()
        defer { manager.invalidate(); controller.window?.close() }
        let window = try #require(controller.window)
        let list = controller.sidebar.list
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { finger.cancel() }
        #expect(list.debugBeginDrag("pin:P3"))

        finger.move(to: edgePoint(list, fromTop: list.visibleRect.height - 6))
        try #require(list.debugEdgeScrolling, "the drag reached the bottom edge")
        list.debugDragScroll(by: -20)
        #expect(!list.debugEdgeScrolling)
        let wheeled = try #require(list.debugDragClipOffset())
        // Awaited, so the main queue runs the handover as it does in the app.
        try await Task.sleep(for: .milliseconds(150))
        #expect(try #require(list.debugDragClipOffset()) == wheeled, "the edge waits while the wheel is coming")
        let offset = try await edgeOffset(in: list, after: wheeled)
        #expect(offset > wheeled + 20, """
            after the wheel: \(wheeled) -> \(offset), display link running: \(list.debugEdgeScrolling), \
            dragging: \(list.isDragging), visible: \(window.occlusionState.contains(.visible))
            """)
    }
}
