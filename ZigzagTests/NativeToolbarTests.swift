import AppKit
import Testing
@testable import Zigzag

/// The browser window's empty native toolbar shell (#1124): only browser windows carry it, it draws no chrome, and it
/// leaves the top bar's geometry, traffic lights and full-screen presentation as they were.
@MainActor
struct NativeToolbarTests {
    /// A browser window with a tab, laid out off screen.
    private func browserWindow(_ path: String) -> (BrowserWindowController, TabManager, Tab) {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = Tab(url: URL(string: "https://example.com/\(path)")!, title: "A", spaceID: space)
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
}
