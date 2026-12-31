import AppKit
import Testing
import WebKit
@testable import Zigzag

/// The Bookmarks page (#630): its list, search, keys, menus and what it asks the browser to do.
@MainActor @Suite(.serialized)
struct BookmarksPageTests {
    static let profile = UUID()

    /// Bar: Docs, a Work folder (Plan, Wiki), Café. Other: Recipes.
    static func seed() -> (BookmarkTree, () -> Void) {
        let store = BookmarkStore.shared
        let before = store.snapshot
        store.update(profile) { tree in
            tree.add(.page(URL(string: "https://docs.example.com/")!, title: "Docs"), to: tree.bar)
            let work = tree.folder(named: "Work", in: tree.bar)
            tree.add(.page(URL(string: "https://plan.example.com/")!, title: "Plan"), to: work)
            tree.add(.page(URL(string: "https://wiki.example.com/start")!, title: "Wiki"), to: work)
            tree.add(.page(URL(string: "https://news.example.com/")!, title: "Café news"), to: tree.bar)
            tree.add(.page(URL(string: "https://food.example.com/")!, title: "Recipes"), to: tree.other)
        }
        return (store.tree(profile), { store.restore(before) })
    }

    /// Stands in for the browser: answers from the store, deletes from it, and keeps what the page asked for.
    private final class Browser: NSObject, WKScriptMessageHandlerWithReply {
        var asked: [[String: Any]] = []

        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                                   replyHandler: @escaping @MainActor @Sendable (Any?, String?) -> Void) {
            guard let body = message.body as? [String: Any], let action = body["action"] as? String else { replyHandler(nil, "?"); return }
            asked.append(body)
            if action == "list" {
                replyHandler(BookmarksPage.list(profile: BookmarksPageTests.profile, folder: (body["folder"] as? String).flatMap(UUID.init(uuidString:)),
                                                query: body["query"] as? String ?? ""), nil)
            } else if action == "delete" {
                let ids = (body["ids"] as? [String] ?? []).compactMap(UUID.init(uuidString:))
                BookmarkStore.shared.update(BookmarksPageTests.profile) { $0.remove(ids) }
                message.webView?.evaluateJavaScript("window.zigzagRefresh()")
                replyHandler(true, nil)
            } else {
                replyHandler(true, nil)
            }
        }

        func asked(_ action: String) -> [[String: Any]] { asked.filter { $0["action"] as? String == action } }
    }

    private func load(width: CGFloat = 900) async throws -> (WKWebView, NSWindow, Browser) {
        let browser = Browser()
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.userContentController.addScriptMessageHandler(browser, contentWorld: .page, name: BookmarksPage.Bridge.messageName)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let webView = WKWebView(frame: NSRect(x: 0, y: 0, width: width, height: 700), configuration: configuration)
        window.contentView = webView
        webView.loadHTMLString(BookmarksPage.html(for: webView), baseURL: nil)
        for _ in 0..<100 where try await rows(webView).count < 3 { try await Task.sleep(for: .milliseconds(50)) }
        // The search field takes the keyboard as the page first draws; on a busy Mac that's after the rows, and a row would lose it.
        for _ in 0..<40 where try await run(webView, "return document.activeElement?.id") as? String != "query" { try await Task.sleep(for: .milliseconds(50)) }
        return (webView, window, browser)
    }

    private func run(_ webView: WKWebView, _ body: String) async throws -> Any? {
        try await webView.callAsyncJavaScript(body, contentWorld: .page)
    }

    /// The rows as drawn, each "title" with a "*" when chosen.
    private func rows(_ webView: WKWebView) async throws -> [String] {
        try await run(webView, "return [...document.querySelectorAll('#rows .row')].map((r) => r.querySelector('.title').textContent + (r.classList.contains('selected') ? '*' : ''))") as? [String] ?? []
    }

    private func press(_ webView: WKWebView, _ key: String, shift: Bool = false, meta: Bool = false) async throws {
        _ = try await run(webView, """
            const target = document.activeElement || document.body;
            target.dispatchEvent(new KeyboardEvent('keydown', { key: '\(key)', shiftKey: \(shift), metaKey: \(meta), bubbles: true, cancelable: true }));
            await new Promise((r) => setTimeout(r, 30));
            """)
    }

    /// Shows a folder, and waits until `count` rows of it are drawn.
    private func show(_ folder: UUID, in webView: WKWebView, rows count: Int) async throws {
        _ = try await run(webView, "window.zigzagShowFolder('\(folder.uuidString)');")
        for _ in 0..<100 where try await rows(webView).count != count { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await rows(webView).count == count)
    }

    private func settle() async throws { try await Task.sleep(for: .milliseconds(200)) }

    @Test func showBookmarksReusesTheSpacesTab() async throws {
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        BookmarksPage.open(in: controller)
        BookmarksPage.open(in: controller)
        #expect(controller.tabManager.currentTabs.filter { BookmarksPage.isBookmarks($0.url) }.count == 1)
        #expect(BookmarksPage.isBookmarks(controller.tabManager.selectedTab?.url))
        #expect(controller.tabManager.selectedTab?.displayTitle == BookmarksPage.title)
    }

    @Test func theListIsTheChosenFolderInItsOrder() async throws {
        await BookmarkStoreTests.loaded()
        let (tree, done) = Self.seed()
        defer { done() }
        let (webView, window, _) = try await load()
        #expect(try await rows(webView) == ["Docs", "Work", "Café news"])
        // The column: the bar, its folder, then Other Bookmarks.
        let places = try await run(webView, "return [...document.querySelectorAll('.place .name')].map((p) => p.textContent)") as? [String]
        #expect(places == [BookmarkStore.barName, "Work", BookmarkStore.otherName])
        // A folder's row opens it in the list.
        _ = try await run(webView, "[...document.querySelectorAll('#rows .row')][1].click(); await new Promise((r) => setTimeout(r, 200));")
        #expect(try await rows(webView) == ["Plan", "Wiki"])
        let work = BookmarksPage.list(profile: Self.profile, folder: nil, query: "")
        #expect((work["folder"] as? String) == tree.bar.uuidString)
        withExtendedLifetime(window) {}
    }

    /// With no room for the column, the heading is a button: its menu has every folder, the one shown checked, and
    /// the one chosen shows in the list.
    @Test func aNarrowPageKeepsItsWayBetweenFolders() async throws {
        await BookmarkStoreTests.loaded()
        let (tree, done) = Self.seed()
        defer { done() }
        let drawn = "return [document.querySelector('nav'), document.getElementById('folderButton')].map((e) => e.getClientRects().length > 0)"
        let (wide, wideWindow, _) = try await load()
        #expect(try await run(wide, drawn) as? [Bool] == [true, false])
        let (webView, window, browser) = try await load(width: Tokens.Page.narrowWidth)
        #expect(try await run(webView, drawn) as? [Bool] == [false, true])
        let named = "return document.getElementById('folderButton').textContent"
        #expect(try await run(webView, named) as? String == BookmarkStore.barName)
        _ = try await run(webView, "document.getElementById('folderButton').click();")
        try await settle()
        #expect(browser.asked("folders").last?["folder"] as? String == tree.bar.uuidString)
        // What the browser's menu does with the folder chosen.
        _ = try await run(webView, "window.zigzagShowFolder('\(tree.other.uuidString)');")
        try await settle()
        #expect(try await rows(webView) == ["Recipes"])
        #expect(try await run(webView, named) as? String == BookmarkStore.otherName)
        var chosen: UUID?
        let items = BookmarksPage.folderMenu(profile: Self.profile, shown: tree.other) { chosen = $0 }
            .compactMap { entry -> MenuPanel.Item? in if case .item(let item) = entry { item } else { nil } }
        #expect(items.map(\.title) == BookmarkPanel.folderChoices(in: tree).map(\.title))
        #expect(items.map(\.isChecked) == [false, false, true])
        items.first?.action()
        #expect(chosen == tree.bar)
        withExtendedLifetime((window, wideWindow)) {}
    }

    /// The column's folders are set as `ListItem` is in Settings: a list row's height and text, a gap between, the
    /// chosen one's icon in the accent, and the first on the line of the heading beside it.
    @Test func theFoldersAreSetAsSettingsPlacesAre() async throws {
        await BookmarkStoreTests.loaded()
        let (_, done) = Self.seed()
        defer { done() }
        let (webView, window, _) = try await load()
        let found = try await run(webView, """
            const boxes = [...document.querySelectorAll('.place')].map((p) => p.getBoundingClientRect());
            const heading = document.createRange(); heading.selectNodeContents(document.getElementById('head'));
            const text = heading.getBoundingClientRect();
            return [boxes[0].height, parseFloat(getComputedStyle(document.querySelector('.place')).fontSize), boxes[1].top - boxes[0].bottom,
                    boxes[0].top + boxes[0].height / 2 - text.top - text.height / 2];
            """) as? [Double]
        let measured = try #require(found)
        let measures = measured.map { CGFloat($0) }
        #expect(measures[0] == Tokens.Page.rowHeight)
        #expect(measures[1] == Tokens.TypeSize.row)
        #expect(measures[2] == Tokens.Metric.rowGap)
        #expect(abs(measures[3]) < 1, "the first folder's middle is \(measures[3])pt off the heading's")
        let colors = try await run(webView, """
            const probe = document.createElement('span'); probe.style.color = 'var(--accent)'; document.body.append(probe);
            const accent = getComputedStyle(probe).color; probe.remove();
            return [accent, ...[...document.querySelectorAll('.place .glyph')].map((g) => getComputedStyle(g).color)];
            """) as? [String]
        #expect(colors?.count == 4)
        #expect(colors?[1] == colors?[0])
        #expect(colors?[2] != colors?[0])
        withExtendedLifetime(window) {}
    }

    /// A bookmark without a name: its host in the secondary color, the address beside it (#630).
    @Test func aBookmarkWithoutANameShowsItsHostQuietly() async throws {
        await BookmarkStoreTests.loaded()
        let (_, done) = Self.seed()
        defer { done() }
        BookmarkStore.shared.update(Self.profile) { tree in tree.add(.page(URL(string: "https://www.nameless.example.com/page")!, title: ""), to: tree.bar) }
        let items = BookmarksPage.list(profile: Self.profile, folder: nil, query: "")["items"] as? [[String: Any]]
        let row = try #require(items?.last)
        #expect(row["title"] as? String == "nameless.example.com" && row["nameless"] as? Bool == true)
        #expect(items?.first?["nameless"] == nil)
        let (webView, window, _) = try await load()
        for _ in 0..<100 where try await rows(webView).count < 4 { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await rows(webView).last == "nameless.example.com")
        let colors = try await run(webView, """
            const rows = [...document.querySelectorAll('#rows .row')];
            const probe = document.createElement('span'); probe.style.color = 'var(--muted)'; document.body.append(probe);
            const muted = getComputedStyle(probe).color; probe.remove();
            return [getComputedStyle(rows.at(-1).querySelector('.title')).color, getComputedStyle(rows[0].querySelector('.title')).color, muted, rows.at(-1).querySelector('.where').textContent];
            """) as? [String]
        #expect(colors?[0] == colors?[2])
        #expect(colors?[0] != colors?[1])
        #expect(colors?[3] == "nameless.example.com/page")
        withExtendedLifetime(window) {}
    }

    @Test func searchFindsEveryWordInEveryFolder() async throws {
        await BookmarkStoreTests.loaded()
        let (_, done) = Self.seed()
        defer { done() }
        let found = BookmarksPage.list(profile: Self.profile, folder: nil, query: "wiki START")["items"] as? [[String: Any]]
        #expect(found?.map { $0["title"] as? String } == ["Wiki"])
        #expect((found?.first?["where"] as? String)?.hasSuffix("Work") == true)
        #expect((BookmarksPage.list(profile: Self.profile, folder: nil, query: "cafe")["items"] as? [[String: Any]])?.count == 1)
        let (webView, window, _) = try await load()
        _ = try await run(webView, "const q = document.getElementById('query'); q.value = 'example'; q.dispatchEvent(new Event('input')); await new Promise((r) => setTimeout(r, 400));")
        #expect(try await rows(webView).count == 5)
        withExtendedLifetime(window) {}
    }

    /// Return before the search typed is drawn opens its first match, never a row of the list shown before (#1057).
    @Test func returnRightAfterTypingOpensTheMatch() async throws {
        await BookmarkStoreTests.loaded()
        let (tree, done) = Self.seed()
        defer { done() }
        let (webView, window, browser) = try await load()
        // At once, then with the search asked for and not answered yet.
        for (title, wait) in [("Wiki", 0), ("Recipes", 120)] {
            _ = try await run(webView, """
                const q = document.getElementById('query');
                q.focus(); q.value = '\(title)'; q.dispatchEvent(new Event('input'));
                if (\(wait)) await new Promise((r) => setTimeout(r, \(wait)));
                q.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true, cancelable: true }));
                """)
            try await settle()
            let match = try #require(tree.allPages.first { $0.title == title })
            #expect(browser.asked("open").last?["ids"] as? [String] == [match.id.uuidString])
        }
        #expect(browser.asked("open").count == 2)
        withExtendedLifetime(window) {}
    }

    @Test func openingFollowsTheModifier() async throws {
        func event(_ flags: NSEvent.ModifierFlags, _ type: NSEvent.EventType = .leftMouseUp) -> NSEvent? {
            NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0)
        }
        #expect(BrowserWindowController.bookmarkDisposition(for: event([])) == .currentTab)
        #expect(BrowserWindowController.bookmarkDisposition(for: event(.command)) == .backgroundTab)
        #expect(BrowserWindowController.bookmarkDisposition(for: event([.command, .shift])) == .foregroundTab)
        #expect(BrowserWindowController.bookmarkDisposition(for: event([], .otherMouseUp)) == .backgroundTab)
        await BookmarkStoreTests.loaded()
        let (_, done) = Self.seed()
        defer { done() }
        let (webView, window, browser) = try await load()
        _ = try await run(webView, "document.querySelector('#rows a.row').dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, metaKey: true }));")
        try await settle()
        #expect(browser.asked("open").last?["how"] as? String == "behind")
        _ = try await run(webView, "document.querySelector('#rows a.row').dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true }));")
        try await settle()
        #expect(browser.asked("open").last?["how"] as? String == "here")
        withExtendedLifetime(window) {}
    }

    @Test func theKeyboardChoosesRows() async throws {
        await BookmarkStoreTests.loaded()
        let (_, done) = Self.seed()
        defer { done() }
        let (webView, window, browser) = try await load()
        try await press(webView, "ArrowDown")
        #expect(try await rows(webView) == ["Docs*", "Work", "Café news"])
        try await press(webView, "ArrowDown", shift: true)
        try await press(webView, "ArrowDown", shift: true)
        #expect(try await rows(webView) == ["Docs*", "Work*", "Café news*"])
        try await press(webView, "Enter", meta: true)
        #expect((browser.asked("open").last?["ids"] as? [String])?.count == 2)
        try await press(webView, "Escape")
        #expect(try await rows(webView) == ["Docs", "Work", "Café news"])
        #expect(try await run(webView, "return window.zigzagSelectAll()") as? Bool == true)
        #expect(try await rows(webView) == ["Docs*", "Work*", "Café news*"])
        withExtendedLifetime(window) {}
    }

    /// A long list drawn again after a change stays where it was scrolled (#1057).
    @Test func aChangeKeepsALongListsPlace() async throws {
        await BookmarkStoreTests.loaded()
        let (tree, done) = Self.seed()
        defer { done() }
        var ids: [UUID] = []
        BookmarkStore.shared.update(Self.profile) { tree in
            for i in 0..<700 {
                let item = BookmarkItem.page(URL(string: "https://long.example.com/\(i)")!, title: "Page \(i)")
                tree.add(item, to: tree.other)
                ids.append(item.id)
            }
        }
        let (webView, window, _) = try await load()
        try await show(tree.other, in: webView, rows: 200)
        // Select All draws every row, as scrolling down does.
        // Pending icons must occupy the same single cell as their fallback. An extra grid row
        // above the viewport would move the list even if WebKit kept scrollY unchanged.
        let before = try await run(webView, """
            window.zigzagSelectAll();
            scrollTo(0, document.querySelectorAll('#rows .row')[600].offsetTop);
            return scrollY;
            """) as? Double
        #expect(before == 600 * Double(Tokens.Page.rowHeight))
        BookmarkStore.shared.update(Self.profile) { $0.remove([ids[600]]) }
        let after = try await run(webView, """
            await window.zigzagRefresh();
            const row = document.querySelectorAll('#rows .row')[600];
            return [row.offsetTop, scrollY];
            """) as? [Double]
        #expect(after?.first == before)
        #expect(after?.last == before)
        // Another folder starts with its first rows only.
        try await show(tree.bar, in: webView, rows: 3)
        try await show(tree.other, in: webView, rows: 200)
        #expect(try await run(webView, "return scrollY") as? Double == 0)
        withExtendedLifetime(window) {}
    }

    /// ⌘A from the search field or a button: Esc and Delete act on every row it chose (#1057).
    @Test func afterSelectAllDeleteAndEscActOnEveryRow() async throws {
        await BookmarkStoreTests.loaded()
        let (tree, done) = Self.seed()
        defer { done() }
        let (webView, window, browser) = try await load()
        for start in ["window.zigzagFocusSearch()", "document.getElementById('moreButton').focus()"] {
            _ = try await run(webView, "\(start); window.zigzagSelectAll();")
            #expect(try await rows(webView) == ["Docs*", "Work*", "Café news*"])
            try await press(webView, "Escape")
            #expect(try await rows(webView) == ["Docs", "Work", "Café news"])
        }
        _ = try await run(webView, "window.zigzagFocusSearch(); window.zigzagSelectAll();")
        // Esc that closes the ⋯ menu leaves them chosen.
        _ = try await run(webView, "document.getElementById('moreButton').click();")
        try await press(webView, "Escape")
        #expect(try await rows(webView) == ["Docs*", "Work*", "Café news*"])
        // Return opens nothing, as no row has the keyboard.
        _ = try await run(webView, "document.activeElement.blur();")
        try await press(webView, "Enter")
        try await press(webView, "Enter", meta: true)
        #expect(browser.asked("open").isEmpty)
        // A bookmark that comes in after ⌘A isn't one of them.
        BookmarkStore.shared.update(Self.profile) { $0.add(.page(URL(string: "https://new.example.com/")!, title: "New"), to: tree.bar) }
        _ = try await run(webView, "await window.zigzagRefresh();")
        try await press(webView, "Backspace")
        try await settle()
        #expect((browser.asked("delete").last?["ids"] as? [String])?.count == 3)
        #expect(try await rows(webView) == ["New*"])
        withExtendedLifetime(window) {}
    }

    @Test func deletingTakesTheChosenAndUndoPutsThemBack() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        var ids: [UUID] = []
        BookmarkStore.shared.update(profile) { tree in
            let folder = tree.folder(named: "Old", in: tree.other)
            tree.add(.page(URL(string: "https://x.example.com/")!, title: "X"), to: folder)
            ids = [folder]
        }
        let before = BookmarkStore.shared.tree(profile)
        controller.deleteBookmarks(ids)
        #expect(BookmarkStore.shared.tree(profile)[ids[0]] == nil)
        #expect(!BookmarkStore.shared.tree(profile).allPages.contains { $0.title == "X" })
        controller.sidebarUndo.undo()
        #expect(BookmarkStore.shared.tree(profile) == before)
        // The page's Delete asks for what's chosen.
        let (_, seeded) = Self.seed()
        defer { seeded() }
        let (webView, window, browser) = try await load()
        try await press(webView, "ArrowDown")
        try await press(webView, "Backspace")
        #expect((browser.asked("delete").last?["ids"] as? [String])?.count == 1)
        withExtendedLifetime(window) {}
    }

    /// Without a name, the toast says the site its row did.
    @Test func deletingOneWithoutANameSaysItsSite() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let bare = BookmarkItem.page(URL(string: "https://www.nameless.example.com/page")!, title: "")
        let named = BookmarkItem.page(URL(string: "https://www.named.example.com/page")!, title: "Named")
        BookmarkStore.shared.update(controller.bookmarkProfile) { tree in
            tree.add(bare, to: tree.other)
            tree.add(named, to: tree.other)
        }
        func toast() -> String? { controller.root.overlay.subviews.compactMap { $0 as? ToastView }.last { !$0.dismissing }?.label.stringValue }
        controller.deleteBookmarks([bare.id])
        #expect(toast()?.contains("“nameless.example.com”") == true, "\(toast() ?? "no toast")")
        controller.deleteBookmarks([named.id])
        #expect(toast()?.contains("“Named”") == true, "\(toast() ?? "no toast")")
    }

    /// After Delete the next row has the keyboard as well as the choice, so the keys carry on from it (#1057).
    @Test func deletingCarriesOnFromTheNextRow() async throws {
        await BookmarkStoreTests.loaded()
        let (_, done) = Self.seed()
        defer { done() }
        let (webView, window, browser) = try await load()
        try await press(webView, "ArrowDown")
        for (key, left) in [("Backspace", ["Work*", "Café news"]), ("ArrowDown", ["Work", "Café news*"]), ("Backspace", ["Work*"]), ("Backspace", [])] {
            try await press(webView, key)
            try await settle()
            #expect(try await rows(webView) == left)
        }
        #expect(browser.asked("delete").count == 3)
        withExtendedLifetime(window) {}
    }

    /// A change made elsewhere draws the list again: the row with the keyboard keeps it, and what's chosen stays (#1057).
    @Test func aChangeElsewhereLeavesTheKeyboardOnItsRow() async throws {
        await BookmarkStoreTests.loaded()
        let (tree, done) = Self.seed()
        defer { done() }
        let (webView, window, _) = try await load()
        try await press(webView, "ArrowDown")
        try await press(webView, "ArrowDown", shift: true)
        BookmarkStore.shared.update(Self.profile) { $0.add(.page(URL(string: "https://new.example.com/")!, title: "New"), to: tree.bar, at: 0) }
        _ = try await run(webView, "await window.zigzagRefresh();")
        #expect(try await rows(webView) == ["New", "Docs*", "Work*", "Café news"])
        try await press(webView, "ArrowDown", shift: true)
        #expect(try await rows(webView) == ["New", "Docs*", "Work*", "Café news*"])
        // With its own row gone, the first one still chosen has the keys.
        BookmarkStore.shared.update(Self.profile) { tree in tree.remove(tree.allPages.filter { $0.title == "Café news" }.map(\.id)) }
        _ = try await run(webView, "await window.zigzagRefresh();")
        try await press(webView, "ArrowUp")
        #expect(try await rows(webView) == ["New*", "Docs", "Work"])
        withExtendedLifetime(window) {}
    }

    /// The mouse down on a row, as a drag starts, chooses it without giving it the keyboard: Delete does nothing (#1057).
    @Test func aRowPressedWithTheMouseLeavesDeleteAlone() async throws {
        await BookmarkStoreTests.loaded()
        let (_, done) = Self.seed()
        defer { done() }
        let (webView, window, browser) = try await load()
        let down = "document.activeElement.blur(); document.querySelectorAll('#rows .row')[2].dispatchEvent(new MouseEvent('mousedown', { bubbles: true, cancelable: true }));"
        _ = try await run(webView, down)
        #expect(try await rows(webView) == ["Docs", "Work", "Café news*"])
        try await press(webView, "Backspace")
        // The same when another row had the keyboard as the list was drawn again.
        try await press(webView, "ArrowDown")
        _ = try await run(webView, "await window.zigzagRefresh(); \(down)")
        #expect(try await rows(webView) == ["Docs", "Work", "Café news*"])
        try await press(webView, "Backspace")
        #expect(browser.asked("delete").isEmpty)
        withExtendedLifetime(window) {}
    }

    /// A change while you type in the page beside this one, in a split, leaves the keyboard there (#1057).
    @Test func aChangeLeavesTheKeyboardInThePageBeside() async throws {
        await BookmarkStoreTests.loaded()
        let (tree, done) = Self.seed()
        defer { done() }
        let (webView, window, _) = try await load()
        let beside = WKWebView(frame: webView.frame)
        let both = NSView(frame: webView.frame)
        window.contentView = both
        both.addSubview(webView)
        both.addSubview(beside)
        #expect(window.makeFirstResponder(webView))
        try await press(webView, "ArrowDown")
        #expect(window.makeFirstResponder(beside))
        BookmarkStore.shared.update(Self.profile) { $0.add(.page(URL(string: "https://new.example.com/")!, title: "New"), to: tree.bar, at: 0) }
        _ = try await run(webView, "await window.zigzagRefresh();")
        try await settle()
        #expect(window.firstResponder === beside)
        // Back on the list, the keys carry on from the same row.
        try await press(webView, "ArrowDown")
        #expect(try await rows(webView) == ["New", "Docs", "Work*", "Café news"])
        withExtendedLifetime(window) {}
    }

    @Test func aRowsMenuOffersWhatItCanDo() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        var page = UUID(), folder = UUID()
        BookmarkStore.shared.update(profile) { tree in
            folder = tree.folder(named: "F", in: tree.other)
            let item = BookmarkItem.page(URL(string: "https://x.example.com/")!, title: "X")
            tree.add(item, to: folder)
            page = item.id
        }
        _ = controller.tabManager.newTab(url: URL(string: "http://127.0.0.1:9/a")!, select: true)
        let pageItems = controller.bookmarkMenu(for: [page]).items.filter { !$0.isSeparatorItem }.map(\.title)
        #expect(pageItems.count == 6)
        #expect(pageItems.last == BrowserWindowController.deleteTitle)
        let folderItems = controller.bookmarkMenu(for: [folder]).items.filter { !$0.isSeparatorItem }.map(\.title)
        #expect(folderItems.count == 3)
        #expect(controller.bookmarkMenu(for: [page, folder]).items.filter { !$0.isSeparatorItem }.count == 2)
    }

    @Test func openAllAsksPastTen() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        var few = UUID(), many = UUID()
        BookmarkStore.shared.update(profile) { tree in
            few = tree.folder(named: "Few", in: tree.other)
            many = tree.folder(named: "Many", in: tree.other)
            for i in 0..<3 { tree.add(.page(URL(string: "http://127.0.0.1:9/few/\(i)")!, title: "\(i)"), to: few) }
            for i in 0..<11 { tree.add(.page(URL(string: "http://127.0.0.1:9/many/\(i)")!, title: "\(i)"), to: many) }
        }
        let start = controller.tabManager.currentTabs.count
        controller.openAllBookmarks(in: few)
        #expect(controller.tabManager.currentTabs.count == start + 3)
        controller.openAllBookmarks(in: many)
        #expect(controller.tabManager.currentTabs.count == start + 3)
        #expect(controller.root.overlay.subviews.contains { $0 is ConfirmSheet })
    }

    /// In the folder's order wherever new tabs go, all loading behind the tab you're on; opened again, after the first lot
    /// or, at the top, above it.
    @Test(arguments: ["next", "top", "bottom", "sameSite"])
    func openAllKeepsTheFoldersOrder(_ place: String) async throws {
        await BookmarkStoreTests.loaded()
        let defaults = UserDefaults.standard, keys = ["NewTabPlace", "NewTabPlaceOtherwise"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        defaults.set(place, forKey: keys[0])
        defaults.removeObject(forKey: keys[1])
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let manager = controller.tabManager, here = manager.newTab(url: URL(string: "http://localhost:9/here"), select: true)
        let urls = (0..<4).map { URL(string: "http://127.0.0.1:9/order/\($0)")! }
        var folder = UUID()
        BookmarkStore.shared.update(controller.bookmarkProfile) { tree in
            folder = tree.folder(named: "Order", in: tree.other)
            for url in urls { tree.add(.page(url, title: url.lastPathComponent), to: folder) }
        }
        func opened() -> [Tab] { manager.currentTabs.filter { $0.url.map(urls.contains) == true } }
        controller.openAllBookmarks(in: folder)
        #expect(opened().map(\.url) == urls)
        #expect(manager.selectedTab === here && opened().allSatisfy { $0.webView != nil })
        controller.openAllBookmarks(in: folder)
        #expect(opened().map(\.url) == urls + urls)
    }

    /// Next to Tabs from the Same Site, chosen after At the Top: a page goes with its site's tabs, and those from sites with
    /// no tab open go on top in the folder's order.
    @Test func openAllKeepsTheOrderOfNewSitesOnTop() async throws {
        await BookmarkStoreTests.loaded()
        let defaults = UserDefaults.standard, keys = ["NewTabPlace", "NewTabPlaceOtherwise"]
        let saved = keys.map { defaults.object(forKey: $0) }
        defer { for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) } }
        defaults.set("sameSite", forKey: keys[0])
        defaults.set("top", forKey: keys[1])
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let manager = controller.tabManager, here = manager.newTab(url: URL(string: "http://localhost:9/here"), select: true)
        let start = manager.currentTabs.map(\.id)
        let urls = ["127.0.0.2:9/first", "127.0.0.3:9/second", "localhost:9/open", "127.0.0.2:9/again", "127.0.0.4:9/last"].map { URL(string: "http://" + $0)! }
        var folder = UUID()
        BookmarkStore.shared.update(controller.bookmarkProfile) { tree in
            folder = tree.folder(named: "Sites", in: tree.other)
            for url in urls { tree.add(.page(url, title: url.lastPathComponent), to: folder) }
        }
        controller.openAllBookmarks(in: folder)
        let shown = manager.currentTabs.filter { $0 === here || !start.contains($0.id) }
        #expect(shown.compactMap { $0.url?.lastPathComponent } == ["first", "again", "second", "last", "here", "open"])
        #expect(manager.selectedTab === here)
    }

    @Test func openAllIsOneUndo() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        var folder = UUID()
        BookmarkStore.shared.update(profile) { tree in
            folder = tree.folder(named: "Undo", in: tree.other)
            for i in 0..<3 { tree.add(.page(URL(string: "http://127.0.0.1:9/undo/\(i)")!, title: "\(i)"), to: folder) }
        }
        let start = controller.tabManager.currentTabs.count
        controller.openAllBookmarks(in: folder)
        #expect(controller.tabManager.currentTabs.count == start + 3)
        controller.sidebarUndo.undo()
        #expect(controller.tabManager.currentTabs.count == start)
    }

    /// Several chosen, from their menu or with ⌘Return: in tabs behind in their order, and one ⌘Z closes them.
    @Test func openingSeveralChosenIsOneUndo() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let manager = controller.tabManager, undo = controller.sidebarUndo
        let here = manager.newTab(url: URL(string: "http://localhost:9/here"), select: true)
        let pages = (0..<3).map { BookmarkItem.page(URL(string: "http://127.0.0.1:9/chosen/\($0)")!, title: "\($0)") }
        BookmarkStore.shared.update(controller.bookmarkProfile) { tree in for page in pages { tree.add(page, to: tree.other) } }
        let start = manager.currentTabs.map(\.id), urls = pages.compactMap(\.url)
        func opened() -> [URL?] { manager.currentTabs.filter { !start.contains($0.id) }.map(\.url) }
        controller.bookmarkMenu(for: pages.map(\.id)).performActionForItem(at: 0)
        #expect(opened() == urls && manager.selectedTab === here)
        undo.undo()
        #expect(manager.currentTabs.map(\.id) == start)
        controller.openBookmarks(urls, .backgroundTab)
        #expect(opened() == urls && manager.selectedTab === here)
        undo.undo()
        #expect(manager.currentTabs.map(\.id) == start)
        // One alone opens as a click would, with nothing to undo.
        let could = undo.canUndo
        controller.openBookmarks([urls[0]], .backgroundTab)
        #expect(opened() == [urls[0]] && undo.canUndo == could)
    }

    @Test func newFolderGoesAtTheTopReadyToRename() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        let other = BookmarkStore.shared.tree(profile).other
        BookmarkStore.shared.update(profile) { tree in tree.add(.page(URL(string: "https://a.example.com/")!, title: "A"), to: other) }
        let made = try #require(controller.newBookmarkFolder(in: other))
        let tree = BookmarkStore.shared.tree(profile)
        #expect(tree.children(of: other).first?.id == made)
        #expect(tree[made]?.title == BookmarkStore.newFolderName)
        controller.renameBookmarkFolder(made)
        let sheet = try #require(controller.root.overlay.subviews.compactMap { $0 as? FormSheet }.last)
        defer { sheet.close() }
        #expect(sheet.header.title.stringValue == String(localized: "Rename Folder", comment: "Title of the sheet that renames a bookmarks folder."))
    }

    @Test func aPrivateWindowOpensThePageInANormalOne() async throws {
        let (privateWindow, donePrivate) = BookmarkStoreTests.window(isPrivate: true)
        defer { donePrivate() }
        let normal = WindowManager.shared.newWindow(showCommandBar: false, placement: .behind)
        defer { normal.window?.close() }
        normal.window?.orderFront(nil)
        BookmarksPage.open(in: privateWindow)
        #expect(BookmarksPage.isBookmarks(normal.tabManager.selectedTab?.url))
        #expect(!privateWindow.tabManager.currentTabs.contains { BookmarksPage.isBookmarks($0.url) })
    }

    @Test func thePageFollowsTheWindowAndSaysWhenItsEmpty() async throws {
        #expect(HistoryPage.followsWindow(BookmarksPage.url))
        await BookmarkStoreTests.loaded()
        let before = BookmarkStore.shared.snapshot
        BookmarkStore.shared.restore(before.filter { $0.key != Self.profile })
        defer { BookmarkStore.shared.restore(before) }
        let (webView, window, _) = try await load()
        for _ in 0..<40 where try await run(webView, "return document.getElementById('empty').hidden") as? Bool != false { try await Task.sleep(for: .milliseconds(50)) }
        #expect(try await run(webView, "return document.getElementById('importButton').hidden") as? Bool == false)
        #expect(try await run(webView, "return !!document.querySelector('#empty svg')") as? Bool == true)
        withExtendedLifetime(window) {}
    }

    /// The policy: one script, allowed by its nonce, and nothing loaded from anywhere else (#881).
    @Test func thePageRunsUnderItsPolicy() async throws {
        let (webView, window, _) = try await load()
        let page = BookmarksPage.html(for: webView, nonce: "n0nce")
        #expect(page.contains(#"<meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; script-src 'nonce-n0nce'; img-src zigzag: data:; base-uri 'none'; form-action 'none'">"#))
        #expect(page.contains(#"<script nonce="n0nce">"#))
        #expect(page.components(separatedBy: "<script").count == 2)
        // Its own script ran under the policy.
        #expect(try await run(webView, "return typeof window.zigzagRefresh") as? String == "function")
        withExtendedLifetime(window) {}
    }
}
