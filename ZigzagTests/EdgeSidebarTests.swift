import AppKit
import Testing
import WebKit
@testable import Zigzag

/// The sidebar at the screen's edge (#363): where the edge opens, what it leaves to macOS, and the panel's shape.
@MainActor
struct EdgeSidebarTests {
    let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
    /// Below a 25pt menu bar, no Dock at the bottom.
    let visible = NSRect(x: 0, y: 0, width: 1440, height: 875)
    private var display: EdgeSidebarLayout.Display { .init(frame: screen, visibleFrame: visible) }

    private func opens(_ x: CGFloat, _ y: CGFloat, onRight: Bool = false, screens: [NSRect]? = nil) -> Bool {
        EdgeSidebarLayout.opens(at: NSPoint(x: x, y: y), screen: screen, visible: visible, onRight: onRight,
                                screens: screens ?? [screen])
    }

    @Test func hiddenEdgeSidebarDefersIconRequestsUntilReopened() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let profile = Library.shared.profileID(ofSpace: space)
        for favorite in Library.shared.favorites(in: profile) { Library.shared.removeBookmark(favorite.id) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640))
        defer { controller.window?.close() }
        controller.root.setSidebarForm(.hidden, animated: false)
        controller.root.layoutSubtreeIfNeeded()
        let edge = EdgeSidebar.shared
        EdgeSidebar.debugHoldsOpen = true
        defer { edge.hide(animated: false); EdgeSidebar.debugHoldsOpen = false }
        edge.show(on: display, for: controller)
        edge.hide(animated: false)
        let mirror = try #require(controller.edgeSidebar)
        let url = try #require(URL(string: "http://127.11.1.1:9/edge"))
        var requested = false
        FaviconStore.debugPrefetch = { if $0 == url { requested = true } }
        defer { FaviconStore.debugPrefetch = nil }
        let favorite = Library.shared.addFavorite(url: url, title: "Edge", in: profile)
        mirror.favorites.reload(favorites: [(favorite, [])], selectedID: nil)
        mirror.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        #expect(!requested)
        edge.show(on: display, for: controller)
        for _ in 0..<40 where !requested { try await Task.sleep(for: .milliseconds(50)) }
        #expect(requested)
    }

    @Test func onlyThePointerPushedAgainstTheSidebarsEdgeOpensIt() {
        #expect(opens(0, 400))
        #expect(opens(1, 400))
        // A few points in is a window's edge or a scroll bar, not the screen's edge.
        #expect(!opens(4, 400))
        #expect(!opens(1439, 400))
        #expect(opens(1439, 400, onRight: true))
        #expect(!opens(0, 400, onRight: true))
    }

    @Test func theCornersMenuBarAndBottomDockAreLeftToMacOS() {
        // Hot corners at the top and bottom.
        #expect(!opens(0, 2))
        #expect(!opens(0, EdgeSidebarLayout.cornerReserve - 1))
        #expect(opens(0, EdgeSidebarLayout.cornerReserve + 1))
        // The menu bar is above the visible frame.
        #expect(!opens(0, 880))
        // A Dock at the bottom: below the visible frame doesn't open.
        let docked = NSRect(x: 0, y: 70, width: 1440, height: 805)
        #expect(!EdgeSidebarLayout.opens(at: NSPoint(x: 0, y: 50), screen: screen, visible: docked, onRight: false, screens: [screen]))
        #expect(EdgeSidebarLayout.opens(at: NSPoint(x: 0, y: 400), screen: screen, visible: docked, onRight: false, screens: [screen]))
    }

    @Test func theCardFollowsShorterFloatingSidebar() {
        let bounds = NSRect(x: 0, y: 0, width: 300, height: visible.height), inset = Tokens.Metric.cardInset
        for onRight in [false, true] {
            let full = EdgeSidebarLayout.cardFrame(in: bounds, sidebar: 260, onRight: onRight, short: false)
            #expect(full.minY == inset && full.height == bounds.height - inset * 2)
            #expect(full.minX == (onRight ? bounds.width - inset - 260 : inset))
            let short = EdgeSidebarLayout.cardFrame(in: bounds, sidebar: 260, onRight: onRight, short: true)
            #expect(short == BrowserRootView.sidebarFrame(in: bounds, width: 260, visible: false, revealed: true, onRight: onRight, short: true))
            #expect(short.minX == full.minX)
            #expect(short.minY == round(bounds.height / 6) && short.maxY == bounds.height - round(bounds.height / 6))
            let page = EdgeSidebarLayout.pageFrame(in: bounds, sidebar: 260, inset: inset, onRight: onRight, short: true)
            #expect(page.minY == short.minY && page.height == short.height)
        }
    }

    @Test func anEdgeSharedWithAnotherDisplayIsAWayAcross() {
        let beside = NSRect(x: -1920, y: 0, width: 1920, height: 1080)
        #expect(!opens(0, 400, screens: [screen, beside]))
        // Level with the other display only partway: below it, the edge is the screen's own.
        let short = NSRect(x: -1280, y: 500, width: 1280, height: 400)
        #expect(!opens(0, 600, screens: [screen, short]))
        #expect(opens(0, 300, screens: [screen, short]))
        // A display on the other side leaves this edge alone.
        let right = NSRect(x: 1440, y: 0, width: 1920, height: 1080)
        #expect(opens(0, 400, screens: [screen, right]))
        #expect(!opens(1439, 400, onRight: true, screens: [screen, right]))
    }

    @Test func theDockAndStageManagerKeepTheirSide() {
        #expect(EdgeSidebarLayout.sideIsFree(onRight: false, dockSide: "bottom", stageManager: false))
        #expect(!EdgeSidebarLayout.sideIsFree(onRight: false, dockSide: "left", stageManager: false))
        #expect(!EdgeSidebarLayout.sideIsFree(onRight: true, dockSide: "right", stageManager: false))
        // Stage Manager's strip is on the left, or on the right when the Dock is on the left.
        #expect(!EdgeSidebarLayout.sideIsFree(onRight: false, dockSide: "bottom", stageManager: true))
        #expect(EdgeSidebarLayout.sideIsFree(onRight: true, dockSide: "bottom", stageManager: true))
        #expect(!EdgeSidebarLayout.sideIsFree(onRight: true, dockSide: "left", stageManager: true))
    }

    @Test func itComesOutOnlyOverAnotherAppWithNoButtonDown() {
        #expect(EdgeSidebarLayout.canShow(front: .anotherApp, buttonsPressed: false))
        #expect(!EdgeSidebarLayout.canShow(front: .zigzag, buttonsPressed: false))
        // A drag or a window's edge being pulled.
        #expect(!EdgeSidebarLayout.canShow(front: .anotherApp, buttonsPressed: true))
    }

    /// A hidden, minimized or elsewhere window does not count as one on this display. Off, it remains the fallback.
    @Test func onlyAWindowVisiblyHereCountsAsOnTheActiveScreen() {
        #expect(EdgeSidebarLayout.isOnActiveScreen(windowIsVisible: true, windowIsOnActiveSpace: true,
                                                   windowFrame: screen, screen: screen))
        #expect(!EdgeSidebarLayout.isOnActiveScreen(windowIsVisible: false, windowIsOnActiveSpace: true,
                                                    windowFrame: screen, screen: screen))
        #expect(!EdgeSidebarLayout.isOnActiveScreen(windowIsVisible: true, windowIsOnActiveSpace: false,
                                                    windowFrame: screen, screen: screen))
    }

    /// AeroSpace parks windows on an off-screen display, and OmniWM pushes them just past the right edge. AppKit still
    /// calls both visible and on the active Space, so the window must also have enough of itself on the display.
    @Test func aBrowserParkedOnAnOffscreenDisplayDoesNotCountAsHere() {
        let parked = NSRect(x: 1440, y: -900, width: 1440, height: 900)
        let omniWM = NSRect(x: 1439, y: 8, width: 1424, height: 854)
        for frame in [parked, omniWM] {
            #expect(!EdgeSidebarLayout.isOnActiveScreen(windowIsVisible: true, windowIsOnActiveSpace: true,
                                                        windowFrame: frame, screen: screen))
        }
        #expect(EdgeSidebarLayout.isOnActiveScreen(windowIsVisible: true, windowIsOnActiveSpace: true,
                                                   windowFrame: visible, screen: screen))
    }

    /// A window spanning two displays counts on both; a sliver of either dimension does not.
    @Test func aWindowCountsOnEachDisplayItHasEnoughVisibleAreaOn() {
        let beside = NSRect(x: -1920, y: 0, width: 1920, height: 900)
        let spanning = NSRect(x: -1000, y: 100, width: 1440, height: 700)
        for display in [screen, beside] {
            #expect(EdgeSidebarLayout.isOnActiveScreen(windowIsVisible: true, windowIsOnActiveSpace: true,
                                                       windowFrame: spanning, screen: display))
        }
        let extent = EdgeSidebarLayout.minimumVisibleExtent
        let enoughWidth = NSRect(x: screen.minX - 1000 + extent, y: 100, width: 1000, height: 700)
        #expect(EdgeSidebarLayout.isOnActiveScreen(windowIsVisible: true, windowIsOnActiveSpace: true,
                                                   windowFrame: enoughWidth, screen: screen))
        #expect(!EdgeSidebarLayout.isOnActiveScreen(windowIsVisible: true, windowIsOnActiveSpace: true,
                                                    windowFrame: enoughWidth.offsetBy(dx: -1, dy: 0), screen: screen))
        let enoughHeight = NSRect(x: 100, y: screen.minY - 700 + extent, width: 1000, height: 700)
        #expect(EdgeSidebarLayout.isOnActiveScreen(windowIsVisible: true, windowIsOnActiveSpace: true,
                                                   windowFrame: enoughHeight, screen: screen))
        #expect(!EdgeSidebarLayout.isOnActiveScreen(windowIsVisible: true, windowIsOnActiveSpace: true,
                                                    windowFrame: enoughHeight.offsetBy(dx: 0, dy: -1), screen: screen))
    }

    /// A Mini or an installed app in front has no sidebar of its own, so the edge works over it as over another app (#613).
    @Test func itComesOutOverAMiniOrAnInstalledApp() {
        #expect(EdgeSidebarLayout.canShow(front: .miniOrInstalledApp, buttonsPressed: false))
        #expect(!EdgeSidebarLayout.canShow(front: .miniOrInstalledApp, buttonsPressed: true))
        // Another app in front, whatever window of Zigzag's was last key.
        #expect(EdgeSidebar.front(appIsActive: false, window: nil) == .anotherApp)
        // Zigzag in front on a window that is neither, like a browser window, keeps the edge still.
        let plain = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered, defer: true)
        #expect(EdgeSidebar.front(appIsActive: true, window: plain) == .zigzag)
        #expect(EdgeSidebar.front(appIsActive: true, window: nil) == .zigzag)
    }

    @Test func thePanelRunsDownTheScreensEdgeAndStaysWhileThePointerIsOnIt() {
        let left = EdgeSidebarLayout.frame(in: visible, width: 248, onRight: false)
        let right = EdgeSidebarLayout.frame(in: visible, width: 248, onRight: true)
        #expect(left == NSRect(x: 0, y: 0, width: 248, height: 875))
        #expect(right == NSRect(x: 1192, y: 0, width: 248, height: 875))
        #expect(EdgeSidebarLayout.frame(in: visible, width: 4000, onRight: true) == visible)
        #expect(EdgeSidebarLayout.keeps(at: NSPoint(x: 250, y: 400), panel: left))
        #expect(!EdgeSidebarLayout.keeps(at: NSPoint(x: 300, y: 400), panel: left))
    }

    @Test func theSwitchIsOffUntilTurnedOn() {
        let saved = UserDefaults.standard.object(forKey: EdgeSidebar.defaultsKey)
        defer { UserDefaults.standard.set(saved, forKey: EdgeSidebar.defaultsKey) }
        UserDefaults.standard.removeObject(forKey: EdgeSidebar.defaultsKey)
        #expect(!EdgeSidebar.isOn)
    }

    @Test func theSpaceOnlySettingIsOffUntilTurnedOn() {
        let saved = UserDefaults.standard.object(forKey: EdgeSidebar.onlyOnItsSpaceKey)
        defer { UserDefaults.standard.set(saved, forKey: EdgeSidebar.onlyOnItsSpaceKey) }
        UserDefaults.standard.removeObject(forKey: EdgeSidebar.onlyOnItsSpaceKey)
        #expect(!EdgeSidebar.isOnlyOnItsSpace)
        #expect(SyncPreferences.keys.contains(EdgeSidebar.onlyOnItsSpaceKey))
        #expect(ZigzagBackup.settingKeys.contains(EdgeSidebar.onlyOnItsSpaceKey))
    }

    /// The last-focused window might be somewhere else. If one is visibly here, it is the one whose sidebar comes out.
    /// This is true whichever way the Space-only setting is.
    @Test func theMostRecentWindowHereComesBeforeTheLastFocusedWindowElsewhere() throws {
        let space = Library.shared.spaces[0].id
        let recentManager = TabManager(spaceID: space)
        let hereManager = TabManager(spaceID: space)
        let elsewhere = BrowserWindowController(tabManager: recentManager,
                                                frame: NSRect(x: screen.maxX + 200, y: 100, width: 600, height: 500))
        let here = BrowserWindowController(tabManager: hereManager,
                                            frame: NSRect(x: 100, y: 100, width: 600, height: 500))
        defer {
            elsewhere.window?.close()
            here.window?.close()
            recentManager.invalidate()
            hereManager.invalidate()
        }
        elsewhere.window?.orderFront(nil)
        here.window?.orderFront(nil)
        try moveOff(elsewhere)
        #expect(elsewhere.window?.isVisible == true && here.window?.isVisible == true)
        #expect(elsewhere.window?.isOnActiveSpace == true && here.window?.isOnActiveSpace == true)
        // Newest first: the elsewhere window wins if the local windows are not preferred.
        let mostRecent: ([BrowserWindowController]) -> BrowserWindowController? = { $0.first }
        for onlyOnItsSpace in [false, true] {
            let chosen = EdgeSidebar.chooseTarget(from: [elsewhere, here], on: display,
                                                  onlyOnItsSpace: onlyOnItsSpace, mostRecent: mostRecent)
            #expect(chosen === here)
        }
    }

    /// With no browser window on this display, the default keeps its old fallback to the last focused window.
    /// The Space-only setting brings out nothing instead.
    @Test func withNoBrowserWindowHereTheDefaultFallsBackAndScopeShowsNothing() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let elsewhere = BrowserWindowController(tabManager: manager,
                                                frame: NSRect(x: screen.maxX + 200, y: 100, width: 600, height: 500))
        defer {
            elsewhere.window?.close()
            manager.invalidate()
        }
        elsewhere.window?.orderFront(nil)
        try moveOff(elsewhere)
        let mostRecent: ([BrowserWindowController]) -> BrowserWindowController? = { $0.first }
        #expect(EdgeSidebar.chooseTarget(from: [elsewhere], on: display, onlyOnItsSpace: false,
                                         mostRecent: mostRecent) === elsewhere)
        #expect(EdgeSidebar.chooseTarget(from: [elsewhere], on: display, onlyOnItsSpace: true,
                                         mostRecent: mostRecent) == nil)
        // A hidden or minimized window is still the default's fallback, but never counts as one visibly here.
        elsewhere.window?.orderOut(nil)
        #expect(elsewhere.window?.isVisible == false)
        #expect(EdgeSidebar.chooseTarget(from: [elsewhere], on: display, onlyOnItsSpace: false,
                                         mostRecent: mostRecent) === elsewhere)
        #expect(EdgeSidebar.chooseTarget(from: [elsewhere], on: display, onlyOnItsSpace: true,
                                         mostRecent: mostRecent) == nil)
    }

    /// Showing the panel for another window drops the last window's mirror instead of leaving it behind.
    @Test func showingForAnotherWindowDiscardsTheOldMirror() throws {
        let (first, _, _, done) = panelWithTabs(["https://example.test/mirror-first"])
        defer { done() }
        #expect(first.edgeSidebar != nil)
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let second = BrowserWindowController(tabManager: manager, frame: NSRect(x: 150, y: 150, width: 800, height: 600))
        defer {
            second.window?.close()
            manager.invalidate()
        }
        EdgeSidebar.shared.show(on: display, for: second)
        #expect(first.edgeSidebar == nil)
        #expect(second.edgeSidebar != nil)
        EdgeSidebar.shared.show(on: display, for: second)
        #expect(second.edgeSidebar != nil)
    }

    /// With the setting on, its browser window leaving the display closes the panel without waiting for another
    /// Space change or for the pointer to leave.
    @Test func theScopedPanelClosesWhenItsBrowserLeavesTheDisplay() async throws {
        let saved = UserDefaults.standard.object(forKey: EdgeSidebar.onlyOnItsSpaceKey)
        defer { UserDefaults.standard.set(saved, forKey: EdgeSidebar.onlyOnItsSpaceKey) }
        UserDefaults.standard.set(false, forKey: EdgeSidebar.onlyOnItsSpaceKey)
        let (controller, _, _, done) = panelWithTabs(["https://example.test/scoped-leave"])
        defer { done() }
        EdgeSidebar.shared.setOnlyOnItsSpace(true)
        let window = try #require(controller.window)
        let (panel, _) = try panelParts()
        window.orderFront(nil)
        #expect(window.isVisible)
        EdgeSidebar.debugPointer = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        EdgeSidebar.debugHoldsOpen = false
        try await Task.sleep(for: .milliseconds(200))
        #expect(EdgeSidebar.shared.isShowing)
        try moveOff(controller)
        #expect(window.isVisible)
        #expect(await until(2) { !EdgeSidebar.shared.isShowing })
    }

    /// Off keeps the default global sidebar: its browser leaving this display is not a reason to close it.
    @Test func theAllSpacesPanelStaysWhenItsBrowserLeavesTheDisplay() async throws {
        let saved = UserDefaults.standard.object(forKey: EdgeSidebar.onlyOnItsSpaceKey)
        defer { UserDefaults.standard.set(saved, forKey: EdgeSidebar.onlyOnItsSpaceKey) }
        UserDefaults.standard.set(false, forKey: EdgeSidebar.onlyOnItsSpaceKey)
        let (controller, _, _, done) = panelWithTabs(["https://example.test/all-spaces-leave"])
        defer { done() }
        let window = try #require(controller.window)
        let (panel, _) = try panelParts()
        window.orderFront(nil)
        #expect(window.isVisible)
        EdgeSidebar.debugPointer = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        EdgeSidebar.debugHoldsOpen = false
        try moveOff(controller)
        try await Task.sleep(for: .milliseconds(300))
        #expect(EdgeSidebar.shared.isShowing)
    }

    @Test func draggingTheSidebarMovesOnlyABrowserWindow() throws {
        let (controller, _, _, done) = panelWithTabs(["https://example.test/drag"])
        defer { done() }
        let (panel, host) = try panelParts()
        let sidebar = try #require(host.container?.sidebar)
        try #require(!panel.dragMovesWindow)
        #expect(controller.window?.dragMovesWindow == true)

        let frame = panel.frame
        let point = sidebar.convert(NSPoint(x: sidebar.bounds.midX, y: 4), to: nil)
        let end = NSPoint(x: point.x + 24, y: point.y - 30)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseDragged, .leftMouseUp] {
            panel.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: type == .leftMouseDown ? point : end,
                                                           modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: panel.windowNumber, context: nil, eventNumber: 1,
                                                           clickCount: 1, pressure: 1)))
            #expect(panel.frame == frame)
        }
    }

    @Test func thePanelTakesTheKeyboardOnlyAsAPanel() {
        let panel = EdgeSidebarPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        #expect(panel.canBecomeKey == ZigzagApplication.panelMayTakeKeyboard)
        #expect(!panel.canBecomeMain)
        // Tests and test copies stay behind: the panel takes the keyboard only once Zigzag is the app in front.
        #expect(ZigzagApplication.panelMayTakeKeyboard(staysBehind: false, isActive: false))
        #expect(!ZigzagApplication.panelMayTakeKeyboard(staysBehind: true, isActive: false))
        #expect(ZigzagApplication.panelMayTakeKeyboard(staysBehind: true, isActive: true))
    }

    @Test func theEdgesSidebarIsAListWithoutTheAddressRow() {
        let sidebar = SidebarView(frame: NSRect(x: 0, y: 0, width: 240, height: 800))
        sidebar.showsAddressRow = false
        #expect(!sidebar.holdsAddress)
        let row: [NSView] = sidebar.addressButtons + [sidebar.address, sidebar.sidebarButton]
        #expect(row.allSatisfy { $0.isHidden })
        // A window's sidebar keeps its row.
        let window = SidebarView(frame: NSRect(x: 0, y: 0, width: 240, height: 800))
        #expect(window.holdsAddress && !window.address.isHidden)
    }

    @Test func itsControlsAnswerHoverWithAnotherAppInFront() {
        let mirror = SidebarView(frame: .zero)
        #expect(!mirror.backButton.tracksHoverWhileInactive)
        mirror.hoversWhileInactive = true
        #expect(mirror.backButton.tracksHoverWhileInactive)
        #expect(!SidebarView(frame: .zero).backButton.tracksHoverWhileInactive)
    }

    /// The part of a tile's × past its corner tells of the pointer leaving with another app in front too.
    @Test(arguments: [false, true])
    func aTilesCloseButtonAnswersHoverWithAnotherAppInFront(_ inPanel: Bool) throws {
        let sidebar = SidebarView(frame: NSRect(x: 0, y: 0, width: 240, height: 800))
        sidebar.hoversWhileInactive = inPanel
        let page = Bookmark(url: URL(string: "https://example.com/")!, title: "Page")
        sidebar.favorites.reload(favorites: [(page, partners: [])], selectedID: nil)
        let tile = try #require(sidebar.favorites.tile(for: page.id) as? FavoriteTile)
        tile.frame = NSRect(x: 0, y: 0, width: 80, height: 48)
        tile.updateTrackingAreas()
        let corner = try #require(tile.trackingAreas.first { $0.rect == tile.closeFrame(forPart: 0) })
        #expect(corner.options.contains(inPanel ? .activeAlways : .activeInActiveApp))
    }

    /// The AI Apps window, shown to watch or parked again, is never the window whose sidebar comes out, nor is a
    /// private one; your windows are.
    @Test func theAIAppsWindowNeverHasTheEdgesSidebar() throws {
        let opened = Headless.openWindow()
        defer { Headless.closeWindow() }
        let profile = try #require(Library.shared.directory.headless)
        defer {
            if Library.shared.removeProfile(profile.id) { Library.shared.finishedRemovingProfile(profile.id) }
        }
        #expect(!EdgeSidebar.comesOut(for: opened))
        Headless.unpark(opened)
        #expect(!EdgeSidebar.comesOut(for: opened))
        Headless.park(opened)
        #expect(!EdgeSidebar.comesOut(for: opened))
        if let yours = WindowManager.shared.controllers.first(where: { !$0.tabManager.isPrivate }) {
            #expect(EdgeSidebar.comesOut(for: yours))
        }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space, isPrivate: true)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 600, height: 400))
        defer { controller.window?.close() }
        #expect(!EdgeSidebar.comesOut(for: controller))
    }

    // MARK: The preview

    /// A window with these tabs, the first selected, and the panel out for it.
    private func panelWithTabs(_ paths: [String]) -> (BrowserWindowController, TabManager, [Tab], () -> Void) {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        let tabs = paths.map { manager.newTab(url: URL(string: $0), spaceID: space) }
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        controller.window?.layoutIfNeeded()
        // Each has been looked at: a page never shown has only a card.
        for tab in tabs { manager.select(tab) }
        manager.select(tabs[0])
        // The pointer isn't on the panel in a test: keep it out, and keep the real mouse's moves out of it.
        EdgeSidebar.debugHoldsOpen = true
        EdgeSidebar.debugPointer = offScreen
        EdgeSidebar.shared.show(on: display, for: controller)
        return (controller, manager, tabs, {
            EdgeSidebar.debugHoldsOpen = false
            EdgeSidebar.debugPointer = nil
            EdgeSidebar.shared.hide(animated: false)
            controller.window?.close()
            manager.invalidate()
            Library.shared.restore(before)
        })
    }

    /// A space's key moved in the panel, dragged or by VoiceOver, moves the space, and one ⌘Z in the window puts it back.
    @Test func aSpacesKeyMovesTheSpaceFromThePanel() async throws {
        let (controller, _, _, done) = panelWithTabs(["https://example.test/first"])
        defer { done() }
        _ = Library.shared.addSpace(name: "Second", color: .sky)
        let before = Library.shared.spaces.map(\.id)
        let bar = try #require(controller.edgeSidebar)
        #expect(await until { bar.dot(for: before[0]) != nil && bar.dot(for: before[1]) != nil })
        let actions = try #require(bar.dot(for: before[0])?.accessibilityCustomActions())
        let right = try #require(actions.first { $0.name == "Move Right" })
        #expect(right.handler?() == true)
        #expect(Library.shared.spaces.map(\.id) == [before[1], before[0]] + before.dropFirst(2))
        controller.sidebarUndo.undo()
        #expect(Library.shared.spaces.map(\.id) == before)
    }

    /// The bars of a drag in the panel, between the spaces' keys and between favorites, are the accent of the space it
    /// shows, given a color after it came out: the panel itself is no space's window.
    @Test func aDragsBarsInThePanelTakeItsSpacesColor() async throws {
        try await panelWithTiles { controller, manager, space in
            for name in ["c", "d"] {
                manager.favoriteTab(manager.newTab(url: URL(string: "https://example.test/bars/\(name)"), spaceID: space), at: 0)
            }
            let second = Library.shared.addSpace(name: "Second", color: .sky).id
            EdgeSidebar.shared.show(on: display, for: controller)
            let mirror = try #require(controller.edgeSidebar)
            #expect(await until { mirror.dot(for: space) != nil && mirror.dot(for: second) != nil })
            mirror.window?.contentView?.layoutSubtreeIfNeeded()
            Library.shared.setHue(0.33, intensity: 0.8, for: space)
            let accent = mirror.cgColor(Brand.Theme.of(Library.shared.space(space)).accent)
            try #require(accent != mirror.cgColor(Brand.Theme.brand.accent))
            /// The bar on show in a view: two points wide, as nothing else there is.
            func bar(in view: NSView?) throws -> ColorView {
                try #require(view?.subviews.first { $0 is ColorView && !$0.isHidden && $0.frame.width == 2 } as? ColorView)
            }
            let last = try #require(mirror.dot(for: second))
            mirror.debugSpaceDrag("begin 0")
            defer { mirror.debugSpaceDrag("cancel") }
            mirror.debugSpaceDrag("move \(last.convert(last.bounds, to: nil).maxX)")
            #expect(try bar(in: last.superview).layer?.backgroundColor == accent)
            let grid = mirror.favorites
            let tile = try #require(grid.tileIDs.first.flatMap(grid.tile(for:)))
            let frame = tile.convert(tile.bounds, to: nil)
            grid.isDropTarget = true
            defer { grid.isDropTarget = false }
            grid.hoverDrop(at: NSPoint(x: frame.maxX + 1, y: frame.midY), carrying: nil)
            #expect(try bar(in: grid).layer?.backgroundColor == accent)
        }
    }

    /// Puts a window well away from the test's display, whatever size the real screen is.
    private func moveOff(_ controller: BrowserWindowController) throws {
        let window = try #require(controller.window as? BrowserWindow)
        // On smaller displays AppKit otherwise clamps the window back onto the test screen.
        let wasParked = window.isParked
        window.isParked = true
        window.setFrame(window.frame.offsetBy(dx: screen.maxX + 20_000 - window.frame.minX, dy: 0), display: false)
        window.isParked = wasParked
        try #require(!window.frame.intersects(screen))
    }

    /// Where a test's pointer is when it isn't anywhere in particular: off every screen.
    private let offScreen = NSPoint(x: -100_000, y: -100_000)

    private func panelParts() throws -> (NSWindow, EdgeSidebarHost) {
        let panel = try #require(NSApp.windows.first { $0.contentView is EdgeSidebarHost })
        return (panel, try #require(panel.contentView as? EdgeSidebarHost))
    }

    /// The page comes out beside the sidebar as its own pill: the sidebar keeps its width and place on screen, and
    /// the page is laid out once, at the pill's size.
    @Test func aPreviewWidensThePanelBesideTheSidebar() throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second"])
        defer { done() }
        let (panel, host) = try panelParts()
        let cardOnScreen = panel.convertToScreen(host.convert(host.cardFrame, to: nil))

        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        let wide = EdgeSidebarLayout.width(sidebar: controller.edgeSidebarWidth, page: true, inset: host.inset, in: visible)
        #expect(panel.frame == EdgeSidebarLayout.frame(in: visible, width: wide, onRight: controller.edgeSidebarOnRight))
        #expect(panel.convertToScreen(host.convert(host.cardFrame, to: nil)) == cardOnScreen)
        let pill = panel.convertToScreen(host.convert(host.pageFrame, to: nil))
        #expect(!host.pageFrame.intersects(host.cardFrame))
        #expect(host.pageFrame.height == host.cardFrame.height)
        #expect(mini.window?.frame == pill)
        #expect(tabs[1].webView?.frame.size == pill.size)
        #expect(mini.isBorrowingPage)
        #expect(tabs[1].host === mini)
        // The row's tab stays in the browser's list.
        #expect(controller.tabManager.tab(with: tabs[1].id) === tabs[1])
    }

    /// Esc in the panel puts the page away and leaves the sidebar out.
    @Test func escPutsThePageAwayFirst() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second"])
        defer { done() }
        let (panel, host) = try panelParts()
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        #expect(EdgeSidebar.shared.dismissPreview())
        #expect(EdgeSidebar.shared.isShowing)
        #expect(EdgeSidebar.shared.pagePreview == nil)
        // Once its fold is done, the page is the browser's again.
        #expect(await until(3) { tabs[1].host === controller })
        #expect(panel.frame.width == host.cardWidth + host.inset)
    }

    /// The panel keeps its width until the page has folded back behind the sidebar.
    @Test func thePanelStaysWideWhileThePageFoldsBack() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second"])
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false; done() }
        let (panel, host) = try panelParts()
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let wide = panel.frame.width
        #expect(wide > host.cardWidth + host.inset)
        #expect(EdgeSidebar.shared.dismissPreview())
        var looks = 0
        for _ in 0..<200 where host.pageShowing {
            looks += 1
            #expect(panel.frame.width == wide)
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(looks > 5, "the fold took \(looks) looks")
        #expect(panel.frame.width == host.cardWidth + host.inset)
    }

    /// A click on a row brings the window forward with that tab, as it did before the preview: the panel and its page
    /// go, and the page that was beside the panel is back in the window's card.
    @Test func clickingAPreviewedRowShowsItsPageInTheWindow() throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        #expect(EdgeSidebar.shared.pagePreview?.tab === tabs[1])

        controller.listSelect(tabs[1])
        EdgeSidebar.shared.hide(animated: false)
        #expect(!EdgeSidebar.shared.isShowing)
        #expect(EdgeSidebar.shared.pagePreview == nil)
        #expect(manager.selectedTab === tabs[1])
        #expect(tabs[1].host === controller)
        #expect(controller.root.card.webView === tabs[1].webView)
        // The page is on screen in the window, not left out of the card.
        #expect(tabs[1].webView?.window === controller.window)
        #expect(MiniWindowController.all.allSatisfy { $0.tab !== tabs[1] })
    }

    /// Zigzag's own pages are pages: resting on a row of Settings, History or Archive brings it out beside the panel
    /// like any other, Settings with its own view, and a click still opens it in the window.
    @Test func zigzagsOwnPagesPreviewLikeAnyPage() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["zigzag://settings", "zigzag://history",
                                                               "zigzag://archive", "https://example.test/first"])
        defer { done() }
        #expect(EdgeLensPolicy.previews(url: SettingsPage.url))
        #expect(EdgeLensPolicy.previews(url: HistoryPage.url))
        #expect(EdgeLensPolicy.previews(url: ArchivePage.url))
        #expect(await until { tabs[0].settingsView != nil })
        EdgeSidebar.shared.hover(tabs[0], in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.tab === tabs[0] })
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(tabs[0].settingsView?.window === mini.window)
        // Folded back, Settings is in its window's tab again.
        #expect(EdgeSidebar.shared.dismissPreview())
        #expect(await until(3) { tabs[0].host === controller })
        #expect(tabs[0].settingsView?.window === controller.window)

        tabs[1].ensureWebView()
        EdgeSidebar.shared.hover(tabs[1], in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.tab === tabs[1] })
        #expect(tabs[1].webView?.window === EdgeSidebar.shared.pagePreview?.window)

        controller.listSelect(tabs[1])
        #expect(!EdgeSidebar.shared.isShowing)
        #expect(manager.selectedTab === tabs[1])
    }

    /// A split's or a tile group's parts are pages of their own: the row reports the page under the pointer, and
    /// only when the pointer moves to another part.
    @Test func aMultiPageRowReportsThePartUnderThePointer() throws {
        let space = Library.shared.spaces[0].id
        let left = Tab(url: URL(string: "https://example.com/left")!, title: "Left", spaceID: space)
        let right = Tab(url: URL(string: "https://example.com/right")!, title: "Right", spaceID: space)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 200), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let row = TabRowView(frame: NSRect(x: 0, y: 0, width: 240, height: Tokens.Sidebar.rowHeight))
        window.contentView?.addSubview(row)
        row.configure(tab: left)
        row.configure(parts: [TabRowView.Part(page: right)])
        #expect(row.isSplit)

        var reported: [Tab?] = []
        row.onHoverPart = { reported.append($0) }
        func move(to x: CGFloat) throws {
            let event = try #require(NSEvent.mouseEvent(with: .mouseMoved, location: NSPoint(x: x, y: row.bounds.midY),
                                                        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                        context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
            row.mouseMoved(with: event)
        }
        try move(to: 60)
        try move(to: 100)
        try move(to: 180)
        #expect(reported.count == 2)
        #expect(reported[0] === left)
        #expect(reported[1] === right)
    }

    /// A pinned split row's hover subject is the part under the pointer: an open part's tab, or an unloaded part's
    /// saved page. A tab riding beside the pin doesn't inherit the pin's bookmark.
    @Test func aPinnedSplitRowReportsThePartUnderThePointer() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let left = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/left")!, title: "Left", to: space))
        let right = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/right")!, title: "Right", to: space))
        let liveLeft = Tab(url: URL(string: "https://example.com/left")!, title: "Left", spaceID: space)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 200), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let row = TabRowView(frame: NSRect(x: 0, y: 0, width: 240, height: Tokens.Sidebar.rowHeight))
        window.contentView?.addSubview(row)
        row.pinnedBookmarkID = left.id
        row.configure(tab: liveLeft)
        row.configure(parts: [TabRowView.Part(page: nil, name: right.title, icon: right.displayIcon, bookmarkID: right.id)])
        let y = row.bounds.midY
        let own = row.hoverSubject(at: NSPoint(x: 60, y: y))
        #expect(own.tab === liveLeft && own.bookmark == nil)
        let other = row.hoverSubject(at: NSPoint(x: 180, y: y))
        #expect(other.tab == nil && other.bookmark?.id == right.id)

        let beside = Tab(url: URL(string: "https://example.com/beside")!, title: "Beside", spaceID: space)
        row.configure(parts: [TabRowView.Part(page: beside)])
        let tabPart = row.hoverSubject(at: NSPoint(x: 180, y: y))
        #expect(tabPart.tab === beside && tabPart.bookmark == nil)
    }

    /// A split or group tile's parts are pages of their own too: the tile reports the page under the pointer, and
    /// only when the pointer moves to another part.
    @Test func aMultiPageTileReportsThePartUnderThePointer() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let left = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/left")!, title: "Left", to: space))
        let right = try #require(Library.shared.addBookmark(url: URL(string: "https://example.com/right")!, title: "Right", to: space))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: [.borderless],
                              backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let tile = FavoriteTile(bookmark: left, partners: [right])
        tile.frame = NSRect(x: 0, y: 0, width: 160, height: 60)
        window.contentView?.addSubview(tile)

        var reported: [UUID?] = []
        tile.onHoverPart = { reported.append($0?.id) }
        func move(to x: CGFloat) throws {
            let event = try #require(NSEvent.mouseEvent(with: .mouseMoved, location: NSPoint(x: x, y: tile.bounds.midY),
                                                        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                        context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
            tile.mouseMoved(with: event)
        }
        try move(to: 20)
        try move(to: 60)
        try move(to: 140)
        #expect(reported == [left.id, right.id])
    }

    /// The panel out with pinned tiles on, and `body` given the window and its manager.
    private func panelWithTiles(_ body: (BrowserWindowController, TabManager, UUID) async throws -> Void) async throws {
        let saved = UserDefaults.standard.object(forKey: SidebarView.pinnedTilesKey)
        defer { UserDefaults.standard.set(saved, forKey: SidebarView.pinnedTilesKey) }
        SidebarView.pinnedTabsAsTiles = true
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.layoutIfNeeded()
        EdgeSidebar.debugHoldsOpen = true
        EdgeSidebar.debugPointer = offScreen
        defer { EdgeSidebar.debugHoldsOpen = false; EdgeSidebar.debugPointer = nil; EdgeSidebar.shared.hide(animated: false) }
        try await body(controller, manager, space)
    }

    /// A tile in the panel, on screen.
    private func tileOnScreen(_ id: UUID, in grid: FavoritesView?) throws -> NSRect {
        let tile = try #require(grid?.tile(for: id))
        let window = try #require(tile.window)
        #expect(EdgeSidebar.shared.isPanel(window))
        window.contentView?.layoutSubtreeIfNeeded()
        let frame = window.convertToScreen(tile.convert(tile.bounds, to: nil))
        try #require(frame.width > 0)
        return frame
    }

    /// Resting on a pinned tile brings its page out, as resting on its row would; each part of a split tile brings
    /// out its own page.
    @Test func aPinnedTileBringsOutItsPage() async throws {
        try await panelWithTiles { controller, manager, space in
            let marks = try ["A", "B"].map { title in
                try #require(Library.shared.addBookmark(url: URL(string: "https://example.test/tiles/\(title)")!, title: title, to: space))
            }
            for mark in marks { manager.openBookmark(mark) }
            let pages = try marks.map { try #require(manager.bookmarkTab(for: $0.id)) }
            EdgeSidebar.shared.show(on: display, for: controller)
            #expect(controller.edgeSidebar?.pinnedTiles.onHoverPage != nil)
            #expect(controller.sidebar.pinnedTiles.onHoverPage != nil)
            let a = try tileOnScreen(marks[0].id, in: controller.edgeSidebar?.pinnedTiles)
            EdgeSidebar.debugPointer = NSPoint(x: a.midX, y: a.midY)
            EdgeSidebar.shared.hover(nil, in: controller)
            #expect(await until(3) { EdgeSidebar.shared.pagePreview?.tab === pages[0] })
            #expect(!controller.previews.isShowing, "The edge panel shows its own preview without a second card in the browser.")

            // Made one split tile: its right part is B's page.
            controller.dropOnMiddle(.pinned(marks[1].id), onto: .pinned(marks[0].id), onRight: true)
            let split = try tileOnScreen(marks[0].id, in: controller.edgeSidebar?.pinnedTiles)
            EdgeSidebar.debugPointer = NSPoint(x: split.maxX - 4, y: split.midY)
            EdgeSidebar.shared.hover(nil, in: controller)
            #expect(await until(3) { EdgeSidebar.shared.pagePreview?.tab === pages[1] })
            EdgeSidebar.debugPointer = NSPoint(x: split.minX + 4, y: split.midY)
            EdgeSidebar.shared.hover(nil, in: controller)
            #expect(await until(3) { EdgeSidebar.shared.pagePreview?.tab === pages[0] })
        }
    }

    /// An unloaded pinned tile offers its clickable not-loaded card, without loading its page or creating a tab.
    @Test func anUnloadedPinnedTileOffersItsNotLoadedCard() async throws {
        try await panelWithTiles { controller, manager, space in
            let mark = try #require(Library.shared.addBookmark(url: URL(string: "https://example.test/tiles/unloaded")!,
                                                               title: "Unloaded", to: space))
            #expect(manager.bookmarkTab(for: mark.id) == nil)
            EdgeSidebar.shared.show(on: display, for: controller)
            controller.reloadPinnedTiles()
            let frame = try tileOnScreen(mark.id, in: controller.edgeSidebar?.pinnedTiles)
            let listed = Set(manager.allTabs.map(\.id))
            EdgeSidebar.debugPointer = NSPoint(x: frame.midX, y: frame.midY)
            EdgeSidebar.shared.hover(nil, in: controller)
            #expect(await until(3) { EdgeSidebar.shared.pagePreview?.previewBookmark?.id == mark.id })
            let mini = try #require(EdgeSidebar.shared.pagePreview)
            #expect(mini.asleepCardTitle == mark.title)
            try? await Task.sleep(for: .milliseconds(250))
            #expect(!mini.tab.isLoaded && mini.tab.webView == nil)
            #expect(manager.bookmarkTab(for: mark.id) == nil)
            #expect(Set(manager.allTabs.map(\.id)) == listed)
        }
    }

    /// Resting on a favorite's tile brings its page out, as resting on a row does.
    @Test func aFavoriteTileBringsOutItsPage() async throws {
        try await panelWithTiles { controller, manager, space in
            let tab = manager.newTab(url: URL(string: "https://example.test/favorite"), spaceID: space)
            manager.favoriteTab(tab, at: 0)
            let id = try #require(tab.bookmarkID)
            #expect(tab.isFavorite)
            EdgeSidebar.shared.show(on: display, for: controller)
            #expect(controller.edgeSidebar?.favorites.onHoverPage != nil)
            let frame = try tileOnScreen(id, in: controller.edgeSidebar?.favorites)
            EdgeSidebar.debugPointer = NSPoint(x: frame.midX, y: frame.midY)
            EdgeSidebar.shared.hover(nil, in: controller)
            #expect(await until(3) { EdgeSidebar.shared.pagePreview?.tab === tab })
        }
    }

    /// A tile group's part is previewed at the pill's size from its first layout, never at its pane's size first.
    @Test func aTileGroupPreviewStartsAtThePagePillSize() throws {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let pages = (0..<4).map { i in
            manager.newTab(url: URL(string: "https://tile.test/\(i)"), spaceID: space)
        }
        manager.makeGroup(pages, shape: TileShape(regions: [.topLeft, .topRight, .bottomLeft, .bottomRight],
                                                  column: 0.5, row: 0.5))
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.layoutIfNeeded()

        EdgeSidebar.debugHoldsOpen = true
        EdgeSidebar.debugPointer = offScreen
        defer { EdgeSidebar.debugHoldsOpen = false; EdgeSidebar.debugPointer = nil }
        EdgeSidebar.shared.show(on: display, for: controller)
        defer { EdgeSidebar.shared.hide(animated: false) }
        let (panel, host) = try panelParts()
        var seen: [NSSize] = []
        let watch = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: pages[2].webView,
                                                           queue: .main) { _ in
            MainActor.assumeIsolated {
                if let size = pages[2].webView?.frame.size { seen.append(size) }
            }
        }
        defer { NotificationCenter.default.removeObserver(watch) }
        EdgeSidebar.shared.previewNow(pages[2], in: controller)
        let mini = try #require(MiniWindowController.all.first { $0.tab === pages[2] })
        let pill = panel.convertToScreen(host.convert(host.pageFrame, to: nil))
        #expect(!seen.isEmpty)
        #expect(seen.allSatisfy { $0 == pill.size }, "sizes \(seen); pill \(pill.size)")
        #expect(mini.window?.frame == pill)
        #expect(pages[2].webView?.frame.size == pill.size)
    }

    /// A row whose page is asleep shows its card in the pill, and resting on it never wakes the page.
    @Test func anAsleepRowShowsItsCardAndStaysAsleep() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second"])
        defer { done() }
        tabs[1].ensureWebView()
        tabs[1].suspend(because: "test", chosen: true)
        #expect(await until { tabs[1].isAsleep && !tabs[1].isLoaded })

        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let (panel, host) = try panelParts()
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.tab === tabs[1])
        #expect(mini.asleepCardTitle == tabs[1].displayTitle)
        #expect(mini.window?.frame == panel.convertToScreen(host.convert(host.pageFrame, to: nil)))
        try? await Task.sleep(for: .milliseconds(300))
        #expect(!tabs[1].isLoaded)

        // From the card to a running page, the panel keeps its one wide frame.
        let wide = panel.frame
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        #expect(panel.frame == wide)
        #expect(EdgeSidebar.shared.pagePreview?.tab === tabs[0])
        // The card preview gave the tab back as it was.
        #expect(await until { tabs[1].host === controller })
        #expect(!tabs[1].isLoaded)
    }

    /// A page out in the preview is seen, so it isn't put to sleep; one that sleeps anyway shows its card, not an
    /// empty pill.
    @Test func aPreviewedPageStaysAwakeAndShowsItsCardIfItSleeps() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second"])
        defer { done() }
        tabs[1].ensureWebView()
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.tab === tabs[1] && mini.asleepCardTitle == nil)
        #expect(!TabManager.mayStillSleep(tabs[1]))
        tabs[1].suspend(because: EnergyWatch.sleepReason)
        try await Task.sleep(for: .milliseconds(300))
        #expect(!tabs[1].isAsleep)
        tabs[1].debugSleepNow()
        #expect(await until { tabs[1].isAsleep && !tabs[1].isLoaded })
        #expect(await until { mini.asleepCardTitle == tabs[1].displayTitle })
    }

    /// A tab you use only from the panel, days after its window last showed it: never archived while its page is out,
    /// and used until it was put away (#1057).
    @Test func aPageOutInThePanelIsntArchivedAndCountsAsSeen() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/chat"])
        defer { done() }
        // The setting is put back before anything else runs.
        func look() {
            let key = "ArchiveTabsAfter", before = UserDefaults.standard.string(forKey: key)
            TabArchive.after = .twelveHours
            defer { UserDefaults.standard.set(before, forKey: key) }
            manager.sleepIdleTabs()
        }
        tabs[1].lastActivated = Date().addingTimeInterval(-3 * 24 * 3600)
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        look()
        #expect(!tabs[1].isClosed && EdgeSidebar.shared.pagePreview === mini)
        // A click into it: no window has the keyboard in a test.
        mini.windowDidBecomeKey(Notification(name: NSWindow.didBecomeKeyNotification, object: mini.window))
        #expect(EdgeSidebar.shared.dismissPreview())
        #expect(await until(3) { tabs[1].host === controller })
        look()
        #expect(!tabs[1].isClosed && TabSleep.uptime - tabs[1].lastSeen < 60)
        #expect(Date().timeIntervalSince(tabs[1].lastActivated) < 60)
    }

    /// A page the pointer brought out on its way down the rows counts as seen, for sleep, but not as used, for the
    /// Archive, Clear and its row's fading (#1057).
    @Test func aPageThePointerOnlyPassedIsntUsed() throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second"])
        defer { done() }
        let left = Date().addingTimeInterval(-3 * 3600)
        tabs[1].lastActivated = left
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.asleepCardTitle == nil)
        // Without the fold, so it's out for no longer than this takes.
        #expect(mini.closeInPage(focusBack: false, animated: false))
        #expect(tabs[1].host === controller)
        #expect(tabs[1].lastActivated == left && TabSleep.uptime - tabs[1].lastSeen < 60)
        #expect(!EdgePreviewHoverPolicy.wasUsed(out: 1, hadKeyboard: false))
        #expect(EdgePreviewHoverPolicy.wasUsed(out: 1, hadKeyboard: true))
        #expect(EdgePreviewHoverPolicy.wasUsed(out: 6, hadKeyboard: false))
    }

    /// A sleeping tab's card shows none of its page: resting on it leaves when you last saw the tab as it was (#1057).
    @Test func aCardInThePanelIsntSeeingItsPage() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second"])
        defer { done() }
        tabs[1].suspend(because: "test", chosen: true)
        #expect(await until { tabs[1].isAsleep && !tabs[1].isLoaded })
        let left = Date().addingTimeInterval(-3 * 3600)
        tabs[1].lastActivated = left
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        #expect(EdgeSidebar.shared.pagePreview?.asleepCardTitle != nil)
        #expect(EdgeSidebar.shared.dismissPreview())
        #expect(await until(3) { !MiniWindowController.all.contains { $0.tab === tabs[1] } })
        #expect(tabs[1].lastActivated == left)
    }

    /// A click on a sleeping row's card wakes its page there, in the panel: the card is the page's place, so the page
    /// comes out in it and the browser window is left where it was.
    @Test func clickingAnAsleepCardWakesItInThePanel() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second"])
        defer { done() }
        let selectedBefore = manager.selectedTab
        tabs[1].ensureWebView()
        tabs[1].suspend(because: "test", chosen: true)
        #expect(await until { tabs[1].isAsleep && !tabs[1].isLoaded })
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        let window = try #require(mini.window)
        let content = try #require(window.contentView)
        window.layoutIfNeeded()
        // The window behind another app, as the panel's page is: the click is its first.
        let center = NSPoint(x: content.bounds.midX, y: content.bounds.midY)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: center, modifierFlags: [], timestamp: 0,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                             clickCount: 1, pressure: 1)))
        }
        // The panel and the preview stay; the page is the preview's, woken in the card's place.
        #expect(EdgeSidebar.shared.isShowing)
        #expect(EdgeSidebar.shared.pagePreview === mini)
        #expect(await until(3) { mini.asleepCardTitle == nil })
        #expect(await until(3) { tabs[1].isLoaded && !tabs[1].isAsleep })
        #expect(tabs[1].host === mini)
        #expect(tabs[1].webView?.window === mini.window)
        #expect(MiniWindowController.shows(tabs[1]))
        // The browser's list is untouched: this was a preview, not a row pick.
        #expect(manager.selectedTab === selectedBefore)
    }

    /// What a press at the middle of `view` in the preview's window lands on.
    private func pressed(at view: NSView, in mini: MiniWindowController) throws -> NSView? {
        let content = try #require(mini.window?.contentView)
        return content.hitTest(view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))
    }

    /// The card is the page's place, under the preview's toolbar like the page: the toolbar comes down over it and its
    /// buttons can be pressed; elsewhere, and once the toolbar is up, the card has the press (#1057).
    @Test func theToolbarComesDownOverAnAsleepCard() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second"])
        defer { done() }
        tabs[1].ensureWebView()
        tabs[1].suspend(because: "test", chosen: true)
        #expect(await until { tabs[1].isAsleep && !tabs[1].isLoaded })
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        let strip = mini.root.strip
        mini.window?.layoutIfNeeded()
        let card = try #require(mini.root.asleepCard)
        #expect(card.frame == mini.root.card.frame)
        #expect(try pressed(at: strip.openButton, in: mini) !== strip.openButton)

        mini.root.pointerMoved(to: NSPoint(x: 4, y: 1))
        mini.window?.layoutIfNeeded()
        #expect(mini.root.chromeRevealed)
        let buttons: [InteractiveView] = [strip.openButton, strip.expandButton, strip.reloadButton, strip.siteButton, strip.copyButton]
        for button in buttons {
            #expect(!button.isHidden)
            #expect(try pressed(at: button, in: mini) === button)
        }
        #expect(try pressed(at: mini.root, in: mini) === card)
        // A press beside its buttons is the toolbar's, not a click on the card.
        strip.mouseDown(with: try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 4, y: 4), modifierFlags: [], timestamp: 0,
                                                              windowNumber: mini.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                                                              clickCount: 1, pressure: 1)))
        #expect(mini.asleepCardTitle != nil && !tabs[1].isLoaded)

        mini.root.setChromeRevealed(false, animated: false)
        #expect(mini.root.hitTest(NSPoint(x: mini.root.frame.midX, y: mini.root.frame.maxY - 4)) === card)
    }

    /// Clicks a button of the preview's toolbar.
    private func click(_ button: InteractiveView, in mini: MiniWindowController) throws {
        #expect(button.isEnabled)
        button.onClick?(try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: 0,
                                                        windowNumber: mini.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                                                        clickCount: 1, pressure: 0)))
    }

    /// Reload and an address on the toolbar over a card act on the page there: it comes out in the card's place, not
    /// unseen behind it, for a sleeping tab and a pinned page with no tab (#1057).
    @Test(arguments: ["reload", "address"])
    func theToolbarOverACardBringsThePageOut(_ how: String) async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second"])
        defer { done() }
        let selectedBefore = manager.selectedTab
        let typed = try #require(URL(string: "https://example.test/typed"))
        func act(on mini: MiniWindowController) throws {
            if how == "reload" {
                try click(mini.root.strip.reloadButton, in: mini)
            } else {
                #expect(mini.commandBarOpen(.open(typed), modifiers: [], editing: true))
            }
            #expect(mini.asleepCardTitle == nil)
            #expect(mini.tab.host === mini)
            #expect(mini.tab.webView != nil && mini.tab.webView?.window === mini.window)
            #expect(mini.root.card.webView === mini.tab.webView)
            if how == "address" { #expect(mini.tab.url == typed) }
            #expect(EdgeSidebar.shared.pagePreview === mini)
            #expect(manager.selectedTab === selectedBefore)
        }
        tabs[1].ensureWebView()
        tabs[1].suspend(because: "test", chosen: true)
        #expect(await until { tabs[1].isAsleep && !tabs[1].isLoaded })
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.asleepCardTitle != nil)
        try act(on: mini)
        #expect(!tabs[1].isAsleep)

        let mark = try #require(Library.shared.addBookmark(url: URL(string: "https://example.test/unloaded-toolbar")!,
                                                          title: "Unloaded Toolbar", to: manager.currentSpaceID))
        EdgeSidebar.shared.hover(nil, bookmark: mark, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.previewBookmark?.id == mark.id })
        let pin = try #require(EdgeSidebar.shared.pagePreview)
        #expect(pin.asleepCardTitle == mark.title)
        try act(on: pin)
        #expect(manager.bookmarkTab(for: mark.id) == nil)
    }

    /// Back on the toolbar over a sleeping page's card goes back in it, out in the card's place.
    @Test func backOverAnAsleepCardGoesBackThere() async throws {
        let server = try LocalPageServer { _, path in .html("<title>\(path)</title>") }
        let base = try await server.start()
        defer { server.stop() }
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let tab = manager.newTab(url: base.appending(path: "one"))
        #expect(await until { tab.title == "/one" && !tab.isLoading })
        tab.load(base.appending(path: "two"), by: .you)
        #expect(await until { tab.title == "/two" && !tab.isLoading && tab.canGoBack })
        manager.select(tabs[0])
        tab.suspend(because: "test", chosen: true)
        #expect(await until { tab.isAsleep && !tab.isLoaded })
        EdgeSidebar.shared.previewNow(tab, in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.asleepCardTitle != nil)
        try click(mini.root.strip.backButton, in: mini)
        #expect(mini.asleepCardTitle == nil)
        #expect(await until { tab.title == "/one" })
        #expect(tab.webView?.window === mini.window)
        #expect(manager.selectedTab === tabs[0])
    }

    /// A choice in Site Controls over a card that loads the page again brings it out; a page something else loads stays
    /// behind its card.
    @Test func siteControlsOverACardBringThePageOut() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second", "https://example.test/third"])
        defer { SitePanel.closeCurrent(); done() }
        for tab in tabs.dropFirst() {
            tab.ensureWebView()
            tab.suspend(because: "test", chosen: true)
            #expect(await until { tab.isAsleep && !tab.isLoaded })
        }
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let other = try #require(EdgeSidebar.shared.pagePreview)
        tabs[1].reload()
        #expect(tabs[1].isLoaded && tabs[1].webView?.window == nil)
        #expect(other.asleepCardTitle != nil)

        EdgeSidebar.shared.previewNow(tabs[2], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        try click(mini.root.strip.siteButton, in: mini)
        #expect(SitePanel.isOpen(in: mini.window))
        #expect(mini.asleepCardTitle != nil && !tabs[2].isLoaded)
        tabs[2].reload()
        #expect(mini.asleepCardTitle == nil)
        #expect(tabs[2].webView?.window === mini.window)
    }

    /// A previewed page that asks to be shown by itself (a video's Return, a close prompt) never brings Zigzag forward
    /// while nobody has clicked into the preview (#1015).
    @Test func aPreviewedPageNeverBringsTheBrowserForwardByItself() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        let window = try #require(mini.window)
        #expect(!window.isKeyWindow)
        mini.tabWantsToBeShown(tabs[1])
        #expect(StayBehind.madeKey !== window)
        #expect(!window.isKeyWindow)
        #expect(EdgeSidebar.shared.isShowing)
    }

    /// A preview clicked into has the keyboard already: its page asking to be shown comes forward with it.
    @Test func aClickedPreviewStillLetsItsPageComeForward() throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/first", "https://example.test/second"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        let window = try #require(mini.window)
        (window as? BrowserWindow)?.debugActsKey = true
        defer { (window as? BrowserWindow)?.debugActsKey = false }
        mini.tabWantsToBeShown(tabs[1])
        #expect(StayBehind.madeKey === window)
        #expect(EdgeSidebar.shared.isShowing)
    }

    /// A card preview of a loaded page that was never shown keeps the page in the browser window; the page asking to be
    /// shown by itself never brings that window forward.
    @Test func aCardPreviewNeverBringsTheBrowserForwardByItself() async throws {
        let html = await Self.startsWhenSeen()
        let server = try LocalPageServer { _, _ in .html(html) }
        let base = try await server.start()
        defer { server.stop() }
        let (controller, manager, _, done) = panelWithTabs(["https://example.test/first"])
        defer { done() }
        let tab = manager.newTab(url: base, select: false)
        #expect(await until { tab.title == "Starts when seen" && !tab.isLoading })
        #expect(tab.webView?.hasBeenShown == false)
        let webView = try #require(tab.webView)

        EdgeSidebar.shared.previewNow(tab, in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.tab === tab && mini.asleepCardTitle != nil)
        #expect(tab.host === controller)
        tab.webViewFullscreenMayReturnToInline(webView)
        #expect(StayBehind.madeKey !== controller.window)
        #expect(EdgeSidebar.shared.isShowing)
        #expect(EdgeSidebar.shared.pagePreview === mini)
        #expect(mini.asleepCardTitle != nil)
    }

    /// A Picture in Picture card keeps the page in the browser window; WebKit's Return asking to show it never brings
    /// the browser window forward.
    @Test func aPictureInPictureCardNeverBringsTheBrowserForwardByItself() throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/pip", "https://example.test/b"])
        defer { done() }
        let video = FloatingVideo(tabs[0])
        defer { video.stop() }
        let webView = try #require(tabs[0].webView)
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.asleepCardTitle == tabs[0].displayTitle)
        #expect(tabs[0].host === controller)
        tabs[0].webViewFullscreenMayReturnToInline(webView)
        #expect(StayBehind.madeKey !== controller.window && StayBehind.madeKey !== mini.window)
        #expect(EdgeSidebar.shared.isShowing)
        #expect(EdgeSidebar.shared.pagePreview === mini)
        #expect(mini.asleepCardTitle != nil)
    }

    /// An unloaded pinned page's card is not borrowing a page, and the page asking to be shown by itself never brings
    /// Zigzag or the card forward.
    @Test func aBookmarkPreviewNeverBringsZigzagForwardByItself() async throws {
        let (controller, manager, _, done) = panelWithTabs(["https://example.test/first"])
        defer { done() }
        let mark = try #require(Library.shared.addBookmark(url: URL(string: "https://example.test/unloaded-show")!,
                                                          title: "Unloaded Show", to: manager.currentSpaceID))
        EdgeSidebar.shared.hover(nil, bookmark: mark, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.previewBookmark?.id == mark.id })
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(!mini.isBorrowingPage)
        mini.tabWantsToBeShown(mini.tab)
        #expect(StayBehind.madeKey !== mini.window && StayBehind.madeKey !== controller.window)
        #expect(EdgeSidebar.shared.isShowing)
        #expect(EdgeSidebar.shared.pagePreview === mini)
        #expect(mini.asleepCardTitle == mark.title)
    }

    /// Another page in the browser window behind the panel asking to be shown by itself never brings that window
    /// forward while the edge sidebar is out.
    @Test func aPageInTheBrowserWindowNeverBringsItForwardWhileTheEdgeSidebarIsOut() throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/behind", "https://example.test/preview"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        #expect(EdgeSidebar.shared.pagePreview?.tab === tabs[1])
        controller.tabWantsToBeShown(tabs[0])
        #expect(StayBehind.madeKey !== controller.window)
        #expect(EdgeSidebar.shared.isShowing)
        #expect(EdgeSidebar.shared.pagePreview?.tab === tabs[1])
        #expect(manager.selectedTab === tabs[0])
    }

    /// A pinned page with no live tab shows a clickable not-loaded card in the panel, without opening or waking a
    /// browser tab; a click wakes its page there, like a sleeping row's card.
    @Test func hoveringAnUnloadedPinnedPageShowsItsClickableCard() async throws {
        let (controller, manager, _, done) = panelWithTabs(["https://example.test/open"])
        defer { done() }
        let mark = try #require(Library.shared.addBookmark(url: URL(string: "https://example.test/unloaded-pin")!,
                                                          title: "Unloaded Pin", to: manager.currentSpaceID))
        #expect(manager.bookmarkTab(for: mark.id) == nil)
        let listed = Set(manager.allTabs.map(\.id))
        EdgeSidebar.shared.hover(nil, bookmark: mark, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.previewBookmark?.id == mark.id })
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.asleepCardTitle == mark.title)
        #expect(manager.bookmarkTab(for: mark.id) == nil)
        #expect(Set(manager.allTabs.map(\.id)) == listed)
        #expect(!mini.tab.isLoaded && mini.tab.webView == nil)

        let selectedBefore = manager.selectedTab
        let window = try #require(mini.window)
        let content = try #require(window.contentView)
        window.layoutIfNeeded()
        let center = NSPoint(x: content.bounds.midX, y: content.bounds.midY)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: center, modifierFlags: [], timestamp: 0,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                                             clickCount: 1, pressure: 1)))
        }
        #expect(await until(3) { mini.asleepCardTitle == nil })
        #expect(await until(3) { mini.tab.isLoaded })
        #expect(EdgeSidebar.shared.pagePreview === mini)
        #expect(manager.selectedTab === selectedBefore)
        #expect(manager.bookmarkTab(for: mark.id) == nil)
        #expect(!manager.allTabs.contains { $0 === mini.tab })
    }

    /// An open pinned page that is asleep keeps its existing tab: hovering its bookmark offers that tab's card and
    /// never falls back to the unloaded-pin preview or adds a tab to the browser.
    @Test func hoveringAnOpenSleepingPinnedPageKeepsItsTab() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/open"])
        defer { done() }
        let mark = try #require(Library.shared.addBookmark(url: URL(string: "https://example.test/sleeping-pin")!,
                                                          title: "Sleeping Pin", to: manager.currentSpaceID))
        manager.openBookmark(mark)
        let pin = try #require(manager.bookmarkTab(for: mark.id))
        // The selected tab never sleeps.
        manager.select(tabs[0])
        pin.ensureWebView()
        pin.suspend(because: "test", chosen: true)
        #expect(await until { pin.isAsleep && !pin.isLoaded })
        let listed = Set(manager.allTabs.map(\.id))
        EdgeSidebar.shared.hover(nil, bookmark: mark, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.tab === pin })
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.previewBookmark == nil)
        #expect(mini.asleepCardTitle == pin.displayTitle)
        try? await Task.sleep(for: .milliseconds(250))
        #expect(!pin.isLoaded)
        #expect(manager.bookmarkTab(for: mark.id) === pin)
        #expect(Set(manager.allTabs.map(\.id)) == listed)
    }

    /// Open in from an unloaded pinned preview opens the real pinned page in the browser, with no phantom preview tab.
    @Test func openInFromAnUnloadedPinnedPreviewOpensItsRealPin() async throws {
        let (controller, manager, _, done) = panelWithTabs(["https://example.test/open"])
        defer { done() }
        let mark = try #require(Library.shared.addBookmark(url: URL(string: "https://example.test/unloaded-open")!,
                                                          title: "Unloaded Open", to: manager.currentSpaceID))
        EdgeSidebar.shared.hover(nil, bookmark: mark, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.previewBookmark?.id == mark.id })
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        mini.window?.alphaValue = 0
        mini.openInZigzag()
        #expect(await until(3) { manager.bookmarkTab(for: mark.id) === manager.selectedTab })
        #expect(await until(3) { EdgeSidebar.shared.pagePreview == nil })
        #expect(manager.bookmarkTab(for: mark.id)?.bookmarkID == mark.id)
        #expect(!MiniWindowController.all.contains { $0.tab === mini.tab })
    }

    /// Closing the panel while the preview is already folding finishes the fold: the page goes back to its tab rather
    /// than staying lent to a window that can no longer be reached.
    @Test func closingDuringTheFoldGivesThePageBack() async throws {
        let (controller, _ , tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        #expect(EdgeSidebar.shared.dismissPreview())
        // The panel goes while the preview is still folding. The panel has already let go of the Mini, so the fold
        // has to finish on its own — the page comes back rather than staying lent to the hidden window.
        EdgeSidebar.shared.hide(animated: false)
        #expect(EdgeSidebar.shared.pagePreview == nil)
        #expect(await until(3) { tabs[0].host === controller })
        #expect(await until(3) { !MiniWindowController.all.contains { $0.isBorrowingPage } })
    }

    /// Open in pressed while the preview is already folding finishes now: the page is in the browser window, its row
    /// selected, and nothing still borrows it.
    @Test func openInDuringTheFoldGivesThePageBackAtOnce() throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(EdgeSidebar.shared.dismissPreview())
        mini.openInZigzag()
        #expect(tabs[0].host === controller)
        #expect(manager.selectedTab === tabs[0])
        #expect(!MiniWindowController.all.contains { $0.isBorrowingPage })
    }

    /// Expand in the preview's strip takes the page out of the row into a Mini of its own; the panel goes.
    @Test func expandingTheEdgePreviewLeavesAnIndependentMini() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/expand"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.isDockedInPage)

        mini.promoteFromPage()
        #expect(await until { !mini.isDockedInPage })
        #expect(mini.window?.isVisible == true)
        #expect(manager.tab(with: tabs[0].id) == nil)
        #expect(tabs[0].isOutsideTabList)
        #expect(tabs[0].host === mini)
        #expect(!EdgeSidebar.shared.isShowing)
        mini.window?.close()
    }

    /// An open pinned page's tab stays with the sidebar, so its preview has no Expand; a tab's has it.
    @Test func expandIsOfferedOnlyWhereThePageCanLeave() throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/tab"])
        defer { done() }
        let mark = try #require(Library.shared.addBookmark(url: URL(string: "https://example.test/pin")!, title: "Pin", to: manager.currentSpaceID))
        manager.openBookmark(mark)
        let pin = try #require(manager.bookmarkTab(for: mark.id))
        manager.select(tabs[0])
        for (page, expands) in [(tabs[0], true), (pin, false)] {
            EdgeSidebar.shared.previewNow(page, in: controller)
            let mini = try #require(EdgeSidebar.shared.pagePreview)
            #expect(mini.tab === page && mini.isBorrowingPage)
            #expect(mini.root.strip.expandButton.isHidden == !expands)
        }
    }

    /// Expanding an unloaded pin's card leaves an ordinary Mini with its page running, outside the browser's list.
    @Test func expandingAnUnloadedPinPreviewLeavesARunningMini() async throws {
        let (controller, manager, _, done) = panelWithTabs(["https://example.test/open"])
        defer { done() }
        let mark = try #require(Library.shared.addBookmark(url: URL(string: "https://example.test/unloaded-expand")!,
                                                          title: "Unloaded Expand", to: manager.currentSpaceID))
        let listed = Set(manager.allTabs.map(\.id))
        EdgeSidebar.shared.hover(nil, bookmark: mark, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.previewBookmark?.id == mark.id })
        let mini = try #require(EdgeSidebar.shared.pagePreview)

        mini.promoteFromPage()
        #expect(await until { !mini.isDockedInPage })
        #expect(mini.previewBookmark == nil)
        #expect(mini.asleepCardTitle == nil)
        #expect(mini.tab.isLoaded)
        #expect(manager.bookmarkTab(for: mark.id) == nil)
        #expect(Set(manager.allTabs.map(\.id)) == listed)
        mini.window?.close()
    }

    /// A pinned page's preview opens as its pin, so it has no space to choose, like a tab's; expanded into a Mini of
    /// its own, it has (#1057).
    @Test func anUnloadedPinPreviewHasNoSpaceMenuUntilExpanded() async throws {
        let (controller, manager, _, done) = panelWithTabs(["https://example.test/open"])
        defer { MenuPanel.current?.close(animated: false); done() }
        let mark = try #require(Library.shared.addBookmark(url: URL(string: "https://example.test/unloaded-space")!,
                                                          title: "Unloaded Space", to: manager.currentSpaceID))
        EdgeSidebar.shared.hover(nil, bookmark: mark, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.previewBookmark?.id == mark.id })
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        let chip = mini.root.strip.spaceChip
        #expect(chip.isHidden)
        try click(chip, in: mini)
        #expect(MenuPanel.current == nil)

        mini.promoteFromPage()
        defer { mini.window?.close() }
        #expect(await until { !mini.isDockedInPage })
        #expect(!chip.isHidden)
        try click(chip, in: mini)
        #expect(MenuPanel.current?.anchor === chip)
    }

    /// A tab's row in the panel, on screen.
    private func rowOnScreen(_ tab: Tab, in controller: BrowserWindowController) throws -> NSRect {
        let row = try #require(controller.edgeSidebar?.list.row(for: tab))
        let window = try #require(row.window)
        #expect(EdgeSidebar.shared.isPanel(window))
        // The list places its rows in its own layout pass: measured before it, a row is where it was made.
        window.contentView?.layoutSubtreeIfNeeded()
        let frame = window.convertToScreen(row.convert(row.bounds, to: nil))
        try #require(frame.width > 0)
        return frame
    }

    /// Crossing from one row to the next, the row left says so before the next one speaks, and the pointer can rest on
    /// the gap between them: the page stays, and the row the pointer is on is the one that counts.
    @Test func aCrossingBetweenRowsKeepsThePage() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b",
                                                         "https://example.test/c"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let b = try rowOnScreen(tabs[1], in: controller), c = try rowOnScreen(tabs[2], in: controller)
        // Between the two rows, no row under the pointer.
        EdgeSidebar.debugPointer = NSPoint(x: b.midX, y: (max(b.minY, c.minY) + min(b.maxY, c.maxY)) / 2)
        EdgeSidebar.shared.hover(nil, in: controller)
        try? await Task.sleep(for: .milliseconds(500))
        #expect(EdgeSidebar.shared.pagePreview?.tab === tabs[1])
        // On the next row, its report lost to the one before: that row's page comes out after the rest.
        EdgeSidebar.debugPointer = NSPoint(x: c.midX, y: c.midY)
        EdgeSidebar.shared.hover(nil, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.tab === tabs[2] })
    }

    /// The page outlives the rows, not the panel: it stays while the pointer is anywhere on the panel — crossing it
    /// slowly, resting below the list, reaching for its buttons — and folds once the pointer leaves the panel.
    @Test func thePageStaysWhileThePointerIsOnThePanel() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        let (panel, host) = try panelParts()
        let b = try rowOnScreen(tabs[1], in: controller)
        let card = panel.convertToScreen(host.convert(host.cardFrame, to: nil))
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let pill = panel.convertToScreen(host.convert(host.pageFrame, to: nil))
        // On the page it stays.
        EdgeSidebar.debugPointer = NSPoint(x: pill.midX, y: pill.midY)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(EdgeSidebar.shared.pagePreview?.tab === tabs[1])
        // Slowly across the sidebar's empty part, below the rows, a few points every tick: still the panel.
        let y = min(b.minY - 120, card.midY)
        var x = controller.edgeSidebarOnRight ? card.minX + 4 : card.maxX - 4
        for _ in 0..<16 {
            EdgeSidebar.debugPointer = NSPoint(x: x, y: y)
            x += controller.edgeSidebarOnRight ? 6 : -6
            try? await Task.sleep(for: .milliseconds(50))
            #expect(EdgeSidebar.shared.pagePreview?.tab === tabs[1])
        }
        // Stopped there, still on the panel, where the + and Downloads are: the page stays.
        try? await Task.sleep(for: .milliseconds(400))
        #expect(EdgeSidebar.shared.pagePreview?.tab === tabs[1])
        // Off the panel entirely, the page folds.
        EdgeSidebar.debugPointer = offScreen
        EdgeSidebar.shared.hover(nil, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview == nil })
        #expect(EdgeSidebar.shared.isShowing)
    }

    /// A hover rest pending when the pointer leaves the panel never brings a preview out, though the panel stays held open.
    @Test func aHoverRestCheckStopsWhenThePointerLeavesThePanel() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        let row = try rowOnScreen(tabs[1], in: controller)
        EdgeSidebar.debugPointer = NSPoint(x: row.midX, y: row.midY)
        EdgeSidebar.shared.hover(tabs[1], in: controller)
        EdgeSidebar.debugPointer = offScreen
        try? await Task.sleep(for: .milliseconds(500))
        #expect(EdgeSidebar.shared.pagePreview == nil)
        #expect(EdgeSidebar.shared.isShowing)
    }

    /// Showing the panel again cancels an activation change waiting to hide the panel it replaced.
    @Test func showingAgainCancelsAPendingActivationHide() async throws {
        let (controller, _, _, done) = panelWithTabs(["https://example.test/first"])
        defer { done() }
        let (panel, _) = try panelParts()
        EdgeSidebar.debugAppIsActive = true
        EdgeSidebar.debugPageHasKeyboard = false
        EdgeSidebar.debugHoldsOpen = false
        EdgeSidebar.debugPointer = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        defer {
            EdgeSidebar.debugAppIsActive = nil
            EdgeSidebar.debugPageHasKeyboard = nil
        }
        EdgeSidebar.shared.debugActivationChanged()
        EdgeSidebar.shared.show(on: display, for: controller)
        try? await Task.sleep(for: .milliseconds(250))
        #expect(EdgeSidebar.shared.isShowing)
    }

    /// Hiding the panel cancels a dwell timer waiting to bring it back out.
    @Test func hidingCancelsAPendingDwellTimer() async throws {
        let (controller, _, _, done) = panelWithTabs(["https://example.test/first"])
        defer { done() }
        EdgeSidebar.shared.hide(animated: false)
        EdgeSidebar.shared.debugScheduleDwell()
        #expect(EdgeSidebar.shared.debugDwellPending)
        EdgeSidebar.shared.hide(animated: false)
        #expect(!EdgeSidebar.shared.debugDwellPending)
        try? await Task.sleep(for: .milliseconds(300))
        #expect(!EdgeSidebar.shared.isShowing)
    }

    /// A row with no page of its own puts the page away, even though the pointer is on the panel: there is nothing
    /// for that row to show beside the sidebar.
    @Test func aRowWithNoPagePutsThePageAway() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        #expect(EdgeSidebar.shared.pagePreview?.tab === tabs[0])
        let blank = manager.newTab(url: nil, spaceID: Library.shared.spaces[0].id)
        EdgeSidebar.shared.hover(blank, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview == nil })
    }

    /// Stands in for `tab` floating its video, and for WebKit ending it; `ends` counts, `finish` says it has.
    private final class FloatingVideo {
        var presentation = EdgeLensPolicy.Presentation.pictureInPicture
        var ends = 0
        var finish: (@MainActor () -> Void)?

        init(_ tab: Tab) {
            EdgeLensPolicy.debugPresentation = { [unowned self] in $0 === tab ? self.presentation : .none }
            EdgeLensPolicy.debugEndPresentation = { [unowned self] _, done in
                self.ends += 1
                self.finish = done
            }
        }

        func stop() {
            EdgeLensPolicy.debugPresentation = nil
            EdgeLensPolicy.debugEndPresentation = nil
        }

        func end() {
            presentation = .none
            finish?()
        }
    }

    /// Clicks the middle of a preview's window, as a click on its card.
    private func clickCard(of mini: MiniWindowController) throws {
        let window = try #require(mini.window)
        window.layoutIfNeeded()
        let content = try #require(window.contentView)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: content.bounds.midX, y: content.bounds.midY),
                                                             modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                             context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
    }

    /// A row whose video floats in Picture in Picture shows its card: the video isn't touched, the page stays in the
    /// browser window, and moving on leaves both as they were (#1017).
    @Test func aPageInPictureInPictureShowsItsCardAndKeepsPlaying() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/pip", "https://example.test/b"])
        defer { done() }
        let video = FloatingVideo(tabs[0])
        defer { video.stop() }
        let webView = try #require(tabs[0].webView)
        EdgeSidebar.shared.hover(tabs[0], in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.tab === tabs[0] })
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.asleepCardTitle == tabs[0].displayTitle)
        #expect(tabs[0].host === controller)
        #expect(webView.window === controller.window)
        #expect(controller.root.card.webView === webView)

        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        #expect(await until(3) { !MiniWindowController.all.contains { $0 === mini } })
        #expect(EdgeSidebar.shared.dismissPreview())
        #expect(await until(3) { !MiniWindowController.all.contains { $0.tab === tabs[1] } })
        #expect(video.ends == 0)
        #expect(tabs[0].host === controller)
        #expect(webView.window === controller.window)
        #expect(controller.root.card.webView === webView)
    }

    /// Clicking the card ends Picture in Picture before the page moves; folded away, the page is back in its tab and
    /// Picture in Picture can start again (#1017).
    @Test func clickingAPictureInPictureCardEndsItBeforeThePageMoves() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/pip", "https://example.test/b"])
        defer { done() }
        let video = FloatingVideo(tabs[0])
        defer { video.stop() }
        let webView = try #require(tabs[0].webView)
        for round in 1...2 {
            video.presentation = .pictureInPicture
            EdgeSidebar.shared.previewNow(tabs[0], in: controller)
            let mini = try #require(EdgeSidebar.shared.pagePreview)
            try clickCard(of: mini)
            // A second click while it ends asks nothing more.
            try clickCard(of: mini)
            #expect(video.ends == round)
            #expect(mini.asleepCardTitle != nil)
            #expect(webView.window === controller.window)
            #expect(controller.root.card.webView === webView)

            video.end()
            #expect(EdgeSidebar.shared.pagePreview === mini)
            #expect(mini.asleepCardTitle == nil)
            #expect(tabs[0].host === mini)
            #expect(webView.window === mini.window)
            #expect(manager.selectedTab === tabs[0])

            #expect(EdgeSidebar.shared.dismissPreview())
            #expect(await until(3) { tabs[0].host === controller })
            #expect(webView.window === controller.window)
            #expect(controller.root.card.webView === webView)
            #expect(MiniWindowController.all.allSatisfy { $0.tab !== tabs[0] })
        }
    }

    /// WebKit's completion can arrive before its video layer is back in the page: the page's own report is what says
    /// it has ended, and until then the card stays and the page isn't moved (#985, #1017).
    @Test func aCompletionBeforeThePageSaysItEndedDoesNotMoveThePage() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/pip"])
        defer { done() }
        let video = FloatingVideo(tabs[0])
        defer { video.stop() }
        let webView = try #require(tabs[0].webView)
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        try clickCard(of: mini)
        // WebKit says it has closed while the page still reports Picture in Picture.
        video.finish?()
        #expect(EdgeSidebar.shared.pagePreview === mini)
        #expect(mini.asleepCardTitle != nil)
        #expect(tabs[0].host === controller)
        #expect(webView.window === controller.window)
        // The page's report catches up: now the page can come out.
        video.presentation = .none
        #expect(await until(3) { mini.asleepCardTitle == nil })
        #expect(tabs[0].host === mini)
        #expect(webView.window === mini.window)
    }

    /// The page's own report is enough: the page comes out when the page says Picture in Picture ended, without waiting
    /// for WebKit's completion or the two-second deadline (#1017).
    @Test func aPageReportBeforeWebKitsCompletionMovesThePage() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/pip"])
        defer { done() }
        let video = FloatingVideo(tabs[0])
        defer { video.stop() }
        let webView = try #require(tabs[0].webView)
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        try clickCard(of: mini)
        #expect(video.ends == 1)
        // The page says it has ended; WebKit's completion has not run.
        video.presentation = .none
        #expect(await until(EdgeLensPolicy.endingLimit - 0.5) { mini.asleepCardTitle == nil })
        #expect(tabs[0].host === mini)
        #expect(webView.window === mini.window)
    }

    /// WebKit's completion alone never moves the page: if the page never reports Picture in Picture ended, the card
    /// stays after the deadline (#1017).
    @Test func aCompletionAloneNeverTakesThePage() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/pip"])
        defer { done() }
        let video = FloatingVideo(tabs[0])
        defer { video.stop() }
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        try clickCard(of: mini)
        video.finish?()
        try await Task.sleep(for: .seconds(EdgeLensPolicy.endingLimit + 0.3))
        #expect(EdgeSidebar.shared.pagePreview === mini)
        #expect(mini.asleepCardTitle != nil)
        #expect(tabs[0].host === controller)
        #expect(tabs[0].webView?.window === controller.window)
    }

    /// Reload over a Picture in Picture card waits for the page's report too, not only WebKit's completion (#1017).
    @Test func theToolbarOverAPictureInPictureCardWaitsForThePageReport() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/pip"])
        defer { done() }
        let video = FloatingVideo(tabs[0])
        defer { video.stop() }
        let webView = try #require(tabs[0].webView)
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        mini.reloadPage(nil)
        #expect(video.ends == 1)
        // WebKit's completion arrives while the page still reports Picture in Picture.
        video.finish?()
        #expect(mini.asleepCardTitle != nil)
        #expect(tabs[0].host === controller)
        #expect(webView.window === controller.window)
        // The page's report catches up: the page comes out and the reload runs there.
        video.presentation = .none
        #expect(await until(3) { mini.asleepCardTitle == nil })
        #expect(tabs[0].host === mini)
        #expect(webView.window === mini.window)
    }

    /// A favorite tile's page in Picture in Picture shows its card and waits for the page's report after a click (#1017).
    @Test func aFavoriteTileInPictureInPictureWaitsForThePageReport() async throws {
        try await panelWithTiles { controller, manager, space in
            let tab = manager.newTab(url: URL(string: "https://example.test/pip-tile")!, spaceID: space)
            manager.favoriteTab(tab, at: 0)
            let id = try #require(tab.bookmarkID)
            let video = FloatingVideo(tab)
            defer { video.stop() }
            let webView = try #require(tab.webView)
            EdgeSidebar.shared.show(on: display, for: controller)
            let frame = try tileOnScreen(id, in: controller.edgeSidebar?.favorites)
            EdgeSidebar.debugPointer = NSPoint(x: frame.midX, y: frame.midY)
            EdgeSidebar.shared.hover(nil, in: controller)
            #expect(await until(3) { EdgeSidebar.shared.pagePreview?.tab === tab })
            let mini = try #require(EdgeSidebar.shared.pagePreview)
            #expect(mini.asleepCardTitle == tab.displayTitle)
            #expect(tab.host === controller)
            try clickCard(of: mini)
            #expect(video.ends == 1)
            video.finish?()
            #expect(mini.asleepCardTitle != nil)
            #expect(tab.host === controller)
            video.presentation = .none
            #expect(await until(3) { mini.asleepCardTitle == nil })
            #expect(tab.host === mini)
            #expect(webView.window === mini.window)
        }
    }

    /// Reload on the toolbar over that card ends Picture in Picture first too. Back there is the page's own: never the
    /// browser window's, which closes a tab a link opened.
    @Test func theToolbarOverAPictureInPictureCardWaitsForItToEnd() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/pip"])
        defer { done() }
        tabs[1].opener = tabs[0]
        #expect(tabs[1].canGoBackOrReturn)
        let video = FloatingVideo(tabs[1])
        defer { video.stop() }
        let webView = try #require(tabs[1].webView)
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(tabs[1].host === controller)
        #expect(!mini.root.strip.backButton.isEnabled)
        mini.goBack(nil)
        #expect(!tabs[1].isClosed)

        // The test's page never loads, and its button is Stop until it has.
        mini.reloadPage(nil)
        #expect(video.ends == 1)
        #expect(mini.asleepCardTitle != nil)
        #expect(webView.window !== mini.window)
        video.end()
        #expect(mini.asleepCardTitle == nil)
        #expect(webView.window === mini.window)
        #expect(tabs[1].host === mini)
    }

    @Test func aNewPresentationKeepsThePageInItsWindowWhenPictureInPictureEnds() throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/pip"])
        defer { done() }
        let video = FloatingVideo(tabs[0])
        defer { video.stop() }
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        try clickCard(of: mini)
        let complete = try #require(video.finish)

        // The callback belongs to the old PiP session, not the new full-screen video.
        video.presentation = .fullScreen
        complete()
        #expect(tabs[0].webView?.window === controller.window)
        #expect(mini.asleepCardTitle != nil)

        video.presentation = .none
        try clickCard(of: mini)
        #expect(tabs[0].webView?.window === mini.window)
        #expect(video.ends == 1)
    }

    /// WebKit never says it has ended, and the video still floats: the card stays, and the page isn't moved under it.
    @Test func aPictureInPictureThatNeverEndsLeavesTheCard() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/pip"])
        defer { done() }
        let video = FloatingVideo(tabs[0])
        defer { video.stop() }
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        try clickCard(of: mini)
        try await Task.sleep(for: .seconds(EdgeLensPolicy.endingLimit + 0.3))
        #expect(EdgeSidebar.shared.pagePreview === mini)
        #expect(mini.asleepCardTitle != nil)
        #expect(tabs[0].webView?.window === controller.window)
        // It answers a click again, and an answer to the first one, come late, moves nothing.
        let late = video.finish
        try clickCard(of: mini)
        #expect(video.ends == 2)
        late?()
        #expect(tabs[0].webView?.window === controller.window)
        video.end()
        #expect(tabs[0].webView?.window === mini.window)
    }

    /// The card put away while Picture in Picture ends, by the panel hiding, the space switching, its tab closing or
    /// the window closing: the page never leaves its tab.
    @Test(arguments: ["esc", "hide", "space", "tab", "window"])
    func aCardPutAwayWhilePictureInPictureEndsNeverTakesThePage(_ how: String) async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/pip", "https://example.test/b"])
        defer { done() }
        let video = FloatingVideo(tabs[0])
        defer { video.stop() }
        let webView = try #require(tabs[0].webView)
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        try clickCard(of: mini)
        #expect(video.ends == 1)
        switch how {
        case "esc": EdgeSidebar.shared.dismissPreview()
        case "hide": EdgeSidebar.shared.hide(animated: false)
        case "space":
            let other = Library.shared.addSpace(name: "Edge ending").id
            manager.switchToSpace(other)
        case "tab": manager.close(tabs[0])
        default: controller.window?.close()
        }
        video.end()
        #expect(await until(3) { !MiniWindowController.all.contains { $0 === mini } })
        #expect(webView.window !== mini.window)
        #expect(EdgeSidebar.shared.pagePreview == nil)
        #expect(tabs[0].host !== mini)
        if how == "esc" || how == "hide" {
            #expect(webView.window === controller.window)
            #expect(controller.root.card.webView === webView)
        }
    }

    // MARK: A page never shown (#1032)

    /// Says when it's seen, and starts a silent video then, as YouTube does.
    private static func startsWhenSeen() async -> String {
        let canvas = """
        const c = document.createElement('canvas'); c.width = 320; c.height = 180;
        const g = c.getContext('2d'); let n = 0;
        setInterval(() => { g.fillStyle = 'hsl(' + (n++ * 7 % 360) + ' 80% 50%)'; g.fillRect(0, 0, 320, 180); }, 50);
        v.srcObject = c.captureStream(30);
        """
        let video = await MiniPlayerPageTests.canvasDraws() ? canvas : TestMovie.source + "\nchangeVideo();"
        return """
        <title>Starts when seen</title><video id="v" muted playsinline style="width:320px;height:180px"></video><script>
        const v = document.getElementById('v');
        \(video)
        window.seen = 0; window.focused = 0; window.played = 0;
        v.addEventListener('playing', () => window.played++);
        const look = () => { if (document.visibilityState === 'visible') { window.seen++; v.play(); } };
        document.addEventListener('visibilitychange', look); addEventListener('focus', () => window.focused++); look();
        </script>
        """
    }

    private func page(_ tab: Tab, _ script: String) async -> Int {
        (try? await tab.webView?.evaluateJavaScript(script)) as? Int ?? -1
    }

    @Test func aPageNeverShownStaysUnseenUntilItsCardIsClicked() async throws {
        let html = await Self.startsWhenSeen()
        let server = try LocalPageServer { _, _ in .html(html) }
        let base = try await server.start()
        defer { server.stop() }
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let tab = manager.newTab(url: base, select: false)
        #expect(await until { tab.title == "Starts when seen" && !tab.isLoading })
        #expect(tab.webView?.hasBeenShown == false)

        EdgeSidebar.shared.hover(tab, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.tab === tab })
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.asleepCardTitle == "Starts when seen")
        #expect(tab.webView?.window == nil)
        #expect(tab.host === controller)
        try await Task.sleep(for: .milliseconds(500))
        #expect(await page(tab, "window.seen") == 0)
        #expect(await page(tab, "window.focused") == 0)
        #expect(await page(tab, "window.played") == 0)

        try clickCard(of: mini)
        #expect(mini.asleepCardTitle == nil)
        #expect(tab.webView?.window === mini.window)
        #expect(tab.host === mini)
        // The page is seen now, and does start its video: only the card kept it from that.
        #expect(await until { mini.window?.isVisible == true && tab.webView?.isHidden == false })
        var played = 0
        for _ in 0..<60 where played < 1 {
            played = await page(tab, "window.played")
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(played > 0)
        #expect(manager.selectedTab === tabs[0])
        #expect(EdgeSidebar.shared.dismissPreview())
        #expect(await until(3) { tab.host === controller })
        #expect(tab.webView?.window == nil)

        // Seen now: live on the next rest.
        EdgeSidebar.shared.previewNow(tab, in: controller)
        #expect(EdgeSidebar.shared.pagePreview?.asleepCardTitle == nil)
        #expect(tab.webView?.window === EdgeSidebar.shared.pagePreview?.window)
    }

    /// Seen once, a page previews live however it has reloaded since, drawn yet or not.
    @Test func aPageSeenBeforePreviewsLiveAfterAReload() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        manager.select(tabs[1])
        manager.select(tabs[0])
        tabs[1].reload()
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.asleepCardTitle == nil)
        #expect(tabs[1].webView?.window === mini.window)
    }

    /// A page only held out of sight to be pictured still hasn't been shown.
    @Test func aPagePicturedOutOfSightIsStillNeverShown() async throws {
        let server = try LocalPageServer { _, _ in .html("<title>Unseen</title>") }
        let base = try await server.start()
        defer { server.stop() }
        let (controller, manager, _, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let tab = manager.newTab(url: base, select: false)
        #expect(await until { tab.hasLoadedOnce })
        let letGo = try #require(tab.holdOutOfSight(in: controller.root, size: NSSize(width: 400, height: 300)))
        letGo()
        #expect(tab.webView?.window == nil)
        #expect(!EdgeLensPolicy.showsLivePage(tab))
    }

    /// Expand from a card brings the page out into a Mini of its own, never a card with nothing behind it.
    @Test func expandingACardLeavesARunningMini() throws {
        let (controller, manager, _, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let tab = manager.newTab(url: URL(string: "https://example.test/new"), select: false)
        EdgeSidebar.shared.previewNow(tab, in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        defer { mini.window?.close() }
        #expect(mini.asleepCardTitle != nil)
        mini.promoteFromPage()
        #expect(!mini.isDockedInPage)
        #expect(mini.asleepCardTitle == nil)
        #expect(tab.webView?.window === mini.window)
        #expect(tab.host === mini)
        #expect(manager.tab(with: tab.id) == nil)
    }

    /// WebKit's own Picture in Picture, asked for by the page: the video plays on behind the card, and after a click it
    /// draws in the preview and back in the tab. The test host keeps the system's floating window from coming up
    /// (`StayBehind`), so WebKit never says it has closed, and the video can't float a second time here.
    @Test func theVideoStillDrawsAfterItsPictureInPictureEnds() async throws {
        let html = await Self.startsWhenSeen()
        let server = try LocalPageServer { _, _ in .html(html) }
        let base = try await server.start()
        defer { server.stop() }
        let (controller, manager, _, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let tab = manager.newTab(url: base)
        controller.window?.orderFront(nil)
        let web = try #require(tab.webView)
        #expect(await until { tab.title == "Starts when seen" && !tab.isLoading })
        func time() async -> Double { (try? await web.evaluateJavaScript("v.currentTime")) as? Double ?? -1 }
        func playsOn() async -> Bool {
            let before = await time()
            try? await Task.sleep(for: .milliseconds(400))
            return await time() > before
        }
        /// The video's picture on the page: its canvas is a strong color, the page behind it white.
        func draws() async -> Bool {
            for _ in 0..<20 {
                let config = WKSnapshotConfiguration()
                config.rect = CGRect(x: 40, y: 40, width: 100, height: 60)
                if let image = try? await web.takeSnapshot(configuration: config),
                   let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                   let color = NSBitmapImageRep(cgImage: cg).colorAt(x: cg.width / 2, y: cg.height / 2)?.usingColorSpace(.sRGB),
                   color.saturationComponent > 0.4 { return true }
                try? await Task.sleep(for: .milliseconds(100))
            }
            return false
        }
        #expect(await until { PageVideos.shared.frames(in: web).contains { !$0.videos.isEmpty } })
        #expect(await draws())
        _ = try await web.evaluateJavaScript("v.webkitSetPresentationMode('picture-in-picture'); 0")
        #expect(await until { EdgeLensPolicy.presentation(of: tab) == .pictureInPicture })
        EdgeSidebar.shared.previewNow(tab, in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.asleepCardTitle != nil)
        #expect(await playsOn())
        #expect(await page(tab, "+(v.webkitPresentationMode === 'picture-in-picture')") == 1)
        #expect(web.window === controller.window)

        try clickCard(of: mini)
        #expect(await until(EdgeLensPolicy.endingLimit + 3) { mini.asleepCardTitle == nil })
        #expect(web.window === mini.window)
        #expect(await page(tab, "+(v.webkitPresentationMode === 'inline')") == 1)
        #expect(await playsOn())
        #expect(await draws())

        #expect(EdgeSidebar.shared.dismissPreview())
        #expect(await until(3) { tab.host === controller })
        #expect(web.window === controller.window)
        #expect(await playsOn())
        #expect(await draws())
    }

    // MARK: Closing from a tile (#1031)

    /// The × and a middle-click on a pinned tab's or favorite's tile in the panel close its page and keep the pin.
    @Test func aTilesCloseButtonAndMiddleClickCloseItsPage() async throws {
        try await panelWithTiles { controller, manager, space in
            let pins = try ["A", "B"].map { title in
                try #require(Library.shared.addBookmark(url: URL(string: "https://example.test/close/\(title)")!, title: title, to: space))
            }
            for pin in pins { manager.openBookmark(pin) }
            var favorites: [UUID] = []
            for name in ["c", "d"] {
                let tab = manager.newTab(url: URL(string: "https://example.test/close/\(name)"), spaceID: space)
                manager.favoriteTab(tab, at: 0)
                favorites.append(try #require(tab.bookmarkID))
            }
            EdgeSidebar.shared.show(on: display, for: controller)
            let mirror = try #require(controller.edgeSidebar)
            for (grid, ids) in [(mirror.pinnedTiles, pins.map(\.id)), (mirror.favorites, favorites)] {
                #expect(manager.bookmarkTab(for: ids[0]) != nil)
                let first = try #require(grid.tile(for: ids[0]) as? FavoriteTile)
                first.onClose?()
                #expect(await until(3) { manager.bookmarkTab(for: ids[0]) == nil })
                #expect(manager.bookmarkTab(for: ids[1]) != nil)
                let second = try #require(grid.tile(for: ids[1]) as? FavoriteTile)
                second.onMiddleClick?()
                #expect(await until(3) { manager.bookmarkTab(for: ids[1]) == nil })
                #expect(ids.allSatisfy { Library.shared.bookmark($0) != nil })
            }
            #expect(EdgeSidebar.shared.isShowing)
        }
    }

    /// A favorite or a pinned tab's tile in the panel isn't picked up, as a row there isn't; the same tile in the
    /// window is.
    @Test func aTileInThePanelIsNotPickedUp() async throws {
        try await panelWithTiles { controller, manager, space in
            let pin = try #require(Library.shared.addBookmark(url: URL(string: "https://example.test/drag/pin")!, title: "Pin", to: space))
            let tab = manager.newTab(url: URL(string: "https://example.test/drag/favorite"), spaceID: space)
            manager.favoriteTab(tab, at: 0)
            let favorite = try #require(tab.bookmarkID)
            EdgeSidebar.shared.show(on: display, for: controller)
            controller.reloadPinnedTiles()
            let mirror = try #require(controller.edgeSidebar)
            for (grid, id) in [(mirror.favorites, favorite), (mirror.pinnedTiles, pin.id)] {
                let tile = try #require(grid.tile(for: id) as? FavoriteTile)
                let window = try #require(tile.window)
                let middle = tile.convert(NSPoint(x: tile.bounds.midX, y: tile.bounds.midY), to: nil)
                let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: middle, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                let finger = TouchCarry()
                TouchCarry.starting = finger
                defer { TouchCarry.starting = nil }
                #expect(tile.onDragStart?(down) == false)
                #expect(!finger.isAttached && tile.alphaValue == 1)
                if finger.isAttached { finger.release(at: middle) }
            }
            #expect(controller.sidebar.favorites.allowsDragging && controller.sidebar.pinnedTiles.allowsDragging)
        }
    }

    /// A page showing its video in full screen still stays in the browser window, not in the edge preview; a page out
    /// folds back (#985).
    @Test func aPageInFullScreenStaysWhereItIs() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/fullscreen", "https://example.test/b"])
        defer { done() }
        EdgeLensPolicy.debugPresentation = { $0 === tabs[0] ? .fullScreen : .none }
        defer { EdgeLensPolicy.debugPresentation = nil }
        let webView = try #require(tabs[0].webView)
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        #expect(EdgeSidebar.shared.pagePreview?.tab === tabs[1])
        EdgeSidebar.shared.hover(tabs[0], in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview == nil })
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        #expect(EdgeSidebar.shared.pagePreview == nil)
        #expect(tabs[0].host === controller)
        #expect(webView.window === controller.window)
        #expect(controller.root.card.webView === webView)
        #expect(MiniWindowController.all.allSatisfy { $0.tab !== tabs[0] })
    }

    // MARK: Switching spaces

    /// One space: a sideways swipe on the screen-edge sidebar moves nothing (#1052).
    @Test func withOneSpaceASwipeOnThePanelMovesNothing() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let (controller, manager, _, done) = panelWithTabs(["about:blank", "about:blank"])
        defer { done() }
        let mirror = try #require(controller.edgeSidebar), space = manager.currentSpaceID
        mirror.listedSpaces = { [Library.shared.space(space)].compactMap { $0 } }
        #expect(await until(5) { manager.tabs(in: space).allSatisfy { !$0.isLoading } })
        try await Task.sleep(for: .seconds(1))
        try await OneSpaceSwipeTests.expectStill(mirror, "screen edge")
    }

    /// Space names off (#1051): the screen-edge sidebar's list starts at its top too.
    @Test func withSpaceNamesOffThePanelsRowsCloseUp() async throws {
        let (controller, _, _, done) = panelWithTabs(["about:blank", "about:blank"])
        defer { done() }
        let list = try #require(controller.edgeSidebar).list
        list.layoutSubtreeIfNeeded()
        #expect(list.headerView?.isHidden == false)
        await SpaceNameTests.nameless {
            #expect(list.headerView?.isHidden == true)
            #expect(list.firstRow.flatMap(list.debugFrame(of:))?.minY == 0)
        }
        #expect(list.headerView?.isHidden == false)
    }

    /// A space switch while a page is out: the page goes back to its tab at once and the sidebar stays out with the
    /// new space's list. A row of the space left, reported late or still under the pointer, brings nothing out; the
    /// next rest on one of the new space's rows brings its page out as before.
    @Test func aSpaceSwitchPutsThePageAwayAndNeverShowsTheOldSpace() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        let other = Library.shared.addSpace(name: "Edge switch").id
        let there = manager.newTab(url: URL(string: "https://example.test/there"), spaceID: other, select: false)
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        #expect(EdgeSidebar.shared.pagePreview?.tab === tabs[1])
        // A rest begun on the other row of this space, not done yet.
        EdgeSidebar.shared.hover(tabs[0], in: controller)

        manager.switchToSpace(other)
        #expect(EdgeSidebar.shared.isShowing)
        #expect(EdgeSidebar.shared.pagePreview == nil)
        #expect(tabs[1].host === controller)
        #expect(MiniWindowController.all.allSatisfy { $0.tab !== tabs[1] })
        // An old row's report, as the list slides away under the pointer.
        EdgeSidebar.shared.hover(tabs[1], in: controller)
        try? await Task.sleep(for: .milliseconds(600))
        #expect(EdgeSidebar.shared.pagePreview == nil)
        #expect(tabs[0].host === controller && tabs[1].host === controller)

        EdgeSidebar.shared.hover(there, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.tab === there })
    }

    /// A space switch while a page is out keeps the page's place: the page goes back to its tab, and the new space's
    /// empty page stands where it was, with or without the keyboard, until a row's page comes out over it.
    @Test func aSpaceSwitchKeepsThePagesPlaceOnTheNewSpace() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        let (panel, host) = try panelParts()
        let other = Library.shared.addSpace(name: "Edge blank").id
        let there = manager.newTab(url: URL(string: "https://example.test/there"), spaceID: other, select: false)
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let wide = panel.frame
        let pill = panel.convertToScreen(host.convert(host.pageFrame, to: nil))
        EdgeSidebar.debugPageHasKeyboard = false
        defer { EdgeSidebar.debugPageHasKeyboard = nil }

        manager.switchToSpace(other)
        #expect(EdgeSidebar.shared.pagePreview == nil)
        #expect(tabs[1].host === controller)
        #expect(EdgeSidebar.shared.blankPageSpace == other)
        #expect(EdgeSidebar.shared.blankPageWindow?.frame == pill)
        #expect(EdgeSidebar.shared.blankPageWindow?.isVisible == true)
        try? await Task.sleep(for: .milliseconds(300))
        #expect(panel.frame == wide)
        #expect(host.pageShowing)

        // The next rest brings that row's page out in the same place, over the empty page, which then goes.
        EdgeSidebar.shared.hover(there, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview?.tab === there })
        #expect(EdgeSidebar.shared.pagePreview?.window?.frame == pill)
        #expect(await until(3) { EdgeSidebar.shared.blankPageSpace == nil })
        #expect(panel.frame == wide)
    }

    @Test func clickingTheEmptyPageLeavesTheKeyboardWithThePanel() throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let (panel, _) = try panelParts()
        let other = Library.shared.addSpace(name: "Edge click").id
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        manager.switchToSpace(other)
        let blank = try #require(EdgeSidebar.shared.blankPageWindow)
        #expect(!blank.ignoresMouseEvents)
        #expect(blank.styleMask.contains(.nonactivatingPanel))
        #expect(!blank.canBecomeKey)
        try #require(StayBehind.madeKey !== panel && !panel.isKeyWindow)
        let center = NSPoint(x: blank.frame.width / 2, y: blank.frame.height / 2)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            blank.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: center, modifierFlags: [], timestamp: 0,
                                                           windowNumber: blank.windowNumber, context: nil, eventNumber: 1,
                                                           clickCount: 1, pressure: 1)))
        }
        #expect(StayBehind.madeKey === panel || panel.isKeyWindow)
        #expect(EdgeSidebar.shared.blankPageWindow === blank && blank.isVisible)
    }

    @Test(.enabled(if: StayBehind.showsWindows, "Needs ZZ_SHOW_TEST_WINDOWS=1"))
    func theEmptyPageBlocksClicksOnlyInsideItsFrame() async throws {
        let screen = try #require(NSScreen.main).visibleFrame
        let frame = NSRect(x: screen.midX - 120, y: screen.midY - 60, width: 240, height: 120)
        let behind = NSPanel(contentRect: frame.insetBy(dx: -70, dy: 0), styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: false)
        final class Button: NSButton {
            var presses = 0
            override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
            override func mouseDown(with event: NSEvent) { presses += 1 }
        }
        let button = Button(frame: NSRect(origin: .zero, size: behind.frame.size))
        button.title = "Behind the page"
        behind.contentView = button
        behind.level = .floating
        behind.hidesOnDeactivate = false
        behind.orderFront(nil)
        defer { behind.orderOut(nil) }
        let panel = EdgeSidebarPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .statusBar
        panel.setSeeThrough(shadow: false)
        panel.hidesOnDeactivate = false
        panel.orderFront(nil)
        defer { panel.orderOut(nil) }
        let page = EdgeBlankPage()
        page.show(Library.shared.spaces[0], at: frame, over: panel, covered: false)
        defer { page.close() }
        for window in [behind, panel, page.window] { StayBehind.reveal(window) }
        let inside = NSPoint(x: frame.midX, y: frame.midY)
        let outside = NSPoint(x: frame.minX - 30, y: frame.midY)
        func target(_ point: NSPoint) -> NSWindow? {
            let number = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
            return [page.window, panel, behind].first { $0.windowNumber == number }
        }
        func click(_ point: NSPoint) throws {
            let window = try #require(target(point))
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: window.convertPoint(fromScreen: point),
                                                                modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                windowNumber: window.windowNumber, context: nil, eventNumber: 1,
                                                                clickCount: 1, pressure: 1)))
            }
        }
        try #require(await until(2) { target(outside) === behind && target(inside) === page.window })
        try click(inside)
        #expect(button.presses == 0)
        try click(outside)
        #expect(button.presses == 1)
    }

    /// Esc, or a row with no page, puts the empty page away as it would a page, and the sidebar stays out.
    @Test func theEmptyPageGoesAsAPageDoes() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let (_, host) = try panelParts()
        let first = Library.shared.spaces[0].id
        let other = Library.shared.addSpace(name: "Edge blank esc").id
        _ = manager.newTab(url: URL(string: "https://example.test/there"), spaceID: other, select: false)
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        manager.switchToSpace(other)
        #expect(EdgeSidebar.shared.blankPageSpace == other)
        // Back again: the empty page follows to the space shown.
        manager.switchToSpace(first)
        #expect(EdgeSidebar.shared.blankPageSpace == first)
        #expect(EdgeSidebar.shared.dismissPreview())
        #expect(EdgeSidebar.shared.blankPageSpace == nil)
        #expect(EdgeSidebar.shared.isShowing)
        #expect(!host.pageShowing)

        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        manager.switchToSpace(other)
        let empty = manager.newTab(url: nil, spaceID: other)
        EdgeSidebar.shared.hover(empty, in: controller)
        #expect(await until(3) { EdgeSidebar.shared.blankPageSpace == nil })
        #expect(EdgeSidebar.shared.isShowing)
    }

    /// With no page out, a rest begun on a row just before a space switch brings nothing out after it.
    @Test func aRestBegunBeforeASpaceSwitchShowsNothing() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        let other = Library.shared.addSpace(name: "Edge rest").id
        _ = manager.newTab(url: URL(string: "https://example.test/there"), spaceID: other, select: false)
        EdgeSidebar.shared.hover(tabs[1], in: controller)
        manager.switchToSpace(other)
        try? await Task.sleep(for: .milliseconds(600))
        #expect(EdgeSidebar.shared.pagePreview == nil)
        #expect(tabs[1].host === controller)
    }

    /// A page still folding back when the space changes goes home at once, not after its fold.
    @Test func aSpaceSwitchDuringTheFoldGivesThePageBackAtOnce() throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        let other = Library.shared.addSpace(name: "Edge fold").id
        _ = manager.newTab(url: URL(string: "https://example.test/there"), spaceID: other, select: false)
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(EdgeSidebar.shared.dismissPreview())
        manager.switchToSpace(other)
        #expect(tabs[1].host === controller)
        #expect(mini.window?.isVisible != true)
        #expect(EdgeSidebar.shared.isShowing)
    }

    /// Closing the previewed tab folds its page away, whichever way the tab closes (#1012).
    @Test func closingThePreviewedTabPutsThePreviewAway() throws {
        for selected in [false, true] {
            let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
            defer { done() }
            let tab = tabs[selected ? 0 : 1]
            EdgeSidebar.shared.previewNow(tab, in: controller)
            #expect(EdgeSidebar.shared.pagePreview != nil)
            manager.close(tab)
            #expect(EdgeSidebar.shared.pagePreview == nil)
            #expect(EdgeSidebar.shared.isShowing)
        }
    }

    /// A page asleep shows its card; closing its tab takes the card away too.
    @Test func closingASleepingPreviewedTabPutsItsCardAway() throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        manager.close(tabs[1])
        #expect(EdgeSidebar.shared.pagePreview == nil)
        #expect(mini.window?.isVisible != true)
    }

    /// A rest begun on a row whose tab then closes never brings a preview out.
    @Test func aRestBegunOnATabThatClosesShowsNothing() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        EdgeSidebar.shared.hover(tabs[1], in: controller)
        manager.close(tabs[1])
        try? await Task.sleep(for: .milliseconds(600))
        #expect(EdgeSidebar.shared.pagePreview == nil)
    }

    /// The show path refuses a closed tab.
    @Test func aClosedTabIsNeverPreviewed() throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        manager.close(tabs[1])
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        #expect(EdgeSidebar.shared.pagePreview == nil)
    }

    // MARK: Keys and menus in the panel

    /// A shortcut as the keyboard sends it to a window.
    private func keys(_ key: String, code: UInt16, _ flags: NSEvent.ModifierFlags = .command, in window: NSWindow) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                                      windowNumber: window.windowNumber, context: nil, characters: key,
                                      charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
    }

    /// The menu bar's keys work in the panel: ⌘W closes the tab whose row is lit and the panel stays; ⌘L edits the
    /// address in the window, which comes forward to do it.
    @Test func theMenuBarsKeysActOnThePanelsBrowser() throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        let (panel, _) = try panelParts()
        #expect(panel.performKeyEquivalent(with: try keys("w", code: 13, in: panel)))
        #expect(manager.tab(with: tabs[0].id) == nil)
        #expect(EdgeSidebar.shared.isShowing)
        #expect(!controller.commandBar.isVisible)

        #expect(panel.performKeyEquivalent(with: try keys("l", code: 37, in: panel)))
        #expect(!EdgeSidebar.shared.isShowing)
        #expect(controller.commandBar.isVisible && controller.commandBar.mode == .editCurrent)
        controller.commandBar.dismiss()
    }

    /// Keys pressed in the page beside the panel are the page's Mini's first: ⌘W puts the page away, its tab still in
    /// the list, and ⌘L edits the page's own address, not the window's.
    @Test func keysInThePreviewActOnThePanel() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        let window = try #require(mini.window)
        #expect(window.performKeyEquivalent(with: try keys("w", code: 13, in: window)))
        #expect(await until(3) { EdgeSidebar.shared.pagePreview == nil && tabs[1].host === controller })
        #expect(manager.tab(with: tabs[0].id) === tabs[0])
        #expect(manager.tab(with: tabs[1].id) === tabs[1])
        #expect(EdgeSidebar.shared.isShowing)

        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let again = try #require(EdgeSidebar.shared.pagePreview?.window)
        #expect(again.performKeyEquivalent(with: try keys("l", code: 37, in: again)))
        #expect(!controller.commandBar.isVisible)
        #expect(EdgeSidebar.shared.isShowing)
    }

    /// New Tab opens the panel's bar on the keys Settings › Shortcuts gives it, and ⌘T is then free for another command.
    @Test func newTabInThePanelFollowsItsShortcut() throws {
        let (controller, _, _, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let (panel, _) = try panelParts()
        func find(_ menu: NSMenu?) -> NSMenuItem? {
            for item in menu?.items ?? [] {
                if item.action == #selector(BrowserWindowController.newTab(_:)), !item.keyEquivalent.isEmpty { return item }
                if let found = find(item.submenu) { return found }
            }
            return nil
        }
        let newTab = try #require(find(NSApp.mainMenu))
        let (key, mask) = (newTab.keyEquivalent, newTab.keyEquivalentModifierMask)
        defer { newTab.keyEquivalent = key; newTab.keyEquivalentModifierMask = mask }
        newTab.keyEquivalent = "j"
        newTab.keyEquivalentModifierMask = [.command, .control]
        _ = panel.performKeyEquivalent(with: try keys("t", code: 17, in: panel))
        #expect(EdgeSidebar.shared.newTabBar?.isVisible != true)
        #expect(panel.performKeyEquivalent(with: try keys("j", code: 38, [.command, .control], in: panel)))
        let bar = try #require(EdgeSidebar.shared.newTabBar)
        #expect(bar.isVisible && bar.panelView.window === panel && EdgeSidebar.shared.isShowing)
        #expect(!controller.commandBar.isVisible)
        bar.dismiss()
    }

    /// ⌘Z in the panel takes back what was done there, and ⇧⌘Z does it again.
    @Test func undoInThePanelTakesBackWhatWasDoneThere() throws {
        let (controller, _, _, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let (panel, _) = try panelParts()
        let name = Library.shared.spaces[0].name
        let space = Library.shared.spaces[0].id
        controller.sidebarUndo.removeAllActions()
        controller.libraryChange("Rename Space") { Library.shared.renameSpace(space, to: "Renamed in the panel") }
        #expect(Library.shared.spaces[0].name == "Renamed in the panel")
        #expect(panel.performKeyEquivalent(with: try keys("z", code: 6, in: panel)))
        #expect(Library.shared.spaces[0].name == name)
        #expect(panel.performKeyEquivalent(with: try keys("z", code: 6, [.command, .shift], in: panel)))
        #expect(Library.shared.spaces[0].name == "Renamed in the panel")
    }

    /// A folder's name being typed keeps the panel out with the pointer off it, and a panel that goes keeps the name.
    @Test func namingAFolderKeepsThePanelOut() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/a"])
        EdgeSidebar.debugPageHasKeyboard = true
        defer { EdgeSidebar.debugPageHasKeyboard = nil; done() }
        let (panel, _) = try panelParts()
        let folder = try #require(Library.shared.addFolder(named: "Reading", with: [], in: tabs[0].spaceID)).id
        let list = try #require(controller.edgeSidebar?.list)
        #expect(await until(3) { list.folderRow(folder) != nil })
        list.renameFolder(folder)
        let editor = try #require(panel.firstResponder as? NSTextView)
        #expect(editor.isFieldEditor)
        editor.string = "Reading list"
        editor.didChangeText()
        EdgeSidebar.debugHoldsOpen = false
        try await Task.sleep(for: .milliseconds(500))
        #expect(EdgeSidebar.shared.isShowing)
        // The keyboard gone to another app, it goes as usual.
        EdgeSidebar.debugPageHasKeyboard = false
        #expect(await until(3) { !EdgeSidebar.shared.isShowing })
        #expect(Library.shared.folder(folder)?.name == "Reading list")
    }

    /// ⌘T in the page beside the panel opens the panel's New Tab bar over the screen, as ⌘T in the panel does: the
    /// page folds back and the browser window stays behind (#991).
    @Test func commandTInThePreviewOpensThePanelsBar() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        let (panel, _) = try panelParts()
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let window = try #require(EdgeSidebar.shared.pagePreview?.window)
        #expect(window.performKeyEquivalent(with: try keys("t", code: 17, in: window)))
        let bar = try #require(EdgeSidebar.shared.newTabBar)
        #expect(bar.isVisible && bar.mode == .newTab && bar.panelView.window === panel)
        #expect(EdgeSidebar.shared.pagePreview == nil)
        #expect(await until(3) { tabs[1].host === controller })
        #expect(EdgeSidebar.shared.isShowing)
        #expect(!controller.commandBar.isVisible)
        #expect(controller.window?.isKeyWindow != true)
        bar.dismiss()
    }

    /// A tab or space command the preview does not do itself reaches the browser its page belongs to, rather than
    /// whichever window is behind the panel or nothing at all. The window cannot be made key in a test host, so the
    /// contract is checked where it lives: the preview's supplemental target is its page's window for actions it
    /// doesn't answer itself, and stays itself for the ones it does.
    @Test func thePreviewHandsUnansweredCommandsToItsPagesWindow() async throws {
        let (controller, manager, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        // A second window in the same space: the answer must be the page's window, not this one.
        let other = BrowserWindowController(tabManager: TabManager(spaceID: tabs[0].spaceID),
                                            frame: NSRect(x: 900, y: 100, width: 700, height: 500))
        defer { other.window?.close(); other.tabManager.invalidate() }
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        // ⌘1–9: this preview doesn't answer it, so the page's own window does.
        let numbered = #selector(BrowserWindowController.selectTabByNumber(_:))
        #expect(controller.responds(to: numbered))
        #expect(other.responds(to: numbered))
        #expect(mini.supplementalTarget(forAction: numbered, sender: nil) as? BrowserWindowController === controller)
        _ = manager
    }

    /// Commands about a page, like Save As or Bookmark, never reach the browser from the preview: there they would act
    /// on the window's selected tab, not the page you're looking at.
    @Test func thePreviewKeepsPageCommandsFromTheBrowser() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        for action in [#selector(BrowserWindowController.savePageAs(_:)), #selector(BrowserWindowController.toggleBookmark(_:))] {
            #expect(controller.responds(to: action))
            #expect(mini.supplementalTarget(forAction: action, sender: nil) == nil)
        }
    }

    /// Expanded into a Mini of its own, the page no longer hands commands to a browser window.
    @Test func anExpandedPreviewHandsNoCommandToTheBrowser() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/expand"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        mini.promoteFromPage()
        #expect(await until { !mini.isDockedInPage })
        #expect(mini.supplementalTarget(forAction: #selector(BrowserWindowController.selectTabByNumber(_:)), sender: nil) == nil)
        mini.window?.close()
    }

    /// The + menu's New Folder, New Live Folder and New Space are done in the panel, where the list is: the panel
    /// stays out and the browser window stays where it was.
    @Test func thePlusMenuIsDoneInThePanel() async throws {
        let (controller, _, _, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let (panel, _) = try panelParts()
        let sidebar = try #require(controller.edgeSidebar)
        func choose(_ title: String) throws {
            let entries = SidebarMenus.addPanel(controller: controller)
            try #require(MenuPanel.show(entries, from: sidebar.newSpaceButton) != nil)
            let menu = try #require(MenuPanel.current)
            let index = try #require(menu.itemTitles.firstIndex(of: title))
            for _ in 0...index { menu.debugKey(125) }
            menu.debugKey(36)
        }
        let space = controller.tabManager.currentSpaceID
        let folders = Library.shared.folders(in: space).count
        try choose(SidebarMenus.title(of: .newFolder))
        #expect(EdgeSidebar.shared.isShowing)
        #expect(Library.shared.folders(in: space).count == folders + 1)
        // Its name is ready to type in the panel's list.
        #expect(await until(3) { (panel.firstResponder as? NSView)?.isDescendant(of: sidebar) == true })

        try choose(SidebarMenus.title(of: .newLiveFolder))
        #expect(EdgeSidebar.shared.isShowing)
        let sheet = try #require(await waitFor { panel.contentView.flatMap { Self.find(FormSheet.self, in: $0) } })
        #expect(sheet.window === panel)
        sheet.removeFromSuperview()

        let spaces = Library.shared.spaces.count
        try choose(SidebarMenus.title(of: .newSpace))
        #expect(EdgeSidebar.shared.isShowing)
        #expect(Library.shared.spaces.count == spaces + 1)
        let editor = try #require(SpaceEditorPanel.current)
        #expect(editor.window === panel)
        editor.close()
        #expect(controller.window?.isKeyWindow != true)
    }

    /// A sheet over the panel is centered on the card with its dim inside it; a space's editor from the + stands
    /// above the + inside the card, the same margin on either side, the button still in sight.
    @Test func sheetsAndEditorsFitThePanelsCard() async throws {
        let (controller, _, _, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let (_, host) = try panelParts()
        let sidebar = try #require(controller.edgeSidebar)
        host.layoutSubtreeIfNeeded()
        let card = host.cardFrame

        controller.newLiveFolder()
        let sheet = try #require(Self.find(FormSheet.self, in: host))
        #expect(sheet.convert(sheet.bounds, to: host) == card)
        sheet.layoutSubtreeIfNeeded()
        let form = try #require(sheet.subviews.first { $0 is FloatingPanelView })
        #expect(form.frame.minX == Tokens.Space.x2 && sheet.bounds.width - form.frame.maxX == Tokens.Space.x2,
                "form \(form.frame) sheet \(sheet.bounds)")
        sheet.close()

        controller.newSpace(sidebar.newSpaceButton)
        let editor = try #require(SpaceEditorPanel.current)
        let frame = editor.convert(editor.bounds, to: host)
        let button = sidebar.newSpaceButton.convert(sidebar.newSpaceButton.bounds, to: host)
        #expect(card.contains(frame), "editor \(frame) card \(card)")
        #expect(frame.minX - card.minX == card.maxX - frame.maxX, "editor \(frame) card \(card)")
        #expect(frame.maxY <= button.minY, "editor \(frame) button \(button)")
        editor.close()
    }

    /// In the panel too, a second click on the space's dot puts its editor away (#1057).
    @Test func theSpacesDotClosesItsEditorInThePanel() async throws {
        let (controller, manager, _, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let (panel, host) = try panelParts()
        _ = Library.shared.addSpace(name: "Second", color: .sky)
        let bar = try #require(controller.edgeSidebar), space = manager.currentSpaceID
        try #require(await until { bar.dot(for: space) != nil })
        host.layoutSubtreeIfNeeded()
        let dot = try #require(bar.dot(for: space))
        try SpaceEditorTests.click(dot)
        let editor = try #require(SpaceEditorPanel.current)
        #expect(editor.window === panel)
        // Standing just above the dot clicked, not under the space's name.
        #expect(editor.convert(editor.bounds, to: host).maxY == dot.convert(dot.bounds, to: host).minY - Tokens.Space.x2)
        try SpaceEditorTests.click(dot)
        #expect(SpaceEditorPanel.current == nil)
        #expect(EdgeSidebar.shared.isShowing)
    }

    /// Picks `title` in `dropdown`'s menu with the keys.
    private func pick(_ title: String, in dropdown: DropdownButton) throws {
        dropdown.openMenu()
        let menu = try #require(MenuPanel.current)
        let row = try #require(menu.itemTitles.firstIndex(of: title))
        for _ in menu.itemTitles { menu.debugKey(126) }
        for _ in 0..<row { menu.debugKey(125) }
        menu.debugKey(36)
    }

    /// A choice in a sheet's dropdown changes the sheet: it stays over the panel with what was typed, and the browser
    /// window stays where it was.
    @Test func aDropdownInThePanelsSheetKeepsTheSheet() throws {
        let (controller, _, _, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let (panel, host) = try panelParts()
        controller.newLiveFolder()
        let sheet = try #require(Self.find(FormSheet.self, in: host))
        func all<T: NSView>(_ kind: T.Type, in view: NSView) -> [T] { view.subviews.flatMap { (($0 as? T).map { [$0] } ?? []) + all(kind, in: $0) } }
        let address = try #require(all(FilledField.self, in: sheet).first { !$0.isHidden })
        // Not yet an address, so nothing is looked up.
        address.stringValue = "example"
        let count = try #require(all(DropdownButton.self, in: sheet).first { !$0.isHidden })
        let last = try #require(LiveFolder.limits.last)
        try #require(count.options[count.selectedIndex].title != LiveFolderSheet.limitTitle(last))

        try pick(LiveFolderSheet.limitTitle(last), in: count)
        #expect(count.options[count.selectedIndex].title == LiveFolderSheet.limitTitle(last))
        #expect(EdgeSidebar.shared.isShowing)
        #expect(sheet.window === panel && Self.find(FormSheet.self, in: host) === sheet)
        #expect(address.stringValue == "example")
        #expect(StayBehind.madeKey !== controller.window)
        sheet.close()
    }

    /// New Profile in the space editor's Profile menu asks over the panel before the space's open pages reload, and
    /// the editor is still there after Cancel.
    @Test func theProfileMenuInThePanelAsksOverIt() async throws {
        let (controller, manager, _, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        let (panel, host) = try panelParts()
        let space = manager.currentSpaceID
        // The question is about the pages loaded in your windows.
        let window = WindowManager.shared.newWindow(url: URL(string: "http://127.0.0.1:9/"), spaceID: space, showCommandBar: false, placement: .behind)
        defer { window.window?.close(); WindowManager.shared.forgetClosedForTesting() }
        try #require(await until(3) { window.tabManager.selectedTab?.webView != nil })
        controller.openSpaceEditor(space)
        let editor = try #require(SpaceEditorPanel.current)
        defer { editor.close() }
        try #require(editor.window === panel)
        let profiles = Library.shared.profiles.map(\.id), profile = Library.shared.profileID(ofSpace: space)

        try pick(ProfileChoice.newForSpace, in: try #require(Self.find(DropdownButton.self, in: editor)))
        #expect(EdgeSidebar.shared.isShowing)
        #expect(SpaceEditorPanel.current === editor && editor.window === panel)
        #expect(StayBehind.madeKey !== controller.window)
        let question = try #require(Self.find(ConfirmSheet.self, in: host))
        question.debugCancel()
        #expect(SpaceEditorPanel.current === editor && editor.window === panel)
        #expect(Library.shared.profiles.map(\.id) == profiles && Library.shared.profileID(ofSpace: space) == profile)
    }

    /// The panel's Downloads button opens the list in the panel, over the sidebar's lane; the panel stays out.
    @Test func downloadsOpenOverThePanel() throws {
        let (controller, _, _, done) = panelWithTabs(["https://example.test/a"])
        defer { done(); DownloadsPanel.closeCurrent() }
        let (panel, host) = try panelParts()
        let sidebar = try #require(controller.edgeSidebar)
        // The panel places its card's parts in its own layout pass.
        host.layoutSubtreeIfNeeded()
        controller.sidebarShowDownloads(from: sidebar.downloadsButton)
        #expect(EdgeSidebar.shared.isShowing)
        #expect(DownloadsPanel.isOpen(in: panel))
        let list = try #require(Self.find(DownloadsPanelView.self, in: host))
        #expect(host.cardFrame.contains(list.frame), "list \(list.frame) card \(host.cardFrame)")
        // Its edges are the rows' edges, as in the window, against the side the sidebar is on.
        let lane = host.cardFrame.insetBy(dx: Tokens.Sidebar.edge, dy: 0)
        #expect(list.frame.minX == lane.minX && list.frame.maxX == lane.maxX, "list \(list.frame) lane \(lane)")
    }

    private static func find<T: NSView>(_ type: T.Type, in view: NSView) -> T? {
        if let found = view as? T { return found }
        for sub in view.subviews { if let found = find(type, in: sub) { return found } }
        return nil
    }

    private func waitFor<T>(_ seconds: Double = 3, _ value: () -> T?) async -> T? {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if let found = value() { return found }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return value()
    }

    /// A page clicked into has the keyboard: when it folds back and the panel stays out, the panel takes the keyboard,
    /// not the browser window behind it.
    @Test func aPageFoldingBackGivesTheKeyboardToThePanel() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        let (panel, _) = try panelParts()
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        EdgeSidebar.debugPageHasKeyboard = true
        defer { EdgeSidebar.debugPageHasKeyboard = nil }
        #expect(EdgeSidebar.shared.dismissPreview())
        #expect(await until(3) { mini.window?.isVisible != true && tabs[1].host === controller })
        #expect(EdgeSidebar.shared.isShowing)
        // The test host stays behind, so the panel is only made key: it would take your typing otherwise.
        #expect(StayBehind.madeKey === panel)
        #expect(controller.window?.isKeyWindow == false)
    }

    /// Closing a clicked-into preview before the activation grace ends keeps the panel out with the keyboard.
    @Test func aPreviewClosedDuringActivationGraceKeepsThePanelOut() async throws {
        EdgeSidebar.debugAppIsActive = true
        EdgeSidebar.debugPageHasKeyboard = true
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer {
            done()
            EdgeSidebar.debugAppIsActive = nil
            EdgeSidebar.debugPageHasKeyboard = nil
        }
        let (panel, _) = try panelParts()
        EdgeSidebar.debugHoldsOpen = false
        EdgeSidebar.debugPointer = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        EdgeSidebar.shared.debugActivationChanged()
        #expect(EdgeSidebar.shared.dismissPreview())
        try? await Task.sleep(for: .milliseconds(250))
        #expect(EdgeSidebar.shared.isShowing)
    }

    /// An activation change with the sidebar not holding the keyboard puts the panel away after the grace.
    @Test func activationWithoutTheSidebarKeyboardHidesThePanel() async throws {
        EdgeSidebar.debugAppIsActive = true
        EdgeSidebar.debugPageHasKeyboard = false
        let (controller, _, _, done) = panelWithTabs(["https://example.test/a"])
        defer {
            done()
            EdgeSidebar.debugAppIsActive = nil
            EdgeSidebar.debugPageHasKeyboard = nil
        }
        let (panel, _) = try panelParts()
        EdgeSidebar.debugHoldsOpen = false
        EdgeSidebar.debugPointer = NSPoint(x: panel.frame.midX, y: panel.frame.midY)
        EdgeSidebar.shared.debugActivationChanged()
        #expect(await until(2) { !EdgeSidebar.shared.isShowing })
    }

    /// A page that never had the keyboard leaves it where it is when it folds back.
    @Test func aPageFoldingBackUnclickedLeavesTheKeyboard() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        let (panel, _) = try panelParts()
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        #expect(EdgeSidebar.shared.pagePreview?.window?.isKeyWindow == false && StayBehind.madeKey !== EdgeSidebar.shared.pagePreview?.window)
        #expect(EdgeSidebar.shared.dismissPreview())
        #expect(await until(3) { tabs[1].host === controller })
        #expect(StayBehind.madeKey !== panel && !panel.isKeyWindow)
    }

    /// The page is a window above the panel and would cover a menu opened in it: while a menu from the panel is open
    /// the page is ordered out, and it comes back once the menu closes.
    @Test func aMenuFromThePanelIsNeverUnderThePage() async throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(mini.window?.isVisible == true)
        let (panel, host) = try panelParts()
        let sidebar = try #require(controller.edgeSidebar)
        // A right-click by the card's inner edge: the menu runs on into the page's room.
        let inner = host.convert(NSPoint(x: controller.edgeSidebarOnRight ? host.cardFrame.minX + 10 : host.cardFrame.maxX - 10,
                                         y: host.cardFrame.midY), to: nil)
        let items: [MenuPanel.Entry] = ["Open", "Copy Link", "Close"].map { .item(.init(title: $0) {}) }
        try #require(MenuPanel.show(items, from: sidebar.list, placement: .at(inner)) != nil)
        let menu = try #require(MenuPanel.current)
        #expect(EdgeSidebar.shared.isPanel(menu.window))
        let menuOnScreen = panel.convertToScreen(menu.convert(menu.bounds, to: nil))
        #expect(menuOnScreen.intersects(try #require(mini.window?.frame)))
        #expect(mini.window?.isVisible == false)
        menu.close(animated: false)
        #expect(await until(3) { mini.window?.isVisible == true })
        #expect(EdgeSidebar.shared.pagePreview === mini)
    }

    /// Extensions hear nothing of the preview: its Mini is no window of theirs, as a Zigzag Mini of its own is.
    @Test func thePreviewIsNoWindowForExtensions() throws {
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/a"])
        defer { done() }
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        let mini = try #require(EdgeSidebar.shared.pagePreview)
        #expect(!mini.isExtensionWindow)
        mini.promoteFromPage()
        #expect(mini.isExtensionWindow)
        mini.window?.close()
    }

    private func until(_ seconds: Double = 8, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return condition()
    }

    /// Collapsing the panel after clicking into the preview gives the keyboard back to the app that was in front,
    /// rather than leaving it to the browser window.
    @Test func collapsingAFocusedPreviewGivesTheKeyboardBack() throws {
        let front = NSRunningApplication.current
        EdgeSidebar.debugAppBeforePanel = front
        EdgeSidebar.debugRecordsRestore = true
        EdgeSidebar.debugPageHasKeyboard = true
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/focus"])
        defer {
            done()
            EdgeSidebar.debugAppBeforePanel = nil
            EdgeSidebar.debugRestoredApp = nil
            EdgeSidebar.debugRecordsRestore = false
            EdgeSidebar.debugPageHasKeyboard = nil
        }
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        EdgeSidebar.shared.hide(animated: false, restoringFocus: true)
        #expect(EdgeSidebar.debugRestoredApp === front)
    }

    /// A hide that isn't the pointer leaving the panel — a row pick, a space switch — still brings the browser
    /// forward; only the collapse gives the keyboard back.
    @Test func aRowPickDoesNotGiveTheKeyboardAway() throws {
        EdgeSidebar.debugAppBeforePanel = NSRunningApplication.current
        EdgeSidebar.debugRecordsRestore = true
        EdgeSidebar.debugPageHasKeyboard = true
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/pick"])
        defer {
            done()
            EdgeSidebar.debugAppBeforePanel = nil
            EdgeSidebar.debugRestoredApp = nil
            EdgeSidebar.debugRecordsRestore = false
            EdgeSidebar.debugPageHasKeyboard = nil
        }
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        EdgeSidebar.shared.hide(animated: false)
        #expect(EdgeSidebar.debugRestoredApp == nil)
    }

    /// Esc after a focused preview folds back closes the panel and gives the keyboard back to the app that was in
    /// front, rather than letting AppKit promote the browser window.
    @Test func escClosingThePanelGivesTheKeyboardBack() async throws {
        let front = NSRunningApplication.current
        EdgeSidebar.debugAppBeforePanel = front
        EdgeSidebar.debugRecordsRestore = true
        EdgeSidebar.debugPageHasKeyboard = true
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/esc-focus"])
        defer {
            done()
            EdgeSidebar.debugAppBeforePanel = nil
            EdgeSidebar.debugRestoredApp = nil
            EdgeSidebar.debugRecordsRestore = false
            EdgeSidebar.debugPageHasKeyboard = nil
        }
        let (panel, _) = try panelParts()
        EdgeSidebar.shared.previewNow(tabs[0], in: controller)
        // The first Esc folds the page back; the panel stays and keeps the keyboard.
        panel.sendEvent(try keys("\u{1b}", code: 53, [], in: panel))
        #expect(EdgeSidebar.shared.isShowing)
        #expect(await until(3) { EdgeSidebar.shared.pagePreview == nil && tabs[0].host === controller })
        #expect(EdgeSidebar.debugRestoredApp == nil)
        // The next Esc closes the panel, giving the keyboard back where it was before the panel came out.
        panel.sendEvent(try keys("\u{1b}", code: 53, [], in: panel))
        #expect(!EdgeSidebar.shared.isShowing)
        #expect(EdgeSidebar.debugRestoredApp === front)
    }

    /// The panel going with its page clicked into: the panel holds the keyboard until the other app is in front, so the
    /// page's window closing never hands it to the browser window (#1015).
    @Test func thePanelHoldsThePagesKeyboardAsItGoes() throws {
        EdgeSidebar.debugAppBeforePanel = NSRunningApplication.current
        EdgeSidebar.debugRecordsRestore = true
        Tokens.Motion.debugReduceMotion = true
        let (controller, _, tabs, done) = panelWithTabs(["https://example.test/a", "https://example.test/b"])
        defer {
            done()
            Tokens.Motion.debugReduceMotion = false
            EdgeSidebar.debugAppBeforePanel = nil
            EdgeSidebar.debugRestoredApp = nil
            EdgeSidebar.debugRecordsRestore = false
            EdgeSidebar.debugPageHasKeyboard = nil
        }
        let (panel, _) = try panelParts()
        EdgeSidebar.shared.previewNow(tabs[1], in: controller)
        // As a click in the page does.
        EdgeSidebar.shared.pagePreview?.window?.makeKey()
        #expect(StayBehind.madeKey !== panel)
        EdgeSidebar.debugPageHasKeyboard = true
        EdgeSidebar.shared.hide(restoringFocus: true)
        #expect(!EdgeSidebar.shared.isShowing && tabs[1].host === controller)
        #expect(EdgeSidebar.debugRestoredApp != nil)
        #expect(StayBehind.madeKey === panel)
        // Still there with no slide to wait for, until the other app has come to the front.
        #expect(panel.isVisible)
    }

    /// Esc closes a focused sidebar with no page out and leaves the keyboard with the app that was in front before.
    @Test func escClosingTheFocusedPanelGivesTheKeyboardBack() throws {
        let front = NSRunningApplication.current
        EdgeSidebar.debugAppBeforePanel = front
        EdgeSidebar.debugRecordsRestore = true
        EdgeSidebar.debugPageHasKeyboard = true
        let (_, _, _, done) = panelWithTabs(["https://example.test/esc-panel-focus"])
        defer {
            done()
            EdgeSidebar.debugAppBeforePanel = nil
            EdgeSidebar.debugRestoredApp = nil
            EdgeSidebar.debugRecordsRestore = false
            EdgeSidebar.debugPageHasKeyboard = nil
        }
        let (panel, _) = try panelParts()
        panel.sendEvent(try keys("\u{1b}", code: 53, [], in: panel))
        #expect(!EdgeSidebar.shared.isShowing)
        #expect(EdgeSidebar.debugRestoredApp === front)
    }

    /// Clicking the gutter beside the card closes the panel and also leaves the keyboard where it was before.
    @Test func clickingBesideTheCardGivesTheKeyboardBack() throws {
        let front = NSRunningApplication.current
        EdgeSidebar.debugAppBeforePanel = front
        EdgeSidebar.debugRecordsRestore = true
        EdgeSidebar.debugPageHasKeyboard = true
        let (_, _, _, done) = panelWithTabs(["https://example.test/gutter-focus"])
        defer {
            done()
            EdgeSidebar.debugAppBeforePanel = nil
            EdgeSidebar.debugRestoredApp = nil
            EdgeSidebar.debugRecordsRestore = false
            EdgeSidebar.debugPageHasKeyboard = nil
        }
        let (panel, host) = try panelParts()
        host.layoutSubtreeIfNeeded()
        let gutter = NSPoint(x: host.onRight ? host.cardFrame.minX - 1 : host.cardFrame.maxX + 1,
                             y: host.cardFrame.midY)
        let click = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: host.convert(gutter, to: nil),
                                                    modifierFlags: [], timestamp: 0,
                                                    windowNumber: panel.windowNumber, context: nil, eventNumber: 0,
                                                    clickCount: 1, pressure: 1))
        host.mouseDown(with: click)
        #expect(!EdgeSidebar.shared.isShowing)
        #expect(EdgeSidebar.debugRestoredApp === front)
    }
}
