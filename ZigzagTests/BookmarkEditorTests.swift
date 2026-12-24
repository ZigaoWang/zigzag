import AppKit
import Testing
@testable import Zigzag

/// Bookmark Page… and the panel it opens over the page (#630).
@MainActor @Suite(.serialized)
struct BookmarkEditorTests {
    static let site = URL(string: "http://127.0.0.1:9/bookmarks/page")!

    /// A window on a web page, its bookmarks put back afterwards.
    static func window(on url: URL = site) -> (BrowserWindowController, Tab, () -> Void) {
        let (controller, done) = BookmarkStoreTests.window()
        let tab = controller.tabManager.newTab(url: url, select: true)
        return (controller, tab, {
            BookmarkPanel.current?.close(keeping: true)
            done()
        })
    }

    @Test func bookmarkPageBookmarksAtOnceAndThePanelEditsIt() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, tab, done) = Self.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        controller.bookmarkPage(nil)
        let made = try #require(BookmarkStore.shared.bookmarks(of: Self.site, in: profile).first)
        let panel = try #require(BookmarkPanel.current)
        #expect(panel.bookmarkID == made.id)
        #expect(panel.name.stringValue == tab.displayTitle)
        panel.layoutSubtreeIfNeeded()
        #expect(panel.name.frame.height == Tokens.Metric.controlHeight && panel.folder.frame.height == Tokens.Metric.controlHeight)
        // ⌘D was an event of its own: ⌘Z below undoes the edit, not the bookmark too.
        let undo = controller.sidebarUndo
        if undo.groupingLevel > 0 { undo.endUndoGrouping(); undo.beginUndoGrouping() }
        // A new name and a new folder, kept on Done, as one change.
        panel.name.stringValue = "Renamed"
        panel.debugNewFolder("Reading")
        panel.close(keeping: true)
        let tree = BookmarkStore.shared.tree(profile)
        #expect(tree[made.id]?.title == "Renamed")
        let folder = try #require(tree.parent(of: made.id))
        #expect(tree[folder]?.title == "Reading")
        #expect(tree.lastFolder == folder)
        controller.sidebarUndo.undo()
        #expect(BookmarkStore.shared.tree(profile)[made.id]?.title == tab.displayTitle)
        // Remove takes it out.
        controller.bookmarkPage(nil)
        try #require(BookmarkPanel.current).close(keeping: false)
        #expect(BookmarkStore.shared.bookmarks(of: Self.site, in: profile).isEmpty)
    }

    /// The panel and Edit…: a bookmark without a name has an empty name field with its address as the placeholder,
    /// and an empty name is kept empty (#630).
    @Test func aBookmarkWithoutANameHasAnEmptyNameField() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, _, done) = Self.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        controller.bookmarkPage(nil)
        let made = try #require(BookmarkStore.shared.bookmarks(of: Self.site, in: profile).first)
        // Clearing the name in the panel leaves the bookmark without one.
        let panel = try #require(BookmarkPanel.current)
        #expect(panel.name.placeholder == "127.0.0.1:9/bookmarks/page")
        panel.name.stringValue = ""
        panel.close(keeping: true)
        #expect(BookmarkStore.shared.tree(profile)[made.id]?.title == "")
        // Opened again: still empty, the address in its place.
        controller.bookmarkPage(nil)
        let again = try #require(BookmarkPanel.current)
        #expect(again.name.stringValue == "" && again.name.placeholder == "127.0.0.1:9/bookmarks/page")
        again.close(keeping: true)
        #expect(BookmarkStore.shared.tree(profile)[made.id]?.title == "")
        // Edit…: the same, and saving with no name keeps none.
        controller.editBookmark(made.id)
        func find<T: NSView>(_ type: T.Type, in view: NSView) -> [T] { view.subviews.flatMap { (($0 as? T).map { [$0] } ?? []) + find(type, in: $0) } }
        let sheet = try #require(find(FormSheet.self, in: controller.root.overlay).first)
        let name = try #require(find(FilledField.self, in: sheet).first)
        #expect(name.stringValue == "" && name.placeholder == "127.0.0.1:9/bookmarks/page")
        sheet.debugAnswer(true)
        #expect(BookmarkStore.shared.tree(profile)[made.id]?.title == "")
    }

    /// Return and Esc typed in Find are Find's: the panel stays, and takes them again once you're back in it.
    @Test func keysTypedInFindAreNotThePanels() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, _, done) = Self.window()
        defer { done() }
        let window = try #require(controller.window)
        controller.bookmarkPage(nil)
        let panel = try #require(BookmarkPanel.current)
        controller.findBar.show()
        defer { controller.findBar.hide() }
        let typing = try #require(window.firstResponder as? NSText)
        #expect(!typing.isDescendant(of: panel))
        NSApp.sendEvent(try NSEvent.key(36, typed: "\r", in: window))
        #expect(BookmarkPanel.current === panel && controller.findBar.isVisible)
        let esc = try NSEvent.key(53, typed: "\u{1b}", in: window)
        NSApp.sendEvent(esc)
        #expect(BookmarkPanel.current === panel)
        // NSApp hands a key on to a key window alone, and this one may not be.
        if controller.findBar.isVisible { window.sendEvent(esc) }
        #expect(BookmarkPanel.current === panel && !controller.findBar.isVisible)
        window.makeFirstResponder(panel.name.field)
        NSApp.sendEvent(try NSEvent.key(36, typed: "\r", in: window))
        #expect(BookmarkPanel.current == nil)
    }

    /// Typing in the panel with Find open too, whichever came first: Esc closes the panel, and the next one Find.
    @Test(arguments: [true, false])
    func escClosesThePanelBeforeFind(_ findFirst: Bool) async throws {
        await BookmarkStoreTests.loaded()
        let (controller, _, done) = Self.window()
        defer { done() }
        let window = try #require(controller.window)
        if findFirst { controller.findBar.show() }
        controller.bookmarkPage(nil)
        let panel = try #require(BookmarkPanel.current)
        if !findFirst { controller.findBar.show() }
        defer { controller.findBar.hide() }
        window.makeFirstResponder(panel.name.field)
        // Key monitors run in no set order, so Find's has to leave Esc alone.
        #expect(controller.findBarIsCovered)
        let esc = try NSEvent.key(53, typed: "\u{1b}", in: window)
        NSApp.sendEvent(esc)
        #expect(BookmarkPanel.current == nil && controller.findBar.isVisible)
        NSApp.sendEvent(esc)
        #expect(!controller.findBar.isVisible)
    }

    /// The folder menu takes the keys while it's open: Return picks a folder and Esc closes the menu, the panel stays.
    @Test func theFolderMenuWorksFromTheKeyboard() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, _, done) = Self.window()
        defer { done() }
        let window = try #require(controller.window), profile = controller.bookmarkProfile
        let work = BookmarkItem.folder("Work")
        BookmarkStore.shared.update(profile) { tree in tree.add(work, to: tree.other) }
        controller.bookmarkPage(nil)
        let panel = try #require(BookmarkPanel.current)
        panel.layoutSubtreeIfNeeded()
        defer { MenuPanel.current?.close(animated: false) }
        let at = try #require(panel.folderIDs.firstIndex(of: work.id))
        #expect(panel.folder.selectedIndex != at)
        panel.folder.openMenu()
        let menu = try #require(MenuPanel.current)
        // Down, then Home to the first folder, then down to Work.
        for key: UInt16 in [125, 115] { NSApp.sendEvent(try NSEvent.key(key, in: window)) }
        for _ in 0..<at where menu.highlightedIndex != at { NSApp.sendEvent(try NSEvent.key(125, in: window)) }
        #expect(menu.highlightedIndex == at)
        NSApp.sendEvent(try NSEvent.key(36, typed: "\r", in: window))
        #expect(MenuPanel.current == nil && BookmarkPanel.current === panel)
        #expect(panel.folder.selectedIndex == at)
        panel.folder.openMenu()
        #expect(MenuPanel.current != nil)
        NSApp.sendEvent(try NSEvent.key(53, typed: "\u{1b}", in: window))
        #expect(MenuPanel.current == nil && BookmarkPanel.current === panel)
        // Then the panel's own Return keeps the folder.
        NSApp.sendEvent(try NSEvent.key(36, typed: "\r", in: window))
        #expect(BookmarkPanel.current == nil)
        let made = try #require(BookmarkStore.shared.bookmarks(of: Self.site, in: profile).first)
        #expect(BookmarkStore.shared.tree(profile).parent(of: made.id) == work.id)
    }

    /// One floating thing at a time: the command bar takes the panel's place, what was typed in the panel kept, and
    /// the panel takes the command bar's. Another window's panels leave it be.
    @Test func thePanelAndTheCommandBarTakeEachOthersPlace() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, _, done) = Self.window()
        defer { done() }
        let (other, doneOther) = BookmarkStoreTests.window()
        defer { doneOther() }
        let profile = controller.bookmarkProfile, bar = controller.commandBar
        controller.bookmarkPage(nil)
        let panel = try #require(BookmarkPanel.current)
        #expect(controller.hasFloatingPanel && !BookmarkPanel.isOpen(in: other.window))
        other.closeFloatingPanels()
        #expect(BookmarkPanel.current === panel)
        panel.name.stringValue = "Typed"
        bar.show(mode: .newTab)
        defer { bar.dismiss() }
        #expect(BookmarkPanel.current == nil && bar.debugFieldHasKeys)
        #expect(BookmarkStore.shared.bookmarks(of: Self.site, in: profile).map(\.title) == ["Typed"])
        controller.bookmarkPage(nil)
        #expect(BookmarkPanel.isOpen(in: controller.window) && !bar.isVisible)
    }

    /// A site's question comes up by itself: the name you're typing goes on in the panel, and Return still ends it.
    @Test func aSitesQuestionLeavesThePanelAsItIs() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, tab, done) = Self.window()
        defer { done() }
        let window = try #require(controller.window), profile = controller.bookmarkProfile
        controller.bookmarkPage(nil)
        let panel = try #require(BookmarkPanel.current)
        let typing = try #require(window.firstResponder as? NSTextView), atCursor = NSRange(location: NSNotFound, length: 0)
        #expect(typing.isDescendant(of: panel))
        typing.insertText("Half a ", replacementRange: atCursor)
        let question = QuestionCancellation()
        defer { question.cancel() }
        let asking = Task { await PermissionPrompt.ask(host: "127.0.0.1", what: "your camera", symbol: "video.fill", in: controller, tab: tab,
                                                       title: "Use your camera", cancellation: question) }
        let deadline = Date().addingTimeInterval(10)
        while !PermissionPrompt.isShowing(in: controller), Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(PermissionPrompt.isShowing(in: controller))
        #expect(BookmarkPanel.current === panel && window.firstResponder === typing)
        typing.insertText("name", replacementRange: atCursor)
        NSApp.sendEvent(try NSEvent.key(36, typed: "\r", in: window))
        #expect(BookmarkPanel.current == nil && PermissionPrompt.isShowing(in: controller))
        #expect(BookmarkStore.shared.bookmarks(of: Self.site, in: profile).map(\.title) == ["Half a name"])
        question.cancel()
        _ = await asking.value
    }

    @Test func closingTheWindowKeepsWhatsInThePanel() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, _, done) = Self.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        let monitors = EventMonitors.counts["BookmarkPanel", default: 0]
        controller.bookmarkPage(nil)
        try #require(BookmarkPanel.current).name.stringValue = "Typed"
        controller.window?.close()
        #expect(BookmarkPanel.current == nil)
        #expect(BookmarkStore.shared.bookmarks(of: Self.site, in: profile).map(\.title) == ["Typed"])
        #expect(EventMonitors.counts["BookmarkPanel", default: 0] == monitors)
    }

    @Test func bookmarkingAgainEditsTheSameBookmark() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, _, done) = Self.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        controller.bookmarkPage(nil)
        BookmarkPanel.current?.close(keeping: true)
        controller.bookmarkPage(nil)
        #expect(BookmarkStore.shared.bookmarks(of: Self.site, in: profile).count == 1)
        #expect(BookmarkPanel.current?.bookmarkID == BookmarkStore.shared.bookmarks(of: Self.site, in: profile).first?.id)
    }

    /// Two views of a web app bookmarked, as an import brings them: each opens the panel of its own bookmark.
    @Test func aViewsOwnBookmarkIsTheOneShown() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, _, done) = Self.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        let app = "http://127.0.0.1:9/bookmarks/app"
        let work = URL(string: app + "#label/Work")!, home = URL(string: app + "#label/Home")!
        let older = BookmarkItem(title: "Work", url: work, added: Date(timeIntervalSince1970: 1_700_000_000))
        let newer = BookmarkItem(title: "Home", url: home, added: Date(timeIntervalSince1970: 1_700_000_100))
        BookmarkStore.shared.update(profile) { tree in
            tree.add(older, to: tree.other)
            tree.add(newer, to: tree.other)
        }
        controller.bookmark(work, title: "Work")
        #expect(BookmarkPanel.current?.bookmarkID == older.id)
        controller.bookmark(home, title: "Home")
        #expect(BookmarkPanel.current?.bookmarkID == newer.id)
        // A view with no bookmark of its own: the page's newest.
        controller.bookmark(URL(string: app + "#label/Bills")!, title: "Bills")
        #expect(BookmarkPanel.current?.bookmarkID == newer.id)
        #expect(BookmarkStore.shared.bookmarks(of: work, in: profile).count == 2)
    }

    @Test func theFolderMenuListsEveryFolder() {
        var tree = BookmarkTree()
        let work = tree.folder(named: "Work", in: tree.bar)
        _ = tree.folder(named: "Docs", in: work)
        _ = tree.folder(named: "Recipes", in: tree.other)
        let titles = BookmarkPanel.folderChoices(in: tree).map(\.title)
        let bar = BookmarkStore.barName, other = BookmarkStore.otherName
        #expect(titles.count == 5)
        #expect(titles.first == bar)
        #expect(titles[1].hasPrefix(bar) && titles[1].hasSuffix("Work"))
        #expect(titles[2].hasSuffix("Docs") && titles[2].contains("Work"))
        #expect(titles[3] == other)
        #expect(titles[4].hasPrefix(other) && titles[4].hasSuffix("Recipes"))
    }

    /// Pins and bookmarks apart: bookmarking never pins and pinning never bookmarks; the star says pinned only. ⌘D is
    /// Pin Tab, and Bookmark Page… has no keys of its own; the bar and the Bookmarks page keep Chrome's and Safari's.
    @Test func pinningAndBookmarkingStayApart() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, tab, done) = Self.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        controller.bookmarkPage(nil)
        BookmarkPanel.current?.close(keeping: true)
        #expect(tab.bookmarkID == nil)
        #expect(!controller.sidebar.address.isSaved)
        // Pinned now: still the one bookmark, and the star says pinned.
        controller.save(tab, request: .quick)
        #expect(tab.bookmarkID != nil)
        #expect(controller.sidebar.address.isSaved)
        #expect(BookmarkStore.shared.bookmarks(of: Self.site, in: profile).count == 1)
        // Its bookmark removed: still pinned.
        controller.deleteBookmarks(BookmarkStore.shared.bookmarks(of: Self.site, in: profile).map(\.id))
        #expect(tab.bookmarkID != nil)
        let pin = try #require(Shortcuts.item(for: #selector(BrowserWindowController.toggleBookmark(_:))))
        #expect(pin.keyEquivalent == "d" && pin.keyEquivalentModifierMask == [.command])
        let bookmark = try #require(Shortcuts.item(for: #selector(BrowserWindowController.bookmarkPage(_:))))
        #expect(bookmark.keyEquivalent.isEmpty)
        #expect(bookmark.title == BrowserWindowController.bookmarkPageTitle)
    }

    /// Right after Pin in a tab's and a pinned tab's menus, named as in the menu bar.
    @Test func theRowMenusOfferBookmarkPageAfterPin() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, tab, done) = Self.window()
        defer { done() }
        let titles = SidebarMenus.itemMenu(for: .tab((tab).id), controller: controller).items.map(\.title)
        let at = try #require(titles.firstIndex(of: BrowserWindowController.bookmarkPageTitle))
        #expect(titles[at - 1] == String(localized: "Pin Tab", comment: "Item in a tab's context menu in the sidebar: pins the page into Pinned, and with ⇧ held, asks which folder."))
        controller.save(tab, request: .quick)
        let pinned = try #require(tab.bookmarkID.flatMap(Library.shared.bookmark))
        let pinnedTitles = SidebarMenus.itemMenu(for: .pinned((pinned).id), controller: controller).items.map(\.title)
        let after = try #require(pinnedTitles.firstIndex(of: BrowserWindowController.bookmarkPageTitle))
        #expect(pinnedTitles[after - 1] == String(localized: "Unpin Tab", comment: "Item in a pinned tab's context menu in the sidebar: takes it out of Pinned, back among the tabs."))
        // A private window's menus have neither.
        let (privateWindow, donePrivate) = BookmarkStoreTests.window(isPrivate: true)
        defer { donePrivate() }
        let privateTab = privateWindow.tabManager.newTab(url: Self.site, select: true)
        #expect(!SidebarMenus.itemMenu(for: .tab((privateTab).id), controller: privateWindow).items.contains { $0.title == BrowserWindowController.bookmarkPageTitle })
    }

    /// ⇧⌘B and ⌥⌘B on a page that uses them come to the page first; the menu takes them only when it lets them pass.
    /// ⌘B is no menu item's: always the page's (Bold in Docs and Gmail).
    @Test func theBookmarkKeysGoToThePageFirst() throws {
        let menu = MainMenu.build()
        let bold = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                                                 characters: "b", charactersIgnoringModifiers: "b", isARepeat: false, keyCode: 11))
        #expect(BrowserWindow.menuItem(for: bold, in: menu) == nil)
        for flags in [NSEvent.ModifierFlags([.command, .shift]), [.command, .option]] {
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                                      characters: "b", charactersIgnoringModifiers: "b", isARepeat: false, keyCode: 11))
            #expect(BrowserWindow.menuItem(for: event, in: menu) != nil, "\(flags)")
            #expect(!BrowserWindow.browserKeeps(event, in: menu), "\(flags)")
        }
        for action in ["bookmarkPage:", "showBookmarks:", "toggleBookmarksBar:"] { #expect(!BrowserWindow.browserActions.contains(action)) }
    }

    /// A web file one of Zigzag's viewers shows is bookmarked at its own address, everywhere a page is.
    @Test func aWebFileInAViewerIsBookmarkedAtItsOwnAddress() async throws {
        await BookmarkStoreTests.loaded()
        let (controller, tab, done) = Self.window()
        defer { done() }
        let profile = controller.bookmarkProfile
        let notes = URL(string: "http://127.0.0.1:9/bookmarks/notes.md")!, letter = URL(string: "http://127.0.0.1:9/bookmarks/letter.docx")!
        func row() -> NSMenuItem? {
            SidebarMenus.itemMenu(for: .tab(tab.id), controller: controller).items.first { $0.title == BrowserWindowController.bookmarkPageTitle }
        }
        for (page, file) in [(FilePage.address(for: notes, kind: .markdown), notes), (QuickLookPage.address(for: letter), letter)] {
            tab.debugShow(page)
            #expect(controller.canBookmarkPage)
            #expect(CommandRanker.context(for: controller.tabManager).canBookmark)
            #expect(controller.bookmarkable(.tab(tab.id))?.url == file)
            // From the tab's menu, then the menu bar: one bookmark, at the file's address.
            let item = try #require(row())
            _ = item.target?.perform(try #require(item.action), with: item)
            BookmarkPanel.current?.close(keeping: true)
            controller.bookmarkPage(nil)
            BookmarkPanel.current?.close(keeping: true)
            #expect(BookmarkStore.shared.bookmarks(of: file, in: profile).map(\.url) == [file])
        }
        // A file on this Mac in a viewer, and Zigzag's own pages: still off.
        for page in [FilePage.address(for: URL(fileURLWithPath: "/tmp/notes.md"), kind: .markdown), SettingsPage.url] {
            tab.debugShow(page)
            #expect(!controller.canBookmarkPage && controller.bookmarkable(.tab(tab.id)) == nil && row() == nil, "\(page)")
            #expect(!CommandRanker.context(for: controller.tabManager).canBookmark, "\(page)")
        }
    }

    @Test func zigzagsOwnPagesAreNeverBookmarked() {
        for url in [HistoryPage.url, BookmarksPage.url, SettingsPage.url(for: .general), URL(string: "file:///tmp/a.pdf")!] as [URL?] {
            #expect(!BookmarkAddress.canBookmark(url), "\(String(describing: url))")
        }
        #expect(!BookmarkAddress.canBookmark(nil))
        #expect(BookmarkAddress.canBookmark(URL(string: "https://example.com")))
    }
}
