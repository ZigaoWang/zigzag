import AppKit
import Testing
@testable import Zigzag

/// The sidebar folded to a column of icons (#737, specs/sidebar-icons.md): its narrowest width, between the whole
/// sidebar and hidden.
@MainActor @Suite(.serialized)
struct SidebarIconsTests {
    /// The real mouse, used on this Mac meanwhile, never stands in for a test's press.
    init() { SidebarView.pressedButtons = { 0 } }

    /// Layout keys for this process only, never saved; the width and folded state kept in a suite of their own.
    private func with(_ values: [String: Any], _ body: () throws -> Void) rethrows {
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = saved
        for (key, value) in values { arguments[key] = value }
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        let kept = BrowserRootView.defaults
        let name = "SidebarIconsTests.\(UUID().uuidString)"
        let suite = UserDefaults(suiteName: name)!
        BrowserRootView.defaults = suite
        defer {
            defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain)
            BrowserRootView.defaults = kept
            suite.removePersistentDomain(forName: name)
        }
        try body()
    }

    private func pump(_ seconds: TimeInterval = 0.05) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    /// A window with three tabs, the first two side by side, and two favorites.
    private func window(onRight: Bool = false, _ body: (BrowserWindowController, [Tab]) throws -> Void) throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let profile = Library.shared.profileID(ofSpace: space)
        for name in ["Mail", "Calendar"] {
            _ = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/icons/\(name)")!, title: name, in: profile)
        }
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = ["GitHub", "Docs", "News"].map { manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: $0) }
        manager.makeSplit(tabs[0], with: tabs[1])
        manager.select(tabs[2])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640))
        defer { controller.window?.close() }
        controller.root.frame = NSRect(x: 0, y: 0, width: 1000, height: 640)
        if onRight { controller.root.setSidebarOnRight(true, animated: false) }
        controller.root.layoutSubtreeIfNeeded()
        try body(controller, tabs)
    }

    private func settle(_ controller: BrowserWindowController) {
        pump(0.6)
        controller.root.needsLayout = true
        controller.root.layoutSubtreeIfNeeded()
        controller.sidebar.layoutSubtreeIfNeeded()
        controller.layoutTrafficLights()
    }

    /// The sidebar's edge dragged to each of `reaches` from the window's edge, in one drag.
    private func drag(_ controller: BrowserWindowController, to reaches: [CGFloat]) {
        let handle = controller.root.resizeHandle
        let onRight = controller.root.sidebarOnRight, width = controller.root.bounds.width
        handle.onBegin?()
        for x in reaches { handle.onDrag?(onRight ? width - x : x, false) }
        handle.onEnd?(false)
        settle(controller)
    }

    /// Folded the way a person folds it: the edge dragged in past the sidebar's narrowest.
    private func fold(_ controller: BrowserWindowController) {
        drag(controller, to: [Tokens.Metric.sidebarMinWidth - 20, Tokens.Sidebar.foldedWidth])
    }

    // MARK: Width

    @Test func aDragNarrowerFoldsThenHidesAndBackOutComesBack() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let root = controller.root
                let width = root.sidebarWidth
                let column = Tokens.Sidebar.foldedWidth, narrowest = Tokens.Metric.sidebarMinWidth
                #expect(root.sidebarForm == .full)
                // Past the narrowest it stays the narrowest until halfway to the column, then folds.
                drag(controller, to: [narrowest - 10])
                #expect(root.sidebarForm == .full && root.sidebarWidth == narrowest)
                drag(controller, to: [width])
                drag(controller, to: [narrowest - 10, (narrowest + column) / 2 - 1])
                #expect(root.sidebarForm == .folded && root.isFolded && controller.sidebar.isFolded)
                #expect(root.sidebarContainer.frame.width == column && root.cardFrame.minX >= column)
                // Folded or hidden it keeps the width it had.
                #expect(root.sidebarWidth == width)
                // Further in, past half the column: hidden; back out in the same drag: folded, then whole.
                drag(controller, to: [column / 2 - 1])
                #expect(root.sidebarForm == .hidden && !root.chromeSidebarShown)
                drag(controller, to: [column / 2 + 1])
                #expect(root.sidebarForm == .folded)
                drag(controller, to: [column, (narrowest + column) / 2 + 1])
                #expect(root.sidebarForm == .full && root.sidebarWidth == narrowest)
                // Out from the narrowest it grows as before.
                drag(controller, to: [narrowest + 32])
                #expect(root.sidebarWidth == narrowest + 32)
                // A drag straight past the column from the whole sidebar hides it.
                drag(controller, to: [10])
                #expect(root.sidebarForm == .hidden)
            }
        }
    }

    @Test func theThresholdsAreHalfwayBetweenTheWidths() {
        let column = Tokens.Sidebar.foldedWidth, narrowest = Tokens.Metric.sidebarMinWidth
        #expect(BrowserRootView.dragForm(at: 0) == .hidden)
        #expect(BrowserRootView.dragForm(at: column / 2 - 0.5) == .hidden)
        #expect(BrowserRootView.dragForm(at: column / 2) == .folded)
        #expect(BrowserRootView.dragForm(at: (narrowest + column) / 2 - 0.5) == .folded)
        #expect(BrowserRootView.dragForm(at: (narrowest + column) / 2) == .full)
    }

    @Test func controlSHidesAndBringsItBackAsItWas() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let root = controller.root
                let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.toggleBrowserSidebar(_:)), keyEquivalent: "")
                let hide = String(localized: "Hide Sidebar", comment: "Menu bar item: hides the sidebar.")
                let show = String(localized: "Show Sidebar", comment: "Menu bar item: shows the sidebar.")
                // From the whole sidebar: hidden, then whole again at its width.
                let width = root.sidebarWidth
                controller.toggleBrowserSidebar(nil)
                settle(controller)
                #expect(root.sidebarForm == .hidden)
                _ = controller.validateMenuItem(item)
                #expect(item.title == show)
                controller.toggleBrowserSidebar(nil)
                settle(controller)
                #expect(root.sidebarForm == .full && root.sidebarWidth == width)
                // From the column: hidden, then the column again.
                fold(controller)
                _ = controller.validateMenuItem(item)
                #expect(item.title == hide)
                controller.toggleBrowserSidebar(nil)
                settle(controller)
                #expect(root.sidebarForm == .hidden && !root.chromeSidebarShown && !controller.sidebar.isFolded)
                #expect(root.cardFrame.minX < Tokens.Sidebar.foldedWidth)
                controller.toggleBrowserSidebar(nil)
                settle(controller)
                #expect(root.sidebarForm == .folded && controller.sidebar.isFolded)
                #expect(root.sidebarContainer.frame == NSRect(x: 0, y: 0, width: Tokens.Sidebar.foldedWidth, height: 640))
            }
        }
    }

    @Test func eachWindowKeepsItsOwnAndANewOneTakesTheLastDrag() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                #expect(BrowserRootView.defaults.bool(forKey: BrowserRootView.sidebarFoldedKey))
                // What a session saves: shown or hidden, and folded, each window its own.
                #expect(controller.root.isSidebarShown && controller.root.showsFolded)
                @MainActor func make(shown: Bool, folded: Bool?) -> BrowserWindowController {
                    BrowserWindowController(tabManager: TabManager(spaceID: Library.shared.spaces[0].id), frame: NSRect(x: -6000, y: 200, width: 800, height: 500),
                                            sidebarVisible: shown, sidebarFolded: folded)
                }
                let whole = make(shown: true, folded: false), hidden = make(shown: false, folded: true), fresh = make(shown: true, folded: nil)
                defer { [whole, hidden, fresh].forEach { $0.tabManager.invalidate(); $0.window?.close() } }
                #expect(whole.root.sidebarForm == .full)
                #expect(hidden.root.sidebarForm == .hidden)
                hidden.toggleBrowserSidebar(nil)
                #expect(hidden.root.sidebarForm == .folded)
                // None saved: as the last drag left it.
                #expect(fresh.root.sidebarForm == .folded)
                #expect(controller.root.sidebarForm == .folded)
                // An older session with no word on it reads back.
                let json = #"{"frame":[0,0,800,600],"sidebarVisible":true,"sidebarWidth":240,"currentSpaceID":"\#(tabs[0].spaceID.uuidString)","spaces":[],"bookmarkTabs":[]}"#
                let old = try JSONDecoder().decode(SessionState.WindowState.self, from: Data(json.utf8))
                #expect(old.sidebarFolded == nil && old.sidebarVisible)
            }
        }
    }

    // MARK: Size

    @Test func theColumnSitsOnTheIconColumn() {
        #expect(Tokens.Sidebar.foldedWidth == Tokens.Sidebar.iconColumn * 2 + Tokens.Sidebar.favicon)
        #expect(Tokens.Sidebar.foldedTile == Tokens.Sidebar.foldedWidth - Tokens.Sidebar.edge * 2)
        if Tokens.Sidebar.size == .medium {
            #expect(Tokens.Sidebar.foldedWidth == 40 && Tokens.Sidebar.foldedTile == 28)
        }
    }

    // MARK: Top of the column

    @Test func theLightsStandOneAboveTheOtherInTheColumn() {
        let origins = NSWindow.stackedTrafficLightOrigins(at: NSPoint(x: 13, y: 15), step: 20, buttonHeight: 14, titlebarHeight: 73)
        #expect(origins.map(\.x) == [13, 13, 13])
        #expect(origins.map(\.y) == [44, 24, 4])
    }

    @Test func theTopHoldsTheLightsToggleAndThePagesButtons() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                fold(controller)
                let window = controller.browserWindow
                let column = try #require(window.trafficLightsColumn)
                #expect(column.x == 0 && column.width == Tokens.Sidebar.foldedWidth)
                let sidebar = controller.sidebar
                let buttons = [sidebar.sidebarButton] + sidebar.addressButtons
                #expect(buttons.allSatisfy { !$0.isHidden })
                for (a, b) in zip(buttons, buttons.dropFirst()) {
                    #expect(a.frame.midX == b.frame.midX)
                    #expect(b.frame.minY == a.frame.maxY)
                }
                #expect(abs(sidebar.sidebarButton.frame.midX - sidebar.bounds.midX) <= 0.5)
                if let close = window.standardWindowButton(.closeButton), let zoom = window.standardWindowButton(.zoomButton) {
                    let content = try #require(window.contentView)
                    let lights = close.convert(close.bounds, to: content).union(zoom.convert(zoom.bounds, to: content))
                    let toggle = sidebar.convert(sidebar.sidebarButton.frame, to: content)
                    #expect(lights.height > lights.width, "lights \(lights)")
                    #expect(content.isFlipped ? toggle.minY >= lights.maxY : toggle.maxY <= lights.minY, "toggle \(toggle) lights \(lights)")
                }
            }
        }
    }

    @Test func withTheBarAboveThePageTheBarKeepsTheLightsAndButtons() throws {
        try with(["addressBarPlace": "always"]) {
            try window { controller, _ in
                controller.placeAddress()
                fold(controller)
                let root = controller.root
                #expect(root.isFolded)
                #expect(controller.browserWindow.trafficLightsColumn == nil)
                #expect(root.topBarFrame.minX == Tokens.Sidebar.foldedWidth)
                #expect(controller.sidebar.sidebarButton.isHidden)
                let inBar = controller.sidebar.addressButtons.allSatisfy { $0.isDescendant(of: root.topBar) }
                #expect(inBar)
            }
        }
    }

    // MARK: Tiles

    @Test func tilesAreSquareInOneColumnAndASplitStacksItsPages() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let side = Tokens.Sidebar.foldedTile
                let sidebar = controller.sidebar
                let favorites = sidebar.favorites.subviews.compactMap { $0 as? FavoriteTile }.filter { $0.frame.width > 0 }
                #expect(favorites.count == 2)
                #expect(favorites.allSatisfy { $0.frame.size == NSSize(width: side, height: side) })
                #expect(Set(favorites.map(\.frame.minX)).count == 1)
                let split = try #require(sidebar.list.row(for: tabs[0]) as? TabRowView)
                let single = try #require(sidebar.list.row(for: tabs[2]) as? TabRowView)
                #expect(single.frame.size == NSSize(width: side, height: side))
                #expect(split.frame.size == NSSize(width: side, height: side * 2))
                #expect(single.iconOnly && split.iconOnly)
                #expect(split.half(at: NSPoint(x: side / 2, y: side / 2)) != split.half(at: NSPoint(x: side / 2, y: side * 1.5)))
                // The tab you're on has the selected look; its title away, and no × until you point at it.
                #expect(single.isSelected)
                #expect(single.title.isHidden && single.closeButton.isHidden)
            }
        }
    }

    /// Folded, a row carried onto another's middle lights the upper or the lower part, where its pages would stack,
    /// and the side it takes is read along the stack.
    @Test func theDropPartFollowsTheStack() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let list = controller.sidebar.list
                let side = Tokens.Sidebar.foldedTile
                let extra = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tabs[2].spaceID, title: "More")
                list.reload(animated: false)
                list.layoutSubtreeIfNeeded()
                let target = try #require(list.row(for: tabs[2]) as? TabRowView)
                for after in [false, true] {
                    #expect(list.debugOfferSplit(.tab(extra.id), onto: .tab(tabs[2].id), onRight: after))
                    target.layoutSubtreeIfNeeded()
                    let lit = target.debugDropFrame
                    #expect(lit.width == side - Tokens.Metric.dropInset * 2 && lit.height < side * 0.6, "a part across the tile, not a side of it")
                    #expect((lit.midY > target.bounds.midY) == after, "the \(after ? "lower" : "upper") part")
                }
                list.debugOfferSplit(nil, onto: nil, onRight: false)
                // A real drag over the row's middle: above its middle line it would come first, below it after.
                let window = try #require(controller.window)
                window.orderFrontRegardless()
                let row = try #require(list.row(for: extra) as? InteractiveView)
                let start = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
                let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: start, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                           windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                let finger = TouchCarry()
                TouchCarry.starting = finger
                defer { TouchCarry.starting = nil }
                #expect(row.onDragStart?(down) == true)
                finger.move(to: start)
                for after in [true, false] {
                    finger.move(to: target.convert(NSPoint(x: target.bounds.midX, y: target.bounds.midY + (after ? 3 : -3)), to: nil))
                    #expect(list.debugSplitCandidate == SidebarListView.SplitDrop(id: tabs[2].id, onRight: after),
                            "read along the stack: \(after ? "below" : "above") the middle")
                }
                finger.cancel()
            }
        }
    }

    @Test func aMiddleClickOnATabsTileClosesIt() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                // The row's own middle-click, which its tile is.
                let row = try #require(controller.sidebar.list.row(for: tabs[2]) as? TabRowView)
                try #require(row.onMiddleClick != nil)
                row.onMiddleClick?()
                #expect(!controller.tabManager.currentTabs.contains { $0 === tabs[2] })
            }
        }
    }

    // MARK: Names and hover cards

    @Test func thingsWithNoCardAreNamedByTheirNameAlone() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                fold(controller)
                let sidebar = controller.sidebar
                func name(_ view: NSView) -> String? {
                    sidebar.foldedName(at: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))?.name
                }
                #expect(name(sidebar.backButton) == String(localized: "Back", comment: "Tooltip of the sidebar's back button."))
                #expect(name(sidebar.downloadsButton).map { !$0.contains("⌘") && !$0.contains("·") } == true)
                #expect(name(sidebar.foldedSpaceButton) == Library.shared.space(controller.tabManager.currentSpaceID)?.name)
                let favorite = try #require(sidebar.favorites.subviews.compactMap { $0 as? FavoriteTile }.first { $0.frame.width > 0 })
                #expect(name(favorite) == "Mail")
                // Never the system's tooltip in the column; back as usual with the whole sidebar.
                let back = sidebar.backButton
                #expect(back.view(back, stringForToolTip: 0, point: .zero, userData: nil) == "")
                drag(controller, to: [Tokens.Metric.sidebarMinWidth])
                #expect(!back.view(back, stringForToolTip: 0, point: .zero, userData: nil).isEmpty)
            }
        }
    }

    // MARK: Peeking rows

    /// The middle of `view` in window terms.
    private func middle(_ view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }

    @Test(arguments: [false, true])
    func pointingAtATileBringsItsRowOutFromIt(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off"]) {
            try window(onRight: onRight) { controller, tabs in
                fold(controller)
                let sidebar = controller.sidebar
                let tile = try #require(sidebar.list.row(for: tabs[2]))
                sidebar.foldedPointer(at: middle(tile))
                let peek = try #require(sidebar.shownPeek)
                let row = try #require(peek.row as? TabRowView)
                // The tile's own row, as the full sidebar draws it: title, hover and ×, beside the column.
                #expect(row.tab === tabs[2] && !row.iconOnly && !row.title.isHidden && row.isHovered)
                #expect(!row.closeButton.isHidden)
                let shown = row.convert(row.bounds, to: nil), at = tile.convert(tile.bounds, to: nil)
                let column = sidebar.convert(sidebar.bounds, to: nil)
                #expect(shown.width == controller.root.sidebarWidth - Tokens.Sidebar.edge * 2 && shown.height == Tokens.Sidebar.rowHeight)
                if onRight { #expect(shown.maxX == column.minX - Tokens.Space.x2) } else { #expect(shown.minX == column.maxX + Tokens.Space.x2) }
                #expect(abs(shown.midY - at.midY) <= 0.5)
                // No name beside it.
                #expect(sidebar.foldedName(at: middle(tile)) == nil)
                // Along the row it stays, up and down a little too: only the column picks the tile. Down the column
                // to the next tile it moves there, as a menu's highlight does.
                sidebar.foldedPointer(at: NSPoint(x: onRight ? shown.minX + 20 : shown.maxX - 20, y: shown.midY))
                #expect(sidebar.shownPeek?.row === row)
                sidebar.foldedPointer(at: NSPoint(x: onRight ? shown.minX + 20 : shown.maxX - 20, y: shown.maxY - 1))
                #expect(sidebar.shownPeek?.row === row)
                let split = try #require(sidebar.list.row(for: tabs[0]))
                sidebar.foldedPointer(at: middle(split))
                let splitRow = try #require(sidebar.shownPeek?.row as? TabRowView)
                #expect(splitRow.isSplit)
                // A split's row on its first icon, not between its two.
                let stacked = split.convert(split.bounds, to: nil), splitShown = splitRow.convert(splitRow.bounds, to: nil)
                #expect(abs(splitShown.midY - (stacked.maxY - split.bounds.width / 2)) <= 0.5, "\(splitShown) \(stacked)")
                // Off the column and the row, it stays a moment (as a menu does) before it goes.
                sidebar.foldedPointer(at: NSPoint(x: 500, y: 300))
                #expect(sidebar.shownPeek != nil)
            }
        }
    }

    @Test func thePeekingRowIsTheRowClickCloseAndMiddleClick() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let sidebar = controller.sidebar
                let other = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: "More")
                settle(controller)
                sidebar.foldedPointer(at: middle(try #require(sidebar.list.row(for: other))))
                var row = try #require(sidebar.shownPeek?.row as? TabRowView)
                // Its × closes the tab as the row's does.
                try #require(row.onClose != nil && row.onMiddleClick != nil && row.onRightClick != nil && row.onDragStart != nil)
                row.onClose?()
                #expect(!controller.tabManager.currentTabs.contains { $0 === other })
                settle(controller)
                // Its middle-click too, and its click selects.
                sidebar.foldedPointer(at: middle(try #require(sidebar.list.row(for: tabs[2]))))
                row = try #require(sidebar.shownPeek?.row as? TabRowView)
                let event = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: middle(row), modifierFlags: [], timestamp: 0,
                                                            windowNumber: controller.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
                controller.tabManager.select(tabs[0])
                row.onClick?(event)
                #expect(controller.tabManager.selectedTab === tabs[2])
            }
        }
    }

    /// A pointer event at `point` (window terms), as AppKit hands one to a view's tracking.
    private func moved(_ type: NSEvent.EventType, at point: NSPoint, in controller: BrowserWindowController) throws -> NSEvent {
        if type == .mouseMoved {
            return try #require(NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: controller.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
        }
        return try #require(NSEvent.enterExitEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: controller.window?.windowNumber ?? 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
    }

    @Test(arguments: [false, true])
    func thePointerGoesFromTheTileAlongItsRowToItsClose(_ onRight: Bool) async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = ["Wikipedia", "GitHub", "Apple"].map { manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: $0) }
        manager.select(tabs[2])
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsTests.close")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsTests.close"); BrowserRootView.defaults = kept }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640), sidebarVisible: true, sidebarFolded: true)
        defer { controller.window?.close() }
        let root = controller.root, sidebar = controller.sidebar
        root.frame = NSRect(x: 0, y: 0, width: 1000, height: 640)
        if onRight { root.setSidebarOnRight(true, animated: false) }
        root.layoutSubtreeIfNeeded()
        sidebar.layoutSubtreeIfNeeded()
        let tile = try #require(sidebar.list.row(for: tabs[0]))
        // Onto the tile: its row peeks.
        sidebar.mouseMoved(with: try moved(.mouseMoved, at: middle(tile), in: controller))
        let row = try #require(sidebar.shownPeek?.row as? TabRowView)
        var peek: NSView? = row.superview
        while let view = peek, !(view is FoldedPeek) { peek = view.superview }
        let host = try #require(peek)
        let shown = row.convert(row.bounds, to: nil)
        // From the tile over the column's edge and the gap, then along the row, a little up and down: it stays.
        let strip = root.resizeHandle.convert(root.resizeHandle.bounds, to: nil)
        var path: [NSPoint] = []
        let start = middle(tile).x, end = onRight ? shown.minX + 12 : shown.maxX - 12
        for step in 0...12 { path.append(NSPoint(x: start + (end - start) * CGFloat(step) / 12, y: shown.midY + (step % 2 == 0 ? 8 : -8))) }
        #expect(path.contains { strip.contains($0) }, "the path crosses the edge")
        host.mouseEntered(with: try moved(.mouseEntered, at: path[1], in: controller))
        for point in path {
            if root.convert(root.sidebarContainer.frame, to: nil).contains(point) { sidebar.mouseMoved(with: try moved(.mouseMoved, at: point, in: controller)) }
            host.mouseMoved(with: try moved(.mouseMoved, at: point, in: controller))
            #expect(sidebar.shownPeek?.row === row, "at \(point)")
        }
        try await Task.sleep(for: .seconds(SidebarView.peekGrace + 0.1))
        #expect(sidebar.shownPeek?.row === row, "still out after the grace")
        // The × there: it shows, takes the click, and closes the tab as the row's does.
        #expect(!row.closeButton.isHidden)
        let close = row.closeButton.convert(row.closeButton.bounds, to: nil)
        let hit = root.hitTest(root.superview?.convert(NSPoint(x: close.midX, y: close.midY), from: nil) ?? .zero)
        #expect(hit === row.closeButton || hit?.isDescendant(of: row.closeButton) == true, "\(String(describing: hit))")
        row.closeButton.onClick?(try moved(.mouseMoved, at: NSPoint(x: close.midX, y: close.midY), in: controller))
        #expect(!manager.currentTabs.contains { $0 === tabs[0] })
        #expect(sidebar.shownPeek?.row !== row)
        // From a tile straight out over the page, off its row: it goes, after the grace and not before.
        let next = try #require(sidebar.list.row(for: tabs[1]))
        sidebar.mouseMoved(with: try moved(.mouseMoved, at: middle(next), in: controller))
        let second = try #require(sidebar.shownPeek?.row)
        let away = NSPoint(x: onRight ? 100 : 900, y: second.convert(second.bounds, to: nil).maxY + 40)
        sidebar.mouseExited(with: try moved(.mouseExited, at: away, in: controller))
        #expect(sidebar.shownPeek != nil, "not at once")
        try await Task.sleep(for: .seconds(SidebarView.peekGrace + 0.15))
        #expect(sidebar.shownPeek == nil, "gone after the grace")
        // Back within the grace, it stays.
        sidebar.mouseMoved(with: try moved(.mouseMoved, at: middle(next), in: controller))
        sidebar.mouseExited(with: try moved(.mouseExited, at: away, in: controller))
        try await Task.sleep(for: .seconds(SidebarView.peekGrace / 3))
        sidebar.mouseMoved(with: try moved(.mouseMoved, at: middle(next), in: controller))
        try await Task.sleep(for: .seconds(SidebarView.peekGrace))
        #expect(sidebar.shownPeek != nil, "came back in time")
    }

    /// A folded window on screen, where presses reach it, with these tabs, the last selected; and what closes it.
    private func foldedWindow(_ titles: [String], frame: NSRect = NSRect(x: 0, y: 0, width: 1000, height: 640),
                              addressed: Bool = false) throws -> (BrowserWindowController, TabManager, [Tab], () -> Void) {
        let before = Library.shared.snapshot
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tabs = titles.map { manager.newTab(url: URL(string: addressed ? "http://127.0.0.1:9/icons/\($0)" : "about:blank"), spaceID: space, title: $0) }
        manager.select(tabs[tabs.count - 1])
        let kept = BrowserRootView.defaults
        let name = "SidebarIconsTests.press.\(UUID().uuidString)"
        BrowserRootView.defaults = UserDefaults(suiteName: name)!
        let controller = BrowserWindowController(tabManager: manager, frame: frame, sidebarVisible: true, sidebarFolded: true)
        controller.root.frame = NSRect(origin: .zero, size: frame.size)
        controller.root.layoutSubtreeIfNeeded()
        controller.sidebar.layoutSubtreeIfNeeded()
        controller.window?.orderFrontRegardless()
        return (controller, manager, tabs, {
            SidebarView.pressedButtons = { 0 }
            controller.window?.close()
            manager.invalidate()
            BrowserRootView.defaults.removePersistentDomain(forName: name)
            BrowserRootView.defaults = kept
            Library.shared.restore(before)
        })
    }

    private func peek(_ tab: Tab, in controller: BrowserWindowController) throws -> TabRowView {
        let sidebar = controller.sidebar
        sidebar.list.layoutSubtreeIfNeeded()
        let tile = try #require(sidebar.list.row(for: tab))
        sidebar.mouseMoved(with: try moved(.mouseMoved, at: middle(tile), in: controller))
        let row = try #require(sidebar.shownPeek?.row as? TabRowView)
        try #require(row.tab === tab || row.pages.contains { $0 === tab })
        return row
    }

    private func send(_ type: NSEvent.EventType, at point: NSPoint, in controller: BrowserWindowController) throws {
        let window = try #require(controller.window)
        let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                                    pressure: type == .leftMouseUp || type == .rightMouseUp ? 0 : 1))
        window.sendEvent(event)
    }

    /// Presses on the peeking row go through the window as AppKit sends them, with the pointer watch ticking while
    /// the button is held, as it does in use: the ×, the row's body and its menu's Close all land.
    @Test func aPressOnThePeekingRowLandsThroughTheWindow() async throws {
        let (controller, manager, tabs, close) = try foldedWindow(["Wikipedia", "GitHub", "Notes", "Apple"])
        defer { close() }
        let sidebar = controller.sidebar
        func tick(at point: NSPoint) { sidebar.foldedPointer(at: point) }
        // The ×.
        var row = try peek(tabs[0], in: controller)
        let x = row.closeButton.convert(NSPoint(x: row.closeButton.bounds.midX, y: row.closeButton.bounds.midY), to: nil)
        try #require(!row.closeButton.isHidden)
        SidebarView.pressedButtons = { 1 }
        try send(.leftMouseDown, at: x, in: controller)
        tick(at: x)
        try await Task.sleep(for: .seconds(SidebarView.peekGrace + 0.1))
        tick(at: x)
        #expect(sidebar.shownPeek?.row === row, "the row stays under the press")
        SidebarView.pressedButtons = { 0 }
        try send(.leftMouseUp, at: x, in: controller)
        #expect(!manager.currentTabs.contains { $0 === tabs[0] }, "the × closed its tab")
        // The row's body.
        row = try peek(tabs[1], in: controller)
        let body = NSPoint(x: row.convert(row.bounds, to: nil).minX + 70, y: middle(row).y)
        SidebarView.pressedButtons = { 1 }
        try send(.leftMouseDown, at: body, in: controller)
        tick(at: body)
        SidebarView.pressedButtons = { 0 }
        try send(.leftMouseUp, at: body, in: controller)
        #expect(manager.selectedTab === tabs[1], "a click on the row goes to its page")
        // Its menu's Close Tab, with the pointer gone over to the menu.
        row = try peek(tabs[2], in: controller)
        let on = NSPoint(x: row.convert(row.bounds, to: nil).minX + 70, y: middle(row).y)
        try send(.rightMouseDown, at: on, in: controller)
        try send(.rightMouseUp, at: on, in: controller)
        let menu = try #require(MenuPanel.current)
        defer { MenuPanel.current?.close(animated: false) }
        tick(at: menu.convert(NSPoint(x: menu.bounds.midX, y: menu.bounds.midY), to: nil))
        try await Task.sleep(for: .seconds(SidebarView.peekGrace + 0.1))
        #expect(sidebar.shownPeek?.row === row, "the row stays while its menu is open")
        let index = try #require(menu.itemTitles.firstIndex(of: String(localized: "Close Tab", comment: "File menu item")))
        for _ in 0...index { menu.debugKey(125) }
        menu.debugKey(36)
        #expect(!manager.currentTabs.contains { $0 === tabs[2] }, "Close Tab in its menu closed it")
    }

    /// A drag from the peeking row through the window's own events carries the tile as a drag from its row does: in
    /// the column to reorder, and out onto the page for a split.
    @Test func aTileDragsFromItsPeekingRow() async throws {
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C", "D"])
        defer { close() }
        let sidebar = controller.sidebar, list = sidebar.list
        manager.select(tabs[0])
        settle(controller)
        func carry(_ tab: Tab, to target: NSPoint, hold: Bool) async throws {
            let row = try peek(tab, in: controller)
            let start = NSPoint(x: row.convert(row.bounds, to: nil).minX + 70, y: middle(row).y)
            let finger = TouchCarry()
            TouchCarry.starting = finger
            SidebarView.pressedButtons = { 1 }
            try send(.leftMouseDown, at: start, in: controller)
            sidebar.foldedPointer(at: start)
            try send(.leftMouseDragged, at: NSPoint(x: start.x, y: start.y - 3), in: controller)
            sidebar.foldedPointer(at: start)
            try send(.leftMouseDragged, at: NSPoint(x: start.x, y: start.y - 8), in: controller)
            #expect(list.isDragging, "picked up")
            sidebar.foldedPointer(at: start)
            for step in 1...4 { finger.move(to: NSPoint(x: start.x + (target.x - start.x) * CGFloat(step) / 4, y: start.y + (target.y - start.y) * CGFloat(step) / 4)) }
            if hold {
                let hint = controller.root.splitDropHint
                let offered = await until(3) { finger.move(to: target); return hint.isShowing && hint.drop != nil }
                #expect(offered, "the split is offered over the page")
            }
            finger.release(at: target)
            SidebarView.pressedButtons = { 0 }
            try send(.leftMouseUp, at: target, in: controller)
            try await Task.sleep(for: .milliseconds(400))
            settle(controller)
        }
        // Up the column, over B: it goes there.
        let b = try #require(list.row(for: tabs[1]))
        let over = b.convert(NSPoint(x: b.bounds.midX, y: b.isFlipped ? 2 : b.bounds.maxY - 2), to: nil)
        try await carry(tabs[3], to: over, hold: false)
        #expect(manager.tabs(in: tabs[0].spaceID).map(\.displayTitle) == ["A", "D", "B", "C"])
        // Out onto the page's right side: a split with the page you're on.
        let card = controller.root.convert(controller.root.cardFrame, to: nil)
        try await carry(tabs[2], to: NSPoint(x: card.maxX - 40, y: card.midY), hold: true)
        #expect(manager.split(for: tabs[2]) != nil, "a split with the page")
    }

    /// Pressed at `start` and carried to `target` (both in `controller`'s window) through the window as a hand does,
    /// the pointer watch ticking while held; `holding` runs at the target before the release.
    private func carry(from start: NSPoint, to target: NSPoint, in controller: BrowserWindowController,
                       holding: (() async -> Void)? = nil) async throws {
        let sidebar = controller.sidebar
        let finger = TouchCarry()
        TouchCarry.starting = finger
        SidebarView.pressedButtons = { 1 }
        defer { TouchCarry.starting = nil; SidebarView.pressedButtons = { 0 } }
        try send(.leftMouseDown, at: start, in: controller)
        sidebar.foldedPointer(at: start)
        try send(.leftMouseDragged, at: NSPoint(x: start.x, y: start.y - 3), in: controller)
        sidebar.foldedPointer(at: start)
        try send(.leftMouseDragged, at: NSPoint(x: start.x, y: start.y - 8), in: controller)
        #expect(finger.isAttached, "picked up")
        for step in 1...6 {
            let point = NSPoint(x: start.x + (target.x - start.x) * CGFloat(step) / 6, y: start.y + (target.y - start.y) * CGFloat(step) / 6)
            finger.move(to: point)
            sidebar.foldedPointer(at: point)
        }
        finger.move(to: target)
        if let holding { await holding() }
        finger.release(at: target)
        SidebarView.pressedButtons = { 0 }
        try send(.leftMouseUp, at: target, in: controller)
        try await Task.sleep(for: .milliseconds(400))
        settle(controller)
    }

    /// Where a press on the peeking row of `tile` starts a drag, the row out.
    private func grab(_ tile: NSView, in controller: BrowserWindowController) throws -> NSPoint {
        controller.sidebar.list.layoutSubtreeIfNeeded()
        controller.sidebar.mouseMoved(with: try moved(.mouseMoved, at: middle(tile), in: controller))
        let row = try #require(controller.sidebar.shownPeek?.row)
        return NSPoint(x: row.convert(row.bounds, to: nil).minX + 70, y: middle(row).y)
    }

    /// Just inside a tile's top or bottom edge, where the list's line goes rather than a split.
    private func edge(of view: NSView, top: Bool) -> NSPoint {
        let frame = view.convert(view.bounds, to: nil)
        return NSPoint(x: frame.midX, y: top ? frame.maxY - 2 : frame.minY + 2)
    }

    /// A tab carried from its peeking row onto the favorites' tiles becomes a favorite, as from its row.
    @Test func aTileCarriedOntoTheFavoritesBecomesOne() async throws {
        let profile = Library.shared.profileID(ofSpace: Library.shared.spaces[0].id)
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C"], addressed: true)
        defer { close() }
        for name in ["Mail", "Calendar"] { _ = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/icons/\(name)")!, title: name, in: profile) }
        settle(controller)
        let sidebar = controller.sidebar
        let favorites = sidebar.favorites.subviews.compactMap { $0 as? FavoriteTile }.filter { $0.frame.width > 0 }
        let last = try #require(favorites.max { $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY })
        try await carry(from: try grab(try #require(sidebar.list.row(for: tabs[1])), in: controller), to: edge(of: last, top: false), in: controller)
        let titles = Library.shared.favoriteTiles(in: profile).map(\.0.title)
        #expect(titles.contains("B"), "\(titles)")
        #expect(!manager.currentTabs.contains { $0 === tabs[1] && $0.bookmarkID == nil })
    }

    /// A tab carried from its peeking row in among the pinned tiles is pinned there, as from its row.
    @Test func aTileCarriedAmongThePinnedIsPinned() async throws {
        let space = Library.shared.spaces[0].id
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C"], addressed: true)
        defer { close() }
        let docs = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/icons/Docs")!, title: "Docs", to: space))
        settle(controller)
        let pinned = try #require(controller.sidebar.list.row(forBookmark: docs.id))
        try await carry(from: try grab(try #require(controller.sidebar.list.row(for: tabs[2])), in: controller), to: edge(of: pinned, top: false), in: controller)
        let marks = Library.shared.bookmarks(in: space).map(\.title)
        #expect(marks.contains("C") && marks.contains("Docs"), "\(marks)")
        #expect(manager.tabs(in: space).allSatisfy { $0.bookmarkID != nil || $0.displayTitle != "C" })
    }

    /// Carried over a folder's tile, the folder lights to take it and opens no panel, as the full sidebar's row does;
    /// let go there, it's filed. Carried from the open folder's page out to the tabs, it leaves the folder.
    @Test func aTileGoesIntoAFolderAndOutOfIt() async throws {
        let space = Library.shared.spaces[0].id
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C"], addressed: true)
        defer { close() }
        let filed = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/icons/Filed")!, title: "Filed", to: space))
        let folder = try #require(Library.shared.addFolder(named: "Reading", with: [filed.id], in: space))
        Library.shared.setFolderOpen(folder.id, false)
        settle(controller)
        let list = controller.sidebar.list
        let tile = try #require(list.row(forFolder: folder.id) as? FolderRowView)
        try await carry(from: try grab(try #require(list.row(for: tabs[0])), in: controller), to: middle(tile), in: controller) {
            #expect(tile.isDropTarget, "the folder lights")
            #expect(!controller.folderPeek.isOpen, "no panel while carried")
        }
        let inside = { Library.shared.folder(folder.id)?.bookmarkIDs.compactMap { Library.shared.bookmark($0)?.title } ?? [] }
        #expect(inside().sorted() == ["A", "Filed"], "\(inside())")
        #expect(!manager.tabs(in: space).contains { $0.bookmarkID == nil && $0.displayTitle == "A" })
        // Open, its page's tile out below the tabs: out of the folder, a tab.
        Library.shared.setFolderOpen(folder.id, true)
        settle(controller)
        let page = try #require(list.row(forBookmark: filed.id))
        let lastTab = try #require(list.row(for: tabs[2]))
        try await carry(from: try grab(page, in: controller), to: edge(of: lastTab, top: false), in: controller)
        #expect(!inside().contains("Filed"), "\(inside())")
        #expect(manager.tabs(in: space).contains { $0.displayTitle == "Filed" && $0.bookmarkID == nil })
    }

    /// From one folded window's peeking row into another window's column: the tab moves there.
    @Test func aTileGoesToAnotherWindow() async throws {
        let (first, manager, tabs, close) = try foldedWindow(["A", "B", "C"], frame: NSRect(x: 0, y: 0, width: 640, height: 600), addressed: true)
        defer { close() }
        let (second, other, theirs, closeSecond) = try foldedWindow(["X", "Y"], frame: NSRect(x: 700, y: 0, width: 640, height: 600), addressed: true)
        defer { closeSecond() }
        settle(first)
        settle(second)
        let landing = try #require(second.sidebar.list.row(for: theirs[1]))
        let screen = try #require(second.window).convertPoint(toScreen: edge(of: landing, top: false))
        let target = try #require(first.window).convertPoint(fromScreen: screen)
        try await carry(from: try grab(try #require(first.sidebar.list.row(for: tabs[1])), in: first), to: target, in: first)
        #expect(!manager.currentTabs.contains { $0 === tabs[1] }, "\(manager.currentTabs.map(\.url))")
        // Its page moved with it: the title it was made with gives way to the page's own there.
        #expect(other.currentTabs.contains { $0.url?.lastPathComponent == "B" }, "\(other.currentTabs.map(\.url))")
    }

    /// From the peeking row to somewhere no window is: a new window with the tab, as from a row.
    @Test func aTileLetGoOffTheWindowMakesANewOne() async throws {
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C"], frame: NSRect(x: 0, y: 0, width: 640, height: 600), addressed: true)
        defer { close() }
        settle(controller)
        let window = try #require(controller.window)
        let screen = try #require(window.screen ?? NSScreen.main).visibleFrame
        let away = NSPoint(x: min(window.frame.maxX + 200, screen.maxX - 40), y: window.frame.midY)
        try #require(!NSApp.orderedWindows.contains { $0.isVisible && $0.frame.contains(away) }, "a free place on screen")
        let before = Set(WindowManager.shared.controllers.map(ObjectIdentifier.init))
        try await carry(from: try grab(try #require(controller.sidebar.list.row(for: tabs[1])), in: controller), to: window.convertPoint(fromScreen: away), in: controller)
        let made = WindowManager.shared.controllers.filter { !before.contains(ObjectIdentifier($0)) }
        defer { made.forEach { $0.window?.close() } }
        #expect(made.count == 1)
        #expect(made.first?.tabManager.currentTabs.contains { $0.url?.lastPathComponent == "B" } == true)
        #expect(!manager.currentTabs.contains { $0 === tabs[1] })
    }

    /// A favorite's tile carried down into the tabs: it lands there as its tile does in the full sidebar.
    @Test func aFavoriteCarriedIntoTheTabs() async throws {
        let profile = Library.shared.profileID(ofSpace: Library.shared.spaces[0].id)
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C"], addressed: true)
        defer { close() }
        _ = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/icons/Mail")!, title: "Mail", in: profile)
        settle(controller)
        let sidebar = controller.sidebar
        let tile = try #require(sidebar.favorites.subviews.compactMap { $0 as? FavoriteTile }.first { $0.frame.width > 0 })
        let lastTab = try #require(sidebar.list.row(for: tabs[2]))
        try await carry(from: middle(tile), to: edge(of: lastTab, top: false), in: controller)
        let titles = Library.shared.favoriteTiles(in: profile).map(\.0.title)
        #expect(!titles.contains("Mail"), "\(titles)")
        #expect(manager.currentTabs.contains { $0.displayTitle == "Mail" }, "\(manager.currentTabs.map(\.displayTitle))")
    }

    @Test func theEdgeTakesThePointerOffTheRow() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                let tile = try #require(sidebar.list.row(for: tabs[2]))
                sidebar.foldedPointer(at: middle(tile))
                let row = try #require(sidebar.shownPeek?.row)
                let strip = root.resizeHandle.frame
                // Off the row, above the tiles: the edge's.
                let off = NSPoint(x: strip.midX, y: root.convert(row.convert(row.bounds, to: nil), from: nil).minY - 60)
                #expect(root.hitTest(root.superview?.convert(off, from: root) ?? off) === root.resizeHandle)
            }
        }
    }

    @Test(arguments: [false, true])
    func theEdgeUnderTheTitleBarDragsTheEdgeNotTheWindow(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off"]) {
            try window(onRight: onRight) { controller, _ in
                let root = controller.root, window = controller.browserWindow
                // The window server starts moving the window on a press in the title band unless a control marks it.
                #expect(root.resizeHandle.subviews.contains { $0 is TitleBandGuard && $0.frame == root.resizeHandle.bounds && !$0.mouseDownCanMoveWindow })
                for folded in [false, true] {
                    if folded { fold(controller) }
                    controller.layoutTrafficLights()
                    let edge = onRight ? root.bounds.maxX - root.dockedWidth : root.dockedWidth
                    for fromTop: CGFloat in [10, 40, 80] {
                        let point = root.convert(NSPoint(x: edge + (onRight ? 2 : -2), y: root.isFlipped ? fromTop : root.bounds.maxY - fromTop), to: nil)
                        if let target = window.debugTitlebarTarget(at: point) { #expect(target === root.resizeHandle, "\(fromTop)") }
                        #expect(root.hitTest(root.superview?.convert(point, from: nil) ?? point) === root.resizeHandle, "\(fromTop)")
                    }
                    // Inside the column, off the edge: the title bar's, which moves the window.
                    let inside = root.convert(NSPoint(x: onRight ? root.bounds.maxX - 8 : 8, y: root.isFlipped ? 40 : root.bounds.maxY - 40), to: nil)
                    #expect(!(window.debugTitlebarTarget(at: inside) is ResizeHandle))
                }
                // A real press and drag there, through the window: the edge moves, the window doesn't.
                let top = root.isFlipped ? CGFloat(40) : root.bounds.maxY - 40
                func at(_ reach: CGFloat) -> NSPoint { root.convert(NSPoint(x: onRight ? root.bounds.maxX - reach : reach, y: top), to: nil) }
                func event(_ type: NSEvent.EventType, _ reach: CGFloat) throws -> NSEvent {
                    try #require(NSEvent.mouseEvent(with: type, location: at(reach), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                }
                window.sendEvent(try event(.leftMouseDown, root.dockedWidth - 1))
                // A press in the title bar brings the window forward, and the screen can move one that's off it: from here on
                // nothing may move it.
                let frame = window.frame
                for reach in stride(from: CGFloat(60), through: 260, by: 20) { window.sendEvent(try event(.leftMouseDragged, reach)) }
                window.sendEvent(try event(.leftMouseUp, 260))
                settle(controller)
                #expect(root.sidebarForm == .full && root.sidebarWidth == 260, "\(root.sidebarForm) \(root.sidebarWidth)")
                #expect(window.frame == frame)
            }
        }
    }

    @Test(arguments: [false, true])
    func theCardComesBesideThePeekingRowAfterTheSidebarsRest(_ onRight: Bool) async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = ["GitHub", "News"].map { manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: $0) }
        manager.select(tabs[1])
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsTests.card")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsTests.card"); BrowserRootView.defaults = kept }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640),
                                                 sidebarVisible: true, sidebarFolded: true)
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 1000, height: 640)
        if onRight { root.setSidebarOnRight(true, animated: false) }
        root.layoutSubtreeIfNeeded()
        controller.window?.orderFrontRegardless()
        let sidebar = controller.sidebar
        sidebar.layoutSubtreeIfNeeded()
        sidebar.foldedPointer(at: middle(try #require(sidebar.list.row(for: tabs[0]))))
        let row = try #require(sidebar.shownPeek?.row)
        controller.previews.debugRow = row
        defer { controller.previews.hide(); controller.previews.debugRow = nil }
        row.hoverChanged?(true)
        // Not before the sidebar's own rest, then beside the row, never over it or the column.
        try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay / 2))
        #expect(!controller.previews.isShowing)
        try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay))
        #expect(controller.previews.isShowing)
        let card = try #require(root.overlay.subviews.first { $0 is TabPreviewView })
        let peek = row.convert(row.bounds, to: root.overlay)
        if onRight { #expect(card.frame.maxX <= peek.minX - Tokens.Space.x2 + 0.5, "\(card.frame) \(peek)") }
        else { #expect(card.frame.minX >= peek.maxX + Tokens.Space.x2 - 0.5, "\(card.frame) \(peek)") }
    }

    /// A preview up as its window closes goes with it, and so do its timers (#851).
    @Test func aPreviewGoesWithItsWindow() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = ["GitHub", "News"].map { manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: $0) }
        manager.select(tabs[1])
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsTests.close")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsTests.close"); BrowserRootView.defaults = kept }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640),
                                                 sidebarVisible: true)
        let previews = controller.previews
        defer { previews.hide(); previews.debugRow = nil }
        controller.root.layoutSubtreeIfNeeded()
        controller.window?.orderFrontRegardless()
        controller.sidebar.layoutSubtreeIfNeeded()
        let row = try #require(controller.sidebar.list.row(for: tabs[0]))
        previews.debugRow = row
        previews.hover(tabs[0], row: row, bookmark: nil)
        try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay * 1.5))
        #expect(previews.isShowing)
        #expect(previews.isTicking)
        controller.window?.close()
        #expect(!previews.isShowing)
        #expect(!previews.isTicking)
    }

    // MARK: The edge

    @Test(arguments: [false, true])
    func theEdgeIsOneFullHeightStripWholeOrFolded(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off"]) {
            try window(onRight: onRight) { controller, _ in
                let root = controller.root
                for folded in [false, true] {
                    if folded { fold(controller) }
                    let strip = root.resizeHandle.frame
                    #expect(strip.height == root.bounds.height && strip.width == Tokens.Metric.sidebarDragReach + BrowserRootView.resizeHandlePageReach(onRight: onRight))
                    let edge = onRight ? root.bounds.maxX - root.dockedWidth : root.dockedWidth
                    #expect(strip.minX < edge && strip.maxX > edge)
                    for y in [root.bounds.minY + 4, root.bounds.midY, root.bounds.maxY - 4] {
                        let point = NSPoint(x: edge + (onRight ? 2 : -2), y: y)
                        let hit = root.hitTest(root.superview?.convert(point, from: root) ?? point)
                        #expect(hit === root.resizeHandle, "\(folded ? "folded" : "whole") at \(y): \(String(describing: hit))")
                        // Under the title bar the press goes to the edge, not the window's drag.
                        let inWindow = root.convert(point, to: nil)
                        if let target = controller.browserWindow.debugTitlebarTarget(at: inWindow) { #expect(target === root.resizeHandle) }
                    }
                }
            }
        }
    }

    /// A press and drag on the edge through its own events, as AppKit sends them.
    private func press(_ controller: BrowserWindowController, along reaches: [CGFloat], record: (BrowserRootView, CGFloat) -> Void = { _, _ in }) throws {
        let root = controller.root, handle = root.resizeHandle
        let onRight = root.sidebarOnRight
        func at(_ reach: CGFloat) -> NSPoint { root.convert(NSPoint(x: onRight ? root.bounds.maxX - reach : reach, y: root.bounds.midY), to: nil) }
        func event(_ type: NSEvent.EventType, _ reach: CGFloat) throws -> NSEvent {
            try #require(NSEvent.mouseEvent(with: type, location: at(reach), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: controller.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        let start = root.dockedWidth
        handle.mouseDown(with: try event(.leftMouseDown, start))
        for reach in reaches {
            handle.mouseDragged(with: try event(.leftMouseDragged, reach))
            root.layoutSubtreeIfNeeded()
            record(root, reach)
        }
        handle.mouseUp(with: try event(.leftMouseUp, reaches.last ?? start))
        pump(0.6)
        root.layoutSubtreeIfNeeded()
    }

    @Test(arguments: [false, true])
    func aDragFollowsThePointerThroughEveryWidth(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off"]) {
            try window(onRight: onRight) { controller, _ in
                let root = controller.root
                let narrowest = Tokens.Metric.sidebarMinWidth, column = Tokens.Sidebar.foldedWidth
                @MainActor func expected(_ reach: CGFloat) -> (BrowserRootView.SidebarForm, CGFloat?) {
                    if reach < column / 2 { return (.hidden, nil) }
                    if reach < (narrowest + column) / 2 { return (.folded, nil) }
                    return (.full, Tokens.Space.snap(min(max(reach, narrowest), Tokens.Metric.sidebarMaxWidth)))
                }
                // In from the whole sidebar to hidden, and out again, two points a step.
                let inward = Array(stride(from: root.sidebarWidth, through: 2, by: -2)), outward = Array(stride(from: CGFloat(4), through: 320, by: 2))
                for path in [inward, outward] {
                    var wrong: [String] = []
                    try press(controller, along: path) { root, reach in
                        let (form, width) = expected(reach)
                        if root.sidebarForm != form || (width != nil && root.sidebarWidth != width) {
                            wrong.append("\(reach): \(root.sidebarForm) \(root.sidebarWidth)")
                        }
                    }
                    #expect(wrong.isEmpty, "\(wrong.prefix(6))")
                }
                #expect(root.sidebarForm == .full && root.sidebarWidth == 320)
            }
        }
    }

    @Test func aDragStartedWhileTheColumnStillSlidesWorks() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let root = controller.root
                controller.toggleSidebarFold(nil)
                // Mid-slide: straight out again from the column.
                try press(controller, along: Array(stride(from: CGFloat(40), through: 260, by: 4)))
                #expect(root.sidebarForm == .full && root.sidebarWidth == 260)
                controller.toggleSidebarFold(nil)
                try press(controller, along: [30, 10])
                #expect(root.sidebarForm == .hidden)
            }
        }
    }

    // MARK: The floating sidebar

    private func until(_ seconds: Double = 2, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(seconds)
        while Date() < end {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condition()
    }

    @Test func hiddenTheEdgeWaitsForThePointerToLeaveAndComeBack() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "A"))
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsTests.edge")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsTests.edge"); BrowserRootView.defaults = kept }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.layoutSubtreeIfNeeded()
        defer { root.debugEdgePointer(nil) }
        let edge = NSPoint(x: 2, y: 300), away = NSPoint(x: 700, y: 300)
        // Hidden by a drag, the pointer left at the edge: nothing comes out until it leaves and comes back.
        root.debugEdgePointer(edge)
        root.setSidebarForm(.hidden, animated: false)
        root.debugEdgePointer(edge)
        #expect(!(await until(1) { root.isSidebarFloatingVisible }), "out again under the pointer that hid it")
        root.debugEdgePointer(away)
        root.debugEdgePointer(edge)
        #expect(await until { root.isSidebarFloatingVisible }, "back at the edge, it comes out")
        // Shut from there with ⌃S: the column or the whole sidebar as it was, never floating as well.
        controller.toggleBrowserSidebar(nil)
        #expect(root.sidebarForm == .full && !root.isSidebarFloatingVisible && !root.sidebarRevealed)
        // Folded: the edge brings nothing out.
        root.setSidebarForm(.folded, animated: false)
        root.debugEdgePointer(away)
        root.debugEdgePointer(edge)
        #expect(!(await until(1) { root.isSidebarFloatingVisible }))
        // Hidden from the column: the whole sidebar floats out, not the column.
        controller.toggleBrowserSidebar(nil)
        #expect(root.sidebarForm == .hidden)
        root.debugEdgePointer(away)
        root.debugEdgePointer(edge)
        #expect(await until { root.isSidebarFloatingVisible })
        #expect(!controller.sidebar.isFolded && !root.isFolded)
        #expect(root.sidebarContainer.frame.width == root.sidebarWidth)
        // And ⌃S from there brings back the column, docked, not floating.
        controller.toggleBrowserSidebar(nil)
        root.layoutSubtreeIfNeeded()
        #expect(root.sidebarForm == .folded && root.isFolded && !root.isSidebarFloatingVisible && controller.sidebar.isFolded)
    }

    // MARK: The menu

    @Test func theViewMenuFoldsAndShowsTheWholeSidebar() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let root = controller.root
                let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.toggleSidebarFold(_:)), keyEquivalent: "")
                #expect(controller.validateMenuItem(item))
                #expect(item.title == String(localized: "Fold Sidebar to Icons", comment: "View menu item: narrows the sidebar to a column of icons."))
                controller.toggleSidebarFold(nil)
                settle(controller)
                #expect(root.sidebarForm == .folded)
                #expect(controller.validateMenuItem(item))
                #expect(item.title == String(localized: "Show Full Sidebar", comment: "Menu bar item: widens the sidebar folded to icons to its whole width."))
                controller.toggleSidebarFold(nil)
                settle(controller)
                #expect(root.sidebarForm == .full)
                // Hidden, there's nothing to fold.
                controller.toggleBrowserSidebar(nil)
                settle(controller)
                #expect(!controller.validateMenuItem(item))
                let menu = try #require(NSApp.mainMenu ?? MainMenu.build())
                #expect(menu.items.flatMap { $0.submenu?.items ?? [] }.contains { $0.action == #selector(BrowserWindowController.toggleSidebarFold(_:)) })
            }
        }
    }

    @Test func theSpaceMenuChecksInFrontAndKeepsTheShortcutClear() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let extra = Library.shared.addSpace(name: "work", color: .ink)
                defer { Library.shared.removeSpace(extra.id) }
                Library.shared.setIcon(nil, forSpace: extra.id)
                fold(controller)
                let entries = controller.foldedSpaceMenu()
                #expect(MenuPanel.leadsCheck(entries))
                let items = entries.compactMap { entry -> MenuPanel.Item? in if case .item(let item) = entry { item } else { nil } }
                #expect(items.first { $0.title == "work" }?.image != nil, "a space with no icon shows its letter")
                let menu = try #require(MenuPanel.show(entries, from: controller.sidebar.foldedSpaceButton))
                defer { menu.close(animated: false) }
                menu.layoutSubtreeIfNeeded()
                for frame in menu.debugItemFrames {
                    if let check = frame.check {
                        #expect(check.maxX <= frame.icon.minX, "\(frame.title): check \(check) icon \(frame.icon)")
                        if let keys = frame.keys { #expect(!check.intersects(keys), "\(frame.title)") }
                    }
                }
                #expect(menu.debugItemFrames.contains { $0.check != nil && $0.keys != nil })
            }
        }
    }

    // MARK: Scrolling

    @Test func scrollsInTheColumnReachTheSpaceSwipe() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let sidebar = controller.sidebar, root = controller.root
                let tile = try #require(sidebar.list.row(for: tabs[2]))
                let gap = NSPoint(x: middle(tile).x, y: tile.convert(tile.bounds, to: nil).maxY + 1)
                let strip = root.convert(NSPoint(x: root.resizeHandle.frame.minX + 2, y: root.bounds.midY), to: nil)
                for (name, point) in [("tile", middle(tile)), ("gap", gap), ("space key", middle(sidebar.foldedSpaceButton)),
                                      ("buttons", middle(sidebar.backButton)), ("edge", strip)] {
                    #expect(controller.debugSidebarTakesScroll(at: point), "\(name)")
                }
                sidebar.foldedPointer(at: middle(tile))
                let peek = try #require(sidebar.shownPeek?.row)
                #expect(controller.debugSidebarTakesScroll(at: NSPoint(x: peek.convert(peek.bounds, to: nil).maxX - 10, y: middle(tile).y)), "peeking row")
                // Over the page, not.
                #expect(!controller.debugSidebarTakesScroll(at: NSPoint(x: 600, y: 300)))
            }
        }
    }

    @Test func tilesThatFitDoNotScrollAndMoreScrollUnderTheButtons() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                let sidebar = controller.sidebar
                // Scrolled in the whole list, then folded: the tiles that fit come back into place, with no give.
                for i in 0..<30 { _ = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: "Tab \(i)") }
                settle(controller)
                let scroll = try #require(sidebar.list.enclosingScrollView)
                scroll.contentView.scroll(to: NSPoint(x: 0, y: 400))
                for tab in controller.tabManager.currentTabs where tab.title.hasPrefix("Tab ") { controller.tabManager.close(tab) }
                settle(controller)
                fold(controller)
                let folded = try #require(sidebar.list.enclosingScrollView)
                #expect(folded.contentView.bounds.minY == 0)
                #expect(folded.verticalScrollElasticity == .none)
                #expect(sidebar.list.frame.height == folded.contentView.bounds.height)
                // Many tabs: it scrolls, with give, clipped under the top buttons and above the foot.
                for i in 0..<30 { _ = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: "More \(i)") }
                settle(controller)
                #expect(folded.verticalScrollElasticity == .allowed && sidebar.list.frame.height > folded.contentView.bounds.height)
                let frame = sidebar.convert(folded.frame, from: folded.superview)
                #expect(frame.minY >= sidebar.reloadButton.frame.maxY && frame.maxY <= sidebar.convert(sidebar.foldedSpaceButton.bounds, from: sidebar.foldedSpaceButton).minY)
            }
        }
    }

    // MARK: The column is the sidebar shown

    @Test func foldedIsTheSidebarShownNarrow() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let root = controller.root
                fold(controller)
                #expect(root.sidebarVisible && root.chromeSidebarShown && root.isFolded && !root.showsWholeSidebar)
                // The window's edge reveal, the grabber and the hidden sidebar's stand-ins are all off.
                #expect(!root.isSidebarFloatingVisible)
                controller.toggleBrowserSidebar(nil)
                settle(controller)
                #expect(!root.sidebarVisible && root.showsFolded)
                // Back from the glow at the edge (or any show), it comes back folded.
                root.setSidebarVisible(true, animated: false)
                #expect(root.sidebarForm == .folded)
            }
        }
    }

    @Test(arguments: [false, true])
    func downloadsGoToTheColumnsButtonAndOpenBesideIt(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off"]) {
            try window(onRight: onRight) { controller, _ in
                fold(controller)
                let root = controller.root
                defer { DownloadsPanel.closeCurrent() }
                controller.showDownloads(nil)
                root.layoutSubtreeIfNeeded()
                // No stand-in: the column has its own Downloads button.
                #expect(controller.floatingDownloads.superview == nil)
                let panel = try #require(root.overlay.subviews.first { $0 is DownloadsPanelView })
                let column = root.sidebarContainer.frame
                if onRight { #expect(panel.frame.maxX <= column.minX, "\(panel.frame) \(column)") }
                else { #expect(panel.frame.minX >= column.maxX, "\(panel.frame) \(column)") }
                // No row peeks over it.
                let tile = try #require(controller.sidebar.list.subviews.first { $0 is TabRowView && !$0.isHidden })
                controller.sidebar.foldedPointer(at: middle(tile))
                #expect(controller.sidebar.shownPeek == nil)
            }
        }
    }

    /// The Zigzag Mini button (#304): right above Downloads in the column while Minis are open, the space key above it.
    @Test func theMiniButtonStacksOnDownloadsInTheColumn() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                fold(controller)
                let sidebar = controller.sidebar
                sidebar.layoutSubtreeIfNeeded()
                let downloads = sidebar.downloadsButton.frame, tile = sidebar.foldedSpaceButton.frame
                let downloadsHere = sidebar.downloadsButton.convert(sidebar.downloadsButton.bounds, to: sidebar)
                #expect(sidebar.miniButton.isHidden)
                sidebar.miniCount = 3
                sidebar.layoutSubtreeIfNeeded()
                let mini = sidebar.miniButton.frame
                print("zqlist column: downloads \(downloads) mini \(mini) tile \(tile) -> \(sidebar.foldedSpaceButton.frame)")
                #expect(!sidebar.miniButton.isHidden)
                // Downloads keeps its corner; Mini sits on it, centered on the same line; the space key above.
                #expect(sidebar.downloadsButton.convert(sidebar.downloadsButton.bounds, to: sidebar) == downloadsHere)
                #expect(mini.midX == downloads.midX && mini.size == downloads.size && mini.minY == downloads.maxY)
                #expect(sidebar.foldedSpaceButton.frame.minY == mini.maxY + Tokens.Sidebar.rowGap)
                let name = sidebar.foldedName(at: sidebar.miniButton.convert(NSPoint(x: sidebar.miniButton.bounds.midX, y: sidebar.miniButton.bounds.midY), to: nil))?.name
                #expect(name == MiniWindowController.name)
                sidebar.miniCount = 0
                sidebar.layoutSubtreeIfNeeded()
                #expect(sidebar.miniButton.isHidden)
                #expect(sidebar.foldedSpaceButton.frame == tile && sidebar.downloadsButton.frame == downloads)
            }
        }
    }

    @Test func aFoldersPanelKeepsItsPeekingRowAndOpensBesideIt() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let pins = try (0..<3).map { i in try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/fold/\(i)")!, title: "Page \(i)", to: space)) }
        let folder = try #require(Library.shared.addFolder(named: "Shut", with: pins.map(\.id), in: space))
        Library.shared.setFolderOpen(folder.id, false)
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "A"))
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsTests.folder")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsTests.folder"); BrowserRootView.defaults = kept }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640), sidebarVisible: true, sidebarFolded: true)
        defer { controller.folderPeek.hide(); controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        let tile = try #require(sidebar.list.row(forFolder: folder.id))
        sidebar.foldedPointer(at: middle(tile))
        let row = try #require(sidebar.shownPeek?.row as? FolderRowView)
        controller.folderPeek.debugPointer = .row
        controller.folderPeek.rested(on: folder.id, row: row)
        #expect(controller.folderPeek.isOpen)
        let shown = row.convert(row.bounds, to: controller.root.overlay)
        let panel = try #require(controller.root.overlay.subviews.first { $0 is FolderPeekPanel })
        #expect(panel.frame.minX >= shown.maxX, "\(panel.frame) beside \(shown)")
        // On the way to the panel, past the row's end: the row stays, and so does its panel.
        sidebar.foldedPointer(at: NSPoint(x: row.convert(row.bounds, to: nil).maxX + 4, y: middle(row).y))
        #expect(sidebar.shownPeek?.row === row && controller.folderPeek.isOpen)
    }

    @Test func renamingFoldedTypesInThePeekingRow() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let sidebar = controller.sidebar
                sidebar.list.beginRenaming(tab: tabs[2].id)
                let row = try #require(sidebar.shownPeek?.row as? TabRowView)
                #expect(row.isRenaming && row.tab === tabs[2])
                // The pointer going elsewhere leaves it while you type.
                sidebar.foldedPointer(at: NSPoint(x: 600, y: 300))
                #expect(sidebar.shownPeek?.row === row)
                row.window?.makeFirstResponder(nil)
                let folder = try #require(Library.shared.addFolder(named: "New", with: [], in: tabs[0].spaceID))
                settle(controller)
                sidebar.list.renameFolder(folder.id)
                #expect((sidebar.shownPeek?.row as? FolderRowView)?.isRenaming == true)
            }
        }
    }

    @Test func thePeekFollowsItsTileAsTheListScrolls() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                for i in 0..<30 { _ = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: "More \(i)") }
                fold(controller)
                let sidebar = controller.sidebar
                let scroll = try #require(sidebar.list.enclosingScrollView)
                let tile = try #require(sidebar.list.row(for: tabs[2]))
                sidebar.foldedPointer(at: middle(tile))
                try #require(sidebar.shownPeek != nil)
                scroll.contentView.scroll(to: NSPoint(x: 0, y: 30))
                scroll.reflectScrolledClipView(scroll.contentView)
                pump()
                if let row = sidebar.shownPeek?.row {
                    #expect(abs(middle(row).y - middle(tile).y) <= 0.5, "on its tile as it moves")
                }
                // Scrolled out of sight, it goes.
                scroll.contentView.scroll(to: NSPoint(x: 0, y: 2000))
                scroll.reflectScrolledClipView(scroll.contentView)
                pump()
                #expect(sidebar.shownPeek == nil)
            }
        }
    }

    @Test func thePeekGoesAsTheFormChangesAndVoiceOverReadsTheTile() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let sidebar = controller.sidebar
                let tile = try #require(sidebar.list.row(for: tabs[2]))
                sidebar.foldedPointer(at: middle(tile))
                var host = sidebar.shownPeek?.row.superview
                while let view = host, !(view is FoldedPeek) { host = view.superview }
                let peek = try #require(host)
                #expect(!peek.isAccessibilityElement() && (peek.accessibilityChildren() ?? []).isEmpty)
                controller.toggleBrowserSidebar(nil)
                #expect(sidebar.shownPeek == nil)
                controller.toggleBrowserSidebar(nil)
                settle(controller)
                // A tile taking keyboard focus peeks its row, as the pointer does.
                let focused = try #require(sidebar.list.row(for: tabs[2]) as? InteractiveView)
                focused.keyboardFocusChanged?(true)
                #expect((sidebar.shownPeek?.row as? TabRowView)?.tab === tabs[2])
            }
        }
    }

    @Test func doubleClickingTheColumnsEdgeShowsTheWholeSidebar() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                fold(controller)
                controller.root.resizeHandle.onDoubleClick?()
                settle(controller)
                #expect(controller.root.sidebarForm == .full && controller.root.sidebarWidth == Tokens.Metric.sidebarWidth)
            }
        }
    }

    @Test func theColumnsEmptyFootIsTheSidebarsToo() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                fold(controller)
                let sidebar = controller.sidebar, root = controller.root
                let scroll = try #require(sidebar.list.enclosingScrollView)
                let blank = scroll.convert(NSPoint(x: scroll.bounds.midX, y: scroll.bounds.maxY - 6), to: nil)
                let hit = try #require(root.hitTest(root.superview?.convert(blank, from: nil) ?? blank))
                // The same view as the whole sidebar's empty space: it moves the window, and a double-click there is its.
                #expect(hit.isDescendant(of: sidebar) && !(hit is SidebarRowView))
                #expect(sidebar.mouseDownCanMoveWindow)
            }
        }
    }

    @Test(arguments: [false, true])
    func theBookmarksBarStartsPastTheColumn(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off"]) {
            try window(onRight: onRight) { controller, _ in
                let root = controller.root
                root.showsBookmarksBar = true
                defer { root.showsBookmarksBar = false }
                fold(controller)
                let bar = root.bookmarksBar
                let column = root.sidebarContainer.frame
                if onRight { #expect(bar.frame.maxX <= column.minX) } else { #expect(bar.frame.minX >= column.maxX) }
                // Its first chip starts inside it, never cut off where lights would stand.
                #expect(bar.iconStart >= 0 && bar.iconStart < 60, "\(bar.iconStart)")
            }
        }
    }

    // MARK: Spaces

    private func scroll(_ dx: Double, phase: Int64) -> NSEvent? {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(dx), wheel3: 0) else { return nil }
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
        cg.timestamp = CGEventTimestamp(DispatchTime.now().uptimeNanoseconds)
        return NSEvent(cgEvent: cg)
    }

    /// Two fingers sideways on the column switch spaces as on the sidebar: each space's tiles slide inside the
    /// column, clipped to it, the page slides with them, the space key gives way to the next's as far as the fingers
    /// go, and the landing changes nothing else: the column and its glass keep their frame and no shadow jumps, frame
    /// by frame (#736).
    @Test func aSwipeOnTheColumnSlidesItsTilesAndLandsWithNoStep() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let before = Library.shared.snapshot
        let school = Library.shared.addSpace(name: "school", color: .ink)
        defer { Library.shared.removeSpace(school.id); Library.shared.restore(before); HoverHold.release() }
        let home = Library.shared.spaces[0].id
        Library.shared.setIcon("flame", forSpace: home)
        Library.shared.setIcon(nil, forSpace: school.id)
        let manager = TabManager(spaceID: home)
        defer { manager.invalidate() }
        let away = Tab(url: nil, title: "Homework", spaceID: school.id)
        manager.adopt([away], in: school.id)
        manager.select(away)
        let here = manager.newTab(url: URL(string: "about:blank"), spaceID: home, title: "Mail")
        manager.switchToSpace(home)
        manager.select(here)
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsTests.swipe")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsTests.swipe"); BrowserRootView.defaults = kept }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 700), sidebarVisible: true, sidebarFolded: true)
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let root = controller.root, sidebar = controller.sidebar
        try #require(root.isFolded && sidebar.bounds.width == Tokens.Sidebar.foldedWidth)
        try await Task.sleep(for: .seconds(1))
        let column = root.sidebarContainer.frame
        let key = sidebar.foldedSpaceButton, ghost = sidebar.debugFoldedSpaceGhost
        #expect(key.spaceID == home)

        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        var travelled: CGFloat = 0
        while travelled < 0.5 * sidebar.bounds.width {
            _ = sidebar.handleSwipe(try #require(scroll(-2, phase: 2)))
            travelled += 2
        }
        sidebar.layoutSubtreeIfNeeded()
        let pane = try #require(sidebar.debugShownPane, "no space coming in")
        // The space coming in as tiles too, as wide as the tiles here.
        #expect(pane.iconOnly && pane.frame.width == Tokens.Sidebar.foldedTile)
        #expect(pane.subviews.contains { ($0 as? TabRowView)?.tab === away })
        for shown in [pane, sidebar.list] {
            let clip = try #require(sidebar.debugListClip(of: shown))
            #expect(clip.column.minX >= -0.5 && clip.column.maxX <= sidebar.bounds.maxX + 0.5, "\(clip)")
        }
        // The page slides with them.
        #expect(root.debugSwipeIncoming?.tab == away.id || abs(root.debugPageSlide) > 0.5)
        // Half way: the keys half each.
        #expect(!ghost.isHidden && ghost.spaceID == school.id && ghost.initialOf == "school")
        #expect(abs(key.alphaValue - 0.5) < 0.1 && abs(ghost.alphaValue - 0.5) < 0.1, "\(key.alphaValue) \(ghost.alphaValue)")
        #expect(root.sidebarContainer.frame == column && root.glassFrame.contains(column))

        while travelled < 0.8 * sidebar.bounds.width {
            _ = sidebar.handleSwipe(try #require(scroll(-2, phase: 2)))
            travelled += 2
        }
        let liftedKey = key.alphaValue
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        #expect(manager.currentSpaceID == school.id)
        // The landing, frame by frame: the new space's key comes up from where the fingers left it and the old one
        // goes, and nothing else about the column moves or jumps.
        var keys: [(Float, Float)] = [], shadows: [Float] = []
        for _ in 0..<70 {
            try await Task.sleep(for: .milliseconds(8))
            // The column in place, on glass all the way: the glass under the page may stop at the card's edge as the
            // pictures go, as beside the whole sidebar, never short of the column.
            #expect(root.sidebarContainer.frame == column && root.glassFrame.contains(column), "\(root.sidebarContainer.frame) \(root.glassFrame)")
            let k = key.layer.map { ($0.presentation() ?? $0).opacity } ?? 1
            let g = ghost.isHidden ? 0 : ghost.layer.map { ($0.presentation() ?? $0).opacity } ?? 0
            keys.append((k, g))
            shadows.append(root.card.layer.map { ($0.presentation() ?? $0).shadowOpacity } ?? 0)
        }
        #expect(abs(CGFloat(keys[0].0) - (1 - liftedKey)) < 0.25, "from \(liftedKey) to \(keys[0])")
        for (a, b) in zip(keys, keys.dropFirst()) { #expect(b.0 >= a.0 - 0.01 && b.1 <= a.1 + 0.01, "\(keys)") }
        for (a, b) in zip(shadows, shadows.dropFirst()) { #expect(abs(b - a) < 0.2, "shadow \(shadows)") }
        try await Task.sleep(for: .seconds(1))
        sidebar.layoutSubtreeIfNeeded()
        #expect(sidebar.debugShownPane == nil && sidebar.list.iconOnly)
        #expect(key.spaceID == school.id && key.alphaValue == 1 && ghost.isHidden)
        #expect(sidebar.list.subviews.contains { ($0 as? TabRowView)?.tab === away })
    }

    /// Mid-swipe each space's tiles sit where they land: the favorites, a hairline, the pinned pages, a hairline, the +
    /// and the tabs, the same gaps either way between a space with pinned pages and one without.
    @Test func aSwipeLandsTheColumnsGapsAsTheyWere() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let before = Library.shared.snapshot
        let home = Library.shared.spaces[0].id
        let work = Library.shared.addSpace(name: "work", color: .ink)
        defer { Library.shared.removeSpace(work.id); Library.shared.restore(before); HoverHold.release() }
        let profile = Library.shared.profileID(ofSpace: home)
        for name in ["Mail", "Calendar"] {
            _ = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/icons/\(name)")!, title: name, in: profile)
        }
        for name in ["Docs", "Notes"] {
            _ = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/icons/\(name)")!, title: name, to: work.id))
        }
        let manager = TabManager(spaceID: home)
        defer { manager.invalidate() }
        let there = Tab(url: nil, title: "Plan", spaceID: work.id)
        manager.adopt([there], in: work.id)
        manager.select(there)
        let here = manager.newTab(url: URL(string: "about:blank"), spaceID: home, title: "Mail")
        manager.switchToSpace(home)
        manager.select(here)
        let kept = BrowserRootView.defaults
        BrowserRootView.defaults = UserDefaults(suiteName: "SidebarIconsTests.gaps")!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: "SidebarIconsTests.gaps"); BrowserRootView.defaults = kept }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 700), sidebarVisible: true, sidebarFolded: true)
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        try #require(controller.root.isFolded)
        try await Task.sleep(for: .seconds(1))

        // Half way across to `space` and the column as it shows then, then let go and the column once it's still.
        func swipe(_ dx: CGFloat, to space: UUID) async throws -> (mid: (tiles: [CGFloat], lines: [CGFloat]), landed: (tiles: [CGFloat], lines: [CGFloat])) {
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
            var travelled: CGFloat = 0
            while travelled < 0.6 * sidebar.bounds.width {
                _ = sidebar.handleSwipe(try #require(scroll(Double(dx), phase: 2)))
                travelled += abs(dx)
            }
            sidebar.layoutSubtreeIfNeeded()
            let pane = try #require(sidebar.debugShownPane, "no space coming in")
            let mid = sidebar.debugColumn(with: pane)
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
            #expect(manager.currentSpaceID == space)
            try await Task.sleep(for: .seconds(1.2))
            #expect(sidebar.debugShownPane == nil)
            return (mid, sidebar.debugColumn(with: sidebar.list))
        }
        let tile = Tokens.Sidebar.foldedTile, rowGap = Tokens.Sidebar.rowGap, gap = Tokens.Sidebar.foldedBreak
        let rested = sidebar.debugColumn(with: sidebar.list)
        // Into the space with pinned pages, and back out to the one without.
        let into = try await swipe(-2, to: work.id)
        let back = try await swipe(2, to: home)
        #expect(back.landed.tiles == rested.tiles && back.landed.lines == rested.lines, "\(rested) \(back.landed)")
        for (name, step) in [("into", into), ("back", back)] {
            #expect(step.mid.tiles == step.landed.tiles, "\(name) tiles mid-swipe \(step.mid.tiles), landed \(step.landed.tiles)")
            #expect(step.mid.lines == step.landed.lines, "\(name) lines mid-swipe \(step.mid.lines), landed \(step.landed.lines)")
        }
        // Landed with pinned pages: two favorites, a hairline, two pages, a hairline, the + and the tab.
        let tops = into.landed.tiles
        try #require(tops.count == 6, "\(tops)")
        let steps = zip(tops, tops.dropFirst()).map { $1 - $0 }
        #expect(steps == [tile + rowGap, tile + gap, tile + rowGap, tile + gap, tile + rowGap], "\(steps)")
        #expect(into.landed.lines.count == 2, "\(into.landed.lines)")
        // Without: two favorites, a hairline, the + and the tab.
        let plain = back.landed.tiles
        try #require(plain.count == 4, "\(plain)")
        #expect(zip(plain, plain.dropFirst()).map { $1 - $0 } == [tile + rowGap, tile + gap, tile + rowGap], "\(plain)")
        #expect(back.landed.lines.count == 1, "\(back.landed.lines)")
    }

    @Test func theSpaceKeyListsTheSpacesWithTheOneYoureInChecked() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                fold(controller)
                #expect(!controller.sidebar.foldedSpaceButton.isHidden)
                #expect(controller.sidebar.foldedSpaceButton.spaceID == controller.tabManager.currentSpaceID)
                let entries = controller.foldedSpaceMenu()
                let items = entries.compactMap { entry -> MenuPanel.Item? in if case .item(let item) = entry { item } else { nil } }
                let spaces = Library.shared.yourSpaces
                #expect(items.prefix(spaces.count).map(\.title) == spaces.map(\.name))
                #expect(items.prefix(spaces.count).filter(\.isChecked).map(\.title) == spaces.filter { $0.id == controller.tabManager.currentSpaceID }.map(\.name))
            }
        }
    }

    /// The key's ink, in points: how tall and wide what it draws is.
    private func ink(of view: NSView) throws -> CGSize {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let side = Int(view.bounds.width * 2)
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        context.scaleBy(x: 2, y: 2)
        try #require(view.layer).render(in: context)
        var xs: [Int] = [], ys: [Int] = []
        for x in 0..<side { for y in 0..<side where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.3 { xs.append(x); ys.append(y) } }
        guard let x0 = xs.min(), let x1 = xs.max(), let y0 = ys.min(), let y1 = ys.max() else { return .zero }
        return CGSize(width: CGFloat(x1 - x0 + 1) / 2, height: CGFloat(y1 - y0 + 1) / 2)
    }

    @Test func aSpaceWithoutAnIconShowsItsFirstLetter() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let space = controller.tabManager.currentSpaceID
                Library.shared.setIcon(nil, forSpace: space)
                Library.shared.renameSpace(space, to: "work")
                fold(controller)
                let key = controller.sidebar.foldedSpaceButton
                #expect(key.initialOf == "work")
                // A capital, not the 6pt pill: as tall as a letter drawn at the space icon's size.
                let letter = try ink(of: key)
                #expect(letter.height >= 10 && letter.height <= Tokens.Sidebar.spaceIcon, "letter \(letter)")
                #expect(IconChoice.initial(of: "  ", side: 18) == nil)
                // An icon comes first.
                Library.shared.setIcon("flame", forSpace: space)
                settle(controller)
                #expect(try ink(of: key).height >= 10)
            }
        }
    }

    // MARK: Layouts

    @Test func onTheRightTheColumnIsTheMirrorImage() throws {
        try with(["addressBarPlace": "off"]) {
            try window(onRight: true) { controller, _ in
                fold(controller)
                let root = controller.root
                #expect(root.sidebarContainer.frame.maxX == root.bounds.maxX)
                #expect(root.sidebarContainer.frame.width == Tokens.Sidebar.foldedWidth)
                #expect(root.cardFrame.maxX <= root.bounds.maxX - Tokens.Sidebar.foldedWidth)
            }
        }
    }

    @Test func thePointerAtTheEdgeBringsNothingOut() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                fold(controller)
                controller.root.reveal(true)
                #expect(!controller.root.sidebarRevealed)
                #expect(!controller.root.isSidebarFloatingVisible)
            }
        }
    }

    @Test func theWholeScreenPutsTheColumnAway() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                fold(controller)
                #expect(controller.root.isFolded)
                controller.root.isImmersive = true
                #expect(!controller.root.isFolded && !controller.root.chromeSidebarShown)
                controller.root.isImmersive = false
                #expect(controller.root.isFolded)
            }
        }
    }
}
