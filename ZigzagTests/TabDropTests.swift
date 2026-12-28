import AppKit
import Testing
@testable import Zigzag

/// The tab tree the tab drop resolver is tested against. It has nested tabs two levels deep, a tab group with two tabs,
/// and top-level tabs either side. The rows are laid out the way the list lays them out, so a test can place a pointer
/// by row and band. The resolver takes a small tree, with no window and no `TabManager`.
@MainActor
struct TabDropFixture {
    struct Tab {
        let id: UUID
        let title: String
        var parent: UUID?
        var group: UUID?
    }

    private(set) var tabs: [Tab] = []
    private(set) var groups: [TabGroup] = []
    private let width: CGFloat = 240

    // MARK: Building

    @discardableResult
    mutating func tab(_ title: String, under parent: UUID? = nil, group: UUID? = nil) -> UUID {
        let id = UUID()
        tabs.append(Tab(id: id, title: title, parent: parent, group: group))
        return id
    }

    @discardableResult
    mutating func group(_ name: String, open: Bool = true) -> UUID {
        let group = TabGroup(name: name, isOpen: open)
        groups.append(group)
        return group.id
    }

    /// A, with A1 under it and A1a under that. B sits next. Team's tabs T1 and T2 follow. Then C.
    static func standard() -> TabDropFixture {
        var tree = TabDropFixture()
        let a = tree.tab("A")
        let a1 = tree.tab("A1", under: a)
        tree.tab("A1a", under: a1)
        tree.tab("B")
        let team = tree.group("Team")
        tree.tab("T1", group: team)
        tree.tab("T2", group: team)
        tree.tab("C")
        return tree
    }

    // MARK: Lookups

    func tabID(_ title: String) throws -> UUID { try #require(tabs.first { $0.title == title }?.id) }

    func groupID(_ name: String) throws -> UUID { try #require(groups.first { $0.name == name }?.id) }

    func row(_ item: SidebarItem) throws -> DropRow { try #require(shown.rows.first { $0.item == item }) }

    // MARK: What the list shows

    var nodes: [TabTree.Node] { tabs.map { TabTree.Node(id: $0.id, parent: $0.parent) } }

    var groupOf: [UUID: UUID] {
        Dictionary(tabs.compactMap { tab in tab.group.map { (tab.id, $0) } }, uniquingKeysWith: { first, _ in first })
    }

    var openGroups: [UUID: Bool] {
        Dictionary(groups.map { ($0.id, $0.isOpen) }, uniquingKeysWith: { first, _ in first })
    }

    /// The visible rows, top to bottom. A group row sits at its first tab. Then its tabs and the nested tabs follow,
    /// set in one step per level. `rowTabs` is the tabs each row shows, as a split's row shows both halves.
    var shown: (rows: [DropRow], rowTabs: [[UUID]]) {
        let levels = TabTree.levels(nodes)
        var y: CGFloat = 0
        var rows: [DropRow] = [], rowTabs: [[UUID]] = []
        var shownGroup: UUID?
        for tab in tabs {
            if let group = tab.group, group != shownGroup {
                let item = SidebarItem.tabGroup(group)
                rows.append(DropRow(item: item, frame: NSRect(x: 0, y: y, width: width, height: item.height), depth: 0))
                rowTabs.append(tabs.filter { $0.group == group }.map(\.id))
                y += item.height + Tokens.Sidebar.rowGap
            }
            shownGroup = tab.group
            let depth = (tab.group == nil ? 0 : 1) + TabTree.shownLevel(levels[tab.id] ?? 0)
            let item = SidebarItem.tab(tab.id)
            let inset = SidebarListView.indent(depth: depth)
            rows.append(DropRow(item: item, frame: NSRect(x: inset, y: y, width: width - inset, height: item.height),
                                depth: depth))
            rowTabs.append([tab.id])
            y += item.height + Tokens.Sidebar.rowGap
        }
        return (rows, rowTabs)
    }

    /// A point in one of a row's bands. `above` is its top quarter. `onto` is its middle half. `below` is its bottom
    /// quarter. `x` defaults to the row's own text.
    func point(in item: SidebarItem, _ band: RowBand, x: CGFloat? = nil) throws -> NSPoint {
        let row = try row(item)
        let y: CGFloat = switch band {
        case .above: row.frame.minY + row.frame.height * 0.1
        case .onto: row.frame.midY
        case .below: row.frame.maxY - row.frame.height * 0.1
        }
        return NSPoint(x: x ?? row.frame.minX + SidebarListView.folderIndent, y: y)
    }

    // MARK: What goes with a picked-up row

    /// The rows that leave the list with `item`: a tab takes the tabs under it, a group its tabs.
    func carried(_ item: SidebarItem) -> Set<SidebarItem> {
        var set: Set<SidebarItem> = [item]
        switch item {
        case .tab(let id):
            set.formUnion(TabTree.descendants(of: id, in: nodes).map { .tab($0) })
        case .tabGroup(let id):
            set.formUnion(tabs.filter { $0.group == id }.map { .tab($0.id) })
        default:
            break
        }
        return set
    }

    /// The tabs taken out of the space's list before the drop goes in.
    func moving(_ item: SidebarItem) -> Set<UUID> {
        switch item {
        case .tab(let id): [id]
        case .tabGroup(let id): Set(tabs.filter { $0.group == id }.map(\.id))
        default: []
        }
    }

    /// The snapshot a drag of `item` resolves against. It holds the rows on show, the tabs each shows, the list
    /// without the moving ones, and the tree without the carried ones. The line reads it too, so the test compares both
    /// answers from the same value. `folded`: in the folded column. `alone`: no other picked rows go with it.
    func snapshot(carrying item: SidebarItem, kind: DragKind? = nil, folded: Bool = false, alone: Bool = true) -> TabDropSnapshot {
        let leaving = carried(item)
        var kept = nodes
        for case .tab(let id) in leaving { kept = TabTree.removing(id, from: kept) }
        let rows = shown
        let resolved: DragKind
        if let kind {
            resolved = kind
        } else {
            resolved = switch item {
            case .folder: .folder
            case .tabGroup: .group
            default: .page
            }
        }
        return TabDropSnapshot(rows: rows.rows, rowTabs: rows.rowTabs,
                               list: tabs.map(\.id).filter { !moving(item).contains($0) },
                               nodes: kept, groups: groupOf, openGroups: openGroups,
                               carried: leaving, kind: resolved, moving: moving(item),
                               takesGroup: { if case .tab = item { true } else { false } }(), splits: alone, isFlat: folded,
                               home: tabs.first { .tab($0.id) == item }?.parent)
    }

    /// The resolver's answer for `item` picked up and the pointer at `point`. `grabbedAt` is the x it was picked up
    /// at, for the move across; nil is a row from another window, which steps nowhere.
    func drop(_ point: NSPoint, carrying item: SidebarItem, kind: DragKind? = nil,
              grabbedAt: CGFloat? = nil, grabDepth: Int = 0) -> SidebarDrop? {
        snapshot(carrying: item, kind: kind).drop(at: point, grabbedAt: grabbedAt, grabDepth: grabDepth)
    }
}

/// Phase 3: the tab rows resolve with the same rules as the pinned rows. A row's middle is its own offer. Its top and
/// bottom bands are gaps. The line reads the same `SidebarDrop` the drop does.
@MainActor
struct TabDropTests {
    let tree = TabDropFixture.standard()

    /// Picked up C (the last tab) and held over B's top and bottom bands. The gaps are above and below B, at the top
    /// level. Each index is B's or T1's place in the tab list.
    @Test func aTabAboveAndBelowAnotherTab() throws {
        let c = SidebarItem.tab(try tree.tabID("C"))
        let b = SidebarItem.tab(try tree.tabID("B"))
        let team = SidebarItem.tabGroup(try tree.groupID("Team"))
        let a1a = try tree.tabID("A1a")
        let bID = try tree.tabID("B"), t1 = try tree.tabID("T1")
        let above = try #require(tree.drop(try tree.point(in: b, .above, x: 0), carrying: c))
        #expect(above.index == 3)
        #expect(above.place == .gap(above: .tab(a1a), below: b, depth: 0))
        let below = try #require(tree.drop(try tree.point(in: b, .below, x: 0), carrying: c))
        #expect(below.index == 4)
        #expect(below.place == .gap(above: b, below: team, depth: 0))
        // The list positions are B's and T1's, which are the rows either side of the gap.
        #expect(tree.tabs.firstIndex { $0.id == bID } == 3)
        #expect(tree.tabs.firstIndex { $0.id == t1 } == 4)
    }

    /// A tab held between two of a group's tabs joins the group. The gap is at the group's step, in its list place.
    @Test func aTabBetweenAGroupsTabsJoinsTheGroup() throws {
        let c = SidebarItem.tab(try tree.tabID("C"))
        let t1 = SidebarItem.tab(try tree.tabID("T1"))
        let t2 = SidebarItem.tab(try tree.tabID("T2"))
        let t2ID = try tree.tabID("T2"), t1ID = try tree.tabID("T1")
        let drop = try #require(tree.drop(try tree.point(in: t2, .above, x: 0), carrying: c))
        #expect(drop.index == 5)
        #expect(drop.place == .gap(above: t1, below: t2, depth: 1))
        #expect(tree.tabs.firstIndex { $0.id == t1ID } == 4)
        #expect(tree.tabs.firstIndex { $0.id == t2ID } == 5)
    }

    /// Above a group row the gap is at the top level, outside the group. Below it the gap is the group's first slot,
    /// set in at its step. The row's middle takes the tab into the group whole.
    @Test func aTabAboveAndBelowAGroupRow() throws {
        let c = SidebarItem.tab(try tree.tabID("C"))
        let b = SidebarItem.tab(try tree.tabID("B"))
        let team = SidebarItem.tabGroup(try tree.groupID("Team"))
        let t1 = SidebarItem.tab(try tree.tabID("T1"))
        let above = try #require(tree.drop(try tree.point(in: team, .above, x: 0), carrying: c))
        #expect(above.index == 4)
        #expect(above.place == .gap(above: b, below: team, depth: 0))
        let below = try #require(tree.drop(try tree.point(in: team, .below, x: 0), carrying: c))
        #expect(below.index == 4)
        #expect(below.place == .gap(above: team, below: t1, depth: 1))
        let onto = try #require(tree.drop(try tree.point(in: team, .onto), carrying: c))
        #expect(onto.place == .onto(team))
    }

    /// A gap inside a group at its first tab draws under the group's row, above that tab. The group row and its first
    /// tab share one place in the list. Only a gap at the group's own level belongs above the row.
    @Test func aGapInsideAGroupAtItsFirstTabDrawsUnderTheGroupRow() throws {
        let c = SidebarItem.tab(try tree.tabID("C"))
        let team = SidebarItem.tabGroup(try tree.groupID("Team"))
        let t1 = SidebarItem.tab(try tree.tabID("T1"))
        let shown = tree.snapshot(carrying: c)
        let drop = try #require(shown.drop(at: try tree.point(in: t1, .above, x: 0)))
        #expect(drop.place == .gap(above: team, below: t1, depth: 1))
        let line = try #require(shown.line(for: drop, rowGap: Tokens.Sidebar.rowGap))
        let t1Frame = try tree.row(t1).frame, teamFrame = try tree.row(team).frame
        #expect(line.y == t1Frame.minY - Tokens.Sidebar.rowGap / 2)
        #expect(line.y > teamFrame.maxY)
    }

    /// Inside nested tabs the gap goes under the tab above it, one step deeper. Above A1a is under A1, at the second
    /// step. Under A1a at the left edge it leaves the run. Indented, it stays under A1.
    @Test func aNestedTabGap() throws {
        let c = SidebarItem.tab(try tree.tabID("C"))
        let a1 = SidebarItem.tab(try tree.tabID("A1"))
        let a1a = SidebarItem.tab(try tree.tabID("A1a"))
        let a1ID = try tree.tabID("A1")
        let b = SidebarItem.tab(try tree.tabID("B"))
        let nested = try #require(tree.drop(try tree.point(in: a1a, .above, x: 0), carrying: c))
        #expect(nested.index == 2)
        #expect(nested.place == .gap(above: a1, below: a1a, depth: 2))
        let out = try #require(tree.drop(try tree.point(in: a1a, .below, x: 0), carrying: c, grabbedAt: 0))
        #expect(out.place == .gap(above: a1a, below: b, depth: 0))
        // A full step in, the tab stays inside A1, as its last child.
        let setIn = try #require(tree.drop(try tree.point(in: a1a, .below,
                                                          x: SidebarListView.indent(depth: 2) + 1),
                                           carrying: c, grabbedAt: 0))
        #expect(setIn.place == .gap(above: a1a, below: b, depth: 2))
        #expect(setIn.folder == a1ID)
        // A step in, the level between the two: under A, the ancestor the carried row is set in under.
        let kept = try #require(tree.drop(try tree.point(in: a1a, .below,
                                                        x: SidebarListView.indent(depth: 1) + 1),
                                          carrying: c, grabbedAt: 0))
        #expect(kept.place == .gap(above: a1a, below: b, depth: 1))
        #expect(kept.folder == (try tree.tabID("A")))
    }

    /// A tab held over another tab's middle is the split offer, not a gap. Its index is still the gap the tab would
    /// fall back to. The line shows there when no split is offered.
    @Test func aTabOverAnotherTabsMiddleOffersASplit() throws {
        let c = SidebarItem.tab(try tree.tabID("C"))
        let b = SidebarItem.tab(try tree.tabID("B"))
        let shown = tree.snapshot(carrying: c)
        let drop = try #require(shown.drop(at: try tree.point(in: b, .onto)))
        #expect(drop.place == .onto(b))
        #expect(drop.index == 3)
        let line = try #require(shown.line(for: drop, rowGap: Tokens.Sidebar.rowGap))
        let frame = try tree.row(b).frame
        #expect(line.y == frame.minY - Tokens.Sidebar.rowGap / 2)
        #expect(line.depth == 0)
    }

    /// A folder never resolves among the tabs. The tab resolver leaves it to the pinned rows, so a folder held over a
    /// tab row lands nowhere there.
    @Test func aFolderDragOverTheTabsDoesNotLandThere() throws {
        let folder = SidebarItem.folder(UUID())
        let b = SidebarItem.tab(try tree.tabID("B"))
        #expect(tree.drop(try tree.point(in: b, .onto), carrying: folder, kind: .folder) == nil)
        #expect(tree.drop(try tree.point(in: b, .above, x: 0), carrying: folder, kind: .folder) == nil)
        // A tab or a pinned page does land there, so the guard is the folder and not the rows.
        let c = SidebarItem.tab(try tree.tabID("C"))
        #expect(tree.drop(try tree.point(in: b, .above, x: 0), carrying: c) != nil)
    }

    /// A whole group goes between groups, never inside one. Over another group's row its middle is a gap, not a place
    /// that takes it. The gap sits after the group it is over.
    @Test func aGroupOverAGroupRowLandsBetweenGroups() throws {
        let team = SidebarItem.tabGroup(try tree.groupID("Team"))
        let b = SidebarItem.tab(try tree.tabID("B"))
        let c = SidebarItem.tab(try tree.tabID("C"))
        let shown = tree.snapshot(carrying: team)
        let drop = try #require(shown.drop(at: try tree.point(in: team, .onto)))
        #expect(drop.place == .gap(above: b, below: c, depth: 0))
        #expect(drop.index == 4)
    }

    /// At every gap the fixture shows, the tab line and the drop are one answer. The line sits where the drop's index
    /// falls, at the drop's level. Every tab above it sorts before the index. Every tab below it sorts at or after.
    @Test func theTabLineAndTheDropAgreeAtEveryGap() throws {
        let c = SidebarItem.tab(try tree.tabID("C"))
        let page = SidebarItem.bookmark(UUID())
        for carried in [c, page] {
            let shown = tree.snapshot(carrying: carried)
            let gap = Tokens.Sidebar.rowGap
            for row in shown.rows where !shown.carried.contains(row.item) {
                for band in [RowBand.above, .below] {
                    let point = NSPoint(x: 0, y: band == .above ? row.frame.minY + row.frame.height * 0.1
                                                              : row.frame.maxY - row.frame.height * 0.1)
                    let drop = try #require(shown.drop(at: point), "\(row.item) \(band): no drop")
                    guard case .gap(_, _, let depth) = drop.place else {
                        Issue.record("\(row.item) \(band): a row's edge is a gap, not \(drop.place)")
                        continue
                    }
                    let line = try #require(shown.line(for: drop, rowGap: gap), "\(row.item) \(band): no line")
                    #expect(line.depth == depth)
                    for other in shown.rows where !shown.carried.contains(other.item) {
                        // A group row stands for its tabs, which run on below it. The tabs themselves are the rows
                        // either side of a gap.
                        guard case .tab = other.item else { continue }
                        let at = shown.rowTabs[try #require(shown.rows.firstIndex(of: other))].compactMap { id in
                            tree.tabs.firstIndex { $0.id == id }
                        }
                        guard let first = at.min(), let last = at.max() else { continue }
                        if other.frame.maxY < line.y {
                            #expect(last < drop.index, "\(row.item) \(band): \(other.item) above the line sorts after \(drop.index)")
                        } else if other.frame.minY > line.y {
                            #expect(first >= drop.index, "\(row.item) \(band): \(other.item) below the line sorts before \(drop.index)")
                        }
                    }
                }
            }
        }
    }

    /// Where the rows decide, the pointer's x changes nothing: at the top, inside a tab whose tabs show, and in a
    /// group's first slot. Elsewhere a step right from where it was picked up goes under the row above, as main's
    /// nesting has it (#523): above a group's row, under the tab before it.
    @Test func theRowsDecideOnlyWhereTheyLeaveNoChoice() throws {
        let c = SidebarItem.tab(try tree.tabID("C"))
        let a = SidebarItem.tab(try tree.tabID("A"))
        let a1a = SidebarItem.tab(try tree.tabID("A1a"))
        let t1 = SidebarItem.tab(try tree.tabID("T1"))
        for gap in [a, a1a, t1] {
            let left = try #require(tree.drop(try tree.point(in: gap, .above, x: 0), carrying: c, grabbedAt: 0))
            let right = try #require(tree.drop(try tree.point(in: gap, .above, x: 200), carrying: c, grabbedAt: 0))
            #expect(left.place == right.place, "\(gap) above: the pointer's x changed the level")
            #expect(left.folder == right.folder, "\(gap) above: the pointer's x changed the parent")
        }
        let team = SidebarItem.tabGroup(try tree.groupID("Team"))
        let b = try tree.tabID("B")
        let beside = try #require(tree.drop(try tree.point(in: team, .above, x: 0), carrying: c, grabbedAt: 0))
        #expect(beside.folder == nil)
        let under = try #require(tree.drop(try tree.point(in: team, .above, x: SidebarListView.folderIndent),
                                           carrying: c, grabbedAt: 0))
        #expect(under.folder == b)
        #expect(under.place == .gap(above: .tab(b), below: team, depth: 1))
    }

    /// The last tab of a group, picked up and let go where it was, stays in the group; a step left takes it out.
    @Test func theLastTabOfAGroupStaysInItWhereItWas() throws {
        let t1 = SidebarItem.tab(try tree.tabID("T1"))
        let t2 = SidebarItem.tab(try tree.tabID("T2"))
        let team = try tree.groupID("Team")
        let grab = try tree.row(t2).frame.minX + SidebarListView.folderIndent
        let shown = tree.snapshot(carrying: t2)
        let home = try #require(shown.drop(at: try tree.point(in: t2, .above, x: grab), grabbedAt: grab, grabDepth: 1))
        guard case .gap(let above, let below, let depth) = home.place else { Issue.record("not a gap"); return }
        #expect(above == t1)
        #expect(depth == 1)
        let x = SidebarListView.nestX(pointer: grab, grabbedAt: grab, depth: 1)
        #expect(shown.tabGapGroup(above: above, below: below, parent: home.folder, nestX: x) == team)
        let out = try #require(shown.drop(at: try tree.point(in: t2, .above, x: grab - SidebarListView.folderIndent),
                                          grabbedAt: grab, grabDepth: 1))
        #expect(out.place == .gap(above: t1, below: below, depth: 0))
        let left = SidebarListView.nestX(pointer: grab - SidebarListView.folderIndent, grabbedAt: grab, depth: 1)
        #expect(shown.tabGapGroup(above: above, below: below, parent: out.folder, nestX: left) == nil)
    }

    /// Below the last row inside an open tab: short of a step the tab lands after that tab, one step in it
    /// goes under the ancestor it is set in under, and two steps in it becomes A1's last child. The line and the drop
    /// read the same answer.
    @Test func theLastChildOfAnOpenFolderPicksInsideOrAfterIt() throws {
        let c = SidebarItem.tab(try tree.tabID("C"))
        let b = SidebarItem.tab(try tree.tabID("B"))
        let a1ID = try tree.tabID("A1")
        let a1a = SidebarItem.tab(try tree.tabID("A1a"))
        let after = try #require(tree.drop(try tree.point(in: a1a, .below, x: SidebarListView.indent(depth: 1) - 1),
                                           carrying: c, grabbedAt: 0))
        #expect(after.place == .gap(above: a1a, below: b, depth: 0))
        #expect(after.folder == nil)
        let inside = try #require(tree.drop(try tree.point(in: a1a, .below, x: SidebarListView.indent(depth: 2) + 1),
                                           carrying: c, grabbedAt: 0))
        #expect(inside.place == .gap(above: a1a, below: b, depth: 2))
        #expect(inside.folder == a1ID)
        let shown = tree.snapshot(carrying: c)
        let line = try #require(shown.line(for: inside, rowGap: Tokens.Sidebar.rowGap))
        #expect(line.depth == 2)
    }

    /// A picked set over a tab's middle takes the gap on that side of it, at the level its line shows. A group's row
    /// still takes the whole set.
    @Test func aPickedSetOnATabsMiddleTakesTheGap() throws {
        let b = SidebarItem.tab(try tree.tabID("B")), c = SidebarItem.tab(try tree.tabID("C"))
        let a1a = SidebarItem.tab(try tree.tabID("A1a"))
        let team = SidebarItem.tabGroup(try tree.groupID("Team"))
        let picked = tree.snapshot(carrying: c, alone: false)
        let row = try tree.row(b).frame
        let above = try #require(picked.drop(at: NSPoint(x: row.minX, y: row.midY - 2)))
        #expect(above.place == .gap(above: a1a, below: b, depth: 0) && above.index == 3)
        let below = try #require(picked.drop(at: NSPoint(x: row.minX, y: row.midY + 2)))
        #expect(below.place == .gap(above: b, below: team, depth: 0) && below.index == 4)
        let onGroup = try tree.point(in: team, .onto)
        #expect(picked.drop(at: onGroup)?.place == .onto(team))
    }

    /// The folded column sets no row in, so a step right nests nothing there: a tab goes where the rows either side put
    /// it. One that was under a tab or in a group stays so at the end of that run until a step left takes it out, and
    /// never goes under or into another.
    @Test func inTheFoldedColumnMovingAcrossNestsNothing() throws {
        let c = SidebarItem.tab(try tree.tabID("C"))
        let a = try tree.tabID("A"), a1 = try tree.tabID("A1"), a1a = try tree.tabID("A1a")
        let b = SidebarItem.tab(try tree.tabID("B")), t2 = SidebarItem.tab(try tree.tabID("T2"))
        let team = try tree.groupID("Team")
        let step = SidebarListView.folderIndent
        func drop(_ carried: SidebarItem, at gap: SidebarItem, _ band: RowBand, depth: Int = 0, x: CGFloat = 200) throws -> SidebarDrop {
            try #require(tree.snapshot(carrying: carried, folded: true)
                .drop(at: try tree.point(in: gap, band, x: x), grabbedAt: 100, grabDepth: depth))
        }
        func parent(of carried: SidebarItem, at gap: SidebarItem, _ band: RowBand, depth: Int = 0, x: CGFloat = 200) throws -> UUID? {
            try drop(carried, at: gap, band, depth: depth, x: x).folder
        }
        // Set in as far as the pointer goes, C isn't under B, nor under A1 past the end of A's run.
        #expect(try parent(of: c, at: b, .below) == nil)
        #expect(try parent(of: c, at: .tab(a1a), .below) == nil)
        // Between A1 and the tab under it there's one place: under A1.
        #expect(try parent(of: c, at: .tab(a1a), .above) == a1)
        // A nested tab let go where it was keeps its tab; elsewhere it's under none.
        #expect(try parent(of: .tab(a1a), at: .tab(a1a), .above, depth: 2) == a1)
        #expect(try parent(of: .tab(a1), at: .tab(a1), .above, depth: 1) == a)
        #expect(try parent(of: .tab(a1), at: b, .below, depth: 1) == nil)
        // A step left takes it out a level, as in the open sidebar.
        #expect(try parent(of: .tab(a1a), at: .tab(a1a), .above, depth: 2, x: 100 - step) == a)
        #expect(try parent(of: .tab(a1a), at: .tab(a1a), .above, depth: 2, x: 100 - step * 2) == nil)
        // After a group's last tab: in the group for its own tab until a step left, past it for any other.
        let t1 = SidebarItem.tab(try tree.tabID("T1"))
        #expect(try drop(t2, at: t2, .above, depth: 1).place == .gap(above: t1, below: c, depth: 1))
        #expect(try drop(t2, at: t2, .above, depth: 1, x: 100 - step).place == .gap(above: t1, below: c, depth: 0))
        #expect(try drop(.tab(a1), at: t2, .below, depth: 1).place == .gap(above: t2, below: c, depth: 0))
        let set = SidebarListView.indent(depth: 1)
        #expect(tree.snapshot(carrying: t2, folded: true).tabGapGroup(above: t1, below: c, parent: nil, nestX: set) == team)
        #expect(tree.snapshot(carrying: .tab(a1), folded: true).tabGapGroup(above: t2, below: c, parent: nil, nestX: set) == nil)
    }

    /// Below a row with no tabs under it: short of a step the tab lands after it, a step in the tab
    /// becomes its first child.
    @Test func aRowWithNoChildrenPicksAFirstChildOrSibling() throws {
        var tree = TabDropFixture()
        tree.tab("A")
        let b = tree.tab("B")
        let c = tree.tab("C")
        let d = tree.tab("D")
        let carried = SidebarItem.tab(d)
        let after = try #require(tree.drop(try tree.point(in: .tab(b), .below, x: SidebarListView.indent(depth: 1) - 1),
                                           carrying: carried, grabbedAt: 0))
        #expect(after.place == .gap(above: .tab(b), below: .tab(c), depth: 0))
        #expect(after.folder == nil)
        let inside = try #require(tree.drop(try tree.point(in: .tab(b), .below, x: SidebarListView.indent(depth: 1) + 1),
                                            carrying: carried, grabbedAt: 0))
        #expect(inside.place == .gap(above: .tab(b), below: .tab(c), depth: 1))
        #expect(inside.folder == b)
        // At the end of the list the same row still offers its first child.
        let end = try #require(tree.drop(try tree.point(in: .tab(c), .below, x: SidebarListView.indent(depth: 1) + 1),
                                         carrying: carried, grabbedAt: 0))
        #expect(end.place == .gap(above: .tab(c), below: nil, depth: 1))
        #expect(end.folder == c)
    }

}

/// Drops go to the first window under the pointer. Keep this one behind other apps and clear of
/// the other test windows, many of which share the same offscreen origin.
@MainActor
func positionTabDropWindow(_ window: NSWindow) {
    window.orderBack(nil)
    let left = NSScreen.screens.map(\.frame.minX).min() ?? 0
    let edge = NSApp.orderedWindows.filter { $0 !== window && $0.isInView }.reduce(left) { min($0, $1.frame.minX) }
    window.setFrameOrigin(NSPoint(x: edge - window.frame.width, y: window.frame.minY))
    window.layoutIfNeeded()
}

/// The carried card's lead (#569): its top at the pointer, its left edge a fixed step right, set once at pickup.
@MainActor @Suite(.serialized)
struct CarriedCardLeadTests {
    @Test func theCardHangsBelowAndRightOfThePointerForTheWholeDrag() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let manager = controller.tabManager, space = Library.shared.spaces[0].id
        let tabs = (0..<6).map { Tab(url: URL(string: "https://example.com/lead/\($0)"), title: "Tab \($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        _ = manager.nest(tabs[2], deeper: true)
        let window = try #require(controller.window)
        positionTabDropWindow(window)
        let list = controller.sidebar.list
        list.reload(animated: false)
        list.layoutSubtreeIfNeeded()
        let row = try #require(list.row(for: tabs[5]))
        let rowRect = row.convert(row.bounds, to: nil)
        let start = NSPoint(x: rowRect.minX + 90, y: rowRect.midY)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { TouchCarry.starting = nil; finger.cancel() }
        try #require((row as? InteractiveView)?.onDragStart?(down) == true)
        // Between tabs 3 and 4, on the gap and a little below it; then below the nested tab 2, a step right.
        let three = try #require(list.row(for: tabs[3])).convert(try #require(list.row(for: tabs[3])).bounds, to: nil)
        let two = try #require(list.row(for: tabs[2])).convert(try #require(list.row(for: tabs[2])).bounds, to: nil)
        let stops: [NSPoint] = [
            NSPoint(x: start.x, y: three.minY - 1),
            NSPoint(x: start.x, y: three.minY - 9),
            NSPoint(x: start.x + SidebarListView.folderIndent * 2 + 2, y: two.minY - 1),
        ]
        var leads: [CGFloat] = []
        for point in stops {
            let screen = window.convertPoint(toScreen: point)
            try #require(SidebarListView.list(at: screen)?.1 === list)
            finger.move(to: point)
            let card = try #require(list.debugCarriedCardFrame)
            leads.append(card.minX - (screen.x - (start.x - rowRect.minX)))
            #expect(abs(card.maxY - screen.y) < 0.5)
            let line = list.convert(try #require(list.debugInsertionLine), to: nil)
            #expect(line.minX + SidebarRowView.inset < window.convertFromScreen(card).minX)
        }
        #expect(leads.allSatisfy { abs($0 - CarriedCopy.rightLeadDistance) < 0.5 })
    }

    @Test func nearTheScreensRightEdgeTheCardLeadsOnlyAsFarAsThereIsRoom() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let manager = controller.tabManager, space = Library.shared.spaces[0].id
        let tabs = (0..<3).map { Tab(url: URL(string: "https://example.com/edge/\($0)"), title: "Tab \($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let window = try #require(controller.window)
        let screen = try #require(NSScreen.main)
        let list = controller.sidebar.list
        list.reload(animated: false)
        list.layoutSubtreeIfNeeded()
        let row = try #require(list.row(for: tabs[2]))
        // The row's right edge 20 points short of the screen's.
        let rowRect = row.convert(row.bounds, to: nil)
        window.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - rowRect.maxX - 20, y: screen.visibleFrame.minY + 100))
        window.orderBack(nil)
        window.layoutIfNeeded()
        let start = NSPoint(x: rowRect.minX + 90, y: rowRect.midY)
        let held = window.convertToScreen(rowRect)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { TouchCarry.starting = nil }
        #expect((row as? InteractiveView)?.onDragStart?(down) == true)
        let card = try #require(list.debugCarriedCardFrame)
        let room = max(0, screen.visibleFrame.maxX - held.maxX)
        #expect(abs(card.minX - held.minX - min(CarriedCopy.rightLeadDistance, room)) < 0.5)
        #expect(card.maxX <= screen.visibleFrame.maxX + 0.5)
        finger.cancel()
    }
}
