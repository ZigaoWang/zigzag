import AppKit
import Testing
@testable import Zigzag

/// Tab groups picked with the other sidebar rows (PR 8). A group is a row like a folder, and the tabs it carries
/// leave the picked set so they move once. The cases are the first two in docs/plans/sidebar-tab-group-cross-window.md.
@MainActor
struct TabGroupPickingTests {
    @Test func selectAllKeepsGroupsOutOfPinnedRows() {
        let pin = SidebarItem.bookmark(UUID()), group = SidebarItem.tabGroup(UUID())
        let visible = SidebarItem.tab(UUID()), folded = SidebarItem.tabGroup(UUID())
        let rows = [pin, group, visible, folded]
        #expect(SidebarListView.rowsToPick(all: rows, marked: [pin]) == [pin])
        #expect(SidebarListView.rowsToPick(all: rows, marked: [group]) == [group, visible])
        #expect(SidebarListView.rowsToPick(all: rows, marked: [group, pin]) == [pin, group, visible])
        #expect(SidebarListView.rowsToPick(all: rows, marked: []) == [visible])
    }

    /// ⌘-click picks a group row on its own, and ⇧-click extends through it and the rows below, in list order.
    @Test func aGroupIsPickableWithCommandClickAndShiftClick() {
        let group = UUID()
        let inside = [UUID(), UUID()]
        let below = UUID()
        let all: [SidebarItem] = [.tabGroup(group), .tab(inside[0]), .tab(inside[1]), .tab(below)]

        #expect(SidebarItem.tabGroup(group).isPickable)
        let one = SidebarListView.markedRows([], clicking: .tabGroup(group), anchor: nil, extending: false,
                                             all: all, folders: [], groups: [group: Set(inside)])
        #expect(one == [.tabGroup(group)])

        let through = SidebarListView.markedRows([], clicking: .tab(below), anchor: .tabGroup(group),
                                                 extending: true, all: all, folders: [],
                                                 groups: [group: Set(inside)])
        #expect(through == [.tabGroup(group), .tab(below)])
    }

    /// A group and a tab pick together, and the tabs inside the group leave the set: the group carries them.
    @Test func aGroupAndATabPickTogetherAndTheTabsInsideTheGroupLeaveTheSet() {
        let group = UUID()
        let inside = [UUID(), UUID()]
        let below = UUID()
        let above = UUID()
        let all: [SidebarItem] = [.tab(above), .tabGroup(group), .tab(inside[0]), .tab(inside[1]), .tab(below)]

        let picked = SidebarListView.markedRows([.tab(above)], clicking: .tabGroup(group), anchor: .tab(above),
                                                extending: true, all: all, folders: [],
                                                groups: [group: Set(inside)])
        #expect(picked == [.tab(above), .tabGroup(group)])

        let withBelow = SidebarListView.markedRows(picked, clicking: .tab(below), anchor: .tabGroup(group),
                                                   extending: true, all: all, folders: [],
                                                   groups: [group: Set(inside)])
        #expect(withBelow == [.tab(above), .tabGroup(group), .tab(below)])
        for id in inside { #expect(!withBelow.contains(.tab(id))) }
    }
}

/// Undoing a move that carried nested tabs must refuse while one of those tabs' fold changed. Putting the fold back
/// makes the same move undoable again; an untouched move still undoes and redoes.
@MainActor
struct NestedRunFoldUndoTests {
    private func withLibrary(_ body: () throws -> Void) rethrows {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        try body()
    }

    private func window(_ manager: TabManager, x: CGFloat = 0) -> BrowserWindowController {
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: x, y: 0, width: 900, height: 700))
        controller.window?.orderFront(nil)
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.list.layoutSubtreeIfNeeded()
        return controller
    }

    private func nestedFixture(in space: UUID, initiallyCollapsed: Bool) -> (TabManager, [Tab]) {
        let manager = TabManager(spaceID: space)
        let tabs = ["Parent", "Child", "Other"].map { title in
            Tab(url: URL(string: "https://example.com/nested-undo/\(title)")!, title: title, spaceID: space)
        }
        manager.adopt(tabs, in: space)
        manager.move(tabs[1], to: 1, nesting: .under(tabs[0].id))
        manager.setNestedTabsCollapsed(tabs[0], initiallyCollapsed)
        manager.select(tabs[2])
        return (manager, tabs)
    }

    @Test func sameWindowNestedRunUndoRefusesWhileFoldedEitherWayAndRetriesAfter() throws {
        for initiallyCollapsed in [false, true] {
            try withLibrary {
                let space = Library.shared.spaces[0].id
                let (manager, tabs) = nestedFixture(in: space, initiallyCollapsed: initiallyCollapsed)
                defer { manager.invalidate() }
                let controller = window(manager)
                defer { controller.window?.close() }
                let parent = tabs[0], child = tabs[1]
                let original = manager.tabs(in: space).map(\.id)

                controller.moveNow(parent, to: 2, in: space, nesting: .fit, grouping: .fit)
                let landed = manager.tabs(in: space).map(\.id)
                #expect(landed == [tabs[2].id, parent.id, child.id])
                #expect(child.parentID == parent.id)

                manager.setNestedTabsCollapsed(parent, !initiallyCollapsed)
                controller.sidebarUndo.undo()
                #expect(manager.tabs(in: space).map(\.id) == landed)
                #expect(parent.isCollapsed == !initiallyCollapsed)
                #expect(!controller.sidebarUndo.canRedo, "a refused undo must not leave a redo")

                manager.setNestedTabsCollapsed(parent, initiallyCollapsed)
                controller.sidebarUndo.undo()
                #expect(manager.tabs(in: space).map(\.id) == original)
                #expect(child.parentID == parent.id)
                #expect(controller.sidebarUndo.canRedo)
                controller.sidebarUndo.redo()
                #expect(manager.tabs(in: space).map(\.id) == landed)
                #expect(child.parentID == parent.id)
            }
        }
    }

    @Test func aBlockedMoveDoesNotHideANewerUndo() {
        let space = Library.shared.spaces[0].id
        let (manager, tabs) = nestedFixture(in: space, initiallyCollapsed: false)
        defer { manager.invalidate() }
        let controller = window(manager)
        defer { controller.window?.close() }
        let undo = controller.sidebarUndo
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        controller.moveNow(tabs[0], to: 2, in: space, nesting: .fit, grouping: .fit)
        undo.endUndoGrouping()
        let move = undo.step(redo: false)
        manager.setNestedTabsCollapsed(tabs[0], true)
        undo.undo()
        #expect(manager.tabs(in: space).first === tabs[2])
        #expect(undo.step(redo: false) == move)

        undo.beginUndoGrouping()
        undo.registerUndo(withTarget: controller) { $0.tabManager.setNestedTabsCollapsed(tabs[0], false) }
        undo.setActionName("Later edit")
        undo.endUndoGrouping()
        #expect(undo.canUndo)
        #expect(undo.step(redo: false) != move)
        undo.undo()
        #expect(!tabs[0].isCollapsed)
        #expect(undo.step(redo: false) == move)
        undo.undo()
        #expect(manager.tabs(in: space).first === tabs[0])
    }

    @Test func sameWindowNestedRunUndoesAndRedoesWhenItsFoldDoesNotChange() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let (manager, tabs) = nestedFixture(in: space, initiallyCollapsed: false)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let original = manager.tabs(in: space).map(\.id)
            controller.moveNow(tabs[0], to: 2, in: space, nesting: .fit, grouping: .fit)
            let landed = manager.tabs(in: space).map(\.id)
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: space).map(\.id) == original)
            controller.sidebarUndo.redo()
            #expect(manager.tabs(in: space).map(\.id) == landed)
            #expect(tabs[1].parentID == tabs[0].id)
        }
    }

    @Test func nestedRunRedoRefusesWhileItsFoldIsToggledAndRetriesAfter() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let (manager, tabs) = nestedFixture(in: space, initiallyCollapsed: false)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let original = manager.tabs(in: space).map(\.id)
            controller.moveNow(tabs[0], to: 2, in: space, nesting: .fit, grouping: .fit)
            let landed = manager.tabs(in: space).map(\.id)
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: space).map(\.id) == original)

            manager.setNestedTabsCollapsed(tabs[0], true)
            controller.sidebarUndo.redo()
            #expect(manager.tabs(in: space).map(\.id) == original)
            manager.setNestedTabsCollapsed(tabs[0], false)
            controller.sidebarUndo.redo()
            #expect(manager.tabs(in: space).map(\.id) == landed)
            #expect(tabs[1].parentID == tabs[0].id)
        }
    }

    @Test func spaceDotNestedRunUndoRefusesWhileFoldedAndRetriesAfter() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let target = Library.shared.addSpace(name: "Nested undo target").id
            let (manager, tabs) = nestedFixture(in: space, initiallyCollapsed: true)
            defer { manager.invalidate() }
            let controller = window(manager)
            defer { controller.window?.close() }
            let original = manager.tabs(in: space).map(\.id)
            controller.listMovePickedToSpace([.tab(tabs[0].id)], spaceID: target, from: space)
            let landed = manager.tabs(in: target).map(\.id)
            #expect(landed == [tabs[0].id, tabs[1].id])
            #expect(tabs[1].parentID == tabs[0].id)

            manager.setNestedTabsCollapsed(tabs[0], false)
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: target).map(\.id) == landed)
            #expect(tabs[0].isCollapsed == false)

            manager.setNestedTabsCollapsed(tabs[0], true)
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: space).map(\.id) == original)
            #expect(tabs[1].parentID == tabs[0].id)
        }
    }

    @Test func crossWindowNestedRunUndoRefusesWhileFoldedAndRedoesAfterUndo() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let (sourceManager, tabs) = nestedFixture(in: space, initiallyCollapsed: false)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            _ = targetManager.newTab(url: URL(string: "https://example.com/nested-undo/target")!, spaceID: space)
            let source = window(sourceManager)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let original = sourceManager.tabs(in: space).map(\.id)
            #expect(source.listMoveToWindow([tabs[0], tabs[1]], controller: target, index: 0, group: nil, parent: nil))
            let landed = targetManager.tabs(in: space).map(\.id)
            #expect(tabs[1].parentID == tabs[0].id)

            targetManager.setNestedTabsCollapsed(tabs[0], true)
            target.sidebarUndo.undo()
            #expect(targetManager.tabs(in: space).map(\.id) == landed)
            #expect(tabs[0].isCollapsed)

            targetManager.setNestedTabsCollapsed(tabs[0], false)
            target.sidebarUndo.undo()
            #expect(sourceManager.tabs(in: space).map(\.id) == original)
            #expect(tabs[1].parentID == tabs[0].id)
            sourceManager.setNestedTabsCollapsed(tabs[0], true)
            target.sidebarUndo.redo()
            #expect(sourceManager.tabs(in: space).map(\.id) == original)
            sourceManager.setNestedTabsCollapsed(tabs[0], false)
            target.sidebarUndo.redo()
            #expect(targetManager.tabs(in: space).map(\.id) == landed)
            #expect(tabs[1].parentID == tabs[0].id)
        }
    }

    @Test func pickedParentsNestedFoldChangeBlocksTheWholeCrossWindowMoveUndo() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let tabs = ["P1", "C1", "P2", "C2"].map { title in
                Tab(url: URL(string: "https://example.com/picked-undo/\(title)")!, title: title, spaceID: space)
            }
            sourceManager.adopt(tabs, in: space)
            sourceManager.move(tabs[1], to: 1, nesting: .under(tabs[0].id))
            sourceManager.move(tabs[3], to: 3, nesting: .under(tabs[2].id))
            let source = window(sourceManager)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let original = sourceManager.tabs(in: space).map(\.id)
            let drop = SidebarDrop(section: .tabs, index: 0, folder: nil,
                                   place: .gap(above: nil, below: nil, depth: 0))
            _ = target.listMovePickedToWindow([.tab(tabs[0].id), .tab(tabs[2].id)], around: .tab(tabs[0].id),
                                               to: drop, from: source)
            let landed = targetManager.tabs(in: space).map(\.id)
            #expect(landed == [tabs[0].id, tabs[1].id, tabs[2].id, tabs[3].id])

            targetManager.setNestedTabsCollapsed(tabs[1], true)
            target.sidebarUndo.undo()
            #expect(targetManager.tabs(in: space).map(\.id) == landed)
            #expect(sourceManager.tabs(in: space).isEmpty)

            targetManager.setNestedTabsCollapsed(tabs[1], false)
            target.sidebarUndo.undo()
            #expect(sourceManager.tabs(in: space).map(\.id) == original)
            #expect(targetManager.tabs(in: space).isEmpty)
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[3].parentID == tabs[2].id)
        }
    }

    @Test func pickedGroupOrParentNestedFoldChangeBlocksThePickedCrossWindowUndo() throws {
        for toggleGroupTab in [true, false] {
            try withLibrary {
                let space = Library.shared.spaces[0].id
                let sourceManager = TabManager(spaceID: space)
                let targetManager = TabManager(spaceID: space)
                defer { sourceManager.invalidate(); targetManager.invalidate() }
                let tabs = ["G1", "G2", "P", "C"].map { title in
                    Tab(url: URL(string: "https://example.com/group-undo/\(title)")!, title: title, spaceID: space)
                }
                sourceManager.adopt(tabs, in: space)
                let group = try #require(sourceManager.makeGroup(with: [tabs[0], tabs[1]], name: "Undo Group"))
                sourceManager.move(tabs[1], to: 1, nesting: .under(tabs[0].id))
                sourceManager.move(tabs[3], to: 3, nesting: .under(tabs[2].id))
                let source = window(sourceManager)
                let target = window(targetManager, x: 950)
                defer { source.window?.close(); target.window?.close() }
                let original = sourceManager.tabs(in: space).map(\.id)
                let drop = SidebarDrop(section: .tabs, index: 0, folder: nil,
                                       place: .gap(above: nil, below: nil, depth: 0))
                _ = target.listMovePickedWithGroupToWindow([.tab(tabs[2].id), .tabGroup(group)],
                                                            around: .tab(tabs[2].id), to: drop, from: source)
                let landed = targetManager.tabs(in: space).map(\.id)
                #expect(landed == [tabs[2].id, tabs[3].id, tabs[0].id, tabs[1].id])

                let folded = toggleGroupTab ? tabs[0] : tabs[2]
                targetManager.setNestedTabsCollapsed(folded, true)
                source.sidebarUndo.undo()
                #expect(targetManager.tabs(in: space).map(\.id) == landed)
                #expect(folded.isCollapsed)

                targetManager.setNestedTabsCollapsed(folded, false)
                source.sidebarUndo.undo()
                #expect(sourceManager.tabs(in: space).map(\.id) == original)
                #expect(targetManager.tabs(in: space).isEmpty)
                #expect(tabs[1].parentID == tabs[0].id)
                #expect(tabs[3].parentID == tabs[2].id)
            }
        }
    }
}

/// Moving a picked set uses the order the rows were picked, not the order the sidebar lists them. Shift-clicking
/// extends that order in the direction of the range; reloading and ⌘A keep it deterministic.
@MainActor
struct PickedLandingOrderTests {
    private func withLibrary(_ body: () throws -> Void) rethrows {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        try body()
    }

    private func window(_ manager: TabManager, x: CGFloat = 0) -> BrowserWindowController {
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: x, y: 0, width: 900, height: 700))
        controller.window?.orderFront(nil)
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.list.layoutSubtreeIfNeeded()
        return controller
    }

    private func above(_ name: String, in list: SidebarListView, window: NSWindow) throws -> NSPoint {
        let frames = Dictionary(uniqueKeysWithValues: list.debugRows().map { ($0.0, $0.1) })
        let frame = try #require(frames[name])
        return window.convertPoint(toScreen: NSPoint(x: frame.midX, y: window.frame.height - (frame.minY + 2)))
    }

    private func commandClick(_ list: SidebarListView, _ item: SidebarItem) throws {
        let pickable = list.debugItems.filter(\.isPickable)
        list.debugMark(try #require(pickable.firstIndex(of: item)), shift: false)
    }

    private func pickFixture() throws -> (TabManager, TabManager, [Tab], UUID) {
        let space = Library.shared.spaces[0].id
        let source = TabManager(spaceID: space), target = TabManager(spaceID: space)
        let tabs = ["G", "H", "I", "J", "K"].map { title in
            Tab(url: URL(string: "https://example.com/pick-order/\(title)")!, title: title, spaceID: space)
        }
        source.adopt(tabs, in: space)
        let group = try #require(source.makeGroup(with: [tabs[1], tabs[2]], name: "Group"))
        return (source, target, tabs, group)
    }

    @Test func pickOrderSurvivesReloadShiftClicksAndSelectAll() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tabs = ["A", "B", "C", "D"].map { title in
                Tab(url: URL(string: "https://example.com/pick-shift/\(title)")!, title: title, spaceID: space)
            }
            manager.adopt(tabs, in: space)
            let controller = window(manager)
            defer { controller.window?.close() }
            let list = controller.sidebar.list

            try commandClick(list, .tab(tabs[1].id))
            #expect(list.debugPickOrder == [.tab(tabs[1].id)])
            let pickable = list.debugItems.filter(\.isPickable)
            list.debugMark(try #require(pickable.firstIndex(of: .tab(tabs[0].id))), shift: true)
            #expect(list.debugPickOrder == [.tab(tabs[1].id), .tab(tabs[0].id)])
            list.debugMark(try #require(pickable.firstIndex(of: .tab(tabs[3].id))), shift: true)
            #expect(list.debugPickOrder == [.tab(tabs[1].id), .tab(tabs[0].id), .tab(tabs[2].id), .tab(tabs[3].id)])
            let picked = list.debugPickOrder
            list.reload(animated: false)
            #expect(list.debugPickOrder == picked)

            list.selectAll(nil)
            #expect(list.debugPickOrder == list.debugItems.filter(\.isPickable))
        }
    }

    @Test func pickedGroupAndTabLandInPickOrderInTheirWindow() throws {
        for tabFirst in [true, false] {
            try withLibrary {
                let (manager, _, tabs, group) = try pickFixture()
                defer { manager.invalidate() }
                guard let space = tabs.first?.spaceID else { return }
                let controller = window(manager)
                defer { controller.window?.close() }
                let list = controller.sidebar.list
                if tabFirst {
                    try commandClick(list, .tab(tabs[0].id))
                    try commandClick(list, .tabGroup(group))
                } else {
                    try commandClick(list, .tabGroup(group))
                    try commandClick(list, .tab(tabs[0].id))
                }
                let order: [SidebarItem] = tabFirst
                    ? [.tab(tabs[0].id), .tabGroup(group)] : [.tabGroup(group), .tab(tabs[0].id)]
                #expect(list.debugPickOrder == order)

                let finger = TouchCarry()
                TouchCarry.starting = finger
                defer { finger.cancel() }
                #expect(list.debugBeginDrag("tab:G"))
                let point = try above("tab:K", in: list, window: try #require(controller.window))
                finger.release(at: try #require(list.window).convertPoint(fromScreen: point))
                let expected = tabFirst
                    ? [tabs[3].id, tabs[0].id, tabs[1].id, tabs[2].id, tabs[4].id]
                    : [tabs[3].id, tabs[1].id, tabs[2].id, tabs[0].id, tabs[4].id]
                #expect(manager.tabs(in: space).map(\.id) == expected,
                        "tabFirst=\(tabFirst), actual \(manager.tabs(in: space).map(\.displayTitle))")
                controller.sidebarUndo.undo()
                #expect(manager.tabs(in: space).map(\.id) == tabs.map(\.id))
            }
        }
    }

    @Test func pickedGroupAndTabLandInPickOrderAcrossWindows() throws {
        for tabFirst in [true, false] {
            try withLibrary {
                let (sourceManager, targetManager, tabs, group) = try pickFixture()
                defer { sourceManager.invalidate(); targetManager.invalidate() }
                guard let space = tabs.first?.spaceID else { return }
                let existing = Tab(url: URL(string: "https://example.com/pick-order/T")!, title: "T", spaceID: space)
                targetManager.adopt([existing], in: space)
                let source = window(sourceManager)
                let target = window(targetManager, x: 950)
                defer { source.window?.close(); target.window?.close() }
                let sourceList = source.sidebar.list, targetList = target.sidebar.list
                if tabFirst {
                    try commandClick(sourceList, .tab(tabs[0].id))
                    try commandClick(sourceList, .tabGroup(group))
                } else {
                    try commandClick(sourceList, .tabGroup(group))
                    try commandClick(sourceList, .tab(tabs[0].id))
                }
                let finger = TouchCarry()
                TouchCarry.starting = finger
                defer { finger.cancel() }
                #expect(sourceList.debugBeginDrag("tab:G"))
                let point = try above("tab:T", in: targetList, window: try #require(target.window))
                finger.release(at: try #require(sourceList.window).convertPoint(fromScreen: point))
                let expected = tabFirst
                    ? [tabs[0].id, tabs[1].id, tabs[2].id, existing.id]
                    : [tabs[1].id, tabs[2].id, tabs[0].id, existing.id]
                #expect(targetManager.tabs(in: space).map(\.id) == expected,
                        "tabFirst=\(tabFirst), actual \(targetManager.tabs(in: space).map(\.displayTitle))")
                source.sidebarUndo.undo()
                #expect(sourceManager.tabs(in: space).map(\.id) == tabs.map(\.id))
                #expect(targetManager.tabs(in: space).map(\.id) == [existing.id])
            }
        }
    }
}

@MainActor
struct TabGroupCrossWindowTests {
    /// Runs `body` against a fresh library, putting the saved one back afterwards.
    private func withLibrary(_ body: () throws -> Void) rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        try body()
    }

    private func window(_ manager: TabManager, x: CGFloat) -> BrowserWindowController {
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: x, y: 0, width: 900, height: 700))
        controller.window?.orderFront(nil)
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.list.layoutSubtreeIfNeeded()
        return controller
    }

    private func rows(_ list: SidebarListView) -> [String: NSRect] {
        Dictionary(uniqueKeysWithValues: list.debugRows().map { ($0.0, $0.1) })
    }

    /// A screen point just above a row, where a drop lands before it.
    private func above(_ name: String, in list: SidebarListView, window: NSWindow) -> NSPoint {
        let frame = rows(list)[name]!
        return window.convertPoint(toScreen: NSPoint(x: frame.midX, y: window.frame.height - (frame.minY + 2)))
    }

    private func commandClick(_ list: SidebarListView, _ item: SidebarItem) throws {
        let pickable = list.debugItems.filter(\.isPickable)
        list.debugMark(try #require(pickable.firstIndex(of: item)), shift: false)
    }

    private func gapBelow(_ name: String, x: CGFloat, in list: SidebarListView,
                          window: NSWindow) throws -> NSPoint {
        let frame = rows(list)[name]!
        return window.convertPoint(toScreen: NSPoint(x: x, y: window.frame.height - (frame.maxY - 2)))
    }

    /// Two picked parents, each with a child and a grandchild, plus the tabs on either side that stay behind.
    private func pickedRunSource(in space: UUID) -> (manager: TabManager, all: [Tab],
                                                      j: Tab, t1: Tab, t2: Tab, k: Tab, u1: Tab, u2: Tab) {
        let manager = TabManager(spaceID: space)
        let tabs = ["A", "J", "T1", "T2", "K", "U1", "U2", "Z"].map { title in
            Tab(url: URL(string: "https://example.com/picked-runs/\(title)")!, title: title, spaceID: space)
        }
        manager.adopt(tabs, in: space)
        manager.move(tabs[2], to: 2, nesting: .under(tabs[1].id))
        manager.move(tabs[3], to: 3, nesting: .under(tabs[2].id))
        manager.move(tabs[5], to: 5, nesting: .under(tabs[4].id))
        manager.move(tabs[6], to: 6, nesting: .under(tabs[5].id))
        manager.select(tabs[0])
        return (manager, tabs, tabs[1], tabs[2], tabs[3], tabs[4], tabs[5], tabs[6])
    }

    /// Other's tabs: Q2 has a nested child, and New Group holds Q3 and Q4. Q5 closes the tab tree.
    private func pickedRunTarget(in space: UUID) throws -> (manager: TabManager, tabs: [Tab], group: UUID) {
        let manager = TabManager(spaceID: space)
        let tabs = ["Q1", "Q2", "V1", "Q3", "Q4", "Q5"].map { title in
            Tab(url: URL(string: "https://example.com/picked-runs/\(title)")!, title: title, spaceID: space)
        }
        manager.adopt(tabs, in: space)
        manager.move(tabs[2], to: 2, nesting: .under(tabs[1].id))
        let group = try #require(manager.makeGroup(with: [tabs[3], tabs[4]], name: "New Group"))
        manager.setGroupOpen(group, true)
        manager.select(tabs[0])
        return (manager, tabs, group)
    }

    /// Two picked nested runs land at the root seam another window's line shows, in pick order, whole and without
    /// gaining a group. The target is not empty and the seam is not the top, where the old stage-at-zero transfer
    /// shifted the index under existing tabs.
    @Test func pickedNestedRunsCrossWindowsLandAtTheRootSeamInPickOrder() throws {
        for kFirst in [false, true] {
            try withLibrary {
                let sourceSpace = Library.shared.spaces[0].id
                let targetSpace = Library.shared.addSpace(name: "Nested root seam target").id
                let source = pickedRunSource(in: sourceSpace)
                let target = try pickedRunTarget(in: targetSpace)
                defer { source.manager.invalidate(); target.manager.invalidate() }
                let sourceWindow = window(source.manager, x: 0)
                let targetWindow = window(target.manager, x: 950)
                defer { sourceWindow.window?.close(); targetWindow.window?.close() }
                let sourceList = sourceWindow.sidebar.list, targetList = targetWindow.sidebar.list
                let before = source.manager.tabs(in: sourceSpace).map(\.id)
                let targetBefore = target.manager.tabs(in: targetSpace).map(\.id)

                if kFirst {
                    try commandClick(sourceList, .tab(source.k.id))
                    try commandClick(sourceList, .tab(source.j.id))
                } else {
                    try commandClick(sourceList, .tab(source.j.id))
                    try commandClick(sourceList, .tab(source.k.id))
                }
                let jRun = [source.j, source.t1, source.t2]
                let kRun = [source.k, source.u1, source.u2]
                let picked = kFirst ? kRun + jRun : jRun + kRun
                #expect(sourceList.debugPickOrder == picked.map { .tab($0.id) })
                let finger = TouchCarry()
                TouchCarry.starting = finger
                defer { finger.cancel() }
                #expect(sourceList.debugBeginDrag("tab:J"))
                let point = try gapBelow("tab:Q5", x: SidebarListView.indent(depth: 0) + 2,
                                         in: targetList, window: try #require(targetWindow.window))
                let local = try #require(sourceList.window).convertPoint(fromScreen: point)
                finger.move(to: local)
                let drop = try #require(targetList.externalDropTarget)
                #expect(drop.index == target.manager.tabs(in: targetSpace).count)
                #expect(drop.group == nil)
                #expect(drop.folder == nil)
                if case .gap(_, _, let depth) = drop.place { #expect(depth == 0) }
                finger.release(at: local)

                let run = kFirst
                    ? [source.k, source.u1, source.u2, source.j, source.t1, source.t2]
                    : [source.j, source.t1, source.t2, source.k, source.u1, source.u2]
                #expect(target.manager.tabs(in: targetSpace).map(\.id) == targetBefore + run.map(\.id))
                #expect(target.manager.tab(with: source.t1.id)?.parentID == source.j.id)
                #expect(target.manager.tab(with: source.t2.id)?.parentID == source.t1.id)
                #expect(target.manager.tab(with: source.u1.id)?.parentID == source.k.id)
                #expect(target.manager.tab(with: source.u2.id)?.parentID == source.u1.id)
                for tab in run { #expect(tab.groupID == nil, "\(tab.displayTitle) gained a group") }
                #expect(target.manager.tabs(inGroup: target.group).map(\.id) ==
                        [target.tabs[3].id, target.tabs[4].id])
                #expect(source.manager.tabs(in: sourceSpace).map(\.id) == [before[0], before[7]])

                targetWindow.sidebarUndo.undo()
                #expect(source.manager.tabs(in: sourceSpace).map(\.id) == before)
                #expect(source.t1.parentID == source.j.id && source.t2.parentID == source.t1.id)
                #expect(source.u1.parentID == source.k.id && source.u2.parentID == source.u1.id)
                #expect(target.manager.tabs(in: targetSpace).map(\.id) == targetBefore)
                #expect(target.manager.tab(with: target.tabs[2].id)?.parentID == target.tabs[1].id)
                #expect(target.manager.tabs(inGroup: target.group).map(\.id) ==
                        [target.tabs[3].id, target.tabs[4].id])
            }
        }
    }

    /// The same two picked nested runs dropped over an open group's last tab at its child indent join that group,
    /// keep every internal parent and one undo puts both windows back.
    @Test func pickedNestedRunsCrossWindowsIntoAnOpenGroupStayWholeInPickOrder() throws {
        try withLibrary {
            let sourceSpace = Library.shared.spaces[0].id
            let targetSpace = Library.shared.addSpace(name: "Nested group seam target").id
            let source = pickedRunSource(in: sourceSpace)
            let target = try pickedRunTarget(in: targetSpace)
            defer { source.manager.invalidate(); target.manager.invalidate() }
            let sourceWindow = window(source.manager, x: 0)
            let targetWindow = window(target.manager, x: 950)
            defer { sourceWindow.window?.close(); targetWindow.window?.close() }
            let sourceList = sourceWindow.sidebar.list, targetList = targetWindow.sidebar.list
            let before = source.manager.tabs(in: sourceSpace).map(\.id)
            let targetBefore = target.manager.tabs(in: targetSpace).map(\.id)
            try commandClick(sourceList, .tab(source.j.id))
            try commandClick(sourceList, .tab(source.k.id))

            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(sourceList.debugBeginDrag("tab:J"))
            let point = try gapBelow("tab:Q4", x: SidebarListView.indent(depth: 1) + 2,
                                     in: targetList, window: try #require(targetWindow.window))
            let local = try #require(sourceList.window).convertPoint(fromScreen: point)
            finger.move(to: local)
            let drop = try #require(targetList.externalDropTarget)
            #expect(drop.group == target.group)
            #expect(drop.folder == nil)
            #expect(drop.index == 5)
            if case .gap(_, _, let depth) = drop.place { #expect(depth == 1) }
            finger.release(at: local)

            let run = [source.j, source.t1, source.t2, source.k, source.u1, source.u2]
            #expect(target.manager.tabs(in: targetSpace).map(\.id) ==
                    Array(targetBefore[0..<5]) + run.map(\.id) + [targetBefore[5]])
            #expect(target.manager.tabs(inGroup: target.group).map(\.id) ==
                    [target.tabs[3].id, target.tabs[4].id] + run.map(\.id))
            #expect(target.manager.tab(with: source.t1.id)?.parentID == source.j.id)
            #expect(target.manager.tab(with: source.t2.id)?.parentID == source.t1.id)
            #expect(target.manager.tab(with: source.u1.id)?.parentID == source.k.id)
            #expect(target.manager.tab(with: source.u2.id)?.parentID == source.u1.id)
            #expect(target.manager.tab(with: source.j.id)?.groupID == target.group)
            #expect(target.manager.tab(with: source.k.id)?.groupID == target.group)

            targetWindow.sidebarUndo.undo()
            #expect(source.manager.tabs(in: sourceSpace).map(\.id) == before)
            #expect(source.t2.parentID == source.t1.id && source.u2.parentID == source.u1.id)
            #expect(target.manager.tabs(in: targetSpace).map(\.id) == targetBefore)
            #expect(target.manager.tabs(inGroup: target.group).map(\.id) ==
                    [target.tabs[3].id, target.tabs[4].id])
        }
    }

    /// A picked set dropped under a tab puts both roots under it and keeps each root's own nested run intact.
    @Test func pickedNestedRunsCrossWindowsUnderATabStayWholeInPickOrder() throws {
        try withLibrary {
            let sourceSpace = Library.shared.spaces[0].id
            let targetSpace = Library.shared.addSpace(name: "Nested parent seam target").id
            let source = pickedRunSource(in: sourceSpace)
            let targetManager = TabManager(spaceID: targetSpace)
            defer { source.manager.invalidate(); targetManager.invalidate() }
            let targetTabs = ["Q1", "Q2", "Q3", "Q4"].map { title in
                Tab(url: URL(string: "https://example.com/picked-runs/\(title)")!, title: title, spaceID: targetSpace)
            }
            targetManager.adopt(targetTabs, in: targetSpace)
            targetManager.select(targetTabs[0])
            let sourceWindow = window(source.manager, x: 0)
            let targetWindow = window(targetManager, x: 950)
            defer { sourceWindow.window?.close(); targetWindow.window?.close() }
            let sourceList = sourceWindow.sidebar.list, targetList = targetWindow.sidebar.list
            let before = source.manager.tabs(in: sourceSpace).map(\.id)
            let targetBefore = targetManager.tabs(in: targetSpace).map(\.id)
            try commandClick(sourceList, .tab(source.j.id))
            try commandClick(sourceList, .tab(source.k.id))

            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(sourceList.debugBeginDrag("tab:J"))
            let point = try gapBelow("tab:Q3", x: SidebarListView.indent(depth: 1) + 2,
                                     in: targetList, window: try #require(targetWindow.window))
            let local = try #require(sourceList.window).convertPoint(fromScreen: point)
            finger.move(to: local)
            let drop = try #require(targetList.externalDropTarget)
            #expect(drop.folder == targetTabs[2].id)
            #expect(drop.group == nil)
            #expect(drop.index == 3)
            if case .gap(_, _, let depth) = drop.place { #expect(depth == 1) }
            finger.release(at: local)

            let run = [source.j, source.t1, source.t2, source.k, source.u1, source.u2]
            #expect(targetManager.tabs(in: targetSpace).map(\.id) ==
                    Array(targetBefore[0..<3]) + run.map(\.id) + [targetBefore[3]])
            #expect(targetManager.tab(with: source.j.id)?.parentID == targetTabs[2].id)
            #expect(targetManager.tab(with: source.k.id)?.parentID == targetTabs[2].id)
            #expect(targetManager.tab(with: source.t1.id)?.parentID == source.j.id)
            #expect(targetManager.tab(with: source.t2.id)?.parentID == source.t1.id)
            #expect(targetManager.tab(with: source.u1.id)?.parentID == source.k.id)
            #expect(targetManager.tab(with: source.u2.id)?.parentID == source.u1.id)
            for tab in run { #expect(tab.groupID == nil) }

            targetWindow.sidebarUndo.undo()
            #expect(source.manager.tabs(in: sourceSpace).map(\.id) == before)
            #expect(targetManager.tabs(in: targetSpace).map(\.id) == targetBefore)
            #expect(source.t2.parentID == source.t1.id && source.u2.parentID == source.u1.id)
        }
    }

    /// A group with two tabs, the second nested under the first, folded shut.
    @discardableResult
    private func makeGroup(_ manager: TabManager, in space: UUID, name: String) -> UUID? {
        let tabs = ["One", "Two", "Three"].compactMap { title in
            manager.newTab(url: URL(string: "https://example.com/\(title.lowercased())")!, spaceID: space, select: false)
        }
        guard tabs.count == 3, let group = manager.makeGroup(with: [tabs[0], tabs[1]], name: name) else { return nil }
        manager.move(tabs[1], to: 1, nesting: .under(tabs[0].id))
        manager.setGroupOpen(group, false)
        return group
    }

    private func drag(_ list: SidebarListView, _ row: String, to screen: NSPoint) -> Bool {
        let finger = TouchCarry()
        TouchCarry.starting = finger
        guard list.debugBeginDrag(row) else { return false }
        guard let local = list.window?.convertPoint(fromScreen: screen) else { return false }
        finger.move(to: local)
        finger.release(at: local)
        return true
    }

    /// ⌘-click marks a group without opening it, and ⇧-click extends the mark through it. A plain click still opens it.
    @Test func aCommandClickMarksAGroupAndAPlainClickOpensIt() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let group = try #require(makeGroup(manager, in: space, name: "Reading"))
            let controller = window(manager, x: 0)
            defer { controller.window?.close() }
            let list = controller.sidebar.list
            let folded = try #require(list.groupRow(group) as? FolderRowView)
            let win = try #require(controller.window)
            func click(_ flags: NSEvent.ModifierFlags) -> NSEvent {
                NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: flags,
                                   timestamp: ProcessInfo.processInfo.systemUptime,
                                   windowNumber: win.windowNumber, context: nil, eventNumber: 0,
                                   clickCount: 1, pressure: 1)!
            }

            folded.onClick?(click(.command))
            #expect(manager.group(group)?.isOpen == false, "⌘-click leaves the group folded")
            #expect(list.marked.contains(.tabGroup(group)))
            #expect(folded.isMarked, "the group row draws the blue mark")

            list.debugMark(0, shift: true)
            #expect(list.marked.contains(.tabGroup(group)), "⇧-click keeps the group in the range")

            folded.onClick?(click([]))
            #expect(list.marked.isEmpty)
            #expect(manager.group(group)?.isOpen == true, "a plain click opens the group")
        }
    }

    @Test func eachMovedGroupTabReportsItsOldWindowIndexOnce() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let source = TabManager(spaceID: space), target = TabManager(spaceID: space)
            defer { source.invalidate(); target.invalidate() }
            let id = try #require(makeGroup(source, in: space, name: "Reading"))
            let group = try #require(source.group(id))
            let members = source.tabs(inGroup: id)
            let expected = source.tabsForExtensions.enumerated().compactMap { index, tab in
                tab.groupID == id ? index : nil
            }
            var moved: [UUID] = [], places: [Int] = []
            target.take(members.reversed().map { ($0, 0) }, from: source, whole: group, landing: .init(space: space)) { tab, from in
                #expect(target.tab(with: tab.id) === tab)
                moved.append(tab.id)
                places.append(from)
            }
            #expect(moved == Array(members.map(\.id).reversed()))
            #expect(places == Array(expected.reversed()))
        }
    }

    /// A group dropped in another window's Tabs section lands as one group. It keeps its name, fold state, order and
    /// nested tabs. One undo puts it back in both windows.
    @Test func aPickedGroupToAnotherWindowsTabsKeepsItsNameOpenStateAndOrder() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let group = try #require(makeGroup(sourceManager, in: space, name: "Reading"))
            let order = sourceManager.tabs(inGroup: group).map(\.id)
            let parent = sourceManager.tabs(inGroup: group).last?.parentID
            _ = targetManager.newTab(url: URL(string: "https://example.com/existing")!, spaceID: space, select: false)
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let targetList = target.sidebar.list
            let row = try #require(rows(targetList).first { $0.key.hasPrefix("tab:") }?.key)

            #expect(drag(source.sidebar.list, "group:Reading", to: above(row, in: targetList, window: try #require(target.window))))
            #expect(targetManager.group(group)?.name == "Reading")
            #expect(targetManager.group(group)?.isOpen == false)
            #expect(targetManager.tabs(inGroup: group).map(\.id) == order)
            #expect(targetManager.tabs(inGroup: group).last?.parentID == parent)
            #expect(sourceManager.tabs(inGroup: group).isEmpty)

            source.sidebarUndo.undo()
            #expect(sourceManager.group(group)?.name == "Reading")
            #expect(sourceManager.tabs(inGroup: group).map(\.id) == order)
            #expect(targetManager.group(group) == nil)
        }
    }

    @Test func groupUndoLeavesTabsAddedInTheOtherWindowThere() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let sourceManager = TabManager(spaceID: space), targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let group = try #require(makeGroup(sourceManager, in: space, name: "Reading"))
            let source = window(sourceManager, x: 0), target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let drop = SidebarDrop(section: .tabs, index: 0, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
            target.takeGroup(group, from: source, to: drop, at: .zero)
            let later = targetManager.newTab(url: URL(string: "https://example.com/later")!, spaceID: space, select: false)
            targetManager.setGroup(of: later, to: group)
            #expect(targetManager.tabs(inGroup: group).count == 3)
            source.sidebarUndo.undo()
            #expect(sourceManager.tabs(inGroup: group).isEmpty)
            #expect(targetManager.tabs(inGroup: group).count == 3)
            #expect(targetManager.tab(with: later.id) === later)
        }
    }

    /// A folded group moved to another window leaves that window on the tab it was showing. It does not select the
    /// group's first tab, which would peek out under the closed row.
    @Test func aFoldedGroupLeavesTheTargetWindowsTabSelected() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let group = try #require(makeGroup(sourceManager, in: space, name: "Reading"))
            let existing = try #require(targetManager.newTab(url: URL(string: "https://example.com/existing")!,
                                                             spaceID: space))
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let targetList = target.sidebar.list
            let row = try #require(rows(targetList).first { $0.key.hasPrefix("tab:") }?.key)

            #expect(drag(source.sidebar.list, "group:Reading", to: above(row, in: targetList, window: try #require(target.window))))
            #expect(targetManager.group(group)?.isOpen == false)
            #expect(targetManager.selectedTab?.id == existing.id, "the target stays on the tab it was showing")
        }
    }

    /// A folded group moved to another window's pinned rows also leaves the target on its own tab.
    @Test func aFoldedGroupPinnedElsewhereLeavesTheTargetWindowsTabSelected() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let targetSpace = Library.shared.addSpace(name: "Folded pin target").id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: targetSpace)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let group = try #require(makeGroup(sourceManager, in: space, name: "Reading"))
            let existing = try #require(targetManager.newTab(url: URL(string: "https://example.com/existing")!,
                                                             spaceID: targetSpace))
            _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin")!, title: "Pin", to: targetSpace))
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let targetList = target.sidebar.list
            let pinRow = try #require(rows(targetList)["pin:Pin"])
            let win = try #require(target.window)
            let point = win.convertPoint(toScreen: NSPoint(x: pinRow.midX, y: win.frame.height - (pinRow.minY + 2)))

            #expect(drag(source.sidebar.list, "group:Reading", to: point))
            #expect(Library.shared.folders(in: targetSpace).contains { $0.groupID == group })
            #expect(targetManager.selectedTab?.id == existing.id, "the target stays on the tab it was showing")
        }
    }

    /// A group dropped in another window's pinned rows lands as one folder with its pages in order, and one undo puts
    /// the group back.
    @Test func aPickedGroupToAnotherWindowsPinnedRowsBecomesOneFolder() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let targetSpace = Library.shared.addSpace(name: "Pinned group target").id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: targetSpace)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let group = try #require(makeGroup(sourceManager, in: space, name: "Reading"))
            let pages = sourceManager.tabs(inGroup: group).map(\.displayTitle)
            _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin")!, title: "Pin", to: targetSpace))
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let targetList = target.sidebar.list
            let row = try #require(rows(targetList)["pin:Pin"])
            let point = try #require(target.window).convertPoint(toScreen: NSPoint(x: row.midX, y: try #require(target.window).frame.height - (row.minY + 2)))

            #expect(drag(source.sidebar.list, "group:Reading", to: point))
            let folder = try #require(Library.shared.folders(in: targetSpace).first { $0.groupID == group })
            #expect(folder.name == "Reading")
            let ids = Library.shared.allBookmarkIDs(inFolder: folder.id)
            #expect(ids.compactMap { Library.shared.bookmark($0)?.title } == pages)
            #expect(sourceManager.tabs(inGroup: group).isEmpty)

            source.sidebarUndo.undo()
            #expect(Library.shared.folders(in: targetSpace).contains { $0.groupID == group } == false)
            #expect(sourceManager.tabs(inGroup: group).map(\.displayTitle) == pages)
        }
    }

    /// A group moves to a window showing another space, and its tabs are in that space there.
    @Test func aGroupMovesToAnotherWindowOnAnotherSpace() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let other = Library.shared.addSpace(name: "Another space").id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let group = try #require(makeGroup(sourceManager, in: space, name: "Reading"))
            _ = targetManager.newTab(url: URL(string: "https://example.com/existing")!, spaceID: other, select: false)
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let targetList = target.sidebar.list
            let row = try #require(rows(targetList).first { $0.key.hasPrefix("tab:") }?.key)

            #expect(drag(source.sidebar.list, "group:Reading", to: above(row, in: targetList, window: try #require(target.window))))
            #expect(targetManager.tabs(inGroup: group).count == 2)
            #expect(targetManager.tabs(inGroup: group).allSatisfy { $0.spaceID == other })
        }
    }

    /// Two windows sharing one list: the group shows in both, no tab is copied, and one undo moves it back.
    @Test func aGroupMovesToAnotherWindowOnTheSameSpaceWithoutASecondCopy() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let store = TabStore()
            let sourceManager = TabManager(spaceID: space, store: store)
            let targetManager = TabManager(spaceID: space, store: store)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let group = try #require(makeGroup(sourceManager, in: space, name: "Reading"))
            let all = sourceManager.tabs(in: space).map(\.id)
            let order = sourceManager.tabs(inGroup: group).map(\.id)
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let targetList = target.sidebar.list
            targetList.reload(animated: false)
            targetList.layoutSubtreeIfNeeded()
            let row = try #require(rows(targetList).first { $0.key.hasPrefix("tab:") }?.key)

            #expect(drag(source.sidebar.list, "group:Reading", to: above(row, in: targetList, window: try #require(target.window))))
            #expect(targetManager.group(group)?.name == "Reading")
            #expect(Set(targetManager.tabs(in: space).map(\.id)) == Set(all))
            #expect(targetManager.tabs(in: space).count == all.count)
            #expect(targetManager.tabs(inGroup: group).map(\.id) == order)

            source.sidebarUndo.undo()
            #expect(Set(sourceManager.tabs(in: space).map(\.id)) == Set(all))
            #expect(sourceManager.tabs(inGroup: group).map(\.id) == order)
        }
    }

    /// Across profiles the question is asked once, for the group's open pages, and one undo works in both windows.
    @Test func aGroupAcrossProfilesAsksOnceAndUndoesInBothWindows() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let profile = Library.shared.addProfile(name: "Group Profile")
            let other = Library.shared.addSpace(name: "Group Elsewhere", profile: profile.id).id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let group = try #require(makeGroup(sourceManager, in: space, name: "Reading"))
            let order = sourceManager.tabs(inGroup: group).map(\.id)
            _ = targetManager.newTab(url: URL(string: "https://example.com/existing")!, spaceID: other, select: false)
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let targetList = target.sidebar.list
            let row = try #require(rows(targetList).first { $0.key.hasPrefix("tab:") }?.key)

            #expect(drag(source.sidebar.list, "group:Reading", to: above(row, in: targetList, window: try #require(target.window))))
            let sheets = target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "the profile question is asked once")
            try #require(sheets.first).debugConfirm()
            #expect(targetManager.tabs(inGroup: group).map(\.id) == order)

            source.sidebarUndo.undo()
            #expect(sourceManager.tabs(inGroup: group).map(\.id) == order)
            #expect(targetManager.group(group) == nil)
        }
    }

    /// A picked group and a tab move together, in list order, and one undo takes both back in either window.
    @Test func aPickedGroupAndATabMoveTogetherInOneUndo() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let other = Library.shared.addSpace(name: "Picked group target").id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: other)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let group = try #require(makeGroup(sourceManager, in: space, name: "Reading"))
            let extra = try #require(sourceManager.newTab(url: URL(string: "https://example.com/four")!,
                                                          spaceID: space, select: false))
            sourceManager.move(extra, to: sourceManager.tabs(in: space).count)
            #expect(extra.groupID == nil)
            _ = targetManager.newTab(url: URL(string: "https://example.com/existing")!, spaceID: other, select: false)
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let sourceList = source.sidebar.list
            let targetList = target.sidebar.list
            sourceList.mark(pages: [extra], groups: [group])
            #expect(sourceList.marked.count == 2, "marked=\(sourceList.marked)")

            let targetRow = try #require(rows(targetList).first { $0.key.hasPrefix("tab:") }?.key)
            #expect(drag(sourceList, "group:Reading", to: above(targetRow, in: targetList, window: try #require(target.window))))
            #expect(targetManager.group(group)?.name == "Reading")
            #expect(targetManager.tab(with: extra.id) != nil)

            source.sidebarUndo.undo()
            #expect(sourceManager.tabs(inGroup: group).count == 2)
            #expect(sourceManager.tab(with: extra.id) != nil)
            #expect(targetManager.group(group) == nil)
            #expect(targetManager.tab(with: extra.id) == nil)
        }
    }

    @Test func undoingAMixedGroupMoveLeavesLaterLibraryChangesAlone() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let group = try #require(makeGroup(sourceManager, in: space, name: "Reading"))
            let extra = try #require(sourceManager.tabs(in: space).first { $0.groupID == nil })
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let drop = SidebarDrop(section: .tabs, index: 0, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
            target.listMovePickedWithGroupToWindow([.tabGroup(group), .tab(extra.id)], around: .tabGroup(group),
                                                    to: drop, from: source)
            #expect(targetManager.tabs(inGroup: group).count == 2)
            let later = Library.shared.addSpace(name: "Later").id
            source.sidebarUndo.undo()
            #expect(Library.shared.spaces.contains { $0.id == later })
            #expect(targetManager.tabs(inGroup: group).count == 2)
            #expect(targetManager.tab(with: extra.id) === extra)
        }
    }

    /// A private window neither takes a group nor gives one.
    @Test func aPrivateWindowNeitherTakesNorGivesAGroup() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let sourceManager = TabManager(spaceID: space)
            let privateTarget = TabManager(spaceID: space, isPrivate: true)
            let privateSource = TabManager(spaceID: space, isPrivate: true)
            let publicTarget = TabManager(spaceID: space)
            defer {
                sourceManager.invalidate(); privateTarget.invalidate()
                privateSource.invalidate(); publicTarget.invalidate()
            }
            let group = try #require(makeGroup(sourceManager, in: space, name: "Reading"))
            _ = privateSource.newTab(url: URL(string: "https://example.com/private")!, spaceID: space, select: false)
            let privateGroup = try #require(privateSource.makeGroup(with: privateSource.tabs(in: space), name: "Private"))
            _ = publicTarget.newTab(url: URL(string: "https://example.com/public")!, spaceID: space, select: false)
            let source = window(sourceManager, x: 0)
            let target = window(publicTarget, x: 950)
            let privateWindow = window(privateTarget, x: 1900)
            let privateSourceWindow = window(privateSource, x: 2850)
            defer {
                source.window?.close(); target.window?.close()
                privateWindow.window?.close(); privateSourceWindow.window?.close()
            }
            let drop = SidebarDrop(section: .tabs, index: 0, folder: nil,
                                   place: .gap(above: nil, below: nil, depth: 0))
            #expect(privateWindow.takeGroup(group, from: source, to: drop, at: .zero) == nil)
            #expect(target.takeGroup(privateGroup, from: privateSourceWindow, to: drop, at: .zero) == nil)
            #expect(privateTarget.group(group) == nil)
            #expect(publicTarget.group(privateGroup) == nil)
        }
    }

    /// Inside one window a group still moves among the tabs and pins as one folder, undoably, as before.
    @Test func aGroupDragInsideOneWindowStillReordersAndPinsAsBefore() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let group = try #require(makeGroup(manager, in: space, name: "Reading"))
            let original = manager.tabs(in: space).map(\.id)
            let controller = window(manager, x: 0)
            defer { controller.window?.close() }

            controller.listMoveGroup(group, to: 0, in: space)
            #expect(manager.tabs(in: space).first?.groupID == group)
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: space).map(\.id) == original)

            controller.listPinGroup(group, at: 0, in: space, folder: nil)
            let folder = try #require(Library.shared.folders(in: space).first { $0.groupID == group })
            #expect(folder.name == "Reading")
            #expect(manager.tabs(inGroup: group).isEmpty)
            controller.sidebarUndo.undo()
            #expect(manager.tabs(inGroup: group).count == 2)

            // A picked group with a tab: one folder and one pin, one undo.
            let extra = try #require(manager.newTab(url: URL(string: "https://example.com/four")!,
                                                    spaceID: space, select: false))
            manager.move(extra, to: manager.tabs(in: space).count)
            let drop = SidebarDrop(section: .bookmarks, index: 0, folder: nil,
                                   place: .gap(above: nil, below: nil, depth: 0))
            let before = manager.tabs(in: space).map(\.id)
            controller.listMovePicked([.tabGroup(group), .tab(extra.id)], around: .tabGroup(group),
                                      to: drop, in: space)
            #expect(Library.shared.folders(in: space).contains { $0.groupID == group })
            #expect(extra.bookmarkID.flatMap(Library.shared.bookmark) != nil)
            controller.sidebarUndo.undo()
            #expect(manager.tabs(inGroup: group).count == 2)
            #expect(manager.tabs(in: space).map(\.id) == before)
        }
    }

    /// A regular tab from another profile asks before it leaves its window to pin in this one.
    @Test func aTabPinnedAcrossProfilesAsksBeforeItMoves() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.addProfile(name: "Pin Tab Profile")
            let other = Library.shared.addSpace(name: "Pin Tab Elsewhere", profile: profile.id).id
            let sourceManager = TabManager(spaceID: other)
            let targetManager = TabManager(spaceID: personal)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let tab = try #require(sourceManager.newTab(url: URL(string: "https://example.com/pin-ask")!,
                                                        spaceID: other, select: false))
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let drop = SidebarDrop(section: .bookmarks, index: 0, folder: nil,
                                   place: .gap(above: nil, below: nil, depth: 0))
            _ = target.listPinTabToWindow([tab], from: source, at: drop)
            let sheets = target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "the profile question is asked")
            #expect(sourceManager.tab(with: tab.id) === tab, "the tab stays in its window until the question is answered")
            #expect(targetManager.tab(with: tab.id) == nil)
        }
    }

    /// A loaded pinned page from another profile asks before it moves to this profile's Favorites.
    @Test func aLoadedPinnedPageFavoritedAcrossProfilesAsksBeforeItMoves() throws {
        try withLibrary {
            let personal = Library.shared.spaces[0].id
            let profile = Library.shared.addProfile(name: "Pin Favorite Ask Profile")
            let other = Library.shared.addSpace(name: "Pin Favorite Ask Elsewhere", profile: profile.id).id
            let sourceManager = TabManager(spaceID: other)
            let targetManager = TabManager(spaceID: personal)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let tab = try #require(sourceManager.newTab(url: URL(string: "https://example.com/pin-favorite-ask")!,
                                                       spaceID: other, select: false))
            sourceManager.bookmarkTab(tab, in: other)
            let pageID = try #require(tab.bookmarkID)
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            target.sidebar.favorites.isDropTarget = true
            #expect(target.listDropOnFavorites([.bookmark(pageID)], dragged: .bookmark(pageID), from: source))
            let sheets = target.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
            #expect(sheets.count == 1, "the profile question is asked")
            #expect(Library.shared.spaceID(ofBookmark: pageID) == other,
                    "the pin stays in its space until the question is answered")
            #expect(!Library.shared.isFavorite(pageID))
        }
    }

    private func confirmSheets(in controller: BrowserWindowController) -> [ConfirmSheet] {
        controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
    }

    private func mixedProfileGroup(_ manager: TabManager, in space: UUID, name: String)
        throws -> (id: UUID, tabs: [Tab]) {
        let loaded = manager.newTab(url: URL(string: "https://example.com/\(name)/loaded")!, spaceID: space, select: false)
        _ = loaded.ensureWebView()
        let unloaded = Tab(url: URL(string: "https://example.com/\(name)/unloaded")!, title: "Unloaded", spaceID: space)
        manager.adopt([unloaded], in: space)
        let id = try #require(manager.makeGroup(with: [loaded, unloaded], name: name))
        #expect(loaded.webView != nil && unloaded.webView == nil)
        return (id, manager.tabs(inGroup: id))
    }

    /// A group's fold changed after it lands, as it can for a pinned folder: undo leaves the group where it is.
    @Test func aGroupMoveUndoRefusesAfterItsFoldChanges() throws {
        for initiallyOpen in [false, true] {
            for crossingSpace in [false, true] {
                try withLibrary {
                    let space = Library.shared.spaces[0].id
                    let target = crossingSpace ? Library.shared.addSpace(name: "Group fold target").id : space
                    let manager = TabManager(spaceID: space)
                    defer { manager.invalidate() }
                    let group = try #require(makeGroup(manager, in: space, name: "Reading"))
                    manager.setGroupOpen(group, initiallyOpen)
                    let controller = window(manager, x: 0)
                    defer { controller.window?.close() }
                    let before = manager.tabs(in: space).map(\.id)
                    controller.listMoveGroup(group, to: 0, in: target)
                    let landed = manager.tabs(in: target).map(\.id)
                    #expect(manager.tabs(inGroup: group).first?.spaceID == target)
                    #expect(landed != before)

                    manager.setGroupOpen(group, !initiallyOpen)
                    controller.sidebarUndo.undo()
                    #expect(manager.tabs(inGroup: group).first?.spaceID == target)
                    #expect(manager.tabs(in: target).map(\.id) == landed)
                    #expect(manager.group(group)?.isOpen == !initiallyOpen)
                }
            }
        }
    }

    /// Without a fold change, the group move still undoes.
    @Test func aGroupMoveUndoStillMovesBackWhenTheFoldDoesNotChange() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let group = try #require(makeGroup(manager, in: space, name: "Reading"))
            let controller = window(manager, x: 0)
            defer { controller.window?.close() }
            let before = manager.tabs(in: space).map(\.id)
            controller.listMoveGroup(group, to: 0, in: space)
            #expect(manager.tabs(in: space).map(\.id) != before)
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: space).map(\.id) == before)
            #expect(manager.group(group)?.isOpen == false)
        }
    }

    /// A picked set with a group obeys the same fold guard when the dot sends it to another space.
    @Test func aPickedGroupMoveUndoRefusesAfterItsFoldChanges() throws {
        for initiallyOpen in [false, true] {
            try withLibrary {
                let space = Library.shared.spaces[0].id
                let target = Library.shared.addSpace(name: "Picked group fold target").id
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let group = try #require(makeGroup(manager, in: space, name: "Reading"))
                manager.setGroupOpen(group, initiallyOpen)
                let extra = try #require(Library.shared.addBookmark(
                    url: URL(string: "https://example.com/other-row")!, title: "Other row", to: space))
                let controller = window(manager, x: 0)
                defer { controller.window?.close() }

                controller.listMovePickedToSpace([.tabGroup(group), .bookmark(extra.id)], spaceID: target, from: space)
                let landed = manager.tabs(in: target).map(\.id)
                #expect(manager.tabs(inGroup: group).first?.spaceID == target)
                #expect(Library.shared.spaceID(ofBookmark: extra.id) == target)

                manager.setGroupOpen(group, !initiallyOpen)
                controller.sidebarUndo.undo()
                #expect(manager.tabs(inGroup: group).first?.spaceID == target)
                #expect(manager.tabs(in: target).map(\.id) == landed)
                #expect(manager.group(group)?.isOpen == !initiallyOpen)
            }
        }
    }

    /// A picked set with a group, carried to another window, also refuses undo after its fold changes.
    @Test func aCrossWindowPickedGroupMoveUndoRefusesAfterItsFoldChanges() throws {
        for initiallyOpen in [false, true] {
            try withLibrary {
                let space = Library.shared.spaces[0].id
                let sourceManager = TabManager(spaceID: space)
                let targetManager = TabManager(spaceID: space)
                defer { sourceManager.invalidate(); targetManager.invalidate() }
                let group = try #require(makeGroup(sourceManager, in: space, name: "Reading"))
                sourceManager.setGroupOpen(group, initiallyOpen)
                let extra = sourceManager.newTab(url: URL(string: "https://example.com/extra")!, spaceID: space, select: false)
                _ = targetManager.newTab(url: URL(string: "https://example.com/existing")!, spaceID: space, select: false)
                let source = window(sourceManager, x: 0)
                let target = window(targetManager, x: 950)
                defer { source.window?.close(); target.window?.close() }
                let sourceList = source.sidebar.list
                let targetList = target.sidebar.list
                sourceList.mark(pages: [extra], groups: [group])
                #expect(sourceList.marked.count == 2, "marked=\(sourceList.marked)")
                let targetRow = try #require(rows(targetList).first { $0.key.hasPrefix("tab:") }?.key)

                #expect(drag(sourceList, "group:Reading", to: above(targetRow, in: targetList, window: try #require(target.window))))
                #expect(targetManager.group(group)?.isOpen == initiallyOpen)
                let landed = targetManager.tabs(in: space).map(\.id)

                targetManager.setGroupOpen(group, !initiallyOpen)
                target.sidebarUndo.undo()
                #expect(targetManager.tabs(in: space).map(\.id) == landed)
                #expect(targetManager.group(group)?.isOpen == !initiallyOpen)
                #expect(sourceManager.tabs(inGroup: group).isEmpty)
                #expect(sourceManager.tab(with: extra.id) == nil)
            }
        }
    }

    /// A single group carried to another window stays put when its fold changes after landing.
    @Test func aCrossWindowGroupMoveUndoRefusesAfterItsFoldChanges() throws {
        for initiallyOpen in [false, true] {
            try withLibrary {
                let space = Library.shared.spaces[0].id
                let sourceManager = TabManager(spaceID: space)
                let targetManager = TabManager(spaceID: space)
                defer { sourceManager.invalidate(); targetManager.invalidate() }
                let group = try #require(makeGroup(sourceManager, in: space, name: "Reading"))
                sourceManager.setGroupOpen(group, initiallyOpen)
                _ = targetManager.newTab(url: URL(string: "https://example.com/existing")!, spaceID: space, select: false)
                let source = window(sourceManager, x: 0)
                let target = window(targetManager, x: 950)
                defer { source.window?.close(); target.window?.close() }
                let targetList = target.sidebar.list
                let targetRow = try #require(rows(targetList).first { $0.key.hasPrefix("tab:") }?.key)

                #expect(drag(source.sidebar.list, "group:Reading", to: above(targetRow, in: targetList, window: try #require(target.window))))
                #expect(targetManager.group(group)?.isOpen == initiallyOpen)
                let landed = targetManager.tabs(inGroup: group).map(\.id)

                targetManager.setGroupOpen(group, !initiallyOpen)
                target.sidebarUndo.undo()
                #expect(targetManager.tabs(inGroup: group).map(\.id) == landed)
                #expect(targetManager.group(group)?.isOpen == !initiallyOpen)
                #expect(sourceManager.tabs(inGroup: group).isEmpty)
            }
        }
    }

    /// Part of a nested run let go on another space's dot carries the whole tree there, in order, and undoes whole.
    @Test func aNestedRunDroppedOnAnotherDotMovesWholeAndUndoes() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let target = Library.shared.addSpace(name: "Nested dot target").id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tabs = (0..<4).map { index in
                Tab(url: URL(string: "https://example.com/nested-dot/\(index)")!, title: "Nested \(index)", spaceID: space)
            }
            manager.adopt(tabs, in: space)
            manager.move(tabs[1], to: 1, nesting: .under(tabs[0].id))
            manager.move(tabs[2], to: 2, nesting: .under(tabs[1].id))
            let existing = Tab(url: URL(string: "https://example.com/nested-dot/existing")!, title: "Existing", spaceID: target)
            manager.adopt([existing], in: target)
            let before = manager.tabs(in: space).map(\.id)
            let controller = window(manager, x: 0)
            defer { controller.window?.close() }

            controller.listMovePickedToSpace([.tab(tabs[0].id)], spaceID: target, from: space)
            #expect(manager.tabs(in: target).map(\.id) == [tabs[0].id, tabs[1].id, tabs[2].id, existing.id])
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[2].parentID == tabs[1].id)
            #expect(manager.tabs(in: space).map(\.id) == [tabs[3].id])

            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: space).map(\.id) == before)
            #expect(manager.tabs(in: target).map(\.id) == [existing.id])
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[2].parentID == tabs[1].id)
        }
    }

    /// After a dot switches the space, dropping the same nested run in the Tabs section carries and restores it whole.
    @Test func aNestedRunDroppedInTabsAfterADotSwitchMovesWholeAndUndoes() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let target = Library.shared.addSpace(name: "Nested switch target").id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tabs = (0..<4).map { index in
                Tab(url: URL(string: "https://example.com/nested-switch/\(index)")!, title: "Nested \(index)", spaceID: space)
            }
            manager.adopt(tabs, in: space)
            manager.move(tabs[1], to: 1, nesting: .under(tabs[0].id))
            manager.move(tabs[2], to: 2, nesting: .under(tabs[1].id))
            let existing = Tab(url: URL(string: "https://example.com/nested-switch/existing")!, title: "Existing", spaceID: target)
            manager.adopt([existing], in: target)
            let before = manager.tabs(in: space).map(\.id)
            let controller = window(manager, x: 0)
            defer { controller.window?.close() }

            controller.listMovePickedToTabs([.tab(tabs[0].id)], at: 0, in: target, from: space)
            #expect(manager.tabs(in: target).map(\.id) == [tabs[0].id, tabs[1].id, tabs[2].id, existing.id])
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[2].parentID == tabs[1].id)
            #expect(manager.tabs(in: space).map(\.id) == [tabs[3].id])

            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: space).map(\.id) == before)
            #expect(manager.tabs(in: target).map(\.id) == [existing.id])
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[2].parentID == tabs[1].id)
        }
    }

    /// Several picked parents take each nested child with them in list order, and one undo restores the source tree.
    @Test func pickedParentsAndTheirNestedChildrenMoveTogether() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let target = Library.shared.addSpace(name: "Nested picked target").id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tabs = (0..<5).map { index in
                Tab(url: URL(string: "https://example.com/nested-picked/\(index)")!, title: "Nested \(index)", spaceID: space)
            }
            manager.adopt(tabs, in: space)
            manager.move(tabs[1], to: 1, nesting: .under(tabs[0].id))
            manager.move(tabs[3], to: 3, nesting: .under(tabs[2].id))
            let before = manager.tabs(in: space).map(\.id)
            let controller = window(manager, x: 0)
            defer { controller.window?.close() }

            controller.listMovePickedToSpace([.tab(tabs[0].id), .tab(tabs[2].id)], spaceID: target, from: space)
            #expect(manager.tabs(in: target).map(\.id) == [tabs[0].id, tabs[1].id, tabs[2].id, tabs[3].id])
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[3].parentID == tabs[2].id)
            #expect(manager.tabs(in: space).map(\.id) == [tabs[4].id])

            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: space).map(\.id) == before)
            #expect(manager.tabs(in: target).isEmpty)
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[3].parentID == tabs[2].id)
        }
    }

    /// A single group's loaded members, in either window's manager, ask once before a cross-profile move to tabs or
    /// pinned. Cancel changes nothing; an undo then a second move asks again.
    @Test func aCrossProfileGroupAsksOnceOnEveryMove() throws {
        for pinned in [false, true] {
            try withLibrary {
                let sourceSpace = Library.shared.spaces[0].id
                let profile = Library.shared.addProfile(name: pinned ? "Group Pin Profile" : "Group Tabs Profile")
                let targetSpace = Library.shared.addSpace(name: "Group Profile Target", profile: profile.id).id
                let sourceManager = TabManager(spaceID: sourceSpace)
                let targetManager = TabManager(spaceID: targetSpace)
                defer { sourceManager.invalidate(); targetManager.invalidate() }
                let fixture = try mixedProfileGroup(sourceManager, in: sourceSpace, name: "Reading")
                let source = window(sourceManager, x: 0)
                let target = window(targetManager, x: 950)
                defer { source.window?.close(); target.window?.close() }
                let drop = SidebarDrop(section: pinned ? .bookmarks : .tabs, index: 0, folder: nil,
                                       place: .gap(above: nil, below: nil, depth: 0))

                _ = target.takeGroup(fixture.id, from: source, to: drop, at: .zero)
                var sheets = confirmSheets(in: target)
                #expect(sheets.count == 1, "the profile question is asked once")
                sheets.last?.debugCancel()
                #expect(sourceManager.tabs(inGroup: fixture.id).count == 2, "Cancel leaves the group alone")
                #expect(targetManager.tabs(inGroup: fixture.id).isEmpty)
                #expect(!Library.shared.folders(in: targetSpace).contains { $0.groupID == fixture.id })

                var before = confirmSheets(in: target).count
                _ = target.takeGroup(fixture.id, from: source, to: drop, at: .zero)
                sheets = confirmSheets(in: target)
                #expect(sheets.count == before + 1, "the second move adds one question")
                sheets.last?.debugConfirm()
                if pinned {
                    #expect(targetManager.tabs(inGroup: fixture.id).isEmpty)
                    #expect(Library.shared.folders(in: targetSpace).contains { $0.groupID == fixture.id })
                } else {
                    #expect(targetManager.tabs(inGroup: fixture.id).count == 2)
                }

                source.sidebarUndo.undo()
                #expect(sourceManager.tabs(inGroup: fixture.id).count == 2)
                #expect(targetManager.group(fixture.id) == nil)
                #expect(targetManager.tabs(inGroup: fixture.id).isEmpty)

                before = confirmSheets(in: target).count
                _ = target.takeGroup(fixture.id, from: source, to: drop, at: .zero)
                sheets = confirmSheets(in: target)
                #expect(sheets.count == before + 1, "moving it again adds one question")
            }
        }
    }

    /// A picked set with a group and another row asks once for every move to either section, including mixed loaded
    /// and unloaded members. Cancel changes nothing; undo and moving again asks again.
    @Test func aCrossProfilePickedGroupAsksOnceOnEveryMove() throws {
        for pinned in [false, true] {
            try withLibrary {
                let sourceSpace = Library.shared.spaces[0].id
                let profile = Library.shared.addProfile(name: pinned ? "Picked Group Pin Profile" : "Picked Group Tabs Profile")
                let targetSpace = Library.shared.addSpace(name: "Picked Group Profile Target", profile: profile.id).id
                let sourceManager = TabManager(spaceID: sourceSpace)
                let targetManager = TabManager(spaceID: targetSpace)
                defer { sourceManager.invalidate(); targetManager.invalidate() }
                let fixture = try mixedProfileGroup(sourceManager, in: sourceSpace, name: "Reading")
                let extra = sourceManager.newTab(url: URL(string: "https://example.com/picked-extra")!, spaceID: sourceSpace, select: false)
                let source = window(sourceManager, x: 0)
                let target = window(targetManager, x: 950)
                defer { source.window?.close(); target.window?.close() }
                let items: [SidebarItem] = [.tabGroup(fixture.id), .tab(extra.id)]
                let drop = SidebarDrop(section: pinned ? .bookmarks : .tabs, index: 0, folder: nil,
                                       place: .gap(above: nil, below: nil, depth: 0))

                _ = target.listMovePickedWithGroupToWindow(items, around: .tab(extra.id), to: drop, from: source)
                var sheets = confirmSheets(in: target)
                #expect(sheets.count == 1, "one sheet covers the group and the other row")
                sheets.last?.debugCancel()
                #expect(sourceManager.tabs(inGroup: fixture.id).count == 2, "Cancel leaves the group alone")
                #expect(sourceManager.tab(with: extra.id) != nil)
                #expect(targetManager.tabs(inGroup: fixture.id).isEmpty)

                var before = confirmSheets(in: target).count
                _ = target.listMovePickedWithGroupToWindow(items, around: .tab(extra.id), to: drop, from: source)
                sheets = confirmSheets(in: target)
                #expect(sheets.count == before + 1, "the second move adds one question")
                sheets.last?.debugConfirm()
                if pinned {
                    #expect(targetManager.tabs(inGroup: fixture.id).isEmpty)
                    #expect(Library.shared.folders(in: targetSpace).contains { $0.groupID == fixture.id })
                } else {
                    #expect(targetManager.tabs(inGroup: fixture.id).count == 2)
                }

                source.sidebarUndo.undo()
                #expect(sourceManager.tabs(inGroup: fixture.id).count == 2)
                #expect(sourceManager.tab(with: extra.id) != nil)
                #expect(targetManager.tabs(inGroup: fixture.id).isEmpty)
                #expect(targetManager.tab(with: extra.id) == nil)

                before = confirmSheets(in: target).count
                _ = target.listMovePickedWithGroupToWindow(items, around: .tab(extra.id), to: drop, from: source)
                sheets = confirmSheets(in: target)
                #expect(sheets.count == before + 1, "moving it again adds one question")
            }
        }
    }

    /// Two picked parents carry their nested tabs across windows in pick order, and one undo puts the whole source
    /// tree back, parents and all.
    @Test func pickedParentsAndTheirNestedChildrenMoveToAnotherWindowsTabsTogether() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let tabs = ["P1", "C1", "P2", "C2", "X"].map { title in
                Tab(url: URL(string: "https://example.com/picked-run/\(title)")!, title: title, spaceID: space)
            }
            sourceManager.adopt(tabs, in: space)
            sourceManager.move(tabs[1], to: 1, nesting: .under(tabs[0].id))
            sourceManager.move(tabs[3], to: 3, nesting: .under(tabs[2].id))
            let existing = try #require(targetManager.newTab(url: URL(string: "https://example.com/picked-run/existing")!,
                                                             spaceID: space))
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let sourceList = source.sidebar.list, targetList = target.sidebar.list
            let before = sourceManager.tabs(in: space).map(\.id)
            sourceList.mark(pages: [tabs[0], tabs[2]])
            let targetRow = try #require(rows(targetList).first { $0.key.hasPrefix("tab:") }?.key)
            #expect(drag(sourceList, "tab:P1", to: above(targetRow, in: targetList,
                                                          window: try #require(target.window))))

            #expect(targetManager.tabs(in: space).map(\.id) ==
                    [tabs[0].id, tabs[1].id, tabs[2].id, tabs[3].id, existing.id])
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[3].parentID == tabs[2].id)
            #expect(sourceManager.tabs(in: space).map(\.id) == [tabs[4].id])
            #expect(sourceManager.tab(with: existing.id) == nil)

            target.sidebarUndo.undo()
            #expect(sourceManager.tabs(in: space).map(\.id) == before)
            #expect(targetManager.tabs(in: space).map(\.id) == [existing.id])
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[3].parentID == tabs[2].id)
        }
    }

    /// The same picked runs dropped on another window's Pinned rows cross as one block. Pinning the parents leaves
    /// their children as tabs there, one undo takes the parents out of Pinned and restores every source parent.
    @Test func pickedParentsAndTheirNestedChildrenCrossWindowsToPinnedTogether() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let targetSpace = Library.shared.addSpace(name: "Picked run pinned target").id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: targetSpace)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let tabs = ["P1", "C1", "P2", "C2", "X"].map { title in
                Tab(url: URL(string: "https://example.com/picked-pinned/\(title)")!, title: title, spaceID: space)
            }
            sourceManager.adopt(tabs, in: space)
            sourceManager.move(tabs[1], to: 1, nesting: .under(tabs[0].id))
            sourceManager.move(tabs[3], to: 3, nesting: .under(tabs[2].id))
            let keep = try #require(Library.shared.addBookmark(
                url: URL(string: "https://example.com/picked-pinned/keep")!, title: "Keep", to: targetSpace))
            let existing = try #require(targetManager.newTab(url: URL(string: "https://example.com/picked-pinned/existing")!,
                                                             spaceID: targetSpace))
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let sourceList = source.sidebar.list, targetList = target.sidebar.list
            let before = sourceManager.tabs(in: space).map(\.id)
            sourceList.mark(pages: [tabs[0], tabs[2]])
            #expect(drag(sourceList, "tab:P1", to: above("pin:Keep", in: targetList,
                                                          window: try #require(target.window))))

            let pinned = Library.shared.bookmarks(in: targetSpace).map(\.title)
            #expect(pinned == ["P1", "P2", "Keep"], "actual \(pinned)")
            #expect(targetManager.tabs(in: targetSpace).map(\.id) == [tabs[1].id, tabs[3].id, existing.id])
            #expect(sourceManager.tabs(in: space).map(\.id) == [tabs[4].id])
            #expect(targetManager.tab(with: keep.id) == nil)

            target.sidebarUndo.undo()
            #expect(sourceManager.tabs(in: space).map(\.id) == before)
            #expect(sourceManager.tab(with: tabs[0].id)?.bookmarkID == nil)
            #expect(sourceManager.tab(with: tabs[2].id)?.bookmarkID == nil)
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[3].parentID == tabs[2].id)
            #expect(targetManager.tabs(in: targetSpace).map(\.id) == [existing.id])
            #expect(Library.shared.bookmarks(in: targetSpace).map(\.id) == [keep.id])
        }
    }

    /// A picked group and a picked parent travel together to another window's Tabs. The parent's child and the
    /// group's nested tab both keep their parents; one undo puts the whole picked set back.
    @Test func pickedGroupAndParentWithNestedChildrenCrossWindowsTogether() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let tabs = ["G1", "G2", "P", "C", "X"].map { title in
                Tab(url: URL(string: "https://example.com/picked-group-run/\(title)")!, title: title, spaceID: space)
            }
            sourceManager.adopt(tabs, in: space)
            let group = try #require(sourceManager.makeGroup(with: [tabs[0], tabs[1]], name: "Run Group"))
            sourceManager.move(tabs[1], to: 1, nesting: .under(tabs[0].id))
            sourceManager.move(tabs[3], to: 3, nesting: .under(tabs[2].id))
            let existing = try #require(targetManager.newTab(url: URL(string: "https://example.com/picked-group-run/existing")!,
                                                             spaceID: space))
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let sourceList = source.sidebar.list, targetList = target.sidebar.list
            let before = sourceManager.tabs(in: space).map(\.id)
            sourceList.mark(pages: [tabs[2]], groups: [group])
            let targetRow = try #require(rows(targetList).first { $0.key.hasPrefix("tab:") }?.key)
            #expect(drag(sourceList, "tab:P", to: above(targetRow, in: targetList,
                                                       window: try #require(target.window))))

            let targetRows = rows(targetList)
            #expect(try #require(targetRows["tab:C"]).minX > #require(targetRows["tab:P"]).minX,
                    "the child row is still drawn nested after the move")
            #expect(try #require(targetRows["tab:G2"]).minX > #require(targetRows["tab:G1"]).minX,
                    "the group's nested row is still drawn nested after the move")
            #expect(targetManager.tabs(in: space).map(\.id) ==
                    [tabs[0].id, tabs[1].id, tabs[2].id, tabs[3].id, existing.id])
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[3].parentID == tabs[2].id)
            #expect(tabs[1].groupID == group)
            #expect(sourceManager.tabs(in: space).map(\.id) == [tabs[4].id])

            source.sidebarUndo.undo()
            #expect(sourceManager.tabs(in: space).map(\.id) == before)
            #expect(sourceManager.group(group) != nil)
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[3].parentID == tabs[2].id)
            #expect(targetManager.tabs(in: space).map(\.id) == [existing.id])
            #expect(targetManager.group(group) == nil)
        }
    }

    /// The same picked group and parent dropped on another window's Pinned rows keep the group as a folder, pin the
    /// parent, leave its child as a tab there, and all come back with the nesting in one undo.
    @Test func pickedGroupAndParentWithNestedChildrenCrossWindowsToPinnedTogether() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let targetSpace = Library.shared.addSpace(name: "Picked group run target").id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: targetSpace)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let tabs = ["G1", "G2", "P", "C", "X"].map { title in
                Tab(url: URL(string: "https://example.com/picked-group-pinned/\(title)")!, title: title, spaceID: space)
            }
            sourceManager.adopt(tabs, in: space)
            let group = try #require(sourceManager.makeGroup(with: [tabs[0], tabs[1]], name: "Pinned Run Group"))
            sourceManager.move(tabs[1], to: 1, nesting: .under(tabs[0].id))
            sourceManager.move(tabs[3], to: 3, nesting: .under(tabs[2].id))
            _ = try #require(Library.shared.addBookmark(
                url: URL(string: "https://example.com/picked-group-pinned/keep")!, title: "Keep", to: targetSpace))
            let existing = try #require(targetManager.newTab(url: URL(string: "https://example.com/picked-group-pinned/existing")!,
                                                             spaceID: targetSpace))
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let sourceList = source.sidebar.list, targetList = target.sidebar.list
            let before = sourceManager.tabs(in: space).map(\.id)
            sourceList.mark(pages: [tabs[2]], groups: [group])
            #expect(drag(sourceList, "tab:P", to: above("pin:Keep", in: targetList,
                                                       window: try #require(target.window))))

            let folder = try #require(Library.shared.folders(in: targetSpace).first { $0.groupID == group })
            #expect(folder.name == "Pinned Run Group")
            #expect(targetManager.tabs(in: targetSpace).map(\.id) == [existing.id, tabs[3].id])
            #expect(targetManager.tab(with: tabs[2].id)?.bookmarkID != nil)
            #expect(sourceManager.tabs(in: space).map(\.id) == [tabs[4].id])

            source.sidebarUndo.undo()
            #expect(sourceManager.tabs(in: space).map(\.id) == before)
            #expect(sourceManager.group(group) != nil)
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[3].parentID == tabs[2].id)
            #expect(targetManager.tabs(in: targetSpace).map(\.id) == [existing.id])
            #expect(Library.shared.folders(in: targetSpace).contains { $0.groupID == group } == false)
        }
    }

    /// Picking a child, not its parent, moves the child's own subtree and leaves the parent behind. At the target the
    /// child is a root; undo puts it back under the parent in the source.
    @Test func pickedChildWithChildrenCrossesWindowsWhileItsParentStaysBehind() throws {
        try withLibrary {
            let space = Library.shared.spaces[0].id
            let sourceManager = TabManager(spaceID: space)
            let targetManager = TabManager(spaceID: space)
            defer { sourceManager.invalidate(); targetManager.invalidate() }
            let tabs = ["Parent", "Child", "Grandchild", "X"].map { title in
                Tab(url: URL(string: "https://example.com/child-run/\(title)")!, title: title, spaceID: space)
            }
            sourceManager.adopt(tabs, in: space)
            sourceManager.move(tabs[1], to: 1, nesting: .under(tabs[0].id))
            sourceManager.move(tabs[2], to: 2, nesting: .under(tabs[1].id))
            let existing = try #require(targetManager.newTab(url: URL(string: "https://example.com/child-run/existing")!,
                                                             spaceID: space))
            let source = window(sourceManager, x: 0)
            let target = window(targetManager, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let sourceList = source.sidebar.list, targetList = target.sidebar.list
            let before = sourceManager.tabs(in: space).map(\.id)
            try commandClick(sourceList, .tab(tabs[1].id))
            #expect(sourceList.debugPickOrder == [.tab(tabs[1].id), .tab(tabs[2].id)])
            let targetRow = try #require(rows(targetList).first { $0.key.hasPrefix("tab:") }?.key)
            #expect(drag(sourceList, "tab:Child", to: above(targetRow, in: targetList,
                                                            window: try #require(target.window))))

            #expect(targetManager.tabs(in: space).map(\.id) == [tabs[1].id, tabs[2].id, existing.id])
            #expect(tabs[1].parentID == nil)
            #expect(tabs[2].parentID == tabs[1].id)
            #expect(sourceManager.tabs(in: space).map(\.id) == [tabs[0].id, tabs[3].id])
            #expect(tabs[0].parentID == nil)

            target.sidebarUndo.undo()
            #expect(sourceManager.tabs(in: space).map(\.id) == before)
            #expect(tabs[1].parentID == tabs[0].id)
            #expect(tabs[2].parentID == tabs[1].id)
            #expect(targetManager.tabs(in: space).map(\.id) == [existing.id])
        }
    }

}
