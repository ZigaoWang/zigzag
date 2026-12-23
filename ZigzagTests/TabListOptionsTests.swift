import AppKit
import Testing
@testable import Zigzag

/// Tabs label and New Tab row (#1030).
@MainActor
@Suite(.serialized)
struct TabListOptionsTests {
    private static let noRow = [TabListOptions.newTabKey: false], noLabel = [TabListOptions.labelKey: false]

    /// A window with a pinned page and `count` tabs.
    private func inWindow(tabs count: Int = 2, _ body: (BrowserWindowController, SidebarListView, [Tab]) throws -> Void) throws {
        try AddressOptionsTests.with(["addressBarPlace": "off"]) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let space = Library.shared.addSpace(name: "Options").id
            _ = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/kept")!, title: "Kept", to: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            manager.adopt((0..<count).map { Tab(url: URL(string: "https://example.com/\($0)")!, title: "\($0)", spaceID: space) }, in: space)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
            defer { controller.window?.close() }
            let list = controller.sidebar.list
            settle(list)
            try body(controller, list, manager.currentTabs)
        }
    }

    private func settle(_ list: SidebarListView) {
        list.reload(animated: false)
        list.layoutSubtreeIfNeeded()
    }

    private func heading(_ list: SidebarListView) throws -> SeparatorRowView {
        let row = try #require(list.subviews.compactMap { $0 as? SeparatorRowView }.first { !$0.isHidden })
        row.layoutSubtreeIfNeeded()
        return row
    }

    private func line(_ row: SeparatorRowView) throws -> ColorView { try #require(row.subviews.compactMap { $0 as? ColorView }.first) }

    // MARK: New Tab row

    @Test func theNewTabRowGoesAndComesBackAtOnce() throws {
        try inWindow { controller, list, tabs in
            #expect(list.debugItems.contains(.newTab))
            AddressOptionsTests.with(Self.noRow) {
                #expect(!list.debugItems.contains(.newTab))
                #expect(list.debugItems.suffix(2) == tabs.map { .tab($0.id) })
            }
            #expect(list.debugItems.contains(.newTab))
        }
    }

    @Test func aSpaceWithNoTabsKeepsItsNewTabRow() throws {
        try inWindow(tabs: 0) { controller, list, _ in
            try AddressOptionsTests.with(Self.noRow) {
                #expect(list.debugItems.contains(.newTab))
                let tab = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: controller.tabManager.currentSpaceID)
                settle(list)
                #expect(!list.debugItems.contains(.newTab))
                controller.tabManager.close(tab)
                settle(list)
                #expect(list.debugItems.contains(.newTab))
            }
        }
    }

    @Test func aTabDropsUnderTheLineWithoutTheRow() throws {
        try inWindow { controller, list, tabs in
            try AddressOptionsTests.with(Self.noRow) {
                settle(list)
                let window = try #require(controller.window)
                let first = try #require(list.row(for: tabs[0])).frame
                // Just inside the first tab's top edge: above it.
                let top = window.convertPoint(toScreen: list.convert(NSPoint(x: first.midX, y: first.minY + 1), to: nil))
                let drop = try #require(list.externalHover(at: top))
                #expect(drop.section == .tabs && drop.index == 0)
                #expect(list.dropTarget(at: top, allowsPinned: false).index == 0)
                list.externalHover(at: nil)
                // The pinned page let go there from this window lands the same.
                let pinned = try #require(list.debugItems.first { if case .bookmark = $0 { true } else { false } })
                #expect(list.debugDrop(at: NSPoint(x: first.midX, y: first.minY + 1), carrying: pinned).hasPrefix("section=tabs index=0"))
            }
        }
    }

    // MARK: Tabs label

    @Test func aHairlineTakesTheLabelsPlace() throws {
        try inWindow { _, list, tabs in
            let row = try heading(list), line = try line(row)
            let label = try #require(row.subviews.compactMap { $0 as? Label }.first)
            #expect(!label.isHidden && line.isHidden)
            let below = try #require(list.row(for: tabs[0])).frame
            try AddressOptionsTests.with(Self.noLabel) {
                settle(list)
                row.layoutSubtreeIfNeeded()
                #expect(label.isHidden && !line.isHidden)
                #expect(line.frame.minX == SidebarRowView.inset && row.bounds.width - line.frame.maxX == SidebarRowView.inset)
                #expect(line.frame.height <= 1 && row.bounds.contains(line.frame))
                let now = try #require(list.row(for: tabs[0])).frame
                #expect(now == below, "nothing moves")
                #expect(!SeparatorRowView(frame: .zero).showsLabel, "a row made after starts so too")
            }
            #expect(!label.isHidden && line.isHidden)
        }
    }

    @Test func clearShowsAtTheHairlinesEnd() throws {
        try inWindow { _, list, _ in
            try AddressOptionsTests.with(Self.noLabel) {
                settle(list)
                let row = try heading(list), line = try line(row)
                list.debugHover(true)
                row.layoutSubtreeIfNeeded()
                #expect(!row.clearButton.isHidden)
                #expect(line.frame.maxX <= row.clearButton.frame.minX && line.frame.width > 20)
                #expect(abs(line.frame.midY - row.clearButton.frame.midY) <= 1)
                list.debugHover(false)
                row.layoutSubtreeIfNeeded()
                #expect(row.bounds.width - line.frame.maxX == SidebarRowView.inset)
            }
        }
    }

    @Test func theChoicesTravelAndStartOn() {
        #expect(TabListOptions.showsLabel && TabListOptions.showsNewTabRow)
        for key in [TabListOptions.labelKey, TabListOptions.newTabKey] {
            #expect(ZigzagBackup.settingKeys.contains(key) && SyncPreferences.owner(key).carried, "\(key)")
        }
    }
}
