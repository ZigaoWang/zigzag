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

    /// With no browser window open it's in your first space, even with AI Apps' before it in the library.
    @Test func withNoBrowserWindowItsInYourFirstSpace() throws {
        let library = Library.shared
        let before = library.snapshot
        let theirs = library.headlessSpace().id
        let profile = try #require(library.directory.headless)
        defer {
            library.restore(before)
            _ = library.removeProfile(profile.id)
            library.finishedRemovingProfile(profile.id)
        }
        let first = try #require(library.yourSpaces.first).id
        library.moveSpace(theirs, before: first)
        try #require(library.spaces.first?.id == theirs)
        #expect(MiniQuickOpen.space(in: nil).id == first)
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

    /// ⌘+ says how far the page is zoomed, as in a browser window, and reload folded into ⋯ has its name and its keys.
    @Test func itsCommandsAreABrowserWindows() throws {
        let host = "zoom-said.invalid"
        defer { ZoomLevels.forget(host: host) }
        let mini = MiniWindowController.open(url: URL(string: "https://\(host)/")!)
        defer { mini.window?.close() }
        try #require(mini.tab.webView).pageZoom = 1
        mini.zoomIn(nil)
        let said = mini.overlay.subviews.compactMap { ($0 as? ToastView)?.label.stringValue }
        #expect(said == [ZoomLevels.percent(ZoomLevels.step(1, by: 1))])

        let strip = MiniStripView()
        strip.frame = NSRect(x: 0, y: 0, width: 120, height: Tokens.Metric.miniStripHeight)
        for (loading, title) in [(false, SidebarView.reloadTitle), (true, SidebarView.stopTitle)] {
            strip.showNavigation(canGoBack: false, canGoForward: false, isLoading: loading)
            strip.layout()
            let item = strip.foldedMenu().items.first { $0.title == title }
            #expect(item?.keyEquivalent == (loading ? "." : "r"), "\(strip.foldedMenu().items.map(\.title))")
        }
    }

    // MARK: After a restart

    /// A page opened in Zigzag Mini may start sound on its own; back after Zigzag's own restart, it waits for you (#493).
    @Test func oneBackAfterARestartStartsNoSoundOnItsOwn() async throws {
        let server = try LocalPageServer { _, _ in .playsOnItsOwn }
        defer { server.stop() }
        let before = MiniWindowController.open(url: try await server.start())
        defer { before.window?.close() }
        try #require(try await title(of: before, becomes: "played"), "Initial playback: \(before.tab.webView?.title ?? "no title")")
        _ = try await before.tab.webView?.evaluateJavaScript("document.getElementById('a').pause()")
        let saved = try #require(before.savedForRelaunch)
        before.window?.close()

        let after = MiniWindowController.reopen(saved)
        defer { after.window?.close() }
        try #require(try await title(of: after, becomes: "blocked"), "\(after.tab.webView?.title ?? "")")
    }

    private func title(of mini: MiniWindowController, becomes title: String) async throws -> Bool {
        for _ in 0..<750 where mini.tab.webView?.title != title { try await Task.sleep(for: .milliseconds(20)) }
        return mini.tab.webView?.title == title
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

    /// Every width a window of its own can have, a tall section's 72 included, keeps room to drag the strip by, and
    /// every button that shows is whole. The rest are in More, none lost (#1045).
    @Test func aNarrowStripKeepsRoomToDragAndWholeButtons() {
        let names = ["Open in Work", "In „Persönliche Projekte“ öffnen", "Открыть в «Личное»", "在“工作”中打开"]
        for name in names {
            for section in [false, true] {
                let strip = MiniStripView()
                strip.trafficLightsWidth = 60
                strip.openButton.show(name, keys: "⌘O")
                strip.spaceChip.show(SpaceInfo(name: "Persönliche Projekte", color: .sky))
                strip.title.show(Tab(url: URL(string: "https://www.example.com/a/long/path/to/a/page"), title: "Example", spaceID: UUID()))
                strip.showsWholePage = section
                let least = section ? 72 : Tokens.Metric.miniWindowMinSize.width
                for width in stride(from: least, through: 900, by: 4) {
                    strip.frame = NSRect(x: 0, y: 0, width: width, height: Tokens.Metric.miniStripHeight)
                    strip.layout()
                    let at = Comment(rawValue: "\(name), section \(section), at \(width): \(strip.debugFrames)")
                    let lightsEnd = strip.leadingControlsX - Tokens.Space.x2
                    let buttons: [NSView] = [strip.backButton, strip.forwardButton, strip.reloadButton, strip.wholePageButton,
                                             strip.siteButton, strip.pinButton, strip.copyButton]
                    let shown = (buttons + [strip.moreButton, strip.openButton, strip.spaceChip, strip.title])
                        .filter { !$0.isHidden && $0.frame.width > 0 }.map(\.frame).sorted { $0.minX < $1.minX }
                    var end = lightsEnd, widest: CGFloat = 0
                    for frame in shown {
                        #expect(frame.minX >= end + Tokens.Pane.stripGap - 0.5, at)
                        widest = max(widest, frame.minX - end)
                        end = frame.maxX
                    }
                    #expect(end <= width - Tokens.Pane.stripGap + 0.5, at)
                    // At 72 the close button and More leave 20.
                    #expect(widest >= (width < 80 ? Tokens.Space.x5 : MiniStripView.narrowestDrag), at)
                    for button in buttons where !button.isHidden { #expect(button.frame.width == Tokens.Pane.stripButton, at) }
                    if !strip.openButton.isHidden {
                        #expect(strip.openButton.frame.width >= min(strip.openButton.fittingWidth, MiniStripView.narrowestOpen), at)
                    }
                    // What isn't on the strip is in More.
                    let folded = buttons.filter { $0.isHidden && ($0 !== strip.wholePageButton || section) }.count
                        + (strip.openButton.isHidden ? 1 : 0)
                    let items = strip.foldedMenu().items.filter { !$0.isSeparatorItem }
                    #expect(items.count == folded + (strip.showsOnlyClose ? 1 : 0), at)
                    #expect(strip.moreButton.isHidden == (folded == 0), at)
                }
            }
        }
    }

    /// As the strip narrows, Open in's shortcut goes before the site is cut, then a long space name shortens, and the
    /// site moves off the middle. The space's menu never goes for it (#1057).
    @Test func theSiteOutlastsTheShortcutAndALongSpaceName() {
        func strip(space: String, open: String, page: String, width: CGFloat) -> MiniStripView {
            let strip = MiniStripView()
            strip.trafficLightsWidth = 60
            strip.openButton.show(open, keys: "⌘O")
            strip.spaceChip.show(SpaceInfo(name: space, color: .sky))
            strip.title.show(Tab(url: URL(string: page), title: "Example", spaceID: UUID()))
            strip.frame = NSRect(x: 0, y: 0, width: width, height: Tokens.Metric.miniStripHeight)
            strip.layout()
            return strip
        }
        // Room for everything: the site in the middle, the shortcut on Open in.
        let wide = strip(space: "Work", open: "Open in Work", page: "https://example.com/", width: 900)
        #expect(abs(wide.title.frame.midX - 450) <= 0.5 && wide.openButton.showsKeys)

        // The shortcut alone makes the room: the site and the space's name are whole.
        let narrow = strip(space: "Work", open: "Open in Work", page: "https://example.com/", width: 540)
        #expect(!narrow.openButton.showsKeys)
        #expect(narrow.title.frame.width == narrow.title.siteWidth, "\(narrow.debugFrames)")
        #expect(narrow.spaceChip.frame.width == narrow.spaceChip.fittingWidth)
        // The field opening over the site leaves the buttons where they were.
        let site = narrow.siteButton.frame, open = narrow.openButton.frame
        narrow.isEditing = true
        narrow.layout()
        #expect(narrow.siteButton.frame == site && narrow.openButton.frame == open)

        // A long space name shortens too, never to nothing, and only as far as the site needs.
        let long = strip(space: "Persönliche Projekte", open: "In „Persönliche Projekte“ öffnen",
                         page: "https://docs.google.com/document/d/1/edit", width: 700)
        #expect(long.title.frame.width == long.title.siteWidth, "\(long.debugFrames)")
        #expect(!long.spaceChip.isHidden && long.spaceChip.frame.width >= Tokens.Space.x16)
        #expect(long.spaceChip.frame.width < long.spaceChip.fittingWidth)
        #expect(long.title.frame.minX - long.spaceChip.frame.maxX >= Tokens.Space.x2)
        #expect(long.siteButton.frame.minX - long.title.frame.maxX >= Tokens.Space.x2)

        // Too little room even so: the space's name is whole again, the site is cut and the shortcut stays away.
        let small = strip(space: "Personal", open: "Open in Personal", page: "https://example.com/", width: 520)
        #expect(small.spaceChip.frame.width == small.spaceChip.fittingWidth, "\(small.debugFrames)")
        #expect(small.title.frame.width > 0 && !small.openButton.showsKeys, "\(small.debugFrames)")

        // Once gone, the shortcut never comes back as the strip narrows.
        for (space, open) in [("Work", "Open in Work"), ("Personal", "Open in Personal"),
                              ("Persönliche Projekte", "In „Persönliche Projekte“ öffnen")] {
            for section in [false, true] {
                let narrowing = strip(space: space, open: open, page: "https://example.com/", width: 900)
                narrowing.showsWholePage = section
                var isGone = false
                for width in stride(from: CGFloat(900), through: Tokens.Metric.miniWindowMinSize.width, by: -1) {
                    narrowing.frame = NSRect(x: 0, y: 0, width: width, height: Tokens.Metric.miniStripHeight)
                    narrowing.layout()
                    let shows = !narrowing.openButton.isHidden && narrowing.openButton.showsKeys
                    #expect(!isGone || !shows, "\(space), section \(section), at \(width)")
                    isGone = !shows
                }
                #expect(isGone, "\(space), section \(section)")
            }
        }
    }

    /// A section window that opens at 72 has only its close button, clear of More, and all three once it shows the whole page.
    @Test func aWindowThatOpensNarrowShowsOnlyItsCloseButton() throws {
        let manager = TabManager(spaceID: Library.shared.spaces[0].id, isPrivate: true)
        defer { manager.invalidate() }
        let source = manager.newTab(url: nil, spaceID: Library.shared.spaces[0].id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 100, y: 100, width: 1000, height: 700))
        defer { controller.window?.close() }
        // Fill the available height so the aspect fit opens at exactly 72 points even on a small screen.
        let screen = try #require(controller.window?.screen ?? NSScreen.main)
        let stripHeight = MiniChromeAutohide.isOn ? 0 : Tokens.Metric.miniStripHeight
        let size = CGSize(width: 72, height: min(720, screen.visibleFrame.height - stripHeight))
        let mini = MiniWindowController.open(section: MiniSection(selector: "#s", size: size), from: nil, in: controller, opener: source)
        defer {
            if let window = mini.window { KeepOnTop.set(false, for: window) }
            mini.window?.close()
        }
        let window = try #require(mini.window)
        window.layoutIfNeeded()
        let strip = mini.root.strip
        let close = try #require(window.standardWindowButton(.closeButton))
        let others = [NSWindow.ButtonType.miniaturizeButton, .zoomButton].compactMap { window.standardWindowButton($0) }
        #expect(window.frame.width == 72)
        #expect(!close.isHidden && others.allSatisfy(\.isHidden))
        #expect(!strip.moreButton.isHidden)
        let lightEnd = close.convert(close.bounds, to: nil).maxX
        #expect(strip.moreButton.convert(strip.moreButton.bounds, to: nil).minX - lightEnd >= Tokens.Space.x4)
        // Its shape keeps a tall section narrow; the whole page is free to widen.
        mini.showWholePage()
        window.setFrame(NSRect(x: 100, y: 100, width: 400, height: 700), display: false)
        window.layoutIfNeeded()
        #expect(window.frame.width >= 360)
        #expect(others.allSatisfy { !$0.isHidden })
    }

    /// An ordinary Mini keeps all its buttons at its narrowest; one docked in a page needs no room to drag it by.
    @Test func ordinaryAndDockedStripsKeepTheirButtons() {
        let strip = MiniStripView()
        strip.trafficLightsWidth = 60
        strip.openButton.show("In „Persönliche Projekte“ öffnen", keys: "⌘O")
        strip.frame = NSRect(x: 0, y: 0, width: Tokens.Metric.miniWindowMinSize.width, height: Tokens.Metric.miniStripHeight)
        strip.layout()
        #expect(strip.moreButton.isHidden && !strip.openButton.isHidden && !strip.copyButton.isHidden)
        #expect(!strip.showsOnlyClose)
        let standalone = strip.openButton.frame.width
        strip.isDocked = true
        strip.layout()
        #expect(strip.openButton.frame.width > standalone)
    }

    /// A picker's click belongs to the page only when that point hits the page itself; app UI floating over the
    /// page, like a revealed sidebar or find bar, keeps its own clicks.
    @Test func pickerIgnoresAppUIOverThePage() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let content = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        window.contentView = content
        let page = WKWebView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let overlay = NSView(frame: NSRect(x: 50, y: 50, width: 100, height: 100))
        content.addSubview(page)
        content.addSubview(overlay)
        window.layoutIfNeeded()
        let overUI = overlay.convert(NSPoint(x: 10, y: 10), to: nil)
        let overPage = page.convert(NSPoint(x: 250, y: 120), to: nil)
        let outside = NSRect(x: 0, y: 0, width: 400, height: 300).offsetBy(dx: -20, dy: 0)
        #expect(!MiniSectionPicker.pointIsInPage(overUI, webView: page))
        #expect(MiniSectionPicker.pointIsInPage(overPage, webView: page))
        #expect(!MiniSectionPicker.pointIsInPage(outside.origin, webView: page))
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

    /// Site Controls' Zoom in a Mini showing part of a page does what ⌘+, ⌘− and ⌘0 do there: it sizes the part, says
    /// that size, and never changes the site's own zoom.
    @Test func theZoomRowSizesPartOfAPage() async throws {
        let server = try LocalPageServer { _, _ in
            .html("<title>Part</title><style>body{margin:0}#section{width:600px;height:400px;background:#eee}</style><div id='section'>Section</div>")
        }
        let site = try await server.start().appendingPathComponent("part")
        defer { server.stop() }
        // Wide enough to go smaller: a part opens no narrower than a Mini can be.
        let section = MiniSection(selector: "#section", size: CGSize(width: 600, height: 400), viewport: CGSize(width: 800, height: 600))
        let saved = ZoomLevels.count
        try await inWindow { controller, source in
            try await loadSourcePage(site, in: controller, source: source)
            let mini = MiniWindowController.open(section: section, from: site, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            #expect(try await waitUntil { mini.root.card.sectionCrop != nil })
            let panel = try #require(SitePanel.forTesting(tab: mini.tab, pageHost: mini))
            defer { panel.close() }
            let opened = try #require(mini.partZoom)
            #expect(panel.debugState["zoom"] as? String == ZoomLevels.percent(opened))
            panel.debugZoom("out")
            let smaller = try #require(mini.partZoom)
            #expect(smaller < opened)
            #expect(panel.debugState["zoom"] as? String == ZoomLevels.percent(smaller))
            mini.zoomIn(nil)
            #expect(try #require(mini.partZoom) > smaller)
            #expect(panel.debugState["zoom"] as? String == ZoomLevels.percent(try #require(mini.partZoom)))
            panel.debugZoom("reset")
            #expect(abs(try #require(mini.partZoom) - opened) < 0.01)
            #expect(!ZoomLevels.hasOwnZoom(site) && ZoomLevels.count == saved)
        }
    }

    /// An Open Section Mini lays its page out at the section's render scale; when the section ends, the whole page
    /// gets back the zoom it had. A private window restores its unsaved page zoom and keeps it across same-site
    /// pages, while a normal Mini returns to the site's saved zoom rather than the source tab's transient zoom.
    @Test func aSectionMiniRestoresTheWholePagesZoomWhenItEnds() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("zoom.html")
        let second = folder.appendingPathComponent("zoom-next.html")
        func page(_ title: String) -> String {
            """
            <!doctype html><html><head><meta charset="utf-8"><title>\(title)</title><style>
            html, body { margin: 0; }
            #section { width: 300px; height: 200px; background: #eee; }
            </style></head><body><div id="section">Section</div></body></html>
            """
        }
        try page("First").write(to: first, atomically: true, encoding: .utf8)
        try page("Second").write(to: second, atomically: true, encoding: .utf8)
        let size = CGSize(width: 300, height: 200)
        let section = MiniSection(selector: "#section", size: size, viewport: CGSize(width: 800, height: 600))
        let saved = ZoomLevels.count
        // A private window's unsaved zoom is restored and follows the next page on the same site.
        try await inWindow(isPrivate: true) { controller, source in
            try await loadSourcePage(first, in: controller, source: source)
            let sourcePage = try #require(source.webView)
            sourcePage.pageZoom = 1.5
            let mini = MiniWindowController.open(section: section, from: first, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let webView = try #require(mini.tab.webView)
            let crop = try #require(mini.root.card.sectionCrop)
            #expect(abs(webView.pageZoom - crop.renderScale) < 0.002)
            #expect(abs(webView.pageZoom - 1.5) > 0.1)
            mini.showWholePage(nil)
            #expect(abs(webView.pageZoom - 1.5) < 0.002,
                    "private pageZoom \(webView.pageZoom) after Show the Whole Page")
            #expect(!ZoomLevels.hasOwnZoom(first))
            #expect(ZoomLevels.count == saved)
            mini.tab.load(second)
            for _ in 0..<400 {
                if let title = try? await webView.evaluateJavaScript("document.title") as? String,
                   title == "Second" { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(mini.tab.url?.lastPathComponent == second.lastPathComponent)
            #expect(try await webView.evaluateJavaScript("document.title") as? String == "Second")
            #expect(abs(webView.pageZoom - 1.5) < 0.002,
                    "same-site navigation dropped the private pageZoom: \(webView.pageZoom)")
        }
        // A normal Mini uses the site's zoom, not the source tab's transient zoom or the section's render scale;
        // navigating away ends the section and returns the destination page to its own site zoom.
        let siteZoom = ZoomLevels.zoom(for: first)
        let sourceZoom: CGFloat = abs(siteZoom - 1.5) < 0.01 ? 1.25 : 1.5
        try await inWindow { controller, source in
            try await loadSourcePage(first, in: controller, source: source)
            let sourcePage = try #require(source.webView)
            sourcePage.pageZoom = sourceZoom
            let mini = MiniWindowController.open(section: section, from: first, in: controller, opener: source)
            defer {
                if let window = mini.window { KeepOnTop.set(false, for: window) }
                mini.window?.close()
            }
            try await waitForSection(mini)
            let webView = try #require(mini.tab.webView)
            let crop = try #require(mini.root.card.sectionCrop)
            #expect(abs(webView.pageZoom - crop.renderScale) < 0.002)
            #expect(abs(webView.pageZoom - sourceZoom) > 0.1)
            mini.tab.load(second)
            for _ in 0..<400 {
                if let title = try? await webView.evaluateJavaScript("document.title") as? String,
                   title == "Second" { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(mini.section == nil)
            #expect(try await webView.evaluateJavaScript("document.title") as? String == "Second")
            let expected = ZoomLevels.zoom(for: second)
            #expect(abs(expected - sourceZoom) > 0.01)
            #expect(abs(webView.pageZoom - expected) < 0.002,
                    "normal pageZoom \(webView.pageZoom), wanted site zoom \(expected), source had \(sourceZoom)")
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

    /// A two-column recipe page: the ingredients box is below the fold, beside a long story, with a header, a fixed
    /// overlay and a footer outside the picked element.
    private static let sectionPage = """
    <!doctype html><html><head><meta charset="utf-8"><style>
    html, body { margin: 0; background: #101820; font: 16px sans-serif; }
    header { height: 80px; background: #b00020; }
    #fixed { position: fixed; right: 0; top: 0; width: 200px; height: 80px; background: #00a000; z-index: 99; }
    main { display: flex; align-items: flex-start; gap: 20px; width: 1180px; margin-top: 200px; }
    article { width: 560px; height: 1600px; background: #fafafa; }
    #ingredients { width: 600px; height: 400px; padding: 20px; box-sizing: border-box; background: #eee; }
    footer { height: 1000px; background: #101820; }
    </style></head><body><header>Shop</header><div id="fixed">Chat</div>\
    <main><article><h1>Supper</h1><p>Story text.</p></article>\
    <aside id="ingredients"><h2>Ingredients</h2><p>Flour, butter, sugar.</p></aside></main>\
    <footer>Footer</footer></body></html>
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

    /// Whether the section's clip fills the card's room and the fixed-layout holder/web view paint the measured
    /// element at the presentation scale: the holder and `webView.frame` are the capped render frame, `pageZoom` is
    /// the render scale, magnification compensates so `pageZoom × magnification = scale`, the CSS layout viewport
    /// stays the frozen layout, and the element's box fills the room with no bars.
    @discardableResult
    private func expectSectionFillsRoom(_ mini: MiniWindowController) -> MiniSectionCrop? {
        let card = mini.root.card
        let clip = card.debugSectionCropFrame
        let holder = card.debugSectionHolderFrame
        #expect(!card.debugSectionClipHidden)
        #expect(card.debugSectionClipMasks)
        #expect(card.debugSectionHolderInClip)
        #expect(abs(clip.minX) < 0.5 && abs(clip.minY) < 0.5)
        #expect(abs(clip.width - card.bounds.width) < 0.5, "clip width \(clip.width), card \(card.bounds.width)")
        #expect(abs(clip.height - card.bounds.height) < 0.5, "clip height \(clip.height), card \(card.bounds.height)")
        let layout = card.debugSectionLayoutSize
        #expect(layout.width > 1 && layout.height > 1, "layout \(layout)")
        guard let crop = card.sectionCrop else {
            #expect(card.sectionCrop != nil)
            return nil
        }
        let scale = crop.scale
        let render = MiniSection.renderScale(for: crop.element.size, layout: layout, presentationScale: scale)
        #expect(abs(crop.renderScale - render) < 0.002,
                "crop render scale \(crop.renderScale), expected \(render)")
        let frame = MiniSection.renderedFrameSize(layout: layout, renderScale: render)
        #expect(abs(holder.width - frame.width) < 0.8, "holder \(holder) is not capped frame \(frame)")
        #expect(abs(holder.height - frame.height) < 0.8, "holder \(holder) is not capped frame \(frame)")
        if let webView = mini.tab.webView {
            #expect(abs(webView.frame.width - holder.width) < 0.8, "web view frame \(webView.frame.size) holder \(holder.size)")
            #expect(abs(webView.frame.height - holder.height) < 0.8, "web view frame \(webView.frame.size) holder \(holder.size)")
            #expect(abs(webView.pageZoom - render) < 0.002, "page zoom \(webView.pageZoom), expected render \(render)")
            let magnification = scale / render
            #expect(abs(webView.magnification - magnification) < 0.002,
                    "magnification \(webView.magnification), expected \(magnification)")
            #expect(abs(webView.pageZoom * webView.magnification - scale) < 0.01,
                    "page zoom × magnification should equal the presentation scale \(scale)")
        }
        // The element fills the clip's room exactly, with no bars or cut-off.
        #expect(abs(crop.element.width * scale - clip.width) < 0.8,
                "element width \(crop.element.width) x \(scale) != clip \(clip.width)")
        #expect(abs(crop.element.height * scale - clip.height) < 0.8,
                "element height \(crop.element.height) x \(scale) != clip \(clip.height)")
        let elementLeft = holder.minX + crop.element.minX * scale
        let elementTop = holder.minY + holder.height - crop.element.minY * scale
        let elementRight = elementLeft + crop.element.width * scale
        let elementBottom = elementTop - crop.element.height * scale
        #expect(abs(elementLeft) < 0.8, "element left \(elementLeft) is not at the clip's left")
        #expect(elementRight >= clip.width - 0.8, "element right \(elementRight) leaves a bar before the clip's right \(clip.width)")
        #expect(elementTop >= clip.height - 0.8, "element top \(elementTop) is below the clip's top \(clip.height)")
        #expect(abs(elementBottom) < 0.8, "element bottom \(elementBottom) leaves a bar above the clip's bottom")
        return crop
    }

    /// The card's room has the element's aspect ratio, never the window's arbitrary shape.
    private func expectCardKeepsAspect(_ mini: MiniWindowController, of size: CGSize) {
        let card = mini.root.card.frame.size
        #expect(card.width > 1 && card.height > 1)
        #expect(abs(card.width / card.height - size.width / size.height) < 0.01,
                "card \(card) should have aspect \(size.width / size.height)")
    }

    /// A synthetic scroll wheel event at `point` in the window, as a trackpad or wheel sends it. A CGEvent has no
    /// window, so its place reads as `locationInWindow` when given as if the window were at the screen's corner.
    private func wheelEvent(dx: Int32 = 0, dy: Int32, at point: NSPoint, in window: NSWindow, phase: Int64 = 0) throws -> NSEvent {
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: dy, wheel2: dx, wheel3: 0))
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(dy))
        cg.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(dx))
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(dy))
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(dx))
        let screenHeight = NSScreen.screens.first?.frame.height ?? 0
        cg.location = CGPoint(x: point.x, y: screenHeight - point.y)
        cg.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(ProcessInfo.processInfo.processIdentifier))
        let event = try #require(NSEvent(cgEvent: cg))
        #expect(event.locationInWindow == point)
        return event
    }

    /// The Mini opens at the element's natural size and aspect ratio, on top, showing only the picked element in a
    /// fixed layout box captured from the source page, drawn at a capped render scale: zoom, corner drags and the
    /// zoom buttons scale the element uniformly without reflowing the page; every edge drag keeps the element's
    /// aspect ratio, and Actual Size returns to the opening frame.
    @Test func aSectionMiniOpensAtItsElementsSizeAndKeepsItInView() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let viewport = CGSize(width: 1280, height: 800)
                let size = CGSize(width: 600, height: 400)
                let section = MiniSection(selector: "#ingredients", size: size, viewport: viewport)
                let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
                defer {
                    if let window = mini.window { KeepOnTop.set(false, for: window) }
                    mini.window?.close()
                }
                try await waitForSection(mini)
                let window = try #require(mini.window)
                let strip = Tokens.Metric.miniStripHeight
                let screen = window.screen?.visibleFrame.size
                let opening = MiniSection.opening(for: size, on: screen)
                #expect(abs(window.frame.width - opening.size.width) <= 1, "width \(window.frame.width), wanted \(opening.size.width)")
                #expect(abs(window.frame.height - opening.size.height) <= 1, "height \(window.frame.height), wanted \(opening.size.height)")
                #expect(window.level == .floating)
                #expect(mini.tab !== source)
                #expect(mini.section == section)
                #expect(mini.debugState["sectionButton"] as? Bool == true)
                let webView = try #require(mini.tab.webView)
                if let sourcePage = source.webView { #expect(webView !== sourcePage) }
                // Natural 1:1 opening drawn at a capped render scale: pageZoom is the render scale and
                // magnification compensates to the presentation scale, so the frame covers the element rather than
                // the whole fixed CSS layout viewport at the opening scale.
                let openingRender = MiniSection.renderScale(for: size, layout: viewport, presentationScale: opening.scale)
                let openingFrame = MiniSection.renderedFrameSize(layout: viewport, renderScale: openingRender)
                #expect(openingRender < opening.scale)
                #expect(abs(webView.pageZoom - openingRender) < 0.002)
                #expect(abs(webView.magnification - opening.scale / openingRender) < 0.002)
                let card = mini.root.card
                #expect(card.pageColor == nil)
                #expect(card.debugGroundColor.isEqual(Tokens.Color.cardBackground))
                #expect(abs(card.debugSectionLayoutSize.width - viewport.width) < 0.5)
                #expect(abs(card.debugSectionLayoutSize.height - viewport.height) < 0.5)
                #expect(abs(webView.frame.width - openingFrame.width) < 0.5)
                #expect(abs(webView.frame.height - openingFrame.height) < 0.5)
                #expect(webView.frame.width < viewport.width * opening.scale - 100)
                #expect(mini.debugState["sectionCropped"] as? Bool == true)
                expectCardKeepsAspect(mini, of: size)
                let fit = opening.scale
                #expect(abs(fit - 1) < 0.001)
                #expect(abs((card.sectionCrop?.scale ?? 0) - fit) < 0.001)
                let openingCrop = try #require(expectSectionFillsRoom(mini))
                #expect(abs(openingCrop.element.width * openingCrop.scale - card.bounds.width) < 0.8)
                #expect(abs(openingCrop.element.height * openingCrop.scale - card.bounds.height) < 0.8)
                let shown = try await rect(of: "#ingredients", in: webView)
                #expect(abs(shown.minX - openingCrop.element.minX) < 1, "the measured box \(openingCrop.element) is not where the element is, \(shown)")
                #expect(abs(shown.minY - openingCrop.element.minY) < 1, "the measured box \(openingCrop.element) is not where the element is, \(shown)")
                #expect(abs(shown.width - 600) < 1 && abs(shown.height - 400) < 1)
                // Everything outside the element is hidden and does not intercept input; the page stays laid out.
                let isolated = try await webView.evaluateJavaScript("""
                (() => {
                  const vis = (s) => { const e = document.querySelector(s); return !!(e && getComputedStyle(e).visibility === 'visible'); };
                  const header = document.querySelector('header').getBoundingClientRect();
                  const hit = document.elementFromPoint(header.left + 5, header.top + 5);
                  const fixed = document.querySelector('#fixed').getBoundingClientRect();
                  const fixedHit = document.elementFromPoint(fixed.left + 5, fixed.top + 5);
                  return {
                    target: vis('#ingredients'), heading: vis('#ingredients h2'),
                    header: vis('header'), footer: vis('footer'), fixed: vis('#fixed'),
                    article: vis('article'), bodyBackground: getComputedStyle(document.body).backgroundColor,
                    clientWidth: document.documentElement.clientWidth,
                    headerHit: hit && hit.localName, fixedHit: fixedHit && (fixedHit.id || fixedHit.localName)
                  };
                })()
                """) as? [String: Any] ?? [:]
                #expect(isolated["target"] as? Bool == true)
                #expect(isolated["heading"] as? Bool == true)
                #expect(isolated["header"] as? Bool == false)
                #expect(isolated["footer"] as? Bool == false)
                #expect(isolated["fixed"] as? Bool == false)
                #expect(isolated["article"] as? Bool == false)
                #expect((isolated["bodyBackground"] as? String == "transparent")
                        || (isolated["bodyBackground"] as? String)?.contains("0, 0, 0, 0") == true)
                #expect((isolated["clientWidth"] as? Double) == Double(viewport.width))
                #expect(isolated["headerHit"] as? String != "header")
                #expect(isolated["fixedHit"] as? String != "fixed")
                // The fixed source layout keeps both columns where the source had them.
                let columns = try await webView.evaluateJavaScript("""
                (() => {
                  const a = document.querySelector('article'), i = document.getElementById('ingredients');
                  return [a.offsetTop, i.offsetTop, a.offsetWidth, i.offsetWidth];
                })()
                """) as? [Double] ?? []
                #expect(columns == [280, 280, 560, 600])
                // The zoom buttons scale the element and its window linearly without changing the fixed CSS layout
                // or saving a site zoom. The render scale follows the presentation scale, with magnification
                // compensating so the capped frame still covers the element.
                let saved = ZoomLevels.count
                mini.zoomIn(nil)
                #expect(try await waitUntil {
                    (card.sectionCrop?.scale ?? 0) > fit + 0.01
                        && abs(window.frame.width - (card.sectionCrop?.scale ?? 0) * size.width) <= 1
                })
                #expect(ZoomLevels.count == saved)
                expectCardKeepsAspect(mini, of: size)
                expectSectionFillsRoom(mini)
                let zoomedCrop = try #require(card.sectionCrop)
                let zoomedRender = MiniSection.renderScale(for: size, layout: viewport, presentationScale: zoomedCrop.scale)
                #expect(abs(webView.pageZoom - zoomedRender) < 0.002)
                #expect(abs(webView.magnification - zoomedCrop.scale / zoomedRender) < 0.002)
                #expect(try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double == Double(viewport.width))
                let columnsZoomed = try await webView.evaluateJavaScript("""
                (() => {
                  const a = document.querySelector('article'), i = document.getElementById('ingredients');
                  return [a.offsetTop, i.offsetTop, a.offsetWidth, i.offsetWidth];
                })()
                """) as? [Double] ?? []
                #expect(columnsZoomed == columns, "zooming reflowed the page: \(columnsZoomed)")
                mini.zoomOut(nil)
                #expect(try await waitUntil {
                    abs((card.sectionCrop?.scale ?? 0) - fit) < 0.02
                        && abs(window.frame.width - opening.size.width) <= 1
                })
                expectCardKeepsAspect(mini, of: size)
                expectSectionFillsRoom(mini)
                // Actual Size returns from a zoomed window to the opening scale and frame, with its aspect kept.
                mini.zoomIn(nil)
                #expect(try await waitUntil { (card.sectionCrop?.scale ?? 0) > fit + 0.01 })
                mini.actualSize(nil)
                #expect(try await waitUntil {
                    abs((card.sectionCrop?.scale ?? 0) - fit) < 0.02
                        && abs(window.frame.width - opening.size.width) <= 1
                        && abs(window.frame.height - opening.size.height) <= 1
                })
                #expect(ZoomLevels.count == saved)
                expectCardKeepsAspect(mini, of: size)
                expectSectionFillsRoom(mini)
                let minScale = MiniSection.minimumScale(for: size, on: screen)
                let maxScale = MiniSection.maximumScale(for: size, on: screen)
                // A left/right edge drag is linear zoom: the new width sets the scale and the height follows the
                // element's aspect ratio, without ever reflowing the page.
                let beforeEdge = window.frame
                let edgeProposal = NSSize(width: beforeEdge.width + 150, height: beforeEdge.height)
                let edge = mini.windowWillResize(window, to: edgeProposal)
                let edgeScale = min(max(edgeProposal.width / size.width, minScale), maxScale)
                #expect(abs(edge.width - (size.width * edgeScale).rounded()) <= 1)
                #expect(abs(edge.height - (size.height * edgeScale + strip).rounded()) <= 1)
                #expect(abs((edge.height - strip) / edge.width - size.height / size.width) < 0.01)
                window.setFrame(NSRect(origin: beforeEdge.origin, size: edge), display: true)
                #expect(try await waitUntil { abs((card.sectionCrop?.scale ?? 0) - edgeScale) < 0.02 })
                expectCardKeepsAspect(mini, of: size)
                expectSectionFillsRoom(mini)
                #expect(try await waitUntil {
                    (try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double) == Double(viewport.width)
                }, "layout width after edge resize, pageZoom \(webView.pageZoom)")
                let columnsAfterEdge = try await webView.evaluateJavaScript("""
                (() => {
                  const a = document.querySelector('article'), i = document.getElementById('ingredients');
                  return [a.offsetTop, i.offsetTop, a.offsetWidth, i.offsetWidth];
                })()
                """) as? [Double] ?? []
                #expect(columnsAfterEdge == columns, "edge resize reflowed the page: \(columnsAfterEdge)")
                // A direct width change that bypassed windowWillResize is still a linear zoom, snapped to the locked
                // ratio rather than leaving an arbitrary window shape.
                let beforeDirect = window.frame
                let directProposal = NSSize(width: beforeDirect.width + 100, height: beforeDirect.height)
                window.setFrame(NSRect(origin: beforeDirect.origin, size: directProposal), display: true)
                let directScale = min(max(directProposal.width / size.width, minScale), maxScale)
                #expect(try await waitUntil {
                    guard let crop = card.sectionCrop else { return false }
                    return abs(crop.scale - directScale) < 0.02
                        && abs(window.frame.width - (size.width * directScale).rounded()) <= 1
                        && abs(window.frame.height - (size.height * directScale + strip).rounded()) <= 1
                }, "direct width change \(window.frame.size) was not aspect locked at \(directScale)")
                expectCardKeepsAspect(mini, of: size)
                expectSectionFillsRoom(mini)
                #expect(try await waitUntil {
                    (try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double) == Double(viewport.width)
                }, "layout width after direct resize, pageZoom \(webView.pageZoom), frame \(webView.frame)")
                // Grabbing a corner scales the element uniformly, locking the window to the element's aspect ratio;
                // the fixed CSS layout never reflows.
                let startFrame = window.frame
                let locked = mini.windowWillResize(window, to: NSSize(width: startFrame.width + 120, height: startFrame.height + 50))
                let ratio = size.height / size.width
                #expect(abs((locked.height - strip) / locked.width - ratio) < 0.01, "locked size \(locked)")
                #expect(locked.width > startFrame.width + 1)
                window.setFrame(NSRect(origin: startFrame.origin, size: locked), display: true)
                let resizedScale = CGFloat(MiniSection.magnification(for: size, in: CGSize(width: locked.width, height: locked.height - strip)))
                #expect(try await waitUntil { abs((card.sectionCrop?.scale ?? 0) - resizedScale) < 0.02 })
                expectCardKeepsAspect(mini, of: size)
                expectSectionFillsRoom(mini)
                #expect(try await waitUntil {
                    (try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double) == Double(viewport.width)
                }, "layout width after corner resize, pageZoom \(webView.pageZoom), frame \(webView.frame)")
                let columnsAfter = try await webView.evaluateJavaScript("""
                (() => {
                  const a = document.querySelector('article'), i = document.getElementById('ingredients');
                  return [a.offsetTop, i.offsetTop, a.offsetWidth, i.offsetWidth];
                })()
                """) as? [Double] ?? []
                #expect(zip(columnsAfter, columns).allSatisfy { abs($0 - $1) <= 1 },
                        "resizing reflowed the page: \(columnsAfter), wanted \(columns)")
                // Grabbing the corner smaller scales the element down too, never below the minimum readable width.
                let midFrame = window.frame
                let smaller = mini.windowWillResize(window, to: NSSize(width: 200, height: 160))
                #expect(abs(smaller.width - (size.width * minScale).rounded()) <= 1, "smaller corner drag \(smaller) went below the minimum width")
                #expect(smaller.width < midFrame.width - 1)
                #expect(abs((smaller.height - strip) / smaller.width - ratio) < 0.01, "smaller size \(smaller)")
                window.setFrame(NSRect(origin: midFrame.origin, size: smaller), display: true)
                let smallScale = CGFloat(MiniSection.magnification(for: size, in: CGSize(width: smaller.width, height: smaller.height - strip)))
                #expect(abs(smallScale - minScale) < 0.02)
                #expect(try await waitUntil { abs((card.sectionCrop?.scale ?? 0) - smallScale) < 0.02 })
                expectCardKeepsAspect(mini, of: size)
                expectSectionFillsRoom(mini)
                let columnsSmaller = try await webView.evaluateJavaScript("""
                (() => {
                  const a = document.querySelector('article'), i = document.getElementById('ingredients');
                  return [a.offsetTop, i.offsetTop, a.offsetWidth, i.offsetWidth];
                })()
                """) as? [Double] ?? []
                #expect(columnsSmaller == columns, "shrinking reflowed the page: \(columnsSmaller)")
                // A top/bottom edge drag is also linear zoom: the dragged height sets the scale and the width follows
                // the aspect ratio; the element always fills the room (no cropped scroller).
                let displayed = window.frame.size
                let tallerProposal = NSSize(width: displayed.width, height: displayed.height + 80)
                let taller = mini.windowWillResize(window, to: tallerProposal)
                let tallerScale = min(max((tallerProposal.height - strip) / size.height, minScale), maxScale)
                #expect(abs(taller.width - (size.width * tallerScale).rounded()) <= 1)
                #expect(abs(taller.height - (size.height * tallerScale + strip).rounded()) <= 1)
                #expect(taller.width > displayed.width + 1, "bottom-edge drag did not zoom in linearly: \(taller) from \(displayed)")
                window.setFrame(NSRect(origin: window.frame.origin, size: taller), display: true)
                #expect(try await waitUntil { abs((card.sectionCrop?.scale ?? 0) - tallerScale) < 0.02 })
                expectCardKeepsAspect(mini, of: size)
                expectSectionFillsRoom(mini)
                #expect(try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double == Double(viewport.width))
                let beforeShorten = window.frame
                let shortenProposal = NSSize(width: beforeShorten.width, height: beforeShorten.height - 120)
                let shortened = mini.windowWillResize(window, to: shortenProposal)
                let shortenedScale = min(max((shortenProposal.height - strip) / size.height, minScale), maxScale)
                #expect(abs(shortened.width - (size.width * shortenedScale).rounded()) <= 1)
                #expect(abs(shortened.height - (size.height * shortenedScale + strip).rounded()) <= 1)
                #expect(abs((shortened.height - strip) / shortened.width - ratio) < 0.01, "shortened size \(shortened)")
                window.setFrame(NSRect(origin: beforeShorten.origin, size: shortened), display: true)
                #expect(try await waitUntil { abs((card.sectionCrop?.scale ?? 0) - shortenedScale) < 0.02 })
                expectCardKeepsAspect(mini, of: size)
                expectSectionFillsRoom(mini)
                // Show the Whole Page is the one way back: isolation removed, no framing, at the page's own size.
                mini.showWholePage(nil)
                #expect(try await waitUntil { abs(webView.magnification - 1) < 0.01 && mini.section == nil && card.sectionCrop == nil })
                #expect(mini.section == nil)
                #expect(card.sectionLayoutSize == nil)
                #expect(abs(webView.magnification - 1) < 0.01)
                #expect(card.debugSectionClipHidden)
                #expect(!card.debugSectionHolderInClip)
                // The window is a normal whole-page Mini again, not the element's narrow or short shape.
                let fullNormal = MiniWindowController.openingSize
                let fullVisible = window.screen?.visibleFrame.size ?? fullNormal
                #expect(abs(window.frame.width - min(fullNormal.width, fullVisible.width)) <= 1)
                #expect(abs(window.frame.height - min(fullNormal.height, fullVisible.height)) <= 1)
                let restored = try await webView.evaluateJavaScript("""
                (() => ['header', 'footer', '#fixed', 'article'].every((s) => getComputedStyle(document.querySelector(s)).visibility === 'visible')
                     && document.getElementById('zigzag-section-isolation') === null
                     && document.querySelectorAll('[data-zzs]').length === 0)()
                """) as? Bool
                #expect(restored == true)
                #expect(mini.debugState["sectionButton"] as? Bool == false)
                #expect(mini.debugState["sectionCropped"] as? Bool == false)
            }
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
            let section = MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400),
                                      viewport: CGSize(width: 1280, height: 800))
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
            // The source page is not isolated or scrolled to the element: only the Mini's own copy is.
            let sourceState = try await sourcePage.evaluateJavaScript("""
            (() => [getComputedStyle(document.querySelector('header')).visibility,
                    document.getElementById('zigzag-section-isolation') === null])()
            """) as? [Any] ?? []
            #expect(sourceState.first as? String == "visible")
            #expect(sourceState.last as? Bool == true)
            #expect(mini.debugState["sectionCropped"] as? Bool == true)
        }
    }

    /// An element near the page's bottom still fills the room exactly (no cap or bars) even when scrolling clamps
    /// before it reaches the viewport's top; the measured box maps onto the full-room clip.
    @Test func aSectionNearThePageBottomFillsTheRoomWhenScrollClamps() async throws {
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
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let size = CGSize(width: 300, height: 100)
                let section = MiniSection(selector: "#section", size: size, viewport: CGSize(width: 800, height: 600))
                let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
                defer {
                    if let window = mini.window { KeepOnTop.set(false, for: window) }
                    mini.window?.close()
                }
                try await waitForSection(mini)
                let webView = try #require(mini.tab.webView)
                let shown = try await rect(of: "#section", in: webView)
                let crop = try #require(mini.root.card.sectionCrop)
                #expect(abs(crop.element.minY - shown.minY) < 1)
                #expect(abs(crop.element.width - shown.width) < 1 && abs(crop.element.height - shown.height) < 1)
                #expect(abs(crop.element.width - 300) < 1 && abs(crop.element.height - 100) < 1)
                // No bars: the clip is the room, and the element's rendered box fills it.
                expectSectionFillsRoom(mini)
                expectCardKeepsAspect(mini, of: size)
                let card = mini.root.card
                #expect(card.pageColor == nil)
                #expect(card.debugGroundColor.isEqual(Tokens.Color.cardBackground))
                // The page's blue background is hidden; only the red element shows.
                let background = try await webView.evaluateJavaScript("getComputedStyle(document.body).backgroundColor") as? String
                #expect(background == "transparent" || (background?.contains("0, 0, 0, 0") ?? false))
            }
        }
    }

    /// A tall section opens aspect-fitted into the room, at the uniform fit scale even when that is below 0.1 or far
    /// from natural size. Its fixed CSS layout viewport keeps the captured height and expands only in width, while
    /// the render scale covers the tall element at that height through the capped holder frame; magnification
    /// compensates so `pageZoom × magnification` equals the fit scale. Zoom buttons and every edge drag are linear
    /// zooms bounded by the readable width and the screen's usable room, with the window always locked to the
    /// element's aspect ratio and the element always filling the room.
    @Test func aTallSectionOpensAspectFittedWithASmallFrameAndLinearZoom() async throws {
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
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let size = CGSize(width: 300, height: 3000)
                let viewport = CGSize(width: 800, height: 600)
                let section = MiniSection(selector: "#section", size: size, viewport: viewport)
                let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
                defer {
                    if let window = mini.window { KeepOnTop.set(false, for: window) }
                    mini.window?.close()
                }
                try await waitForSection(mini)
                let window = try #require(mini.window)
                let webView = try #require(mini.tab.webView)
                let card = mini.root.card
                let strip = Tokens.Metric.miniStripHeight
                let screen = window.screen?.visibleFrame.size
                let screenWidth = screen.map { max(1, $0.width) } ?? .greatestFiniteMagnitude
                let screenHeight = screen.map { max(1, $0.height) } ?? .greatestFiniteMagnitude
                let opening = MiniSection.opening(for: size, on: screen)
                let fit = min(MiniSection.maximumRoom(for: size, on: screen).width / size.width,
                              MiniSection.maximumRoom(for: size, on: screen).height / size.height)
                let readable = max(1, min(MiniSection.minimumRoomWidth, MiniSection.maximumRoom(for: size, on: screen).width) / size.width)
                #expect(abs(opening.scale - min(fit, readable)) < 0.001, "opening scale \(opening.scale)")
                #expect(opening.scale < 0.5)
                #expect(abs(window.frame.width - opening.size.width) <= 1)
                #expect(abs(window.frame.height - opening.size.height) <= 1)
                #expect(window.frame.height <= screenHeight + 1, "tall window \(window.frame.height) is taller than the screen \(screenHeight)")
                let crop = try #require(expectSectionFillsRoom(mini))
                let scale = crop.scale
                #expect(abs(scale - opening.scale) < 0.02)
                #expect(abs(crop.element.width - 300) < 1 && abs(crop.element.height - 3000) < 1)
                #expect(abs(crop.element.width * scale - card.bounds.width) < 0.8)
                #expect(abs(crop.element.height * scale - card.bounds.height) < 0.8)
                expectCardKeepsAspect(mini, of: size)
                // The fixed layout keeps the captured viewport height; only its width expands for a wider element.
                // The capped render frame and pageZoom cover the tall element at that height, with magnification
                // compensating so pageZoom × magnification is the presentation scale.
                #expect(abs(card.debugSectionLayoutSize.width - viewport.width) < 0.5)
                #expect(abs(card.debugSectionLayoutSize.height - viewport.height) < 0.5)
                let tallRender = MiniSection.renderScale(for: size, layout: viewport, presentationScale: scale)
                #expect(abs(crop.renderScale - tallRender) < 0.002)
                let tallFrame = MiniSection.renderedFrameSize(layout: viewport, renderScale: tallRender)
                #expect(abs(webView.frame.width - tallFrame.width) < 0.8)
                #expect(abs(webView.frame.height - tallFrame.height) < 0.8)
                #expect(webView.frame.width <= 1281 && webView.frame.height <= 720 + 1)
                #expect(abs(webView.pageZoom - crop.renderScale) < 0.002)
                #expect(abs(webView.magnification - crop.scale / crop.renderScale) < 0.002)
                #expect(try await waitUntil {
                    (try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double) == Double(viewport.width)
                }, "initial tall layout width, frame \(webView.frame), pageZoom \(webView.pageZoom), magnification \(webView.magnification)")
                let layoutBefore = try await webView.evaluateJavaScript("""
                (() => { const s = document.getElementById('section'); return [s.offsetWidth, s.offsetHeight]; })()
                """) as? [Double] ?? []
                #expect(layoutBefore == [300, 3000])
                let minScale = MiniSection.minimumScale(for: size, on: screen)
                let maxScale = MiniSection.maximumScale(for: size, on: screen)
                #expect(abs(minScale - scale) < 0.02)
                #expect(maxScale >= minScale)
                // Zooming out at the minimum width does nothing (and does not resize the window).
                mini.zoomOut(nil)
                #expect(abs((card.sectionCrop?.scale ?? 0) - scale) < 0.001)
                #expect(abs(window.frame.width - opening.size.width) <= 1)
                // Zooming in is bounded by the screen's usable room: it changes scale only when there is room to.
                mini.zoomIn(nil)
                let expectedZoomScale = min(max(MiniSection.zoomStep(from: scale, by: 1), minScale), maxScale)
                #expect(try await waitUntil { abs((card.sectionCrop?.scale ?? 0) - expectedZoomScale) < 0.02 })
                #expect(window.frame.width <= screenWidth + 1)
                #expect(window.frame.height <= screenHeight + 1)
                #expect(try await waitUntil {
                    (try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double) == Double(viewport.width)
                })
                let zoomed = try #require(expectSectionFillsRoom(mini))
                expectCardKeepsAspect(mini, of: size)
                #expect(abs(zoomed.element.width * zoomed.scale - card.bounds.width) < 0.8)
                // Actual Size returns to the opening scale and frame.
                mini.actualSize(nil)
                #expect(try await waitUntil {
                    abs((card.sectionCrop?.scale ?? 0) - scale) < 0.02
                        && abs(window.frame.width - opening.size.width) <= 1
                        && abs(window.frame.height - opening.size.height) <= 1
                })
                // A corner drag scales uniformly through both dimensions, clamped to the screen room; the window
                // keeps the element's aspect and still fills the room exactly with no blank bars.
                if maxScale - minScale > 0.02 {
                    let midScale = (minScale + maxScale) / 2
                    let startFrame = window.frame
                    let proposal = NSSize(width: (size.width * midScale).rounded(),
                                          height: (size.height * midScale + strip).rounded() + 20)
                    let resized = mini.windowWillResize(window, to: proposal)
                    let expectedScale = min(max(min(proposal.width / size.width, (proposal.height - strip) / size.height), minScale), maxScale)
                    #expect(abs(resized.width - (size.width * expectedScale).rounded()) <= 1,
                            "corner width \(resized.width), wanted \(size.width * expectedScale)")
                    #expect(abs(resized.height - (size.height * expectedScale + strip).rounded()) <= 1,
                            "corner height \(resized.height), wanted \(size.height * expectedScale + strip)")
                    #expect(abs((resized.height - strip) / resized.width - size.height / size.width) < 0.01)
                    window.setFrame(NSRect(origin: startFrame.origin, size: resized), display: true)
                    #expect(try await waitUntil { abs((card.sectionCrop?.scale ?? 0) - expectedScale) < 0.02 })
                    let scaled = try #require(expectSectionFillsRoom(mini))
                    expectCardKeepsAspect(mini, of: size)
                    #expect(abs(scaled.element.width * scaled.scale - card.bounds.width) < 0.8)
                    #expect(try await waitUntil {
                        (try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double) == Double(viewport.width)
                    }, "layout width after tall corner resize, pageZoom \(webView.pageZoom)")
                    let layoutAfter = try await webView.evaluateJavaScript("""
                    (() => { const s = document.getElementById('section'); return [s.offsetWidth, s.offsetHeight]; })()
                    """) as? [Double] ?? []
                    #expect(layoutAfter == [300, 3000], "corner resize reflowed the page: \(layoutAfter)")
                }
                // A corner drag below the minimum clamps at the minimum scale and stays aspect-locked.
                let beforeClamp = window.frame
                let clampedProposal = NSSize(width: 120, height: 40)
                let clamped = mini.windowWillResize(window, to: clampedProposal)
                #expect(abs(clamped.width - (size.width * minScale).rounded()) <= 1)
                #expect(abs(clamped.height - (size.height * minScale + strip).rounded()) <= 1)
                if abs(beforeClamp.width - clamped.width) > 0.5 || abs(beforeClamp.height - clamped.height) > 0.5 {
                    window.setFrame(NSRect(origin: beforeClamp.origin, size: clamped), display: true)
                    #expect(try await waitUntil { abs((card.sectionCrop?.scale ?? 0) - minScale) < 0.02 })
                }
                let minimum = try #require(expectSectionFillsRoom(mini))
                #expect(abs(minimum.scale - minScale) < 0.02)
                expectCardKeepsAspect(mini, of: size)
                #expect(abs(minimum.element.width * minimum.scale - card.bounds.width) < 0.8)
            }
        }
    }

    /// Following the section tracks a page that moves its element, and re-pins it after the page scrolls itself away,
    /// without touching the source tab. A ⌘+ scale holds through the move.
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
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let size = CGSize(width: 300, height: 200)
                let section = MiniSection(selector: "#section", size: size, viewport: CGSize(width: 800, height: 600))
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
                expectSectionFillsRoom(mini)
                // The page scrolls itself away; following brings the element back into the room.
                _ = try await webView.evaluateJavaScript("window.scrollTo(0, 0)")
                let followedScroll = try await waitUntil {
                    let y = try await self.scrollY(of: webView)
                    let shown = try await self.rect(of: "#section", in: webView)
                    return abs(y - 800) < 5 && abs(shown.minY) < 2
                }
                #expect(followedScroll)
                // A ⌘+ scale holds when the page moves the element again; the capped render scale follows it.
                let fit = mini.root.card.sectionCrop?.scale ?? 0
                mini.zoomIn(nil)
                #expect(try await waitUntil { (mini.root.card.sectionCrop?.scale ?? 0) > fit + 0.01 })
                let zoomed = mini.root.card.sectionCrop?.scale ?? 0
                _ = try await webView.evaluateJavaScript("document.getElementById('spacer').style.height = '500px'")
                let followedZoomed = try await waitUntil {
                    let y = try await self.scrollY(of: webView)
                    return abs(y - 500) < 5 && abs((mini.root.card.sectionCrop?.scale ?? 0) - zoomed) < 0.02
                }
                #expect(followedZoomed)
                let followedCrop = try #require(mini.root.card.sectionCrop)
                let followedRender = MiniSection.renderScale(for: size, layout: CGSize(width: 800, height: 600),
                                                              presentationScale: followedCrop.scale)
                #expect(abs(webView.pageZoom - followedRender) < 0.01)
                #expect(abs(webView.magnification - followedCrop.scale / followedRender) < 0.002)
                expectSectionFillsRoom(mini)
                #expect(mini.tab !== source)
                #expect(mini.section != nil)
                #expect(mini.root.card.sectionCrop != nil)
            }
        }
    }

    /// When the page itself resizes the picked element, the current linear zoom (clamped to the new element's bounds)
    /// and the window reframe to the new target's aspect ratio: the window grows with the taller element and Actual
    /// Size/natural fit is based on the new size, while the frozen CSS layout and capped render scale keep the page
    /// unreflowed. Resizing an element beyond the captured viewport (here a `100vh`-driven height) never grows the
    /// layout box or feeds its own new height back into another reflow. Any edge drag remains a linear zoom.
    @Test func aSectionReframesWhenThePageResizesTheTarget() async throws {
        let page = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        html, body { margin: 0; }
        #section { width: 300px; height: 200px; background: #eee; }
        </style></head><body><div id="section"></div><footer style="height: 1000px"></footer></body></html>
        """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("resizing.html")
        try page.write(to: file, atomically: true, encoding: .utf8)
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let viewport = CGSize(width: 800, height: 600)
                let section = MiniSection(selector: "#section", size: CGSize(width: 300, height: 200), viewport: viewport)
                let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
                defer {
                    if let window = mini.window { KeepOnTop.set(false, for: window) }
                    mini.window?.close()
                }
                try await waitForSection(mini)
                let window = try #require(mini.window)
                let strip = Tokens.Metric.miniStripHeight
                let webView = try #require(mini.tab.webView)
                let card = mini.root.card
                let beforeFrame = window.frame
                let beforeScale = try #require(card.sectionCrop).scale
                #expect(abs(card.debugSectionLayoutSize.width - viewport.width) < 0.5)
                #expect(abs(card.debugSectionLayoutSize.height - viewport.height) < 0.5)
                _ = try await webView.evaluateJavaScript("document.getElementById('section').style.height = 'calc(100vh + 40px)'")
                #expect(try await waitUntil {
                    let crop = mini.root.card.sectionCrop
                    return abs((crop?.element.height ?? 0) - 640) < 1
                })
                // Freeze check: the element stays 640px tall against the 600px layout instead of growing the layout
                // (and through `100vh`, the element) again on every follow.
                try await Task.sleep(for: .milliseconds(350))
                let reframed = try #require(card.sectionCrop)
                #expect(abs(reframed.element.width - 300) < 1)
                #expect(abs(reframed.element.height - 640) < 1, "the element grew again to \(reframed.element.height)")
                #expect(abs(card.debugSectionLayoutSize.width - viewport.width) < 0.5)
                #expect(abs(card.debugSectionLayoutSize.height - viewport.height) < 0.5)
                let target = CGSize(width: 300, height: 640)
                let screen = window.screen?.visibleFrame.size
                let minScale = MiniSection.minimumScale(for: target, on: screen)
                let maxScale = MiniSection.maximumScale(for: target, on: screen)
                let expectedReframeScale = min(max(beforeScale, minScale), maxScale)
                #expect(abs(reframed.scale - expectedReframeScale) < 0.02,
                        "scale \(reframed.scale) changed from \(beforeScale) to \(expectedReframeScale)")
                // The same scale now sizes the window to the new 300x640 aspect ratio, keeping the top edge.
                #expect(abs(window.frame.width - (300 * reframed.scale).rounded()) <= 1)
                #expect(abs((window.frame.height - strip) - 640 * reframed.scale) <= 1,
                        "window \(window.frame.size) did not reframe to the taller element at scale \(reframed.scale)")
                #expect(abs(window.frame.maxY - beforeFrame.maxY) <= 1)
                #expect(try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double == Double(viewport.width))
                #expect(try await webView.evaluateJavaScript("document.documentElement.clientHeight") as? Double == Double(viewport.height))
                let reframedRender = MiniSection.renderScale(for: target, layout: viewport, presentationScale: reframed.scale)
                #expect(abs(reframed.renderScale - reframedRender) < 0.002)
                #expect(abs(webView.pageZoom - reframedRender) < 0.002)
                #expect(abs(webView.magnification - reframed.scale / reframedRender) < 0.002)
                expectSectionFillsRoom(mini)
                expectCardKeepsAspect(mini, of: target)
                // A top/bottom edge drag is a linear zoom too: the height sets the scale and the width follows the
                // new aspect ratio, clamped to the minimum readable width and the screen's usable room.
                let current = window.frame
                let tallerProposal = NSSize(width: current.width, height: current.height + 60)
                let taller = mini.windowWillResize(window, to: tallerProposal)
                let expectedScale = min(max(reframed.scale * ((tallerProposal.height - strip) / (current.height - strip)), minScale), maxScale)
                #expect(abs(taller.width - (target.width * expectedScale).rounded()) <= 1,
                        "bottom drag \(taller) should zoom uniformly to width \(target.width * expectedScale)")
                #expect(abs(taller.height - (target.height * expectedScale + strip).rounded()) <= 1)
                #expect(abs((taller.height - strip) / taller.width - target.height / target.width) < 0.01)
                if expectedScale > reframed.scale + 0.001 {
                    #expect(taller.width > current.width + 1)
                }
                window.setFrame(NSRect(origin: current.origin, size: taller), display: true)
                #expect(try await waitUntil { abs((card.sectionCrop?.scale ?? 0) - expectedScale) < 0.02 })
                expectSectionFillsRoom(mini)
                expectCardKeepsAspect(mini, of: target)
                let layout = try await webView.evaluateJavaScript("""
                (() => { const s = document.getElementById('section'); return [s.offsetWidth, s.offsetHeight]; })()
                """) as? [Double] ?? []
                #expect(layout == [300, 640], "reframing or zoom reflowed the page: \(layout)")
                #expect(try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double == Double(viewport.width))
                #expect(try await webView.evaluateJavaScript("document.documentElement.clientHeight") as? Double == Double(viewport.height))
            }
        }
    }

    /// A programmatic scroll of a scrollable ancestor is followed and re-pinned just like a page scroll, so the target
    /// stays at the crop's top-left.
    @Test func aSectionRepinsWhenAScrollableAncestorScrolls() async throws {
        let page = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        html, body { margin: 0; }
        #outer { height: 300px; overflow: auto; }
        #before { height: 800px; }
        #section { width: 300px; height: 200px; background: #eee; }
        #after { height: 800px; }
        </style></head><body><div id="outer"><div id="before"></div><div id="section"></div><div id="after"></div></div></body></html>
        """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("nested.html")
        try page.write(to: file, atomically: true, encoding: .utf8)
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let section = MiniSection(selector: "#section", size: CGSize(width: 300, height: 200),
                                          viewport: CGSize(width: 800, height: 600))
                let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
                defer {
                    if let window = mini.window { KeepOnTop.set(false, for: window) }
                    mini.window?.close()
                }
                try await waitForSection(mini)
                let webView = try #require(mini.tab.webView)
                let start = try await webView.evaluateJavaScript("document.querySelector('#outer').scrollTop") as? Double ?? 0
                #expect(abs(start - 800) < 5, "initial ancestor scroll \(start)")
                _ = try await webView.evaluateJavaScript("document.querySelector('#outer').scrollTop = 0")
                let repinned = try await waitUntil {
                    let top = try await webView.evaluateJavaScript("document.querySelector('#outer').scrollTop") as? Double ?? 0
                    let shown = try await self.rect(of: "#section", in: webView)
                    return abs(top - 800) < 5 && abs(shown.minY) < 2
                }
                #expect(repinned)
                expectSectionFillsRoom(mini)
            }
        }
    }

    /// A responsive page keeps the source page's captured layout in the Mini: its media queries still see the source
    /// viewport, so columns stay side by side and the element keeps its shape while the Mini window resizes. Resizing
    /// is a linear zoom done at a capped render scale with compensating magnification, never a layout change.
    @Test func aSectionOnAResponsivePageKeepsTheSourceLayout() async throws {
        let page = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        body { margin: 0; font: 16px sans-serif; }
        main { display: flex; gap: 20px; margin-top: 200px; }
        article { flex: 0 0 560px; height: 1600px; background: #fafafa; }
        #ingredients { flex: 0 0 300px; height: 200px; background: #eee; }
        @media (max-width: 800px) { main { display: block; } article { width: auto; } #ingredients { width: 180px; height: 120px; } }
        </style></head><body><main><article><h1>Supper</h1></article><aside id="ingredients"><h2>Ingredients</h2></aside></main><footer style="height: 1000px"></footer></body></html>
        """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("responsive.html")
        try page.write(to: file, atomically: true, encoding: .utf8)
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let viewport = CGSize(width: 1200, height: 800)
                let size = CGSize(width: 300, height: 200)
                let section = MiniSection(selector: "#ingredients", size: size, viewport: viewport)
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
                let expectedScale = CGFloat(MiniSection.openingScale(for: size, on: mini.window?.screen?.visibleFrame.size))
                #expect(abs(expectedScale - 1.2) < 0.001)
                #expect(abs(crop.scale - expectedScale) < 0.001)
                // The capped render frame covers the element rather than the whole captured layout at the
                // presentation scale; pageZoom is the render scale and magnification compensates, keeping the CSS
                // layout viewport 1200 wide.
                let render = MiniSection.renderScale(for: size, layout: viewport, presentationScale: expectedScale)
                let frameSize = MiniSection.renderedFrameSize(layout: viewport, renderScale: render)
                #expect(abs(webView.magnification - expectedScale / render) < 0.002)
                #expect(abs(webView.pageZoom - render) < 0.001)
                #expect(abs(webView.frame.width - frameSize.width) < 0.5 && abs(webView.frame.height - frameSize.height) < 0.5)
                #expect(webView.frame.width < viewport.width * expectedScale - 100)
                #expect(try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double == Double(viewport.width))
                let layoutBefore = try await webView.evaluateJavaScript("""
                (() => {
                  const main = document.querySelector('main'), a = document.querySelector('article'), i = document.getElementById('ingredients');
                  return [getComputedStyle(main).display, a.offsetTop, i.offsetTop, a.offsetWidth, i.offsetWidth, i.offsetHeight];
                })()
                """) as? [Any] ?? []
                #expect(layoutBefore.first as? String == "flex")
                #expect((layoutBefore[1] as? NSNumber)?.doubleValue == (layoutBefore[2] as? NSNumber)?.doubleValue)
                #expect((layoutBefore[4] as? NSNumber)?.doubleValue == 300 && (layoutBefore[5] as? NSNumber)?.doubleValue == 200)
                let shown = try await rect(of: "#ingredients", in: webView)
                #expect(abs(shown.minY) < 2, "the box's top is at the view's top, not \(shown.minY), magnification \(webView.magnification)")
                #expect(abs(crop.element.minX - shown.minX) < 1 && abs(crop.element.minY - shown.minY) < 1)
                expectCardKeepsAspect(mini, of: size)
                expectSectionFillsRoom(mini)
                #expect(abs(webView.pageZoom - render) < 0.001)
                // Make the Mini window wider still: the layout box and media query stay at the source viewport,
                // while the render frame and pageZoom follow the new linear scale, covering the element at the new
                // size.
                let window = try #require(mini.window)
                let frame = window.frame
                let locked = mini.windowWillResize(window, to: NSSize(width: frame.width + 160, height: frame.height + 40))
                window.setFrame(NSRect(origin: frame.origin, size: locked), display: true)
                let resizedScale = CGFloat(MiniSection.magnification(for: size, in: CGSize(width: locked.width, height: locked.height - Tokens.Metric.miniStripHeight)))
                let resizedRender = MiniSection.renderScale(for: size, layout: viewport, presentationScale: resizedScale)
                #expect(try await waitUntil { abs((card.sectionCrop?.scale ?? 0) - resizedScale) < 0.02 })
                #expect(try await waitUntil {
                    abs(webView.pageZoom - resizedRender) < 0.02
                        && abs(webView.magnification - resizedScale / resizedRender) < 0.002
                })
                try await Task.sleep(for: .milliseconds(250))
                let layoutAfter = try await webView.evaluateJavaScript("""
                (() => {
                  const main = document.querySelector('main'), a = document.querySelector('article'), i = document.getElementById('ingredients');
                  return [getComputedStyle(main).display, a.offsetTop, i.offsetTop, a.offsetWidth, i.offsetWidth, i.offsetHeight];
                })()
                """) as? [Any] ?? []
                #expect(layoutAfter.first as? String == "flex")
                #expect((layoutAfter[4] as? NSNumber)?.doubleValue == 300 && (layoutAfter[5] as? NSNumber)?.doubleValue == 200)
                #expect(try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double == Double(viewport.width))
                expectCardKeepsAspect(mini, of: size)
                expectSectionFillsRoom(mini)
            }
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
            let section = MiniSection(selector: "#gone", size: CGSize(width: 300, height: 200), viewport: CGSize(width: 1024, height: 768))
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
            #expect(mini.root.card.sectionLayoutSize == nil)
            #expect(abs((mini.tab.webView?.magnification ?? 0) - 1) < 0.001)
            let visible = try await mini.tab.webView?.evaluateJavaScript("getComputedStyle(document.querySelector('header')).visibility") as? String
            #expect(visible == "visible")
            let toasts = mini.overlay.subviews.compactMap { $0 as? ToastView }
            #expect(toasts.contains { $0.label.stringValue == MiniWindowController.sectionNotFound })
        }
    }

    /// A reload keeps the section, its fixed layout and its isolation; going to another page ends it, removes the
    /// isolation and leaves the whole page at its own size.
    @Test func aSectionSurvivesAReloadAndEndsOnAnotherPage() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("recipe.html"), second = folder.appendingPathComponent("elsewhere.html")
        try Self.sectionPage.write(to: first, atomically: true, encoding: .utf8)
        try "<!doctype html><html><body><header id=\"header\">Elsewhere</header><p>Elsewhere</p></body></html>".write(to: second, atomically: true, encoding: .utf8)
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let viewport = CGSize(width: 1280, height: 800)
                let section = MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400), viewport: viewport)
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
                    guard let crop = card.sectionCrop else { return false }
                    let frame = MiniSection.renderedFrameSize(layout: viewport, renderScale: crop.renderScale)
                    return !mini.tab.isLoading && mini.sectionHasLoaded
                        && abs(shown.minX - crop.element.minX) < 2 && abs(shown.minY) < 2
                        && abs(webView.frame.width - frame.width) < 0.8
                        && abs(webView.frame.height - frame.height) < 0.8
                }
                try await Task.sleep(for: .milliseconds(100))
                #expect(reloaded)
                #expect(mini.section == section)
                #expect(mini.debugState["sectionButton"] as? Bool == true)
                #expect(mini.debugState["sectionCropped"] as? Bool == true)
                #expect(abs(webView.magnification - firstCrop.scale / firstCrop.renderScale) < 0.002)
                #expect(abs(webView.pageZoom - firstCrop.renderScale) < 0.01)
                #expect(abs((card.sectionCrop?.scale ?? 0) - (firstCrop.scale)) < 0.02)
                expectSectionFillsRoom(mini)
                #expect(try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double == Double(viewport.width))
                let reloadedIsolation = try await webView.evaluateJavaScript("""
                (() => [getComputedStyle(document.querySelector('#ingredients')).visibility,
                        getComputedStyle(document.querySelector('header')).visibility,
                        document.getElementById('zigzag-section-isolation') !== null])()
                """) as? [Any] ?? []
                #expect(reloadedIsolation.first as? String == "visible")
                #expect(reloadedIsolation[1] as? String == "hidden")
                #expect(reloadedIsolation.last as? Bool == true)
                mini.tab.load(second)
                for _ in 0..<300 where mini.section != nil || mini.tab.isLoading || mini.tab.url != second {
                    try await Task.sleep(for: .milliseconds(20))
                }
                #expect(mini.section == nil)
                #expect(mini.debugState["sectionButton"] as? Bool == false)
                #expect(mini.debugState["sectionCropped"] as? Bool == false)
                #expect(card.sectionCrop == nil)
                #expect(card.sectionLayoutSize == nil)
                #expect(card.debugSectionClipHidden)
                #expect(!card.debugSectionHolderInClip)
                #expect(abs(webView.magnification - 1) < 0.001)
                let restored = try await webView.evaluateJavaScript("""
                (() => document.getElementById('zigzag-section-isolation') === null
                     && document.querySelectorAll('[data-zzs]').length === 0)()
                """) as? Bool
                #expect(restored == true)
            }
        }
    }

    /// A tall element is aspect-fitted into the room rather than becoming a crop scroller: the element always fills
    /// the card at the capped render frame, the CSS layout stays fixed, and wheel/key events with no inner scroller
    /// neither move the document nor scroll any crop.
    @Test func aTallSectionIsAspectFittedWithoutACropScroller() async throws {
        let page = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        html, body { margin: 0; background: #00f; }
        #section { width: 300px; height: 1200px; background: #f00; }
        #section .mark { width: 300px; height: 100px; margin-top: 1100px; background: #0f0; }
        </style></head><body><div id="section"><div class="mark"></div></div></body></html>
        """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("tallscroller.html")
        try page.write(to: file, atomically: true, encoding: .utf8)
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let size = CGSize(width: 300, height: 1200)
                let viewport = CGSize(width: 800, height: 600)
                let section = MiniSection(selector: "#section", size: size, viewport: viewport)
                let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
                defer {
                    if let window = mini.window { KeepOnTop.set(false, for: window) }
                    mini.window?.close()
                }
                try await waitForSection(mini)
                let window = try #require(mini.window)
                let webView = try #require(mini.tab.webView as? BrowserWebView)
                let card = mini.root.card
                let screen = try #require(window.screen).visibleFrame.size
                let expectedScale = min(720, screen.height - Tokens.Metric.miniStripHeight) / size.height
                let opening = MiniSection.opening(for: size, on: screen)
                #expect(abs(opening.scale - expectedScale) < 0.001, "opening scale \(opening.scale)")
                #expect(abs(window.frame.width - opening.size.width) <= 1)
                #expect(abs(window.frame.height - opening.size.height) <= 1)
                let initial = try #require(expectSectionFillsRoom(mini))
                let scale = initial.scale
                #expect(abs(scale - expectedScale) < 0.001, "scale \(scale)")
                #expect(abs(initial.element.width * scale - card.bounds.width) < 0.8)
                #expect(abs(initial.element.height * scale - card.bounds.height) < 0.8)
                expectCardKeepsAspect(mini, of: size)
                #expect(card.debugSectionLayoutSize == viewport)
                let render = MiniSection.renderScale(for: size, layout: viewport, presentationScale: scale)
                #expect(abs(webView.pageZoom - render) < 0.002)
                #expect(abs(webView.magnification - scale / render) < 0.002)
                #expect(try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double == Double(viewport.width))
                let layout = try await webView.evaluateJavaScript("""
                (() => { const s = document.getElementById('section'); return [s.offsetWidth, s.offsetHeight]; })()
                """) as? [Double] ?? []
                #expect(layout == [300, 1200])
                let initialHolder = card.debugSectionHolderFrame
                let point = card.convert(NSPoint(x: card.bounds.midX, y: card.bounds.midY), to: nil)
                @MainActor func send(_ dy: Int32, _ dx: Int32 = 0) throws {
                    webView.scrollWheel(with: try wheelEvent(dx: dx, dy: dy, at: point, in: window))
                }
                let pageY = try await scrollY(of: webView)
                // Wheel down has no inner scroller to consume it and no crop scroller: the document stays put and the
                // fixed element does not move or scale.
                for _ in 0..<4 { try send(-90) }
                try await Task.sleep(for: .milliseconds(200))
                #expect(abs((try await scrollY(of: webView)) - pageY) < 2, "the page moved under the section")
                #expect(abs(card.debugSectionHolderFrame.minY - initialHolder.minY) < 0.8)
                #expect(abs((card.sectionCrop?.scale ?? 0) - scale) < 0.001)
                #expect(abs((card.sectionCrop?.element.height ?? 0) - 1200) < 1)
                // Arrow/End/Home keys are prevented too: no crop scroller, no document scroll.
                let keys = try await webView.runOwnScript("""
                (() => {
                  const prevented = [];
                  for (const key of ['ArrowDown', 'End', 'PageDown', 'ArrowUp', 'Home']) {
                    const event = new KeyboardEvent('keydown', { key: key, bubbles: true, cancelable: true });
                    window.dispatchEvent(event);
                    prevented.push(event.defaultPrevented);
                  }
                  return JSON.stringify([prevented, window.scrollY]);
                })()
                """) as? String ?? ""
                #expect(keys.contains("true"))
                #expect(abs((try await scrollY(of: webView)) - pageY) < 2, "keys moved the page under the section")
                #expect(abs((card.sectionCrop?.scale ?? 0) - scale) < 0.001)
                expectSectionFillsRoom(mini)
                #expect(abs(webView.pageZoom - render) < 0.002)
                #expect(try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double == Double(viewport.width))
                let layoutAfter = try await webView.evaluateJavaScript("""
                (() => { const s = document.getElementById('section'); return [s.offsetWidth, s.offsetHeight]; })()
                """) as? [Double] ?? []
                #expect(layoutAfter == [300, 1200])
            }
        }
    }

    /// A wide element is aspect-fitted too: no horizontal crop scroller, the fixed layout expands just to cover its
    /// width, the capped render frame covers the element, and wheel/key gestures neither move the document nor change
    /// the holder.
    @Test func aWideSectionIsAspectFittedWithoutACropScroller() async throws {
        let page = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        html, body { margin: 0; background: #00f; }
        #section { width: 1200px; height: 300px; background: #f00; }
        #section .mark { width: 100px; height: 300px; margin-left: 1100px; background: #0f0; }
        </style></head><body><div id="section"><div class="mark"></div></div></body></html>
        """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("widescroller.html")
        try page.write(to: file, atomically: true, encoding: .utf8)
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let size = CGSize(width: 1200, height: 300)
                let viewport = CGSize(width: 800, height: 600)
                let section = MiniSection(selector: "#section", size: size, viewport: viewport)
                let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
                defer {
                    if let window = mini.window { KeepOnTop.set(false, for: window) }
                    mini.window?.close()
                }
                try await waitForSection(mini)
                let window = try #require(mini.window)
                let webView = try #require(mini.tab.webView as? BrowserWebView)
                let card = mini.root.card
                let screen = try #require(window.screen).visibleFrame.size
                let expectedScale = min(900, screen.width) / size.width
                let opening = MiniSection.opening(for: size, on: screen)
                #expect(abs(opening.scale - expectedScale) < 0.001, "opening scale \(opening.scale)")
                #expect(abs(window.frame.width - opening.size.width) <= 1)
                #expect(abs(window.frame.height - opening.size.height) <= 1)
                let initial = try #require(expectSectionFillsRoom(mini))
                #expect(abs(initial.scale - expectedScale) < 0.001)
                #expect(abs(initial.element.width * initial.scale - card.bounds.width) < 0.8)
                #expect(abs(initial.element.height * initial.scale - card.bounds.height) < 0.8)
                expectCardKeepsAspect(mini, of: size)
                #expect(card.debugSectionLayoutSize == CGSize(width: 1200, height: 600))
                let wideFrame = MiniSection.renderedFrameSize(layout: CGSize(width: 1200, height: 600),
                                                             renderScale: initial.renderScale)
                #expect(abs(webView.frame.width - wideFrame.width) < 0.8)
                #expect(abs(webView.pageZoom - initial.renderScale) < 0.002)
                #expect(abs(webView.magnification - 1) < 0.001)
                let wideWidth = try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double
                #expect(wideWidth == 1200,
                        "clientWidth \(String(describing: wideWidth)) wanted 1200; frame \(webView.frame), pageZoom \(webView.pageZoom), magnification \(webView.magnification)")
                let layout = try await webView.evaluateJavaScript("""
                (() => { const s = document.getElementById('section'); return [s.offsetWidth, s.offsetHeight]; })()
                """) as? [Double] ?? []
                #expect(layout == [1200, 300])
                let initialHolder = card.debugSectionHolderFrame
                let point = card.convert(NSPoint(x: card.bounds.midX, y: card.bounds.midY), to: nil)
                @MainActor func send(_ dy: Int32, _ dx: Int32 = 0) throws {
                    webView.scrollWheel(with: try wheelEvent(dx: dx, dy: dy, at: point, in: window))
                }
                let pageX = try await webView.evaluateJavaScript("window.scrollX") as? Double ?? -1
                for _ in 0..<4 { try send(0, -90) }
                try await Task.sleep(for: .milliseconds(200))
                #expect(abs((try await webView.evaluateJavaScript("window.scrollX") as? Double ?? -1) - pageX) <= 1)
                #expect(abs(card.debugSectionHolderFrame.minX - initialHolder.minX) < 0.8)
                let keys = try await webView.runOwnScript("""
                (() => {
                  const prevented = [];
                  for (const key of ['ArrowRight', 'ArrowLeft']) {
                    const event = new KeyboardEvent('keydown', { key: key, bubbles: true, cancelable: true });
                    window.dispatchEvent(event);
                    prevented.push(event.defaultPrevented);
                  }
                  return JSON.stringify([prevented, window.scrollX]);
                })()
                """) as? String ?? ""
                #expect(keys.contains("true"))
                #expect(abs((try await webView.evaluateJavaScript("window.scrollX") as? Double ?? -1) - pageX) <= 1)
                expectSectionFillsRoom(mini)
                #expect(try await webView.evaluateJavaScript("document.documentElement.clientWidth") as? Double == 1200)
            }
        }
    }

    /// Wheel/gesture scrolling is owned by the section: an inner scroller scrolls inside the fixed element, the
    /// document never moves out from under it, its edges stop instead of chaining to the page, and resizing after
    /// the user scrolled still reframes without stopping following.
    @Test func aSectionLocksTheDocumentWhileAnInnerScrollerStillScrolls() async throws {
        let page = """
        <!doctype html><html><head><meta charset="utf-8"><style>
        html, body { margin: 0; }
        #spacer { height: 500px; }
        #panel { width: 360px; height: 260px; overflow: auto; background: #eee; box-sizing: border-box; }
        #panel .inside { width: 800px; height: 1200px; background: #cfe; }
        footer { height: 2000px; }
        </style></head><body><div id="spacer"></div><div id="panel"><div class="inside">Inside</div></div><footer></footer></body></html>
        """
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("scroller.html")
        try page.write(to: file, atomically: true, encoding: .utf8)
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let size = CGSize(width: 360, height: 260)
                let section = MiniSection(selector: "#panel", size: size, viewport: CGSize(width: 800, height: 600))
                let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
                defer {
                    if let window = mini.window { KeepOnTop.set(false, for: window) }
                    mini.window?.close()
                }
                try await waitForSection(mini)
                let window = try #require(mini.window)
                let webView = try #require(mini.tab.webView as? BrowserWebView)
                let card = mini.root.card
                let point = card.convert(NSPoint(x: card.bounds.midX, y: card.bounds.midY), to: nil)
                @MainActor func send(_ dy: Int32, _ dx: Int32 = 0) throws {
                    webView.scrollWheel(with: try wheelEvent(dx: dx, dy: dy, at: point, in: window))
                }
                let startY = try await scrollY(of: webView)
                #expect(abs(startY - 500) < 5, "initial page scroll \(startY)")
                #expect(try await webView.evaluateJavaScript("document.querySelector('#panel').scrollTop") as? Double == 0)
                // Wheel down over the panel scrolls the panel, not the document.
                // Give WebKit a turn between deltas, as it gets during a wheel gesture.
                let deadline = ContinuousClock.now + .milliseconds(400)
                for _ in 0..<8 {
                    try send(-60)
                    try await Task.sleep(for: .milliseconds(16))
                }
                try await Task.sleep(until: deadline, clock: .continuous)
                let inner = try await webView.evaluateJavaScript("document.querySelector('#panel').scrollTop") as? Double ?? 0
                #expect(inner > 100, "the inner scroller should have scrolled, got \(inner)")
                #expect(abs((try await scrollY(of: webView)) - startY) < 2, "the document moved under the section")
                expectSectionFillsRoom(mini)
                // Scrolling further at the end stops at the edge; it never chains to the page.
                for _ in 0..<40 { try send(-200) }
                try await Task.sleep(for: .milliseconds(400))
                let atEnd = try await webView.evaluateJavaScript("document.querySelector('#panel').scrollTop") as? Double ?? 0
                #expect(atEnd > 800)
                #expect(abs((try await scrollY(of: webView)) - startY) < 2, "scrolling past the inner end moved the page")
                // Back to the top and scroll up past the start: the document stays put too.
                _ = try await webView.evaluateJavaScript("document.querySelector('#panel').scrollTop = 0")
                for _ in 0..<6 { try send(60) }
                try await Task.sleep(for: .milliseconds(400))
                let top = try await webView.evaluateJavaScript("document.querySelector('#panel').scrollTop") as? Double ?? -1
                #expect(top == 0)
                #expect(abs((try await scrollY(of: webView)) - startY) < 2, "scrolling past the inner start moved the page")
                // Keyboard scrolling routes into the panel instead of moving the document.
                let key = try await webView.runOwnScript("""
                (() => {
                  const panel = document.querySelector('#panel');
                  const event = new KeyboardEvent('keydown', { key: 'ArrowDown', bubbles: true, cancelable: true });
                  window.dispatchEvent(event);
                  return [event.defaultPrevented, panel.scrollTop, window.scrollY];
                })()
                """) as? [Any] ?? []
                #expect(key.first as? Bool == true)
                #expect((key[1] as? NSNumber)?.doubleValue ?? 0 > 0)
                #expect(abs(((key[2] as? NSNumber)?.doubleValue ?? 0) - startY) < 2)
                // A user scroll is not "stop following": resizing still reframes the fixed box while the inner
                // scroller keeps where the user put it.
                let kept = try await webView.evaluateJavaScript("document.querySelector('#panel').scrollTop") as? Double ?? 0
                let frame = window.frame
                let locked = mini.windowWillResize(window, to: NSSize(width: frame.width + 100, height: frame.height + 80))
                window.setFrame(NSRect(origin: frame.origin, size: locked), display: true)
                let newFit = CGFloat(MiniSection.magnification(for: size, in: CGSize(width: locked.width, height: locked.height - Tokens.Metric.miniStripHeight)))
                let layoutSize = card.debugSectionLayoutSize
                let newRender = MiniSection.renderScale(for: size, layout: layoutSize, presentationScale: newFit)
                #expect(try await waitUntil {
                    abs(webView.magnification - newFit / newRender) < 0.002 && abs(webView.pageZoom - newRender) < 0.02
                        && abs((card.sectionCrop?.scale ?? 0) - newFit) < 0.02
                })
                expectSectionFillsRoom(mini)
                expectCardKeepsAspect(mini, of: size)
                let afterResize = try await webView.evaluateJavaScript("document.querySelector('#panel').scrollTop") as? Double ?? 0
                #expect(abs(afterResize - kept) < 2)
                #expect(abs((try await scrollY(of: webView)) - startY) < 2)
            }
        }
    }

    /// The document's own scrollbars are hidden and programmatic page scrolling is re-pinned so the element stays
    /// fixed in the section's room.
    @Test func theDocumentScrollbarIsHiddenAndProgrammaticScrollIsRepinned() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let section = MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400),
                                          viewport: CGSize(width: 1280, height: 800))
                let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
                defer {
                    if let window = mini.window { KeepOnTop.set(false, for: window) }
                    mini.window?.close()
                }
                try await waitForSection(mini)
                let webView = try #require(mini.tab.webView)
                let card = mini.root.card
                let scrollbar = try await webView.evaluateJavaScript("""
                (() => {
                  const style = document.getElementById('zigzag-section-isolation');
                  const text = style ? style.textContent : '';
                  return [getComputedStyle(document.documentElement).scrollbarWidth,
                          text.includes('scrollbar-width: none'), text.includes('::-webkit-scrollbar')];
                })()
                """) as? [Any] ?? []
                #expect(scrollbar.first as? String == "none" || (scrollbar[1] as? Bool == true))
                #expect(scrollbar.last as? Bool == true)
                let startY = try await scrollY(of: webView)
                #expect(abs(startY - 280) < 5, "initial scroll \(startY)")
                // The page scrolls itself away; the guard re-pins it so the picked element stays in the room.
                _ = try await webView.evaluateJavaScript("window.scrollTo(0, 1000)")
                let repinned = try await waitUntil {
                    let y = try await self.scrollY(of: webView)
                    let shown = try await self.rect(of: "#ingredients", in: webView)
                    return abs(y - startY) < 5 && abs(shown.minY) < 2
                }
                #expect(repinned)
                expectSectionFillsRoom(mini)
                #expect(card.sectionCrop != nil)
            }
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
                    let section = MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400),
                                              viewport: CGSize(width: 1280, height: 800))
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
                    let expected = MiniSection.windowSize(for: section.size, on: window.screen?.visibleFrame.size,
                                                          overlaysChrome: hidesToolbar)
                    #expect(abs(window.frame.width - expected.width) <= 1, "width \(window.frame.width), wanted \(expected.width)")
                    #expect(abs(window.frame.height - expected.height) <= 1, "height \(window.frame.height), wanted \(expected.height)")
                    expectCardKeepsAspect(mini, of: section.size)
                    if hidesToolbar {
                        #expect(mini.root.card.frame == mini.root.bounds)
                        mini.debugPointerMoved(NSPoint(x: 4, y: 1))
                        #expect(try await waitUntil { mini.root.chromeRevealed })
                    }
                }
            }
        }
    }

    /// A picked section opens as a Mini window with Keep on Top, never in the page.
    @Test func aPickedSectionOpensAMiniWindowOnTop() async throws {
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { browser, source in
                let section = MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400),
                                          viewport: CGSize(width: 1280, height: 800))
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

    /// A section Mini's shape belongs to the section, not to the remembered ordinary Mini size.
    @Test func resizingASectionMiniDoesNotRememberItsShapeForTheNextMini() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("recipe.html")
        try Self.sectionPage.write(to: file, atomically: true, encoding: .utf8)
        let key = "MiniWindowSize"
        let old = UserDefaults.standard.string(forKey: key)
        defer {
            if let old { UserDefaults.standard.set(old, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
        }
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let section = MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400),
                                          viewport: CGSize(width: 1280, height: 800))
                let mini = MiniWindowController.open(section: section, from: file, in: controller, opener: source)
                defer {
                    if let window = mini.window { KeepOnTop.set(false, for: window) }
                    mini.window?.close()
                }
                try await waitForSection(mini)
                let window = try #require(mini.window)
                UserDefaults.standard.set(NSStringFromSize(NSSize(width: 777, height: 555)), forKey: key)
                let frame = window.frame
                window.setFrame(NSRect(x: frame.origin.x, y: frame.origin.y, width: frame.width + 40, height: frame.height + 30),
                                display: false)
                mini.windowDidEndLiveResize(Notification(name: NSWindow.didEndLiveResizeNotification, object: window))
                #expect(UserDefaults.standard.string(forKey: key) == NSStringFromSize(NSSize(width: 777, height: 555)))
            }
        }
    }

    /// Leaving a section for another page that has an anchor keeps the browser's anchor scroll instead of forcing
    /// the restored whole page back to the top.
    @Test func navigatingToAnAnchorDoesNotScrollTheRestoredPageToTheTop() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = folder.appendingPathComponent("recipe.html"), second = folder.appendingPathComponent("elsewhere.html")
        try Self.sectionPage.write(to: first, atomically: true, encoding: .utf8)
        try """
        <!doctype html><html><head><meta charset="utf-8"><style>html, body { margin: 0; }</style></head>
        <body><div style="height: 1400px"></div><main id="target"><h1>Target</h1><p>Here.</p></main>
        <div style="height: 600px"></div></body></html>
        """.write(to: second, atomically: true, encoding: .utf8)
        let anchor = try #require(URL(string: second.absoluteString + "#target"))
        try await withMiniDefaults(autohide: false) { _ in
            try await inWindow { controller, source in
                let section = MiniSection(selector: "#ingredients", size: CGSize(width: 600, height: 400),
                                          viewport: CGSize(width: 1280, height: 800))
                let mini = MiniWindowController.open(section: section, from: first, in: controller, opener: source)
                defer {
                    if let window = mini.window { KeepOnTop.set(false, for: window) }
                    mini.window?.close()
                }
                try await waitForSection(mini)
                let webView = try #require(mini.tab.webView)
                mini.tab.load(anchor)
                for _ in 0..<300 where mini.section != nil || mini.tab.isLoading || mini.tab.url != anchor {
                    try await Task.sleep(for: .milliseconds(20))
                }
                try await Task.sleep(for: .milliseconds(250))
                #expect(mini.section == nil)
                let scrolled = try await webView.evaluateJavaScript("window.scrollY") as? Double ?? 0
                #expect(scrolled > 500, "anchor scroll was undone: scrollY \(scrolled)")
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
