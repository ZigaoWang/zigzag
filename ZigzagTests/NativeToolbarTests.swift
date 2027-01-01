import AppKit
import Testing
@testable import Zigzag

/// The browser window's empty native toolbar shell (#1124): only browser windows carry it, it draws no chrome, and it
/// leaves the top bar's geometry, traffic lights and full-screen presentation as they were.
@MainActor
@Suite(.serialized)
struct NativeToolbarTests {
    /// A browser window with a tab, laid out off screen.
    private func browserWindow(_ path: String, origin: String = "https://example.com") -> (BrowserWindowController, TabManager, Tab) {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = Tab(url: URL(string: "\(origin)/\(path)")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        controller.root.layoutSubtreeIfNeeded()
        return (controller, manager, tab)
    }

    /// Runs `body` with Borderless page set for this process only, then as it was.
    private func withBorderless(_ borderless: Bool, _ body: () throws -> Void) rethrows {
        let defaults = UserDefaults.standard
        let before = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = before
        arguments["borderlessPage"] = borderless
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(before, forName: UserDefaults.argumentDomain) }
        try body()
    }

    private func withAddressPlace(_ place: AddressBarPlace, _ body: () throws -> Void) rethrows {
        let before = BrowserRootView.addressBarPlace
        defer { if BrowserRootView.addressBarPlace != before { BrowserRootView.addressBarPlace = before } }
        BrowserRootView.addressBarPlace = place
        try body()
    }

    /// Runs `body` with Top bar size set to `size`, then puts the setting back and tells every window.
    private func withTopBarSize(_ size: TopBarSize, _ body: () throws -> Void) throws {
        let key = TopBarView.sizeKey, saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        }
        TopBarView.size = size
        try body()
    }

    /// Runs `body` with a scratch Developer Mode store, so localhost is a development site for this test only.
    private func withDeveloperDefaults(_ body: () throws -> Void) rethrows {
        let name = "NativeToolbarTests-\(UUID().uuidString)"
        let saved = DeveloperTools.defaults
        DeveloperTools.defaults = UserDefaults(suiteName: name)!
        defer {
            DeveloperTools.defaults.removeScratchSuite(name)
            DeveloperTools.defaults = saved
            DeveloperTools.changed.send()
        }
        try body()
    }

    private func show(_ window: NSWindow) {
        window.alphaValue = 0
        window.orderFrontRegardless()
    }

    private func topLefts(of window: NSWindow) -> [NSPoint] {
        [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }.map { button in
            let frame = button.convert(button.bounds, to: nil)
            return NSPoint(x: frame.minX, y: (window.contentView?.frame.height ?? 0) - frame.maxY)
        }
    }

    @Test func windowsUseAVisibleEmptyNativeToolbar() throws {
        let (first, manager, _) = browserWindow("toolbar-items")
        defer { first.window?.close(); manager.invalidate() }
        let (second, otherManager, _) = browserWindow("toolbar-items-2")
        defer { second.window?.close(); otherManager.invalidate() }

        let toolbar = try #require(first.browserWindow.toolbar)
        #expect(toolbar === first.browserWindow.nativeTitlebar?.toolbar)
        #expect(toolbar.isVisible)
        #expect(toolbar.displayMode == .iconOnly)
        #expect(!toolbar.allowsUserCustomization)
        #expect(!toolbar.autosavesConfiguration)
        #expect(toolbar.items.isEmpty)
        let identifiers = toolbar.delegate?.toolbarDefaultItemIdentifiers?(toolbar) ?? []
        #expect(identifiers.isEmpty)
        let allowed = toolbar.delegate?.toolbarAllowedItemIdentifiers?(toolbar) ?? []
        #expect(allowed.isEmpty)
        #expect(toolbar.delegate?.toolbar?(toolbar, itemForItemIdentifier: NSToolbarItem.Identifier("test"), willBeInsertedIntoToolbar: true) == nil)

        let other = try #require(second.browserWindow.toolbar)
        #expect(toolbar.identifier.rawValue != other.identifier.rawValue)
        #expect(toolbar.identifier.rawValue.hasPrefix("ZigzagBrowserToolbar."))
        #expect(first.browserWindow.nativeTitlebar !== second.browserWindow.nativeTitlebar)
    }

    @Test func nativeToolbarKeepsTheTopBarsGeometryAndFrame() throws {
        let rect = NSRect(x: -6000, y: 200, width: 900, height: 600)
        let baseline = BrowserWindow(contentRect: rect)
        defer { baseline.close() }
        let baselineInset = baseline.contentView?.safeAreaInsets.top ?? 0
        #expect(baseline.toolbar == nil)

        let (controller, manager, _) = browserWindow("geometry")
        defer { controller.window?.close(); manager.invalidate() }
        let window = controller.browserWindow
        #expect(window.topBarChromeInset == baselineInset)
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.autohidesBar = false
        root.layoutSubtreeIfNeeded()
        let screenInset = window.screen?.safeAreaInsets.top ?? 0

        for size in [TopBarSize.full, .compact] {
            try withTopBarSize(size) {
                root.layoutSubtreeIfNeeded()
                let expected = TopBarView.geometry(size: size, screenInset: screenInset, chromeInset: baselineInset)
                #expect(root.topBarGeometry.height == expected.height(for: size))
                #expect(abs(root.topBar.frame.height - expected.height(for: size)) < 0.01)
                #expect(abs(root.topBarGeometry.fullHeight - expected.fullHeight) < 0.01)
                #expect(abs(root.topBarGeometry.compactHeight - expected.compactHeight) < 0.01)
            }
        }
    }

    @Test func nativeToolbarDrawsNoChromeInTheBarBand() throws {
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("toolbar-render")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
            controller.placeAddress()
            root.layoutSubtreeIfNeeded()
            let frameView = try #require(window.contentView?.superview)
            frameView.layoutSubtreeIfNeeded()
            let lightsMaxX = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton]
                .compactMap { window.standardWindowButton($0) }
                .map { $0.convert($0.bounds, to: frameView).maxX }
                .max() ?? 0
            let bandHeight = min(90, frameView.bounds.height)
            let x = min(max(lightsMaxX + Tokens.Space.x4, 300), max(frameView.bounds.minX, frameView.bounds.maxX - 300))
            let band = NSRect(x: x, y: frameView.bounds.maxY - bandHeight, width: min(300, frameView.bounds.maxX - x), height: bandHeight)

            let toolbar = try #require(window.toolbar)
            toolbar.isVisible = false
            window.layoutIfNeeded()
            let hidden = try bandPixels(of: frameView, in: band)
            toolbar.isVisible = true
            window.layoutIfNeeded()
            let shown = try bandPixels(of: frameView, in: band)
            #expect(hidden.width == shown.width && hidden.height == shown.height)
            #expect(hidden.bytes == shown.bytes, "the visible empty toolbar painted pixels in the bar band")
        }
    }

    private func bandPixels(of view: NSView, in rect: NSRect) throws -> (bytes: [UInt8], width: Int, height: Int) {
        let rep = try #require(view.bitmapImageRepForCachingDisplay(in: rect))
        view.cacheDisplay(in: rect, to: rep)
        let data = try #require(rep.bitmapData)
        let perPixel = max(1, rep.bitsPerPixel / 8)
        let row = rep.pixelsWide * perPixel
        var bytes: [UInt8] = []
        bytes.reserveCapacity(row * rep.pixelsHigh)
        for y in 0..<rep.pixelsHigh {
            let start = data.advanced(by: y * rep.bytesPerRow)
            bytes.append(contentsOf: UnsafeBufferPointer(start: start, count: row))
        }
        return (bytes, rep.pixelsWide, rep.pixelsHigh)
    }

    @Test func nativeToolbarKeepsTheCustomTrafficLightPlacement() {
        for borderless in [true, false] {
            withBorderless(borderless) {
                let (controller, manager, _) = browserWindow("lights-\(borderless)")
                defer { controller.window?.close(); manager.invalidate() }
                let window = controller.browserWindow
                window.alphaValue = 0
                window.orderFrontRegardless()
                defer { window.orderOut(nil) }
                let root = controller.root
                root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
                for onRight in [false, true] {
                    for visible in [true, false] {
                        root.setSidebarOnRight(onRight, animated: false)
                        root.setSidebarVisible(visible, animated: false)
                        root.layoutSubtreeIfNeeded()
                        controller.layoutTrafficLights()
                        guard !window.trafficLightsHidden else { continue }
                        let placed = window.trafficLightOrigin
                        #expect(placed != nil)
                        #expect(topLefts(of: window).first == placed, "borderless \(borderless), right \(onRight), visible \(visible)")
                        let title = "Changed \(borderless)-\(onRight)-\(visible)"
                        window.title = title
                        window.layoutIfNeeded()
                        #expect(window.trafficLightOrigin == placed)
                        #expect(topLefts(of: window).first == placed, "after title layout: borderless \(borderless), right \(onRight), visible \(visible)")
                    }
                }
            }
        }
    }

    @Test func fullScreenHidesTheWindowsToolbarUntilWindowed() throws {
        let (controller, manager, _) = browserWindow("full-screen-toolbar")
        defer { controller.window?.close(); manager.invalidate() }
        let window = controller.browserWindow
        let toolbar = try #require(window.toolbar)
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.layoutSubtreeIfNeeded()
        let geometry = root.topBarGeometry
        #expect(toolbar.isVisible)

        for phase in [FullScreenPhase.entering, .fullScreen, .exiting] {
            window.fullScreenPhase = phase
            #expect(!toolbar.isVisible, "\(phase)")
            #expect(root.topBarGeometry == geometry, "\(phase)")
        }
        window.fullScreenPhase = .windowed
        #expect(toolbar.isVisible)
        #expect(root.topBarGeometry == geometry)
    }

    @Test func miniWindowsStayToolbarFree() throws {
        let baseline = BrowserWindow(contentRect: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { baseline.close() }
        let mini = MiniWindowController.open(url: URL(string: "https://example.test/native-toolbar-mini")!)
        defer { mini.window?.close() }
        let window = try #require(mini.window as? BrowserWindow)
        #expect(window.nativeTitlebar == nil)
        #expect(window.toolbar == nil)
        #expect((window.contentView?.safeAreaInsets.top ?? 0) == (baseline.contentView?.safeAreaInsets.top ?? 0))
        #expect((window.standardWindowButton(.closeButton)?.superview?.superview?.frame.height ?? 0)
            == (baseline.standardWindowButton(.closeButton)?.superview?.superview?.frame.height ?? 0))
        let live = TopBarView.geometry(for: window)
        let expected = TopBarView.geometry(screenInset: window.screen?.safeAreaInsets.top ?? 0,
                                           chromeInset: baseline.contentView?.safeAreaInsets.top ?? 0)
        #expect(live.fullHeight == expected.fullHeight && live.compactHeight == expected.compactHeight)
    }

    @Test func installedAppWindowsStayToolbarFree() throws {
        let baseline = BrowserWindow(contentRect: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { baseline.close() }
        let space = Library.shared.spaces[0].id
        let app = WebApp(id: UUID().uuidString, name: "Toolbar Check",
                         url: URL(string: "http://127.0.0.1:9/native-toolbar-app")!,
                         profileID: Library.shared.profileID(ofSpace: space), spaceID: space,
                         bundlePath: "/nonexistent/App.app", created: Date())
        WebAppWindowController.show(app)
        let controller = try #require(WebAppWindowController.controller(for: app.id))
        defer { controller.window?.close() }
        let window = try #require(controller.window as? BrowserWindow)
        #expect(window.nativeTitlebar == nil)
        #expect(window.toolbar == nil)
        #expect((window.contentView?.safeAreaInsets.top ?? 0) == (baseline.contentView?.safeAreaInsets.top ?? 0))
        #expect((window.standardWindowButton(.closeButton)?.superview?.superview?.frame.height ?? 0)
            == (baseline.standardWindowButton(.closeButton)?.superview?.superview?.frame.height ?? 0))
        let live = TopBarView.geometry(for: window)
        let expected = TopBarView.geometry(screenInset: window.screen?.safeAreaInsets.top ?? 0,
                                           chromeInset: baseline.contentView?.safeAreaInsets.top ?? 0)
        #expect(live.fullHeight == expected.fullHeight && live.compactHeight == expected.compactHeight)
    }

    // MARK: Autohide with the attached toolbar (#1123)

    private func center(_ view: NSView) -> NSPoint {
        view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow,
                       clicks: Int = 1, modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        let isDown = type == .leftMouseDown || type == .rightMouseDown
        return try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: modifiers,
                                               timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                               context: nil, eventNumber: 0, clickCount: isDown ? clicks : 0,
                                               pressure: isDown ? 1 : 0))
    }

    private func click(_ window: NSWindow, at point: NSPoint) throws {
        window.sendEvent(try mouse(.leftMouseDown, at: point, in: window))
        window.sendEvent(try mouse(.leftMouseUp, at: point, in: window))
    }

    private func autohideWindow(_ path: String) -> (BrowserWindowController, TabManager, Tab) {
        let (controller, manager, tab) = browserWindow(path)
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        controller.placeAddress()
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.autohidesBar = true
        root.layoutSubtreeIfNeeded()
        return (controller, manager, tab)
    }

    private func pointerAway(_ controller: BrowserWindowController) {
        let root = controller.root
        controller.debugPointerInWindow = root.convert(NSPoint(x: root.cardFrame.midX, y: root.cardFrame.midY), to: nil)
    }

    private func hideBar(_ controller: BrowserWindowController, tab: Tab) {
        let root = controller.root
        pointerAway(controller)
        let travel = root.autohideTravel(at: 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false, tab: tab)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false, tab: tab)
        #expect(root.autohideOffset(at: 0) == travel)
    }

    private func revealAtTop(_ controller: BrowserWindowController) {
        let root = controller.root
        let point = NSPoint(x: root.topBarFrame.midX, y: Tokens.Space.x2)
        controller.debugPointerInWindow = root.convert(point, to: nil)
        controller.pointerMoved(to: point)
        #expect(root.autohideOffset(at: 0) == 0)
    }

    @Test func hideAutomaticallyRevealTakesPointerMovesIntoTheRevealedBar() throws {
        try withAddressPlace(.autohide) {
            let (controller, manager, tab) = autohideWindow("autohide-pointer")
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            let travel = root.autohideTravel(at: 0)
            pointerAway(controller)
            controller.pageScrolled(to: 0, trusted: true, editing: false, tab: tab)
            controller.pageScrolled(to: travel * 2, trusted: true, editing: false, tab: tab)
            #expect(root.autohideOffset(at: 0) == travel && root.barPutAway)

            revealAtTop(controller)
            #expect(!root.barPutAway)
            let inside = NSPoint(x: root.topBarFrame.midX, y: root.topBarFrame.midY)
            controller.debugPointerInWindow = root.convert(inside, to: nil)
            controller.pointerMoved(to: inside)
            #expect(root.autohideOffset(at: 0) == 0 && !root.barPutAway)
            let back = controller.sidebar.backButton
            let onBack = back.convert(NSPoint(x: back.bounds.midX, y: back.bounds.midY), to: root)
            controller.debugPointerInWindow = root.convert(onBack, to: nil)
            controller.pointerMoved(to: onBack)
            #expect(root.autohideOffset(at: 0) == 0 && !root.barPutAway)
        }
    }

    @Test func hideAutomaticallyRevealedControlsAcceptClicksMenusAndDrags() throws {
        try withAddressPlace(.autohide) {
            let (controller, manager, tab) = autohideWindow("autohide-controls")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            window.alphaValue = 0
            window.orderFrontRegardless()
            defer { window.orderOut(nil) }
            hideBar(controller, tab: tab)
            revealAtTop(controller)
            root.layoutSubtreeIfNeeded()

            let pill = root.topBar.pill
            #expect(!pill.isHidden)
            try click(window, at: center(pill))
            #expect(controller.commandBar.isVisible)
            controller.commandBar.debugEscape()

            let reload = controller.sidebar.reloadButton
            #expect(reload.isEnabled)
            let oldReload = reload.onClick
            var reloadClicks = 0
            reload.onClick = { _ in reloadClicks += 1 }
            defer { reload.onClick = oldReload }
            try click(window, at: center(reload))
            #expect(reloadClicks == 1)

            let toggle = controller.sidebar.sidebarButton
            let oldToggle = toggle.onClick
            var toggleClicks = 0
            toggle.onClick = { _ in toggleClicks += 1 }
            defer { toggle.onClick = oldToggle }
            try click(window, at: center(toggle))
            #expect(toggleClicks == 1)

            let address = controller.sidebar.address
            var pinClicks = 0
            let pin = AddressView.Pin(id: "autohide-band-pin", image: nil, label: "Pin",
                                      action: { _ in pinClicks += 1 }, menu: { nil })
            address.setPins([pin], animated: false)
            root.layoutSubtreeIfNeeded()
            let pinButton = try #require(address.pinButton(for: "autohide-band-pin"))
            #expect(!pinButton.isHidden)
            try click(window, at: center(pinButton))
            #expect(pinClicks == 1)

            window.sendEvent(try mouse(.rightMouseDown, at: center(toggle), in: window))
            let menu = try #require(MenuPanel.current)
            window.sendEvent(try mouse(.rightMouseUp, at: center(toggle), in: window))
            menu.close(animated: false)

            try withTopBarSize(.full) {
                revealAtTop(controller)
                root.layoutSubtreeIfNeeded()
                let grip = root.topBar.grip
                let point = center(grip)
                #expect(window.debugTitlebarTarget(at: point) === grip)
                window.sendEvent(try mouse(.leftMouseDown, at: point, in: window))
                #expect(grip.isDragging)
                let rootPoint = root.convert(point, from: nil)
                let moved = root.convert(NSPoint(x: rootPoint.x, y: rootPoint.y + 2), to: nil)
                window.sendEvent(try mouse(.leftMouseDragged, at: moved, in: window))
                window.sendEvent(try mouse(.leftMouseUp, at: moved, in: window))
                #expect(!grip.isDragging)
                #expect(root.topBar.previewHeight == nil)
            }
        }
    }

    @Test func hideAutomaticallyRevealsAgainAfterANewScrollDownAndScrollUp() throws {
        try withAddressPlace(.autohide) {
            let (controller, manager, tab) = autohideWindow("autohide-again")
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            let travel = root.autohideTravel(at: 0)
            pointerAway(controller)
            controller.pageScrolled(to: 0, trusted: true, editing: false, tab: tab)
            controller.pageScrolled(to: travel * 2, trusted: true, editing: false, tab: tab)
            #expect(root.autohideOffset(at: 0) == travel)
            revealAtTop(controller)
            #expect(!root.barPutAway)

            pointerAway(controller)
            controller.pageScrolled(to: travel * 4, by: travel * 2, trusted: true, editing: false, tab: tab)
            #expect(root.autohideOffset(at: 0) == travel)
            #expect(root.barPutAway)
            controller.pageScrolled(to: 0, by: -travel * 4, trusted: true, editing: false, tab: tab)
            #expect(root.autohideOffset(at: 0) == 0)
            #expect(!root.barPutAway)
        }
    }

    @Test func hideAutomaticallyRevealWorksInSplitPanes() throws {
        try withAddressPlace(.autohide) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            let tabs = [Tab(url: URL(string: "https://example.com/autohide-split/0")!, title: "A", spaceID: space),
                        Tab(url: URL(string: "https://example.com/autohide-split/1")!, title: "B", spaceID: space)]
            manager.adopt(tabs, in: space)
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[0])
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
            defer { controller.window?.close() }
            let root = controller.root
            root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
            controller.placeAddress()
            root.showsTopBar = true
            root.barHoldsAddress = true
            root.autohidesBar = true
            root.setTiles(manager.split(for: tabs[0])?.shape, animated: false)
            root.layoutSubtreeIfNeeded()
            let travel0 = root.autohideTravel(at: 0)
            let travel1 = root.autohideTravel(at: 1)
            #expect(travel0 > 0 && travel1 > 0)

            pointerAway(controller)
            controller.pageScrolled(to: 0, trusted: true, editing: false, inPane: 0, tab: tabs[0])
            controller.pageScrolled(to: travel0 * 2, trusted: true, editing: false, inPane: 0, tab: tabs[0])
            #expect(root.autohideOffset(at: 0) == travel0)
            #expect(root.autohideOffset(at: 1) == 0)
            let top = NSPoint(x: root.topBarFrame.midX, y: Tokens.Space.x2)
            controller.debugPointerInWindow = root.convert(top, to: nil)
            controller.pointerMoved(to: top)
            #expect(root.autohideOffset(at: 0) == 0 && root.autohideOffset(at: 1) == 0)

            pointerAway(controller)
            controller.pageScrolled(to: 0, trusted: true, editing: false, inPane: 1, tab: tabs[1])
            controller.pageScrolled(to: travel1 * 2, trusted: true, editing: false, inPane: 1, tab: tabs[1])
            #expect(root.autohideOffset(at: 0) == 0)
            #expect(root.autohideOffset(at: 1) == travel1)
            controller.debugPointerInWindow = root.convert(top, to: nil)
            controller.pointerMoved(to: top)
            #expect(root.autohideOffset(at: 1) == 0)
        }
    }

    @Test func fullScreenTitlebarRevealKeepsTheNativeToolbarOutOfTheWay() throws {
        try withAddressPlace(.autohide) {
            let (controller, manager, _) = autohideWindow("fullscreen-reveal")
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            let window = controller.browserWindow
            let travel = root.autohideTravel(at: 0)
            root.setAutohideOffset(travel, at: 0)
            try #require(root.barPutAway)

            window.fullScreenPhase = .fullScreen
            root.debugFullScreen = true
            root.layoutSubtreeIfNeeded()
            let geometry = root.topBarGeometry
            let frame = root.topBarFrame
            #expect(window.toolbar?.isVisible == false)

            controller.fullScreenTitlebarVisibilityChanged(true)
            #expect(root.autohideOffset(at: 0) == 0)
            #expect(window.toolbar?.isVisible == false)
            #expect(root.topBarGeometry == geometry && root.topBarFrame == frame)

            controller.fullScreenTitlebarVisibilityChanged(false)
            #expect(root.autohideOffset(at: 0) == travel)
            #expect(window.toolbar?.isVisible == false)
            #expect(root.topBarGeometry == geometry && root.topBarFrame == frame)

            window.fullScreenPhase = .windowed
            root.debugFullScreen = nil
            root.layoutSubtreeIfNeeded()
            #expect(window.toolbar?.isVisible == true)
        }
    }

    // MARK: Native-toolbar parity across the current top bar (#1124)

    private func emptyBarPoint(in root: BrowserRootView, window: BrowserWindow) -> NSPoint? {
        let maxY = min(root.bounds.maxY, max(root.titlebarBandMaxY, root.bounds.minY + 2))
        for y in stride(from: root.bounds.minY + 1, through: maxY - 1, by: 2) {
            for x in stride(from: root.bounds.minX + 2, to: root.bounds.maxX - 2, by: 3) {
                let rootPoint = NSPoint(x: x, y: y)
                guard root.hitTest(rootPoint) === root.topBar else { continue }
                let point = root.convert(rootPoint, to: nil)
                if window.titlebarBand.isPointInBand(point), TouchTargets.point(for: point, in: window) == nil { return point }
            }
        }
        return nil
    }

    @Test func nativeToolbarKeepsBothTopBarSizesAndCollapsePeekStates() throws {
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("parity-sizes")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            let oldCollapsed = BrowserRootView.topBarCollapsed
            defer { BrowserRootView.topBarCollapsed = oldCollapsed }
            let reduce = Tokens.Motion.debugReduceMotion
            defer { Tokens.Motion.debugReduceMotion = reduce }
            Tokens.Motion.debugReduceMotion = true

            for size in [TopBarSize.full, .compact] {
                try withTopBarSize(size) {
                    root.layoutSubtreeIfNeeded()
                    #expect(root.topBarGeometry.height == root.topBarGeometry.height(for: size))
                    #expect(abs(root.topBar.frame.height - root.topBarGeometry.height(for: size)) < 0.01)
                    let back = controller.sidebar.backButton
                    #expect(window.debugTitlebarTarget(at: center(back)) === back)
                }
            }

            BrowserRootView.topBarCollapsed = true
            controller.placeAddress()
            root.layoutSubtreeIfNeeded()
            let peekFrame = TopBarPeek.frame(in: root.bounds, bar: root.topBarFrame)
            let peekPoint = NSPoint(x: peekFrame.midX, y: peekFrame.minY + 1)
            root.updateTopBarPeek(at: peekPoint)
            #expect(!root.topBarPeek.isHidden)
            let peekWindowPoint = root.convert(NSPoint(x: root.topBarPeek.frame.midX, y: root.topBarPeek.frame.midY), to: nil)
            #expect(window.debugTitlebarTarget(at: peekWindowPoint) === root.topBarPeek)
            let peekRootPoint = root.convert(peekWindowPoint, from: nil)
            let pulled = root.convert(NSPoint(x: peekRootPoint.x, y: peekRootPoint.y + TopBarCollapseDrag.threshold + 1), to: nil)
            window.sendEvent(try mouse(.leftMouseDown, at: peekWindowPoint, in: window))
            window.sendEvent(try mouse(.leftMouseDragged, at: pulled, in: window))
            window.sendEvent(try mouse(.leftMouseUp, at: pulled, in: window))
            #expect(!BrowserRootView.topBarCollapsed)
            root.layoutSubtreeIfNeeded()

            try withTopBarSize(.compact) {
                root.layoutSubtreeIfNeeded()
                let grip = root.topBar.grip
                let point = center(grip)
                #expect(window.debugTitlebarTarget(at: point) === grip)
                window.sendEvent(try mouse(.leftMouseDown, at: point, in: window, clicks: 2))
                window.sendEvent(try mouse(.leftMouseUp, at: point, in: window))
                #expect(TopBarView.size == .full)
                root.layoutSubtreeIfNeeded()
                let fullPoint = center(grip)
                window.sendEvent(try mouse(.leftMouseDown, at: fullPoint, in: window))
                let rootPoint = root.convert(fullPoint, from: nil)
                let moved = root.convert(NSPoint(x: rootPoint.x, y: rootPoint.y - 5), to: nil)
                window.sendEvent(try mouse(.leftMouseDragged, at: moved, in: window))
                #expect(root.topBar.previewHeight != nil)
                window.sendEvent(try mouse(.leftMouseUp, at: moved, in: window))
                #expect(root.topBarGeometry.size == .compact)
            }
        }
    }

    @Test func nativeToolbarKeepsBookmarksBarAndPullOut() async throws {
        await BookmarkStoreTests.loaded()
        let restore = BookmarksBarTests.preparePull(place: .always, size: .compact)
        defer { restore() }
        let (controller, manager, _) = browserWindow("parity-bookmarks")
        defer { controller.window?.close(); manager.invalidate() }
        let window = controller.browserWindow
        let root = controller.root
        controller.placeAddress()
        root.layoutSubtreeIfNeeded()
        BookmarksBarTests.fill(controller, 2)
        BookmarksBar.isShown = true
        root.layoutSubtreeIfNeeded()
        #expect(!root.bookmarksBar.isHidden)
        let chip = try #require(root.bookmarksBar.chips.first)
        #expect(root.titlebarBandMaxY >= root.bookmarksBar.frame.maxY - 0.5)
        let oldChipClick = chip.onClick
        var chipClicks = 0
        chip.onClick = { _ in chipClicks += 1 }
        defer { chip.onClick = oldChipClick }
        try click(window, at: center(chip))
        #expect(chipClicks == 1)

        BookmarksBar.isShown = false
        root.layoutSubtreeIfNeeded()
        #expect(root.bookmarksBar.isHidden)
        let geometry = root.topBarGeometry
        let bar = root.topBar.frame
        let gripRoot = root.topBar.convert(root.topBar.grip.bounds, to: root)
        let startRoot = NSPoint(x: gripRoot.midX, y: gripRoot.midY)
        let threshold = startRoot.y + (geometry.fullHeight - bar.height) + BrowserRootView.bookmarksPullThreshold
        let start = root.convert(startRoot, to: nil)
        let past = root.convert(NSPoint(x: startRoot.x, y: threshold + 20), to: nil)
        let release = root.convert(NSPoint(x: startRoot.x, y: threshold + 1), to: nil)
        #expect(window.debugTitlebarTarget(at: start) === root.topBar.grip)
        window.sendEvent(try mouse(.leftMouseDown, at: start, in: window))
        window.sendEvent(try mouse(.leftMouseDragged, at: past, in: window))
        #expect(root.topBar.grip.offersBookmarksBar)
        window.sendEvent(try mouse(.leftMouseUp, at: release, in: window))
        root.layoutSubtreeIfNeeded()
        #expect(BookmarksBar.isShown && root.showsBookmarksBar && !root.bookmarksBar.isHidden)
        #expect(abs(root.topBar.frame.height - root.topBarGeometry.fullHeight) < 0.5)
        #expect(root.bookmarksBar.chips.count == 2)
    }

    @Test func nativeToolbarCoversSidebarPlacesAndSplitStrips() throws {
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("parity-sidebar")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            for onRight in [false, true] {
                root.setSidebarOnRight(onRight, animated: false)
                root.setSidebarVisible(true, animated: false)
                controller.placeAddress()
                root.layoutSubtreeIfNeeded()
                controller.layoutTrafficLights()
                #expect(window.debugTitlebarTarget(at: center(controller.sidebar.sidebarButton)) === controller.sidebar.sidebarButton)
                #expect(window.debugTitlebarTarget(at: center(controller.sidebar.backButton)) === controller.sidebar.backButton)
                let address = controller.sidebar.address
                let addressTarget = window.debugTitlebarTarget(at: center(address))
                #expect(addressTarget === address || addressTarget?.isDescendant(of: address) == true)
            }
            root.setSidebarOnRight(false, animated: false)
            root.setSidebarVisible(false, animated: false)
            controller.placeAddress()
            root.layoutSubtreeIfNeeded()
            controller.layoutTrafficLights()
            let barToggle = root.topBar.sidebarButton
            #expect(!barToggle.isHidden)
            #expect(window.debugTitlebarTarget(at: center(barToggle)) === barToggle)

            root.holdReveal = true
            root.reveal(true)
            root.layoutSubtreeIfNeeded()
            controller.layoutTrafficLights()
            #expect(root.isSidebarFloatingVisible)
            let floatingToggle = controller.sidebar.sidebarButton
            let floatingTarget = window.debugTitlebarTarget(at: center(floatingToggle))
            #expect(floatingTarget === floatingToggle || floatingTarget?.isDescendant(of: floatingToggle) == true)
            root.holdReveal = false
            root.reveal(false)
            root.layoutSubtreeIfNeeded()

            let space = Library.shared.spaces[0].id
            let splitManager = TabManager(spaceID: space)
            defer { splitManager.invalidate() }
            let tabs = [Tab(url: URL(string: "https://example.com/parity-split/0")!, title: "A", spaceID: space),
                        Tab(url: URL(string: "https://example.com/parity-split/1")!, title: "B", spaceID: space)]
            splitManager.adopt(tabs, in: space)
            splitManager.makeSplit(tabs[0], with: tabs[1])
            splitManager.select(tabs[0])
            let split = BrowserWindowController(tabManager: splitManager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
            defer { split.window?.close() }
            let splitRoot = split.root
            splitRoot.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
            split.placeAddress()
            splitRoot.setTiles(splitManager.split(for: tabs[0])?.shape, animated: false)
            splitRoot.layoutSubtreeIfNeeded()
            let header = splitRoot.card.header
            #expect(header.isInBar)
            let reload = header.reload
            #expect(reload.isEnabled && !reload.isHidden)
            let oldReload = reload.onClick
            var reloadClicks = 0
            reload.onClick = { _ in reloadClicks += 1 }
            defer { reload.onClick = oldReload }
            #expect(split.browserWindow.debugTitlebarTarget(at: center(reload)) === reload)
            try click(split.browserWindow, at: center(reload))
            #expect(reloadClicks == 1)
        }
    }

    @Test func nativeToolbarKeepsPageColorAndDeveloperBarTools() throws {
        try withDeveloperDefaults {
            try withAddressPlace(.always) {
                let (controller, manager, tab) = browserWindow("parity-developer", origin: "http://localhost")
                defer { controller.window?.close(); manager.invalidate() }
                let window = controller.browserWindow
                let root = controller.root
                show(window)
                defer { window.orderOut(nil) }
                #expect(tab.isDevelopment)
                tab.developer.size = CGSize(width: 393, height: 852)
                let tools = DeveloperBarTools()
                tools.show(tab, in: controller)
                root.topBar.accessory = tools
                root.layoutSubtreeIfNeeded()
                tools.layoutSubtreeIfNeeded()

                root.topBar.pageColor = .systemBlue
                root.layoutSubtreeIfNeeded()
                #expect(root.topBar.pageColor == .systemBlue)
                #expect(tools.isOnPage)

                let buttons = tools.subviews.compactMap { $0 as? IconButton }.filter { !$0.isHidden }
                let tool = try #require(buttons.first)
                let oldTool = tool.onClick
                var toolClicks = 0
                tool.onClick = { _ in toolClicks += 1 }
                defer { tool.onClick = oldTool }
                #expect(window.debugTitlebarTarget(at: center(tool)) === tool)
                try click(window, at: center(tool))
                #expect(toolClicks == 1)

                let readout = try #require(tools.subviews.compactMap { $0 as? PageSizeReadout }.first)
                #expect(!readout.isHidden)
                let fields = readout.subviews.compactMap { $0 as? PageSideField }.sorted { $0.frame.minX < $1.frame.minX }
                #expect(fields.count == 2)
                let widthField = fields[0]
                #expect(window.debugTitlebarTarget(at: center(widthField)) === widthField)
                try click(window, at: center(widthField))
                #expect(widthField.currentEditor() != nil)
                _ = widthField.abortEditing()
            }
        }
    }

    @Test func nativeToolbarKeepsExtensionPinsAndMenus() throws {
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("parity-extensions")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            let address = controller.sidebar.address
            var clicks = 0
            func pin(_ id: String) -> AddressView.Pin {
                AddressView.Pin(id: id, image: nil, label: id, action: { _ in if id == "a" { clicks += 1 } }, menu: {
                    let menu = NSMenu(title: id)
                    menu.addItem(withTitle: "Extension (id)", action: nil, keyEquivalent: "")
                    return menu
                })
            }
            address.setPins([pin("a"), pin("b")], animated: false)
            root.layoutSubtreeIfNeeded()
            address.layoutSubtreeIfNeeded()
            let a = try #require(address.pinButton(for: "a"))
            let b = try #require(address.pinButton(for: "b"))
            #expect(!a.isHidden && !b.isHidden)
            #expect(window.debugTitlebarTarget(at: center(a)) === a)
            try click(window, at: center(a))
            #expect(clicks == 1)

            let popup = controller.popupAnchor(forPin: "b")
            #expect(popup.view === address)
            #expect(popup.rect == b.frame)

            let probe = try mouse(.rightMouseDown, at: center(a), in: window)
            #expect(a.menu(for: probe)?.items.map(\.title) == ["Extension a"])
            let oldDraws = a.drawsMenu, oldRight = a.onRightClick
            a.drawsMenu = true
            a.onRightClick = { _ in
                let menu = NSMenu(title: "a")
                menu.addItem(withTitle: "Extension a", action: nil, keyEquivalent: "")
                return menu
            }
            defer { a.drawsMenu = oldDraws; a.onRightClick = oldRight }
            window.sendEvent(try mouse(.rightMouseDown, at: center(a), in: window))
            let menu = try #require(MenuPanel.current)
            window.sendEvent(try mouse(.rightMouseUp, at: center(a), in: window))
            menu.close(animated: false)
        }
    }

    @Test func nativeToolbarKeepsKeyboardAccessibilityAndFocusOrder() throws {
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("parity-accessibility")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            let access = InteractiveView.debugKeyboardAccess
            InteractiveView.debugKeyboardAccess = true
            defer { InteractiveView.debugKeyboardAccess = access }
            window.recalculateKeyViewLoop()
            #expect(root.topBar.accessibilityRole() == .toolbar)
            #expect(root.topBar.grip.accessibilityRole() == .slider)
            #expect(window.toolbar?.isVisible == true)
            #expect(window.toolbar?.items.isEmpty == true)
            let reload = controller.sidebar.reloadButton
            #expect(reload.isEnabled)
            #expect(reload.acceptsFirstResponder)
            #expect(window.makeFirstResponder(reload))
            #expect(window.firstResponder === reload)
            let next = try #require(reload.nextValidKeyView)
            #expect(next !== reload && next.isDescendant(of: root.topBar))
        }
    }

    @Test func nativeToolbarKeepsTrafficLightsAndWindowDragParity() throws {
        let key = "AppleActionOnDoubleClick"
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: key)
        defaults.set("Zoom", forKey: key)
        defer {
            if let saved { defaults.set(saved, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("parity-drag")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            controller.layoutTrafficLights()
            root.layoutSubtreeIfNeeded()
            for style in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                let button = try #require(window.standardWindowButton(style))
                #expect(window.trafficLight(at: center(button)) === button)
                #expect(window.debugTitlebarTarget(at: center(button)) == nil)
                if case .native(let view) = window.titlebarBand.resolve(at: center(button)) {
                    #expect(view === button)
                } else {
                    Issue.record("traffic light did not resolve native")
                }
            }
            var drags = 0
            #if DEBUG
            window.debugDrag = { _ in drags += 1 }
            #endif
            let point = try #require(emptyBarPoint(in: root, window: window))
            window.sendEvent(try mouse(.leftMouseDown, at: point, in: window))
            window.sendEvent(try mouse(.leftMouseUp, at: point, in: window))
            #expect(drags == 1)
            let beforeZoom = window.isZoomed, beforeFrame = window.frame
            window.sendEvent(try mouse(.leftMouseDown, at: point, in: window, clicks: 2))
            window.sendEvent(try mouse(.leftMouseUp, at: point, in: window))
            #expect(window.isZoomed != beforeZoom || window.frame != beforeFrame)
        }
    }

    // MARK: Attached-toolbar #1083 regression coverage

    @Test func attachedNativeToolbarKeepsTheFullScreenTitlebarBackdropAndLights() throws {
        let (controller, manager, _) = browserWindow("attached-1083-backdrop")
        defer { controller.window?.close(); manager.invalidate() }
        let window = controller.browserWindow
        let root = controller.root
        show(window)
        defer { window.orderOut(nil) }
        controller.layoutTrafficLights()
        root.layoutSubtreeIfNeeded()
        window.layoutIfNeeded()
        let close = try #require(window.standardWindowButton(.closeButton))
        let bar = try #require(close.superview)
        let container = try #require(bar.superview)
        container.layoutSubtreeIfNeeded()
        #expect(container.bounds.width > 0)
        let lights = try [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].map { style in
            try #require(window.standardWindowButton(style))
        }
        func visibleBackdrops() -> [NSView] {
            container.subviews.filter { view in
                view !== bar && !view.isHidden && view.frame.minX <= container.bounds.minX && view.frame.maxX >= container.bounds.maxX
                    && !self.containsControl(view)
            }
        }
        let backdrops = visibleBackdrops()
        #expect(!backdrops.isEmpty, "the attached window's titlebar container exposes backdrop or separator views")
        #expect(lights.allSatisfy { !$0.isHidden && window.trafficLight(at: center($0)) === $0 })
        #expect(window.titlebarAppearsTransparent)
        #expect(window.fullScreenPhase == .windowed)
        let geometry = root.topBarGeometry
        window.debugActsFullScreenTitlebar = true
        window.fullScreenPhase = .fullScreen
        #expect(window.toolbar?.isVisible == false)
        #expect(window.titlebarAppearsTransparent)
        #expect(root.topBarGeometry == geometry)
        #expect(backdrops.allSatisfy(\.isHidden))
        #expect(visibleBackdrops().isEmpty)
        #expect(!bar.isHidden && lights.allSatisfy { !$0.isHidden && window.trafficLight(at: center($0)) === $0 })
        window.fullScreenPhase = .windowed
        window.debugActsFullScreenTitlebar = false
        #expect(window.toolbar?.isVisible == true)
        #expect(backdrops.allSatisfy { !$0.isHidden })
        #expect(!visibleBackdrops().isEmpty)
        #expect(!bar.isHidden && lights.allSatisfy { !$0.isHidden && window.trafficLight(at: center($0)) === $0 })
        #expect(root.topBarGeometry == geometry)
    }

    private func containsControl(_ view: NSView) -> Bool {
        view is NSControl || view.subviews.contains { containsControl($0) }
    }

    @Test func attachedNativeToolbarKeepsFullScreenTitlebarRevealAndRestore() throws {
        try withAddressPlace(.autohide) {
            let (controller, manager, tab) = autohideWindow("attached-1083-reveal")
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            let window = controller.browserWindow
            let travel = root.autohideTravel(at: 0)
            pointerAway(controller)
            controller.pageScrolled(to: 0, trusted: true, editing: false, tab: tab)
            controller.pageScrolled(to: travel * 2, trusted: true, editing: false, tab: tab)
            #expect(root.autohideOffset(at: 0) == travel && root.barPutAway)

            window.fullScreenPhase = .fullScreen
            root.debugFullScreen = true
            root.layoutSubtreeIfNeeded()
            #expect(window.toolbar?.isVisible == false)
            controller.fullScreenTitlebarVisibilityChanged(true)
            #expect(root.autohideOffset(at: 0) == 0)
            #expect(window.toolbar?.isVisible == false)
            controller.fullScreenTitlebarVisibilityChanged(false)
            #expect(root.autohideOffset(at: 0) == travel)
            #expect(window.toolbar?.isVisible == false)
            window.fullScreenPhase = .windowed
            root.debugFullScreen = nil
            root.layoutSubtreeIfNeeded()
            #expect(window.toolbar?.isVisible == true)
            #expect(root.autohideOffset(at: 0) == travel)
        }
    }
}
