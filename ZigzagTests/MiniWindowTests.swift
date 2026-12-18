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

    /// Loads `url` in the browser's source tab and waits until the page has laid out.
    private func loadPage(_ url: URL, in controller: BrowserWindowController, source: Tab) async throws {
        source.load(url)
        try await Task.sleep(for: .milliseconds(40))
        for _ in 0..<500 {
            if let webView = source.webView, webView.url?.lastPathComponent == url.lastPathComponent,
               !source.isLoading, !webView.isLoading { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let webView = try #require(source.webView)
        #expect(webView.url?.lastPathComponent == url.lastPathComponent)
        #expect(!source.isLoading)
        for _ in 0..<250 {
            if let state = try? await webView.evaluateJavaScript("document.readyState"),
               (state as? String) == "complete" { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        controller.window?.layoutIfNeeded()
    }

    private func waitForSection(_ mini: MiniWindowController) async throws {
        for _ in 0..<300 where !mini.sectionHasLoaded || mini.tab.isLoading {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(mini.sectionHasLoaded)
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

    private struct Columns {
        let articleTop: Double, ingredientsTop: Double, articleWidth: Double, ingredientsWidth: Double
    }

    private func columns(of webView: WKWebView) async throws -> Columns {
        let answer = try await webView.evaluateJavaScript("""
        (() => {
          const a = document.querySelector('article'), i = document.getElementById('ingredients');
          return [a.offsetTop, i.offsetTop, a.offsetWidth, i.offsetWidth];
        })()
        """) as? [Double] ?? []
        #expect(answer.count == 4)
        return Columns(articleTop: answer[0], ingredientsTop: answer[1], articleWidth: answer[2], ingredientsWidth: answer[3])
    }

    private func viewportSize(of webView: WKWebView) async throws -> CGSize {
        let answer = try await webView.evaluateJavaScript("[document.documentElement.clientWidth, document.documentElement.clientHeight]") as? [Double] ?? []
        #expect(answer.count == 2)
        return CGSize(width: answer[0], height: answer[1])
    }

    /// The Mini opens at the element's size, borrows the tab's live page into its strict crop, and scales the box
    /// through `pageZoom` while keeping the CSS layout viewport the page's own.
    @Test func aSectionBorrowsTheLivePageAndCropsToTheElement() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            try await loadPage(file, in: controller, source: source)
            let webView = try #require(source.webView)
            let originalHolder = try #require(source.pageHolder)
            let originalPageZoom: CGFloat = 1.25
            let originalMagnification: CGFloat = 1.1
            webView.pageZoom = originalPageZoom
            webView.magnification = originalMagnification
            try await Task.sleep(for: .milliseconds(80))
            controller.window?.layoutIfNeeded()
            let beforeRect = try await rect(of: "#ingredients", in: webView)
            let beforeViewport = try await viewportSize(of: webView)
            let manager = controller.tabManager
            #expect(manager.tab(with: source.id) === source)
            #expect(manager.tabs(in: manager.currentSpaceID).contains { $0 === source })
            #expect(controller.root.card.webView === webView)

            let size = CGSize(width: 800, height: 600)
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
            #expect(KeepOnTop.isOn(window))
            #expect(mini.presentation == .standalone)
            #expect(!mini.isDockedInPage)

            // The tab, its live web view and its place in the browser's list stay put while the Mini borrows it.
            #expect(mini.tab === source)
            #expect(mini.isBorrowingPage)
            #expect(mini.source === controller)
            #expect(mini.fromPage)
            #expect(source.host === mini)
            #expect(!source.isClosed)
            #expect(!source.isOutsideTabList)
            #expect(manager.tab(with: source.id) === source)
            #expect(manager.tabs(in: manager.currentSpaceID).contains { $0 === source })
            #expect(source.webView === webView)
            #expect(mini.root.card.webView === webView)
            #expect(source.pageHolder === originalHolder)
            #expect(webView.window === mini.window)

            #expect(mini.section == section)
            #expect(mini.sectionHasLoaded)
            #expect(mini.debugState["section"] as? Bool == true)
            #expect(mini.debugState["sectionLoaded"] as? Bool == true)
            #expect(mini.debugState["sectionButton"] as? Bool == true)
            #expect(mini.debugState["sectionCropped"] as? Bool == true)
            let placement = try #require(mini.sectionGeometry)
            let crop = try #require(mini.root.card.sectionCrop)
            let expectedScale = CGFloat(MiniSection.scale(for: placement.rect.size, in: mini.root.card.frame.size))
            #expect(abs(mini.sectionScale - expectedScale) < 0.001)
            #expect(crop.scale == mini.sectionScale)
            #expect((mini.debugState["sectionScale"] as? CGFloat) == mini.sectionScale)
            #expect(abs(crop.element.minX - beforeRect.minX) < 1)
            #expect(abs(crop.element.minY - beforeRect.minY) < 1)
            #expect(abs(crop.element.width - beforeRect.width) < 1)
            #expect(abs(crop.element.height - beforeRect.height) < 1)
            #expect(abs(crop.viewport.width - beforeViewport.width) < 1)
            #expect(abs(crop.viewport.height - beforeViewport.height) < 1)

            // The crop scales through pageZoom with viewScale and magnification at 1, keeping the CSS viewport.
            #expect(abs(webView.pageZoom - crop.scale) < 0.001)
            #expect(abs(webView.magnification - 1) < 0.001)
            if WebKitPrivateAPI.canScale(webView) {
                #expect(abs((WebKitPrivateAPI.viewScale(of: webView) ?? 1) - 1) < 0.001)
            }
            try await Task.sleep(for: .milliseconds(100))
            let afterViewport = try await viewportSize(of: webView)
            #expect(abs(afterViewport.width - beforeViewport.width) < 2,
                    "before \(beforeViewport), after \(afterViewport), crop \(crop.viewport)")
            #expect(abs(afterViewport.height - beforeViewport.height) < 2,
                    "before \(beforeViewport), after \(afterViewport), crop \(crop.viewport)")

            // The card clips to the element's exact box; the page inside is offset so the element fills that box.
            #expect(!mini.root.card.debugSectionClipHidden)
            #expect(mini.root.card.debugSectionClipMasks)
            #expect(mini.root.card.debugSectionHolderInClip)
            let expectedLayout = PageCardView.sectionCropLayout(crop: crop, in: mini.root.card.bounds)
            let clipFrame = mini.root.card.debugSectionCropFrame
            let holderFrame = mini.root.card.debugSectionHolderFrame
            #expect(abs(clipFrame.minX - expectedLayout.frame.minX) < 0.5)
            #expect(abs(clipFrame.minY - expectedLayout.frame.minY) < 0.5)
            #expect(abs(clipFrame.width - expectedLayout.frame.width) < 0.5)
            #expect(abs(clipFrame.height - expectedLayout.frame.height) < 0.5)
            #expect(abs(holderFrame.minX - expectedLayout.holder.minX) < 0.5)
            #expect(abs(holderFrame.minY - expectedLayout.holder.minY) < 0.5)
            #expect(abs(holderFrame.width - expectedLayout.holder.width) < 0.5)
            #expect(abs(holderFrame.height - expectedLayout.holder.height) < 0.5)
        }
    }

    /// A responsive page keeps its browser layout viewport and columns inside the narrower Mini: the crop scales the
    /// desktop layout instead of laying the page out again at the Mini's width.
    @Test func aSectionKeepsThePagesLayoutViewportAndFindItsElementWithoutReflow() async throws {
        let page = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        body { margin: 0; font: 16px sans-serif; }
        main { display: flex; align-items: flex-start; gap: 20px; margin-top: 200px; }
        article { flex: 0 0 400px; height: 1600px; background: #fafafa; }
        #ingredients { flex: 0 0 300px; height: 200px; background: #eee; }
        @media (max-width: 400px) { main { display: block; } article { width: auto; } #ingredients { width: auto; } }
        </style></head><body><main><article><h1>Supper</h1></article><aside id="ingredients"><h2>Ingredients</h2></aside></main><footer style="height: 1000px"></footer></body></html>
        """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("responsive.html")
        try page.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            try await loadPage(file, in: controller, source: source)
            let webView = try #require(source.webView)
            let beforeColumns = try await columns(of: webView)
            let beforeViewport = try await viewportSize(of: webView)
            #expect(beforeViewport.width > 400)
            #expect(beforeColumns.ingredientsTop == beforeColumns.articleTop)
            #expect(beforeColumns.articleWidth == 400 && beforeColumns.ingredientsWidth == 300)

            let section = MiniSection(selector: "#ingredients", size: CGSize(width: 300, height: 200))
            let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            #expect(mini.root.card.frame.width <= 400, "Mini card is \(mini.root.card.frame.width) wide")
            let crop = try #require(mini.root.card.sectionCrop)
            #expect(abs(crop.viewport.width - beforeViewport.width) < 1)
            #expect(abs(crop.viewport.height - beforeViewport.height) < 1)
            #expect(abs(webView.pageZoom - crop.scale) < 0.001)

            let afterViewport = try await viewportSize(of: webView)
            let afterColumns = try await columns(of: webView)
            #expect(abs(afterViewport.width - beforeViewport.width) < 2)
            #expect(abs(afterViewport.height - beforeViewport.height) < 2)
            #expect(abs(afterColumns.articleTop - beforeColumns.articleTop) < 0.5)
            #expect(abs(afterColumns.ingredientsTop - beforeColumns.ingredientsTop) < 0.5)
            #expect(abs(afterColumns.articleWidth - beforeColumns.articleWidth) < 0.5)
            #expect(abs(afterColumns.ingredientsWidth - beforeColumns.ingredientsWidth) < 0.5)
        }
    }

    /// A section the page doesn't have shows the whole page at the borrowed page's own zoom, with a toast in the Mini.
    @Test func aSectionThatIsntFoundShowsTheWholePageWithAToast() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            try await loadPage(file, in: controller, source: source)
            let webView = try #require(source.webView)
            webView.pageZoom = 1.25
            webView.magnification = 1.1
            let section = MiniSection(selector: "#gone", size: CGSize(width: 300, height: 200))
            let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            for _ in 0..<700 where mini.section != nil { try await Task.sleep(for: .milliseconds(20)) }
            #expect(mini.section == nil)
            #expect(mini.debugState["sectionButton"] as? Bool == false)
            #expect(mini.root.card.sectionCrop == nil)
            #expect(mini.root.card.debugSectionClipHidden)
            #expect(mini.root.card.webView === webView)
            #expect(mini.isBorrowingPage)
            #expect(abs(webView.pageZoom - 1.25) < 0.001)
            #expect(abs(webView.magnification - 1.1) < 0.001)
            let toasts = mini.overlay.subviews.compactMap { $0 as? ToastView }
            #expect(toasts.contains { $0.label.stringValue == MiniWindowController.sectionNotFound })
        }
    }

    /// A reload keeps the crop zoom even with a saved site zoom, and navigating elsewhere ends the crop and restores
    /// the page's own zoom before the new page's site zoom applies.
    @Test func aSectionSurvivesAReloadKeepingItsCropAndEndsOnAnotherPage() async throws {
        let recipeHTML = Self.sectionPage
        let server = try LocalPageServer { _, path in
            switch path {
            case "/recipe": return .html(recipeHTML)
            case "/elsewhere": return .html("<!doctype html><p>Elsewhere</p>")
            default: return nil
            }
        }
        let base = try await server.start()
        defer { server.stop() }
        let first = base.appendingPathComponent("recipe")
        let second = base.appendingPathComponent("elsewhere")
        defer {
            ZoomLevels.set(ZoomLevels.defaultZoom, for: first)
            ZoomLevels.set(ZoomLevels.defaultZoom, for: second)
        }
        ZoomLevels.set(1.25, for: first)
        try await inWindow { controller, source in
            try await loadPage(first, in: controller, source: source)
            let webView = try #require(source.webView)
            #expect(abs(webView.pageZoom - 1.25) < 0.001)
            webView.magnification = 1.1
            let section = MiniSection(selector: "#ingredients", size: CGSize(width: 1200, height: 800))
            let mini = MiniWindowController.open(section: section, from: first, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let cropScale = mini.sectionScale
            #expect(abs(cropScale - 1) > 0.05)
            #expect(abs(webView.pageZoom - cropScale) < 0.001)
            #expect(abs(webView.pageZoom - 1.25) > 0.01)
            #expect(abs(webView.magnification - 1) < 0.001)

            source.reload()
            try await Task.sleep(for: .milliseconds(40))
            for _ in 0..<400 where source.isLoading || source.webView?.isLoading == true {
                try await Task.sleep(for: .milliseconds(20))
            }
            for _ in 0..<250 {
                if let state = try? await webView.evaluateJavaScript("document.readyState"),
                   (state as? String) == "complete" { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            try await Task.sleep(for: .milliseconds(250))
            #expect(mini.section == section)
            #expect(mini.sectionHasLoaded)
            #expect(!mini.root.card.debugSectionClipHidden)
            #expect(mini.root.card.sectionCrop?.scale == cropScale)
            #expect(abs(webView.pageZoom - cropScale) < 0.001)
            #expect(abs(webView.pageZoom - 1.25) > 0.01)
            #expect(abs(webView.magnification - 1) < 0.001)

            source.load(second)
            for _ in 0..<500 where mini.section != nil || source.isLoading || source.webView?.isLoading == true
                || webView.url?.lastPathComponent != "elsewhere" {
                try await Task.sleep(for: .milliseconds(20))
            }
            try await Task.sleep(for: .milliseconds(250))
            #expect(mini.section == nil)
            #expect(mini.root.card.sectionCrop == nil)
            #expect(mini.root.card.debugSectionClipHidden)
            #expect(mini.debugState["sectionButton"] as? Bool == false)
            #expect(mini.isBorrowingPage)
            #expect(source.host === mini)
            #expect(mini.root.card.webView === webView)
            #expect(webView.window === mini.window)
            #expect(abs(webView.pageZoom - ZoomLevels.zoom(for: second)) < 0.001)
        }
    }

    /// Show the Whole Page ends the crop in the borrowed Mini and restores the page's own zoom and magnification.
    @Test func showWholePageRestoresTheBorrowedPagesZoomAndWholeLayout() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            try await loadPage(file, in: controller, source: source)
            let webView = try #require(source.webView)
            webView.pageZoom = 1.25
            webView.magnification = 1.1
            let section = MiniSection(selector: "#ingredients", size: CGSize(width: 1200, height: 800))
            let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let cropScale = mini.sectionScale
            #expect(abs(cropScale - 1) > 0.05)
            #expect(abs(webView.pageZoom - cropScale) < 0.001)
            #expect(abs(webView.magnification - 1) < 0.001)

            mini.showWholePage(nil)
            #expect(mini.section == nil)
            #expect(!mini.sectionHasLoaded)
            #expect(mini.sectionGeometry == nil)
            #expect(mini.sectionScale == 1)
            #expect(mini.debugState["sectionButton"] as? Bool == false)
            #expect(mini.debugState["sectionCropped"] as? Bool == false)
            #expect(mini.root.card.sectionCrop == nil)
            #expect(mini.root.card.debugSectionClipHidden)
            #expect(!mini.root.card.debugSectionHolderInClip)
            #expect(mini.root.card.webView === webView)
            #expect(webView.window === mini.window)
            #expect(mini.isBorrowingPage)
            #expect(source.host === mini)
            #expect(abs(webView.pageZoom - 1.25) < 0.001)
            #expect(abs(webView.magnification - 1.1) < 0.001)
        }
    }

    /// Closing a section Mini gives the borrowed page back to its tab in the browser's card, restoring its zoom and
    /// magnification while keeping the tab open and in the list.
    @Test func closingASectionMiniGivesTheBorrowedPageBackToItsTab() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            try await loadPage(file, in: controller, source: source)
            let webView = try #require(source.webView)
            let holder = try #require(source.pageHolder)
            webView.pageZoom = 1.25
            webView.magnification = 1.1
            let section = MiniSection(selector: "#ingredients", size: CGSize(width: 1200, height: 800))
            let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            #expect(mini.isBorrowingPage)
            let window = try #require(mini.window)
            KeepOnTop.set(false, for: window)
            window.close()

            #expect(!source.isClosed)
            #expect(source.host === controller)
            #expect(!source.isOutsideTabList)
            #expect(controller.tabManager.tab(with: source.id) === source)
            #expect(controller.tabManager.tabs(in: controller.tabManager.currentSpaceID).contains { $0 === source })
            #expect(controller.root.card.webView === webView)
            #expect(holder.isDescendant(of: controller.root.card))
            #expect(webView.window === controller.window)
            #expect(mini.section == nil)
            #expect(!mini.isBorrowingPage)
            #expect(!MiniWindowController.all.contains { $0 === mini })
            #expect(abs(webView.pageZoom - 1.25) < 0.001)
            #expect(abs(webView.magnification - 1.1) < 0.001)
        }
    }

    /// Open in on a borrowed section returns the page to the browser's tab, selects its row, and restores its zoom.
    @Test func openInZigzagOnASectionMiniReturnsTheBorrowedPageSelected() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            try await loadPage(file, in: controller, source: source)
            let webView = try #require(source.webView)
            webView.pageZoom = 1.25
            webView.magnification = 1.1
            let section = MiniSection(selector: "#ingredients", size: CGSize(width: 1200, height: 800))
            let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let window = try #require(mini.window)
            KeepOnTop.set(false, for: window)
            window.alphaValue = 0
            mini.openInZigzag(nil)

            #expect(!source.isClosed)
            #expect(source.host === controller)
            #expect(!source.isOutsideTabList)
            #expect(controller.tabManager.selectedTab === source)
            #expect(controller.tabManager.tab(with: source.id) === source)
            #expect(controller.root.card.webView === webView)
            #expect(webView.window === controller.window)
            #expect(mini.section == nil)
            #expect(!mini.isBorrowingPage)
            #expect(!MiniWindowController.all.contains { $0 === mini })
            #expect(abs(webView.pageZoom - 1.25) < 0.001)
            #expect(abs(webView.magnification - 1.1) < 0.001)
        }
    }

    /// Scrolling inside the section is the user's: resizing the window then leaves the crop where they put it, until
    /// Actual Size starts following the window again.
    @Test func aUserScrollStopsAResizeFromPullingTheSectionBack() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await inWindow { controller, source in
            try await loadPage(file, in: controller, source: source)
            let section = MiniSection(selector: "#ingredients", size: CGSize(width: 800, height: 600))
            let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let window = try #require(mini.window)
            let webView = try #require(mini.tab.webView)
            let startScale = mini.sectionScale
            let startCrop = try #require(mini.root.card.sectionCrop)
            let startClip = mini.root.card.debugSectionCropFrame
            #expect(abs(startScale - 1) > 0.05)
            webView.onUserScroll?()
            let larger = NSRect(x: window.frame.minX, y: window.frame.minY,
                                width: window.frame.width + 100, height: window.frame.height + 100)
            window.setFrame(larger, display: false)
            mini.root.layoutSubtreeIfNeeded()
            mini.windowDidResize(Notification(name: NSWindow.didResizeNotification, object: window))
            try await Task.sleep(for: .milliseconds(250))
            #expect(mini.sectionScale == startScale)
            #expect(mini.root.card.sectionCrop == startCrop)
            #expect(abs(mini.root.card.debugSectionCropFrame.width - startClip.width) < 0.5)
            #expect(abs(mini.root.card.debugSectionCropFrame.height - startClip.height) < 0.5)

            mini.actualSize(nil)
            #expect(mini.sectionScale > startScale)
            #expect(mini.root.card.sectionCrop?.scale == mini.sectionScale)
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

    /// A standalone section Mini opens above other windows, borrows its source page, and takes the shared toolbar
    /// setting for standalone Minis.
    @Test func aStandaloneSectionOpensOnTopAndFollowsTheToolbarSetting() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await withMiniDefaults { autohideDefaults in
            try await inWindow { controller, source in
                try await loadPage(file, in: controller, source: source)
                for hidesToolbar in [false, true] {
                    MiniChromeAutohide.setOn(hidesToolbar, in: autohideDefaults)
                    let section = MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400))
                    let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
                    do {
                        defer {
                            if let window = mini.window { KeepOnTop.set(false, for: window) }
                            mini.window?.close()
                        }
                        try await waitForSection(mini)
                        let window = try #require(mini.window)
                        #expect(mini.presentation == .standalone)
                        #expect(!mini.isDockedInPage)
                        #expect(KeepOnTop.isOn(window))
                        #expect(mini.tab === source)
                        #expect(mini.isBorrowingPage)
                        #expect(source.host === mini)
                        #expect(mini.section == section)
                        #expect(mini.debugState["sectionButton"] as? Bool == true)
                        #expect(mini.debugState["sectionCropped"] as? Bool == true)
                        #expect(mini.chromePresentation == (hidesToolbar ? .overlay : .inWindow))
                        #expect(mini.root.chromeOverlay == hidesToolbar)
                        #expect(mini.root.chromeRevealed == !hidesToolbar)
                        if hidesToolbar {
                            #expect(mini.root.card.frame == mini.root.bounds)
                            mini.debugPointerMoved(NSPoint(x: 4, y: 1))
                            #expect(mini.root.chromeRevealed)
                        }
                    }
                    #expect(source.host === controller)
                    controller.window?.layoutIfNeeded()
                }
            }
        }
    }

    /// A picked section opens as a borrowed Mini window with Keep on Top, never in the page.
    @Test func aPickedSectionOpensABorrowedMiniWindowOnTop() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { browser, source in
                try await loadPage(file, in: browser, source: source)
                let section = MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400))
                let mini = MiniSectionPicker.open(section, from: file, in: browser, opener: source)
                defer {
                    if let window = mini.window { KeepOnTop.set(false, for: window) }
                    mini.window?.close()
                }
                try await waitForSection(mini)
                let window = try #require(mini.window)
                #expect(mini.presentation == .standalone)
                #expect(!mini.isDockedInPage)
                #expect(KeepOnTop.isOn(window))
                #expect(mini.chromePresentation == .inWindow)
                #expect(mini.tab === source)
                #expect(mini.isBorrowingPage)
                #expect(source.host === mini)
                #expect(mini.root.card.webView === source.webView)
                #expect(mini.section == section)
                #expect(mini.root.card.sectionCrop != nil)
                #expect(browser.inPageMini.record == nil)
                #expect(!browser.root.hasInPageMini)
            }
        }
    }
}
