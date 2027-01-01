import AppKit
import Testing
import WebKit
@testable import Zigzag

/// The single generic titlebar-band resolver and router (#1124).
@MainActor
@Suite(.serialized)
struct TitlebarBandTests {
    private func browserWindow(_ path: String, tabs: Int = 1, split: Bool = false) -> (BrowserWindowController, TabManager, [Tab]) {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let made = (0..<tabs).map { index in
            Tab(url: URL(string: "https://example.com/\(path)/\(index)")!, title: "\(index)", spaceID: space)
        }
        manager.adopt(made, in: space)
        if split, made.count > 1 { manager.makeSplit(made[0], with: made[1]) }
        manager.select(made[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        controller.placeAddress()
        if split, made.count > 1 { root.setTiles(manager.split(for: made[0])?.shape, animated: false) }
        root.layoutSubtreeIfNeeded()
        return (controller, manager, made)
    }

    private func withAddressPlace(_ place: AddressBarPlace, _ body: () throws -> Void) rethrows {
        let before = BrowserRootView.addressBarPlace
        defer { if BrowserRootView.addressBarPlace != before { BrowserRootView.addressBarPlace = before } }
        BrowserRootView.addressBarPlace = place
        try body()
    }

    private func attach(_ control: BandTestControl, to root: BrowserRootView) {
        root.topBar.accessory = control
        root.layoutSubtreeIfNeeded()
        control.layoutSubtreeIfNeeded()
    }

    private func center(_ view: NSView) -> NSPoint {
        view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    }

    private func event(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow, clicks: Int = 1,
                       modifiers: NSEvent.ModifierFlags = [], button: Int? = nil) throws -> NSEvent {
        let isDown = type == .leftMouseDown || type == .rightMouseDown || type == .otherMouseDown
        let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: modifiers,
                                                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                    context: nil, eventNumber: 0, clickCount: isDown ? clicks : 0,
                                                    pressure: isDown ? 1 : 0))
        guard let button else { return event }
        guard let cg = event.cgEvent?.copy() else { return event }
        cg.setIntegerValueField(.mouseEventButtonNumber, value: Int64(button))
        return NSEvent(cgEvent: cg) ?? event
    }

    private func click(_ window: NSWindow, at point: NSPoint, clicks: Int = 1, modifiers: NSEvent.ModifierFlags = []) throws {
        window.sendEvent(try event(.leftMouseDown, at: point, in: window, clicks: clicks, modifiers: modifiers))
        window.sendEvent(try event(.leftMouseUp, at: point, in: window, modifiers: modifiers))
    }

    private func show(_ window: NSWindow) {
        window.alphaValue = 0
        window.orderFrontRegardless()
    }

    private func expectTarget(_ window: BrowserWindow, at view: NSView, is expected: NSView, _ what: String) {
        let target = window.debugTitlebarTarget(at: center(view))
        #expect(target === expected || target?.isDescendant(of: expected) == true, "\(what)")
    }

    private func findEmptyPoint(in root: BrowserRootView, window: BrowserWindow, matching: (NSView?) -> Bool) -> NSPoint? {
        let maxY = min(root.bounds.maxY, max(root.titlebarBandMaxY, root.bounds.minY + 2))
        for y in stride(from: root.bounds.minY + 1, through: maxY - 1, by: 2) {
            for x in stride(from: root.bounds.minX + 2, to: root.bounds.maxX - 2, by: 3) {
                let rootPoint = NSPoint(x: x, y: y)
                guard matching(root.hitTest(rootPoint)) else { continue }
                let point = root.convert(rootPoint, to: nil)
                if window.titlebarBand.isPointInBand(point), TouchTargets.point(for: point, in: window) == nil { return point }
            }
        }
        return nil
    }

    @Test func oneResolverReachesEveryControlInTheTopBarBand() async throws {
        await BookmarkStoreTests.loaded()
        let restoreBookmarks = BookmarksBarTests.showing(true)
        defer { restoreBookmarks() }
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("resolver-top")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            let accessory = BandTestControl(frame: .zero)
            attach(accessory, to: root)
            BookmarksBarTests.fill(controller, 2)
            controller.placeAddress()
            root.layoutSubtreeIfNeeded()
            root.bookmarksBar.layoutSubtreeIfNeeded()

            let back = controller.sidebar.backButton
            let pill = root.topBar.pill
            let address = controller.sidebar.address
            expectTarget(window, at: back, is: back, "back button")
            expectTarget(window, at: pill, is: pill, "address pill")
            expectTarget(window, at: address, is: address, "address field")
            expectTarget(window, at: accessory, is: accessory, "bar accessory")
            expectTarget(window, at: controller.sidebar.sidebarButton, is: controller.sidebar.sidebarButton, "sidebar top row")
            let chip = try #require(root.bookmarksBar.chips.first)
            expectTarget(window, at: chip, is: chip, "bookmark chip")

            let (split, splitManager, _) = browserWindow("resolver-split", tabs: 2, split: true)
            defer { split.window?.close(); splitManager.invalidate() }
            split.placeAddress()
            split.root.layoutSubtreeIfNeeded()
            let header = split.root.card.header
            #expect(header.isInBar)
            expectTarget(split.browserWindow, at: header.back, is: header.back, "pane strip in bar")
            #expect(split.root.titlebarBandMaxY >= header.convert(header.bounds, to: split.root).maxY - 0.5)
        }
    }

    @Test func rightClickAndControlClickOpenTheControlsMenus() throws {
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("menus")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            show(window)
            defer { window.orderOut(nil) }
            let button = controller.sidebar.sidebarButton
            let point = center(button)
            let titles = controller.sidebarFormsMenu().items.map(\.title)
            #expect(titles.count == 3)

            window.sendEvent(try event(.rightMouseDown, at: point, in: window))
            let rightMenu = try #require(MenuPanel.current)
            window.sendEvent(try event(.rightMouseUp, at: point, in: window))
            rightMenu.close(animated: false)
            #expect(MenuPanel.current == nil)

            window.sendEvent(try event(.leftMouseDown, at: point, in: window, modifiers: .control))
            let controlMenu = try #require(MenuPanel.current)
            #expect(controlMenu !== rightMenu)
            window.sendEvent(try event(.leftMouseUp, at: point, in: window, modifiers: .control))
            controlMenu.close(animated: false)
            #expect(MenuPanel.current == nil)
        }
    }

    @Test func controlClickDoesNotOpenADisabledControlsMenu() throws {
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("disabled-menu")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            show(window)
            defer { window.orderOut(nil) }
            let control = BandTestControl(frame: .zero)
            var menuRequests = 0
            control.onRightClick = { _ in
                menuRequests += 1
                return NSMenu(title: "Disabled")
            }
            control.isEnabled = false
            attach(control, to: root)
            let point = center(control)
            window.sendEvent(try event(.leftMouseDown, at: point, in: window, modifiers: .control))
            window.sendEvent(try event(.leftMouseUp, at: point, in: window, modifiers: .control))
            #expect(menuRequests == 0)
            #expect(MenuPanel.current == nil)
        }
    }

    @Test func middleClickAndDragsFollowThePressedControl() throws {
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("middle-drag")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            let control = BandTestControl(frame: .zero)
            attach(control, to: root)
            var leftClicks = 0, middleClicks = 0
            control.onClick = { _ in leftClicks += 1 }
            control.onMiddleClick = { middleClicks += 1 }
            let point = center(control)
            #expect(window.debugTitlebarTarget(at: point) === control)

            window.sendEvent(try event(.otherMouseDown, at: point, in: window, button: 2))
            window.sendEvent(try event(.otherMouseUp, at: point, in: window, button: 2))
            #expect(middleClicks == 1)
            #expect(Array(control.events.suffix(2)) == [.otherMouseDown, .otherMouseUp])

            control.events.removeAll()
            let moved = NSPoint(x: point.x + 2, y: point.y)
            window.sendEvent(try event(.leftMouseDown, at: point, in: window))
            window.sendEvent(try event(.leftMouseDragged, at: moved, in: window))
            window.sendEvent(try event(.leftMouseUp, at: moved, in: window))
            #expect(control.events == [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
            #expect(leftClicks == 1)

            control.events.removeAll()
            window.sendEvent(try event(.rightMouseDown, at: point, in: window))
            window.sendEvent(try event(.rightMouseDragged, at: moved, in: window))
            window.sendEvent(try event(.rightMouseUp, at: moved, in: window))
            #expect(control.events == [.rightMouseDown, .rightMouseDragged, .rightMouseUp])
        }
    }

    @Test func dragAndReleaseOutsideTheBandStillEndsAtThePressTarget() throws {
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("drag-out")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            let control = BandTestControl(frame: .zero)
            attach(control, to: root)
            var clicks = 0, drags = 0
            control.onClick = { _ in clicks += 1 }
            #if DEBUG
            window.debugDrag = { _ in drags += 1 }
            #endif
            let start = center(control)
            let outsideRoot = NSPoint(x: root.bounds.midX, y: root.bounds.midY)
            let outside = root.convert(outsideRoot, to: nil)
            #expect(!window.titlebarBand.isPointInBand(outside))

            window.sendEvent(try event(.leftMouseDown, at: start, in: window))
            window.sendEvent(try event(.leftMouseDragged, at: outside, in: window))
            window.sendEvent(try event(.leftMouseUp, at: outside, in: window))
            #expect(control.events == [.leftMouseDown, .leftMouseDragged, .leftMouseUp])
            #expect(clicks == 0 && drags == 0)
        }
    }

    @Test func emptyBarSpaceStillDragsAndDoubleClickZooms() throws {
        let key = "AppleActionOnDoubleClick"
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: key)
        defaults.set("Zoom", forKey: key)
        defer {
            if let saved { defaults.set(saved, forKey: key) } else { defaults.removeObject(forKey: key) }
        }
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("empty-bar")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            var drags = 0
            #if DEBUG
            window.debugDrag = { _ in drags += 1 }
            #endif
            let point = try #require(findEmptyPoint(in: root, window: window) { hit in hit === root.topBar })
            #expect(window.debugTitlebarTarget(at: point) == nil)
            window.sendEvent(try event(.leftMouseDown, at: point, in: window))
            #expect(drags == 1)
            window.sendEvent(try event(.leftMouseUp, at: point, in: window))

            let beforeZoom = window.isZoomed, beforeFrame = window.frame
            window.sendEvent(try event(.leftMouseDown, at: point, in: window, clicks: 2))
            window.sendEvent(try event(.leftMouseUp, at: point, in: window))
            #expect(window.isZoomed != beforeZoom || window.frame != beforeFrame)
        }
    }

    @Test func trafficLightsAndAppKitControlsAreLeftNative() throws {
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("native-controls")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            controller.layoutTrafficLights()
            root.layoutSubtreeIfNeeded()
            let close = try #require(window.standardWindowButton(.closeButton))
            let closePoint = center(close)
            #expect(window.debugTitlebarTarget(at: closePoint) == nil)
            #expect(!window.isOnEmptyTitlebar(closePoint))
            if case .native(let view) = window.titlebarBand.resolve(at: closePoint) {
                #expect(view === close)
            } else {
                Issue.record("traffic light did not resolve native")
            }
            #expect(!window.titlebarBand.route(try event(.leftMouseDown, at: closePoint, in: window)))

            let frameView = try #require(window.contentView?.superview)
            let rect = frameView.convert(NSRect(x: 400, y: window.frame.height - 30, width: 50, height: 20), from: nil)
            let native = NSButton(frame: rect)
            native.title = "Native"
            frameView.addSubview(native)
            defer { native.removeFromSuperview() }
            frameView.layoutSubtreeIfNeeded()
            let nativePoint = center(native)
            #expect(window.debugTitlebarTarget(at: nativePoint) == nil)
            if case .native(let view) = window.titlebarBand.resolve(at: nativePoint) {
                #expect(view === native || view.isDescendant(of: native))
            } else {
                Issue.record("AppKit control outside content did not resolve native")
            }
            #expect(!window.titlebarBand.route(try event(.leftMouseDown, at: nativePoint, in: window)))
        }
    }

    @Test func hiddenControlsAreNotForcedUnderTheBand() throws {
        try withAddressPlace(.always) {
            let (controller, manager, tab) = browserWindow("hidden-controls")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            let hiddenPoint = center(controller.sidebar.backButton)
            root.showsTopBar = true
            root.barHoldsAddress = true
            root.autohidesBar = true
            root.setSidebarVisible(false, animated: false)
            root.layoutSubtreeIfNeeded()
            let travel = root.autohideTravel(at: 0)
            #expect(travel > 0)
            controller.pageScrolled(to: 0, trusted: true, editing: false, tab: tab)
            controller.pageScrolled(to: travel * 2, trusted: true, editing: false, tab: tab)
            #expect(root.autohideOffset(at: 0) == travel)
            #expect(root.titlebarBandMaxY <= 0)
            #expect(window.debugTitlebarTarget(at: hiddenPoint) == nil)
            let hit = window.titlebarBand.resolve(at: hiddenPoint)
            if case .page = hit {} else { Issue.record("hidden bar control still resolved as control: \(hit)") }
            #expect(!window.titlebarBand.isPointInBand(hiddenPoint) || window.debugTitlebarTarget(at: hiddenPoint) == nil)
        }
    }

    @Test func pageUnderTheBarBandAndPageOutsideItKeepTheirPresses() throws {
        try withAddressPlace(.off) {
            let (controller, manager, _) = browserWindow("page-press")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            root.showsTopBar = false
            root.setSidebarVisible(false, animated: false)
            root.layoutSubtreeIfNeeded()
            #expect(root.titlebarBandMaxY == 0)
            let page = ClickPage(frame: root.bounds, configuration: WKWebViewConfiguration())
            root.addSubview(page, positioned: .above, relativeTo: nil)
            root.layoutSubtreeIfNeeded()
            page.frame = root.bounds
            var drags = 0
            #if DEBUG
            window.debugDrag = { _ in drags += 1 }
            #endif

            var underPoint: NSPoint?
            for y in stride(from: root.cardFrame.minY + 1, through: min(root.cardFrame.maxY - 1, root.cardFrame.minY + 30), by: 1) {
                let rootPoint = NSPoint(x: root.cardFrame.midX, y: y)
                let point = root.convert(rootPoint, to: nil)
                if window.titlebarBand.isPointInBand(point) { underPoint = point; break }
            }
            let under = try #require(underPoint)
            if case .page = window.titlebarBand.resolve(at: under) {} else { Issue.record("page under band did not resolve as page") }
            let outside = root.convert(NSPoint(x: root.cardFrame.midX, y: root.cardFrame.midY), to: nil)
            #expect(!window.titlebarBand.isPointInBand(outside))

            window.sendEvent(try event(.leftMouseDown, at: under, in: window))
            window.sendEvent(try event(.leftMouseUp, at: under, in: window))
            window.sendEvent(try event(.leftMouseDown, at: outside, in: window))
            window.sendEvent(try event(.leftMouseUp, at: outside, in: window))
            #expect(page.clicks == [.leftMouseDown, .leftMouseUp, .leftMouseDown, .leftMouseUp])
            #expect(drags == 0)
        }
    }

    @Test func hoverAndTooltipsStayOnTheControlUnderTheBand() throws {
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("hover")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            let control = BandTestControl(frame: .zero)
            control.toolTip = "Band tip"
            attach(control, to: root)
            show(window)
            defer { window.orderOut(nil) }
            let point = center(control)
            let active = SidebarView.appIsActive
            SidebarView.appIsActive = { true }
            defer { SidebarView.appIsActive = active }
            let oldPointer = InteractiveView.debugPointerInWindow
            InteractiveView.debugPointerInWindow = { point }
            defer { InteractiveView.debugPointerInWindow = oldPointer }

            window.sendEvent(try event(.mouseMoved, at: point, in: window))
            #expect(control.isHovered)
            #expect(control.view(control, stringForToolTip: 0, point: NSPoint(x: control.bounds.midX, y: control.bounds.midY), userData: nil) == "Band tip")

            let away = root.convert(NSPoint(x: root.cardFrame.midX, y: root.cardFrame.midY), to: nil)
            InteractiveView.debugPointerInWindow = { away }
            window.sendEvent(try event(.mouseMoved, at: away, in: window))
            #expect(!control.isHovered)
        }
    }

    @Test func panelBareSurfaceInTheTitlebarBandStaysWithThePanel() throws {
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("panel-band")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            let pill = root.topBar.pill
            let oldClick = pill.onClick
            var pillClicks = 0, barePresses = 0, drags = 0
            pill.onClick = { _ in pillClicks += 1 }
            defer { pill.onClick = oldClick }
            #if DEBUG
            window.debugDrag = { _ in drags += 1 }
            #endif
            let pillRect = root.topBar.convert(pill.bounds, to: root.overlay)
            let panel = FloatingPanelView(frame: pillRect.insetBy(dx: -8, dy: -8))
            panel.onBarePress = { _ in barePresses += 1 }
            root.overlay.addSubview(panel)
            root.overlay.layoutSubtreeIfNeeded()
            defer { panel.removeFromSuperview() }
            let point = center(pill)
            #expect(window.titlebarBand.isPointInBand(point))
            if case .panel = window.titlebarBand.resolve(at: point) {} else { Issue.record("panel surface did not resolve panel") }
            #expect(window.debugTitlebarTarget(at: point) == nil)
            try click(window, at: point)
            #expect(barePresses == 1 && pillClicks == 0 && drags == 0)
        }
    }

    @Test func emptyChromeKeepsNoDebugTargetAndIsEmptyTitlebar() throws {
        try withAddressPlace(.off) {
            let (controller, manager, _) = browserWindow("empty-sidebar")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            let sidebarPoint = try #require(findEmptyPoint(in: root, window: window) { hit in hit === root.sidebar })
            #expect(window.debugTitlebarTarget(at: sidebarPoint) == nil)
            #expect(window.isOnEmptyTitlebar(sidebarPoint))
            if case .emptyChrome = window.titlebarBand.resolve(at: sidebarPoint) {} else { Issue.record("empty sidebar chrome did not resolve emptyChrome") }
        }
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("empty-topbar")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            let barPoint = try #require(findEmptyPoint(in: root, window: window) { hit in hit === root.topBar })
            #expect(window.debugTitlebarTarget(at: barPoint) == nil)
            #expect(window.isOnEmptyTitlebar(barPoint))
            if case .emptyChrome = window.titlebarBand.resolve(at: barPoint) {} else { Issue.record("empty top bar did not resolve emptyChrome") }
        }
    }

    @Test func touchTapAndResizeHandleDoubleClickKeepTheirGuards() throws {
        try withAddressPlace(.always) {
            let (controller, manager, _) = browserWindow("touch-guards")
            defer { controller.window?.close(); manager.invalidate() }
            let window = controller.browserWindow
            let root = controller.root
            let control = BandTestControl(frame: .zero)
            attach(control, to: root)
            var clicks = 0
            control.onClick = { _ in clicks += 1 }
            let point = center(control)
            let eventAtControl = try event(.leftMouseDown, at: point, in: window)

            // A disabled InteractiveView gets no tap click.
            let toggle = controller.sidebar.sidebarButton
            let oldToggleClick = toggle.onClick, oldEnabled = toggle.isEnabled
            var toggleClicks = 0
            toggle.onClick = { _ in toggleClicks += 1 }
            toggle.isEnabled = false
            defer { toggle.onClick = oldToggleClick; toggle.isEnabled = oldEnabled }
            let future = ProcessInfo.processInfo.systemUptime + 0.05
            window.touchTapped(try event(.leftMouseDown, at: center(toggle), in: window), downAt: future)
            #expect(toggleClicks == 0)

            // A real click on the control, then a tap whose press time is not newer: no second click.
            try click(window, at: point)
            #expect(clicks == 1)
            let titlebarPress = window.titlebarBand.lastTitlebarPress
            #expect(titlebarPress > 0)
            let dragOffset = root.convert(NSPoint(x: root.cardFrame.midX, y: root.cardFrame.midY), to: nil)
            #if DEBUG
            window.debugDrag = { _ in }
            #endif
            window.sendEvent(try event(.leftMouseDown, at: dragOffset, in: window))
            let appKitClick = window.lastLeftMouseDown
            #expect(appKitClick > titlebarPress)
            window.touchTapped(eventAtControl, downAt: appKitClick)
            #expect(clicks == 2)
            window.touchTapped(eventAtControl, downAt: titlebarPress)
            #expect(clicks == 2)

            // A double-click on the sidebar edge returns to AppKit, not the handle.
            let handle = root.resizeHandle
            var handleBegan = 0
            let oldBegin = handle.onBegin
            handle.onBegin = { handleBegan += 1 }
            defer { handle.onBegin = oldBegin }
            let handlePoint = try #require(findEmptyPoint(in: root, window: window) { hit in hit === handle })
            let doubleClick = try event(.leftMouseDown, at: handlePoint, in: window, clicks: 2)
            let pressBefore = window.titlebarBand.lastTitlebarPress
            #expect(!window.titlebarBand.route(doubleClick))
            #expect(handleBegan == 0)
            #expect(window.titlebarBand.lastTitlebarPress == pressBefore)
        }
    }
}

@MainActor
private final class BandTestControl: InteractiveView, TopBarAccessory {
    var isOnPage = false
    var preferredWidth: CGFloat = 80
    var events: [NSEvent.EventType] = []

    func width(fitting room: CGFloat) -> CGFloat { min(preferredWidth, room) }

    override func mouseDown(with event: NSEvent) { events.append(event.type); super.mouseDown(with: event) }
    override func mouseDragged(with event: NSEvent) { events.append(event.type); super.mouseDragged(with: event) }
    override func mouseUp(with event: NSEvent) { events.append(event.type); super.mouseUp(with: event) }
    override func rightMouseDown(with event: NSEvent) { events.append(event.type); super.rightMouseDown(with: event) }
    override func rightMouseDragged(with event: NSEvent) { events.append(event.type); super.rightMouseDragged(with: event) }
    override func rightMouseUp(with event: NSEvent) { events.append(event.type); super.rightMouseUp(with: event) }
    override func otherMouseDown(with event: NSEvent) { events.append(event.type) }
    override func otherMouseDragged(with event: NSEvent) { events.append(event.type) }
    override func otherMouseUp(with event: NSEvent) { events.append(event.type); super.otherMouseUp(with: event) }
}

@MainActor
private final class ClickPage: WKWebView {
    var clicks: [NSEvent.EventType] = []

    override func hitTest(_ point: NSPoint) -> NSView? { super.hitTest(point) == nil ? nil : self }
    override func mouseDown(with event: NSEvent) { clicks.append(.leftMouseDown) }
    override func mouseUp(with event: NSEvent) { clicks.append(.leftMouseUp) }
}
