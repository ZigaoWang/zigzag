import AppKit
import Testing
@testable import Zigzag

/// A list of links pasted into the command bar opens in tabs (#1037).
@MainActor
@Suite(.serialized)
struct LinkListTests {
    private static func list(_ count: Int) -> String { (0..<count).map { "http://127.0.0.1:9/list/\($0)" }.joined(separator: "\n") }

    private func inWindow(tabs count: Int = 1, _ body: (BrowserWindowController, TabManager) throws -> Void) rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.addSpace(name: "Links").id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        for index in 0..<count { manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Here \(index)") }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640))
        defer { controller.window?.close() }
        try body(controller, manager)
    }

    /// As a paste goes in, without the clipboard: the field is told what's coming, then takes it.
    private func paste(_ text: String, into bar: CommandBarController) {
        bar.debugPaste(text)
    }

    private func kinds(_ bar: CommandBarController) -> [CommandResult.Kind] { bar.debugResults.map(\.kind) }

    @Test func aPastedListOffersToOpenItsLinks() throws {
        try inWindow { controller, _ in
            let bar = controller.commandBar
            bar.show(mode: .newTab)
            defer { bar.dismiss() }
            paste(Self.list(5) + "\n", into: bar)
            let results = bar.debugResults
            guard case .links(let links)? = results.first?.kind else { Issue.record("no list: \(results.map(\.title))"); return }
            #expect(links.count == 5 && results[0].title.contains("5"))
            // Then only the search it would have been.
            #expect(results.count == 2)
            guard case .search? = results.last?.kind else { Issue.record("no search"); return }
            #expect(bar.debugState["selected"] as? Int == 0)
        }
    }

    @Test func theLinksOpenBehindInOrderWithoutLoading() throws {
        try inWindow { controller, manager in
            let here = try #require(manager.selectedTab)
            controller.commandBar.show(mode: .newTab)
            paste(Self.list(4), into: controller.commandBar)
            controller.commandBar.debugEnter()
            #expect(manager.selectedTab === here)
            let made = manager.currentTabs.filter { $0 !== here }
            #expect(made.map { $0.url?.lastPathComponent } == ["0", "1", "2", "3"])
            #expect(made.allSatisfy { $0.webView == nil && !$0.isLoading })
            // One loads once it's gone to.
            manager.select(made[2])
            #expect(made[2].webView != nil && made[1].webView == nil)
        }
    }

    @Test func inAnEmptyWindowTheFirstLinkShows() {
        inWindow(tabs: 0) { controller, manager in
            controller.openLinks(LinkList.links(in: Self.list(3)) ?? [])
            #expect(manager.currentTabs.count == 3 && manager.selectedTab === manager.currentTabs.first)
            #expect(manager.currentTabs.dropFirst().allSatisfy { $0.webView == nil })
        }
    }

    @Test func moreThanTenAskFirst() throws {
        try inWindow { controller, manager in
            controller.openLinks(try #require(LinkList.links(in: Self.list(10))))
            #expect(manager.currentTabs.count == 11)
            controller.openLinks(try #require(LinkList.links(in: Self.list(11))))
            #expect(manager.currentTabs.count == 11)
            let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? ConfirmSheet }.first)
            sheet.debugConfirm()
            #expect(manager.currentTabs.count == 22)
        }
    }

    @Test func oneUndoClosesThemAll() throws {
        try inWindow { controller, manager in
            let before = manager.currentTabs.map(\.id)
            controller.openLinks(try #require(LinkList.links(in: Self.list(5))))
            #expect(manager.currentTabs.count == 6)
            controller.sidebarUndo.undo()
            #expect(manager.currentTabs.map(\.id) == before)
        }
    }

    /// The tabs ⌘Z closes are closed tabs like any other: ⇧⌘T brings each back in its place, at the page it had got to.
    @Test func theTabsUndoClosesReopen() throws {
        try inWindow { controller, manager in
            let here = try #require(manager.selectedTab)
            controller.openLinks(try #require(LinkList.links(in: Self.list(3))))
            let opened = manager.currentTabs.filter { $0 !== here }
            let far = URL(string: "http://127.0.0.1:9/list/far")!
            opened[2].moveUnloaded(to: far, title: "Far")
            let pages = manager.currentTabs.map(\.url)
            controller.sidebarUndo.undo()
            #expect(manager.currentTabs.map(\.id) == [here.id] && opened.allSatisfy(\.isClosed))
            #expect(manager.selectedTab === here)
            #expect(manager.reopenClosedTab()?.url == far)
            for _ in 0..<2 { manager.reopenClosedTab() }
            #expect(manager.currentTabs.map(\.url) == pages)
        }
    }

    /// ⌘Z, then ⇧⌘Z: the tabs are open again, so ⇧⌘T brings back the tab you closed yourself, not one more of them.
    @Test func redoTakesTheTabsUndoClosedOffTheClosedOnes() throws {
        try inWindow { controller, manager in
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            func step(_ body: () -> Void) { undo.beginUndoGrouping(); body(); undo.endUndoGrouping() }
            let mine = URL(string: "http://127.0.0.1:9/list/mine")!
            manager.close(manager.newTab(url: mine, select: false))
            let closed = manager.closedTabCount
            let links = try #require(LinkList.links(in: Self.list(3)))
            step { controller.openLinks(links) }
            let opened = manager.currentTabs.map(\.url)
            undo.undo()
            #expect(manager.closedTabCount == closed + 3)
            undo.redo()
            #expect(manager.currentTabs.map(\.url) == opened && manager.closedTabCount == closed)
            #expect(manager.reopenClosedTab()?.url == mine)
        }
    }

    /// One of them closed and brought back before ⌘Z closes them all: ⇧⌘Z brings them back as they were, then closes
    /// that one again.
    @Test func redoAfterOneCameBackPutsThemAllBack() throws {
        try inWindow { controller, manager in
            let undo = controller.sidebarUndo
            undo.groupsByEvent = false
            func step(_ body: () -> Void) { undo.beginUndoGrouping(); body(); undo.endUndoGrouping() }
            let before = manager.currentTabs.map(\.url)
            let links = try #require(LinkList.links(in: Self.list(3)))
            step { controller.openLinks(links) }
            let opened = manager.currentTabs.map(\.url)
            let one = try #require(manager.currentTabs.first { $0.url == links[1].url })
            step { controller.closeWithUndo(one) }
            let closed = manager.currentTabs.map(\.url)
            undo.undo()
            #expect(manager.currentTabs.map(\.url) == opened)
            undo.undo()
            #expect(manager.currentTabs.map(\.url) == before)
            undo.redo()
            #expect(manager.currentTabs.map(\.url) == opened)
            undo.redo()
            #expect(manager.currentTabs.map(\.url) == closed)
        }
    }

    @Test func plainTitledAndMarkdownLines() throws {
        let text = """
        https://example.com/a

          Some Page - https://example.com/b\t
        [A [nested] title](https://example.com/c_(d))
        - [ ](https://example.com/e)
        2. HTTP://Example.com/f
        <https://example.com/g>
        """
        let links = try #require(LinkList.links(in: text))
        #expect(links.map { $0.url.absoluteString } == ["https://example.com/a", "https://example.com/b", "https://example.com/c_(d)", "https://example.com/e",
                                                       "HTTP://Example.com/f", "https://example.com/g"])
        #expect(links.map(\.title) == ["", "Some Page", "A [nested] title", "", "", ""])
        #expect(LinkList.links(in: "https://a.example/\r\nhttps://b.example/")?.count == 2)
    }

    @Test func anythingElseIsNotAList() throws {
        for text in ["https://example.com/a", "https://example.com/a\n\n", "two lines\nof words", "https://example.com/a\nand some words",
                     "https://example.com/a\njavascript:alert(1)", "https://example.com/a\nfile:///etc/hosts", "example.com\nexample.org",
                     "https://\nhttps://example.com", "", "\n\n"] {
            #expect(LinkList.links(in: text) == nil, "\(text)")
        }
        try inWindow { controller, _ in
            let bar = controller.commandBar
            bar.show(mode: .newTab)
            defer { bar.dismiss() }
            paste("two lines\nof words", into: bar)
            let results = bar.debugResults
            #expect(!results.isEmpty && !results.contains { if case .links = $0.kind { true } else { false } })
            #expect(results.contains { if case .search = $0.kind { true } else { false } })
        }
    }

    /// A link and words pasted from several lines are searched, edited or not; a link with a space pasted next opens.
    @Test func aLinkAndWordsFromSeveralLinesAreSearched() throws {
        try inWindow { controller, _ in
            let bar = controller.commandBar
            bar.show(mode: .newTab)
            defer { bar.dismiss() }
            bar.debugFetcher.debugAnswer = { _ in ["zq idea"] }
            @MainActor func opens() -> Bool { kinds(bar).contains { if case .open = $0 { true } else { false } } }
            paste("http://127.0.0.1:9/a\nsome words", into: bar)
            guard case .search? = kinds(bar).first else { Issue.record("not searched"); return }
            #expect(!opens() && kinds(bar).contains(.suggestion("zq idea")))
            bar.debugType((bar.debugState["typed"] as? String ?? "") + " more")
            #expect(!opens())
            let plan = "http://127.0.0.1:9/Shared Documents/Plan.pdf"
            let address = try #require(URL(string: "http://127.0.0.1:9/Shared%20Documents/Plan.pdf"))
            paste(plan, into: bar)
            #expect(Array(kinds(bar).prefix(2)) == [.open(address), .search(plan)] && !kinds(bar).contains(.suggestion("zq idea")))
        }
        // Its suggestions are the engine's, as any search's; a link's text stays on this Mac.
        let text = "http://127.0.0.1:9/a some words"
        #expect(SuggestionFetcher.url(for: text, engine: .duckDuckGo, isOn: true, severalLines: true) != nil)
        #expect(SuggestionFetcher.url(for: text, engine: .duckDuckGo, isOn: true) == nil)
    }

    @Test func editingThePastedTextTakesTheOfferAway() throws {
        try inWindow { controller, _ in
            let bar = controller.commandBar
            bar.show(mode: .newTab)
            defer { bar.dismiss() }
            paste(Self.list(3), into: bar)
            guard case .links? = kinds(bar).first else { Issue.record("no list"); return }
            bar.debugType((bar.debugState["typed"] as? String ?? "") + " more")
            #expect(!kinds(bar).contains { if case .links = $0 { true } else { false } })
        }
    }

    @Test func theFieldsMenuOpensACopiedList() throws {
        try inWindow { controller, manager in
            let bar = controller.commandBar
            bar.show(mode: .newTab)
            let items = bar.pasteItems(for: Self.list(3))
            #expect(items.count == 1 && items[0].title.contains("3"))
            let item = try #require(items.first)
            _ = item.target?.perform(try #require(item.action), with: item)
            #expect(manager.currentTabs.count == 4 && !bar.isVisible)
            // One address, or words, as before.
            #expect(bar.pasteItems(for: "https://example.com").count == 1 && bar.pasteItems(for: "two\nlines").isEmpty)
        }
    }

    @Test func aSplitTakesNoList() throws {
        try inWindow { controller, _ in
            let bar = controller.commandBar
            bar.show(mode: .split)
            defer { bar.dismiss() }
            paste(Self.list(3), into: bar)
            #expect(!kinds(bar).contains { if case .links = $0 { true } else { false } })
            #expect(bar.pasteItems(for: Self.list(3)).isEmpty)
        }
    }
}
