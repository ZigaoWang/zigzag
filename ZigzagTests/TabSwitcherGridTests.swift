import AppKit
import Testing
@testable import Zigzag

@MainActor
struct TabSwitcherGridTests {
    private let wide = NSSize(width: 2000, height: 1200)

    @Test func fewCardsSitInOneRowAtFullSize() {
        let grid = TabSwitcher.grid(count: 4, room: wide, aspect: 0.6, chrome: 40, gap: 8)
        #expect(grid.columns == 4)
        #expect(grid.width == Tokens.Metric.switcherThumbWidth)
    }

    @Test func manyCardsGoIntoBalancedRowsInsteadOfShrinking() {
        let grid = TabSwitcher.grid(count: 9, room: NSSize(width: 1000, height: 1200), aspect: 0.6, chrome: 40, gap: 8)
        // Five fit across at the least width: nine make rows of five and four, never nine slivers.
        #expect(grid.columns == 5)
        #expect(grid.width >= Tokens.Metric.switcherThumbMinWidth)
    }

    @Test func rowsTooTallForTheWindowMakeCardsSmaller() {
        let grid = TabSwitcher.grid(count: 9, room: NSSize(width: 600, height: 300), aspect: 0.6, chrome: 40, gap: 8)
        let rows = (9 + grid.columns - 1) / grid.columns
        #expect(CGFloat(rows) * (grid.width * 0.6 + 40) + CGFloat(rows - 1) * 8 <= 300 + 1 || grid.width == Tokens.Metric.switcherThumbMinWidth * 0.6)
    }

    @Test func cardsMadeSmallerForHeightNeverGrowPastTheRoom() {
        let grid = TabSwitcher.grid(count: 9, room: NSSize(width: 100, height: 200), aspect: 0.6, chrome: 40, gap: 8)
        #expect(grid.width <= 100)
    }

    /// The panel the cards make, as `show` lays it out.
    private func panel(_ count: Int, on page: NSRect) -> NSSize {
        let pad: CGFloat = 4, gap: CGFloat = 8
        let grid = TabSwitcher.grid(count: count, room: TabSwitcher.room(on: page, pad: pad), aspect: 0.6, chrome: 40, gap: gap)
        let across = CGFloat(min(count, grid.columns)), rows = CGFloat((count + grid.columns - 1) / grid.columns)
        return NSSize(width: pad * 2 + across * grid.width + (across - 1) * gap, height: pad * 2 + rows * (grid.width * 0.6 + 40) + (rows - 1) * gap)
    }

    @Test func manyTabsStayOnThePageBesideTheSidebar() {
        let window = NSRect(x: 0, y: 0, width: 1100, height: 760)
        let page = NSRect(x: 240, y: 6, width: 854, height: 748)
        for count in 2...9 {
            let frame = TabSwitcher.panelFrame(size: panel(count, on: page), page: page, window: window)
            #expect(frame.minX >= page.minX, "\(count) tabs")
            #expect(frame.maxX <= page.maxX, "\(count) tabs")
            #expect(abs(frame.midX - page.midX) <= 1, "\(count) tabs")
            #expect(abs(frame.midY - page.midY) <= 1, "\(count) tabs")
        }
    }

    @Test func withTheSidebarHiddenItCentersOnTheWindow() {
        let window = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let page = window.insetBy(dx: 6, dy: 6)
        let frame = TabSwitcher.panelFrame(size: panel(9, on: page), page: page, window: window)
        #expect(abs(frame.midX - window.midX) <= 1)
    }

    @Test func aPanelTooBigForThePageStaysInsideTheWindow() {
        let window = NSRect(x: 0, y: 0, width: 560, height: 400)
        let page = NSRect(x: 240, y: 6, width: 314, height: 388)
        let frame = TabSwitcher.panelFrame(size: NSSize(width: 400, height: 300), page: page, window: window)
        #expect(frame.minX >= window.minX && frame.maxX <= window.maxX)
        #expect(frame.minY >= window.minY && frame.maxY <= window.maxY)
    }

    @Test func aCardHeldByTheSecondPageDrawsEachPageInItsPlace() {
        // A pinned page on the left of a split isn't a tab, so Show All Tabs gives the card to the tab on the right:
        // the card draws its own page first, so the shape's regions follow, the tab's on the right still.
        let pair = TileShape(regions: [.left, .right], column: 0.4)
        let held = DeskController.shape(pair, first: 1)
        #expect(held.regions == [.right, .left] && held.column == 0.4)
        #expect(DeskController.shape(pair, first: 0) == pair)
        let three = TileShape(regions: [.left, .topRight, .bottomRight])
        #expect(DeskController.shape(three, first: 2).regions == [.bottomRight, .left, .topRight])
        #expect(DeskController.shape(three, first: 5) == three)
    }

    @Test func escAndReturnBelongToTheSwitcherWhileItsUp() {
        // With or without Control held, Esc closes the switcher and Return switches; neither reaches Reader.
        for held in [true, false] {
            #expect(TabSwitcher.ending(keyCode: 53, controlHeld: held) == .cancel)
            #expect(TabSwitcher.ending(keyCode: 36, controlHeld: held) == .commit)
            #expect(TabSwitcher.ending(keyCode: 76, controlHeld: held) == .commit)
        }
        // Arrows and Tab step while Control is held; any other key after release ends it and passes to the page.
        #expect(TabSwitcher.ending(keyCode: 124, controlHeld: true) == nil)
        #expect(TabSwitcher.ending(keyCode: 48, controlHeld: true) == nil)
        #expect(TabSwitcher.ending(keyCode: 0, controlHeld: false) == .letGo)
    }

    /// A page's picture: a light page with a few lines of gray, so it isn't taken for a blank one.
    static func page(_ size: NSSize, hue: CGFloat) -> NSImage {
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor(calibratedHue: hue, saturation: 0.08, brightness: 0.98, alpha: 1).setFill()
        NSRect(origin: .zero, size: size).fill()
        NSColor(white: 0.55, alpha: 1).setFill()
        for row in 0..<12 { NSRect(x: 40, y: size.height - 80 - CGFloat(row) * 36, width: size.width * (row % 3 == 0 ? 0.5 : 0.75), height: 12).fill() }
        image.unlockFocus()
        return image
    }

    /// Opening the tab overview with 30 tabs, six of them in three splits: how long `show` holds the main thread,
    /// first and then warm, logged as "overview open". Well under a frame's worth of the budget either way.
    @Test func theOverviewOpensQuicklyWithThirtyTabs() async throws {
        let space = Library.shared.addSpace(name: "Many", color: .sky)
        defer { Library.shared.removeSpace(space.id) }
        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        let tabs = (0..<30).map { Tab(url: URL(string: "https://page-\($0).invalid/docs"), title: "Page \($0)", spaceID: space.id) }
        manager.adopt(tabs, in: space.id)
        for i in stride(from: 0, to: 6, by: 2) { manager.makeSplit(tabs[i], with: tabs[i + 1], vertical: i == 2) }
        manager.select(tabs[29])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let size = controller.root.cardFrame.size
        for (i, tab) in tabs.enumerated() { tab.debugUseSnapshot(Self.page(size, hue: CGFloat(i) / 30)) }
        var runs: [Double] = []
        var strips: [Double] = []
        for _ in 0..<7 {
            let start = CACurrentMediaTime()
            controller.desk.show()
            runs.append((CACurrentMediaTime() - start) * 1000)
            try await Task.sleep(for: .milliseconds(700))
            strips.append(controller.desk.debugStripsTime)
            controller.desk.hide(openingTab: nil)
            try await Task.sleep(for: .milliseconds(500))
        }
        let warm = runs.dropFirst().sorted()
        let median = warm[warm.count / 2]
        print(String(format: "overview open: first %.1f ms, warm median %.1f ms, warm %@; strips drawn after the first frame %.1f ms the first time", runs[0], median,
                     warm.map { String(format: "%.1f", $0) }.joined(separator: " "), strips[0]))
        #expect(median < 100, "warm open \(median) ms")
    }

    /// Closed, the overview gives its pictures back when memory is short, and has them again on the next open; open, it
    /// keeps them.
    /// Reduce Motion skips the zoom that prepares these copies.
    @Test(.animationsOn) func theOverviewsPicturesGoWhenMemoryIsShortWhileItsClosed() async throws {
        let space = Library.shared.addSpace(name: "Short", color: .sky)
        defer { Library.shared.removeSpace(space.id) }
        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        let tabs = (0..<4).map { Tab(url: URL(string: "https://short-\($0).invalid/docs"), title: "Page \($0)", spaceID: space.id) }
        manager.adopt(tabs, in: space.id)
        manager.select(tabs[3])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let size = controller.root.cardFrame.size
        for (i, tab) in tabs.enumerated() { tab.debugUseSnapshot(Self.page(size, hue: CGFloat(i) / 4)) }
        func ready() -> Int { tabs.filter { $0.snapshot.map { ReadyPictures.isReady($0, for: .card) } == true }.count }
        controller.desk.show()
        #expect(await until { ready() == 4 })
        controller.desk.letPicturesGo()
        #expect(ready() == 4)
        controller.desk.hide(openingTab: nil)
        #expect(await until { controller.desk.debugIsPutAway })
        controller.desk.letPicturesGo()
        #expect(ready() == 0)
        controller.desk.show()
        #expect(await until { ready() == 4 && controller.desk.debugPictured == 4 })
        controller.desk.hide(openingTab: nil)
    }

    /// A page that comes to the front with the overview up isn't left under it: a link from another app, to a new tab or
    /// one that's open. A link opened behind leaves the overview be.
    @Test func aPageComingForwardClosesTheOverview() {
        let space = Library.shared.addSpace(name: "Forward", color: .sky)
        defer { Library.shared.removeSpace(space.id) }
        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        let tabs = (0..<3).map { Tab(url: URL(string: "https://forward-\($0).invalid/docs"), title: "Page \($0)", spaceID: space.id) }
        manager.adopt(tabs, in: space.id)
        manager.select(tabs[2])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        controller.desk.show()
        controller.open(URL(string: "https://behind.invalid/")!, disposition: .backgroundTab)
        #expect(controller.desk.isVisible && manager.selectedTab === tabs[2])
        controller.open(URL(string: "https://forward-0.invalid/docs")!)
        #expect(!controller.desk.isVisible && manager.selectedTab === tabs[0])
        controller.desk.show()
        controller.open(URL(string: "https://new.invalid/")!)
        #expect(!controller.desk.isVisible && manager.selectedTab?.url?.host() == "new.invalid")
    }

    private func until(_ seconds: Double = 10, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<Int(seconds / 0.02) {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    /// The overview open and at rest over three tabs in a space of their own, its window acting as the key one.
    private func inOverview(reader: Bool = false, form: BrowserRootView.SidebarForm? = nil, _ body: (BrowserWindowController, BrowserWindow, [Tab]) async throws -> Void) async throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("overview-\(UUID().uuidString).html")
        try "<title>Page</title><p>page".write(to: file, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: file) }
        let space = Library.shared.addSpace(name: "Overview", color: .sky)
        defer { Library.shared.removeSpace(space.id) }
        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        let tabs = (0..<3).map { Tab(url: file, title: "Page \($0)", spaceID: space.id) }
        manager.adopt(tabs, in: space.id)
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
        defer { controller.window?.close() }
        let window = try #require(controller.window as? BrowserWindow)
        window.debugActsKey = true
        #expect(await until { tabs[0].webView?.url != nil && tabs[0].webView?.isLoading == false })
        if reader {
            let article = Reader.Article(title: "T", byline: "", site: "S", content: "<p>x</p>", length: 1, lang: "en")
            controller.showReader(article, in: tabs[0], from: try #require(tabs[0].url), store: .nonPersistent())
        }
        if let form {
            controller.root.setSidebarForm(form, animated: false)
            controller.root.layoutSubtreeIfNeeded()
        }
        controller.desk.show()
        try await Task.sleep(for: .milliseconds(700))
        #expect(window.fieldHasKeys)
        try await body(controller, window, tabs)
    }

    @Test func overviewCoversTheWholeWindowEvenInClearSpaces() throws {
        let view = DeskFrameView(frame: NSRect(x: 0, y: 0, width: 640, height: 360))
        var space = SpaceInfo(name: "Overview", color: .navy)
        for transparency in [0.0, 0.5, 1.0] {
            space.translucency = transparency
            view.paint(space, isPrivate: false)
            for width in [640, 960] {
                view.setFrameSize(NSSize(width: width, height: 360))
                view.layoutSubtreeIfNeeded()
                let gradient = try #require(view.layer?.sublayers?.compactMap { $0 as? CAGradientLayer }.first)
                #expect(gradient.frame == view.bounds)
                let colors = try #require(gradient.colors as? [CGColor])
                #expect(colors.count == 2)
                #expect(colors.allSatisfy { $0.alpha == 1 })
            }
        }
    }

    private func views<T: NSView>(_ type: T.Type, in view: NSView) -> [T] { ((view as? T).map { [$0] } ?? []) + view.subviews.flatMap { views(type, in: $0) } }

    @Test(arguments: [BrowserRootView.SidebarForm.folded, .full])
    func theSidebarStaysOutOfTheOverviewGlassUntilDismissed(form: BrowserRootView.SidebarForm) async throws {
        let kept = BrowserRootView.defaults
        let name = "overview-\(UUID().uuidString)"
        BrowserRootView.defaults = try #require(UserDefaults(suiteName: name))
        defer {
            BrowserRootView.defaults.removePersistentDomain(forName: name)
            BrowserRootView.defaults = kept
        }
        try await inOverview(form: form) { controller, _, _ in
            let frame = controller.root.cardFrame
            #expect(controller.root.sidebarForm == form)
            let surface = try #require(views(DeskFrameView.self, in: controller.root).first)
            #expect(surface.convert(surface.bounds, to: controller.root) == controller.root.bounds)
            #expect(controller.sidebar.alphaValue == 0)
            // Reverse the close while the page is still coming forward.
            controller.desk.hide(openingTab: nil)
            controller.desk.show()
            #expect(await until { controller.root.glassCovered })
            #expect(controller.sidebar.alphaValue == 0)
            controller.desk.hide(openingTab: nil)
            #expect(await until { controller.desk.debugIsPutAway })
            #expect(controller.sidebar.alphaValue == 1)
            #expect(controller.root.sidebarForm == form)
            #expect(controller.root.cardFrame == frame)
        }
    }

    /// Closing the card of the tab you're on, in Reader or not, brings another tab forward under the overview: the next
    /// key still goes to the overview.
    @Test(arguments: [false, true]) func theOverviewKeepsTheKeyboardAsCardsClose(reader: Bool) async throws {
        try await inOverview(reader: reader) { controller, window, tabs in
            for left in [2, 1] {
                let keys = try #require(window.firstResponder as? NSTextView, "\(String(describing: window.firstResponder))")
                keys.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
                #expect(await until { tabs.filter { !$0.isClosed }.count == left })
                try await Task.sleep(for: .milliseconds(200))
            }
            #expect(window.fieldHasKeys)
            #expect(controller.desk.isVisible)
            #expect(!controller.isShowingReader)
        }
    }

    /// ⌘T over the overview: it makes way, and what you type goes to the command bar, not to the page coming back.
    @Test func theCommandBarOpenedOverTheOverviewHasTheKeyboard() async throws {
        try await inOverview { controller, window, _ in
            controller.newTab(nil)
            #expect(controller.commandBar.debugFieldHasKeys)
            try await Task.sleep(for: .milliseconds(500))
            #expect(!controller.desk.isVisible)
            #expect(controller.commandBar.isVisible)
            #expect(controller.commandBar.debugFieldHasKeys, "\(String(describing: window.firstResponder))")
        }
    }
}

/// Picking, closing and carrying cards in Show All Tabs.
extension TabSwitcherGridTests {
    /// The overview up in a window of its own, on the first of the tabs at `sites`; with `split`, the second and third
    /// share a card.
    private func inOverview(_ sites: [String], split: Bool = false, _ body: (BrowserWindowController, [Tab]) async throws -> Void) async throws {
        let space = Library.shared.addSpace(name: "Cards", color: .sky)
        defer { Library.shared.removeSpace(space.id) }
        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        let tabs = sites.map { Tab(url: URL(string: "https://\($0).invalid/"), title: $0, spaceID: space.id) }
        manager.adopt(tabs, in: space.id)
        if split { manager.makeSplit(tabs[1], with: tabs[2]) }
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        controller.desk.show()
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        try await body(controller, tabs)
    }

    private func cardView(_ tab: Tab, in controller: BrowserWindowController) throws -> TabThumbnailView {
        func cards(in view: NSView) -> [TabThumbnailView] { (view as? TabThumbnailView).map { [$0] } ?? view.subviews.flatMap { cards(in: $0) } }
        return try #require(cards(in: controller.root.overlay).first { $0.tab === tab })
    }

    private func mouse(_ type: NSEvent.EventType, at point: NSPoint, flags: NSEvent.ModifierFlags = [], in controller: BrowserWindowController) throws -> NSEvent {
        try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                        windowNumber: controller.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
    }

    /// Clicks a card `across` its picture, from its left.
    private func click(_ card: TabThumbnailView, across: CGFloat = 0.5, flags: NSEvent.ModifierFlags = [], in controller: BrowserWindowController) throws {
        let picture = card.imageClip.bounds
        let point = card.imageClip.convert(NSPoint(x: picture.width * across, y: picture.midY), to: nil)
        card.onClick?(try mouse(.leftMouseUp, at: point, flags: flags, in: controller))
    }

    /// ⌘- or ⇧-clicking either half of a split's card picks the card, both its pages.
    @Test func eitherHalfOfASplitsCardPicksTheCard() async throws {
        try await inOverview(["first", "left", "right", "last"], split: true) { controller, tabs in
            let first = try cardView(tabs[0], in: controller), split = try cardView(tabs[1], in: controller), last = try cardView(tabs[3], in: controller)
            for across in [0.25, 0.75] {
                try click(split, across: across, flags: .command, in: controller)
                #expect(split.isSelected && !first.isSelected && !last.isSelected, "⌘-click \(across) across")
                try click(split, across: 1 - across, flags: .command, in: controller)
                #expect(!split.isSelected, "⌘-click on the other half lets go")
            }
            controller.desk.debugKey("left")
            try click(split, across: 0.75, flags: .shift, in: controller)
            #expect(first.isSelected && split.isSelected && !last.isSelected, "⇧-click picks the run")
            controller.desk.closeFocused()
            #expect(tabs.map(\.isClosed) == [true, true, true, false])
        }
    }

    /// ⌫ closes the card the arrow keys are on, and they move on to the next one, or the one before at the end.
    @Test func closingACardMovesTheArrowKeysOn() async throws {
        try await inOverview(["one", "two", "three"]) { controller, tabs in
            let second = try cardView(tabs[1], in: controller)
            controller.desk.debugKey("delete")
            #expect(tabs[0].isClosed && second.isFocused)
            controller.desk.debugKey("right")
            controller.desk.debugKey("delete")
            #expect(tabs[2].isClosed && second.isFocused && !tabs[1].isClosed)
        }
    }

    /// Close Duplicates says how many it closed, with Undo, as closing picked cards does; a single one goes quietly.
    @Test func closingDuplicatesSaysHowManyWithUndo() async throws {
        for copies in [1, 2] {
            try await inOverview(["page", "other"] + Array(repeating: "page", count: copies)) { controller, tabs in
                let overlay = controller.root.overlay
                let header = try #require(views(DeskHeaderView.self, in: overlay).first { $0.duplicates > 0 })
                #expect(header.duplicates == copies)
                header.duplicatesButton.onClick?(try mouse(.leftMouseUp, at: .zero, in: controller))
                #expect(tabs.map(\.isClosed) == [false, false] + Array(repeating: true, count: copies))
                let toast = views(ToastView.self, in: overlay).last { !$0.dismissing }
                #expect(toast?.symbol == (copies > 1 ? "xmark.circle" : nil))
                #expect(toast.map { !$0.actionButton.isHidden } ?? (copies == 1), "with Undo")
                controller.sidebarUndo.undo()
                #expect(controller.tabManager.currentTabs.count == tabs.count)
            }
        }
    }

    /// Esc while a card is carried puts it back and leaves the overview up; let go, it moves.
    @Test func escWhileCarryingACardPutsItBack() async throws {
        try await inOverview(["one", "two", "three"]) { controller, tabs in
            @MainActor func carry(_ tab: Tab, past other: Tab, esc: Bool) throws {
                let card = try cardView(tab, in: controller), end = try cardView(other, in: controller)
                let from = card.convert(NSPoint(x: card.bounds.midX, y: card.bounds.midY), to: nil)
                let to = end.convert(NSPoint(x: end.bounds.maxX, y: end.bounds.midY), to: nil)
                card.mouseDown(with: try mouse(.leftMouseDown, at: from, in: controller))
                NSApp.postEvent(try mouse(.leftMouseDragged, at: to, in: controller), atStart: false)
                if esc {
                    NSApp.postEvent(try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                  windowNumber: controller.window?.windowNumber ?? 0, context: nil, characters: "\u{1b}",
                                                                  charactersIgnoringModifiers: "\u{1b}", isARepeat: false, keyCode: 53)), atStart: false)
                }
                // The release ends the drag's loop, Esc or not.
                let up = try mouse(.leftMouseUp, at: to, in: controller)
                NSApp.postEvent(up, atStart: false)
                card.mouseDragged(with: try mouse(.leftMouseDragged, at: to, in: controller))
                card.mouseUp(with: up)
            }
            let manager = controller.tabManager
            try carry(tabs[0], past: tabs[2], esc: false)
            #expect(manager.currentTabs.map(\.title) == ["two", "three", "one"])
            let card = try cardView(tabs[1], in: controller), place = card.frame
            try carry(tabs[1], past: tabs[0], esc: true)
            #expect(manager.currentTabs.map(\.title) == ["two", "three", "one"])
            #expect(card.frame == place)
            #expect(controller.desk.isVisible)
        }
    }

    /// A right-click on a card that isn't picked is for that card alone, and its menu put away leaves nothing picked: a
    /// plain click still opens a card. On a picked card it's for all of them.
    @Test func aRightClickLeavesNoCardPicked() async throws {
        try await inOverview(["one", "two", "three", "four"]) { controller, tabs in
            let cards = try tabs.map { try cardView($0, in: controller) }
            @MainActor func rightClick(_ card: TabThumbnailView) throws -> NSMenuItem {
                let press = try mouse(.rightMouseDown, at: .zero, in: controller)
                return try #require(card.onRightClick?(press)?.items.first)
            }
            @MainActor func choose(_ item: NSMenuItem) throws { NSApp.sendAction(try #require(item.action), to: item.target, from: item) }

            try click(cards[0], flags: .command, in: controller)
            let alone = try rightClick(cards[1])
            #expect(cards.allSatisfy { !$0.isSelected } && cards[1].isFocused)
            try choose(alone)
            #expect(tabs.map(\.isClosed) == [false, true, false, false])

            try click(cards[0], flags: .command, in: controller)
            try click(cards[2], flags: .command, in: controller)
            let picked = try rightClick(cards[2])
            #expect(cards[0].isSelected && cards[2].isSelected)
            try choose(picked)
            #expect(tabs.map(\.isClosed) == [true, true, true, false])

            _ = try rightClick(cards[3])
            try click(cards[3], in: controller)
            #expect(!controller.desk.isVisible, "a plain click opens the card")
        }
    }

    /// A plain click on a split's card opens the page under it.
    @Test func aPlainClickOnASplitsCardOpensTheHalfClicked() async throws {
        try await inOverview(["first", "left", "right"], split: true) { controller, tabs in
            try click(try cardView(tabs[1], in: controller), across: 0.75, in: controller)
            #expect(!controller.desk.isVisible)
            for _ in 0..<100 where controller.tabManager.selectedTab !== tabs[2] { try await Task.sleep(for: .milliseconds(20)) }
            #expect(controller.tabManager.selectedTab === tabs[2])
        }
    }
}
