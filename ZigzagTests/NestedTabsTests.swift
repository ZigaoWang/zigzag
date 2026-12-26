import AppKit
import Foundation
import Testing
@testable import Zigzag

/// Nested tabs (#58): a tab and the tabs under it are one unbroken run of the flat list, and every change keeps it so.
struct NestedTabsTests {
    let a = UUID(), b = UUID(), c = UUID(), d = UUID(), e = UUID(), f = UUID()

    private func node(_ id: UUID, _ parent: UUID? = nil) -> TabTree.Node { TabTree.Node(id: id, parent: parent) }

    /// a, under it b (under it c), then d; e on its own.
    private var tree: [TabTree.Node] { [node(a), node(b, a), node(c, b), node(d, a), node(e)] }

    @Test func levelsFollowTheParents() {
        let levels = TabTree.levels(tree)
        #expect(levels[a] == 0 && levels[b] == 1 && levels[c] == 2 && levels[d] == 1 && levels[e] == 0)
    }

    @Test func deepTabsAreDrawnAtTheSecondLevel() {
        let deep = [node(a), node(b, a), node(c, b), node(d, c), node(e, d)]
        let levels = TabTree.levels(deep)
        #expect(levels[e] == 4)
        #expect(TabTree.shownLevel(levels[e]!) == 2)
        #expect(TabTree.shownLevel(levels[c]!) == 2)
        #expect(TabTree.shownLevel(levels[b]!) == 1)
        #expect(TabTree.shownLevel(0) == 0)
    }

    @Test func aLinkOpensAfterWhatItsTabAlreadyOpened() {
        // From a: after d, the last tab under it, so links stay in reading order.
        #expect(TabTree.childIndex(of: a, in: tree) == 4)
        // From b: after c.
        #expect(TabTree.childIndex(of: b, in: tree) == 3)
        // From e, with nothing under it: right below it.
        #expect(TabTree.childIndex(of: e, in: tree) == 5)
    }

    @Test func closingAParentMovesItsTabsUpALevel() {
        let closed = TabTree.removing(a, from: tree)
        #expect(closed == [node(b), node(c, b), node(d), node(e)])
        // A tab in the middle: its tab goes under its own parent.
        #expect(TabTree.removing(b, from: tree) == [node(a), node(c, a), node(d, a), node(e)])
    }

    @Test func movingAParentTakesItsTabs() {
        // a to the end: its whole run follows, after e.
        let moved = TabTree.moving(a, to: 1, parent: nil, in: tree)
        #expect(moved.map(\.id) == [e, a, b, c, d])
        #expect(moved.first { $0.id == b }?.parent == a)
        #expect(moved.first { $0.id == a }?.parent == nil)
        #expect(TabTree.repaired(moved) == moved)
    }

    @Test func aPlaceInsideItsOwnRunLandsAfterIt() {
        // Without a alone the list is b c d e; "before d" is inside a's run, so a stays put, before e.
        let at = TabTree.indexWithoutRun(2, moving: a, in: tree)
        #expect(at == 0)
        #expect(TabTree.indexWithoutRun(3, moving: a, in: tree) == 0)
        #expect(TabTree.indexWithoutRun(4, moving: a, in: tree) == 1)
    }

    @Test func draggingInMakesAChild() {
        // e dropped between b's run and d, under a.
        let moved = TabTree.moving(e, to: 3, parent: a, in: tree)
        #expect(moved.map(\.id) == [a, b, c, e, d])
        #expect(moved.first { $0.id == e }?.parent == a)
        #expect(TabTree.repaired(moved) == moved)
    }

    @Test func draggingOutMakesATabOfItsOwn() {
        // d dragged to the top level after everything.
        let moved = TabTree.moving(d, to: 4, parent: nil, in: tree)
        #expect(moved.map(\.id) == [a, b, c, e, d])
        #expect(moved.last?.parent == nil)
    }

    @Test func aParentThatWouldBreakAGroupIsPassedOver() {
        // Asked to put e at the top level between b and d: d would lose a, so e joins a's group instead.
        let moved = TabTree.moving(e, to: 1, parent: nil, in: tree)
        #expect(moved.map(\.id) == [a, e, b, c, d])
        #expect(moved.first { $0.id == e }?.parent == a)
        #expect(TabTree.repaired(moved) == moved)
        // Never under itself or a tab of its own.
        let own = TabTree.moving(a, to: 0, parent: c, in: tree)
        #expect(own.first { $0.id == a }?.parent == nil)
    }

    @Test func insertingKeepsGroupsWhole() {
        #expect(TabTree.canInsert(at: 1, parent: a, in: tree))
        #expect(!TabTree.canInsert(at: 1, parent: nil, in: tree))
        #expect(TabTree.canInsert(at: 4, parent: nil, in: tree))
        #expect(TabTree.canInsert(at: 3, parent: b, in: tree))
        #expect(TabTree.parentForInsertion(at: 3, in: tree) == a)
        #expect(TabTree.parentForInsertion(at: 5, in: tree) == nil)
        #expect(TabTree.parent(at: 1, preferring: nil, in: tree) == a)
    }

    @Test func moveUpAndDownStayAtTheirLevel() {
        // d up: past b and c, to just under a.
        #expect(TabTree.siblingMoveTarget(d, by: -1, in: tree) == 1)
        // b down: past d; in the list without b's run (a d e), after d.
        #expect(TabTree.siblingMoveTarget(b, by: 1, in: tree) == 2)
        // The first and last of a group go no further.
        #expect(TabTree.siblingMoveTarget(b, by: -1, in: tree) == nil)
        #expect(TabTree.siblingMoveTarget(d, by: 1, in: tree) == nil)
        // a down past e, with everything under it.
        #expect(TabTree.siblingMoveTarget(a, by: 1, in: tree) == 1)
    }

    @Test func aDropAtAGapPicksItsGroup() {
        let notSetIn: (Int) -> Bool = { _ in false }
        let setIn: (Int) -> Bool = { _ in true }
        // Right under a, whose tabs show: under a.
        #expect(TabTree.dropParent(before: a, after: b, in: tree, setIn: notSetIn) == a)
        // Between two of a's tabs: under a.
        #expect(TabTree.dropParent(before: c, after: d, in: tree, setIn: notSetIn) == a)
        // After a's last tab, before e: set in, it stays in a's group; out at the edge, it's a tab of its own.
        #expect(TabTree.dropParent(before: d, after: e, in: tree) { $0 <= 1 } == a)
        #expect(TabTree.dropParent(before: d, after: e, in: tree, setIn: notSetIn) == nil)
        // After c, deepest: set in only as far as b's tabs.
        #expect(TabTree.dropParent(before: c, after: d, in: tree) { $0 >= 2 } == b)
        // Below a tab with nothing under it: never nested by the gap alone.
        #expect(TabTree.dropParent(before: e, after: nil, in: tree, setIn: notSetIn) == nil)
        #expect(TabTree.dropParent(before: nil, after: a, in: tree, setIn: setIn) == nil)
    }

    @Test func setInPastTheRowAboveADropGoesUnderIt() {
        // e has nothing under it: set in a level past it, the drop goes under it (#523); not set in, beside it.
        #expect(TabTree.dropParent(before: e, after: nil, in: tree) { $0 >= 1 } == e)
        #expect(TabTree.dropParent(before: e, after: nil, in: tree) { $0 < 1 } == nil)
        // d, under a: set in a level past it, under d; only as far as d, under a.
        #expect(TabTree.dropParent(before: d, after: e, in: tree) { $0 >= 2 } == d)
        #expect(TabTree.dropParent(before: d, after: e, in: tree) { $0 == 1 } == a)
        // c is as deep as tabs are set in: nothing goes under it by a drop.
        #expect(TabTree.dropParent(before: c, after: d, in: tree) { _ in true } == b)
        #expect(!TabTree.canNestUnder(level: 2) && TabTree.canNestUnder(level: 1))
        // Asked not to nest (from another window): as before.
        #expect(TabTree.dropParent(before: e, after: nil, in: tree, nests: false) { _ in true } == nil)
        // Dropped there, e's run stays whole and the tab is e's last.
        let moved = TabTree.moving(f, to: 5, parent: e, in: tree + [node(f)])
        #expect(moved.last == node(f, e))
        #expect(TabTree.repaired(moved) == moved)
    }

    @Test func movingAcrossSetsTheCarriedRowInAndOut() {
        let step = SidebarListView.folderIndent
        let level: (CGFloat, CGFloat, Int) -> Int = { pointer, grabbed, depth in
            let x = SidebarListView.nestX(pointer: pointer, grabbedAt: grabbed, depth: depth)
            return (0...3).last { SidebarListView.setsIn(x, depth: $0) } ?? 0
        }
        // A top-level row picked up at x 100: where it was, its own level.
        #expect(level(100, 100, 0) == 0)
        // A whole step right, a level in; two steps, two.
        #expect(level(100 + step, 100, 0) == 1)
        #expect(level(100 + step * 2, 100, 0) == 2)
        // Less than a step either way is a slip, not a move.
        #expect(level(100 + step - 1, 100, 0) == 0)
        #expect(level(100 - step, 100, 0) == 0)
        // A nested row stays at its level where it was, and through a slip; a step left takes it out.
        #expect(level(60, 60, 1) == 1)
        #expect(level(60 - step + 1, 60, 1) == 1)
        #expect(level(60 + step - 1, 60, 1) == 1)
        #expect(level(60 - step, 60, 1) == 0)
    }

    @MainActor @Test func theResolvedDropStepsInFromWhereTheRowWasPickedUp() throws {
        let tree = TabDropFixture.standard()
        let cID = try tree.tabID("C")
        let c = SidebarItem.tab(cID)
        let a1 = SidebarItem.tab(try tree.tabID("A1"))
        let a1ID = try tree.tabID("A1")
        let a1a = SidebarItem.tab(try tree.tabID("A1a"))
        let b = SidebarItem.tab(try tree.tabID("B"))
        // An ordinary gap keeps the row's level wherever the pointer is across: above A1 and above A1a.
        for gap in [a1, a1a] {
            let left = try #require(tree.drop(try tree.point(in: gap, .above, x: 0), carrying: c, grabbedAt: 0))
            let right = try #require(tree.drop(try tree.point(in: gap, .above, x: 200), carrying: c, grabbedAt: 0))
            #expect(left.place == right.place)
            #expect(left.folder == right.folder)
        }
        // Below the last row inside A1: short of a step it lands after A, two steps in it goes inside A1.
        let outside = try #require(tree.drop(try tree.point(in: a1a, .below, x: SidebarListView.indent(depth: 1) - 1),
                                             carrying: c, grabbedAt: 0))
        #expect(outside.place == .gap(above: a1a, below: b, depth: 0))
        let inside = try #require(tree.drop(try tree.point(in: a1a, .below, x: SidebarListView.indent(depth: 2) + 1),
                                            carrying: c, grabbedAt: 0))
        #expect(inside.place == .gap(above: a1a, below: b, depth: 2))
        #expect(inside.folder == a1ID)
        // Below a row with no children: after it, or a step in, its first child.
        let endOutside = try #require(tree.drop(try tree.point(in: c, .below, x: 0), carrying: SidebarItem.tab(try tree.tabID("B")),
                                                grabbedAt: 0))
        let endInside = try #require(tree.drop(try tree.point(in: c, .below, x: SidebarListView.indent(depth: 1) + 1),
                                               carrying: SidebarItem.tab(try tree.tabID("B")), grabbedAt: 0))
        #expect(endOutside.place == .gap(above: c, below: nil, depth: 0))
        #expect(endOutside.folder == nil)
        #expect(endInside.place == .gap(above: c, below: nil, depth: 1))
        #expect(endInside.folder == cID)
    }

    @Test func nestTabGoesUnderTheTabAboveAtItsLevel() {
        // e under a, after d: a's last tab, its place unchanged.
        let e1 = TabTree.nesting(e, in: tree)
        #expect(e1 == [node(a), node(b, a), node(c, b), node(d, a), node(e, a)])
        // d under b, after c.
        #expect(TabTree.nesting(d, in: tree) == [node(a), node(b, a), node(c, b), node(d, b), node(e)])
        // Nothing above at its level, or the tab above as deep as tabs are set in: no change.
        #expect(TabTree.nesting(a, in: tree) == nil)
        #expect(TabTree.nesting(b, in: tree) == nil)
        let deep = [node(a), node(b, a), node(c, b), node(d, b)]
        #expect(TabTree.nesting(d, in: deep) == nil)
        // It takes its own tabs along.
        let withChild = tree + [node(f, e)]
        #expect(TabTree.nesting(e, in: withChild) == [node(a), node(b, a), node(c, b), node(d, a), node(e, a), node(f, e)])
    }

    @Test func unnestTabGoesJustAfterItsTabsRun() {
        // b out of a: after a's run, top level, with c under it; d stays under a.
        let out = TabTree.unnesting(b, in: tree)
        #expect(out == [node(a), node(d, a), node(b), node(c, b), node(e)])
        #expect(out.map(TabTree.repaired) == out)
        // c out of b: after b's run, under a.
        #expect(TabTree.unnesting(c, in: tree) == [node(a), node(b, a), node(c, a), node(d, a), node(e)])
        // At the top level: nowhere to go.
        #expect(TabTree.unnesting(a, in: tree) == nil)
        // Nest then unnest: back as it was.
        #expect(TabTree.nesting(e, in: tree).flatMap { TabTree.unnesting(e, in: $0) } == tree)
    }

    @MainActor @Test func nestAndUnnestTabUndoAndAreSaved() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<4).map { Tab(url: URL(string: "https://example.com/nest/\($0)"), title: "T\($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[1])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        // ⌃⇧→ on the second tab: under the first. The first tab has nothing above it.
        #expect(controller.tabManager.nestedArrangement(of: tabs[0], deeper: true) == nil)
        controller.nestTab(nil)
        #expect(tabs[1].parentID == tabs[0].id)
        // ⌘Z puts it back at the top level; ⌃⇧← does too.
        controller.sidebarUndo.undo()
        #expect(tabs[1].parentID == nil)
        manager.nest(tabs[1], deeper: true)
        controller.unnestTab(nil)
        #expect(tabs[1].parentID == nil)
        controller.sidebarUndo.undo()
        #expect(tabs[1].parentID == tabs[0].id)
        // Under a folded tab, it unfolds so the tab stays in sight.
        manager.select(tabs[2])
        tabs[0].isCollapsed = true
        controller.nestTab(nil)
        #expect(tabs[2].parentID == tabs[0].id && !tabs[0].isCollapsed)
        // A split goes under no tab.
        manager.restoreSplit(TabManager.SplitPair(left: tabs[2].id, right: tabs[3].id))
        #expect(manager.nestedArrangement(of: tabs[2], deeper: true) == nil)
        // The session keeps the nesting: saved, read back and put in a new window as it was.
        let states = manager.tabs(in: space).map { SessionState.TabState($0, parent: $0.parentID) }
        let back = try JSONDecoder().decode([SessionState.TabState].self, from: JSONEncoder().encode(states))
        let restored = back.map { state -> Tab in
            let tab = Tab(id: state.id, url: state.url, title: state.title, spaceID: space)
            state.apply(to: tab)
            return tab
        }
        let again = TabManager(spaceID: space)
        defer { again.invalidate() }
        again.adopt(restored, in: space)
        #expect(again.treeNodes(in: space) == manager.treeNodes(in: space))
        manager.tabs(in: space).forEach { $0.close() }
        restored.forEach { $0.close() }
    }

    @Test func repairDropsParentsThatBreakTheRule() {
        // f's parent is gone, d's parent is below it, and c's run is broken by e.
        let broken = [node(d, b), node(a), node(b, a), node(e), node(c, b), node(f, UUID())]
        let fixed = TabTree.repaired(broken)
        #expect(fixed.map(\.id) == broken.map(\.id))
        #expect(fixed.map(\.parent) == [nil, nil, a, nil, nil, nil])
        #expect(TabTree.repaired(tree) == tree)
    }

    @Test func descendantsAreTheWholeRun() {
        #expect(TabTree.descendants(of: a, in: tree) == [b, c, d])
        #expect(TabTree.descendants(of: b, in: tree) == [c])
        #expect(TabTree.descendants(of: e, in: tree).isEmpty)
        #expect(TabTree.hasChildren(a, in: tree) && !TabTree.hasChildren(c, in: tree))
    }

    @Test func closingManyAndPuttingThemBackKeepsTheirNesting() {
        // a, b under it, c under b, closed together (a first): each closes with its own tab lifted a level.
        var nodes = [node(a), node(b, a), node(c, b), node(e)]
        var records: [(id: UUID, index: Int, parent: UUID?, children: [UUID])] = []
        for id in [a, b, c] {
            let i = nodes.firstIndex { $0.id == id }!
            records.append((id, i, nodes[i].parent, nodes.filter { $0.parent == id }.map(\.id)))
            nodes = TabTree.removing(id, from: nodes)
        }
        #expect(nodes == [node(e)])
        // Put back in reverse, each as a new tab with a new id: the ones already back are found by the ids they have now.
        var now: [UUID: UUID] = [:]
        for record in records.reversed() {
            let id = UUID()
            nodes = TabTree.reinserting(id, at: record.index, parent: record.parent.map { now[$0] ?? $0 },
                                        children: Set(record.children.map { now[$0] ?? $0 }), in: nodes)
            now[record.id] = id
        }
        let (newA, newB, newC) = (now[a]!, now[b]!, now[c]!)
        #expect(nodes == [node(newA), node(newB, newA), node(newC, newB), node(e)])
    }

    @Test func closingAFoldedTabClosesWhatIsUnderIt() {
        // Folded (#155): a and everything under it, in list order. Unfolded: a alone, the rest move up a level.
        #expect(TabTree.closing(a, folded: true, in: tree) == [a, b, c, d])
        #expect(TabTree.closing(a, folded: false, in: tree) == [a])
        #expect(TabTree.closing(b, folded: true, in: tree) == [b, c])
        // Folded with nothing under it, or gone: as ever.
        #expect(TabTree.closing(e, folded: true, in: tree) == [e])
        #expect(TabTree.closing(f, folded: true, in: tree).isEmpty)
    }

    /// Closes these one by one as TabManager.close does (the tab you're on last), then puts them back in reverse as
    /// ⌘Z does, each as a new tab: the list it ends with, in the old ids.
    private func closeAndPutBack(_ ids: [UUID], selected: UUID?, in start: [TabTree.Node]) -> (closed: [TabTree.Node], back: [TabTree.Node]) {
        let order = ids.filter { $0 != selected } + ids.filter { $0 == selected }
        var nodes = start
        var records: [(id: UUID, index: Int, parent: UUID?, children: [UUID])] = []
        for id in order {
            let i = nodes.firstIndex { $0.id == id }!
            records.append((id, i, nodes[i].parent, nodes.filter { $0.parent == id }.map(\.id)))
            nodes = TabTree.removing(id, from: nodes)
        }
        let closed = nodes
        var now: [UUID: UUID] = [:]
        for record in records.reversed() {
            let id = UUID()
            nodes = TabTree.reinserting(id, at: record.index, parent: record.parent.map { now[$0] ?? $0 },
                                        children: Set(record.children.map { now[$0] ?? $0 }), in: nodes)
            now[record.id] = id
        }
        let old = Dictionary(uniqueKeysWithValues: now.map { ($1, $0) })
        return (closed, nodes.map { node(old[$0.id] ?? $0.id, $0.parent.map { old[$0] ?? $0 }) })
    }

    @Test func undoBringsAFoldedTabBackWithEverythingUnderIt() {
        let start = tree + [node(f, e)]
        let closing = TabTree.closing(a, folded: true, in: start)
        // On a, the folded tab: it closes last.
        let onIt = closeAndPutBack(closing, selected: a, in: start)
        #expect(onIt.closed == [node(e), node(f, e)])
        #expect(onIt.back == start)
        // On another tab, and on a tab inside the fold (it shows while you're on it).
        #expect(closeAndPutBack(closing, selected: e, in: start).back == start)
        #expect(closeAndPutBack(closing, selected: c, in: start).back == start)
    }

    @Test func aTabPutBackUnderAParentThatIsBackFirst() {
        // c closed, then b; ⇧⌘T brings b back first, then c, which goes under b again.
        var nodes = TabTree.removing(c, from: tree)
        nodes = TabTree.removing(b, from: nodes)
        let newB = UUID()
        nodes = TabTree.reinserting(newB, at: 1, parent: a, children: [], in: nodes)
        let newC = UUID()
        nodes = TabTree.reinserting(newC, at: 2, parent: newB, children: [], in: nodes)
        #expect(nodes == [node(a), node(newB, a), node(newC, newB), node(d, a), node(e)])
        #expect(TabTree.repaired(nodes) == nodes)
    }

    @Test func aSplitHalfStandsAtTheTopLevelWithoutBreakingItsGroup() {
        // b becomes half of a split: c moves up under a where it is, b goes after a's group, and d stays in it.
        let lifted = TabTree.liftingToTopLevel(b, in: tree)
        #expect(lifted == [node(a), node(c, a), node(d, a), node(b), node(e)])
        #expect(TabTree.repaired(lifted) == lifted)
        // A tab at the top level stays put; the tabs under it move up a level.
        #expect(TabTree.liftingToTopLevel(a, in: tree) == [node(a), node(b), node(c, b), node(d), node(e)])
        // A deep tab goes after the whole group it was in.
        #expect(TabTree.liftingToTopLevel(c, in: tree) == [node(a), node(b, a), node(d, a), node(c), node(e)])
        #expect(TabTree.liftingToTopLevel(f, in: tree) == tree)
    }

    // MARK: Saving

    @Test func aSessionFromBeforeNestedTabsOpens() throws {
        let json = #"{"id":"\#(a.uuidString)","title":"Old","lastActivated":0,"createdAt":0}"#
        let state = try JSONDecoder().decode(SessionState.TabState.self, from: Data(json.utf8))
        #expect(state.parentID == nil)
        #expect(state.collapsed == nil)
        #expect(state.title == "Old")
    }

    @Test func nestingIsSavedAndReadBack() throws {
        let saved = SessionState.TabState(id: b, url: URL(string: "https://example.com"), title: "B", lastActivated: Date(timeIntervalSince1970: 1),
                                          createdAt: Date(timeIntervalSince1970: 1), customTitle: nil, parentID: a, collapsed: true)
        let back = try JSONDecoder().decode(SessionState.TabState.self, from: JSONEncoder().encode(saved))
        #expect(back.parentID == a)
        #expect(back.collapsed == true)
    }

    @Test func tabsUnderAnUnsavedTabAreSavedALevelUp() {
        // b has no page yet and isn't saved: c is saved under a.
        let parents = SessionState.savedParents(tree, keeping: [a, c, d, e])
        #expect(parents == [c: a, d: a])
        #expect(SessionState.savedParents(tree, keeping: [a, b, c, d, e]) == [b: a, c: b, d: a])
    }

    // MARK: A picked subset across spaces

    /// J with T1 under it and T2 under T1, then S beside them. The window shows Personal; `other` is the space the
    /// dot leads to.
    @MainActor
    private func withPickedSubsetWindow(
        _ body: (BrowserWindowController, Tab, Tab, Tab, Tab, UUID, UUID) throws -> Void
    ) throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let personal = Library.shared.spaces[0].id
        let other = Library.shared.addSpace(name: "Picked subset space").id
        let manager = TabManager(spaceID: personal)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 640, height: 620))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        func tab(_ title: String) -> Tab {
            let tab = Tab(url: URL(string: "https://example.com/subset/\(title.lowercased())")!, title: title, spaceID: personal)
            manager.adopt([tab], in: personal)
            return tab
        }
        let parent = tab("J"), child = tab("T1"), grandchild = tab("T2"), sibling = tab("S")
        child.parentID = parent.id
        grandchild.parentID = child.id
        manager.structureChanged()
        controller.sidebar.reloadSpaces(current: personal)
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.layoutSubtreeIfNeeded()
        try body(controller, parent, child, grandchild, sibling, personal, other)
    }

    /// Picks up `title` and lets go on `space`'s dot, optionally after the dot's own switch filled the window with
    /// that space first. The caller cancels the finger afterwards.
    @MainActor
    private func dropSubsetOnDot(_ title: String, to space: UUID, switchSpace: Bool,
                                 in controller: BrowserWindowController) throws -> TouchCarry {
        let dot = try #require(controller.sidebar.dot(for: space))
        let window = try #require(controller.window)
        let point = window.convertPoint(toScreen: dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(controller.sidebar.list.debugBeginDrag("tab:\(title)"), "the row starts its drag")
        finger.move(to: point)
        if switchSpace {
            controller.listSwitchSpaceDuringDrag(space)
            #expect(controller.tabManager.currentSpaceID == space, "the dot switches before the release")
        }
        finger.release(at: point)
        return finger
    }

    /// J and T1 picked, T2 left unmarked: only J and T1 go to the other space, and T2 stays where they were.
    @MainActor
    @Test func aPickedParentAndLastChildMoveOnlyThePickedSubsetToAnotherSpace() throws {
        try withPickedSubsetWindow { controller, parent, child, grandchild, sibling, personal, other in
            let manager = controller.tabManager
            controller.sidebar.list.mark(pages: [parent, child])
            let finger = try dropSubsetOnDot("J", to: other, switchSpace: false, in: controller)
            defer { finger.cancel() }
            #expect(manager.tabs(in: other).map(\.id) == [parent.id, child.id],
                    "actual \(manager.tabs(in: other).map(\.displayTitle))")
            #expect(manager.tab(with: child.id)?.parentID == parent.id, "the picked child keeps its parent")
            #expect(manager.tabs(in: personal).map(\.id) == [grandchild.id, sibling.id],
                    "actual \(manager.tabs(in: personal).map(\.displayTitle))")
            #expect(manager.tab(with: grandchild.id)?.parentID == nil, "the unmarked grandchild stays, one level up")
        }
    }

    /// The same subset by the dot after it switched the window: still only J and T1.
    @MainActor
    @Test func aPickedParentAndLastChildMoveOnlyThePickedSubsetByTheDot() throws {
        try withPickedSubsetWindow { controller, parent, child, grandchild, sibling, personal, other in
            let manager = controller.tabManager
            controller.sidebar.list.mark(pages: [parent, child])
            let finger = try dropSubsetOnDot("J", to: other, switchSpace: true, in: controller)
            defer { finger.cancel() }
            #expect(manager.tabs(in: other).map(\.id) == [parent.id, child.id],
                    "actual \(manager.tabs(in: other).map(\.displayTitle))")
            #expect(manager.tab(with: child.id)?.parentID == parent.id)
            #expect(manager.tabs(in: personal).map(\.id) == [grandchild.id, sibling.id],
                    "actual \(manager.tabs(in: personal).map(\.displayTitle))")
            #expect(manager.tab(with: grandchild.id)?.parentID == nil)
        }
    }

    /// The unmarked grandchild keeps the parent's old place and loses the parent that moved.
    @MainActor
    @Test func anUnpickedNestedChildStaysBehindOneLevelUpAcrossSpaces() throws {
        try withPickedSubsetWindow { controller, parent, child, grandchild, _, personal, other in
            let manager = controller.tabManager
            controller.sidebar.list.mark(pages: [parent, child])
            let finger = try dropSubsetOnDot("J", to: other, switchSpace: true, in: controller)
            defer { finger.cancel() }
            let left = manager.tabs(in: personal)
            #expect(left.first === grandchild, "it keeps the place the run had, actual \(left.map(\.displayTitle))")
            #expect(grandchild.parentID == nil, "the parent that moved no longer holds it")
            #expect(grandchild.spaceID == personal)
        }
    }

    /// The carried deck's count is the number that actually move.
    @MainActor
    @Test func theDragBadgeAndTheMovedTabsAgreeForASubset() throws {
        try withPickedSubsetWindow { controller, parent, child, _, _, _, other in
            let manager = controller.tabManager, list = controller.sidebar.list
            list.mark(pages: [parent, child])
            let dot = try #require(controller.sidebar.dot(for: other))
            let window = try #require(controller.window)
            let point = window.convertPoint(toScreen: dot.convert(NSPoint(x: dot.bounds.midX, y: dot.bounds.midY), to: nil))
            let finger = TouchCarry()
            TouchCarry.starting = finger
            #expect(list.debugBeginDrag("tab:J"))
            finger.move(to: point)
            #expect(list.debugDragBadgeTotal() == 2, "the badge counts the picked set")
            finger.release(at: point)
            defer { finger.cancel() }
            #expect(manager.tabs(in: other).count == 2,
                    "actual \(manager.tabs(in: other).map(\.displayTitle))")
            #expect(list.debugDragBadgeTotal() == nil, "the badge goes with the drag")
        }
    }

    /// One undo puts the whole source tree back, parents and order.
    @MainActor
    @Test func undoAfterASubsetCrossesSpacesRestoresTheSourceTree() throws {
        try withPickedSubsetWindow { controller, parent, child, grandchild, sibling, personal, other in
            let manager = controller.tabManager
            controller.sidebar.list.mark(pages: [parent, child])
            let finger = try dropSubsetOnDot("J", to: other, switchSpace: true, in: controller)
            defer { finger.cancel() }
            #expect(manager.tabs(in: personal).map(\.id) == [grandchild.id, sibling.id])
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: personal).map(\.id) == [parent.id, child.id, grandchild.id, sibling.id],
                    "actual \(manager.tabs(in: personal).map(\.displayTitle))")
            #expect(manager.tab(with: child.id)?.parentID == parent.id)
            #expect(manager.tab(with: grandchild.id)?.parentID == child.id)
            #expect(manager.tabs(in: other).isEmpty)
        }
    }

    /// Which tab each tab in a space is under, by id: the whole shape, not only the titles.
    private func parents(_ manager: TabManager, in space: UUID) -> [UUID: UUID] {
        Dictionary(manager.tabs(in: space).compactMap { tab in tab.parentID.map { (tab.id, $0) } },
                   uniquingKeysWith: { first, _ in first })
    }

    /// J > T1 > T2 > T3 and S beside them, all from Personal. `J`, `T1`, `T2`, `T3` and `S` come out in that order.
    @MainActor
    private func withDeepSubsetWindow(
        _ body: (BrowserWindowController, Tab, Tab, Tab, Tab, Tab, UUID, UUID) throws -> Void
    ) throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let personal = Library.shared.spaces[0].id
        let other = Library.shared.addSpace(name: "Deep subset space").id
        let manager = TabManager(spaceID: personal)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 640, height: 620))
        defer { controller.window?.close() }
        controller.window?.orderFront(nil)
        func tab(_ title: String) -> Tab {
            let tab = Tab(url: URL(string: "https://example.com/deep/\(title.lowercased())")!, title: title, spaceID: personal)
            manager.adopt([tab], in: personal)
            return tab
        }
        let parent = tab("J"), child = tab("T1"), grandchild = tab("T2"), great = tab("T3"), sibling = tab("S")
        child.parentID = parent.id
        grandchild.parentID = child.id
        great.parentID = grandchild.id
        manager.structureChanged()
        controller.sidebar.reloadSpaces(current: personal)
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.layoutSubtreeIfNeeded()
        try body(controller, parent, child, grandchild, great, sibling, personal, other)
    }

    /// J and T1 picked: the picked child lands under J, its nearest moving parent.
    @MainActor
    @Test func aPickedChildLandsUnderItsNearestMovingParent() throws {
        try withPickedSubsetWindow { controller, parent, child, grandchild, sibling, personal, other in
            let manager = controller.tabManager
            controller.sidebar.list.mark(pages: [parent, child])
            let finger = try dropSubsetOnDot("J", to: other, switchSpace: false, in: controller)
            defer { finger.cancel() }
            #expect(manager.tabs(in: other).map(\.id) == [parent.id, child.id],
                    "actual \(manager.tabs(in: other).map(\.displayTitle))")
            #expect(parents(manager, in: other) == [child.id: parent.id])
            #expect(manager.tabs(in: personal).map(\.id) == [grandchild.id, sibling.id],
                    "actual \(manager.tabs(in: personal).map(\.displayTitle))")
            #expect(parents(manager, in: personal).isEmpty)
        }
    }

    /// J and T2 picked: T1 stays behind, so T2 hangs under J, its nearest moving ancestor.
    @MainActor
    @Test func aPickedGrandchildLandsUnderItsNearestMovingParent() throws {
        try withPickedSubsetWindow { controller, parent, child, grandchild, sibling, personal, other in
            let manager = controller.tabManager
            controller.sidebar.list.mark(pages: [parent, grandchild])
            let finger = try dropSubsetOnDot("J", to: other, switchSpace: false, in: controller)
            defer { finger.cancel() }
            #expect(manager.tabs(in: other).map(\.id) == [parent.id, grandchild.id],
                    "actual \(manager.tabs(in: other).map(\.displayTitle))")
            #expect(parents(manager, in: other) == [grandchild.id: parent.id])
            #expect(manager.tabs(in: personal).map(\.id) == [child.id, sibling.id],
                    "actual \(manager.tabs(in: personal).map(\.displayTitle))")
            #expect(parents(manager, in: personal).isEmpty)
        }
    }

    /// J and T1 picked: T2 stays in Personal, in its old place, one level up.
    @MainActor
    @Test func anUnpickedChildStaysBehindOneLevelUpWhenItsParentMoves() throws {
        try withPickedSubsetWindow { controller, parent, child, grandchild, sibling, personal, other in
            let manager = controller.tabManager
            controller.sidebar.list.mark(pages: [parent, child])
            let finger = try dropSubsetOnDot("J", to: other, switchSpace: true, in: controller)
            defer { finger.cancel() }
            #expect(manager.tabs(in: personal).map(\.id) == [grandchild.id, sibling.id],
                    "actual \(manager.tabs(in: personal).map(\.displayTitle))")
            #expect(parents(manager, in: personal).isEmpty)
            #expect(manager.tab(with: grandchild.id)?.parentID == nil)
        }
    }

    /// One undo puts the child left behind back under the parent that moved.
    @MainActor
    @Test func undoRestoresAChildLeftBehindUnderItsMovingParent() throws {
        try withPickedSubsetWindow { controller, parent, child, grandchild, sibling, personal, other in
            let manager = controller.tabManager
            controller.sidebar.list.mark(pages: [parent, child])
            let finger = try dropSubsetOnDot("J", to: other, switchSpace: true, in: controller)
            defer { finger.cancel() }
            #expect(manager.tab(with: grandchild.id)?.parentID == nil)
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: personal).map(\.id) == [parent.id, child.id, grandchild.id, sibling.id],
                    "actual \(manager.tabs(in: personal).map(\.displayTitle))")
            #expect(parents(manager, in: personal) == [child.id: parent.id, grandchild.id: child.id])
            #expect(manager.tabs(in: other).isEmpty)
        }
    }

    /// J and T2 picked: one undo restores the whole tree, J > T1 > T2, in the source order.
    @MainActor
    @Test func undoRestoresTheWholeTreeAfterASubsetMove() throws {
        try withPickedSubsetWindow { controller, parent, child, grandchild, sibling, personal, other in
            let manager = controller.tabManager
            controller.sidebar.list.mark(pages: [parent, grandchild])
            let finger = try dropSubsetOnDot("J", to: other, switchSpace: true, in: controller)
            defer { finger.cancel() }
            #expect(parents(manager, in: other) == [grandchild.id: parent.id])
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: personal).map(\.id) == [parent.id, child.id, grandchild.id, sibling.id],
                    "actual \(manager.tabs(in: personal).map(\.displayTitle))")
            #expect(parents(manager, in: personal) == [child.id: parent.id, grandchild.id: child.id])
            #expect(manager.tabs(in: other).isEmpty)
        }
    }

    /// J > T1 > T2 > T3, with J and T2 picked: one undo puts all four levels and the order back in Personal.
    @MainActor
    @Test func undoRestoresThreeLevelsAfterASubsetCrossesSpaces() throws {
        try withDeepSubsetWindow { controller, parent, child, grandchild, great, sibling, personal, other in
            let manager = controller.tabManager
            controller.sidebar.list.mark(pages: [parent, grandchild])
            let finger = try dropSubsetOnDot("J", to: other, switchSpace: true, in: controller)
            defer { finger.cancel() }
            #expect(manager.tabs(in: other).map(\.id) == [parent.id, grandchild.id],
                    "actual \(manager.tabs(in: other).map(\.displayTitle))")
            #expect(parents(manager, in: other) == [grandchild.id: parent.id])
            #expect(manager.tabs(in: personal).map(\.id) == [child.id, great.id, sibling.id],
                    "actual \(manager.tabs(in: personal).map(\.displayTitle))")
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: personal).map(\.id) == [parent.id, child.id, grandchild.id, great.id, sibling.id],
                    "actual \(manager.tabs(in: personal).map(\.displayTitle))")
            #expect(parents(manager, in: personal) == [child.id: parent.id, grandchild.id: child.id, great.id: grandchild.id])
            #expect(manager.tabs(in: other).isEmpty)
        }
    }

    /// ⌘-clicks a row as the sidebar does, so the pick it starts is a pick the user built.
    @MainActor
    private func commandClick(_ tab: Tab, in list: SidebarListView) {
        let pickable = list.debugItems.filter(\.isPickable)
        guard let index = pickable.firstIndex(of: .tab(tab.id)) else { return }
        list.debugMark(index, shift: false)
    }

    /// A screen point from a row frame in the window's top-left points.
    @MainActor
    private func screenPoint(_ topLeft: NSPoint, in window: NSWindow) -> NSPoint {
        window.convertPoint(toScreen: NSPoint(x: topLeft.x, y: window.frame.height - topLeft.y))
    }

    /// Picks `tab` up and lets it go below the last tab row, one step left per level it sat in, so it lands at the end
    /// of the list at the top level.
    @MainActor
    private func dragToEnd(_ tab: Tab, in controller: BrowserWindowController) throws {
        let list = controller.sidebar.list
        let window = try #require(controller.window)
        let frames = Dictionary(uniqueKeysWithValues: list.debugRows())
        let carried = try #require(frames["tab:\(tab.displayTitle)"])
        let last = try #require(frames.filter { $0.key.hasPrefix("tab:") }
            .max { $0.value.maxY < $1.value.maxY }?.value)
        // The level moves by whole steps from the pick-up point: back out the row's own indent to reach the top level.
        let point = screenPoint(NSPoint(x: carried.midX - carried.minX, y: last.maxY + 4), in: window)
        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(list.debugBeginDrag("tab:\(tab.displayTitle)"))
        finger.move(to: point)
        finger.release(at: point)
        list.layoutSubtreeIfNeeded()
    }

    /// T1 picked on its own, T2 unmarked: T1 moves alone and T2 stays, one level up under J.
    @MainActor
    @Test func aPickedChildWithUnmarkedGrandchildMovesAlone() throws {
        try withPickedSubsetWindow { controller, parent, child, grandchild, sibling, _, _ in
            let manager = controller.tabManager, list = controller.sidebar.list
            commandClick(child, in: list)
            commandClick(grandchild, in: list)
            #expect(list.marked == [.tab(child.id)], "only T1 is marked, actual \(list.marked)")
            try dragToEnd(child, in: controller)
            let order = manager.tabs(in: manager.currentSpaceID)
            #expect(order.map(\.id) == [parent.id, grandchild.id, sibling.id, child.id],
                    "actual \(order.map(\.displayTitle))")
            #expect(manager.tab(with: grandchild.id)?.parentID == parent.id, "T2 stays under J, one level up")
            #expect(manager.tab(with: parent.id)?.parentID == nil)
            #expect(manager.tab(with: child.id)?.parentID == nil)
        }
    }

    /// J picked through a command-click and folded: its hidden run goes with it, because it cannot be unmarked.
    @MainActor
    @Test func aFoldedPickedParentCarriesItsHiddenRun() throws {
        try withPickedSubsetWindow { controller, parent, child, grandchild, sibling, personal, other in
            let manager = controller.tabManager, list = controller.sidebar.list
            manager.setNestedTabsCollapsed(parent, true)
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            commandClick(parent, in: list)
            #expect(list.marked == [.tab(parent.id)], "the folded row is the only visible pick")
            let finger = try dropSubsetOnDot("J", to: other, switchSpace: false, in: controller)
            defer { finger.cancel() }
            #expect(manager.tabs(in: other).map(\.id) == [parent.id, child.id, grandchild.id],
                    "actual \(manager.tabs(in: other).map(\.displayTitle))")
            #expect(manager.tab(with: child.id)?.parentID == parent.id)
            #expect(manager.tab(with: grandchild.id)?.parentID == child.id)
            #expect(manager.tabs(in: personal).map(\.id) == [sibling.id])
        }
    }

    /// Drag J after unmarking T1 and T2: only J moves, and one undo puts the tree back.
    @MainActor
    @Test func undoAfterAPickedParentMovesAloneRestoresTheSourceTree() throws {
        try withPickedSubsetWindow { controller, parent, child, grandchild, sibling, personal, _ in
            let manager = controller.tabManager, list = controller.sidebar.list
            commandClick(parent, in: list)
            commandClick(child, in: list)
            commandClick(grandchild, in: list)
            #expect(list.marked == [.tab(parent.id)], "only J is marked, actual \(list.marked)")
            try dragToEnd(parent, in: controller)
            #expect(manager.tabs(in: personal).map(\.id) == [child.id, grandchild.id, sibling.id, parent.id],
                    "actual \(manager.tabs(in: personal).map(\.displayTitle))")
            #expect(manager.tab(with: child.id)?.parentID == nil, "T1 stays, one level up")
            #expect(manager.tab(with: grandchild.id)?.parentID == child.id, "T2 stays under T1")
            controller.sidebarUndo.undo()
            #expect(manager.tabs(in: personal).map(\.id) == [parent.id, child.id, grandchild.id, sibling.id],
                    "actual \(manager.tabs(in: personal).map(\.displayTitle))")
            #expect(parents(manager, in: personal) == [child.id: parent.id, grandchild.id: child.id])
        }
    }

    /// The picked parent by the dot: only J crosses, and T1 and T2 stay one level up.
    @MainActor
    @Test func aPickedParentMovesAloneByTheDot() throws {
        try withPickedSubsetWindow { controller, parent, child, grandchild, sibling, personal, other in
            let manager = controller.tabManager, list = controller.sidebar.list
            commandClick(parent, in: list)
            commandClick(child, in: list)
            commandClick(grandchild, in: list)
            #expect(list.marked == [.tab(parent.id)], "only J is marked, actual \(list.marked)")
            let finger = try dropSubsetOnDot("J", to: other, switchSpace: false, in: controller)
            defer { finger.cancel() }
            #expect(manager.tabs(in: other).map(\.id) == [parent.id],
                    "actual \(manager.tabs(in: other).map(\.displayTitle))")
            #expect(manager.tabs(in: personal).map(\.id) == [child.id, grandchild.id, sibling.id],
                    "actual \(manager.tabs(in: personal).map(\.displayTitle))")
            #expect(manager.tab(with: child.id)?.parentID == nil)
            #expect(manager.tab(with: grandchild.id)?.parentID == child.id)
        }
    }
}

/// The sidebar's rows for nested tabs (#526): the chevron, and the line a drag sets in.
@MainActor
struct NestedTabRowsTests {
    private func inWindow(_ count: Int, _ body: (BrowserWindowController, [Tab]) throws -> Void) throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let tabs = (0..<count).map { Tab(url: URL(string: "https://example.com/nest-row/\($0)"), title: "T\($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        defer { controller.window?.close() }
        // The drag hits the frontmost window at the pointer, even when another list started it.
        controller.window?.orderFront(nil)
        controller.window?.layoutIfNeeded()
        try body(controller, tabs)
    }

    private func shownRow(_ tab: Tab, in list: SidebarListView) throws -> TabRowView {
        list.reload(animated: false)
        list.layoutSubtreeIfNeeded()
        return try #require(list.row(for: tab) as? TabRowView)
    }

    private func click(_ button: IconButton) throws {
        button.onClick?(try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0,
                                                        windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)))
    }

    @Test func theChevronGoesWithTheLastTabUnderIt() throws {
        try inWindow(3) { controller, tabs in
            let manager = controller.tabManager, list = controller.sidebar.list
            manager.nest(tabs[1], deeper: true)
            manager.select(tabs[2])
            let row = try shownRow(tabs[0], in: list)
            // The chevron shows, takes the click, and folds the tab under it away.
            let chevron = try #require(row.debugNestedButton)
            #expect(row.hitTest(row.convert(NSPoint(x: chevron.frame.midX, y: chevron.frame.midY), to: row.superview)) === chevron)
            try click(chevron)
            #expect(tabs[0].isCollapsed)
            #expect(!list.debugItems.contains(.tab(tabs[1].id)))
            // Folded or not, once the last tab under it goes a level out, the chevron goes too.
            manager.select(tabs[1])
            manager.nest(tabs[1], deeper: false)
            #expect(try shownRow(tabs[0], in: list).debugNestedButton == nil)
            // Under it again: back, and it folds.
            manager.nest(tabs[1], deeper: true)
            manager.select(tabs[2])
            let again = try #require(try shownRow(tabs[0], in: list).debugNestedButton)
            if tabs[0].isCollapsed { try click(again) }
            try click(again)
            #expect(tabs[0].isCollapsed)
            #expect(!list.debugItems.contains(.tab(tabs[1].id)))
        }
    }

    /// Carries `tab`'s row `dx` across by a finger and lets go: the line before the drop, and the row's frame.
    private func lineCarrying(_ tab: Tab, by dx: CGFloat, in controller: BrowserWindowController) throws -> (line: NSRect?, row: NSRect) {
        let list = controller.sidebar.list
        let row = try shownRow(tab, in: list)
        let window = try #require(controller.window)
        let start = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(row.onDragStart?(down) == true)
        finger.move(to: NSPoint(x: start.x + dx / 2, y: start.y))
        finger.move(to: NSPoint(x: start.x + dx, y: start.y))
        let line = list.debugInsertionLine
        finger.release(at: NSPoint(x: start.x + dx, y: start.y))
        return (line, row.frame)
    }

    /// Carries `tab`'s row by a finger through `points`, each given from the row's middle, and lets go at the last:
    /// the line just before the drop.
    private func carry(_ tab: Tab, through points: [(NSPoint) -> NSPoint], in controller: BrowserWindowController) throws -> NSRect? {
        let row = try shownRow(tab, in: controller.sidebar.list)
        let window = try #require(controller.window)
        let start = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(row.onDragStart?(down) == true)
        let path = points.map { $0(start) }
        for point in path { finger.move(to: point) }
        let line = controller.sidebar.list.debugInsertionLine
        finger.release(at: path.last ?? start)
        return line
    }

    /// The window point at the gap between two rows, at the carried row's x moved by `dx`.
    private func gap(below upper: Tab, in controller: BrowserWindowController, dx: CGFloat) throws -> (NSPoint) -> NSPoint {
        let list = controller.sidebar.list
        let top = try shownRow(upper, in: list)
        let edge = top.convert(NSPoint(x: 0, y: top.isFlipped ? top.bounds.maxY : top.bounds.minY), to: nil).y
        return { NSPoint(x: $0.x + dx, y: edge - 1) }
    }

    @Test func outOfTheSidebarAndBackADriftDoesNotNest() throws {
        try inWindow(4) { controller, tabs in
            let manager = controller.tabManager, step = SidebarListView.folderIndent
            let order = manager.tabs(in: tabs[0].spaceID).map(\.id)
            let window = try #require(controller.window)
            let top = window.contentLayoutRect.maxY - 4
            // Up past the top of the window over the page, then back to its own place, a little to the right.
            let outAndUp: (NSPoint) -> NSPoint = { _ in NSPoint(x: 600, y: top) }
            for drift in [step * 0.75, step * 1.5] {
                let line = try carry(tabs[2], through: [{ NSPoint(x: $0.x, y: $0.y + 30) }, outAndUp, { NSPoint(x: $0.x + drift, y: $0.y) }], in: controller)
                #expect(line == nil)
                #expect(tabs[2].parentID == nil)
                #expect(manager.tabs(in: tabs[0].spaceID).map(\.id) == order)
            }
            // A slip short of a step in the list itself doesn't nest either.
            #expect(try carry(tabs[2], through: [{ NSPoint(x: $0.x + step * 0.75, y: $0.y) }], in: controller) == nil)
            #expect(tabs[2].parentID == nil)
            // Back to another place: it moves there at the top level, and nothing else moves.
            let between = try gap(below: tabs[0], in: controller, dx: step * 1.5)
            let line = try #require(try carry(tabs[2], through: [outAndUp, between], in: controller))
            #expect(line.minX == 0)
            #expect(tabs[2].parentID == nil)
            #expect(manager.tabs(in: tabs[0].spaceID).map(\.id) == [tabs[0].id, tabs[2].id, tabs[1].id, tabs[3].id])
            #expect(manager.tabs(in: tabs[0].spaceID).allSatisfy { $0.parentID == nil })
        }
    }

    @Test func draggedRightTheLineSetsInRightUnderTheRowAbove() throws {
        try inWindow(4) { controller, tabs in
            let list = controller.sidebar.list
            let step = SidebarListView.folderIndent
            // Dragged right in its own place: the line sets in right under the tab above, not under the carried row.
            let above = try shownRow(tabs[1], in: list).frame
            let first = try lineCarrying(tabs[2], by: step, in: controller)
            let line = try #require(first.line)
            #expect(line.minX == SidebarListView.indent(depth: 1))
            #expect(line.midY > above.maxY && line.midY <= first.row.minY)
            #expect(tabs[2].parentID == tabs[1].id)
            // The tab below it, under the same tab, dragged right: under the tab just above, two levels in.
            controller.tabManager.nest(tabs[3], deeper: true)
            #expect(tabs[3].parentID == tabs[1].id)
            let nested = try shownRow(tabs[2], in: list).frame
            let second = try lineCarrying(tabs[3], by: step, in: controller)
            let deeper = try #require(second.line)
            #expect(deeper.minX == SidebarListView.indent(depth: 2))
            #expect(deeper.midY > nested.maxY && deeper.midY <= second.row.minY)
            #expect(tabs[3].parentID == tabs[2].id)
        }
    }
}

/// Picking nested tabs: a ⌘-click on a parent takes every tab under it that shows, and a ⌘-click on a child takes
/// only that child away again. A ⇧-click still selects the range it always did.
@MainActor
struct NestedPickingTests {
    let parent = UUID(), child = UUID(), grandchild = UUID(), sibling = UUID()

    private var all: [SidebarItem] { [.tab(parent), .tab(child), .tab(grandchild), .tab(sibling)] }
    private var nested: [UUID: Set<UUID>] {
        [parent: [child, grandchild], child: [grandchild]]
    }

    @Test func commandClickingANestedParentPicksItsVisibleChildren() {
        let picked = SidebarListView.markedRows([], clicking: .tab(parent), anchor: nil, extending: false,
                                                all: all, folders: [], nested: nested)
        #expect(picked == [.tab(parent), .tab(child), .tab(grandchild)])
    }

    @Test func commandClickingAChildAgainRemovesOnlyThatChild() {
        let picked = SidebarListView.markedRows([.tab(parent), .tab(child), .tab(grandchild)],
                                                clicking: .tab(grandchild), anchor: .tab(parent),
                                                extending: false, all: all, folders: [], nested: nested)
        #expect(picked == [.tab(parent), .tab(child)])
    }

    @Test func commandClickingAMarkedParentAgainRemovesOnlyTheParent() {
        let picked = SidebarListView.markedRows([.tab(parent), .tab(child), .tab(grandchild)],
                                                clicking: .tab(parent), anchor: .tab(parent),
                                                extending: false, all: all, folders: [], nested: nested)
        #expect(picked == [.tab(child), .tab(grandchild)])
    }

    @Test func shiftClickingARangeDoesNotExpandNestedChildren() {
        // From the parent to its child: the range is those two rows, not the grandchild under them too.
        let picked = SidebarListView.markedRows([], clicking: .tab(child), anchor: .tab(parent),
                                                extending: true, all: all, folders: [], nested: nested)
        #expect(picked == [.tab(parent), .tab(child)])
    }

    private func inWindow(_ count: Int, _ body: (BrowserWindowController, [Tab]) throws -> Void) throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let tabs = (0..<count).map { Tab(url: URL(string: "https://example.com/nested-pick/\($0)"), title: "T\($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.layoutSubtreeIfNeeded()
        try body(controller, tabs)
    }

    private func marked(_ tab: Tab, in list: SidebarListView) throws -> TabRowView {
        try #require(list.tabRow(tab.id) as? TabRowView)
    }

    @Test func commandClickingANestedParentDrawsAMarkOnEveryChild() throws {
        try inWindow(4) { controller, tabs in
            let manager = controller.tabManager, list = controller.sidebar.list
            tabs[1].parentID = tabs[0].id
            tabs[2].parentID = tabs[1].id
            manager.structureChanged()
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            list.debugMark(0, shift: false)
            let parentRow = try marked(tabs[0], in: list)
            let childRow = try marked(tabs[1], in: list)
            let grandchildRow = try marked(tabs[2], in: list)
            let siblingRow = try marked(tabs[3], in: list)
            #expect(parentRow.isMarked)
            #expect(childRow.isMarked, "the child draws the mark too")
            #expect(grandchildRow.isMarked, "and the grandchild")
            #expect(!siblingRow.isMarked, "the tab beside them stays unmarked")
        }
    }

    @Test func commandClickingAChildAgainClearsOnlyItsMark() throws {
        try inWindow(4) { controller, tabs in
            let manager = controller.tabManager, list = controller.sidebar.list
            tabs[1].parentID = tabs[0].id
            tabs[2].parentID = tabs[1].id
            manager.structureChanged()
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            list.debugMark(0, shift: false)
            list.debugMark(2, shift: false)
            let parentRow = try marked(tabs[0], in: list)
            let childRow = try marked(tabs[1], in: list)
            let grandchildRow = try marked(tabs[2], in: list)
            #expect(parentRow.isMarked)
            #expect(childRow.isMarked)
            #expect(!grandchildRow.isMarked, "only the child clicked loses its mark")
        }
    }
}
