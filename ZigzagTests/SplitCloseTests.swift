import AppKit
import Foundation
import Testing
@testable import Zigzag

/// Closing one page of a split closes that page alone (#404): the other stays open where the split's row was, and
/// ⌘Z puts the split back. Close Split View closes them all.
@MainActor struct SplitCloseTests {
    private func inWindow(_ titles: [String], _ body: (BrowserWindowController, [Tab]) throws -> Void) rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = titles.enumerated().map { i, title in Tab(url: URL(string: "https://example.com/split/\(i)")!, title: title, spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        try body(controller, tabs)
    }

    private func row(_ tab: Tab, partners: [Tab], width: CGFloat = 240) -> TabRowView {
        let row = TabRowView(frame: NSRect(x: 0, y: 0, width: width, height: Tokens.Sidebar.rowHeight))
        row.configure(tab: tab)
        row.configure(parts: partners.map { TabRowView.Part(page: $0) })
        return row
    }

    /// The split's row sits at A's place; B's own is further down. Closing A leaves B there, selected, alone.
    @Test func closingTheLeftPageLeavesTheOtherInItsPlace() throws {
        try inWindow(["A", "X", "Y", "B"]) { controller, tabs in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[3])
            manager.select(tabs[0])
            controller.listClose(tabs[0])
            #expect(manager.tab(with: tabs[0].id) == nil)
            #expect(manager.split(for: tabs[3]) == nil)
            #expect(manager.selectedTab === tabs[3])
            #expect(manager.currentTabs.map(\.displayTitle) == ["B", "X", "Y"])
            // ⌘Z: the split again, A on the left.
            controller.sidebarUndo.undo()
            let pair = try #require(manager.split(for: tabs[3]))
            #expect(pair.ids.count == 2 && pair.ids.last == tabs[3].id)
            #expect(manager.tab(with: pair.ids[0])?.displayTitle == "A")
        }
    }

    @Test func closingTheRightPageKeepsTheLeft() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[0])
            controller.listClose(tabs[1])
            #expect(manager.tab(with: tabs[1].id) == nil)
            #expect(manager.split(for: tabs[0]) == nil)
            #expect(manager.selectedTab === tabs[0])
            #expect(manager.currentTabs.map(\.displayTitle) == ["A", "C"])
        }
    }

    /// The row's × is on the part pointed at, else on the page you're in.
    @Test func theRowsCloseButtonClosesOnePart() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let left = tabs[0], right = tabs[1]
            let row = row(left, partners: [right])
            row.isSelected = true
            row.focusedHalf = 1
            #expect(row.closingPage === right)
            row.focusedHalf = 0
            #expect(row.closingPage === left)
            row.debugPoint(atPart: 1)
            #expect(row.closingPage === right)
            // A row of one page: its own tab.
            row.configure(parts: [])
            #expect(row.closingPage === left)
            _ = controller
        }
    }

    /// VoiceOver and the keyboard, whose press has no place in the row, press the part of the page you're in, or the
    /// first: with the partner on either side, and stacked in the folded sidebar.
    @Test(arguments: [false, true], [false, true]) func aPressFromTheKeyboardIsOnThePageYoureIn(partnerLeads: Bool, stacked: Bool) {
        let tabs = ["A", "B"].map { Tab(url: nil, title: $0, spaceID: UUID()) }
        let row = row(tabs[0], partners: [tabs[1]])
        row.partnerLeads = partnerLeads
        if stacked {
            let side = Tokens.Sidebar.foldedTile
            row.iconOnly = true
            row.setFrameSize(NSSize(width: side, height: TabRowView.iconOnlyHeight(side: side, pages: 2)))
        }
        var pressed: [Tab?] = []
        row.onClick = { [weak row] event in
            guard let row else { return }
            pressed.append(row.partPage(at: row.convert(event.locationInWindow, from: nil)))
        }
        #expect(row.accessibilityPerformPress())
        row.isSelected = true
        row.focusedHalf = 1
        #expect(row.accessibilityPerformPress())
        #expect(pressed.count == 2 && pressed[0] === tabs[0] && pressed[1] === tabs[1])
    }

    /// Each part's × sits inside it, the size, inset and height of a single tab's, and only on the part you point at
    /// or the page you're in.
    @Test(arguments: [2, 4]) func theCloseButtonSitsInItsPart(count: Int) throws {
        try inWindow((0..<count).map { "Page \($0)" } + ["Single"]) { controller, tabs in
            // Wide enough that every part shows its title, as a tab's row does.
            let width: CGFloat = count == 2 ? 240 : 480
            let single = TabRowView(frame: NSRect(x: 0, y: 0, width: width, height: Tokens.Sidebar.rowHeight))
            single.configure(tab: tabs[count])
            single.isSelected = true
            single.layoutSubtreeIfNeeded()
            let inset = single.bounds.maxX - single.closeButton.frame.maxX
            let row = row(tabs[0], partners: Array(tabs[1..<count]), width: width)
            row.isHovered = true
            for part in 0..<count {
                row.debugPoint(atPart: part)
                row.layoutSubtreeIfNeeded()
                #expect(!row.closeButton.isHidden)
                #expect(row.closeButton.toolTip == "Close Tab")
                #expect(row.closeButton.frame.size == single.closeButton.frame.size)
                #expect(row.closeButton.frame.minY == single.closeButton.frame.minY)
                let end = TabRowView.splitParts(count: count, end: row.bounds.width)[part].end
                #expect(end - row.closeButton.frame.maxX == inset)
                #expect(row.closingPage === tabs[part])
            }
            row.debugPoint(atPart: nil)
            row.isHovered = false
            row.layoutSubtreeIfNeeded()
            #expect(row.closeButton.isHidden)
            _ = controller
        }
    }

    /// A part's × closes that page alone, the rest of the split closing up, and ⌘Z puts it back in the split.
    @Test(arguments: [2, 4]) func aPartsCloseButtonClosesOnlyItsPage(count: Int) throws {
        try inWindow((0..<count).map { "Page \($0)" } + ["Other"]) { controller, tabs in
            let manager = controller.tabManager
            let pages = Array(tabs[0..<count])
            if count == 2 { manager.makeSplit(pages[0], with: pages[1]) } else {
                manager.makeGroup(pages, shape: TileShape(regions: [.topLeft, .topRight, .bottomLeft, .bottomRight], column: 0.5, row: 0.5))
            }
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.layoutSubtreeIfNeeded()
            let row = try #require(controller.sidebar.list.row(for: pages[0]) as? TabRowView)
            let shown = row.pages
            #expect(shown.count == count)
            row.isHovered = true
            row.debugPoint(atPart: 1)
            #expect(row.closingPage === shown[1])
            row.onClose?()
            #expect(manager.tab(with: shown[1].id) == nil)
            let rest = shown.filter { $0 !== shown[1] }
            #expect(rest.allSatisfy { manager.tab(with: $0.id) === $0 })
            #expect(count == 2 ? manager.split(for: rest[0]) == nil : manager.split(for: rest[0])?.count == count - 1)
            controller.sidebarUndo.undo()
            let back = try #require(manager.split(for: rest[0]))
            #expect(back.count == count)
            #expect(manager.currentTabs.contains { $0.displayTitle == shown[1].displayTitle })
        }
    }

    /// No row of the tab list, one page or several, gives a system tooltip with a title: the hover card names them.
    @Test func aRowAndItsPartsCarryNoTitleTooltip() throws {
        try inWindow(["A page", "B page", "C page", "D page"]) { controller, tabs in
            let titles = tabs.map(\.displayTitle)
            for partners in [[], [tabs[1]], Array(tabs[1...3])] {
                let row = row(tabs[0], partners: partners)
                row.isHovered = true
                row.debugPoint(atPart: partners.isEmpty ? nil : 1)
                row.layoutSubtreeIfNeeded()
                var views: [NSView] = [row]
                var seen: [NSView] = []
                while let view = views.popLast() { seen.append(view); views += view.subviews }
                for view in seen {
                    #expect(view.toolTip.map { tip in !titles.contains { tip.contains($0) } } ?? true)
                    #expect((view as? NSTextField)?.allowsExpansionToolTips != true)
                }
                // No tooltip rects either: nothing names a page for a point of the row.
                if let owner = row as? NSViewToolTipOwner {
                    for x in stride(from: 1, to: row.bounds.width, by: 8) {
                        let tip = owner.view(row, stringForToolTip: 0, point: NSPoint(x: x, y: row.bounds.midY), userData: nil)
                        #expect(!titles.contains { tip.contains($0) })
                    }
                }
            }
            _ = controller
        }
    }

    /// Close Tab closes the page alone; Close Split View all of it, and one ⌘Z puts it all back where it was.
    @Test func theMenuOffersBoth() throws {
        try inWindow(["A", "C", "B"]) { controller, tabs in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[2])
            let menu = SidebarMenus.itemMenu(for: .tab((tabs[2]).id), controller: controller)
            let titles = menu.items.map(\.title)
            let close = try #require(titles.firstIndex(of: "Close Tab"))
            #expect(titles[close + 1] == "Close Split View")
            let item = menu.items[close + 1]
            NSApp.sendAction(try #require(item.action), to: item.target, from: item)
            #expect(manager.tab(with: tabs[0].id) == nil && manager.tab(with: tabs[2].id) == nil)
            #expect(manager.currentTabs.map(\.displayTitle) == ["C"])
            controller.sidebarUndo.undo()
            #expect(manager.currentTabs.map(\.displayTitle) == ["A", "C", "B"])
            #expect(manager.currentTabs.first { $0.displayTitle == "A" }.flatMap(manager.split(for:)) != nil)
        }
    }

    /// Unload Pages on a pinned or favorite split of three or four, then one ⌘Z: every page is side by side again as it
    /// was laid out, on the page you were on.
    @Test(arguments: [3, 4], [false, true]) func unloadPagesOnAKeptSplitUndoesWhole(count: Int, favorite: Bool) throws {
        try inWindow((0..<count).map { "Page \($0)" } + ["Other"]) { controller, tabs in
            let manager = controller.tabManager
            let pages = Array(tabs[0..<count])
            manager.makeGroup(pages, shape: count == 3 ? TileShape(regions: [.left, .topRight, .bottomRight], column: 0.4, row: 0.3)
                : TileShape(regions: [.topLeft, .topRight, .bottomLeft, .bottomRight], column: 0.4, row: 0.3))
            if favorite { manager.favoriteTab(pages[0]) } else { manager.bookmarkTab(pages[0]) }
            let marks = pages.compactMap(\.bookmarkID)
            try #require(marks.count == count)
            manager.select(pages[2])
            let shape = try #require(manager.split(for: pages[2])?.shape)
            let unload = try #require(item("Unload \(count) Pages", in: SidebarMenus.itemMenu(for: .pinned(marks[2]), controller: controller)))
            NSApp.sendAction(try #require(unload.action), to: unload.target, from: unload)
            #expect(marks.allSatisfy { manager.bookmarkTab(for: $0) == nil })
            controller.sidebarUndo.undo()
            let back = marks.compactMap { manager.bookmarkTab(for: $0) }
            try #require(back.count == count)
            let split = try #require(manager.split(for: back[2]))
            #expect(split.ids == back.map(\.id))
            #expect(split.shape == shape)
            #expect(manager.selectedTab === back[2])
        }
    }

    /// A middle-click on a split's row closes the page of the part under the pointer, the other left open.
    @Test func aMiddleClickClosesThePartUnderThePointer() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            let row = row(tabs[0], partners: [tabs[1]])
            row.layoutSubtreeIfNeeded()
            let middle = row.bounds.midY
            #expect(row.page(at: NSPoint(x: row.bounds.width * 0.25, y: middle)) === tabs[0])
            let pointed = try #require(row.page(at: NSPoint(x: row.bounds.width * 0.75, y: middle)))
            #expect(pointed === tabs[1])
            controller.listClose(pointed)
            #expect(manager.tab(with: tabs[1].id) == nil)
            #expect(manager.tab(with: tabs[0].id) === tabs[0])
            #expect(manager.split(for: tabs[0]) == nil)
        }
    }

    /// Stack Vertically puts the two one above the other, and the item then reads Side by Side, which undoes it.
    @Test func stackVerticallyThenReadsSideBySide() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.toggleSplitOrientation(_:)), keyEquivalent: "")
            #expect(controller.validateMenuItem(item))
            #expect(item.title == "Stack Vertically")
            #expect(manager.split(for: tabs[0])?.vertical == false)
            controller.toggleSplitOrientation(item)
            #expect(manager.split(for: tabs[0])?.vertical == true)
            #expect(controller.validateMenuItem(item))
            #expect(item.title == "Side by Side")
            controller.toggleSplitOrientation(item)
            #expect(manager.split(for: tabs[0])?.vertical == false)
            #expect(controller.validateMenuItem(item))
            #expect(item.title == "Stack Vertically")
        }
    }

    private func item(_ title: String, in menu: NSMenu) -> NSMenuItem? {
        for item in menu.items {
            if item.title == title { return item }
            if let sub = item.submenu, let found = self.item(title, in: sub) { return found }
        }
        return nil
    }

    /// Open in Split View in a tab's sidebar menu puts that tab on the right of the page you're on.
    @Test func openInSplitViewFromTheMenuOpensOnTheRight() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            manager.select(tabs[1])
            let menu = SidebarMenus.itemMenu(for: .tab((tabs[2]).id), controller: controller)
            let open = try #require(item("Open in Split View", in: menu))
            NSApp.sendAction(try #require(open.action), to: open.target, from: open)
            let pair = try #require(manager.split(for: tabs[1]))
            #expect(pair.ids == [tabs[1].id, tabs[2].id])
            #expect(!pair.vertical)
        }
    }

    /// The command bar's Open in Split View puts the page you were on last on the right of the one you're on.
    @Test func openInSplitViewFromTheCommandBarOpensOnTheRight() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            manager.select(tabs[2])
            manager.select(tabs[1])
            controller.commandBar.runAction("split")
            let pair = try #require(manager.split(for: tabs[1]))
            #expect(pair.ids == [tabs[1].id, tabs[2].id])
        }
    }

    /// New Split View (⌃⇧=): the new tab bar, and what you type opens on the right of the page you're on (#931).
    @Test func newSplitViewOpensWhatYouPickOnTheRight() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager
            controller.newSplitView(nil)
            #expect(controller.commandBar.isVisible)
            #expect(controller.commandBar.mode == .split)
            controller.commandBar.debugType("https://example.com/beside")
            controller.commandBar.debugEnter()
            #expect(!controller.commandBar.isVisible)
            let pair = try #require(manager.split(for: tabs[0]))
            #expect(pair.ids.count == 2 && pair.ids.first == tabs[0].id && !pair.vertical)
            let added = try #require(manager.tab(with: pair.ids[1]))
            #expect(added.url?.absoluteString == "https://example.com/beside")
            #expect(manager.selectedTab === added)
            // An open tab picked from the bar comes over, as Open in Split View brings it.
            manager.unsplit(tabs[0])
            manager.select(tabs[1])
            manager.select(tabs[0])
            controller.newSplitView(nil)
            controller.commandBar.debugEnter()
            #expect(manager.split(for: tabs[0])?.ids == [tabs[0].id, tabs[1].id])
        }
    }

    /// Esc, or ⌃⇧= again, closes New Split View's bar and nothing changes.
    @Test func newSplitViewEscChangesNothing() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager
            controller.newSplitView(nil)
            controller.commandBar.debugEscape()
            #expect(!controller.commandBar.isVisible)
            controller.newSplitView(nil)
            controller.newSplitView(nil)
            #expect(!controller.commandBar.isVisible)
            #expect(manager.currentTabs.map(\.displayTitle) == ["A", "B"])
            #expect(manager.split(for: tabs[0]) == nil)
            #expect(manager.selectedTab === tabs[0])
            // ⌘T after it is a plain new tab bar again.
            controller.newSplitView(nil)
            controller.newTab(nil)
            #expect(controller.commandBar.mode == .newTab)
            controller.commandBar.debugType("https://example.com/plain")
            controller.commandBar.debugEnter()
            #expect(manager.split(for: tabs[0]) == nil)
        }
    }

    /// On a page of a split of tabs, the new page joins it, up to four; at four, it's beside the page you're on.
    @Test func newSplitViewGrowsASplitOfTabs() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[0])
            for (i, count) in [3, 4].enumerated() {
                controller.newSplitView(nil)
                controller.commandBar.debugType("https://example.com/more/\(i)")
                controller.commandBar.debugEnter()
                #expect(manager.split(for: tabs[0])?.ids.count == count)
                manager.select(tabs[0])
            }
            controller.newSplitView(nil)
            controller.commandBar.debugType("https://example.com/fifth")
            controller.commandBar.debugEnter()
            let pair = try #require(manager.split(for: tabs[0]))
            #expect(pair.ids.count == 2 && pair.ids.first == tabs[0].id)
            #expect(manager.tab(with: pair.ids[1])?.url?.absoluteString == "https://example.com/fifth")
        }
    }

    // MARK: New Split View's empty pane (#1055)

    /// The panes as they show, and the page in each card.
    private struct Panes: Equatable {
        var tiles: TileShape?, pages: [UUID?], empty: Int?, zoomed: Int?
        @MainActor init(_ controller: BrowserWindowController) {
            let root = controller.root
            tiles = root.tiles
            pages = root.paneCards.map { ($0.webView as? BrowserWebView)?.owner?.id }
            empty = root.emptyPane
            zoomed = root.zoomedPane
        }
    }

    /// What the list, the session and ⌘Z know of.
    private struct Tabs: Equatable {
        var tabs: [UUID], selected: UUID?, splits: [TabManager.SplitPair], library: Library.Snapshot, undo: String?
        @MainActor init(_ controller: BrowserWindowController) {
            let manager = controller.tabManager
            tabs = manager.allTabs.map(\.id)
            selected = manager.selectedTab?.id
            splits = manager.splits
            library = Library.shared.snapshot
            undo = controller.sidebarUndo.canUndo ? controller.sidebarUndo.undoActionName : nil
        }
    }

    /// `count` pages of tabs side by side, the first the one you're on, and a tab of its own after them.
    private func inSplit(of count: Int, _ body: (BrowserWindowController, [Tab]) throws -> Void) throws {
        try inWindow((0..<count).map { "Page \($0)" } + ["Other"]) { controller, tabs in
            let manager = controller.tabManager, pages = Array(tabs[0..<count])
            switch count {
            case 1: break
            case 2: manager.makeSplit(pages[0], with: pages[1])
            case 3: manager.makeGroup(pages, shape: TileShape(regions: [.left, .topRight, .bottomRight], column: 0.4, row: 0.6))
            default: manager.makeGroup(pages, shape: TileShape(regions: [.topLeft, .topRight, .bottomLeft, .bottomRight]))
            }
            manager.select(pages[0])
            controller.root.layoutSubtreeIfNeeded()
            try body(controller, tabs)
        }
    }

    private func page(inPane index: Int, of controller: BrowserWindowController) -> Tab? {
        (controller.root.paneCards[index].webView as? BrowserWebView)?.owner
    }

    /// The page moves aside at once and the pane is there, bare, with no tab for it; what's typed comes into it, and
    /// nothing else moves.
    @Test(arguments: [1, 2, 3, 4]) func newSplitViewOpensAnEmptyPaneAtOnce(count: Int) throws {
        try inSplit(of: count) { controller, tabs in
            let manager = controller.tabManager, root = controller.root, before = Tabs(controller)
            var changes = 0
            controller.onStateChange = { changes += 1 }
            controller.newSplitView(nil)
            root.layoutSubtreeIfNeeded()
            let shape = try #require(root.tiles), empty = try #require(root.emptyPane), card = root.paneCards[empty]
            #expect(shape.regions.count == (count == TileShape.maxPanes ? 2 : count + 1))
            #expect(!card.isHidden && card.webView == nil && card.showsSurface && !card.showsHeader)
            #expect(controller.paneIndex(of: tabs[0]).map { root.paneCards[$0].isFocusedPane && root.paneCards[$0].showsHeader } == true)
            #expect(Tabs(controller) == before && changes == 0)
            controller.commandBar.debugType("https://example.com/beside")
            controller.commandBar.debugEnter()
            let added = try #require(manager.selectedTab)
            #expect(added.url?.absoluteString == "https://example.com/beside")
            #expect(root.tiles == shape && root.emptyPane == nil)
            #expect(page(inPane: empty, of: controller) === added && card.showsHeader)
            #expect(manager.split(for: tabs[0])?.ids.firstIndex(of: added.id) == empty)
        }
    }

    /// Esc, the keys again, a click beside the bar and ⌘W: the panes, the pages in them, the tabs and ⌘Z are as they were.
    @Test(arguments: [1, 2, 3, 4]) func closingNewSplitViewPutsEverythingBack(count: Int) throws {
        try inSplit(of: count) { controller, _ in
            let panes = Panes(controller), tabs = Tabs(controller), root = controller.root
            var changes = 0
            controller.onStateChange = { changes += 1 }
            let ways: [(String, () -> Void)] = [
                ("Esc", { controller.commandBar.debugEscape() }),
                ("⌃⇧=", { controller.newSplitView(nil) }),
                ("a click", { root.overlay.subviews.compactMap { $0 as? ScrimView }.last?.onClick?() }),
                ("⌘W", { controller.closeTab(nil) }),
            ]
            for (name, close) in ways {
                controller.newSplitView(nil)
                #expect(root.emptyPane != nil, "\(name)")
                close()
                #expect(!controller.commandBar.isVisible, "\(name)")
                #expect(Panes(controller) == panes, "\(name)")
                #expect(Tabs(controller) == tabs && changes == 0, "\(name)")
            }
        }
    }

    /// An open tab and a pinned page come into the pane as a new page does, the pinned one kept where it is.
    @Test func newSplitViewTakesAnOpenTabOrAPinnedPageIntoItsPane() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager, root = controller.root
            @MainActor func pick(_ kind: CommandResult.Kind) -> TileShape? {
                controller.newSplitView(nil)
                let shape = root.tiles
                controller.commandBar.debugActivate(CommandResult(kind: kind, title: "", detail: ""))
                return shape
            }
            #expect(pick(.switchTo(tabs[1].id)) == root.tiles && root.emptyPane == nil)
            #expect(manager.split(for: tabs[0])?.ids == [tabs[0].id, tabs[1].id] && page(inPane: 1, of: controller) === tabs[1])
            manager.unsplit(tabs[0])
            manager.select(tabs[0])
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pinned")!, title: "Pinned", to: manager.currentSpaceID))
            #expect(pick(.bookmark(pin.id)) == root.tiles && root.emptyPane == nil)
            let live = try #require(manager.bookmarkTab(for: pin.id))
            #expect(manager.split(for: tabs[0])?.ids == [tabs[0].id, live.id] && page(inPane: 1, of: controller) === live)
            #expect(Library.shared.bookmark(pin.id) != nil && Library.shared.pinnedSplit(containing: pin.id) == nil)
            #expect(manager.currentTabs.count == 2)
        }
    }

    /// Another tab, another space or the window closing: the bar and the pane go, and no tab is left of them.
    @Test func newSplitViewGoesWithItsPage() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager, root = controller.root, home = manager.currentSpaceID
            @MainActor func isGone() -> Bool { !controller.commandBar.isVisible && root.tiles == nil && root.emptyPane == nil && manager.splits.isEmpty }
            controller.newSplitView(nil)
            manager.select(tabs[1])
            #expect(isGone() && page(inPane: 0, of: controller) === tabs[1])
            manager.select(tabs[0])
            controller.newSplitView(nil)
            manager.switchToSpace(Library.shared.addSpace(name: "Other", color: .slate).id)
            #expect(isGone())
            manager.switchToSpace(home)
            #expect(manager.selectedTab === tabs[0] && isGone() && page(inPane: 0, of: controller) === tabs[0])
            // ⌘T over it: the new tab bar, over the page alone.
            controller.newSplitView(nil)
            controller.newTab(nil)
            #expect(controller.commandBar.isVisible && controller.commandBar.mode == .newTab && root.tiles == nil && root.emptyPane == nil)
            controller.newSplitView(nil)
            #expect(root.emptyPane == 1)
            controller.window?.close()
            #expect(!controller.commandBar.isVisible && manager.allTabs.map(\.id) == tabs.map(\.id) && manager.splits.isEmpty)
        }
    }

    /// A zoomed pane gives way to the empty one, and is zoomed again after Esc.
    @Test func aZoomedPaneIsBackAfterNewSplitView() throws {
        try inSplit(of: 2) { controller, tabs in
            controller.toggleZoom(tabs[0])
            let panes = Panes(controller)
            #expect(panes.zoomed == 0)
            controller.newSplitView(nil)
            #expect(controller.root.zoomedPane == nil && controller.root.emptyPane == 2)
            controller.commandBar.debugEscape()
            #expect(Panes(controller) == panes)
        }
    }

    /// The bar is in the middle of its pane, whole inside the page at any width, whatever the sidebar's side and form.
    @Test(arguments: [false, true]) func newSplitViewsBarIsInTheMiddleOfItsPane(onRight: Bool) throws {
        try AddressOptionsTests.with(["sidebarOnRight": onRight]) {
            try inWindow(["A", "B"]) { controller, _ in
                let root = controller.root, bar = controller.commandBar
                root.setSidebarOnRight(onRight, animated: false)
                @MainActor func check(_ at: String) throws {
                    root.layoutSubtreeIfNeeded()
                    let frame = bar.debugPanelFrame, pane = try #require(controller.commandBarPane), page = root.cardFrame
                    #expect(frame.minX >= page.minX && frame.maxX <= page.maxX && frame.maxY <= page.maxY, "\(at): \(frame) in \(page)")
                    #expect(frame.width > 0 && frame.width <= pane.width - 2 * CommandBarPlacement.edgeMargin)
                    #expect(abs(frame.midX - pane.midX) <= 1 && frame.minX >= pane.minX && frame.maxX <= pane.maxX, "\(at): \(frame) in \(pane)")
                }
                for form in [BrowserRootView.SidebarForm.full, .folded, .hidden] {
                    root.setSidebarForm(form, animated: false)
                    for width in [600, 760, 900, 1200, 1700] as [CGFloat] {
                        controller.window?.setContentSize(NSSize(width: width, height: 640))
                        controller.newSplitView(nil)
                        try check("\(form) \(width)")
                        // The window resized with the bar open.
                        controller.window?.setContentSize(NSSize(width: width + 140, height: 560))
                        try check("\(form) \(width) resized")
                        bar.debugEscape()
                    }
                }
            }
        }
    }

    /// Dragged, it moves for this once: it opens in its pane's middle again, and ⌘T where it did.
    @Test func draggingNewSplitViewsBarKeepsNoPlace() throws {
        try inWindow(["A"]) { controller, _ in
            let bar = controller.commandBar, kept = CommandBarPlacement.load()
            bar.show(mode: .newTab)
            let usual = bar.debugPanelFrame
            bar.dismiss()
            controller.newSplitView(nil)
            let rest = bar.debugPanelFrame.origin
            bar.debugDrag(-60, 90, ending: true)
            #expect(bar.debugPanelFrame.origin == NSPoint(x: rest.x - 60, y: rest.y + 90))
            #expect(CommandBarPlacement.load() == kept)
            // Near its place it snaps back onto it.
            bar.debugDrag(56, -86, ending: true)
            #expect(bar.debugPanelFrame.origin == rest)
            bar.debugDrag(-60, 90, ending: true)
            bar.dismiss()
            controller.newSplitView(nil)
            #expect(bar.debugPanelFrame.origin == rest)
            controller.newTab(nil)
            #expect(bar.debugPanelFrame.minX == usual.minX && bar.debugPanelFrame.minY == usual.minY && bar.debugPanelFrame.width == usual.width)
        }
    }

    /// Under the address bar the empty pane has no strip in the row until its page comes, a click on the strip there is
    /// a click beside the bar, and ⌘L edits the address where it is with the page alone.
    @Test func newSplitViewUnderTheAddressBar() throws {
        try AddressOptionsTests.with(["addressBarPlace": "always"]) {
            try inWindow(["A", "B"]) { controller, tabs in
                let root = controller.root
                controller.placeAddress()
                root.layoutSubtreeIfNeeded()
                controller.newSplitView(nil)
                root.layoutSubtreeIfNeeded()
                #expect(root.stripsInBar && root.topBar.strips.map { $0.tab?.id } == [tabs[0].id])
                let strip = try #require(root.topBar.strips.first)
                #expect(controller.commandBarClickArea.contains(strip.convert(strip.bounds, to: root)))
                controller.openLocation(nil)
                #expect(controller.commandBar.mode == .editCurrent && root.tiles == nil && root.emptyPane == nil && !root.stripsInBar)
                controller.commandBar.dismiss()
                controller.newSplitView(nil)
                controller.commandBar.debugActivate(CommandResult(kind: .switchTo(tabs[1].id), title: "", detail: ""))
                root.layoutSubtreeIfNeeded()
                #expect(root.topBar.strips.map { $0.tab?.id } == [tabs[0].id, tabs[1].id])
            }
        }
    }

    /// Offered wherever a page can come beside this one, a favorite too: not on a new tab's empty page.
    @Test func newSplitViewIsOfferedWhereOpenInSplitViewIs() throws {
        try inWindow(["A"]) { controller, tabs in
            let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.newSplitView(_:)), keyEquivalent: "")
            #expect(controller.validateMenuItem(item))
            let blank = controller.tabManager.newTab(url: nil)
            #expect(!controller.validateMenuItem(item))
            controller.newSplitView(nil)
            #expect(!controller.commandBar.isVisible)
            controller.tabManager.select(tabs[0])
            controller.move(.tab(tabs[0].id), to: .favorites)
            #expect(tabs[0].isFavorite)
            #expect(controller.validateMenuItem(item))
            _ = blank
        }
    }

    /// Dropped on the middle of a tab's row, a tab opens beside it, on the half it was let go over; on a pinned
    /// page's row, the two become a pinned split.
    @Test func aRowDroppedOnAnotherRowsMiddleOpensBesideIt() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            controller.dropOnMiddle(.tab(tabs[1].id), onto: .tab(tabs[0].id), onRight: true)
            #expect(manager.split(for: tabs[0])?.ids == [tabs[0].id, tabs[1].id])
            manager.unsplit(tabs[0])
            controller.dropOnMiddle(.tab(tabs[2].id), onto: .tab(tabs[0].id), onRight: false)
            #expect(manager.split(for: tabs[0])?.ids == [tabs[2].id, tabs[0].id])
            manager.unsplit(tabs[0])
            let space = tabs[0].spaceID
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/split/pin")!, title: "Pin", to: space))
            controller.dropOnMiddle(.tab(tabs[1].id), onto: .pinned(pin.id), onRight: true)
            let pinned = try #require(Library.shared.pinnedSplit(containing: pin.id))
            #expect(pinned.ids.count == 2 && pinned.ids.first == pin.id)
            let page = try #require(manager.bookmarkTab(for: pin.id))
            #expect(manager.split(for: page)?.ids.count == 2)
        }
    }

    /// Links and files dropped on the page open as tabs, the first in front, and the split you're in stays as it is.
    @Test func aLinkDroppedOnThePageOpensATabNotASplit() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            let link = URL(string: "https://example.com/split/dropped")!, file = URL(fileURLWithPath: "/tmp/dropped.txt")
            #expect(SidebarContainer.open([link, file], in: controller.window))
            let opened = try #require(manager.selectedTab)
            #expect(opened !== tabs[0] && opened !== tabs[1])
            #expect(manager.split(for: opened) == nil)
            #expect(manager.split(for: tabs[0])?.ids == [tabs[0].id, tabs[1].id])
            #expect(manager.currentTabs.count == 4)
        }
    }

    // MARK: Pane strips

    private func until(_ seconds: Double = 10, _ condition: () async -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return await condition()
    }

    /// Clicking a pane's address makes that pane the one you're in and opens the command bar over it to edit it.
    @Test func aPanesAddressEditsThatPane() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[0])
            let card = try #require(controller.root.paneCards.first { $0.header.tab === tabs[1] })
            let event = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                        context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            card.header.address.onClick?(event)
            #expect(manager.selectedTab === tabs[1])
            #expect(controller.commandBar.isVisible)
            #expect(controller.commandBar.mode == .editCurrent)
            controller.commandBar.dismiss(restoringFocus: false)
        }
    }

    /// Swap trades the panes on screen at once: the page you're in stays yours, find goes over its new place, and a
    /// click picks the page shown where you click.
    @Test func swapMovesThePagesOnScreen() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[0])
            let cards = controller.root.paneCards
            #expect(cards[0].header.tab === tabs[0] && cards[1].header.tab === tabs[1])
            cards[0].header.swap.onClick?(try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                                         context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            #expect(manager.split(for: tabs[0])?.ids == [tabs[1].id, tabs[0].id])
            #expect(cards[0].header.tab === tabs[1] && cards[1].header.tab === tabs[0])
            #expect(manager.selectedTab === tabs[0])
            let frames = controller.root.tileFrames
            #expect(controller.focusedPaneFrame == frames[1])
            // A click on the left pane is for B, shown there now; on the right, back to A.
            func click(_ pane: NSRect) { controller.focusPane(at: controller.root.convert(NSPoint(x: pane.midX, y: pane.midY), to: nil)) }
            click(frames[0])
            #expect(manager.selectedTab === tabs[1])
            #expect(controller.focusedPaneFrame == frames[0])
            click(frames[1])
            #expect(manager.selectedTab === tabs[0])
        }
    }

    /// A link's address is in the corner of the page it's on, the one you're in or not, and leaving a link on one page
    /// never hides the other's.
    @Test func aLinksAddressIsOnItsOwnPage() throws {
        let shows = LinkStatusController.showsOnHover
        LinkStatusController.showsOnHover = true
        defer { LinkStatusController.showsOnHover = shows }
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager, link = URL(string: "https://example.com/a/link"), status = controller.linkStatus
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[0])
            for tab in tabs {
                let pane = try #require(controller.pageFrame(showing: tab))
                controller.tab(tab, hoveringLink: link)
                let pill = try #require(status.debugFrame)
                #expect(pane.contains(pill) && pill.minX - pane.minX <= Tokens.Space.x2 && pane.maxY - pill.maxY <= Tokens.Space.x2, "\(pill) in \(pane)")
                #expect(status.owner === tab)
            }
            controller.tab(tabs[0], hoveringLink: nil)
            #expect(status.owner === tabs[1])
            controller.tab(tabs[1], hoveringLink: nil)
            #expect(status.owner == nil)
        }
    }

    /// Both pages of a split are in view, so neither has a Now Playing row; behind an enlarged one, a page isn't.
    @Test func bothPagesOfASplitAreInView() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            #expect(controller.tabsInView.map(\.id) == [tabs[0].id])
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[1])
            #expect(controller.tabsInView.map(\.id) == [tabs[0].id, tabs[1].id])
            controller.toggleZoom(tabs[1])
            #expect(controller.tabsInView.map(\.id) == [tabs[1].id])
            controller.toggleZoom(tabs[1])
            manager.select(tabs[2])
            #expect(controller.tabsInView.map(\.id) == [tabs[2].id])
        }
    }

    /// Esc puts an enlarged page back, but first ends the full screen of a video in it, and never while a name is typed.
    @Test func escEndsFullScreenBeforeAnEnlargedPageGoesBack() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let window = try #require(controller.window)
            controller.tabManager.makeSplit(tabs[0], with: tabs[1])
            controller.tabManager.select(tabs[1])
            let esc = try NSEvent.key(53, [], typed: "\u{1b}", in: window)
            #expect(!controller.zoomTakesEsc(esc))
            controller.toggleZoom(tabs[1])
            window.makeFirstResponder(nil)
            #expect(controller.zoomTakesEsc(esc))
            tabs[1].isInPageFullScreen = true
            #expect(!controller.zoomTakesEsc(esc))
            tabs[1].isInPageFullScreen = false
            #expect(controller.zoomTakesEsc(esc))
        }
    }

    /// ⌘Z takes a swap back, and then the resize and the turn before it.
    @Test func undoTakesASwapBackAndWhatCameBeforeIt() throws {
        try inWindow(["A", "B"]) { controller, tabs in
            let manager = controller.tabManager, undo = controller.sidebarUndo, grouped = undo.groupsByEvent
            undo.groupsByEvent = false
            defer { undo.groupsByEvent = grouped }
            func step(_ change: () -> Void) { undo.beginUndoGrouping(); change(); undo.endUndoGrouping() }
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[0])
            let start = try #require(manager.split(for: tabs[0]))
            step { controller.toggleSplitOrientationWithUndo(tabs[0]) }
            let stacked = try #require(manager.split(for: tabs[0]))
            step { controller.swapSplitWithUndo(tabs[0]) }
            let swapped = try #require(manager.split(for: tabs[0]))
            #expect(swapped.ids == [tabs[1].id, tabs[0].id] && undo.undoActionName == PaneHeaderView.swapTitle(vertical: true))
            undo.undo()
            #expect(manager.split(for: tabs[0]) == stacked)
            undo.undo()
            #expect(manager.split(for: tabs[0]) == start)
            undo.redo()
            undo.redo()
            #expect(manager.split(for: tabs[0]) == swapped)
        }
    }

    /// Back, Forward and Reload on a pane's strip go to that pane's page, the other pane left where it is.
    @Test func aStripsButtonsActOnItsOwnPane() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("strip-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        func page(_ name: String) throws -> URL {
            let url = folder.appendingPathComponent("\(name).html")
            try "<title>\(name)</title><p>\(name)".write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        let leftFirst = try page("left1"), leftSecond = try page("left2"), rightFirst = try page("right1"), rightSecond = try page("right2")
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let left = Tab(url: leftFirst, title: "Left", spaceID: space), right = Tab(url: rightFirst, title: "Right", spaceID: space)
        manager.adopt([left, right], in: space)
        manager.select(left)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        manager.makeSplit(left, with: right)
        manager.select(left)
        func settled(_ tab: Tab, at url: URL) async -> Bool {
            await until { tab.webView?.url == url && tab.webView?.isLoading == false }
        }
        #expect(await settled(left, at: leftFirst))
        #expect(await settled(right, at: rightFirst))
        left.load(leftSecond)
        right.load(rightSecond)
        #expect(await settled(left, at: leftSecond))
        #expect(await settled(right, at: rightSecond))
        let strip = try #require(controller.root.paneCards.first { $0.header.tab === right }).header
        let event = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        // Calling onClick directly bypasses the disabled button. Wait for the same history
        // entry and enabled control a person would use, including just after going back.
        try #require(await until { strip.back.isEnabled && right.webView?.backForwardList.backItem?.url == rightFirst })
        strip.back.onClick?(event)
        #expect(await settled(right, at: rightFirst))
        #expect(left.webView?.url == leftSecond)
        try #require(await until { strip.forward.isEnabled && right.webView?.backForwardList.forwardItem?.url == rightSecond })
        strip.forward.onClick?(event)
        #expect(await settled(right, at: rightSecond))
        #expect(left.webView?.url == leftSecond)
        // A mark each page holds until it loads again.
        for tab in [left, right] { _ = try await tab.webView?.evaluateJavaScript("window.zigzagMark = 1; 0") }
        strip.reload.onClick?(event)
        #expect(await until { (try? await right.webView?.evaluateJavaScript("typeof window.zigzagMark") as? String) == "undefined" })
        #expect(await settled(right, at: rightSecond))
        #expect((try await left.webView?.evaluateJavaScript("typeof window.zigzagMark")) as? String == "number")
        #expect(manager.selectedTab === left)
    }

    // MARK: Next and Previous Tab in Pane (#932)

    /// Notes on the left stay; the right pane steps through the tabs, skipping the notes, wrapping both ways. The
    /// page that leaves is a tab in its own place again, and a tab that never loaded wakes as it comes in.
    @Test func aPaneStepsThroughTheTabsAndWraps() throws {
        try inWindow(["Notes", "P1", "P2", "P3"]) { controller, tabs in
            let manager = controller.tabManager
            let notes = tabs[0]
            manager.makeSplit(notes, with: tabs[1])
            manager.select(tabs[1])
            #expect(!tabs[2].isLoaded)
            @MainActor func step(_ offset: Int, to expected: Tab) {
                controller.stepPane(by: offset)
                #expect(manager.split(for: notes)?.ids == [notes.id, expected.id])
                #expect(manager.selectedTab === expected)
                #expect(manager.currentTabs.map(\.displayTitle) == ["Notes", "P1", "P2", "P3"])
            }
            step(1, to: tabs[2])
            #expect(tabs[2].isLoaded)
            #expect(manager.split(for: tabs[1]) == nil)
            step(1, to: tabs[3])
            step(1, to: tabs[1])
            step(-1, to: tabs[3])
            step(-1, to: tabs[2])
        }
    }

    /// In a group of three, only the pane you're in changes: the same place, the same lines.
    @Test func theOtherPanesStayAsTheyAre() throws {
        try inWindow(["A", "B", "C", "X"]) { controller, tabs in
            let manager = controller.tabManager
            let shape = TileShape(regions: [.left, .topRight, .bottomRight], column: 0.4, row: 0.3)
            manager.makeGroup(Array(tabs[0...2]), shape: shape)
            manager.select(tabs[1])
            let before = try #require(manager.split(for: tabs[0])?.shape)
            controller.stepPane(by: 1)
            let group = try #require(manager.split(for: tabs[0]))
            #expect(group.ids == [tabs[0].id, tabs[3].id, tabs[2].id])
            #expect(group.shape == before)
            #expect(manager.selectedTab === tabs[3])
            #expect(manager.split(for: tabs[1]) == nil)
        }
    }

    /// A tab's pane steps through the tabs: those in another split, pinned pages and tabs with no page yet are passed
    /// over; a pinned page beside it stays, and its own pane steps through pinned pages, of which there's no other.
    @Test func onlyPlainTabsComeIn() throws {
        try inWindow(["A", "Y", "Z", "B"]) { controller, tabs in
            let manager = controller.tabManager
            let space = Library.shared.spaces[0].id
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/split/pin")!, title: "Pin", to: space))
            let pinned = manager.pageTab(for: pin)
            manager.makeSplit(pinned, with: tabs[0])
            manager.makeSplit(tabs[1], with: tabs[2])
            let blank = Tab(url: nil, title: "New", spaceID: space)
            manager.adopt([blank], in: space)
            manager.select(tabs[0])
            #expect(manager.paneStep(from: tabs[0], by: 1) == .tab(tabs[3].id))
            controller.stepPane(by: 1)
            #expect(manager.split(for: pinned)?.ids.contains(tabs[3].id) == true)
            #expect(manager.split(for: tabs[1])?.ids == [tabs[1].id, tabs[2].id])
            #expect(manager.paneStep(from: tabs[3], by: 1) == .tab(tabs[0].id))
            #expect(manager.paneStep(from: pinned, by: 1) == nil)
        }
    }

    /// Off with no split in front, or no other tab to show; ⌘Z puts the page back in the pane.
    @Test func offWithoutASplitAndUndoable() throws {
        try inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            let next = NSMenuItem(title: "", action: #selector(BrowserWindowController.showNextTabInPane(_:)), keyEquivalent: "")
            let previous = NSMenuItem(title: "", action: #selector(BrowserWindowController.showPreviousTabInPane(_:)), keyEquivalent: "")
            #expect(!controller.validateMenuItem(next) && !controller.validateMenuItem(previous))
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[1])
            #expect(controller.validateMenuItem(next) && controller.validateMenuItem(previous))
            controller.showNextTabInPane(nil)
            #expect(manager.split(for: tabs[0])?.ids == [tabs[0].id, tabs[2].id])
            controller.sidebarUndo.undo()
            #expect(manager.split(for: tabs[0])?.ids == [tabs[0].id, tabs[1].id])
            #expect(manager.split(for: tabs[2]) == nil)
            #expect(manager.currentTabs.map(\.displayTitle) == ["A", "B", "C"])
            // Every other tab in the split: nothing to step to.
            manager.makeGroup(tabs, shape: TileShape(regions: [.left, .topRight, .bottomRight]))
            #expect(!controller.validateMenuItem(next))
        }
    }
}
