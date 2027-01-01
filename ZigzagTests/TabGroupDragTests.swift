import AppKit
import Testing
@testable import Zigzag

/// A tab carried from another window over a target group: below a folded group row or on the group row itself, with
/// one tab or a tab that brings its nested tabs, it lands as the group's last tab (or tabs), not above it.
@MainActor
struct CrossWindowGroupJoiningTests {
    /// A pinned page dragged from another window's space onto the group row joins it as its last tab.
    @Test func aPinnedPageFromAnotherWindowOnTheGroupRowJoinsIt() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let target = try makeTarget(open: false)
        defer { target.manager.invalidate(); target.window.window?.close() }
        let (sourceManager, sourceWindow, marks) = try makePinSource()
        defer { sourceManager.invalidate(); sourceWindow.window?.close() }
        let list = target.window.sidebar.list
        let frames = rows(list)
        let groupRow = try #require(frames["group:New Group"])
        let point = screenPoint(x: groupRow.midX, y: groupRow.midY, in: try #require(target.window.window))
        _ = drag(sourceWindow, title: "D", to: point, over: list)
        let tab = try #require(target.manager.tabs(in: target.space).first { $0.url == marks[0].url })
        #expect(tab.bookmarkID == nil, "the pin comes down as a tab")
        #expect(tab.groupID == target.group, "actual \(String(describing: tab.groupID))")
        #expect(target.manager.tabs(inGroup: target.group).map(\.id) == [target.member.id, tab.id])
        #expect(target.manager.tabs(in: target.space).map(\.id) == [target.before.id, target.member.id, tab.id, target.after.id])
        #expect(tab.customTitle == "D", "the pin's name comes with it")
    }

    /// Several picked pinned pages from another window land in the group too, in their order.
    @Test func aPickedSetOfPinnedPagesFromAnotherWindowJoinsTheGroup() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let target = try makeTarget(open: false)
        defer { target.manager.invalidate(); target.window.window?.close() }
        let (sourceManager, sourceWindow, marks) = try makePinSource(["One", "Two"])
        defer { sourceManager.invalidate(); sourceWindow.window?.close() }
        let drop = SidebarDrop(section: .tabs, index: 2, folder: nil,
                               place: .gap(above: .tab(target.member.id), below: .tab(target.after.id), depth: 1),
                               group: target.group)
        _ = target.window.listMovePickedToWindow(marks.map { .bookmark($0.id) }, around: .bookmark(marks[0].id),
                                                 to: drop, from: sourceWindow)
        let tabs = target.manager.tabs(in: target.space)
        #expect(target.manager.tabs(inGroup: target.group).map(\.displayTitle) == ["member", "One", "Two"],
                "actual \(target.manager.tabs(inGroup: target.group).map(\.displayTitle))")
        #expect(tabs.map(\.id) == [target.before.id, target.member.id,
                                    try #require(tabs.first { $0.customTitle == "One" }).id,
                                    try #require(tabs.first { $0.customTitle == "Two" }).id,
                                    target.after.id])
    }

    private struct Target {
        let space: UUID
        let manager: TabManager
        let window: BrowserWindowController
        let group: UUID
        let before: Tab
        let member: Tab
        let after: Tab
    }

    private func makeTarget(open: Bool) throws -> Target {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let before = Tab(url: URL(string: "https://example.com/join/before")!, title: "before", spaceID: space)
        let member = Tab(url: URL(string: "https://example.com/join/member")!, title: "member", spaceID: space)
        let after = Tab(url: URL(string: "https://example.com/join/after")!, title: "after", spaceID: space)
        manager.adopt([before, member, after], in: space)
        let group = try #require(manager.makeGroup(with: [member], name: "New Group"))
        manager.setGroupOpen(group, open)
        manager.select(before)
        let window = BrowserWindowController(tabManager: manager,
                                             frame: NSRect(x: 900, y: 0, width: 700, height: 700))
        positionTabDropWindow(try #require(window.window))
        window.sidebar.list.reload(animated: false)
        window.sidebar.layoutSubtreeIfNeeded()
        return Target(space: space, manager: manager, window: window, group: group,
                      before: before, member: member, after: after)
    }

    private func makeSource(in space: UUID, nested: Bool) throws -> (TabManager, BrowserWindowController, Tab, Tab?) {
        let manager = TabManager(spaceID: space)
        let k = Tab(url: URL(string: "https://example.com/join/k")!, title: "k", spaceID: space)
        manager.adopt([k], in: space)
        var child: Tab?
        if nested {
            let l = Tab(url: URL(string: "https://example.com/join/l")!, title: "l", spaceID: space)
            manager.adopt([l], in: space)
            manager.nest(l, deeper: true)
            child = l
        }
        let window = BrowserWindowController(tabManager: manager,
                                             frame: NSRect(x: 0, y: 0, width: 700, height: 700))
        window.window?.setFrame(NSRect(x: 0, y: 0, width: 700, height: 700), display: false)
        window.window?.orderFront(nil)
        window.sidebar.list.reload(animated: false)
        window.sidebar.layoutSubtreeIfNeeded()
        return (manager, window, k, child)
    }

    /// A window over its own space with pinned pages, for a drag from another space.
    private func makePinSource(_ titles: [String] = ["D"]) throws -> (TabManager, BrowserWindowController, [Bookmark]) {
        let space = Library.shared.addSpace(name: "Pin drag source").id
        let marks = try titles.map { title in
            try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/join/pin-\(UUID().uuidString)")!, title: title, to: space))
        }
        let manager = TabManager(spaceID: space)
        let window = BrowserWindowController(tabManager: manager,
                                             frame: NSRect(x: 0, y: 0, width: 700, height: 700))
        window.window?.setFrame(NSRect(x: 0, y: 0, width: 700, height: 700), display: false)
        window.window?.orderFront(nil)
        window.sidebar.list.reload(animated: false)
        window.sidebar.layoutSubtreeIfNeeded()
        return (manager, window, marks)
    }

    private func screenPoint(x: CGFloat, y: CGFloat, in window: NSWindow) -> NSPoint {
        window.convertPoint(toScreen: NSPoint(x: x, y: window.frame.height - y))
    }

    /// TouchCarry takes points in the source window, even over a different window.
    private func drag(_ sourceWindow: BrowserWindowController, title: String, to point: NSPoint,
                      over target: SidebarListView) {
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { finger.cancel() }
        #expect(sourceWindow.sidebar.list.debugBeginDrag(title))
        guard let local = sourceWindow.window?.convertPoint(fromScreen: point) else {
            Issue.record("Missing source window")
            return
        }
        finger.move(to: local)
        #expect(target.externalDropTarget != nil)
        finger.release(at: local)
    }

    private func rows(_ list: SidebarListView) -> [String: NSRect] {
        Dictionary(uniqueKeysWithValues: list.debugRows().map { ($0.0, $0.1) })
    }

    /// The gap below a folded group row, the pointer past the group's child indent by half a step: the tab joins the
    /// group as its last tab. A tab from another window has no pick-up point, so its own place sets the level.
    /// Dropping on the group row itself: the row takes the tab, as a pinned folder's row takes a page.
    @Test func aTabFromAnotherWindowOnTheGroupRowJoinsIt() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let target = try makeTarget(open: false)
        defer { target.manager.invalidate(); target.window.window?.close() }
        let (sourceManager, sourceWindow, k, _) = try makeSource(in: target.space, nested: false)
        defer { sourceManager.invalidate(); sourceWindow.window?.close() }
        let list = target.window.sidebar.list
        let frames = rows(list)
        let groupRow = try #require(frames["group:New Group"])
        let x = groupRow.minX + SidebarListView.indent(depth: 1) + 2
        let point = screenPoint(x: x, y: groupRow.midY, in: try #require(target.window.window))
        drag(sourceWindow, title: "tab:k", to: point, over: list)
        #expect(target.manager.tab(with: k.id)?.groupID == target.group,
                "actual \(String(describing: target.manager.tab(with: k.id)?.groupID))")
        #expect(target.manager.tabs(inGroup: target.group).map(\.id) == [target.member.id, k.id],
                "actual \(target.manager.tabs(inGroup: target.group).map(\.displayTitle))")
    }

    /// The same with an open group, over the gap below its group row: above its first tab, so the tab goes in first.
    @Test func aTabFromAnotherWindowBelowAnOpenGroupRowJoinsIt() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let target = try makeTarget(open: true)
        defer { target.manager.invalidate(); target.window.window?.close() }
        let (sourceManager, sourceWindow, k, _) = try makeSource(in: target.space, nested: false)
        defer { sourceManager.invalidate(); sourceWindow.window?.close() }
        let list = target.window.sidebar.list
        let frames = rows(list)
        let groupRow = try #require(frames["group:New Group"])
        let x = groupRow.minX + SidebarListView.indent(depth: 1) + 2
        let point = screenPoint(x: x, y: groupRow.maxY + 2, in: try #require(target.window.window))
        drag(sourceWindow, title: "tab:k", to: point, over: list)
        #expect(target.manager.tab(with: k.id)?.groupID == target.group,
                "actual \(String(describing: target.manager.tab(with: k.id)?.groupID))")
        #expect(target.manager.tabs(inGroup: target.group).map(\.id) == [k.id, target.member.id],
                "actual \(target.manager.tabs(inGroup: target.group).map(\.displayTitle))")
        // The group row draws at its first tab, so the new tab is inside it, not above it.
        let names = list.debugRows().sorted { $0.1.minY < $1.1.minY }.map(\.0)
        let groupAt = try #require(names.firstIndex(of: "group:New Group"))
        let tabAt = try #require(names.firstIndex(of: "tab:k"))
        #expect(groupAt < tabAt)
    }

    /// The hand case: the tab comes from Personal, the group is in Other, two windows on different spaces of one
    /// profile. The tab joins the group at the gap it was dropped at, above its first tab.
    @Test func aTabFromPersonalJoinsOtherWindowsGroup() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let personal = Library.shared.spaces[0].id
        let other = Library.shared.addSpace(name: "Other joining").id
        let targetManager = TabManager(spaceID: other)
        let before = Tab(url: URL(string: "https://example.com/join/other-before")!, title: "other before", spaceID: other)
        let member = Tab(url: URL(string: "https://example.com/join/other-member")!, title: "other member", spaceID: other)
        let after = Tab(url: URL(string: "https://example.com/join/other-after")!, title: "other after", spaceID: other)
        targetManager.adopt([before, member, after], in: other)
        let group = try #require(targetManager.makeGroup(with: [member], name: "New Group"))
        targetManager.setGroupOpen(group, true)
        targetManager.select(before)
        let targetWindow = BrowserWindowController(tabManager: targetManager,
                                                   frame: NSRect(x: 900, y: 0, width: 700, height: 700))
        defer { targetManager.invalidate(); targetWindow.window?.close() }
        positionTabDropWindow(try #require(targetWindow.window))
        targetWindow.sidebar.list.reload(animated: false)
        targetWindow.sidebar.layoutSubtreeIfNeeded()
        let sourceManager = TabManager(spaceID: personal)
        let k = Tab(url: URL(string: "https://example.com/join/personal-k")!, title: "k", spaceID: personal)
        sourceManager.adopt([k], in: personal)
        let sourceWindow = BrowserWindowController(tabManager: sourceManager,
                                                   frame: NSRect(x: 0, y: 0, width: 700, height: 700))
        defer { sourceManager.invalidate(); sourceWindow.window?.close() }
        sourceWindow.window?.orderFront(nil)
        sourceWindow.sidebar.list.reload(animated: false)
        sourceWindow.sidebar.layoutSubtreeIfNeeded()
        let list = targetWindow.sidebar.list
        let frames = rows(list)
        let groupRow = try #require(frames["group:New Group"])
        let x = groupRow.minX + SidebarListView.indent(depth: 1) + 2
        let point = screenPoint(x: x, y: groupRow.maxY + 2, in: try #require(targetWindow.window))
        drag(sourceWindow, title: "tab:k", to: point, over: list)
        #expect(targetManager.tab(with: k.id)?.groupID == group,
                "actual \(String(describing: targetManager.tab(with: k.id)?.groupID))")
        #expect(targetManager.tabs(inGroup: group).map(\.id) == [k.id, member.id],
                "actual \(targetManager.tabs(inGroup: group).map(\.displayTitle))")
        #expect(targetManager.tabs(in: other).map(\.id) == [before.id, k.id, member.id, after.id],
                "actual \(targetManager.tabs(in: other).map(\.displayTitle))")
    }

    /// A tab from another space and window dropped on the middle of a folded group's row joins that group at its
    /// end. The target group is in a different space from the tab being carried.
    @Test func aTabFromAnotherSpaceOnTheGroupRowJoinsIt() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let sourceSpace = Library.shared.spaces[0].id
        let targetSpace = Library.shared.addSpace(name: "Other joining middle").id
        let targetManager = TabManager(spaceID: targetSpace)
        let before = Tab(url: URL(string: "https://example.com/join/middle-before")!, title: "before", spaceID: targetSpace)
        let member = Tab(url: URL(string: "https://example.com/join/middle-member")!, title: "member", spaceID: targetSpace)
        let after = Tab(url: URL(string: "https://example.com/join/middle-after")!, title: "after", spaceID: targetSpace)
        targetManager.adopt([before, member, after], in: targetSpace)
        let group = try #require(targetManager.makeGroup(with: [member], name: "New Group"))
        targetManager.setGroupOpen(group, false)
        targetManager.select(before)
        let targetWindow = BrowserWindowController(tabManager: targetManager,
                                                   frame: NSRect(x: 900, y: 0, width: 700, height: 700))
        defer { targetManager.invalidate(); targetWindow.window?.close() }
        positionTabDropWindow(try #require(targetWindow.window))
        targetWindow.sidebar.list.reload(animated: false)
        targetWindow.sidebar.layoutSubtreeIfNeeded()
        let sourceManager = TabManager(spaceID: sourceSpace)
        let k = Tab(url: URL(string: "https://example.com/join/middle-k")!, title: "k", spaceID: sourceSpace)
        sourceManager.adopt([k], in: sourceSpace)
        let sourceWindow = BrowserWindowController(tabManager: sourceManager,
                                                   frame: NSRect(x: 0, y: 0, width: 700, height: 700))
        defer { sourceManager.invalidate(); sourceWindow.window?.close() }
        sourceWindow.window?.orderFront(nil)
        sourceWindow.sidebar.list.reload(animated: false)
        sourceWindow.sidebar.layoutSubtreeIfNeeded()
        let list = targetWindow.sidebar.list
        let groupRow = try #require(rows(list)["group:New Group"])
        let point = screenPoint(x: groupRow.midX, y: groupRow.midY, in: try #require(targetWindow.window))
        drag(sourceWindow, title: "tab:k", to: point, over: list)
        #expect(targetManager.tab(with: k.id)?.groupID == group,
                "actual \(String(describing: targetManager.tab(with: k.id)?.groupID))")
        #expect(targetManager.tabs(inGroup: group).map(\.id) == [member.id, k.id],
                "actual \(targetManager.tabs(inGroup: group).map(\.displayTitle))")
    }

    /// A loaded tab from another profile on a folded group's row asks once, and confirming puts it in the group.
    @Test func aLoadedTabFromAnotherProfileOnTheGroupRowAsksThenJoinsIt() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let sourceSpace = Library.shared.spaces[0].id
        let profile = Library.shared.addProfile(name: "Group row middle profile")
        let targetSpace = Library.shared.addSpace(name: "Group row middle target", profile: profile.id).id
        let targetManager = TabManager(spaceID: targetSpace)
        let before = Tab(url: URL(string: "https://example.com/join/profile-before")!, title: "before", spaceID: targetSpace)
        let member = Tab(url: URL(string: "https://example.com/join/profile-member")!, title: "member", spaceID: targetSpace)
        let second = Tab(url: URL(string: "https://example.com/join/profile-second")!, title: "second", spaceID: targetSpace)
        let after = Tab(url: URL(string: "https://example.com/join/profile-after")!, title: "after", spaceID: targetSpace)
        targetManager.adopt([before, member, second, after], in: targetSpace)
        let group = try #require(targetManager.makeGroup(with: [member, second], name: "New Group"))
        targetManager.setGroupOpen(group, false)
        targetManager.select(before)
        let targetWindow = BrowserWindowController(tabManager: targetManager,
                                                   frame: NSRect(x: 900, y: 0, width: 700, height: 700))
        defer { targetManager.invalidate(); targetWindow.window?.close() }
        positionTabDropWindow(try #require(targetWindow.window))
        targetWindow.sidebar.list.reload(animated: false)
        targetWindow.sidebar.layoutSubtreeIfNeeded()
        let sourceManager = TabManager(spaceID: sourceSpace)
        let k = Tab(url: URL(string: "https://example.com/join/profile-k")!, title: "k", spaceID: sourceSpace)
        sourceManager.adopt([k], in: sourceSpace)
        _ = k.ensureWebView()
        #expect(k.webView != nil)
        let sourceWindow = BrowserWindowController(tabManager: sourceManager,
                                                   frame: NSRect(x: 0, y: 0, width: 700, height: 700))
        defer { sourceManager.invalidate(); sourceWindow.window?.close() }
        sourceWindow.window?.orderFront(nil)
        sourceWindow.sidebar.list.reload(animated: false)
        sourceWindow.sidebar.layoutSubtreeIfNeeded()
        let list = targetWindow.sidebar.list
        let groupRow = try #require(rows(list)["group:New Group"])
        let point = screenPoint(x: groupRow.midX, y: groupRow.midY, in: try #require(targetWindow.window))
        drag(sourceWindow, title: "tab:k", to: point, over: list)
        let sheets = targetWindow.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }
        #expect(sheets.count == 1, "the loaded tab crossing profiles asks first")
        #expect(targetManager.tab(with: k.id) == nil, "nothing moves before the answer")
        sheets.last?.debugConfirm()
        #expect(targetManager.tab(with: k.id)?.groupID == group)
        #expect(targetManager.tabs(inGroup: group).map(\.id) == [member.id, second.id, k.id],
                "actual \(targetManager.tabs(inGroup: group).map(\.displayTitle))")
    }

    /// A tab from another window over the group row's middle lights that row instead of drawing a gap line. The
    /// group it lights is the one the drop joins.
    @Test func aTabFromAnotherWindowLightsTheGroupRowItWillJoin() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let target = try makeTarget(open: false)
        defer { target.manager.invalidate(); target.window.window?.close() }
        let (sourceManager, sourceWindow, k, _) = try makeSource(in: target.space, nested: false)
        defer { sourceManager.invalidate(); sourceWindow.window?.close() }
        let list = target.window.sidebar.list
        let frame = try #require(rows(list)["group:New Group"])
        let point = screenPoint(x: frame.midX, y: frame.midY, in: try #require(target.window.window))
        let drop = try #require(list.externalHover(at: point, allowsPinned: true, carrying: .tab(k.id)))
        #expect(drop.group == target.group)
        let row = try #require(list.groupRow(target.group) as? FolderRowView)
        #expect(row.isDropTarget, "the group row should light as it does for a same-window drag")
        #expect(list.lineScreenRect == nil, "a group-row target shows the row's light, not a gap line")
        list.externalHover(at: nil)
        #expect(!row.isDropTarget)
    }

    @Test func aPinnedPageFromAnotherWindowLightsTheGroupRowItWillJoin() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let target = try makeTarget(open: false)
        defer { target.manager.invalidate(); target.window.window?.close() }
        let (manager, source, marks) = try makePinSource()
        defer { manager.invalidate(); source.window?.close() }
        let list = target.window.sidebar.list
        let frame = try #require(rows(list)["group:New Group"])
        let point = screenPoint(x: frame.midX, y: frame.midY, in: try #require(target.window.window))
        let drop = try #require(list.externalHover(at: point, allowsPinned: true, carrying: .bookmark(marks[0].id)))
        #expect(drop.group == target.group)
        let row = try #require(list.groupRow(target.group) as? FolderRowView)
        #expect(row.isDropTarget)
        #expect(list.lineScreenRect == nil)
        list.externalHover(at: nil)
        #expect(!row.isDropTarget)
        drag(source, title: "D", to: point, over: list)
        #expect(target.manager.tabs(inGroup: target.group).map(\.url) == [target.member.url, marks[0].url])
    }

    /// A tab from another window dropped below a group's nested tab at its child x is nested there in the model and
    /// drawn one step in: the redraw has to happen after the parent is restored.
    @Test func aTabDroppedUnderAGroupTabShowsItsNewNesting() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let target = try makeTarget(open: true)
        defer { target.manager.invalidate(); target.window.window?.close() }
        let (sourceManager, sourceWindow, k, _) = try makeSource(in: target.space, nested: false)
        defer { sourceManager.invalidate(); sourceWindow.window?.close() }
        let list = target.window.sidebar.list
        let memberRow = try #require(rows(list)["tab:member"])
        let point = screenPoint(x: SidebarListView.indent(depth: 2) + 2, y: memberRow.maxY - 2,
                                in: try #require(target.window.window))
        drag(sourceWindow, title: "tab:k", to: point, over: list)

        #expect(target.manager.tab(with: k.id)?.groupID == target.group)
        #expect(target.manager.tab(with: k.id)?.parentID == target.member.id)
        let after = rows(list)
        #expect(try #require(after["tab:k"]).minX > memberRow.minX,
                "the newly nested tab is still drawn at the member rows' level")
    }

    /// The gap right under an open group's row is above its first tab: a pinned page dropped there goes in first.
    @Test func aPinnedPageAboveAnOpenGroupsFirstTabLandsFirst() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let target = try makeTarget(open: true)
        defer { target.manager.invalidate(); target.window.window?.close() }
        let (sourceManager, sourceWindow, marks) = try makePinSource()
        defer { sourceManager.invalidate(); sourceWindow.window?.close() }
        let list = target.window.sidebar.list
        let frames = rows(list)
        let groupRow = try #require(frames["group:New Group"])
        let memberRow = try #require(frames["tab:member"])
        let x = groupRow.minX + SidebarListView.indent(depth: 1) + 2
        let point = screenPoint(x: x, y: memberRow.minY + 2, in: try #require(target.window.window))
        drag(sourceWindow, title: "D", to: point, over: list)
        let tab = try #require(target.manager.tabs(in: target.space).first { $0.url == marks[0].url })
        #expect(tab.groupID == target.group, "actual \(String(describing: tab.groupID))")
        #expect(target.manager.tabs(inGroup: target.group).map(\.id) == [tab.id, target.member.id],
                "actual \(target.manager.tabs(inGroup: target.group).map(\.displayTitle))")
        #expect(target.manager.tabs(in: target.space).map(\.id) == [target.before.id, tab.id, target.member.id, target.after.id])
        let names = list.debugRows().sorted { $0.1.minY < $1.1.minY }.map(\.0)
        let groupAt = try #require(names.firstIndex(of: "group:New Group"))
        let tabAt = try #require(names.firstIndex(of: "tab:D"))
        #expect(groupAt < tabAt, "the group row draws above the new first tab")
    }

    @Test func aPinnedPageFromAnotherWindowNestsUnderAGroupMemberAndUndoes() throws {
        let library = Library.shared
        let saved = library.snapshot
        defer { library.restore(saved) }
        let target = try makeTarget(open: true)
        defer { target.manager.invalidate(); target.window.window?.close() }
        let (manager, source, marks) = try makePinSource(["D", "E"])
        defer { manager.invalidate(); source.window?.close() }
        let list = target.window.sidebar.list
        let frame = try #require(rows(list)["tab:member"])
        let point = screenPoint(x: SidebarListView.indent(depth: 2) + 2, y: frame.maxY - 2,
                                in: try #require(target.window.window))
        drag(source, title: "D", to: point, over: list)
        let tab = try #require(target.manager.tabs(in: target.space).first { $0.url == marks[0].url })
        #expect(tab.parentID == target.member.id)
        #expect(target.manager.tabs(inGroup: target.group).map(\.id) == [target.member.id, tab.id])
        #expect(library.bookmarks(in: manager.currentSpaceID).map(\.id) == [marks[1].id])

        target.window.sidebarUndo.undo()
        #expect(library.bookmarks(in: manager.currentSpaceID).map(\.id) == marks.map(\.id))
        #expect(target.manager.tabs(in: target.space).map(\.id) == [target.before.id, target.member.id, target.after.id])
        target.window.sidebarUndo.redo()
        let restored = try #require(target.manager.tabs(in: target.space).first { $0.url == marks[0].url })
        #expect(restored.parentID == target.member.id)
        #expect(restored.groupID == target.group)
    }

    @Test(arguments: [true, false])
    func aPinnedPageBelowAnOpenGroupsLastTabUsesThePointerIndent(setIn: Bool) throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let target = try makeTarget(open: true)
        defer { target.manager.invalidate(); target.window.window?.close() }
        let (manager, source, marks) = try makePinSource()
        defer { manager.invalidate(); source.window?.close() }
        let list = target.window.sidebar.list
        let frame = try #require(rows(list)["tab:member"])
        let x = SidebarListView.indent(depth: setIn ? 1 : 0) + 2
        let point = screenPoint(x: x, y: frame.maxY - 2, in: try #require(target.window.window))
        drag(source, title: "D", to: point, over: list)
        let tabs = target.manager.tabs(in: target.space)
        let tab = try #require(tabs.first { $0.url == marks[0].url })
        #expect(tabs.map(\.id) == [target.before.id, target.member.id, tab.id, target.after.id])
        #expect(tab.groupID == (setIn ? target.group : nil))
        #expect(tab.parentID == nil)
    }
}

/// A small table of tab groups and tab rows for the group drag rules: group rows at their first tab, tabs set in one
/// step, and a folded group showing only the tab it was told to keep. The resolver reads only these rows, so a test
/// can place a pointer by row and band without a window.
private struct GroupDragTable {
    private struct Entry {
        let id: UUID
        let title: String
        let group: UUID?
        let parent: UUID?
    }

    private var entries: [Entry] = []
    private(set) var groupOrder: [UUID] = []
    private(set) var groupNames: [UUID: String] = [:]
    private(set) var open: [UUID: Bool] = [:]
    /// The tab a folded group keeps on show, as the selected tab does.
    private(set) var keptWhenFolded: [UUID: UUID] = [:]
    private let width: CGFloat = 240

    @discardableResult
    mutating func tab(_ title: String, group: UUID? = nil, parent: UUID? = nil) -> UUID {
        let id = UUID()
        entries.append(Entry(id: id, title: title, group: group, parent: parent))
        return id
    }

    @discardableResult
    mutating func group(_ name: String, open: Bool = true, keeping: UUID? = nil) -> UUID {
        let id = UUID()
        groupOrder.append(id)
        groupNames[id] = name
        self.open[id] = open
        if let keeping { keptWhenFolded[id] = keeping }
        return id
    }

    func tabID(_ title: String) throws -> UUID { try #require(entries.first { $0.title == title }?.id) }

    func groupID(_ name: String) throws -> UUID {
        try #require(groupOrder.first { groupNames[$0] == name })
    }

    var nodes: [TabTree.Node] { entries.map { TabTree.Node(id: $0.id, parent: $0.parent) } }

    var groupOf: [UUID: UUID] {
        Dictionary(entries.compactMap { entry in entry.group.map { (entry.id, $0) } },
                   uniquingKeysWith: { first, _ in first })
    }

    var openGroups: [UUID: Bool] { open }

    /// The rows the list shows, top to bottom: a group row at its first tab, its tabs set in one step, and a folded
    /// group keeping only its chosen tab. The row tabs are every tab the group row stands for.
    var shown: (rows: [DropRow], rowTabs: [[UUID]]) {
        let levels = TabTree.levels(nodes)
        var y: CGFloat = 0
        var rows: [DropRow] = [], rowTabs: [[UUID]] = []
        var seenGroup: UUID?
        for entry in entries {
            if let group = entry.group, group != seenGroup {
                let item = SidebarItem.tabGroup(group)
                rows.append(DropRow(item: item, frame: NSRect(x: 0, y: y, width: width, height: item.height), depth: 0))
                rowTabs.append(entries.filter { $0.group == group }.map(\.id))
                y += item.height + Tokens.Sidebar.rowGap
            }
            seenGroup = entry.group
            if let group = entry.group, open[group] == false, keptWhenFolded[group] != entry.id { continue }
            let depth = (entry.group == nil ? 0 : 1) + TabTree.shownLevel(levels[entry.id] ?? 0)
            let item = SidebarItem.tab(entry.id)
            let inset = SidebarListView.indent(depth: depth)
            rows.append(DropRow(item: item, frame: NSRect(x: inset, y: y, width: width - inset, height: item.height),
                                depth: depth))
            rowTabs.append([entry.id])
            y += item.height + Tokens.Sidebar.rowGap
        }
        return (rows, rowTabs)
    }

    func row(_ item: SidebarItem) throws -> DropRow { try #require(shown.rows.first { $0.item == item }) }

    /// A point in one of a row's bands: above is its top tenth, onto its middle, below its bottom tenth.
    func point(in item: SidebarItem, _ band: RowBand, x: CGFloat) throws -> NSPoint {
        let row = try row(item)
        let y: CGFloat = switch band {
        case .above: row.frame.minY + row.frame.height * 0.1
        case .onto: row.frame.midY
        case .below: row.frame.maxY - row.frame.height * 0.1
        }
        return NSPoint(x: x, y: y)
    }

    func carried(_ item: SidebarItem) -> Set<SidebarItem> {
        var set: Set<SidebarItem> = [item]
        switch item {
        case .tab(let id):
            set.formUnion(TabTree.descendants(of: id, in: nodes).map { .tab($0) })
        case .tabGroup(let id):
            set.formUnion(entries.filter { $0.group == id }.map { .tab($0.id) })
        default:
            break
        }
        return set
    }

    func moving(_ item: SidebarItem) -> Set<UUID> {
        switch item {
        case .tab(let id): [id]
        case .tabGroup(let id): Set(entries.filter { $0.group == id }.map(\.id))
        default: []
        }
    }

    func snapshot(carrying item: SidebarItem, kind: DragKind? = nil) -> TabDropSnapshot {
        let leaving = carried(item)
        var kept = nodes
        for case .tab(let id) in leaving { kept = TabTree.removing(id, from: kept) }
        let shown = shown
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
        return TabDropSnapshot(rows: shown.rows, rowTabs: shown.rowTabs,
                               list: entries.map(\.id).filter { !moving(item).contains($0) },
                               nodes: kept, groups: groupOf, openGroups: openGroups,
                               carried: leaving, kind: resolved, moving: moving(item),
                               takesGroup: { if case .tab = item { true } else { false } }())
    }

    func drop(_ point: NSPoint, carrying item: SidebarItem, kind: DragKind? = nil,
              grabbedAt: CGFloat? = nil, grabDepth: Int = 0) -> SidebarDrop? {
        snapshot(carrying: item, kind: kind).drop(at: point, grabbedAt: grabbedAt, grabDepth: grabDepth)
    }
}

/// A tab group carried from another space and window into the pinned rows: Command-Z brings it back as the group it
/// was, with its name, fold state, tab order and every nested parent. The forward pinned result loses the nesting;
/// the undo must not.
@MainActor
struct GroupPinUndoTests {
    private struct Fixture {
        let space: UUID
        let source: TabManager
        let target: TabManager
        let sourceWindow: BrowserWindowController
        let targetWindow: BrowserWindowController
        let group: UUID
        let members: [Tab]
    }

    /// A source window with a folded group of a, b, c and d; c nested under b, b folded. The target window is another
    /// manager on the same space and profile.
    private func makeFixture(nested: Bool = true, split: Bool = false) throws -> Fixture {
        let space = Library.shared.spaces[0].id
        let source = TabManager(spaceID: space)
        let target = TabManager(spaceID: space)
        let tabs = ["a", "b", "c", "d"].map { title in
            Tab(url: URL(string: "https://example.com/undo/" + title)!, title: title, spaceID: space)
        }
        source.adopt(tabs, in: space)
        let group = try #require(source.makeGroup(with: [tabs[1], tabs[2]], name: "Work"))
        source.setGroupOpen(group, false)
        if split { source.makeSplit(tabs[1], with: tabs[2], otherOnRight: true) }
        if nested, !split { source.nest(tabs[2], deeper: true) }
        if nested { source.setNestedTabsCollapsed(tabs[1], true) }
        let sourceWindow = BrowserWindowController(tabManager: source,
                                                   frame: NSRect(x: 0, y: 0, width: 700, height: 700))
        sourceWindow.window?.orderFront(nil)
        let targetWindow = BrowserWindowController(tabManager: target,
                                                   frame: NSRect(x: 900, y: 0, width: 700, height: 700))
        targetWindow.window?.orderFront(nil)
        return Fixture(space: space, source: source, target: target, sourceWindow: sourceWindow,
                       targetWindow: targetWindow, group: group, members: tabs)
    }

    private func pinnedDrop(in space: UUID) -> SidebarDrop {
        let index = Library.shared.bookmarks(in: space).count
        return SidebarDrop(section: .bookmarks, index: index, folder: nil,
                           place: .gap(above: Library.shared.bookmarks(in: space).last.map { .bookmark($0.id) },
                                       below: nil, depth: 0))
    }

    /// A group with nested tabs dragged to another window's pinned rows, then ⌘Z: the group, its name, its fold state,
    /// its order, every parent and every folded parent come back.
    @Test func aGroupPinnedInAnotherWindowUndoesWithItsNesting() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let fixture = try makeFixture()
        defer { fixture.source.invalidate(); fixture.target.invalidate()
                fixture.sourceWindow.window?.close(); fixture.targetWindow.window?.close() }
        let order = fixture.source.tabs(in: fixture.space).map(\.id)
        let parents = Dictionary(uniqueKeysWithValues: fixture.members.compactMap { tab in tab.parentID.map { (tab.id, $0) } })
        let collapsed = fixture.members[1].isCollapsed
        _ = fixture.targetWindow.takeGroup(fixture.group, from: fixture.sourceWindow,
                                           to: pinnedDrop(in: fixture.space), at: .zero)
        let folder = try #require(Library.shared.folders(in: fixture.space).first { $0.name == "Work" },
                                  "the group did not pin")
        #expect(folder.isOpen == false, "the pinned folder keeps the group's fold state")
        fixture.targetWindow.sidebarUndo.undo()
        let group = try #require(fixture.source.group(fixture.group), "the group did not come back")
        #expect(group.name == "Work")
        #expect(group.isOpen == false)
        #expect(fixture.source.tabs(inGroup: fixture.group).map(\.id) == [fixture.members[1].id, fixture.members[2].id],
                "actual \(fixture.source.tabs(inGroup: fixture.group).map(\.displayTitle))")
        #expect(fixture.source.tabs(in: fixture.space).map(\.id) == order,
                "actual \(fixture.source.tabs(in: fixture.space).map(\.displayTitle))")
        for (id, parent) in parents {
            #expect(fixture.source.tab(with: id)?.parentID == parent,
                    "parent of \(fixture.source.tab(with: id)?.displayTitle ?? "?") is \(String(describing: fixture.source.tab(with: id)?.parentID))")
        }
        #expect(fixture.members[1].isCollapsed == collapsed, "the folded parent came back folded")
    }

    /// The same with a split inside the group: the split comes back after ⌘Z too.
    @Test func aGroupWithASplitPinnedInAnotherWindowUndoesWhole() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let fixture = try makeFixture(nested: false, split: true)
        defer { fixture.source.invalidate(); fixture.target.invalidate()
                fixture.sourceWindow.window?.close(); fixture.targetWindow.window?.close() }
        let pair = try #require(fixture.source.split(for: fixture.members[1]))
        #expect(pair.isGroup == false)
        _ = fixture.targetWindow.takeGroup(fixture.group, from: fixture.sourceWindow,
                                           to: pinnedDrop(in: fixture.space), at: .zero)
        _ = try #require(Library.shared.folders(in: fixture.space).first { $0.name == "Work" })
        #expect(Library.shared.pinnedSplits(in: fixture.space).count == 1, "the split is carried as a pinned split")
        fixture.targetWindow.sidebarUndo.undo()
        let back = try #require(fixture.source.group(fixture.group), "the group did not come back")
        #expect(back.name == "Work")
        #expect(fixture.source.split(for: fixture.members[1])?.ids == pair.ids, "the split came back")
        #expect(Library.shared.pinnedSplits(in: fixture.space).isEmpty, "the pins left with the undo")
    }

    /// The same window: dropping the group row on the pinned rows and pressing ⌘Z restores the tree as well.
    @Test func aGroupPinnedInItsOwnWindowUndoesWithItsNesting() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let fixture = try makeFixture()
        defer { fixture.source.invalidate(); fixture.target.invalidate()
                fixture.sourceWindow.window?.close(); fixture.targetWindow.window?.close() }
        let order = fixture.source.tabs(in: fixture.space).map(\.id)
        let parents = Dictionary(uniqueKeysWithValues: fixture.members.compactMap { tab in tab.parentID.map { (tab.id, $0) } })
        fixture.sourceWindow.listPinGroup(fixture.group, to: pinnedDrop(in: fixture.space), in: fixture.space)
        #expect(Library.shared.folders(in: fixture.space).contains { $0.name == "Work" })
        fixture.sourceWindow.sidebarUndo.undo()
        let group = try #require(fixture.source.group(fixture.group))
        #expect(group.isOpen == false)
        #expect(fixture.source.tabs(in: fixture.space).map(\.id) == order)
        for (id, parent) in parents {
            #expect(fixture.source.tab(with: id)?.parentID == parent,
                    "parent of \(fixture.source.tab(with: id)?.displayTitle ?? "?") is \(String(describing: fixture.source.tab(with: id)?.parentID))")
        }
        #expect(fixture.members[1].isCollapsed)
    }
}

/// The tab group drag rules: a tab sets in below a folded group row or below an open group's last tab, a tab from
/// another window follows the pointer's own place, and a group row never nests. Nested tabs keep their own rules.
@MainActor
struct TabGroupDragTests {
    private let half = SidebarListView.folderIndent / 2
    /// A whole step right of the pick-up point: set in at the level above.
    private var justIn: CGFloat { SidebarListView.indent(depth: 1) + 1 }
    private var justOut: CGFloat { SidebarListView.indent(depth: 1) - 1 }
    /// A row from another window has no pick-up point: its own place, half a step past the level's indent, sets it in.
    private var justInFromAnotherWindow: CGFloat { SidebarListView.indent(depth: 1) - half + 1 }
    private var justOutFromAnotherWindow: CGFloat { SidebarListView.indent(depth: 1) - half }

    /// One folded group with tabs A and B, then X and Y. The folded group keeps no tab, so only its row shows.
    private func foldedTable() -> GroupDragTable {
        var table = GroupDragTable()
        let one = table.group("One", open: false)
        table.tab("A", group: one)
        table.tab("B", group: one)
        table.tab("X")
        table.tab("Y")
        return table
    }

    /// One open group with A and B, then X and Y.
    private func openTable() -> GroupDragTable {
        var table = GroupDragTable()
        let one = table.group("One", open: true)
        table.tab("A", group: one)
        table.tab("B", group: one)
        table.tab("X")
        table.tab("Y")
        return table
    }

    /// Two open groups, One with A and B and Two with C and D, then X.
    private func twoGroupTable() -> GroupDragTable {
        var table = GroupDragTable()
        let one = table.group("One", open: true)
        table.tab("A", group: one)
        table.tab("B", group: one)
        let two = table.group("Two", open: true)
        table.tab("C", group: two)
        table.tab("D", group: two)
        table.tab("X")
        return table
    }

    // MARK: Below a folded group row

    /// Below a folded group row, a full step right of the pick-up point: the group's own tab level, its last tab, above
    /// the next tab.
    /// The same gap short of the step: the top level, after the group, above the next tab.
    @Test func aTabDroppedBelowAFoldedGroupShortOfTheStepLandsAfterIt() throws {
        let table = foldedTable()
        let one = try table.groupID("One")
        let x = try table.tabID("X")
        let carried = SidebarItem.tab(try table.tabID("Y"))
        let drop = try #require(table.drop(try table.point(in: .tab(x), .above, x: justOut),
                                           carrying: carried, grabbedAt: 0))
        #expect(drop.group == nil)
        #expect(drop.folder == nil)
        #expect(drop.place == .gap(above: .tabGroup(one), below: .tab(x), depth: 0))
        let line = try #require(table.snapshot(carrying: carried).line(for: drop, rowGap: Tokens.Sidebar.rowGap))
        #expect(line.depth == 0)
    }

    // MARK: Below an open group's last tab

    /// Below an open group's last tab the pointer picks the same two answers: left lands after the group, right inside
    /// as its last tab. The line and the drop read one answer.
    @Test func aTabBelowAnOpenGroupsLastTabPicksInsideOrAfterIt() throws {
        let table = openTable()
        let one = try table.groupID("One")
        let x = try table.tabID("X")
        let b = try table.tabID("B")
        let carried = SidebarItem.tab(try table.tabID("Y"))
        let after = try #require(table.drop(try table.point(in: .tab(x), .above, x: justOut),
                                            carrying: carried, grabbedAt: 0))
        #expect(after.group == nil)
        #expect(after.place == .gap(above: .tab(b), below: .tab(x), depth: 0))
        let inside = try #require(table.drop(try table.point(in: .tab(x), .above, x: justIn),
                                             carrying: carried, grabbedAt: 0))
        #expect(inside.group == one)
        #expect(inside.place == .gap(above: .tab(b), below: .tab(x), depth: 1))
        let line = try #require(table.snapshot(carrying: carried).line(for: inside, rowGap: Tokens.Sidebar.rowGap))
        #expect(line.depth == 1)
    }

    /// A tab dropped on the middle of a group row joins that group after its last tab. The drop's group is kept with
    /// the resolver's answer, so the highlight and the landing do not have to work it out again.
    @Test func aTabDroppedOnAGroupRowsMiddleJoinsItAtTheEnd() throws {
        let table = openTable()
        let one = try table.groupID("One")
        let x = SidebarItem.tab(try table.tabID("X"))
        let drop = try #require(table.drop(try table.point(in: .tabGroup(one), .onto, x: 100), carrying: x))
        #expect(drop.group == one)
        #expect(drop.folder == nil)
        #expect(drop.index == 2)
        #expect(drop.place == .onto(.tabGroup(one)))
    }

    /// A tab from another window has no pick-up point here. Its absolute x, past the group's child indent by half a
    /// step, sets it in; the same pointer at the root x lands after the group. The absolute x is the same input the
    /// same-window drag's sideways offset resolves to, so the two paths share the one drop answer.
    @Test func aTabFromAnotherWindowBelowAnOpenGroupsLastTabUsesItsAbsoluteIndent() throws {
        let table = openTable()
        let one = try table.groupID("One")
        let b = try table.tabID("B")
        let x = try table.tabID("X")
        let carried = SidebarItem.tab(try table.tabID("Y"))
        let shown = table.snapshot(carrying: carried)
        let childX = SidebarListView.indent(depth: 1)
        let insidePoint = try table.point(in: .tab(x), .above, x: childX)

        let inside = try #require(shown.drop(at: insidePoint, allowsOnto: false, nestX: insidePoint.x))
        #expect(inside.group == one)
        #expect(inside.folder == nil)
        #expect(inside.index == 2)
        #expect(inside.place == .gap(above: .tab(b), below: .tab(x), depth: 1))
        let insideLine = try #require(shown.line(for: inside, rowGap: Tokens.Sidebar.rowGap))
        #expect(insideLine.depth == 1)
        #expect(inside == shown.drop(at: insidePoint, allowsOnto: false, grabbedAt: 0))

        let rootPoint = try table.point(in: .tab(x), .above, x: SidebarListView.indent(depth: 0))
        let after = try #require(shown.drop(at: rootPoint, allowsOnto: false, nestX: rootPoint.x))
        #expect(after.group == nil)
        #expect(after.folder == nil)
        #expect(after.index == 2)
        #expect(after.place == .gap(above: .tab(b), below: .tab(x), depth: 0))
        let afterLine = try #require(shown.line(for: after, rowGap: Tokens.Sidebar.rowGap))
        #expect(afterLine.depth == 0)
        #expect(after == shown.drop(at: rootPoint, allowsOnto: false, grabbedAt: 0))
    }

    // MARK: A group never nests

    /// A dragged group stays at top-level gaps even over a tab inside another group. Its place, parent and group stay
    /// empty, and its line stays at depth 0.
    @Test func aDraggedGroupStillLandsOnlyAtTopLevelGaps() throws {
        let table = twoGroupTable()
        let one = SidebarItem.tabGroup(try table.groupID("One"))
        let c = try table.tabID("C")
        let shown = table.snapshot(carrying: one)
        let drop = try #require(shown.drop(at: try table.point(in: .tab(c), .onto, x: 200)))
        #expect(drop.group == nil)
        #expect(drop.folder == nil)
        #expect(drop.place == .gap(above: .tab(try table.tabID("D")), below: .tab(try table.tabID("X")), depth: 0))
        let line = try #require(shown.line(for: drop, rowGap: Tokens.Sidebar.rowGap))
        #expect(line.depth == 0)
    }

    /// Over another group's tab with the pointer set in, no short inside line appears: the line sits at the nearest
    /// top-level gap, never under that group's row or tabs.
    @Test func aDraggedGroupShowsNoInsideLineInAnotherGroup() throws {
        let table = twoGroupTable()
        let one = SidebarItem.tabGroup(try table.groupID("One"))
        let c = try table.tabID("C")
        let shown = table.snapshot(carrying: one)
        let drop = try #require(shown.drop(at: try table.point(in: .tab(c), .above, x: justIn)))
        #expect(drop.group == nil)
        guard case .gap(_, _, let depth) = drop.place else {
            Issue.record("a group's gap is never a row's inside: \(drop.place)")
            return
        }
        #expect(depth == 0)
        let line = try #require(shown.line(for: drop, rowGap: Tokens.Sidebar.rowGap))
        let dFrame = try table.row(.tab(try table.tabID("D"))).frame
        #expect(line.y > dFrame.maxY, "the line is below the other group's whole run, not inside it")
    }

    /// A group let go over another group's row takes the nearest top-level gap after that group, never a place inside
    /// its tabs.
    @Test func aGroupDroppedOnAnotherGroupRowFallsToTheNearestTopLevelGap() throws {
        let table = twoGroupTable()
        let one = SidebarItem.tabGroup(try table.groupID("One"))
        let c = try table.tabID("C")
        // The list without One's tabs: C, D, X. The group lands after D, the whole of group Two.
        let drop = try #require(table.drop(try table.point(in: .tab(c), .onto, x: 200), carrying: one))
        #expect(drop.group == nil)
        #expect(drop.place == .gap(above: .tab(try table.tabID("D")), below: .tab(try table.tabID("X")), depth: 0))
        #expect(drop.index == 2)
    }

    /// Above and below another group the line is at the top level, depth 0.
    @Test func aDraggedGroupKeepsADepthZeroLineAboveAndBelowAnotherGroup() throws {
        let table = twoGroupTable()
        let one = SidebarItem.tabGroup(try table.groupID("One"))
        let two = SidebarItem.tabGroup(try table.groupID("Two"))
        let shown = table.snapshot(carrying: one)
        let above = try #require(shown.drop(at: try table.point(in: two, .above, x: 200)))
        let below = try #require(shown.drop(at: try table.point(in: .tab(try table.tabID("D")), .below, x: 200)))
        for drop in [above, below] {
            #expect(drop.group == nil)
            guard case .gap(_, _, let depth) = drop.place else {
                Issue.record("a group is never inside another: \(drop.place)")
                continue
            }
            #expect(depth == 0)
            let line = try #require(shown.line(for: drop, rowGap: Tokens.Sidebar.rowGap))
            #expect(line.depth == 0)
        }
    }

    // MARK: Nested tabs stay as they are

    /// Inside a group a tab still sets in under the tab above it a full step in, and comes back out at the same gap.
    @Test func aTabStillSetsInUnderATabInsideAGroup() throws {
        let table = twoGroupTable()
        let one = try table.groupID("One")
        let a = try table.tabID("A")
        let b = try table.tabID("B")
        let carried = SidebarItem.tab(try table.tabID("X"))
        // Between A and B, two of One's own tabs: two steps in makes A the parent, inside One.
        let inside = try #require(table.drop(try table.point(in: .tab(b), .above,
                                                             x: SidebarListView.indent(depth: 2) + 1),
                                             carrying: carried, grabbedAt: 0))
        #expect(inside.folder == a)
        #expect(inside.group == one)
        #expect(inside.place == .gap(above: .tab(a), below: .tab(b), depth: 2))
        // The same gap short of the step: inside One, but not under A.
        let outside = try #require(table.drop(try table.point(in: .tab(b), .above, x: 0),
                                              carrying: carried, grabbedAt: 0))
        #expect(outside.folder == nil)
        #expect(outside.group == one)
        #expect(outside.place == .gap(above: .tab(a), below: .tab(b), depth: 1))
    }
}

/// The group drag rules with a window: the row's flash and the 0.8 second open, the close when the pointer leaves,
/// the two landings below a folded group row, a group move that keeps its nested tabs, and a folded tab inside a group.
@MainActor
struct TabGroupDragWindowTests {
    private func windowPoint(_ topLeft: NSPoint, in window: NSWindow) -> NSPoint {
        NSPoint(x: topLeft.x, y: window.frame.height - topLeft.y)
    }

    private func rows(_ list: SidebarListView) -> [String: NSRect] {
        Dictionary(uniqueKeysWithValues: list.debugRows().map { ($0.0, $0.1) })
    }

    /// A window on a fresh library: g, a folded New Group holding h and i, then j, k, l and m. The tab g is selected,
    /// so the folded group keeps none of its tabs on show. The body gets the controller, manager, group and tabs.
    private func withGroupWindow(_ body: (BrowserWindowController, TabManager, UUID, [Tab]) async throws -> Void) async throws {
        let saved = Library.shared.snapshot
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tabs = ["g", "h", "i", "j", "k", "l", "m"].map { title in
            Tab(url: URL(string: "https://example.com/group-drag/" + title)!, title: title, spaceID: space)
        }
        manager.adopt(tabs, in: space)
        let group = try #require(manager.makeGroup(with: [tabs[1], tabs[2]], name: "New Group"))
        manager.setGroupOpen(group, false)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        controller.window?.orderFront(nil)
        let list = controller.sidebar.list
        list.reload(animated: false)
        list.layoutSubtreeIfNeeded()
        defer {
            controller.window?.close()
            manager.invalidate()
            Library.shared.restore(saved)
        }
        try await body(controller, manager, group, tabs)
    }

    /// Below a folded group row, short of a step: the tab lands after the group at the top level.
    @Test func aTabDroppedBelowAFoldedGroupShortOfTheStepLandsAfterTheGroup() async throws {
        try await withGroupWindow { controller, manager, group, tabs in
            let list = controller.sidebar.list
            let window = try #require(controller.window)
            let frames = rows(list)
            let jFrame = try #require(frames["tab:j"])
            let kFrame = try #require(frames["tab:k"])
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(list.debugBeginDrag("tab:k"))
            // The gap below the folded group's row is the top band of j, the next row.
            finger.release(at: windowPoint(NSPoint(x: kFrame.midX, y: jFrame.minY + 2), in: window))
            #expect(manager.tab(with: tabs[4].id)?.groupID == nil)
            #expect(manager.tabs(inGroup: group).map(\.id) == [tabs[1].id, tabs[2].id])
            #expect(manager.tabs(in: manager.currentSpaceID).map(\.id) ==
                    [tabs[0].id, tabs[1].id, tabs[2].id, tabs[4].id, tabs[3].id, tabs[5].id, tabs[6].id])
        }
    }

    /// The same gap a full step in: the short inside line, and the tab lands as the group's last.
    /// A pinned page dropped at the gap right under its own window's open group row goes in above its first tab.
    @Test func aPinnedPageAboveAnOpenGroupsFirstTabInItsOwnWindowLandsFirst() async throws {
        try await withGroupWindow { controller, manager, group, _ in
            manager.setGroupOpen(group, true)
            let space = manager.currentSpaceID
            _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/group-drag/pin-above")!, title: "D", to: space))
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let window = try #require(controller.window)
            let frames = rows(list)
            let groupRow = try #require(frames["group:New Group"])
            let hRow = try #require(frames["tab:h"])
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(list.debugBeginDrag("D"))
            let point = windowPoint(NSPoint(x: groupRow.minX + SidebarListView.indent(depth: 1) + 2,
                                            y: hRow.minY + 2), in: window)
            finger.release(at: point)
            let landed = manager.tabs(inGroup: group)
            #expect(landed.map(\.displayTitle) == ["D", "h", "i"],
                    "actual \(landed.map(\.displayTitle))")
            #expect(landed.first?.parentID == nil)
            #expect(manager.tabs(in: space).prefix(3).map(\.displayTitle) == ["g", "D", "h"])
        }
    }

    /// A group moved among the tabs keeps every nested tab, its parent and the group's fold state.
    @Test func aGroupMoveKeepsEveryNestedTabAndItsFoldState() async throws {
        try await withGroupWindow { controller, manager, group, tabs in
            manager.nest(tabs[2], deeper: true)
            manager.setNestedTabsCollapsed(tabs[1], true)
            manager.setGroupOpen(group, false)
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let before = manager.tabs(inGroup: group).map(\.id)
            let parent = tabs[2].parentID
            let window = try #require(controller.window)
            let frames = rows(list)
            let groupFrame = try #require(frames["group:New Group"])
            let gFrame = try #require(frames["tab:g"])
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(list.debugBeginDrag("group:New Group"))
            finger.release(at: windowPoint(NSPoint(x: groupFrame.midX, y: gFrame.minY + 2), in: window))
            #expect(manager.tabs(inGroup: group).map(\.id) == before)
            #expect(tabs[2].parentID == parent)
            #expect(manager.group(group)?.isOpen == false)
            #expect(manager.tabs(in: manager.currentSpaceID).prefix(before.count).map(\.id) == before)
        }
    }

    /// A tab dropped on the middle of its own window's group row joins the group at its end. Its nested tabs come
    /// with it and keep their parent.
    @Test func aTabWithNestedTabsDroppedOnItsWindowsGroupRowJoinsAtTheEnd() async throws {
        try await withGroupWindow { controller, manager, group, tabs in
            manager.move(tabs[5], to: 5, nesting: .under(tabs[4].id))
            manager.move(tabs[6], to: 6, nesting: .under(tabs[5].id))
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.layoutSubtreeIfNeeded()
            let frames = rows(list)
            let groupRow = try #require(frames["group:New Group"])
            let window = try #require(controller.window)
            let finger = TouchCarry()
            TouchCarry.starting = finger
            defer { finger.cancel() }
            #expect(list.debugBeginDrag("tab:k"))
            finger.release(at: windowPoint(NSPoint(x: groupRow.midX, y: groupRow.midY), in: window))
            let landed = manager.tabs(inGroup: group)
            #expect(landed.map(\.id) == [tabs[1].id, tabs[2].id, tabs[4].id, tabs[5].id, tabs[6].id],
                    "actual \(landed.map(\.displayTitle))")
            #expect(manager.tab(with: tabs[5].id)?.parentID == tabs[4].id)
            #expect(manager.tab(with: tabs[6].id)?.parentID == tabs[5].id)
        }
    }

    /// A folded tab inside an open group still hides the tabs under it, and shows them again when it opens.
    @Test func aFoldedTabInsideAGroupStillHidesItsChildren() async throws {
        try await withGroupWindow { controller, manager, group, tabs in
            manager.setGroupOpen(group, true)
            manager.nest(tabs[2], deeper: true)
            manager.setNestedTabsCollapsed(tabs[1], true)
            let list = controller.sidebar.list
            list.reload(animated: false)
            #expect(list.debugItems.contains(.tabGroup(group)))
            #expect(list.debugItems.contains(.tab(tabs[1].id)))
            #expect(list.debugItems.contains(.tab(tabs[3].id)))
            #expect(!list.debugItems.contains(.tab(tabs[2].id)))
            manager.setNestedTabsCollapsed(tabs[1], false)
            list.reload(animated: false)
            #expect(list.debugItems.contains(.tab(tabs[2].id)))
        }
    }
}


/// The pinned side of a tab group drag: the line shows the gap above a folder, and the group must land there, not
/// after that folder's whole block. Also the cross-window landing reads the drop's group and parent.
@MainActor
struct PinnedGroupLandingTests {
    private func withLibrary(_ body: () throws -> Void) rethrows {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        try body()
    }

    private struct Tree {
        let space: UUID
        let a, c, d, e, f, r1, r2: Bookmark
        let work, docs, old, reading: BookmarkFolder
    }

    private func makeTree() throws -> Tree {
        let space = Library.shared.spaces[0].id
        func page(_ title: String) throws -> Bookmark {
            try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/" + title.lowercased())!,
                                                    title: title, to: space))
        }
        let a = try page("A"), c = try page("C"), d = try page("D"), e = try page("E"), f = try page("F")
        let r1 = try page("R1"), r2 = try page("R2")
        let work = try #require(Library.shared.addFolder(named: "Work", with: [a.id, e.id], in: space))
        let docs = try #require(Library.shared.addFolder(named: "Docs", with: [c.id], in: space, parent: .some(work.id)))
        let old = try #require(Library.shared.addFolder(named: "Old", with: [d.id], in: space, parent: .some(docs.id)))
        let reading = try #require(Library.shared.addFolder(named: "Reading", with: [r1.id, r2.id], in: space))
        Library.shared.setFolderOpen(work.id, true)
        Library.shared.setFolderOpen(docs.id, true)
        Library.shared.setFolderOpen(old.id, false)
        Library.shared.setFolderOpen(reading.id, false)
        // The hand fixture draws Docs right under A, before Work's page E. Put it there so the group's line is the
        // gap above a folder, as the user saw it.
        let pages = Library.shared.bookmarks(in: space).map(\.id)
        if let eIndex = pages.firstIndex(of: e.id) {
            let underA = SidebarDrop(section: .bookmarks, index: eIndex, folder: work.id,
                                     place: .gap(above: .bookmark(a.id), below: .bookmark(e.id), depth: 1))
            Library.shared.movePinned(.folder(docs.id), to: underA, in: space)
        }
        return Tree(space: space, a: a, c: c, d: d, e: e, f: f, r1: r1, r2: r2,
                    work: work, docs: docs, old: old, reading: reading)
    }

    /// The pinned rows and the snapshot a dragged group resolves against.
    private func snapshot(_ tree: Tree) -> (DragSnapshot, [DropRow]) {
        let bookmarks = Library.shared.bookmarks(in: tree.space)
        let folders = Library.shared.folders(in: tree.space)
        let byID = Dictionary(uniqueKeysWithValues: folders.map { ($0.id, $0) })
        let layout = SidebarListView.pinnedRows(bookmarks: bookmarks.map(\.id), folders: folders,
                                                current: nil, folded: false,
                                                isOpen: { byID[$0]?.isOpen == true })
        var y: CGFloat = 0
        let rows = layout.rows.map { item -> DropRow in
            let row = DropRow(item: item, frame: NSRect(x: 0, y: y, width: 240, height: item.height),
                              depth: layout.depth[item] ?? 0)
            y += item.height + Tokens.Sidebar.rowGap
            return row
        }
        let snapshot = DragSnapshot(rows: rows, order: bookmarks.map(\.id), folders: folders,
                                    carried: [], kind: .group, carriedFolder: nil)
        return (snapshot, rows)
    }

    private func frame(_ item: SidebarItem, in rows: [DropRow]) throws -> NSRect {
        try #require(rows.first { $0.item == item }?.frame)
    }

    /// Pins the group the way listPinGroup does at the drop's own index and folder.
    private func pin(_ group: UUID, at drop: SidebarDrop, in space: UUID, manager: TabManager) throws -> BookmarkFolder {
        let folder = try #require(manager.pinGroup(group, at: drop.index, in: space))
        Library.shared.movePinned(.folder(folder.id), to: drop, in: space)
        return try #require(Library.shared.folder(folder.id))
    }

    private func makeGroup(_ manager: TabManager, in space: UUID) throws -> UUID {
        let h = Tab(url: URL(string: "https://example.com/h")!, title: "h", spaceID: space)
        let i = Tab(url: URL(string: "https://example.com/i")!, title: "i", spaceID: space)
        manager.adopt([h, i], in: space)
        return try #require(manager.makeGroup(with: [h, i], name: "New Group"))
    }

    /// Below A, inside Work, the line is above Docs. The group lands between A and Docs, inside Work.
    @Test func aGroupBelowAPageInsideAFolderLandsAtTheLine() throws {
        try withLibrary {
            let tree = try makeTree()
            let manager = TabManager(spaceID: tree.space)
            defer { manager.invalidate() }
            let group = try makeGroup(manager, in: tree.space)
            let (snapshot, rows) = snapshot(tree)
            let a = try frame(.bookmark(tree.a.id), in: rows)
            let drop = try #require(snapshot.drop(at: NSPoint(x: SidebarListView.indent(depth: 1) + 2,
                                                              y: a.maxY - 1)))
            #expect(drop.folder == tree.work.id, "folder \(String(describing: drop.folder))")
            #expect(drop.place == .gap(above: .bookmark(tree.a.id), below: .folder(tree.docs.id), depth: 1),
                    "actual \(drop.place) index \(drop.index)")
            #expect(Library.shared.bookmarks(in: tree.space).firstIndex { $0.id == tree.c.id }
                    == drop.index, "the line's index is Docs' first page; actual \(drop.index)")
            let folder = try pin(group, at: drop, in: tree.space, manager: manager)
            #expect(folder.parentID == tree.work.id)
            let order = Library.shared.bookmarks(in: tree.space).map(\.title)
            #expect(order == ["A", "h", "i", "C", "D", "E", "F", "R1", "R2"], "actual \(order)")
        }
    }

    /// Below F at the top level, the line is above Reading. The group lands between F and Reading, not after Reading.
    @Test func aGroupBelowATopLevelPageLandsBeforeTheNextFolder() throws {
        try withLibrary {
            let tree = try makeTree()
            let manager = TabManager(spaceID: tree.space)
            defer { manager.invalidate() }
            let group = try makeGroup(manager, in: tree.space)
            let (snapshot, rows) = snapshot(tree)
            let f = try frame(.bookmark(tree.f.id), in: rows)
            let drop = try #require(snapshot.drop(at: NSPoint(x: SidebarListView.indent(depth: 0) + 2,
                                                              y: f.maxY - 1)))
            #expect(drop.folder == nil)
            #expect(drop.place == .gap(above: .bookmark(tree.f.id), below: .folder(tree.reading.id), depth: 0))
            let folder = try pin(group, at: drop, in: tree.space, manager: manager)
            #expect(folder.parentID == nil)
            let order = Library.shared.bookmarks(in: tree.space).map(\.title)
            #expect(order == ["A", "C", "D", "E", "F", "h", "i", "R1", "R2"], "actual \(order)")
        }
    }

    /// At the bottom of a nested page, a sideways move too short to enter its folder still takes Main's answer: the
    /// top-level gap after the enclosing block. It does not pick an enclosing folder on the way.
    @Test func aPinnedFolderBelowANestedPageOnlyEntersItsOwnFolderOrStaysTopLevel() throws {
        var tree = PinnedDropFixture.standard()
        tree.setOpen("Old", true)
        let folder = try tree.folderID("Empty")
        let d = try tree.pageID("D")
        let drop = try #require(tree.drop(try tree.point(in: .bookmark(d), .below,
                                                         x: SidebarListView.indent(depth: 1) + 2),
                                           carrying: .folder(folder), grabbedAt: 0))
        #expect(drop.folder == nil)
        guard case .gap(_, _, let depth) = drop.place else {
            Issue.record("the drop should be a top-level gap, got \(drop.place)")
            return
        }
        #expect(depth == 0)
    }

    /// The same drag with a pinned page: it stays at the top level too, as Main does, instead of landing inside the
    /// parent of an enclosing folder.
    @Test func aPinnedPageBelowANestedPageOnlyEntersItsOwnFolderOrStaysTopLevel() throws {
        var tree = PinnedDropFixture.standard()
        tree.setOpen("Old", true)
        let f = try tree.pageID("F")
        let d = try tree.pageID("D")
        let drop = try #require(tree.drop(try tree.point(in: .bookmark(d), .below,
                                                         x: SidebarListView.indent(depth: 1) + 2),
                                           carrying: .bookmark(f), grabbedAt: 0))
        #expect(drop.folder == nil)
        guard case .gap(_, _, let depth) = drop.place else {
            Issue.record("the drop should be a top-level gap, got \(drop.place)")
            return
        }
        #expect(depth == 0)
    }
}

/// A tab carried from another window lands inside the group or under the parent the target's line showed.
@MainActor
struct CrossWindowGroupLandingTests {
    private func window(_ manager: TabManager, x: CGFloat) -> BrowserWindowController {
        BrowserWindowController(tabManager: manager, frame: NSRect(x: x, y: 0, width: 900, height: 700))
    }

    private func makeTarget(_ space: UUID) throws -> (TabManager, BrowserWindowController, UUID, Tab, Tab, Tab) {
        let manager = TabManager(spaceID: space)
        let s2 = Tab(url: URL(string: "https://example.com/s2")!, title: "s2", spaceID: space)
        let s1 = Tab(url: URL(string: "https://example.com/s1")!, title: "s1", spaceID: space)
        let s3 = Tab(url: URL(string: "https://example.com/s3")!, title: "s3", spaceID: space)
        manager.adopt([s2, s1, s3], in: space)
        let group = try #require(manager.makeGroup(with: [s1], name: "Other Group"))
        return (manager, window(manager, x: 900), group, s2, s1, s3)
    }

    /// A tab dropped below the group's last tab at its tab level joins the group there.
    @Test func aTabFromAnotherWindowJoinsTheGroupAtItsLastTab() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let space = Library.shared.spaces[0].id
        let target = try makeTarget(space)
        let sourceManager = TabManager(spaceID: space)
        defer { target.0.invalidate(); sourceManager.invalidate() }
        defer { target.1.window?.close() }
        let source = window(sourceManager, x: 0)
        defer { source.window?.close() }
        let k = Tab(url: URL(string: "https://example.com/k")!, title: "k", spaceID: space)
        sourceManager.adopt([k], in: space)
        #expect(source.listMoveToWindow([k], controller: target.1, index: 2, group: target.2, parent: nil))
        let moved = try #require(target.0.tab(with: k.id))
        #expect(moved.groupID == target.2)
        #expect(target.0.tabs(inGroup: target.2).map(\.id) == [target.4.id, k.id])
    }

    /// A tab dropped under a tab inside the group nests there and joins the group.
    @Test func aTabFromAnotherWindowNestsUnderTheTabsParent() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let space = Library.shared.spaces[0].id
        let target = try makeTarget(space)
        let sourceManager = TabManager(spaceID: space)
        defer { target.0.invalidate(); sourceManager.invalidate() }
        defer { target.1.window?.close() }
        let source = window(sourceManager, x: 0)
        defer { source.window?.close() }
        let k = Tab(url: URL(string: "https://example.com/k")!, title: "k", spaceID: space)
        sourceManager.adopt([k], in: space)
        #expect(source.listMoveToWindow([k], controller: target.1, index: 2, group: target.2, parent: target.4.id))
        let moved = try #require(target.0.tab(with: k.id))
        #expect(moved.groupID == target.2)
        #expect(moved.parentID == target.4.id)
    }
}


/// A tab from another window can nest under one of a group's tabs by moving the pointer right, and a group from
/// another window pins at the line's own place.
@MainActor
struct CrossWindowNestedLandingTests {
    private static func table() -> GroupDragTable {
        var table = GroupDragTable()
        let one = table.group("One", open: true)
        table.tab("A", group: one)
        table.tab("B", group: one)
        table.tab("X")
        table.tab("Y")
        return table
    }


    private struct PinnedTree {
        let space: UUID
        let a, c, d, e, f, r1, r2: Bookmark
        let work, docs, reading: BookmarkFolder
    }

    private func makePinnedFixture() throws -> PinnedTree {
        let space = Library.shared.spaces[0].id
        func page(_ title: String) throws -> Bookmark {
            try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/" + title.lowercased())!,
                                                    title: title, to: space))
        }
        let a = try page("A"), c = try page("C"), d = try page("D"), e = try page("E"), f = try page("F")
        let r1 = try page("R1"), r2 = try page("R2")
        let work = try #require(Library.shared.addFolder(named: "Work", with: [a.id, e.id], in: space))
        let docs = try #require(Library.shared.addFolder(named: "Docs", with: [c.id], in: space, parent: .some(work.id)))
        _ = try #require(Library.shared.addFolder(named: "Old", with: [d.id], in: space, parent: .some(docs.id)))
        let reading = try #require(Library.shared.addFolder(named: "Reading", with: [r1.id, r2.id], in: space))
        Library.shared.setFolderOpen(work.id, true)
        Library.shared.setFolderOpen(docs.id, true)
        Library.shared.setFolderOpen(reading.id, false)
        if let eIndex = Library.shared.bookmarks(in: space).firstIndex(where: { $0.id == e.id }) {
            let underA = SidebarDrop(section: .bookmarks, index: eIndex, folder: work.id,
                                     place: .gap(above: .bookmark(a.id), below: .bookmark(e.id), depth: 1))
            Library.shared.movePinned(.folder(docs.id), to: underA, in: space)
        }
        return PinnedTree(space: space, a: a, c: c, d: d, e: e, f: f, r1: r1, r2: r2,
                          work: work, docs: docs, reading: reading)
    }

    @Test func aGroupFromAnotherWindowPinsAtTheLine() throws {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        let tree = try makePinnedFixture()
        let targetManager = TabManager(spaceID: tree.space)
        defer { targetManager.invalidate() }
        let target = BrowserWindowController(tabManager: targetManager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { target.window?.close() }
        // Same space and profile, different windows and stores: the group still crosses as a group.
        let seeded = tree.space
        let sourceManager = TabManager(spaceID: seeded)
        defer { sourceManager.invalidate() }
        let source = BrowserWindowController(tabManager: sourceManager, frame: NSRect(x: 900, y: 0, width: 900, height: 700))
        defer { source.window?.close() }
        let s1 = Tab(url: URL(string: "https://example.com/s1")!, title: "s1", spaceID: seeded)
        sourceManager.adopt([s1], in: seeded)
        let group = try #require(sourceManager.makeGroup(with: [s1], name: "Other Group"))
        let index = try #require(Library.shared.bookmarks(in: tree.space).firstIndex { $0.id == tree.c.id })
        let drop = SidebarDrop(section: .bookmarks, index: index, folder: tree.work.id,
                               place: .gap(above: .bookmark(tree.a.id), below: .folder(tree.docs.id), depth: 1))
        _ = target.takeGroup(group, from: source, to: drop, at: .zero)
        let folder = try #require(Library.shared.folders(in: tree.space).first { $0.name == "Other Group" })
        #expect(folder.parentID == tree.work.id)
        let order = Library.shared.bookmarks(in: tree.space).map(\.title)
        #expect(order == ["A", "s1", "C", "D", "E", "F", "R1", "R2"], "actual \(order)")
    }

    /// The real external hover below s1, with the pointer at the nested x, must resolve the nested place and draw
    /// the line at its step.
}

/// A tab or nested run from another window dropped below an open group's last tab. Its pointer x picks the group's
/// child seam or the root after its block, and the drag lands at exactly the drop the line showed.
@MainActor
struct CrossWindowNestedSeamTests {
    private func withLibrary(_ body: () throws -> Void) rethrows {
        let saved = Library.shared.snapshot
        defer { Library.shared.restore(saved) }
        try body()
    }

    private func window(_ manager: TabManager, x: CGFloat) -> BrowserWindowController {
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: x, y: 0, width: 900, height: 700))
        controller.window?.orderFront(nil)
        controller.sidebar.list.reload(animated: false)
        controller.sidebar.list.layoutSubtreeIfNeeded()
        return controller
    }

    private func gapBelow(_ name: String, x: CGFloat, in list: SidebarListView,
                          window: NSWindow) throws -> NSPoint {
        let frame = try #require(list.debugRows().first { $0.0 == name }?.1)
        return window.convertPoint(toScreen: NSPoint(x: x, y: window.frame.height - (frame.maxY - 2)))
    }

    /// Drags `title` to `point`, returns the target's resolved drop, then lets go there.
    private func drag(_ source: BrowserWindowController, title: String, to point: NSPoint,
                      over target: SidebarListView) -> SidebarDrop? {
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { finger.cancel() }
        #expect(source.sidebar.list.debugBeginDrag(title))
        guard let local = source.window?.convertPoint(fromScreen: point) else { return nil }
        finger.move(to: local)
        let drop = target.externalDropTarget
        finger.release(at: local)
        return drop
    }

    /// A nested run and an ordinary tab both follow the same absolute x rule. At the child indent the moved row joins
    /// the group at its end; at the root indent it stays after the group; one undo restores both windows.
    @Test func aCrossWindowRowBelowAnOpenGroupsLastTabUsesThePointerIndent() throws {
        for nested in [true, false] {
            for setIn in [true, false] {
                try withLibrary {
                    let sourceSpace = Library.shared.spaces[0].id
                    let targetSpace = Library.shared.addSpace(name: "Other seam target").id
                    let sourceManager = TabManager(spaceID: sourceSpace)
                    let targetManager = TabManager(spaceID: targetSpace)
                    defer { sourceManager.invalidate(); targetManager.invalidate() }
                    let sourceTabs: [Tab]
                    if nested {
                        sourceTabs = ["J", "T1", "T2", "X"].map { title in
                            Tab(url: URL(string: "https://example.com/external-seam/\(title)")!,
                                title: title, spaceID: sourceSpace)
                        }
                        sourceManager.adopt(sourceTabs, in: sourceSpace)
                        sourceManager.move(sourceTabs[1], to: 1, nesting: .under(sourceTabs[0].id))
                        sourceManager.move(sourceTabs[2], to: 2, nesting: .under(sourceTabs[1].id))
                    } else {
                        sourceTabs = ["K", "X"].map { title in
                            Tab(url: URL(string: "https://example.com/external-seam/\(title)")!,
                                title: title, spaceID: sourceSpace)
                        }
                        sourceManager.adopt(sourceTabs, in: sourceSpace)
                    }
                    sourceManager.select(sourceTabs.last!)

                    let targetTabs = ["Q1", "Q2", "V1", "Q3", "Q4", "Q5"].map { title in
                        Tab(url: URL(string: "https://example.com/external-seam/\(title)")!,
                            title: title, spaceID: targetSpace)
                    }
                    targetManager.adopt(targetTabs, in: targetSpace)
                    targetManager.move(targetTabs[2], to: 2, nesting: .under(targetTabs[1].id))
                    let group = try #require(targetManager.makeGroup(with: [targetTabs[3], targetTabs[4]],
                                                                     name: "New Group"))
                    targetManager.setGroupOpen(group, true)
                    targetManager.select(targetTabs[0])

                    let source = window(sourceManager, x: 0)
                    let target = window(targetManager, x: 950)
                    defer { source.window?.close(); target.window?.close() }
                    let sourceList = source.sidebar.list, targetList = target.sidebar.list
                    let sourceBefore = sourceManager.tabs(in: sourceSpace).map(\.id)
                    let targetBefore = targetManager.tabs(in: targetSpace).map(\.id)
                    let moved = nested ? [sourceTabs[0], sourceTabs[1], sourceTabs[2]] : [sourceTabs[0]]
                    let indent = SidebarListView.indent(depth: setIn ? 1 : 0) + 2
                    let point = try gapBelow("tab:Q4", x: indent, in: targetList,
                                             window: try #require(target.window))
                    let title = nested ? "tab:J" : "tab:K"
                    let drop = try #require(drag(source, title: title, to: point, over: targetList))

                    #expect(drop.group == (setIn ? group : nil), "nested=\(nested), setIn=\(setIn)")
                    #expect(drop.folder == nil)
                    #expect(drop.index == 5)
                    if case .gap(_, _, let depth) = drop.place { #expect(depth == (setIn ? 1 : 0)) }
                    #expect(targetManager.tabs(in: targetSpace).map(\.id) ==
                            Array(targetBefore.dropLast()) + moved.map(\.id) + [targetBefore.last!])
                    #expect(targetManager.tabs(inGroup: group).map(\.id) ==
                            [targetTabs[3].id, targetTabs[4].id] + (setIn ? moved.map(\.id) : []))
                    if nested {
                        #expect(targetManager.tab(with: sourceTabs[1].id)?.parentID == sourceTabs[0].id)
                        #expect(targetManager.tab(with: sourceTabs[2].id)?.parentID == sourceTabs[1].id)
                    }
                    if setIn { #expect(moved.allSatisfy { $0.groupID == group }) }
                    else { #expect(moved.allSatisfy { $0.groupID == nil }) }

                    target.sidebarUndo.undo()
                    #expect(sourceManager.tabs(in: sourceSpace).map(\.id) == sourceBefore)
                    if nested {
                        #expect(sourceTabs[2].parentID == sourceTabs[1].id)
                        #expect(sourceTabs[1].parentID == sourceTabs[0].id)
                    }
                    #expect(targetManager.tabs(in: targetSpace).map(\.id) == targetBefore)
                    #expect(targetManager.tabs(inGroup: group).map(\.id) ==
                            [targetTabs[3].id, targetTabs[4].id])
                }
            }
        }
    }

    @Test func anIncomingTabAtTheLastChildsIndentJoinsItsParentInsideTheGroup() throws {
        try withLibrary {
            let from = Library.shared.spaces[0].id
            let to = Library.shared.addSpace(name: "Nested target").id
            let sender = TabManager(spaceID: from), receiver = TabManager(spaceID: to)
            defer { sender.invalidate(); receiver.invalidate() }
            let incoming = Tab(url: URL(string: "https://example.com/incoming")!, title: "Incoming", spaceID: from)
            let stay = Tab(url: URL(string: "https://example.com/stay")!, title: "Stay", spaceID: from)
            sender.adopt([incoming, stay], in: from)
            sender.select(stay)
            let tabs = ["Parent", "Child", "After"].map {
                Tab(url: URL(string: "https://example.com/\($0)")!, title: $0, spaceID: to)
            }
            receiver.adopt(tabs, in: to)
            let group = try #require(receiver.makeGroup(with: [tabs[0], tabs[1]], name: "Target"))
            receiver.move(tabs[1], to: 1, nesting: .under(tabs[0].id), grouping: .into(group))
            receiver.setGroupOpen(group, true)
            receiver.select(tabs[2])
            let source = window(sender, x: 0), target = window(receiver, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let list = target.sidebar.list
            let point = try gapBelow("tab:Child", x: SidebarListView.indent(depth: 2) + 2,
                                     in: list, window: try #require(target.window))
            let drop = try #require(drag(source, title: "tab:Incoming", to: point, over: list))
            #expect(drop.group == group)
            #expect(drop.folder == tabs[0].id)
            #expect(receiver.tabs(inGroup: group).map(\.id) == [tabs[0].id, tabs[1].id, incoming.id])
            #expect(receiver.tab(with: incoming.id)?.parentID == tabs[0].id)
            target.sidebarUndo.undo()
            #expect(sender.tabs(in: from).map(\.id) == [incoming.id, stay.id])
            #expect(receiver.tabs(in: to).map(\.id) == tabs.map(\.id))
            #expect(tabs[1].parentID == tabs[0].id)
        }
    }

    @Test(arguments: [true, false])
    func anIncomingPinBelowTheLastPageOfAFolderUsesTheTargetIndent(setIn: Bool) throws {
        try withLibrary {
            let library = Library.shared
            let from = library.addSpace(name: "Pin source").id
            let to = library.addSpace(name: "Folder target").id
            let pin = try #require(library.addBookmark(url: URL(string: "https://example.com/pin")!,
                                                       title: "Incoming", to: from))
            let pages = try ["First", "Last", "After"].map {
                try #require(library.addBookmark(url: URL(string: "https://example.com/\($0)")!, title: $0, to: to))
            }
            let children = pages.prefix(2).map(\.id)
            let folder = try #require(library.addFolder(named: "Destination", with: children, in: to))
            library.setFolderOpen(folder.id, true)
            let sender = TabManager(spaceID: from), receiver = TabManager(spaceID: to)
            defer { sender.invalidate(); receiver.invalidate() }
            let source = window(sender, x: 0), target = window(receiver, x: 950)
            defer { source.window?.close(); target.window?.close() }
            let list = target.sidebar.list
            let point = try gapBelow("pin:Last", x: SidebarListView.indent(depth: setIn ? 1 : 0) + 2,
                                     in: list, window: try #require(target.window))
            let drop = try #require(drag(source, title: "pin:Incoming", to: point, over: list))
            #expect(drop.folder == (setIn ? folder.id : nil))
            #expect(library.folder(folder.id)?.bookmarkIDs == children + (setIn ? [pin.id] : []))
            #expect(library.bookmarks(in: to).map(\.id) == children + [pin.id, pages[2].id])
            #expect(library.bookmarks(in: from).isEmpty)
        }
    }

    /// A group from another window dropped below an open pinned folder's last page uses the pointer's absolute x.
    /// Root x becomes a sibling folder after Away; child x pins it inside Away. The drop, line and landing agree.
    @Test func aCrossWindowGroupBelowAnOpenPinnedFolderUsesThePointerIndent() throws {
        for setIn in [true, false] {
            try withLibrary {
                let space = Library.shared.addSpace(name: "Pinned seam target").id
                let sourceManager = TabManager(spaceID: space)
                let targetManager = TabManager(spaceID: space)
                defer { sourceManager.invalidate(); targetManager.invalidate() }
                let pages = try ["P1", "P2", "P3"].map { title in
                    try #require(Library.shared.addBookmark(
                        url: URL(string: "https://example.com/pinned-seam/\(title)")!, title: title, to: space))
                }
                let away = try #require(Library.shared.addFolder(named: "Away", with: pages.map(\.id), in: space))
                Library.shared.setFolderOpen(away.id, true)
                let sourceTabs = ["G1", "G2"].map { title in
                    Tab(url: URL(string: "https://example.com/pinned-seam/\(title)")!, title: title, spaceID: space)
                }
                sourceManager.adopt(sourceTabs, in: space)
                let group = try #require(sourceManager.makeGroup(with: sourceTabs, name: "Other Group"))

                let source = window(sourceManager, x: 0)
                let target = window(targetManager, x: 950)
                defer { source.window?.close(); target.window?.close() }
                let targetList = target.sidebar.list
                let point = try gapBelow("pin:P3", x: SidebarListView.indent(depth: setIn ? 1 : 0) + 2,
                                         in: targetList, window: try #require(target.window))
                let drop = try #require(drag(source, title: "group:Other Group", to: point, over: targetList))

                #expect(drop.section == .bookmarks)
                #expect(drop.folder == (setIn ? away.id : nil))
                #expect(drop.index == 3)
                if case .gap(_, _, let depth) = drop.place { #expect(depth == (setIn ? 1 : 0)) }
                let folder = try #require(Library.shared.folders(in: space).first { $0.name == "Other Group" })
                #expect(folder.parentID == (setIn ? away.id : nil))
                #expect(sourceManager.group(group) == nil)
            }
        }
    }
}


/// The pinned place transaction must keep each parent's existing order when a new folder lands inside one of its
/// descendants. The rank pass used to spread top-level folders up to the next top-level page, ignoring each folder's
/// own first page, so Work and Docs jumped past E.
@MainActor
struct PinnedRankTests {
    @Test func aGroupInsideOldKeepsDocsBeforeE() throws {
        let work = UUID(), docs = UUID(), old = UUID(), reading = UUID(), newFolder = UUID(), group = UUID()
        let a = UUID(), c = UUID(), d = UUID(), e = UUID(), f = UUID(), r1 = UUID(), s1 = UUID()
        var workFolder = BookmarkFolder(name: "Work", bookmarkIDs: [a, e])
        workFolder.id = work
        workFolder.rank = -0.5
        var docsFolder = BookmarkFolder(name: "Docs", bookmarkIDs: [c])
        docsFolder.id = docs
        docsFolder.parentID = work
        docsFolder.rank = 0.5
        var oldFolder = BookmarkFolder(name: "Old", bookmarkIDs: [d])
        oldFolder.id = old
        oldFolder.parentID = docs
        oldFolder.rank = 1.5
        oldFolder.isOpen = true
        var readingFolder = BookmarkFolder(name: "Reading", bookmarkIDs: [r1])
        readingFolder.id = reading
        readingFolder.rank = 4.5
        var emptyFolder = BookmarkFolder(name: "New Folder", bookmarkIDs: [])
        emptyFolder.id = newFolder
        emptyFolder.rank = -2
        var groupFolder = BookmarkFolder(name: "Other Group", bookmarkIDs: [s1])
        groupFolder.id = group
        let place = PinnedPlace(pages: [a, c, s1, d, e, f, r1],
                                folders: [workFolder, docsFolder, oldFolder, readingFolder, emptyFolder, groupFolder],
                                splits: [])
        let drop = SidebarDrop(section: .bookmarks, index: 2, folder: old,
                               place: .gap(above: .folder(old), below: .bookmark(d), depth: 3))
        let moved = try #require(place.moved(.folder(group), to: drop))
        let line = moved.line
        let underWork = line.children(of: work)
        let docsAt = try #require(underWork.firstIndex(of: .folder(docs)))
        let eAt = try #require(underWork.firstIndex(of: .bookmark(e)))
        #expect(docsAt < eAt, "Docs must stay before E; actual \(underWork)")
        let underOld = line.children(of: old)
        let groupAt = try #require(underOld.firstIndex(of: .folder(group)))
        let dAt = try #require(underOld.firstIndex(of: .bookmark(d)))
        #expect(groupAt < dAt, "the group lands above D inside Old; actual \(underOld)")
        #expect(moved.folders.first { $0.id == group }?.parentID == old)
        // The parents whose order did not change keep their stored places. Recomputing Work and Docs was the
        // change that drew E before Docs.
        #expect(moved.folders.first { $0.id == work }?.rank == -0.5,
                "Work's place changed; actual \(String(describing: moved.folders.first { $0.id == work }?.rank))")
        #expect(moved.folders.first { $0.id == docs }?.rank == 0.5,
                "Docs' place changed; actual \(String(describing: moved.folders.first { $0.id == docs }?.rank))")
    }

    /// A page moved from Work into Old re-ranks Work and Old, and leaves Reading and New Folder alone.
    @Test func aPageMoveKeepsUnrelatedParentsRanks() throws {
        let work = UUID(), docs = UUID(), old = UUID(), reading = UUID(), newFolder = UUID()
        let a = UUID(), c = UUID(), d = UUID(), e = UUID(), f = UUID(), r1 = UUID()
        var workFolder = BookmarkFolder(name: "Work", bookmarkIDs: [a, e]); workFolder.id = work; workFolder.rank = -0.5
        var docsFolder = BookmarkFolder(name: "Docs", bookmarkIDs: [c]); docsFolder.id = docs
        docsFolder.parentID = work; docsFolder.rank = 0.5
        var oldFolder = BookmarkFolder(name: "Old", bookmarkIDs: [d]); oldFolder.id = old
        oldFolder.parentID = docs; oldFolder.rank = 1.5; oldFolder.isOpen = true
        var readingFolder = BookmarkFolder(name: "Reading", bookmarkIDs: [r1]); readingFolder.id = reading
        readingFolder.rank = 4.5
        var emptyFolder = BookmarkFolder(name: "New Folder", bookmarkIDs: []); emptyFolder.id = newFolder
        emptyFolder.rank = -2
        let place = PinnedPlace(pages: [a, c, d, e, f, r1],
                                folders: [workFolder, docsFolder, oldFolder, readingFolder, emptyFolder],
                                splits: [])
        let drop = SidebarDrop(section: .bookmarks, index: Int.max, folder: old, place: .onto(.folder(old)))
        let moved = try #require(place.moved(.bookmark(e), to: drop))
        #expect(moved.folders.first { $0.id == reading }?.rank == 4.5)
        #expect(moved.folders.first { $0.id == newFolder }?.rank == -2)
        #expect(moved.folders.first { $0.id == old }?.bookmarkIDs.contains(e) == true)
    }
}
