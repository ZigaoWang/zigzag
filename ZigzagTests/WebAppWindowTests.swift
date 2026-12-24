import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// An installed app's window (#165) and Zigzag Mini: the bar in the page's color, the toolbar choice that's kept per
/// app, and the menu bar that turns into the app's own while its window is in front.
@MainActor
struct WebAppWindowTests {
    private let white = NSColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
    private let paper = NSColor(srgbRed: 0.97, green: 0.97, blue: 0.98, alpha: 1)
    private let ink = NSColor(srgbRed: 0.05, green: 0.07, blue: 0.09, alpha: 1)
    private let slate = NSColor(srgbRed: 0.12, green: 0.14, blue: 0.15, alpha: 1)
    private let red = NSColor(srgbRed: 0.8, green: 0.1, blue: 0.1, alpha: 1)

    // MARK: The bar's color

    @Test func barTakesTheSitesThemeColorOnItsSideOfLightAndDark() {
        // A theme color on the page's side of light and dark wins, as in Chrome and Safari.
        #expect(PageBar.color(theme: slate, page: ink) == slate)
        #expect(PageBar.color(theme: paper, page: white) == paper)
        // A dark site that keeps a white theme color for its header: the page's dark instead, never a white band.
        #expect(PageBar.color(theme: white, page: ink) == ink)
        // The manifest's color comes after the page's own theme color, by the same rule.
        #expect(PageBar.color(theme: nil, fallback: red, page: ink) == red)
        #expect(PageBar.color(theme: nil, fallback: white, page: ink) == ink)
        #expect(PageBar.color(theme: slate, fallback: red, page: ink) == slate)
        // Nothing yet but a theme color: that.
        #expect(PageBar.color(theme: red, page: nil) == red)
        #expect(PageBar.color(theme: nil, page: nil) == nil)
    }

    @Test func hairlineOnlyWhereBarAndPageMeetAsOne() {
        #expect(PageBar.needsHairline(bar: white, page: white))
        #expect(PageBar.needsHairline(bar: paper, page: white))
        #expect(!PageBar.needsHairline(bar: slate, page: white))
        #expect(!PageBar.needsHairline(bar: white, page: ink))
        #expect(PageBar.needsHairline(bar: nil, page: white))
    }

    @Test func manifestThemeColorIsReadAsHex() {
        let json = ##"{"name":"GitHub","theme_color":"#1E2327","icons":[]}"##
        #expect(WebAppIcon.manifest(Data(json.utf8), base: URL(string: "https://github.com/manifest.json")!).themeColor == "#1e2327")
        #expect(WebAppIcon.hexColor("#FFF") == "#ffffff")
        #expect(WebAppIcon.hexColor("rgb(0, 0, 0)") == nil)
        #expect(WebAppIcon.hexColor("#12345") == nil)
    }

    // MARK: The toolbar choice

    @Test func onlyTheSmallAppThatWentIsIgnoredAfterAClose() {
        let closed = Date()
        // The small app that was running as the window closed asks again as it goes: not you asking.
        #expect(WebAppWindowController.isLeftover(sender: 501, closing: [501], closedAt: closed, now: closed.addingTimeInterval(0.3)))
        // A new one, opened again from the Dock right away, is you, however soon.
        #expect(!WebAppWindowController.isLeftover(sender: 777, closing: [501], closedAt: closed, now: closed.addingTimeInterval(0.3)))
        // Who asked unknown: only a moment after the close is taken for the leftover.
        #expect(WebAppWindowController.isLeftover(sender: nil, closing: [501], closedAt: closed, now: closed.addingTimeInterval(1)))
        #expect(!WebAppWindowController.isLeftover(sender: nil, closing: [501], closedAt: closed, now: closed.addingTimeInterval(2)))
        #expect(!WebAppWindowController.isLeftover(sender: nil, closing: [], closedAt: nil))
    }

    @Test func appsSavedBeforeTheChoiceShowTheToolbar() throws {
        let old = #"{"id":"0123456789abcdef","name":"Wiki","url":"https://en.wikipedia.org/","profileID":"11111111-2222-3333-4444-555555555555","spaceID":"11111111-2222-3333-4444-555555555555","bundlePath":"/x.app","created":0}"#
        let app = try JSONDecoder().decode(WebApp.self, from: Data(old.utf8))
        #expect(app.showsToolbar)
        #expect(app.themeColor == nil)
    }

    @Test func toolbarChoiceIsKeptPerApp() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("WebApps-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        let store = WebAppStore(file: file)
        let profile = UUID()
        func app(_ id: String) -> WebApp {
            WebApp(id: id, name: id, url: URL(string: "https://example.com/")!, profileID: profile, spaceID: profile, bundlePath: "/x.app", created: Date())
        }
        store.save(app("aaaaaaaaaaaaaaaa"))
        store.save(app("bbbbbbbbbbbbbbbb"))
        var heard = 0
        let token = store.changed.observe { heard += 1 }
        store.setShowsToolbar(false, for: "aaaaaaaaaaaaaaaa")
        #expect(store.app("aaaaaaaaaaaaaaaa")?.showsToolbar == false)
        #expect(store.app("bbbbbbbbbbbbbbbb")?.showsToolbar == true)
        // Set to what it is: nothing to save or say.
        store.setShowsToolbar(false, for: "aaaaaaaaaaaaaaaa")
        #expect(heard == 1)
        // And it's kept for the next launch.
        #expect(WebAppStore(file: file).app("aaaaaaaaaaaaaaaa")?.showsToolbar == false)
        store.setShowsToolbar(true, for: "aaaaaaaaaaaaaaaa")
        #expect(store.app("aaaaaaaaaaaaaaaa")?.hidesToolbar == nil)
        _ = token
    }

    // MARK: The toolbar's buttons (#356)

    /// Back, forward and reload after the lights, the name in the middle, and Site Controls at the right end, as Zigzag
    /// Mini's strip has them, its button the same as Mini's.
    @Test func toolbarHasSiteControlsAtItsEnd() {
        let strip = WebAppStripView()
        strip.trafficLightsWidth = 52
        strip.title.stringValue = "A Site Installed as an App With a Long Name"
        let mini = MiniStripView()
        #expect(strip.site.symbol == mini.siteButton.symbol)
        #expect(strip.site.toolTip == mini.siteButton.toolTip)
        #expect(strip.site.isOnPage)
        for width in stride(from: Tokens.Metric.miniWindowMinSize.width, through: 1400, by: 20) {
            strip.frame = NSRect(x: 0, y: 0, width: width, height: Tokens.Metric.miniStripHeight)
            strip.layout()
            let row = [strip.back, strip.forward, strip.reload, strip.title, strip.site].map(\.frame).filter { $0.width > 0 }
            for (a, b) in zip(row, row.dropFirst()) { #expect(a.maxX <= b.minX + 0.5, "at \(width)") }
            #expect(strip.site.frame.size == strip.reload.frame.size)
            #expect(strip.site.frame.midY == strip.reload.frame.midY)
            // Mini's size, as far in from the right edge as from the top.
            #expect(strip.site.frame.width == Tokens.Pane.stripButton)
            #expect(width - strip.site.frame.maxX == strip.site.frame.minY, "at \(width)")
            // The name stays in the middle of the window.
            #expect(abs(strip.title.frame.midX - width / 2) <= 1, "at \(width)")
        }
    }

    /// The toolbar's menu, and with the toolbar off that of the strip at the window's top.
    @Test func theToolbarsMenuOpensUnderThePointer() throws {
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let root = WebAppRootView()
        window.contentView = root
        root.strip.menuEntries = { [.item(MenuPanel.Item(title: "Toolbar") {})] }
        root.dragStrip.menuEntries = root.strip.menuEntries
        for showsToolbar in [true, false] {
            root.showsToolbar = showsToolbar
            root.layoutSubtreeIfNeeded()
            let strip: NSView = showsToolbar ? root.strip : root.dragStrip
            let point = strip.convert(NSPoint(x: 300, y: strip.bounds.midY), to: nil)
            strip.rightMouseDown(with: try #require(TouchGestures.rightMouseDown(at: point, in: window)))
            let menu = try #require(MenuPanel.current)
            defer { menu.close(animated: false) }
            #expect(menu.anchor === strip)
            let frame = menu.convert(menu.bounds, to: nil)
            #expect(abs(frame.minX - point.x) < 0.5 && abs(frame.maxY - point.y) < 0.5, "toolbar \(showsToolbar): \(frame), clicked at \(point)")
        }
    }

    // MARK: Its profile deleted (#1057)

    /// Whether the tab's page, titled "page", has loaded.
    private func loads(_ tab: Tab) async -> Bool {
        for _ in 0..<250 {
            if tab.webView?.isLoading == false, tab.webView?.title == "page" { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    /// Whether the window's keys go to this page. A page just loaded can be out of sight for a moment, without them.
    private func keysGo(to page: NSView, in window: NSWindow?) async -> Bool {
        for _ in 0..<100 {
            if window?.firstResponder === page { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return false
    }

    /// Its page is made again on the first profile, in its own space, whichever profile the first space is on.
    @Test func anAppOpenFromADeletedProfileMovesToTheFirst() async throws {
        let server = try LocalPageServer { _, _ in .html("<!doctype html><title>page</title>") }
        let site = try await server.start()
        defer { server.stop() }
        let library = Library.shared, before = library.snapshot, first = library.spaces[0].id
        let work = library.addProfile(name: "Apps from Work").id, school = library.addProfile(name: "Apps from School").id
        defer {
            library.restore(before)
            for id in [work, school] {
                library.removeProfile(id)
                library.finishedRemovingProfile(id)
            }
        }
        let office = library.addSpace(name: "Office", profile: work).id
        library.setProfile(school, forSpace: first)
        func open(in space: UUID) throws -> WebAppWindowController {
            let id = String(UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(16))
            WebAppWindowController.show(WebApp(id: id, name: "Page", url: site, profileID: library.profileID(ofSpace: space), spaceID: space,
                                               bundlePath: "/nonexistent/Page.app", created: Date()))
            return try #require(WebAppWindowController.controller(for: id))
        }
        let app = try open(in: office), other = try open(in: first)
        defer { for controller in [app, other] { controller.window?.close() } }
        #expect(await loads(app.tab))
        #expect(await loads(other.tab))
        let page = try #require(app.tab.webView), otherPage = try #require(other.tab.webView)
        #expect(app.tab.profile.id == work && page.configuration.websiteDataStore !== Profiles.shared.default.store)
        #expect(await keysGo(to: page, in: app.window))

        #expect(await Profiles.shared.remove(work))
        let moved = try #require(app.tab.webView)
        #expect(moved !== page && moved.configuration.websiteDataStore === Profiles.shared.default.store)
        #expect(app.tab.profile.isDefault && app.tab.spaceID == office)
        #expect(moved.window === app.window)
        // To extensions it's no tab, as when it was opened.
        #expect(app.tab.toldTo == nil)
        // Without a click in it.
        #expect(await keysGo(to: moved, in: app.window))
        #expect(await loads(app.tab))
        // Opened again later, it's there too.
        #expect(WebAppWindowController.space(for: app.app) == office)
        // An app from another profile keeps its page.
        #expect(other.tab.webView === otherPage && other.tab.profile.id == school)
    }

    /// A right-click on the toolbar, or on the strip along the top while it's off, opens its menu at the pointer.
    @Test(arguments: [true, false])
    func theToolbarsMenuOpensAtThePointer(showsToolbar: Bool) throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled, .fullSizeContentView],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let root = WebAppRootView()
        window.contentView = root
        root.showsToolbar = showsToolbar
        root.strip.menuEntries = { [.item(.init(title: "Toolbar") {})] }
        root.dragStrip.menuEntries = root.strip.menuEntries
        root.layoutSubtreeIfNeeded()
        let strip: NSView = showsToolbar ? root.strip : root.dragStrip
        let point = strip.convert(NSPoint(x: 60, y: 20), to: nil)
        let click = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        strip.rightMouseDown(with: click)
        let menu = try #require(MenuPanel.current)
        defer { menu.close(animated: false) }
        #expect(menu.anchor === strip)
        let frame = root.convert(menu.frame, to: nil)
        #expect(abs(frame.minX - point.x) <= 1 && abs(frame.maxY - point.y) <= 1, "\(frame) \(point)")
    }

    // MARK: Its page

    /// An installed app's window on `url`, by default an address nothing answers.
    private func openApp(_ url: URL = URL(string: "http://127.0.0.1:9/app")!, name: String = "Wikipedia") throws -> WebAppWindowController {
        let space = Library.shared.spaces[0].id
        let app = WebApp(id: UUID().uuidString, name: name, url: url, profileID: Library.shared.profileID(ofSpace: space), spaceID: space,
                         bundlePath: "/nonexistent/App.app", created: Date())
        WebAppWindowController.show(app)
        return try #require(WebAppWindowController.controller(for: app.id))
    }

    /// A pop-up over `window`, as a page there opens it.
    private func popUp(over window: NSWindow?, opener: Tab? = nil) throws -> PopupWindowController {
        let page = PopupWindowController.open(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: window, opener: opener)
        return try #require(PopupWindowController.all.first { $0.webView === page })
    }

    /// Closes what a test left open.
    private func close(_ popups: [PopupWindowController], _ apps: [WebAppWindowController] = []) {
        popups.filter { !$0.isClosed }.forEach { $0.window?.close() }
        apps.filter(isOpen).forEach { $0.window?.close() }
    }

    private func isOpen(_ app: WebAppWindowController) -> Bool { WebAppWindowController.all.contains { $0 === app } }

    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// ⌘0 undoes a pinch too, as in a tab, a pop-up and Zigzag Mini.
    /// Its page is a tab in a window of its own to its profile's extensions, told as it opens and as it closes: one that
    /// asked for its tab (SponsorBlock) had no window for it.
    @Test func extensionsSeeAnAppAsAWindowWithOneActiveTab() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"{"manifest_version":3,"name":"Probe","version":"1.0"}"#.utf8).write(to: folder.appendingPathComponent("manifest.json"))
        let context = WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: folder))
        let app = try openApp()
        let page = app.tab
        let host = try #require(page.extensionHost)
        #expect(page.toldTo === host)
        #expect(page.window(for: context) === app)
        #expect(page.isSelected(for: context))
        #expect(app.tabs(for: context).count == 1 && app.activeTab(for: context) === page)
        #expect(host.webExtensionController(host.controller, openWindowsFor: context).contains { $0 === app })
        let other = Profile(id: UUID())
        defer { try? FileManager.default.removeItem(at: other.folder) }
        #expect(!other.extensions.webExtensionController(other.extensions.controller, openWindowsFor: context).contains { $0 === app })
        await other.extensions.shutDown()
        app.window?.close()
        #expect(page.toldTo == nil)
        #expect(!host.webExtensionController(host.controller, openWindowsFor: context).contains { $0 === app })
    }

    @Test func actualSizeUndoesAPinch() async throws {
        let server = try LocalPageServer { _, _ in .html("<!doctype html><title>page</title><p>page") }
        let site = try await server.start()
        defer { server.stop() }
        let app = try openApp(site)
        defer { app.window?.close() }
        #expect(await until { app.tab.webView?.isLoading == false && app.tab.webView?.title == "page" })
        let page = try #require(app.tab.webView)
        page.magnification = 2
        #expect(await until { page.magnification == 2 })
        app.actualSize(nil)
        #expect(await until(1) { page.magnification == 1 })
    }

    // MARK: The menu bar

    private func items(_ menu: NSMenu) -> [NSMenuItem] {
        menu.items.flatMap { item in [item] + (item.submenu.map(items) ?? []) }
    }

    @Test func appMenuBarQuitsAndHidesTheAppAlone() {
        let built = MainMenu.buildWebApp(name: "Wikipedia")
        let first = built.menu.items.first?.submenu
        #expect(built.menu.items.first?.title == "Wikipedia")
        let quit = first?.items.first { $0.keyEquivalent == "q" }
        #expect(quit?.title == "Quit Wikipedia")
        #expect(quit?.action == #selector(WebAppWindowController.quitWebApp(_:)))
        let hide = first?.items.first { $0.keyEquivalent == "h" && $0.keyEquivalentModifierMask == [.command] }
        #expect(hide?.title == "Hide Wikipedia")
        #expect(hide?.action == #selector(WebAppWindowController.hideWebApp(_:)))
        let all = items(built.menu)
        // Nothing that ends Zigzag, or opens a tab or a browser window by surprise.
        let browserOnly: [Selector] = [#selector(NSApplication.terminate(_:)), #selector(AppDelegate.quitFromMenu(_:)), #selector(BrowserWindowController.newTab(_:)),
                                       #selector(AppDelegate.newWindow(_:)), #selector(AppDelegate.newPrivateWindow(_:)),
                                       #selector(BrowserWindowController.openLocation(_:)), #selector(BrowserWindowController.installAsApp(_:)),
                                       #selector(BrowserWindowController.reopenClosedTab(_:)), #selector(AppDelegate.showHistory(_:)),
                                       #selector(BrowserWindowController.showFindBar(_:))]
        for selector in browserOnly { #expect(!all.contains { $0.action == selector }, "\(selector)") }
        // What a web app does want: the toolbar, going back, the page's text.
        for selector in [#selector(WebAppWindowController.toggleToolbar(_:)), #selector(WebAppWindowController.goBack(_:)),
                         #selector(WebAppWindowController.reloadPage(_:)), #selector(NSText.copy(_:)), #selector(NSText.paste(_:))] {
            #expect(all.contains { $0.action == selector }, "\(selector)")
        }
        #expect(built.menu.items.contains { $0.submenu === built.windows })
    }

    @Test func theAppsMenuBarPrintsItsPage() throws {
        let print = try #require(items(MainMenu.buildWebApp(name: "Wikipedia").menu).first { $0.keyEquivalent == "p" && $0.keyEquivalentModifierMask == [.command] })
        #expect(print.title == "Print…")
        #expect(print.action == #selector(WebAppWindowController.printPage(_:)))
        let app = try openApp()
        defer { app.window?.close() }
        #expect(app.validateMenuItem(print))
    }

    @Test func menuBarFollowsTheWindowInFront() {
        let browser = WebAppMenuBar.Bar(menu: NSMenu(title: "Zigzag"))
        var installed: [String] = []
        let bar = WebAppMenuBar(browser: browser, makeWebApp: { name, _ in WebAppMenuBar.Bar(menu: NSMenu(title: name)) },
                                install: { installed.append($0.menu.title) })
        bar.show(.webApp(name: "Wikipedia"))
        bar.show(.webApp(name: "Wikipedia"))
        #expect(installed == ["Wikipedia"])
        bar.show(.webApp(name: "GitHub"))
        bar.show(.browser)
        bar.show(.browser)
        #expect(installed == ["Wikipedia", "GitHub", "Zigzag"])
        #expect(bar.shown == .browser)
    }

    /// A pop-up is no child window of the one that opened it.
    @Test func aPopUpOverAnAppsWindowKeepsTheAppsMenus() throws {
        let app = try openApp(), popup = try popUp(over: app.window, opener: app.tab)
        let inner = try popUp(over: popup.window, opener: app.tab), other = try popUp(over: nil)
        defer { close([inner, popup, other], [app]) }
        let window = try #require(popup.window), innerWindow = try #require(inner.window)
        let appWindow = try #require(app.window), otherWindow = try #require(other.window)
        #expect(WebAppMenuBar.kind(of: appWindow) == .webApp(name: "Wikipedia"))
        #expect(WebAppMenuBar.kind(of: window) == .webApp(name: "Wikipedia", isPopup: true))
        #expect(WebAppMenuBar.kind(of: innerWindow) == .webApp(name: "Wikipedia", isPopup: true))
        #expect(WebAppMenuBar.kind(of: otherWindow) == .browser)
        // The app's own items there are the app's to do.
        for action in [#selector(WebAppWindowController.toggleToolbar(_:)), #selector(WebAppWindowController.showAppInFinder(_:))] {
            #expect((inner.supplementalTarget(forAction: action, sender: nil) as? WebAppWindowController) === app, "\(action)")
            #expect(other.supplementalTarget(forAction: action, sender: nil) == nil, "\(action)")
        }
        // With the app's window gone, it's a pop-up like any other.
        appWindow.close()
        #expect(WebAppMenuBar.kind(of: window) == .browser && WebAppMenuBar.kind(of: innerWindow) == .browser)
    }

    @Test func aPopUpKeepsItsOwnCommandsInTheAppsMenus() throws {
        let popup = try popUp(over: nil)
        defer { close([popup]) }
        let shown = items(MainMenu.buildWebApp(name: "Wikipedia", isPopup: true).menu)
        func keys(_ item: NSMenuItem) -> String { "\(item.keyEquivalentModifierMask.rawValue) \(item.keyEquivalent)" }
        for item in items(MainMenu.build()) {
            guard let action = item.action, popup.responds(to: action) || action == #selector(NSWindow.performClose(_:)) else { continue }
            #expect(shown.contains { $0.action == action && keys($0) == keys(item) }, "\(item.title)")
        }
        #expect(shown.contains { $0.action == #selector(BrowserWindowController.showFindBar(_:)) })
        for selector in [#selector(AppDelegate.quitFromMenu(_:)), #selector(BrowserWindowController.newTab(_:)), #selector(AppDelegate.newWindow(_:))] {
            #expect(!shown.contains { $0.action == selector }, "\(selector)")
        }
        let taken = shown.filter { !$0.keyEquivalent.isEmpty }.map(keys)
        #expect(Set(taken).count == taken.count)
    }

    @Test func aPopUpClosesWithTheKeysYouGaveCloseTabAndCloseWindow() throws {
        let store = "ShortcutOverrides", before = UserDefaults.standard.data(forKey: store)
        defer { UserDefaults.standard.set(before, forKey: store) }
        let yours = Shortcuts.Combo(key: "w", modifiers: NSEvent.ModifierFlags([.control, .command]).rawValue), taken = Shortcuts.Combo.none
        UserDefaults.standard.set(try JSONEncoder().encode(["closeTab:#0": yours, "performClose:#0": taken]), forKey: store)
        let menu = MainMenu.buildWebApp(name: "Wikipedia", isPopup: true).menu
        Shortcuts.applySaved(to: menu)
        let closes = [#selector(BrowserWindowController.closeTab(_:)), #selector(NSWindow.performClose(_:))]
        let shown = items(menu).filter { item in item.action.map(closes.contains) == true }
        #expect(shown.map { Shortcuts.combo(of: $0) } == [yours, taken])
    }

    @Test func quittingFromAPopUpQuitsTheAppAlone() async throws {
        let app = try openApp(), popup = try popUp(over: app.window, opener: app.tab), inner = try popUp(over: popup.window, opener: app.tab)
        let other = try openApp(name: "GitHub"), others = try popUp(over: other.window, opener: other.tab)
        defer { close([inner, popup, others], [app, other]) }
        inner.quitWebApp(nil)
        #expect(await until { popup.isClosed && inner.isClosed && !isOpen(app) })
        #expect(isOpen(other) && !others.isClosed)
    }

    @Test func hidingFromAPopUpHidesTheAppAndChoosingItBringsBothBack() throws {
        let app = try openApp(), popup = try popUp(over: app.window, opener: app.tab)
        // Another window in sight, so Zigzag itself doesn't hide.
        let other = try openApp(name: "GitHub")
        defer { close([popup], [app, other]) }
        let window = try #require(app.window), small = try #require(popup.window)
        try #require(other.window?.isVisible == true && small.isVisible)
        popup.hideWebApp(nil)
        #expect(!window.isVisible && !small.isVisible)
        #expect(other.window?.isVisible == true)
        WebAppWindowController.show(app.app)
        #expect(window.isVisible && small.isVisible)
        #expect(StayBehind.madeKey === small)
        // One click in the Dock asks twice.
        WebAppWindowController.show(app.app)
        #expect(StayBehind.madeKey === small)
        // The app's window closed while they're hidden: the pop-up isn't left out of sight.
        popup.hideWebApp(nil)
        #expect(!small.isVisible)
        window.close()
        #expect(small.isVisible && !popup.isClosed)
    }

    /// Quit from its Dock icon: the pop-ups you hid with the app go with it instead of coming back.
    @Test func quittingAHiddenAppFromTheDockClosesThePopUpsHiddenWithIt() async throws {
        let app = try openApp(), popup = try popUp(over: app.window, opener: app.tab)
        // Another window in sight, so Zigzag itself doesn't hide.
        let other = try openApp(name: "GitHub"), others = try popUp(over: other.window, opener: other.tab)
        defer { close([popup, others], [app, other]) }
        popup.hideWebApp(nil)
        app.launcherQuit()
        #expect(await until { popup.isClosed && !isOpen(app) })
        // One in sight stays, as when the window closes.
        other.launcherQuit()
        #expect(await until { !isOpen(other) })
        #expect(!others.isClosed && others.window?.isVisible == true)
    }

    /// Activating Zigzag raises only the pop-up in front, so the app's window asks to come over the app you're in too.
    @Test func aHiddenAppComesBackOverTheAppInFrontWithItsPopUp() throws {
        let app = try openApp(), popup = try popUp(over: app.window, opener: app.tab)
        // Another window in sight, so Zigzag itself doesn't hide.
        let other = try openApp(name: "GitHub")
        defer { close([popup], [app, other]) }
        let window = try #require(app.window), small = try #require(popup.window)
        popup.hideWebApp(nil)
        var raised: [NSWindow] = []
        StayBehind.onOrderFrontRegardless = { raised.append($0) }
        defer { StayBehind.onOrderFrontRegardless = nil }
        WebAppWindowController.show(app.app)
        #expect(raised == [window, small])
    }

    /// Of two pop-ups the app's window opened, the one you hid from comes back in front.
    @Test func hiddenPopUpsComeBackInTheirOrder() throws {
        let app = try openApp(), popups = try (0..<2).map { _ in try popUp(over: app.window, opener: app.tab) }
        // Another window in sight, so Zigzag itself doesn't hide.
        let other = try openApp(name: "GitHub")
        defer { close(popups, [app, other]) }
        for front in popups + popups {
            front.window?.makeKeyAndOrderFront(nil)
            front.hideWebApp(nil)
            #expect(popups.allSatisfy { $0.window?.isVisible == false })
            WebAppWindowController.show(app.app)
            #expect(popups.allSatisfy { $0.window?.isVisible == true })
            #expect(StayBehind.madeKey === front.window)
        }
    }

    @Test func aSheetOverAnAppsWindowKeepsTheAppsMenus() {
        let app = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        let child = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        let other = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
        app.isReleasedWhenClosed = false
        child.isReleasedWhenClosed = false
        other.isReleasedWhenClosed = false
        let saved = WebAppMenuBar.appName
        defer { WebAppMenuBar.appName = saved }
        WebAppMenuBar.appName = { $0 === app ? "Wikipedia" : nil }
        app.addChildWindow(child, ordered: .above)
        defer { app.removeChildWindow(child) }
        #expect(WebAppMenuBar.kind(of: app) == .webApp(name: "Wikipedia"))
        #expect(WebAppMenuBar.kind(of: child) == .webApp(name: "Wikipedia"))
        #expect(WebAppMenuBar.kind(of: other) == .browser)
    }
}

/// Where links, searches and new windows from an installed app's window and from Zigzag Mini open (#1057).
@MainActor
@Suite(.serialized)
struct AppAndMiniLinkTests {
    enum Page: String, CaseIterable, CustomTestStringConvertible {
        case app, mini
        var testDescription: String { rawValue }
    }

    private let link = URL(string: "http://127.0.0.1:9/link")!

    /// Runs `body` with a browser window on the first space, the one pages go to, and a space on another profile.
    private func besideAWindow(_ body: (_ browser: BrowserWindowController, _ work: UUID) async throws -> Void) async throws {
        let library = Library.shared, windows = WindowManager.shared
        let before = library.snapshot
        let profile = library.addProfile(name: "App links")
        let work = library.addSpace(name: "App links", profile: profile.id).id
        let browser = windows.newWindow(spaceID: library.spaces[0].id, showCommandBar: false, placement: .behind)
        windows.debugTarget = browser
        defer {
            windows.debugTarget = nil
            browser.window?.close()
            windows.forgetClosedForTesting()
            library.removeProfile(profile.id)
            library.finishedRemovingProfile(profile.id)
            library.restore(before)
        }
        try await body(browser, work)
    }

    private func openApp(_ url: URL = URL(string: "http://127.0.0.1:9/app")!, in space: UUID) throws -> WebAppWindowController {
        let app = WebApp(id: UUID().uuidString, name: "App", url: url, profileID: Library.shared.profileID(ofSpace: space), spaceID: space,
                         bundlePath: "/nonexistent/App.app", created: Date())
        WebAppWindowController.show(app)
        return try #require(WebAppWindowController.controller(for: app.id))
    }

    /// An installed app's window or a Zigzag Mini, its page in `space`.
    private func open(_ page: Page, _ url: URL = URL(string: "http://127.0.0.1:9/page")!, in space: UUID) throws -> (host: any TabHost, tab: Tab) {
        switch page {
        case .app:
            let app = try openApp(url, in: space)
            return (app, app.tab)
        case .mini:
            let mini = MiniWindowController.open(moving: Tab(url: url, spaceID: space), from: nil)
            return (mini, mini.tab)
        }
    }

    // MARK: The profile

    @Test(arguments: Page.allCases)
    func aLinkOpensOnTheProfileOfItsPage(_ page: Page) async throws {
        try await besideAWindow { browser, work in
            let manager = browser.tabManager, home = manager.currentSpaceID
            let there = manager.tabs(in: home).count
            let (host, tab) = try open(page, in: work)
            defer { host.hostWindow?.close() }
            host.tab(tab, openURL: link, disposition: .backgroundTab)
            #expect(manager.currentSpaceID == home)
            #expect(manager.tabs(in: work).map(\.url) == [link])
            host.tab(tab, openURL: link, disposition: .foregroundTab)
            #expect(manager.currentSpaceID == work)
            #expect(manager.tabs(in: work).map(\.url) == [link, link])
            #expect(manager.selectedTab?.profile === tab.profile)
            #expect(manager.tabs(in: home).count == there)
        }
    }

    @Test func openInZigzagKeepsTheAppsProfile() async throws {
        try await besideAWindow { browser, work in
            let app = try openApp(in: work)
            defer { app.window?.close() }
            app.openInBrowser(nil)
            #expect(browser.tabManager.currentSpaceID == work)
            #expect(browser.tabManager.selectedTab?.url == app.app.url)
        }
    }

    @Test(arguments: Page.allCases)
    func aLinkStaysInTheSpaceOnScreenWhenItsOnThePagesProfile(_ page: Page) async throws {
        try await besideAWindow { browser, _ in
            let manager = browser.tabManager, home = manager.currentSpaceID
            let beside = Library.shared.addSpace(name: "Beside", profile: Library.shared.profileID(ofSpace: home)).id
            let (host, tab) = try open(page, in: beside)
            defer { host.hostWindow?.close() }
            host.tab(tab, openURL: link, disposition: .foregroundTab)
            #expect(manager.currentSpaceID == home)
            #expect(manager.selectedTab?.url == link)
            #expect(manager.tabs(in: beside).isEmpty)
        }
    }

    @Test(arguments: Page.allCases)
    func aLinkInANewWindowOpensOnTheProfileOfItsPage(_ page: Page) async throws {
        try await besideAWindow { browser, work in
            let windows = WindowManager.shared, open = windows.controllers
            let (host, tab) = try self.open(page, in: work)
            defer { host.hostWindow?.close() }
            host.tab(tab, openURL: link, disposition: .newWindow)
            let made = try #require(windows.controllers.first { made in !open.contains { $0 === made } })
            defer { made.window?.close() }
            #expect(made.tabManager.currentSpaceID == work)
            #expect(made.tabManager.selectedTab?.url == link)
            #expect(made.tabManager.selectedTab?.profile === tab.profile)
            #expect(browser.tabManager.currentSpaceID != work)
        }
    }

    // MARK: Zigzag Mini

    private func until(_ seconds: Double = 5, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// Runs `body` with the address of a page titled "page", served on this Mac.
    private func withPage(_ html: String = "", _ body: (URL) async throws -> Void) async throws {
        let server = try LocalPageServer { _, _ in .html("<!doctype html><title>page</title>" + html) }
        let site = try await server.start()
        defer { server.stop() }
        try await body(site)
    }

    private func loaded(_ tab: Tab) async throws -> BrowserWebView {
        #expect(await until { tab.webView?.isLoading == false && tab.webView?.title == "page" })
        return try #require(tab.webView)
    }

    /// Chooses the item for `action` in the page's menu, made from WebKit's `items`.
    private func choose(_ action: String, from items: [NSMenuItem], in page: BrowserWebView) throws {
        let menu = NSMenu()
        for item in items { menu.addItem(item) }
        let press = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                    windowNumber: page.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                                                    clickCount: 1, pressure: 1))
        page.willOpenMenu(menu, with: press)
        let item = try #require(menu.items.first { $0.action == NSSelectorFromString(action) })
        _ = NSApp.sendAction(NSSelectorFromString(action), to: item.target, from: item)
    }

    @Test func aShiftClickInAnAppOpensAMiniAndLeavesTheAppsPage() async throws {
        try await besideAWindow { browser, work in
            let app = try openApp(in: work)
            defer { app.window?.close() }
            let tabs = browser.tabManager.allTabs.count, minis = MiniWindowController.all
            // An app's link asks on its page, with no Mini for it.
            app.tab(app.tab, openURL: URL(string: "nosuchapp:link")!, disposition: .mini)
            #expect(MiniWindowController.all.count == minis.count)
            app.tab(app.tab, openURL: link, disposition: .mini)
            let mini = try #require(MiniWindowController.all.first { mini in !minis.contains { $0 === mini } })
            defer { mini.window?.close() }
            #expect(mini.tab.url == link)
            #expect(mini.tab.spaceID == work && mini.tab.profile === app.tab.profile)
            #expect(mini.presentation == .standalone)
            #expect(app.tab.url == app.app.url)
            #expect(browser.tabManager.allTabs.count == tabs)
        }
    }

    @Test func openLinkInZigzagMiniFromAnAppOpensOne() async throws {
        try await besideAWindow { browser, work in
            try await withPage { site in
                let app = try openApp(site, in: work)
                defer { app.window?.close() }
                let page = try await loaded(app.tab)
                let tabs = browser.tabManager.allTabs.count, minis = MiniWindowController.all
                let webKit = PinLinkTests.NewWindowItem(page: page, link: site.appending(path: "link"))
                let original = NSMenuItem(title: "Open Link in New Window", action: #selector(PinLinkTests.NewWindowItem.choose), keyEquivalent: "")
                original.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierOpenLinkInNewWindow")
                original.target = webKit
                try withExtendedLifetime(webKit) { try choose("openInMini:", from: [original], in: page) }
                #expect(await until { MiniWindowController.all.count > minis.count })
                let mini = try #require(MiniWindowController.all.first { mini in !minis.contains { $0 === mini } })
                defer { mini.window?.close() }
                _ = try await loaded(mini.tab)
                #expect(mini.tab.webView?.url?.path == "/link")
                #expect(mini.tab.profile === app.tab.profile)
                #expect(page.url?.path == "/" && browser.tabManager.allTabs.count == tabs)
            }
        }
    }

    // MARK: Blank windows

    /// `window.open()` before the address is known: the app's page gets its window, a tab in the browser window.
    @Test(arguments: ["window.open()", "window.open('', '_blank')", "window.open('about:blank')"])
    func aBlankWindowFromAnAppIsATabItCanWriteIn(_ opening: String) async throws {
        try await besideAWindow { browser, work in
            try await withPage { site in
                let app = try openApp(site, in: work)
                defer { app.window?.close() }
                let page = try await loaded(app.tab)
                let answer = try await page.evaluateJavaScript("""
                    (() => {
                      const made = \(opening);
                      if (!made) return 'nothing';
                      made.document.write('<title>invoice</title>');
                      made.document.close();
                      return 'a window';
                    })()
                    """) as? String
                #expect(answer == "a window")
                #expect(await until { browser.tabManager.selectedTab?.webView?.title == "invoice" })
                #expect(browser.tabManager.selectedTab?.profile === app.tab.profile)
                #expect(app.tab.webView === page && page.title == "page")
            }
        }
    }

    // MARK: Searching for selected text

    /// Runs `body` with a search engine that goes nowhere off this Mac.
    private func withSearchEngine(_ body: () async throws -> Void) async throws {
        let library = Library.shared, engine = library.searchEngine
        let key = "CustomSearchTemplate", template = UserDefaults.standard.string(forKey: key)
        SearchEngine.customTemplate = "http://127.0.0.1:9/search?q=%s"
        library.searchEngine = .custom
        defer {
            library.searchEngine = engine
            if let template { UserDefaults.standard.set(template, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        try await body()
    }

    /// WebKit's own item for searching, which Zigzag's menu makes Search with the engine you chose.
    private func searchItem() -> NSMenuItem {
        let item = NSMenuItem(title: "Search Web", action: nil, keyEquivalent: "")
        item.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierSearchWeb")
        return item
    }

    /// Selects all of `element` in the page, or in a frame of it.
    private func select(_ element: String, in page: BrowserWebView, frame: WKFrameInfo? = nil) async throws {
        _ = try await page.evaluateJavaScript("getSelection().selectAllChildren(document.querySelector('\(element)')); 1", in: frame,
                                              contentWorld: .defaultClient)
    }

    @Test(arguments: Page.allCases)
    func searchingForSelectedTextOpensATabInTheBrowserWindow(_ page: Page) async throws {
        try await besideAWindow { browser, work in
            try await withSearchEngine {
                try await withPage("<p id='words'>two words</p>") { site in
                    let (host, tab) = try open(page, site, in: work)
                    defer { host.hostWindow?.close() }
                    let webView = try await loaded(tab)
                    try await select("#words", in: webView)
                    try choose("searchSelection:", from: [searchItem()], in: webView)
                    #expect(await until { browser.tabManager.selectedTab?.url?.query() == "q=two%20words" })
                    #expect(browser.tabManager.currentSpaceID == work)
                    #expect(tab.webView === webView && webView.title == "page")
                }
            }
        }
    }

    @Test func searchingInAMiniOverThePageStaysInTheMini() async throws {
        try await besideAWindow { browser, _ in
            try await withSearchEngine {
                try await withPage("<p id='words'>two words</p>") { site in
                    let under = browser.tabManager.newTab(url: site)
                    let mini = MiniWindowController.open(fromPage: site, configuration: nil, opener: under, in: browser, dockedIn: browser)
                    defer { mini.window?.close() }
                    let webView = try await loaded(mini.tab)
                    let tabs = browser.tabManager.allTabs.count
                    try await select("#words", in: webView)
                    try choose("searchSelection:", from: [searchItem()], in: webView)
                    #expect(await until { mini.tab.url?.query() == "q=two%20words" })
                    #expect(mini.isDockedInPage)
                    #expect(browser.tabManager.allTabs.count == tabs && browser.tabManager.selectedTab === under)
                }
            }
        }
    }

    /// The page beside the screen-edge sidebar is a tab of yours: it keeps its page.
    @Test func searchingBesideTheEdgeSidebarOpensATabBehind() async throws {
        try await besideAWindow { browser, _ in
            try await withSearchEngine {
                try await withPage("<p id='words'>two words</p>") { site in
                    let manager = browser.tabManager
                    let tab = manager.newTab(url: site)
                    let webView = try await loaded(tab)
                    let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
                    defer { mini.closeInPage(focusBack: false, animated: false) }
                    let before = manager.allTabs, here = tab.url
                    try await select("#words", in: webView)
                    try choose("searchSelection:", from: [searchItem()], in: webView)
                    #expect(await until { manager.allTabs.count > before.count || tab.url != here })
                    let made = manager.allTabs.filter { new in !before.contains { $0 === new } }
                    #expect(made.map { $0.url?.query() } == ["q=two%20words"])
                    #expect(made.first?.spaceID == tab.spaceID)
                    #expect(tab.url == here && tab.webView === webView && webView.title == "page")
                    #expect(manager.selectedTab === tab)
                    #expect(mini.tab === tab && mini.isBorrowingPage)
                }
            }
        }
    }

    /// Text selected in a frame, with and without some left selected in the page: the menu names the one it's for.
    @Test(arguments: [("from a frame", false), ("from a frame", true), ("left over", true)])
    func searchingTakesTheTextTheMenuIsFor(words: String, withLeftOver: Bool) async throws {
        try await besideAWindow { browser, _ in
            try await withSearchEngine {
                try await withPage("<p id='words'>left over</p><iframe sandbox='allow-scripts' srcdoc='<p>from a frame</p>'></iframe>") { site in
                    let tab = browser.tabManager.newTab(url: site)
                    let page = try await loaded(tab)
                    #expect(await until { PageFrames.shared.frames(in: page).count == 1 })
                    try await select("p", in: page, frame: try #require(PageFrames.shared.frames(in: page).last))
                    if withLeftOver { try await select("#words", in: page) }
                    let lookUp = NSMenuItem(title: "Look Up “\(words)”", action: nil, keyEquivalent: "")
                    lookUp.identifier = NSUserInterfaceItemIdentifier("WKMenuItemIdentifierLookUp")
                    try choose("searchSelection:", from: [lookUp, searchItem()], in: page)
                    #expect(await until { browser.tabManager.selectedTab !== tab })
                    #expect(browser.tabManager.selectedTab?.url?.query() == "q=" + SearchEngine.encodedWords(words))
                }
            }
        }
    }
}
