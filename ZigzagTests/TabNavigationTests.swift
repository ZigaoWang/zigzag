import AppKit
import Foundation
import Testing
@testable import Zigzag

/// ⌥⌘↑/↓, ⇧⌘[/] and ⌃Tab in sidebar order (#403): the next row down the sidebar as it shows, wrapping, a split one
/// stop, folded rows skipped, never another space.
@MainActor struct TabNavigationTests {
    private func inWindow(_ titles: [String], _ body: (BrowserWindowController, [Tab], UUID) throws -> Void) rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        // Two spaces to go between, whatever spaces a suite before this one left.
        if Library.shared.yourSpaces.count < 2 { _ = Library.shared.addSpace(name: "Other") }
        let space = Library.shared.yourSpaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = titles.enumerated().map { i, title in Tab(url: URL(string: "https://example.com/nav/\(i)")!, title: title, spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        try body(controller, tabs, space)
    }

    private func next(_ controller: BrowserWindowController) {
        controller.sidebar.list.reload(animated: false)
        controller.selectNextTab(nil)
    }

    private func previous(_ controller: BrowserWindowController) {
        controller.sidebar.list.reload(animated: false)
        controller.selectPreviousTab(nil)
    }

    @Test func goesDownTheSidebarAndWraps() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs, _ in
            let manager = controller.tabManager
            next(controller)
            #expect(manager.selectedTab === tabs[1])
            next(controller)
            #expect(manager.selectedTab === tabs[2])
            next(controller)
            #expect(manager.selectedTab === tabs[0])
            previous(controller)
            #expect(manager.selectedTab === tabs[2])
        }
    }

    /// Duplicate Tab in a row's menu: the copy goes under that row, in its group or out of the one you're in.
    @Test func aCopyGoesBesideItsOwnRow() throws {
        let place = TabManager.newTabPlace
        TabManager.newTabPlace = .next
        defer { TabManager.newTabPlace = place }
        try inWindow(["A", "B", "C", "D"]) { controller, tabs, space in
            let manager = controller.tabManager
            @MainActor func titles() -> [String] { manager.tabs(in: space).map { $0.displayTitle } }
            let group = try #require(manager.makeGroup(with: [tabs[0], tabs[1]], name: "Group"))
            manager.select(tabs[0])
            controller.duplicate(tabs[3])
            #expect(titles() == ["A", "B", "C", "D", "D"])
            #expect(manager.tabs(in: space).map(\.groupID) == [group, group, nil, nil, nil])
            #expect(manager.selectedTab === manager.tabs(in: space).last)
            // From outside the group, a copy of one in it stays in it.
            controller.duplicate(tabs[1])
            #expect(titles() == ["A", "B", "B", "C", "D", "D"])
            #expect(manager.tabs(in: space)[2].groupID == group)
            TabManager.newTabPlace = .top
            controller.duplicate(tabs[2])
            #expect(titles().first == "C")
        }
    }

    /// Duplicating a pinned page makes a normal tab where a new tab opens, by each new-tab placement.
    @Test func aDuplicateOfAPinnedPageOpensWhereANewTabDoes() throws {
        let saved = TabManager.newTabPlace
        defer { TabManager.newTabPlace = saved }
        for (place, expectedIndex) in [(TabManager.NewTabPlace.top, 0), (.next, 1), (.bottom, 2)] {
            TabManager.newTabPlace = place
            try inWindow(["A", "B", "C"]) { controller, tabs, space in
                let manager = controller.tabManager
                manager.select(tabs[1])
                manager.bookmarkTab(tabs[0], in: space)
                let pin = try #require(tabs[0].bookmarkID.flatMap(manager.bookmarkTab(for:)))
                let before = Set(manager.tabs(in: space).map(\.id))
                controller.duplicate(pin)
                let after = manager.tabs(in: space)
                let copies = after.filter { !before.contains($0.id) }
                #expect(copies.count == 1, "\(place)")
                let copy = try #require(copies.first)
                #expect(copy.bookmarkID == nil && manager.selectedTab === copy, "\(place)")
                #expect(after.firstIndex { $0 === copy } == expectedIndex, "\(place)")
            }
        }
    }

    /// An extension's own page has a copy with its address, never an empty tab.
    @Test func aCopyOfAnExtensionsPageHasItsAddress() async throws {
        let work = try ExtensionFolderTests.Workspace(["action": [String: String]()], files: ["options.html": "<title>Options</title>"])
        defer { work.cleanUp() }
        let profile = await work.addProfile()
        try #require(await ExtensionStore.loadUnpacked(work.package, in: profile) != nil)
        let url = try #require(ExtensionOrigin.baseURL(for: work.id)).appending(path: "options.html")
        try inWindow(["A"]) { controller, _, _ in
            let manager = controller.tabManager, space = Library.shared.addSpace(name: "Options", profile: profile.id).id
            manager.switchToSpace(space)
            let page = Tab(url: url, title: "Options", spaceID: space, interactionState: Data("state".utf8))
            manager.adopt([page], in: space)
            try #require(Tab.isExtensionPage(page.url))
            controller.duplicate(page)
            let copy = try #require(manager.selectedTab)
            #expect(copy !== page && copy.url == page.url)
        }
    }

    @Test func plainVimKeysRequireTheVisibleModeAndExpireOnEscape() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs, _ in
            let window = try #require(controller.window)
            controller.sidebar.list.reload(animated: false)
            #expect(!(window.firstResponder is VimNavigationView))
            controller.toggleVimNavigation(nil)
            let mode = try #require(window.firstResponder as? VimNavigationView)
            func key(_ text: String, _ time: TimeInterval, shift: Bool = false) throws {
                let press = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? .shift : [],
                    timestamp: time, windowNumber: window.windowNumber, context: nil, characters: text,
                    charactersIgnoringModifiers: text, isARepeat: false, keyCode: text == "esc" ? 53 : 0))
                mode.keyDown(with: press)
            }
            try key("j", 1)
            #expect(controller.selectedTab === tabs[1])
            try key("g", 2)
            try key("t", 4)
            #expect(controller.selectedTab === tabs[1])
            try key("g", 5)
            try key("t", 5.2)
            #expect(controller.selectedTab === tabs[2])
            try key("g", 6)
            try key("T", 6.2, shift: true)
            #expect(controller.selectedTab === tabs[1])
            try key("esc", 7)
            #expect(mode.superview == nil)
            #expect(window.firstResponder !== mode)
            try key("j", 8)
            #expect(controller.selectedTab === tabs[1])
        }
    }

    /// Settings › Tabs › Vim keys: ⌃J and ⌃K go down and up the sidebar, ⌃H and ⌃L through the spaces; off, the keys
    /// are nobody's. With the command bar open, ⌃J and ⌃K are its list's and the tab stays.
    @Test func vimKeysGoThroughTabsAndSpacesWhenOn() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: VimKeys.key)
        defer { defaults.set(saved, forKey: VimKeys.key) }
        try inWindow(["A", "B", "C"]) { controller, tabs, space in
            let manager = controller.tabManager
            let window = try #require(controller.window)
            func control(_ key: String, _ mods: NSEvent.ModifierFlags = .control) throws -> NSEvent {
                try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0,
                                               windowNumber: window.windowNumber, context: nil, characters: key,
                                               charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0))
            }
            controller.sidebar.list.reload(animated: false)
            VimKeys.isOn = false
            #expect(VimKeys.move(for: try control("j")) == nil)
            VimKeys.isOn = true
            #expect(VimKeys.move(for: try control("j", [.control, .command])) == nil)
            #expect(VimKeys.move(for: try control("x")) == nil)
            #expect(window.performKeyEquivalent(with: try control("j")))
            #expect(manager.selectedTab === tabs[1])
            #expect(window.performKeyEquivalent(with: try control("k")))
            #expect(manager.selectedTab === tabs[0])
            #expect(window.performKeyEquivalent(with: try control("l")))
            #expect(manager.currentSpaceID != space)
            #expect(window.performKeyEquivalent(with: try control("h")))
            #expect(manager.currentSpaceID == space)
            // Kept from anything else in Settings › Shortcuts while on, like ⌃1–9.
            let controlJ = Shortcuts.Combo(key: "j", modifiers: NSEvent.ModifierFlags.control.rawValue)
            #expect(Shortcuts.reserved(controlJ, in: NSMenu()) == VimKeys.title)
            VimKeys.isOn = false
            #expect(Shortcuts.reserved(controlJ, in: NSMenu()) == nil)
            VimKeys.isOn = true
            controller.commandBar.show(mode: .newTab)
            controller.commandBar.debugType("nav")
            let rows = try #require(controller.commandBar.debugState["rows"] as? [[String: Any]])
            try #require(rows.count > 1)
            let first = try #require(controller.commandBar.debugState["selected"] as? Int)
            #expect(window.performKeyEquivalent(with: try control("j")))
            #expect(controller.commandBar.debugState["selected"] as? Int == (first + 1) % rows.count)
            #expect(window.performKeyEquivalent(with: try control("k")))
            #expect(controller.commandBar.debugState["selected"] as? Int == first)
            #expect(manager.selectedTab === tabs[0])
            #expect(!controller.handleVimKey(.previousSpace))
            #expect(manager.currentSpaceID == space)
            controller.commandBar.dismiss()
        }
    }

    /// A Vim key you gave a menu item in Settings › Shortcuts stays that item's; the other three are still Vim's.
    @Test func vimKeysLeaveAKeyYouGaveAMenuItem() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: VimKeys.key)
        defer { defaults.set(saved, forKey: VimKeys.key) }
        VimKeys.isOn = true
        let menu = NSMenu()
        let sub = NSMenu()
        let yours = NSMenuItem(title: "Yours", action: #selector(NSText.selectAll(_:)), keyEquivalent: "j")
        yours.keyEquivalentModifierMask = .control
        sub.addItem(yours)
        menu.addItem(withTitle: "Edit", action: nil, keyEquivalent: "").submenu = sub
        func control(_ key: String) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0, windowNumber: 0,
                                           context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0))
        }
        #expect(VimKeys.move(for: try control("j"), menu: menu) == nil)
        #expect(VimKeys.move(for: try control("k"), menu: menu) == .previousTab)
        let controlJ = Shortcuts.Combo(key: "j", modifiers: NSEvent.ModifierFlags.control.rawValue)
        #expect(Shortcuts.reserved(controlJ, in: menu) == nil)
        yours.keyEquivalent = ""
        #expect(VimKeys.move(for: try control("j"), menu: menu) == .nextTab)
        #expect(Shortcuts.reserved(controlJ, in: menu) == VimKeys.title)
    }

    /// ⌃J and ⌃K given to Next Tab and Previous Tab in Settings › Shortcuts still step the command bar's list while
    /// it's open, and the tab stays; given to anything else, they stay that item's.
    @Test func vimKeysGivenToNextTabStillStepTheCommandBar() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: VimKeys.key)
        defer { defaults.set(saved, forKey: VimKeys.key) }
        VimKeys.isOn = true
        let menu = NSMenu()
        let sub = NSMenu()
        let next = NSMenuItem(title: "Next Tab", action: #selector(BrowserWindowController.selectNextTab(_:)), keyEquivalent: "j")
        next.keyEquivalentModifierMask = .control
        let other = NSMenuItem(title: "Yours", action: #selector(NSText.selectAll(_:)), keyEquivalent: "k")
        other.keyEquivalentModifierMask = .control
        sub.addItem(next)
        sub.addItem(other)
        menu.addItem(withTitle: "View", action: nil, keyEquivalent: "").submenu = sub
        func control(_ key: String, in window: NSWindow? = nil) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0,
                                           windowNumber: window?.windowNumber ?? 0, context: nil, characters: key,
                                           charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0))
        }
        #expect(VimKeys.move(for: try control("j"), menu: menu) == nil)
        #expect(VimKeys.listMove(for: try control("j"), menu: menu) == .nextTab)
        #expect(VimKeys.listMove(for: try control("k"), menu: menu) == nil)
        #expect(VimKeys.listMove(for: try control("l"), menu: menu) == nil)
        other.keyEquivalent = ""
        #expect(VimKeys.listMove(for: try control("k"), menu: menu) == .previousTab)
        VimKeys.isOn = false
        #expect(VimKeys.listMove(for: try control("j"), menu: menu) == nil)
        VimKeys.isOn = true

        // Through the window, with the menu bar's own Next Tab on ⌃J.
        let item = try #require(Shortcuts.item(for: #selector(BrowserWindowController.selectNextTab(_:))))
        let was = (item.keyEquivalent, item.keyEquivalentModifierMask)
        defer { (item.keyEquivalent, item.keyEquivalentModifierMask) = was }
        item.keyEquivalent = "j"
        item.keyEquivalentModifierMask = .control
        try inWindow(["A", "B", "C"]) { controller, tabs, _ in
            let window = try #require(controller.window)
            controller.sidebar.list.reload(animated: false)
            controller.commandBar.show(mode: .newTab)
            controller.commandBar.debugType("nav")
            let rows = try #require(controller.commandBar.debugState["rows"] as? [[String: Any]])
            try #require(rows.count > 1)
            let first = try #require(controller.commandBar.debugState["selected"] as? Int)
            #expect(window.performKeyEquivalent(with: try control("j", in: window)))
            #expect(controller.commandBar.debugState["selected"] as? Int == (first + 1) % rows.count)
            #expect(controller.tabManager.selectedTab === tabs[0])
            controller.commandBar.dismiss()
        }
    }

    /// ⌃J as a window gets it, with Vim keys on and the menu bar's own Next Tab on ⌃J: it steps the open bar's list
    /// down one row, and the tab stays.
    private func controlJSteps(_ bar: CommandBarController, in window: NSWindow, of controller: BrowserWindowController, _ tabs: [Tab]) throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: VimKeys.key)
        defer { defaults.set(saved, forKey: VimKeys.key) }
        VimKeys.isOn = true
        let item = try #require(Shortcuts.item(for: #selector(BrowserWindowController.selectNextTab(_:))))
        let was = (item.keyEquivalent, item.keyEquivalentModifierMask)
        defer { (item.keyEquivalent, item.keyEquivalentModifierMask) = was }
        item.keyEquivalent = "j"
        item.keyEquivalentModifierMask = .control
        func control(_ key: String) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .control, timestamp: 0,
                                           windowNumber: window.windowNumber, context: nil, characters: key,
                                           charactersIgnoringModifiers: key, isARepeat: false, keyCode: 0))
        }
        #expect(bar.isVisible)
        // Rows for any bar, also one that lists another window's tabs: pinned pages in the first space.
        for i in 0..<2 {
            try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/nav/pin/\(i)")!, title: "Nav \(i)", to: Library.shared.spaces[0].id))
        }
        bar.debugType("nav")
        let rows = try #require(bar.debugState["rows"] as? [[String: Any]])
        try #require(rows.count > 1)
        let first = try #require(bar.debugState["selected"] as? Int)
        #expect(window.performKeyEquivalent(with: try control("j")))
        #expect(bar.debugState["selected"] as? Int == (first + 1) % rows.count)
        // ⌃L isn't the list's: the bar leaves it.
        _ = window.performKeyEquivalent(with: try control("l"))
        #expect(bar.debugState["selected"] as? Int == (first + 1) % rows.count)
        #expect(controller.tabManager.selectedTab === tabs[0])
        // Closed, the bar takes nothing.
        bar.dismiss(restoringFocus: false)
        #expect(!bar.handleVimKey(try control("j")))
    }

    /// Zigzag Mini's command bar: ⌃J and ⌃K step its list, as in a browser window.
    @Test func vimKeysStepZigzagMinisCommandBar() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs, _ in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tabs[0], in: controller)
            defer { mini.window?.close() }
            let window = try #require(mini.window)
            mini.debugBar("")
            try controlJSteps(mini.debugCommandBar, in: window, of: controller, tabs)
        }
    }

    /// Quick Open's command bar (⌃⌘N): ⌃J and ⌃K step its list.
    @Test func vimKeysStepQuickOpensCommandBar() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs, _ in
            try #require(!MiniQuickOpen.isShown)
            MiniQuickOpen.toggle()
            defer { if MiniQuickOpen.isShown { MiniQuickOpen.toggle() } }
            let quickOpen = try #require(MiniQuickOpen.current)
            let window = try #require(quickOpen.window)
            try controlJSteps(quickOpen.debugBar, in: window, of: controller, tabs)
        }
    }

    /// New Tab's bar in the edge sidebar's panel: ⌃J and ⌃K step its list.
    @Test func vimKeysStepTheEdgePanelsCommandBar() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs, _ in
            EdgeSidebar.debugHoldsOpen = true
            EdgeSidebar.debugPointer = NSPoint(x: -100_000, y: -100_000)
            defer {
                EdgeSidebar.shared.hide(animated: false)
                EdgeSidebar.debugHoldsOpen = false
                EdgeSidebar.debugPointer = nil
            }
            let visible = NSRect(x: 0, y: 0, width: 1440, height: 875)
            EdgeSidebar.shared.show(on: .init(frame: visible, visibleFrame: visible), for: controller)
            let panel = try #require(NSApp.windows.first { $0.contentView is EdgeSidebarHost })
            EdgeSidebar.shared.showNewTabBar()
            try controlJSteps(try #require(EdgeSidebar.shared.newTabBar), in: panel, of: controller, tabs)
        }
    }

    /// The order is the sidebar's, not the order the tabs were last used in.
    @Test func ignoresRecentUse() throws {
        try inWindow(["A", "B", "C", "D"]) { controller, tabs, _ in
            let manager = controller.tabManager
            manager.select(tabs[3])
            manager.select(tabs[1])
            next(controller)
            #expect(manager.selectedTab === tabs[2])
        }
    }

    /// A split is one row: the next stop after it is the tab below, never its other half.
    @Test func aSplitIsOneStop() throws {
        try inWindow(["A", "B", "C", "D"]) { controller, tabs, _ in
            let manager = controller.tabManager
            // B's own place is lower down; the split's row is A's.
            manager.makeSplit(tabs[0], with: tabs[3])
            manager.select(tabs[0])
            next(controller)
            #expect(manager.selectedTab === tabs[1])
            next(controller)
            #expect(manager.selectedTab === tabs[2])
            next(controller)
            #expect(manager.selectedTab.flatMap(manager.split(for:)) != nil)
            // Back to the split: the page of it you were on last.
            manager.select(tabs[3])
            next(controller)
            #expect(manager.selectedTab === tabs[1])
            previous(controller)
            #expect(manager.selectedTab === tabs[3])
        }
    }

    /// Tabs in a folded group aren't in the sidebar, so the keys go past them.
    @Test func skipsAFoldedGroup() throws {
        try inWindow(["A", "B", "C", "D"]) { controller, tabs, _ in
            let manager = controller.tabManager
            let group = try #require(manager.makeGroup(with: [tabs[1], tabs[2]], name: "G"))
            manager.setGroupOpen(group, false)
            manager.select(tabs[0])
            next(controller)
            #expect(manager.selectedTab === tabs[3])
            manager.setGroupOpen(group, true)
            previous(controller)
            #expect(manager.selectedTab === tabs[2])
        }
    }

    /// Pinned rows come first, open or not, in the sidebar's order; a closed one opens.
    @Test func walksPinnedRowsOpenOrNot() throws {
        try inWindow(["A"]) { controller, tabs, space in
            let manager = controller.tabManager
            let first = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin/1")!, title: "P1", to: space, at: 0))
            let second = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin/2")!, title: "P2", to: space, at: 1))
            previous(controller)
            #expect(manager.selectedTab?.bookmarkID == second.id)
            previous(controller)
            #expect(manager.selectedTab?.bookmarkID == first.id)
            previous(controller)
            #expect(manager.selectedTab === tabs[0])
        }
    }

    /// Only this space's rows: the keys never go to another space.
    @Test func staysInTheSpace() throws {
        try inWindow(["A", "B"]) { controller, tabs, space in
            let manager = controller.tabManager
            let other = try #require(Library.shared.spaces.first { $0.id != space }).id
            manager.adopt([Tab(url: URL(string: "https://example.com/nav/other")!, title: "O", spaceID: other)], in: other)
            for _ in 0..<4 {
                next(controller)
                #expect(manager.currentSpaceID == space)
                #expect(manager.selectedTab?.spaceID == space)
            }
            _ = tabs
        }
    }

    /// ⌃Tab keeps the recent-tabs switcher unless Settings › Tabs says sidebar order.
    @Test func controlTabFollowsTheSetting() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: TabSwitcher.orderKey)
        defer { defaults.set(saved, forKey: TabSwitcher.orderKey) }
        defaults.removeObject(forKey: TabSwitcher.orderKey)
        #expect(TabSwitcher.order == .recent)
        try inWindow(["A", "B", "C"]) { controller, tabs, _ in
            let manager = controller.tabManager
            let window = try #require(controller.window)
            func controlTab(shift: Bool = false) throws -> NSEvent {
                try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: shift ? [.control, .shift] : [.control], timestamp: 0,
                                               windowNumber: window.windowNumber, context: nil, characters: "\t", charactersIgnoringModifiers: "\t",
                                               isARepeat: false, keyCode: 48))
            }
            TabSwitcher.order = .sidebar
            controller.sidebar.list.reload(animated: false)
            #expect(controller.switcher.handle(try controlTab()))
            #expect(manager.selectedTab === tabs[1])
            #expect(!controller.switcher.isActive)
            #expect(controller.switcher.handle(try controlTab(shift: true)))
            #expect(manager.selectedTab === tabs[0])
            // Recent tabs: the switcher starts, and nothing changes until Control is let go.
            TabSwitcher.order = .recent
            manager.select(tabs[2])
            manager.select(tabs[0])
            #expect(controller.switcher.handle(try controlTab()))
            #expect(controller.switcher.isActive)
            #expect(manager.selectedTab === tabs[0])
            let letGo = try #require(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                       context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 59))
            _ = controller.switcher.handle(letGo)
            #expect(manager.selectedTab === tabs[2])
        }
    }

    /// In a space showing empty, one ⌃Tab goes to the tab you were on last; the space list and an open command bar
    /// make way; and each card the switcher shows is said as it's chosen.
    @Test func controlTabFromAnEmptySpaceGoesToTheLastTab() async throws {
        let defaults = UserDefaults.standard, saved = defaults.object(forKey: TabSwitcher.orderKey)
        defer { defaults.set(saved, forKey: TabSwitcher.orderKey) }
        TabSwitcher.order = .recent
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.yourSpaces[0].id, empty = Library.shared.addSpace(name: "Empty").id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = ["A", "B"].map { name in
            let tab = Tab(url: URL(string: "about:blank#\(name)")!, title: name, spaceID: space)
            tab.customTitle = name
            return tab
        }
        manager.adopt(tabs, in: space)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        func key(_ type: NSEvent.EventType, _ code: UInt16, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber, context: nil,
                                           characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: code))
        }
        manager.select(tabs[1])
        manager.select(tabs[0])
        manager.switchToSpace(empty)
        try #require(manager.selectedTab == nil)
        _ = controller.switcher.handle(try key(.keyDown, 48, .control))
        _ = controller.switcher.handle(try key(.flagsChanged, 59, []))
        #expect(manager.selectedTab === tabs[0])

        controller.showSpaceSwitcher(nil)
        try #require(controller.spaceSwitcher.isActive)
        var said: [String] = []
        let token = Announcement.debugPosted.observe { said.append($0) }
        _ = controller.switcher.handle(try key(.keyDown, 48, .control))
        #expect(controller.switcher.isActive && !controller.spaceSwitcher.isActive)
        for _ in 0..<100 where said.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        _ = controller.switcher.handle(try key(.keyDown, 48, .control))
        #expect(said == ["B", "A"])
        _ = controller.switcher.handle(try key(.keyDown, 53, .control))
        withExtendedLifetime(token) {}

        controller.openLocation(nil)
        try #require(controller.commandBar.isVisible)
        _ = controller.switcher.handle(try key(.keyDown, 48, .control))
        #expect(!controller.commandBar.isVisible)
        _ = controller.switcher.handle(try key(.keyDown, 53, .control))
    }

    /// ⌃Tab, with other modifiers too, can't be given to a command, which would never get it: the row says what ⌃Tab
    /// does, and the command keeps its keys. ⌥⌘Tab isn't the switcher's.
    @Test func controlTabCantBeGivenToACommand() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: TabSwitcher.orderKey)
        defer { defaults.set(saved, forKey: TabSwitcher.orderKey) }
        let next = try #require(Shortcuts.item(for: #selector(BrowserWindowController.selectNextTab(_:)))), before = Shortcuts.combo(of: next)
        func press(_ flags: NSEvent.ModifierFlags, _ typed: String, code: UInt16 = 48) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                           characters: typed, charactersIgnoringModifiers: typed, isARepeat: false, keyCode: code))
        }
        let row = ShortcutRow(title: "Next Tab", item: next)
        row.debugRecord()
        for (order, says) in [(TabSwitcher.Order.recent, "Used for “Recent Tabs”"), (.sidebar, "Used for “Next Tab in the Sidebar”")] {
            TabSwitcher.order = order
            for event in [try press(.control, "\t"), try press([.control, .shift], "\u{19}"), try press([.control, .command], "\t")] {
                row.debugPress(event)
                #expect(row.debugField == says)
                #expect(Shortcuts.combo(of: next) == before)
            }
        }
        row.debugPress(try press([], "\u{1b}", code: 53))
        #expect(Shortcuts.reserved(Shortcuts.Combo(key: "\t", modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue)) == nil)
    }

    /// With ⌃ held, ← and → step the switcher's cards and wrap as Tab does, Return switches, and macOS's own ⌃-arrow
    /// keys wait meanwhile (#742).
    @Test func controlArrowsStepTheSwitcher() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        defaults.setVolatileDomain(saved.merging([TabSwitcher.orderKey: TabSwitcher.Order.recent.rawValue]) { $1 }, forName: UserDefaults.argumentDomain)
        try inWindow(["A", "B", "C"]) { controller, tabs, _ in
            let manager = controller.tabManager
            let window = try #require(controller.window)
            func key(_ code: UInt16, _ character: Int, flags: NSEvent.ModifierFlags = [.control]) throws -> NSEvent {
                let text = String(UnicodeScalar(character)!)
                return try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                                                     context: nil, characters: text, charactersIgnoringModifiers: text, isARepeat: false, keyCode: code))
            }
            let left = try key(123, NSLeftArrowFunctionKey, flags: [.control, .function, .numericPad])
            let right = try key(124, NSRightArrowFunctionKey, flags: [.control, .function, .numericPad])
            manager.select(tabs[1])
            manager.select(tabs[2])
            manager.select(tabs[0])
            let recent = Array(manager.recentTabs.prefix(3))
            #expect(recent.first === tabs[0])
            #expect(!TabSwitcher.SystemKeys.isHeldBack)
            #expect(controller.switcher.handle(try key(48, 9)))
            #expect(controller.switcher.isActive)
            #expect(TabSwitcher.SystemKeys.isHeldBack)
            // Through the window, as typed: from the second card, → wraps to the first and ← back past it to the last.
            window.sendEvent(right)
            window.sendEvent(right)
            window.sendEvent(left)
            window.sendEvent(left)
            window.sendEvent(right)
            #expect(manager.selectedTab === tabs[0])
            window.sendEvent(try key(36, 13))
            #expect(!controller.switcher.isActive)
            #expect(!TabSwitcher.SystemKeys.isHeldBack)
            #expect(manager.selectedTab === recent[2])
            // Esc leaves you where you were, and gives the keys back too.
            #expect(controller.switcher.handle(try key(48, 9)))
            window.sendEvent(left)
            window.sendEvent(try key(53, 27))
            #expect(!TabSwitcher.SystemKeys.isHeldBack)
            #expect(manager.selectedTab === recent[2])
        }
    }
    /// A favorite beside a tab is one card with it in the tab's space. Used alone in another space, the tab has a card of
    /// its own, which goes back to the two.
    @Test func controlTabGoesBackToTheTabBesideAFavorite() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: TabSwitcher.orderKey)
        defer { defaults.set(saved, forKey: TabSwitcher.orderKey) }
        TabSwitcher.order = .recent
        try inWindow(["A", "B"]) { controller, tabs, space in
            let manager = controller.tabManager
            let window = try #require(controller.window)
            let profile = Library.shared.profileID(ofSpace: space)
            let other = Library.shared.addSpace(name: "Beside", profile: profile).id
            let favorite = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/nav/beside")!, title: "F", in: profile)
            manager.openBookmark(favorite)
            let page = try #require(manager.bookmarkTab(for: favorite.id))
            manager.makeSplit(page, with: tabs[1])
            manager.switchToSpace(other)
            manager.openBookmark(favorite)
            let controlTab = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control], timestamp: 0,
                                                            windowNumber: window.windowNumber, context: nil, characters: "\t",
                                                            charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
            let letGo = try #require(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                       context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 59))
            #expect(controller.switcher.handle(controlTab))
            #expect(controller.switcher.tabs.map(\.id) == [page, tabs[1], tabs[0]].map(\.id))
            _ = controller.switcher.handle(letGo)
            #expect(manager.currentSpaceID == space && manager.selectedTab === tabs[1])
            #expect(manager.panes(of: tabs[1]).map(\.id) == [page.id, tabs[1].id])
            #expect(controller.switcher.handle(controlTab))
            #expect(controller.switcher.tabs.map(\.id) == [tabs[1], tabs[0]].map(\.id))
            _ = controller.switcher.handle(letGo)
        }
    }

    /// Recent Tabs in This Space (#746): the switcher lists the space in front's favorites, pinned tabs and tabs, most
    /// recent first, and nothing from other spaces.
    @Test func controlTabInThisSpaceSkipsOtherSpaces() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: TabSwitcher.orderKey)
        defer { defaults.set(saved, forKey: TabSwitcher.orderKey) }
        try inWindow(["A", "B", "C"]) { controller, tabs, space in
            let manager = controller.tabManager
            let window = try #require(controller.window)
            let other = try #require(Library.shared.yourSpaces.first { $0.id != space }).id
            let elsewhere = Tab(url: URL(string: "https://example.com/nav/other")!, title: "D", spaceID: other)
            manager.adopt([elsewhere], in: other)
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/nav/fav")!, title: "F",
                                                      in: Library.shared.profileID(ofSpace: space))
            let pinnedElsewhere = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/nav/pin")!, title: "P", to: other))
            manager.select(tabs[2])
            manager.openBookmark(favorite)
            manager.select(elsewhere)
            manager.openBookmark(pinnedElsewhere)
            manager.select(tabs[1])
            #expect(manager.currentSpaceID == space)
            let favoriteTab = try #require(manager.bookmarkTab(for: favorite.id))
            let pinnedTab = try #require(manager.bookmarkTab(for: pinnedElsewhere.id))
            let controlTab = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control], timestamp: 0,
                                                            windowNumber: window.windowNumber, context: nil, characters: "\t",
                                                            charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
            let letGo = try #require(NSEvent.keyEvent(with: .flagsChanged, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                       context: nil, characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: 59))
            TabSwitcher.order = .recent
            #expect(controller.switcher.handle(controlTab))
            #expect(controller.switcher.tabs.map(\.id) == [tabs[1], pinnedTab, elsewhere, favoriteTab, tabs[2], tabs[0]].map(\.id))
            _ = controller.switcher.handle(letGo)
            #expect(manager.selectedTab === pinnedTab)
            manager.select(tabs[1])
            TabSwitcher.order = .recentInSpace
            #expect(controller.switcher.handle(controlTab))
            #expect(controller.switcher.tabs.map(\.id) == [tabs[1], favoriteTab, tabs[2], tabs[0]].map(\.id))
            _ = controller.switcher.handle(letGo)
            #expect(manager.selectedTab === favoriteTab)
            #expect(manager.currentSpaceID == space)
        }
    }

    /// Recent Tabs in This Space with one tab in the space: ⌃Tab does nothing, as Recent Tabs does with one tab.
    @Test func controlTabInThisSpaceWithOneTabDoesNothing() throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: TabSwitcher.orderKey)
        defer { defaults.set(saved, forKey: TabSwitcher.orderKey) }
        try inWindow(["A"]) { controller, tabs, space in
            let manager = controller.tabManager
            let window = try #require(controller.window)
            let other = try #require(Library.shared.yourSpaces.first { $0.id != space }).id
            let elsewhere = Tab(url: URL(string: "https://example.com/nav/other")!, title: "D", spaceID: other)
            manager.adopt([elsewhere], in: other)
            manager.select(elsewhere)
            manager.select(tabs[0])
            let controlTab = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control], timestamp: 0,
                                                            windowNumber: window.windowNumber, context: nil, characters: "\t",
                                                            charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
            TabSwitcher.order = .recentInSpace
            #expect(controller.switcher.handle(controlTab))
            #expect(!controller.switcher.isActive)
            #expect(manager.selectedTab === tabs[0])
        }
    }

    /// Settings › Tabs › ⌃Tab switches to offers the three choices, shows the one saved and saves the one picked.
    @Test func theSettingOffersRecentTabsInThisSpace() {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: TabSwitcher.orderKey)
        defer { defaults.set(saved, forKey: TabSwitcher.orderKey) }
        TabSwitcher.order = .recentInSpace
        let settings = SettingsView(pane: .tabs)
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 820, height: 700), styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = settings
        let menu = settings.debugControlTabOrder
        #expect(TabSwitcher.Order.allCases == [.recent, .recentInSpace, .sidebar])
        #expect(menu.options.count == 3)
        #expect(menu.selectedIndex == 1)
        menu.onSelect?(2)
        #expect(TabSwitcher.order == .sidebar)
        menu.onSelect?(1)
        #expect(defaults.string(forKey: TabSwitcher.orderKey) == "recentInSpace")
    }
}
