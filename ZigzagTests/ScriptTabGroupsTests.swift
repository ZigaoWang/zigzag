import Foundation
import Testing
@testable import Zigzag

@MainActor
struct ScriptTabGroupsTests {
    private typealias Failure = ScriptTabGroups.Failure
    private var space: UUID { Library.shared.spaces[0].id }

    private func window(_ body: (TabManager, [Tab]) throws -> Void) rethrows {
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<5).map { Tab(url: URL(string: "https://example.invalid/\($0)"), spaceID: space) }
        manager.adopt(tabs, in: space)
        try body(manager, tabs)
    }

    @Test func equalNamesStayDistinctAndMovingASleepingTabKeepsItAsleep() throws {
        try window { manager, t in
            let first = try ScriptTabGroups.create([t[3], t[1]], name: " Research ", in: manager)
            let other = try ScriptTabGroups.create([t[2]], name: "Research", in: manager)
            #expect(first != other)
            #expect(manager.group(first)?.name == "Research")
            #expect(manager.tabs(inGroup: first).map(\.id) == [t[1].id, t[3].id])
            try ScriptTabGroups.rename(first, to: " Notes ", in: manager)
            #expect(manager.group(first)?.name == "Notes")
            #expect(manager.group(other)?.name == "Research")
            try ScriptTabGroups.setGroup(of: t[1], to: other, in: manager)
            #expect(manager.tabs(inGroup: first).map(\.id) == [t[3].id])
            #expect(manager.tabs(inGroup: other).map(\.id) == [t[2].id, t[1].id])
            try ScriptTabGroups.setGroup(of: t[1], to: nil, in: manager)
            #expect(t[1].groupID == nil)
            #expect(manager.tabs(in: space).count == t.count)
            #expect(t.allSatisfy { $0.webView == nil && !$0.isClosed })
        }
    }

    @Test func invalidRequestsLeaveOrderAndMembershipAlone() throws {
        try window { manager, t in
            let group = try ScriptTabGroups.create([t[0]], name: "A", in: manager)
            let other = Tab(url: nil, spaceID: UUID())
            manager.adopt([other], in: other.spaceID)
            let stale = Tab(id: t[2].id, url: nil, spaceID: space)
            #expect(throws: Failure.emptySelection) { try ScriptTabGroups.create([], name: "B", in: manager) }
            #expect(throws: Failure.invalidName) { try ScriptTabGroups.create(t, name: " \n", in: manager) }
            #expect(throws: Failure.invalidName) { try ScriptTabGroups.rename(group, to: "", in: manager) }
            #expect(throws: Failure.missingGroup) { try ScriptTabGroups.rename(UUID(), to: "B", in: manager) }
            #expect(throws: Failure.missingGroup) { try ScriptTabGroups.setGroup(of: t[0], to: UUID(), in: manager) }
            #expect(throws: Failure.missingTab) { try ScriptTabGroups.create([t[0], stale], name: "B", in: manager) }
            #expect(throws: Failure.differentSpace) { try ScriptTabGroups.create([t[0], other], name: "B", in: manager) }
            #expect(throws: Failure.differentSpace) { try ScriptTabGroups.setGroup(of: other, to: group, in: manager) }
            #expect(manager.tabs(in: space).map(\.id) == t.map(\.id))
            #expect(manager.groupIDs(in: space) == [t[0].id: group])
            #expect(manager.group(group)?.name == "A")
            #expect(other.groupID == nil)
        }
    }

    @Test func namingOnePageCannotMoveOtherPages() throws {
        try window { manager, t in
            t[2].parentID = t[1].id
            let split = TabManager.SplitPair(left: t[3].id, right: t[4].id)
            manager.restoreSplits([split])
            let pinned = Tab(url: nil, spaceID: space)
            manager.adoptBookmarkTab(pinned, bookmarkID: UUID())
            let group = try ScriptTabGroups.create([t[0]], name: "A", in: manager)
            for tab in [t[1], t[2], t[3], t[4], pinned] {
                #expect(throws: Failure.unsupportedTab) { try ScriptTabGroups.create([t[0], tab], name: "B", in: manager) }
                #expect(throws: Failure.unsupportedTab) { try ScriptTabGroups.setGroup(of: tab, to: group, in: manager) }
            }
            #expect(manager.tabs(in: space).map(\.id) == t.map(\.id))
            #expect(manager.groupIDs(in: space) == [t[0].id: group])
            #expect(t[2].parentID == t[1].id)
            #expect(manager.splits == [split])
            #expect(pinned.bookmarkID != nil)
        }
    }

    @Test func privateWindowsExposeNeitherTabsNorGroups() throws {
        let manager = TabManager(spaceID: space, isPrivate: true)
        defer { manager.invalidate() }
        let tab = Tab(url: nil, spaceID: space)
        manager.adopt([tab], in: space)
        let group = try #require(manager.makeGroup(with: [tab], name: "Private"))
        #expect(throws: Failure.missingTab) { try ScriptTabGroups.create([tab], name: "B", in: manager) }
        #expect(throws: Failure.missingTab) { try ScriptTabGroups.setGroup(of: tab, to: nil, in: manager) }
        #expect(throws: Failure.missingGroup) { try ScriptTabGroups.rename(group, to: "B", in: manager) }
        #expect(tab.groupID == group)
        #expect(manager.group(group)?.name == "Private")
    }
}
