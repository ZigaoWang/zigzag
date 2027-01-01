import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// The menu bar's keys for everyday things: the item each key is on, then what that item does in a window.
@MainActor @Suite(.serialized) struct MenuShortcutsTests {
    private var space: UUID { Library.shared.spaces[0].id }

    /// A window over tabs of its own, at these addresses, with the library put back afterwards.
    private func inWindow(_ urls: [URL?], _ body: (BrowserWindowController, [Tab]) async throws -> Void) async rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = urls.enumerated().map { i, url in Tab(url: url, title: "\(i)", spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        try await body(controller, tabs)
    }

    private func mouse(_ flags: NSEvent.ModifierFlags) -> NSEvent {
        NSEvent.mouseEvent(with: .leftMouseDown, location: .zero, modifierFlags: flags, timestamp: 0,
                           windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    /// The grids the window has now, after the test added a favorite or a pinned page.
    private func reloadCards(_ controller: BrowserWindowController) {
        let profile = controller.tabManager.profile.id
        controller.sidebar.favorites.reload(favorites: Library.shared.favoriteTiles(in: profile), selectedID: nil)
        controller.reloadPinnedTiles()
        controller.sidebar.layoutSubtreeIfNeeded()
    }

    /// Local pages in a folder of their own, removed afterwards.
    private func pages(_ names: [String], _ body: ([URL]) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("keys-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let urls = try names.map { name in
            let url = folder.appendingPathComponent("\(name).html")
            try "<title>\(name)</title><p>\(name)".write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        try await body(urls)
    }

    private func until(_ seconds: Double = 10, _ condition: () async -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return await condition()
    }

    private func settled(_ tab: Tab, at url: URL) async -> Bool {
        await until { tab.webView?.url == url && tab.webView?.isLoading == false }
    }

    @Test func suspendOtherTabsKeepsVisibleAndProtectedPages() async throws {
        try await inWindow((0..<7).map { URL(string: "about:blank#\($0)") }) { controller, tabs in
            let manager = controller.tabManager
            let key = NSMenuItem(title: "", action: #selector(BrowserWindowController.suspendOtherTabs(_:)), keyEquivalent: "")
            #expect(!controller.validateMenuItem(key))
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[0])
            for tab in tabs.dropFirst() { tab.ensureWebView() }
            manager.bookmarkTab(tabs[3], in: space)
            tabs[4].isInMiniPlayer = true
            defer { tabs[4].isInMiniPlayer = false }
            let other = Library.shared.addSpace(name: "Other").id
            manager.move(tabs[6], to: 0, in: other)
            try #require(await until { tabs.allSatisfy { !$0.isLoading } })
            try #require(controller.validateMenuItem(key))
            let menu = SidebarMenus.itemMenu(for: .tab(tabs[5].id), controller: controller)
            let item = try #require(menu.items.first { $0.title == "Suspend Other Tabs" })
            NSApp.sendAction(try #require(item.action), to: item.target, from: item)
            try #require(await until { tabs[2].isAsleep && tabs[3].isAsleep })
            #expect(tabs[3].bookmarkID != nil)
            #expect([0, 1, 4, 5, 6].allSatisfy { tabs[$0].isLoaded })
            #expect(manager.selectedTab === tabs[0])
            #expect(manager.panes(of: tabs[0]).count == 2)
            controller.suspendOtherTabs(nil)
            try #require(await until { tabs[5].isAsleep })
            #expect(!controller.validateMenuItem(key))
            #expect(tabs[4].isLoaded && tabs[6].isLoaded)
        }
    }

    @Test func anotherTabSelectedWhileWaitingStaysAwake() async throws {
        try await inWindow((0..<3).map { URL(string: "about:blank#\($0)") }) { controller, tabs in
            for tab in tabs { tab.ensureWebView() }
            try #require(await until { tabs.allSatisfy { !$0.isLoading } })
            controller.suspendOtherTabs(nil)
            controller.tabManager.select(tabs[1])
            try #require(await until { tabs[2].isAsleep })
            #expect(tabs[0].isLoaded && tabs[1].isLoaded)
        }
    }

    @Test func switchingSpacesLeavesTheOriginalBatchRunning() async throws {
        try await inWindow((0..<5).map { URL(string: "about:blank#\($0)") }) { controller, tabs in
            let manager = controller.tabManager
            let other = Library.shared.addSpace(name: "Other").id
            manager.move(tabs[4], to: 0, in: other)
            for tab in tabs { tab.ensureWebView() }
            try #require(await until { tabs.allSatisfy { !$0.isLoading } })
            controller.suspendOtherTabs(nil)
            manager.move(tabs[1], to: 1, in: other)
            manager.switchToSpace(other)
            manager.select(tabs[4])
            try #require(await until { tabs[2].isAsleep && tabs[3].isAsleep })
            #expect(manager.selectedTab === tabs[4])
            #expect([0, 1, 4].allSatisfy { tabs[$0].isLoaded })
        }
    }

    @Test func aTabVisitedAndLeftWhileWaitingStaysAwake() async throws {
        try await inWindow((0..<4).map { URL(string: "about:blank#\($0)") }) { controller, tabs in
            for tab in tabs { tab.ensureWebView() }
            try #require(await until { tabs.allSatisfy { !$0.isLoading } })
            controller.suspendOtherTabs(nil)
            controller.tabManager.select(tabs[1])
            controller.tabManager.select(tabs[2])
            try #require(await until { tabs[3].isAsleep })
            #expect([0, 1, 2].allSatisfy { tabs[$0].isLoaded })
        }
    }

    @Test func aPageCanLeaveTheBatchWhileItsStateIsBeingRead() async throws {
        try await pages(["Front", "Background"]) { urls in
            try await inWindow(urls) { controller, tabs in
                let page = tabs[1]
                let original = page.spaceID
                let other = Library.shared.addSpace(name: "Other").id
                page.ensureWebView()
                try #require(await until { page.hasLoadedOnce && !page.isLoading })
                var checkedAfterMoving = false
                page.suspend(because: "Suspend Other Tabs", chosen: true, refused: nil) { tab in
                    if tab.spaceID == original { return true }
                    checkedAfterMoving = true
                    return false
                }
                controller.tabManager.move(page, to: 0, in: other)
                try #require(await until { checkedAfterMoving })
                #expect(page.isLoaded)
            }
        }
    }

    /// The keys of the menu bar's items for an action, as "⌥⌘w".
    private func keys(_ action: Selector) -> [String] {
        func find(_ menu: NSMenu) -> [NSMenuItem] {
            menu.items.flatMap { ($0.submenu.map(find) ?? []) + ($0.action == action ? [$0] : []) }
        }
        return find(MainMenu.build()).map { item in
            let flags = item.keyEquivalentModifierMask
            let mods = [(NSEvent.ModifierFlags.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")].filter { flags.contains($0.0) }.map(\.1).joined()
            let key = switch item.keyEquivalent {
            case String(UnicodeScalar(NSLeftArrowFunctionKey)!): "←"
            case String(UnicodeScalar(NSRightArrowFunctionKey)!): "→"
            default: item.keyEquivalent
            }
            return mods + key
        }
    }

    /// ⌘T opens the command bar for a new tab; ⌘T again closes it.
    /// Separate Tabs keeps clear of 1Password's global ⌥⌘\ and ⌘\.
    @Test func separateTabsIsControlCommandBackslash() {
        #expect(keys(#selector(BrowserWindowController.closeSplitView(_:))).contains("⌃⌘\\"))
        #expect(!keys(#selector(BrowserWindowController.closeSplitView(_:))).contains("⌥⌘\\"))
    }

    /// No two items in the menu bar ship with the same keys, the developer tools' included.
    /// ⌘D is Pin Tab; Bookmark Page… has no keys of its own (Settings › Shortcuts can give it some); the bar and the
    /// Bookmarks page keep Chrome's and Safari's ⇧⌘B and ⌥⌘B (#630).
    @Test func bookmarksKeepChromesKeysAndBookmarkPageHasNone() throws {
        let main = MainMenu.build()
        func find(_ action: Selector, in menu: NSMenu) -> NSMenuItem? {
            for item in menu.items {
                if item.action == action { return item }
                if let sub = item.submenu, let found = find(action, in: sub) { return found }
            }
            return nil
        }
        let page = try #require(find(#selector(BrowserWindowController.bookmarkPage(_:)), in: main))
        #expect(page.keyEquivalent.isEmpty)
        let bar = try #require(find(#selector(AppDelegate.toggleBookmarksBar(_:)), in: main))
        #expect(bar.keyEquivalent == "b" && bar.keyEquivalentModifierMask == [.command, .shift])
        let show = try #require(find(#selector(AppDelegate.showBookmarks(_:)), in: main))
        #expect(show.keyEquivalent == "b" && show.keyEquivalentModifierMask == [.command, .option])
        let pin = try #require(find(#selector(BrowserWindowController.toggleBookmark(_:)), in: main))
        #expect(pin.keyEquivalent == "d" && pin.keyEquivalentModifierMask == [.command])
    }

    @Test func noTwoMenuBarItemsShareKeys() {
        let main = MainMenu.build()
        MainMenu.setDeveloperTools(true, in: main)
        var owners: [String: String] = [:]
        func walk(_ menu: NSMenu) {
            for item in menu.items {
                if let sub = item.submenu { walk(sub); continue }
                guard !item.keyEquivalent.isEmpty else { continue }
                let mods = item.keyEquivalentModifierMask.intersection([.command, .option, .control, .shift, .function]).rawValue
                let combo = "\(mods) \(item.keyEquivalent.lowercased())"
                #expect(owners[combo] == nil || owners[combo] == item.title, "\(item.title) and \(owners[combo] ?? "") share keys")
                owners[combo] = item.title
            }
        }
        walk(main)
        #expect(owners.count > 50)
    }

    /// What each menu shows at its top level, submenus as "Name ›" and lines as "-", hidden key aliases left out.
    private func outline(_ menu: NSMenu) -> [String] {
        menu.items.filter { !$0.isHidden }.map { $0.isSeparatorItem ? "-" : $0.submenu != nil ? $0.title + " ›" : $0.title }
    }

    /// File and View keep the everyday core at their top level; tabs, spaces, splits and the developer tools are
    /// submenus of View (#585).
    @Test func fileAndViewKeepTheirCoreAndGroupTheRest() throws {
        let main = MainMenu.build()
        let file = try #require(main.items[1].submenu), view = try #require(main.items[3].submenu)
        #expect(outline(file) == ["New Tab", "New Window", "New Private Window", "New Zigzag Mini", "Open Location…", "Open File…", "-",
                                  "Pin Tab", "Pin Tab to Folder…", "Add to Favorites", WebAppInstallSheet.title, "-",
                                  "Close Tab", "Close Other Tabs", "Close Window", "-",
                                  "Share…", "Save Page As…", "Export as PDF…", "Capture…", "Print…", "-",
                                  "Import from Another Browser…", DataExport.title])
        #expect(outline(view) == ["Hide Sidebar", "Sidebar ›", "Move Sidebar to Right", "Show All Tabs", "Show Top Bar", "-",
                                  "Back", "Forward", "Reload Page", DeveloperTool.reloadIgnoringCache.title, "Stop", "-",
                                  "Actual Size", "Zoom In", "Zoom Out", "-",
                                  "Show Reader", "Reader Text and Colors", "Translate Page", BrowserWindowController.siteControlsMenuTitle, "Mute Tab", "Picture in Picture", "-",
                                  "Tabs ›", "Spaces ›", "Split View ›", "Developer ›", "-", "Enter Full Screen"])
        func sub(_ title: String) throws -> [String] { try outline(#require(view.items.first { $0.title == title }?.submenu)) }
        #expect(try sub("Tabs") == ["Next Tab", "Previous Tab", "-", "Move Tab Up", "Move Tab Down", "Nest Tab", "Unnest Tab", "-",
                                    "Duplicate Tab", "Move Tab to New Window", "Suspend Page", "Suspend Other Tabs", "-",
                                    SidebarMenus.collapseAllFoldersTitle, SidebarMenus.expandAllFoldersTitle])
        #expect(try sub("Spaces") == ["Next Space", "Previous Space", "Switch Space…", "-", "New Space", "Edit Space…"])
        #expect(try sub("Split View") == ["New Split View", "-", "Stack Vertically", "Separate Tabs", PaneHeaderView.zoomTitle(false), "-",
                                          "Next Tab in Pane", "Previous Tab in Pane"])
    }

    /// Next and Previous Tab in Pane sit beside Separate Tabs' ⌃⌘\, clear of Back and Forward's ⌘[ and ⌘].
    @Test func nextTabInPaneIsControlCommandBracket() {
        #expect(keys(#selector(BrowserWindowController.showNextTabInPane(_:))) == ["⌃⌘]"])
        #expect(keys(#selector(BrowserWindowController.showPreviousTabInPane(_:))) == ["⌃⌘["])
    }

    /// Every item with keys, in a submenu or not, answers them through the menu bar, as a key press does; and
    /// Settings › Shortcuts lists each one.
    @Test func everyShortcutIsReachableFromTheMenuBar() {
        final class Recorder: NSObject {
            var sender: NSMenuItem?
            @objc func record(_ item: NSMenuItem) { sender = item }
        }
        let main = MainMenu.build()
        MainMenu.setDeveloperTools(true, in: main)
        let recorder = Recorder()
        var keyed: [NSMenuItem] = []
        func walk(_ menu: NSMenu) {
            for item in menu.items {
                if let sub = item.submenu { walk(sub); continue }
                guard !item.keyEquivalent.isEmpty else { continue }
                item.target = recorder
                item.action = #selector(Recorder.record(_:))
                if !item.isHidden { keyed.append(item) }
            }
        }
        walk(main)
        #expect(keyed.count > 50)
        #expect(keyed.contains { $0.menu?.supermenu?.supermenu != nil }, "some shortcuts are in submenus")
        // Each item alone with its keys, the others' set aside: a made-up event can't tell ⇧ apart the way a real
        // key press does, and that's AppKit's matching, not where the item sits.
        let keys = keyed.map { ($0.keyEquivalent, $0.keyEquivalentModifierMask) }
        for (i, item) in keyed.enumerated() {
            for (j, other) in keyed.enumerated() { other.keyEquivalent = i == j ? keys[j].0 : "" }
            recorder.sender = nil
            let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: keys[i].1, timestamp: 0, windowNumber: 0,
                                         context: nil, characters: keys[i].0, charactersIgnoringModifiers: keys[i].0,
                                         isARepeat: false, keyCode: 0)
            guard let event else { Issue.record("no event for \(item.title)"); continue }
            _ = main.performKeyEquivalent(with: event)
            #expect(recorder.sender === item, "\(item.menu?.title ?? "") › \(item.title) didn't answer its keys")
        }
        // Settings › Shortcuts walks the submenus too.
        func all(_ menu: NSMenu) -> [NSMenuItem] { menu.items.flatMap { $0.submenu.map(all) ?? [$0] } }
        let listed = Set(all(MainMenu.build()).filter(Shortcuts.isListed).compactMap { $0.action.map(NSStringFromSelector) })
        for action in [#selector(BrowserWindowController.selectNextTab(_:)), #selector(BrowserWindowController.nestTab(_:)),
                       #selector(BrowserWindowController.newSpace(_:)), #selector(BrowserWindowController.closeSplitView(_:)),
                       #selector(BrowserWindowController.showWebInspector(_:))] {
            #expect(listed.contains(NSStringFromSelector(action)), "\(action)")
        }
    }

    /// The command bar's commands are named as their menu bar items are.
    @Test func theCommandBarsCommandsAreNamedAsInTheMenuBar() {
        let main = MainMenu.build()
        func title(of action: Selector, in menu: NSMenu) -> String? {
            for item in menu.items {
                if let sub = item.submenu, let found = title(of: action, in: sub) { return found }
                if item.action == action { return item.title }
            }
            return nil
        }
        let bar: [String: Selector] = [
            "clear-cache": #selector(BrowserWindowController.clearCache(_:)), "clear-cookies": #selector(BrowserWindowController.clearCookies(_:)),
            "settings": #selector(AppDelegate.showSettings(_:)), "archive": #selector(AppDelegate.showArchive(_:)),
            "bookmarks": #selector(AppDelegate.showBookmarks(_:)),
            "passwords": #selector(AppDelegate.showPasswords(_:)), "import": #selector(AppDelegate.importFromBrowser(_:)),
            "export": #selector(AppDelegate.exportData(_:)),
            "feedback": #selector(BrowserWindowController.sendFeedback(_:)), "report": #selector(BrowserWindowController.reportProblem(_:)),
        ]
        for action in CommandRanker.actions {
            guard let selector = bar[action.id] else { Issue.record("\(action.id) has no menu bar item listed"); continue }
            #expect(title(of: selector, in: main) == action.title, "\(action.id)")
        }
    }

    @Test func onlyTheCommandQKeyCountsAsTheQuitToAskAbout() {
        let quit = MainMenu.build().items.first?.submenu?.items.first { $0.keyEquivalent == "q" }
        #expect(quit?.action == #selector(AppDelegate.quitFromMenu(_:)))
        func key(_ characters: String, _ flags: NSEvent.ModifierFlags) -> NSEvent? {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                             characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 12)
        }
        #expect(AppDelegate.isQuitKey(key("q", .command)))
        // Return on the highlighted item, a click, or no event at all is choosing it in the menu.
        #expect(!AppDelegate.isQuitKey(key("\r", [])))
        #expect(!AppDelegate.isQuitKey(key("q", [.command, .option])))
        #expect(!AppDelegate.isQuitKey(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                          context: nil, eventNumber: 0, clickCount: 1, pressure: 0)))
        #expect(!AppDelegate.isQuitKey(nil))
    }

    @Test func aQuitShortcutSetInSettingsIsTheOneThatAsks() {
        func key(_ characters: String, _ flags: NSEvent.ModifierFlags) -> NSEvent? {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                             characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0)
        }
        let custom = Shortcuts.Combo(key: "q", modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue)
        #expect(AppDelegate.isQuitKey(key("q", [.command, .option]), combo: custom))
        #expect(!AppDelegate.isQuitKey(key("q", .command), combo: custom))
        // Recorded with ⇧, or shipped as an uppercase key: either way ⇧ is part of it.
        let shifted = Shortcuts.Combo(key: "x", modifiers: NSEvent.ModifierFlags([.command, .shift]).rawValue)
        #expect(AppDelegate.isQuitKey(key("X", [.command, .shift]), combo: shifted))
        #expect(AppDelegate.isQuitKey(key("X", [.command, .shift]), combo: Shortcuts.Combo(key: "X", modifiers: NSEvent.ModifierFlags.command.rawValue)))
        #expect(!AppDelegate.isQuitKey(key("x", .command), combo: shifted))
        // Taken away in Settings: no key asks.
        #expect(!AppDelegate.isQuitKey(key("q", .command), combo: .none))
    }

    /// A Quit shortcut changed or taken away before Quit had an action of its own stays as you set it.
    @Test func aQuitShortcutSetBeforeKeepsAfterTheRename() {
        let option = Shortcuts.Combo(key: "q", modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue)
        #expect(Shortcuts.renamed(["terminate:#0": option]) == ["quitFromMenu:#0": option])
        #expect(Shortcuts.renamed(["terminate:#0": .none, "newTab:#0": option]) == ["quitFromMenu:#0": .none, "newTab:#0": option])
        // One already saved under the new id is the newer choice.
        #expect(Shortcuts.renamed(["terminate:#0": option, "quitFromMenu:#0": .none]) == ["quitFromMenu:#0": .none])
        #expect(Shortcuts.renamed([:]).isEmpty)
    }

    /// On a Russian layout ⌘Q types ⌘Й; it's still the Quit key, where Q sits, as the menu takes it.
    @Test func theQuitKeyOnALayoutWithoutLatinLetters() {
        func key(_ characters: String, _ flags: NSEvent.ModifierFlags, code: UInt16) -> NSEvent? {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                             characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)
        }
        let quit = Shortcuts.Combo(key: "q", modifiers: NSEvent.ModifierFlags.command.rawValue)
        #expect(AppDelegate.isQuitKey(key("й", .command, code: 12), combo: quit))
        #expect(!AppDelegate.isQuitKey(key("ц", .command, code: 13), combo: quit))
        #expect(!AppDelegate.isQuitKey(key("й", [.command, .option], code: 12), combo: quit))
        // Greek and Hebrew have a sign there, not a letter; the sign on a key of its own isn't Quit.
        #expect(AppDelegate.isQuitKey(key(";", .command, code: 12), combo: quit))
        #expect(AppDelegate.isQuitKey(key("/", .command, code: 12), combo: quit))
        #expect(!AppDelegate.isQuitKey(key(";", .command, code: 41), combo: quit))
        #expect(!AppDelegate.isQuitKey(key("/", .command, code: 44), combo: quit))
        // A custom shortcut goes by its own key's place.
        let custom = Shortcuts.Combo(key: "x", modifiers: NSEvent.ModifierFlags([.command, .option]).rawValue)
        #expect(AppDelegate.isQuitKey(key("ч", [.command, .option], code: 7), combo: custom))
        #expect(!AppDelegate.isQuitKey(key("й", .command, code: 12), combo: custom))
        // A Latin layout with Q elsewhere (AZERTY's A key) goes by the letter, as the menu does.
        #expect(!AppDelegate.isQuitKey(key("a", .command, code: 12), combo: quit))
        #expect(AppDelegate.isQuitKey(key("q", .command, code: 0), combo: quit))
    }

    /// What a key types and what it types with ⌘ held, as macOS's own layouts have them.
    @Test(arguments: [
        ("Russian", "й", "q", 12, "q"), ("Greek", ";", "q", 12, "q"), ("Greek", "ω", "v", 9, "v"), ("Hebrew", "/", "q", 12, "q"),
        ("Hebrew – PC", "'", "w", 13, "w"), ("Bulgarian", ",", "q", 12, "q"), ("Tifinagh", "ⴰ", "a", 12, "a"),
        ("French", "a", "a", 12, "a"), ("French", "é", "é", 19, "2"), ("U.S.", ";", ";", 41, ";"),
        ("Dvorak", "'", "'", 12, "'"), ("Dvorak – QWERTY ⌘", "'", "q", 12, "q"),
        ("Return", "\r", "\r", 36, "\r"), ("Left arrow", "\u{F702}", "\u{1C}", 123, "\u{F702}"),
    ] as [(String, String, String, UInt16, String)])
    func aShortcutsKeyIsTheOneTheMenuTakes(layout: String, typed: String, withCommand: String, code: UInt16, key: String) {
        #expect(Shortcuts.latinKey(typed: typed, withCommand: withCommand, keyCode: code) == key, "\(layout)")
    }

    /// Runs on the menu bar's own items, then puts back their keys and the shortcuts saved.
    static func changingShortcuts(_ body: () throws -> Void) rethrows {
        let store = "ShortcutOverrides", saved = UserDefaults.standard.object(forKey: store)
        let before = Shortcuts.allItems.map { ($0, $0.keyEquivalent, $0.keyEquivalentModifierMask) }
        defer {
            for (item, key, mask) in before { (item.keyEquivalent, item.keyEquivalentModifierMask) = (key, mask) }
            UserDefaults.standard.set(saved, forKey: store)
            ShortcutRow.lastTaken = nil
        }
        try body()
    }

    private func item(_ action: Selector) throws -> NSMenuItem { try #require(Shortcuts.item(for: action)) }

    /// A key as a keyboard sends it: `code` is its place, `typed` what it types there, ⇧ counted.
    private func press(_ code: UInt16, _ modifiers: NSEvent.ModifierFlags, typed: String, type: NSEvent.EventType = .keyDown) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                                      characters: typed, charactersIgnoringModifiers: typed, isARepeat: false, keyCode: code))
    }

    /// A U.S. keyboard's ⇧2 types "@". Given to Show Reader, ⇧⌘2 is Reader's as the menu bar writes it, and Capture…,
    /// which had it, is left with none and named on the row; so are ⇧⌘\'s and ⌃⇧='s items.
    @Test func keysWithShiftAndASignAreTakenFromTheItemThatHasThem() throws {
        try Self.changingShortcuts {
            let reader = try item(#selector(BrowserWindowController.toggleReader(_:)))
            for (code, modifiers, typed, key, owner) in [
                (19, [.command, .shift], "@", "2", #selector(BrowserWindowController.takePageScreenshot(_:))),
                (42, [.command, .shift], "|", "\\", #selector(BrowserWindowController.toggleDeskView(_:))),
                (24, [.control, .shift], "+", "=", #selector(BrowserWindowController.newSplitView(_:))),
            ] as [(UInt16, NSEvent.ModifierFlags, String, String, Selector)] {
                let other = try item(owner), event = try press(code, modifiers, typed: typed)
                try #require(other.keyEquivalent == key && other.keyEquivalentModifierMask == modifiers)
                let row = ShortcutRow(title: "Show Reader", item: reader)
                row.debugRecord()
                row.debugPress(event)
                #expect(reader.keyEquivalent == key && reader.keyEquivalentModifierMask == modifiers)
                #expect(other.keyEquivalent.isEmpty)
                #expect(ShortcutRow.lastTaken?.from == (other.title.hasSuffix("…") ? String(other.title.dropLast()) : other.title))
                #expect(BrowserWindow.menuItem(for: event, in: NSApp.mainMenu) === reader)
            }
        }
    }

    /// ⇧⌘; runs Show Spelling and Grammar, ":" with ⌘ in the menu bar. Given to Show Reader it's Reader's, and Reset gives
    /// it back. ⇧⌘= leaves Zoom In ⌘+, which a keypad types.
    @Test func aSignTheMenuBarWritesWithoutShiftIsTakenToo() throws {
        try Self.changingShortcuts {
            let reader = try item(#selector(BrowserWindowController.toggleReader(_:)))
            let spelling = try item(#selector(NSText.showGuessPanel(_:))), zoom = try item(#selector(BrowserWindowController.zoomIn(_:)))
            @MainActor func give(_ code: UInt16, _ typed: String) throws {
                let row = ShortcutRow(title: "Show Reader", item: reader)
                row.debugRecord()
                row.debugPress(try press(code, [.command, .shift], typed: typed))
            }
            try #require(spelling.keyEquivalent == ":" && spelling.keyEquivalentModifierMask == .command)
            try give(41, ":")
            #expect(reader.keyEquivalent == ";" && reader.keyEquivalentModifierMask == [.command, .shift])
            #expect(spelling.keyEquivalent.isEmpty)
            #expect(ShortcutRow.lastTaken?.from == spelling.title)

            Shortcuts.reset(spelling)
            #expect(spelling.keyEquivalent == ":" && spelling.keyEquivalentModifierMask == .command)
            #expect(reader.keyEquivalent.isEmpty)

            try give(24, "+")
            #expect(reader.keyEquivalent == "=" && reader.keyEquivalentModifierMask == [.command, .shift])
            #expect(zoom.keyEquivalent == "+" && zoom.keyEquivalentModifierMask == .command)
            #expect(ShortcutRow.lastTaken?.from == nil)
        }
    }

    /// A key that types a sign with ⇧, what it types without it, and the key an item given it has.
    @Test(arguments: [
        ("U.S.", "@", "2", "2"), ("U.S.", "|", "\\", "\\"), ("U.S.", "+", "=", "="), ("U.S.", "t", "t", "t"),
        ("French", "2", "é", "2"), ("French", "%", "ù", "%"), ("German", "/", "7", "7"), ("German", "?", "ß", "?"),
        ("Hebrew", "q", "/", "q"), ("F5", "\u{F708}", "\u{10}", "\u{F708}"), ("Delete", "\u{7F}", "\u{8}", "\u{7F}"),
    ])
    func aSignWithShiftIsGivenAsTheMenuBarWritesIt(layout: String, typed: String, withoutShift: String, key: String) {
        let shift = NSEvent.ModifierFlags([.command, .shift]).rawValue
        let spellings = Shortcuts.spellings(typed: Shortcuts.Combo(key: typed, modifiers: shift), withoutShift: withoutShift)
        #expect(Shortcuts.menuSpelling(of: spellings) == Shortcuts.Combo(key: key, modifiers: shift), "\(layout)")
    }

    /// A shortcut saved as it was typed (⇧⌘@) keeps working, and so does Quit's, whichever way it's written.
    @Test func aShortcutSavedAsASignStillWorks() throws {
        let menu = MainMenu.build(), saved = NSMenuItem(title: "Yours", action: #selector(NSText.selectAll(_:)), keyEquivalent: "#")
        saved.keyEquivalentModifierMask = [.command, .shift]
        menu.items[1].submenu?.addItem(saved)
        #expect(BrowserWindow.menuItem(for: try press(20, [.command, .shift], typed: "#"), in: menu) === saved)
        let shift = NSEvent.ModifierFlags([.command, .shift]).rawValue
        for (code, typed, key) in [(42, "|", "\\"), (42, "|", "|"), (19, "@", "2"), (19, "@", "@")] as [(UInt16, String, String)] {
            let quit = Shortcuts.Combo(key: key, modifiers: shift)
            #expect(AppDelegate.isQuitKey(try press(code, [.command, .shift], typed: typed), combo: quit), "\(key)")
            #expect(!AppDelegate.isQuitKey(try press(code, .command, typed: typed), combo: quit), "\(key)")
        }
    }

    /// ⌘⌫ given to Show Reader is written as the menu bar has ⌫, U+0008, and one saved before is too; Zigzag still
    /// reads it as ⌘⌫. ⌘⌦ keeps the key it types, which the menu bar takes.
    @Test func commandDeleteRunsTheItemItsGivenTo() throws {
        try Self.changingShortcuts {
            let reader = try item(#selector(BrowserWindowController.toggleReader(_:)))
            let delete = try press(51, .command, typed: "\u{7F}")
            let row = ShortcutRow(title: "Show Reader", item: reader)
            row.debugRecord()
            row.debugPress(delete)
            #expect(reader.keyEquivalent == "\u{8}" && reader.keyEquivalentModifierMask == .command)
            #expect(Shortcuts.caps(reader) == ["⌘", "⌫"])
            #expect(BrowserWindow.menuItem(for: delete, in: NSApp.mainMenu) === reader)
            #expect(AppDelegate.isQuitKey(delete, combo: Shortcuts.combo(of: reader)))
            // Saved in Settings as it was typed: the same after the next launch, and in an installed app's menus.
            reader.keyEquivalent = "\u{7F}"
            let menu = MainMenu.build()
            Shortcuts.applySaved(to: menu)
            #expect(BrowserWindow.menuItem(for: delete, in: menu)?.keyEquivalent == "\u{8}")

            row.debugRecord()
            row.debugPress(try press(117, [.command, .function], typed: "\u{F728}"))
            #expect(reader.keyEquivalent == "\u{F728}")
            #expect(Shortcuts.caps(reader) == ["⌘", "⌦"])
        }
    }

    /// Why keys weren't taken stays in the field as they're let go, one at a time too, until another modifier goes down.
    @Test func theReasonKeysArentTakenStaysOnceTheyreLetGo() throws {
        let row = ShortcutRow(title: "Show Reader", item: try item(#selector(BrowserWindowController.toggleReader(_:))))
        func hold(_ modifiers: NSEvent.ModifierFlags) throws { row.debugPress(try press(55, modifiers, typed: "", type: .flagsChanged)) }
        row.debugRecord()
        #expect(row.debugField == "Type a shortcut")
        try hold(.command)
        #expect(row.debugField == "⌘ …")
        row.debugPress(try press(18, .command, typed: "1"))
        #expect(row.debugField == "Used for “Tab 1”")
        try hold([])
        #expect(row.debugField == "Used for “Tab 1”")
        try hold(.option)
        #expect(row.debugField == "⌥ …")
        try hold([])
        #expect(row.debugField == "Type a shortcut")

        row.debugPress(try press(0, .shift, typed: "A"))
        #expect(row.debugField == "Add ⌘, ⌥ or ⌃")
        try hold([])
        #expect(row.debugField == "Add ⌘, ⌥ or ⌃")

        row.debugPress(try press(30, [.command, .shift], typed: "}"))
        #expect(row.debugField == "Used for “Next Tab”")
        try hold(.command)
        #expect(row.debugField == "Used for “Next Tab”")
        try hold([.command, .option])
        #expect(row.debugField == "⌥⌘ …")
        row.debugPress(try press(53, [], typed: "\u{1b}"))
        row.debugRecord()
        #expect(row.debugField == "Type a shortcut")
        row.debugPress(try press(53, [], typed: "\u{1b}"))
    }

    /// "Taken from “Pin Tab”" stays on Show Reader's row until the next change to a shortcut, on whichever row: other
    /// keys, a reset or a removal.
    @Test func whereKeysWereTakenFromIsSaidUntilTheNextChange() throws {
        try Self.changingShortcuts {
            let reader = try item(#selector(BrowserWindowController.toggleReader(_:))), pin = try item(#selector(BrowserWindowController.toggleBookmark(_:)))
            @MainActor func readersNote() -> String? {
                let row = ShortcutRow(title: "Show Reader", item: reader)
                row.showTakenNoteIfNeeded()
                return row.debugNote
            }
            @MainActor func give(_ item: NSMenuItem, _ code: UInt16, _ typed: String, _ modifiers: NSEvent.ModifierFlags) throws {
                let row = ShortcutRow(title: item.title, item: item)
                row.debugRecord()
                row.debugPress(try press(code, modifiers, typed: typed))
            }
            @MainActor func click(_ button: (ShortcutRow) -> IconButton, of item: NSMenuItem) {
                let row = ShortcutRow(title: item.title, item: item)
                withExtendedLifetime(row) { button(row).onClick?(NSEvent()) }
            }
            let changes: [@MainActor () throws -> Void] = [
                { try give(pin, 38, "j", [.command, .option, .control]) },
                { click({ $0.debugReset }, of: pin) },
                { click({ $0.debugRemove }, of: reader) },
            ]
            for change in changes {
                Shortcuts.reset(pin)
                try give(reader, 2, "d", .command)
                #expect(pin.keyEquivalent.isEmpty)
                #expect(readersNote() == "Taken from “\(pin.title)”, which has no shortcut now")
                try change()
                #expect(readersNote() == nil)
            }
        }
    }

    /// Switch Space… on ⇧⌘2: pressed again with its list up, it steps to the next space.
    @Test func theSpaceListStepsOnItsOwnKeysWithShiftAndANumber() async throws {
        try await inWindow([nil]) { controller, _ in
            while Library.shared.yourSpaces.count < 2 { _ = Library.shared.addSpace(name: "Keys") }
            try Self.changingShortcuts {
                let item = try item(#selector(BrowserWindowController.showSpaceSwitcher(_:)))
                // Given in Settings, so Capture…, which has these keys, lets go of them.
                let row = ShortcutRow(title: item.title, item: item)
                row.debugRecord()
                row.debugPress(try press(19, [.command, .shift], typed: "@"))
                try #require(item.keyEquivalent == "2" && item.keyEquivalentModifierMask == [.command, .shift])
                let switcher = controller.spaceSwitcher
                switcher.toggle()
                #expect(switcher.isActive)
                #expect(switcher.handle(try press(19, [.command, .shift], typed: "@")))
                #expect(switcher.isActive)
                #expect(switcher.handle(try press(53, [], typed: "\u{1b}")))
                #expect(!switcher.isActive)
            }
        }
    }

    @Test func onlyTheQuitKeyAsksButDownloadsAlwaysDo() {
        // The menu and the Dock quit at once; the key asks while the setting is on.
        #expect(AppDelegate.asks(fromKey: true, setting: true, downloading: 0))
        #expect(!AppDelegate.asks(fromKey: false, setting: true, downloading: 0))
        #expect(!AppDelegate.asks(fromKey: true, setting: false, downloading: 0))
        #expect(AppDelegate.asks(fromKey: false, setting: false, downloading: 2))
        #expect(AppDelegate.asks(fromKey: false, setting: true, downloading: 1))
    }

    @Test func commandTOpensTheNewTabBarAndAgainClosesIt() async throws {
        #expect(keys(#selector(BrowserWindowController.newTab(_:))) == ["⌘t"])
        try await inWindow([nil]) { controller, _ in
            controller.newTab(nil)
            #expect(controller.commandBar.isVisible)
            #expect(controller.commandBar.mode == .newTab)
            controller.newTab(nil)
            #expect(!controller.commandBar.isVisible)
        }
    }

    /// A form or a question over Settings leaves the new tab bar its keys, and has them again once the bar is gone.
    @Test func sheetsOverSettingsLeaveTheNewTabBarItsKeys() async throws {
        try await inWindow([nil]) { controller, _ in
            SettingsPage.open(in: controller)
            #expect(await until { controller.tabManager.selectedTab?.settingsView?.window != nil })
            let settings = try #require(controller.tabManager.selectedTab?.settingsView), window = try #require(controller.window)
            let enter = try NSEvent.key(36, typed: "\r", in: window), esc = try NSEvent.key(53, typed: "\u{1b}", in: window)
            var answers: [Bool] = []

            let form = FormSheet.show(in: settings, title: "Add a Site", rows: [.init(label: nil, view: FilledField(placeholder: "Name"))], confirmTitle: "Add") { answers.append($0) }
            controller.newTab(nil)
            #expect(form.handle(enter, in: window) === enter)
            #expect(form.handle(esc, in: window) === esc)
            controller.newTab(nil)
            #expect(await until { !(window.firstResponder is NSText) })
            #expect(form.handle(enter, in: window) == nil)
            #expect(answers == [true])

            ConfirmSheet.show(in: settings, title: "Clear the cache?", message: "Pages load again.", confirmTitle: "Clear") { answers.append($0) }
            let question = try #require(settings.subviews.last as? ConfirmSheet)
            controller.newTab(nil)
            #expect(question.handle(enter, in: window) === enter)
            controller.newTab(nil)
            #expect(await until { !(window.firstResponder is NSText) })
            #expect(question.handle(esc, in: window) == nil)
            #expect(answers == [true, false])
        }
    }

    /// A click on a sheet over Settings, on its card or around it, brings the keyboard back to it from outside the page.
    @Test func aClickOnASheetOverSettingsBringsTheKeyboardBack() async throws {
        try await inWindow([nil]) { controller, _ in
            SettingsPage.open(in: controller)
            #expect(await until { controller.tabManager.selectedTab?.settingsView?.window != nil })
            let settings = try #require(controller.tabManager.selectedTab?.settingsView), window = try #require(controller.window)
            controller.root.layoutSubtreeIfNeeded()
            let esc = try NSEvent.key(53, typed: "\u{1b}", in: window)
            // Stands in for a name being typed in the sidebar.
            let elsewhere = NSTextField(frame: NSRect(x: 0, y: 0, width: 80, height: 20))
            controller.root.addSubview(elsewhere)

            @MainActor func check(_ sheet: NSView, _ handle: (NSEvent) -> NSEvent?) throws {
                let card = try #require(sheet.selfAndDescendants(of: FloatingPanelView.self).first)
                #expect(window.makeFirstResponder(elsewhere))
                #expect(handle(esc) === esc)
                // The card's own edge, beside its words.
                let edge = card.convert(NSPoint(x: Tokens.Dialog.padding / 2, y: card.bounds.midY), to: nil)
                let click = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: edge, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                window.sendEvent(click)
                #expect(window.firstResponder === sheet)
                #expect(window.makeFirstResponder(elsewhere))
                sheet.mouseDown(with: click)
                #expect(window.firstResponder === sheet)
                #expect(handle(esc) == nil)
            }
            var answers: [Bool] = []
            let form = FormSheet.show(in: settings, title: "Add a Site", rows: [.init(label: nil, view: FilledField(placeholder: "Name"))], confirmTitle: "Add") { answers.append($0) }
            try check(form) { form.handle($0, in: window) }
            ConfirmSheet.show(in: settings, title: "Clear the cache?", message: "Pages load again.", confirmTitle: "Clear") { answers.append($0) }
            let question = try #require(settings.subviews.last as? ConfirmSheet)
            try check(question) { question.handle($0, in: window) }
            #expect(answers == [false, false])
        }
    }

    /// A rename in the sidebar gives the keyboard to the window's content, around the page: a form or a question over
    /// Settings has it then, ⌘W too.
    @Test func sheetsOverSettingsHaveTheKeysAfterARename() async throws {
        try await inWindow([nil]) { controller, _ in
            SettingsPage.open(in: controller)
            #expect(await until { controller.tabManager.selectedTab?.settingsView?.window != nil })
            let settings = try #require(controller.tabManager.selectedTab?.settingsView), window = try #require(controller.window)
            let enter = try NSEvent.key(36, typed: "\r", in: window), esc = try NSEvent.key(53, typed: "\u{1b}", in: window)
            let close = try NSEvent.key(13, .command, typed: "w", in: window), content = try #require(window.contentView)
            var answers: [Bool] = []

            for (key, answer) in [(enter, true), (esc, false)] {
                let form = FormSheet.show(in: settings, title: "Add a Site", rows: [.init(label: nil, view: FilledField(placeholder: "Name"))], confirmTitle: "Add") { answers.append($0) }
                #expect(window.makeFirstResponder(content) && window.firstResponder === content)
                #expect(form.handle(close, in: window) == nil)
                #expect(form.handle(key, in: window) == nil)
                #expect(answers.last == answer)

                ConfirmSheet.show(in: settings, title: "Clear the cache?", message: "Pages load again.", confirmTitle: "Clear") { answers.append($0) }
                let question = try #require(settings.subviews.last as? ConfirmSheet)
                #expect(window.makeFirstResponder(content) && window.firstResponder === content)
                #expect(question.handle(close, in: window) == nil)
                #expect(question.handle(key, in: window) == nil)
                #expect(answers.last == answer)
            }
            #expect(answers.count == 4)
        }
    }

    /// The same once a name was typed in the sidebar, with the keyboard back in Settings under the form.
    @Test func aFormOverSettingsHasTheKeysOnceANameIsTyped() async throws {
        try await inWindow([nil]) { controller, _ in
            SettingsPage.open(in: controller)
            #expect(await until { controller.tabManager.selectedTab?.settingsView?.window != nil })
            let tab = try #require(controller.tabManager.selectedTab), window = try #require(controller.window)
            let enter = try NSEvent.key(36, typed: "\r", in: window)
            var answers: [Bool] = []
            let form = FormSheet.show(in: try #require(tab.settingsView), title: "Add a Site", rows: [.init(label: nil, view: FilledField(placeholder: "Name"))],
                                      confirmTitle: "Add") { answers.append($0) }
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.layoutSubtreeIfNeeded()
            controller.sidebar.list.beginRenaming(tab: tab.id)
            let editor = try #require(window.firstResponder as? NSTextView)
            #expect(!editor.isDescendant(of: form))
            editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            #expect(form.handle(enter, in: window) == nil)
            #expect(answers == [true])
        }
    }

    /// ⌃⇧= is New Split View, as in Arc (#931): it opens the command bar, and again closes it. Where it isn't offered,
    /// the item is off and the keys do nothing, as with the other items.
    @Test func controlShiftEqualsOpensNewSplitView() async throws {
        #expect(keys(#selector(BrowserWindowController.newSplitView(_:))) == ["⌃⇧="])
        try await inWindow([URL(string: "https://example.com/a"), nil]) { controller, tabs in
            let main = MainMenu.build()
            func find(_ menu: NSMenu) -> NSMenuItem? {
                for item in menu.items {
                    if let sub = item.submenu, let found = find(sub) { return found }
                    if item.action == #selector(BrowserWindowController.newSplitView(_:)) { return item }
                }
                return nil
            }
            let item = try #require(find(main))
            item.target = controller
            let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.control, .shift], timestamp: 0,
                                                      windowNumber: 0, context: nil, characters: "=", charactersIgnoringModifiers: "=",
                                                      isARepeat: false, keyCode: 24))
            #expect(main.performKeyEquivalent(with: event))
            #expect(controller.commandBar.isVisible && controller.commandBar.mode == .split)
            #expect(main.performKeyEquivalent(with: event))
            #expect(!controller.commandBar.isVisible)
            // A new tab's empty page has nothing to put a page beside.
            controller.tabManager.select(tabs[1])
            #expect(!controller.validateMenuItem(item))
            _ = main.performKeyEquivalent(with: event)
            #expect(!controller.commandBar.isVisible)
        }
    }

    /// ⌘W closes the command bar, then picked rows as one, then the tab, undoably; ⌥⌘W the other tabs; ⇧⌘W is the
    /// window's.
    @Test func commandWClosesWhatIsUpFirstThenTheTab() async throws {
        #expect(keys(#selector(BrowserWindowController.closeTab(_:))) == ["⌘w"])
        #expect(keys(#selector(BrowserWindowController.closeOtherTabs(_:))) == ["⌥⌘w"])
        #expect(keys(#selector(NSWindow.performClose(_:))) == ["⇧⌘w"])
        try await inWindow([nil, nil, nil]) { controller, tabs in
            let manager = controller.tabManager
            controller.commandBar.show(mode: .newTab)
            controller.closeTab(nil)
            #expect(!controller.commandBar.isVisible)
            #expect(manager.currentTabs.count == 3)

            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.mark(pages: [tabs[1], tabs[2]])
            #expect(controller.sidebar.list.marksHaveFocus)
            controller.closeTab(nil)
            #expect(manager.currentTabs.map(\.id) == [tabs[0].id])
            controller.sidebarUndo.undo()
            #expect(manager.currentTabs.map(\.displayTitle) == ["0", "1", "2"])

            controller.window?.makeFirstResponder(nil)
            manager.select(try #require(manager.currentTabs.first))
            controller.closeTab(nil)
            #expect(manager.currentTabs.map(\.displayTitle) == ["1", "2"])
            controller.sidebarUndo.undo()
            #expect(manager.currentTabs.map(\.displayTitle) == ["0", "1", "2"])

            manager.select(try #require(manager.currentTabs.last))
            controller.closeOtherTabs(nil)
            #expect(manager.currentTabs.map(\.displayTitle) == ["2"])
        }
    }

    /// ⌥⌘→ and ⌥⌘← go to the next and previous space, and stop at the ends.
    @Test func optionCommandArrowsGoThroughTheSpacesAndStopAtTheEnds() async throws {
        #expect(keys(#selector(BrowserWindowController.nextSpace(_:))) == ["⌥⌘→"])
        #expect(keys(#selector(BrowserWindowController.previousSpace(_:))) == ["⌥⌘←"])
        try await inWindow([nil]) { controller, _ in
            while Library.shared.yourSpaces.count < 3 { _ = Library.shared.addSpace(name: "Keys") }
            let spaces = Library.shared.yourSpaces.map(\.id)
            let manager = controller.tabManager
            manager.switchToSpace(spaces[0])
            controller.previousSpace(nil)
            #expect(manager.currentSpaceID == spaces[0])
            for next in spaces.dropFirst() {
                controller.nextSpace(nil)
                #expect(manager.currentSpaceID == next)
            }
            controller.nextSpace(nil)
            #expect(manager.currentSpaceID == spaces.last)
            controller.previousSpace(nil)
            #expect(manager.currentSpaceID == spaces[spaces.count - 2])
            manager.switchToSpace(spaces[0])
        }
    }

    /// ⌘L opens the command bar over the address with the page's address selected; Return on it unchanged loads
    /// the page again, in the same tab.
    @Test func commandLSelectsTheAddressAndReturnUnchangedReloads() async throws {
        #expect(keys(#selector(BrowserWindowController.openLocation(_:))) == ["⌘l"])
        try await pages(["here"]) { urls in
            try await inWindow([urls[0]]) { controller, tabs in
                let tab = tabs[0]
                #expect(await settled(tab, at: urls[0]))
                _ = try await tab.webView?.evaluateJavaScript("window.zigzagMark = 1; 0")
                controller.openLocation(nil)
                #expect(controller.commandBar.isVisible)
                #expect(controller.commandBar.mode == .editCurrent)
                let editor = try #require(controller.window?.firstResponder as? NSTextView)
                #expect(editor.string == urls[0].absoluteString)
                #expect(editor.selectedRange == NSRange(location: 0, length: (editor.string as NSString).length))
                editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
                #expect(!controller.commandBar.isVisible)
                #expect(await until { (try? await tab.webView?.evaluateJavaScript("typeof window.zigzagMark") as? String) == "undefined" })
                #expect(await settled(tab, at: urls[0]))
                #expect(controller.tabManager.currentTabs.map(\.id) == [tab.id])
                #expect(controller.tabManager.selectedTab === tab)
            }
        }
    }

    /// ⌘[ and ⌘] go back and forward, with ⌘← and ⌘→ on hidden items of their own.
    @Test func commandBracketsGoBackAndForward() async throws {
        #expect(keys(#selector(BrowserWindowController.goBack(_:))) == ["⌘[", "⌘←"])
        #expect(keys(#selector(BrowserWindowController.goForward(_:))) == ["⌘]", "⌘→"])
        try await pages(["first", "second"]) { urls in
            try await inWindow([urls[0]]) { controller, tabs in
                let tab = tabs[0]
                #expect(await settled(tab, at: urls[0]))
                tab.load(urls[1])
                #expect(await settled(tab, at: urls[1]))
                controller.goBack(nil)
                #expect(await settled(tab, at: urls[0]))
                controller.goForward(nil)
                #expect(await settled(tab, at: urls[1]))
            }
        }
    }

    /// ⌘F shows the find bar with its field focused; ⌘F again there hides it. Away from its field, ⌘F goes back to it.
    /// ⇧⌘2 brings Capture over the page and again takes it away; Esc leaves it too, and so does going to another tab
    /// (#457).
    @Test func shiftCommandTwoOpensCaptureAndEscLeaves() async throws {
        #expect(keys(#selector(BrowserWindowController.takePageScreenshot(_:))) == ["⇧⌘2"])
        try await pages(["one", "two"]) { urls in
            try await inWindow(urls) { controller, tabs in
                #expect(await settled(tabs[0], at: urls[0]))
                controller.root.layoutSubtreeIfNeeded()
                controller.takePageScreenshot(nil)
                #expect(controller.capture.isActive)
                controller.takePageScreenshot(nil)
                #expect(!controller.capture.isActive)
                controller.takePageScreenshot(nil)
                let esc = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: controller.window?.windowNumber ?? 0,
                                                        context: nil, characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
                #expect(controller.capture.handle(esc))
                #expect(!controller.capture.isActive)
                controller.takePageScreenshot(nil)
                #expect(controller.capture.isActive)
                controller.tabManager.select(tabs[1])
                #expect(await until(2) { !controller.capture.isActive })
            }
        }
    }

    /// A question over Capture (quitting) has the keys: Return takes no picture and Esc doesn't leave Capture.
    @Test func aQuestionOverCaptureHasTheKeys() async throws {
        try await pages(["one"]) { urls in
            try await inWindow(urls) { controller, tabs in
                #expect(await settled(tabs[0], at: urls[0]))
                controller.root.layoutSubtreeIfNeeded()
                controller.takePageScreenshot(nil)
                #expect(controller.capture.isActive)
                let window = try #require(controller.window), host = try #require(window.contentView)
                ConfirmSheet.show(in: host, title: "Quit?", message: "Your tabs come back.", confirmTitle: "Quit") { _ in }
                let question = try #require(host.subviews.last as? ConfirmSheet)
                for (code, typed) in [(36, "\r"), (53, "\u{1b}")] as [(UInt16, String)] {
                    let event = try NSEvent.key(code, typed: typed, in: window)
                    #expect(!controller.capture.handle(event))
                }
                #expect(controller.capture.isActive)
                question.debugCancel()
                let esc = try NSEvent.key(53, typed: "\u{1b}", in: window)
                #expect(controller.capture.handle(esc))
                #expect(!controller.capture.isActive)
            }
        }
    }

    @Test func commandFShowsTheFindBarAndAgainHidesIt() async throws {
        #expect(keys(#selector(BrowserWindowController.showFindBar(_:))) == ["⌘f"])
        try await inWindow([nil]) { controller, _ in
            controller.showFindBar(nil)
            #expect(controller.findBar.isVisible)
            #expect(controller.window?.firstResponder is NSTextView)
            controller.window?.makeFirstResponder(nil)
            controller.showFindBar(nil)
            #expect(controller.findBar.isVisible)
            #expect(controller.window?.firstResponder is NSTextView)
            controller.showFindBar(nil)
            #expect(!controller.findBar.isVisible)
        }
    }

    /// ⌘F on Settings goes to Find a setting, wherever the keyboard was, not the find bar over its empty page.
    @Test func commandFOnSettingsFindsASetting() async throws {
        try await inWindow([nil]) { controller, _ in
            SettingsPage.open(in: controller)
            #expect(await until { controller.tabManager.selectedTab?.settingsView?.window != nil })
            let settings = try #require(controller.tabManager.selectedTab?.settingsView)
            controller.window?.makeFirstResponder(nil)
            controller.showFindBar(nil)
            #expect(!controller.findBar.isVisible)
            let field = (controller.window?.firstResponder as? NSTextView)?.delegate as? NSView
            #expect(field?.isDescendant(of: settings) == true)
        }
    }

    /// With no page to print, zoom or copy, on an empty tab or on Settings, the items are gray.
    @Test func itemsWithNothingToTakeAreGray() async throws {
        typealias C = BrowserWindowController
        try await inWindow([nil]) { controller, _ in
            func lit(_ action: Selector) -> Bool { controller.validateMenuItem(NSMenuItem(title: "", action: action, keyEquivalent: "")) }
            for action in [#selector(C.copyPageURL(_:)), #selector(C.copyPageURLAsMarkdown(_:)), #selector(C.printPage(_:)), #selector(C.exportAsPDF(_:)),
                           #selector(C.useSelectionForFind(_:)), #selector(C.jumpToSelection(_:))] {
                #expect(!lit(action), "\(action) on an empty tab")
            }
            #expect(lit(#selector(C.duplicateTab(_:))))
            SettingsPage.open(in: controller)
            #expect(await until { controller.tabManager.selectedTab?.settingsView?.window != nil })
            let tab = try #require(controller.tabManager.selectedTab)
            for action in [#selector(C.printPage(_:)), #selector(C.exportAsPDF(_:)), #selector(C.zoomIn(_:)), #selector(C.zoomOut(_:)), #selector(C.actualSize(_:))] {
                #expect(!lit(action), "\(action) on Settings")
            }
            #expect(lit(#selector(C.copyPageURL(_:))))
            let zoom = tab.webView?.pageZoom
            controller.zoomIn(nil)
            #expect(tab.webView?.pageZoom == zoom)
            #expect(tab.url.map(ZoomLevels.hasOwnZoom) == false)
        }
    }

    /// ⌘D pins the page at the end of the space's pinned pages, with no question.
    @Test func commandDPinsAtTheEndOfPinnedWithoutAsking() async throws {
        #expect(keys(#selector(BrowserWindowController.toggleBookmark(_:))) == ["⌘d"])
        try await inWindow([URL(string: "http://127.0.0.1:9/keys/pin")!]) { controller, tabs in
            let space = tabs[0].spaceID
            _ = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/keys/already")!, title: "Already", to: space))
            controller.toggleBookmark(nil)
            let id = try #require(tabs[0].bookmarkID)
            #expect(Library.shared.bookmarks(in: space).last?.id == id)
            #expect(Library.shared.folderID(containing: id) == nil)
        }
    }

    /// Site Controls opens without the mouse: from View and from the command bar, on a web page only.
    @Test func siteControlsOpensFromTheMenuAndTheCommandBar() async throws {
        try await inWindow([URL(string: "https://site-controls-menu.example.com/"), nil]) { controller, tabs in
            let item = NSMenuItem(title: BrowserWindowController.siteControlsMenuTitle, action: #selector(BrowserWindowController.showSiteControls(_:)), keyEquivalent: "")
            #expect(controller.validateMenuItem(item))
            #expect(CommandRanker.contextActions(CommandRanker.context(for: controller.tabManager)).contains { $0.id == "site-controls" })
            controller.showSiteControls(nil)
            #expect(SitePanel.isOpen(in: controller.window))
            SitePanel.closeCurrent()
            controller.tabManager.select(tabs[1])
            #expect(!controller.validateMenuItem(item))
            #expect(!CommandRanker.contextActions(CommandRanker.context(for: controller.tabManager)).contains { $0.id == "site-controls" })
            controller.showSiteControls(nil)
            #expect(!SitePanel.isOpen(in: controller.window))
        }
    }

    /// With the sidebar folded to its icons, where no address shows, Site Controls opens in the page's corner beside the
    /// column, whichever side it's on, inside the page.
    @Test(arguments: [false, true]) func siteControlsOpensBesideTheFoldedSidebar(onRight: Bool) async throws {
        let side = BrowserRootView.sidebarOnRight, place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.sidebarOnRight = side; BrowserRootView.addressBarPlace = place }
        BrowserRootView.sidebarOnRight = onRight
        BrowserRootView.addressBarPlace = .off
        try await inWindow([URL(string: "https://site-controls-menu.example.com/")]) { controller, _ in
            let root = controller.root
            root.setSidebarOnRight(onRight, animated: false)
            controller.placeAddress()
            root.setSidebarForm(.folded, animated: false)
            root.layoutSubtreeIfNeeded()
            controller.showSiteControls(nil)
            let panel = try #require(SitePanel.shown), page = root.cardFrame, margin = Tokens.Space.x3
            defer { SitePanel.closeCurrent() }
            #expect(panel.frame.minY == page.minY + margin)
            #expect(onRight ? panel.frame.maxX == page.maxX - margin : panel.frame.minX == page.minX + margin, "\(panel.frame) in \(page)")
            // It keeps to that corner as the window is resized.
            let width = root.frame.width
            for change in [CGFloat(-160), 90] {
                root.frame.size.width = width + change
                root.layoutSubtreeIfNeeded()
                let page = root.cardFrame
                #expect(onRight ? panel.frame.maxX == page.maxX - margin : panel.frame.minX == page.minX + margin, "\(panel.frame) in \(page)")
            }
            root.frame.size.width = width
        }
    }

    // MARK: ⌘W on a pick

    /// ⌘W on picked cards unloads their open pages and leaves the selected tab alone.
    @Test func commandWOnPickedCardsUnloadsThemAndLeavesTheSelectedTab() async throws {
        try await inWindow([nil, nil, nil]) { controller, tabs in
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let manager = controller.tabManager
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/keys/unload-fav")!, title: "Fav",
                                                      in: manager.profile.id)
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/keys/unload-pin")!, title: "Pin", to: space))
            manager.openBookmark(favorite)
            manager.openBookmark(pin)
            manager.select(tabs[2])
            reloadCards(controller)
            _ = controller.cardClicked(isFavorite: true, id: favorite.id, event: mouse(.command))
            _ = controller.cardClicked(isFavorite: false, id: pin.id, event: mouse(.command))
            #expect(controller.hasCardPicks)

            controller.closeTab(nil)

            #expect(manager.bookmarkTab(for: favorite.id) == nil)
            #expect(manager.bookmarkTab(for: pin.id) == nil)
            #expect(manager.selectedTab === tabs[2])
            #expect(!tabs[2].isClosed)
            #expect(Library.shared.isFavorite(favorite.id))
            #expect(Library.shared.bookmark(pin.id) != nil)
        }
    }

    /// ⌘W on a mixed pick unloads the picked cards and closes the picked tabs.
    @Test func commandWOnAMixedPickUnloadsCardsAndClosesTabs() async throws {
        try await inWindow([nil, nil, nil]) { controller, tabs in
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let manager = controller.tabManager
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/keys/mixed-pin")!, title: "Pin", to: space))
            manager.openBookmark(pin)
            manager.select(tabs[0])
            reloadCards(controller)
            _ = controller.cardClicked(isFavorite: false, id: pin.id, event: mouse(.command))
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.mark(pages: [tabs[1]])

            controller.closeTab(nil)

            #expect(manager.bookmarkTab(for: pin.id) == nil)
            #expect(tabs[1].isClosed)
            #expect(!tabs[0].isClosed && !tabs[2].isClosed)
            #expect(Library.shared.bookmark(pin.id) != nil)
        }
    }

    /// ⌘W on picked regular tabs still closes them.
    @Test func commandWOnPickedTabsStillClosesThem() async throws {
        try await inWindow([nil, nil, nil]) { controller, tabs in
            controller.sidebar.list.reload(animated: false)
            controller.sidebar.list.mark(pages: [tabs[1], tabs[2]])

            controller.closeTab(nil)

            #expect(controller.tabManager.currentTabs.map(\.id) == [tabs[0].id])
            controller.sidebarUndo.undo()
            #expect(controller.tabManager.currentTabs.count == 3)
        }
    }

    @Test func commandWAfterFocusLeavesTheSidebarClosesOnlyTheCurrentTab() async throws {
        try await inWindow([nil, nil, nil]) { controller, tabs in
            let window = try #require(controller.window)
            let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 200, height: 120))
            window.contentView?.addSubview(page)
            let list = controller.sidebar.list
            list.reload(animated: false)
            list.mark(pages: [tabs[1], tabs[2]])
            try #require(list.marksHaveFocus)
            try #require(window.makeFirstResponder(page))
            try #require(!list.marksHaveFocus && list.marked.count == 2)

            let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.closeTab(_:)), keyEquivalent: "")
            #expect(controller.validateMenuItem(item))
            #expect(item.title == "Close Tab")
            controller.closeTab(nil)
            #expect(tabs[0].isClosed)
            #expect(!tabs[1].isClosed && !tabs[2].isClosed)
        }
    }

    /// ⌘W with no pick still closes the selected tab.
    @Test func commandWWithNoPickStillClosesTheSelectedTab() async throws {
        try await inWindow([nil, nil, nil]) { controller, tabs in
            controller.tabManager.select(tabs[1])
            #expect(!controller.hasCardPicks)
            #expect(controller.sidebar.list.marked.isEmpty)

            controller.closeTab(nil)

            #expect(controller.tabManager.currentTabs.map(\.id) == [tabs[0].id, tabs[2].id])
        }
    }

    /// The File menu title counts the picked cards that ⌘W would unload.
    @Test func theFileMenuTitleCountsPickedCards() async throws {
        try await inWindow([nil, nil, nil]) { controller, _ in
            let saved = SidebarView.pinnedTabsAsTiles
            defer { SidebarView.pinnedTabsAsTiles = saved }
            SidebarView.pinnedTabsAsTiles = true
            let space = Library.shared.spaces[0].id
            let manager = controller.tabManager
            let favorite = Library.shared.addFavorite(url: URL(string: "https://example.com/keys/title-fav")!, title: "Fav",
                                                      in: manager.profile.id)
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/keys/title-pin")!, title: "Pin", to: space))
            manager.openBookmark(favorite)
            manager.openBookmark(pin)
            reloadCards(controller)
            _ = controller.cardClicked(isFavorite: true, id: favorite.id, event: mouse(.command))
            _ = controller.cardClicked(isFavorite: false, id: pin.id, event: mouse(.command))

            let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.closeTab(_:)), keyEquivalent: "")
            #expect(controller.validateMenuItem(item))
            #expect(item.title == "Close 2 Tabs")
        }
    }
}
