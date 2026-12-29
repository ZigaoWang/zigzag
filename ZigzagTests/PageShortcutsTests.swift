import AppKit
import Testing
import WebKit
@testable import Zigzag

/// A page hears shortcuts before Zigzag's menus, as in Safari and Chrome, except the browser's own: tabs, windows, the
/// address, reload, quitting. Which ones are the browser's goes by what the menu item does, so a changed shortcut
/// stays the browser's on its new keys.
@MainActor struct PageShortcutsTests {
    private final class Target: NSObject {
        @objc func newTab(_ sender: Any?) {}
        @objc func closeTab(_ sender: Any?) {}
        @objc func reopenClosedTab(_ sender: Any?) {}
        @objc func savePageAs(_ sender: Any?) {}
        @objc func goBack(_ sender: Any?) {}
        @objc func toggleBookmark(_ sender: Any?) {}
        @objc func nextSpace(_ sender: Any?) {}
        @objc func previousSpace(_ sender: Any?) {}
    }

    private func menu() -> NSMenu {
        let menu = NSMenu()
        let sub = NSMenu()
        func add(_ action: Selector, _ key: String, _ mods: NSEvent.ModifierFlags = .command) {
            let item = NSMenuItem(title: "", action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = mods
            sub.addItem(item)
        }
        add(#selector(Target.newTab(_:)), "t")
        add(#selector(Target.closeTab(_:)), "w")
        add(#selector(Target.reopenClosedTab(_:)), "t", [.command, .shift])
        add(#selector(Target.savePageAs(_:)), "s")
        add(#selector(Target.goBack(_:)), "[")
        // A shortcut moved in Settings: New Tab on ⌥⌘K now.
        add(#selector(Target.newTab(_:)), "k", [.command, .option])
        add(#selector(Target.nextSpace(_:)), String(UnicodeScalar(NSRightArrowFunctionKey)!), [.command, .option])
        add(#selector(Target.previousSpace(_:)), String(UnicodeScalar(NSLeftArrowFunctionKey)!), [.command, .option])
        let top = NSMenuItem(title: "File", action: nil, keyEquivalent: "")
        top.submenu = sub
        menu.addItem(top)
        return menu
    }

    private func key(_ chars: String, _ mods: NSEvent.ModifierFlags = .command) -> NSEvent {
        let shown = mods.contains(.shift) ? chars.uppercased() : chars
        return NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: 0, context: nil,
                                characters: shown, charactersIgnoringModifiers: shown, isARepeat: false, keyCode: 0)!
    }

    @Test func theBrowsersOwnKeysStayItsOwn() {
        let menu = menu()
        #expect(BrowserWindow.browserKeeps(key("t"), in: menu))
        #expect(BrowserWindow.browserKeeps(key("w"), in: menu))
        #expect(BrowserWindow.browserKeeps(key("t", [.command, .shift]), in: menu))
        #expect(BrowserWindow.browserKeeps(key("k", [.command, .option]), in: menu))
    }

    /// ⌥⌘← and ⌥⌘→ switch spaces even on a page that uses them.
    @Test func theSpaceKeysStayTheBrowsers() {
        let menu = menu()
        #expect(BrowserWindow.browserKeeps(key(String(UnicodeScalar(NSRightArrowFunctionKey)!), [.command, .option]), in: menu))
        #expect(BrowserWindow.browserKeeps(key(String(UnicodeScalar(NSLeftArrowFunctionKey)!), [.command, .option]), in: menu))
    }

    /// ⌘Q quits from a page that takes every ⌘ key, as it did before Quit had an action of its own.
    @Test func theQuitKeyStaysTheBrowsers() {
        #expect(BrowserWindow.browserKeeps(key("q"), in: MainMenu.build()))
    }

    /// On a keyboard without Latin letters (Russian, Greek, Hebrew) the key at T types its own letter, and it's still
    /// New Tab; the page's own keys (⌘A) are still the page's; a shortcut recorded in the layout's letter wins.
    @Test func theBrowsersOwnKeysStayItsOwnOnAnyLayout() throws {
        func press(_ typed: String, _ code: UInt16, _ mods: NSEvent.ModifierFlags = .command) throws -> NSEvent {
            try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: mods, timestamp: 0, windowNumber: 0, context: nil,
                                          characters: typed, charactersIgnoringModifiers: typed, isARepeat: false, keyCode: code))
        }
        let menu = MainMenu.build()
        for (typed, code) in [("е", 17), ("ц", 13), ("д", 37), ("к", 15), ("τ", 17), ("ς", 13), ("א", 17)] as [(String, UInt16)] {
            let event = try press(typed, code)
            #expect(BrowserWindow.browserKeeps(event, in: menu), "\(typed)")
        }
        #expect(try BrowserWindow.browserKeeps(press("Е", 17, [.command, .shift]), in: menu), "Reopen Closed Tab")
        #expect(try !BrowserWindow.browserKeeps(press("ф", 0), in: menu), "⌘A is the page's first")
        // An item given ⌘Е in Settings, typed on that layout, before New Tab.
        let own = NSMenuItem(title: "", action: #selector(Target.goBack(_:)), keyEquivalent: "е")
        let first = self.menu()
        try #require(first.items.first?.submenu).addItem(own)
        #expect(try BrowserWindow.menuItem(for: press("е", 17), in: first) === own)
        #expect(try BrowserWindow.menuItem(for: press("t", 17), in: first)?.action == #selector(Target.newTab(_:)))
    }

    /// ⇧⌘\ is Show All Tabs on a page that uses it too: with ⇧ a U.S. keyboard types "|" there.
    @Test func showAllTabsStaysTheBrowsers() throws {
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift], timestamp: 0, windowNumber: 0,
                                                  context: nil, characters: "|", charactersIgnoringModifiers: "|", isARepeat: false, keyCode: 42))
        #expect(BrowserWindow.browserKeeps(event, in: MainMenu.build()))
    }

    @Test func everythingElseIsThePagesFirst() {
        let menu = menu()
        // A Zigzag item a page may also use (⌘S saves in an editor, ⌘[ indents in Docs), and keys no item has.
        #expect(!BrowserWindow.browserKeeps(key("s"), in: menu))
        #expect(!BrowserWindow.browserKeeps(key("["), in: menu))
        #expect(!BrowserWindow.browserKeeps(key("a"), in: menu))
        #expect(!BrowserWindow.browserKeeps(key("b"), in: menu))
        #expect(!BrowserWindow.browserKeeps(key("k"), in: menu))
    }

    @Test func zigzagsRealMenuKeepsTabsAndWindows() {
        // The shipped list names actions that exist on the browser window's controller.
        for name in ["newTab:", "closeTab:", "openLocation:", "reloadPage:", "selectTabByNumber:", "reopenClosedTab:",
                     "nextSpace:", "previousSpace:", "copyPageURL:", "copyPageURLAsMarkdown:"] {
            #expect(BrowserWindow.browserActions.contains(name))
        }
        // Each one is an action something in Zigzag has.
        let owners: [AnyClass] = [BrowserWindowController.self, WebAppWindowController.self, AppDelegate.self, NSApplication.self, NSWindow.self]
        for name in BrowserWindow.browserActions {
            #expect(owners.contains { $0.instancesRespond(to: NSSelectorFromString(name)) }, "\(name)")
        }
        #expect(!BrowserWindow.browserActions.contains("savePageAs:"))
        #expect(!BrowserWindow.browserActions.contains("selectAll:"))
    }

    /// #709: ⌘← on a page goes back one page. WebKit goes back itself when the page leaves the key alone, and Zigzag
    /// going back too landed two pages back among a page's own routes (pushState, as GitHub's).
    @Test func commandLeftGoesBackOnePage() async throws {
        let server = try LocalPageServer { _, _ in .html("<title>App</title><p>app") }
        let base = try await server.start()
        defer { server.stop() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let home = base.appendingPathComponent("a")
        let tab = Tab(url: home, title: "App", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 100, width: 900, height: 600))
        defer { controller.window?.close() }
        // Exercise the page in an ordered window without taking focus from the user.
        let window = try #require(controller.window)
        window.orderBack(nil)
        let webView = try #require(tab.webView)
        try #require(webView.window === window)
        for _ in 0..<250 where !(webView.url == home && !webView.isLoading) { try await Task.sleep(for: .milliseconds(20)) }
        #expect(webView.url == home && !webView.isLoading)
        _ = try await webView.evaluateJavaScript("history.pushState({}, '', '/b'); history.pushState({}, '', '/c')")
        #expect(webView.backForwardList.backList.map(\.url.path) == ["/a", "/b"])
        window.makeFirstResponder(webView)
        try #require(window.firstResponder === webView)
        let left = String(UnicodeScalar(NSLeftArrowFunctionKey)!)
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: ProcessInfo.processInfo.systemUptime,
                                                  windowNumber: window.windowNumber, context: nil, characters: left,
                                                  charactersIgnoringModifiers: left, isARepeat: false, keyCode: 123))
        try #require(event.window === window)
        #expect(window.performKeyEquivalent(with: event))
        // WebKit replies asynchronously. Start watching for a duplicate Back only after the first one.
        for _ in 0..<250 where webView.url?.path == "/c" { try await Task.sleep(for: .milliseconds(20)) }
        try #require(webView.url?.path == "/b", "After ⌘← the page is at \(webView.url?.path ?? "nil")")
        try await Task.sleep(for: .seconds(1.5))
        #expect(webView.url?.path == "/b")
        #expect(webView.backForwardList.backList.map(\.url.path) == ["/a"])
    }

    /// WKWebView goes Back on ⌫ (Forward on ⇧⌫) with no focused field; it's disabled in every page's preferences.
    @Test func backspaceNeverGoesBack() {
        let key = "backspaceKeyNavigationEnabled"
        let preferences = WKPreferences()
        // WebKit's default is on, which confirms the key name.
        #expect(preferences.value(forKey: key) as? Bool == true)
        WebKitSetup.turnOffBackspaceNavigation(preferences)
        #expect(preferences.value(forKey: key) as? Bool == false)
        // Popups copy their opener's preferences.
        #expect((preferences.copy() as? WKPreferences)?.value(forKey: key) as? Bool == false)
    }
}
