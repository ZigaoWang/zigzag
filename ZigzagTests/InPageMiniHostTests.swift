import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

@MainActor
private final class SlidingDockHost: MiniDockHosting {
    let browser: BrowserWindowController
    let pageFrame: NSRect?
    init(browser: BrowserWindowController, pageFrame: NSRect? = nil) {
        self.browser = browser
        self.pageFrame = pageFrame
    }
    var dockParentWindow: NSWindow? { browser.window }
    var dockPageView: NSView { browser.root }
    var dockPageFrame: NSRect { pageFrame ?? browser.root.cardFrame }
    var dockHasShadow: Bool { true }
    var dockSlidesPage: Bool { true }
    var dockPageOnRight: Bool { false }
    var dockIsCovered: Bool { false }
    var dockIsFullScreen: Bool { false }
    func dockShowDim(owner: AnyObject, onClick: @escaping () -> Void) -> MiniPeekDimView? { nil }
    func dockHideDim(owner: AnyObject) {}
    func dockFocusPage() {}
}

@MainActor
struct InPageMiniHostTests {
    private func withAutohideDefaults(_ body: (UserDefaults) async throws -> Void) async rethrows {
        let name = "InPageMiniHostTests.autohide.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removeScratchSuite(name) }
        let saved = MiniChromeAutohide.defaults
        MiniChromeAutohide.defaults = defaults
        defer { MiniChromeAutohide.defaults = saved }
        try await body(defaults)
    }

    private func inWindow(_ body: (BrowserWindowController, Tab) throws -> Void) rethrows {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.layoutIfNeeded()
        try body(controller, tab)
    }

    private func inWindowAsync(_ body: (BrowserWindowController, Tab) async throws -> Void) async rethrows {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.layoutIfNeeded()
        try await body(controller, tab)
    }

    private func inWindow(pageAt url: String, _ body: (BrowserWindowController, Tab) throws -> Void) rethrows {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let tab = manager.newTab(url: URL(string: url), spaceID: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.layoutIfNeeded()
        try body(controller, tab)
    }

    private func inWindowAsync(pageAt url: String, _ body: (BrowserWindowController, Tab) async throws -> Void) async rethrows {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let tab = manager.newTab(url: URL(string: url), spaceID: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.layoutIfNeeded()
        try await body(controller, tab)
    }

    private func inWindowAsync(pageAt url: URL, _ body: (BrowserWindowController, Tab) async throws -> Void) async rethrows {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let tab = manager.newTab(url: url, spaceID: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.layoutIfNeeded()
        try await body(controller, tab)
    }

    private func inWindow(pageAt url: String, and second: String,
                          _ body: (BrowserWindowController, Tab, Tab) throws -> Void) rethrows {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let first = manager.newTab(url: URL(string: url), spaceID: space)
        let other = manager.newTab(url: URL(string: second), spaceID: space)
        manager.select(first)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.layoutIfNeeded()
        try body(controller, first, other)
    }

    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(50))
        }
        return condition()
    }

    /// A wheel turn at a point in `window`, handed to it as one would arrive.
    private func scroll(at pointInWindow: NSPoint, in window: NSWindow, dy: Int32) throws -> NSEvent {
        let onScreen = window.convertPoint(toScreen: pointInWindow)
        let flippedY = (NSScreen.screens.first?.frame.height ?? 0) - onScreen.y
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1,
                                     wheel1: dy, wheel2: 0, wheel3: 0))
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: 2)
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(dy))
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(dy))
        cg.location = CGPoint(x: onScreen.x, y: flippedY)
        cg.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: Int64(window.windowNumber))
        cg.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: Int64(window.windowNumber))
        return try #require(NSEvent(cgEvent: cg))
    }

    @Test func aDockedMiniIsABorderlessChildOfTheBrowserWindow() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            let window = try #require(mini.window)
            #expect(mini.isDockedInPage)
            // The Mini's real window, root and page stay its own; only the presentation is a child of the browser's.
            #expect(window.parent === browser.window)
            #expect(window.contentView === mini.root)
            #expect(window.styleMask == [.borderless])
            #expect(window.canBecomeMain == false)
            #expect(window.isExcludedFromWindowsMenu == true)
            // The dim is the only part drawn by the browser window.
            #expect(browser.root.hasInPageMini)
            #expect(browser.root.inPageMiniDim != nil)
            #expect(browser.root.inPageMiniDim?.superview === browser.root)
            // Bound to the page card, in screen coordinates.
            let card = MiniDockLayout.frame(in: browser.root.cardFrame)
            let expected = try #require(browser.window).convertToScreen(browser.root.convert(card, to: nil))
            #expect(window.frame == expected)
            mini.closeInPage(animated: false)
            #expect(!browser.root.hasInPageMini)
            #expect(browser.root.inPageMiniDim == nil)
        }
    }

    /// A docked Mini's window goes with its page, and a question in it too: only an expanded one asks about quitting,
    /// and not once it's closing (#1057).
    @Test func quittingNeverAsksInADockedMini() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            let window = try #require(mini.window)
            defer { window.close() }
            #expect(mini.isDockedInPage)
            #expect(!AppDelegate.otherWindows.contains(window))
            mini.promoteFromPage()
            #expect(!mini.isDockedInPage)
            #expect(AppDelegate.otherWindows.contains(window))
            // Visible, so closing it starts a fade.
            window.alphaValue = 1
            _ = mini.windowShouldClose(window)
            #expect(mini.isLeavingDock)
            #expect(!AppDelegate.otherWindows.contains(window))
        }
    }

    @Test func theDockedMiniFollowsThePageCard() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            let window = try #require(mini.window)
            mini.layoutInDock()
            let card = MiniDockLayout.frame(in: browser.root.cardFrame)
            let expected = try #require(browser.window).convertToScreen(browser.root.convert(card, to: nil))
            #expect(window.frame == expected)
            #expect(browser.root.inPageMiniDim?.frame == browser.root.cardFrame)
            mini.closeInPage(animated: false)
        }
    }

    @Test func browserChromeOverTheCardOrdersTheChildOut() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            #expect(!mini.isCoveredInDock)
            browser.root.sidebarVisible = false
            browser.root.reveal(true)
            #expect(browser.root.coversInPageMini)
            mini.layoutInDock()
            #expect(mini.isCoveredInDock)
            browser.root.reveal(false)
            #expect(!browser.root.coversInPageMini)
            mini.layoutInDock()
            #expect(!mini.isCoveredInDock)
            mini.closeInPage(animated: false)
        }
    }

    /// The browser's own command bar opens over the page, not behind the Mini, which comes back as it goes.
    @Test func theMiniMakesWayForTheCommandBar() async throws {
        try await inWindowAsync { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab, in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            browser.commandBar.show(mode: .editCurrent)
            #expect(browser.commandBar.isVisible && mini.isCoveredInDock)
            browser.commandBar.dismiss()
            for _ in 0..<100 where mini.isCoveredInDock { try await Task.sleep(for: .milliseconds(20)) }
            #expect(!mini.isCoveredInDock && !mini.tab.isClosed && mini.isDockedInPage)
            mini.closeInPage(animated: false)
        }
    }

    /// New Split View's empty pane is under a docked Mini, a window over the page: it and its dim step aside, and come
    /// back with Esc (#1055).
    @Test func aDockedMiniStepsAsideForNewSplitView() async throws {
        try await inWindowAsync { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            browser.newSplitView(nil)
            browser.root.layoutSubtreeIfNeeded()
            #expect(browser.root.emptyPane == 1)
            #expect(mini.isCoveredInDock && browser.root.inPageMiniDim?.isHidden == true)
            browser.commandBar.debugEscape()
            for _ in 0..<100 where mini.isCoveredInDock { try await Task.sleep(for: .milliseconds(20)) }
            browser.root.layoutSubtreeIfNeeded()
            #expect(!mini.isCoveredInDock && browser.root.inPageMiniDim?.isHidden == false)
            #expect(mini.isDockedInPage && browser.root.tiles == nil)
            browser.inPageMini.closeShown(animated: false)
        }
    }

    @Test func thePeekWaitsForTheSidebarToTuckAway() async throws {
        try await inWindowAsync { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            // Out it goes before the slide's first frame; back only after the tuck has finished.
            mini.sidebarSlid(show: true, duration: 0.02)
            #expect(mini.isCoveredInDock)
            mini.sidebarSlid(show: false, duration: 0.02)
            mini.layoutInDock()
            #expect(mini.isCoveredInDock)
            try await Task.sleep(for: .milliseconds(150))
            #expect(!mini.isCoveredInDock)
            mini.closeInPage(animated: false)
        }
    }

    @Test func dockedChromeStartsHiddenAndComesDownAtTheTop() {
        inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            #expect(mini.root.chromeOverlay)
            #expect(!mini.root.chromeRevealed)
            mini.root.pointerMoved(to: NSPoint(x: 4, y: 1))
            #expect(mini.root.chromeRevealed)
            mini.closeInPage(animated: false)
        }
    }

    /// One shared preference chooses every standalone Mini's chrome; a docked Mini stays overlay regardless.
    @Test func theSharedPreferenceChoosesStandaloneChromeWhileDockedStaysOverlay() async {
        await withAutohideDefaults { defaults in
            await inWindowAsync { browser, tab in
                for hidesToolbar in [false, true] {
                    MiniChromeAutohide.setOn(hidesToolbar, in: defaults)
                    let standalone = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab, in: browser)
                    defer { standalone.window?.close() }
                    #expect(standalone.presentation == .standalone)
                    #expect(standalone.chromePresentation == (hidesToolbar ? .overlay : .inWindow))
                    #expect(standalone.root.chromeOverlay == hidesToolbar)
                    #expect(standalone.root.chromeRevealed == !hidesToolbar)
                    if hidesToolbar {
                        // The page fills the window, and the window stays a real, closable, movable window.
                        #expect(standalone.root.card.frame == standalone.root.bounds)
                        let window = standalone.window
                        #expect(window?.styleMask.contains(.closable) == true)
                        #expect(window?.styleMask.contains(.miniaturizable) == true)
                        #expect(window?.styleMask.contains(.resizable) == true)
                        #expect(window?.isMovableByWindowBackground == true)
                        #expect(window?.standardWindowButton(.closeButton) != nil)
                        standalone.debugPointerMoved(NSPoint(x: 4, y: 1))
                        #expect(await until(1) { standalone.root.chromeRevealed })
                    }
                    let docked = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                          in: browser, by: .page, dockedIn: browser)
                    #expect(docked.presentation == .inPage)
                    #expect(docked.chromePresentation == .overlay)
                    #expect(docked.root.chromeOverlay)
                    #expect(!docked.root.chromeRevealed)
                    docked.closeInPage(animated: false)
                }
            }
        }
    }

    /// A docked Mini expanded to a window takes the standalone preference too, as any other window of its own does.
    @Test func aPromotedMiniFollowsTheStandaloneChromePreference() async {
        await withAutohideDefaults { defaults in
            inWindow { browser, tab in
                for hidesToolbar in [false, true] {
                    MiniChromeAutohide.setOn(hidesToolbar, in: defaults)
                    let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                        in: browser, by: .page, dockedIn: browser)
                    defer { mini.window?.close() }
                    #expect(mini.root.chromeOverlay)
                    mini.promoteFromPage()
                    #expect(!mini.isDockedInPage)
                    #expect(mini.chromePresentation == (hidesToolbar ? .overlay : .inWindow))
                    #expect(mini.root.chromeOverlay == hidesToolbar)
                }
            }
        }
    }

    /// The edge preview is an in-page Mini: it keeps overlay chrome whether the standalone preference is on or off.
    @Test func theEdgePreviewKeepsOverlayChromeWhateverThePreference() async throws {
        try await withAutohideDefaults { defaults in
            MiniChromeAutohide.setOn(true, in: defaults)
            try inWindow(pageAt: "https://example.test/preview-toolbar") { browser, tab in
                let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
                #expect(mini.presentation == .inPage)
                #expect(mini.chromePresentation == .overlay)
                #expect(mini.root.chromeOverlay)
                #expect(!mini.root.chromeRevealed)
                mini.closeInPage(focusBack: false, animated: false)
            }
        }
    }

    /// Turning the setting on or off changes open standalone Minis at once; a docked Mini keeps its overlay chrome.
    @Test func openMinisFollowTheToolbarSettingAtOnce() async {
        await withAutohideDefaults { defaults in
            inWindow { browser, tab in
                MiniChromeAutohide.setOn(false, in: defaults)
                let standalone = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab, in: browser)
                defer { standalone.window?.close() }
                let docked = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                      in: browser, by: .page, dockedIn: browser)
                defer { docked.closeInPage(animated: false) }
                MiniChromeAutohide.setOn(true, in: defaults)
                MiniWindowController.chromeAutohideChanged()
                #expect(standalone.chromePresentation == .overlay)
                #expect(standalone.root.chromeOverlay && !standalone.root.chromeRevealed)
                standalone.root.layoutSubtreeIfNeeded()
                #expect(standalone.root.card.frame == standalone.root.bounds)
                #expect(docked.chromePresentation == .overlay)
                MiniChromeAutohide.setOn(false, in: defaults)
                MiniWindowController.chromeAutohideChanged()
                #expect(standalone.chromePresentation == .inWindow)
                #expect(!standalone.root.chromeOverlay && standalone.root.chromeRevealed)
                #expect(standalone.window?.acceptsMouseMovedEvents == false)
                #expect(docked.chromePresentation == .overlay)
                #expect(docked.isDockedInPage)
            }
        }
    }

    /// A standalone Mini with its toolbar hidden follows the pointer while it isn't the key window too; a docked Mini
    /// and the toolbar above the page don't track it this way.
    @Test func aHiddenToolbarFollowsThePointerWhenTheMiniIsNotKey() async throws {
        try await withAutohideDefaults { defaults in
            try await inWindowAsync { browser, tab in
                MiniChromeAutohide.setOn(true, in: defaults)
                let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab, in: browser)
                defer { mini.window?.close() }
                let track = try #require(mini.root.onPointerOver)
                track(NSPoint(x: 4, y: 1))
                #expect(await until(1) { mini.root.chromeRevealed })
                let docked = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                      in: browser, by: .page, dockedIn: browser)
                #expect(docked.root.onPointerOver == nil)
                docked.closeInPage(animated: false)
                MiniChromeAutohide.setOn(false, in: defaults)
                MiniWindowController.chromeAutohideChanged()
                #expect(mini.root.onPointerOver == nil)
            }
        }
    }

    /// With the toolbar away the traffic lights hide too, and come back with it; the Window menu and ⌘W still work.
    @Test func theTrafficLightsHideAndShowWithTheToolbar() async throws {
        let name = "InPageMiniHostTests.autohide-lights.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removeScratchSuite(name) }
        let saved = MiniChromeAutohide.defaults
        MiniChromeAutohide.defaults = defaults
        defer { MiniChromeAutohide.defaults = saved }
        try await inWindowAsync { browser, tab in
            func lights(_ mini: MiniWindowController) -> [NSButton] {
                [.closeButton, .miniaturizeButton, .zoomButton].compactMap { mini.window?.standardWindowButton($0) }
            }
            // Off: the lights stay, as before.
            MiniChromeAutohide.setOn(false, in: defaults)
            let plain = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab, in: browser)
            #expect(lights(plain).count == 3 && lights(plain).allSatisfy { !$0.isHidden })
            plain.window?.close()

            MiniChromeAutohide.setOn(true, in: defaults)
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab, in: browser)
            defer { mini.window?.close() }
            let window = try #require(mini.window as? BrowserWindow)
            #expect(lights(mini).count == 3 && lights(mini).allSatisfy { $0.isHidden })
            mini.debugPointerMoved(NSPoint(x: 4, y: 1))
            #expect(await until(1) { mini.root.chromeRevealed })
            #expect(lights(mini).allSatisfy { !$0.isHidden })
            mini.root.setChromeRevealed(false, animated: false)
            #expect(lights(mini).allSatisfy { $0.isHidden })

            // Hidden, the Window menu still minimizes, zooms and closes it.
            for action in [#selector(NSWindow.performMiniaturize(_:)), #selector(NSWindow.performZoom(_:)),
                           #selector(NSWindow.performClose(_:))] {
                let item = NSMenuItem(title: "", action: action, keyEquivalent: "")
                #expect(window.validateMenuItem(item), "\(action)")
            }
            let before = window.frame
            window.performZoom(nil)
            #expect(window.frame != before)
            window.performZoom(nil)

            // Docked, then expanded: the new title bar's lights go with the strip as well.
            let docked = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                  in: browser, by: .page, dockedIn: browser)
            defer { docked.window?.close() }
            #expect(docked.isDockedInPage)
            docked.promoteFromPage()
            #expect(!docked.root.chromeRevealed)
            #expect(lights(docked).count == 3 && lights(docked).allSatisfy { $0.isHidden })

            // ⌘W closes it with its lights hidden.
            window.performClose(nil)
            for _ in 0..<40 where window.isVisible { try await Task.sleep(for: .milliseconds(50)) }
            #expect(!window.isVisible)
        }
    }

    /// Searching and editing keep the toolbar down; closed, it goes back up after the shared delay.
    @Test func overlayChromeStaysForSearchingAndEditingThenHidesAwayFromTheTop() async throws {
        let name = "InPageMiniHostTests.autohide-search.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removeScratchSuite(name) }
        MiniChromeAutohide.setOn(true, in: defaults)
        let saved = MiniChromeAutohide.defaults
        MiniChromeAutohide.defaults = defaults
        defer { MiniChromeAutohide.defaults = saved }
        try await inWindowAsync { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab, in: browser)
            defer { mini.window?.close() }
            #expect(mini.root.chromeOverlay)
            #expect(!mini.root.chromeRevealed)
            let away = NSPoint(x: mini.root.bounds.midX, y: mini.root.bounds.midY)
            mini.debugPointerMoved(NSPoint(x: 4, y: 1))
            #expect(await until(1) { mini.root.chromeRevealed })
            // Editing the address keeps the toolbar down while the pointer is away.
            mini.debugBar("")
            mini.debugPointerMoved(away)
            #expect(mini.root.chromeRevealed)
            mini.debugCommandBar.dismiss(restoringFocus: false)
            // Searching keeps it down too.
            mini.debugFind("")
            #expect(mini.root.chromeRevealed)
            mini.debugPointerMoved(away)
            #expect(mini.root.chromeRevealed)
            // Closed, the toolbar goes back up after the shared delay, with the pointer still away.
            mini.debugFind("close")
            try await Task.sleep(for: .milliseconds(500))
            #expect(!mini.root.chromeRevealed)
        }
    }

    // MARK: Moving the window by a hiding toolbar (#1058)

    /// Hears every press that gets past the toolbar to the page's place.
    private final class PageUnderToolbar: NSView {
        var heard: [NSEvent.EventType] = []
        override func mouseDown(with event: NSEvent) { heard.append(event.type) }
        override func mouseDragged(with event: NSEvent) { heard.append(event.type) }
        override func mouseUp(with event: NSEvent) { heard.append(event.type) }
        override func rightMouseDown(with event: NSEvent) { heard.append(event.type) }
        override func rightMouseUp(with event: NSEvent) { heard.append(event.type) }
        override func otherMouseDown(with event: NSEvent) { heard.append(event.type) }
        override func otherMouseUp(with event: NSEvent) { heard.append(event.type) }
    }

    @Test func aHiddenToolbarLeavesPageClicksAloneUntilThePointerRestsAtTheEdge() async throws {
        try await withAutohideDefaults { defaults in
            MiniChromeAutohide.setOn(true, in: defaults)
            try await inWindowAsync { browser, tab in
                let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab, in: browser)
                defer { mini.window?.close() }
                let window = try #require(mini.window)
                window.layoutIfNeeded()
                let root = mini.root
                let page = PageUnderToolbar(frame: root.card.frame)
                root.addSubview(page, positioned: .above, relativeTo: root.card)
                let edge = NSPoint(x: root.bounds.midX, y: 4)
                let link = NSPoint(x: edge.x, y: Tokens.Metric.miniStripHeight / 2)
                mini.debugPointerMoved(edge)
                #expect(!root.chromeRevealed)
                mini.debugPointerMoved(link)
                try await Task.sleep(for: .milliseconds(350))
                #expect(!root.chromeRevealed)
                let point = root.convert(link, to: nil)
                let hit = try #require(window.contentView?.hitTest(point))
                try #require(hit === page)
                hit.mouseDown(with: try mouse(.leftMouseDown, at: point, in: window))
                hit.mouseUp(with: try mouse(.leftMouseUp, at: point, in: window))
                #expect(page.heard == [.leftMouseDown, .leftMouseUp])

                for offset in stride(from: 0, through: 80, by: 20) {
                    mini.debugPointerMoved(NSPoint(x: edge.x + CGFloat(offset), y: edge.y))
                    try await Task.sleep(for: .milliseconds(60))
                    #expect(!root.chromeRevealed)
                }
                let intercept = try #require((window as? BrowserWindow)?.eventInterceptor)
                for button in [NSEvent.EventType.leftMouseDown, .rightMouseDown, .otherMouseDown] {
                    mini.debugPointerMoved(edge)
                    let event = try mouse(button, at: root.convert(edge, to: nil), in: window)
                    #expect(!intercept(event))
                    try await Task.sleep(for: .milliseconds(300))
                    #expect(!root.chromeRevealed)
                }
                mini.debugPointerMoved(edge)
                #expect(await until(1) { root.chromeRevealed })
                mini.debugPointerMoved(link)
                try await Task.sleep(for: .milliseconds(500))
                #expect(root.chromeRevealed)
            }
        }
    }

    /// A standalone Mini with a page whose toolbar hides, brought down by a pointer at the top, and the presses its
    /// window would be dragged by.
    private func withToolbarOverThePage(_ body: (MiniWindowController, BrowserWindow, () -> [NSEvent]) async throws -> Void) async throws {
        let name = "InPageMiniHostTests.toolbar-drag.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removeScratchSuite(name) }
        let saved = MiniChromeAutohide.defaults
        MiniChromeAutohide.defaults = defaults
        defer { MiniChromeAutohide.defaults = saved }
        MiniChromeAutohide.setOn(true, in: defaults)
        try await inWindowAsync { browser, tab in
            let mini = MiniWindowController.open(fromPage: URL(string: "https://example.test/drag"), configuration: nil, opener: tab,
                                                 in: browser, size: NSSize(width: 900, height: 600))
            defer { mini.window?.close() }
            let window = try #require(mini.window as? BrowserWindow)
            var drags: [NSEvent] = []
            window.debugDrag = { drags.append($0) }
            window.layoutIfNeeded()
            #expect(mini.root.chromeOverlay)
            mini.debugPointerMoved(NSPoint(x: 4, y: 1))
            #expect(await until(1) { mini.root.chromeRevealed })
            try await body(mini, window, { drags })
        }
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, in window: NSWindow, clicks: Int = 1) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
    }

    /// The middle of a view in the toolbar, in the window's terms.
    private func middle(of view: NSView) -> NSPoint {
        view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
    }

    /// A place on the toolbar with nothing of its own.
    private func emptySpot(on strip: MiniStripView) throws -> NSPoint {
        let y = strip.bounds.midY
        let x = try #require(stride(from: strip.bounds.maxX - 1, to: 0, by: -4).first { x in
            strip.subviews.allSatisfy { $0.isHidden || !$0.frame.insetBy(dx: -4, dy: 0).contains(NSPoint(x: x, y: y)) }
        })
        return strip.convert(NSPoint(x: x, y: y), to: nil)
    }

    /// Its empty part is the title bar: a press moves the window, a double-click does what the Mac's title bar does,
    /// and no press gets to the page under it. AppKit gives it these presses only while the Mini is the key window,
    /// which a test's never is, so they are handed to the view under the pointer here.
    @Test func theEmptyPartOfAHidingToolbarMovesTheMini() async throws {
        try await withToolbarOverThePage { mini, window, drags in
            let strip = mini.root.strip
            let page = PageUnderToolbar(frame: mini.root.card.frame)
            mini.root.addSubview(page, positioned: .above, relativeTo: mini.root.card)
            let empty = try emptySpot(on: strip)
            let hit = try #require(window.contentView?.hitTest(empty))
            #expect(hit === strip)
            let press = try mouse(.leftMouseDown, at: empty, in: window)
            hit.mouseDown(with: press)
            #expect(drags() == [press])
            hit.mouseDragged(with: try mouse(.leftMouseDragged, at: empty, in: window))
            hit.mouseUp(with: try mouse(.leftMouseUp, at: empty, in: window))
            hit.rightMouseDown(with: try mouse(.rightMouseDown, at: empty, in: window))
            hit.rightMouseUp(with: try mouse(.rightMouseUp, at: empty, in: window))
            hit.otherMouseDown(with: try mouse(.otherMouseDown, at: empty, in: window))
            hit.otherMouseUp(with: try mouse(.otherMouseUp, at: empty, in: window))
            #expect(page.heard.isEmpty)

            let before = TitleBarAction.lastAt
            TitleBarAction.lastAt = 0
            defer { TitleBarAction.lastAt = before }
            hit.mouseDown(with: try mouse(.leftMouseDown, at: empty, in: window, clicks: 2))
            #expect(TitleBarAction.lastAt > 0)
            #expect(drags().count == 1)
        }
    }

    /// The site and the buttons move the window too, as with the toolbar above the page, and a click on them still
    /// clicks. Back and Forward stay put: they're held for the pages that way.
    @Test func theSiteAndButtonsOfAHidingToolbarMoveTheMini() async throws {
        try await withToolbarOverThePage { mini, window, drags in
            let strip = mini.root.strip
            let controls: [InteractiveView] = [strip.title, strip.reloadButton, strip.siteButton, strip.pinButton, strip.copyButton,
                                               strip.openButton, strip.backButton]
            for control in controls {
                var clicks = 0
                control.onClick = { _ in clicks += 1 }
                control.isEnabled = true
                let from = middle(of: control), before = drags().count
                let press = try mouse(.leftMouseDown, at: from, in: window)
                window.sendEvent(press)
                window.sendEvent(try mouse(.leftMouseDragged, at: NSPoint(x: from.x + 3, y: from.y), in: window))
                #expect(drags().count == before)
                window.sendEvent(try mouse(.leftMouseDragged, at: NSPoint(x: from.x + 6, y: from.y), in: window))
                window.sendEvent(try mouse(.leftMouseUp, at: NSPoint(x: from.x + 6, y: from.y), in: window))
                if control === strip.backButton {
                    #expect(drags().count == before)
                    continue
                }
                #expect(drags().count == before + 1)
                #expect(drags().last === press)
                #expect(clicks == 0)
                window.sendEvent(try mouse(.leftMouseDown, at: from, in: window))
                window.sendEvent(try mouse(.leftMouseUp, at: from, in: window))
                #expect(clicks == 1)
                #expect(drags().count == before + 1)
            }
            // Off, a button is the empty toolbar.
            strip.copyButton.isEnabled = false
            #expect(window.contentView?.hitTest(middle(of: strip.copyButton)) === strip)
            strip.backButton.isEnabled = false
            #expect(window.contentView?.hitTest(middle(of: strip.backButton)) === strip.backButton)

            // Above the page, the title bar does it.
            MiniChromeAutohide.setOn(false, in: MiniChromeAutohide.defaults)
            MiniWindowController.chromeAutohideChanged()
            window.layoutIfNeeded()
            #expect(strip.title.onDragStart == nil)
            #expect(window.contentView?.hitTest(middle(of: strip.copyButton)) === strip.copyButton)
        }
    }

    /// The pointer can leave a window it's dragging: the toolbar stays while the button is down, also under a pointer
    /// back on it once it's let go, and goes as before when the pointer is elsewhere.
    @Test func aHidingToolbarStaysWhileItIsHeld() async throws {
        try await withToolbarOverThePage { mini, window, _ in
            let root = mini.root
            let onStrip = NSPoint(x: root.bounds.midX, y: 4), away = NSPoint(x: root.bounds.midX, y: root.bounds.midY)
            var now = (point: away, leftDown: true)
            root.heldPointer = { now }
            @MainActor func press(at point: NSPoint) throws {
                window.sendEvent(try mouse(.leftMouseDown, at: root.convert(point, to: nil), in: window))
            }
            let empty = root.convert(try emptySpot(on: root.strip), from: nil)
            try press(at: empty)
            mini.debugPointerMoved(away)
            try await Task.sleep(for: .milliseconds(900))
            #expect(root.chromeRevealed)
            // Let go with the pointer on the toolbar again, and no move to say so.
            now = (onStrip, false)
            try await Task.sleep(for: .milliseconds(900))
            #expect(root.chromeRevealed)
            mini.debugPointerMoved(away)
            #expect(await until { !root.chromeRevealed })

            // Let go elsewhere.
            mini.debugPointerMoved(onStrip)
            #expect(await until(1) { root.chromeRevealed })
            now = (away, true)
            try press(at: empty)
            mini.debugPointerMoved(away)
            try await Task.sleep(for: .milliseconds(500))
            #expect(root.chromeRevealed)
            now.leftDown = false
            #expect(await until { !root.chromeRevealed })

            // A button held down on the page keeps nothing.
            mini.debugPointerMoved(onStrip)
            #expect(await until(1) { root.chromeRevealed })
            now.leftDown = true
            try press(at: away)
            mini.debugPointerMoved(away)
            #expect(await until { !root.chromeRevealed })
        }
    }

    /// What opens from a hiding toolbar keeps it: with the space menu or Site Controls open and the pointer on it, below
    /// the toolbar, the toolbar stays, and goes once that's closed. A menu on the page never brings it down (#1057).
    @Test func aHidingToolbarStaysForWhatOpensFromIt() async throws {
        try await withToolbarOverThePage { mini, window, _ in
            let root = mini.root, strip = root.strip
            let onStrip = NSPoint(x: root.bounds.midX, y: 4), away = NSPoint(x: root.bounds.midX, y: root.bounds.midY)
            root.heldPointer = { (away, false) }
            defer { MenuPanel.current?.close(animated: false); SitePanel.closeCurrent() }

            strip.spaceChip.onClick?(try mouse(.leftMouseDown, at: middle(of: strip.spaceChip), in: window))
            #expect(MenuPanel.current?.anchor === strip.spaceChip)
            mini.debugPointerMoved(away)
            try await Task.sleep(for: .milliseconds(900))
            #expect(root.chromeRevealed)
            MenuPanel.current?.close(animated: false)
            #expect(await until { !root.chromeRevealed })

            mini.debugPointerMoved(onStrip)
            #expect(await until(1) { root.chromeRevealed })
            mini.showSiteControls()
            #expect(SitePanel.isOpen(in: window))
            mini.debugPointerMoved(away)
            try await Task.sleep(for: .milliseconds(900))
            #expect(root.chromeRevealed)
            SitePanel.closeCurrent()
            #expect(await until { !root.chromeRevealed })

            mini.debugPointerMoved(onStrip)
            #expect(await until(1) { root.chromeRevealed })
            MenuPanel.show([.item(.init(title: "Page") {})], from: root.card)
            mini.debugPointerMoved(away)
            #expect(await until { !root.chromeRevealed })
            #expect(MenuPanel.current != nil)
            mini.debugPointerMoved(away)
            #expect(!root.chromeRevealed)
        }
    }

    /// Over a page it's docked in, the Mini stays where it is, and the page under its toolbar still hears nothing.
    @Test func theEmptyPartOfADockedToolbarMovesNothing() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: URL(string: "https://example.test/docked"), configuration: nil, opener: tab,
                                                 in: browser, by: .page, dockedIn: browser)
            defer { mini.closeInPage(animated: false) }
            let window = try #require(mini.window as? BrowserWindow)
            var drags = 0
            window.debugDrag = { _ in drags += 1 }
            window.layoutIfNeeded()
            mini.root.pointerMoved(to: NSPoint(x: 4, y: 1))
            let page = PageUnderToolbar(frame: mini.root.card.frame)
            mini.root.addSubview(page, positioned: .above, relativeTo: mini.root.card)
            let empty = try emptySpot(on: mini.root.strip)
            let hit = try #require(window.contentView?.hitTest(empty))
            #expect(hit === mini.root.strip)
            hit.mouseDown(with: try mouse(.leftMouseDown, at: empty, in: window))
            hit.mouseUp(with: try mouse(.leftMouseUp, at: empty, in: window))
            #expect(mini.root.strip.title.onDragStart == nil)
            #expect(drags == 0)
            #expect(page.heard.isEmpty)
        }
    }

    @Test func theStripGoesBackUpWhileThePointerRestsAway() async throws {
        try await inWindowAsync { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            #expect(!mini.root.chromeRevealed)
            mini.root.pointerMoved(to: NSPoint(x: 4, y: 1))
            #expect(mini.root.chromeRevealed)
            // The edge sidebar samples the pointer every 0.05 s: a pointer resting away from the top still lets the
            // strip go back up.
            let window = try #require(mini.window)
            let away = window.convertToScreen(NSRect(x: 4, y: 40, width: 0, height: 0)).origin
            for _ in 0..<10 {
                try await Task.sleep(for: .milliseconds(50))
                mini.pointerMoved(toScreen: away)
            }
            #expect(!mini.root.chromeRevealed)
            mini.closeInPage(animated: false)
        }
    }

    @Test func theEdgePreviewBorrowsTheRowsLivePage() throws {
        try inWindow(pageAt: "https://example.test/live") { browser, tab in
            let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
            let holder = try #require(tab.pageHolder)
            // The row's own tab, not a second load: the Mini shows the page the browser already has.
            #expect(mini.tab === tab)
            #expect(tab.host === mini)
            #expect(mini.root.card.webView === tab.webView)
            #expect(browser.root.card.webView === tab.webView)
            #expect(holder.superview != nil)
            #expect(!tab.isOutsideTabList)
            mini.closeInPage(focusBack: false, animated: false)
            // Closing the preview gives the page back; the tab is still in the browser's list, unclosed.
            #expect(!tab.isClosed)
            #expect(tab.host === browser)
            #expect(!tab.isOutsideTabList)
            #expect(tab.pageHolder === holder)
            #expect(browser.root.card.webView === tab.webView)
            #expect(holder.superview != nil)
            #expect(!MiniWindowController.all.contains { $0 === mini })
        }
    }

    /// A page whose video floats in Picture in Picture is not borrowed until that Picture in Picture has ended; once
    /// it ends, the row's own page is lent to the preview and comes back on close (#1017).
    @Test func aPageInPictureInPictureIsBorrowedAfterItsPictureInPictureEnds() throws {
        try inWindow(pageAt: "https://example.test/pip") { browser, tab in
            var presentation = EdgeLensPolicy.Presentation.pictureInPicture
            EdgeLensPolicy.debugPresentation = { $0 === tab ? presentation : .none }
            EdgeLensPolicy.debugEndPresentation = { _, done in
                presentation = .none
                done()
            }
            defer {
                EdgeLensPolicy.debugPresentation = nil
                EdgeLensPolicy.debugEndPresentation = nil
            }
            let holder = try #require(tab.pageHolder)
            let origin = holder.superview
            #expect(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser) == nil)
            #expect(tab.host === browser)
            #expect(holder.superview === origin)
            #expect(tab.webView?.window === browser.window)
            #expect(browser.root.card.webView === tab.webView)
            #expect(!MiniWindowController.all.contains { $0.tab === tab })

            EdgeLensPolicy.endPresentation(of: tab) { #expect($0) }
            #expect(presentation == .none)
            let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
            #expect(mini.tab === tab)
            #expect(tab.host === mini)
            #expect(mini.root.card.webView === tab.webView)
            mini.closeInPage(focusBack: false, animated: false)
            #expect(tab.host === browser)
            #expect(holder.superview != nil)
            #expect(browser.root.card.webView === tab.webView)
        }
    }

    /// Picture in Picture started while the page is in the preview ends before the page returns to its tab, instead of
    /// moving a presenting web view back into the browser card (#985, #1017).
    @Test func aPictureInPictureStartedInThePreviewEndsBeforeThePageGoesBack() async throws {
        try await inWindowAsync(pageAt: "https://example.test/pip-in-preview") { browser, tab in
            var presentation = EdgeLensPolicy.Presentation.none
            var finish: (@MainActor () -> Void)?
            EdgeLensPolicy.debugPresentation = { $0 === tab ? presentation : .none }
            EdgeLensPolicy.debugEndPresentation = { _, done in finish = done }
            defer {
                EdgeLensPolicy.debugPresentation = nil
                EdgeLensPolicy.debugEndPresentation = nil
            }
            let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
            presentation = .pictureInPicture
            #expect(mini.closeInPage(focusBack: false, animated: false))
            // The page stays in the preview while Picture in Picture ends; the holder is not moved under it.
            #expect(tab.host === mini)
            #expect(tab.webView?.window === mini.window)
            #expect(MiniWindowController.all.contains { $0 === mini })

            presentation = .none
            let end = try #require(finish)
            end()
            #expect(await until { tab.host === browser })
            #expect(tab.webView?.window === browser.window)
            #expect(browser.root.card.webView === tab.webView)
            #expect(!MiniWindowController.all.contains { $0 === mini })
        }
    }

    /// Closing a preview whose page is in Picture in Picture waits for the page's own report, not just WebKit's completion,
    /// before the page goes back to its tab (#1017).
    @Test func aCompletionBeforeThePageSaysItEndedKeepsTheClosingPreview() async throws {
        try await inWindowAsync(pageAt: "https://example.test/pip-close-early") { browser, tab in
            var presentation = EdgeLensPolicy.Presentation.none
            var finish: (@MainActor () -> Void)?
            EdgeLensPolicy.debugPresentation = { $0 === tab ? presentation : .none }
            EdgeLensPolicy.debugEndPresentation = { _, done in finish = done }
            defer {
                EdgeLensPolicy.debugPresentation = nil
                EdgeLensPolicy.debugEndPresentation = nil
            }
            let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
            presentation = .pictureInPicture
            #expect(mini.closeInPage(focusBack: false, animated: false))
            #expect(tab.host === mini)
            // WebKit's completion arrives while the page still reports Picture in Picture.
            let done = try #require(finish)
            done()
            #expect(tab.host === mini)
            #expect(tab.webView?.window === mini.window)
            #expect(MiniWindowController.all.contains { $0 === mini })
            // The page's report catches up: the page returns to its tab.
            presentation = .none
            #expect(await until(3) { tab.host === browser })
            #expect(tab.webView?.window === browser.window)
            #expect(!MiniWindowController.all.contains { $0 === mini })
        }
    }

    /// WebKit never says Picture in Picture has ended: the page goes back all the same, after a bounded wait (#1017).
    @Test func aPictureInPictureThatNeverEndsStillGivesThePageBack() async throws {
        try await inWindowAsync(pageAt: "https://example.test/pip-stuck") { browser, tab in
            var ends = 0
            var presentation = EdgeLensPolicy.Presentation.none
            EdgeLensPolicy.debugPresentation = { $0 === tab ? presentation : .none }
            EdgeLensPolicy.debugEndPresentation = { _, _ in ends += 1 }
            defer {
                EdgeLensPolicy.debugPresentation = nil
                EdgeLensPolicy.debugEndPresentation = nil
            }
            let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
            presentation = .pictureInPicture
            #expect(mini.closeInPage(focusBack: false, animated: false))
            // Asked to go at once, its window is out of sight while the page waits.
            #expect(mini.window?.isVisible == false)
            #expect(tab.host === mini)
            #expect(await until(EdgeLensPolicy.endingLimit + 3) { tab.host === browser })
            #expect(ends == 1)
            #expect(browser.root.card.webView === tab.webView)
            #expect(tab.webView?.window === browser.window)
            #expect(!MiniWindowController.all.contains { $0 === mini })
        }
    }

    /// Open in Zigzag chosen while a closing preview waits for Picture in Picture: the browser comes to the tab (#1017).
    @Test func openInZigzagDuringTheWaitIsNotLost() async throws {
        try await inWindowAsync(pageAt: "https://example.test/pip-open-in") { browser, tab in
            var presentation = EdgeLensPolicy.Presentation.none
            var finish: (@MainActor () -> Void)?
            EdgeLensPolicy.debugPresentation = { $0 === tab ? presentation : .none }
            EdgeLensPolicy.debugEndPresentation = { _, done in finish = done }
            defer {
                EdgeLensPolicy.debugPresentation = nil
                EdgeLensPolicy.debugEndPresentation = nil
            }
            let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
            let other = browser.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tab.spaceID)
            #expect(browser.tabManager.selectedTab === other)
            presentation = .pictureInPicture
            mini.openInZigzag()
            mini.closeInPage(focusBack: false)
            presentation = .none
            finish?()
            #expect(await until { browser.tabManager.selectedTab === tab && tab.host === browser })
            #expect(!MiniWindowController.all.contains { $0 === mini })
        }
    }

    @Test func aBorrowedPageComesBackToACardThatHadClearedIt() throws {
        try inWindow(pageAt: "https://example.test/cleared") { browser, tab in
            let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
            let holder = try #require(tab.pageHolder)
            // While the Mini has the page, the card can clear it — the “shown in another window” state, or a card
            // left with no page. Returning has to go through the card so that state goes too; re-adding the holder
            // behind its back left the active page dead until another tab and back.
            browser.root.card.showElsewhere(tab)
            #expect(browser.root.card.webView == nil)
            mini.closeInPage(focusBack: false, animated: false)
            #expect(tab.pageHolder === holder)
            #expect(holder.superview != nil)
            #expect(browser.root.card.webView === tab.webView)
            #expect(browser.root.card.shownElsewhere == nil)
            #expect(tab.host === browser)
        }
    }

    @Test func aCardLayoutDoesNotStealAPageDockedInAMini() throws {
        try inWindow(pageAt: "https://example.test/docked") { browser, tab in
            let host = SlidingDockHost(browser: browser)
            let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: host))
            let holder = try #require(tab.pageHolder)
            // A space switch lays the browser's cards out again while the preview has the page. The card must keep
            // saying which page it is for, but must not move the holder out of the Mini and leave the preview blank.
            #expect(holder.window === mini.window)
            browser.root.card.show(nil)
            #expect(holder.window === mini.window)
            #expect(mini.root.card.webView === tab.webView)
            browser.root.card.show(tab.webView)
            #expect(browser.root.card.webView === tab.webView)
            #expect(mini.root.card.webView === tab.webView)
            #expect(holder.window === mini.window)
            #expect(holder.superview != nil)
            mini.closeInPage(focusBack: false, animated: false)
            #expect(holder.window === browser.window)
            #expect(holder.superview != nil)
        }
    }

    @Test func aCardLayoutDoesNotResizeAPageDockedInAMini() throws {
        try inWindow(pageAt: "https://example.test/room") { browser, tab in
            // The edge's page pill is narrower than the browser's card, as it is on screen.
            let card = browser.root.cardFrame
            let host = SlidingDockHost(browser: browser, pageFrame: NSRect(x: card.minX, y: card.minY,
                                                                           width: card.width / 2, height: card.height))
            let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: host))
            let holder = try #require(tab.pageHolder)
            let page = try #require(tab.webView)
            let room = holder.frame
            #expect(holder.window === mini.window)
            #expect(room.width < card.width)
            // The row's tab becomes the browser's while the Mini has its page: the card lays out again for it.
            browser.root.card.show(nil)
            browser.root.card.show(tab.webView)
            // The card says the page is its own; the Mini keeps the page's room, so the page is not laid out
            // for the card and clipped by the Mini.
            #expect(browser.root.card.webView === page)
            #expect(mini.root.card.webView === page)
            #expect(holder.window === mini.window)
            #expect(holder.frame == room)
            mini.closeInPage(focusBack: false, animated: false)
        }
    }

    @Test func aBorrowedPreviewKeepsTheSpaceChipHidden() throws {
        try inWindow(pageAt: "https://example.test/space-chip") { browser, tab in
            let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
            #expect(mini.isBorrowingPage)
            // The tab still belongs to the browser's list: moving it from the preview would move it there without
            // that list knowing.
            #expect(mini.root.strip.spaceChip.isHidden)
            mini.closeInPage(focusBack: false, animated: false)
        }
    }

    @Test func reopeningDuringTheFoldOutEndsTheOldBorrowFirst() throws {
        try inWindow(pageAt: "https://example.test/reopen") { browser, tab in
            let first = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
            // Start the fold-out without waiting for it: the leaving Mini still has the page for a moment.
            first.closeInPage(focusBack: false, animated: true)
            #expect(first.isLeavingDock)
            #expect(tab.host === first)
            // Reopening the same row must take the page back from the leaving Mini now. Left to finish on its own, it
            // records itself as the page's host after the new Mini borrowed it, and then gives the page back under
            // the new one, leaving the tab with no host and a blank page.
            let second = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
            #expect(tab.host === second)
            #expect(second.root.card.webView === tab.webView)
            #expect(!MiniWindowController.all.contains { $0 === first })
            second.closeInPage(focusBack: false, animated: false)
            #expect(tab.host === browser)
            #expect(browser.root.card.webView === tab.webView)
            #expect(tab.pageHolder?.superview != nil)
            #expect(!tab.isClosed)
        }
    }

    @Test func aBorrowedPageSelectedWhileOutComesBackToTheCard() throws {
        try inWindow(pageAt: "https://example.test/one", and: "https://example.test/two") { browser, _, second in
            // A row that wasn't selected: its page is in no card when the preview borrows it.
            second.ensureWebView()
            let mini = try #require(MiniWindowController.openPreview(of: second, from: browser, dockedIn: browser))
            let holder = try #require(second.pageHolder)
            #expect(holder.window === mini.window)
            // Its tab is selected while the preview has it; the card counts it as its own and leaves it there.
            browser.tabManager.select(second)
            browser.window?.layoutIfNeeded()
            #expect(browser.root.card.webView === second.webView)
            #expect(holder.window === mini.window)
            mini.closeInPage(focusBack: false, animated: false)
            // Given back, the page is in the card that shows its tab, not left out with nowhere to be.
            #expect(second.host === browser)
            #expect(browser.root.card.webView === second.webView)
            #expect(holder.window === browser.window)
            #expect(holder.isDescendant(of: browser.root.card))
        }
    }

    @Test func openInZigzagGivesTheBorrowedPageBackToItsTab() throws {
        try inWindow(pageAt: "https://example.test/open") { browser, tab in
            let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
            // Nothing on screen to fade: Open in Zigzag runs at once.
            mini.window?.alphaValue = 0
            mini.openInZigzag()
            #expect(!tab.isClosed)
            #expect(tab.host === browser)
            #expect(browser.tabManager.selectedTab === tab)
            #expect(browser.root.card.webView === tab.webView)
            #expect(!MiniWindowController.all.contains { $0 === mini })
            #expect(!MiniWindowController.all.contains { $0.tab === tab })
        }
    }

    @Test func expandingThePreviewTakesTheRowsTabOutOfTheList() throws {
        try inWindow(pageAt: "https://example.test/expand") { browser, tab in
            let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: browser))
            mini.promoteFromPage()
            #expect(!mini.isDockedInPage)
            // Expanded, the page is a Mini of its own: its row leaves the browser and the Mini owns it.
            #expect(browser.tabManager.tab(with: tab.id) == nil)
            #expect(tab.isOutsideTabList)
            #expect(tab.host === mini)
            mini.window?.close()
            #expect(tab.isClosed)
        }
    }

    /// A variant that wants to keep above other apps asks the shared presentation once; it applies when the Mini is
    /// promoted out of the page, not only when it opens as a window.
    @Test func aPromotedMiniKeepsOnTopWhenItAskedTo() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, dockedIn: browser)
            defer { mini.window?.close() }
            let window = try #require(mini.window)
            #expect(!KeepOnTop.isOn(window))
            mini.keepsOnTopAsWindow = true
            mini.promoteFromPage()
            #expect(!mini.isDockedInPage)
            #expect(KeepOnTop.isOn(window))
        }
    }

    @Test(.animationsOn) func theEdgePreviewSlidesInAndOutFromTheSidebarsSide() async throws {
        try await inWindowAsync(pageAt: "https://example.test/slide") { browser, tab in
            let host = SlidingDockHost(browser: browser)
            let mini = try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: host))
            // Coming in: the page is already at its final layout, masked from the sidebar's side.
            #expect(mini.root.layer?.mask != nil)
            #expect(mini.window?.hasShadow == false)
            try await Task.sleep(for: .milliseconds(400))
            #expect(mini.root.layer?.mask == nil)
            #expect(mini.window?.hasShadow == true)
            // Going: covered again from the sidebar's side, then the window closes.
            mini.closeInPage(focusBack: false, animated: true)
            #expect(mini.root.layer?.mask != nil)
            #expect(mini.window?.hasShadow == false)
            try await Task.sleep(for: .milliseconds(400))
            #expect(!mini.isDockedInPage)
            #expect(mini.window?.isVisible != true)
            #expect(!tab.isClosed)
            #expect(tab.host === browser)
        }
    }

    /// Closed while it's still coming out, the preview goes back from where it is, never jumping to its full width
    /// first (#1057).
    @Test(.animationsOn) func anEdgePreviewClosedAsItOpensFoldsFromWhereItIs() async throws {
        try await inWindowAsync(pageAt: "https://example.test/slide-back") { browser, tab in
            let host = SlidingDockHost(browser: browser)
            @MainActor func open() throws -> MiniWindowController {
                try #require(MiniWindowController.openPreview(of: tab, from: browser, dockedIn: host))
            }
            @MainActor func fold(_ mini: MiniWindowController) throws -> CGFloat {
                mini.closeInPage(focusBack: false, animated: true)
                let slide = try #require(mini.root.layer?.mask?.animation(forKey: "pageSlideOut") as? CABasicAnimation)
                return try #require(slide.fromValue as? CGFloat)
            }
            // Before any of it shows.
            let unseen = try open()
            #expect(try fold(unseen) == 0)
            #expect(await until { !unseen.isDockedInPage })

            // Partway: its slide held halfway, as a busy Mac can miss the moment. The width it's going to is whole already.
            let mini = try open()
            let mask = try #require(mini.root.layer?.mask), full = mini.root.bounds.width
            let held = CABasicAnimation(keyPath: "bounds.size.width")
            held.fromValue = full / 2
            held.toValue = full / 2
            held.duration = 60
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            mask.add(held, forKey: "pageSlideIn")
            mask.bounds.size.width = full
            CATransaction.commit()
            CATransaction.flush()
            #expect(abs(try fold(mini) - full / 2) < 1)
            #expect(await until { !mini.isDockedInPage })
            #expect(tab.host === browser)
        }
    }

    @Test func automaticNewWindowLinksStayInThePeek() {
        #expect(MiniWindowController.keepsDockedLink(navigationType: .linkActivated, opensInBackground: false,
                                                     hasWindowFeatures: false, hasPendingCommand: false, loads: true))
        #expect(MiniWindowController.keepsDockedLink(navigationType: .other, opensInBackground: false,
                                                     hasWindowFeatures: false, hasPendingCommand: false, loads: true))
        // Not ours to keep: a background tab, another window, a menu command, a sized popup, or an address a page may
        // not open.
        #expect(!MiniWindowController.keepsDockedLink(navigationType: .linkActivated, opensInBackground: true,
                                                      hasWindowFeatures: false, hasPendingCommand: false, loads: true))
        #expect(!MiniWindowController.keepsDockedLink(navigationType: .linkActivated, opensInBackground: false,
                                                      hasWindowFeatures: false, hasPendingCommand: true, loads: true))
        #expect(!MiniWindowController.keepsDockedLink(navigationType: .linkActivated, opensInBackground: false,
                                                      hasWindowFeatures: true, hasPendingCommand: false, loads: true))
        #expect(!MiniWindowController.keepsDockedLink(navigationType: .linkActivated, opensInBackground: false,
                                                      hasWindowFeatures: false, hasPendingCommand: false, loads: false))
    }

    @Test func backgroundTabRequestsStillOpenATab() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            let before = browser.tabManager.tabs(in: browser.tabManager.currentSpaceID).count
            mini.tab(mini.tab, openURL: URL(string: "about:blank#next")!, disposition: .backgroundTab, by: .page)
            #expect(browser.tabManager.tabs(in: browser.tabManager.currentSpaceID).count == before + 1)
            mini.closeInPage(animated: false)
        }
    }

    @Test func aForegroundTabRequestStaysInThePeek() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            let before = browser.tabManager.tabs(in: browser.tabManager.currentSpaceID).count
            mini.tab(mini.tab, openURL: URL(string: "about:blank#next")!, disposition: .foregroundTab, by: .page)
            #expect(browser.tabManager.tabs(in: browser.tabManager.currentSpaceID).count == before)
            #expect(mini.holdsPage)
            mini.closeInPage(animated: false)
        }
    }

    @Test func promotingTakesTheMiniOutIntoAWindowOfItsOwn() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            let window = try #require(mini.window)
            let card = window.frame
            mini.promoteFromPage()
            #expect(!mini.isDockedInPage)
            #expect(window.parent == nil)
            #expect(window.styleMask.contains(.titled))
            #expect(window.styleMask.contains(.closable))
            #expect(window.isExcludedFromWindowsMenu == false)
            #expect(window.frame.height > card.height)
            #expect(!browser.root.hasInPageMini)
            #expect(browser.root.inPageMiniDim == nil)
            mini.window?.close()
        }
    }

    // MARK: Closing while docked

    @Test func performCloseClosesTheDockedMiniAndItsPage() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            let window = try #require(mini.window)
            browser.inPageMini.debugAdopt(mini, from: tab)
            #expect(browser.hasInPageMiniEscMonitor)
            // No fade to wait for: the borderless child's close is synchronous, as ⌘W's is.
            window.alphaValue = 0
            window.performClose(nil)
            #expect(!mini.isDockedInPage)
            #expect(mini.tab.isClosed)
            #expect(browser.inPageMini.record == nil)
            #expect(!browser.hasInPageMiniEscMonitor)
            #expect(!browser.root.hasInPageMini)
            #expect(browser.root.inPageMiniDim == nil)
            #expect(!MiniWindowController.all.contains { $0 === mini })
        }
    }

    @Test func aTabsCloseRequestClosesTheDockedMini() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            try #require(mini.window).alphaValue = 0
            browser.inPageMini.debugAdopt(mini, from: tab)
            mini.tabDidRequestClose(mini.tab)
            #expect(!mini.isDockedInPage)
            #expect(mini.tab.isClosed)
            #expect(browser.inPageMini.record == nil)
            #expect(!browser.root.hasInPageMini)
        }
    }

    @Test func closingTheWindowItselfLetsGoOfTheHostAndDim() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            mini.window?.close()
            #expect(!mini.isDockedInPage)
            #expect(mini.tab.isClosed)
            #expect(browser.inPageMini.record == nil)
            #expect(!browser.hasInPageMiniEscMonitor)
            #expect(!browser.root.hasInPageMini)
        }
    }

    @Test func closingReleasesTheHostRecordAndTheController() async throws {
        try await inWindowAsync { browser, tab in
            weak var weakMini: MiniWindowController?
            var mini: MiniWindowController? = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                                       in: browser, by: .page, dockedIn: browser)
            weakMini = mini
            browser.inPageMini.debugAdopt(try #require(mini), from: tab)
            #expect(browser.inPageMini.record?.controller === mini)
            mini?.window?.alphaValue = 0
            mini?.closeInPage()
            #expect(browser.inPageMini.record == nil)
            #expect(!MiniWindowController.all.contains { $0 === mini })
            mini = nil
            // The record no longer owns it, and its callbacks hold it weakly; AppKit finishes letting the window go.
            try await Task.sleep(for: .milliseconds(200))
            #expect(weakMini == nil)
        }
    }

    // MARK: Undocking and full screen

    @Test func expandingFromAKeptOnTopBrowserGivesANormalWindow() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            let window = try #require(mini.window)
            // A child inherits a Keep on Top parent's level, and keeps it after it is removed.
            window.level = .floating
            mini.promoteFromPage()
            #expect(window.level == .normal)
            #expect(!mini.isDockedInPage)
            window.close()
        }
    }

    @Test func aFailedFullScreenTransitionBringsTheDockedMiniBack() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            let window = try #require(browser.window)
            NotificationCenter.default.post(name: NSWindow.willEnterFullScreenNotification, object: window)
            #expect(mini.isWaitingForParentFullScreen)
            browser.windowDidFailToEnterFullScreen(window)
            #expect(!mini.isWaitingForParentFullScreen)
            NotificationCenter.default.post(name: NSWindow.willExitFullScreenNotification, object: window)
            #expect(mini.isWaitingForParentFullScreen)
            browser.windowDidFailToExitFullScreen(window)
            #expect(!mini.isWaitingForParentFullScreen)
            mini.window?.alphaValue = 0
            mini.closeInPage()
        }
    }

    @Test func aDockedMiniIsNotSavedForAnUpdatesRestart() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: URL(string: "https://example.com/"), configuration: nil,
                                                opener: tab, in: browser, by: .page, dockedIn: browser)
            #expect(mini.savedForRelaunch == nil)
            mini.promoteFromPage()
            #expect(mini.savedForRelaunch != nil)
            mini.window?.close()
        }
    }

    // MARK: The off path

    @Test func theStandaloneViewOrderIsTheSameAsMain() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab, in: browser)
            let root = mini.root
            func index(_ view: NSView) -> Int? { root.subviews.firstIndex { $0 === view } }
            // Front to back: bar, strip, page, overlay, then the glow and the command bar over all of it.
            let order = [root.bar, root.strip, root.card, root.overlay, root.attentionEdge, root.barLayer].compactMap(index)
            #expect(order.count == 6)
            #expect(order == order.sorted())
            mini.window?.close()
        }
    }

    @Test func theStandaloneViewOrderComesBackAfterDocking() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            let root = mini.root
            func index(_ view: NSView) -> Int { root.subviews.firstIndex { $0 === view } ?? -1 }
            // Docked, the page fills the card under the strip.
            #expect(index(root.card) < index(root.bar))
            #expect(index(root.bar) < index(root.strip))
            mini.promoteFromPage()
            // Standalone again, the strip is above the page as in main.
            #expect(index(root.bar) < index(root.strip))
            #expect(index(root.strip) < index(root.card))
            mini.window?.close()
        }
    }

    @Test func theEscMonitorIsOnlyInstalledWhileAMiniIsDocked() throws {
        try inWindow { browser, tab in
            #expect(!browser.hasInPageMiniEscMonitor)
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            #expect(browser.hasInPageMiniEscMonitor)
            mini.window?.alphaValue = 0
            mini.closeInPage()
            #expect(!browser.hasInPageMiniEscMonitor)
        }
    }

    // MARK: ⌘W and window.close() through the Mini's own actions

    @Test func commandWClosesTheDockedMini() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            // No fade to wait for, so a locked screen's stalled animations can't hold the close.
            try #require(mini.window).alphaValue = 0
            // ⌘W in the Mini is its own Close Tab, which presses the borderless window's close.
            mini.closeTab(nil)
            #expect(!mini.isDockedInPage)
            #expect(mini.window?.isVisible != true)
            #expect(mini.tab.isClosed)
            #expect(browser.inPageMini.record == nil)
            #expect(!browser.root.hasInPageMini)
        }
    }

    @Test func aPagesWindowCloseClosesTheDockedMini() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            try #require(mini.window).alphaValue = 0
            mini.tabDidRequestClose(mini.tab)
            #expect(!mini.isDockedInPage)
            #expect(mini.window?.isVisible != true)
            #expect(mini.tab.isClosed)
            #expect(browser.inPageMini.record == nil)
        }
    }

    @Test func commandWOnAStandaloneMiniStillClosesItsWindow() async throws {
        try await inWindowAsync { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab, in: browser, by: .page)
            #expect(!mini.isDockedInPage)
            #expect(mini.window?.styleMask.contains(.closable) == true)
            mini.closeTab(nil)
            try await Task.sleep(for: .milliseconds(800))
            #expect(mini.window?.isVisible != true)
            #expect(mini.tab.isClosed)
            #expect(!MiniWindowController.all.contains { $0 === mini })
        }
    }

    @Test func performCloseOnABrowserWindowStillClosesIt() throws {
        try inWindow { browser, _ in
            let window = try #require(browser.window)
            window.performClose(nil)
            #expect(browser.windowClosed)
            #expect(!window.isVisible)
        }
    }

    @Test func closeWindowStaysOnForADockedMini() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            let window = try #require(mini.window)
            let item = NSMenuItem(title: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "W")
            #expect(window.validateMenuItem(item))
            mini.closeInPage(animated: false)
        }
    }

    // MARK: What puts it away

    @Test func commandTOpensTheBrowsersNewTabBarAndDropsTheDockedMini() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            try #require(mini.window).alphaValue = 0
            // The menu bar's ⌘T reaches the Mini, which hands it to the browser rather than letting it act behind
            // the page it's over.
            mini.newTab(nil)
            #expect(!mini.isDockedInPage)
            #expect(browser.inPageMini.record == nil)
            #expect(!browser.root.hasInPageMini)
            #expect(browser.commandBar.isVisible)
            #expect(browser.commandBar.mode == .newTab)
        }
    }

    @Test func theDockedMiniTakesEscFromThePageButNotFromPickedRows() throws {
        try inWindow { browser, tab in
            let other = browser.tabManager.newTab(url: URL(string: "about:blank"), select: false)
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            let window = try #require(browser.window)
            let page = try #require(browser.root.paneCards.compactMap(\.webView).first)
            window.makeFirstResponder(page)
            #expect(browser.inPageMiniPageHasKeyboard)
            // Picked rows keep Esc to clear the pick, rather than closing the Mini first.
            browser.sidebar.list.mark(pages: [tab, other])
            #expect(!browser.inPageMiniPageHasKeyboard)
            mini.closeInPage(animated: false)
        }
    }

    private func esc(_ flags: NSEvent.ModifierFlags = [], at time: TimeInterval = 0) throws -> NSEvent {
        try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: time, windowNumber: 0, context: nil,
                                      characters: "\u{1b}", charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
    }

    /// Esc with ⇧, ⌥ or ⌃ is the page's.
    @Test func escWithAModifierIsThePages() throws {
        let mini = MiniWindowController.open(url: try #require(URL(string: "about:blank")))
        defer { mini.window?.close() }
        mini.window?.makeFirstResponder(mini.tab.webView)
        for (i, flags) in [NSEvent.ModifierFlags.shift, .option, .control].enumerated() {
            #expect(!mini.noteEscape(try esc(flags, at: 100 + Double(i) * 0.1)))
        }
        #expect(!mini.tab.isClosed)
        #expect(mini.noteEscape(try esc(at: 200)))
    }

    /// In a call, Esc once or twice goes to the page and never ends it; without one it closes the Mini as before.
    @Test func escDoesNotEndACallInItsOwnWindow() async throws {
        let mini = MiniWindowController.open(url: try #require(URL(string: "about:blank")))
        defer { mini.window?.close() }
        try #require(mini.window).alphaValue = 0
        mini.window?.makeFirstResponder(mini.tab.webView)
        mini.tab.debugShowCapture(microphone: .active)
        #expect(!mini.noteEscape(try esc(at: 100)))
        #expect(!mini.noteEscape(try esc(at: 100.2)))
        // The page left it alone.
        mini.cancelOperation(nil)
        try await Task.sleep(for: .milliseconds(400))
        #expect(!mini.tab.isClosed)
        mini.tab.debugShowCapture()
        #expect(mini.noteEscape(try esc(at: 200)))
        #expect(await until { mini.tab.isClosed })
    }

    /// ⌘W with the command bar open puts the bar away first, in the Mini's window and in one with a Mini over its page.
    @Test func commandWPutsTheCommandBarAwayBeforeTheMini() throws {
        let alone = MiniWindowController.open(url: try #require(URL(string: "about:blank")))
        defer { alone.window?.close() }
        alone.openLocation(nil)
        try #require(alone.debugCommandBar.isVisible)
        alone.closeTab(nil)
        #expect(!alone.debugCommandBar.isVisible && !alone.tab.isClosed)

        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab, in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            try #require(mini.window).alphaValue = 0
            browser.commandBar.show(mode: .editCurrent)
            try #require(browser.commandBar.isVisible)
            browser.closeTab(nil)
            #expect(!browser.commandBar.isVisible && !mini.tab.isClosed)
            browser.closeTab(nil)
            #expect(mini.tab.isClosed && !tab.isClosed)
        }
    }

    @Test func escClosesTheDockedMini() async throws {
        try await inWindowAsync { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            let esc = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                    windowNumber: 0, context: nil, characters: "\u{1b}",
                                                    charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
            try #require(mini.window).alphaValue = 0
            #expect(browser.inPageMini.escapePressed(esc))
            // The page is asked first whether it keeps Esc, so the close can come a moment later.
            for _ in 0..<50 where mini.isDockedInPage { try await Task.sleep(for: .milliseconds(100)) }
            #expect(!mini.isDockedInPage)
            #expect(browser.inPageMini.record == nil)
            #expect(!browser.root.hasInPageMini)
        }
    }

    /// Esc on a docked Mini whose page has changes it may lose asks first, as closing its window does; Stay keeps
    /// it docked, Leave closes it (#871).
    @Test func escOnAnEditedPageAsksAndStayKeepsTheMini() async throws {
        let server = try LocalPageServer { _, _ in
            .html("<!doctype html><title>draft</title><div style='height:300px'>draft</div><script>addEventListener('beforeunload', e => { e.preventDefault(); e.returnValue = ''; });</script>")
        }
        defer { server.stop() }
        let address = try await server.start()
        try await inWindowAsync { browser, tab in
            let mini = MiniWindowController.open(fromPage: address, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            defer { PageDialogSheet.debugConfirm() }
            #expect(await until { mini.tab.webView?.isLoading == false && mini.tab.webView?.title == "draft" })
            // WebKit asks only for a page that's been used.
            let webView = try #require(mini.tab.webView)
            let window = try #require(webView.window)
            window.makeFirstResponder(webView)
            let point = webView.convert(NSPoint(x: 50, y: webView.isFlipped ? 100 : webView.bounds.height - 100), to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                if type == .leftMouseDown { webView.mouseDown(with: event) } else { webView.mouseUp(with: event) }
            }
            try await Task.sleep(for: .milliseconds(300))
            func esc() throws -> NSEvent {
                try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: 0, context: nil, characters: "\u{1b}",
                                              charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53))
            }
            @MainActor func asking() -> Bool { PageDialogSheet.debugState().contains { $0["title"] as? String == "Leave this page?" } }
            window.makeFirstResponder(webView)
            #expect(browser.inPageMini.escapePressed(try esc()))
            #expect(await until { asking() })
            PageDialogSheet.debugCancel()
            try await Task.sleep(for: .milliseconds(500))
            #expect(mini.isDockedInPage)
            #expect(browser.inPageMini.record != nil)
            #expect(mini.tab.webView?.title == "draft")

            try await Task.sleep(for: .seconds(1))
            window.makeFirstResponder(webView)
            #expect(browser.inPageMini.escapePressed(try esc()))
            #expect(await until { asking() })
            PageDialogSheet.debugConfirm()
            #expect(await until { !mini.isDockedInPage })
            #expect(browser.inPageMini.record == nil)
        }
    }

    @Test func aScrollOverTheDimLeavesThePageBehindStill() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("peek-scroll-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("tall.html")
        try "<style>body{height:4000px}p{font:20px sans-serif}</style><p>top</p>".write(to: url, atomically: true, encoding: .utf8)
        try await inWindowAsync(pageAt: url) { browser, tab in
            let page = try #require(tab.webView)
            let loaded = await until { !page.isLoading }
            #expect(loaded)
            try await page.evaluateJavaScript("window.scrollTo(0, 600)")
            try await Task.sleep(for: .milliseconds(150))
            #expect(try await page.evaluateJavaScript("window.scrollY") as? Double == 600)
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            let window = try #require(browser.window)
            let pane = browser.root.cardFrame
            // On the dim, outside the Mini's own card.
            let point = NSPoint(x: pane.minX + 8, y: pane.midY)
            #expect(browser.root.hitTest(point) === browser.root.inPageMiniDim)
            window.sendEvent(try scroll(at: browser.root.convert(point, to: nil), in: window, dy: 200))
            try await Task.sleep(for: .milliseconds(400))
            let moved = try await page.evaluateJavaScript("window.scrollY") as? Double
            #expect(moved == 600, "the page behind the dim scrolled to \(moved ?? -1)")
            mini.closeInPage(animated: false)
        }
    }

    @Test func aClickOnTheDimClosesTheDockedMini() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            let dim = try #require(browser.root.inPageMiniDim as? MiniPeekDimView)
            try #require(mini.window).alphaValue = 0
            dim.onClick?()
            #expect(!mini.isDockedInPage)
            #expect(mini.tab.isClosed)
            #expect(browser.inPageMini.record == nil)
            #expect(!browser.root.hasInPageMini)
        }
    }

    @Test func aTabSwitchClosesTheDockedMini() throws {
        try inWindow { browser, tab in
            let other = browser.tabManager.newTab(url: URL(string: "about:blank"), select: false)
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            browser.inPageMini.debugAdopt(mini, from: tab)
            try #require(mini.window).alphaValue = 0
            browser.tabManager.select(other)
            #expect(!mini.isDockedInPage)
            #expect(mini.tab.isClosed)
            #expect(browser.inPageMini.record == nil)
        }
    }

    @Test func expandKeepsTheSameLivePage() throws {
        try inWindow { browser, tab in
            let mini = MiniWindowController.open(fromPage: URL(string: "about:blank#kept"), configuration: nil, opener: tab,
                                                in: browser, by: .page, dockedIn: browser)
            let page = try #require(mini.tab.webView)
            mini.promoteFromPage()
            #expect(!mini.isDockedInPage)
            #expect(mini.tab.webView === page)
            #expect(!mini.tab.isClosed)
            mini.window?.close()
        }
    }

    @Test func withTheSettingOffAShiftClickIsTheStandaloneMini() throws {
        try inWindow { browser, tab in
            let before = InPageMiniSettings.isEnabled
            InPageMiniSettings.isEnabled = false
            defer { InPageMiniSettings.isEnabled = before }
            let count = MiniWindowController.all.count
            #expect(!browser.openInPageMini(URL(string: "about:blank#off")!, configuration: nil, opener: tab))
            #expect(MiniWindowController.all.count == count)
            #expect(browser.inPageMini.record == nil)
            #expect(!browser.hasInPageMiniEscMonitor)
        }
    }
}


extension InPageMiniHostTests {
    @Test func popupWebViewMatchesTwoThirdsOfTheSource() throws {
        try inWindow { browser, tab in
            let page = try #require(tab.webView)
            let host = LinkPreviewHost(page: page, anchor: CGRect(x: page.bounds.midX, y: page.bounds.midY, width: 10, height: 10))
            let mini = MiniWindowController.openLinkPopup(URL(string: "about:blank")!, from: tab, in: browser, host: host)
            defer { mini.window?.close() }
            let web = try #require(mini.tab.webView)
            mini.window?.layoutIfNeeded()
            #expect(page.bounds.width > 0 && page.bounds.height > 0)
            #expect(abs(web.bounds.width - page.bounds.width * 2 / 3) <= 1)
            #expect(abs(web.bounds.height - page.bounds.height * 2 / 3) <= 1)
        }
    }

    @Test func interactivePopupFocusesWebContentBeforeTheFirstClick() throws {
        let name = "LinkPreview.\(UUID())"
        let saved = InPageMiniSettings.defaults
        InPageMiniSettings.defaults = UserDefaults(suiteName: name)!
        defer {
            InPageMiniSettings.defaults.removeScratchSuite(name)
            InPageMiniSettings.defaults = saved
        }
        LinkPreviewPresentation.popover.setActivation(.interactive)
        try inWindow { browser, tab in
            // An in-page popup shares its browser window. AppKit cannot make an unordered window key.
            let source = try #require(browser.window)
            source.setFrameOrigin(NSPoint(x: -6000, y: 100))
            source.orderBack(nil)
            let page = try #require(tab.webView)
            let host = LinkPreviewHost(page: page, anchor: .zero)
            let mini = MiniWindowController.openLinkPopup(URL(string: "about:blank")!, from: tab, in: browser, host: host)
            defer { mini.window?.close() }
            let window = try #require(mini.window)
            let web = try #require(mini.tab.webView)
            #expect(window.firstResponder === web)
            #expect(window.acceptsMouseMovedEvents)
            if NSApp.isActive { #expect(window.isKeyWindow) }
        }
    }

    /// Full screen that didn't start, or didn't end, brings a link's preview back as it does a docked Mini.
    @Test func aFailedFullScreenTransitionBringsTheLinkPreviewBack() throws {
        try inWindow { browser, tab in
            let page = try #require(tab.webView)
            let host = LinkPreviewHost(page: page, anchor: NSRect(x: 30, y: 100, width: 60, height: 20))
            let mini = MiniWindowController.openLinkPopup(URL(string: "about:blank")!, from: tab, in: browser, host: host)
            defer { mini.window?.close() }
            let window = try #require(browser.window)
            #expect(browser.linkPreview === host)
            NotificationCenter.default.post(name: NSWindow.willEnterFullScreenNotification, object: window)
            #expect(mini.isWaitingForParentFullScreen)
            browser.windowDidFailToEnterFullScreen(window)
            #expect(!mini.isWaitingForParentFullScreen)
            NotificationCenter.default.post(name: NSWindow.willExitFullScreenNotification, object: window)
            #expect(mini.isWaitingForParentFullScreen)
            browser.windowDidFailToExitFullScreen(window)
            #expect(!mini.isWaitingForParentFullScreen)
        }
    }

    @Test func popupDetachesWithoutLosingItsPageOrKeepingTheClickPolicy() throws {
        try inWindow { browser, tab in
            let page = try #require(tab.webView)
            let host = LinkPreviewHost(page: page, anchor: NSRect(x: 30, y: 100, width: 60, height: 20))
            let mini = MiniWindowController.openLinkPopup(URL(string: "about:blank")!, from: tab, in: browser, host: host)
            defer { mini.window?.close() }
            let web = try #require(mini.tab.webView)
            #expect(mini.window?.parent === browser.window)
            #expect(page.linkPopup === host)
            #expect(browser.inPageMini.record == nil)
            #expect(!mini.root.chromeOverlay)
            mini.previewActivation = .singleClick
            mini.promoteFromPage()
            #expect(page.linkPopup == nil)
            #expect(mini.window?.parent == nil)
            #expect(mini.previewActivation == nil)
            #expect(web === mini.tab.webView)
        }
    }

    @Test func onlyClickToOpenMovesTheLivePage() async throws {
        try await inWindowAsync { browser, tab in
            let page = try #require(tab.webView)
            let host = LinkPreviewHost(page: page, anchor: NSRect(x: 90, y: 80, width: 60, height: 20))
            let mini = MiniWindowController.openLinkPopup(URL(string: "about:blank")!, from: tab, in: browser, host: host)
            defer { if !mini.pageMovedOut { mini.window?.close() } }
            let web = try #require(mini.tab.webView)
            let window = try #require(mini.window)
            window.layoutIfNeeded()
            let point = web.convert(NSPoint(x: 80, y: 90), to: nil)
            let number = window.windowNumber
            let intercept = try #require((window as? BrowserWindow)?.eventInterceptor)
            func mouse(_ type: NSEvent.EventType, _ count: Int) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: number,
                    context: nil, eventNumber: 0, clickCount: count, pressure: 1))
            }
            mini.previewActivation = .interactive
            for count in 1...2 {
                #expect(try !intercept(mouse(.leftMouseDown, count)))
                #expect(try !intercept(mouse(.leftMouseUp, count)))
            }
            #expect(!mini.isLeavingDock)
            mini.previewActivation = .singleClick
            #expect(try intercept(mouse(.leftMouseDown, 1)))
            #expect(try intercept(mouse(.leftMouseUp, 1)))
            #expect(mini.isLeavingDock)
            #expect(await until { mini.pageMovedOut })
            #expect(browser.tabManager.selectedTab?.webView === web)
            #expect(page.linkPopup == nil)
        }
    }

    @Test func popupCanExpandInPlaceAndReleaseItsEventMonitor() throws {
        try inWindow { browser, tab in
            let page = try #require(tab.webView)
            let host = LinkPreviewHost(page: page, anchor: .zero)
            let monitors = EventMonitors.counts["InPageMini", default: 0]
            let mini = MiniWindowController.openLinkPopup(URL(string: "about:blank")!, from: tab, in: browser, host: host)
            defer { mini.window?.close() }
            let web = try #require(mini.tab.webView)
            #expect(EventMonitors.counts["InPageMini", default: 0] == monitors + 1)
            #expect(mini.window?.hasShadow == true)
            mini.expandPopupInPage()
            #expect(mini.tab.webView === web)
            #expect(mini.previewActivation == .interactive)
            #expect(browser.inPageMini.record?.controller === mini)
            #expect(page.linkPopup == nil)
            #expect(EventMonitors.counts["InPageMini", default: 0] == monitors)
        }
    }

    @Test func popupOverMiniClosesWithoutClosingTheParent() throws {
        try inWindow { browser, tab in
            let parent = MiniWindowController.open(fromPage: URL(string: "about:blank"), configuration: nil,
                                                   opener: tab, in: browser, dockedIn: browser)
            defer { parent.window?.close() }
            let page = try #require(parent.tab.webView)
            let host = LinkPreviewHost(page: page, anchor: .zero)
            let mini = MiniWindowController.openLinkPopup(URL(string: "about:blank")!, from: parent.tab,
                                                         in: browser, host: host)
            #expect(mini.window?.parent === parent.window)
            mini.previewActivation = .singleClick
            host.dismiss()
            #expect(!parent.tab.isClosed)
            #expect(page.linkPopup == nil)
            #expect(mini.window?.parent == nil)
        }
    }
}

extension InPageMiniHostTests {
    @Test(arguments: LinkPreviewPresentation.allCases)
    func nestedLookUpUsesTheSameWebHistory(_ mode: LinkPreviewPresentation) async throws {
        let server = try LocalPageServer { _, _ in .html("<title>preview</title>") }
        defer { server.stop() }
        let first = try await server.start()
        let second = first.appendingPathComponent("next")
        try await inWindowAsync { browser, tab in
            let page = try #require(tab.webView)
            let mini: MiniWindowController
            if mode == .popover {
                mini = MiniWindowController.openLinkPopup(first, from: tab, in: browser,
                    host: LinkPreviewHost(page: page, anchor: .zero))
            } else {
                mini = MiniWindowController.open(fromPage: first, configuration: nil, opener: tab, in: browser,
                                                 dockedIn: mode == .inPageMini ? browser : nil)
                #expect(mini.previewActivation == nil)
                mini.previewActivation = .interactive
            }
            defer { mini.window?.close() }
            let web = try #require(mini.tab.webView)
            #expect(await until { web.title == "preview" && !web.isLoading })
            let original = web.url
            let count = MiniWindowController.all.count
            let action = try #require(web.linkPreview(for: second, anchor: .zero))
            action.recognizerDidCompleteAnimation(NSObject())
            #expect(await until { web.url == second && web.canGoBack && !web.isLoading })
            #expect(MiniWindowController.all.count == count)
            #expect(mini.tab.webView === web)
            #expect(web.linkPopup == nil)
            #expect(!mini.root.strip.backButton.isHidden)
            #expect(!mini.closesOnBack)
            mini.goBack(nil)
            #expect(await until { web.url == original && web.canGoForward && !web.isLoading })
            #expect(mini.closesOnBack == (mode == .popover || mode == .inPageMini))
            #expect(!mini.root.strip.forwardButton.isHidden)
            mini.tab.goForward()
            #expect(await until { web.url == second && !web.isLoading })
        }
    }
}

extension InPageMiniHostTests {
    @Test(arguments: [LinkPreviewPresentation.inPageMini, .popover], [false, true])
    func backDismissalRespectsReduceMotion(_ mode: LinkPreviewPresentation, _ reduced: Bool) async throws {
        try await inWindowAsync { browser, tab in
            browser.window?.orderFront(nil)
            let page = try #require(tab.webView)
            let url = URL(string: "about:blank")!
            let mini = mode == .popover
                ? MiniWindowController.openLinkPopup(url, from: tab, in: browser, host: LinkPreviewHost(page: page, anchor: .zero))
                : MiniWindowController.open(fromPage: url, configuration: nil, opener: tab, in: browser, dockedIn: browser)
            defer { mini.window?.close() }
            let window = try #require(mini.window)
            let layer = try #require(mini.root.layer)
            let previous = (Tokens.Motion.debugReduceMotion, Tokens.Motion.debugAnimationsOn)
            defer { (Tokens.Motion.debugReduceMotion, Tokens.Motion.debugAnimationsOn) = previous }
            Tokens.Motion.debugReduceMotion = reduced
            Tokens.Motion.debugAnimationsOn = true
            let frame = window.frame
            let web = try #require(mini.tab.webView)
            let viewport = web.bounds.size
            let swipe = web.swipeNavigator
            swipe.debugHold(direction: -1, progress: 0.5)
            CATransaction.flush()
            let half = reduced ? CGFloat(1) : 0.94
            #expect(await until(1) { abs((layer.presentation()?.transform.m11 ?? 0) - half) < 0.001 })
            swipe.debugHold(direction: -1, progress: 1)
            CATransaction.flush()
            let full = reduced ? CGFloat(1) : 0.88
            #expect(await until(1) { abs((layer.presentation()?.transform.m11 ?? 0) - full) < 0.001 })
            #expect(web.bounds.size == viewport)
            swipe.debugHold(direction: -1, progress: 0.5)
            #expect(abs(layer.transform.m11 - half) < 0.001)
            swipe.debugHold(direction: -1, progress: nil)
            #expect(CATransform3DIsIdentity(layer.transform))
            #expect(mini.closesOnBack)
            mini.goBack(nil)
            #expect(await until { mini.isLeavingDock })
            #expect(window.frame == frame)
            let shrink = layer.animation(forKey: "leave") as? CABasicAnimation
            #expect((shrink != nil) == !reduced)
            #expect(await until { mini.tab.isClosed && !window.isVisible })
            #expect(!tab.isClosed)
        }
    }

    @Test(arguments: [LinkPreviewPresentation.inPageMini, .popover])
    func backSwipeAtRoot(_ mode: LinkPreviewPresentation) async throws {
        try await inWindowAsync { browser, tab in
            let page = try #require(tab.webView)
            let url = URL(string: "about:blank")!
            let mini = mode == .popover
                ? MiniWindowController.openLinkPopup(url, from: tab, in: browser, host: LinkPreviewHost(page: page, anchor: .zero))
                : MiniWindowController.open(fromPage: url, configuration: nil, opener: tab, in: browser, dockedIn: browser)
            defer { mini.window?.close() }
            let web = try #require(mini.tab.webView)
            #expect(await until { !web.isLoading })
            let swipe = web.swipeNavigator
            var taps = 0
            swipe.tap = { taps += 1 }
            let old = SwipeNavigator.swipeTrackingOverride
            let enabled = SwipeNavigator.isOn
            SwipeNavigator.swipeTrackingOverride = true
            SwipeNavigator.isOn = true
            defer {
                SwipeNavigator.swipeTrackingOverride = old
                SwipeNavigator.isOn = enabled
            }
            var now = ProcessInfo.processInfo.systemUptime
            @MainActor func scroll(_ phase: Int64, _ dx: Int32 = 0, after: TimeInterval = 0.08) throws {
                now += after
                let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                              wheel1: 0, wheel2: dx, wheel3: 0))
                cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
                cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
                cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
                cg.timestamp = CGEventTimestamp(now * 1_000_000_000)
                _ = swipe.handle(try #require(NSEvent(cgEvent: cg)), room: (false, false))
            }
            try scroll(1)
            for _ in 0..<3 { try scroll(2, 20) }
            #expect(taps == 0)
            for _ in 0..<7 { try scroll(2, 20) }
            #expect(taps == 1)
            #expect(swipe.isArmed)
            let layer = try #require(mini.root.layer)
            if !Tokens.Motion.reduceMotion { #expect(layer.transform.m11 < 1) }
            try scroll(2, -160)
            #expect(!swipe.isArmed)
            try scroll(4)
            #expect(CATransform3DIsIdentity(layer.transform))
            #expect(mini.closesOnBack)

            @MainActor func flick() throws {
                taps = 0
                try scroll(1)
                try scroll(2, 20, after: 0.01)
                try scroll(2, 60, after: 0.01)
                #expect(taps == 1)
                #expect(swipe.isArmed)
            }
            try flick()
            try scroll(2, -65, after: 0.01)
            try scroll(4)
            #expect(!swipe.isArmed)
            #expect(mini.closesOnBack)

            // Another preview appeared over this page before the fingers lifted.
            try flick()
            let popup = LinkPreviewHost(page: web, anchor: .zero)
            web.linkPopup = popup
            #expect(mini.tab.backAction == .none)
            try scroll(4)
            withExtendedLifetime(popup) { web.linkPopup = nil }
            #expect(mini.closesOnBack)

            try flick()
            #expect(mini.root.layer?.animation(forKey: "leave") == nil)
            try scroll(4, after: 0.01)
            #expect(await until { mini.isLeavingDock || mini.tab.isClosed })
            #expect(await until { mini.tab.isClosed && page.linkPopup == nil })
            #expect(!tab.isClosed)
        }
    }
}

extension InPageMiniHostTests {
    @Test(arguments: LinkPreviewActivation.allCases)
    func closeTabWithPopupClosesItsSourcePane(_ activation: LinkPreviewActivation) async throws {
        try await inWindowAsync { browser, tab in
            let other = browser.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tab.spaceID)
            browser.tabManager.makeSplit(tab, with: other)
            browser.window?.layoutIfNeeded()
            let page = try #require(tab.webView)
            let host = LinkPreviewHost(page: page, anchor: .zero)
            let popup = MiniWindowController.openLinkPopup(URL(string: "about:blank")!, from: tab, in: browser, host: host)
            defer { if !popup.tab.isClosed { popup.window?.close() } }
            popup.previewActivation = activation
            #expect(browser.tabManager.selectedTab === other)
            if activation == .interactive { popup.closeTab(nil) } else { browser.closeTab(nil) }
            #expect(await until(2) { tab.isClosed && popup.tab.isClosed })
            #expect(!other.isClosed)
            #expect(page.linkPopup == nil)
        }
    }

    @Test(arguments: [false, true], LinkPreviewActivation.allCases)
    func closeTabWithPopupOverMiniClosesOnlyThatMini(_ docked: Bool, _ activation: LinkPreviewActivation) async throws {
        try await inWindowAsync { browser, tab in
            let parent = MiniWindowController.open(fromPage: URL(string: "about:blank"), configuration: nil,
                                                   opener: tab, in: browser, dockedIn: docked ? browser : nil)
            if docked { browser.inPageMini.debugAdopt(parent, from: tab) }
            defer { if !parent.tab.isClosed { parent.window?.close() } }
            let page = try #require(parent.tab.webView)
            let popup = MiniWindowController.openLinkPopup(URL(string: "about:blank")!, from: parent.tab, in: browser,
                                                           host: LinkPreviewHost(page: page, anchor: .zero))
            defer { if !popup.tab.isClosed { popup.window?.close() } }
            popup.previewActivation = activation
            if activation == .interactive { popup.closeTab(nil) } else { parent.closeTab(nil) }
            #expect(await until(2) { parent.tab.isClosed && popup.tab.isClosed })
            #expect(!tab.isClosed)
            #expect(browser.inPageMini.record == nil)
        }
    }

    @Test func popupFollowsSplitResizeWithoutWindowResize() async throws {
        try await inWindowAsync { browser, tab in
            let other = browser.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tab.spaceID)
            browser.tabManager.makeSplit(tab, with: other)
            let window = try #require(browser.window)
            window.layoutIfNeeded()
            let page = try #require(other.webView)
            let host = LinkPreviewHost(page: page, anchor: .zero)
            let popup = MiniWindowController.openLinkPopup(URL(string: "about:blank")!, from: other, in: browser, host: host)
            defer { popup.window?.close() }
            let frame = window.frame
            let before = try #require(popup.window).frame
            browser.tabManager.setTileRatios(column: 0.35, row: 0.5, for: tab)
            browser.root.setTiles(browser.tabManager.split(for: tab)?.shape, animated: false)
            window.layoutIfNeeded()
            #expect(await until(2) {
                guard let current = popup.window?.frame else { return false }
                return current.minX != before.minX && current.width != before.width && abs(current.width - page.bounds.width * 2 / 3) <= 1
            })
            #expect(window.frame == frame)
        }
    }
}

extension InPageMiniHostTests {
    /// A link preview beside a link in `tab`'s page.
    private func preview(from tab: Tab, in browser: BrowserWindowController) throws -> (MiniWindowController, LinkPreviewHost) {
        let host = LinkPreviewHost(page: try #require(tab.webView), anchor: .zero)
        return (MiniWindowController.openLinkPopup(URL(string: "about:blank")!, from: tab, in: browser, host: host), host)
    }

    @Test func theCommandBarPutsTheLinkPreviewAway() throws {
        try inWindow { browser, tab in
            let (mini, _) = try preview(from: tab, in: browser)
            defer { if !mini.tab.isClosed { mini.window?.close() } }
            #expect(browser.linkPreview != nil)
            browser.commandBarWillShow()
            #expect(mini.tab.isClosed)
            #expect(browser.linkPreview == nil && tab.webView?.linkPopup == nil)
        }
    }

    @Test func theLinkPreviewStepsAsideForTheSidebar() async throws {
        try await inWindowAsync { browser, tab in
            browser.window?.orderFront(nil)
            let (mini, _) = try preview(from: tab, in: browser)
            defer { mini.window?.close() }
            #expect(!mini.isCoveredInDock)
            browser.root.onInPageMiniSlide?(true, 0)
            #expect(mini.isCoveredInDock && mini.window?.isVisible == false)
            browser.root.onInPageMiniSlide?(false, 0)
            #expect(await until(2) { !mini.isCoveredInDock })
            #expect(mini.window?.isVisible == true && !mini.tab.isClosed)
            #expect(mini.window?.parent === browser.window)
        }
    }

    @Test func theLinkPreviewsStripKeepsTheAddressClear() throws {
        try inWindow { browser, tab in
            let (mini, _) = try preview(from: tab, in: browser)
            defer { mini.window?.close() }
            let strip = mini.root.strip
            strip.layoutSubtreeIfNeeded()
            #expect(strip.siteButton.isHidden && strip.copyButton.isHidden && strip.pinButton.isHidden)
            #expect(!strip.popupClose.isHidden && !strip.openButton.isHidden)
        }
    }

    /// Runs `body` with the link preview settings in a scratch suite.
    private func withScratchPreviewSettings(_ body: () throws -> Void) rethrows {
        let name = "LinkPreview.\(UUID())"
        let saved = InPageMiniSettings.defaults
        InPageMiniSettings.defaults = UserDefaults(suiteName: name)!
        defer {
            InPageMiniSettings.defaults.removeScratchSuite(name)
            InPageMiniSettings.defaults = saved
        }
        try body()
    }

    @Test func offLeavesLinksToWebKit() throws {
        // nil is what WKWebView's own hook answers, so nil from ours leaves everything to it.
        let selector = NSSelectorFromString("_immediateActionAnimationControllerForHitTestResult:withType:userData:")
        if WKWebView.instancesRespond(to: selector), let own = class_getMethodImplementation(WKWebView.self, selector) {
            typealias Hook = @convention(c) (AnyObject, Selector, AnyObject?, Int, AnyObject?) -> AnyObject?
            #expect(unsafeBitCast(own, to: Hook.self)(WKWebView(), selector, nil, 1, nil) == nil)
        }
        let link = try #require(URL(string: "https://example.org"))
        try withScratchPreviewSettings {
            try inWindow { browser, tab in
                // A Mini's page asks the same hook, and needs no browser window in front.
                let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: tab, in: browser, by: .page)
                defer { mini.window?.close() }
                let page = try #require(mini.tab.webView)
                guard WebKitPrivateAPI.linkPreviewCleanup(in: page) != nil else { return }
                for mode in LinkPreviewPresentation.allCases {
                    mode.select()
                    #expect((page.linkPreview(for: link, anchor: .zero) == nil) == (mode == .off), "\(mode)")
                }
            }
        }
    }

    @Test func offHidesClickingAPreview() throws {
        func rows(in view: NSView) -> [FormRow] { view.subviews.flatMap { ($0 as? FormRow).map { [$0] } ?? rows(in: $0) } }
        try withScratchPreviewSettings {
            for mode in LinkPreviewPresentation.allCases {
                mode.select()
                let settings = SettingsView(pane: .mini)
                settings.frame = NSRect(x: 0, y: 0, width: 1040, height: 900)
                settings.layoutSubtreeIfNeeded()
                let row = try #require(rows(in: settings).first { $0.searchText.hasPrefix("Clicking a preview") })
                #expect(row.isHidden == (mode == .off), "\(mode)")
            }
        }
    }

    @Test func theLinkPreviewHasAnEdge() throws {
        try inWindow { browser, tab in
            let (mini, _) = try preview(from: tab, in: browser)
            defer { mini.window?.close() }
            #expect(mini.root.layer?.borderWidth == Tokens.Metric.hairline)
            #expect(mini.root.layer?.borderColor == mini.root.strip.cgColor(Tokens.Color.panelEdge))
        }
    }

    @Test func aPreviewWhosePageLeftClosesWithoutAsking() async throws {
        let server = try LocalPageServer { _, _ in .html("<title>edits</title><body onbeforeunload=\"return 'x'\">") }
        defer { server.stop() }
        let url = try await server.start()
        try await inWindowAsync { browser, tab in
            let page = try #require(tab.webView)
            let host = LinkPreviewHost(page: page, anchor: .zero)
            let mini = MiniWindowController.openLinkPopup(url, from: tab, in: browser, host: host)
            defer { if !mini.tab.isClosed { mini.window?.close() } }
            mini.previewActivation = .interactive
            #expect(await until { mini.tab.webView?.title == "edits" })
            host.dismiss(pageGone: true)
            #expect(mini.tab.isClosed)
        }
    }

    @Test func aLinkPreviewIsNotTheGuidesMini() throws {
        try inWindow { browser, tab in
            let (mini, _) = try preview(from: tab, in: browser)
            defer { mini.window?.close() }
            #expect(mini.fromPage && mini.openedAsPreview)
            #expect(!browser.hasMiniFromPage)
        }
    }

    @Test func aPrivatePagesPreviewIsPrivate() throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id, isPrivate: true)
        defer { manager.invalidate() }
        let tab = manager.newTab(url: URL(string: "about:blank"), spaceID: Library.shared.spaces[0].id)
        manager.select(tab)
        let browser = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { browser.window?.close() }
        browser.window?.layoutIfNeeded()
        let (mini, _) = try preview(from: tab, in: browser)
        defer { if !mini.tab.isClosed { mini.window?.close() } }
        #expect(mini.isPrivate)
        #expect(mini.tab.webView?.configuration.websiteDataStore === manager.privateStore)
    }
}

extension InPageMiniHostTests {
    /// Look Up on a link to a file saves nothing: the preview goes, and the page the link is on offers the file.
    @Test(arguments: LinkPreviewPresentation.allCases.filter { $0 != .off })
    func lookingUpAFileSavesNothingUntilAsked(_ mode: LinkPreviewPresentation) async throws {
        let name = "looked-\(UUID().uuidString.prefix(8)).zip"
        let server = try LocalPageServer { _, path in
            guard path.hasSuffix(".zip") else { return .html("<title>source</title><p>Page</p>") }
            return LocalPageServer.Reply(headers: ["Content-Type": "application/zip", "Content-Disposition": "attachment"], body: Data("zip".utf8))
        }
        defer { server.stop() }
        let site = try await server.start(), file = site.appendingPathComponent(name)
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("LookUp-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let asks = DownloadManager.asksWhereToSave
        DownloadManager.folder = folder
        DownloadManager.asksWhereToSave = false
        func rows() -> [DownloadItem] { DownloadManager.shared.items.filter { $0.sourceURL?.lastPathComponent == name } }
        defer {
            rows().forEach { DownloadManager.shared.remove($0) }
            DownloadManager.asksWhereToSave = asks
            DownloadManager.folder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
            try? FileManager.default.removeItem(at: folder)
        }
        try await inWindowAsync(pageAt: site.absoluteString) { browser, tab in
            let page = try #require(tab.webView)
            #expect(await until { page.title == "source" && !page.isLoading })
            let mini: MiniWindowController
            if mode == .popover {
                mini = MiniWindowController.openLinkPopup(file, from: tab, in: browser, host: LinkPreviewHost(page: page, anchor: .zero))
            } else {
                mini = MiniWindowController.open(fromPage: file, configuration: nil, opener: tab, in: browser,
                                                 dockedIn: mode == .inPageMini ? browser : nil)
                mini.previewActivation = mode.activation()
            }
            func toast() -> ToastView? { browser.root.overlay.subviews.compactMap { $0 as? ToastView }.first { !$0.dismissing } }
            #expect(await until { toast()?.label.stringValue == "This link downloads a file" })
            #expect(await until { !MiniWindowController.all.contains { $0 === mini } })
            #expect(rows().isEmpty, "a look saves nothing")
            // Its button takes a press once the notice has been up a moment.
            try await Task.sleep(for: .milliseconds(700))
            let button = try #require(toast()).actionButton
            button.onClick?(NSEvent())
            #expect(await until { rows().contains { $0.state == .finished } })
            #expect(rows().count == 1 && page.title == "source")
        }
    }
}

extension InPageMiniHostTests {
    /// A page that routes clicks itself, like Shorts (#1086), must see the release but not a second activation.
    @Test func lookingUpALinkDoesNotAlsoFollowIt() async throws {
        let server = try LocalPageServer { _, _ in
            .html("""
            <title>feed</title><a style="position:fixed;inset:0" href="/shorts/1">Video</a>
            <script>
              window.releases = 0;
              addEventListener('mouseup', () => { releases++; document.title = 'up' + releases; });
              addEventListener('click', e => { e.preventDefault(); history.pushState({}, '', '/shorts/1'); });
            </script>
            """)
        }
        defer { server.stop() }
        let source = try await server.start(), link = source.appendingPathComponent("shorts/1")
        try await inWindowAsync { browser, tab in
            let mini = MiniWindowController.open(fromPage: source, configuration: nil, opener: tab, in: browser, by: .page)
            defer { mini.window?.close() }
            let page = try #require(mini.tab.webView)
            let window = try #require(page.window)
            #expect(await until { page.title == "feed" && !page.isLoading })
            let point = page.convert(NSPoint(x: 50, y: 100), to: nil)
            func mouse(_ type: NSEvent.EventType) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            }
            page.mouseDown(with: try mouse(.leftMouseDown))
            let preview = try #require(page.linkPreview(for: link, anchor: .zero))
            preview.recognizerDidCompleteAnimation(NSObject())
            let host = try #require(page.linkPopup)
            page.mouseUp(with: try mouse(.leftMouseUp))
            #expect(await until { page.title == "up1" })
            #expect(try await page.evaluateJavaScript("location.pathname") as? String == "/")
            host.dismiss()
            #expect(await until { page.linkPopup == nil })
            page.mouseDown(with: try mouse(.leftMouseDown))
            let cancelled = try #require(page.linkPreview(for: link, anchor: .zero))
            cancelled.recognizerDidCancelAnimation(NSObject())
            page.mouseUp(with: try mouse(.leftMouseUp))
            #expect(await until { page.title == "up2" && page.url == link })
        }
    }
}
