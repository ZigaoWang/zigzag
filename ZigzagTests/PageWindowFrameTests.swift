import AppKit
import Testing
import WebKit
@testable import Zigzag

/// The window a page is told it's in (#161): never one of no size, and the page's own place rather than the whole
/// window, so `outerWidth / innerWidth` reads as no zoom beside the sidebar.
@MainActor
struct PageWindowFrameTests {
    @Test func onScreenItsThePagesPlace() {
        let page = NSRect(x: 356.4, y: 120, width: 1040, height: 805)
        let frame = PageWindowFrame.frame(pageOnScreen: page, pageSize: page.size, hostWindowFrame: NSRect(x: 100, y: 100, width: 1280, height: 900))
        #expect(frame == page.integral)
        #expect(frame.width >= 1040)
    }

    @Test func outOfAWindowItsThePagesSizeAtTheWindow() {
        let frame = PageWindowFrame.frame(pageOnScreen: nil, pageSize: NSSize(width: 1040, height: 805), hostWindowFrame: NSRect(x: 100, y: 50, width: 1280, height: 900))
        #expect(frame == NSRect(x: 100, y: 50, width: 1040, height: 805))
    }

    @Test func withNoWindowAtAllStillThePagesSize() {
        let frame = PageWindowFrame.frame(pageOnScreen: nil, pageSize: NSSize(width: 800, height: 600), hostWindowFrame: nil)
        #expect(frame == NSRect(x: 0, y: 0, width: 800, height: 600))
    }

    @Test func anEmptyRectOnScreenFallsBackToTheSize() {
        let frame = PageWindowFrame.frame(pageOnScreen: .zero, pageSize: NSSize(width: 800, height: 600), hostWindowFrame: nil)
        #expect(frame.size == NSSize(width: 800, height: 600))
    }

    @Test func aWebViewInAWindowGetsItsRectOnScreen() {
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 900, height: 700), styleMask: [.titled], backing: .buffered, defer: true)
        let webView = WKWebView(frame: NSRect(x: 240, y: 0, width: 660, height: 650))
        window.contentView?.addSubview(webView)
        let frame = PageWindowFrame.frame(of: webView, hostWindow: window)
        #expect(frame.size == NSSize(width: 660, height: 650))
        #expect(frame.minX == window.frame.minX + 240)
    }

    /// WebKit only asks a delegate that answers to its exact name.
    @Test func tabsAndPopupsAnswerWebKit() {
        let selector = NSSelectorFromString("_webView:getWindowFrameWithCompletionHandler:")
        #expect(Tab.instancesRespond(to: selector))
        #expect(PopupWindowController.instancesRespond(to: selector))
    }

    /// Sheets' own reading of it, on a Safari before 26.4: the window against the page, snapped to a zoom level,
    /// times the pixel ratio. A window 0 wide snapped to a quarter; the page's place reads as no zoom.
    @Test func sheetsReadsNoZoom() {
        let levels = [0.25, 1 / 3.0, 0.5, 0.6659, 0.75, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4, 5]
        func snapped(_ ratio: Double) -> Double { levels.min { abs($0 - ratio) < abs($1 - ratio) }! }
        let innerWidth = 1040.0
        #expect(snapped(0 / innerWidth) == 0.25)
        let frame = PageWindowFrame.frame(pageOnScreen: NSRect(x: 356, y: 65, width: 1040, height: 805), pageSize: .zero, hostWindowFrame: nil)
        #expect(snapped(frame.width / innerWidth) == 1)
    }
}

/// A pop-up window's page takes the page commands a tab does, and can move into a tab.
@MainActor struct PopupWindowTests {
    private func popup() -> PopupWindowController {
        PopupWindowController.asking(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: nil, opener: nil)
    }

    private func validates(_ popup: PopupWindowController, _ action: Selector, hidden: Bool = false) -> Bool {
        let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
        item.isHidden = hidden
        guard popup.responds(to: action) else { return false }
        return popup.validateMenuItem(item)
    }

    /// Print, Reload, Find, Zoom, Close and the Web Inspector are on with a pop-up in front; nothing beeps.
    @Test func pageCommandsWorkInAPopup() {
        let popup = popup()
        defer { popup.discardHeldPage() }
        let on: [Selector] = [
            #selector(BrowserWindowController.reloadPage(_:)), #selector(BrowserWindowController.reloadPageFromOrigin(_:)),
            #selector(BrowserWindowController.showFindBar(_:)), #selector(BrowserWindowController.useSelectionForFind(_:)),
            #selector(BrowserWindowController.zoomIn(_:)), #selector(BrowserWindowController.zoomOut(_:)),
            #selector(BrowserWindowController.actualSize(_:)), #selector(BrowserWindowController.closeTab(_:)),
            #selector(BrowserWindowController.showWebInspector(_:)), #selector(BrowserWindowController.showJavaScriptConsole(_:)),
            #selector(BrowserWindowController.inspectElement(_:)),
        ]
        for action in on { #expect(validates(popup, action), "\(action)") }
        #expect(popup.responds(to: #selector(BrowserWindowController.printPage(_:))))
        #expect(popup.responds(to: #selector(BrowserWindowController.copyPageURL(_:))))
    }

    /// What has nothing to act on is off, not beeping: no page behind or ahead, no address yet, no search.
    @Test func commandsWithNothingToDoAreOff() {
        let popup = popup()
        defer { popup.discardHeldPage() }
        #expect(!validates(popup, #selector(BrowserWindowController.goBack(_:))))
        #expect(!validates(popup, #selector(BrowserWindowController.goForward(_:))))
        #expect(!validates(popup, #selector(BrowserWindowController.copyPageURL(_:))))
        #expect(!validates(popup, #selector(BrowserWindowController.findNextMatch(_:))))
    }

    /// ⌘O is Open in New Tab while a pop-up is in front, as it's Open in for Zigzag Mini.
    @Test func openFileBecomesOpenInNewTab() {
        let popup = popup()
        defer { popup.discardHeldPage() }
        let item = NSMenuItem(title: BrowserWindowController.openFileTitle, action: #selector(BrowserWindowController.openDocument(_:)), keyEquivalent: "o")
        #expect(!popup.validateMenuItem(item))
        #expect(item.title == PopupWindowController.openInTabTitle)
    }

    /// Only a web or file address moves into a tab: a blank page or an extension's own has nothing to load there.
    @Test func whatMovesIntoATab() {
        #expect(PopupWindowController.movableURL(URL(string: "https://secure9.store.apple.com/print/invoice")) != nil)
        #expect(PopupWindowController.movableURL(URL(string: "http://localhost:8080/a")) != nil)
        #expect(PopupWindowController.movableURL(URL(string: "about:blank")) == nil)
        #expect(PopupWindowController.movableURL(URL(string: "data:text/html,hi")) == nil)
        #expect(PopupWindowController.movableURL(URL(string: "webkit-extension://abc/popup.html")) == nil)
        #expect(PopupWindowController.movableURL(nil) == nil)
    }

    /// A pop-up's page opens in a space of its own profile, keeping its sign-in: the opener's when it's on that
    /// profile, else one of the profile's, else a new one on it. Never the current space of another profile.
    @Test func openInNewTabStaysInThePagesProfile() {
        let library = Library.shared
        let before = library.snapshot
        defer { library.restore(before) }
        let home = library.spaces[0].id
        let manager = TabManager(spaceID: home)
        defer { manager.invalidate() }
        let homeProfile = library.profileID(ofSpace: home)
        // The opener's space, on the page's profile.
        #expect(PopupWindowController.space(for: homeProfile, opener: home, manager: manager) == home)
        // Another profile with a space: that space, not the one you're in.
        let other = library.addProfile(name: "Popup tab Work"), bare = library.addProfile(name: "Popup tab Bare")
        defer {
            library.removeProfile(other.id); library.finishedRemovingProfile(other.id)
            library.removeProfile(bare.id); library.finishedRemovingProfile(bare.id)
        }
        let work = library.addSpace(name: "Work", profile: other.id)
        #expect(PopupWindowController.space(for: other.id, opener: home, manager: manager) == work.id)
        #expect(PopupWindowController.space(for: other.id, opener: nil, manager: manager) == work.id)
        // A profile with no space gets one of its own.
        let made = PopupWindowController.space(for: bare.id, opener: home, manager: manager)
        #expect(made != home && made != work.id)
        #expect(library.profileID(ofSpace: made) == bare.id)
    }

    /// ⇧⌘C copies only a web or file address, as the strip's Copy Link does.
    @Test func copyLinkIsForWebAddressesOnly() {
        let popup = popup()
        defer { popup.discardHeldPage() }
        let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.copyPageURL(_:)), keyEquivalent: "c")
        #expect(!popup.validateMenuItem(item))
        #expect(!popup.canOpenInTab)
    }

    /// Open in New Tab with no address leaves the pop-up as it is: a sign-in is never moved by accident.
    @Test func openInTabWithNoAddressStays() {
        let popup = popup()
        defer { popup.discardHeldPage() }
        popup.openInTab()
        #expect(!popup.isClosed)
    }

    // MARK: Zoom (#1057)

    private func show(_ page: URL, in popup: PopupWindowController) async throws {
        let title = UUID().uuidString
        popup.webView.loadHTMLString("<title>\(title)</title>", baseURL: page)
        for _ in 0..<250 where popup.webView.title != title || popup.webView.isLoading { try await Task.sleep(for: .milliseconds(20)) }
        try #require(popup.webView.title == title)
    }

    /// Each site in a pop-up shows at its kept zoom, else the default, and ⌘+ goes on from there.
    @Test func aPopUpShowsEachSiteAtItsZoom() async throws {
        let kept = try #require(URL(string: "https://popup-zoom-kept.example/")), other = try #require(URL(string: "https://popup-zoom-other.example/"))
        ZoomLevels.set(1.5, for: kept)
        defer { ZoomLevels.forget(host: "popup-zoom-kept.example") }
        let popup = popup()
        defer { popup.close() }
        #expect(popup.revealHeldPage())
        try await show(kept, in: popup)
        #expect(popup.webView.pageZoom == 1.5)
        popup.zoomIn(nil)
        #expect(ZoomLevels.zoom(for: kept) == 1.75)
        try await show(other, in: popup)
        #expect(popup.webView.pageZoom == ZoomLevels.defaultZoom)
    }

    /// A page with no site, like an extension's own, isn't left at the zoom of the site the window showed before it.
    @Test func aPageWithNoSiteHasItsOwnZoomBackInAPopUp() async throws {
        let kept = try #require(URL(string: "https://popup-zoom-kept.example/")), blank = try #require(URL(string: "about:blank"))
        ZoomLevels.set(1.5, for: kept)
        defer { ZoomLevels.forget(host: "popup-zoom-kept.example") }
        let popup = popup()
        defer { popup.close() }
        #expect(popup.revealHeldPage())
        for zoom: CGFloat in [1, 1.25] {
            try await show(blank, in: popup)
            popup.webView.pageZoom = zoom
            try await show(kept, in: popup)
            #expect(popup.webView.pageZoom == 1.5)
            try await show(blank, in: popup)
            #expect(popup.webView.pageZoom == zoom)
        }
    }

    /// In a private pop-up a zoom you choose isn't kept for the site: it lasts while the page stays on it.
    @Test func aPrivatePopUpKeepsYourZoomWhileOnTheSite() async throws {
        let kept = try #require(URL(string: "https://popup-zoom-private.example/")), other = try #require(URL(string: "https://popup-zoom-other.example/"))
        ZoomLevels.set(1.5, for: kept)
        defer { ZoomLevels.forget(host: "popup-zoom-private.example") }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        let popup = PopupWindowController.asking(configuration: configuration, features: WKWindowFeatures(), parent: nil, opener: nil)
        defer { popup.close() }
        #expect(popup.revealHeldPage())
        try await show(kept, in: popup)
        #expect(popup.webView.pageZoom == 1.5)
        popup.zoomIn(nil)
        try await show(kept.appendingPathComponent("next"), in: popup)
        #expect(popup.webView.pageZoom == 1.75)
        #expect(ZoomLevels.zoom(for: kept) == 1.5)
        try await show(other, in: popup)
        #expect(popup.webView.pageZoom == ZoomLevels.defaultZoom)
    }
}

/// A sign-in pop-up opens where you can see it: over a window kept on top (Zigzag Mini often is) and over a full-screen
/// app's Space, never behind its page.
@MainActor struct PopupOverParentTests {
    private func parent(keptOnTop: Bool, overFullScreen: Bool = false) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        if overFullScreen { window.collectionBehavior.insert(.fullScreenAuxiliary) }
        if keptOnTop { KeepOnTop.set(true, for: window) }
        return window
    }

    @Test func aPopupFromAWindowKeptOnTopIsKeptOnTop() throws {
        let owner = parent(keptOnTop: true)
        defer { KeepOnTop.set(false, for: owner) }
        let popup = PopupWindowController.asking(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: owner, opener: nil)
        defer { popup.discardHeldPage() }
        let window = try #require(popup.window)
        #expect(KeepOnTop.isOn(window))
    }

    @Test func aPopupFromAnOrdinaryWindowIsOrdinary() throws {
        let popup = PopupWindowController.asking(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(), parent: parent(keptOnTop: false), opener: nil)
        defer { popup.discardHeldPage() }
        let window = try #require(popup.window)
        #expect(!KeepOnTop.isOn(window))
        #expect(!window.collectionBehavior.contains(.fullScreenAuxiliary))
    }

    @Test func aPopupFromAWindowOverAFullScreenAppStaysInItsSpace() throws {
        let popup = PopupWindowController.asking(configuration: WKWebViewConfiguration(), features: WKWindowFeatures(),
                                                 parent: parent(keptOnTop: false, overFullScreen: true), opener: nil)
        defer { popup.discardHeldPage() }
        let window = try #require(popup.window)
        #expect(window.collectionBehavior.contains(.fullScreenAuxiliary))
    }
}

/// Where browser windows go: whole on the displays there are, unless you left one hanging off an edge yourself.
@MainActor @Suite(.serialized) struct WindowPlaceTests {
    // Each display's frame and, under its menu bar, its usable area.
    private let big = (frame: NSRect(x: 0, y: 0, width: 2560, height: 1440), area: NSRect(x: 0, y: 0, width: 2560, height: 1415))
    private let laptop = (frame: NSRect(x: 0, y: 0, width: 1512, height: 982), area: NSRect(x: 0, y: 0, width: 1512, height: 944))
    private let right = (frame: NSRect(x: 1512, y: 0, width: 1920, height: 1080), area: NSRect(x: 1512, y: 0, width: 1920, height: 1055))

    @Test func aWindowSavedOnABiggerDisplayIsWholeOnThisOne() {
        func restored(_ frame: NSRect) -> NSRect? { WindowPlace.restored(frame, savedOn: [big.frame], now: [laptop]) }
        // Off the right and the top: moved in, as big as it was.
        #expect(restored(NSRect(x: 1000, y: 500, width: 1200, height: 800)) == NSRect(x: 312, y: 144, width: 1200, height: 800))
        // A sliver of it would have shown.
        #expect(restored(NSRect(x: 1500, y: 100, width: 900, height: 700)) == NSRect(x: 612, y: 100, width: 900, height: 700))
        // Bigger than the display: as big as that.
        #expect(restored(big.area) == laptop.area)
        // Whole here too: where it was.
        #expect(restored(NSRect(x: 100, y: 80, width: 1200, height: 800)) == NSRect(x: 100, y: 80, width: 1200, height: 800))
        // None of it shows: the usual place instead.
        #expect(restored(NSRect(x: 1600, y: 100, width: 900, height: 700)) == nil)
    }

    @Test func aWindowOnTheSameDisplaysStaysWhereYouLeftIt() {
        // Hanging off the bottom right.
        let hanging = NSRect(x: 1000, y: -300, width: 1200, height: 800)
        #expect(WindowPlace.restored(hanging, savedOn: [laptop.frame], now: [laptop]) == hanging)
        // Another display plugged in, or gone, that it wasn't on.
        #expect(WindowPlace.restored(hanging, savedOn: [laptop.frame], now: [laptop, right]) == hanging)
        // Across two displays, and then with one of them gone.
        let across = NSRect(x: 1000, y: 100, width: 1000, height: 700)
        #expect(WindowPlace.restored(across, savedOn: [laptop.frame, right.frame], now: [laptop, right]) == across)
        #expect(WindowPlace.restored(across, savedOn: [laptop.frame, right.frame], now: [laptop]) == NSRect(x: 512, y: 100, width: 1000, height: 700))
        // A session from before the displays were saved.
        #expect(WindowPlace.restored(hanging, savedOn: nil, now: [laptop]) == hanging)
    }

    /// A window mostly off the right of the display the tests run on.
    private func mostlyOff(_ size: NSSize) throws -> NSRect {
        let area = try #require(NSScreen.screens.first).visibleFrame
        return NSRect(x: area.maxX - 40, y: area.minY.rounded(.up), width: min(size.width, area.width), height: min(size.height, area.height).rounded(.down))
    }

    /// The whole way through a session file, onto the display the tests run on.
    @Test func aSessionFromABiggerDisplayComesBackWhole() throws {
        let off = try mostlyOff(NSSize(width: 1000, height: 700))
        let away = NSRect(origin: NSPoint(x: 90000, y: 90000), size: off.size)
        let space = Library.shared.spaces[0].id
        let states = [off, away, away].map { frame in
            let tab = SessionState.TabState(id: UUID(), url: nil, title: "Kept", lastActivated: Date(), createdAt: Date())
            return SessionState.WindowState(frame: WindowPlace.numbers(frame), displays: [[0, 0, 99999, 99999]], sidebarVisible: true, sidebarWidth: 240,
                                            currentSpaceID: space, spaces: [SessionState.SpaceTabs(spaceID: space, tabs: [tab], selectedTabID: tab.id)],
                                            bookmarkTabs: [])
        }
        let folder = try FileManager.default.scratchFolder("WindowPlace")
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("Session.json")
        try #require(JSONStore.encode(SessionState(windows: states))).write(to: file)

        let windows = WindowManager.shared
        let before = Set(windows.controllers.map(ObjectIdentifier.init))
        windows.reopenLastSession(kept: file, keptTabStates: folder.appendingPathComponent("Kept"), tabStates: folder.appendingPathComponent("TabState"))
        let made = windows.controllers.filter { !before.contains(ObjectIdentifier($0)) }
        defer {
            made.forEach { $0.window?.close() }
            windows.forgetClosedForTesting()
        }
        let frames = made.compactMap { $0.window?.frame }
        try #require(frames.count == 3)
        for frame in frames { #expect(WindowPlace.isWhole(frame, in: WindowPlace.areas), "\(frame)") }
        #expect(frames[0].size == off.size)
        // Two from a display that's gone: not one exactly over the other.
        #expect(frames[1].origin != frames[2].origin)
    }

    @Test func aWindowKnowsTheDisplaysItsOn() throws {
        let screen = try #require(NSScreen.screens.first)
        let saved = WindowPlace.displays(showing: screen.visibleFrame.insetBy(dx: 20, dy: 20))
        #expect(saved == [WindowPlace.numbers(screen.frame)])
        #expect(WindowPlace.restored(WindowPlace.numbers(screen.visibleFrame), savedOn: saved) == screen.visibleFrame)
    }

    @Test func aNewWindowIsAStepOnAndStartsAgainWhereThereIsNoRoom() {
        func next(_ frame: NSRect, in areas: [NSRect]? = nil) -> NSRect { WindowPlace.next(after: frame, in: areas ?? [laptop.area]) }
        #expect(next(NSRect(x: 100, y: 100, width: 1200, height: 800)) == NSRect(x: 124, y: 76, width: 1200, height: 800))
        // No room to the right: at the left edge.
        #expect(next(NSRect(x: 300, y: 200, width: 1200, height: 700)) == NSRect(x: 0, y: 176, width: 1200, height: 700))
        // None below: at the top.
        #expect(next(NSRect(x: 100, y: 10, width: 1200, height: 700)) == NSRect(x: 124, y: 244, width: 1200, height: 700))
        #expect(next(NSRect(x: 0, y: 0, width: 756, height: 944)) == NSRect(x: 24, y: 0, width: 756, height: 944))
        // The size of the display, or bigger.
        #expect(next(laptop.area) == laptop.area)
        #expect(next(big.area) == laptop.area)
        // Across two displays is in view too.
        #expect(next(NSRect(x: 1000, y: 100, width: 1000, height: 700), in: [laptop.area, right.area]) == NSRect(x: 1024, y: 76, width: 1000, height: 700))
        // However many in a row, each is whole and none is exactly over the one before.
        var frame = NSRect(x: 116, y: 62, width: 1280, height: 820)
        for _ in 0..<60 {
            let after = next(frame)
            #expect(laptop.area.contains(after) && after.origin != frame.origin && after.size == frame.size)
            frame = after
        }
    }

    /// specs/shortcuts.md: ⌘N; specs/tabs.md: a tab dragged out of every window, and Move Tab to New Window.
    @Test func newWindowsOpenWhole() throws {
        let windows = WindowManager.shared, space = Library.shared.spaces[0].id
        let from = windows.newWindow(spaceID: space, showCommandBar: false, placement: .behind)
        windows.debugTarget = from
        var made = [from]
        defer {
            windows.debugTarget = nil
            made.forEach { $0.window?.close() }
            windows.forgetClosedForTesting()
        }
        let area = try #require(NSScreen.screens.first).visibleFrame
        let size = NSSize(width: min(1000, area.width), height: min(700, area.height))
        let corner = NSRect(x: area.maxX - size.width, y: area.minY, width: size.width, height: size.height)
        from.window?.setFrame(corner, display: false)
        let tabs = from.tabManager
        _ = tabs.newTab(url: nil, spaceID: space)
        let new = windows.newWindow(spaceID: space, showCommandBar: false, placement: .behind)
        made.append(new)

        let before = Set(windows.controllers.map(ObjectIdentifier.init))
        from.moveToNewWindow(tabs.newTab(url: nil, spaceID: space, select: false))
        #expect(from.openInNewWindow(.tab(tabs.newTab(url: nil, spaceID: space, select: false).id), at: NSPoint(x: area.maxX - 10, y: area.minY + 10)))
        let moved = windows.controllers.filter { !before.contains(ObjectIdentifier($0)) }
        made += moved
        #expect(moved.count == 2)
        for controller in [new] + moved {
            let frame = try #require(controller.window?.frame)
            #expect(WindowPlace.isWhole(frame, in: WindowPlace.areas), "\(frame)")
        }
    }

    /// Zigzag Mini too, through an update's restart.
    @Test func aMiniFromABiggerDisplayComesBackWhole() throws {
        let off = try mostlyOff(NSSize(width: 500, height: 600))
        let url = try #require(URL(string: "http://127.0.0.1:9/mini"))
        let mini = MiniWindowController.reopen(UpdateRelaunch.Mini(url: url, title: "Mini", spaceID: Library.shared.spaces[0].id, frame: WindowPlace.numbers(off),
                                                                   displays: [[0, 0, 99999, 99999]], keepOnTop: false, interactionState: nil))
        defer { mini.window?.close() }
        let frame = try #require(mini.window?.frame)
        #expect(WindowPlace.isWhole(frame, in: WindowPlace.areas) && frame.size == off.size, "\(frame)")
    }
}
