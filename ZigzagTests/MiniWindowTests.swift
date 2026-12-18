import AppKit
import Foundation
import Testing
import WebKit
@testable import Zigzag

/// Where a mini window opens, and which links from other apps go to one.
@MainActor
struct MiniWindowTests {
    let screen = NSRect(x: 0, y: 25, width: 1440, height: 875)
    let size = NSSize(width: 900, height: 640)

    @Test func firstOneIsCenteredOnTheScreen() {
        let frame = MiniWindowController.frame(size: size, in: screen, taken: [])
        #expect(frame.size == size)
        #expect(frame.midX == screen.midX)
        #expect(abs(frame.midY - screen.midY) <= 0.5)
    }

    @Test func nextOnesCascadeDownAndRight() {
        let first = MiniWindowController.frame(size: size, in: screen, taken: [])
        let second = MiniWindowController.frame(size: size, in: screen, taken: [first])
        let third = MiniWindowController.frame(size: size, in: screen, taken: [first, second])
        #expect(second.minX > first.minX && second.maxY < first.maxY)
        #expect(third.minX > second.minX && third.maxY < second.maxY)
        #expect(second.size == size)
    }

    @Test func aClosedOnesSpotIsUsedAgain() {
        // The first was closed: the second still sits a step down, and the next new one takes the middle again.
        let first = MiniWindowController.frame(size: size, in: screen, taken: [])
        let second = MiniWindowController.frame(size: size, in: screen, taken: [first])
        #expect(MiniWindowController.frame(size: size, in: screen, taken: [second]) == first)
    }

    @Test func smallScreenFitsAndStaysInsideIt() {
        let small = NSRect(x: 0, y: 0, width: 800, height: 500)
        let frame = MiniWindowController.frame(size: size, in: small, taken: [])
        #expect(small.contains(frame))
        #expect(frame.size == NSSize(width: 800, height: 500))
        // No room to cascade: back to the middle rather than off the screen.
        #expect(MiniWindowController.frame(size: size, in: small, taken: [frame]) == frame)
    }

    @Test func onlyWebLinksWithTheSettingOnAfterOnboarding() {
        let web = URL(string: "https://example.com/a")!
        #expect(MiniWindowController.takes(web, settingOn: true, needsOnboarding: false))
        #expect(MiniWindowController.takes(URL(string: "HTTP://example.com")!, settingOn: true, needsOnboarding: false))
        // Off by default, and links before onboarding keep opening in the first window.
        #expect(!MiniWindowController.takes(web, settingOn: false, needsOnboarding: false))
        #expect(!MiniWindowController.takes(web, settingOn: true, needsOnboarding: true))
        // Files opened from Finder stay tabs.
        #expect(!MiniWindowController.takes(URL(fileURLWithPath: "/tmp/page.html"), settingOn: true, needsOnboarding: false))
    }

    /// A link from another app opens its Mini in its site's space; anything else in the front window's (#884).
    @Test func aLinkFromAnotherAppOpensInItsSitesSpace() {
        let library = Library.shared
        let routed = library.addSpace(name: "Mini route space").id
        defer { library.removeSpace(routed) }
        let rule = SiteRoutes.Route(site: "mini-route.test", spaceID: routed)
        library.saveRoute(rule)
        defer { library.removeRoute(rule.id) }
        let front = MiniQuickOpen.space.id
        #expect(front != routed)
        let link = URL(string: "https://docs.mini-route.test/a")!
        #expect(MiniWindowController.space(for: link, fromAnotherApp: true) == routed)
        // Opened from inside Zigzag, or a site without a rule: the front window's space.
        #expect(MiniWindowController.space(for: link, fromAnotherApp: false) == front)
        #expect(MiniWindowController.space(for: URL(string: "https://example.com/")!, fromAnotherApp: true) == front)
        // A rule turned off is skipped.
        var off = rule
        off.isEnabled = false
        library.saveRoute(off)
        #expect(MiniWindowController.space(for: link, fromAnotherApp: true) == front)
    }

    /// Every way another app hands over a page ends in `takes` (#246): Apple Event `open location` (Python webbrowser, most apps), document open (`open -a`, Finder), and Handoff.
    @Test func everyLinkFromAnotherAppGoesToZigzagMiniWhenOn() {
        func viaAppleEvent(_ string: String) -> Bool? {
            Scripting.webAddress(string).map { MiniWindowController.takes($0, settingOn: true, needsOnboarding: false) }
        }
        func viaDocument(_ url: URL) -> Bool? {
            AppDelegate.opensAsDocument(url) ? MiniWindowController.takes(url, settingOn: true, needsOnboarding: false) : nil
        }
        // A script's local plot server or another app's OAuth page: Mini.
        #expect(viaAppleEvent("http://127.0.0.1:54123/") == true)
        #expect(viaAppleEvent("https://github.com/login/oauth/authorize?client_id=x") == true)
        #expect(viaDocument(URL(string: "https://accounts.google.com/o/oauth2/auth")!) == true)
        // A file from Finder or `open page.html`: a tab.
        #expect(viaDocument(URL(fileURLWithPath: "/tmp/report.html")) == false)
        // Zigzag, extension and script URLs: nothing opens.
        #expect(viaAppleEvent("zigzag://settings") == nil)
        #expect(viaAppleEvent("javascript:alert(1)") == nil)
        #expect(viaDocument(URL(string: "zigzag://history")!) == nil)
    }

    // MARK: On by default

    @Test func takesLinksFromOtherAppsUnlessTurnedOff() throws {
        let suite = "zigzag-mini-links-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removeScratchSuite(suite) }
        // Unset: on, as in Little Arc.
        #expect(MiniWindowController.opensExternalLinks(in: defaults))
        // Turned off in Settings: stays off.
        defaults.set(false, forKey: "OpensExternalLinksInMini")
        #expect(!MiniWindowController.opensExternalLinks(in: defaults))
        defaults.set(true, forKey: "OpensExternalLinksInMini")
        #expect(MiniWindowController.opensExternalLinks(in: defaults))
    }

    @Test func gotItKeepsMiniAndEndsTheNote() throws {
        let suite = "zigzag-mini-links-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removeScratchSuite(suite) }
        #expect(MiniWindowController.needsLinksNote(in: defaults))
        MiniWindowController.answerLinksNote(useTabs: false, in: defaults)
        #expect(!MiniWindowController.needsLinksNote(in: defaults))
        #expect(MiniWindowController.opensExternalLinks(in: defaults))
    }

    @Test func useTabsInsteadTurnsMiniOffAndUndoTurnsItBack() throws {
        let suite = "zigzag-mini-links-test-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removeScratchSuite(suite) }
        MiniWindowController.answerLinksNote(useTabs: true, in: defaults)
        #expect(!MiniWindowController.needsLinksNote(in: defaults))
        #expect(!MiniWindowController.opensExternalLinks(in: defaults))
        MiniWindowController.undoUseTabs(in: defaults)
        #expect(MiniWindowController.opensExternalLinks(in: defaults))
        #expect(!MiniWindowController.needsLinksNote(in: defaults))
    }

    /// The one toolbar-hiding preference chooses chrome for links, moved tabs and relaunch restores alike; off, every
    /// one of them is back in a window with the toolbar above the page.
    @Test func theToolbarHidingPreferenceAppliesToEveryStandaloneOpener() {
        let suite = "zigzag-mini-autohide-test-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removeScratchSuite(suite) }
        let saved = MiniChromeAutohide.defaults
        MiniChromeAutohide.defaults = defaults
        defer { MiniChromeAutohide.defaults = saved }
        MiniChromeAutohide.setOn(true, in: defaults)
        let url = URL(string: "https://example.test/mini-toolbar")!
        let space = Library.shared.spaces[0].id

        // A link from another app and one from Zigzag itself.
        let external = MiniWindowController.open(url: url, fromAnotherApp: true)
        defer { external.window?.close() }
        #expect(external.chromePresentation == .overlay)
        #expect(external.root.chromeOverlay && !external.root.chromeRevealed)
        let linked = MiniWindowController.open(url: url)
        defer { linked.window?.close() }
        #expect(linked.chromePresentation == .overlay)
        #expect(linked.root.chromeOverlay && !linked.root.chromeRevealed)

        // A tab moved out of a browser window.
        let tab = Tab(url: url, title: "Example", spaceID: space)
        let moved = MiniWindowController.open(moving: tab, from: nil)
        defer { moved.window?.close() }
        #expect(moved.chromePresentation == .overlay)
        #expect(moved.root.chromeOverlay && !moved.root.chromeRevealed)

        // A Mini brought back after an update's restart.
        let restored = MiniWindowController.reopen(UpdateRelaunch.Mini(url: url, title: "Example", spaceID: space,
                                                                      frame: [100, 100, 600, 500], keepOnTop: false,
                                                                      interactionState: nil))
        defer { restored.window?.close() }
        #expect(restored.chromePresentation == .overlay)
        #expect(restored.root.chromeOverlay && !restored.root.chromeRevealed)

        // Off: the same openers keep the toolbar above the page, as before.
        MiniChromeAutohide.setOn(false, in: defaults)
        let standard = MiniWindowController.open(url: url)
        defer { standard.window?.close() }
        #expect(standard.chromePresentation == .inWindow)
        #expect(!standard.root.chromeOverlay)
        #expect(standard.root.chromeRevealed)
    }

    // MARK: Open in

    @Test func openInPrefersAWindowOnThisDesktop() {
        // The window last used is on another desktop: the front one here takes the page.
        #expect(MiniWindowController.window(front: "elsewhere", frontToBack: ["elsewhere", "here", "also here"]) { $0.contains("here") && $0 != "elsewhere" } == "here")
        // The one in front is here: it keeps the page.
        #expect(MiniWindowController.window(front: "also here", frontToBack: ["here", "also here"]) { $0.contains("here") } == "also here")
        // None here: nothing chosen, so the one in front is used and Zigzag switches to it.
        #expect(MiniWindowController.window(front: "elsewhere", frontToBack: ["elsewhere", "full screen"]) { _ in false } == nil)
        #expect(MiniWindowController.window(front: nil, frontToBack: ["here"]) { _ in true } == "here")
    }

    // MARK: Its size

    @Test func opensAtTheSizeLastLeftAt() {
        #expect(MiniWindowController.size(remembered: nil) == Tokens.Metric.miniWindowSize)
        #expect(MiniWindowController.size(remembered: NSSize(width: 700.4, height: 820)) == NSSize(width: 700, height: 820))
        // Never below the minimum size.
        #expect(MiniWindowController.size(remembered: NSSize(width: 100, height: 820)) == Tokens.Metric.miniWindowSize)
        #expect(MiniWindowController.size(remembered: .zero) == Tokens.Metric.miniWindowSize)
    }

    // MARK: A page that opens an app (#246)

    @Test func closesOnceItsPageHandedOffToAnApp() {
        // A sign-in page from another app that returns to that app: closes.
        #expect(MiniWindowController.closesAfterOpeningApp(hasPage: true, fromAnotherApp: true, isMainFrame: true, linkClick: false))
        // A link that went straight to an app leaves nothing to show.
        #expect(MiniWindowController.closesAfterOpeningApp(hasPage: false, fromAnotherApp: false, isMainFrame: true, linkClick: true))
        // A clicked mailto: or Open in App link leaves the page open.
        #expect(!MiniWindowController.closesAfterOpeningApp(hasPage: true, fromAnotherApp: true, isMainFrame: true, linkClick: true))
        // A subframe opening an app doesn't close it.
        #expect(!MiniWindowController.closesAfterOpeningApp(hasPage: true, fromAnotherApp: true, isMainFrame: false, linkClick: false))
        // One opened by you stays.
        #expect(!MiniWindowController.closesAfterOpeningApp(hasPage: true, fromAnotherApp: false, isMainFrame: true, linkClick: false))
    }

    // MARK: Back, forward and reload (#213)

    @Test func backAndForwardFollowTheHistory() {
        let strip = MiniStripView()
        strip.showNavigation(canGoBack: false, canGoForward: false, isLoading: false)
        #expect(!strip.backButton.isEnabled && !strip.forwardButton.isEnabled)
        strip.showNavigation(canGoBack: true, canGoForward: false, isLoading: false)
        #expect(strip.backButton.isEnabled && !strip.forwardButton.isEnabled)
        strip.showNavigation(canGoBack: true, canGoForward: true, isLoading: false)
        #expect(strip.backButton.isEnabled && strip.forwardButton.isEnabled)
        strip.showNavigation(canGoBack: false, canGoForward: true, isLoading: false)
        #expect(!strip.backButton.isEnabled && strip.forwardButton.isEnabled)
        // Forward stays in its place, dimmed, as in a browser window: nothing shifts as you go back and forth.
        #expect(!strip.forwardButton.isHidden)
    }

    @Test func reloadIsStopWhileLoading() {
        let strip = MiniStripView()
        strip.showNavigation(canGoBack: false, canGoForward: false, isLoading: true)
        #expect(strip.reloadButton.symbol == "xmark")
        #expect(strip.reloadButton.isEnabled)
        strip.showNavigation(canGoBack: false, canGoForward: false, isLoading: false)
        #expect(strip.reloadButton.symbol == "arrow.clockwise")
    }

    @Test func nothingOverlapsAtAnyWidth() {
        let strip = MiniStripView()
        strip.trafficLightsWidth = 52
        strip.openButton.show("Open in A Space With a Long Name", keys: "⌘O")
        let minimum = Tokens.Metric.miniWindowMinSize.width
        for width in stride(from: minimum, through: 1400, by: 20) {
            strip.frame = NSRect(x: 0, y: 0, width: width, height: Tokens.Metric.miniStripHeight)
            strip.layout()
            let row = [strip.backButton, strip.forwardButton, strip.reloadButton, strip.spaceChip, strip.title,
                       strip.siteButton, strip.pinButton, strip.copyButton, strip.openButton].map(\.frame).filter { $0.width > 0 }
            // Every hover box keeps room from the next, never touching it.
            for (a, b) in zip(row, row.dropFirst()) { #expect(a.maxX + Tokens.Pane.stripGap <= b.minX + 0.5, "at \(width)") }
            #expect(strip.reloadButton.frame.minX > strip.trafficLightsWidth)
            #expect(strip.openButton.frame.maxX <= width)
            // As far from the strip's top as from its bottom, and as from the next box.
            for frame in row {
                #expect(frame.minY == Tokens.Pane.stripGap && strip.bounds.height - frame.maxY == Tokens.Pane.stripGap, "at \(width)")
            }
        }
    }

    /// Editing the address, the field fills the room between the space and the buttons, never under either.
    @Test func theAddressFieldStaysInItsSlot() {
        let strip = MiniStripView()
        strip.trafficLightsWidth = 52
        strip.openButton.show("Open in A Space With a Long Name", keys: "⌘O")
        strip.isEditing = true
        let minimum = Tokens.Metric.miniWindowMinSize.width
        for width in stride(from: minimum, through: 1400, by: 20) {
            strip.frame = NSRect(x: 0, y: 0, width: width, height: Tokens.Metric.miniStripHeight)
            strip.layout()
            let field = strip.anchor.frame
            // Its narrowest; in a window too narrow for that beside the buttons, they step aside for the strip's end.
            #expect(field.width >= MiniStripView.narrowestField, "at \(width)")
            #expect(field.maxX <= width - Tokens.Pane.stripGap, "at \(width)")
            #expect(field.minY == Tokens.Pane.stripGap && field.height == Tokens.Pane.addressHeight, "at \(width)")
            #expect(field.minX >= strip.reloadButton.frame.maxX + Tokens.Space.x2, "at \(width)")
            if !strip.spaceChip.isHidden { #expect(field.minX >= strip.spaceChip.frame.maxX + Tokens.Space.x2, "at \(width)") }
            for button in [strip.siteButton, strip.pinButton, strip.copyButton, strip.openButton] where !button.isHidden {
                #expect(field.maxX + Tokens.Space.x2 <= button.frame.minX + 0.5, "at \(width)")
            }
        }
        // Done editing, everything is back.
        strip.isEditing = false
        strip.frame = NSRect(x: 0, y: 0, width: minimum, height: Tokens.Metric.miniStripHeight)
        strip.layout()
        #expect(!strip.siteButton.isHidden && !strip.pinButton.isHidden && !strip.copyButton.isHidden)
    }

    /// Site Controls (#225) ends the strip's room as it ends the address in a browser window: right before Keep on
    /// Top, with the address field and the site's name kept clear of it, and Open in still as far in from the right
    /// edge as from the top, concentric with the window's corner.
    @Test func siteControlsComeBeforeKeepOnTop() {
        let strip = MiniStripView()
        strip.trafficLightsWidth = 52
        strip.openButton.show("Open in Personal", keys: "⌘O")
        for width in [Tokens.Metric.miniWindowMinSize.width, 640, 900, 1400] {
            strip.frame = NSRect(x: 0, y: 0, width: width, height: Tokens.Metric.miniStripHeight)
            strip.layout()
            #expect(strip.siteButton.frame.width > 0, "at \(width)")
            #expect(strip.siteButton.frame.maxX + Tokens.Pane.stripGap == strip.pinButton.frame.minX, "at \(width)")
            #expect(strip.title.frame.width == 0 || strip.title.frame.maxX <= strip.siteButton.frame.minX + 0.5, "at \(width)")
            // Concentric with the window's corner: as far in from the right as from the top.
            #expect(strip.openButton.frame.maxX == width - strip.openButton.frame.minY, "at \(width)")
        }
    }

    /// A Mini keeping part of a page in view has one button more than the strip was laid out for. At 360 it keeps its
    /// room from its neighbours and the address never sits under it, and at 520 the space's name and the site still
    /// have their room (#784).
    @Test func theWholePageButtonKeepsItsRoom() {
        let strip = MiniStripView()
        strip.trafficLightsWidth = 52
        strip.openButton.show("Open in A Space With a Long Name", keys: "⌘O")
        strip.spaceChip.show(SpaceInfo(name: "A Space With a Long Name", color: .sky))
        strip.title.show(Tab(url: URL(string: "https://www.example.com/a"), title: "Example", spaceID: UUID()))
        strip.showsWholePage = true
        let minimum = Tokens.Metric.miniWindowMinSize.width
        for width in stride(from: minimum, through: 900, by: 20) {
            strip.frame = NSRect(x: 0, y: 0, width: width, height: Tokens.Metric.miniStripHeight)
            strip.layout()
            let views: [(String, NSView)] = [("back", strip.backButton), ("forward", strip.forwardButton),
                                             ("reload", strip.reloadButton), ("space", strip.spaceChip),
                                             ("title", strip.title), ("whole", strip.wholePageButton),
                                             ("site", strip.siteButton), ("pin", strip.pinButton),
                                             ("copy", strip.copyButton), ("open", strip.openButton)]
            let row = views.filter { !$0.1.isHidden && $0.1.frame.width > 0 }
            for ((firstName, first), (secondName, second)) in zip(row, row.dropFirst()) {
                #expect(first.frame.maxX + Tokens.Pane.stripGap <= second.frame.minX + 0.5,
                        "at \(width): \(firstName) \(first.frame) over \(secondName) \(second.frame)")
            }
            #expect(!strip.wholePageButton.isHidden, "at \(width)")
            #expect(strip.wholePageButton.frame.maxX + Tokens.Pane.stripGap <= strip.siteButton.frame.minX + 0.5, "at \(width)")
        }
        // While editing, the field either leaves a visible button clear or the button steps aside.
        strip.isEditing = true
        for width in stride(from: minimum, through: 900, by: 20) {
            strip.frame = NSRect(x: 0, y: 0, width: width, height: Tokens.Metric.miniStripHeight)
            strip.layout()
            let field = strip.anchor.frame
            #expect(field.width >= MiniStripView.narrowestField, "at \(width)")
            #expect(field.maxX <= width - Tokens.Pane.stripGap, "at \(width)")
            for button in [strip.wholePageButton, strip.siteButton, strip.pinButton, strip.copyButton, strip.openButton]
            where !button.isHidden {
                #expect(field.maxX + Tokens.Space.x2 <= button.frame.minX + 0.5, "at \(width)")
            }
        }
        // At 520 the section's button doesn't squeeze out the space's name or the site.
        strip.isEditing = false
        strip.openButton.show("Open in Work", keys: "⌘O")
        strip.spaceChip.show(SpaceInfo(name: "Work", color: .sky))
        strip.title.show(Tab(url: URL(string: "https://example.com/"), title: "Example", spaceID: UUID()))
        strip.frame = NSRect(x: 0, y: 0, width: 520, height: Tokens.Metric.miniStripHeight)
        strip.layout()
        #expect(!strip.spaceChip.isHidden)
        #expect(strip.title.frame.width > 0, "at 520: \(strip.debugFrames), bounds \(strip.bounds)")
        // Without a section, the strip is as it was: the whole-page button gives its room back.
        strip.showsWholePage = false
        strip.layout()
        #expect(strip.wholePageButton.isHidden)
        #expect(!strip.siteButton.isHidden)
    }
}

/// Zigzag Mini opened from a link on a page: over that window, in the page's profile and privacy, and ⌘O puts the
/// page right after the tab it came from.
@MainActor
struct MiniFromPageTests {
    private func inWindow(isPrivate: Bool = false, _ body: (BrowserWindowController, Tab) async throws -> Void) async rethrows {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
        defer { manager.invalidate(); Library.shared.restore(before) }
        let first = manager.newTab(url: nil, spaceID: space)
        let source = manager.newTab(url: nil, spaceID: space)
        _ = manager.newTab(url: nil, spaceID: space, select: false)
        _ = first
        manager.select(source)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        controller.window?.layoutIfNeeded()
        try await body(controller, source)
    }

    @Test func itOpensOverTheWindowsPage() async throws {
        try await inWindow { controller, source in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: source, in: controller)
            defer { mini.window?.close() }
            let window = try #require(controller.window)
            let root = controller.root
            let page = window.convertToScreen(root.convert(root.cardFrame, to: nil))
            let frame = try #require(mini.window?.frame)
            let area = try #require((window.screen ?? NSScreen.main)?.visibleFrame)
            #expect(area.contains(frame))
            #expect(frame.size == MiniWindowController.openingSize || frame.width <= area.width)
            // Centered on the page as far as the screen allows.
            if area.insetBy(dx: 1, dy: 1).contains(NSRect(x: page.midX - frame.width / 2, y: page.midY - frame.height / 2, width: frame.width, height: frame.height)) {
                #expect(abs(frame.midX - page.midX) <= 1 && abs(frame.midY - page.midY) <= 1)
            }
            #expect(mini.fromPage && mini.source === controller)
            #expect(mini.tab.spaceID == controller.tabManager.currentSpaceID)
            #expect(!mini.isPrivate)
        }
    }

    @Test func aPrivateWindowsMiniIsPrivate() async throws {
        try await inWindow(isPrivate: true) { controller, source in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: source, in: controller)
            defer { mini.window?.close() }
            #expect(mini.isPrivate)
            let store = try #require(mini.tab.webView?.configuration.websiteDataStore)
            #expect(!store.isPersistent)
            #expect(store === controller.tabManager.privateStore)
            #expect(mini.savedForRelaunch == nil)
            // Open in names the private window, not a space the page won't go to.
            let place = String(localized: "Private", comment: "The heading at the top of a private window's sidebar, where a space's name would be.")
            #expect(mini.debugState["open"] as? String == String(localized: "Open in \(place)", comment: "The button in Zigzag Mini's top strip, and the File menu item in place of Open File… while it's in front: moves its page into a browser window as a tab, in this space. The placeholder is the space's name."))
        }
    }

    /// Zooming a private Mini changes the page but saves nothing about the site.
    @Test func aPrivateMinisZoomIsNotSaved() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("zoom.html")
        try "<p>Zoom</p>".write(to: file, atomically: true, encoding: .utf8)
        let saved = ZoomLevels.count
        try await inWindow(isPrivate: true) { controller, source in
            let mini = MiniWindowController.open(fromPage: file, configuration: nil, opener: source, in: controller)
            defer { mini.window?.close() }
            for _ in 0..<200 where mini.tab.url != file { try await Task.sleep(for: .milliseconds(20)) }
            let webView = try #require(mini.tab.webView)
            let before = webView.pageZoom
            mini.zoomIn(nil)
            #expect(webView.pageZoom > before)
            #expect(!ZoomLevels.hasOwnZoom(file))
            #expect(ZoomLevels.count == saved)
        }
    }

    @Test func openInZigzagPutsItRightAfterTheTabItCameFrom() async throws {
        try await inWindow { controller, source in
            let manager = controller.tabManager
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).html")
            try "<p>Mini</p>".write(to: file, atomically: true, encoding: .utf8)
            defer { try? FileManager.default.removeItem(at: file) }
            let mini = MiniWindowController.open(fromPage: file, configuration: nil, opener: source, in: controller)
            let page = mini.tab
            for _ in 0..<200 where page.url == nil { try await Task.sleep(for: .milliseconds(20)) }
            mini.openInZigzag()
            for _ in 0..<200 where !manager.tabs(in: manager.currentSpaceID).contains(where: { $0 === page }) { try await Task.sleep(for: .milliseconds(20)) }
            let list = manager.tabs(in: manager.currentSpaceID)
            let at = try #require(list.firstIndex { $0 === source })
            #expect(list.indices.contains(at + 1) && list[at + 1] === page)
            #expect(manager.selectedTab === page)
            // The same live page, never reloaded.
            #expect(page.webView != nil && !page.isClosed)
        }
    }

    /// Minimized or hidden, the window it came from still takes its pages, its new tabs and its translating.
    @Test func aHiddenSourceWindowStillTakesItsPages() async throws {
        try await inWindow(isPrivate: true) { controller, source in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: source, in: controller)
            defer { mini.window?.close() }
            controller.window?.orderOut(nil)
            #expect(controller.window?.isVisible == false)
            #expect(mini.browserTarget === controller)
            #expect(mini.translator === controller)
            #expect(mini.browserTarget.tabManager.privateStore === mini.tab.privateStore)
        }
        try await inWindow { controller, source in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: source, in: controller)
            defer { mini.window?.close() }
            controller.window?.orderOut(nil)
            #expect(mini.browserTarget === controller)
            // Closed, it's no longer where the pages go.
            controller.window?.close()
            #expect(mini.translator !== controller)
        }
    }

    @Test func aTabFromOutsideGoesRightAfterItsAnchor() {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let a = manager.newTab(url: nil, spaceID: space)
        let b = manager.newTab(url: nil, spaceID: space)
        let page = Tab(url: nil, spaceID: space)
        #expect(manager.insert(page, after: a))
        let list = manager.tabs(in: space)
        #expect(list.firstIndex { $0 === page } == list.firstIndex { $0 === a }.map { $0 + 1 })
        #expect(list.contains { $0 === b })
        // An anchor that isn't in the space in front: nothing placed.
        #expect(!manager.insert(Tab(url: nil, spaceID: space), after: Tab(url: nil, spaceID: space)))
    }

    /// The pointer and the wheel over the Mini reach its page: it's what a click in the middle of the window hits.
    @Test func theMinisPageIsWhatThePointerHits() async throws {
        try await inWindow { controller, source in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: source, in: controller)
            defer { mini.window?.close() }
            let window = try #require(mini.window)
            let page = try #require(mini.tab.webView)
            window.layoutIfNeeded()
            let frame = try #require(window.contentView?.superview)
            let point = page.convert(NSPoint(x: page.bounds.midX, y: page.bounds.midY), to: nil)
            #expect(frame.hitTest(frame.convert(point, from: nil)) === page)
        }
    }

    /// Extensions see a Mini from a page as a window with one active tab, told as it opens and as it closes (#374);
    /// a private one only to extensions allowed in private windows.
    @available(macOS 15.4, *)
    @Test func extensionsSeeTheMiniAsAWindowWithOneActiveTab() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try Data(#"{"manifest_version":3,"name":"Probe","version":"1.0"}"#.utf8).write(to: folder.appendingPathComponent("manifest.json"))
        let context = WKWebExtensionContext(for: try await WKWebExtension(resourceBaseURL: folder))
        try await inWindow { controller, source in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: source, in: controller)
            let page = mini.tab
            #expect(page.toldTo != nil && page.toldTo === page.extensionHost)
            #expect(page.window(for: context) === mini)
            #expect(page.isSelected(for: context))
            #expect(mini.tabs(for: context).count == 1)
            #expect(!mini.isPrivate(for: context))
            mini.window?.close()
            #expect(page.toldTo == nil)
        }
        try await inWindow(isPrivate: true) { controller, source in
            let mini = MiniWindowController.open(fromPage: nil, configuration: nil, opener: source, in: controller)
            defer { mini.window?.close() }
            #expect(mini.isPrivate(for: context))
            #expect(mini.tabs(for: context).isEmpty && mini.activeTab(for: context) == nil)
        }
    }

    /// A link followed inside the Mini turns Back on, which walks the Mini's own pages (#463).
    @Test func aLinkFollowedInTheMiniGoesBackAndForward() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("first.html"), second = folder.appendingPathComponent("second.html")
        try "<p>First</p>".write(to: first, atomically: true, encoding: .utf8)
        try "<p>Second</p>".write(to: second, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            let mini = MiniWindowController.open(fromPage: first, configuration: nil, opener: source, in: controller)
            defer { mini.window?.close() }
            let page = mini.tab
            for _ in 0..<200 where page.isLoading || page.url != first { try await Task.sleep(for: .milliseconds(20)) }
            #expect(mini.debugState["backEnabled"] as? Bool == false)
            page.load(second)
            for _ in 0..<200 where !page.canGoBack { try await Task.sleep(for: .milliseconds(20)) }
            #expect(mini.debugState["backEnabled"] as? Bool == true)
            #expect(mini.debugState["forwardEnabled"] as? Bool == false)
            mini.goBack(nil)
            for _ in 0..<200 where !page.canGoForward { try await Task.sleep(for: .milliseconds(20)) }
            #expect(page.url?.lastPathComponent == "first.html")
            #expect(mini.debugState["forwardEnabled"] as? Bool == true)
            // The tab it came from stays where it was.
            #expect(controller.tabManager.selectedTab === source)
        }
    }

    /// The strip names a local file by its name, a web page by its site.
    @Test func theStripNamesAFileOrASite() {
        let title = MiniTitleView()
        title.show(Tab(url: URL(fileURLWithPath: "/tmp/Notes.html"), title: "Notes", spaceID: UUID()))
        #expect(title.text == "Notes.html")
        title.show(Tab(url: URL(string: "https://www.example.com/a"), title: "Example", spaceID: UUID()))
        #expect(title.text.contains("example.com"))
    }

    // MARK: - Open Section in Zigzag Mini (#784)

    /// A two-column recipe page: the ingredients box is below the fold, beside a long story.
    private static let sectionPage = """
    <!doctype html><html><head><meta charset="utf-8"><style>
    body { margin: 0; font: 16px sans-serif; }
    main { display: flex; align-items: flex-start; gap: 20px; width: 1180px; margin-top: 200px; }
    article { width: 560px; height: 1600px; background: #fafafa; }
    #ingredients { width: 600px; height: 400px; padding: 20px; box-sizing: border-box; background: #eee; }
    </style></head><body><main><article><h1>Supper</h1><p>Story text.</p></article>\
    <aside id="ingredients"><h2>Ingredients</h2><p>Flour, butter, sugar.</p></aside></main></body></html>
    """

    private func waitForSection(_ mini: MiniWindowController) async throws {
        for _ in 0..<300 where !mini.sectionHasLoaded || mini.tab.isLoading {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(mini.sectionHasLoaded)
    }

    private func waitUntil(_ condition: @escaping () async throws -> Bool) async throws -> Bool {
        for _ in 0..<400 {
            if try await condition() { return true }
            try await Task.sleep(for: .milliseconds(20))
        }
        return try await condition()
    }

    /// Loads `url` in the browser's source tab and waits until that page has laid out.
    private func loadSourcePage(_ url: URL, in controller: BrowserWindowController, source: Tab) async throws {
        source.load(url)
        for _ in 0..<500 {
            if let webView = source.webView, webView.url?.lastPathComponent == url.lastPathComponent,
               !source.isLoading, !webView.isLoading { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let webView = try #require(source.webView)
        #expect(webView.url?.lastPathComponent == url.lastPathComponent)
        for _ in 0..<250 {
            if let state = try? await webView.evaluateJavaScript("document.readyState"),
               (state as? String) == "complete" { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        controller.window?.layoutIfNeeded()
    }

    private func rect(of selector: String, in webView: WKWebView) async throws -> CGRect {
        let answer = try await webView.evaluateJavaScript("""
        (() => {
          const r = document.querySelector('\(selector)').getBoundingClientRect();
          return [r.left, r.top, r.width, r.height];
        })()
        """) as? [Double] ?? []
        #expect(answer.count == 4)
        return CGRect(x: answer[0], y: answer[1], width: answer[2], height: answer[3])
    }

    private func scrollY(of webView: WKWebView) async throws -> Double {
        (try await webView.evaluateJavaScript("window.scrollY") as? Double) ?? -1
    }

    private func expect(_ mini: MiniWindowController, elementFillsClip crop: MiniSectionCrop) {
        let card = mini.root.card
        let layout = PageCardView.sectionCropLayout(crop: crop, in: card.bounds)
        #expect(!card.debugSectionClipHidden)
        #expect(card.debugSectionClipMasks)
        #expect(card.debugSectionHolderInClip)
        #expect(abs(card.debugSectionCropFrame.minX - layout.frame.minX) < 0.5)
        #expect(abs(card.debugSectionCropFrame.minY - layout.frame.minY) < 0.5)
        #expect(abs(card.debugSectionCropFrame.width - layout.frame.width) < 0.5)
        #expect(abs(card.debugSectionCropFrame.height - layout.frame.height) < 0.5)
        #expect(abs(card.debugSectionHolderFrame.minX - layout.holder.minX) < 0.5)
        #expect(abs(card.debugSectionHolderFrame.minY - layout.holder.minY) < 0.5)
        #expect(abs(card.debugSectionHolderFrame.width - layout.holder.width) < 0.5)
        #expect(abs(card.debugSectionHolderFrame.height - layout.holder.height) < 0.5)
        // No web-view frame grows with magnification: the holder and page stay the card's room.
        #expect(abs(card.debugSectionHolderFrame.width - card.bounds.width) < 0.5)
        #expect(abs(card.debugSectionHolderFrame.height - card.bounds.height) < 0.5)
        if let webView = mini.tab.webView {
            #expect(abs(webView.frame.width - card.bounds.width) < 0.5)
            #expect(abs(webView.frame.height - card.bounds.height) < 0.5)
        }
        let clip = card.debugSectionCropFrame
        let holder = card.debugSectionHolderFrame
        let elementBottom = holder.minY + holder.height - (crop.element.minY + crop.element.height) * crop.scale
        let elementTop = holder.minY + holder.height - crop.element.minY * crop.scale
        let elementLeft = holder.minX + crop.element.minX * crop.scale
        // The measured element box meets the clipped box's top-left; an oversized element continues below the clip.
        #expect(abs(elementLeft) < 0.6)
        #expect(elementBottom <= 0.6)
        if crop.element.height * crop.scale <= clip.height + 0.5 { #expect(abs(elementBottom) < 0.6) }
        #expect(abs(elementTop - clip.height) < 0.6)
        #expect(abs(crop.element.width * crop.scale - clip.width) < 0.6 || clip.width <= card.bounds.width + 0.5)
        #expect(abs(crop.element.height * crop.scale - clip.height) < 0.6 || clip.height <= card.bounds.height + 0.5)
    }

    /// The Mini opens at the element's size, on top, perfectly cropped to the picked element, at the page's own
    /// layout: zooming it changes magnification, never the page's zoom or the site's saved zoom.
    @Test func aSectionMiniOpensAtItsElementsSizeAndKeepsItInView() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            let size = CGSize(width: 600, height: 400)
            let section = MiniSection(selector: "#ingredients", size: size)
            let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let window = try #require(mini.window)
            let expected = MiniSection.windowSize(for: size, on: window.screen?.visibleFrame.size)
            #expect(abs(window.frame.width - expected.width) <= 1, "width \(window.frame.width), wanted \(expected.width)")
            #expect(abs(window.frame.height - expected.height) <= 1, "height \(window.frame.height), wanted \(expected.height)")
            #expect(window.level == .floating)
            #expect(mini.tab !== source)
            #expect(mini.section == section)
            #expect(mini.debugState["sectionButton"] as? Bool == true)
            let webView = try #require(mini.tab.webView)
            if let sourcePage = source.webView { #expect(webView !== sourcePage) }
            #expect(abs(webView.pageZoom - 1) < 0.001)
            let card = mini.root.card
            let expectedScale = CGFloat(MiniSection.magnification(for: size, in: card.bounds.size))
            #expect(abs(webView.magnification - expectedScale) < 0.001)
            #expect(mini.debugState["sectionCropped"] as? Bool == true)
            let crop = try #require(card.sectionCrop)
            #expect(abs(crop.scale - expectedScale) < 0.001)
            expect(mini, elementFillsClip: crop)
            let shown = try await rect(of: "#ingredients", in: webView)
            #expect(abs(shown.minX) < 1, "the box's left is at the view's left, not \(shown.minX)")
            #expect(abs(shown.minY) < 1, "the box's top is at the view's top, not \(shown.minY)")
            #expect(abs(shown.width - crop.element.width) < 1 && abs(shown.height - crop.element.height) < 1)
            #expect(abs(crop.element.width - 600) < 1 && abs(crop.element.height - 400) < 1)
            // Magnifying the section didn't lay the page out again: both columns keep their top and width.
            let columns = try await webView.evaluateJavaScript("""
            (() => {
              const a = document.querySelector('article'), i = document.getElementById('ingredients');
              return [a.offsetTop, i.offsetTop, a.offsetWidth, i.offsetWidth];
            })()
            """) as? [Double] ?? []
            #expect(columns.count == 4)
            #expect(columns[0] == columns[1])
            #expect(columns[2] == 560 && columns[3] == 600)
            // ⌘+ and ⌘− change the section's magnification and re-crop; no site zoom is written.
            let saved = ZoomLevels.count
            let pageZoom = webView.pageZoom
            let fit = webView.magnification
            mini.zoomIn(nil)
            #expect(try await waitUntil { webView.magnification > fit + 0.01 && abs((card.sectionCrop?.scale ?? 0) - webView.magnification) < 0.01 })
            #expect(abs(webView.pageZoom - pageZoom) < 0.001)
            #expect(ZoomLevels.count == saved)
            mini.zoomOut(nil)
            #expect(try await waitUntil { abs(webView.magnification - fit) < 0.01 && abs((card.sectionCrop?.scale ?? 0) - fit) < 0.01 })
            mini.actualSize(nil)
            #expect(try await waitUntil { abs(webView.magnification - fit) < 0.01 && abs((card.sectionCrop?.scale ?? 0) - fit) < 0.01 })
            #expect(ZoomLevels.count == saved)
            // Show the Whole Page is the one way back: no framing, at the page's own size.
            mini.showWholePage(nil)
            #expect(try await waitUntil { abs(webView.magnification - 1) < 0.01 && mini.section == nil && card.sectionCrop == nil })
            #expect(mini.section == nil)
            #expect(abs(webView.magnification - 1) < 0.01)
            #expect(card.sectionCrop == nil)
            #expect(card.debugSectionClipHidden)
            #expect(!card.debugSectionHolderInClip)
            #expect(mini.debugState["sectionButton"] as? Bool == false)
            #expect(mini.debugState["sectionCropped"] as? Bool == false)
        }
    }

    /// Open Section uses #785's separate page copy; the source tab, its live page, zoom and place in the tab list
    /// stay untouched.
    @Test func aSectionMiniLeavesTheSourceTabAndItsPageUntouched() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            try await loadSourcePage(file, in: controller, source: source)
            let sourcePage = try #require(source.webView)
            let sourceHolder = try #require(source.pageHolder)
            _ = try await sourcePage.evaluateJavaScript("window.__zigzagSourceMarker = 'kept'")
            sourcePage.pageZoom = 1.2
            sourcePage.magnification = 1.15
            try await Task.sleep(for: .milliseconds(80))
            controller.window?.layoutIfNeeded()
            let manager = controller.tabManager
            let tabsBefore = manager.tabs(in: manager.currentSpaceID).map(\.id)
            let sourceZoom = sourcePage.pageZoom, sourceMagnification = sourcePage.magnification
            let section = MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400))
            let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let miniPage = try #require(mini.tab.webView)
            #expect(mini.tab !== source)
            #expect(miniPage !== sourcePage)
            #expect(source.webView === sourcePage)
            #expect(source.pageHolder === sourceHolder)
            #expect(sourcePage.window === controller.window)
            #expect(sourceHolder.window === controller.window)
            #expect(miniPage.window === mini.window)
            #expect(!source.isClosed)
            #expect(manager.tab(with: source.id) === source)
            #expect(manager.tabs(in: manager.currentSpaceID).map(\.id) == tabsBefore)
            #expect(abs(sourcePage.pageZoom - sourceZoom) < 0.001)
            #expect(abs(sourcePage.magnification - sourceMagnification) < 0.001)
            let marker = try await sourcePage.evaluateJavaScript("window.__zigzagSourceMarker") as? String
            #expect(marker == "kept")
            #expect(mini.debugState["sectionCropped"] as? Bool == true)
        }
    }

    /// An element off screen or at the page's bottom is scrolled into view; when scrolling clamps, the measured
    /// viewport rect still aligns the element with the clipped box instead of showing blank page around it.
    @Test func aSectionAtThePageBottomUsesItsMeasuredBoxWhenScrollClamps() async throws {
        let page = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        html, body { margin: 0; background: #00f; }
        #section { position: absolute; left: 0; top: 1000px; width: 300px; height: 100px; background: #f00; }
        </style></head><body><div id="section"></div></body></html>
        """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("bottom.html")
        try page.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            let section = MiniSection(selector: "#section", size: CGSize(width: 300, height: 100))
            let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let webView = try #require(mini.tab.webView)
            let shown = try await rect(of: "#section", in: webView)
            #expect(shown.minY > 1, "scroll should clamp before the element reaches the top, got \(shown.minY)")
            #expect(abs(shown.minX) < 1)
            let crop = try #require(mini.root.card.sectionCrop)
            #expect(abs(crop.element.minY - shown.minY) < 1)
            #expect(abs(crop.element.width - 300) < 1 && abs(crop.element.height - 100) < 1)
            expect(mini, elementFillsClip: crop)
            let clip = mini.root.card.debugSectionCropFrame
            #expect(clip.height < mini.root.card.bounds.height - 1, "the element box is shorter than the room")
        }
    }

    /// A section taller than the room is clipped by its top-left edge, and the web view stays the room's size
    /// rather than growing by the magnification.
    @Test func aTallSectionIsClippedToTheRoomWithARoomSizedWebView() async throws {
        let page = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        html, body { margin: 0; background: #00f; }
        #section { width: 300px; height: 3000px; background: #f00; }
        </style></head><body><div id="section"></div></body></html>
        """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("tall.html")
        try page.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            let section = MiniSection(selector: "#section", size: CGSize(width: 300, height: 3000))
            let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let webView = try #require(mini.tab.webView)
            let card = mini.root.card
            let crop = try #require(card.sectionCrop)
            let clip = card.debugSectionCropFrame
            #expect(abs(crop.scale - MiniSection.magnificationRange.lowerBound) < 0.01)
            #expect(abs(crop.element.height * crop.scale - 1500) < 1)
            #expect(abs(clip.height - card.bounds.height) < 0.5, "tall element clip height \(clip.height), room \(card.bounds.height)")
            #expect(clip.width < card.bounds.width)
            #expect(abs(clip.minY) < 0.5)
            #expect(abs(webView.frame.height - card.bounds.height) < 0.5)
            #expect(abs(webView.frame.width - card.bounds.width) < 0.5)
            #expect(webView.frame.height < crop.element.height * crop.scale)
            #expect(abs(webView.pageZoom - 1) < 0.001)
            expect(mini, elementFillsClip: crop)
        }
    }

    /// Following the section tracks a page that moves its element, and a page that scrolls itself away, without
    /// touching the source tab.
    @Test func aSectionFollowsThePageWhenItMovesOrScrollsItself() async throws {
        let page = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        html, body { margin: 0; }
        #spacer { height: 300px; }
        #section { width: 300px; height: 200px; background: #eee; }
        footer { height: 1000px; }
        </style></head><body><div id="spacer"></div><div id="section"></div><footer></footer></body></html>
        """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("moving.html")
        try page.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            let section = MiniSection(selector: "#section", size: CGSize(width: 300, height: 200))
            let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let webView = try #require(mini.tab.webView)
            let firstY = try await scrollY(of: webView)
            #expect(abs(firstY - 300) < 5, "initial scroll \(firstY)")
            // The page grows above the element: its own layout movement moves it to y = 800.
            _ = try await webView.evaluateJavaScript("document.getElementById('spacer').style.height = '800px'")
            let followedShift = try await waitUntil {
                let y = try await self.scrollY(of: webView)
                let shown = try await self.rect(of: "#section", in: webView)
                return abs(y - 800) < 5 && abs(shown.minY) < 2
            }
            #expect(followedShift)
            let cropAfterShift = try #require(mini.root.card.sectionCrop)
            expect(mini, elementFillsClip: cropAfterShift)
            // The page scrolls itself away; following brings the element back into the crop.
            _ = try await webView.evaluateJavaScript("window.scrollTo(0, 0)")
            let followedScroll = try await waitUntil {
                let y = try await self.scrollY(of: webView)
                let shown = try await self.rect(of: "#section", in: webView)
                return abs(y - 800) < 5 && abs(shown.minY) < 2
            }
            #expect(followedScroll)
            // A ⌘+ scale holds when the page moves the element again.
            let fit = webView.magnification
            mini.zoomIn(nil)
            #expect(try await waitUntil { webView.magnification > fit + 0.01 })
            let zoomed = webView.magnification
            _ = try await webView.evaluateJavaScript("document.getElementById('spacer').style.height = '500px'")
            let followedZoomed = try await waitUntil {
                let y = try await self.scrollY(of: webView)
                return abs(y - 500) < 5 && abs((mini.root.card.sectionCrop?.scale ?? 0) - zoomed) < 0.01
            }
            #expect(followedZoomed)
            #expect(abs(webView.magnification - zoomed) < 0.01)
            #expect(mini.tab !== source)
            #expect(mini.section != nil)
            #expect(mini.root.card.sectionCrop != nil)
        }
    }

    /// A responsive page stacks its columns in the Mini's narrow window: the box is found where it went, scaled up and
    /// strictly clipped to its measured box, not left at the place it had in the wide page.
    @Test func aSectionOnAResponsivePageIsFoundWhereItWent() async throws {
        let page = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        body { margin: 0; font: 16px sans-serif; }
        main { display: flex; gap: 20px; margin-top: 200px; }
        article { flex: 0 0 560px; height: 1600px; background: #fafafa; }
        #ingredients { flex: 0 0 300px; height: 200px; background: #eee; }
        @media (max-width: 800px) { main { display: block; } article { width: auto; } }
        </style></head><body><main><article><h1>Supper</h1></article><aside id="ingredients"><h2>Ingredients</h2></aside></main><footer style="height: 1000px"></footer></body></html>
        """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("responsive.html")
        try page.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            let section = MiniSection(selector: "#ingredients", size: CGSize(width: 300, height: 200))
            let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let webView = try #require(mini.tab.webView)
            #expect(mini.tab !== source)
            let card = mini.root.card
            let crop = try #require(card.sectionCrop)
            let expectedScale = CGFloat(MiniSection.magnification(for: crop.element.size, in: card.bounds.size))
            #expect(abs(crop.scale - expectedScale) < 0.001)
            #expect(abs(webView.magnification - expectedScale) < 0.001)
            let shown = try await rect(of: "#ingredients", in: webView)
            // Scrolling at a fractional scale lands within a pixel or two.
            #expect(abs(shown.minX) < 2, "the box's left is at the view's left, not \(shown.minX)")
            #expect(abs(shown.minY) < 2, "the box's top is at the view's top, not \(shown.minY), magnification \(webView.magnification)")
            #expect(abs(crop.element.minX - shown.minX) < 1 && abs(crop.element.minY - shown.minY) < 1)
            expect(mini, elementFillsClip: crop)
            #expect(abs(webView.pageZoom - 1) < 0.001)
        }
    }

    /// A section the page doesn't have shows the whole page at its own size, with a toast in the Mini saying so.
    @Test func aSectionThatIsntFoundShowsTheWholePageWithAToast() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            let section = MiniSection(selector: "#gone", size: CGSize(width: 300, height: 200))
            let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            for _ in 0..<600 where mini.section != nil { try await Task.sleep(for: .milliseconds(20)) }
            #expect(mini.section == nil)
            #expect(mini.debugState["sectionButton"] as? Bool == false)
            #expect(mini.debugState["sectionCropped"] as? Bool == false)
            #expect(mini.root.card.sectionCrop == nil)
            #expect(mini.root.card.debugSectionClipHidden)
            #expect(abs((mini.tab.webView?.magnification ?? 0) - 1) < 0.001)
            let toasts = mini.overlay.subviews.compactMap { $0 as? ToastView }
            #expect(toasts.contains { $0.label.stringValue == MiniWindowController.sectionNotFound })
        }
    }

    /// A reload keeps the section and its crop; going to another page ends it and leaves the whole page at its own
    /// size.
    @Test func aSectionSurvivesAReloadAndEndsOnAnotherPage() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("recipe.html"), second = folder.appendingPathComponent("elsewhere.html")
        try Self.sectionPage.write(to: first, atomically: true, encoding: .utf8)
        try "<p>Elsewhere</p>".write(to: second, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            let section = MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400))
            let mini = MiniWindowController.open(section: section, from: first, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let webView = try #require(mini.tab.webView)
            let card = mini.root.card
            let firstCrop = try #require(card.sectionCrop)
            mini.tab.reload()
            let reloaded = try await waitUntil {
                let shown = try await self.rect(of: "#ingredients", in: webView)
                return !mini.tab.isLoading && mini.sectionHasLoaded && card.sectionCrop != nil
                    && abs(shown.minX) < 2 && abs(shown.minY) < 2
            }
            try await Task.sleep(for: .milliseconds(100))
            #expect(reloaded)
            #expect(mini.section == section)
            #expect(mini.debugState["sectionButton"] as? Bool == true)
            #expect(mini.debugState["sectionCropped"] as? Bool == true)
            #expect(webView.magnification > 0.9)
            #expect(abs((card.sectionCrop?.scale ?? 0) - (firstCrop.scale)) < 0.01)
            mini.tab.load(second)
            for _ in 0..<300 where mini.section != nil || mini.tab.isLoading || mini.tab.url != second {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(mini.section == nil)
            #expect(mini.debugState["sectionButton"] as? Bool == false)
            #expect(mini.debugState["sectionCropped"] as? Bool == false)
            #expect(card.sectionCrop == nil)
            #expect(card.debugSectionClipHidden)
            #expect(!card.debugSectionHolderInClip)
            #expect(abs(webView.magnification - 1) < 0.001)
        }
    }

    /// Scrolling inside the section is the user's: resizing the window then leaves the page where they put it.
    @Test func aUserScrollStopsAResizeFromPullingTheSectionBack() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            let mini = MiniWindowController.open(section: MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400)),
                                                  from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let window = try #require(mini.window)
            let webView = try #require(mini.tab.webView)
            let card = mini.root.card
            let fit = webView.magnification
            let startCrop = try #require(card.sectionCrop)
            let startClip = card.debugSectionCropFrame
            webView.onUserScroll?()
            window.setFrame(NSRect(x: window.frame.minX, y: window.frame.minY,
                                   width: window.frame.width + 100, height: window.frame.height + 100), display: false)
            mini.windowDidResize(Notification(name: NSWindow.didResizeNotification, object: window))
            try await Task.sleep(for: .milliseconds(400))
            #expect(abs(webView.magnification - fit) < 0.001)
            #expect(card.sectionCrop == startCrop)
            #expect(card.sectionCrop?.scale == startCrop.scale)
            #expect(abs(card.debugSectionCropFrame.width - startClip.width) < 0.5)
            #expect(abs(card.debugSectionCropFrame.height - startClip.height) < 0.5)
        }
    }

    /// A fresh suite for the toolbar setting, put back after the test.
    private func withMiniDefaults(autohide: Bool? = nil, _ body: (UserDefaults) async throws -> Void) async rethrows {
        let name = "MiniFromPageTests.autohide-settings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removeScratchSuite(name) }
        let saved = MiniChromeAutohide.defaults
        MiniChromeAutohide.defaults = defaults
        defer { MiniChromeAutohide.defaults = saved }
        if let autohide { MiniChromeAutohide.setOn(autohide, in: defaults) }
        try await body(defaults)
    }

    /// A standalone section Mini opens above other windows and takes the shared toolbar setting for standalone Minis.
    @Test func aStandaloneSectionOpensOnTopAndFollowsTheToolbarSetting() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await withMiniDefaults { autohideDefaults in
            try await inWindow { controller, source in
                for hidesToolbar in [false, true] {
                    MiniChromeAutohide.setOn(hidesToolbar, in: autohideDefaults)
                    let section = MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400))
                    let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
                    defer {
                        if let window = mini.window { KeepOnTop.set(false, for: window) }
                        mini.window?.close()
                    }
                    let window = try #require(mini.window)
                    #expect(mini.presentation == .standalone)
                    #expect(!mini.isDockedInPage)
                    #expect(KeepOnTop.isOn(window))
                    #expect(mini.section == section)
                    #expect(mini.debugState["sectionButton"] as? Bool == true)
                    #expect(mini.chromePresentation == (hidesToolbar ? .overlay : .inWindow))
                    #expect(mini.root.chromeOverlay == hidesToolbar)
                    #expect(mini.root.chromeRevealed == !hidesToolbar)
                    if hidesToolbar {
                        #expect(mini.root.card.frame == mini.root.bounds)
                        mini.debugPointerMoved(NSPoint(x: 4, y: 1))
                        #expect(mini.root.chromeRevealed)
                    }
                }
            }
        }
    }

    /// A picked section opens as a Mini window with Keep on Top, never in the page.
    @Test func aPickedSectionOpensAMiniWindowOnTop() async throws {
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { browser, source in
                let section = MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400))
                let mini = MiniSectionPicker.open(section, from: URL(string: "about:blank#section")!, in: browser, opener: source)
                defer {
                    if let window = mini.window { KeepOnTop.set(false, for: window) }
                    mini.window?.close()
                }
                let window = try #require(mini.window)
                #expect(mini.presentation == .standalone)
                #expect(!mini.isDockedInPage)
                #expect(KeepOnTop.isOn(window))
                #expect(mini.chromePresentation == .inWindow)
                #expect(browser.inPageMini.record == nil)
                #expect(!browser.root.hasInPageMini)
            }
        }
    }
}

/// Open standalone Minis in the command bar, scoped as open tabs are (#304).
@MainActor
struct MiniSwitchTests {
    private func inWindow(isPrivate: Bool = false, _ body: (BrowserWindowController) async throws -> Void) async rethrows {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
        defer { manager.invalidate(); Library.shared.restore(before) }
        manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space))
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { controller.window?.close() }
        controller.window?.orderBack(nil)
        controller.window?.layoutIfNeeded()
        try await body(controller)
    }

    /// A page on disk titled `title`, its file name starting with `name`.
    private func page(_ title: String, name: String) throws -> URL {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(name)-\(UUID().uuidString).html")
        try "<title>\(title)</title><p>\(title)</p>".write(to: file, atomically: true, encoding: .utf8)
        return file
    }

    private func mini(_ title: String, name: String, in controller: BrowserWindowController,
                      docked: Bool = false) async throws -> MiniWindowController {
        let mini = MiniWindowController.open(fromPage: try page(title, name: name), configuration: nil, opener: nil, in: controller,
                                             dockedIn: docked ? controller : nil)
        for _ in 0..<250 where mini.tab.displayTitle != title { try await Task.sleep(for: .milliseconds(20)) }
        #expect(mini.tab.displayTitle == title)
        return mini
    }

    private func rows(_ query: String, in controller: BrowserWindowController, sources: CommandBarSources = .all,
                      minis: [Tab] = MiniWindowController.switchable) -> [CommandResult] {
        CommandRanker.results(for: query, manager: controller.tabManager, profile: controller.tabManager.profile, suggestions: [],
                              history: [], editingCurrent: false, historyOnly: false, sources: sources, minis: minis)
    }

    private func miniRows(_ results: [CommandResult]) -> [UUID] {
        results.compactMap { if case .switchToMini(let id) = $0.kind { id } else { nil } }
    }

    @Test func aStandaloneMiniIsFoundByTitleAndAddressAndComesForward() async throws {
        try await inWindow { controller in
            let mini = try await mini("zqswitch Quarterly notes", name: "zqswitchpage", in: controller)
            defer { mini.window?.close() }
            let window = try #require(mini.window)
            #expect(MiniWindowController.switchable.contains { $0 === mini.tab })
            // The Window menu, and so the Dock menu, lists it by its page's title.
            #expect(!window.isExcludedFromWindowsMenu)
            #expect(window.title == "zqswitch Quarterly notes")

            let byTitle = rows("quarterly zqswitch", in: controller)
            #expect(miniRows(byTitle) == [mini.tab.id])
            let row = try #require(byTitle.first { $0.kind == .switchToMini(mini.tab.id) })
            #expect(row.title == "zqswitch Quarterly notes")
            #expect(row.actionLabel == String(localized: "Switch to Mini", comment: "Action label at the right of the selected command bar result, saying what Return does: brings that open Zigzag Mini window forward. Mini stays in Latin letters, as in Zigzag Mini."))
            #expect(miniRows(rows("zqswitchpage", in: controller)) == [mini.tab.id])
            // Every other row is as it was without Minis.
            #expect(byTitle.filter { $0.kind != row.kind } == rows("quarterly zqswitch", in: controller, minis: []))

            window.orderOut(nil)
            #expect(!window.isVisible)
            #expect(MiniWindowController.bringForward(tabID: mini.tab.id))
            #expect(window.isVisible)
            #expect(!MiniWindowController.bringForward(tabID: UUID()))
        }
    }

    @Test func dockedAndPreviewMinisAreLeftOut() async throws {
        try await inWindow { controller in
            let docked = try await mini("zqdocked page", name: "zqdocked", in: controller, docked: true)
            #expect(docked.isDockedInPage)
            #expect(!MiniWindowController.switchable.contains { $0 === docked.tab })
            #expect(miniRows(rows("zqdocked", in: controller)).isEmpty)
            // Expanded into a window of its own, it is a standalone Mini.
            docked.promoteFromPage()
            #expect(MiniWindowController.switchable.contains { $0 === docked.tab })
            #expect(miniRows(rows("zqdocked", in: controller)) == [docked.tab.id])
            docked.window?.close()

            let tab = controller.tabManager.newTab(url: URL(string: "https://example.test/zqpreview"), spaceID: controller.tabManager.currentSpaceID)
            let preview = try #require(MiniWindowController.openPreview(of: tab, from: controller, dockedIn: controller))
            #expect(!MiniWindowController.switchable.contains { $0 === preview.tab })
            #expect(!miniRows(rows("zqpreview", in: controller)).contains(tab.id))
            #expect(!MiniWindowController.bringForward(tabID: tab.id))
            preview.closeInPage(focusBack: false, animated: false)
        }
    }

    @Test func privateAndNormalMinisStayApart() async throws {
        try await inWindow { normal in
            try await inWindow(isPrivate: true) { priv in
                try await inWindow(isPrivate: true) { otherPrivate in
                    let everyday = try await mini("zqscope everyday", name: "zqscope-a", in: normal)
                    defer { everyday.window?.close() }
                    let secret = try await mini("zqscope private", name: "zqscope-b", in: priv)
                    defer { secret.window?.close() }
                    #expect(secret.isPrivate && !everyday.isPrivate)
                    #expect(miniRows(rows("zqscope", in: normal)) == [everyday.tab.id])
                    #expect(miniRows(rows("zqscope", in: priv)) == [secret.tab.id])
                    // Another private window's bar has neither, as it has neither's tabs.
                    #expect(miniRows(rows("zqscope", in: otherPrivate)).isEmpty)
                }
            }
        }
    }

    @Test func openTabsOffHidesMinis() async throws {
        try await inWindow { controller in
            let mini = try await mini("zqsourceoff page", name: "zqsourceoff", in: controller)
            defer { mini.window?.close() }
            #expect(miniRows(rows("zqsourceoff", in: controller)) == [mini.tab.id])
            var off = CommandBarSources.all
            off[.openTabs] = false
            #expect(miniRows(rows("zqsourceoff", in: controller, sources: off)).isEmpty)
        }
    }
}

/// The sidebar's Zigzag Mini button and its list of open Minis (#304). Counted in private windows, whose Minis no
/// other test's window sees.
@MainActor @Suite(.serialized)
struct MiniListTests {
    private func inWindow(isPrivate: Bool = true, _ body: (BrowserWindowController) async throws -> Void) async rethrows {
        let space = Library.shared.spaces[0].id
        let before = Library.shared.snapshot
        let manager = TabManager(spaceID: space, isPrivate: isPrivate)
        defer { manager.invalidate(); Library.shared.restore(before) }
        manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space))
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { MiniListPanel.closeCurrent(); controller.window?.close() }
        controller.window?.orderBack(nil)
        controller.window?.layoutIfNeeded()
        try await body(controller)
    }

    private func mini(_ title: String, in controller: BrowserWindowController, docked: Bool = false) async throws -> MiniWindowController {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("zqlist-\(UUID().uuidString).html")
        try "<title>\(title)</title><p>\(title)</p>".write(to: file, atomically: true, encoding: .utf8)
        let mini = MiniWindowController.open(fromPage: file, configuration: nil, opener: nil, in: controller,
                                             dockedIn: docked ? controller : nil)
        for _ in 0..<250 where mini.tab.displayTitle != title { try await Task.sleep(for: .milliseconds(20)) }
        #expect(mini.tab.displayTitle == title)
        return mini
    }

    /// Waits for the Minis' signal, sent on the next turn of the run loop.
    private func settle(_ done: () -> Bool) async throws {
        for _ in 0..<250 where !done() { try await Task.sleep(for: .milliseconds(20)) }
    }

    private func key(_ code: UInt16) -> NSEvent {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                         characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
    }

    @Test func theButtonShowsBesideDownloadsWithHowManyAreOpen() async throws {
        try await inWindow { controller in
            let sidebar = controller.sidebar
            sidebar.layoutSubtreeIfNeeded()
            let downloads = sidebar.downloadsButton.frame, strip = sidebar.debugDotStripFrame
            // None open: not there, and the bar as it always was.
            #expect(sidebar.miniButton.isHidden && sidebar.miniCount == 0)
            #expect(strip.minX == downloads.maxX + Tokens.Space.x1)

            let first = try await mini("zqlist one", in: controller)
            defer { first.window?.close() }
            let second = try await mini("zqlist two", in: controller)
            defer { second.window?.close() }
            try await settle { sidebar.miniCount == 2 }
            #expect(sidebar.miniCount == 2 && !sidebar.miniButton.isHidden)
            #expect(sidebar.debugMiniBadge.text == "2")
            #expect(sidebar.miniButton.accessibilityLabel() == MiniWindowController.name)

            sidebar.layoutSubtreeIfNeeded()
            let button = sidebar.miniButton.frame, badge = sidebar.debugMiniBadge.frame
            print("zqlist frames: downloads \(downloads) mini \(button) strip \(strip) -> \(sidebar.debugDotStripFrame) badge \(badge)")
            // Downloads stays put; Mini follows it a button on, the same size on the same line, the keys after it.
            #expect(sidebar.downloadsButton.frame == downloads)
            #expect(button.minX == downloads.maxX && button.midY == downloads.midY && button.size == downloads.size)
            #expect(sidebar.debugDotStripFrame.minX == button.maxX + Tokens.Space.x1)
            #expect(sidebar.debugDotStripFrame.maxX == strip.maxX)
            // The count in the button's bottom-right corner, inside it, as an extension's.
            #expect(sidebar.miniButton.bounds.contains(badge))
            #expect(badge.maxX == sidebar.miniButton.bounds.maxX - BadgeView.buttonInset)
            #expect(badge.height == BadgeView.height)

            // The edge's sidebar counts them too, and follows.
            _ = controller.prepareEdgeSidebar()
            #expect(controller.edgeSidebar?.miniCount == 2)
            second.window?.close()
            try await settle { sidebar.miniCount == 1 }
            #expect(sidebar.debugMiniBadge.text == "1")
            #expect(controller.edgeSidebar?.miniCount == 1)
        }
    }

    @Test func onlyThisWindowsStandaloneMinisAreCounted() async throws {
        try await inWindow(isPrivate: false) { normal in
            try await inWindow { priv in
                let everyday = try await mini("zqlist everyday", in: normal)
                defer { everyday.window?.close() }
                let secret = try await mini("zqlist private", in: priv)
                defer { secret.window?.close() }
                let docked = try await mini("zqlist docked", in: priv, docked: true)
                defer { docked.window?.close() }
                let tab = normal.tabManager.newTab(url: URL(string: "https://example.test/zqlist"), spaceID: normal.tabManager.currentSpaceID)
                let preview = try #require(MiniWindowController.openPreview(of: tab, from: normal, dockedIn: normal))
                defer { preview.closeInPage(focusBack: false, animated: false) }
                try await settle { priv.sidebar.miniCount == 1 }
                // Over a page or the edge preview: not counted. Private and normal stay apart.
                #expect(priv.sidebar.miniCount == 1)
                #expect(priv.openMinis.map(\.id) == [secret.tab.id])
                #expect(normal.openMinis.contains { $0 === everyday.tab })
                #expect(!normal.openMinis.contains { $0 === secret.tab })
                #expect(!normal.openMinis.contains { $0 === tab })
                // Another profile's window lists none of this profile's.
                let other = MiniWindowController.switchable(profile: Profile(id: UUID()), privateStore: nil)
                #expect(!other.contains { $0 === everyday.tab })
                // Out into a window of its own, the docked one is counted.
                docked.promoteFromPage()
                try await settle { priv.sidebar.miniCount == 2 }
                #expect(priv.sidebar.miniCount == 2)
            }
        }
    }

    @Test func aRowBringsItsMiniForwardAndClosesThePanel() async throws {
        try await inWindow { controller in
            let mini = try await mini("zqlist row", in: controller)
            defer { mini.window?.close() }
            try await settle { controller.sidebar.miniCount == 1 }
            controller.sidebarShowMinis(from: controller.sidebar.miniButton)
            let panel = try #require(MiniListPanel.debugCurrent)
            #expect(panel.rows.map(\.tabID) == [mini.tab.id])
            #expect(panel.rows.first?.title.stringValue == "zqlist row")
            let window = try #require(mini.window)
            window.orderOut(nil)
            panel.rows[0].onOpen?()
            #expect(window.isVisible)
            #expect(panel.dismissing || panel.superview == nil)

            // From the keys: ↓ picks the row, Return brings it forward.
            window.orderOut(nil)
            controller.sidebarShowMinis(from: controller.sidebar.miniButton)
            let again = try #require(MiniListPanel.debugCurrent)
            #expect(again !== panel)
            #expect(again.key(key(125)))
            #expect(again.rows[0].isHighlighted)
            #expect(again.key(key(36)))
            #expect(window.isVisible)
            #expect(again.dismissing || again.superview == nil)
        }
    }

    @Test func theCrossClosesItsMiniAndTheLastTakesThePanelAndButtonAway() async throws {
        try await inWindow { controller in
            let sidebar = controller.sidebar
            let first = try await mini("zqlist close one", in: controller)
            defer { first.window?.close() }
            let second = try await mini("zqlist close two", in: controller)
            defer { second.window?.close() }
            try await settle { sidebar.miniCount == 2 }
            controller.sidebarShowMinis(from: sidebar.miniButton)
            let panel = try #require(MiniListPanel.debugCurrent)
            #expect(panel.rows.map(\.tabID) == [first.tab.id, second.tab.id])

            panel.rows[0].onClose?()
            try await settle { sidebar.miniCount == 1 }
            #expect(!MiniWindowController.switchable.contains { $0 === first.tab })
            try await settle { first.tab.isClosed }
            #expect(first.tab.isClosed)
            // The panel stays for the rest.
            #expect(!panel.dismissing && panel.superview != nil)
            #expect(panel.rows.map(\.tabID) == [second.tab.id])
            #expect(sidebar.debugMiniBadge.text == "1")

            panel.rows[0].onClose?()
            try await settle { sidebar.miniCount == 0 }
            #expect(sidebar.miniButton.isHidden)
            #expect(panel.dismissing || panel.superview == nil)
        }
    }
}
