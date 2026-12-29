import AppKit
import Testing
@testable import Zigzag

/// Traffic light placement, and that it survives AppKit's title bar relayouts.
@MainActor
struct TrafficLightTests {
    @Test func aSeparateTitlebarIsNotAtTheBottomOfTheBrowser() throws {
        let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 600))
        let strip = NSRect(x: 0, y: 0, width: 800, height: 30)
        let panel = NSWindow(contentRect: strip, styleMask: .borderless, backing: .buffered, defer: true)
        panel.isReleasedWhenClosed = false
        defer { panel.close() }
        let bar = NSView(frame: strip)
        let point = NSPoint(x: 400, y: 15)
        try #require(panel.contentView).addSubview(bar)
        #expect(!window.titlebarContains(point, container: bar))
        try #require(window.contentView).addSubview(bar)
        #expect(window.titlebarContains(point, container: bar))
        bar.setFrameOrigin(NSPoint(x: 0, y: 570))
        #expect(!window.titlebarContains(point, container: bar))
        #expect(window.titlebarContains(NSPoint(x: 400, y: 585), container: bar))
    }

    @Test func theDisplayAboveTheBrowserDoesNotRevealItsTitlebar() {
        let display = NSRect(x: -1440, y: 300, width: 1440, height: 900)
        let bar = NSRect(x: -1440, y: 1180, width: 1440, height: 50)
        let button = NSRect(x: -1428, y: 1200, width: 14, height: 14)
        #expect(!BrowserWindow.trafficLightIsVisible(button, in: bar, on: display))
        #expect(BrowserWindow.trafficLightIsVisible(button.offsetBy(dx: 0, dy: -1), in: bar, on: display))
        #expect(!BrowserWindow.trafficLightIsVisible(button.offsetBy(dx: 0, dy: -40), in: bar, on: display))
        #expect(!BrowserWindow.trafficLightIsVisible(button.offsetBy(dx: 1440, dy: -10), in: bar, on: display))
    }

    @Test func titlebarFollowsItsWindowEvenWhenAppKitKeepsTheView() {
        let first = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        let second = NSWindow(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: true)
        first.isReleasedWhenClosed = false
        second.isReleasedWhenClosed = false
        defer { first.close(); second.close() }
        let bar = NSView()
        let watch = FullScreenTitlebarWatch()
        var changes = 0
        func follow() { watch.follow(bar, owner: first) { changes += 1 } }
        func move(_ window: NSWindow) { NotificationCenter.default.post(name: NSWindow.didMoveNotification, object: window) }

        follow()
        first.contentView?.addSubview(bar)
        follow()
        changes = 0
        move(first)
        #expect(changes == 1)
        second.contentView?.addSubview(bar)
        follow()
        follow()
        changes = 0
        move(first)
        #expect(changes == 0)
        move(second)
        #expect(changes == 1)
        func switchDisplay(_ window: NSWindow) {
            NotificationCenter.default.post(name: NSWindow.didChangeScreenNotification, object: window)
        }
        switchDisplay(first)
        switchDisplay(second)
        #expect(changes == 3)
        watch.follow(nil, owner: first) { changes += 1 }
        move(second)
        switchDisplay(first)
        switchDisplay(second)
        #expect(changes == 3)
    }

    @Test func buttonsSitInARowFromTheOrigin() {
        let origins = NSWindow.trafficLightOrigins(at: NSPoint(x: 12, y: 15), step: 23, buttonHeight: 14, titlebarHeight: 33)
        #expect(origins == [NSPoint(x: 12, y: 4), NSPoint(x: 35, y: 4), NSPoint(x: 58, y: 4)])
    }

    @Test func titleBarLeavesRoomBelowTheButtons() {
        #expect(NSWindow.titlebarHeight(forTrafficLightsAt: NSPoint(x: 12, y: 15), buttonHeight: 14) == 15 + 14 + Tokens.Space.x1)
    }

    /// AppKit resets the buttons on each title bar relayout (title, represented URL, key change); they must be back before the frame draws, or they flash in AppKit's spot for a frame.
    @Test func buttonsAreBackBeforeTheFrameIsDrawn() {
        let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500))
        window.alphaValue = 0
        window.setFrameOrigin(NSPoint(x: -6000, y: 200))
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.close() }
        let origin = NSPoint(x: 40, y: 15)
        window.trafficLightOrigin = origin
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        #expect(buttons.count == 3)
        func topLefts() -> [NSPoint] {
            buttons.map { b in
                let r = b.convert(b.bounds, to: nil)
                return NSPoint(x: r.minX, y: (window.contentView?.frame.height ?? 0) - r.maxY)
            }
        }
        let placed = topLefts()
        #expect(placed.first == origin)
        for change in 0..<4 {
            // Each of these triggers a title bar relayout; Zigzag doesn't observe subtitle.
            switch change {
            case 0: window.subtitle = "Moved"
            case 1: window.representedURL = nil
            case 2: window.title = "Another page"
            default: window.subtitle = ""
            }
            window.layoutIfNeeded()
            #expect(topLefts() == placed, "change \(change)")
        }
    }

    /// Every way through full screen ends windowed or full screen, never between, with the title bar each wants (#401).
    @Test func fullScreenPhasesEndSettled() {
        let paths: [([FullScreenPhase.Event], FullScreenPhase)] = [
            ([.willEnter, .didEnter], .fullScreen),
            ([.willEnter, .didFailToEnter], .windowed),
            ([.willEnter, .didEnter, .willExit, .didExit], .windowed),
            ([.willEnter, .didEnter, .willExit, .didFailToExit], .fullScreen),
            // A did with no will before it still lands where it says.
            ([.didEnter], .fullScreen),
            ([.didExit], .windowed),
        ]
        for (events, end) in paths {
            let phase = events.reduce(FullScreenPhase.windowed) { $0.after($1) }
            #expect(phase == end, "\(events)")
            #expect(!phase.isMoving)
        }
        for phase in [FullScreenPhase.windowed, .entering, .fullScreen, .exiting] {
            #expect(phase.titlebarAppearsTransparent, "\(phase)")
        }
    }

    /// A drag on empty chrome moves a window, never one in full screen or on its way in or out (#483).
    @Test func fullScreenNeverMovesTheWindow() {
        #expect(NSWindow.dragMovesWindow(fullScreen: false, phase: .windowed))
        for phase in [FullScreenPhase.windowed, .entering, .fullScreen, .exiting] {
            #expect(!NSWindow.dragMovesWindow(fullScreen: true, phase: phase), "\(phase)")
        }
        for phase in [FullScreenPhase.entering, .exiting] {
            #expect(!NSWindow.dragMovesWindow(fullScreen: false, phase: phase), "\(phase)")
        }
        let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500))
        defer { window.close() }
        #expect(window.dragMovesWindow && window.isMovableByWindowBackground)
        window.fullScreenPhase = .entering
        #expect(!window.dragMovesWindow && !window.isMovableByWindowBackground)
        window.fullScreenPhase = window.fullScreenPhase.after(.didFailToEnter)
        #expect(window.dragMovesWindow && window.isMovableByWindowBackground)
    }

    @Test func aTitlebarLayerThatGainsControlsBecomesVisibleAgain() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 30))
        let bar = NSView()
        let layer = NSView(frame: container.bounds)
        let alreadyHidden = NSView(frame: container.bounds)
        alreadyHidden.isHidden = true
        container.addSubview(layer)
        container.addSubview(alreadyHidden)
        container.addSubview(bar)
        let titlebar = FullScreenTitlebarBackdrop()
        titlebar.hide(in: container, keeping: bar)
        #expect(layer.isHidden)

        layer.addSubview(NSButton())
        titlebar.hide(in: container, keeping: bar)
        #expect(!layer.isHidden)
        #expect(alreadyHidden.isHidden)

        // Once the layer belongs to a control, its visibility is AppKit's again.
        layer.isHidden = true
        titlebar.restore()
        #expect(layer.isHidden && alreadyHidden.isHidden)
    }

    /// AppKit's full-screen title bar draws opaque background and separator views behind the buttons. They are hidden
    /// so only the real traffic lights show, floating over Zigzag's own chrome or the page (#1083).
    @Test func fullScreenHidesAppKitsTitlebarBackdropAndKeepsTheLights() {
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 30))
        let backdrop = NSView(frame: container.bounds)
        let separator = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 1))
        let bar = NSView()
        container.addSubview(backdrop)
        container.addSubview(separator)
        container.addSubview(bar)
        let titlebar = FullScreenTitlebarBackdrop()
        titlebar.hide(in: container, keeping: bar)
        #expect(backdrop.isHidden && separator.isHidden)
        #expect(!bar.isHidden)
        // AppKit shows its backdrop again with the menu bar: hiding again puts it back.
        backdrop.isHidden = false
        titlebar.hide(in: container, keeping: bar)
        #expect(backdrop.isHidden)
        // Only the new backdrop is hidden. Keep accessories and controls in place.
        let accessory = NSView(frame: NSRect(x: 100, y: 0, width: 50, height: 30))
        let controls = NSView(frame: container.bounds)
        controls.addSubview(NSButton())
        container.addSubview(accessory)
        container.addSubview(controls)
        let added = NSView(frame: container.bounds)
        container.addSubview(added)
        titlebar.hide(in: container, keeping: bar)
        #expect(added.isHidden)
        #expect(!accessory.isHidden && !controls.isHidden)
        // Leaving full screen gives the title bar its views back; the buttons never hid.
        titlebar.restore()
        #expect(!backdrop.isHidden && !separator.isHidden && !added.isHidden && !bar.isHidden)
    }

    /// In full screen the lights are in the title bar, not the sidebar: the sidebar keeps no room for them.
    @Test func noRoomForTheLightsInTheSidebarInFullScreen() {
        #expect(BrowserWindowController.trafficLightRoom(fullScreen: true, barKeepsLights: false, width: 60) == 0)
        #expect(BrowserWindowController.trafficLightRoom(fullScreen: false, barKeepsLights: true, width: 60) == 0)
        #expect(BrowserWindowController.trafficLightRoom(fullScreen: false, barKeepsLights: false, width: 60) == 60)
    }

    /// Lights off screen, as in full screen with the menu bar up: the bar's controls start at its inset (#542).
    @Test func noRoomForTheLightsInTheBarWhileTheyreOffScreen() throws {
        let width: CGFloat = 60, inset = Tokens.Sidebar.edge
        for (docked, keeps) in [(false, false), (true, true), (false, true)] {
            let hidden = BrowserWindowController.barTrafficLightRoom(barShown: true, docked: docked, barKeepsLights: keeps, onScreen: false, width: width)
            #expect(hidden == 0)
            let frames = TopBarView.frames(width: 1000, buttons: 3, sidebarButton: !docked, onRight: keeps,
                                           trafficLightsWidth: hidden, leadingInset: inset, trailingInset: inset)
            let first = try #require(keeps ? frames.buttons.first : frames.sidebarButton)
            #expect(first.minX == inset, "docked \(docked) keeps \(keeps)")
            // Down with the menu bar, or windowed, they're there and the room is too.
            #expect(BrowserWindowController.barTrafficLightRoom(barShown: true, docked: docked, barKeepsLights: keeps, onScreen: true, width: width) == width)
        }
        // Docked on the left they're in the sidebar, and without the bar there's no bar to keep room in.
        #expect(BrowserWindowController.barTrafficLightRoom(barShown: true, docked: true, barKeepsLights: false, onScreen: true, width: width) == 0)
        #expect(BrowserWindowController.barTrafficLightRoom(barShown: false, docked: false, barKeepsLights: false, onScreen: true, width: width) == 0)
    }

    @Test func titlebarChangesReachWindowsWithoutBrowserFullScreenPhases() {
        let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500))
        defer { window.close() }
        var changes = 0
        window.onTrafficLightsOnScreenChange = { changes += 1 }
        #expect(window.fullScreenPhase == .windowed)
        window.titlebarVisibilityChanged(true)
        window.titlebarVisibilityChanged(true)
        #expect(changes == 1)
        #expect(!window.isFullScreenTitlebarShown)
        window.titlebarVisibilityChanged(false)
        #expect(changes == 2)
    }

    /// A window that isn't in full screen has its lights on screen wherever Zigzag puts them.
    @Test func aWindowedWindowsLightsAreOnScreen() {
        let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500))
        defer { window.close() }
        #expect(window.trafficLightsOnScreen)
    }

    /// While AppKit moves the title bar into or out of full screen, Zigzag doesn't move or hide the buttons (#401).
    @Test func buttonsAreLeftAloneMidTransition() throws {
        let window = BrowserWindow(contentRect: NSRect(x: 0, y: 0, width: 800, height: 500))
        window.alphaValue = 0
        window.setFrameOrigin(NSPoint(x: -6000, y: 200))
        window.orderFrontRegardless()
        defer { window.orderOut(nil); window.close() }
        let close = try #require(window.standardWindowButton(.closeButton))
        func topLeft() -> NSPoint {
            let r = close.convert(close.bounds, to: nil)
            return NSPoint(x: r.minX, y: (window.contentView?.frame.height ?? 0) - r.maxY)
        }
        window.trafficLightOrigin = NSPoint(x: 40, y: 15)
        #expect(topLeft() == NSPoint(x: 40, y: 15))

        window.fullScreenPhase = .entering
        window.trafficLightOrigin = NSPoint(x: 90, y: 15)
        window.trafficLightsHidden = true
        #expect(topLeft() == NSPoint(x: 40, y: 15))
        #expect(!close.isHidden)

        // Given up: the window lays them out again.
        window.fullScreenPhase = window.fullScreenPhase.after(.didFailToEnter)
        window.layoutTrafficLights()
        window.trafficLightsHidden = true
        #expect(topLeft() == NSPoint(x: 90, y: 15))
        #expect(close.isHidden)
    }

    // MARK: On a framed card (#727) and in the shorter card (#728)

    /// A window with Borderless page and Shorter floating sidebar as given, for this process only (never saved).
    private func lightsWindow(borderless: Bool, short: Bool, _ body: (BrowserWindowController) async throws -> Void) async throws {
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = saved
        arguments["borderlessPage"] = borderless
        arguments[BrowserRootView.shortFloatingKey] = short
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/lights")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        try await body(controller)
    }

    /// Lays the window out: the bar above the page on or off, the sidebar hidden or docked, on either side.
    private func lay(_ controller: BrowserWindowController, bar: Bool, hidden: Bool, onRight: Bool, fullScreen: Bool = false) {
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.debugFullScreen = fullScreen ? true : nil
        root.setSidebarOnRight(onRight, animated: false)
        // Within `lightsWindow`, which puts the arguments domain back.
        var arguments = UserDefaults.standard.volatileDomain(forName: UserDefaults.argumentDomain)
        arguments["addressBarPlace"] = bar ? "always" : "off"
        UserDefaults.standard.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        controller.placeAddress()
        root.showsTopBar = bar
        root.setSidebarVisible(!hidden, animated: false)
        root.layoutSubtreeIfNeeded()
        controller.layoutTrafficLights()
    }

    /// Brings the hidden sidebar out over the page, or puts it away, and waits for the slide.
    private func slide(_ controller: BrowserWindowController, out: Bool) async throws {
        controller.root.holdReveal = out
        controller.root.reveal(out)
        try await Task.sleep(for: .seconds(0.3 * Tokens.Motion.debugSlowdown + 0.3))
        controller.root.layoutSubtreeIfNeeded()
        controller.layoutTrafficLights()
    }

    /// The three buttons from the close button's to the zoom button's edge, in the window (bottom-up).
    private func lights(_ controller: BrowserWindowController) throws -> NSRect {
        let window = controller.browserWindow
        let close = try #require(window.standardWindowButton(.closeButton)), zoom = try #require(window.standardWindowButton(.zoomButton))
        return close.convert(close.bounds, to: nil).union(zoom.convert(zoom.bounds, to: nil))
    }

    private func shown(_ controller: BrowserWindowController) -> Bool {
        controller.browserWindow.standardWindowButton(.closeButton)?.isHidden == false
    }

    /// Framed, with the sidebar hidden or on the right, the lights lead the bar on the page's card: as far from its
    /// leading edge as from its top, and the bar's buttons follow them as they do borderless (#727).
    @Test func framedTheLightsKeepAsFarFromTheCardsEdgeAsFromItsTop() async throws {
        var after: [Bool: CGFloat] = [:]
        for borderless in [true, false] {
            try await lightsWindow(borderless: borderless, short: false) { controller in
                for onRight in [false, true] {
                    lay(controller, bar: true, hidden: !onRight, onRight: onRight)
                    let root = controller.root, label = "borderless \(borderless) right \(onRight)"
                    #expect(shown(controller), "\(label)")
                    let lights = try self.lights(controller)
                    let card = root.card.convert(root.card.bounds, to: nil)
                    let left = lights.minX - card.minX, top = card.maxY - lights.maxY
                    if borderless {
                        #expect(lights.minX == Tokens.Sidebar.lightsX, "\(label): where they've always been")
                    } else {
                        #expect(abs(left - top) <= 0.5, "\(label): \(left) from the card's edge, \(top) from its top")
                        #expect(card.minX == Tokens.Metric.cardInset, "\(label)")
                    }
                    print("lights \(label): \(left) from the card's leading edge, \(top) from its top; card \(card), lights \(lights)")
                    // The first control after them, as far after them as borderless; nothing overlaps.
                    let first = onRight ? try #require(root.topBar.ownControls.first) : root.topBar.sidebarButton
                    let control = first.convert(first.bounds, to: nil)
                    #expect(control.minX > lights.maxX, "\(label)")
                    let gap = control.minX - lights.maxX
                    if let known = after[onRight] { #expect(gap == known, "\(label): \(gap) after the lights, \(known) borderless") }
                    after[onRight] = gap
                }
            }
        }
    }

    /// Docked on the left the lights stay in the sidebar's row, framed or not: the card's inset doesn't move them.
    @Test func dockedOnTheLeftTheLightsStayInTheSidebar() async throws {
        for borderless in [true, false] {
            try await lightsWindow(borderless: borderless, short: false) { controller in
                for bar in [true, false] {
                    lay(controller, bar: bar, hidden: false, onRight: false)
                    #expect(shown(controller))
                    let lights = try self.lights(controller)
                    #expect(lights.minX == Tokens.Sidebar.lightsX, "borderless \(borderless) bar \(bar)")
                }
            }
        }
    }

    /// Shorter floating sidebar on and no bar above the page: brought out, the card has the lights at its top left,
    /// as far in as the full-height card has them; put away, they go with it (#728).
    @Test func theShorterCardBringsTheLightsOutWithIt() async throws {
        for borderless in [true, false] {
            var full: (left: CGFloat, top: CGFloat)?
            for short in [false, true] {
                try await lightsWindow(borderless: borderless, short: short) { controller in
                    lay(controller, bar: false, hidden: true, onRight: false)
                    let label = "borderless \(borderless) short \(short)"
                    #expect(!shown(controller), "\(label): hidden with the sidebar")
                    try await slide(controller, out: true)
                    #expect(controller.root.isSidebarFloatingVisible)
                    #expect(shown(controller), "\(label): out with the card")
                    let lights = try self.lights(controller)
                    let card = controller.root.sidebarContainer.convert(controller.root.sidebarContainer.bounds, to: nil)
                    #expect(card.contains(lights), "\(label): \(lights) in \(card)")
                    let left = lights.minX - card.minX, top = card.maxY - lights.maxY
                    print("lights \(label) out: \(left) from the card's leading edge, \(top) from its top")
                    if let full { #expect(left == full.left && top == full.top, "\(label): as in the full-height card") }
                    full = (left, top)
                    // The card's row keeps room for them: its toggle is after them.
                    let toggle = controller.sidebar.sidebarButton.convert(controller.sidebar.sidebarButton.bounds, to: nil)
                    #expect(toggle.minX > lights.maxX, "\(label)")
                    try await slide(controller, out: false)
                    #expect(!shown(controller), "\(label): put away with it")
                    // Back where they dock, so the title bar is its usual height again.
                    let window = controller.browserWindow
                    let away = try self.lights(controller)
                    #expect(away.maxY > (window.contentView?.frame.height ?? 0) - 40, "\(label)")
                }
            }
        }
    }

    /// Every layout: a window always has its lights on screen, or has them come out with its hidden sidebar. Nothing
    /// overlaps them in the bar. Full screen keeps AppKit's place for them.
    @Test func theLightsCanAlwaysBeReached() async throws {
        for borderless in [true, false] {
            for short in [false, true] {
                try await lightsWindow(borderless: borderless, short: short) { controller in
                    for bar in [true, false] {
                        for hidden in [true, false] {
                            for onRight in [false, true] {
                                let label = "borderless \(borderless) short \(short) bar \(bar) hidden \(hidden) right \(onRight)"
                                lay(controller, bar: bar, hidden: hidden, onRight: onRight, fullScreen: true)
                                #expect(controller.root.barLightsX(lightHeight: controller.browserWindow.trafficLightHeight) == Tokens.Sidebar.lightsX,
                                        "\(label), full screen")
                                lay(controller, bar: bar, hidden: hidden, onRight: onRight)
                                if shown(controller) {
                                    let lights = try self.lights(controller)
                                    #expect(controller.root.convert(controller.root.bounds, to: nil).contains(lights), "\(label)")
                                    if bar {
                                        for view in [controller.root.topBar.sidebarButton] + controller.root.topBar.ownControls
                                        where !view.isHidden && view.superview != nil && view.alphaValue > 0 && view.window != nil {
                                            let rect = view.convert(view.bounds, to: nil)
                                            #expect(!rect.intersects(lights) || view.frame.width == 0, "\(label): \(rect) over \(lights)")
                                        }
                                    }
                                    continue
                                }
                                #expect(hidden && !bar, "\(label): no lights")
                                try await slide(controller, out: true)
                                #expect(shown(controller), "\(label): out with the sidebar")
                                if shown(controller) {
                                    let card = controller.root.sidebarContainer.convert(controller.root.sidebarContainer.bounds, to: nil)
                                    let lights = try self.lights(controller)
                                    #expect(card.contains(lights), "\(label)")
                                }
                                try await slide(controller, out: false)
                            }
                        }
                    }
                }
            }
        }
    }

    /// With TEST_RUNNER_ZIGZAG_LIGHTS_SHOTS set to a folder: the window's top left corner, light and dark, framed with
    /// the bar (sidebar hidden, and on the right) and with the shorter card out, borderless and framed.
    @Test(.enabled(if: ProcessInfo.processInfo.environment["ZIGZAG_LIGHTS_SHOTS"] != nil)) func picturesOfTheCorner() async throws {
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["ZIGZAG_LIGHTS_SHOTS"]!)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let cases: [(name: String, borderless: Bool, short: Bool, bar: Bool, hidden: Bool, onRight: Bool, out: Bool)] = [
            ("framed-bar-hidden", false, false, true, true, false, false),
            ("framed-bar-right", false, false, true, false, true, false),
            ("borderless-bar-hidden", true, false, true, true, false, false),
            ("short-out-borderless", true, true, false, true, false, true),
            ("short-out-framed", false, true, false, true, false, true),
        ]
        for item in cases {
            for dark in [false, true] {
                try await lightsWindow(borderless: item.borderless, short: item.short) { controller in
                    let window = controller.browserWindow
                    window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                    lay(controller, bar: item.bar, hidden: item.hidden, onRight: item.onRight)
                    if item.out { try await slide(controller, out: true) }
                    let frameView = try #require(window.contentView?.superview)
                    frameView.layoutSubtreeIfNeeded()
                    let height: CGFloat = item.out ? 260 : 90
                    let corner = NSRect(x: 0, y: frameView.bounds.height - height, width: 300, height: height)
                    let rep = try #require(frameView.bitmapImageRepForCachingDisplay(in: corner))
                    frameView.cacheDisplay(in: corner, to: rep)
                    let png = try #require(rep.representation(using: .png, properties: [:]))
                    try png.write(to: folder.appendingPathComponent("\(item.name)-\(dark ? "dark" : "light").png"))
                    if item.out { try await slide(controller, out: false) }
                }
            }
        }
    }
}
