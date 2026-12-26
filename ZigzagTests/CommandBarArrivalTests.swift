import AppKit
import Foundation
import Testing
@testable import Zigzag

/// The empty-window bar closes when a page arrives another way (Open in from Mini); a bar opened over a page stays.
/// Opened, how it stands on an address and what its rows say.
@MainActor struct CommandBarArrivalTests {
    private final class Host: CommandBarHost {
        let window: NSWindow? = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        let overlay = NSView(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        var tab: Tab?
        var tabs: TabManager?
        init() { window?.isReleasedWhenClosed = false; window?.contentView = overlay }
        var commandBarOverlay: NSView { overlay }
        var commandBarPageFrame: NSRect { overlay.bounds }
        func commandBarAnchor(asked: NSView?) -> NSView? { asked }
        var commandBarTabs: TabManager? { tabs }
        var commandBarProfile: Profile { tabs?.profile ?? Profiles.shared.default }
        var commandBarTab: Tab? { tab }
        var commandBarSpace: SpaceInfo? { nil }
        var commandBarIsPrivate: Bool { false }
        func commandBarWillShow() {}
        func commandBarRestoreFocus() {}
        func commandBarOpen(_ kind: CommandResult.Kind, modifiers: NSEvent.ModifierFlags, editing: Bool) -> Bool { true }
        func commandBarDidHide() {}
    }

    @Test func theEmptyWindowsBarGoesWhenAPageArrives() {
        let host = Host()
        let tab = Tab(url: URL(string: "https://example.com")!, spaceID: Library.shared.spaces[0].id)
        defer { tab.close() }
        let bar = CommandBarController(host: host)
        bar.show(mode: .newTab)
        #expect(bar.isForEmptyWindow)
        // Another space with no page.
        bar.pageArrived()
        #expect(bar.isVisible)
        host.tab = tab
        bar.pageArrived()
        #expect(!bar.isVisible)
    }

    @Test func aBarOpenedOverAPageStays() {
        let host = Host()
        let tab = Tab(url: URL(string: "https://example.com")!, spaceID: Library.shared.spaces[0].id)
        defer { tab.close() }
        host.tab = tab
        let bar = CommandBarController(host: host)
        // ⌘T and ⌘L over a page aren't the empty-window bar.
        bar.show(mode: .newTab)
        #expect(!bar.isForEmptyWindow)
        bar.pageArrived()
        #expect(bar.isVisible)
        bar.dismiss(restoringFocus: false)
        bar.show(mode: .editCurrent)
        bar.pageArrived()
        #expect(bar.isVisible)
        bar.dismiss(restoringFocus: false)
    }

    /// ⌘L edits one tab's address: the bar closes as another tab comes forward, or a space with no page, where Return
    /// would open it. ⌘T's stays, with what was typed (#1057).
    @Test func anotherTabClosesTheBarEditingAnAddress() {
        let tabs = (0..<2).map { Tab(url: URL(string: "https://example.com/\($0)")!, spaceID: Library.shared.spaces[0].id) }
        defer { tabs.forEach { $0.close() } }
        let host = Host()
        let bar = CommandBarController(host: host)
        bar.debugFetcher.debugAnswer = { _ in [] }
        defer { bar.dismiss(restoringFocus: false) }
        // To another tab, to a space with no page, and from one.
        for (from, to) in [(tabs[0], tabs[1]), (tabs[0], nil), (nil, tabs[1])] as [(Tab?, Tab?)] {
            host.tab = from
            bar.show(mode: .editCurrent)
            bar.pageArrived()
            #expect(bar.isVisible)
            host.tab = to
            bar.pageArrived()
            #expect(!bar.isVisible)
        }
        host.tab = tabs[0]
        bar.show(mode: .newTab)
        bar.debugType("planning")
        host.tab = tabs[1]
        bar.pageArrived()
        #expect(bar.isVisible && bar.debugState["typed"] as? String == "planning")
    }

    /// The same in a window, going to the other tab as the sidebar and ⌘2 do, and to an empty space as ⌃2 does.
    @Test func aWindowsBarEditingAnAddressGoesWithItsTab() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id, empty = Library.shared.addSpace(name: "Empty").id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = ["A", "B"].map { Tab(url: nil, title: $0, spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.openLocation(nil)
        manager.select(tabs[0])
        #expect(controller.commandBar.isVisible && controller.commandBar.mode == .editCurrent)
        manager.select(tabs[1])
        #expect(!controller.commandBar.isVisible)
        controller.openLocation(nil)
        #expect(controller.commandBar.isVisible)
        manager.switchToSpace(empty)
        #expect(manager.selectedTab == nil && !controller.commandBar.isVisible)
        manager.switchToSpace(space)
        controller.newTab(nil)
        manager.select(tabs[0])
        #expect(controller.commandBar.isVisible)
    }

    /// A split pane's address opens at its own size, in its strip's light or dark, never past its pane.
    @Test func aPanesAddressOpensInItsStrip() throws {
        let host = Host()
        let tab = Tab(url: URL(string: "https://example.com/a/long/address/that/needs/room")!, spaceID: Library.shared.spaces[0].id)
        defer { tab.close() }
        host.tab = tab
        let strip = PaneHeaderView(frame: NSRect(x: 0, y: 0, width: 420, height: PaneHeaderView.height))
        strip.appearance = NSAppearance(named: .darkAqua)
        host.overlay.addSubview(strip)
        strip.address.text = "example.com"
        strip.layoutSubtreeIfNeeded()
        let bar = CommandBarController(host: host)
        bar.show(mode: .editCurrent, anchor: strip.address)
        let panel = bar.panelView
        #expect(panel.frame.height == strip.address.frame.height)
        #expect(panel.frame.minX >= strip.addressRoom.lowerBound && panel.frame.maxX <= strip.addressRoom.upperBound)
        #expect(panel.effectiveAppearance.isDark)
        bar.dismiss(restoringFocus: false)
    }

    /// Over an address the bar stands on it edge to edge, in its corners until there are suggestions; with them, the
    /// address is out of sight behind its rounder ones, and back once the bar goes (#1057).
    @Test func nothingOfTheAddressShowsRoundTheBar() {
        let host = Host()
        let tab = Tab(url: URL(string: "https://example.com")!, spaceID: Library.shared.spaces[0].id)
        defer { tab.close() }
        host.tab = tab
        let field = AddressView(frame: NSRect(x: Tokens.Sidebar.edge, y: Tokens.Sidebar.addressTop,
                                              width: Tokens.Metric.sidebarWidth - Tokens.Sidebar.edge * 2, height: Tokens.Sidebar.addressHeight))
        let pill = PaneAddressView(frame: NSRect(x: 300, y: Tokens.Sidebar.addressTop, width: 400, height: Tokens.Pane.addressHeight))
        [field, pill].forEach(host.overlay.addSubview)
        let bar = CommandBarController(host: host)
        bar.debugFetcher.debugAnswer = { _ in [] }
        for address in [field, pill] as [NSView] {
            bar.show(mode: .editCurrent, anchor: address)
            let panel = bar.panelView
            panel.layoutSubtreeIfNeeded()
            #expect(panel.frame.minX == address.frame.minX && panel.frame.maxX >= address.frame.maxX)
            #expect(bar.debugFieldPlaces.radius == address.layer?.cornerRadius && address.alphaValue == 1)
            bar.debugType("planning")
            panel.layoutSubtreeIfNeeded()
            #expect(panel.frame.minX == address.frame.minX && address.alphaValue == 0)
            bar.dismiss(restoringFocus: false)
            #expect(address.alphaValue == 1)
        }
    }

    /// Among other results an open tab says Switch to Tab without being chosen, so it's told apart from a page to
    /// open; the key is the chosen row's alone. With nothing typed they're all open tabs, and only the chosen one
    /// says it; so too in New Split View, which brings the tab beside the page (#1057).
    @Test func anOpenTabSaysSoAmongOtherResults() {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tabs = (0..<3).map { Tab(url: URL(string: "https://example.com/quillwort/\($0)")!, title: "Quillwort \($0)", spaceID: space) }
        defer { tabs.forEach { $0.close() }; manager.invalidate() }
        manager.adopt(tabs, in: space)
        let host = Host()
        host.tabs = manager
        let bar = CommandBarController(host: host)
        bar.debugFetcher.debugAnswer = { _ in [] }
        defer { bar.dismiss(restoringFocus: false) }
        let action = CommandResult(kind: .switchTo(UUID()), title: "", detail: "").actionLabel
        func rows() -> [CommandRowView] {
            bar.panelView.layoutSubtreeIfNeeded()
            // The panel keeps its content one level down, in its surface.
            return bar.panelView.subviews.flatMap(\.subviews).compactMap { $0 as? CommandRowView }
        }
        func saysSo() -> [Bool] { rows().map { $0.subviews.contains { ($0 as? Label)?.stringValue == action && !$0.isHidden } } }
        func showsKey() -> [Bool] { rows().map { $0.subviews.contains { $0 is KeyCap && !$0.isHidden } } }
        bar.show(mode: .newTab)
        #expect(saysSo() == [true, false, false] && showsKey() == [true, false, false])
        bar.debugType("quillwort")
        #expect(saysSo() == [false, true, true, true] && showsKey() == [true, false, false, false])
        bar.step(1)
        #expect(saysSo() == [false, true, true, true] && showsKey() == [false, true, false, false])
        bar.show(mode: .split)
        bar.debugType("quillwort")
        #expect(saysSo() == [false, false, false, false] && showsKey() == [true, false, false, false])
    }

    @Test func narrowSplitKeepsTheDestinationVisible() {
        let row = CommandRowView(frame: NSRect(x: 0, y: 0, width: 208, height: Tokens.Metric.commandBarRowHeight))
        let result = CommandResult(kind: .switchTo(UUID()), title: "Planning", detail: "example.com")
        row.inNarrowPane = true
        row.configure(result, inSplit: true)
        let labels = row.subviews.compactMap { $0 as? Label }
        let key = row.subviews.first { $0 is KeyCap }
        for selected in [false, true] {
            row.isSelected = selected
            row.layoutSubtreeIfNeeded()
            #expect(labels[0].frame.maxY <= labels[1].frame.minY)
            #expect(!labels[1].isHidden && labels[2].isHidden && key?.isHidden == true)
        }
        row.frame.size.width = Tokens.Metric.commandBarWidth
        row.inNarrowPane = false
        row.layoutSubtreeIfNeeded()
        #expect(!labels[2].isHidden && key?.isHidden == false)
        #expect(labels[2].stringValue == String(localized: "Open in Split View"))
        row.configure(result)
        #expect(labels[2].stringValue == result.actionLabel)
    }

    /// A long title takes the room a short address leaves, the address still whole; a long address leaves the title its
    /// share (#1057).
    @Test func aLongTitleTakesTheRoomAShortAddressLeaves() {
        func labels(address: String) -> (title: Label, address: Label) {
            let row = CommandRowView(frame: NSRect(x: 0, y: 0, width: Tokens.Metric.commandBarWidth, height: Tokens.Metric.commandBarRowHeight))
            row.configure(CommandResult(kind: .history(URL(string: "https://example.com")!), title: String(repeating: "Planning ", count: 20), detail: address))
            row.layoutSubtreeIfNeeded()
            let labels = row.subviews.compactMap { $0 as? Label }
            return (labels[0], labels[1])
        }
        let short = labels(address: "example.com"), long = labels(address: "example.com/" + String(repeating: "planning/", count: 20))
        #expect(short.title.frame.width > long.title.frame.width)
        #expect(abs(short.address.frame.width - short.address.textWidth) <= 0.5, "whole, with nothing left over")
        #expect(long.title.frame.width > long.address.frame.width && long.address.frame.width > 0)
    }
}
