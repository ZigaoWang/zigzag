import AppKit
import Foundation
import os
import Testing
import WebKit
@testable import Zigzag

/// Everyday flows checked against what the window shows: the sidebar's rows and tiles as drawn, the row that's lit,
/// the page on the card and the panels that are up, not only what TabManager or Library hold. Each test follows one
/// flow end to end through the window's own actions; its spec line names it.
@MainActor @Suite(.serialized) struct EverydayFlowsTests {
    private var space: UUID { Library.shared.spaces[0].id }

    // MARK: The window and what it shows

    /// A window over a manager of its own with tabs `titles` in the first space, the first selected. Tabs at
    /// `addressed` have a web address, the rest none, so no page renames them. The library, tab placing and the
    /// window are put back afterwards.
    private func inWindow(_ titles: [String], addressed: Set<Int> = [], at base: URL? = nil, _ body: (BrowserWindowController, [Tab]) async throws -> Void) async rethrows {
        let before = Library.shared.snapshot
        let place = TabManager.newTabPlace, nests = TabManager.nestsOpenedLinks
        TabManager.newTabPlace = .next
        TabManager.nestsOpenedLinks = false
        defer { TabManager.newTabPlace = place; TabManager.nestsOpenedLinks = nests; Library.shared.restore(before) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = titles.enumerated().map { i, title in
            Tab(url: addressed.contains(i) ? base?.appendingPathComponent(title) ?? URL(string: "http://127.0.0.1:9/everyday/\(i)") : nil, title: title, spaceID: space)
        }
        manager.adopt(tabs, in: space)
        if let first = tabs.first { manager.select(first) }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        defer { controller.window?.close() }
        await settle()
        try await body(controller, tabs)
    }

    /// Brings the window to the front and waits until the window manager has finished placing it. A new window can be
    /// moved or tiled a moment after it appears. A resize mid-drag would move the row a held pointer aims at.
    private func settleForDrag(_ controller: BrowserWindowController) async {
        controller.window?.orderFrontRegardless()
        var last = controller.window?.frame
        var still = 0
        for _ in 0..<150 {
            try? await Task.sleep(for: .milliseconds(20))
            let now = controller.window?.frame
            if now == last {
                still += 1
                if still == 15 { return }
            } else {
                last = now
                still = 0
            }
        }
    }

    /// Lets what the window queued on the main queue run, a few turns deep, so the views have caught up: each turn
    /// waits behind everything queued before it.
    private func settle() async {
        for _ in 0..<3 {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in DispatchQueue.main.async { done.resume() } }
        }
    }

    /// Waits for `condition`, looking every 20 ms, for `seconds` of looking. Counted in looks, not by the clock: a busy
    /// Mac can hold up the main thread for seconds, and what's waited for needs it too.
    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    private func untilAsync(_ seconds: Double = 10, _ condition: () async -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return await condition()
    }

    /// The window as drawn: the sidebar's rows top to bottom, the favorites' tiles, and the page on the card.
    /// Rows read "Title"; a lit row starts with "*", a pinned page's row that isn't loaded with "~", a split row
    /// joins its pages with "|", a folder reads "▾Name" open or "▸Name" shut. Tiles read the same, "+" for an open one.
    private struct Screen: CustomStringConvertible {
        var rows: [String]
        var favorites: [String]
        var page: Tab?
        var isEmpty: Bool
        /// The lit rows and tiles by title, a tile's "+" left off.
        var lit: [String] {
            (rows + favorites).filter { $0.hasPrefix("*") }.map { let title = $0.dropFirst(); return String(title.hasPrefix("+") ? title.dropFirst() : title) }
        }
        var description: String { "rows \(rows) favorites \(favorites) page \(page?.displayTitle ?? "none")\(isEmpty ? " empty" : "")" }
    }

    private func screen(_ controller: BrowserWindowController) async -> Screen {
        await settle()
        // A space switch slides the new list in over the old one; it's the list once the slide is done.
        _ = await until { !controller.sidebar.debugIsHandingOff }
        let sidebar = controller.sidebar, list = sidebar.list, manager = controller.tabManager
        sidebar.layoutSubtreeIfNeeded()
        var rows: [String] = []
        for item in list.debugItems {
            var name: String
            var view: NSView?
            switch item {
            case .tab(let id):
                guard let tab = manager.tab(with: id) else { rows.append("?gone"); continue }
                name = manager.panes(of: tab).map(\.displayTitle).joined(separator: "|")
                view = list.row(for: tab)
            case .bookmark(let id):
                let ids = Library.shared.pinnedSplit(containing: id).map(\.ids) ?? [id]
                name = ids.compactMap { Library.shared.bookmark($0)?.title }.joined(separator: "|")
                view = list.row(forBookmark: id)
                if let row = view as? TabRowView, row.isUnloaded { name = "~" + name }
            case .folder(let id):
                guard let folder = Library.shared.folder(id) else { rows.append("?gone"); continue }
                name = (folder.isOpen ? "▾" : "▸") + folder.name
                view = list.row(forFolder: id)
            case .tabGroup(let id):
                name = "group:" + (manager.group(id)?.name ?? "?")
                view = list.groupRow(id)
            default:
                continue
            }
            if (view as? InteractiveView)?.isSelected == true { name = "*" + name }
            rows.append(name)
        }
        var tiles: [FavoriteTile] = []
        func walk(_ view: NSView) {
            for sub in view.subviews where !sub.isHidden {
                if let tile = sub as? FavoriteTile, tile.bookmark != nil { tiles.append(tile) } else { walk(sub) }
            }
        }
        walk(sidebar.favorites)
        tiles.sort { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
        let favorites = tiles.map { tile in
            (tile.isSelected ? "*" : "") + (tile.isOpen ? "+" : "") + (tile.bookmark?.title ?? "")
        }
        let page = (controller.root.card.webView as? BrowserWebView)?.owner
        return Screen(rows: rows, favorites: favorites, page: controller.root.isEmpty ? nil : page, isEmpty: controller.root.isEmpty)
    }

    /// The pages on the pane cards that show, left to right, top to bottom.
    private func paneTabs(_ controller: BrowserWindowController) async -> [Tab] {
        await settle()
        controller.root.layoutSubtreeIfNeeded()
        return controller.root.paneCards.filter { !$0.isHidden && $0.webView != nil }
            .sorted { ($0.frame.minY, $0.frame.minX) < ($1.frame.minY, $1.frame.minX) }
            .compactMap { ($0.webView as? BrowserWebView)?.owner }
    }

    private func panes(_ controller: BrowserWindowController) async -> [String] {
        await paneTabs(controller).map(\.displayTitle)
    }

    /// The sidebar's rows read as `expected`.
    private func expectRows(_ controller: BrowserWindowController, _ expected: [String], sourceLocation: SourceLocation = #_sourceLocation) async {
        let shown = await screen(controller)
        #expect(shown.rows == expected, "\(shown)", sourceLocation: sourceLocation)
    }

    /// The pane cards show `expected`.
    private func expectPanes(_ controller: BrowserWindowController, _ expected: [String], sourceLocation: SourceLocation = #_sourceLocation) async {
        // A split's second page can come a moment after the first on a busy Mac.
        _ = await untilAsync { await self.panes(controller) == expected }
        let shown = await panes(controller)
        #expect(shown == expected, sourceLocation: sourceLocation)
    }

    /// The pane cards show the tabs `expected` gives, these very tabs: a page that loads may rename them meanwhile.
    private func expectPanes(_ controller: BrowserWindowController, tabs expected: () -> [Tab], sourceLocation: SourceLocation = #_sourceLocation) async {
        func same(_ shown: [Tab]) -> Bool { shown.count == expected().count && zip(shown, expected()).allSatisfy { $0 === $1 } }
        _ = await untilAsync { same(await self.paneTabs(controller)) }
        let shown = await paneTabs(controller)
        #expect(same(shown), "\(shown.map(\.displayTitle)) for \(expected().map(\.displayTitle))", sourceLocation: sourceLocation)
    }

    /// The tab on screen: lit in the sidebar, on the card, and the one selected.
    private func expectShown(_ tab: Tab, in controller: BrowserWindowController, _ comment: String = "",
                             sourceLocation: SourceLocation = #_sourceLocation) async {
        let shown = await screen(controller)
        #expect(controller.tabManager.selectedTab === tab, "\(comment) selected \(controller.tabManager.selectedTab?.displayTitle ?? "none")", sourceLocation: sourceLocation)
        #expect(shown.page === tab, "\(comment) \(shown)", sourceLocation: sourceLocation)
        #expect(shown.lit == [controller.tabManager.panes(of: tab).map(\.displayTitle).joined(separator: "|")], "\(comment) \(shown)", sourceLocation: sourceLocation)
    }

    private func pin(_ title: String, at base: URL? = nil) throws -> Bookmark {
        try #require(Library.shared.addBookmark(url: base?.appendingPathComponent(title) ?? URL(string: "http://127.0.0.1:9/everyday/pin/\(title)")!, title: title, to: space))
    }

    /// Pages each titled by their address, so a tab opened under that name keeps it: one that can't load takes its
    /// site's name from the error page, whenever that comes.
    private func namedPages() throws -> LocalPageServer {
        try LocalPageServer { _, path in .html("<title>\(path.dropFirst())</title><p>\(path.dropFirst())") }
    }

    private func favorite(_ title: String) -> Bookmark {
        Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/everyday/fav/\(title)")!, title: title,
                                   in: Library.shared.profileID(ofSpace: space))
    }

    private func favoriteTile(_ controller: BrowserWindowController, _ id: UUID) -> FavoriteTile? {
        var found: FavoriteTile?
        func walk(_ view: NSView) {
            for sub in view.subviews {
                if let tile = sub as? FavoriteTile, tile.bookmark?.id == id { found = tile } else { walk(sub) }
            }
        }
        walk(controller.sidebar.favorites)
        return found
    }

    // MARK: Closing tabs (specs/tabs.md, Closing)

    /// tabs.md: "⌘W on a tab you opened yourself (⌘T, New Tab), before you switched tabs → the tab you were on."
    @Test func commandTThenCommandWGoesBackToTheTabYouWereOn() async throws {
        try await inWindow(["A", "B", "C", "D"]) { controller, tabs in
            controller.listSelect(tabs[2])
            controller.listSelect(tabs[1])
            await expectShown(tabs[1], in: controller)
            controller.newTab(nil)
            #expect(controller.commandBar.isVisible && controller.commandBar.mode == .newTab)
            controller.commandBar.debugType("http://127.0.0.1:9/everyday/new")
            controller.commandBar.debugEnter()
            #expect(!controller.commandBar.isVisible)
            let opened = try #require(controller.tabManager.selectedTab)
            #expect(!tabs.contains { $0 === opened })
            await expectShown(opened, in: controller, "the new tab")
            controller.closeTab(nil)
            await expectShown(tabs[1], in: controller, "after ⌘W")
            await expectRows(controller, ["A", "*B", "C", "D"])
        }
    }

    enum ReturnPlace: String, CaseIterable { case pin, favorite, pinInFolder, pinnedSplit }

    /// tabs.md: "⌘W on a tab you opened yourself … → the tab you were on", when that was a pinned page, a favorite,
    /// a pin in a folder or a page of a pinned split.
    @Test(arguments: ReturnPlace.allCases)
    func commandTThenCommandWGoesBackToThePinOrFavoriteYouWereOn(place: ReturnPlace) async throws {
        try await inWindow(["A", "B", "C"]) { controller, tabs in
            let mark: Bookmark
            var halves: [UUID] = []
            switch place {
            case .pin: mark = try pin("Pinned")
            case .favorite: mark = favorite("Favorite")
            case .pinInFolder:
                mark = try pin("Filed")
                let folder = try #require(Library.shared.addFolder(named: "Folder", with: [mark.id], in: space))
                Library.shared.setFolderOpen(folder.id, true)
            case .pinnedSplit:
                let left = try pin("Left")
                mark = try pin("Right")
                halves = [left.id, mark.id]
                controller.dropOnMiddle(.pinned(mark.id), onto: .pinned(left.id), onRight: true)
            }
            // The setup was an event of its own: ⌘Z below undoes the close, not the split too.
            let undo = controller.sidebarUndo
            if undo.groupingLevel > 0 { undo.endUndoGrouping(); undo.beginUndoGrouping() }
            controller.sidebar.list.reload(animated: false)
            controller.listSelect(tabs[2])
            controller.listOpenBookmark(mark)
            let page = try #require(controller.tabManager.bookmarkTab(for: mark.id))
            // Lit by its pin's or favorite's name: the page's own title changes as it loads (here to the error page's).
            let name = place == .pinnedSplit ? "Left|Right" : mark.title
            // A split shows its pages side by side, the half you were on lit with them.
            let shownAs = { (comment: String) async in
                #expect(controller.tabManager.selectedTab === page, "\(comment)")
                if place == .pinnedSplit {
                    await self.expectPanes(controller, tabs: { halves.compactMap { controller.tabManager.bookmarkTab(for: $0) } })
                    #expect(controller.tabManager.panes(of: page).count == 2, "\(comment)")
                } else {
                    #expect(await self.screen(controller).page === page, "\(comment)")
                }
                let shown = await self.screen(controller)
                #expect(shown.lit == [name], "\(comment) \(shown)")
            }
            await shownAs("\(place) opened")
            controller.newTab(nil)
            controller.commandBar.debugType("http://127.0.0.1:9/everyday/new")
            controller.commandBar.debugEnter()
            let opened = try #require(controller.tabManager.selectedTab)
            #expect(opened !== page)
            await expectShown(opened, in: controller, "\(place) the new tab")
            controller.closeTab(nil)
            #expect(opened.isClosed)
            await shownAs("\(place) after ⌘W")
            // ⌘Z brings the new tab back; ⌘W on it goes back there again.
            controller.sidebarUndo.undo()
            let back = try #require(controller.tabManager.selectedTab)
            #expect(back !== page && back.url == opened.url)
            controller.closeTab(nil)
            #expect(back.isClosed)
            await shownAs("\(place) after ⌘Z and ⌘W")
        }
    }

    /// tabs.md: "A tab back with ⌘Z or ⇧⌘T → as one you just opened: ⌘W before you switch goes back to the tab you
    /// were on." It comes back at its old place.
    @Test(arguments: [true, false])
    func aReopenedTabClosesBackToTheTabYouWereOn(byUndo: Bool) async throws {
        try await inWindow(["A", "B", "C", "D"]) { controller, tabs in
            let reopen = { if byUndo { controller.sidebarUndo.undo() } else { controller.reopenClosedTab(nil) } }
            controller.listSelect(tabs[2])
            controller.listSelect(tabs[1])
            controller.newTab(nil)
            controller.commandBar.debugType("http://127.0.0.1:9/everyday/new")
            controller.commandBar.debugEnter()
            let opened = try #require(controller.tabManager.selectedTab)
            let place = try #require(controller.tabManager.tabs(in: space).firstIndex { $0 === opened })
            controller.closeTab(nil)
            await expectShown(tabs[1], in: controller, "after ⌘W")
            reopen()
            let back = try #require(controller.tabManager.selectedTab)
            #expect(back !== tabs[1] && back.url == opened.url)
            #expect(controller.tabManager.tabs(in: space).firstIndex { $0 === back } == place, "back at its old place")
            await expectShown(back, in: controller, "reopened")
            controller.closeTab(nil)
            await expectShown(tabs[1], in: controller, "after reopening and ⌘W")
            await expectRows(controller, ["A", "*B", "C", "D"])
            // Switched away and back since: the tab below, as for any tab you switched to.
            reopen()
            let again = try #require(controller.tabManager.selectedTab)
            #expect(again.url == opened.url)
            controller.listSelect(tabs[3])
            controller.listSelect(again)
            controller.closeTab(nil)
            await expectShown(tabs[2], in: controller, "after switching")
        }
    }

    /// tabs.md: "A tab back with ⌘Z or ⇧⌘T → as one you just opened", for a pinned page or favorite: ⌘W goes back
    /// to the tab you were on when it came back.
    @Test(arguments: [true, false])
    func aReopenedPinnedPageClosesBackToTheTabYouWereOn(favorite isFavorite: Bool) async throws {
        try await inWindow(["A", "B", "C"]) { controller, tabs in
            let mark = try isFavorite ? favorite("Favorite") : pin("Pinned")
            controller.sidebar.list.reload(animated: false)
            controller.listOpenBookmark(mark)
            controller.closeTab(nil)
            #expect(controller.tabManager.bookmarkTab(for: mark.id) == nil)
            controller.listSelect(tabs[2])
            controller.reopenClosedTab(nil)
            let back = try #require(controller.tabManager.bookmarkTab(for: mark.id))
            await expectShown(back, in: controller, "reopened")
            controller.closeTab(nil)
            await expectShown(tabs[2], in: controller, "after ⌘W")
        }
    }

    /// splits.md: "⌘Z after closing one page of a split → the split comes back on the same side"; ⌘W on it again
    /// shows the rest of the split, as before.
    @Test func aReopenedPageOfASplitClosesBackToTheSplit() async throws {
        try await inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            manager.makeSplit(tabs[1], with: tabs[2])
            controller.listSelect(tabs[2])
            controller.closeTab(nil)
            #expect(manager.selectedTab === tabs[1])
            controller.sidebarUndo.undo()
            let back = try #require(manager.selectedTab)
            #expect(back.displayTitle == "C")
            #expect(manager.split(for: tabs[1])?.ids == [tabs[1].id, back.id])
            controller.closeTab(nil)
            await expectShown(tabs[1], in: controller, "after ⌘W")
            await expectRows(controller, ["A", "*B"])
        }
    }

    /// tabs.md: "⌘W on a tab opened from another tab, before you switched tabs yourself → the next tab that opener
    /// opened, else the opener."
    @Test func aLinkOpenedInFrontClosesBackToItsPage() async throws {
        try await inWindow(["A", "B", "C"]) { controller, tabs in
            controller.listSelect(tabs[1])
            controller.tab(tabs[1], openURL: URL(string: "http://127.0.0.1:9/everyday/front")!, disposition: .foregroundTab)
            let link = try #require(controller.tabManager.selectedTab)
            #expect(link !== tabs[1])
            await expectShown(link, in: controller, "the link")
            #expect(await screen(controller).rows.count == 4)
            controller.closeTab(nil)
            await expectShown(tabs[1], in: controller, "after ⌘W")
            await expectRows(controller, ["A", "*B", "C"])
        }
    }

    /// tabs.md: links opened behind land below their page in reading order; "⌘W on any other tab you switched to →
    /// the tab below, else the one above".
    @Test func aLinkOpenedBehindThenClosedGoesToTheNext() async throws {
        try await inWindow(["A", "B", "C"]) { controller, tabs in
            controller.listSelect(tabs[1])
            for name in ["one", "two"] {
                controller.tab(tabs[1], openURL: URL(string: "http://127.0.0.1:9/everyday/\(name)")!, disposition: .backgroundTab)
            }
            await expectShown(tabs[1], in: controller, "links behind leave the page in front")
            let list = controller.tabManager.tabs(in: space)
            #expect(list.count == 5)
            let one = list[2], two = list[3]
            #expect(list[4] === tabs[2], "the links land under their page, in order")
            controller.listSelect(one)
            await expectShown(one, in: controller)
            controller.closeTab(nil)
            await expectShown(two, in: controller, "the next link")
            controller.closeTab(nil)
            await expectShown(tabs[2], in: controller, "the tab below")
            await expectRows(controller, ["A", "B", "*C"])
        }
    }

    /// tabs.md: "⌘W on the last tab of a space → the space's most recent page, else the space shows empty."
    @Test func closingTheLastTabOfASpace() async throws {
        try await inWindow(["Last"]) { controller, tabs in
            let mark = try pin("Recent")
            controller.listOpenBookmark(mark)
            let page = try #require(controller.tabManager.bookmarkTab(for: mark.id))
            controller.listSelect(tabs[0])
            controller.closeTab(nil)
            await expectShown(page, in: controller, "the space's recent page")
            await expectRows(controller, ["*Recent"])
            // The pinned page closed too: nothing left, and the space shows empty.
            controller.closeTab(nil)
            let shown = await screen(controller)
            #expect(shown.isEmpty, "\(shown)")
            #expect(shown.lit.isEmpty, "\(shown)")
            #expect(shown.rows == ["~Recent"])
            #expect(controller.tabManager.currentSpaceID == space)
        }
    }

    // MARK: Pinned tabs and favorites (specs/tabs.md, specs/pinning.md)

    enum PinPlace: String, CaseIterable { case top, openFolder, foldedSection, foldedInFolder, shutFolder }

    /// tabs.md: "⌘W on a pinned tab or favorite → it unloads and stays"; pinning.md: the same in a folded section and
    /// under a shut folder. Closed with ⌘W or the row's ×, its row stays where it was, unloaded, and the tab you
    /// were on is the one shown.
    @Test(arguments: PinPlace.allCases, [true, false])
    func aClosedPinnedTabStaysWhereItShows(place: PinPlace, byButton: Bool) async throws {
        let collapsed = SidebarListView.debugCollapsed
        defer { SidebarListView.debugCollapsed = collapsed }
        try await inWindow(["Tab"]) { controller, tabs in
            let mark = try pin("Pinned")
            var folder: BookmarkFolder?
            if place == .openFolder || place == .foldedInFolder || place == .shutFolder {
                folder = try #require(Library.shared.addFolder(named: "Folder", with: [mark.id], in: space))
                Library.shared.setFolderOpen(folder!.id, place != .shutFolder)
            }
            SidebarListView.debugCollapsed = place == .foldedSection || place == .foldedInFolder ? [space.uuidString] : []
            // The pointer on the sidebar: a folded or shut row closed under it stays until it leaves.
            controller.sidebar.list.debugHover(true)
            controller.sidebar.list.reload(animated: false)
            controller.listOpenBookmark(mark)
            let page = try #require(controller.tabManager.bookmarkTab(for: mark.id))
            await expectShown(page, in: controller, "opened")
            let open = await screen(controller).rows
            let label = "\(place) byButton=\(byButton)"
            if byButton {
                let row = try #require(controller.sidebar.list.row(forBookmark: mark.id) as? TabRowView, "\(label)")
                row.onClose?()
            } else {
                controller.closeTab(nil)
            }
            #expect(page.isClosed, "\(label)")
            #expect(Library.shared.bookmark(mark.id) != nil, "\(label)")
            let shown = await screen(controller)
            let expected = open.map { $0 == "*Pinned" ? "~Pinned" : $0 == "Tab" ? "*Tab" : $0 }
            #expect(shown.rows == expected, "\(label): before \(open), after \(shown)")
            #expect(shown.page === tabs[0], "\(label): \(shown)")
            // Opened again and closed with its × while the tab is the one shown: the same.
            controller.listOpenBookmark(mark)
            controller.listSelect(tabs[0])
            let row = try #require(controller.sidebar.list.row(forBookmark: mark.id) as? TabRowView, "\(label)")
            row.onClose?()
            #expect(controller.tabManager.bookmarkTab(for: mark.id) == nil, "\(label)")
            await expectShown(tabs[0], in: controller, "\(label) closed from behind")
            let behind = await screen(controller)
            #expect(behind.rows == expected, "\(label) closed from behind: \(behind)")
        }
    }

    /// tabs.md: "⌘W on a pinned tab or favorite → it unloads and stays". Closed with ⌘W or its tile's ×, the tile
    /// stays in Favorites, no longer open, and the tab you were on is shown.
    @Test(arguments: [true, false])
    func aClosedFavoriteStaysInFavorites(byButton: Bool) async throws {
        try await inWindow(["Tab"]) { controller, tabs in
            let mark = favorite("Favorite")
            await settle()
            #expect(await screen(controller).favorites == ["Favorite"])
            controller.sidebar.favorites.onOpen?(mark)
            let page = try #require(controller.tabManager.bookmarkTab(for: mark.id))
            #expect(await screen(controller).page === page)
            #expect(await screen(controller).favorites == ["*+Favorite"])
            if byButton { try #require(favoriteTile(controller, mark.id)).onClose?() } else { controller.closeTab(nil) }
            #expect(page.isClosed)
            let shown = await screen(controller)
            #expect(shown.favorites == ["Favorite"], "\(shown)")
            #expect(shown.page === tabs[0], "\(shown)")
            #expect(shown.rows == ["*Tab"], "\(shown)")
        }
    }

    // MARK: Reopening (specs/tabs.md, Reopening)

    /// tabs.md: "⇧⌘T for a tab → back in its own window, at its old place".
    @Test func shiftCommandTBringsBackAClosedTabInItsPlace() async throws {
        try await inWindow(["A", "B", "C"]) { controller, tabs in
            controller.listSelect(tabs[1])
            controller.closeTab(nil)
            await expectRows(controller, ["A", "*C"])
            controller.reopenClosedTab(nil)
            let back = try #require(controller.tabManager.selectedTab)
            #expect(back.displayTitle == "B")
            await expectShown(back, in: controller, "reopened")
            await expectRows(controller, ["A", "*B", "C"])
        }
    }

    /// tabs.md: "⇧⌘T after ⌘W on a pinned page or favorite → it loads again in its own row".
    @Test func shiftCommandTBringsBackAClosedPinnedTabInItsRow() async throws {
        try await inWindow(["Tab"]) { controller, tabs in
            let mark = try pin("Pinned")
            controller.listOpenBookmark(mark)
            controller.closeTab(nil)
            await expectRows(controller, ["~Pinned", "*Tab"])
            controller.reopenClosedTab(nil)
            let back = try #require(controller.tabManager.bookmarkTab(for: mark.id))
            await expectShown(back, in: controller, "reopened")
            await expectRows(controller, ["*Pinned", "Tab"])
        }
    }

    /// tabs.md: "⇧⌘T → whatever closed last comes back, app-wide: a tab, a tab of a closed window, or a whole window."
    @Test func shiftCommandTBringsBackAClosedWindow() async throws {
        let windows = WindowManager.shared
        defer { windows.forgetClosedForTesting() }
        windows.forgetClosedForTesting()
        try await inWindow(["Front"]) { front, _ in
            let url = URL(string: "http://127.0.0.1:9/everyday/window")!
            let closing = windows.newWindow(url: url, showCommandBar: false, placement: .behind)
            let id = try #require(closing.tabManager.selectedTab?.id)
            closing.window?.close()
            await settle()
            #expect(!windows.controllers.contains { $0 === closing })
            #expect(windows.canReopenLastClosed(from: front.tabManager))
            front.reopenClosedTab(nil)
            let back = try #require(windows.controllers.first { $0.tabManager.allTabs.contains { $0.id == id } })
            defer { back.window?.close() }
            #expect(back.window?.isVisible == true)
            let tab = try #require(back.tabManager.selectedTab)
            #expect(tab.id == id)
            await expectShown(tab, in: back, "in the window that came back")
            #expect(front.tabManager.allTabs.count == 1)
        }
    }

    // MARK: Spaces (specs/spaces.md, Making and switching)

    /// A window with "A1" and "A2" in the first space and "B1" and "B2" in another, the second of each last used.
    private func inTwoSpaces(_ body: (BrowserWindowController, [Tab], [Tab], UUID) async throws -> Void) async throws {
        try await inWindow(["A1", "A2"]) { controller, first in
            let manager = controller.tabManager
            let other = Library.shared.addSpace(name: "Other").id
            // Right after the first, whatever spaces another suite left.
            if let after = Library.shared.spaces.drop(while: { $0.id != space }).dropFirst().first?.id { Library.shared.moveSpace(other, before: after) }
            let second = ["B1", "B2"].map { title in Tab(url: nil, title: title, spaceID: other) }
            manager.adopt(second, in: other)
            manager.switchToSpace(other)
            controller.listSelect(second[1])
            manager.switchToSpace(space)
            controller.listSelect(first[1])
            await settle()
            try await body(controller, first, second, other)
        }
    }

    private func spaceItem(_ number: Int) -> NSMenuItem {
        let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.selectSpaceByNumber(_:)), keyEquivalent: "")
        item.tag = number
        return item
    }

    /// spaces.md: "⌃1–⌃9 → that space" and "⌥⌘→ / ⌥⌘← → next or previous space". Each switch shows that space's rows
    /// and the tab you were on there.
    @Test func switchingSpacesByKeysShowsThatSpacesTabsAndSelection() async throws {
        try await inTwoSpaces { controller, first, second, other in
            let spaces = controller.tabManager.listedSpaces.map(\.id)
            let number = try #require(spaces.firstIndex(of: other)) + 1
            let home = try #require(spaces.firstIndex(of: space)) + 1
            controller.selectSpaceByNumber(spaceItem(number))
            #expect(controller.tabManager.currentSpaceID == other)
            await expectRows(controller, ["B1", "*B2"])
            await expectShown(second[1], in: controller, "⌃\(number)")
            controller.selectSpaceByNumber(spaceItem(home))
            await expectRows(controller, ["A1", "*A2"])
            await expectShown(first[1], in: controller, "⌃\(home)")
            if number == home + 1 {
                controller.nextSpace(nil)
                await expectRows(controller, ["B1", "*B2"])
                await expectShown(second[1], in: controller, "⌥⌘→")
                controller.previousSpace(nil)
                await expectShown(first[1], in: controller, "⌥⌘←")
            }
        }
    }

    /// The space editor goes with its space: leaving a new space by key closes it and keeps the space, so a later Esc
    /// can't take away a space you've left.
    @Test func leavingANewSpaceByKeyClosesItsEditorAndKeepsTheSpace() async throws {
        let store = Tutorial.store
        Tutorial.store = UserDefaults(suiteName: "EverydayFlowsTests.\(UUID().uuidString)")!
        defer { Tutorial.store = store }
        try await inWindow(["A"]) { controller, _ in
            defer { SpaceEditorPanel.current?.close() }
            let home = controller.tabManager.currentSpaceID
            controller.newSpace(nil)
            let made = controller.tabManager.currentSpaceID
            #expect(made != home)
            #expect(SpaceEditorPanel.current?.spaceID == made)
            controller.tabManager.switchToSpace(home)
            await settle()
            #expect(SpaceEditorPanel.current == nil)
            #expect(Library.shared.space(made) != nil)
        }
    }

    /// `change` as one ⌘Z step of its own: the test host has no events to end one.
    private func step(_ controller: BrowserWindowController, _ change: () -> Void) {
        let undo = controller.sidebarUndo
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        change()
        undo.endUndoGrouping()
    }

    /// Esc on a new space takes its own ⌘Z step away too: ⌘Z is then for what came before, whichever profile the space
    /// was made on.
    @Test func escOnANewSpaceLeavesTheChangeBeforeItToUndo() async throws {
        let store = Tutorial.store
        Tutorial.store = UserDefaults(suiteName: "EverydayFlowsTests.\(UUID().uuidString)")!
        let profile = Library.shared.addProfile(name: "New space test")
        defer {
            Tutorial.store = store
            Library.shared.removeProfile(profile.id)
            Library.shared.finishedRemovingProfile(profile.id)
        }
        for onOther in [false, true] {
            try await inWindow(["A"]) { controller, _ in
                defer { SpaceEditorPanel.current?.close() }
                let home = controller.tabManager.currentSpaceID
                if onOther { Library.shared.setProfile(profile.id, forSpace: home) }
                let name = try #require(Library.shared.space(home)).name
                step(controller) { controller.libraryChange("Rename") { Library.shared.renameSpace(home, to: "Renamed") } }
                let library = Library.shared.snapshot
                step(controller) { controller.newSpace(nil) }
                #expect(controller.tabManager.currentSpaceID != home && controller.sidebarUndo.undoActionName == "New Space")
                try #require(SpaceEditorPanel.current).cancel()
                #expect(Library.shared.snapshot == library && controller.tabManager.currentSpaceID == home)
                #expect(controller.sidebarUndo.undoActionName == "Rename")
                #expect(!controller.sidebarUndo.canRedo)
                controller.sidebarUndo.undo()
                #expect(Library.shared.space(home)?.name == name)
            }
        }
    }

    /// A new space you keep: ⌘Z takes it away and ⇧⌘Z brings it back.
    @Test func undoTakesAwayANewSpaceAndRedoBringsItBack() async throws {
        let store = Tutorial.store
        Tutorial.store = UserDefaults(suiteName: "EverydayFlowsTests.\(UUID().uuidString)")!
        defer { Tutorial.store = store }
        try await inWindow(["A"]) { controller, _ in
            defer { SpaceEditorPanel.current?.close() }
            step(controller) { controller.newSpace(nil) }
            let made = controller.tabManager.currentSpaceID
            SpaceEditorPanel.current?.close()
            controller.sidebarUndo.undo()
            #expect(Library.shared.space(made) == nil && controller.sidebarUndo.redoActionName == "New Space")
            controller.sidebarUndo.redo()
            #expect(Library.shared.space(made) != nil && controller.sidebarUndo.undoActionName == "New Space")
        }
    }

    /// spaces.md: "Swipe sideways on the sidebar → the next space slides in with your fingers … calling it off goes
    /// back"; let go past half and the sidebar shows that space's rows and selection.
    @Test func swipingTheSidebarShowsTheNextSpace() async throws {
        try await inTwoSpaces { controller, first, second, other in
            let spaces = controller.tabManager.listedSpaces.map(\.id)
            let here = try #require(spaces.firstIndex(of: space))
            try #require(spaces.indices.contains(here + 1) && spaces[here + 1] == other)
            let sidebar = controller.sidebar
            let width = sidebar.bounds.width
            let start = ProcessInfo.processInfo.systemUptime
            // A finger to the left past half: the next space.
            sidebar.touchSwipeBegan()
            for step in 1...6 { sidebar.touchSwipeMoved(by: -width * 0.12, at: start + Double(step) * 0.05) }
            sidebar.touchSwipeEnded(velocity: 0, cancelled: false)
            #expect(controller.tabManager.currentSpaceID == other)
            await expectRows(controller, ["B1", "*B2"])
            await expectShown(second[1], in: controller, "after the swipe")
            // And back to the right.
            sidebar.touchSwipeBegan()
            for step in 1...6 { sidebar.touchSwipeMoved(by: width * 0.12, at: start + 1 + Double(step) * 0.05) }
            sidebar.touchSwipeEnded(velocity: 0, cancelled: false)
            #expect(controller.tabManager.currentSpaceID == space)
            await expectRows(controller, ["A1", "*A2"])
            await expectShown(first[1], in: controller, "swiped back")
            // Called off: it stays.
            sidebar.touchSwipeBegan()
            sidebar.touchSwipeMoved(by: -width * 0.3, at: start + 2)
            sidebar.touchSwipeEnded(velocity: 0, cancelled: true)
            #expect(controller.tabManager.currentSpaceID == space)
            await expectRows(controller, ["A1", "*A2"])
        }
    }

    /// spaces.md: a swipe between spaces, landed or called off, leaves the page live: in its window and shown,
    /// visible to its scripts, its animation frames running, and a script's scroll on a pushState visit taking effect
    /// (GitHub scrolls to the top that way).
    @Test func aSpaceSwipeLeavesThePageLive() async throws {
        let spa = """
        <title>A</title><body style='margin:0'><div style='height:6000px'></div>
        <script>window.go = () => { history.pushState({}, '', '#b'); requestAnimationFrame(() => scrollTo(0, 0)); };</script>
        """
        try await pages(["a": spa]) { urls in
            let a = try #require(urls["a"])
            try await pageWindow(a) { controller, tab in
                #expect(await settled(tab, at: a))
                let web = try #require(tab.webView)
                // On screen, in front: only then does WebKit run a page's animation frames. Covered by other test
                // processes' windows in a full run, there's nothing to check.
                controller.window?.orderFrontRegardless()
                guard await until(5, { controller.window?.occlusionState.contains(.visible) == true }) else { return }
                if controller.tabManager.listedSpaces.count < 2 {
                    _ = Library.shared.addSpace(name: "Next")
                    await settle()
                }
                let spaces = controller.tabManager.listedSpaces.map(\.id)
                let here = try #require(spaces.firstIndex(of: space))
                let next: CGFloat = spaces.indices.contains(here + 1) ? -1 : 1
                let sidebar = controller.sidebar
                let width = sidebar.bounds.width
                var clock = ProcessInfo.processInfo.systemUptime
                @MainActor func swipe(_ dx: CGFloat, cancelled: Bool = false) {
                    sidebar.touchSwipeBegan()
                    for _ in 1...6 { clock += 0.05; sidebar.touchSwipeMoved(by: dx / 6, at: clock) }
                    sidebar.touchSwipeEnded(velocity: 0, cancelled: cancelled)
                }
                @MainActor func js(_ source: String) async throws -> Any? {
                    try await web.callAsyncJavaScript(source, arguments: [:], in: nil, contentWorld: .page)
                }
                @MainActor func expectLive(_ when: String) async throws {
                    #expect(web.window === controller.window && !web.isHiddenOrHasHiddenAncestor && web.alphaValue == 1, "\(when)")
                    for view in controller.root.paneCards + [controller.root.emptyHint] {
                        #expect(view.layer?.animation(forKey: "spaceSwipe") == nil && view.layer?.mask == nil, "\(when): a page still held")
                    }
                    #expect(controller.root.swipeIncoming.isHidden && controller.root.swipeLeaving.isHidden, "\(when): a picture over the page")
                    let seen = try await js("""
                    return await new Promise(done => {
                      let frames = 0; const start = performance.now();
                      const tick = () => { frames++; if (performance.now() - start < 500) requestAnimationFrame(tick); else done([document.visibilityState, frames]); };
                      requestAnimationFrame(tick);
                      setTimeout(() => done([document.visibilityState, frames]), 1500);
                    });
                    """) as? [Any]
                    #expect(seen?.first as? String == "visible", "\(when): \(String(describing: seen))")
                    #expect(((seen?.last as? NSNumber)?.intValue ?? 0) > 10, "\(when): \(String(describing: seen))")
                    _ = try await js("scrollTo(0, 3000)")
                    try await Task.sleep(for: .milliseconds(200))
                    _ = try await js("go()")
                    #expect(await untilAsync(2) { ((try? await js("return scrollY")) as? NSNumber)?.doubleValue == 0 }, "\(when): the script's scroll")
                }

                try await expectLive("before")
                // Over and back, landing both times.
                swipe(next * width * 0.7)
                #expect(controller.tabManager.currentSpaceID != space)
                try await Task.sleep(for: .seconds(1.5))
                swipe(-next * width * 0.7)
                #expect(controller.tabManager.currentSpaceID == space)
                try await Task.sleep(for: .seconds(2.5))
                try await expectLive("after landing")
                // Pulled partway and called off.
                swipe(next * width * 0.3, cancelled: true)
                #expect(controller.tabManager.currentSpaceID == space)
                try await Task.sleep(for: .seconds(1.5))
                try await expectLive("after calling it off")
            }
        }
    }

    // MARK: Picked rows (specs/tabs.md, Picked rows)

    /// A press near the bottom of the tab list, below its rows.
    private func pressBelowTheRows(_ controller: BrowserWindowController, clicks: Int = 1, flags: NSEvent.ModifierFlags = [],
                                   at time: TimeInterval = 0) throws -> NSEvent {
        let window = try #require(controller.window)
        let scroll = try #require(controller.sidebar.list.enclosingScrollView)
        let y = scroll.isFlipped ? scroll.bounds.maxY - 20 : scroll.bounds.minY + 20
        let point = scroll.convert(NSPoint(x: scroll.bounds.midX, y: y), to: nil)
        return try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: flags, timestamp: time,
                                               windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
    }

    /// tabs.md: "A press on empty sidebar space … → the picked rows let go"; nothing opens or scrolls, and a
    /// double-click there still opens a new tab.
    @Test func aPressOnEmptySidebarSpaceLetsGoOfPickedRows() async throws {
        let doubleClick = SidebarView.doubleClickOpensNewTab
        SidebarView.doubleClickOpensNewTab = true
        defer { SidebarView.doubleClickOpensNewTab = doubleClick }
        try await inWindow(["A", "B", "C"]) { controller, tabs in
            let sidebar = controller.sidebar, list = sidebar.list, manager = controller.tabManager
            let scroll = try #require(list.enclosingScrollView)
            list.selectAll(nil)
            #expect(list.marked.count == 3)
            sidebar.letGoOfPickedRows(for: try pressBelowTheRows(controller, flags: .command))
            sidebar.letGoOfPickedRows(for: try pressBelowTheRows(controller, flags: .shift))
            #expect(list.marked.count == 3, "⌘ and ⇧ keep them")
            let scrolled = scroll.contentView.bounds.origin
            sidebar.letGoOfPickedRows(for: try pressBelowTheRows(controller))
            #expect(list.marked.isEmpty)
            #expect(manager.selectedTab === tabs[0])
            #expect(manager.tabs(in: space).count == 3)
            #expect(scroll.contentView.bounds.origin == scrolled)
            #expect(!controller.commandBar.isVisible)
            await expectRows(controller, ["*A", "B", "C"])
            // The second click of a double-click there does what Settings says.
            list.selectAll(nil)
            sidebar.mouseDown(with: try pressBelowTheRows(controller, clicks: 2))
            #expect(list.marked.isEmpty)
            #expect(controller.commandBar.isVisible && controller.commandBar.mode == .newTab)
            controller.commandBar.dismiss()
        }
    }

    /// tabs.md: "A plain click on a row with rows picked → they let go, and that row's page is selected and shown."
    @Test func aPlainClickOnARowGoesToJustThatOne() async throws {
        try await inWindow(["A", "B", "C"]) { controller, tabs in
            let list = controller.sidebar.list
            let window = try #require(controller.window)
            list.selectAll(nil)
            #expect(list.marked.count == 3)
            let row = try #require(list.row(for: tabs[2]) as? TabRowView)
            let point = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
            let click = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            row.onClick?(click)
            #expect(list.marked.isEmpty)
            #expect(controller.tabManager.selectedTab === tabs[2])
            await expectRows(controller, ["A", "B", "*C"])
        }
    }

    /// tabs.md: "Switching spaces → the picked rows let go."
    @Test func switchingSpacesLetsGoOfPickedRows() async throws {
        try await inTwoSpaces { controller, _, _, other in
            let list = controller.sidebar.list
            let spaces = controller.tabManager.listedSpaces.map(\.id)
            let number = try #require(spaces.firstIndex(of: other)) + 1
            let home = try #require(spaces.firstIndex(of: space)) + 1
            list.selectAll(nil)
            #expect(list.marked.count == 2)
            controller.selectSpaceByNumber(spaceItem(number))
            await expectRows(controller, ["B1", "*B2"])
            #expect(list.marked.isEmpty)
            controller.selectSpaceByNumber(spaceItem(home))
            await expectRows(controller, ["A1", "*A2"])
            #expect(list.marked.isEmpty)
        }
    }

    // MARK: Double-clicks on a ×

    /// A press and release on `view`, at the middle of `place`: the `count`th click in a row there.
    private func click(_ view: InteractiveView, over place: NSView, count: Int, at time: TimeInterval) throws {
        let point = place.convert(NSPoint(x: place.bounds.midX, y: place.bounds.midY), to: nil)
        try click(view, point: point, count: count, at: time)
    }

    private func click(_ view: NSView, point: NSPoint, count: Int, at time: TimeInterval, throughWindow: Bool = false) throws {
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: time, windowNumber: view.window?.windowNumber ?? 0,
                                            context: nil, eventNumber: 0, clickCount: count, pressure: type == .leftMouseDown ? 1 : 0))
        }
        if throughWindow {
            let window = try #require(view.window)
            window.sendEvent(try event(.leftMouseDown))
            window.sendEvent(try event(.leftMouseUp))
            return
        }
        view.mouseDown(with: try event(.leftMouseDown))
        view.mouseUp(with: try event(.leftMouseUp))
    }

    /// pinning.md: "Double-click the × of a pinned tab or favorite → its page unloads, once"; a double-click on the
    /// row itself still renames it.
    @Test func aDoubleClickOnAPinsCloseButtonOnlyUnloadsIt() async throws {
        try await inWindow(["A", "B"], addressed: [0]) { controller, tabs in
            let manager = controller.tabManager, list = controller.sidebar.list
            manager.bookmarkTab(tabs[0], in: space)
            let pin = try #require(tabs[0].bookmarkID)
            manager.select(tabs[1])
            _ = tabs[0].ensureWebView()
            await settle()
            controller.sidebar.layoutSubtreeIfNeeded()
            let row = try #require(list.row(forBookmark: pin) as? TabRowView)
            row.isHovered = true
            row.layoutSubtreeIfNeeded()
            #expect(!row.closeButton.isHidden)
            let start = ProcessInfo.processInfo.systemUptime
            try click(row.closeButton, over: row.closeButton, count: 1, at: start)
            let unloaded = await until { row.isUnloaded }
            #expect(unloaded && row.closeButton.isHidden)
            // The × has gone: the second click lands on the row.
            try click(row, over: row.closeButton, count: 2, at: start + 0.1)
            #expect(!row.isRenaming)
            #expect(manager.bookmarkTab(for: pin) == nil, "it doesn't open again")
            try click(row, over: row, count: 2, at: start + 60)
            #expect(row.isRenaming)
        }
    }

    /// pinning.md: "Double-click Back to Pinned Page → the page goes back and stays loaded"; a click on the × after that
    /// unloads it. `slowly`: going back holds up the second click for longer than a double-click may take.
    @Test(arguments: [false, true]) func aDoubleClickOnBackToPinnedPageOnlyGoesBack(slowly: Bool) async throws {
        try await inWindow(["A", "B"], addressed: [1]) { controller, tabs in
            let manager = controller.tabManager
            manager.bookmarkTab(tabs[1], in: space)
            let pin = try #require(tabs[1].bookmarkID)
            tabs[1].load(URL(string: "http://127.0.0.1:9/elsewhere")!)
            await settle()
            controller.sidebar.layoutSubtreeIfNeeded()
            let row = try #require(controller.sidebar.list.row(forBookmark: pin) as? TabRowView)
            row.isHovered = true
            row.layoutSubtreeIfNeeded()
            #expect(!row.closeButton.isHidden && row.closeButton.toolTip == "Back to Pinned Page")
            var holds = slowly
            let token = tabs[1].changed.observe { change in
                guard holds, change == .url else { return }
                holds = false
                Thread.sleep(forTimeInterval: NSEvent.doubleClickInterval)
            }
            defer { token.cancel() }
            let start = ProcessInfo.processInfo.systemUptime
            try click(row.closeButton, over: row.closeButton, count: 1, at: start)
            #expect(!holds)
            // The second click finds a × there.
            controller.sidebar.list.refreshRows()
            #expect(row.closeButton.toolTip == "Unload Page")
            try click(row.closeButton, over: row.closeButton, count: 2, at: start + 0.1)
            try await Task.sleep(for: .seconds(NSEvent.doubleClickInterval))
            #expect(manager.bookmarkTab(for: pin) === tabs[1] && tabs[1].isLoaded)
            // Nothing answers there: the row settles with the error page.
            let back = await until { !row.isAway && row.closeButton.toolTip == "Unload Page" }
            #expect(back)
            try click(row.closeButton, over: row.closeButton, count: 1, at: start + 60)
            let unloaded = await until { manager.bookmarkTab(for: pin) == nil }
            #expect(unloaded)
        }
    }

    @Test(arguments: [false, true])
    func successiveCloseClicksReachTheNextRowWithoutMovingThePointer(activePage: Bool) async throws {
        let server = try namedPages()
        defer { server.stop() }
        let base = try await server.start()
        try await inWindow(["Keep", "B", "C", "D", "Left", "Right"], addressed: activePage ? [1] : [], at: base) { controller, tabs in
            let manager = controller.tabManager, list = controller.sidebar.list
            manager.move(tabs[2], to: 2, nesting: .under(tabs[1].id))
            manager.makeSplit(tabs[4], with: tabs[5])
            manager.select(tabs[0])
            if activePage {
                manager.select(tabs[1])
                let loaded = await until { tabs[1].pageShows && tabs[1].webView?.isLoading == false }
                try #require(loaded)
            }
            await settle()
            controller.window?.orderFront(nil)
            controller.sidebar.layoutSubtreeIfNeeded()
            let row = try #require(list.row(for: tabs[1]) as? TabRowView)
            row.isHovered = true
            row.layoutSubtreeIfNeeded()
            let button = row.closeButton
            let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
            let pointer = InteractiveView.debugPointerInWindow, active = SidebarView.appIsActive
            let held = InteractiveView.heldButtons
            InteractiveView.debugPointerInWindow = { point }
            InteractiveView.heldButtons = { activePage ? 1 : 0 }
            SidebarView.appIsActive = { true }
            defer {
                InteractiveView.debugPointerInWindow = pointer
                InteractiveView.heldButtons = held
                SidebarView.appIsActive = active
            }

            let parent = try #require(list.superview)
            let start = ProcessInfo.processInfo.systemUptime
            for i in 1...3 {
                let next = try #require(list.row(for: tabs[i]) as? TabRowView)
                let hit = try #require(list.hitTest(parent.convert(point, from: nil)) as? InteractiveView)
                try #require(hit === next.closeButton)
                try click(hit, point: point, count: i, at: start + Double(i) * 0.04, throughWindow: true)
                #expect(tabs[i].isClosed)
                #expect(manager.tabs(in: space).count == tabs.count - i)
            }
            let split = try #require(list.row(for: tabs[4]) as? TabRowView)
            #expect(list.hitTest(parent.convert(point, from: nil)) === split.closeButton)
            #expect(split.closingPage === tabs[5])
            if !activePage { #expect(manager.selectedTab === tabs[0]) }
            let selected = try #require(manager.selectedTab)
            #expect(!selected.isClosed)
        }
    }

    /// tabs.md: "Double-click the × of the last tab in the list → only that tab closes"; a double-click that begins on
    /// the empty space still opens a new tab.
    @Test func aDoubleClickOnTheLastTabsCloseButtonOnlyClosesIt() async throws {
        let doubleClick = SidebarView.doubleClickOpensNewTab
        SidebarView.doubleClickOpensNewTab = true
        defer { SidebarView.doubleClickOpensNewTab = doubleClick }
        try await inWindow(["A", "B", "C"]) { controller, tabs in
            let sidebar = controller.sidebar, manager = controller.tabManager
            sidebar.layoutSubtreeIfNeeded()
            let row = try #require(sidebar.list.row(for: tabs[2]) as? TabRowView)
            row.isHovered = true
            row.layoutSubtreeIfNeeded()
            #expect(!row.closeButton.isHidden)
            let start = ProcessInfo.processInfo.systemUptime
            try click(row.closeButton, over: row.closeButton, count: 1, at: start)
            let closed = await until { manager.tabs(in: space).count == 2 }
            #expect(closed)
            sidebar.mouseDown(with: try pressBelowTheRows(controller, clicks: 2, at: start + 0.1))
            #expect(!controller.commandBar.isVisible)
            sidebar.mouseDown(with: try pressBelowTheRows(controller, clicks: 2, at: start + 60))
            #expect(controller.commandBar.isVisible && controller.commandBar.mode == .newTab)
            controller.commandBar.dismiss()
        }
    }

    // MARK: A pinned page that moves on in the background (specs/pinning.md)

    /// pinning.md: "A pinned tab wanders off its address, or gets back to it, while you're on another tab → its row and
    /// its × say so at once."
    @Test func aPinsRowFollowsItsPageInTheBackground() async throws {
        try await inWindow(["A", "B"], addressed: [1]) { controller, tabs in
            let manager = controller.tabManager
            manager.bookmarkTab(tabs[1], in: space)
            let pin = try #require(tabs[1].bookmarkID)
            await settle()
            controller.sidebar.layoutSubtreeIfNeeded()
            let row = try #require(controller.sidebar.list.row(forBookmark: pin) as? TabRowView)
            #expect(!row.isAway && row.closeButton.toolTip == "Unload Page")
            tabs[1].load(URL(string: "http://127.0.0.1:9/elsewhere")!)
            await settle()
            #expect(row.isAway && row.pinName == "B" && row.closeButton.toolTip == "Back to Pinned Page")
            row.onClose?()
            await settle()
            #expect(!row.isAway && row.pinName == nil && row.closeButton.toolTip == "Unload Page")
            #expect(manager.bookmarkTab(for: pin) === tabs[1] && manager.selectedTab === tabs[0])
        }
    }

    /// The same for a later page of a pinned split.
    @Test func aPinnedSplitsRowFollowsItsPagesInTheBackground() async throws {
        try await inWindow(["A", "B", "C"], addressed: [1, 2]) { controller, tabs in
            let manager = controller.tabManager
            manager.makeGroup([tabs[1], tabs[2]], shape: TileShape(regions: [.left, .right]))
            manager.bookmarkTab(tabs[1], in: space)
            let pin = try #require(tabs[1].bookmarkID)
            manager.select(tabs[0])
            await settle()
            // Side by side they loaded, and have landed on their pinned pages.
            for page in tabs[1...] { page.landingUntil = nil }
            controller.sidebar.layoutSubtreeIfNeeded()
            let row = try #require(controller.sidebar.list.row(forBookmark: pin) as? TabRowView)
            #expect(row.awayParts == [false, false])
            tabs[2].load(URL(string: "http://127.0.0.1:9/elsewhere")!)
            await settle()
            #expect(row.awayParts == [false, true])
            tabs[2].load(URL(string: "http://127.0.0.1:9/everyday/2")!)
            await settle()
            #expect(row.awayParts == [false, false])
        }
    }

    /// pinning.md: "A site that sends a pinned page on as it loads → …": its row never says it wandered.
    @Test func aPinSentOnAsItLoadsHasntWandered() async throws {
        try await inWindow(["A"]) { controller, _ in
            let manager = controller.tabManager
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/everyday/mail")!, title: "Mail", to: space)).id
            let tab = Tab(url: nil, title: "Mail", spaceID: space)
            manager.adoptBookmarkTab(tab, bookmarkID: pin)
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.layoutSubtreeIfNeeded()
            let row = try #require(controller.sidebar.list.row(forBookmark: pin) as? TabRowView)
            #expect(row.tab === tab)
            var wandered = false
            let token = tab.changed.observe { _ in
                Task {
                    await settle()
                    if row.isAway { wandered = true }
                }
            }
            defer { token.cancel() }
            tab.ensureWebView().loadHTMLString("<title>Mail</title><script>history.replaceState(null, '', '/inbox')</script>Mail",
                                               baseURL: URL(string: "http://127.0.0.1:9/everyday/mail")!)
            let loading = await until { tab.isLoading }
            #expect(loading)
            tab.settleLandingIfLoading()
            let landed = await until(10) { !tab.isLoading && tab.pinnedLanding?.path == "/inbox" }
            #expect(landed && tab.url?.path == "/inbox")
            await settle()
            #expect(!wandered && !row.isAway)
        }
    }

    // MARK: Split view (specs/splits.md)

    private func menuItem(_ title: String, in menu: NSMenu) -> NSMenuItem? {
        for item in menu.items {
            if item.title == title { return item }
            if let sub = item.submenu, let found = menuItem(title, in: sub) { return found }
        }
        return nil
    }

    /// splits.md: Open in Split View opens on the right; × on one part closes that page and the one left takes the
    /// row's place; ⌘W in a split closes the page you're in; Separate Tabs gives each page its row, the selection
    /// staying.
    @Test func splitViewOpensClosesOnePageAndSeparates() async throws {
        try await inWindow(["A", "B", "C"]) { controller, tabs in
            let manager = controller.tabManager
            controller.listSelect(tabs[0])
            let open = try #require(menuItem("Open in Split View", in: SidebarMenus.itemMenu(for: .tab((tabs[2]).id), controller: controller)))
            NSApp.sendAction(try #require(open.action), to: open.target, from: open)
            await expectRows(controller, ["*A|C", "B"])
            await expectPanes(controller, ["A", "C"])
            // The × on C's part: C goes, A is a plain tab in the row's place.
            controller.listClose(tabs[2])
            await expectRows(controller, ["*A", "B"])
            await expectPanes(controller, ["A"])
            await expectShown(tabs[0], in: controller, "one page closed")
            // ⌘W on the page you're in of a split: only it closes; the other stays shown where the row was.
            manager.makeSplit(tabs[0], with: tabs[1])
            controller.listSelect(tabs[1])
            await expectRows(controller, ["*A|B"])
            controller.closeTab(nil)
            await expectRows(controller, ["*A"])
            await expectShown(tabs[0], in: controller, "⌘W in a split")
            // Separate Tabs: each page its own row, the one you're in still shown.
            let other = manager.newTab(url: nil, spaceID: space, select: false, title: "D")
            manager.makeSplit(tabs[0], with: other)
            controller.listSelect(tabs[0])
            await expectRows(controller, ["*A|D"])
            controller.closeSplitView(nil)
            #expect(manager.split(for: tabs[0]) == nil)
            await expectRows(controller, ["*A", "D"])
            await expectShown(tabs[0], in: controller, "separated")
            await expectPanes(controller, ["A"])
        }
    }

    // MARK: Folders and dragging (specs/pinning.md, Folders; specs/tabs.md, Touch)

    /// The row of `tab`, laid out.
    private func shownRow(_ tab: Tab, in controller: BrowserWindowController) throws -> TabRowView {
        let list = controller.sidebar.list
        list.layoutSubtreeIfNeeded()
        return try #require(list.row(for: tab) as? TabRowView)
    }

    /// Picks up `tab`'s row and lets go at `target` (window points) as a finger does, through the list's own drag.
    /// `hold`: rests there until the split is offered, a row's half lit or the page's hint up, as such a drop needs.
    /// `grab`: how far across the row it's picked up, a split row's left half under 0.5.
    private func drag(_ tab: Tab, to target: NSPoint, in controller: BrowserWindowController, hold: Bool = false,
                      grab: CGFloat = 0.5, beforeRelease: (() -> Void)? = nil) async throws {
        let row = try shownRow(tab, in: controller)
        let window = try #require(controller.window)
        let start = row.convert(NSPoint(x: row.bounds.width * grab, y: row.bounds.midY), to: nil)
        // The drop goes to the app's frontmost window under the point: another window there (a test's, the host's)
        // would take it. This one comes in front only where it's covered, so a drag behind still finds it.
        func inFront(at point: NSPoint) {
            if SidebarListView.window(at: window.convertPoint(toScreen: point)) !== controller { window.orderFrontRegardless() }
        }
        inFront(at: start)
        inFront(at: target)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(row.onDragStart?(down) == true)
        for step in 1...4 {
            finger.move(to: NSPoint(x: start.x, y: start.y + (target.y - start.y) * CGFloat(step) / 4))
        }
        finger.move(to: target)
        if hold {
            let list = controller.sidebar.list, hint = controller.root.splitDropHint
            let offered = await until {
                inFront(at: target)
                finger.move(to: target)
                return hint.isShowing && hint.drop != nil || list.subviews.contains { ($0 as? TabRowView)?.splitDropSide != nil }
            }
            #expect(offered, "the split is offered before letting go")
        }
        // Nothing waits between here and the drop, so no window can come over it meanwhile.
        inFront(at: target)
        #expect(SidebarListView.window(at: window.convertPoint(toScreen: target)) === controller, "the drop lands in this window")
        beforeRelease?()
        finger.release(at: target)
        await settle()
    }

    /// Picks up `tab`'s row and moves the finger through `points`, then lets go at the last, as a nudge does.
    /// `beforeRelease` reads the held drag's own target before the drop.
    private func drag(_ tab: Tab, through points: [NSPoint], in controller: BrowserWindowController,
                      beforeRelease: (() -> Void)? = nil) async throws {
        let row = try shownRow(tab, in: controller)
        let window = try #require(controller.window)
        let start = row.convert(NSPoint(x: row.bounds.width * 0.5, y: row.bounds.midY), to: nil)
        window.orderFrontRegardless()
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [],
                                                   timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil,
                                                   eventNumber: 0, clickCount: 1, pressure: 1))
        let finger = TouchCarry()
        TouchCarry.starting = finger
        #expect(row.onDragStart?(down) == true)
        for point in points { finger.move(to: point) }
        beforeRelease?()
        finger.release(at: try #require(points.last))
        await settle()
    }

    /// A window point a little inside the top edge of `view`.
    private func topOf(_ view: NSView) -> NSPoint {
        let frame = view.convert(view.bounds, to: nil)
        return NSPoint(x: frame.midX, y: frame.maxY - 3)
    }

    /// Scrolls the sidebar's list to its bottom and pins the space name there. Returns the offset it scrolled to.
    @discardableResult
    private func scrollListToBottom(_ controller: BrowserWindowController) throws -> CGFloat {
        controller.sidebar.layoutSubtreeIfNeeded()
        let list = controller.sidebar.list
        list.layoutSubtreeIfNeeded()
        let scroll = try #require(list.enclosingScrollView)
        let clip = scroll.contentView
        let offset = max(0, list.frame.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: 0, y: offset))
        scroll.reflectScrolledClipView(clip)
        list.pinHeader()
        controller.sidebar.layoutSubtreeIfNeeded()
        return offset
    }

    /// tabs.md: "A finger and the mouse drag a row the same way: reorder". The rows show the new order after the drop.
    @Test func draggingARowReordersWhatTheSidebarShows() async throws {
        try await inWindow(["A", "B", "C", "D"]) { controller, tabs in
            // Behind the other windows: a drag finds the list under the pointer among the windows on screen.
            controller.window?.orderBack(nil)
            controller.window?.layoutIfNeeded()
            await expectRows(controller, ["*A", "B", "C", "D"])
            try await drag(tabs[3], to: topOf(try shownRow(tabs[1], in: controller)), in: controller)
            await expectRows(controller, ["*A", "D", "B", "C"])
            #expect(controller.tabManager.tabs(in: space).map(\.displayTitle) == ["A", "D", "B", "C"])
            await expectShown(tabs[0], in: controller, "after the drop")
        }
    }

    /// Many picked rows dropped higher up: they land together in their order, one ⌘Z puts them back, and the sidebar is
    /// redrawn a few times rather than once for each row.
    @Test func draggingManyPickedRowsRedrawsTheSidebarAFewTimes() async throws {
        let names = (0..<12).map { "T\($0)" }
        try await inWindow(names) { controller, tabs in
            controller.window?.orderBack(nil)
            controller.window?.layoutIfNeeded()
            let list = controller.sidebar.list, picked = Array(tabs[2...10])
            list.mark(pages: picked)
            var reloads = 0
            try await drag(tabs[4], to: topOf(try shownRow(tabs[1], in: controller)), in: controller) { reloads = list.debugReloads }
            #expect(list.debugReloads - reloads < picked.count, "\(list.debugReloads - reloads) redraws")
            #expect(controller.tabManager.tabs(in: space).map(\.displayTitle) == ["T0"] + names[2...10] + ["T1", "T11"])
            controller.sidebarUndo.undo()
            #expect(controller.tabManager.tabs(in: space).map(\.displayTitle) == names)
        }
    }

    /// A group's last tab moved down and back up inside its own row is let go where it was picked up. It stays in
    /// the group, and the order does not change.
    @Test func nudgingTheLastTabOfAGroupDownAndUpKeepsItInTheGroup() async throws {
        try await inWindow(["A", "B", "C", "D", "E"]) { controller, tabs in
            await settleForDrag(controller)
            controller.window?.orderBack(nil)
            controller.window?.layoutIfNeeded()
            let manager = controller.tabManager
            let group = try #require(manager.makeGroup(with: [tabs[1], tabs[2]], name: "Reading"))
            await settle()
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.layoutSubtreeIfNeeded()
            let row = try shownRow(tabs[2], in: controller)
            let frame = row.convert(row.bounds, to: nil)
            // A slip of a few points across is less than a full step, so it is still the tab's own place.
            let slip: CGFloat = 8
            let down = NSPoint(x: frame.midX - slip, y: frame.midY - frame.height * 0.3)
            let up = NSPoint(x: frame.midX - slip, y: frame.midY + frame.height * 0.3)
            try await drag(tabs[2], through: [down, up], in: controller) {
                #expect(controller.sidebar.list.debugDragSection() == "tabs")
                #expect(controller.sidebar.list.debugDragDropIndex() == 2, "the nudge resolves to the tab's own place")
            }
            #expect(manager.tabs(inGroup: group).map(\.id) == [tabs[1].id, tabs[2].id],
                    "the last tab stays in the group")
            #expect(manager.tabs(in: space).map(\.id) == tabs.map(\.id), "the order does not change")
        }
    }

    /// The last tab let go below the group leaves it, as it should.
    @Test func draggingTheLastTabOfAGroupBelowItTakesItOut() async throws {
        try await inWindow(["A", "B", "C", "D", "E"]) { controller, tabs in
            await settleForDrag(controller)
            controller.window?.orderBack(nil)
            controller.window?.layoutIfNeeded()
            let manager = controller.tabManager
            let group = try #require(manager.makeGroup(with: [tabs[1], tabs[2]], name: "Reading"))
            await settle()
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.layoutSubtreeIfNeeded()
            let last = try shownRow(tabs[4], in: controller)
            let frame = last.convert(last.bounds, to: nil)
            try await drag(tabs[2], through: [NSPoint(x: frame.midX, y: frame.minY - 6)], in: controller)
            #expect(tabs[2].groupID == nil, "below the group, the tab leaves it")
            #expect(manager.tabs(inGroup: group).map(\.id) == [tabs[1].id])
            #expect(manager.tabs(in: space).map(\.id) == [tabs[0].id, tabs[1].id, tabs[3].id, tabs[4].id, tabs[2].id])
        }
    }

    /// The same index, but the pointer is below the tab's own row: the tab still leaves the group. The no-op is the
    /// row, not only the index.
    @Test func aSameIndexDropJustOutsideTheRowTakesTheTabOutOfTheGroup() async throws {
        try await inWindow(["A", "B", "C", "D", "E"]) { controller, tabs in
            await settleForDrag(controller)
            controller.window?.orderBack(nil)
            controller.window?.layoutIfNeeded()
            let manager = controller.tabManager
            let group = try #require(manager.makeGroup(with: [tabs[1], tabs[2]], name: "Reading"))
            await settle()
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.layoutSubtreeIfNeeded()
            let cRow = try shownRow(tabs[2], in: controller)
            let dRow = try shownRow(tabs[3], in: controller)
            let cFrame = cRow.convert(cRow.bounds, to: nil)
            let dFrame = dRow.convert(dRow.bounds, to: nil)
            let gap = NSPoint(x: cFrame.midX, y: (cFrame.minY + dFrame.maxY) / 2)
            try await drag(tabs[2], through: [gap], in: controller) {
                #expect(controller.sidebar.list.debugDragSection() == "tabs")
                #expect(controller.sidebar.list.debugDragDropIndex() == 2, "the drop resolves to the same index")
            }
            #expect(tabs[2].groupID == nil, "outside the row, the tab leaves the group")
            #expect(manager.tabs(inGroup: group).map(\.id) == [tabs[1].id])
            #expect(manager.tabs(in: space).map(\.id) == tabs.map(\.id))
        }
    }

    /// With Pinned scrolled far down, a tab carried over a Favorite card is the card's drop, not a pinned row's. The
    /// card sits above the space's name as it is drawn now, not where the name sat before the list scrolled.
    @Test func aTabDroppedOnAFavoriteCardWhilePinnedIsScrolledBecomesAFavorite() async throws {
        try await inWindow(["A", "B", "C"], addressed: [0, 1, 2]) { controller, tabs in
            await settleForDrag(controller)
            controller.window?.orderBack(nil)
            for i in 1...30 { _ = try pin("P\(i)") }
            let favorite = favorite("Favourite")
            await settle()
            let offset = try scrollListToBottom(controller)
            #expect(offset > 200, "a long Pinned list scrolls, offset \(offset)")
            #expect(controller.sidebar.list.headerView?.superview === controller.sidebar.list.enclosingScrollView,
                    "the name is pinned at the top")
            let tile = try #require(favoriteTile(controller, favorite.id))
            let frame = tile.convert(tile.bounds, to: nil)
            let target = NSPoint(x: frame.midX, y: frame.midY)
            try await drag(tabs[2], to: target, in: controller) {
                #expect(controller.sidebar.favorites.isDropTarget,
                        "the card takes the drop at offset \(offset), point \(target)")
            }
            await settle()
            let made = try #require(tabs[2].bookmarkID)
            #expect(Library.shared.isFavorite(made), "the tab became a favorite")
            #expect(controller.sidebar.favorites.tileIDs.contains(made))
            #expect(!controller.tabManager.tabs(in: space).contains { $0 === tabs[2] }, "it left the tabs")
        }
    }

    /// The same with a pinned tile and Pinned tabs as tiles on: the tile takes the drop, not the rows under it.
    @Test func aTabDroppedOnAPinnedTileWhilePinnedIsScrolledBecomesATile() async throws {
        let saved = SidebarView.pinnedTabsAsTiles
        defer { SidebarView.pinnedTabsAsTiles = saved }
        SidebarView.pinnedTabsAsTiles = true
        try await inWindow(["A", "B", "C"], addressed: [0, 1, 2]) { controller, tabs in
            await settleForDrag(controller)
            controller.window?.orderBack(nil)
            _ = favorite("Favourite")
            let tilePin = try pin("Tile")
            for i in 1...16 {
                let a = try pin("F\(i)a"), b = try pin("F\(i)b")
                _ = try #require(Library.shared.addFolder(named: "Folder \(i)", with: [a.id, b.id], in: space))
            }
            controller.reloadPinnedTiles()
            await settle()
            let offset = try scrollListToBottom(controller)
            #expect(offset > 200, "a long Pinned tree scrolls, offset \(offset)")
            #expect(controller.sidebar.list.headerView?.superview === controller.sidebar.list.enclosingScrollView,
                    "the name is pinned at the top")
            let tile = try #require(controller.sidebar.pinnedTiles.tile(for: tilePin.id))
            let frame = tile.convert(tile.bounds, to: nil)
            let target = NSPoint(x: frame.midX, y: frame.midY)
            try await drag(tabs[2], to: target, in: controller) {
                #expect(controller.sidebar.pinnedTiles.isDropTarget,
                        "the pinned tile takes the drop at offset \(offset), point \(target)")
            }
            await settle()
            let made = try #require(tabs[2].bookmarkID)
            #expect(Library.shared.spaceID(ofBookmark: made) == space, "the tab became a pinned page")
            #expect(controller.sidebar.pinnedTiles.tileIDs.contains(made))
            #expect(!Library.shared.isFavorite(made))
        }
    }

    /// tabs.md: a pinned page dragged into the tabs becomes a tab there, beside a split or onto it; its old pinned
    /// row leaves the list and draws nowhere.
    @Test func aPinnedPageDraggedIntoTheTabsLeavesNoRowBehind() async throws {
        for ontoSplit in [false, true] {
            try await inWindow(["Drive", "Doc", "Other"]) { controller, tabs in
                controller.window?.orderBack(nil)
                controller.window?.layoutIfNeeded()
                let manager = controller.tabManager, list = controller.sidebar.list
                manager.makeSplit(tabs[0], with: tabs[1])
                let mark = try pin("PDF")
                controller.listOpenBookmark(mark)
                let pdf = try #require(manager.bookmarkTab(for: mark.id))
                await expectRows(controller, ["*PDF", "Drive|Doc", "Other"])
                let split = try shownRow(tabs[0], in: controller)
                let frame = split.convert(split.bounds, to: nil)
                let target = ontoSplit ? NSPoint(x: frame.midX, y: frame.midY) : topOf(split)
                try await drag(pdf, to: target, in: controller)
                #expect(pdf.bookmarkID == nil, "ontoSplit \(ontoSplit)")
                #expect(!list.debugItems.contains { if case .bookmark = $0 { true } else { false } }, "ontoSplit \(ontoSplit)")
                #expect(list.debugStrayRows.isEmpty, "ontoSplit \(ontoSplit): \(list.debugStrayRows.map { ($0.title.stringValue, $0.frame) })")
                _ = await until(2) { false }
                #expect(list.debugStrayRows.isEmpty, "ontoSplit \(ontoSplit) after the slide: \(list.debugStrayRows.map { ($0.title.stringValue, $0.frame) })")
                #expect(list.row(for: pdf).map { !$0.isHidden } == true, "ontoSplit \(ontoSplit): the dropped page keeps a row that shows")
            }
        }
    }

    /// What a drop or a move can leave drawn in the list: a row no item owns, an item's row hidden or still faint, two
    /// rows on one spot, the sliding selection card or the page's drop hint. Looked at now and once the slides are done.
    private func expectNothingLeftOver(_ controller: BrowserWindowController, _ label: String, sourceLocation: SourceLocation = #_sourceLocation) async {
        let list = controller.sidebar.list
        for when in ["now", "after the slides"] {
            if when != "now" {
                // The slides are done: no row folding away or still moving, and the selection card put away.
                let settled = await until {
                    list.subviews.allSatisfy { view in
                        view.isHidden || (!((view as? SidebarRowView)?.isLeaving ?? false) && view.layer?.animationKeys()?.isEmpty != false
                            && !(view is SelectionCardView))
                    }
                }
                #expect(settled, "\(label): the slides settle", sourceLocation: sourceLocation)
                // The carried copy lands a moment after the rows stop, and only then shows the row under it.
                _ = await until(2) { itemViews(controller).allSatisfy { $0?.alphaValue == 1 } }
            }
            await settle()
            list.layoutSubtreeIfNeeded()
            #expect(list.debugStrayRows.isEmpty, "\(label) \(when): strays \(list.debugStrayRows.map { ($0.frame, ($0 as? TabRowView)?.tab?.displayTitle ?? "") })", sourceLocation: sourceLocation)
            for item in list.debugItems {
                let view: NSView?
                switch item {
                case .tab(let id): view = controller.tabManager.tab(with: id).flatMap(list.row(for:))
                case .bookmark(let id): view = list.row(forBookmark: id)
                case .folder(let id): view = list.row(forFolder: id)
                default: continue
                }
                // Right after the drop the landing row waits, clear, for the carried copy.
                #expect(view.map { !$0.isHiddenOrHasHiddenAncestor && (when == "now" || $0.alphaValue == 1) } == true, "\(label) \(when): \(item) shows", sourceLocation: sourceLocation)
            }
            let drawn = list.subviews.compactMap { $0 as? SidebarRowView }.filter { !$0.isHidden && !$0.isLeaving }
            for (i, a) in drawn.enumerated() {
                for b in drawn[(i + 1)...] where a.frame.insetBy(dx: 0, dy: 2).intersects(b.frame.insetBy(dx: 0, dy: 2)) {
                    Issue.record("\(label) \(when): rows on one spot \(a.frame) \(b.frame)", sourceLocation: sourceLocation)
                }
            }
            if when != "now" {
                #expect(!list.subviews.contains { $0 is SelectionCardView && !$0.isHidden }, "\(label): the sliding card is put away", sourceLocation: sourceLocation)
            }
            #expect(!controller.root.splitDropHint.isShowing, "\(label) \(when): no drop hint", sourceLocation: sourceLocation)
        }
    }

    /// The row of every tab, pinned page and folder the list holds; nil where one has no row.
    private func itemViews(_ controller: BrowserWindowController) -> [NSView?] {
        let list = controller.sidebar.list
        return list.debugItems.compactMap { item -> NSView?? in
            switch item {
            case .tab(let id): .some(controller.tabManager.tab(with: id).flatMap(list.row(for:)))
            case .bookmark(let id): .some(list.row(forBookmark: id))
            case .folder(let id): .some(list.row(forFolder: id))
            default: nil
            }
        }
    }

    /// A pinned Drive, loaded and on show, last of the pinned pages under PDF, with tabs Doc and Other: the owner's
    /// sidebar where a Drive row was left over the Tabs line.
    private func withPinnedDrive(_ body: (BrowserWindowController, _ drive: Tab, _ doc: Tab, _ other: Tab) async throws -> Void) async throws {
        let server = try namedPages()
        let base = try await server.start()
        defer { server.stop() }
        try await inWindow(["Doc", "Other"], addressed: [0, 1], at: base) { controller, tabs in
            await settleForDrag(controller)
            controller.window?.orderBack(nil)
            controller.window?.layoutIfNeeded()
            _ = try pin("PDF", at: base)
            let mark = try pin("Drive", at: base)
            controller.listOpenBookmark(mark)
            let drive = try #require(controller.tabManager.bookmarkTab(for: mark.id))
            await expectRows(controller, ["~PDF", "*Drive", "Doc", "Other"])
            try await body(controller, drive, tabs[0], tabs[1])
        }
    }

    /// A window point on `view`'s middle band, `share` of the way across.
    private func middleOf(_ view: NSView, across share: CGFloat) -> NSPoint {
        let frame = view.convert(view.bounds, to: nil)
        return NSPoint(x: frame.minX + frame.width * share, y: frame.midY)
    }

    /// splits.md: a pinned row dropped on a tab's middle, on its left half → the two side by side among the tabs, the
    /// pinned page on the left and on show; its pinned row leaves nothing behind.
    @Test func aPinnedPageDroppedOnATabsLeftHalfLeavesNoRowBehind() async throws {
        try await withPinnedDrive { controller, drive, doc, other in
            try await drag(drive, to: middleOf(try shownRow(doc, in: controller), across: 0.25), in: controller, hold: true)
            #expect(drive.bookmarkID == nil)
            #expect(controller.tabManager.split(for: drive)?.left == drive.id)
            await expectRows(controller, ["~PDF", "*\(drive.displayTitle)|\(doc.displayTitle)", other.displayTitle])
            await expectNothingLeftOver(controller, "onto Doc's left half")
        }
    }

    /// splits.md: Open in Split View on a tab while on a pinned page → the pinned row carries the two; dragged into
    /// the tabs, or unpinned with ⌘D or the menu, the split goes down among the tabs with the pinned page on the left.
    @Test(arguments: ["drag", "commandD", "menu"])
    func aPinnedPageSplitWithATabMovesIntoTheTabsLeavingNoRow(way: String) async throws {
        try await withPinnedDrive { controller, drive, doc, other in
            controller.splitWithUndo(drive, with: doc)
            controller.listSelect(drive)
            // The pinned row carries the tab beside it.
            await expectRows(controller, ["~PDF", "*Drive", other.displayTitle])
            await expectNothingLeftOver(controller, "\(way): split among the pins")
            switch way {
            case "drag": try await drag(drive, to: topOf(try shownRow(other, in: controller)), in: controller)
            case "commandD": controller.toggleBookmark(nil)
            default: controller.move(.pinned(try #require(drive.bookmarkID)), to: .tabs)
            }
            #expect(drive.bookmarkID == nil, "\(way)")
            #expect(controller.tabManager.split(for: drive)?.left == drive.id, "\(way)")
            await expectRows(controller, ["~PDF", "*\(drive.displayTitle)|\(doc.displayTitle)", other.displayTitle])
            await expectNothingLeftOver(controller, way)
        }
    }

    /// splits.md: a tab dropped on a pinned page's right half → a pinned split; that row dragged into the tabs → a
    /// split of tabs, the pinned page still on the left, and nothing left among the pins.
    @Test func aPinnedSplitDraggedIntoTheTabsLeavesNoRowBehind() async throws {
        try await withPinnedDrive { controller, drive, doc, other in
            try await drag(doc, to: middleOf(try shownRow(drive, in: controller), across: 0.75), in: controller, hold: true)
            #expect(drive.bookmarkID.flatMap(Library.shared.pinnedSplit(containing:)) != nil)
            await expectNothingLeftOver(controller, "pinned split made")
            controller.listSelect(drive)
            try await drag(drive, to: topOf(try shownRow(other, in: controller)), in: controller)
            _ = await until { drive.bookmarkID == nil }
            #expect(drive.bookmarkID == nil)
            #expect(controller.tabManager.split(for: drive)?.left == drive.id)
            await expectRows(controller, ["~PDF", "*\(drive.displayTitle)|\(doc.displayTitle)", other.displayTitle])
            await expectNothingLeftOver(controller, "pinned split into the tabs")
        }
    }

    /// splits.md: a pinned row dragged onto the page's left half → it opens there beside the tab on show, carried in
    /// the pinned row; the tab's own row leaves nothing behind.
    @Test func aPinnedPageDroppedOnThePageLeavesNoRowBehind() async throws {
        try await withPinnedDrive { controller, drive, doc, other in
            controller.listSelect(doc)
            await expectRows(controller, ["~PDF", "Drive", "*" + doc.displayTitle, other.displayTitle])
            let card = controller.root.card.convert(controller.root.card.bounds, to: nil)
            try await drag(drive, to: NSPoint(x: card.minX + card.width * 0.2, y: card.midY), in: controller, hold: true)
            _ = await until { controller.tabManager.split(for: drive) != nil }
            #expect(controller.tabManager.split(for: drive)?.left == drive.id)
            await expectRows(controller, ["~PDF", "*Drive", other.displayTitle])
            await expectNothingLeftOver(controller, "onto the page")
        }
    }

    /// The owner's flow: Drive split with a Doc among the pins, on show, and a pinned PDF dragged into the tabs.
    @Test func aPinnedPdfDraggedIntoTheTabsBesideAPinnedSplitLeavesNoRow() async throws {
        try await withPinnedDrive { controller, drive, doc, other in
            controller.splitWithUndo(drive, with: doc)
            let pdfMark = try #require(Library.shared.bookmarks(in: space).first { $0.title == "PDF" })
            controller.listOpenBookmark(pdfMark)
            let pdf = try #require(controller.tabManager.bookmarkTab(for: pdfMark.id))
            controller.listSelect(drive)
            await expectRows(controller, ["PDF", "*Drive", other.displayTitle])
            try await drag(pdf, to: topOf(try shownRow(other, in: controller)), in: controller)
            #expect(pdf.bookmarkID == nil)
            await expectRows(controller, ["*Drive", "PDF", "Other"])
            await expectNothingLeftOver(controller, "PDF into the tabs")
        }
    }

    /// tabs.md: a tab dragged up into Pinned is pinned there, onto a pinned page's half a pinned split; a split's row,
    /// picked up by either half or its middle, pins as a pinned split. Its old tab row leaves the list and draws nowhere.
    @Test(arguments: ["tab", "tabOntoPinnedHalf", "leftHalf", "rightHalf", "splitRow", "secondSplitRow", "splitRowBelowPins"])
    func aTabDraggedIntoPinnedLeavesNoRowBehind(way: String) async throws {
        let server = try namedPages()
        let base = try await server.start()
        defer { server.stop() }
        try await inWindow(["Drive", "Doc", "Other"], addressed: [0, 1, 2], at: base) { controller, tabs in
            await settleForDrag(controller)
            controller.window?.orderBack(nil)
            controller.window?.layoutIfNeeded()
            let manager = controller.tabManager
            let pdf = try pin("PDF")
            let split = !way.hasPrefix("tab")
            // The pages carried, the row picked up by the first, and the tabs that stay.
            let (moved, stays) = way == "secondSplitRow" ? ([tabs[1], tabs[2]], [tabs[0]]) : split ? ([tabs[0], tabs[1]], [tabs[2]]) : ([tabs[0]], [tabs[1], tabs[2]])
            if split { manager.makeSplit(moved[0], with: moved[1]) }
            controller.listSelect(way == "rightHalf" ? moved[1] : moved[0])
            let t = tabs.map(\.displayTitle)
            let rows = way == "secondSplitRow" ? [t[0], "*\(t[1])|\(t[2])"] : split ? ["*\(t[0])|\(t[1])", t[2]] : ["*" + t[0], t[1], t[2]]
            await expectRows(controller, ["~PDF"] + rows)
            let target = try #require(controller.sidebar.list.row(forBookmark: pdf.id))
            let frame = target.convert(target.bounds, to: nil)
            switch way {
            case "tabOntoPinnedHalf": try await drag(moved[0], to: middleOf(target, across: 0.25), in: controller, hold: true)
            case "leftHalf": try await drag(moved[0], to: topOf(target), in: controller, grab: 0.25)
            case "rightHalf": try await drag(moved[0], to: topOf(target), in: controller, grab: 0.75)
            case "splitRowBelowPins": try await drag(moved[0], to: NSPoint(x: frame.midX, y: frame.minY + 3), in: controller)
            default: try await drag(moved[0], to: topOf(target), in: controller)
            }
            #expect(moved.allSatisfy { $0.bookmarkID != nil }, "\(way)")
            if split || way == "tabOntoPinnedHalf" {
                #expect(moved[0].bookmarkID.flatMap(Library.shared.pinnedSplit(containing:)) != nil, "\(way)")
            }
            #expect(manager.tabs(in: space).map(\.displayTitle) == stays.map(\.displayTitle), "\(way)")
            await expectNothingLeftOver(controller, way)
        }
    }

    /// pinning.md: "New Folder … → a folder named New Folder, ready to rename"; shut, its pages go from the list and
    /// opened they're back; tabs.md: a row dragged "into a folder" is pinned there.
    @Test func aFolderIsMadeOpenedShutAndTakesADraggedTab() async throws {
        try await inWindow(["Tab", "Filed"], addressed: [1]) { controller, tabs in
            controller.window?.orderBack(nil)
            controller.window?.layoutIfNeeded()
            let mark = try pin("Pinned")
            controller.newFolder(with: [mark.id])
            let folder = try #require(Library.shared.folderID(containing: mark.id).flatMap(Library.shared.folder))
            await expectRows(controller, ["▾New Folder", "~Pinned", "*Tab", "Filed"])
            #expect(controller.window?.firstResponder is NSTextView, "its name ready to type")
            controller.window?.makeFirstResponder(nil)
            controller.listSetFolderOpen(folder.id, false)
            await expectRows(controller, ["▸New Folder", "*Tab", "Filed"])
            controller.listSetFolderOpen(folder.id, true)
            await expectRows(controller, ["▾New Folder", "~Pinned", "*Tab", "Filed"])
            // A tab let go in the gap at the top of the folder's first page: pinned in it, at its top.
            let child = try #require(controller.sidebar.list.row(forBookmark: mark.id))
            let childFrame = child.convert(child.bounds, to: nil)
            try await drag(tabs[1], to: NSPoint(x: childFrame.midX, y: childFrame.maxY - 2), in: controller)
            let filed = Library.shared.folder(folder.id)?.bookmarkIDs.compactMap { Library.shared.bookmark($0)?.title } ?? []
            #expect(filed.sorted() == ["Filed", "Pinned"], "\(filed)")
            let rows = await screen(controller).rows
            #expect(rows.first == "▾New Folder" && rows.count == 4 && rows.last == "*Tab" && rows.contains { $0.hasSuffix("Filed") }, "\(rows)")
            #expect(controller.tabManager.tabs(in: space).map(\.displayTitle) == ["Tab"])
        }
    }

    // MARK: The floating sidebar (specs/spaces.md, Sidebar)

    /// spaces.md: "Pointer at the sidebar's edge of the window while it's hidden → it slides out once", a menu from it
    /// keeps it out with the pointer away, and once the menu is gone it slides back.
    @Test func theFloatingSidebarComesOutStaysForItsMenuAndGoesAfter() async throws {
        try await inWindow(["A", "B"]) { controller, tabs in
            let root = controller.root
            root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
            // Over the page as it hides: with the Mac's own pointer level with the window, the edge would wait for it to leave.
            root.debugEdgePointer(NSPoint(x: 450, y: 300))
            root.setSidebarVisible(false, animated: false)
            root.layoutSubtreeIfNeeded()
            defer { root.debugEdgePointer(nil); MenuPanel.current?.close(animated: false) }
            #expect(!root.isSidebarFloatingVisible)
            root.debugEdgePointer(NSPoint(x: 2, y: 300))
            #expect(await until { root.isSidebarFloatingVisible }, "the edge brings it out")
            await expectRows(controller, ["*A", "B"])
            let row = try shownRow(tabs[0], in: controller)
            let menu = try #require(MenuPanel.show(menu: SidebarMenus.itemMenu(for: .tab((tabs[0]).id), controller: controller), from: row,
                                                   placement: .at(row.convert(NSPoint(x: 60, y: row.bounds.midY), to: nil))))
            root.debugEdgePointer(NSPoint(x: 700, y: 300))
            let later = ProcessInfo.processInfo.systemUptime + 5
            root.followPointer(at: later)
            root.followPointer(at: later + 1)
            #expect(root.isSidebarFloatingVisible, "its menu keeps it out")
            menu.close(animated: false)
            // The menu lets go of the sidebar once its close has gone through.
            await settle()
            root.followPointer(at: later + 2)
            root.followPointer(at: later + 3)
            #expect(!root.isSidebarFloatingVisible, "gone once the menu is")
        }
    }

    // MARK: Pages (specs/tabs.md, Back and Forward and New tabs; specs/shortcuts.md, Page)

    /// Local pages in a folder of their own, removed afterwards.
    private func pages(_ bodies: [String: String], _ body: ([String: URL]) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("everyday-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var urls: [String: URL] = [:]
        for (name, html) in bodies {
            let url = folder.appendingPathComponent("\(name).html")
            try html.write(to: url, atomically: true, encoding: .utf8)
            urls[name] = url
        }
        try await body(urls)
    }

    /// A window with one tab at `url`, selected.
    private func pageWindow(_ url: URL, _ body: (BrowserWindowController, Tab) async throws -> Void) async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: url, title: "Page", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 900, height: 600))
        defer { controller.window?.close() }
        await settle()
        try await body(controller, tab)
    }

    private func settled(_ tab: Tab, at url: URL) async -> Bool {
        await untilAsync { tab.webView?.url == url && tab.webView?.isLoading == false }
    }

    /// A two-finger trackpad scroll at `phase` (1 began, 2 changed, 4 ended), `dx` points sideways, at `time`.
    private func scroll(phase: Int64, dx: Int32 = 0, at time: TimeInterval) throws -> NSEvent {
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: dx, wheel3: 0))
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
        cg.timestamp = CGEventTimestamp(time * 1_000_000_000)
        return try #require(NSEvent(cgEvent: cg))
    }

    /// tabs.md: two fingers sideways on a page → the page slides off a picture of the page before, taken as it was
    /// left; "the trackpad taps once as it arms"; letting go goes back, and the picture gives way to the page.
    @Test func swipingBackSlidesOffThePictureOfThePageBeforeAndGoesBack() async throws {
        #if DEBUG
        let wasTracking = SwipeNavigator.swipeTrackingOverride
        SwipeNavigator.swipeTrackingOverride = true
        defer { SwipeNavigator.swipeTrackingOverride = wasTracking }
        #endif
        let wasOn = SwipeNavigator.isOn
        SwipeNavigator.isOn = true
        defer { SwipeNavigator.isOn = wasOn }
        try #require(SwipeNavigator.swipeTrackingEnabled && SwipeNavigator.isOn, "swiping between pages is off on this Mac")
        try await pages(["first": "<title>First</title><p>first", "second": "<title>Second</title><p>second"]) { urls in
            let first = try #require(urls["first"]), second = try #require(urls["second"])
            try await pageWindow(first) { controller, tab in
                #expect(await settled(tab, at: first))
                // Left once it's seen, as a person does.
                #expect(await until { tab.pageShows }, "the first page is seen")
                tab.load(second, by: .you)
                #expect(await settled(tab, at: second))
                #expect(tab.webView?.canGoBack == true)
                let page = try #require(tab.webView as? BrowserWebView)
                // The first page was pictured as it was left.
                let before = try #require(page.backForwardList.backItem)
                #expect(await until { page.snapshots.entry(for: before)?.image != nil }, "the page left is pictured")
                #expect(page.snapshots.bytes > 0 && page.snapshots.bytes <= SwipeSnapshots.budget)
                let swipe = page.swipeNavigator
                var taps = 0
                swipe.tap = { taps += 1 }
                // Nothing scrolls sideways where the fingers are, so the swipe needn't wait for the page to say so.
                let room: (left: Bool, right: Bool) = (false, false)
                let start = ProcessInfo.processInfo.systemUptime
                _ = swipe.handle(try scroll(phase: 1, dx: 2, at: start), room: room)
                var step = 0
                var pictureShown = false
                while !swipe.isArmed, step < 60 {
                    step += 1
                    _ = swipe.handle(try scroll(phase: 2, dx: 6, at: start + Double(step) * 0.05), room: room)
                    if controller.root.card.debugSwipeStage?.debugShowsPicture == true { pictureShown = true }
                }
                #expect(pictureShown, "the page before shows under it")
                #expect(swipe.isArmed, "it arms")
                // On a little further and resting: still one tap.
                for more in 1...3 { _ = swipe.handle(try scroll(phase: 2, dx: 2, at: start + Double(step + more) * 0.05), room: room) }
                #expect(taps == 1)
                _ = swipe.handle(try scroll(phase: 4, at: start + Double(step + 4) * 0.05), room: room)
                #expect(await settled(tab, at: first), "back on the first page")
                #expect(taps == 1)
                #expect(await screen(controller).page === tab)
                #expect(await until { controller.root.card.debugSwipeStage == nil }, "the picture gives way to the page")
                // Closed, the tab's pictures go with it.
                tab.close()
                #expect(page.snapshots.entries.isEmpty)
            }
        }
    }

    /// A swipe back to the tab that opened this one never draws that tab's picture on the main thread as it starts (a
    /// 2 s freeze in 0.10.0): a picture not drawn yet shows as the tab's color, icon and title, and is drawn in the
    /// background for the next swipe.
    @Test func swipingBackToTheOpenerNeverDrawsItsPictureOnTheMainThread() async throws {
        try await pages(["first": "<title>First</title><p>first", "second": "<title>Second</title><p>second"]) { urls in
            let first = try #require(urls["first"]), second = try #require(urls["second"])
            try await pageWindow(first) { controller, opener in
                #expect(await settled(opener, at: first))
                let tab = controller.tabManager.newTab(url: second, select: true, opener: opener, by: .you)
                #expect(await settled(tab, at: second))
                #expect(tab.returnsToOpener)
                let drawn = DrawnRep.Record()
                let picture = NSImage(size: NSSize(width: 900, height: 560))
                picture.addRepresentation(DrawnRep(record: drawn, size: picture.size))
                opener.debugUseSnapshot(picture)
                #expect(opener.readySnapshot == nil)
                let swipe = try #require(tab.webView as? BrowserWebView).swipeNavigator
                let card = controller.root.card
                swipe.touchBegan(direction: -1)
                swipe.touchMoved(dx: 40, at: ProcessInfo.processInfo.systemUptime)
                #expect(drawn.onMain == 0, "nothing drawn on the main thread as the swipe starts")
                #expect(card.debugSwipeStage?.debugShowsPicture == false, "its color, icon and title meanwhile")
                swipe.touchEnded(at: ProcessInfo.processInfo.systemUptime, cancelled: true)
                #expect(await until { opener.readySnapshot != nil }, "drawn in the background")
                #expect(drawn.onMain == 0 && drawn.offMain > 0)
                swipe.touchBegan(direction: -1)
                swipe.touchMoved(dx: 40, at: ProcessInfo.processInfo.systemUptime)
                #expect(card.debugSwipeStage?.debugShowsPicture == true, "the next swipe shows the picture")
                swipe.touchEnded(at: ProcessInfo.processInfo.systemUptime, cancelled: true)
                #expect(drawn.onMain == 0)
            }
        }
    }

    /// A name too long for its room shows cut short with "…", never as nothing: on the badge in the part a swipe
    /// uncovers, however little room there is, and centered on the page gone to when it has no picture.
    @Test func aSwipesBadgeAndPlaceholderAlwaysShowTheirName() {
        let stage = SwipeStageView()
        stage.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        let name = "Issues · ZigaoWang/zigzag, a page with a name much longer than any badge or card has room for"
        stage.prepare(direction: -1, target: SwipeTarget(title: name, url: URL(string: "https://github.com/ZigaoWang/zigzag/issues")))
        for offset: CGFloat in [180, 260, 400] {
            stage.apply(SwipeSlide.layout(offset: offset, width: 900, direction: -1))
            stage.setArmed(true, animated: false)
            let badge = stage.debugBadge
            #expect(!badge.hidden && badge.title == name)
            #expect(stage.debugBadgeTitleInk > 0, "the badge's name shows with \(Int(offset)) points uncovered")
        }
        #expect(stage.debugTitleInk > 0, "the placeholder's title shows")
    }

    /// A page's picture from WebKit is drawn into a plain bitmap off the main thread, so asking for its bitmap later
    /// draws nothing.
    @Test func aPagePictureIsDrawnOffTheMainThreadOnce() async throws {
        let drawn = DrawnRep.Record()
        let image = NSImage(size: NSSize(width: 300, height: 200))
        image.addRepresentation(DrawnRep(record: drawn, size: image.size))
        nonisolated final class Box: @unchecked Sendable { var picture: NSImage?; var ready: CGImage? }
        let box = Box()
        ReadyPictures.settle(image, in: nil) { picture, ready in box.picture = picture; box.ready = ready }
        #expect(drawn.onMain == 0)
        #expect(await until { box.ready != nil })
        let picture = try #require(box.picture), ready = try #require(box.ready)
        #expect(drawn.onMain == 0 && drawn.offMain == 1)
        #expect(picture.size == image.size)
        #expect(picture.cgImage(forProposedRect: nil, context: nil, hints: nil) === ready)
    }

    /// tabs.md: a swipe back to a page that takes 2 seconds to load finishes sliding within 250 ms of letting go; the
    /// picture of the page fills the card meanwhile, with its address in the bar, and the page takes over once it
    /// arrives. Never a page left half across while the next one loads.
    @Test(.animationsOn) func lettingGoNeverWaitsForThePageToLoad() async throws {
        try #require(SwipeNavigator.anyOn, "swiping between pages is off on this Mac")
        nonisolated final class Count: @unchecked Sendable { var first = 0 }
        let count = Count()
        let server = try LocalPageServer { _, path in
            if path.hasPrefix("/first") {
                count.first += 1
                // Coming back, the server takes its time; no-store keeps it out of WebKit's back-forward cache.
                if count.first == 2 { Thread.sleep(forTimeInterval: 2) }
                var reply = LocalPageServer.Reply.html("<title>First</title><body style='background:#2f6d5a'><h1>first</h1>")
                reply.headers["Cache-Control"] = "no-store"
                return reply
            }
            if path.hasPrefix("/second") { return .html("<title>Second</title><p>second") }
            return LocalPageServer.Reply(status: "404 Not Found")
        }
        let base = try await server.start()
        defer { server.stop() }
        let first = base.appendingPathComponent("first"), second = base.appendingPathComponent("second")
        try await pageWindow(first) { controller, tab in
            #expect(await settled(tab, at: first))
            let page = try #require(tab.webView as? BrowserWebView)
            // Over plain http WebKit would bring the first page back from its back-forward cache at once: off, so going
            // back asks the slow server again.
            let prefs = page.configuration.preferences, noCache = NSSelectorFromString("_setUsesPageCache:")
            if prefs.responds(to: noCache) {
                typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Void
                unsafeBitCast(prefs.method(for: noCache), to: Set.self)(prefs, noCache, false)
            }
            // A load can finish before the first frame is visible to capture for Back.
            try #require(await until { tab.pageShows && tab.hasLoadedOnce })
            tab.load(second, by: .you)
            #expect(await settled(tab, at: second))
            let before = try #require(page.backForwardList.backItem)
            #expect(await until { page.snapshots.entry(for: before)?.image != nil })
            // The name to show is WebKit's for the page gone to, which it says a moment after the page has loaded.
            #expect(await until { before.title == "First" })
            let card = controller.root.card
            let swipe = page.swipeNavigator
            let now = ProcessInfo.processInfo.systemUptime
            swipe.touchBegan(direction: -1)
            swipe.touchMoved(dx: 60, at: now)
            swipe.touchMoved(dx: 130, at: now + 0.03)
            let letGo = ProcessInfo.processInfo.systemUptime
            swipe.touchEnded(at: now + 0.04, cancelled: false)
            #expect(await until(1) { card.debugSnappedAt != nil })
            let settledIn = (card.debugSnappedAt ?? .infinity) - letGo
            print("swipe settled \(Int(settledIn * 1000)) ms after letting go")
            #expect(settledIn < 0.25)
            // Still loading: the picture fills the card and holds the pointer, the bar says where you're going.
            try await Task.sleep(for: .milliseconds(400))
            print("first page asked \(count.first) times, loading \(page.isLoading)")
            #expect(page.isLoading)
            let stage = try #require(card.debugSwipeStage)
            #expect(stage.debugShowsPicture && stage.holdsPointer && !card.debugSwipeStageUnderPage)
            print("while loading: tab url \(tab.url?.path ?? "nil"), title \(tab.title), loading \(tab.isLoading)")
            #expect(tab.url == first)
            #expect(tab.isLoading)
            #expect(await until(2) { tab.title == "First" }, "title: \(tab.title)")
            // The page arrives and takes over.
            let arrived = await settled(tab, at: first)
            print("after loading: arrived \(arrived) url \(page.url?.path ?? "nil") loading \(page.isLoading) asked \(count.first) progress \(page.estimatedProgress)")
            #expect(arrived)
            #expect(await until(2) { card.debugSwipeStage == nil })
            #expect(tab.title == "First")
        }
    }

    /// A PDF opened from a page keeps the name its site gave it once it's all here, not the page's name or the site's.
    @Test func aPDFOpenedFromAPageKeepsTheNameItsSiteGaveIt() async throws {
        let pdf = SafePDFTests.pdf(title: nil)
        let server = try LocalPageServer { _, path in
            path.hasPrefix("/download")
                ? LocalPageServer.Reply(headers: ["Content-Type": "application/pdf", "Content-Disposition": "inline; filename=\"Invoice.pdf\""], body: pdf)
                : .html("<title>Orders</title><p>orders")
        }
        let base = try await server.start()
        defer { server.stop() }
        let orders = base.appendingPathComponent("orders"), file = base.appendingPathComponent("download")
        try await pageWindow(orders) { _, tab in
            #expect(await settled(tab, at: orders))
            #expect(await until { tab.title == "Orders" })
            tab.load(file, by: .you)
            #expect(await settled(tab, at: file))
            #expect(await until { tab.pdfViewer?.document != nil })
            #expect(tab.displayTitle.hasPrefix("Invoice"), "\(tab.displayTitle)")
        }
    }

    /// Lets go of a swipe back on `page`, past the point it goes at.
    private func swipeBack(_ page: BrowserWebView) {
        let swipe = page.swipeNavigator, now = ProcessInfo.processInfo.systemUptime
        swipe.touchBegan(direction: -1)
        swipe.touchMoved(dx: 60, at: now)
        swipe.touchMoved(dx: 200, at: now + 0.03)
        swipe.touchEnded(at: now + 0.04, cancelled: false)
    }

    /// The name a swipe goes to shows from letting go on, though the page left names itself late or again meanwhile.
    @Test(arguments: ["late", "again"]) func aSwipedTabKeepsTheNameOfThePageItGoesTo(way: String) async throws {
        try #require(SwipeNavigator.anyOn, "swiping between pages is off on this Mac")
        let firsts = OSAllocatedUnfairLock(initialState: 0)
        let server = try LocalPageServer { _, path in
            if path.hasPrefix("/first") {
                var reply = LocalPageServer.Reply.html("<title>First</title><p>first")
                reply.headers["Cache-Control"] = "no-store"
                if firsts.withLock({ $0 += 1; return $0 }) == 2 { reply.delay = 3 }
                return reply
            }
            return path.hasPrefix("/second") ? .html(way == "late" ? "<p>second" : "<title>Second</title><p>second") : LocalPageServer.Reply(status: "404 Not Found")
        }
        let base = try await server.start()
        defer { server.stop() }
        let first = base.appendingPathComponent("first"), second = base.appendingPathComponent("second")
        try await pageWindow(first) { _, tab in
            #expect(await settled(tab, at: first))
            #expect(await until { tab.title == "First" })
            let page = try #require(tab.webView as? BrowserWebView)
            let prefs = page.configuration.preferences, noCache = NSSelectorFromString("_setUsesPageCache:")
            if prefs.responds(to: noCache) {
                typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Void
                unsafeBitCast(prefs.method(for: noCache), to: Set.self)(prefs, noCache, false)
            }
            tab.load(second, by: .you)
            #expect(await settled(tab, at: second))
            if way == "again" { #expect(await until { tab.title == "Second" }) }
            #expect(await until { page.backForwardList.backItem?.title == "First" })
            swipeBack(page)
            #expect(await until { tab.title == "First" })
            _ = try await page.evaluateJavaScript("document.title = 'Second, 1 new'; ''")
            #expect(await until { page.title == "Second, 1 new" })
            #expect(page.isLoading, "still on its way")
            #expect(tab.title == "First", "the page left named itself again")
            #expect(await settled(tab, at: first))
            #expect(await until { page.title == "First" })
            #expect(tab.title == "First")
        }
    }

    /// A swipe to a route of the same page ends on the name the page has, not the one the route had when it was left:
    /// a site can keep one name across its routes, or say the one it already had.
    @Test func aSwipeWithinAPageEndsOnTheNameThePageHas() async throws {
        try #require(SwipeNavigator.anyOn, "swiping between pages is off on this Mac")
        let server = try LocalPageServer { _, _ in .html("<title>Inbox</title><p id='p'>one") }
        let base = try await server.start()
        defer { server.stop() }
        let one = base.appendingPathComponent("one"), two = base.appendingPathComponent("two")
        try await pageWindow(one) { _, tab in
            #expect(await settled(tab, at: one))
            #expect(await until { tab.title == "Inbox" })
            let page = try #require(tab.webView as? BrowserWebView)
            _ = try await page.evaluateJavaScript("""
            addEventListener('popstate', () => { p.textContent = 'one again'; }); history.pushState(null, '', '/two'); document.title = 'Inbox, 1 new'; ''
            """)
            #expect(await until { tab.title == "Inbox, 1 new" && page.backForwardList.backItem?.title == "Inbox" })
            swipeBack(page)
            #expect(await until { page.url == one && !page.swipeNavigator.isCarryingOn })
            #expect(await until { tab.title == page.title }, "the tab says \(tab.title), the page \(page.title ?? "nothing")")
            #expect(tab.title == "Inbox, 1 new")
        }
    }

    /// A page with no title is named by its file or its site, never by the page before it.
    @Test func aPageWithNoTitleDoesntKeepTheNameOfThePageBefore() async throws {
        let server = try LocalPageServer { _, path in .html(path.hasPrefix("/named") ? "<title>Named</title><p>named" : "<p>no name") }
        let base = try await server.start()
        defer { server.stop() }
        let named = base.appendingPathComponent("named"), plain = base.appendingPathComponent("plain")
        try await pageWindow(named) { _, tab in
            #expect(await settled(tab, at: named))
            #expect(await until { tab.title == "Named" })
            tab.load(plain, by: .you)
            #expect(await settled(tab, at: plain))
            #expect(await until { tab.displayTitle == "127.0.0.1" }, "named \(tab.displayTitle)")
        }
    }

    /// history.md: a page, or a site's own route, left before its title settled is still listed by that title.
    @Test func pagesLeftQuicklyKeepTheirTitlesInHistory() async throws {
        let server = try namedPages()
        let base = try await server.start()
        defer { server.stop() }
        try await pageWindow(base.appendingPathComponent("first")) { _, tab in
            #expect(await until(10) { tab.title == "first" })
            let page = try #require(tab.webView)
            _ = try await page.evaluateJavaScript("location.href = '/second'; ''")
            #expect(await until(10) { tab.title == "second" })
            for route in ["third", "fourth"] {
                _ = try await page.evaluateJavaScript("history.pushState(null, '', '/\(route)'); document.title = '\(route)'; ''")
                #expect(await until { tab.title == route })
            }
            for name in ["first", "second", "third", "fourth"] {
                let url = base.appendingPathComponent(name)
                #expect(await until { tab.profile.history.item(for: url)?.entry.title == name }, "\(name)")
            }
        }
    }

    /// history.md: with the next address typed and still loading, a new title is the page's you see.
    @Test func aTitleChangedWhileTheNextPageLoadsIsThePagesShown() async throws {
        let server = try LocalPageServer { _, path in path.hasPrefix("/slow") ? nil : .html("<title>Inbox</title><p>inbox") }
        let base = try await server.start()
        defer { server.stop() }
        let inbox = base.appendingPathComponent("inbox"), slow = base.appendingPathComponent("slow")
        try await pageWindow(inbox) { _, tab in
            #expect(await settled(tab, at: inbox))
            #expect(await until { tab.title == "Inbox" })
            tab.load(slow, by: .you)
            #expect(tab.url == slow)
            _ = try await tab.webView?.evaluateJavaScript("document.title = 'Inbox, 1 new'; ''")
            #expect(await until { tab.profile.history.item(for: inbox)?.entry.title == "Inbox, 1 new" })
        }
    }

    /// history.md: a page you've been to that fails to load, or whose error page you go back to, is still listed by its own title.
    @Test func aPageThatFailsToLoadKeepsItsTitleInHistory() async throws {
        let down = OSAllocatedUnfairLock(initialState: false)
        let server = try LocalPageServer { _, path in
            // A server error with nothing in it shows Zigzag's error page.
            if path == "/first", down.withLock({ $0 }) { return .init(status: "503 Service Unavailable") }
            return .html("<title>\(path.dropFirst())</title><p>\(path.dropFirst())")
        }
        let base = try await server.start()
        defer { server.stop() }
        let first = base.appendingPathComponent("first"), second = base.appendingPathComponent("second")
        try await pageWindow(first) { _, tab in
            #expect(await until(10) { tab.profile.history.item(for: first)?.entry.title == "first" })
            down.withLock { $0 = true }
            for back in [false, true] {
                if back { tab.goBack() } else { tab.reload() }
                #expect(await until(10) { tab.showsErrorDocument && !["", "first", "second"].contains(tab.title) }, "back: \(back)")
                // The next page's title writes one still waiting.
                tab.load(second, by: .you)
                #expect(await until(10) { tab.title == "second" }, "back: \(back)")
                #expect(tab.profile.history.item(for: first)?.entry.title == "first", "back: \(back)")
            }
        }
    }

    /// A file in Quick Look is pictured for a swipe back to it as the viewer shows it, not as the blank page under it.
    @Test func aQuickLookFileIsPicturedAsItsViewerShowsIt() async throws {
        try #require(SwipeNavigator.anyOn, "swiping between pages is off on this Mac")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("everyday-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let text = NSAttributedString(string: "Quarterly report\n\nEverything is on track.", attributes: [.font: NSFont.systemFont(ofSize: 14)])
        let docx = folder.resolvingSymlinksInPath().appendingPathComponent("Report.docx")
        try text.data(from: NSRange(location: 0, length: text.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]).write(to: docx)
        try await pageWindow(docx) { controller, tab in
            #expect(await until(15) { tab.quickLookViewer?.preview != nil && tab.quickLookViewer?.window != nil })
            let page = try #require(tab.webView as? BrowserWebView)
            #expect(await until { page.backForwardList.currentItem != nil && !page.isLoading })
            let item = try #require(page.backForwardList.currentItem)
            try await Task.sleep(for: .milliseconds(500))
            tab.keepPictureForSwipes()
            #expect(await until { page.snapshots.entry(for: item)?.image != nil })
            let image = try #require(page.snapshots.entry(for: item)?.image)
            #expect(!TabThumbnailView.isBlank(image), "the viewer, not the empty page under it")
        }
    }

    /// A file page's picture has its bar at the top, as the swipe's stage covers the bar's room too: the page's lines
    /// never sit where the bar was.
    @Test func aFilePageIsPicturedWithItsBar() async throws {
        try #require(SwipeNavigator.anyOn, "swiping between pages is off on this Mac")
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("everyday-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.resolvingSymlinksInPath().appendingPathComponent("notes.md")
        try "# Notes\n\nSome words.\n".write(to: file, atomically: true, encoding: .utf8)
        try await pageWindow(file) { controller, tab in
            let page = try #require(tab.webView as? BrowserWebView)
            #expect(await until(10) { tab.fileHeader?.window != nil && !page.isLoading && page.backForwardList.currentItem != nil })
            let item = try #require(page.backForwardList.currentItem)
            try await Task.sleep(for: .milliseconds(500))
            tab.keepPictureForSwipes()
            #expect(await until { page.snapshots.entry(for: item)?.image != nil })
            let image = try #require(page.snapshots.entry(for: item)?.image)
            let room = CGSize(width: page.bounds.width, height: page.bounds.height + FileHeaderView.height)
            let ratio = CGFloat(image.height) / CGFloat(image.width)
            #expect(abs(ratio - room.height / room.width) < 0.01, "the picture is the bar and the page: \(image.width)x\(image.height) for \(room)")
        }
    }

    /// tabs.md: the picture of the page gone to holds however long it takes to load: a page still loading past the
    /// wait for one that never says it arrived keeps its picture, and the page that left never shows again between.
    @Test(.animationsOn) func aSlowPageKeepsItsPicturePastTheWait() async throws {
        nonisolated final class Count: @unchecked Sendable { var first = 0 }
        let count = Count()
        let server = try LocalPageServer { _, path in
            if path.hasPrefix("/first") {
                count.first += 1
                if count.first == 2 { Thread.sleep(forTimeInterval: 2) }
                var reply = LocalPageServer.Reply.html("<title>First</title><body style='background:#2f6d5a'><h1>first</h1>")
                reply.headers["Cache-Control"] = "no-store"
                return reply
            }
            if path.hasPrefix("/second") { return .html("<title>Second</title><p>second") }
            return LocalPageServer.Reply(status: "404 Not Found")
        }
        let base = try await server.start()
        defer { server.stop() }
        SwipeExit.debugWait = 0.4
        defer { SwipeExit.debugWait = nil }
        let first = base.appendingPathComponent("first"), second = base.appendingPathComponent("second")
        try await pageWindow(first) { controller, tab in
            #expect(await settled(tab, at: first))
            let page = try #require(tab.webView as? BrowserWebView)
            let prefs = page.configuration.preferences, noCache = NSSelectorFromString("_setUsesPageCache:")
            if prefs.responds(to: noCache) {
                typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Void
                unsafeBitCast(prefs.method(for: noCache), to: Set.self)(prefs, noCache, false)
            }
            tab.load(second, by: .you)
            #expect(await settled(tab, at: second))
            let card = controller.root.card
            let swipe = page.swipeNavigator
            let now = ProcessInfo.processInfo.systemUptime
            swipe.touchBegan(direction: -1)
            swipe.touchMoved(dx: 60, at: now)
            swipe.touchMoved(dx: 130, at: now + 0.03)
            swipe.touchEnded(at: now + 0.04, cancelled: false)
            // Well past the wait, still loading: the picture still holds, and the pointer.
            try await Task.sleep(for: .milliseconds(1200))
            #expect(page.isLoading)
            let stage = try #require(card.debugSwipeStage, "the picture holds while the page loads")
            #expect(stage.holdsPointer && swipe.isCarryingOn)
            #expect(!card.debugSwipeLeavingPageShows, "the page that left stays out of sight")
            #expect(await settled(tab, at: first))
            #expect(await until(2) { card.debugSwipeStage == nil })
        }
    }

    /// #621: swiped back then forward, to a page from the back-forward cache and to one that loads slowly, the picture
    /// of the page gone to holds past its commit until WebKit has drawn it: the page that left never shows between.
    @Test func swipingForwardHoldsThePictureUntilThePageHasDrawn() async throws {
        for slow in [false, true] {
            nonisolated final class Count: @unchecked Sendable { var second = 0 }
            let count = Count()
            let server = try LocalPageServer { _, path in
                if path.hasPrefix("/first") { return .html("<title>First</title><body style='background:#ff0000'><p>first") }
                if path.hasPrefix("/second") {
                    count.second += 1
                    if slow, count.second == 2 { Thread.sleep(forTimeInterval: 1) }
                    var reply = LocalPageServer.Reply.html("<title>Second</title><body style='background:#00ff00'><p>second")
                    if slow { reply.headers["Cache-Control"] = "no-store" }
                    return reply
                }
                return LocalPageServer.Reply(status: "404 Not Found")
            }
            let base = try await server.start()
            defer { server.stop() }
            let first = base.appendingPathComponent("first"), second = base.appendingPathComponent("second")
            try await pageWindow(first) { controller, tab in
                #expect(await settled(tab, at: first))
                let page = try #require(tab.webView as? BrowserWebView)
                if slow {
                    let prefs = page.configuration.preferences, noCache = NSSelectorFromString("_setUsesPageCache:")
                    if prefs.responds(to: noCache) {
                        typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Void
                        unsafeBitCast(prefs.method(for: noCache), to: Set.self)(prefs, noCache, false)
                    }
                }
                tab.load(second, by: .you)
                #expect(await settled(tab, at: second))
                let card = controller.root.card
                let swipe = page.swipeNavigator
                @MainActor func swipeAndWatch(_ direction: Int, to url: URL) async -> [String] {
                    swipe.debugWaitedToDraw = false
                    let now = ProcessInfo.processInfo.systemUptime
                    swipe.touchBegan(direction: direction)
                    swipe.touchMoved(dx: CGFloat(-direction) * 60, at: now)
                    swipe.touchMoved(dx: CGFloat(-direction) * 130, at: now + 0.03)
                    swipe.touchEnded(at: now + 0.04, cancelled: false)
                    var steps: [String] = []
                    let start = Date()
                    // Each turn: whether the page gone to committed, and whether its picture still covers the card.
                    while Date().timeIntervalSince(start) < 4 {
                        let committed = page.url == url
                        let covers = card.debugSwipeStage.map { ($0.layer?.presentation()?.opacity ?? $0.layer?.opacity ?? 0) > 0.99 } ?? false
                        let step = "\(committed ? "committed" : "loading") \(covers ? "covered" : "uncovered")"
                        if steps.last != step { steps.append(step) }
                        if committed, card.debugSwipeStage == nil, !page.isLoading { break }
                        try? await Task.sleep(for: .milliseconds(5))
                    }
                    return steps
                }
                let back = await swipeAndWatch(-1, to: first)
                #expect(await settled(tab, at: first), "back: \(back)")
                #expect(await until(2) { card.debugSwipeStage == nil })
                let forward = await swipeAndWatch(1, to: second)
                print("swipe forward (\(slow ? "slow" : "cached")): \(forward)")
                #expect(await settled(tab, at: second))
                #expect(swipe.debugWaitedToDraw, "the picture waited for the page to draw (\(slow ? "slow" : "cached")): \(forward)")
                #expect(!forward.contains("loading uncovered"), "never uncovered before the page arrived: \(forward)")
            }
        }
    }

    /// Swiped back then forward, on pages from the back-forward cache, on pages that load again slowly and on a page
    /// that changes its own address: from letting go until the page gone to is in place, frame by frame, the page left
    /// never shows in place uncovered, the page gone to shows only where it was left, and the picture a swipe uncovers
    /// is the last one of that page.
    @Test func swipesHandOverToThePageGoneToNeverTheOneLeft() async throws {
        try #require(SwipeNavigator.isOn, "swiping between pages is off on this Mac")
        for kind in ["cached", "slow", "pushState"] {
            nonisolated final class Count: @unchecked Sendable { var loads: [String: Int] = [:] }
            let count = Count()
            // Each page its own color and a mark WebKit draws in a layer of its own, named for it, so what's on
            // screen says which page it is.
            let pages = Dictionary(uniqueKeysWithValues: [("a", "#ff0000"), ("b", "#00ff00")].map { name, color in
                (name, """
                <title>\(name)</title><body style='margin:0;background:\(color)'>
                <div id='mark-\(name)' style='position:fixed;top:0;left:0;width:20px;height:20px;background:#000;will-change:transform'></div>
                <div style='height:6000px'></div>
                """)
            })
            let spa = """
            <title>a</title><body style='margin:0;background:#ff0000'><div id='holder'></div><div style='height:6000px'></div>
            <script>
            const draw = () => {
              const b = location.pathname.endsWith('/b');
              document.title = b ? 'b' : 'a';
              document.body.style.background = b ? '#00ff00' : '#ff0000';
              document.getElementById('holder').innerHTML = "<div id='mark-" + (b ? 'b' : 'a') + "' style='position:fixed;top:0;left:0;width:20px;height:20px;background:#000;will-change:transform'></div>";
            };
            draw();
            window.go = () => { history.pushState({}, '', '/spa/b'); draw(); };
            addEventListener('popstate', draw);
            </script>
            """
            let server = try LocalPageServer { _, path in
                if path.hasPrefix("/spa") { return .html(spa) }
                guard path == "/a" || path == "/b" else { return LocalPageServer.Reply(status: "404 Not Found") }
                let name = String(path.dropFirst())
                count.loads[name, default: 0] += 1
                if kind == "slow", count.loads[name, default: 0] > 1 { Thread.sleep(forTimeInterval: 0.8) }
                var reply = LocalPageServer.Reply.html(pages[name] ?? "")
                if kind == "slow" { reply.headers["Cache-Control"] = "no-store" }
                return reply
            }
            let base = try await server.start()
            defer { server.stop() }
            let a = base.appendingPathComponent(kind == "pushState" ? "spa/a" : "a")
            let b = base.appendingPathComponent(kind == "pushState" ? "spa/b" : "b")
            try await pageWindow(a) { controller, tab in
                #expect(await settled(tab, at: a))
                let web = try #require(tab.webView as? BrowserWebView)
                if kind == "slow" {
                    let prefs = web.configuration.preferences, noCache = NSSelectorFromString("_setUsesPageCache:")
                    if prefs.responds(to: noCache) {
                        typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Void
                        unsafeBitCast(prefs.method(for: noCache), to: Set.self)(prefs, noCache, false)
                    }
                }
                @MainActor func js(_ source: String) async throws { _ = try await web.callAsyncJavaScript(source, arguments: [:], in: nil, contentWorld: .page) }
                let scrolls = kind == "pushState" ? (a: CGFloat(0), b: CGFloat(0)) : (a: CGFloat(1500), b: CGFloat(1000))
                // A, scrolled down and changed since it loaded; then B the same way.
                try await js("scrollTo(0, \(scrolls.a)); document.body.style.background = '#ff8800'")
                try await Task.sleep(for: .milliseconds(400))
                if kind == "pushState" {
                    try await js("go()")
                } else {
                    try await js("const l = document.createElement('a'); l.href = '\(b.absoluteString)'; document.body.append(l); l.click()")
                }
                #expect(await untilAsync { web.url == b && !web.isLoading })
                try await Task.sleep(for: .milliseconds(1300))
                try await js("scrollTo(0, \(scrolls.b)); document.body.style.background = '#00ccff'")
                try await Task.sleep(for: .milliseconds(400))
                let card = controller.root.card
                let swipe = web.swipeNavigator
                // What the screen shows of the web view: whose mark, and how far down.
                @MainActor func onScreen() -> (mark: String?, y: CGFloat?) {
                    var mark: String?, y: CGFloat?
                    func walk(_ layer: CALayer) {
                        if layer.isHidden { return }
                        let name = layer.name ?? ""
                        if mark == nil, let range = name.range(of: "id='mark-") { mark = String(name[range.upperBound...].prefix(1)) }
                        if y == nil, name == "frame scrolled contents" { y = -layer.position.y }
                        for sub in layer.sublayers ?? [] { walk(sub) }
                    }
                    if let root = web.layer { walk(root) }
                    return (mark, y)
                }
                @MainActor func color(_ image: CGImage?) -> String {
                    guard let image, let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
                          let crop = image.cropping(to: CGRect(x: image.width / 2, y: image.height / 2, width: 1, height: 1)) else { return "none" }
                    context.draw(crop, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                    let p = context.data!.bindMemory(to: UInt8.self, capacity: 4)
                    return String(format: "#%02x%02x%02x", p[0], p[1], p[2])
                }
                func near(_ hex: String, _ want: String) -> Bool {
                    func parts(_ h: String) -> [Int] { stride(from: 1, to: 7, by: 2).map { Int(h.dropFirst($0).prefix(2), radix: 16) ?? -999 } }
                    return zip(parts(hex), parts(want)).allSatisfy { abs($0 - $1) < 48 }
                }
                @MainActor func swipeAndWatch(_ direction: Int, leaving: String, going: String, at y: CGFloat) async -> (picture: String, frames: [String], bad: [String]) {
                    let now = ProcessInfo.processInfo.systemUptime
                    swipe.touchBegan(direction: direction)
                    swipe.touchMoved(dx: CGFloat(-direction) * 60, at: now)
                    let picture = color(card.debugSwipeStage?.debugPicture)
                    swipe.touchMoved(dx: CGFloat(-direction) * 130, at: now + 0.03)
                    swipe.touchEnded(at: now + 0.04, cancelled: false)
                    var frames: [String] = [], bad: [String] = []
                    let start = Date()
                    while Date().timeIntervalSince(start) < 6 {
                        let screen = onScreen()
                        let stage = card.debugSwipeStage
                        let covers = stage.map { ($0.layer?.presentation()?.opacity ?? $0.layer?.opacity ?? 0) > 0.99 && !card.debugSwipeStageUnderPage } ?? false
                        let inPlace = card.debugSwipeLeavingPageShows && abs(card.debugSwipePageX) < 1
                        let shown = inPlace && !covers
                        let ms = Int(Date().timeIntervalSince(start) * 1000)
                        let frame = "\(shown ? "page" : "picture") \(screen.mark ?? "-") y\(Int(screen.y ?? -1))"
                        if frames.last.map({ !$0.hasSuffix(" " + frame) }) ?? true { frames.append("\(ms)ms \(frame)") }
                        if shown, screen.mark == leaving { bad.append("\(ms)ms the page left shows") }
                        if shown, screen.mark == going, let shownY = screen.y, abs(shownY - y) > 2 { bad.append("\(ms)ms at y\(Int(shownY)), not y\(Int(y))") }
                        if stage == nil, !web.isLoading, screen.mark == going, Date().timeIntervalSince(start) > 0.3 { break }
                        try? await Task.sleep(for: .milliseconds(3))
                    }
                    return (picture, frames, bad)
                }
                let back = await swipeAndWatch(-1, leaving: "b", going: "a", at: scrolls.a)
                print("swipe back (\(kind)): picture \(back.picture) \(back.frames)")
                #expect(back.bad.isEmpty, "back (\(kind)): \(back.bad.prefix(3)) in \(back.frames)")
                #expect(near(back.picture, "#ff8800") || (kind == "pushState" && near(back.picture, "#ff0000")), "back (\(kind)) uncovers A as last seen: \(back.picture)")
                #expect(await until(3) { card.debugSwipeStage == nil && web.url == a })
                try await Task.sleep(for: .milliseconds(300))
                let forward = await swipeAndWatch(1, leaving: "a", going: "b", at: scrolls.b)
                print("swipe forward (\(kind)): picture \(forward.picture) \(forward.frames)")
                #expect(forward.bad.isEmpty, "forward (\(kind)): \(forward.bad.prefix(3)) in \(forward.frames)")
                #expect(near(forward.picture, "#00ccff"), "forward (\(kind)) uncovers B as last seen: \(forward.picture)")
                #expect(await until(3) { card.debugSwipeStage == nil && web.url == b })
                // By button: the page gone to shows where it was left from its first frame, and the page left never
                // shows again once it has.
                @MainActor func buttonAndWatch(_ direction: Int, leaving: String, going: String, at y: CGFloat) async -> (frames: [String], bad: [String]) {
                    if direction < 0 { tab.goBack() } else { tab.goForward() }
                    var frames: [String] = [], bad: [String] = [], arrived = false
                    let start = Date()
                    while Date().timeIntervalSince(start) < 6 {
                        let screen = onScreen()
                        let ms = Int(Date().timeIntervalSince(start) * 1000)
                        let frame = "\(screen.mark ?? "-") y\(Int(screen.y ?? -1))"
                        if frames.last.map({ !$0.hasSuffix(" " + frame) }) ?? true { frames.append("\(ms)ms \(frame)") }
                        if screen.mark == going { arrived = true }
                        if arrived, screen.mark == leaving { bad.append("\(ms)ms the page left shows again") }
                        if screen.mark == going, let shownY = screen.y, abs(shownY - y) > 2 { bad.append("\(ms)ms at y\(Int(shownY)), not y\(Int(y))") }
                        if arrived, !web.isLoading, Date().timeIntervalSince(start) > 0.5 { break }
                        try? await Task.sleep(for: .milliseconds(3))
                    }
                    return (frames, bad)
                }
                try await Task.sleep(for: .milliseconds(300))
                let buttonBack = await buttonAndWatch(-1, leaving: "b", going: "a", at: scrolls.a)
                print("button back (\(kind)): \(buttonBack.frames)")
                #expect(buttonBack.bad.isEmpty, "button back (\(kind)): \(buttonBack.bad.prefix(3)) in \(buttonBack.frames)")
                try await Task.sleep(for: .milliseconds(300))
                let buttonForward = await buttonAndWatch(1, leaving: "a", going: "b", at: scrolls.b)
                print("button forward (\(kind)): \(buttonForward.frames)")
                #expect(buttonForward.bad.isEmpty, "button forward (\(kind)): \(buttonForward.bad.prefix(3)) in \(buttonForward.frames)")
            }
        }
    }

    /// #611: a page that changes its own address (reddit) and draws each route itself, at once, a moment later, at its
    /// next frame, only while seen, in a view transition, by scrolling only, or through the Navigation API: Back and
    /// Forward, by button and by swipe, show the route gone to on the live page within a second of it drawing, the
    /// picture gone and the route left never shown after it, the page still visible and drawing, and the address its.
    @Test func backAndForwardOnAPageThatChangesItsOwnAddressShowTheRoute() async throws {
        try #require(SwipeNavigator.isOn, "swiping between pages is off on this Mac")
        for mode in ["async", "slow", "sync", "scroll", "navigate", "frame", "visible", "transition", "seen"] {
            let spa = """
            <title>a</title><body style='margin:0'>
            <nav style='position:fixed;top:30px;left:0'><a id='to-b' href='/spa/b'>b</a> <a id='to-c' href='/spa/c'>c</a></nav>
            <div id='holder' style='min-height:1px'></div><div style='height:9000px'></div>
            <script>
            const mode = '\(mode)', colors = {a: '#ff0000', b: '#00ff00', c: '#0000ff'}, tops = {a: 0, b: 3000, c: 6000};
            const route = () => location.pathname.split('/').pop();
            const draw = () => {
              const r = route();
              document.title = r;
              if (mode !== 'scroll') {
                document.body.style.background = colors[r];
                document.getElementById('holder').innerHTML = "<div id='mark-" + r + "' style='position:fixed;top:0;left:0;width:20px;height:20px;background:#000;will-change:transform'></div>";
              }
              window.drawn = r;
            };
            draw();
            // As a site with the Navigation API takes its own links and history steps, drawing once its data is in.
            if (mode === 'navigate') {
              navigation.addEventListener('navigate', e => {
                if (!e.canIntercept || e.hashChange) return;
                e.intercept({ handler: () => new Promise(done => setTimeout(() => { draw(); done(); }, 300)) });
              });
            } else {
              document.addEventListener('click', e => {
                const link = e.target.closest('a');
                if (!link) return;
                e.preventDefault();
                history.pushState({}, '', link.href);
                draw();
                if (mode === 'scroll') scrollTo(0, tops[route()]);
              });
              // Drawn a moment later, at the next frame, only while the page is visible, in a view transition, or
              // once a sentinel is seen on screen, as sites do.
              const seen = () => new IntersectionObserver((entries, o) => { if (entries.some(e => e.isIntersecting)) { o.disconnect(); draw(); } }).observe(document.getElementById('holder'));
              const visible = () => document.visibilityState === 'visible' ? draw() : document.addEventListener('visibilitychange', visible, { once: true });
              const later = { async: () => setTimeout(draw, 150), slow: () => setTimeout(draw, 700), frame: () => requestAnimationFrame(() => requestAnimationFrame(draw)),
                visible, transition: () => document.startViewTransition ? document.startViewTransition(draw) : draw(), seen };
              addEventListener('popstate', () => (later[mode] || draw)());
            }
            </script>
            """
            let server = try LocalPageServer { _, path in
                path.hasPrefix("/spa") ? .html(spa) : LocalPageServer.Reply(status: "404 Not Found")
            }
            let base = try await server.start()
            defer { server.stop() }
            let a = base.appendingPathComponent("spa/a")
            for bySwipe in [false, true] {
                try await pageWindow(a) { controller, tab in
                    // The first page of a test host can take a while.
                    #expect(await untilAsync(40) { tab.webView?.url == a && tab.webView?.isLoading == false })
                    let web = try #require(tab.webView as? BrowserWebView)
                    // On screen, so the page is visible and runs its frames, as in a window you look at.
                    controller.window?.orderFront(nil)
                    try await Task.sleep(for: .milliseconds(300))
                    let card = controller.root.card
                    let way = "\(mode), \(bySwipe ? "swipe" : "button")"
                    @MainActor func js(_ source: String) async -> Any? { try? await web.callAsyncJavaScript(source, arguments: [:], in: nil, contentWorld: .page) }
                    // Whose mark the screen shows, and how far down the page is drawn.
                    @MainActor func onScreen() -> (mark: String?, y: Int?) {
                        var mark: String?, y: Int?
                        func walk(_ layer: CALayer) {
                            if layer.isHidden { return }
                            let name = layer.name ?? ""
                            if mark == nil, let range = name.range(of: "id='mark-") { mark = String(name[range.upperBound...].prefix(1)) }
                            if y == nil, name == "frame scrolled contents" { y = Int(-layer.position.y) }
                            for sub in layer.sublayers ?? [] { walk(sub) }
                        }
                        if let root = web.layer { walk(root) }
                        return (mark, y)
                    }
                    let tops = ["a": 0, "b": 3000, "c": 6000]
                    @MainActor func shows(_ route: String) -> Bool {
                        let screen = onScreen()
                        return mode == "scroll" ? screen.y.map { abs($0 - tops[route]!) <= 2 } ?? false : screen.mark == route
                    }
                    // WebKit can skip history entries made without a user gesture. Follow each link with a real click.
                    for route in ["b", "c"] {
                        let center = try #require(await js("""
                            const link = document.getElementById('to-\(route)');
                            link.addEventListener('click', e => { if (e.isTrusted) window.clicked = link.id; }, { once: true });
                            const r = link.getBoundingClientRect();
                            return [r.x + r.width / 2, r.y + r.height / 2];
                            """) as? [Double])
                        let point = NSPoint(x: center[0], y: web.isFlipped ? center[1] : web.bounds.height - center[1])
                        try click(web, point: web.convert(point, to: nil), count: 1, at: ProcessInfo.processInfo.systemUptime)
                        #expect(await untilAsync { web.url == base.appendingPathComponent("spa/\(route)") && shows(route) }, "\(way): \(route) by link")
                        #expect(await js("return window.clicked") as? String == "to-\(route)", "\(way): trusted click on \(route)")
                        try await Task.sleep(for: .milliseconds(700))
                    }
                    // Back or Forward, then each turn: whether the picture covers the card, what the live page shows.
                    @MainActor func step(_ direction: Int, from left: String, to route: String) async -> (frames: [String], ready: Double?, bad: [String]) {
                        if bySwipe {
                            let swipe = web.swipeNavigator, now = ProcessInfo.processInfo.systemUptime
                            swipe.touchBegan(direction: direction)
                            swipe.touchMoved(dx: CGFloat(-direction) * 60, at: now)
                            swipe.touchMoved(dx: CGFloat(-direction) * 130, at: now + 0.03)
                            swipe.touchEnded(at: now + 0.04, cancelled: false)
                        } else if direction < 0 { tab.goBack() } else { tab.goForward() }
                        var frames: [String] = [], bad: [String] = []
                        let start = Date()
                        while Date().timeIntervalSince(start) < 4 {
                            let stage = card.debugSwipeStage
                            let picture = stage.map { ($0.layer?.presentation()?.opacity ?? $0.layer?.opacity ?? 0) > 0.01 } ?? false
                            let screen = onScreen()
                            let ms = Int(Date().timeIntervalSince(start) * 1000)
                            let frame = "\(picture ? "picture" : "page") \(stage?.holdsPointer == true ? "held " : "")\(web.isLoading ? "loading " : "")\(screen.mark ?? "-") y\(screen.y ?? -1)"
                            if frames.last.map({ !$0.hasSuffix(" " + frame) }) ?? true { frames.append("\(ms)ms \(frame)") }
                            // Swiped, the route left never shows on the live page once the picture has gone.
                            let covered = stage.map { ($0.layer?.presentation()?.opacity ?? $0.layer?.opacity ?? 0) > 0.99 } ?? false
                            if bySwipe, !covered, card.debugSwipeLeavingPageShows, abs(card.debugSwipePageX) < 1, shows(left) { bad.append("\(ms)ms \(left) shows") }
                            if stage == nil, shows(route), card.debugSwipeLeavingPageShows { return (frames, Date().timeIntervalSince(start), bad) }
                            try? await Task.sleep(for: .milliseconds(3))
                        }
                        return (frames, nil, bad)
                    }
                    for (direction, left, route) in [(-1, "c", "b"), (-1, "b", "a"), (1, "a", "b")] {
                        let went = await step(direction, from: left, to: route)
                        print("\(way) \(direction < 0 ? "back" : "forward") to \(route): \(went.frames)")
                        // A second past the route drawing, the live page shows it.
                        let draws: Double = ["async": 0.15, "slow": 0.7, "navigate": 0.3][mode] ?? 0
                        #expect((went.ready ?? .infinity) < draws + 1, "\(way): \(route) shows on the live page: \(went.frames)")
                        #expect(went.bad.isEmpty, "\(way): \(went.bad.prefix(3)) in \(went.frames)")
                        #expect(await js("return window.drawn") as? String == route, "\(way): the page drew \(route)")
                        // The page is still seen and drawing its frames.
                        let live = await js("return [document.visibilityState, await Promise.race([new Promise(r => requestAnimationFrame(() => r('frames'))), new Promise(r => setTimeout(() => r('no frames'), 500))])].join(' ')") as? String
                        #expect(live == "visible frames", "\(way): after going to \(route) the page is \(live ?? "unknown")")
                        #expect(await until(1) { tab.url == base.appendingPathComponent("spa/\(route)") }, "\(way): the tab's address is \(route)'s: \(tab.url?.path ?? "none"), the page's \(web.url?.path ?? "none")")
                        try await Task.sleep(for: .milliseconds(400))
                    }
                }
            }
        }
    }

    /// A link from a page scrolled down opens the next page at its top; Back comes back where the page was left, and
    /// Forward to the top of the next one again: by button and by swipe, from the back-forward cache and not.
    @Test func linksBackAndForwardKeepEachPagesOwnScroll() async throws {
        let long = { (name: String) in "<title>\(name)</title><body style='margin:0'><div style='height:9000px'>\(name)</div>" }
        let pages = ["/a": long("a"), "/b": long("b")]
        let server = try LocalPageServer { _, path in
            guard let html = pages[path] else { return LocalPageServer.Reply(status: "404 Not Found") }
            return .html(html)
        }
        let base = try await server.start()
        defer { server.stop() }
        let a = base.appendingPathComponent("a"), b = base.appendingPathComponent("b")
        for cached in [true, false] {
            for bySwipe in [false, true] {
                try await pageWindow(a) { _, tab in
                    #expect(await settled(tab, at: a))
                    let web = try #require(tab.webView as? BrowserWebView)
                    if !cached {
                        let prefs = web.configuration.preferences, noCache = NSSelectorFromString("_setUsesPageCache:")
                        if prefs.responds(to: noCache) {
                            typealias Set = @convention(c) (AnyObject, Selector, Bool) -> Void
                            unsafeBitCast(prefs.method(for: noCache), to: Set.self)(prefs, noCache, false)
                        }
                    }
                    let way = "\(cached ? "cached" : "not cached"), \(bySwipe ? "swipe" : "button")"
                    // Every place the page is at over a second, as the page and as the screen show it.
                    @MainActor func screenY() -> Int? {
                        func find(_ layer: CALayer) -> CALayer? {
                            if layer.name == "frame scrolled contents" { return layer }
                            for sub in layer.sublayers ?? [] { if let found = find(sub) { return found } }
                            return nil
                        }
                        return web.layer.flatMap(find).map { Int(-$0.position.y) }
                    }
                    final class Screen { var places: [String] = []; var watching = true }
                    let screen = Screen()
                    // The screen's scroll, from now on, as often as the main thread turns.
                    Task { @MainActor in
                        while screen.watching {
                            let y = screenY().map(String.init) ?? "-"
                            if screen.places.last != y { screen.places.append(y) }
                            try? await Task.sleep(for: .milliseconds(2))
                        }
                    }
                    defer { screen.watching = false }
                    @MainActor func places(_ name: String) async -> [Int] {
                        var seen: [Int] = []
                        for _ in 0..<60 {
                            let y = (try? await web.callAsyncJavaScript("return document.title === name ? Math.round(scrollY) : -1",
                                                                     arguments: ["name": name], in: nil, contentWorld: .page)) as? Int ?? -1
                            if y >= 0, seen.last != y { seen.append(y) }
                            try? await Task.sleep(for: .milliseconds(16))
                        }
                        print("scrolls (\(way)) \(name): page \(seen) screen \(screen.places)")
                        screen.places = Array(screen.places.suffix(1))
                        return seen
                    }
                    @MainActor func go(_ direction: Int) {
                        if bySwipe {
                            let swipe = web.swipeNavigator, now = ProcessInfo.processInfo.systemUptime
                            swipe.touchBegan(direction: direction)
                            swipe.touchMoved(dx: CGFloat(-direction) * 60, at: now)
                            swipe.touchMoved(dx: CGFloat(-direction) * 130, at: now + 0.03)
                            swipe.touchEnded(at: now + 0.04, cancelled: false)
                        } else if direction < 0 { tab.goBack() } else { tab.goForward() }
                    }
                    // Scrolled down 3000 points with two fingers, as by hand.
                    let middle = web.window!.convertPoint(toScreen: web.convert(NSPoint(x: web.bounds.midX, y: web.bounds.midY), to: nil))
                    let screenTop = NSScreen.screens.first?.frame.maxY ?? 0
                    let start = ProcessInfo.processInfo.systemUptime
                    for (i, phase) in ([1] + Array(repeating: 2, count: 15) + [4] as [Int64]).enumerated() {
                        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: phase == 4 ? 0 : -200, wheel2: 0, wheel3: 0))
                        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: phase == 4 ? 0 : -200)
                        cg.location = CGPoint(x: middle.x, y: screenTop - middle.y)
                        cg.timestamp = CGEventTimestamp((start + Double(i) * 0.016) * 1_000_000_000)
                        web.scrollWheel(with: try #require(NSEvent(cgEvent: cg)))
                        try await Task.sleep(for: .milliseconds(16))
                    }
                    try await Task.sleep(for: .milliseconds(1000))
                    let left = (try await web.callAsyncJavaScript("return Math.round(scrollY)", arguments: [:], in: nil, contentWorld: .page)) as? Int ?? -1
                    #expect(left > 2000, "scrolled down by hand (\(way)): \(left)")
                    _ = try await web.callAsyncJavaScript("const l = document.createElement('a'); l.href = '/b'; document.body.append(l); l.click()",
                                                          arguments: [:], in: nil, contentWorld: .page)
                    #expect(await settled(tab, at: b))
                    let opened = await places("b")
                    #expect(opened == [0], "the link opens B at its top (\(way)): \(opened)")
                    go(-1)
                    #expect(await settled(tab, at: a))
                    let back = await places("a")
                    #expect(back == [left], "Back comes to A where it was left, \(left) (\(way)): \(back)")
                    try await Task.sleep(for: .milliseconds(300))
                    go(1)
                    #expect(await settled(tab, at: b))
                    let forward = await places("b")
                    #expect(forward == [0], "Forward comes to B at its top (\(way)): \(forward)")
                }
            }
        }
    }

    /// #611: Back, Forward and swipes, through pages that change their own address (pushState, as Reddit does) and
    /// pages from the back-forward cache, always show the page the history is at, never the one just left; and the
    /// picture a swipe uncovers for a page is of that page.
    @Test func backAndForwardShowThePageGoneToNeverTheOneLeft() async throws {
        // Each page in a color of its own, whole, so a picture says which page it is.
        let colors = ["/app/home": "#ff0000", "/app/one": "#00ff00", "/app/two": "#0000ff", "/other": "#ffff00", "/third": "#ff00ff"]
        let app = """
        <title>App</title><body style='margin:0;height:100vh'><p id=view style='margin:0;font-size:9px'></p><script>
        const colors = \(String(decoding: try JSONEncoder().encode(colors), as: UTF8.self))
        function show() { view.textContent = location.pathname; document.title = location.pathname; document.body.style.background = colors[location.pathname] }
        function go(path) { history.pushState({}, '', path); show() }
        addEventListener('popstate', show); show()
        </script>
        """
        let server = try LocalPageServer { _, path in
            if path.hasPrefix("/app") { return .html(app) }
            if let color = colors[path] {
                return .html("<title>\(path)</title><body style='margin:0;height:100vh;background:\(color)'><p id=view style='margin:0;font-size:9px'>\(path)</p>")
            }
            return LocalPageServer.Reply(status: "404 Not Found")
        }
        let base = try await server.start()
        defer { server.stop() }
        let home = base.appendingPathComponent("app/home")
        try await pageWindow(home) { controller, tab in
            #expect(await settled(tab, at: home))
            let page = try #require(tab.webView as? BrowserWebView)
            let card = controller.root.card
            @MainActor func view() async -> String? { try? await page.evaluateJavaScript("document.getElementById('view').textContent") as? String }
            /// The page a picture shows, by its color in the middle.
            @MainActor func pictured(_ image: CGImage) -> String? {
                guard let pixel = image.cropping(to: CGRect(x: image.width / 2, y: image.height / 2, width: 1, height: 1)),
                      let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
                context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
                let rgb = (Int(data[0]) > 128, Int(data[1]) > 128, Int(data[2]) > 128)
                let hex = "#" + [rgb.0, rgb.1, rgb.2].map { $0 ? "ff" : "00" }.joined()
                return colors.first { $0.value == hex }?.key
            }
            /// Pictures kept of pages in the history that show another page.
            @MainActor func wrongPictures() -> [String] {
                let list = page.backForwardList
                let items = list.backList + [list.currentItem].compactMap { $0 } + list.forwardList
                return items.compactMap { item in
                    guard let image = page.snapshots.entries[ObjectIdentifier(item)]?.image, page.snapshots.entries[ObjectIdentifier(item)]?.item === item else { return nil }
                    let shows = pictured(image)
                    return shows == item.url.path ? nil : "\(item.url.path) pictured as \(shows ?? "nothing known")"
                }
            }
            /// What shows is the page the history is at: its address, its own content, nothing covering it.
            @MainActor func showsCurrent(_ step: String) async {
                let shown = await untilAsync(3) {
                    guard let item = page.backForwardList.currentItem, page.url == item.url, !page.isLoading else { return false }
                    return await view() == item.url.path && card.debugSwipeStage == nil && card.debugSwipeLeavingPageShows
                }
                let current = page.backForwardList.currentItem?.url.path ?? "nil"
                let shows = await view() ?? "nil"
                #expect(shown, "\(step): at \(current), web view \(page.url?.path ?? "nil"), shows \(shows), cover \(card.debugSwipeStage != nil), page layers \(card.debugSwipeLeavingPageShows)")
                // Pictures are taken off the main thread: a moment for them to land.
                try? await Task.sleep(for: .milliseconds(300))
                #expect(wrongPictures().isEmpty, "\(step): \(wrongPictures())")
            }
            @MainActor func swipe(_ direction: Int) {
                let now = ProcessInfo.processInfo.systemUptime
                page.swipeNavigator.touchBegan(direction: direction)
                page.swipeNavigator.touchMoved(dx: CGFloat(-direction) * 60, at: now)
                page.swipeNavigator.touchMoved(dx: CGFloat(-direction) * 130, at: now + 0.03)
                page.swipeNavigator.touchEnded(at: now + 0.04, cancelled: false)
            }
            _ = try await page.evaluateJavaScript("go('/app/one')")
            _ = try await page.evaluateJavaScript("go('/app/two')")
            let other = base.appendingPathComponent("other"), third = base.appendingPathComponent("third")
            tab.load(other, by: .you)
            #expect(await settled(tab, at: other))
            tab.load(third, by: .you)
            #expect(await settled(tab, at: third))
            await showsCurrent("loaded")
            let steps: [(String, @MainActor () -> Void)] = [
                ("back button between pages", { tab.goBack() }),
                ("back button from a page to the app", { tab.goBack() }),
                ("back button within the app", { tab.goBack() }),
                ("swipe back within the app", { swipe(-1) }),
                ("forward button within the app", { tab.goForward() }),
                ("swipe forward within the app", { swipe(1) }),
                ("forward button to a page", { tab.goForward() }),
                ("forward button between pages", { tab.goForward() }),
                ("swipe back between pages", { swipe(-1) }),
                ("swipe back to the app", { swipe(-1) }),
                ("swipe forward to a page", { swipe(1) }),
                ("back button after a swipe", { tab.goBack() }),
                ("forward button after a swipe", { tab.goForward() }),
                ("swipe forward between pages", { swipe(1) }),
                ("swipe back again", { swipe(-1) }),
            ]
            for (name, step) in steps {
                step()
                await showsCurrent(name)
            }
            // One after another without waiting for each page to take over.
            swipe(-1)
            tab.goBack()
            await showsCurrent("button straight after a swipe")
            swipe(1)
            swipe(1)
            await showsCurrent("swipe straight after a swipe")
            tab.goBack()
            swipe(-1)
            await showsCurrent("swipe straight after a button")
        }
    }

    /// #625: a page that moves to its own routes (pushState, as GitHub does) is pictured as each route is left, by a
    /// click or by itself, so a swipe back shows that route's picture from the first frame to the one it settles on.
    @Test func swipingBackToAPushStateRouteShowsItsPictureEveryFrame() async throws {
        #if DEBUG
        let wasTracking = SwipeNavigator.swipeTrackingOverride
        SwipeNavigator.swipeTrackingOverride = true
        defer { SwipeNavigator.swipeTrackingOverride = wasTracking }
        #endif
        let wasOn = SwipeNavigator.isOn
        SwipeNavigator.isOn = true
        defer { SwipeNavigator.isOn = wasOn }
        try #require(SwipeNavigator.swipeTrackingEnabled && SwipeNavigator.isOn, "swiping between pages is off on this Mac")
        let colors = ["/app/home": "#ff0000", "/app/one": "#00ff00", "/app/two": "#0000ff"]
        let app = """
        <title>App</title><body style='margin:0;height:100vh'><script>
        const colors = \(String(decoding: try JSONEncoder().encode(colors), as: UTF8.self))
        function show() { document.title = location.pathname; document.body.style.background = colors[location.pathname] }
        function go(path) { history.pushState({}, '', path); show() }
        addEventListener('popstate', show); show()
        </script>
        """
        let server = try LocalPageServer { _, path in path.hasPrefix("/app") ? .html(app) : LocalPageServer.Reply(status: "404 Not Found") }
        let base = try await server.start()
        defer { server.stop() }
        let home = base.appendingPathComponent("app/home")
        try await pageWindow(home) { controller, tab in
            try #require(await settled(tab, at: home))
            // Loading can finish while the page is still hidden behind its first frame.
            // A click during that interval would defer the picture until after the route changed.
            try #require(await until { tab.pageShows && tab.hasLoadedOnce })
            let page = try #require(tab.webView as? BrowserWebView)
            let window = try #require(page.window)
            /// The route a picture shows, by its color in the middle.
            @MainActor func pictured(_ image: CGImage?) -> String? {
                guard let image, let pixel = image.cropping(to: CGRect(x: image.width / 2, y: image.height / 2, width: 1, height: 1)),
                      let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
                context.draw(pixel, in: CGRect(x: 0, y: 0, width: 1, height: 1))
                guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
                let hex = "#" + [data[0], data[1], data[2]].map { $0 > 128 ? "ff" : "00" }.joined()
                return colors.first { $0.value == hex }?.key
            }
            // To /app/one, then a click on it at once and on to /app/two: only the click can picture /app/one.
            _ = try await page.evaluateJavaScript("go('/app/one')")
            try #require(await until {
                tab.title == "/app/one" && tab.movesItself && page.backForwardList.currentItem?.url.path == "/app/one"
            })
            let spot = page.convert(NSPoint(x: page.bounds.midX, y: page.bounds.midY), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let click = try #require(NSEvent.mouseEvent(with: type, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                if type == .leftMouseDown { page.mouseDown(with: click) } else { page.mouseUp(with: click) }
            }
            _ = try await page.evaluateJavaScript("go('/app/two')")
            #expect(await until { tab.title == "/app/two" })
            let one = try #require(page.backForwardList.backItem)
            #expect(one.url.path == "/app/one")
            #expect(await until { page.snapshots.entry(for: one)?.image != nil }, "the route left is pictured")
            #expect(pictured(page.snapshots.entry(for: one)?.image) == "/app/one", "pictured as itself")
            // Long enough for /app/two's own picture, so its route is pictured by itself too.
            try await Task.sleep(for: .milliseconds(1500))
            let two = try #require(page.backForwardList.currentItem)
            #expect(pictured(page.snapshots.entry(for: two)?.image) == "/app/two", "a route is pictured once it has drawn")
            let swipe = page.swipeNavigator
            let room: (left: Bool, right: Bool) = (false, false)
            let start = ProcessInfo.processInfo.systemUptime
            var frames: [String] = []
            @MainActor func record(_ label: String) {
                guard let stage = controller.root.card.debugSwipeStage else { frames.append("\(label): none"); return }
                let shows = stage.debugShowsPicture ? pictured(stage.debugPicture) ?? "unknown picture" : "placeholder"
                frames.append("\(label): \(shows)")
            }
            _ = swipe.handle(try scroll(phase: 1, dx: 2, at: start), room: room)
            record("down")
            var step = 0
            while !swipe.isArmed, step < 60 {
                step += 1
                _ = swipe.handle(try scroll(phase: 2, dx: 6, at: start + Double(step) * 0.05), room: room)
                CATransaction.flush()
                record("step \(step)")
            }
            #expect(swipe.isArmed, "it arms")
            _ = swipe.handle(try scroll(phase: 4, at: start + Double(step + 1) * 0.05), room: room)
            record("let go")
            let lift = Date()
            while controller.root.card.debugSwipeStage != nil, Date().timeIntervalSince(lift) < 3 {
                try await Task.sleep(for: .milliseconds(16))
                if controller.root.card.debugSwipeStage != nil { record("after \(Int(Date().timeIntervalSince(lift) * 1000)) ms") }
            }
            #expect(controller.root.card.debugSwipeStage == nil, "the picture gives way to the page")
            // Before the first frame that moves the page, nothing shows yet; from there on, the picture every frame.
            let shown = frames.drop { $0.hasSuffix(": none") }
            #expect(shown.count > 5, "the slide shows: \(frames)")
            let wrong = shown.filter { !$0.hasSuffix(": /app/one") }
            #expect(wrong.isEmpty, "every frame shows /app/one's picture: \(wrong)")
            #expect(await settled(tab, at: base.appendingPathComponent("app/one")), "back on /app/one")
        }
    }

    /// Clicks and scrolls on a route pictured a moment ago take no new picture each time: WebKit paints the whole
    /// page for every one. What changes is still pictured once the moment has passed.
    @Test func clicksAndScrollsOnARouteJustPicturedTakeNoNewPictureEachTime() async throws {
        try #require(SwipeNavigator.anyOn, "swiping between pages is off on this Mac")
        let app = """
        <title>App</title><body style='margin:0;height:300vh;background:#ff0000'><script>
        function go(path) { history.pushState({}, '', path); document.title = path }
        </script>
        """
        let server = try LocalPageServer { _, path in path.hasPrefix("/app") ? .html(app) : LocalPageServer.Reply(status: "404 Not Found") }
        let base = try await server.start()
        defer { server.stop() }
        let home = base.appendingPathComponent("app/home")
        try await pageWindow(home) { controller, tab in
            #expect(await settled(tab, at: home))
            let page = try #require(tab.webView as? BrowserWebView)
            let window = try #require(page.window)
            _ = try await page.evaluateJavaScript("go('/app/one')")
            #expect(await until { tab.title == "/app/one" })
            // Pictured once the route has drawn.
            try await Task.sleep(for: .milliseconds(1500))
            let one = try #require(page.backForwardList.currentItem)
            #expect(page.snapshots.entry(for: one)?.image != nil)
            let before = page.snapshots.debugTaken
            let spot = page.convert(NSPoint(x: page.bounds.midX, y: page.bounds.midY), to: nil)
            for _ in 0..<4 {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    let click = try #require(NSEvent.mouseEvent(with: type, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                    if type == .leftMouseDown { page.mouseDown(with: click) } else { page.mouseUp(with: click) }
                }
                try await Task.sleep(for: .milliseconds(300))
            }
            #expect(page.snapshots.debugTaken == before, "\(page.snapshots.debugTaken - before) pictures for four clicks")
            // A short scroll and a pause.
            let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -40, wheel2: 0, wheel3: 0))
            page.scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
            try await Task.sleep(for: .milliseconds(700))
            #expect(page.snapshots.debugTaken == before, "\(page.snapshots.debugTaken - before) pictures for a short scroll")
            // Where it was left is pictured once the moment has passed.
            #expect(await until(5) { page.snapshots.debugTaken == before + 1 }, "\(page.snapshots.debugTaken - before) pictures")
            try await Task.sleep(for: .milliseconds(500))
            #expect(page.snapshots.debugTaken == before + 1)
            _ = controller
        }
    }

    @Test func swipePicturesStopAsSoonAsTheFirstVideoStarts() async throws {
        let server = try LocalPageServer { _, _ in .html("<body>Feed</body>") }
        let base = try await server.start()
        defer { server.stop() }
        let feed = base.appendingPathComponent("feed")
        try await pageWindow(feed) { _, tab in
            try #require(await settled(tab, at: feed))
            let page = try #require(tab.webView as? BrowserWebView)
            #expect(!PageVideos.shared.avoidsSnapshot(in: page))
            _ = try await page.callAsyncJavaScript("""
                const v = document.createElement('video');
                v.muted = true;
                v.playsInline = true;
                document.body.append(v);
                \(TestMovie.source)
                changeVideo();
                await new Promise((resolve, reject) => {
                  v.addEventListener('play', () => resolve(), { once: true });
                  v.play().catch(reject);
                });
                """, arguments: [:], in: nil, contentWorld: .page)
            #expect(PageVideos.shared.avoidsSnapshot(in: page))
            _ = try await page.evaluateJavaScript("document.querySelector('video').remove(); dispatchEvent(new Event('resize'))")
            #expect(await until { !PageVideos.shared.avoidsSnapshot(in: page) })
        }
    }

    @Test func aVideoFeedDoesNotQueueSwipePicturesAheadOfClicks() async throws {
        try #require(SwipeNavigator.anyOn)
        let app = """
        <body style="margin:0;height:300vh"><video muted playsinline loop></video>
        <script>
        const v = document.querySelector('video');
        \(TestMovie.source)
        changeVideo();
        v.play();
        let presses = 0;
        document.onclick = () => { presses++; if (v.paused) v.play(); else v.pause(); };
        </script>
        """
        let server = try LocalPageServer { _, path in .html(path == "/plain" ? "<title>Plain</title>" : app) }
        let base = try await server.start()
        defer { server.stop() }
        let feed = base.appendingPathComponent("feed")
        try await pageWindow(feed) { _, tab in
            try #require(await settled(tab, at: feed))
            let page = try #require(tab.webView as? BrowserWebView)
            let window = try #require(page.window)
            try #require(await until { PageVideos.shared.playing(in: page, any: true) != nil })
            let before = page.snapshots.debugTaken
            _ = try await page.evaluateJavaScript("history.pushState({}, '', '/reel/2'); 1")
            try #require(await until { tab.movesItself && page.backForwardList.currentItem?.url.path == "/reel/2" })
            let spot = page.convert(NSPoint(x: 60, y: 60), to: nil)
            for count in 1...2 {
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    let click = try #require(NSEvent.mouseEvent(with: type, location: spot, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                    if type == .leftMouseDown { page.mouseDown(with: click) } else { page.mouseUp(with: click) }
                }
                try #require(await untilAsync {
                    (try? await page.evaluateJavaScript("presses === \(count) && v.paused === \(count == 1)") as? Bool) == true
                })
                try await Task.sleep(for: .milliseconds(1400))
                #expect(page.snapshots.debugTaken == before)
            }
            tab.refreshPictureAfterScroll()
            try await Task.sleep(for: .seconds(SwipeSnapshots.retake + 0.8))
            #expect(page.snapshots.debugTaken == before)
            let plain = base.appendingPathComponent("plain")
            tab.load(plain)
            try #require(await settled(tab, at: plain))
            try #require(await until { page.snapshots.debugTaken > before })
        }
    }

    /// With swiping between pages off, loads, scrolls and leaving a page take no picture of it: no swipe could show
    /// it. Turned back on, the page is pictured again.
    @Test func aPageIsNotPicturedForSwipesWhileSwipingIsOff() async throws {
        let server = try LocalPageServer { _, _ in .html("<title>Page</title><body style='margin:0;height:300vh'>page") }
        let base = try await server.start()
        defer { server.stop() }
        let url = base.appendingPathComponent("page")
        let was = SwipeNavigator.isOn
        defer { SwipeNavigator.isOn = was }
        SwipeNavigator.isOn = false
        try await pageWindow(url) { controller, tab in
            #expect(await settled(tab, at: url))
            let page = try #require(tab.webView as? BrowserWebView)
            let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -40, wheel2: 0, wheel3: 0))
            page.scrollWheel(with: try #require(NSEvent(cgEvent: wheel)))
            tab.keepPictureForSwipes()
            // Past the load's and the scroll's waits.
            try await Task.sleep(for: .milliseconds(1500))
            #expect(page.snapshots.debugTaken == 0)
            SwipeNavigator.isOn = true
            if SwipeNavigator.anyOn {
                tab.keepPictureForSwipes()
                #expect(page.snapshots.debugTaken == 1)
            }
            _ = controller
        }
    }

    /// tabs.md: "⇧-click or Open Link in Zigzag Mini → a Zigzag Mini centered over the window's page" and "⌘O in a
    /// Mini opened from a page → the same live page becomes a tab right after the one it came from".
    @Test func aLinkInMiniComesBackToTheWindowAsATab() async throws {
        let inPage = InPageMiniSettings.isEnabled
        InPageMiniSettings.isEnabled = false
        defer { InPageMiniSettings.isEnabled = inPage }
        try await pages(["link": "<title>Link</title><p>link"]) { urls in
            let link = try #require(urls["link"])
            try await pageWindow(URL(string: "http://127.0.0.1:9/everyday/source")!) { controller, source in
                let others = MiniWindowController.all
                controller.tab(source, openURL: link, disposition: .mini)
                let mini = try #require(MiniWindowController.all.first { candidate in !others.contains { $0 === candidate } })
                defer { if mini.window?.isVisible == true { mini.window?.close() } }
                #expect(mini.window?.isVisible == true)
                #expect(mini.fromPage && mini.source === controller)
                #expect(await screen(controller).page === source, "the window's page stays behind it")
                #expect(controller.tabManager.tabs(in: space).count == 1)
                let page = mini.tab
                #expect(await until { page.url == link })
                mini.openInZigzag()
                #expect(await until { controller.tabManager.tabs(in: space).contains { $0 === page } })
                #expect(controller.tabManager.tabs(in: space).map(\.id) == [source.id, page.id])
                await expectShown(page, in: controller, "back in the window")
                #expect(await until { mini.window?.isVisible != true }, "the Mini is gone")
            }
        }
    }

    /// shortcuts.md: "⌘F → the find bar; ⌘F again with its field focused hides it", the count beside the field
    /// following what's typed.
    @Test func findInPageCountsWhatIsTyped() async throws {
        try await pages(["find": "<title>Find</title><p>apple pear apple</p><p>plum apple</p>"]) { urls in
            let url = try #require(urls["find"])
            try await pageWindow(url) { controller, tab in
                #expect(await settled(tab, at: url))
                controller.showFindBar(nil)
                #expect(controller.findBar.isVisible)
                let editor = try #require(controller.window?.firstResponder as? NSTextView)
                editor.insertText("apple", replacementRange: NSRange(location: NSNotFound, length: 0))
                #expect(await until { controller.findBar.debugCount.contains("3") }, "\(controller.findBar.debugCount)")
                editor.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
                #expect(await until { !controller.findBar.debugCount.isEmpty && !controller.findBar.debugCount.contains("3") },
                        "\(controller.findBar.debugCount)")
                controller.showFindBar(nil)
                #expect(!controller.findBar.isVisible)
                #expect(await screen(controller).page === tab)
            }
        }
    }

    /// shortcuts.md: "⌥⌘R → Reader on or off".
    @Test func readerComesOnOverThePageAndGoesOff() async throws {
        let paragraph = "<p>" + String(repeating: "Reading a long article about rivers and the towns along them, one sentence after another. ", count: 12) + "</p>"
        let html = "<title>Rivers</title><article><h1>Rivers</h1>" + String(repeating: paragraph, count: 8) + "</article>"
        try await pages(["article": html]) { urls in
            let url = try #require(urls["article"])
            try await pageWindow(url) { controller, tab in
                #expect(await settled(tab, at: url))
                controller.toggleReader(nil)
                #expect(await until(10) { controller.isReaderOnHere }, "Reader is on")
                let reader = try #require(controller.readerHere)
                #expect(reader.window === controller.window && !reader.isHidden)
                #expect(controller.sidebar.address.readerButton.isSelected)
                controller.toggleReader(nil)
                #expect(await until { !controller.isReaderOnHere }, "Reader is off")
                #expect(!controller.sidebar.address.readerButton.isSelected)
                #expect(await screen(controller).page === tab)
            }
        }
    }

    /// address-bar.md: Reader stays offered on a section of an article, back from it and as the page loads again; it follows
    /// a site that changes pages without loading, Back and Forward too, and goes as the next page comes.
    @Test func readerIsOfferedOnSectionsAndRoutes() async throws {
        let paragraph = "<p>" + String(repeating: "Reading a long article about rivers and the towns along them, one sentence after another. ", count: 12) + "</p>"
        let html = """
        <title>Rivers</title><article><h1>Rivers</h1>\(String(repeating: paragraph, count: 3))<h2 id='towns'>Towns</h2></article>
        <script>
        const article = document.querySelector('article')
        onpopstate = () => location.pathname == '/list' ? article.remove() : document.body.append(article)
        function go(path) { history.pushState(null, '', path); onpopstate() }
        </script>
        """
        // The next page says a few words and is never all here.
        let next = LocalPageServer.Reply(body: Data(("<title>Next</title><p>next" + String(repeating: " ", count: 2000)).utf8), sendsOnly: 1000)
        let server = try LocalPageServer { _, path in path == "/next" ? next : .html(html) }
        let base = try await server.start()
        defer { server.stop() }
        try await pageWindow(base.appendingPathComponent("rivers")) { _, tab in
            #expect(await until(10) { tab.isArticle })
            let page = try #require(tab.webView)
            var went = 0
            let watch = tab.changed.observe { if $0 == .reader, !tab.isArticle { went += 1 } }
            _ = try await page.evaluateJavaScript("location.hash = 'towns'; ''")
            #expect(await until { tab.url?.fragment() == "towns" && tab.canGoBack })
            tab.goBack()
            #expect(await until { tab.url?.fragment() == nil })
            // Longer than it waits to read the page again.
            try await Task.sleep(for: .seconds(2))
            #expect(tab.isArticle && went == 0, "still the article")
            let commits = tab.documentCommits
            tab.reload()
            #expect(await until(10) { tab.documentCommits > commits && !page.isLoading })
            #expect(tab.isArticle && went == 0, "the article loaded again")
            watch.cancel()
            _ = try await page.evaluateJavaScript("go('/list'); ''")
            #expect(await until(10) { !tab.isArticle }, "a list isn't one")
            _ = try await page.evaluateJavaScript("go('/lakes'); ''")
            #expect(await until(10) { tab.isArticle }, "the next article")
            tab.goBack()
            #expect(await until(10) { !tab.isArticle }, "back at the list")
            tab.goForward()
            #expect(await until(10) { tab.isArticle }, "forward to the article")
            tab.load(base.appendingPathComponent("next"), by: .you)
            #expect(await until(10) { !tab.isArticle }, "the next page")
        }
    }

    /// shortcuts.md: "⌘L → the command bar opens over the address"; an address typed there and Return loads in the
    /// tab you're on, with no new tab.
    @Test func typingAnAddressAndReturnLoadsItInTheTab() async throws {
        try await pages(["here": "<title>Here</title><p>here", "there": "<title>There</title><p>there"]) { urls in
            let here = try #require(urls["here"]), there = try #require(urls["there"])
            try await pageWindow(here) { controller, tab in
                #expect(await settled(tab, at: here))
                controller.openLocation(nil)
                #expect(controller.commandBar.isVisible && controller.commandBar.mode == .editCurrent)
                controller.commandBar.debugType(there.absoluteString)
                #expect(controller.commandBar.debugState["typed"] as? String == there.absoluteString)
                controller.commandBar.debugEnter()
                #expect(!controller.commandBar.isVisible)
                #expect(await settled(tab, at: there))
                #expect(controller.tabManager.tabs(in: space).map(\.id) == [tab.id])
                await expectShown(tab, in: controller, "the typed page")
            }
        }
    }

    /// shortcuts.md: "⌘, → Settings … opens as a tab in the front window"; settings.md: "Settings opened on one pane →
    /// only that pane's rows are made". Each pane opens shown, building only itself, well inside a stall.
    @Test func settingsOpensOnEachPane() async throws {
        try await inWindow(["Tab"]) { controller, tabs in
            for pane in SettingsPane.allCases where pane != .websiteData {
                // CPU time on this thread, where Settings is built, so other processes sharing the Mac don't count.
                let start = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                SettingsPage.open(pane, in: controller)
                controller.root.layoutSubtreeIfNeeded()
                let took = Duration.nanoseconds(Int64(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - start))
                let tab = try #require(controller.tabManager.selectedTab, "\(pane)")
                let view = try #require(tab.settingsView, "\(pane)")
                view.layoutSubtreeIfNeeded()
                #expect(view.pane == pane)
                #expect(view.debugBuiltPanes == [pane], "\(pane): \(view.debugBuiltPanes)")
                #expect(view.window === controller.window, "\(pane) on screen")
                #expect(await screen(controller).lit == [tab.displayTitle], "\(pane)")
                #expect(took < .seconds(2), "\(pane) took \(took)")
                controller.closeTab(nil)
                await expectShown(tabs[0], in: controller, "\(pane) closed")
            }
        }
    }
}

/// A picture that counts where it's drawn: on the main thread or off it.
nonisolated final class DrawnRep: NSImageRep, @unchecked Sendable {
    final class Record: @unchecked Sendable {
        private let lock = NSLock()
        private var main = 0, other = 0
        var onMain: Int { lock.withLock { main } }
        var offMain: Int { lock.withLock { other } }
        func note() { lock.withLock { if Thread.isMainThread { main += 1 } else { other += 1 } } }
    }

    let record: Record

    init(record: Record, size: NSSize) {
        self.record = record
        super.init()
        self.size = size
        pixelsWide = Int(size.width) * 2
        pixelsHigh = Int(size.height) * 2
    }

    required init?(coder: NSCoder) { nil }

    override func copy(with zone: NSZone? = nil) -> Any { DrawnRep(record: record, size: size) }

    override func draw() -> Bool {
        record.note()
        NSColor.systemTeal.setFill()
        NSRect(origin: .zero, size: size).fill()
        return true
    }
}

// MARK: Split undo for every kind (specs/splits.md)

extension EverydayFlowsTests {
    /// What sits beside an ordinary tab: another tab, a pinned page, one in a folder or a favorite; or a split of two
    /// saved pages: two pinned pages, or two favorites.
    enum PaneKind: String, CaseIterable { case tab, pinned, pinnedInFolder, favorite, pinnedPair, favoritePair }

    /// Open in Split View from the row's menu, a row dropped on the page, a row dropped on a tab's row or a tab on the
    /// saved row, Separate Tabs, closing the saved page, closing the other one.
    enum SplitAction: String, CaseIterable { case menu, dropOnPage, rowDropOntoTab, rowDropOntoPage, separate, closePage, closeOther }

    /// A page's name in these tests: the last part of its address, which a failed load doesn't change.
    private func pageName(_ tab: Tab) -> String {
        (tab.bookmarkID.flatMap { Library.shared.bookmark($0)?.url } ?? tab.url)?.lastPathComponent ?? "?"
    }

    /// The window's tabs, the saved pages loaded, the splits on screen and, with `selection`, the page you're on.
    private func splitState(_ controller: BrowserWindowController, selection: Bool = true) -> String {
        let manager = controller.tabManager
        let marks = Library.shared.bookmarks(in: space) + Library.shared.favorites(in: Library.shared.profileID(ofSpace: space))
        let loaded = marks.filter { manager.bookmarkTab(for: $0.id) != nil }.map(\.url.lastPathComponent).sorted()
        let splits = Set(manager.allTabs.compactMap { manager.split(for: $0) }.map { $0.ids.map { id in manager.tab(with: id).map(pageName) ?? "?" }.joined(separator: "|") })
        let on = selection ? " on \(manager.selectedTab.map(pageName) ?? "none")" : ""
        return "tabs \(manager.tabs(in: space).map(pageName)) loaded \(loaded) splits \(splits.sorted())\(on)"
    }

    /// The pinned pages, folders, pinned splits and favorites by their pages' addresses, whatever ids they got.
    private func savedState() -> String {
        func name(_ id: UUID) -> String { Library.shared.bookmark(id)?.url.lastPathComponent ?? "?" }
        let profile = Library.shared.profileID(ofSpace: space)
        let pins = Library.shared.bookmarks(in: space).map(\.url.lastPathComponent)
        let folders = Library.shared.folders(in: space).map { "\($0.name)\($0.bookmarkIDs.map(name))" }
        let pinnedSplits = Library.shared.pinnedSplits(in: space).map { $0.ids.map(name).joined(separator: "|") }
        let favorites = Library.shared.favoriteTiles(in: profile).map { ([$0.0] + $0.partners).map(\.url.lastPathComponent).joined(separator: "|") }
        return "pins \(pins) folders \(folders) pinned splits \(pinnedSplits) favorites \(favorites)"
    }

    /// splits.md: every split action ⌘Z takes back with tabs, it takes back the same way with a pinned page, one in a
    /// folder or a favorite as one page or both: the saved page back where it was, loaded or not as it was, the
    /// selection as before; ⇧⌘Z does it again, and nothing saved is lost or doubled.
    @Test(arguments: PaneKind.allCases, SplitAction.allCases)
    func everySplitActionUndoesAndRedoesForEachKind(kind: PaneKind, action: SplitAction) async throws {
        try await inWindow(["A", "B", "C"], addressed: [0, 1, 2]) { controller, tabs in
            let manager = controller.tabManager
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            defer { undo.groupsByEvent = true }
            // One event's worth of change, one ⌘Z, as clicks and drops are.
            func step(_ body: () throws -> Void) rethrows { undo.beginUndoGrouping(); defer { undo.endUndoGrouping() }; try body() }
            let mark: Bookmark?, partner: Bookmark?
            switch kind {
            case .tab: (mark, partner) = (nil, nil)
            case .pinned, .pinnedInFolder: (mark, partner) = (try pin("P"), nil)
            case .favorite: (mark, partner) = (favorite("F"), nil)
            case .pinnedPair: (mark, partner) = (try pin("P"), try pin("Q"))
            case .favoritePair: (mark, partner) = (favorite("F"), favorite("G"))
            }
            if kind == .pinnedInFolder, let mark {
                let folder = try #require(Library.shared.addFolder(named: "Folder", with: [mark.id], in: space))
                Library.shared.setFolderOpen(folder.id, true)
            }
            controller.sidebar.list.reload(animated: false)
            controller.listSelect(tabs[0])
            await settle()
            let pair = kind == .pinnedPair || kind == .favoritePair
            let item: SidebarItem = mark.map { .bookmark($0.id) } ?? .tab(tabs[1].id)
            /// The saved page's tab (the other tab's for `.tab`), and the page beside it.
            let page = { mark.flatMap { manager.bookmarkTab(for: $0.id) } ?? (mark == nil ? tabs[1] : nil) }
            let besidePage = { partner.flatMap { manager.bookmarkTab(for: $0.id) } ?? page().flatMap { manager.partners(of: $0).first } }
            @MainActor func split() throws {
                switch kind {
                case .favorite: controller.dropOnMiddle(.tab(tabs[0].id), onto: .pinned(mark!.id), onRight: false)
                case .pinnedPair: controller.dropOnMiddle(.pinned(partner!.id), onto: .pinned(mark!.id), onRight: true)
                case .favoritePair: controller.sidebar.favorites.onJoin?(partner!, mark!.id, true)
                default:
                    let menu = mark.map { SidebarMenus.itemMenu(for: .pinned(($0).id), controller: controller) } ?? SidebarMenus.itemMenu(for: .tab((tabs[1]).id), controller: controller)
                    let open = try #require(menuItem("Open in Split View", in: menu), "\(kind) offers Open in Split View")
                    NSApp.sendAction(try #require(open.action), to: open.target, from: open)
                }
            }
            if [.separate, .closePage, .closeOther].contains(action) {
                try step { try split() }
                await settle()
                #expect(page().map { manager.split(for: $0) != nil } == true, "\(kind) split")
            }
            let before = splitState(controller), beforeLibrary = Library.shared.snapshot
            var closed: Tab?
            try step {
                switch action {
                case .menu:
                    // A favorite belongs to every space, two saved pages to rows of their own: no tab beside them.
                    guard !pair, kind != .favorite else { return }
                    try split()
                case .dropOnPage:
                    guard !pair, kind != .favorite else { return }
                    let card = controller.root.card
                    card.layoutSubtreeIfNeeded()
                    controller.listDragOverPage(at: card.convert(NSPoint(x: card.bounds.maxX - 40, y: card.bounds.midY), to: nil), item: item)
                    #expect(controller.listDropOnPage(item))
                case .rowDropOntoTab:
                    // Dropped on a tab's row, a pinned page comes down among the tabs; a favorite never does.
                    switch kind {
                    case .tab: controller.dropOnMiddle(.tab(tabs[1].id), onto: .tab(tabs[0].id), onRight: true)
                    case .pinned, .pinnedInFolder: controller.dropOnMiddle(.pinned(mark!.id), onto: .tab(tabs[0].id), onRight: true)
                    default: return
                    }
                case .rowDropOntoPage:
                    // Onto the saved row, the tab joins it: pinned there, or a favorite with it.
                    switch kind {
                    case .tab: controller.dropOnMiddle(.tab(tabs[0].id), onto: .tab(tabs[1].id), onRight: false)
                    case .pinned, .pinnedInFolder: controller.dropOnMiddle(.tab(tabs[0].id), onto: .pinned(mark!.id), onRight: false)
                    case .favorite: controller.dropOnMiddle(.tab(tabs[0].id), onto: .pinned(mark!.id), onRight: false)
                    case .pinnedPair, .favoritePair: try split()
                    }
                case .separate:
                    switch kind {
                    case .favorite, .favoritePair:
                        let separate = try #require(menuItem("Separate Tabs", in: SidebarMenus.itemMenu(for: .pinned((mark!).id), controller: controller)))
                        NSApp.sendAction(try #require(separate.action), to: separate.target, from: separate)
                    default: controller.unsplitWithUndo(try #require(page()))
                    }
                case .closePage:
                    closed = try #require(page(), "\(kind) loaded")
                    controller.listClose(closed!)
                case .closeOther:
                    closed = try #require(besidePage(), "\(kind) beside")
                    controller.listClose(closed!)
                }
            }
            await settle()
            let after = splitState(controller), afterSaved = savedState()
            guard after != before || Library.shared.snapshot != beforeLibrary else {
                // Not offered for this kind (specs/splits.md, specs/pinning.md): nothing changed, nothing to undo.
                #expect([.menu, .dropOnPage, .rowDropOntoTab].contains(action) && (pair || kind == .favorite), "\(kind) \(action) changed nothing")
                return
            }
            // Closed and brought back, a page comes back as the one you're on, as a tab does.
            let selection = closed == nil
            let closedName = closed.map(pageName)
            let expected = selection ? before : before.components(separatedBy: " on ").first!
            #expect(controller.handleUndoKey(redo: false), "\(kind) \(action) ⌘Z")
            await settle()
            #expect(splitState(controller, selection: selection) == expected, "\(kind) \(action) ⌘Z")
            #expect(Library.shared.snapshot == beforeLibrary, "\(kind) \(action) ⌘Z puts back the library as it was")
            if let closedName { #expect(manager.selectedTab.map(pageName) == closedName, "\(kind) \(action) ⌘Z shows the page closed") }
            #expect(controller.handleUndoKey(redo: true), "\(kind) \(action) ⇧⌘Z")
            await settle()
            #expect(splitState(controller) == after, "\(kind) \(action) ⇧⌘Z")
            #expect(savedState() == afterSaved, "\(kind) \(action) ⇧⌘Z saves the same pages")
            #expect(controller.handleUndoKey(redo: false), "\(kind) \(action) ⌘Z again")
            await settle()
            #expect(splitState(controller, selection: selection) == expected, "\(kind) \(action) ⌘Z again")
        }
    }

    /// splits.md: "Close Split View in the row's menu → closes every page; one ⌘Z brings them all back", with a
    /// pinned page as one of them.
    @Test func closingASplitWithAPinnedPageBringsBothBack() async throws {
        try await inWindow(["A", "B"], addressed: [0, 1]) { controller, tabs in
            let manager = controller.tabManager
            let mark = try pin("P")
            controller.sidebar.list.reload(animated: false)
            controller.listSelect(tabs[0])
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            defer { undo.groupsByEvent = true }
            func step(_ body: () throws -> Void) rethrows { undo.beginUndoGrouping(); defer { undo.endUndoGrouping() }; try body() }
            step { controller.splitWithUndo(tabs[0], withBookmark: mark) }
            let pinned = try #require(manager.bookmarkTab(for: mark.id))
            await settle()
            let before = splitState(controller, selection: false)
            #expect(before.contains("splits [\"0|P\"]"), "\(before)")
            let close = try #require(menuItem("Close Split View", in: SidebarMenus.itemMenu(for: .tab((tabs[0]).id), controller: controller)))
            try step { NSApp.sendAction(try #require(close.action), to: close.target, from: close) }
            #expect(manager.bookmarkTab(for: mark.id) == nil && pinned.isClosed && tabs[0].isClosed)
            controller.sidebarUndo.undo()
            await settle()
            #expect(splitState(controller, selection: false) == before)
        }
    }

    /// bookmarks.md: Open in Split View on a bookmark opens it beside the page; ⌘Z closes it again.
    @Test func aBookmarkOpenedInSplitViewUndoesWithItsTab() async throws {
        try await inWindow(["A", "B"], addressed: [0, 1]) { controller, tabs in
            controller.listSelect(tabs[0])
            let before = splitState(controller)
            controller.openBookmarkInSplit(try #require(URL(string: "http://127.0.0.1:9/everyday/bar")))
            await settle()
            #expect(splitState(controller).contains("splits [\"0|bar\"]"))
            controller.sidebarUndo.undo()
            await settle()
            #expect(splitState(controller) == before)
            controller.sidebarUndo.redo()
            await settle()
            #expect(splitState(controller).contains("splits [\"0|bar\"]"))
        }
    }
}

// MARK: The insertion line beside an empty folder

extension EverydayFlowsTests {
    /// Starts the drag of a pinned page by its row, with a finger to carry it.
    private func startPinDrag(_ id: UUID, list: SidebarListView, in window: NSWindow) throws -> Bool {
        let row = try #require(list.row(forBookmark: id) as? InteractiveView)
        let point = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [],
                                                   timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil,
                                                   eventNumber: 0, clickCount: 1, pressure: 1))
        return row.onDragStart?(down) == true
    }

    /// A pinned page above a shut, empty folder, with a shut live folder below it. Moving the page to the seam
    /// between the two keeps its page index at 0, but its place changes: the line must still show there, and under
    /// the space's name. The fixture puts G above New Folder with Daring Fireball under it.
    @Test func aPinnedPageMovedPastAnEmptyFolderShowsItsLine() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let g = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/line/g")!, title: "G", to: space))
        let empty = try #require(Library.shared.addFolder(named: "New Folder", with: [], in: space))
        Library.shared.setFolderOpen(empty.id, false)
        let live = try #require(Library.shared.addLiveFolder(named: "Daring Fireball",
                                                            source: .feed(URL(string: "https://example.com/line/df")!),
                                                            limit: 10, namedByFeed: false, in: space))
        Library.shared.setLiveItems((0..<10).map { n in
            LiveItem(key: "p\(n)", url: URL(string: "https://example.com/line/df/\(n)")!,
                     title: "DF \(n)", bookmarkID: UUID())
        }, ofFolder: live.id)
        Library.shared.setFolderOpen(live.id, false)
        let above = SidebarDrop(section: .bookmarks, index: 0, folder: nil,
                                place: .gap(above: nil, below: .folder(empty.id), depth: 0))
        #expect(Library.shared.movePinned(.bookmark(g.id), to: above, in: space), "G sits above the empty folder")
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderFrontRegardless()
        let list = controller.sidebar.list
        list.reload(animated: false)
        list.layoutSubtreeIfNeeded()
        let window = try #require(controller.window)
        func frames() -> [String: NSRect] { Dictionary(uniqueKeysWithValues: list.debugRows().map { ($0.0, $0.1) }) }
        let shown = frames()
        let liveRow = try #require(shown["folder:Daring Fireball"])
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { finger.cancel() }
        #expect(try startPinDrag(g.id, list: list, in: window), "the pinned page starts its drag")
        let seam = NSPoint(x: liveRow.midX, y: window.frame.height - (liveRow.minY + 1))
        finger.move(to: seam)
        #expect(list.debugInsertionLine != nil, "the line shows in the seam below the empty folder")
        finger.release(at: seam)
        await settleForDrag(controller)
        let moved = frames()
        let gRow = try #require(moved["pin:G"])
        let folderRow = try #require(moved["folder:New Folder"])
        #expect(gRow.minY > folderRow.minY, "G landed below the empty folder")
        let second = TouchCarry()
        TouchCarry.starting = second
        defer { second.cancel() }
        #expect(try startPinDrag(g.id, list: list, in: window), "G starts its drag again")
        second.move(to: NSPoint(x: folderRow.midX, y: window.frame.height - (folderRow.minY + 1)))
        #expect(list.debugInsertionLine != nil, "the line shows under the space's name")
    }

    /// A tab from another window let go among this window's pinned rows is pinned here, at the place the line showed,
    /// and one ⌘Z takes the pin back.
    @Test func aTabFromAnotherWindowLetGoAmongThePinnedRowsIsPinnedThere() async throws {
        try await inWindow(["A", "B"], addressed: [0, 1]) { source, tabs in
            let first = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/pin/first")!,
                                                                title: "First", to: space))
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let target = BrowserWindowController(tabManager: manager, frame: NSRect(x: 300, y: 100, width: 900, height: 600))
            defer { target.window?.close() }
            await settle()
            let firstAt = try #require(Library.shared.space(space)?.bookmarks.firstIndex { $0.id == first.id })
            let drop = SidebarDrop(section: .bookmarks, index: firstAt, folder: nil,
                                   place: .gap(above: nil, below: .bookmark(first.id), depth: 0))
            _ = target.listPinTabToWindow(tabs[1], from: source, at: drop)
            await settle()
            let pinned = try #require(tabs[1].bookmarkID)
            #expect(manager.tab(with: tabs[1].id) === tabs[1], "the tab is this window's now")
            let pages = Library.shared.space(space)?.bookmarks.map(\.id) ?? []
            let at = try #require(pages.firstIndex(of: pinned), "B is pinned in this space")
            #expect(pages.firstIndex(of: first.id) == at + 1, "it lands just above First, where the line was")
            #expect(Library.shared.bookmark(pinned) != nil)
            target.sidebarUndo.undo()
            await settle()
            #expect(Library.shared.bookmark(pinned) == nil, "one undo takes the pin back")
        }
    }
}
