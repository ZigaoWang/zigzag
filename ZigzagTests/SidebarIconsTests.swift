import AppKit
import WebKit
import Testing
@testable import Zigzag

/// The sidebar folded to a column of icons (#737, specs/sidebar-icons.md): its narrowest width, between the whole
/// sidebar and hidden.
@MainActor @Suite(.serialized)
struct SidebarIconsTests {
    /// The real mouse, used on this Mac meanwhile, never stands in for a test's press.
    init() {
        SidebarView.pressedButtons = { 0 }
        SidebarView.appIsActive = { true }
    }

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
        // Two spaces at least, so the column's foot has the space key, as the open sidebar has its keys.
        if Library.shared.yourSpaces.count < 2 { _ = Library.shared.addSpace(name: "Work") }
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
                drag(controller, to: [narrowest - 12])
                #expect(root.isFolded && root.dockedWidth == narrowest - 12)
                #expect(root.sidebarWidth == width)
                drag(controller, to: [column])
                #expect(root.sidebarForm == .folded && root.isFolded && controller.sidebar.isFolded)
                #expect(root.sidebarContainer.frame.width == column && root.cardFrame.minX >= column)
                // Folded or hidden it keeps the width it had.
                #expect(root.sidebarWidth == width)
                // Further in, past half the column: hidden; back out in the same drag: folded, then whole.
                drag(controller, to: [column / 2 - 1])
                #expect(root.sidebarForm == .hidden && !root.chromeSidebarShown)
                drag(controller, to: [column / 2 + 1])
                #expect(root.sidebarForm == .folded)
                drag(controller, to: [column, narrowest])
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

    @Test(arguments: [false, true])
    func narrowTitlesKeepTheirOwnWidth(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off"]) {
            try window(onRight: onRight) { controller, _ in
                let root = controller.root
                let full = root.sidebarWidth
                for width: CGFloat in [80, 100, 160, 212] {
                    drag(controller, to: [width])
                    #expect(root.sidebarContainer.frame.width == width)
                    #expect(root.columnFrame.width == width)
                    #expect(root.sidebarWidth == full)
                    #expect(root.columnFrame.minX == (onRight ? root.bounds.width - width : 0))
                    #expect(BrowserRootView.defaults.double(forKey: BrowserRootView.compactWidthKey) == Double(width))
                }
                choose(.full, in: controller)
                #expect(root.dockedWidth == full)
                choose(.folded, in: controller)
                #expect(root.dockedWidth == 212)
                root.resizeHandle.onDoubleClick?()
                settle(controller)
                #expect(root.sidebarForm == .full && root.dockedWidth == Tokens.Metric.sidebarWidth)
                #expect(root.columnWidth == Tokens.Sidebar.foldedWidth)
            }
        }
    }

    @Test func theThresholdsAreHalfwayBetweenTheWidths() {
        let column = Tokens.Sidebar.foldedWidth, narrowest = Tokens.Metric.sidebarMinWidth
        #expect(BrowserRootView.dragForm(at: 0) == .hidden)
        #expect(BrowserRootView.dragForm(at: column / 2 - 0.5) == .hidden)
        #expect(BrowserRootView.dragForm(at: column / 2) == .folded)
        #expect(BrowserRootView.dragForm(at: narrowest - Tokens.Space.grid) == .folded)
        #expect(BrowserRootView.dragForm(at: narrowest) == .full)
    }

    /// ⌃S and the toggle (#1028): open, the sidebar closes to the form When the sidebar is closed picks; closed, it
    /// opens, at its width. The menu reads Hide Sidebar only while it's open.
    @Test func controlSOpensAndClosesToTheChosenForm() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let root = controller.root
                let item = NSMenuItem(title: "", action: #selector(BrowserWindowController.toggleBrowserSidebar(_:)), keyEquivalent: "")
                let hide = String(localized: "Hide Sidebar", comment: "Menu bar item: hides the sidebar.")
                let show = String(localized: "Show Sidebar", comment: "Menu bar item: shows the sidebar.")
                // Never folded: hidden, then whole again at its width.
                let width = root.sidebarWidth
                #expect(BrowserRootView.closedForm == .hidden)
                _ = controller.validateMenuItem(item)
                #expect(item.title == hide)
                controller.toggleBrowserSidebar(nil)
                settle(controller)
                #expect(root.sidebarForm == .hidden)
                _ = controller.validateMenuItem(item)
                #expect(item.title == show)
                controller.toggleBrowserSidebar(nil)
                settle(controller)
                #expect(root.sidebarForm == .full && root.sidebarWidth == width)
                // Folded by a drag: it closes to the column from then on, and the column opens.
                fold(controller)
                #expect(BrowserRootView.closedForm == .folded)
                _ = controller.validateMenuItem(item)
                #expect(item.title == show)
                controller.toggleBrowserSidebar(nil)
                settle(controller)
                #expect(root.sidebarForm == .full && !controller.sidebar.isFolded)
                _ = controller.validateMenuItem(item)
                #expect(item.title == hide)
                controller.toggleBrowserSidebar(nil)
                settle(controller)
                #expect(root.sidebarForm == .folded && controller.sidebar.isFolded)
                #expect(root.sidebarContainer.frame == NSRect(x: 0, y: 0, width: Tokens.Sidebar.foldedWidth, height: 640))
            }
        }
    }

    /// A private window has no + at its sidebar's foot, folded and opened again too.
    @Test func aPrivateWindowsSidebarOpensAgainWithoutThePlus() throws {
        try with(["addressBarPlace": "off"]) {
            let manager = TabManager(spaceID: Library.shared.spaces[0].id, isPrivate: true)
            defer { manager.invalidate() }
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640))
            defer { controller.window?.close() }
            controller.root.layoutSubtreeIfNeeded()
            let sidebar = controller.sidebar
            #expect(sidebar.newSpaceButton.isHidden)
            fold(controller)
            #expect(sidebar.isFolded && sidebar.newSpaceButton.isHidden)
            drag(controller, to: [Tokens.Sidebar.foldedWidth, Tokens.Metric.sidebarMinWidth])
            #expect(!sidebar.isFolded && sidebar.newSpaceButton.isHidden)
        }
    }

    /// Folded, the toggle's tip and the menu item say Show Sidebar: the toggle opens it (#1028).
    @Test func foldedTheToggleAndTheMenuSayShowSidebar() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let show = String(localized: "Show Sidebar", comment: "Tooltip of the sidebar button while the sidebar is hidden.")
                fold(controller)
                controller.layoutTrafficLights()
                #expect(controller.sidebar.sidebarButton.toolTip?.hasPrefix(show) == true, "\(controller.sidebar.sidebarButton.toolTip ?? "")")
                controller.sidebar.sidebarButton.onClick?(NSEvent())
                settle(controller)
                #expect(controller.root.sidebarForm == .full)
            }
        }
    }

    /// A form picked in View › Sidebar or by a drag is the closed form from then on; Open leaves it (#1028).
    @Test func pickingOrDraggingToAFormSetsTheClosedOne() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let root = controller.root
                choose(.folded, in: controller)
                #expect(root.sidebarForm == .folded && BrowserRootView.closedForm == .folded)
                choose(.full, in: controller)
                #expect(root.sidebarForm == .full && BrowserRootView.closedForm == .folded)
                choose(.hidden, in: controller)
                #expect(root.sidebarForm == .hidden && BrowserRootView.closedForm == .hidden)
                choose(.full, in: controller)
                settle(controller)
                // A drag that folds, then one that hides.
                fold(controller)
                #expect(BrowserRootView.closedForm == .folded)
                drag(controller, to: [Tokens.Sidebar.foldedWidth / 2 - 4])
                #expect(root.sidebarForm == .hidden && BrowserRootView.closedForm == .hidden)
            }
        }
    }

    /// Only the form a drag ends in counts: in too far and back out, or in past the fold and back in its own form, and
    /// When the sidebar is closed stays as it was. The width you chose stays too, in a window too narrow to show it.
    @Test func aDragThatOnlyPassesAFormChangesNothing() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let root = controller.root
                BrowserRootView.closedForm = .hidden
                let wide = Tokens.Metric.sidebarMinWidth + 40
                drag(controller, to: [Tokens.Sidebar.foldedWidth, wide])
                #expect(root.sidebarForm == .full && BrowserRootView.closedForm == .hidden)
                drag(controller, to: [Tokens.Sidebar.foldedWidth])
                #expect(root.sidebarForm == .folded && BrowserRootView.closedForm == .folded)
                drag(controller, to: [Tokens.Sidebar.foldedWidth / 2 - 4, Tokens.Sidebar.foldedWidth])
                #expect(root.sidebarForm == .folded && BrowserRootView.closedForm == .folded)
                choose(.full, in: controller)
                settle(controller)
                root.preferredSidebarWidth = Tokens.Metric.sidebarMaxWidth
                controller.window?.setContentSize(NSSize(width: 700, height: 700))
                settle(controller)
                #expect(root.sidebarWidth < root.preferredSidebarWidth)
                drag(controller, to: [Tokens.Sidebar.foldedWidth])
                #expect(root.preferredSidebarWidth == Tokens.Metric.sidebarMaxWidth)
            }
        }
    }

    /// Settings › Sidebar › Sidebar size changes the column's width with the sidebar folded, and the page starts there.
    @Test func theColumnTakesTheSizeChosenInSettings() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let root = controller.root, size = Tokens.Sidebar.size
                defer { Tokens.Sidebar.size = size }
                Tokens.Sidebar.size = .small
                choose(.folded, in: controller)
                settle(controller)
                for chosen in [Tokens.Sidebar.Size.large, .small] {
                    Tokens.Sidebar.size = chosen
                    root.layoutSubtreeIfNeeded()
                    #expect(root.sidebarContainer.frame.width == Tokens.Sidebar.foldedWidth, "\(chosen)")
                }
            }
        }
    }

    /// Hide it until changed, kept as chosen, and carried with Settings (#1028).
    @Test func theClosedFormIsHideUntilChangedAndKept() throws {
        try with([:]) {
            #expect(BrowserRootView.closedForm == .hidden)
            BrowserRootView.chooseClosedForm(.folded)
            #expect(BrowserRootView.defaults.string(forKey: SidebarClosedForm.defaultsKey) == "folded")
            #expect(BrowserRootView.closedForm == .folded)
            // A drag that later leaves the sidebar whole doesn't change it.
            SidebarStyle.full.store(in: BrowserRootView.defaults)
            #expect(BrowserRootView.closedForm == .folded)
            #expect(SyncPreferences.owner(SidebarClosedForm.defaultsKey).carried)
            // In a backup, and back from it.
            let kept = ZigzagBackup.settings(from: BrowserRootView.defaults, profiles: [])
            BrowserRootView.chooseClosedForm(.hidden)
            ZigzagBackup.apply(kept, to: BrowserRootView.defaults, profiles: [])
            #expect(BrowserRootView.closedForm == .folded)
        }
    }

    /// A Mac with a folded window, or whose last drag folded the sidebar, starts at Fold it to icons (#1028).
    @Test func aFoldedWindowStartsTheClosedFormAtFold() throws {
        try with([:]) {
            SidebarStyle.compact.store(in: BrowserRootView.defaults)
            #expect(BrowserRootView.closedForm == .folded)
        }
        try with([:]) {
            #expect(!SidebarClosedForm.isStored(in: BrowserRootView.defaults))
            let root = BrowserRootView(sidebar: SidebarView())
            root.restoreSidebar(shown: true, folded: true)
            #expect(BrowserRootView.closedForm == .folded)
        }
        try with([:]) {
            let root = BrowserRootView(sidebar: SidebarView())
            root.restoreSidebar(shown: true, folded: false)
            #expect(BrowserRootView.closedForm == .hidden)
        }
    }

    /// Changed in Settings: every closed window takes the new form; an open one stays open (#1028).
    @Test func changingTheClosedFormTurnsClosedWindows() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let root = controller.root
                fold(controller)
                try #require(root.sidebarForm == .folded)
                BrowserRootView.chooseClosedForm(.hidden)
                settle(controller)
                #expect(root.sidebarForm == .hidden)
                BrowserRootView.chooseClosedForm(.folded)
                settle(controller)
                #expect(root.sidebarForm == .folded)
                controller.toggleBrowserSidebar(nil)
                settle(controller)
                BrowserRootView.chooseClosedForm(.hidden)
                settle(controller)
                #expect(root.sidebarForm == .full)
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
                // Closed, ⌃S opens it (#1028).
                hidden.toggleBrowserSidebar(nil)
                #expect(hidden.root.sidebarForm == .full)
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

    /// What the lights take in the window, all three.
    private func lights(_ controller: BrowserWindowController) throws -> NSRect {
        let buttons = try [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].map { try #require(controller.browserWindow.standardWindowButton($0)) }
        return buttons.map { $0.convert($0.bounds, to: nil) }.reduce(NSRect.null) { $0.union($1) }
    }

    /// The column's first tile, a favorite or a row, in window terms.
    private func firstTile(_ sidebar: SidebarView) throws -> NSRect {
        let tiles = sidebar.favorites.subviews.filter { $0 is FavoriteTile && !$0.isHiddenOrHasHiddenAncestor && $0.frame.height > 0 }
        let rows = sidebar.list.subviews.filter { $0 is SidebarRowView && !$0.isHiddenOrHasHiddenAncestor && $0.frame.height > 0 }
        return try #require((tiles + rows).map { $0.convert($0.bounds, to: nil) }.max { $0.maxY < $1.maxY })
    }

    /// As in full screen, without its lights: frames only, never real full screen.
    private func withoutLights(_ controller: BrowserWindowController) {
        controller.sidebar.trafficLightsWidth = 0
        controller.sidebar.layoutSubtreeIfNeeded()
    }

    private func topButtons(_ sidebar: SidebarView) -> [IconButton] { [sidebar.backButton, sidebar.forwardButton, sidebar.reloadButton, sidebar.sidebarButton] }

    @Test(arguments: [false, true])
    func theTilesStartRightUnderTheLights(_ favorites: Bool) throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                if !favorites { clearFavorites() }
                fold(controller)
                let column = try #require(controller.browserWindow.trafficLightsColumn)
                #expect(column.x == 0 && column.width == Tokens.Sidebar.foldedWidth)
                let sidebar = controller.sidebar, lights = try lights(controller), first = try firstTile(sidebar)
                #expect(lights.height > lights.width && abs(lights.midX - sidebar.bounds.midX) <= 0.5, "lights \(lights)")
                #expect(lights.minY - first.maxY == Tokens.Sidebar.foldedHeadGap, "lights \(lights) first tile \(first)")
                #expect(topButtons(sidebar).allSatisfy(\.isHidden) && sidebar.address.isHiddenOrHasHiddenAncestor, "nothing between them")
                let line = sidebar.list.subviews.compactMap { $0 as? SeparatorRowView }.first { !$0.isHidden }
                #expect(line?.leadsColumn != favorites, "no hairline right under the lights")
            }
        }
    }

    private func clearFavorites() {
        let profile = Library.shared.profileID(ofSpace: Library.shared.spaces[0].id)
        for favorite in Library.shared.favorites(in: profile) { Library.shared.removeBookmark(favorite.id) }
        for pin in Library.shared.spaces[0].bookmarks { Library.shared.removeBookmark(pin.id) }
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
                // In the bar from its first point, the toggle right after them as in the open sidebar.
                let window = controller.browserWindow, start = root.topBarFrame.minX
                #expect(window.trafficLightOrigin?.x == start + root.barLightsX(lightHeight: window.chromeMetrics.trafficLightHeight))
                #expect((window.trafficLightOrigin?.x ?? 0) >= start)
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
                // One icon size and one corner down the column.
                let sharp = NSImage(size: NSSize(width: 64, height: 64))
                sharp.addRepresentation(try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                                      isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)))
                for tile in favorites {
                    let icon = try #require(tile.subviews.compactMap { $0 as? FaviconView }.first { !$0.isHidden })
                    icon.image = sharp
                    tile.needsLayout = true
                    tile.layoutSubtreeIfNeeded()
                    #expect(icon.frame.width == Tokens.Sidebar.favicon && tile.layer?.cornerRadius == Tokens.Sidebar.rowRadius)
                }
                #expect(Set(favorites.map(\.frame.minX)).count == 1)
                // A row's pitch apart, as the open sidebar's rows are (#1028).
                let tops = favorites.map(\.frame.minY).sorted()
                #expect(zip(tops, tops.dropFirst()).allSatisfy { $1 - $0 == side + Tokens.Sidebar.foldedGap }, "\(tops)")
                let split = try #require(sidebar.list.row(for: tabs[0]) as? TabRowView)
                let single = try #require(sidebar.list.row(for: tabs[2]) as? TabRowView)
                #expect(single.frame.size == NSSize(width: side, height: side))
                // A split's pages the same pitch apart as tiles, on one fill.
                #expect(split.frame.size == NSSize(width: side, height: side * 2 + Tokens.Sidebar.foldedGap))
                let pages = split.subviews.compactMap { $0 as? FaviconView }.filter { !$0.isHidden }.map(\.frame.midY).sorted()
                #expect(pages.count == 2 && pages[1] - pages[0] == side + Tokens.Sidebar.foldedGap, "\(pages)")
                let rows = [split, single].map(\.frame).sorted { $0.minY < $1.minY }
                #expect(rows[1].minY - rows[0].maxY == Tokens.Sidebar.foldedGap)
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

    /// Widened, a row of one page lights as its tile does: a split there stacks too.
    @Test func widenedTheDropPartIsStillTheUpperOrLowerOne() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                controller.root.reveal(true)
                try #require(controller.sidebar.isWidened)
                let list = controller.sidebar.list
                let extra = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tabs[2].spaceID, title: "More")
                list.reload(animated: false)
                list.layoutSubtreeIfNeeded()
                let target = try #require(list.row(for: tabs[2]) as? TabRowView)
                for after in [false, true] {
                    #expect(list.debugOfferSplit(.tab(extra.id), onto: .tab(tabs[2].id), onRight: after))
                    target.layoutSubtreeIfNeeded()
                    let lit = target.debugDropFrame
                    #expect(lit.width == target.bounds.width - Tokens.Metric.dropInset * 2 && lit.height < target.bounds.height * 0.6, "a part across the row, not a side of it: \(lit)")
                    #expect((lit.midY > target.bounds.midY) == after, "the \(after ? "lower" : "upper") part")
                }
                list.debugOfferSplit(nil, onto: nil, onRight: false)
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

    @Test func theFootIsNamedByItsNameAlone() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                fold(controller)
                let sidebar = controller.sidebar
                func name(_ view: NSView) -> String? {
                    sidebar.foldedName(at: view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil))?.name
                }
                #expect(name(sidebar.downloadsButton).map { !$0.contains("⌘") && !$0.contains("·") } == true)
                #expect(name(sidebar.foldedSpaceButton) == Library.shared.space(controller.tabManager.currentSpaceID)?.name)
                // Never the system's tooltip in the column; back as usual with the whole sidebar.
                let downloads = sidebar.downloadsButton
                #expect(downloads.view(downloads, stringForToolTip: 0, point: .zero, userData: nil) == "")
                drag(controller, to: [Tokens.Metric.sidebarMinWidth])
                #expect(!downloads.view(downloads, stringForToolTip: 0, point: .zero, userData: nil).isEmpty)
            }
        }
    }

    // MARK: Out over the column (#1010)

    /// The middle of `view` in window terms.
    private func middle(_ view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }

    /// A pointer event at `point` (window terms), as AppKit hands one to a view's tracking.
    private func moved(_ type: NSEvent.EventType, at point: NSPoint, in controller: BrowserWindowController) throws -> NSEvent {
        if type == .mouseMoved {
            return try #require(NSEvent.mouseEvent(with: .mouseMoved, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: controller.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
        }
        return try #require(NSEvent.enterExitEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: controller.window?.windowNumber ?? 0, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil))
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

    /// The pointer resting at `point` (window terms) on the folded column for `seconds`.
    private func rest(on point: NSPoint, in controller: BrowserWindowController, for seconds: TimeInterval = 0.05) {
        SidebarView.pointerInWindow = { point }
        defer { SidebarView.pointerInWindow = nil }
        // The edge's watch sees the same pointer, not the Mac's own.
        controller.root.debugEdgePointer(controller.root.convert(point, from: nil))
        controller.sidebar.foldedPointer(at: point)
        pump(seconds)
    }

    /// Long past the slide, a look at the pointer at `point` (root terms) and another a moment later, as the timer takes
    /// them.
    private func pointer(at point: NSPoint, in root: BrowserRootView) {
        root.debugEdgePointer(point)
        let later = ProcessInfo.processInfo.systemUptime + 5
        root.followPointer(at: later)
        root.followPointer(at: later + 1)
    }

    @Test(arguments: [false, true])
    func hoveringKeepsTheChosenTitleWidth(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off"]) {
            try window(onRight: onRight) { controller, tabs in
                let root = controller.root, sidebar = controller.sidebar
                defer { root.debugEdgePointer(nil) }
                for width: CGFloat in [80, 160, 212] {
                    drag(controller, to: [width])
                    let row = try #require(sidebar.list.row(for: tabs[2]))
                    try #require(sidebar.showsCompactTitles)
                    rest(on: middle(row), in: controller)
                    #expect(!root.isSidebarFloatingVisible)
                    #expect(sidebar.showsCompactTitles)
                    #expect(root.sidebarContainer.frame.width == width)
                }
                fold(controller)
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                #expect(root.isSidebarFloatingVisible)
            }
        }
    }

    @Test func aCompactRowLosesHoverWhenThePointerLeavesWhileTheWindowIsHidden() throws {
        try with(["addressBarPlace": "off"]) {
            try window(onRight: true) { controller, tabs in
                let window = try #require(controller.window)
                window.orderFrontRegardless()
                drag(controller, to: [212])
                let sidebar = controller.sidebar
                let row = try #require(sidebar.list.row(for: tabs[2]) as? TabRowView)
                try #require(sidebar.showsCompactTitles)
                SidebarView.pointerInWindow = { self.middle(row) }
                defer { SidebarView.pointerInWindow = nil }
                sidebar.refreshHover()
                try #require(row.isHovered)
                window.orderOut(nil)
                SidebarView.pointerInWindow = { NSPoint(x: 300, y: 200) }
                NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: window)
                #expect(!row.isHovered)
                window.orderFrontRegardless()
                #expect(!row.isHovered)
            }
        }
    }

    @Test func thePointerOnTheColumnWidensItAtOnce() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                let tile = try #require(sidebar.list.row(for: tabs[2]))
                // The pointer on a tile: the column widened over the page with no wait, the window still folded.
                let card = root.cardFrame
                SidebarView.pointerInWindow = { self.middle(tile) }
                root.debugEdgePointer(root.convert(middle(tile), from: nil))
                sidebar.foldedPointer(at: middle(tile))
                SidebarView.pointerInWindow = nil
                #expect(root.isSidebarFloatingVisible, "at once")
                #expect(root.isSidebarFloatingVisible && root.isFolded)
                #expect(sidebar.isFolded && sidebar.isWidened)
                // Where the column stands, from the window's edge and its height, on the floating card's look.
                let out = root.sidebarContainer.frame
                #expect(out == root.floatingFrame && out == NSRect(x: 0, y: 0, width: root.sidebarWidth, height: root.bounds.height) && !root.sidebarContainer.isFloating)
                pump(0.6)
                // The sidebar whole, the page cut back to its edge.
                #expect(root.sidebarContainer.layer?.mask == nil && root.paneCards[0].layer?.mask != nil)
                // The page stays where it is: the sidebar is over it, not beside it.
                #expect(root.cardFrame == card)
                // The row under the pointer is where its tile was, its icon on the tile's icon's line.
                let row = try #require(sidebar.list.row(for: tabs[2]) as? TabRowView)
                let icon = row.convert(row.bounds, to: nil)
                #expect(abs(icon.midY - middle(tile).y) <= 1, "\(icon) \(middle(tile))")
                root.debugEdgePointer(nil)
            }
        }
    }

    @Test func leavingFoldsItBackAtOnceAndTheColumnIsThere() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                // On it, it stays; off it over the page, it goes back at the first look.
                let card = root.sidebarContainer.frame
                pointer(at: NSPoint(x: card.midX, y: card.midY), in: root)
                #expect(root.isSidebarFloatingVisible)
                root.debugEdgePointer(NSPoint(x: 700, y: 300))
                let later = ProcessInfo.processInfo.systemUptime + 5
                root.followPointer(at: later)
                #expect(!root.isSidebarFloatingVisible, "at once")
                // The column again once its edge is home.
                pump(Tokens.Motion.columnTuck.duration + 0.2)
                root.layoutSubtreeIfNeeded()
                #expect(sidebar.isFolded && !sidebar.isWidened)
                #expect(root.sidebarContainer.frame == root.columnFrame)
                root.debugEdgePointer(nil)
            }
        }
    }

    /// Left and right, with the lights and as in full screen without them, with favorites and without.
    nonisolated static let layouts: [(onRight: Bool, lights: Bool, favorites: Bool)] = [false, true].flatMap { right in
        [true, false].flatMap { lights in [true, false].map { (right, lights, $0) } }
    }

    /// Widened, the column is the column with names and nothing at all moves: every item that shows at rest (the
    /// lights, or the toggle in their place, the tiles, the hairlines and the foot) has the same frame, the
    /// sidebar from the window's edge and its whole height, each row's title beside its icon (#1010).
    @Test(arguments: layouts)
    func wideningMovesNothing(_ onRight: Bool, _ hasLights: Bool, _ favorites: Bool) throws {
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                if !favorites { clearFavorites() }
                let root = controller.root, sidebar = controller.sidebar, window = controller.browserWindow
                fold(controller)
                @MainActor func frames() -> [String: NSRect] {
                    var found: [String: NSRect] = [:]
                    func add(_ name: String, _ view: NSView?) { if let view, !view.isHiddenOrHasHiddenAncestor { found[name] = view.convert(view.bounds, to: nil) } }
                    if hasLights { for (i, kind) in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].enumerated() { add("light \(i)", window.standardWindowButton(kind)) } }
                    for (name, button) in zip(["back", "forward", "reload", "toggle"], topButtons(sidebar)) { add(name, button) }
                    add("address", sidebar.address)
                    for (i, tile) in sidebar.favorites.subviews.compactMap({ $0 as? FavoriteTile }).filter({ $0.frame.width > 0 }).enumerated() {
                        add("favorite \(i)", tile.subviews.first { $0 is FaviconView })
                    }
                    for (i, row) in sidebar.list.subviews.compactMap({ $0 as? SidebarRowView }).filter({ !$0.isHidden && $0.frame.height > 0 }).sorted(by: { $0.frame.minY < $1.frame.minY }).enumerated() {
                        for (k, icon) in row.subviews.compactMap({ $0 as? FaviconView }).filter({ !$0.isHidden }).sorted(by: { $0.frame.minY < $1.frame.minY }).enumerated() { add("row \(i) icon \(k)", icon) }
                        let frame = row.convert(row.bounds, to: nil)
                        found["row \(i)"] = NSRect(x: 0, y: frame.minY, width: 0, height: frame.height)
                    }
                    for (i, line) in sidebar.list.subviews.compactMap({ $0 as? SeparatorRowView }).filter({ !$0.isHidden }).enumerated() {
                        found["line \(i)"] = NSRect(x: 0, y: line.convert(line.bounds, to: nil).midY, width: 0, height: 0)
                    }
                    add("space", sidebar.foldedSpaceButton)
                    add("downloads", sidebar.downloadsButton)
                    return found
                }
                settle(controller)
                if !hasLights { withoutLights(controller) }
                let rested = frames()
                try #require(rested.count >= 8, "\(rested.keys.sorted())")
                // Of the controls, only the toggle, and only where the lights aren't.
                #expect(Set(["back", "forward", "reload", "toggle", "address"]).intersection(rested.keys) == (hasLights ? [] : ["toggle"]))
                #expect(favorites == (rested["favorite 0"] != nil))
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible && sidebar.isWidened)
                settle(controller)
                if !hasLights { withoutLights(controller) }
                let widened = frames()
                #expect(Set(widened.keys).subtracting(rested.keys) == (hasLights ? ["back", "forward", "reload", "toggle", "address"] : ["back", "forward", "reload", "address"]))
                for (name, frame) in rested { #expect(widened[name] == frame, "\(name): \(frame) at rest, \(String(describing: widened[name])) widened") }
                // From the window's edge, its whole height, as wide as the sidebar, on the window's own ground.
                #expect(root.sidebarContainer.frame == NSRect(x: onRight ? root.bounds.maxX - root.sidebarWidth : 0, y: 0, width: root.sidebarWidth, height: root.bounds.height), "\(root.sidebarContainer.frame)")
                #expect(!root.sidebarContainer.isFloating)
                // Each row with its title beside its icon; no space name.
                let single = try #require(sidebar.list.row(for: tabs[2]) as? TabRowView)
                #expect(!single.title.isHidden && single.title.stringValue == "News")
                if onRight { #expect(single.title.frame.maxX <= single.icon.frame.minX && single.icon.frame.minX - single.title.frame.maxX < 12, "\(single.title.frame) \(single.icon.frame)") }
                else { #expect(single.title.frame.minX >= single.icon.frame.maxX, "\(single.title.frame) \(single.icon.frame)") }
                let headers = sidebar.list.subviews.filter { $0 is SpaceHeaderView && !$0.isHidden }
                #expect(headers.isEmpty)
                // Back: the column again, as it was.
                pointer(at: NSPoint(x: 500, y: 300), in: root)
                settle(controller)
                if !hasLights { withoutLights(controller) }
                #expect(!root.isSidebarFloatingVisible && !sidebar.isWidened)
                #expect(frames() == rested)
                root.debugEdgePointer(nil)
            }
        }
    }

    /// Widened with the pointer on the list, Clear stands at the end of the hairline above the tabs, takes its own
    /// presses and closes tabs; no row moves for it, and the column at rest has none. The hairline is midway between
    /// the tiles either side. Under a pinned page, right under the favorites and with neither, all of it shows.
    @Test(arguments: [false, true], ["pinned", "favorites", "nothing"])
    func widenedClearStandsAtTheHairlinesEnd(_ onRight: Bool, _ above: String) throws {
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                if above == "pinned" { _ = Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/icons/Pinned")!, title: "Pinned", to: controller.tabManager.currentSpaceID) }
                if above == "nothing" { clearFavorites() }
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar, list = sidebar.list, content = try #require(controller.browserWindow.contentView)
                defer { root.debugEdgePointer(nil); list.debugHover(false) }
                // A window that isn't up gets no clicks.
                controller.window?.orderFrontRegardless()
                settle(controller)
                let separator = try #require(list.subviews.compactMap { $0 as? SeparatorRowView }.first)
                let clear = separator.clearButton
                @MainActor func rows() -> [NSRect] {
                    list.subviews.filter { $0 is SidebarRowView && !$0.isHidden && $0.frame.height > 0 }.map(\.frame).sorted { $0.minY < $1.minY }
                }
                let line = try #require(separator.subviews.first { $0 is ColorView })
                #expect(line.isHidden == (above == "nothing"), "no hairline with nothing above to part")
                // What's above it: a pinned page in the list, or the last favorite over the list.
                let tiles = sidebar.favorites.convert(sidebar.favorites.bounds, to: list).maxY
                @MainActor func isCentered() -> Bool {
                    guard above != "nothing" else { return true }
                    let y = line.convert(line.bounds, to: list).midY
                    let over = above == "pinned" ? rows().last(where: { $0.maxY <= y }) : NSRect(x: 0, y: tiles - 1, width: 1, height: 1)
                    guard let above = over, let below = rows().first(where: { $0.minY >= y }) else { return false }
                    return abs((y - above.maxY) - (below.minY - y)) <= 0.5
                }
                #expect(isCentered())
                list.debugHover(true)
                pump(0.4)
                #expect(clear.isHidden && clear.alphaValue == 0, "none in the column")
                let rested = rows().map { [$0.minY, $0.maxY] }
                rest(on: middle(try #require(list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible && sidebar.isWidened)
                list.debugHover(true)
                settle(controller)
                #expect(!clear.isHidden && clear.alphaValue == 1)
                #expect(rows().map { [$0.minY, $0.maxY] } == rested, "nothing moves for it")
                #expect(isCentered())
                let frame = clear.convert(clear.bounds, to: list), rule = line.convert(line.bounds, to: list)
                // All of it shows: the list's top edge cuts none of it, and it lies over no row or tile.
                #expect(list.visibleRect.contains(frame), "\(frame) cut off in \(list.visibleRect)")
                #expect(!rows().contains { $0.insetBy(dx: 0, dy: 0.5).intersects(frame) }, "\(frame) over a row")
                if above == "favorites" { #expect(frame.minY >= tiles - 0.5, "\(frame) over the tiles, which end at \(tiles)") }
                #expect(abs(frame.midY - rule.midY) <= 0.5, "\(frame) \(rule)")
                #expect(sidebar.debugWidenedParts.names.contains { $0 === clear }, "it fades with the names going back")
                #expect(onRight ? frame.minX == 0 && rule.minX >= frame.maxX : frame.maxX == list.bounds.width && rule.maxX <= frame.minX, "\(frame) \(rule)")
                // All of it is its own, the parts over the rows beside it too.
                for y in [frame.minY + 1, frame.midY, frame.maxY - 1, frame.maxY + 1] {
                    let point = list.convert(NSPoint(x: frame.midX, y: y), to: nil)
                    #expect(content.hitTest(content.superview?.convert(point, from: nil) ?? point) === clear, "\(y) in \(frame)")
                }
                let manager = controller.tabManager, count = manager.tabs(in: manager.currentSpaceID).count
                // Just past it, where the press is still its own.
                let press = list.convert(NSPoint(x: frame.midX, y: frame.maxY + 1), to: nil)
                try send(.leftMouseDown, at: press, in: controller)
                try send(.leftMouseUp, at: press, in: controller)
                // Each page is asked before it closes, once its process is up.
                let start = Date()
                while manager.tabs(in: manager.currentSpaceID).count == count, Date().timeIntervalSince(start) < 5 { pump(0.05) }
                #expect(manager.tabs(in: manager.currentSpaceID).count < count)
                // Back in the column, none.
                pointer(at: NSPoint(x: 500, y: 300), in: root)
                settle(controller)
                #expect(!sidebar.isWidened && clear.isHidden)
            }
        }
    }

    /// Widened, the top row and the address are where the open sidebar has them: the first light, Back, Forward, Reload
    /// and the address on the same lines, the three and the address's far end at the same places across, the toggle
    /// right after the lights in both. On the right the row is mirrored. The first tile stays where it is at rest.
    @Test(arguments: [false, true], [false, true])
    func besideTheLightsTheRowsAreWhereTheOpenSidebarHasThem(_ onRight: Bool, _ favorites: Bool) throws {
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                if !favorites { clearFavorites() }
                let root = controller.root, sidebar = controller.sidebar
                defer { root.debugEdgePointer(nil) }
                settle(controller)
                @MainActor func frame(_ view: NSView) -> NSRect { view.convert(view.bounds, to: nil) }
                let close = try #require(controller.browserWindow.standardWindowButton(.closeButton))
                let open = topButtons(sidebar).map(frame), openAddress = frame(sidebar.address), openLight = frame(close)
                fold(controller)
                settle(controller)
                #expect(frame(close).midY == openLight.midY, "the first light keeps its line")
                let restedTile = try firstTile(sidebar)
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                settle(controller)
                let buttons = topButtons(sidebar).map(frame), address = frame(sidebar.address), lights = try lights(controller)
                #expect(buttons.map(\.midY) == open.map(\.midY), "\(buttons) open \(open)")
                #expect(address.minY == openAddress.minY && address.maxY == openAddress.maxY, "\(address) open \(openAddress)")
                let card = root.convert(root.sidebarContainer.frame, to: nil), column = Tokens.Sidebar.foldedWidth
                if onRight {
                    let mirrored = zip(buttons[0...2], open[0...2].reversed()).allSatisfy { $0.minX - card.minX == card.maxX - $1.maxX }
                    #expect(mirrored, "\(buttons) open \(open)")
                    #expect(address.minX == openAddress.minX && address.maxX == card.maxX - column)
                    #expect(buttons[3].maxX == address.maxX && buttons[3].minX > buttons[2].maxX, "\(buttons)")
                } else {
                    #expect(Array(buttons[0...2]) == Array(open[0...2]), "\(buttons) open \(open)")
                    #expect(address.maxX == openAddress.maxX && address.minX == card.minX + column)
                    #expect(buttons[3].minX == address.minX && buttons[3].maxX < buttons[0].minX, "\(buttons)")
                }
                #expect(try firstTile(sidebar).maxY == restedTile.maxY)
                #expect(min(address.minY, lights.minY) - restedTile.maxY == Tokens.Sidebar.foldedHeadGap)
            }
        }
    }

    /// Beside the lights each button is only its own size: it takes the press, the hover and its own menu, dimmed as
    /// ever when it can't be pressed; between them a press is the window's; the keyboard goes through them in order.
    @Test(arguments: [false, true])
    func besideTheLightsTheButtonsAreTheOpenSidebars(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar, window = controller.browserWindow
                defer { root.debugEdgePointer(nil); MenuPanel.current?.close(animated: false) }
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                settle(controller)
                let buttons = topButtons(sidebar), content = try #require(window.contentView)
                for button in buttons {
                    #expect(button.superview === sidebar && button.frame.size == NSSize(width: Tokens.Sidebar.button, height: Tokens.Sidebar.button) && !button.isInert)
                    #expect(button.toolTip?.isEmpty == false && button.accessibilityLabel()?.isEmpty == false)
                    let was = button.onClick, able = button.isEnabled
                    var pressed = 0
                    button.onClick = { _ in pressed += 1 }
                    defer { button.onClick = was; button.isEnabled = able }
                    let point = middle(button)
                    #expect(content.hitTest(content.superview?.convert(point, from: nil) ?? point) === button)
                    #expect(window.debugTitlebarTarget(at: point) === button, "under the title bar's band the press is still its own")
                    button.isEnabled = true
                    try send(.leftMouseDown, at: point, in: controller)
                    #expect(button.isPressed)
                    try send(.leftMouseUp, at: point, in: controller)
                    #expect(pressed == 1, "\(button.toolTip ?? ""): \(pressed)")
                    button.isEnabled = false
                    try send(.leftMouseDown, at: point, in: controller)
                    try send(.leftMouseUp, at: point, in: controller)
                    #expect(pressed == 1, "off: \(button.toolTip ?? "")")
                }
                #expect(sidebar.backButton.holdOpensMenu && sidebar.forwardButton.holdOpensMenu && buttons.filter(\.drawsMenu).count == 3)
                #expect(sidebar.sidebarButton.holdOpensMenu && root.topBar.sidebarButton.holdOpensMenu)
                // The toggle's own three forms.
                try send(.rightMouseDown, at: middle(sidebar.sidebarButton), in: controller)
                #expect(MenuPanel.current?.itemTitles.count == 3, "\(MenuPanel.current?.itemTitles ?? [])")
                #expect(root.isSidebarFloatingVisible)
                MenuPanel.current?.close(animated: false)
                // Reload is Stop while the page loads.
                sidebar.reloadButton.symbol = "xmark"
                #expect(!sidebar.reloadButton.isHidden)
                // Between the toggle and the row's other buttons, the window's own ground.
                let near = onRight ? sidebar.reloadButton : sidebar.backButton
                let between = NSPoint(x: (middle(near).x + middle(sidebar.sidebarButton).x) / 2, y: middle(near).y)
                #expect(content.hitTest(content.superview?.convert(between, from: nil) ?? between) === sidebar && window.debugTitlebarTarget(at: between) == nil)
                // The address takes its presses too.
                #expect((window.debugTitlebarTarget(at: middle(sidebar.address)))?.isDescendant(of: sidebar.address) == true)
                // Tab, from the first of them on: the row, then the address.
                let access = InteractiveView.debugKeyboardAccess
                InteractiveView.debugKeyboardAccess = true
                defer { InteractiveView.debugKeyboardAccess = access }
                buttons.forEach { $0.isEnabled = true }
                let row = buttons.sorted { $0.frame.minX < $1.frame.minX }
                var stop: NSView? = row[0]
                for next in row.dropFirst() {
                    stop = stop?.nextValidKeyView
                    #expect(stop === next, "\((stop as? IconButton)?.toolTip ?? "\(String(describing: stop))") for \(next.toolTip ?? "")")
                }
                #expect(stop?.nextValidKeyView?.isDescendant(of: sidebar.address) == true, "\(String(describing: stop?.nextValidKeyView))")
                // Back in the column none is left hovered, and none is in the way.
                pointer(at: NSPoint(x: 500, y: 300), in: root)
                settle(controller)
                #expect(buttons.allSatisfy { $0.isHidden && !$0.isHovered && !$0.isPressed })
                // Unfolded, they're the open sidebar's again.
                root.setSidebarForm(.full, animated: false)
                settle(controller)
                #expect(buttons.allSatisfy { !$0.isHiddenOrHasHiddenAncestor })
            }
        }
    }

    /// The tips are the open sidebar's while the column is widened, and none at rest: the page's buttons and the toggle,
    /// the address's and a row's ×. What has its name drawn beside it says it once: a favorite keeps only its note, and
    /// the foot's buttons none.
    @Test func widenedTheButtonsHaveTheirTips() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let sidebar = controller.sidebar, list = sidebar.list
                defer { controller.root.debugEdgePointer(nil) }
                func tip(_ view: InteractiveView) -> String { view.view(view, stringForToolTip: 0, point: .zero, userData: nil) }
                let row = try #require(list.row(for: tabs[2]) as? TabRowView)
                let favorite = try #require(sidebar.favorites.subviews.compactMap { $0 as? FavoriteTile }.first { $0.bookmark?.title == "Mail" })
                let page = Tab(url: favorite.bookmark?.url, title: "Mail", spaceID: tabs[0].spaceID)
                favorite.track(page)
                // A server on this Mac: Developer Mode's line comes first.
                let note = [TabRowView.developerTip(for: page.url), try #require(page.notLoadedNote)].joined(separator: "\n")
                #expect(favorite.toolTip == "Mail\n\(note)")
                let buttons: [InteractiveView] = topButtons(sidebar) + [sidebar.address.siteControlsButton, sidebar.address.saveButton, row.closeButton]
                #expect((buttons + [favorite, sidebar.downloadsButton]).allSatisfy { tip($0).isEmpty }, "at rest")
                rest(on: middle(row), in: controller)
                try #require(sidebar.isWidened)
                settle(controller)
                favorite.track(page)
                for button in buttons { #expect(tip(button) == button.toolTip && !tip(button).isEmpty, "\(button.toolTip ?? "")") }
                #expect(tip(favorite) == note)
                #expect(tip(sidebar.downloadsButton).isEmpty)
            }
        }
    }

    /// Over the empty card the widened column's edge is drawn, a hairline and a shadow on the card's side, the window's
    /// height; beside a page there's none, one still loading too, and a page opened meanwhile takes over from it, the
    /// line fading (#1010).
    @Test(.animationsOn, arguments: [false, true])
    func overTheSpacesSurfaceTheWidenedEdgeIsDrawn(_ onRight: Bool) async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = saved
        arguments["addressBarPlace"] = "off"
        arguments["sidebarOnRight"] = onRight
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain); Tokens.Contrast.debugOverride = nil }
        let (controller, manager, _, close) = try foldedWindow(["GitHub"], frame: NSRect(x: -6000, y: 200, width: 1000, height: 640))
        defer { close() }
        if onRight { controller.root.setSidebarOnRight(true, animated: false) }
        let root = controller.root, line = root.debugWidenedLine
        defer { root.debugEdgePointer(nil) }
        @MainActor func widen(_ out: Bool) {
            root.debugEdgePointer(NSPoint(x: out ? (onRight ? root.bounds.maxX - 20 : 20) : root.bounds.midX, y: 300))
            root.reveal(out)
        }
        // A space with no page open.
        manager.switchToSpace(Library.shared.addSpace(name: "Bare", color: .slate).id)
        #expect(await until(10) { root.isEmpty })
        settle(controller)
        try #require(root.card.showsFrame)
        #expect(line.debugPieces.isEmpty, "none at rest: the column and the card are one surface")
        widen(true)
        #expect(line.debugPieces.count == 1 && line.layer?.animation(forKey: "travel") != nil && line.layer?.animation(forKey: "fade") != nil, "with the edge from the start")
        #expect(root.subviews.firstIndex(of: line)! < root.subviews.firstIndex(of: root.sidebarContainer)! && root.subviews.firstIndex(of: line)! > root.subviews.firstIndex(of: root.card)!)
        settle(controller)
        let edge = onRight ? root.floatingFrame.minX : root.floatingFrame.maxX
        let piece = try #require(line.debugPieces.first)
        let width = max(WidenedEdgeView.reach, root.card.currentCornerRadius + Tokens.Metric.hairline)
        #expect(piece.frame == NSRect(x: onRight ? edge - width : edge, y: 0, width: width, height: root.bounds.height), "\(piece.frame) at \(edge)")
        #expect(piece.line == root.cgColor(Tokens.Color.panelEdge))
        let path = try #require(line.debugOutline)
        let radius = root.card.currentCornerRadius
        let side = onRight ? piece.frame.width : 0
        let tip = side + (onRight ? -radius : radius)
        #expect(radius > 0)
        #expect(abs(path.boundingBoxOfPath.width - radius) < 0.01)
        #expect(abs(path.boundingBoxOfPath.height - root.bounds.height) < 0.01)
        let stroke = path.copy(strokingWithWidth: 1, lineCap: .round, lineJoin: .round, miterLimit: 1)
        for y in [CGFloat.zero, root.bounds.height] {
            #expect(stroke.contains(CGPoint(x: tip, y: y)))
            #expect(!stroke.contains(CGPoint(x: side, y: y)))
        }
        #expect(stroke.contains(CGPoint(x: side, y: root.bounds.midY)))
        #expect(root.hitTest(NSPoint(x: piece.frame.midX, y: 300)).map { !$0.isDescendant(of: line) } ?? true, "presses go to the page")
        // Stronger with Increase Contrast.
        Tokens.Contrast.debugOverride = true
        line.viewDidChangeEffectiveAppearance()
        #expect((line.debugPieces.first?.line?.alpha ?? 0) > (piece.line?.alpha ?? 1))
        Tokens.Contrast.debugOverride = nil
        line.viewDidChangeEffectiveAppearance()
        // Home: gone with the edge.
        widen(false)
        #expect((line.layer?.animation(forKey: "fade") as? CABasicAnimation)?.toValue as? Int == 0)
        settle(controller)
        #expect(line.isHidden && line.debugPieces.isEmpty)
        // A page opened while the sidebar is out: its card's own edge is there at once, the line fading over it.
        widen(true)
        settle(controller)
        #expect(line.debugPieces.count == 1)
        let tab = manager.newTab(url: address.appendingPathComponent("d0e8ff/never"), select: true)
        root.layoutSubtreeIfNeeded()
        #expect(!tab.pageShows && PageSurfaceTests.isSolid(root.card, for: tab))
        #expect(line.debugPieces.isEmpty && !line.isHidden)
        #expect(line.layer?.sublayers?.contains { $0.animation(forKey: "show") != nil } == true, "it fades")
        #expect(root.card.layer?.mask?.name == BrowserRootView.cutKey, "the page cut back all along")
        try await Task.sleep(for: .milliseconds(300))
        widen(false)
        settle(controller)
        widen(true)
        #expect(line.debugPieces.isEmpty, "none beside a page still loading")
        _ = tab.load(address.appendingPathComponent("ffe0c0"))
        #expect(await until(10) { tab.pageShows })
        #expect(line.debugPieces.isEmpty, "none beside a drawn page")
        settle(controller)
        widen(false)
        settle(controller)
    }

    /// Developer Mode's bar has a page's tools alone: the folded column keeps its lights, and widened its buttons and
    /// address, none of them twice or one over another.
    @Test func underABarOfToolsTheColumnKeepsItsOwn() async throws {
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        try await withFolded { controller, _ in
            let root = controller.root, sidebar = controller.sidebar
            defer { root.debugEdgePointer(nil) }
            let first = try firstTile(sidebar)
            _ = controller.tabManager.newTab(url: address.appendingPathComponent("ffe0c0"), select: true)
            #expect(await until(5) { root.chromeBarShown })
            settle(controller)
            try #require(root.chromeBarShown && !root.barHoldsAddress, "a site on this Mac has Developer Mode's bar")
            #expect(controller.browserWindow.trafficLightsColumn != nil && sidebar.trafficLightsWidth > 0 && sidebar.sidebarButton.isHidden)
            #expect(root.topBar.sidebarButton.isHidden && root.topBar.chrome.trafficLightsWidth == 0, "neither in the bar")
            #expect(try firstTile(sidebar).maxY == first.maxY)
            rest(on: middle(sidebar.downloadsButton), in: controller)
            settle(controller)
            try #require(sidebar.isWidened)
            let block = try lights(controller)
            #expect(topButtons(sidebar).allSatisfy { !$0.isHidden && !$0.convert($0.bounds, to: nil).intersects(block) })
        }
    }

    /// Under the bar above the page the widened column has names alone, and the bar and what's in it end at its edge.
    @Test func widenedUnderTheBarNothingOfItShowsThrough() throws {
        try with(["addressBarPlace": "always"]) {
            try window { controller, tabs in
                controller.placeAddress()
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                defer { root.debugEdgePointer(nil) }
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                settle(controller)
                #expect(sidebar.sidebarButton.isHidden && sidebar.address.superview !== sidebar && topButtons(sidebar).prefix(3).allSatisfy { !$0.isHidden && $0.isDescendant(of: root.topBar) })
                let mask = try #require(root.topBar.layer?.mask as? CAShapeLayer), path = try #require(mask.path)
                #expect(abs(root.convert(path.boundingBox, from: root.topBar).minX - root.sidebarWidth) <= 0.5, "\(root.convert(path.boundingBox, from: root.topBar)) \(root.sidebarWidth)")
                // Moved into the sidebar and back out while folded, none of them stays put away.
                #expect(sidebar.addressButtons.allSatisfy { !$0.isHidden })
            }
        }
    }

    /// An Autohide bar away took the lights with it: the widened column has them in its top row on either side, whole and
    /// clear of its first tile.
    @Test(arguments: [false, true])
    func widenedWithAnAutohideBarAwayTheColumnHasTheLights(_ onRight: Bool) throws {
        try with(["addressBarPlace": "autohide", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                controller.placeAddress()
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar, window = controller.browserWindow
                try #require(root.autohidesBar)
                root.setBarOffset(root.autohideTravel(at: 0), animated: false)
                settle(controller)
                try #require(!root.barOnScreen && window.trafficLightsHidden)
                defer { root.debugEdgePointer(nil) }
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                settle(controller)
                let origin = try #require(window.trafficLightOrigin), metrics = window.chromeMetrics
                let lights = NSRect(x: origin.x, y: origin.y, width: metrics.trafficLightsWidth, height: metrics.trafficLightHeight)
                let column = root.sidebarContainer.frame
                let first = try #require(sidebar.favorites.subviews.compactMap { $0 as? FavoriteTile }.filter { $0.frame.width > 0 }.map { root.convert($0.bounds, from: $0) }.min { $0.minY < $1.minY })
                #expect(!window.trafficLightsHidden && window.trafficLightsColumn == nil)
                #expect(column.contains(lights), "\(lights) in \(column)")
                #expect(!lights.intersects(first), "\(lights) on the first tile \(first)")
            }
        }
    }

    /// Widened, a split is one row with a line a page: each page's own title beside its icon, and on the line pointed
    /// at that page's own × at the row's end, where a row's is; never one name or one × for the lot.
    @Test(arguments: [false, true])
    func aWidenedSplitHasALineAPage(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                let third = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: "Maps")
                controller.tabManager.makeSplit(tabs[0], with: third)
                controller.tabManager.select(tabs[2])
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                let split = try #require(sidebar.list.row(for: tabs[0]) as? TabRowView)
                let pages = 1 + controller.tabManager.partners(of: tabs[0]).count
                try #require(pages >= 2)
                @MainActor func icons() -> [NSRect] {
                    split.subviews.compactMap { $0 as? FaviconView }.filter { !$0.isHidden }.map { $0.convert($0.bounds, to: nil) }.sorted { $0.maxY > $1.maxY }
                }
                let rested = icons()
                try #require(rested.count == pages)
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible && sidebar.isWidened)
                settle(controller)
                #expect(icons() == rested, "\(icons()) \(rested)")
                #expect(split.frame.height == Tokens.Sidebar.foldedTile * CGFloat(pages) + Tokens.Sidebar.foldedGap * CGFloat(pages - 1))
                // A title a page, each on its icon's line and beside it, in the row's font.
                let titles = split.subviews.compactMap { $0 as? Label }.filter { !$0.isHidden && !$0.stringValue.isEmpty }
                    .sorted { $0.convert($0.bounds, to: nil).maxY > $1.convert($1.bounds, to: nil).maxY }
                #expect(titles.count == pages && Set(titles.map(\.stringValue)).count == pages, "\(titles.map(\.stringValue))")
                for (title, icon) in zip(titles, rested) {
                    let frame = title.convert(title.bounds, to: nil)
                    #expect(abs(frame.midY - icon.midY) <= 2, "\(title.stringValue): \(frame) \(icon)")
                    if onRight { #expect(frame.maxX <= icon.minX) } else { #expect(frame.minX >= icon.maxX) }
                    #expect(title.font == Tokens.Font.sidebarRow())
                }
                // The hairline between two pages runs from the row's inset to its end, under the names too.
                let hairlines = split.subviews.filter { !$0.isHidden && $0.subviews.isEmpty && $0.frame.height <= 1.5 && $0.frame.width > Tokens.Sidebar.foldedTile }
                #expect(hairlines.count == pages - 1, "\(hairlines.map(\.frame))")
                for line in hairlines {
                    if onRight { #expect(line.frame.minX == 0 && line.frame.maxX == split.bounds.width - Tokens.Space.x2, "\(line.frame)") }
                    else { #expect(line.frame.minX == Tokens.Space.x2 && line.frame.maxX == split.bounds.width, "\(line.frame)") }
                    #expect(sidebar.debugWidenedParts.wide.contains { $0 === line }, "it reaches with the edge")
                }
                // Pointed at each line in turn: exactly one ×, on that line, at the row's end.
                #expect(split.closeButton.isHidden, "none at rest")
                for (line, icon) in rested.enumerated() {
                    split.touchReveal(at: split.convert(NSPoint(x: icon.midX, y: icon.midY), from: nil))
                    split.layoutSubtreeIfNeeded()
                    #expect(!split.closeButton.isHidden, "line \(line)")
                    let close = split.closeButton.convert(split.closeButton.bounds, to: nil), row = split.convert(split.bounds, to: nil)
                    #expect(abs(close.midY - icon.midY) <= 1, "line \(line): \(close) \(icon)")
                    let inset = TabRowView.buttonEdge
                    if onRight { #expect(abs(close.minX - row.minX - inset) <= 0.5, "\(close) \(row)") } else { #expect(abs(row.maxX - close.maxX - inset) <= 0.5, "\(close) \(row)") }
                    #expect(icons() == rested)
                }
                root.debugEdgePointer(nil)
            }
        }
    }

    /// A group of four folded from the open sidebar, where its narrow parts have the small ×, has a row's × on each line
    /// once widened (#1057).
    @Test func aGroupFoldedFromTheOpenSidebarHasARowsClose() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                let manager = controller.tabManager
                let pages = ["Maps", "Notes", "Music", "Photos"].map { manager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: $0) }
                manager.makeGroup(pages, shape: TileShape(regions: [.topLeft, .topRight, .bottomLeft, .bottomRight], column: 0.5, row: 0.5))
                manager.select(tabs[2])
                settle(controller)
                let root = controller.root, sidebar = controller.sidebar
                let group = try #require(sidebar.list.row(for: pages[0]) as? TabRowView)
                try #require(group.pages.count == 4)
                group.touchReveal(at: NSPoint(x: 10, y: group.bounds.midY))
                group.layoutSubtreeIfNeeded()
                try #require(group.closeButton.frame.width == Tokens.Sidebar.favoriteClose, "the small × while open")
                fold(controller)
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(sidebar.isWidened && sidebar.list.row(for: pages[0]) === group)
                settle(controller)
                let icon = try #require(group.subviews.compactMap { $0 as? FaviconView }.filter { !$0.isHidden }.map(\.frame).min { $0.minY < $1.minY })
                group.touchReveal(at: NSPoint(x: icon.midX, y: icon.midY))
                group.layoutSubtreeIfNeeded()
                let close = group.closeButton
                #expect(!close.isHidden && close.frame.size == NSSize(width: Tokens.Sidebar.rowButton, height: Tokens.Sidebar.rowButton))
                #expect(close.frame.maxX == group.bounds.width - TabRowView.buttonEdge && abs(close.frame.midY - icon.midY) <= 0.5, "\(close.frame) \(icon)")
                #expect(!close.showsFillAtRest && close.layer?.borderWidth == 0)
                root.debugEdgePointer(nil)
            }
        }
    }

    /// A row that becomes a split while widened, or is made for one, stacks a line a page as any split does (#1028).
    @Test func aSplitMadeWhileWidenedHasALineAPage() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar, manager = controller.tabManager
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible && sidebar.isWidened)
                let maps = manager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: "Maps")
                manager.makeSplit(tabs[2], with: maps)
                manager.select(tabs[2])
                settle(controller)
                try #require(sidebar.isWidened)
                let row = try #require(sidebar.list.row(for: tabs[2]) as? TabRowView)
                #expect(row.isSplit && row.iconOnly && row.stacksTitles)
                let icons = row.subviews.compactMap { $0 as? FaviconView }.filter { !$0.isHidden }.map { $0.convert($0.bounds, to: nil) }
                #expect(icons.count == 2 && Set(icons.map(\.midY)).count == 2, "\(icons)")
                #expect(row.frame.height == Tokens.Sidebar.foldedTile * 2 + Tokens.Sidebar.foldedGap)
                root.debugEdgePointer(nil)
            }
        }
    }

    /// A split you're not on rests on one fill, a closed split favorite's, in the column and widened, and all of it
    /// lights under the pointer; a tab of one page and the open sidebar's split have none (#1028).
    @Test func aSplitRestsOnOneFill() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                let maps = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: "Maps")
                controller.tabManager.select(tabs[2])
                settle(controller)
                let list = controller.sidebar.list
                @MainActor func fill(_ tab: Tab, is color: NSColor?) -> Bool {
                    guard let layer = list.row(for: tab)?.layer else { return false }
                    return CALayer.sameColor(layer.backgroundColor, color.map { list.cgColor($0) })
                }
                #expect(fill(tabs[0], is: nil), "the open sidebar")
                fold(controller)
                #expect(fill(tabs[0], is: Tokens.Chrome.tile) && fill(maps, is: nil), "the column")
                rest(on: middle(try #require(list.row(for: tabs[2]))), in: controller)
                try #require(controller.sidebar.isWidened)
                settle(controller)
                #expect(fill(tabs[0], is: Tokens.Chrome.tile) && fill(maps, is: nil), "widened")
                let split = try #require(list.row(for: tabs[0]) as? TabRowView)
                split.isHovered = true
                split.debugPoint(atPart: 1)
                #expect(fill(tabs[0], is: Tokens.Chrome.hover), "a page pointed at")
                split.isHovered = false
                split.debugPoint(atPart: nil)
                #expect(fill(tabs[0], is: Tokens.Chrome.tile))
                // A pinned one with its pages loaded has a loaded tile's fill, never fainter than a closed one's.
                split.showsOpenCard = true
                #expect(fill(tabs[0], is: Tokens.Chrome.tileWash(.rest, on: split.washGrounds)))
                split.showsOpenCard = false
                #expect(fill(tabs[0], is: Tokens.Chrome.tile))
                // Chosen, it has the card alone: nothing under it while the card slides there.
                split.holdsCardBack = true
                split.isSelected = true
                #expect(fill(tabs[0], is: nil))
                split.holdsCardBack = false
                #expect(fill(tabs[0], is: Tokens.Chrome.card))
                controller.root.debugEdgePointer(nil)
            }
        }
    }

    /// ⌘ held while widened: a split's row has its number too, at the end of the line of the page it opens (#1057).
    @Test(arguments: [false, true])
    func widenedASplitHasItsNumber(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                fold(controller)
                let sidebar = controller.sidebar, hints = try #require(controller.numberHints)
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(sidebar.isWidened)
                settle(controller)
                hints.debugShow()
                sidebar.layoutSubtreeIfNeeded()
                let split = try #require(sidebar.list.row(for: tabs[0]) as? TabRowView)
                split.layoutSubtreeIfNeeded()
                try #require(split.stacksTitles && split.number != nil)
                let hint = try #require(split.subviews.compactMap { $0 as? NumberHintView }.first).frame
                let icon = try #require(split.subviews.compactMap { $0 as? FaviconView }.map(\.frame).first { split.half(at: NSPoint(x: $0.midX, y: $0.midY)) == 0 })
                #expect(hint.height == NumberHintView.height && abs(hint.midY - icon.midY) <= 0.5, "\(hint) \(icon)")
                #expect(abs((onRight ? hint.minX : split.bounds.width - hint.maxX) - TabRowView.buttonEdge) <= 0.5, "\(hint)")
                // Its title ends before it.
                let title = split.title.frame
                #expect(!split.title.isHidden && (onRight ? title.minX >= hint.maxX : title.maxX <= hint.minX), "\(title) \(hint)")
                hints.hide()
                controller.root.debugEdgePointer(nil)
            }
        }
    }

    /// The column going back with ⌘ still held takes the numbers with it: none stays on a tile (#1057).
    @Test func tuckedTheTilesKeepNoNumbers() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar, hints = try #require(controller.numberHints)
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(sidebar.isWidened)
                hints.debugShow()
                @MainActor func numbers() -> [Int] { sidebar.favorites.subviews.compactMap { ($0 as? FavoriteTile)?.number } }
                try #require(!numbers().isEmpty)
                root.debugEdgePointer(nil)
                root.reveal(false)
                root.debugFinishTravel()
                settle(controller)
                try #require(!sidebar.isWidened)
                #expect(!hints.isShown && numbers().isEmpty)
                #expect((sidebar.list.row(for: tabs[0]) as? TabRowView)?.number == nil)
            }
        }
    }

    /// ⌃ held shows the spaces' numbers over their keys, and none over the widened column, which has no keys for them
    /// (#1057).
    @Test func widenedNoSpaceNumbersShow() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                let sidebar = controller.sidebar, hints = try #require(controller.numberHints)
                hints.debugShowSpaces()
                #expect(sidebar.showsSpaceNumbers, "the open sidebar has them")
                hints.hideSpaces()
                fold(controller)
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(sidebar.isWidened)
                hints.debugShowSpaces()
                #expect(!hints.areSpacesShown && !sidebar.showsSpaceNumbers)
                controller.root.debugEdgePointer(nil)
            }
        }
    }

    /// A split favorite widened: one row with a line a page, each page's own name beside its icon, the icons where the
    /// column has them, and the page's × where a row has its, at the line's end; no × on the corner (#1010).
    @Test(arguments: [(2, false), (3, false), (4, false), (2, true), (4, true)])
    func aWidenedSplitFavoriteHasALineAPage(count: Int, onRight: Bool) throws {
        let side = Tokens.Sidebar.foldedTile, across: CGFloat = 228
        let pages = (0..<count).map { Bookmark(url: URL(string: "https://example.com/\($0)")!, title: "Page \($0)") }
        let grid = FavoritesView(frame: NSRect(x: 0, y: 0, width: side, height: 600))
        grid.foldedSide = side
        grid.reload(favorites: [(pages[0], partners: Array(pages.dropFirst()))], selectedID: nil)
        grid.layoutSubtreeIfNeeded()
        let tile = try #require(grid.tile(for: pages[0].id) as? FavoriteTile)
        tile.layoutSubtreeIfNeeded()
        let rested = Array(tile.pageIcons.prefix(count)).map(\.frame)
        // Widened: the grid across the sidebar; on the right the column is its trailing end.
        grid.frame.size.width = across
        grid.iconsTrailing = onRight
        grid.showsTitles = true
        grid.layoutSubtreeIfNeeded()
        tile.layoutSubtreeIfNeeded()
        #expect(tile.frame == NSRect(x: 0, y: 0, width: across, height: side * CGFloat(count) + Tokens.Sidebar.foldedGap * CGFloat(count - 1)))
        let icons = Array(tile.pageIcons.prefix(count)).map(\.frame)
        let shift = onRight ? across - side : 0
        #expect(icons == rested.map { $0.offsetBy(dx: shift, dy: 0) }, "\(icons) \(rested)")
        // A name a page, its own, on its icon's line and beside it, in the row's font.
        let labels = tile.debugPageLabels
        #expect(labels.map(\.stringValue) == pages.map(\.title))
        for (label, icon) in zip(labels, icons) {
            #expect(abs(label.frame.midY - icon.midY) <= 2, "\(label.frame) \(icon)")
            if onRight { #expect(label.frame.maxX <= icon.minX && icon.minX - label.frame.maxX < 12) } else { #expect(label.frame.minX >= icon.maxX && label.frame.minX - icon.maxX < 12) }
            #expect(label.font == Tokens.Font.sidebarRow())
        }
        // Each page's × where a row has its: at its line's end, in its middle; none on the corner.
        #expect(tile.debugCloseButton.isHidden)
        for (index, icon) in icons.enumerated() {
            tile.trackPart(at: NSPoint(x: icon.midX, y: icon.midY))
            tile.layoutSubtreeIfNeeded()
            #expect(tile.closingPage?.id == pages[index].id)
            let close = tile.closeFrame(forPart: index), edge = TabRowView.buttonEdge
            #expect(close.size == NSSize(width: Tokens.Sidebar.rowButton, height: Tokens.Sidebar.rowButton))
            #expect(abs(close.midY - icon.midY) <= 0.5, "\(close) \(icon)")
            if onRight { #expect(close.minX == edge) } else { #expect(close.maxX == across - edge) }
            #expect(tile.debugCloseButton.isHidden)
        }
        // A hairline between two pages, as in a split's row.
        let lines = tile.subviews.filter { $0 is ColorView && !$0.isHidden && $0.frame.height <= 1 && $0.frame.width > side }
        #expect(lines.count == count - 1)
        // From the inset by the icons to the row's end, under the names too.
        for line in lines {
            if onRight { #expect(line.frame.minX == 0 && line.frame.maxX == across - Tokens.Space.x2, "\(line.frame)") }
            else { #expect(line.frame.minX == Tokens.Space.x2 && line.frame.maxX == across, "\(line.frame)") }
        }
    }

    /// Widened on either side, what sits on an icon's corner stays on it, where the icon is cut for it: a split page's
    /// speaker and a live folder's chip.
    @Test(arguments: [false, true])
    func widenedTheMarksStayOnTheirIcons(_ onRight: Bool) throws {
        let side = Tokens.Sidebar.foldedTile, across: CGFloat = 228
        let tabs = (0..<2).map { Tab(url: URL(string: "https://example.com/\($0)"), title: "Page \($0)", spaceID: UUID()) }
        for tab in tabs { tab.debugShowSound(playing: true, muted: false) }
        let split = TabRowView(frame: NSRect(x: 0, y: 0, width: across, height: TabRowView.iconOnlyHeight(side: side, pages: 2)))
        split.configure(tab: tabs[0])
        split.configure(parts: [TabRowView.Part(page: tabs[1])])
        split.iconOnly = true
        split.stacksTitles = true
        split.iconTrailing = onRight
        split.layoutSubtreeIfNeeded()
        let icons = split.subviews.compactMap { $0 as? FaviconView }.filter { !$0.isHidden }
        let speakers = [split.audioButton, split.partnerAudioButton]
        #expect(icons.count == 2 && speakers.allSatisfy { !$0.isHidden && SpeakerBadge.isBadge($0) })
        for icon in icons {
            let cut = split.convert(try #require(icon.speakerCut), from: icon)
            #expect(speakers.contains { abs($0.frame.midX - cut.midX) < 0.01 && abs($0.frame.midY - cut.midY) < 0.01 }, "\(speakers.map(\.frame)) \(cut)")
        }

        let folder = FolderRowView(frame: NSRect(x: 0, y: 0, width: across, height: side))
        folder.configure(name: "Feed", open: false, count: 3, live: true)
        folder.iconTrailing = onRight
        folder.layoutSubtreeIfNeeded()
        let icon = try #require(folder.subviews.first { $0 is NSImageView && $0.frame.width == Tokens.Sidebar.favicon }).frame
        #expect((icon.midX > across / 2) == onRight)
        // The chip is a layer of the row's own, no view's.
        let chip = try #require(folder.layer?.sublayers?.first { $0.delegate == nil && $0.contents != nil && !$0.isHidden })
        #expect(abs(chip.frame.minX - icon.minX - FaviconView.badgeFrame(side: icon.width).minX) < 0.01, "\(chip.frame) \(icon)")
    }

    /// A shut live folder with new pages has its dot beside the chevron as the column widens, and none in the column.
    @Test func aLiveFoldersDotIsBackAsTheColumnWidens() throws {
        let row = FolderRowView(frame: NSRect(x: 0, y: 0, width: 228, height: Tokens.Sidebar.foldedTile))
        row.configure(name: "Feed", open: false, count: 3, live: true, unread: 2)
        row.layoutSubtreeIfNeeded()
        let dot = try #require(row.subviews.first { $0 is ColorView && $0.frame.width == TabRowView.unreadSide })
        #expect(!dot.isHidden, "the open sidebar")
        row.iconOnly = true
        row.layoutSubtreeIfNeeded()
        #expect(dot.isHidden, "the column")
        row.iconOnly = false
        row.layoutSubtreeIfNeeded()
        #expect(!dot.isHidden, "widened")
        row.configure(name: "Feed", open: false, count: 3, live: true)
        row.layoutSubtreeIfNeeded()
        #expect(dot.isHidden, "read")
    }

    /// A moved-on pinned row's slash goes with its names as the sidebar goes back to the column.
    @Test(arguments: [false, true])
    func widenedAMovedOnRowsSlashGoesWithItsNames(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                let space = tabs[0].spaceID
                let pin = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/icons/Apple")!, title: "Apple", to: space))
                controller.tabManager.adoptBookmarkTab(Tab(url: URL(string: "http://127.0.0.1:9/icons/MacBook")!, title: "MacBook Pro", spaceID: space), bookmarkID: pin.id)
                fold(controller)
                rest(on: middle(try #require(controller.sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(controller.sidebar.isWidened)
                settle(controller)
                let row = try #require(controller.sidebar.list.row(forBookmark: pin.id) as? TabRowView)
                try #require(row.isAway)
                let slash = try #require(row.subviews.first { $0.layer?.sublayers?.contains { $0 is CAShapeLayer } == true })
                #expect(controller.sidebar.debugWidenedParts.names.contains { $0 === slash })
                controller.root.debugEdgePointer(nil)
            }
        }
    }

    @Test func aClickOnATileActsAtOnce() throws {
        let (controller, manager, tabs, close) = try foldedWindow(["Wikipedia", "GitHub", "Apple"])
        defer { close() }
        let sidebar = controller.sidebar
        let tile = try #require(sidebar.list.row(for: tabs[0]))
        let point = middle(tile)
        SidebarView.pointerInWindow = { point }
        defer { SidebarView.pointerInWindow = nil }
        sidebar.foldedPointer(at: point)
        try send(.leftMouseDown, at: point, in: controller)
        try send(.leftMouseUp, at: point, in: controller)
        #expect(manager.selectedTab === tabs[0], "at once")
        #expect(controller.root.isSidebarFloatingVisible, "widened under the pointer")
    }



    /// A click in the widened column, of any kind and on any item, leaves it as it was: off it, the column rests
    /// exactly, and back on it, it widens again (#1028).
    @Test(arguments: ["tab", "split", "favorite", "pinned", "close", "middle", "midWiden"], [false, true])
    func aClickInTheWidenedColumnLetsItWidenAgain(_ kind: String, _ onRight: Bool) throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                let space = tabs[0].spaceID
                let pin = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/icons/pin")!, title: "Pin", to: space))
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar, manager = controller.tabManager
                controller.window?.orderFrontRegardless()
                let more = manager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: "More")
                settle(controller)
                defer { root.debugEdgePointer(nil); SidebarView.pointerInWindow = nil; controller.previews.hide(); controller.previews.debugRow = nil }
                @MainActor func move(to point: NSPoint) throws {
                    SidebarView.pointerInWindow = { point }
                    root.debugEdgePointer(root.convert(point, from: nil))
                    sidebar.mouseMoved(with: try moved(.mouseMoved, at: point, in: controller))
                }
                @MainActor func click(_ point: NSPoint, button: NSEvent.EventType = .leftMouseDown) throws {
                    let up: NSEvent.EventType = button == .otherMouseDown ? .otherMouseUp : .leftMouseUp
                    let window = try #require(controller.window)
                    for type in [button, up] {
                        let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                                                    pressure: type == up ? 0 : 1))
                        if type == .otherMouseDown || type == .otherMouseUp {
                            let other = try #require(NSEvent(cgEvent: { let e = event.cgEvent!; e.setIntegerValueField(.mouseEventButtonNumber, value: 2); return e }()))
                            window.sendEvent(other)
                        } else {
                            window.sendEvent(event)
                        }
                    }
                }
                @MainActor func onName(_ view: NSView) -> NSPoint {
                    let frame = view.convert(view.bounds, to: nil)
                    return NSPoint(x: onRight ? frame.maxX - 70 : frame.minX + 70, y: frame.midY)
                }
                let start = middle(try #require(sidebar.list.row(for: tabs[2])))
                try move(to: start)
                if kind != "midWiden" { pump(Tokens.Motion.columnWiden.duration + 0.1) }
                try #require(root.isSidebarFloatingVisible && sidebar.isWidened, "\(kind): widened")
                switch kind {
                case "tab", "midWiden":
                    try click(onName(try #require(sidebar.list.row(for: more))))
                    #expect(manager.selectedTab === more)
                case "split":
                    try click(middle(try #require(sidebar.list.row(for: tabs[1]))))
                case "favorite":
                    let mail = try #require(Library.shared.favorites(in: Library.shared.profileID(ofSpace: space)).first { $0.title == "Mail" })
                    try click(onName(try #require(sidebar.favorites.tile(for: mail.id))))
                case "pinned":
                    try click(onName(try #require(sidebar.list.row(forBookmark: pin.id))))
                case "close":
                    let row = try #require(sidebar.list.row(for: more) as? TabRowView)
                    row.isHovered = true
                    row.layoutSubtreeIfNeeded()
                    try #require(!row.closeButton.isHidden)
                    try click(middle(row.closeButton))
                    #expect(!manager.currentTabs.contains { $0 === more })
                case "middle":
                    try click(onName(try #require(sidebar.list.row(for: more))), button: .otherMouseDown)
                default: break
                }
                pump(0.1)
                // Off the column, over the page: back at once, and once home exactly the column again.
                let page = root.convert(NSPoint(x: onRight ? 120 : root.bounds.maxX - 120, y: root.bounds.midY), to: nil)
                SidebarView.pointerInWindow = { page }
                root.debugEdgePointer(root.convert(page, from: nil))
                root.followPointer(at: ProcessInfo.processInfo.systemUptime + 5)
                sidebar.mouseExited(with: try moved(.mouseExited, at: page, in: controller))
                pump(Tokens.Motion.columnTuck.duration + 0.25)
                #expect(!root.isSidebarFloatingVisible, "\(kind): back")
                #expect(!sidebar.isWidened && !sidebar.tucksBack, "\(kind): the column")
                #expect(root.sidebarContainer.frame == root.columnFrame, "\(kind): \(root.sidebarContainer.frame)")
                #expect(root.sidebarContainer.layer?.mask == nil && root.paneCards.allSatisfy { $0.layer?.mask == nil }, "\(kind): nothing cut")
                // A closed tab's row still fading away is going, not left.
                let left = sidebar.debugNameExtents.filter { !$0.view.isHiddenOrHasHiddenAncestor && ($0.view.superview as? SidebarRowView)?.isLeaving != true }
                #expect(left.isEmpty, "\(kind): no names: \(left.map { "\(type(of: $0.view)) \(($0.view as? NSTextField)?.stringValue ?? "") \($0.frame) a=\($0.view.alphaValue) o=\($0.view.layer?.presentation()?.opacity ?? -1) in \(type(of: $0.view.superview!))" })")
                #expect(!controller.previews.isShowing, "\(kind): no card")
                // Back on it: it widens again.
                let tile = middle(try #require(sidebar.list.row(for: tabs[2])))
                try move(to: tile)
                #expect(root.isSidebarFloatingVisible && sidebar.isWidened, "\(kind): widens again")
                pump(Tokens.Motion.columnWiden.duration + 0.1)
                #expect(root.paneCards.filter { !$0.isHidden }.allSatisfy { $0.layer?.mask != nil }, "\(kind): the page cut back")
            }
        }
    }

    /// A row's hover card out, then a click on the row: off the column the card goes with it, and back on, it widens
    /// again (#1028).
    @Test func aClickWithTheCardOutLetsItWidenAgain() async throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        try await withFolded { controller, tabs in
            let root = controller.root, sidebar = controller.sidebar
            defer { root.debugEdgePointer(nil); SidebarView.pointerInWindow = nil; controller.previews.hide(); controller.previews.debugRow = nil }
            rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
            try await Task.sleep(for: .seconds(Tokens.Motion.columnWiden.duration + 0.1))
            try #require(root.isSidebarFloatingVisible && sidebar.isWidened)
            let row = try #require(sidebar.list.row(for: tabs[0]) as? TabRowView)
            controller.previews.debugRow = row
            controller.previews.hover(tabs[0], row: row, bookmark: nil)
            try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay * 1.5))
            try #require(controller.previews.isShowing)
            let on = NSPoint(x: row.convert(row.bounds, to: nil).minX + 70, y: middle(row).y)
            try send(.leftMouseDown, at: on, in: controller)
            try send(.leftMouseUp, at: on, in: controller)
            try await Task.sleep(for: .seconds(0.1))
            controller.previews.debugRow = nil
            let page = root.convert(NSPoint(x: root.bounds.maxX - 120, y: root.bounds.midY), to: nil)
            SidebarView.pointerInWindow = { page }
            root.debugEdgePointer(root.convert(page, from: nil))
            root.followPointer(at: ProcessInfo.processInfo.systemUptime + 5)
            try await Task.sleep(for: .seconds(Tokens.Motion.columnTuck.duration + 0.6))
            root.layoutSubtreeIfNeeded()
            #expect(!root.isSidebarFloatingVisible && !sidebar.isWidened)
            #expect(root.sidebarContainer.frame == root.columnFrame)
            #expect(!controller.previews.isShowing, "the card goes with it")
            rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
            #expect(root.isSidebarFloatingVisible && sidebar.isWidened, "widens again")
        }
    }

    /// The × on a row of the widened column closes its tab, pressed and let go as a hand does it, with the sidebar's own
    /// watch on the pointer running: the tab you're in, one behind it, one playing sound, with its hover card out.
    @Test(arguments: ["selected", "behind", "sound", "card"])
    func theCloseButtonClosesAWidenedRow(_ kind: String) async throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        try await withFolded { controller, tabs in
            let root = controller.root, sidebar = controller.sidebar, manager = controller.tabManager
            defer {
                root.debugEdgePointer(nil); SidebarView.pointerInWindow = nil; InteractiveView.debugPointerInWindow = nil
                controller.previews.hide(); controller.previews.debugRow = nil
            }
            controller.window?.orderFrontRegardless()
            let tab = kind == "selected" ? try #require(manager.selectedTab) : try #require(tabs.first { $0 !== manager.selectedTab })
            if kind == "sound" || kind == "card" { tab.debugShowSound(playing: true, muted: false) }
            rest(on: middle(try #require(sidebar.list.row(for: tab))), in: controller)
            try await Task.sleep(for: .seconds(Tokens.Motion.columnWiden.duration + 0.1))
            try #require(root.isSidebarFloatingVisible && sidebar.isWidened)
            let row = try #require(sidebar.list.row(for: tab) as? TabRowView)
            @MainActor func point(at place: NSPoint) {
                SidebarView.pointerInWindow = { place }
                InteractiveView.debugPointerInWindow = { place }
                root.debugEdgePointer(root.convert(place, from: nil))
            }
            point(at: middle(row))
            row.isHovered = true
            row.layoutSubtreeIfNeeded()
            if kind == "card" {
                controller.previews.debugRow = row
                controller.previews.hover(tab, row: row, bookmark: nil)
                try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay * 1.5))
                try #require(controller.previews.isShowing)
            }
            try #require(!row.closeButton.isHidden)
            let place = middle(row.closeButton), content = try #require(controller.browserWindow.contentView)
            point(at: place)
            try await Task.sleep(for: .seconds(0.3))
            #expect(!row.closeButton.isHidden, "\(kind): still there under the pointer")
            let hit = content.hitTest(content.superview?.convert(place, from: nil) ?? place)
            #expect(hit === row.closeButton, "\(kind): the press goes to \(String(describing: hit))")
            InteractiveView.heldButtons = { 1 }
            defer { InteractiveView.heldButtons = { NSEvent.pressedMouseButtons } }
            // The button is down before its press is delivered, by as long as the app is busy.
            for _ in 0..<3 {
                root.followPointer()
                sidebar.refreshHover()
            }
            #expect(!row.closeButton.isHidden, "\(kind): still there before the press gets here")
            try send(.leftMouseDown, at: place, in: controller)
            // Held for a few looks at the pointer.
            for _ in 0..<6 {
                root.followPointer()
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(!row.closeButton.isHidden, "\(kind): still there while pressed")
            try send(.leftMouseUp, at: place, in: controller)
            InteractiveView.heldButtons = { 0 }
            let start = Date()
            while manager.currentTabs.contains(where: { $0 === tab }), Date().timeIntervalSince(start) < 3 { try await Task.sleep(for: .milliseconds(50)) }
            #expect(!manager.currentTabs.contains { $0 === tab }, "\(kind): closed")
        }
    }

    /// The pointer at `point` (window terms) for everything that asks where it is.
    private func holdPointer(at point: NSPoint, in controller: BrowserWindowController) {
        SidebarView.pointerInWindow = { point }
        InteractiveView.debugPointerInWindow = { point }
        controller.root.debugEdgePointer(controller.root.convert(point, from: nil))
    }

    private func releasePointer(in controller: BrowserWindowController) {
        SidebarView.pointerInWindow = nil
        InteractiveView.debugPointerInWindow = nil
        controller.root.debugEdgePointer(nil)
        controller.previews.hide()
        controller.previews.debugRow = nil
        controller.folderPeek.hide()
    }

    /// The first row the pointer comes to was a tile when it got there: widened, its card comes all the same, and a
    /// shut folder's panel.
    @Test(arguments: ["tab", "folder"])
    func theFirstRowPointedAtShowsWhatItHas(_ kind: String) async throws {
        try await withFolded { controller, tabs in
            let space = Library.shared.spaces[0].id, sidebar = controller.sidebar
            let pins = try (0..<2).map { i in try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/first/\(i)")!, title: "Page \(i)", to: space)) }
            let folder = try #require(Library.shared.addFolder(named: "Shut", with: pins.map(\.id), in: space))
            Library.shared.setFolderOpen(folder.id, false)
            settle(controller)
            defer { releasePointer(in: controller) }
            let tile = try #require((kind == "tab" ? sidebar.list.row(for: tabs[0]) : sidebar.list.row(forFolder: folder.id)) as? SidebarRowView)
            controller.previews.debugRow = tile
            controller.folderPeek.debugPointer = .row
            holdPointer(at: middle(tile), in: controller)
            tile.isHovered = true
            sidebar.foldedPointer(at: middle(tile))
            try #require(sidebar.isWidened)
            try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay * 1.5))
            #expect(tile.isHovered)
            if kind == "tab" { #expect(controller.previews.isShowing) } else { #expect(controller.folderPeek.isOpen) }
        }
    }

    /// A split's row that slides under a pointer that keeps still has its × on the page there, so closing one row after
    /// another never opens the split instead.
    @Test func aSplitThatSlidUnderThePointerHasItsClose() async throws {
        try await withFolded { controller, tabs in
            let sidebar = controller.sidebar, manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[2])
            settle(controller)
            defer { releasePointer(in: controller) }
            rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
            try #require(sidebar.isWidened)
            settle(controller)
            let row = try #require(sidebar.list.row(for: tabs[0]) as? TabRowView)
            try #require(row.isSplit && !row.isSelected)
            for upper in [true, false] {
                let place = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.height * (upper ? 0.25 : 0.75)), to: nil)
                holdPointer(at: place, in: controller)
                sidebar.refreshHover()
                #expect(row.isHovered && !row.closeButton.isHidden)
                #expect(row.closePart == row.half(at: row.convert(place, from: nil)))
            }
            holdPointer(at: NSPoint(x: 600, y: 300), in: controller)
            sidebar.refreshHover()
            #expect(!row.isHovered && row.closeButton.isHidden)
        }
    }

    /// Out over a split, the sidebar's clicks are its own: the page under it doesn't become the one you're in.
    @Test(arguments: [BrowserRootView.SidebarForm.folded, .hidden])
    func aClickInItOverASplitLeavesThePageYoureIn(_ form: BrowserRootView.SidebarForm) async throws {
        try await withFolded { controller, tabs in
            let root = controller.root, sidebar = controller.sidebar, manager = controller.tabManager
            manager.makeSplit(tabs[0], with: tabs[1])
            manager.select(tabs[1])
            root.setSidebarForm(form, animated: false)
            settle(controller)
            defer { releasePointer(in: controller) }
            root.holdReveal = true
            defer { root.holdReveal = false }
            root.reveal(true)
            settle(controller)
            try #require(root.isSidebarFloatingVisible)
            let row = middle(try #require(sidebar.list.row(for: tabs[2])))
            try #require(root.tileFrames[0].contains(root.convert(row, from: nil)), "over the first page")
            controller.focusPane(at: row)
            #expect(manager.selectedTab === tabs[1])
            controller.focusPane(at: root.convert(NSPoint(x: root.tileFrames[0].maxX - 40, y: root.tileFrames[0].midY), to: nil))
            #expect(manager.selectedTab === tabs[0], "a click on the page itself still goes there")
        }
    }

    /// A middle click closes a tab wherever on its row it lands, on its × and its speaker too.
    @Test(arguments: ["close", "sound"])
    func aMiddleClickOnARowsButtonClosesTheTab(_ on: String) async throws {
        try await withFolded { controller, tabs in
            let sidebar = controller.sidebar, manager = controller.tabManager
            if on == "sound" { tabs[0].debugShowSound(playing: true, muted: false) }
            defer { releasePointer(in: controller) }
            rest(on: middle(try #require(sidebar.list.row(for: tabs[0]))), in: controller)
            settle(controller)
            let row = try #require(sidebar.list.row(for: tabs[0]) as? TabRowView)
            row.isHovered = true
            row.layoutSubtreeIfNeeded()
            let button: IconButton = on == "sound" ? row.audioButton : row.closeButton
            try #require(!button.isHidden)
            let window = try #require(controller.window), point = middle(button)
            for type in [NSEvent.EventType.otherMouseDown, .otherMouseUp] {
                let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                let raw = try #require(event.cgEvent)
                raw.setIntegerValueField(.mouseEventButtonNumber, value: 2)
                window.sendEvent(try #require(NSEvent(cgEvent: raw)))
            }
            let start = Date()
            while manager.currentTabs.contains(where: { $0 === tabs[0] }), Date().timeIntervalSince(start) < 3 { try await Task.sleep(for: .milliseconds(50)) }
            #expect(!manager.currentTabs.contains { $0 === tabs[0] })
        }
    }

    /// Off the widened column it goes back on the pointer's leaving, with no wait for the watch, and a press on the page
    /// that comes first doesn't hold it there.
    @Test(arguments: ["left", "pressed"])
    func thePointerLeavingSendsItBackWithNoWait(_ kind: String) async throws {
        try await withFolded { controller, tabs in
            let root = controller.root, sidebar = controller.sidebar
            defer { root.debugButtonDown = false; releasePointer(in: controller) }
            rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
            root.debugFinishTravel()
            try #require(root.columnState == .widened)
            let page = NSPoint(x: 700, y: 300)
            root.debugEdgePointer(root.convert(page, from: nil))
            if kind == "left" {
                sidebar.mouseExited(with: try moved(.mouseExited, at: page, in: controller))
            } else {
                root.debugButtonDown = true
                root.pressed(at: root.convert(page, from: nil))
                root.followPointer()
            }
            #expect(!root.isSidebarFloatingVisible)
        }
    }

    /// A press on a foot row's name is on the button it stands for, so the panel that button opened is left to the release.
    @Test func aPressOnAFootRowsNameIsOnItsButton() async throws {
        try await withFolded { controller, tabs in
            let sidebar = controller.sidebar
            defer { releasePointer(in: controller) }
            rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
            settle(controller)
            let row = try #require(sidebar.debugControlRows.first { $0.button === sidebar.downloadsButton && !$0.isHidden })
            #expect(FoldedControlRow.presses(sidebar.downloadsButton, at: middle(row.title)))
            #expect(FoldedControlRow.presses(sidebar.downloadsButton, at: middle(sidebar.downloadsButton)))
            #expect(!FoldedControlRow.presses(sidebar.miniButton, at: middle(row.title)))
            #expect(!FoldedControlRow.presses(sidebar.downloadsButton, at: middle(try #require(sidebar.list.row(for: tabs[2])))))
        }
    }

    /// A row scrolled out of sight isn't hovered by a pointer over what covers it, and one carried off isn't kept
    /// hovered by the button that carries it.
    @Test func whatIsOutOfSightOrCarriedIsNotHovered() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let content = try #require(window.contentView)
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 200, height: 100)), document = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 400))
        let row = InteractiveView(frame: NSRect(x: 0, y: 80, width: 200, height: 40))
        document.addSubview(row)
        scroll.documentView = document
        content.addSubview(scroll)
        window.orderFrontRegardless()
        var pointer = NSPoint(x: 50, y: 90)
        InteractiveView.debugPointerInWindow = { pointer }
        InteractiveView.heldButtons = { 0 }
        defer {
            InteractiveView.debugPointerInWindow = nil
            InteractiveView.heldButtons = { NSEvent.pressedMouseButtons }
            window.close()
        }
        row.refreshHover()
        #expect(row.isHovered, "the part in sight")
        pointer.y = 110
        row.refreshHover()
        #expect(!row.isHovered, "the part cut off")

        pointer.y = 90
        row.refreshHover()
        InteractiveView.heldButtons = { 1 }
        var during: Bool?
        row.onDragStart = { _ in
            pointer = NSPoint(x: 50, y: 20)
            row.refreshHover()
            during = row.isHovered
            return true
        }
        for (type, y) in [(NSEvent.EventType.leftMouseDown, 90.0), (.leftMouseDragged, 80), (.leftMouseUp, 20)] {
            window.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: NSPoint(x: 50, y: y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
        }
        #expect(during == false)
    }

    /// Hidden from the column, the sidebar slides out at the edge with all three lights in their picture, not the one
    /// that stood in the column's row.
    @Test func hiddenFromTheColumnItComesOutWithAllItsLights() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                Tokens.Motion.debugAnimationsOn = true
                defer { Tokens.Motion.debugAnimationsOn = false }
                settle(controller)
                let whole = try #require(controller.debugTrafficLightsPicture).size
                fold(controller)
                settle(controller)
                controller.root.setSidebarForm(.hidden, animated: true)
                settle(controller)
                #expect(controller.debugTrafficLightsPicture?.size == whole)
            }
        }
    }

    /// Out over the page with nothing holding it, the column goes back by its own watch on the pointer, with no event
    /// to prompt it, the window in front or not: a hold that ends while the pointer is away lets it go (#1028).
    @Test func theWatchSendsItBackOnItsOwn() async throws {
        try await withFolded { controller, tabs in
            let root = controller.root, sidebar = controller.sidebar
            defer { root.debugEdgePointer(nil); MenuPanel.current?.close(animated: false) }
            rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
            try #require(root.isSidebarFloatingVisible)
            // A menu from it holds it while the pointer goes over the page.
            let row = try #require(sidebar.list.row(for: tabs[2]))
            _ = try #require(MenuPanel.show([.item(MenuPanel.Item(title: "Item") {})], from: row))
            root.debugEdgePointer(NSPoint(x: 700, y: 300))
            try await Task.sleep(for: .seconds(0.8))
            #expect(root.isSidebarFloatingVisible, "held by its menu")
            // The menu gone: the watch alone takes it back, and the column rests exactly, nothing hovered.
            MenuPanel.current?.close(animated: false)
            #expect(await until(2) { !root.isSidebarFloatingVisible })
            try await Task.sleep(for: .seconds(Tokens.Motion.columnTuck.duration + 0.2))
            root.layoutSubtreeIfNeeded()
            #expect(!sidebar.isWidened && root.sidebarContainer.frame == root.columnFrame)
            #expect(sidebar.debugControlRows.allSatisfy { !$0.isHovered && $0.isHidden })
        }
    }

    /// AppKit drops a first press on a window that isn't key, as a test's never is: here the edge takes it, as in use.
    static let edgeTakesPresses: Void = {
        let takes: @convention(block) (NSView, NSEvent?) -> Bool = { _, _ in true }
        class_replaceMethod(ResizeHandle.self, #selector(NSView.acceptsFirstMouse(for:)), imp_implementationWithBlock(takes), "B@:@")
    }()

    /// How a press on the sidebar's edge goes, through the window: dragged to a form, let go or its release lost.
    enum EdgePress: CaseIterable { case pressed, folded, foldedFromHidden, widenedDragged, menuFormMidDrag }

    /// A press on the edge whose form changes under it, its mouse-up arriving or lost: the button up, the column goes
    /// back once the pointer leaves it, by its own watch (#1028).
    @Test(arguments: EdgePress.allCases, [true, false])
    func anEdgeDragNeverWedgesTheColumn(_ press: EdgePress, _ letsGo: Bool) async throws {
        Self.edgeTakesPresses
        try await withFolded { controller, tabs in
            let root = controller.root, sidebar = controller.sidebar, handle = root.resizeHandle
            defer { root.debugEdgePointer(nil); SidebarView.pressedButtons = { 0 } }
            func edge() -> NSPoint { handle.convert(NSPoint(x: handle.isHidden ? 0 : handle.bounds.midX, y: handle.bounds.midY), to: nil) }
            if press == .widenedDragged {
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
            } else if press != .pressed {
                root.setSidebarForm(.full, animated: false)
                settle(controller)
            }
            let start = edge()
            SidebarView.pressedButtons = { 1 }
            let content = try #require(controller.window?.contentView)
            let hit = content.hitTest(content.superview?.convert(start, from: nil) ?? start)
            #expect(hit === handle, "\(press): \(String(describing: hit)) at \(start), handle \(handle.frame) hidden \(handle.isHidden)")
            try send(.leftMouseDown, at: start, in: controller)
            #expect(handle.pressedAt == start, "\(press): the press reaches the edge")
            let line = root.convert(NSPoint(x: Tokens.Sidebar.foldedWidth, y: 0), to: nil).x
            switch press {
            case .pressed: break
            case .folded: try send(.leftMouseDragged, at: NSPoint(x: line, y: start.y), in: controller)
            case .foldedFromHidden:
                try send(.leftMouseDragged, at: NSPoint(x: 2, y: start.y), in: controller)
                #expect(root.sidebarForm == .hidden)
                try send(.leftMouseDragged, at: NSPoint(x: line, y: start.y), in: controller)
            case .widenedDragged: try send(.leftMouseDragged, at: NSPoint(x: start.x + 20, y: start.y), in: controller)
            case .menuFormMidDrag: root.setSidebarForm(.folded, animated: false)
            }
            #expect(root.isFolded, "\(press)")
            if letsGo { try send(.leftMouseUp, at: NSPoint(x: line, y: start.y), in: controller) }
            SidebarView.pressedButtons = { 0 }
            settle(controller)
            rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
            #expect(root.isSidebarFloatingVisible, "\(press): widens")
            root.debugEdgePointer(NSPoint(x: 700, y: 300))
            #expect(await until(2) { !root.isSidebarFloatingVisible }, "\(press), let go \(letsGo): back by its own watch")
        }
    }

    /// A press on a control under the title bar whose release the window server kept, then a drag of the edge below it:
    /// the edge gets its own release, and the column goes back (#1028).
    @Test func aReleaseLostUnderTheTitleBarLeavesTheNextPressWhole() async throws {
        Self.edgeTakesPresses
        try await withFolded { controller, tabs in
            let root = controller.root, sidebar = controller.sidebar, handle = root.resizeHandle
            defer { root.debugEdgePointer(nil); MenuPanel.current?.close(animated: false) }
            // Widened, the toggle takes its presses as the title bar's controls do.
            rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
            try #require(root.isSidebarFloatingVisible)
            settle(controller)
            let toggle = middle(sidebar.sidebarButton)
            rest(on: toggle, in: controller)
            try #require(controller.browserWindow.debugTitlebarTarget(at: toggle) === sidebar.sidebarButton)
            try send(.rightMouseDown, at: toggle, in: controller)
            _ = try #require(MenuPanel.current, "the toggle's menu")
            MenuPanel.current?.close(animated: false)
            // The next press, and all of it: down, moved, up.
            let edge = middle(handle)
            try send(.leftMouseDown, at: edge, in: controller)
            try #require(handle.pressedAt == edge)
            try send(.leftMouseDragged, at: NSPoint(x: edge.x + 2, y: edge.y), in: controller)
            try send(.leftMouseUp, at: NSPoint(x: edge.x + 2, y: edge.y), in: controller)
            #expect(root.isFolded)
            rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
            #expect(root.isSidebarFloatingVisible)
            root.debugEdgePointer(NSPoint(x: 700, y: 300))
            #expect(await until(2) { !root.isSidebarFloatingVisible }, "back by its own watch")
        }
    }

    /// Fingers set down on the column whose lift went elsewhere: it still widens (#1028).
    @Test func aScrollWhoseEndIsLostLeavesTheColumnWidening() async throws {
        try await withFolded { controller, tabs in
            let root = controller.root, sidebar = controller.sidebar
            defer { root.debugEdgePointer(nil) }
            let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: 0, wheel3: 0))
            cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
            cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: 128)
            cg.timestamp = CGEventTimestamp(ProcessInfo.processInfo.systemUptime * 1_000_000_000)
            _ = sidebar.handleSwipe(try #require(NSEvent(cgEvent: cg)))
            let tile = middle(try #require(sidebar.list.row(for: tabs[2])))
            rest(on: tile, in: controller)
            #expect(!root.isSidebarFloatingVisible, "a swipe may be starting")
            try await Task.sleep(for: .seconds(0.7))
            rest(on: tile, in: controller)
            #expect(root.isSidebarFloatingVisible, "no swipe came")
        }
    }

    /// A tab dropped on another's middle while widened makes a split, and is carried no more: the column goes back and
    /// widens again (#1028).
    @Test func aDropThatMakesASplitHoldsNothing() async throws {
        try await withFolded { controller, tabs in
            let root = controller.root, sidebar = controller.sidebar, manager = controller.tabManager
            defer { root.debugEdgePointer(nil) }
            let start = middle(try #require(sidebar.list.row(for: tabs[0])))
            rest(on: start, in: controller)
            try #require(root.isSidebarFloatingVisible)
            let onto = middle(try #require(sidebar.list.row(for: tabs[1])))
            try await carry(from: start, to: onto, in: controller) { try? await Task.sleep(for: .milliseconds(250)) }
            #expect(manager.split(for: tabs[0]) != nil)
            #expect(!sidebar.isCarrying && !sidebar.list.isDragging)
            root.debugEdgePointer(NSPoint(x: 700, y: 300))
            #expect(await until(2) { !root.isSidebarFloatingVisible })
            settle(controller)
            rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
            #expect(root.isSidebarFloatingVisible)
        }
    }

    /// Every favorite loaded, one of them the page you're on, made after a split: that one alone has the card, the
    /// rest the loaded wash (#1028).
    @Test func onlyTheFavoriteYoureOnHasTheCard() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let sidebar = controller.sidebar, manager = controller.tabManager
                let profile = Library.shared.profileID(ofSpace: Library.shared.spaces[0].id)
                let favorites = Library.shared.favoriteTiles(in: profile).map(\.0)
                let opened = try favorites.map { favorite in
                    manager.openBookmark(favorite)
                    return try #require(manager.selectedTab)
                }
                for selected in opened + [tabs[2], tabs[0]] {
                    manager.select(selected)
                    settle(controller)
                    let tiles = sidebar.favorites.subviews.compactMap { $0 as? FavoriteTile }.filter { !$0.isHidden && $0.bookmark != nil }
                    #expect(tiles.count == favorites.count)
                    for tile in tiles {
                        let own = selected.bookmarkID == tile.bookmark?.id
                        #expect(tile.isSelected == own)
                        #expect(CALayer.sameColor(tile.layer?.backgroundColor, tile.cgColor(own ? Tokens.Chrome.card : tile.isOpen ? Tokens.Chrome.tileWash(.rest, on: tile.washGrounds) : Tokens.Chrome.tile)))
                    }
                }
            }
        }
    }

    /// A loaded favorite's wash is worked out for the frame it lies on: a new color or another space gives it that one's
    /// (#1028).
    @Test func aLoadedFavoritesWashFollowsTheSpace() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                WindowManager.shared.debugController = controller
                defer { WindowManager.shared.debugController = nil }
                let sidebar = controller.sidebar, manager = controller.tabManager
                let home = Library.shared.spaces[0]
                let favorite = try #require(Library.shared.favoriteTiles(in: Library.shared.profileID(ofSpace: home.id)).first?.0)
                let pin = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/icons/Pin")!, title: "Pin", to: home.id))
                manager.openBookmark(favorite)
                manager.openBookmark(pin)
                manager.select(tabs[2])
                settle(controller)
                let tile = try #require(sidebar.tile(for: favorite.id) as? FavoriteTile)
                try #require(tile.isOpen && !tile.isSelected)
                @MainActor func check(_ space: SpaceInfo) {
                    let wash = Tokens.Chrome.tileWash(.rest, on: Brand.Theme.of(space).washGrounds)
                    #expect(CALayer.sameColor(tile.layer?.backgroundColor, tile.cgColor(wash)), "\(space.name)")
                }
                var fills: [CGColor] = []
                for depth in [0.0, 0.45] {
                    var look = home
                    look.hue = 0.6; look.tint = 1; look.brightness = depth; look.translucency = nil
                    Library.shared.setLook(look)
                    settle(controller)
                    let shown = try #require(Library.shared.space(home.id))
                    check(shown)
                    let row = try #require(sidebar.list.row(forBookmark: pin.id))
                    #expect(CALayer.sameColor(row.layer?.backgroundColor, row.cgColor(Tokens.Chrome.openWash(on: Brand.Theme.of(shown).washGrounds))), "the pinned row at \(depth)")
                    fills.append(try #require(tile.layer?.backgroundColor))
                }
                #expect(!CALayer.sameColor(fills[0], fills[1]), "the two frames ask for different washes")
                let other = try #require(Library.shared.yourSpaces.first { $0.id != home.id })
                manager.switchToSpace(other.id)
                settle(controller)
                check(try #require(Library.shared.space(other.id)))
            }
        }
    }

    /// A look at the pointer over a long widened list costs well under a frame (#1028).
    @Test func aLookAtThePointerIsCheapOverALongList() async throws {
        let (controller, _, tabs, close) = try foldedWindow((1...200).map { "Tab \($0)" })
        defer { close() }
        let buttons = InteractiveView.heldButtons
        InteractiveView.heldButtons = { 0 }
        defer { InteractiveView.heldButtons = buttons }
        let root = controller.root, sidebar = controller.sidebar
        settle(controller)
        controller.tabManager.select(tabs[0])
        settle(controller)
        let row = try #require(sidebar.list.subviews.first { view in
            guard view is TabRowView, view.frame.height > 0, let content = controller.window?.contentView else { return false }
            let point = middle(view)
            return content.hitTest(content.superview?.convert(point, from: nil) ?? point)?.isDescendant(of: view) == true
        })
        rest(on: middle(row), in: controller)
        try #require(root.isSidebarFloatingVisible)
        settle(controller)
        let point = middle(row)
        holdPointer(at: point, in: controller)
        defer { releasePointer(in: controller) }
        let content = try #require(controller.window?.contentView)
        let hit = content.hitTest(content.superview?.convert(point, from: nil) ?? point)
        try #require(hit?.isDescendant(of: row) == true)
        func median(_ work: () -> Void) -> Double {
            let clock = ContinuousClock()
            return (0..<300).map { _ in Double(clock.measure(work).components.attoseconds) / 1e15 }.sorted()[150]
        }
        var views = 0
        func every(_ view: NSView) {
            views += 1
            if let control = view as? InteractiveView { control.refreshHover(at: point) }
            view.subviews.forEach(every)
        }
        sidebar.refreshHover()
        #expect((row as? InteractiveView)?.isHovered == true)
        every(sidebar)
        let count = views, whole = median { every(sidebar) }, hover = median { sidebar.refreshHover() }, look = median { root.followPointer() }
        print("ZZ: 200 tabs, \(count) views: every view \(whole) ms, hover \(hover) ms, whole look \(look) ms")
        #expect(hover < 2 && look < 3, "hover \(hover) ms, look \(look) ms")
    }

    /// Widened, the window's glass is under all of it, as under the open sidebar, borderless pages too, and back as it
    /// was once the column is home (#1028).
    @Test(.animationsOn, arguments: [false, true])
    func theWidenedColumnHasTheGlassUnderAllOfIt(_ borderless: Bool) throws {
        try with(["addressBarPlace": "off", "borderlessPage": borderless]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                let rested = (root.glassFrame, root.glassIsCovered)
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                #expect(root.glassFrame == root.bounds && !root.glassIsCovered)
                root.debugEdgePointer(NSPoint(x: 700, y: 300))
                root.followPointer(at: ProcessInfo.processInfo.systemUptime + 5)
                #expect(root.glassFrame == root.bounds && !root.glassIsCovered, "on the way back too")
                root.debugFinishTravel()
                #expect(root.glassFrame == rested.0 && root.glassIsCovered == rested.1)
                root.debugEdgePointer(nil)
            }
        }
    }

    @Test func aMenuOrADragFromTheSidebarKeepsItOut() async throws {
        try await withFolded { controller, tabs in
            let root = controller.root, sidebar = controller.sidebar
            rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
            try #require(root.isSidebarFloatingVisible)
            // A row's menu: out until it closes.
            let row = try #require(sidebar.list.row(for: tabs[2]))
            _ = try #require(MenuPanel.show([.item(MenuPanel.Item(title: "New Tab") {})], from: row))
            pointer(at: NSPoint(x: 700, y: 300), in: root)
            #expect(root.isSidebarFloatingVisible)
            MenuPanel.current?.close(animated: false)
            // A row carried out over the page: out while it's carried.
            let start = middle(try #require(sidebar.list.row(for: tabs[2])))
            try await carry(from: start, to: NSPoint(x: 700, y: start.y), in: controller) {
                self.pointer(at: NSPoint(x: 700, y: start.y), in: root)
                #expect(root.isSidebarFloatingVisible, "held while carried")
            }
            root.debugEdgePointer(nil)
        }
    }

    @Test func aFingerNeverBringsItOut() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let sidebar = controller.sidebar
                let point = middle(try #require(sidebar.list.row(for: tabs[2])))
                SidebarView.pointerInWindow = { point }
                defer { SidebarView.pointerInWindow = nil }
                // The pointer put there by a finger.
                sidebar.foldedPointer(at: point, mouse: false)
                pump(0.1)
                #expect(!controller.root.isSidebarFloatingVisible)
            }
        }
    }

    /// Only its edge travels: out from the column's on the hidden card's slide, the sidebar itself wide and in place at
    /// once, the page cut back with it; and home on its tuck, the sidebar wide until the edge is there. Turned round
    /// mid-way, the edge goes back from where it is. No glass, still or other view comes or goes.
    @Test func itSlidesOutAndBackSmoothly() throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                fold(controller)
                let root = controller.root, container = root.sidebarContainer
                controller.window?.orderFrontRegardless()
                let layer = try #require(container.layer), page = try #require(root.paneCards[0].layer)
                let column = root.columnFrame, views = root.subviews.count
                /// Where the sidebar's edge shows now, from its travelling mask.
                @MainActor func edge() -> CGFloat? {
                    guard let mask = layer.mask as? CAShapeLayer, let path = (mask.presentation() ?? mask).path else { return nil }
                    return root.convert(path.boundingBox, from: container).maxX
                }
                root.reveal(true)
                #expect(container.frame == root.floatingFrame && container.frame.minX == column.minX && !container.isFloating)
                #expect(layer.animation(forKey: "slide") == nil && layer.opacity == 1, "nothing slides sideways or fades")
                let mask = try #require(layer.mask as? CAShapeLayer), cut = try #require(page.mask as? CAShapeLayer)
                let travel = try #require(mask.animation(forKey: "travel") as? CABasicAnimation)
                #expect(travel.duration == Tokens.Motion.columnWiden.duration && travel.timingFunction == Tokens.Motion.columnWiden.timing)
                #expect((cut.animation(forKey: "travel") as? CABasicAnimation)?.duration == travel.duration, "the page with it")
                var edges: [CGFloat] = []
                let end = Date().addingTimeInterval(Tokens.Motion.columnWiden.duration)
                while Date() < end {
                    if let at = edge() { edges.append(at) }
                    pump(1.0 / 60)
                }
                #expect(edges.count >= 8, "\(edges.count) frames")
                let travelled = Array(edges.dropFirst())
                #expect((travelled.first ?? 0) < root.sidebarWidth && (travelled.first ?? 0) >= column.width - 0.5, "from the column's edge: \(edges)")
                #expect(zip(travelled, travelled.dropFirst()).allSatisfy { $1 >= $0 - 0.5 }, "one way: \(edges)")
                pump(0.3)
                #expect(layer.mask == nil && page.mask != nil, "out: the sidebar whole, the page cut back to it")
                #expect(root.subviews.count == views && !container.isFloating, "nothing made for it")
                // Back: the edge goes home; the sidebar stays wide until it's there, then is the column.
                root.reveal(false)
                root.layoutSubtreeIfNeeded()
                #expect(container.frame == root.floatingFrame && controller.sidebar.isWidened, "wide on the way")
                let closing = try #require((layer.mask as? CAShapeLayer)?.animation(forKey: "travel") as? CABasicAnimation)
                #expect(closing.duration == Tokens.Motion.columnTuck.duration)
                #expect(Tokens.Motion.columnTuck.duration < Tokens.Motion.columnWiden.duration)
                // Turned round part of the way: from where it is, not from either end.
                pump(Tokens.Motion.columnTuck.duration / 2)
                let part = try #require(edge())
                root.reveal(true)
                let again = try #require((layer.mask as? CAShapeLayer)?.animation(forKey: "travel") as? CABasicAnimation)
                let from = root.convert((again.fromValue as! CGPath).boundingBox, from: container).maxX
                #expect(abs(from - part) <= 24 && from > column.maxX + 1 && from < root.floatingFrame.maxX - 1, "\(from) from \(part)")
                pump(Tokens.Motion.columnWiden.duration + 0.2)
                root.reveal(false)
                pump(Tokens.Motion.columnTuck.duration + 0.2)
                root.layoutSubtreeIfNeeded()
                #expect(container.frame == column && controller.sidebar.isFolded && !controller.sidebar.isWidened)
                #expect(layer.mask == nil && page.mask == nil && root.subviews.count == views)
            }
        }
    }

    @Test(arguments: [false, true])
    func theSelectedRowsShadowStaysAtItsEdge(_ onRight: Bool) throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                fold(controller)
                controller.window?.orderFrontRegardless()
                let layer = try #require(controller.sidebar.list.row(for: tabs[2])?.layer)
                try #require(layer.shadowOpacity > 0)
                for show in [true, false] {
                    controller.root.reveal(show)
                    let move = try #require(layer.animation(forKey: "widen.shadowPath") as? CABasicAnimation)
                    #expect(move.duration == (show ? Tokens.Motion.columnWiden : Tokens.Motion.columnTuck).duration)
                    for value in [move.fromValue, move.toValue] {
                        let path = try #require(value) as! CGPath
                        let box = path.boundingBoxOfPath
                        #expect(path.contains(CGPoint(x: box.midX, y: box.minY + 1)))
                        #expect(!path.contains(CGPoint(x: box.midX, y: box.midY)))
                    }
                }
            }
        }
    }

    /// Going back, the names fade first and the edge waits for them: none is ever cut by it. The rows' fills end the
    /// rows' inset short of the edge all the way, so they're the tiles when the column is laid out and nothing is
    /// left to vanish then (#1010).
    @Test(arguments: [false, true])
    func goingBackTheNamesAreGoneBeforeTheEdgeReachesThem(_ onRight: Bool) throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                controller.window?.orderFrontRegardless()
                root.reveal(true)
                pump(Tokens.Motion.columnWiden.duration + 0.3)
                try #require(sidebar.isWidened)
                let parts = sidebar.debugWidenedParts, pad = Tokens.Sidebar.edge
                // Where each name is drawn, in the window's root.
                let drawn = sidebar.debugNameExtents.map { root.convert($0.frame, from: sidebar) }
                try #require(drawn.count == parts.names.count)
                #expect(parts.names.filter { $0 is Label }.count >= tabs.count, "every row's name: \(parts.names.count)")
                let rows = parts.wide.filter { $0 is SidebarRowView }
                #expect(rows.count >= tabs.count, "every row reaches: \(rows.count)")
                #expect(parts.wide.contains { $0 is AddressView } && !parts.names.contains { $0.subviews.contains { $0 is AddressView } }, "the address shrinks with the rows")
                let page = try #require(root.paneCards[0].layer), ground = try #require(root.layer)
                let wide = onRight ? root.floatingFrame.minX : root.floatingFrame.maxX, column = onRight ? root.columnFrame.minX : root.columnFrame.maxX
                /// Where the edge shows now.
                @MainActor func edge() -> CGFloat? {
                    guard let mask = page.mask as? CAShapeLayer, let path = (mask.presentation() ?? mask).path else { return nil }
                    let kept = root.convert(path.boundingBox, from: root.paneCards[0])
                    return onRight ? kept.maxX : kept.minX
                }
                /// A row's end on the page's side, as it shows now.
                @MainActor func end(_ row: NSView) -> CGFloat? {
                    guard let shown = row.layer?.presentation() else { return nil }
                    let frame = shown.convert(shown.bounds, to: ground.presentation() ?? ground)
                    return onRight ? frame.minX : frame.maxX
                }
                root.reveal(false)
                let whole = Tokens.Motion.columnTuck.duration
                var frames = 0, moved = 0, last: CGFloat?
                let until = Date().addingTimeInterval(whole)
                while Date() < until {
                    guard let at = edge() else { break }
                    frames += 1
                    let shown = parts.names.map { (view: $0, opacity: $0.layer?.presentation()?.opacity ?? $0.layer?.opacity ?? 0) }
                    if abs(at - wide) >= 0.5 { moved += 1 }
                    // A name the edge has reached is never showing.
                    for (name, frame) in zip(shown, drawn) {
                        if onRight ? at > frame.minX + 0.5 : at < frame.maxX - 0.5 { #expect(name.opacity <= 0.01, "cut at \(at): \(frame)") }
                    }
                    for row in rows {
                        guard let reach = end(row) else { continue }
                        #expect(abs(reach - (onRight ? at + pad : at - pad)) <= 3, "a fill ends \(reach) with the edge at \(at)")
                        last = reach
                    }
                    pump(1.0 / 60)
                }
                #expect(frames >= 6 && moved >= 4, "\(frames) frames, \(moved) moving")
                // It set off with the pointer: moving by the second frame.
                #expect(frames - moved <= 2, "\(frames) frames, \(moved) moving")
                // Short names fade over frames, not all at once on the first.
                #expect(drawn.contains { onRight ? $0.minX > wide + 60 : $0.maxX < wide - 60 })
                // Nothing left for the last frame: the fills are the tiles already.
                #expect(abs((last ?? 0) - (onRight ? column + pad : column - pad)) <= 2, "\(last ?? -1)")
                pump(0.3)
                root.layoutSubtreeIfNeeded()
                #expect(!sidebar.isWidened && sidebar.isFolded)
                for view in parts.names + parts.wide {
                    #expect(view.layer?.animation(forKey: "widen.opacity") == nil && view.layer?.animation(forKey: "widen.bounds") == nil)
                }
            }
        }
    }

    @Test func withReduceMotionItOnlyFades() throws {
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root
                controller.window?.orderFrontRegardless()
                let selected = try #require(controller.sidebar.list.row(for: tabs[2])?.layer)
                root.reveal(true)
                let layer = try #require(root.sidebarContainer.layer)
                // Nothing travels: the widened column is there at once.
                #expect(selected.animation(forKey: "widen.shadowPath") == nil)
                #expect(layer.animation(forKey: "slide") == nil && layer.mask == nil)
                #expect(root.sidebarContainer.frame == root.floatingFrame && controller.sidebar.isWidened)
                #expect(root.layer?.animation(forKey: kCATransition) is CATransition, "a fade")
                // Back, the column at once, on a fade.
                root.reveal(false)
                root.layoutSubtreeIfNeeded()
                #expect(selected.animation(forKey: "widen.shadowPath") == nil)
                #expect(root.sidebarContainer.frame == root.columnFrame && !controller.sidebar.isWidened)
                #expect(root.layer?.animation(forKey: kCATransition) is CATransition && root.paneCards[0].layer?.mask == nil)
            }
        }
    }

    @Test func renamingFoldedTypesInTheWholeSidebarsRow() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                controller.sidebar.list.beginRenaming(tab: tabs[2].id)
                #expect(controller.root.isSidebarFloatingVisible)
                let row = try #require(controller.sidebar.list.row(for: tabs[2]) as? TabRowView)
                #expect(row.isRenaming && !row.iconOnly)
                // The pointer going elsewhere leaves it while you type.
                pointer(at: NSPoint(x: 700, y: 300), in: controller.root)
                #expect(controller.root.isSidebarFloatingVisible)
                controller.root.debugEdgePointer(nil)
            }
        }
    }

    /// Renaming a page of a split types on that page's own line in the widened column, where its title was, the other
    /// page's staying (#1057).
    @Test(arguments: [false, true])
    func renamingASplitsPageFoldedTypesOnItsLine(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                fold(controller)
                let sidebar = controller.sidebar
                sidebar.list.beginRenaming(tab: tabs[1].id)
                let row = try #require(sidebar.list.row(for: tabs[1]) as? TabRowView)
                try #require(row.isRenaming && row.renamingPage === tabs[1] && row.stacksTitles)
                pointer(at: NSPoint(x: 500, y: 300), in: controller.root)
                settle(controller)
                row.layoutSubtreeIfNeeded()
                let field = try #require(row.subviews.compactMap { $0 as? PlainTextField }.first)
                let icon = try #require(row.subviews.compactMap { $0 as? FaviconView }.map(\.frame).first { row.half(at: NSPoint(x: $0.midX, y: $0.midY)) == row.renamingPart })
                #expect(field.stringValue == tabs[1].displayTitle && !field.isHidden)
                #expect(field.frame.height > 0 && abs(field.frame.midY - icon.midY) <= 2, "\(field.frame) \(icon)")
                // From beside its icon to the row's inset at the far end.
                let near = onRight ? icon.minX - field.frame.maxX : field.frame.minX - icon.maxX
                let far = onRight ? field.frame.minX : row.bounds.width - field.frame.maxX
                #expect(abs(near - TabRowView.titleOffset) <= 0.5 && abs(far - TabRowView.inset) <= 0.5, "\(field.frame) \(icon)")
                let titles = row.subviews.compactMap { $0 as? Label }.filter { !$0.isHidden && !$0.stringValue.isEmpty }.map(\.stringValue)
                #expect(titles == [tabs[0].displayTitle], "\(titles)")
                controller.root.debugEdgePointer(nil)
            }
        }
    }

    /// `with`, `window` and `fold` for an async body.
    private func withFolded(_ body: (BrowserWindowController, [Tab]) async throws -> Void) async throws {
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = saved
        arguments["addressBarPlace"] = "off"
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        let (controller, _, tabs, close) = try foldedWindow(["GitHub", "Docs", "News"])
        defer { close() }
        settle(controller)
        try await body(controller, tabs)
    }

    private func send(_ type: NSEvent.EventType, at point: NSPoint, in controller: BrowserWindowController) throws {
        let window = try #require(controller.window)
        let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                                    pressure: type == .leftMouseUp || type == .rightMouseUp ? 0 : 1))
        window.sendEvent(event)
    }

    /// Pressed at `start` and carried to `target` (both in `controller`'s window) through the window as a hand does,
    /// the pointer watch ticking while held; `holding` runs at the target before the release.
    private func carry(from start: NSPoint, to target: NSPoint, in controller: BrowserWindowController,
                       holding: (() async -> Void)? = nil) async throws {
        let finger = TouchCarry()
        TouchCarry.starting = finger
        SidebarView.pressedButtons = { 1 }
        defer { TouchCarry.starting = nil; SidebarView.pressedButtons = { 0 } }
        try send(.leftMouseDown, at: start, in: controller)
        try send(.leftMouseDragged, at: NSPoint(x: start.x, y: start.y - 3), in: controller)
        try send(.leftMouseDragged, at: NSPoint(x: start.x, y: start.y - 8), in: controller)
        #expect(finger.isAttached, "picked up")
        for step in 1...6 {
            let point = NSPoint(x: start.x + (target.x - start.x) * CGFloat(step) / 6, y: start.y + (target.y - start.y) * CGFloat(step) / 6)
            finger.move(to: point)
        }
        finger.move(to: target)
        if let holding { await holding() }
        finger.release(at: target)
        SidebarView.pressedButtons = { 0 }
        try send(.leftMouseUp, at: target, in: controller)
        try await Task.sleep(for: .milliseconds(400))
        settle(controller)
    }

    /// Where a drag of what `find` shows starts: its tile in the column at rest, or (`out`) its row in the sidebar out
    /// over the column, brought out by resting on the tile first (#1010).
    private func grab(_ find: () -> NSView?, out: Bool, in controller: BrowserWindowController) throws -> NSPoint {
        controller.sidebar.list.layoutSubtreeIfNeeded()
        let tile = try #require(find())
        guard out else { return middle(tile) }
        rest(on: middle(tile), in: controller)
        try #require(controller.root.isSidebarFloatingVisible, "out over the column")
        controller.sidebar.layoutSubtreeIfNeeded()
        let row = try #require(find())
        return row is SidebarRowView ? NSPoint(x: row.convert(row.bounds, to: nil).minX + 70, y: middle(row).y) : middle(row)
    }

    /// Just inside a tile's or row's top or bottom edge, where the list's line goes rather than a split.
    private func edge(of view: NSView, top: Bool) -> NSPoint {
        let frame = view.convert(view.bounds, to: nil)
        return NSPoint(x: frame.midX, y: top ? frame.maxY - 2 : frame.minY + 2)
    }

    /// A drag through the window's own events carries a tile, from the column at rest or from the sidebar out over it,
    /// as a drag from its row does: up the list to reorder, out onto the page for a split.
    @Test(arguments: [false, true])
    func aTileDragsAsItsRow(_ out: Bool) async throws {
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C", "D"])
        defer { close() }
        let list = controller.sidebar.list
        manager.select(tabs[0])
        settle(controller)
        // Over B: it goes there.
        let start = try grab({ list.row(for: tabs[3]) }, out: out, in: controller)
        let b = try #require(list.row(for: tabs[1]))
        try await carry(from: start, to: edge(of: b, top: true), in: controller)
        #expect(manager.tabs(in: tabs[0].spaceID).map(\.displayTitle) == ["A", "D", "B", "C"], "\(manager.tabs(in: tabs[0].spaceID).map(\.displayTitle))")
        // Out onto the page's right side: a split with the page you're on.
        controller.root.reveal(false)
        settle(controller)
        let next = try grab({ list.row(for: tabs[2]) }, out: out, in: controller)
        let card = controller.root.convert(controller.root.cardFrame, to: nil)
        let target = NSPoint(x: card.maxX - 40, y: card.midY)
        try await carry(from: next, to: target, in: controller) {
            let hint = controller.root.splitDropHint
            let offered = await self.until(3) { hint.isShowing && hint.drop != nil }
            #expect(offered, "the split is offered over the page")
        }
        #expect(manager.split(for: tabs[2]) != nil, "a split with the page")
    }

    /// The pointer drifting right on its way down the column nests nothing, which the column couldn't show, and the
    /// line goes right across it, between nested rows too.
    @Test(arguments: [false, true])
    func aDriftInTheColumnNestsNothing(_ out: Bool) async throws {
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C", "D"])
        defer { close() }
        let list = controller.sidebar.list, step = SidebarListView.folderIndent
        manager.select(tabs[0])
        settle(controller)
        func shown() -> [String] { manager.tabs(in: tabs[0].spaceID).map(\.displayTitle) }
        func line() {
            #expect(list.debugInsertionLine?.minX == 0 && list.debugInsertionLine?.width == list.bounds.width, "\(String(describing: list.debugInsertionLine)) in \(list.bounds.width)")
        }
        let start = try grab({ list.row(for: tabs[3]) }, out: out, in: controller)
        let b = try #require(list.row(for: tabs[1]))
        try await carry(from: start, to: NSPoint(x: start.x + step + 2, y: edge(of: b, top: false).y), in: controller, holding: line)
        #expect(shown() == ["A", "B", "D", "C"])
        #expect(manager.tabs(in: tabs[0].spaceID).allSatisfy { $0.parentID == nil }, "nothing is under another tab")
        // Between a tab two levels in and the tab it's under: the line is as long.
        manager.nest(tabs[1], deeper: true)
        manager.nest(tabs[3], deeper: true)
        manager.nest(tabs[3], deeper: true)
        try #require(tabs[3].parentID == tabs[1].id && tabs[1].parentID == tabs[0].id)
        controller.root.reveal(false)
        settle(controller)
        let next = try grab({ list.row(for: tabs[2]) }, out: out, in: controller)
        let d = try #require(list.row(for: tabs[3]))
        try await carry(from: next, to: NSPoint(x: next.x, y: edge(of: d, top: true).y), in: controller, holding: line)
        #expect(shown() == ["A", "B", "C", "D"])
        #expect(tabs[2].parentID == tabs[1].id, "where the rows leave one place")
    }

    /// What's carried to below an open folder's last page: a tab, and what a level already set in.
    enum BelowAFolder { case tab, nestedTab, groupsTab, anotherFoldersPage }

    /// Nor does it file anything in the folder above the line, or a level it had elsewhere: only the folder's tile or a
    /// place between its pages does.
    @Test(arguments: [(BelowAFolder.tab, false), (.tab, true), (.nestedTab, false), (.groupsTab, true),
                      (.anotherFoldersPage, false), (.anotherFoldersPage, true)])
    func aDriftBelowAFolderInTheColumnStaysOutOfIt(_ carried: BelowAFolder, _ out: Bool) async throws {
        let space = Library.shared.spaces[0].id
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C"], addressed: true)
        defer { close() }
        func pin(_ title: String) throws -> UUID {
            try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/icons/\(title)")!, title: title, to: space)).id
        }
        func folder(_ name: String, with page: UUID) throws {
            let folder = try #require(Library.shared.addFolder(named: name, with: [page], in: space))
            Library.shared.setFolderOpen(folder.id, true)
        }
        var page: UUID?
        switch carried {
        case .tab: break
        case .nestedTab: try #require(manager.nest(tabs[1], deeper: true))
        case .groupsTab: try #require(manager.makeGroup(with: [tabs[1]], name: "Team") != nil)
        case .anotherFoldersPage:
            let other = try pin("Other")
            try folder("Elsewhere", with: other)
            page = other
        }
        let filed = try pin("Filed")
        try folder("Reading", with: filed)
        _ = try pin("Docs")
        settle(controller)
        let list = controller.sidebar.list
        let start = try grab({ page.map { list.row(forBookmark: $0) } ?? list.row(for: tabs[1]) }, out: out, in: controller)
        let last = try #require(list.row(forBookmark: filed))
        try await carry(from: start, to: NSPoint(x: start.x + SidebarListView.folderIndent + 2, y: edge(of: last, top: false).y), in: controller)
        let moved = try #require(page ?? tabs[1].bookmarkID, "pinned where the line was")
        #expect(Library.shared.folderID(containing: moved) == nil)
        let pages = Library.shared.bookmarks(in: space).map(\.id), names = Library.shared.bookmarks(in: space).map(\.title)
        let at = try #require(pages.firstIndex(of: moved))
        #expect(at > 0 && pages[at - 1] == filed && names.dropFirst(at + 1).first == "Docs", "\(names)")
    }

    /// Below the last page of its own folder a page stays in it, wherever the pointer drifts to the right; a step left
    /// takes it out, as in the open sidebar.
    @Test(arguments: [false, true])
    func aStepLeftInTheColumnTakesAPageOutOfItsFolder(_ out: Bool) async throws {
        let space = Library.shared.spaces[0].id
        let (controller, _, _, close) = try foldedWindow(["A", "B"], addressed: true)
        defer { close() }
        let pages = try ["One", "Two"].map { title in
            try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/icons/\(title)")!, title: title, to: space)).id
        }
        let folder = try #require(Library.shared.addFolder(named: "Reading", with: pages, in: space))
        Library.shared.setFolderOpen(folder.id, true)
        settle(controller)
        let list = controller.sidebar.list, step = SidebarListView.folderIndent + 2
        func order() -> [UUID] { Library.shared.bookmarks(in: space).map(\.id).filter(pages.contains) }
        let first = try grab({ list.row(forBookmark: pages[0]) }, out: out, in: controller)
        try await carry(from: first, to: NSPoint(x: first.x + step, y: edge(of: try #require(list.row(forBookmark: pages[1])), top: false).y), in: controller)
        #expect(order() == [pages[1], pages[0]] && Library.shared.folderID(containing: pages[0]) == folder.id)
        controller.root.reveal(false)
        settle(controller)
        let next = try grab({ list.row(forBookmark: pages[1]) }, out: out, in: controller)
        try await carry(from: next, to: NSPoint(x: next.x - step, y: edge(of: try #require(list.row(forBookmark: pages[0])), top: false).y), in: controller)
        #expect(order() == [pages[0], pages[1]] && Library.shared.folderID(containing: pages[1]) == nil)
    }

    /// A tab carried onto the favorites becomes a favorite, as from its row.
    @Test(arguments: [false, true])
    func aTileCarriedOntoTheFavoritesBecomesOne(_ out: Bool) async throws {
        let profile = Library.shared.profileID(ofSpace: Library.shared.spaces[0].id)
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C"], addressed: true)
        defer { close() }
        for name in ["Mail", "Calendar"] { _ = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/icons/\(name)")!, title: name, in: profile) }
        settle(controller)
        let sidebar = controller.sidebar
        let start = try grab({ sidebar.list.row(for: tabs[1]) }, out: out, in: controller)
        let favorites = sidebar.favorites.subviews.compactMap { $0 as? FavoriteTile }.filter { $0.frame.width > 0 }
        let last = try #require(favorites.max { $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY || $0.convert($0.bounds, to: nil).midX < $1.convert($1.bounds, to: nil).midX })
        try await carry(from: start, to: edge(of: last, top: false), in: controller)
        let titles = Library.shared.favoriteTiles(in: profile).map(\.0.title)
        #expect(titles.contains("B"), "\(titles)")
        #expect(!manager.currentTabs.contains { $0 === tabs[1] && $0.bookmarkID == nil })
    }

    /// A tab carried in among the pinned pages is pinned there, as from its row.
    @Test(arguments: [false, true])
    func aTileCarriedAmongThePinnedIsPinned(_ out: Bool) async throws {
        let space = Library.shared.spaces[0].id
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C"], addressed: true)
        defer { close() }
        let docs = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/icons/Docs")!, title: "Docs", to: space))
        settle(controller)
        let list = controller.sidebar.list
        let start = try grab({ list.row(for: tabs[2]) }, out: out, in: controller)
        let pinned = try #require(list.row(forBookmark: docs.id))
        try await carry(from: start, to: edge(of: pinned, top: false), in: controller)
        let marks = Library.shared.bookmarks(in: space).map(\.title)
        #expect(marks.contains("C") && marks.contains("Docs"), "\(marks)")
        #expect(manager.tabs(in: space).allSatisfy { $0.bookmarkID != nil || $0.displayTitle != "C" })
    }

    /// Carried over a shut folder, the folder lights to take it and opens no panel, as its row does; let go there,
    /// it's filed. Carried from the open folder's page out to the tabs, it leaves the folder.
    @Test(arguments: [false, true])
    func aTileGoesIntoAFolderAndOutOfIt(_ out: Bool) async throws {
        let space = Library.shared.spaces[0].id
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C"], addressed: true)
        defer { close() }
        let filed = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/icons/Filed")!, title: "Filed", to: space))
        let folder = try #require(Library.shared.addFolder(named: "Reading", with: [filed.id], in: space))
        Library.shared.setFolderOpen(folder.id, false)
        settle(controller)
        let list = controller.sidebar.list
        let start = try grab({ list.row(for: tabs[0]) }, out: out, in: controller)
        let tile = try #require(list.row(forFolder: folder.id) as? FolderRowView)
        // Out over the column, the row under the pointer may have scrolled the list: back to its top, so the folder is
        // in reach and carrying near the list's top doesn't scroll it.
        if let scroll = tile.enclosingScrollView {
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
        }
        controller.sidebar.layoutSubtreeIfNeeded()
        let row = try #require(list.row(for: tabs[0]))
        let from = out ? NSPoint(x: row.convert(row.bounds, to: nil).minX + 70, y: middle(row).y) : start
        try await carry(from: from, to: middle(tile), in: controller) {
            #expect(tile.isDropTarget, "the folder lights")
            #expect(!controller.folderPeek.isOpen, "no panel while carried")
        }
        let inside = { Library.shared.folder(folder.id)?.bookmarkIDs.compactMap { Library.shared.bookmark($0)?.title } ?? [] }
        #expect(inside().sorted() == ["A", "Filed"], "\(inside())")
        #expect(!manager.tabs(in: space).contains { $0.bookmarkID == nil && $0.displayTitle == "A" })
        // Open, its page out below the tabs: out of the folder, a tab.
        controller.root.reveal(false)
        Library.shared.setFolderOpen(folder.id, true)
        settle(controller)
        let page = try grab({ list.row(forBookmark: filed.id) }, out: out, in: controller)
        let lastTab = try #require(list.row(for: tabs[2]))
        try await carry(from: page, to: edge(of: lastTab, top: false), in: controller)
        #expect(!inside().contains("Filed"), "\(inside())")
        #expect(manager.tabs(in: space).contains { $0.displayTitle == "Filed" && $0.bookmarkID == nil })
    }

    /// From one folded window into another window's column: the tab moves there.
    @Test(arguments: [false, true])
    func aTileGoesToAnotherWindow(_ out: Bool) async throws {
        let (first, manager, tabs, close) = try foldedWindow(["A", "B", "C"], frame: NSRect(x: 0, y: 0, width: 640, height: 600), addressed: true)
        defer { close() }
        let (second, other, theirs, closeSecond) = try foldedWindow(["X", "Y"], frame: NSRect(x: 700, y: 0, width: 640, height: 600), addressed: true)
        defer { closeSecond() }
        // AppKit can fit a new window entirely on a small display, putting its column over the source.
        let source = try #require(first.window), destination = try #require(second.window as? BrowserWindow)
        destination.isParked = true
        destination.setFrameOrigin(NSPoint(x: source.frame.maxX + 60, y: source.frame.minY))
        destination.isParked = false
        try #require(!source.frame.intersects(destination.frame))
        settle(first)
        settle(second)
        let start = try grab({ first.sidebar.list.row(for: tabs[1]) }, out: out, in: first)
        let landing = try #require(second.sidebar.list.row(for: theirs[1]))
        let screen = try #require(second.window).convertPoint(toScreen: edge(of: landing, top: false))
        let target = try #require(first.window).convertPoint(fromScreen: screen)
        try await carry(from: start, to: target, in: first)
        #expect(!manager.currentTabs.contains { $0 === tabs[1] }, "\(manager.currentTabs.map(\.url))")
        #expect(other.currentTabs.contains { $0.url?.lastPathComponent == "B" }, "\(other.currentTabs.map(\.url))")
    }

    /// Let go where no window is: a new window with the tab, as from a row.
    @Test(arguments: [false, true])
    func aTileLetGoOffTheWindowMakesANewOne(_ out: Bool) async throws {
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C"], frame: NSRect(x: 0, y: 0, width: 640, height: 600), addressed: true)
        defer { close() }
        settle(controller)
        let window = try #require(controller.window)
        let screen = try #require(window.screen ?? NSScreen.main).visibleFrame
        // A free place on screen: right of the window, or further along, past a window an earlier run left closing.
        pump(0.5)
        let places = stride(from: window.frame.maxX + 200, to: screen.maxX - 40, by: 120).map { NSPoint(x: $0, y: window.frame.midY) }
        let away = try #require(places.first { place in !NSApp.orderedWindows.contains { $0.isVisible && $0.frame.contains(place) } }, "a free place on screen")
        let before = Set(WindowManager.shared.controllers.map(ObjectIdentifier.init))
        let start = try grab({ controller.sidebar.list.row(for: tabs[1]) }, out: out, in: controller)
        try await carry(from: start, to: window.convertPoint(fromScreen: away), in: controller)
        let made = WindowManager.shared.controllers.filter { !before.contains(ObjectIdentifier($0)) }
        defer { made.forEach { $0.window?.close() } }
        #expect(made.count == 1)
        #expect(made.first?.tabManager.currentTabs.contains { $0.url?.lastPathComponent == "B" } == true)
        #expect(!manager.currentTabs.contains { $0 === tabs[1] })
    }

    /// A favorite carried down into the tabs lands there, as its tile does in the full sidebar.
    @Test(arguments: [false, true])
    func aFavoriteCarriedIntoTheTabs(_ out: Bool) async throws {
        let profile = Library.shared.profileID(ofSpace: Library.shared.spaces[0].id)
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C"], addressed: true)
        defer { close() }
        _ = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/icons/Mail")!, title: "Mail", in: profile)
        settle(controller)
        let sidebar = controller.sidebar
        let start = try grab({ sidebar.favorites.subviews.compactMap { $0 as? FavoriteTile }.first { $0.frame.width > 0 } }, out: out, in: controller)
        let lastTab = try #require(sidebar.list.row(for: tabs[2]))
        try await carry(from: start, to: edge(of: lastTab, top: false), in: controller)
        let titles = Library.shared.favoriteTiles(in: profile).map(\.0.title)
        #expect(!titles.contains("Mail"), "\(titles)")
        #expect(manager.currentTabs.contains { $0.displayTitle == "Mail" }, "\(manager.currentTabs.map(\.displayTitle))")
    }

    /// Carries what `find` shows from its row to where the open sidebar has `space`'s key, over the folded column's foot,
    /// and lets go after longer than a key held over takes to open its space.
    private func carry(_ find: () -> NSView?, overTheKeyOf space: UUID, in controller: BrowserWindowController) async throws {
        let sidebar = controller.sidebar, manager = controller.tabManager, home = manager.currentSpaceID
        // Open first, so the keys have had their places.
        controller.root.setSidebarForm(.full, animated: false)
        settle(controller)
        controller.root.setSidebarForm(.folded, animated: false)
        settle(controller)
        let start = try grab(find, out: true, in: controller)
        let key = middle(try #require(sidebar.dot(for: space))), foot = try #require(sidebar.downloadsButton.superview)
        try #require(foot.convert(foot.bounds, to: nil).contains(key), "over the foot")
        #expect(sidebar.spaceDot(at: key) == nil)
        try await carry(from: start, to: key, in: controller) {
            try? await Task.sleep(for: .milliseconds(600))
            #expect(manager.currentSpaceID == home)
        }
        #expect(manager.currentSpaceID == home)
    }

    /// Folded, the open sidebar's space keys take nothing: a tab held and let go over the foot where they'd be stays in
    /// its space (#1057).
    @Test func aTabLetGoOverTheFootStaysInItsSpace() async throws {
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C"])
        defer { close() }
        let home = tabs[0].spaceID, work = Library.shared.addSpace(name: "Work").id
        try await carry({ controller.sidebar.list.row(for: tabs[0]) }, overTheKeyOf: work, in: controller)
        #expect(tabs[0].spaceID == home && manager.tabs(in: home).contains { $0 === tabs[0] })
    }

    /// A favorite held and let go there stays a favorite, in its place, and becomes no other space's tab (#1057).
    @Test func aFavoriteLetGoOverTheFootGoesBackToItsPlace() async throws {
        let profile = Library.shared.profileID(ofSpace: Library.shared.spaces[0].id)
        let (controller, manager, tabs, close) = try foldedWindow(["A", "B", "C"])
        defer { close() }
        for name in ["Mail", "Calendar"] { _ = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/icons/\(name)")!, title: name, in: profile) }
        let work = Library.shared.addSpace(name: "Work").id, favorites = Library.shared.favoriteTiles(in: profile).map(\.0.id)
        let mail = try #require(Library.shared.favoriteTiles(in: profile).first { $0.0.title == "Mail" }).0.id
        try await carry({ controller.sidebar.tile(for: mail) }, overTheKeyOf: work, in: controller)
        #expect(Library.shared.favoriteTiles(in: profile).map(\.0.id) == favorites)
        #expect(manager.tabs(in: work).isEmpty && manager.tabs(in: tabs[0].spaceID).count == tabs.count)
    }

    /// The sidebar out over the column is the whole sidebar: its row's ×, middle-click and click are the row's.
    @Test func theSlideOutsRowIsTheRowCloseMiddleClickAndClick() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let sidebar = controller.sidebar
                let other = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: "More")
                settle(controller)
                rest(on: middle(try #require(sidebar.list.row(for: other))), in: controller)
                try #require(controller.root.isSidebarFloatingVisible)
                var row = try #require(sidebar.list.row(for: other) as? TabRowView)
                try #require(!row.iconOnly && row.onClose != nil && row.onMiddleClick != nil && row.onRightClick != nil && row.onDragStart != nil)
                row.onClose?()
                #expect(!controller.tabManager.currentTabs.contains { $0 === other })
                settle(controller)
                row = try #require(sidebar.list.row(for: tabs[2]) as? TabRowView)
                let event = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: middle(row), modifierFlags: [], timestamp: 0,
                                                            windowNumber: controller.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 0))
                controller.tabManager.select(tabs[0])
                row.onClick?(event)
                #expect(controller.tabManager.selectedTab === tabs[2])
                controller.root.debugEdgePointer(nil)
            }
        }
    }

    /// Presses on the sidebar out over the column go through the window as AppKit sends them: its ×, its body and its
    /// menu's Close Tab land, and it stays out while pressed or while the menu is open.
    @Test func aPressOnTheSlideOutLandsThroughTheWindow() async throws {
        let (controller, manager, tabs, close) = try foldedWindow(["Wikipedia", "GitHub", "Notes", "Apple"])
        defer { close() }
        let root = controller.root, sidebar = controller.sidebar
        settle(controller)
        rest(on: middle(try #require(sidebar.list.row(for: tabs[0]))), in: controller)
        try #require(root.isSidebarFloatingVisible)
        // The ×.
        var row = try #require(sidebar.list.row(for: tabs[0]) as? TabRowView)
        row.isHovered = true
        row.layoutSubtreeIfNeeded()
        try #require(!row.closeButton.isHidden)
        let x = row.closeButton.convert(NSPoint(x: row.closeButton.bounds.midX, y: row.closeButton.bounds.midY), to: nil)
        try send(.leftMouseDown, at: x, in: controller)
        try send(.leftMouseUp, at: x, in: controller)
        #expect(!manager.currentTabs.contains { $0 === tabs[0] }, "the × closed its tab")
        #expect(root.isSidebarFloatingVisible)
        // The row's body.
        settle(controller)
        row = try #require(sidebar.list.row(for: tabs[1]) as? TabRowView)
        let body = NSPoint(x: row.convert(row.bounds, to: nil).minX + 70, y: middle(row).y)
        try send(.leftMouseDown, at: body, in: controller)
        try send(.leftMouseUp, at: body, in: controller)
        #expect(manager.selectedTab === tabs[1], "a click on the row goes to its page")
        // Its menu's Close Tab, the pointer gone over to the menu and off the sidebar: it stays out for the menu.
        row = try #require(sidebar.list.row(for: tabs[2]) as? TabRowView)
        let on = NSPoint(x: row.convert(row.bounds, to: nil).minX + 70, y: middle(row).y)
        try send(.rightMouseDown, at: on, in: controller)
        try send(.rightMouseUp, at: on, in: controller)
        let menu = try #require(MenuPanel.current)
        defer { MenuPanel.current?.close(animated: false) }
        pointer(at: NSPoint(x: root.bounds.maxX - 40, y: root.bounds.midY), in: root)
        #expect(root.isSidebarFloatingVisible, "out while its menu is open")
        let index = try #require(menu.itemTitles.firstIndex(of: String(localized: "Close Tab", comment: "File menu item")))
        for _ in 0...index { menu.debugKey(125) }
        menu.debugKey(36)
        #expect(!manager.currentTabs.contains { $0 === tabs[2] }, "Close Tab in its menu closed it")
        root.debugEdgePointer(nil)
    }

    /// Out over the column, a row's hover card comes beside the sidebar after the sidebar's usual rest, never over it.
    @Test(arguments: [false, true])
    func theCardComesBesideTheSlideOut(_ onRight: Bool) async throws {
        let (controller, _, tabs, close) = try foldedWindow(["GitHub", "News"])
        defer { close() }
        let root = controller.root
        if onRight { root.setSidebarOnRight(true, animated: false) }
        settle(controller)
        rest(on: middle(try #require(controller.sidebar.list.row(for: tabs[0]))), in: controller)
        try #require(root.isSidebarFloatingVisible)
        let row = try #require(controller.sidebar.list.row(for: tabs[0]) as? TabRowView)
        controller.previews.debugRow = row
        // The pointer stays on the row: hover is read from where it is.
        let on = middle(row)
        SidebarView.pointerInWindow = { on }
        defer { SidebarView.pointerInWindow = nil; controller.previews.hide(); controller.previews.debugRow = nil; root.debugEdgePointer(nil) }
        controller.previews.hover(tabs[0], row: row, bookmark: nil)
        try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay * 1.5))
        #expect(controller.previews.isShowing)
        let card = try #require(root.overlay.subviews.first { $0 is TabPreviewView })
        let sidebar = root.convert(root.sidebarContainer.frame, to: root.overlay)
        if onRight { #expect(card.frame.maxX <= sidebar.minX - Tokens.Space.x2 + 0.5, "\(card.frame) \(sidebar)") }
        else { #expect(card.frame.minX >= sidebar.maxX + Tokens.Space.x2 - 0.5, "\(card.frame) \(sidebar)") }
    }

    /// Resting on a shut folder brings the sidebar out; its row's rest brings the folder's panel beside the sidebar,
    /// and the panel keeps the sidebar out while the pointer is on it.
    @Test func aFoldersPanelOpensBesideTheSlideOutAndKeepsItOut() async throws {
        let space = Library.shared.spaces[0].id
        let (controller, _, _, close) = try foldedWindow(["A"])
        defer { controller.folderPeek.hide(); close() }
        let pins = try (0..<3).map { i in try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/fold/\(i)")!, title: "Page \(i)", to: space)) }
        let folder = try #require(Library.shared.addFolder(named: "Shut", with: pins.map(\.id), in: space))
        Library.shared.setFolderOpen(folder.id, false)
        settle(controller)
        let root = controller.root, sidebar = controller.sidebar
        rest(on: middle(try #require(sidebar.list.row(forFolder: folder.id))), in: controller)
        try #require(root.isSidebarFloatingVisible)
        let row = try #require(sidebar.list.row(forFolder: folder.id) as? FolderRowView)
        controller.folderPeek.debugPointer = .row
        controller.folderPeek.rested(on: folder.id, row: row)
        #expect(controller.folderPeek.isOpen)
        let panel = try #require(root.overlay.subviews.first { $0 is FolderPeekPanel })
        let out = root.convert(root.sidebarContainer.frame, to: root.overlay)
        #expect(panel.frame.minX >= out.maxX, "\(panel.frame) beside \(out)")
        // Over to the panel, off the sidebar: it stays out for the panel.
        pointer(at: root.convert(NSPoint(x: panel.frame.midX, y: panel.frame.midY), from: root.overlay), in: root)
        #expect(root.isSidebarFloatingVisible && controller.folderPeek.isOpen)
        root.debugEdgePointer(nil)
    }


    /// The column's edge takes the pointer: resting there brings nothing out, and a press drags the edge; out, the
    /// sidebar's own edge is the edge.
    @Test func theEdgeTakesThePointerAndBringsNothingOut() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                let strip = root.resizeHandle.frame
                let on = root.convert(NSPoint(x: strip.midX, y: root.convert(try #require(sidebar.list.row(for: tabs[2])).convert(NSPoint.zero, to: nil), from: nil).y), to: nil)
                #expect(root.hitTest(root.superview?.convert(on, from: nil) ?? on) === root.resizeHandle)
                rest(on: on, in: controller)
                #expect(!root.isSidebarFloatingVisible, "the edge's, not the tiles'")
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                #expect(abs(root.resizeHandle.frame.midX - root.sidebarContainer.frame.maxX) <= 1, "the edge follows the sidebar out")
                root.debugEdgePointer(nil)
            }
        }
    }

    /// Folding, unfolding or hiding while it's out: it goes, and nothing is left over the page. VoiceOver reads the
    /// column's tiles as their rows.
    @Test func theSlideOutGoesAsTheFormChangesAndVoiceOverReadsTheTile() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                let tile = try #require(sidebar.list.row(for: tabs[2]))
                #expect(tile.isAccessibilityElement() && tile.accessibilityLabel()?.contains("News") == true, "\(tile.accessibilityLabel() ?? "")")
                rest(on: middle(tile), in: controller)
                try #require(root.isSidebarFloatingVisible)
                choose(.hidden, in: controller)
                settle(controller)
                #expect(!root.isSidebarFloatingVisible && root.sidebarForm == .hidden)
                choose(.folded, in: controller)
                settle(controller)
                #expect(root.sidebarForm == .folded && !root.isSidebarFloatingVisible && sidebar.isFolded)
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                choose(.full, in: controller)
                settle(controller)
                #expect(root.sidebarForm == .full && !root.isSidebarFloatingVisible && !sidebar.isFolded)
                #expect(root.paneCards[0].layer?.mask == nil && root.sidebarContainer.layer?.mask == nil)
                root.debugEdgePointer(nil)
            }
        }
    }

    /// Out and back in mid-way: the pointer leaving sends the edge home from where it is, and back on the column it
    /// turns round from where it is then, the rows' fills and the names with it. No restart, no jump; and a click
    /// on a row lands while it travels (#1010).
    @Test func outAndBackInMidWayItTurnsRoundFromWhereItIs() throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar, manager = controller.tabManager
                controller.window?.orderFrontRegardless()
                defer { SidebarView.pointerInWindow = nil; root.debugEdgePointer(nil) }
                let row = try #require(sidebar.list.row(for: tabs[1])), on = middle(row)
                let page = try #require(root.paneCards[0].layer), ground = try #require(root.layer)
                let column = root.columnFrame.maxX, wide = root.floatingFrame.maxX, pad = Tokens.Sidebar.edge
                @MainActor func edge() -> CGFloat? {
                    guard let mask = page.mask as? CAShapeLayer, let path = (mask.presentation() ?? mask).path else { return nil }
                    return root.convert(path.boundingBox, from: root.paneCards[0]).minX
                }
                @MainActor func from() throws -> CGFloat {
                    let travel = try #require((page.mask as? CAShapeLayer)?.animation(forKey: "travel") as? CABasicAnimation)
                    return root.convert((travel.fromValue as! CGPath).boundingBox, from: root.paneCards[0]).minX
                }
                @MainActor func reach() -> CGFloat? {
                    guard let shown = row.layer?.presentation() else { return nil }
                    return shown.convert(shown.bounds, to: ground.presentation() ?? ground).maxX
                }
                @MainActor func move(to point: NSPoint) {
                    SidebarView.pointerInWindow = { point }
                    root.debugEdgePointer(root.convert(point, from: nil))
                    sidebar.foldedPointer(at: point)
                    root.followPointer()
                }
                // In: out at once. Part of the way, the pointer leaves for the page: home from there.
                move(to: on)
                try #require(root.isSidebarFloatingVisible)
                pump(Tokens.Motion.columnWiden.duration / 3)
                let out = try #require(edge())
                #expect(out > column + 4 && out < wide - 4, "part of the way: \(out)")
                move(to: NSPoint(x: 700, y: on.y))
                #expect(!root.isSidebarFloatingVisible, "back at once")
                let home = try from()
                #expect(abs(home - out) <= 30, "from where it was: \(home) \(out)")
                #expect(sidebar.isWidened, "wide on the way")
                // Back in on the column before it's home: round again from there.
                pump(Tokens.Motion.columnTuck.duration / 3)
                let back = try #require(edge()), fill = try #require(reach())
                #expect(back > column + 2 && back < out + 1, "\(back)")
                #expect(abs(fill - (back - pad)) <= 4, "the fill with it: \(fill) \(back)")
                move(to: on)
                #expect(root.isSidebarFloatingVisible, "round at once")
                let round = try from()
                #expect(abs(round - back) <= 30, "from where it was: \(round) \(back)")
                // One way from there, never back to the column first.
                var edges: [CGFloat] = []
                let until = Date().addingTimeInterval(Tokens.Motion.columnWiden.duration)
                while Date() < until {
                    if let at = edge() { edges.append(at) }
                    pump(1.0 / 60)
                }
                #expect(edges.count >= 5 && (edges.min() ?? 0) >= back - 12, "\(edges) from \(back)")
                #expect(zip(edges, edges.dropFirst()).allSatisfy { $1 >= $0 - 0.5 }, "one way: \(edges)")
                // A click on a row while it travels lands on it.
                move(to: NSPoint(x: 700, y: on.y))
                try #require(!root.isSidebarFloatingVisible)
                move(to: on)
                pump(Tokens.Motion.columnWiden.duration / 4)
                let other = try #require(sidebar.list.row(for: tabs[2]))
                let far = other.convert(NSPoint(x: other.bounds.maxX - 40, y: other.bounds.midY), to: nil)
                try send(.leftMouseDown, at: far, in: controller)
                try send(.leftMouseUp, at: far, in: controller)
                #expect(manager.selectedTab === tabs[2], "a click mid-way")
                pump(0.4)
                #expect(root.isSidebarFloatingVisible && root.sidebarContainer.layer?.mask == nil)
                for name in sidebar.debugWidenedParts.names { #expect(name.layer?.animation(forKey: "widen.opacity") == nil) }
            }
        }
    }

    /// The Whole Screen while the column is widened leaves the page whole, there and after (#1010).
    @Test func theWholeScreenLeavesThePageWhole() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                defer { controller.debugWholeScreen(nil); root.debugEdgePointer(nil) }
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                settle(controller)
                try #require(root.paneCards[0].layer?.mask != nil)
                controller.debugWholeScreen(try #require(controller.tabManager.selectedTab))
                root.layoutSubtreeIfNeeded()
                #expect(root.paneCards[0].layer?.mask == nil && !root.isSidebarFloatingVisible, "whole under The Whole Screen")
                controller.debugWholeScreen(nil)
                pointer(at: NSPoint(x: 700, y: 300), in: root)
                settle(controller)
                #expect(root.paneCards[0].layer?.mask == nil && root.sidebarContainer.layer?.mask == nil, "and after")
                #expect(root.sidebarContainer.frame == root.columnFrame && !sidebar.isWidened)
            }
        }
    }

    /// On its way back the sidebar takes a press only where its edge still shows it: past the edge the press is the
    /// page's, and the column is there at once (#1010).
    @Test(arguments: [false, true])
    func aPressPastTheEdgeOnItsWayBackIsThePages(_ onRight: Bool) throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar, container = root.sidebarContainer
                controller.window?.orderFrontRegardless()
                defer { root.debugEdgePointer(nil) }
                root.reveal(true)
                pump(Tokens.Motion.columnWiden.duration + 0.2)
                try #require(sidebar.isWidened)
                let wide = root.floatingFrame, column = root.columnFrame
                let far = NSPoint(x: onRight ? wide.minX + 12 : wide.maxX - 12, y: wide.midY), near = NSPoint(x: column.midX, y: column.midY)
                #expect(root.hitTest(far)?.isDescendant(of: container) == true, "the sidebar's while it's out")
                root.reveal(false)
                pump(Tokens.Motion.columnTuck.duration / 2)
                try #require(sidebar.isWidened && container.frame == wide, "still laid out wide")
                #expect(root.hitTest(far)?.isDescendant(of: container) != true, "past the edge: the page's")
                #expect(root.hitTest(near)?.isDescendant(of: container) == true, "the column is still the sidebar's")
                try send(.leftMouseDown, at: root.convert(far, to: nil), in: controller)
                try send(.leftMouseUp, at: root.convert(far, to: nil), in: controller)
                #expect(!sidebar.isWidened && container.frame == column, "the column at once")
                #expect(root.paneCards[0].layer?.mask == nil && container.layer?.mask == nil)
            }
        }
    }

    /// A favorite carried by a finger presses no mouse button: the carry itself holds the column out (#1010).
    @Test func aCarriedFavoriteHoldsItOut() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                defer { sidebar.favorites.debugCarry(false); sidebar.pinnedTiles.debugCarry(false); root.debugEdgePointer(nil) }
                for grid in [sidebar.favorites, sidebar.pinnedTiles] {
                    rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                    try #require(root.isSidebarFloatingVisible)
                    // Carried: the button is down for as long as it is.
                    SidebarView.pressedButtons = { 1 }
                    defer { SidebarView.pressedButtons = { 0 } }
                    grid.debugCarry(true)
                    #expect(sidebar.isCarrying)
                    pointer(at: NSPoint(x: 700, y: 300), in: root)
                    #expect(root.isSidebarFloatingVisible, "held while carried")
                    // Let go of, whether or not the carry heard it.
                    SidebarView.pressedButtons = { 0 }
                    #expect(!sidebar.isCarrying)
                    pointer(at: NSPoint(x: 700, y: 300), in: root)
                    #expect(!root.isSidebarFloatingVisible)
                    settle(controller)
                }
            }
        }
    }

    /// A docked Mini the widened column stays clear of is not covered by it, and is left as it is; one it would lie
    /// over is (#1010).
    @Test func aDockedMiniClearOfTheColumnIsLeftAlone() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                let was = root.inPageMiniFrame, slid = root.onInPageMiniSlide
                defer { root.inPageMiniFrame = was; root.onInPageMiniSlide = slid; root.debugEdgePointer(nil) }
                var slides = 0
                root.onInPageMiniSlide = { _, _ in slides += 1 }
                let wide = root.floatingFrame
                for (frame, covers) in [(NSRect(x: wide.maxX + 300, y: 100, width: 200, height: 120), false), (NSRect(x: wide.maxX - 40, y: 100, width: 200, height: 120), true)] {
                    root.inPageMiniFrame = { frame }
                    slides = 0
                    rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                    try #require(root.isSidebarFloatingVisible)
                    #expect(root.coversInPageMini == covers && (slides > 0) == covers, "\(frame): \(slides)")
                    pointer(at: NSPoint(x: 700, y: 300), in: root)
                    settle(controller)
                    #expect(!root.coversInPageMini)
                }
            }
        }
    }

    /// A page with another mask on it (sliding between spaces, #649) keeps that mask: the cut waits for it, and is
    /// never left behind in its place (#1010).
    @Test func thePagesOwnMaskStays() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                defer { root.debugEdgePointer(nil) }
                let page = try #require(root.paneCards[0].layer), other = CALayer()
                other.name = "slide"
                other.backgroundColor = NSColor.black.cgColor
                other.frame = page.bounds
                page.mask = other
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                settle(controller)
                #expect(page.mask === other, "kept")
                // Its slide over: the cut comes with the next layout.
                page.mask = nil
                root.needsLayout = true
                root.layoutSubtreeIfNeeded()
                #expect(page.mask?.name == BrowserRootView.cutKey)
                page.mask = other
                pointer(at: NSPoint(x: 700, y: 300), in: root)
                settle(controller)
                #expect(page.mask === other, "not taken off with the cut")
                page.mask = nil
            }
        }
    }

    /// Only rows that show, whole or in part, travel with the edge: a long list's rows out of sight are left alone
    /// (#1010).
    @Test func onlyRowsInSightTravel() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                for n in 0..<60 { _ = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: "Tab \(n)") }
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                defer { root.debugEdgePointer(nil) }
                root.debugEdgePointer(NSPoint(x: 20, y: root.bounds.midY))
                root.reveal(true)
                settle(controller)
                let parts = sidebar.debugWidenedParts
                let rows = parts.wide.filter { $0 is TabRowView }
                let all = sidebar.list.subviews.filter { $0 is TabRowView && !$0.isHidden }
                #expect(!rows.isEmpty && rows.count == all.filter { !$0.visibleRect.isEmpty }.count, "\(rows.count) of \(all.count)")
                #expect(rows.count < controller.tabManager.currentTabs.count, "\(rows.count) rows for \(controller.tabManager.currentTabs.count) tabs")
                #expect((parts.wide + parts.names).allSatisfy { !$0.visibleRect.isEmpty })
            }
        }
    }

    /// Widened, a click on the address or ⌘L edits it where it is: the bar opens over that address and the column
    /// stays out while it's up. At rest ⌘L opens the bar on the window as before (#1010).
    @Test func widenedTheAddressIsEditedInPlace() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar, bar = controller.commandBar
                defer { bar.dismiss(restoringFocus: false); root.debugEdgePointer(nil) }
                // At rest: the bar on the window, over no address of the column's, and nothing widens.
                controller.openLocation(nil)
                #expect(bar.isVisible && bar.editingAnchor !== sidebar.address && !root.isSidebarFloatingVisible)
                bar.dismiss(restoringFocus: false)
                for byKey in [false, true] {
                    rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                    try #require(root.isSidebarFloatingVisible)
                    settle(controller)
                    if byKey { controller.openLocation(nil) } else { controller.sidebarOpenCommandBar() }
                    #expect(bar.isVisible && bar.mode == .editCurrent && bar.editingAnchor === sidebar.address, "over the column's address")
                    #expect(root.isSidebarFloatingVisible && sidebar.isWidened, "the column stays out")
                    // The pointer off over the page: held while the bar is up.
                    pointer(at: NSPoint(x: 700, y: 300), in: root)
                    #expect(root.isSidebarFloatingVisible, "held")
                    bar.dismiss(restoringFocus: false)
                    pointer(at: NSPoint(x: 700, y: 300), in: root)
                    #expect(!root.isSidebarFloatingVisible, "back once the bar is gone")
                    settle(controller)
                    pump(0.3)
                }
            }
        }
    }

    /// Without the lights, as in full screen, the toggle stands in the column in their place; widened, Back, Forward and
    /// Reload come at the far end of its row and the address under them, where the open sidebar has them. Frames only:
    /// no real full screen (#1010).
    @Test(arguments: [false, true])
    func withoutTheLightsTheToggleStandsInTheColumn(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                let root = controller.root, sidebar = controller.sidebar
                defer { root.debugEdgePointer(nil) }
                @MainActor func frame(_ view: NSView) -> NSRect { view.convert(view.bounds, to: nil) }
                settle(controller)
                withoutLights(controller)
                let open = topButtons(sidebar).map(frame), openAddress = frame(sidebar.address)
                fold(controller)
                let first = try firstTile(sidebar)
                withoutLights(controller)
                let toggle = frame(sidebar.sidebarButton)
                #expect(!sidebar.sidebarButton.isHidden && sidebar.addressButtons.allSatisfy(\.isHidden))
                #expect(abs(toggle.midX - frame(sidebar).midX) <= 0.5 && toggle.midY == open[3].midY, "\(toggle) open \(open)")
                #expect(try firstTile(sidebar) == first, "the tiles where they are under the lights")
                #expect(sidebar.foldedName(at: middle(sidebar.sidebarButton))?.name == "Show Sidebar", "named beside the column")
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                settle(controller)
                withoutLights(controller)
                #expect(frame(sidebar.sidebarButton) == toggle, "nothing moves")
                let buttons = topButtons(sidebar).map(frame)
                #expect(topButtons(sidebar).allSatisfy { !$0.isHidden } && !sidebar.address.isHiddenOrHasHiddenAncestor)
                #expect(buttons.allSatisfy { $0.midY == toggle.midY }, "\(buttons)")
                if !onRight { #expect(Array(buttons[0...2]) == Array(open[0...2]), "\(buttons) open \(open)") }
                #expect(buttons[1].minX == buttons[0].maxX && buttons[2].minX == buttons[1].maxX, "in reading order")
                #expect(frame(sidebar.address) == openAddress, "\(frame(sidebar.address)) open \(openAddress)")
            }
        }
    }

    /// With the edge home, every fill and line is already where the column has it, so nothing moves as it's laid out.
    @Test(arguments: [false, true])
    func theWayBackEndsWhereTheColumnHasThings(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                controller.window?.orderFrontRegardless()
                root.debugEdgePointer(NSPoint(x: onRight ? root.bounds.maxX - 20 : 20, y: root.bounds.midY))
                defer { root.debugEdgePointer(nil) }
                root.reveal(true)
                settle(controller)
                try #require(sidebar.isWidened)
                let parts = sidebar.debugWidenedParts.wide.filter { !($0 is AddressView) }
                #expect(parts.contains { $0.frame.height <= 1 }, "the lines among them")
                root.debugTuck(progress: 1)
                let landed = parts.map { $0.convert($0.bounds, to: nil) }
                root.debugTuck(progress: nil)
                root.debugEdgePointer(NSPoint(x: root.bounds.midX, y: root.bounds.midY))
                root.reveal(false)
                settle(controller)
                pump(0.3)
                root.layoutSubtreeIfNeeded()
                try #require(!sidebar.isWidened)
                for (part, frame) in zip(parts, landed) where part.window != nil && !part.isHiddenOrHasHiddenAncestor {
                    let own = part.convert(part.bounds, to: nil)
                    #expect(abs(own.minX - frame.minX) <= 0.5 && abs(own.maxX - frame.maxX) <= 0.5, "\(type(of: part)) \(frame) then \(own)")
                }
            }
        }
    }

    /// Widened, the foot's buttons are rows: each button where the column has it, its name beside it where a tab's title
    /// starts, the whole row pressing it (#1010).
    @Test(arguments: [false, true])
    func widenedTheFootsButtonsAreNamedRows(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                let keys: [InteractiveView] = [sidebar.foldedSpaceButton, sidebar.miniButton, sidebar.downloadsButton]
                let rested = keys.map { $0.convert($0.bounds, to: nil) }, rows = sidebar.debugControlRows
                #expect(rows.count == 3 && rows.allSatisfy { $0.isHidden }, "no rows in the column")
                rest(on: middle(try #require(sidebar.list.row(for: tabs[0]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                settle(controller)
                #expect(keys.map { $0.convert($0.bounds, to: nil) } == rested, "the foot stays")
                // On screen, where the foot's presses reach it as any view's do.
                controller.window?.orderFrontRegardless()
                let tab = try #require(sidebar.list.row(for: tabs[0]) as? TabRowView)
                let tabRow = tab.convert(tab.bounds, to: nil), tabTitle = tab.title.convert(tab.title.bounds, to: nil)
                // The space you're in by its name in a row's ink; commands in the quiet ink New Tab has. Zigzag Mini only
                // while Minis are open.
                let space = try #require(Library.shared.space(sidebar.foldedSpaceButton.spaceID)?.name)
                #expect(rows[0].title.stringValue == space && rows[2].title.stringValue == "Downloads" && rows[1].isHidden == sidebar.miniButton.isHidden)
                let newTab = try #require(sidebar.list.subviews.compactMap { $0 as? NewTabRowView }.first)
                #expect(rows[0].title.textColor == tab.title.textColor && rows[2].title.textColor == newTab.title.textColor && rows[2].title.textColor != tab.title.textColor)
                for (row, key) in zip(rows, keys) where !row.isHidden {
                    let frame = row.convert(row.bounds, to: nil), name = row.title.convert(row.title.bounds, to: nil), at = key.convert(key.bounds, to: nil)
                    #expect(frame.minX == tabRow.minX && frame.maxX == tabRow.maxX && frame.midY == at.midY && frame.height == Tokens.Sidebar.foldedTile, "\(frame) \(at)")
                    if onRight { #expect(abs(name.maxX - tabTitle.maxX) <= 0.5, "\(name) \(tabTitle)") } else { #expect(abs(name.minX - tabTitle.minX) <= 0.5, "\(name) \(tabTitle)") }
                    #expect(key.isInert && row.title.font == tab.title.font, "the row has the hover")
                    // A press on its name's side, clear of its icon, clicks its button exactly once.
                    #expect(row.drawsMenu == key.drawsMenu && row.holdOpensMenu == key.holdOpensMenu)
                    let was = key.onClick
                    var pressed = 0
                    key.onClick = { _ in pressed += 1 }
                    defer { key.onClick = was }
                    let point = row.convert(NSPoint(x: onRight ? 30 : row.bounds.maxX - 30, y: row.bounds.midY), to: nil)
                    try send(.leftMouseDown, at: point, in: controller)
                    #expect(row.isPressed, "pressed: \(row.title.stringValue)")
                    try send(.leftMouseUp, at: point, in: controller)
                    #expect(pressed == 1, "\(row.title.stringValue): \(pressed)")
                }
                // Names like the rest: faded going back, and gone with the column. So are the buttons beside the lights.
                let names = sidebar.debugWidenedParts.names
                #expect(rows.filter { !$0.isHidden }.allSatisfy { row in names.contains { $0 === row.title } })
                #expect(topButtons(sidebar).allSatisfy { button in names.contains { $0 === button } })
                root.debugEdgePointer(nil)
                root.reveal(false)
                settle(controller)
                pump(0.3)
                root.layoutSubtreeIfNeeded()
                #expect(rows.allSatisfy { $0.isHidden } && keys.allSatisfy { !$0.isInert })
                #expect(keys.map { $0.convert($0.bounds, to: nil) } == rested)
            }
        }
    }

    /// Widened, every name sits on its icon, its caps centered on the icon by `Label.centeredY`, and every name starts
    /// at one line: tabs, a split's pages, favorites and the foot's rows alike, mirrored on the right (#1028).
    @Test(arguments: [false, true])
    func widenedNamesSitOnTheirIconsAndStartAtOneLine(_ onRight: Bool) throws {
        try with(["addressBarPlace": "off", "sidebarOnRight": onRight]) {
            try window(onRight: onRight) { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible && sidebar.isWidened)
                settle(controller)
                var pairs: [(name: Label, icon: NSRect, what: String)] = []
                @MainActor func visible(_ view: NSView) -> Bool { !view.isHiddenOrHasHiddenAncestor && view.alphaValue > 0 }
                @MainActor func lines(_ view: NSView, _ what: String) {
                    let icons = view.subviews.compactMap { $0 as? FaviconView }.filter(visible).map { $0.convert($0.bounds, to: nil) }.sorted { $0.midY > $1.midY }
                    let names = view.subviews.compactMap { $0 as? Label }.filter { visible($0) && !$0.stringValue.isEmpty }
                        .sorted { $0.convert($0.bounds, to: nil).midY > $1.convert($1.bounds, to: nil).midY }
                    for (name, icon) in zip(names, icons) { pairs.append((name, icon, "\(what) \(name.stringValue)")) }
                }
                for tab in tabs { if let row = sidebar.list.row(for: tab) { lines(row, "tab") } }
                for tile in sidebar.favorites.subviews.compactMap({ $0 as? FavoriteTile }) where visible(tile) { lines(tile, "favorite") }
                for row in sidebar.debugControlRows where visible(row) && visible(row.title) {
                    if let button = row.button { pairs.append((row.title, button.convert(button.bounds, to: nil), "row \(row.title.stringValue)")) }
                }
                try #require(pairs.count >= 6, "\(pairs.map { $0.what })")
                var starts: [CGFloat] = []
                for pair in pairs {
                    let frame = pair.name.convert(pair.name.bounds, to: nil), caps = pair.name.capsSpan
                    // Window terms run up: the caps' middle is down from the line's top.
                    let middle = frame.maxY - (caps.top + caps.bottom) / 2
                    #expect(abs(middle - pair.icon.midY) <= 0.5, "\(pair.what): caps \(middle) icon \(pair.icon.midY)")
                    starts.append(onRight ? frame.maxX : frame.minX)
                }
                #expect((starts.max() ?? 0) - (starts.min() ?? 0) <= 0.5, "\(zip(pairs.map { $0.what }, starts).map { "\($0) \($1)" })")
                root.debugEdgePointer(nil)
            }
        }
    }

    /// Back from the whole sidebar out over it, the column is scrolled exactly where it was.
    @Test func theColumnComesBackScrolledWhereItWas() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                for i in 0..<30 { _ = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: "More \(i)") }
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                let scroll = try #require(sidebar.list.enclosingScrollView)
                scroll.contentView.scroll(to: NSPoint(x: 0, y: 120))
                scroll.reflectScrolledClipView(scroll.contentView)
                settle(controller)
                let before = scroll.contentView.bounds.origin.y
                let more = try #require(controller.tabManager.currentTabs.first { tab in
                    // A tile well inside what the scrolled column shows.
                    let shown = scroll.convert(scroll.bounds, to: nil).insetBy(dx: 0, dy: 40)
                    return tab.displayTitle.hasPrefix("More") && sidebar.list.row(for: tab).map { shown.contains(self.middle($0)) } == true
                })
                rest(on: middle(try #require(sidebar.list.row(for: more))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                pointer(at: NSPoint(x: 700, y: 300), in: root)
                try #require(!root.isSidebarFloatingVisible)
                root.layoutSubtreeIfNeeded()
                #expect(scroll.contentView.bounds.origin.y == before, "\(scroll.contentView.bounds.origin.y) \(before)")
                root.debugEdgePointer(nil)
            }
        }
    }


    /// Its toggle out over the column is the toggle: it hides the sidebar, as ⌃S, and brings the column back.
    @Test func theToggleOutOverTheColumnIsControlS() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root, sidebar = controller.sidebar
                rest(on: middle(try #require(sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                sidebar.sidebarButton.onClick?(NSEvent())
                settle(controller)
                // As ⌃S: the column opens to the whole sidebar, docked, and closes back to the column (#1028).
                #expect(root.sidebarForm == .full && !root.isSidebarFloatingVisible)
                sidebar.sidebarButton.onClick?(NSEvent())
                settle(controller)
                #expect(root.sidebarForm == .folded && !root.isSidebarFloatingVisible)
                root.debugEdgePointer(nil)
            }
        }
    }

    /// The command bar opening sends the sidebar out over the column back: the bar is on the window.
    @Test func theCommandBarSendsItBack() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                fold(controller)
                let root = controller.root
                rest(on: middle(try #require(controller.sidebar.list.row(for: tabs[2]))), in: controller)
                try #require(root.isSidebarFloatingVisible)
                controller.commandBar.show(mode: .newTab)
                defer { controller.commandBar.dismiss(restoringFocus: false); root.debugEdgePointer(nil) }
                #expect(!root.isSidebarFloatingVisible)
            }
        }
    }

    /// Keyboard focus onto a tile brings the whole sidebar out at once, the focus on its row; the focus leaving lets it go.
    @Test func keyboardFocusOnATileBringsItOut() throws {
        let (controller, _, tabs, close) = try foldedWindow(["A", "B", "C"])
        defer { close() }
        settle(controller)
        let root = controller.root, sidebar = controller.sidebar
        root.debugEdgePointer(NSPoint(x: 700, y: 300))
        defer { root.debugEdgePointer(nil) }
        let tile = try #require(sidebar.list.row(for: tabs[1]) as? InteractiveView)
        tile.keyboardFocusChanged?(true)
        #expect(root.isSidebarFloatingVisible, "at once")
        let row = try #require(sidebar.list.row(for: tabs[1]))
        #expect(controller.window?.firstResponder === row, "\(String(describing: controller.window?.firstResponder))")
        // Focus in it: it stays with the pointer away.
        let later = ProcessInfo.processInfo.systemUptime + 5
        root.followPointer(at: later)
        root.followPointer(at: later + 1)
        #expect(root.isSidebarFloatingVisible)
        // Focus gone: it goes.
        controller.window?.makeFirstResponder(nil)
        root.followPointer(at: later + 2)
        root.followPointer(at: later + 3)
        #expect(!root.isSidebarFloatingVisible)
    }

    /// So does a favorite's tile, and a pinned tab's with pinned tabs as tiles.
    @Test(arguments: [true, false])
    func keyboardFocusOnAFavoriteOrPinnedTileBringsItOut(_ favorite: Bool) throws {
        try with(["addressBarPlace": "off", SidebarView.pinnedTilesKey: true]) {
            try window { controller, _ in
                let space = Library.shared.spaces[0].id
                let pin = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/icons/pin")!, title: "Pin", to: space))
                fold(controller)
                controller.reloadPinnedTiles()
                settle(controller)
                let root = controller.root, sidebar = controller.sidebar
                root.debugEdgePointer(NSPoint(x: 700, y: 300))
                defer { root.debugEdgePointer(nil) }
                let mark = try #require(favorite ? Library.shared.favorites(in: Library.shared.profileID(ofSpace: space)).last : pin)
                let tile = try #require((favorite ? sidebar.favorites : sidebar.pinnedTiles).tile(for: mark.id) as? FavoriteTile)
                try #require(sidebar.isFolded && !root.isSidebarFloatingVisible)
                tile.keyboardFocusChanged?(true)
                #expect(root.isSidebarFloatingVisible, "at once")
                #expect(controller.window?.firstResponder === tile, "\(String(describing: controller.window?.firstResponder))")
            }
        }
    }

    /// The Mini player keeps clear of the whole sidebar out over the column, not of the column's width alone.
    @Test func theMiniPlayerKeepsClearOfTheWholeSlideOut() throws {
        let (controller, _, tabs, close) = try foldedWindow(["A", "B"])
        defer { close() }
        settle(controller)
        rest(on: middle(try #require(controller.sidebar.list.row(for: tabs[0]))), in: controller)
        defer { controller.root.debugEdgePointer(nil) }
        try #require(controller.root.isSidebarFloatingVisible)
        let frame = try #require(controller.miniPlayer.debugRevealedSidebarFrame)
        #expect(abs(frame.width - controller.root.sidebarWidth) <= 0.5, "\(frame)")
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
                // A real press and drag there, through the window, in the title bar's band: the edge moves, the window
                // doesn't.
                let top = root.isFlipped ? CGFloat(10) : root.bounds.maxY - 10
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

    /// The whole sidebar, on screen but away from the pointer, with the second of two tabs selected.
    private func withPreviews(_ body: (BrowserWindowController, [Tab]) async throws -> Void) async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = ["GitHub", "News"].map { manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: $0) }
        manager.select(tabs[1])
        let kept = BrowserRootView.defaults, name = "SidebarIconsTests.previews"
        BrowserRootView.defaults = UserDefaults(suiteName: name)!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: name); BrowserRootView.defaults = kept }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 640),
                                                 sidebarVisible: true)
        defer { controller.previews.hide(); controller.previews.debugRow = nil; controller.window?.close() }
        controller.root.layoutSubtreeIfNeeded()
        controller.window?.orderFrontRegardless()
        controller.sidebar.layoutSubtreeIfNeeded()
        try await body(controller, tabs)
    }

    /// Rests the pointer on `row` for as long as a card takes to come.
    private func rest(on row: NSView, _ tab: Tab, bookmark: Bookmark? = nil, in controller: BrowserWindowController) async throws {
        controller.previews.debugRow = row
        controller.previews.hover(tab, row: row, bookmark: bookmark)
        try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay * 1.5))
    }

    @Test func pressingWhileWaitingForAPreviewKeepsItHidden() async throws {
        try await withPreviews { controller, tabs in
            let row = try #require(controller.sidebar.list.row(for: tabs[0]))
            let previews = controller.previews
            previews.debugRow = row
            previews.hover(tabs[0], row: row, bookmark: nil)
            let saved = SidebarView.pressedButtons
            defer { SidebarView.pressedButtons = saved }
            SidebarView.pressedButtons = { 1 }
            try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay * 1.5))
            #expect(!previews.isShowing)

            SidebarView.pressedButtons = saved
            try await rest(on: row, tabs[0], in: controller)
            #expect(previews.isShowing)
        }
    }

    /// A row's own menu keeps the page's card away as the Mac's menus do: the one about to come, the one that's out,
    /// and any other while it's open.
    @Test func noPreviewBesideARowsOpenMenu() async throws {
        try await withPreviews { controller, tabs in
            let previews = controller.previews
            let row = try #require(controller.sidebar.list.row(for: tabs[0]) as? InteractiveView)
            previews.debugRow = row
            previews.hover(tabs[0], row: row, bookmark: nil)
            #expect(row.showContextMenu())
            let menu = try #require(MenuPanel.current)
            defer { MenuPanel.current?.close(animated: false) }
            try await Task.sleep(for: .seconds(Tokens.Motion.previewDelay * 1.5))
            #expect(!previews.isShowing)
            try await rest(on: row, tabs[0], in: controller)
            #expect(!previews.isShowing)
            menu.close(animated: false)
            try await rest(on: row, tabs[0], in: controller)
            try #require(previews.isShowing)
            #expect(row.showContextMenu())
            #expect(!previews.isShowing && !previews.isTicking)
        }
    }

    @Test func aPreviewOnlyShowsMemoryForTheCurrentPageProcess() async throws {
        try await withPreviews { controller, tabs in
            let tab = tabs[0], view = tab.ensureWebView()
            view.loadHTMLString("<title>Reading</title>", baseURL: nil)
            try #require(await until { view.title == "Reading" && !view.isLoading })
            let card = TabPreviewView(), width = Tokens.Metric.previewWidth
            let words = "About 180 MB of memory"
            if let page = PreviewProcess.current(view) {
                let old = PreviewProcess(view: page.view, pid: page.pid + 1)
                #expect(card.show(tab: tab, bookmark: nil, memory: [old: words]) == nil)
                #expect(card.footerHeight(width: width) == TabPreviewView.footerHeight)
                #expect(card.show(tab: tab, bookmark: nil, memory: [page: words]) == words)
                #expect(card.footerHeight(width: width) > TabPreviewView.footerHeight)
                let row = try #require(controller.sidebar.list.row(for: tab))
                try await rest(on: row, tab, in: controller)
                if ProcessMemory.footprint(page.pid) != nil {
                    #expect(row.accessibilityHelp()?.contains("of memory") == true)
                }
                // A result still on its way mustn't reopen a dismissed card or put the old help back.
                controller.previews.hover(tab, row: row, bookmark: nil)
                controller.previews.hide()
                try await Task.sleep(for: .milliseconds(100))
                #expect(!controller.previews.isShowing && !controller.previews.isTicking)
                #expect(row.accessibilityHelp()?.contains("of memory") != true)
            }
            let restored = Tab(url: tab.url, spaceID: tab.spaceID)
            restored.isRestored = true
            #expect(card.show(tab: restored, bookmark: nil) == nil)
            #expect(restored.webView == nil && restored.notLoadedNote != nil)
            #expect(card.footerHeight(width: width) > TabPreviewView.footerHeight)
            #expect(card.show(tab: nil, bookmark: nil) == nil)
            #expect(card.footerHeight(width: width) == TabPreviewView.footerHeight)
        }
    }

    /// The card names the page it shows as its row does: a pinned page by its own name, the page it moved on to by its
    /// title, and a tab leading a split with it by the tab's.
    @Test func thePreviewIsNamedForThePageItShows() async throws {
        try await withPreviews { controller, tabs in
            let manager = controller.tabManager, space = tabs[0].spaceID
            @MainActor func names() -> [String] {
                let card = controller.root.overlay.subviews.compactMap { $0 as? TabPreviewView }.last
                return card?.subviews.flatMap(\.subviews).compactMap { $0 as? Label }.filter { !$0.isHidden }.map(\.stringValue) ?? []
            }
            /// A page pinned as "Pin <name>", its tab on `page`.
            @MainActor func pinned(_ name: String, on page: String) throws -> (tab: Tab, pin: Bookmark) {
                let pin = try #require(Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/\(name)")!, title: "Pin \(name)", to: space))
                let tab = Tab(url: URL(string: "http://127.0.0.1:9/\(page)")!, title: "Page \(page)", spaceID: space)
                manager.adoptBookmarkTab(tab, bookmarkID: pin.id)
                return (tab, pin)
            }
            @MainActor func named(_ page: (tab: Tab, pin: Bookmark)) async throws -> String? {
                controller.previews.hide()
                controller.sidebar.list.reload(animated: false)
                controller.sidebar.layoutSubtreeIfNeeded()
                let row = try #require(controller.sidebar.list.row(forBookmark: page.pin.id))
                try await rest(on: row, page.tab, bookmark: page.pin, in: controller)
                try #require(controller.previews.isShowing)
                return names().first
            }
            let home = try pinned("repo", on: "repo"), moved = try pinned("docs", on: "docs/12")
            let atHome = try await named(home), away = try await named(moved)
            #expect(atHome == "Pin repo" && away == "Page docs/12")
            manager.makeSplit(tabs[0], with: home.tab)
            manager.select(tabs[1])
            let led = try await named(home)
            #expect(led == tabs[0].displayTitle)
        }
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
                    if Tokens.Space.snap(reach) < narrowest { return (.folded, nil) }
                    return (.full, Tokens.Space.snap(min(max(reach, narrowest), Tokens.Metric.sidebarMaxWidth)))
                }
                // In from the whole sidebar to hidden, and out again, two points a step.
                let inward = Array(stride(from: root.sidebarWidth, through: 2, by: -2)), outward = Array(stride(from: CGFloat(4), through: 320, by: 2))
                for path in [inward, outward] {
                    var wrong: [String] = []
                    try press(controller, along: path) { root, reach in
                        let (form, width) = expected(reach)
                        if form == .folded {
                            let minimum = Tokens.Sidebar.compactMinWidth
                            let columnWidth = reach < (minimum + column) / 2 ? column : max(minimum, Tokens.Space.snap(reach))
                            if root.dockedWidth != columnWidth { wrong.append("\(reach): column \(root.dockedWidth)") }
                        }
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
                choose(.folded, in: controller)
                // Mid-slide: straight out again from the column.
                try press(controller, along: Array(stride(from: CGFloat(40), through: 260, by: 4)))
                #expect(root.sidebarForm == .full && root.sidebarWidth == 260)
                choose(.folded, in: controller)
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
        root.setSidebarForm(.hidden, animated: false)
        #expect(root.sidebarForm == .hidden)
        root.debugEdgePointer(away)
        root.debugEdgePointer(edge)
        #expect(await until { root.isSidebarFloatingVisible })
        #expect(!controller.sidebar.isFolded && !root.isFolded)
        #expect(root.sidebarContainer.frame.width == root.sidebarWidth)
        // And ⌃S from there opens the whole sidebar, docked, not floating (#1028).
        controller.toggleBrowserSidebar(nil)
        root.layoutSubtreeIfNeeded()
        #expect(root.sidebarForm == .full && !root.isFolded && !root.isSidebarFloatingVisible && !controller.sidebar.isFolded)
    }

    // MARK: The menu


    /// View › Sidebar's item for `form`, as the menu bar has it.
    private func formItem(_ form: BrowserRootView.SidebarForm) -> NSMenuItem {
        let item = NSMenuItem(title: form.title, action: #selector(BrowserWindowController.chooseSidebarForm(_:)), keyEquivalent: "")
        item.tag = form.rawValue
        return item
    }

    /// The form chosen from View › Sidebar.
    private func choose(_ form: BrowserRootView.SidebarForm, in controller: BrowserWindowController) {
        controller.chooseSidebarForm(formItem(form))
    }

    @Test func theViewMenuAndTheTogglesMenuListTheThreeForms() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let root = controller.root
                let forms: [BrowserRootView.SidebarForm] = [.full, .folded, .hidden]
                // The menu bar: View › Sidebar holds the three, in this order.
                let menu = MainMenu.build()
                let sidebar = try #require(menu.items.flatMap { $0.submenu?.items ?? [] }.first { $0.submenu?.items.first?.action == #selector(BrowserWindowController.chooseSidebarForm(_:)) })
                let listed = try #require(sidebar.submenu).items
                #expect(listed.map(\.title) == BrowserRootView.SidebarForm.allCases.map(\.title))
                #expect(Set(listed.map(\.title)).count == 3)
                for form in forms {
                    choose(form, in: controller)
                    settle(controller)
                    #expect(root.sidebarForm == form)
                    // Checked in the menu bar and in the toggle's menu alike, under the same names.
                    let checked = forms.map { other -> Bool in
                        let item = formItem(other)
                        #expect(controller.validateMenuItem(item))
                        return item.state == .on
                    }
                    #expect(checked == forms.map { $0 == form })
                    let toggle = controller.sidebarFormsMenu().items
                    #expect(toggle.map(\.title) == listed.map(\.title))
                    #expect(toggle.map { $0.state == .on } == checked)
                }
                // The toggle's right-click opens it, in the bar and in the sidebar.
                for button in [controller.sidebar.sidebarButton, root.topBar.sidebarButton] {
                    let menu = try #require(button.onRightClick?(NSEvent()))
                    #expect(menu.items.map(\.title) == listed.map(\.title))
                }
            }
        }
    }

    @Test func theSpaceMenuMarksTheOneYoureInInTheAccent() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                let extra = Library.shared.addSpace(name: "work", color: .ink)
                defer { Library.shared.removeSpace(extra.id) }
                Library.shared.setIcon(nil, forSpace: extra.id)
                fold(controller)
                let entries = controller.foldedSpaceMenu()
                #expect(!MenuPanel.leadsCheck(entries))
                let items = entries.compactMap { entry -> MenuPanel.Item? in if case .item(let item) = entry { item } else { nil } }
                #expect(items.first { $0.title == "work" }?.image != nil, "a space with no icon shows its letter")
                #expect(!items.contains { $0.isChecked })
                #expect(items.filter { $0.isCurrent }.map { $0.title } == [Library.shared.space(controller.tabManager.currentSpaceID)?.name ?? ""])
                let menu = try #require(MenuPanel.show(entries, from: controller.sidebar.foldedSpaceButton))
                defer { menu.close(animated: false) }
                menu.layoutSubtreeIfNeeded()
                // Every icon at one inset, no check column; the keys clear of the names.
                let frames = menu.debugItemFrames
                #expect(frames.allSatisfy { $0.check == nil })
                #expect(Set(frames.map { $0.icon.minX }).count == 1, "\(frames.map { $0.icon })")
                #expect(frames.contains { $0.keys != nil })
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
                for (name, point) in [("tile", middle(tile)), ("gap", gap), ("space key", middle(sidebar.foldedSpaceButton)), ("edge", strip)] {
                    #expect(controller.debugSidebarTakesScroll(at: point), "\(name)")
                }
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
                // Many tabs: it scrolls, with give, clipped under where the items start and above the foot.
                for i in 0..<30 { _ = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: "More \(i)") }
                settle(controller)
                #expect(folded.verticalScrollElasticity == .allowed && sidebar.list.frame.height > folded.contentView.bounds.height)
                let frame = sidebar.convert(folded.frame, from: folded.superview)
                #expect(frame.minY >= Tokens.Sidebar.addressTop && frame.maxY <= sidebar.convert(sidebar.foldedSpaceButton.bounds, from: sidebar.foldedSpaceButton).minY)
            }
        }
    }

    /// The line a scrolled list has under its space's name: the column has no name, so no line either.
    @Test func aScrolledColumnHasNoLineAtItsTop() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, tabs in
                let sidebar = controller.sidebar
                for i in 0..<30 { _ = controller.tabManager.newTab(url: URL(string: "about:blank"), spaceID: tabs[0].spaceID, title: "Tab \(i)") }
                settle(controller)
                @MainActor func scroll() throws {
                    let clip = try #require(sidebar.list.enclosingScrollView).contentView
                    clip.scroll(to: .zero)
                    clip.scroll(to: NSPoint(x: 0, y: 60))
                    #expect(clip.bounds.minY == 60)
                    pump(0.3)
                }
                try scroll()
                #expect(sidebar.topSeparator.alphaValue == 1)
                fold(controller)
                try scroll()
                #expect(sidebar.topSeparator.alphaValue == 0)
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
                root.setSidebarVisible(false, animated: false)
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
                // Resting on the tiles leaves the sidebar in while it's open.
                let tile = try #require(controller.sidebar.list.subviews.first { $0 is TabRowView && !$0.isHidden })
                rest(on: middle(tile), in: controller)
                #expect(!root.isSidebarFloatingVisible)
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
                #expect(!sidebar.miniButton.isHidden)
                // Downloads keeps its corner; Mini is above it, centered on the same line, then the space key, each a tile's pitch
                // from the next as the tabs are.
                let step = Tokens.Sidebar.foldedTile + Tokens.Sidebar.foldedGap
                #expect(sidebar.downloadsButton.convert(sidebar.downloadsButton.bounds, to: sidebar) == downloadsHere)
                #expect(mini.midX == downloads.midX && mini.size == downloads.size && mini.midY == downloads.midY + step)
                #expect(sidebar.foldedSpaceButton.frame.midY == mini.midY + step && tile.midY == downloads.midY + step)
                let name = sidebar.foldedName(at: sidebar.miniButton.convert(NSPoint(x: sidebar.miniButton.bounds.midX, y: sidebar.miniButton.bounds.midY), to: nil))?.name
                #expect(name == MiniWindowController.name)
                sidebar.miniCount = 0
                sidebar.layoutSubtreeIfNeeded()
                #expect(sidebar.miniButton.isHidden)
                #expect(sidebar.foldedSpaceButton.frame == tile && sidebar.downloadsButton.frame == downloads)
            }
        }
    }

    /// The spaces reloading, as when an AI app starts or stops in the background, moves nothing at the column's foot (#1057).
    @Test func theFootStaysAsTheSpacesReload() throws {
        try with(["addressBarPlace": "off"]) {
            try window { controller, _ in
                fold(controller)
                let sidebar = controller.sidebar
                sidebar.miniCount = 1
                sidebar.layoutSubtreeIfNeeded()
                let foot: [NSView] = [sidebar.foldedSpaceButton, sidebar.miniButton, sidebar.downloadsButton]
                let rested = foot.map { $0.convert($0.bounds, to: nil) }
                Headless.changed.send()
                #expect(foot.map { $0.convert($0.bounds, to: nil) } == rested, "at once")
                sidebar.layoutSubtreeIfNeeded()
                #expect(foot.map { $0.convert($0.bounds, to: nil) } == rested, "laid out again")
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
        // One swipe reaches the adjacent space, even if other spaces already exist.
        let home = Library.shared.addSpace(name: "home").id
        let school = Library.shared.addSpace(name: "school", color: .ink)
        defer {
            Library.shared.removeSpace(school.id)
            Library.shared.removeSpace(home)
            Library.shared.restore(before)
            HoverHold.release()
        }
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
            // Clipped to the column: nothing drawn past it, or nothing drawn at all.
            #expect(clip.column.isEmpty || (clip.column.minX >= -0.5 && clip.column.maxX <= sidebar.bounds.maxX + 0.5), "\(clip)")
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
        // One swipe reaches the adjacent space, even if other spaces already exist.
        let home = Library.shared.addSpace(name: "home").id
        let work = Library.shared.addSpace(name: "work", color: .ink)
        defer {
            Library.shared.removeSpace(work.id)
            Library.shared.removeSpace(home)
            Library.shared.restore(before)
            HoverHold.release()
        }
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
        let tile = Tokens.Sidebar.foldedTile, rowGap = Tokens.Sidebar.foldedGap, gap = Tokens.Sidebar.foldedBreak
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
                #expect(items.prefix(spaces.count).filter { $0.isCurrent }.map { $0.title } == spaces.filter { $0.id == controller.tabManager.currentSpaceID }.map(\.name))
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
                let root = controller.root
                defer { root.debugEdgePointer(nil) }
                root.debugEdgePointer(NSPoint(x: root.bounds.minX + 1, y: root.bounds.midY))
                root.debugEdgePointer(NSPoint(x: root.bounds.minX - 1, y: root.bounds.midY))
                pump(0.3)
                #expect(!root.sidebarRevealed)
                #expect(!root.isSidebarFloatingVisible)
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

/// The folded column under random use (#1028), seeded so a failure plays back the same: pointer moves in, out and
/// between rows, clicks, middle-clicks and ×s on tabs, favorites and split pages, tab switches, splits made and
/// unmade, menus, the window giving up and taking back key, space switches, form changes, ⌃S and the closed form.
/// After every step, once the edge is home or out, the column is exactly what its inputs say.
@MainActor @Suite(.serialized)
struct SidebarIconsFuzzTests {
    init() {
        SidebarView.pressedButtons = { 0 }
        SidebarView.appIsActive = { true }
    }

    /// The same numbers for the same seed.
    struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    private func pump(_ seconds: TimeInterval = 0.01) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

    /// Longer or other runs by hand: `TEST_RUNNER_ZZ_FUZZ_STEPS=2000 TEST_RUNNER_ZZ_FUZZ_SEEDS=5,6,7,8`.
    nonisolated static let steps = ProcessInfo.processInfo.environment["ZZ_FUZZ_STEPS"].flatMap(Int.init) ?? 130
    nonisolated static let runs: [(UInt64, Bool, Bool)] = (ProcessInfo.processInfo.environment["ZZ_FUZZ_SEEDS"]?.split(separator: ",").compactMap { UInt64($0) } ?? [1, 2, 3, 4])
        .map { ($0, $0 % 2 == 0, ($0 - 1) % 4 >= 2) }

    @Test(arguments: runs)
    func randomUseLeavesTheColumnAsItsInputsSay(_ seed: UInt64, _ onRight: Bool, _ dark: Bool) async throws {
        SidebarIconsTests.edgeTakesPresses
        var random = Seeded(state: seed)
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let defaults = UserDefaults.standard
        let saved = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = saved
        arguments["addressBarPlace"] = "off"
        arguments["sidebarOnRight"] = onRight
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(saved, forName: UserDefaults.argumentDomain) }
        let kept = BrowserRootView.defaults
        let name = "SidebarIconsFuzzTests.\(seed)"
        BrowserRootView.defaults = UserDefaults(suiteName: name)!
        defer { BrowserRootView.defaults.removePersistentDomain(forName: name); BrowserRootView.defaults = kept }
        let look = NSApp.appearance
        NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        defer { NSApp.appearance = look }

        let space = Library.shared.spaces[0].id
        if Library.shared.yourSpaces.count < 2 { _ = Library.shared.addSpace(name: "Work") }
        let other = try #require(Library.shared.yourSpaces.first { $0.id != space }).id
        let profile = Library.shared.profileID(ofSpace: space)
        for n in 1...3 { _ = Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/fuzz/fav\(n)")!, title: "Fav \(n)", in: profile) }
        let pair = ["Pair A", "Pair B"].map { Bookmark(url: URL(string: "http://127.0.0.1:9/fuzz/\($0.replacingOccurrences(of: " ", with: ""))")!, title: $0) }
        Library.shared.addFavoriteSplit(pair, as: PinnedSplit(left: pair[0].id, right: pair[1].id), in: profile)
        _ = Library.shared.addBookmark(url: URL(string: "http://127.0.0.1:9/fuzz/pin")!, title: "Pin", to: space)
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let titles = ["One", "Two", "Three", "Four", "Five", "Six"]
        var tabs = titles.map { manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: $0) }
        manager.makeSplit(tabs[0], with: tabs[1])
        manager.select(tabs[2])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1000, height: 720),
                                                 sidebarVisible: true, sidebarFolded: true)
        defer { controller.window?.close() }
        controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let root = controller.root, sidebar = controller.sidebar
        root.frame = NSRect(x: 0, y: 0, width: 1000, height: 720)
        root.layoutSubtreeIfNeeded()
        controller.window?.orderFrontRegardless()
        BrowserRootView.chooseClosedForm(.folded)
        defer { root.debugEdgePointer(nil); SidebarView.pointerInWindow = nil; MenuPanel.current?.close(animated: false); controller.previews.hide() }

        var pointer = NSPoint(x: 700, y: 360)
        // Hover reads the test's pointer, not the Mac's own wherever it is.
        InteractiveView.debugPointerInWindow = { pointer }
        SidebarView.pointerInWindow = { pointer }
        defer { InteractiveView.debugPointerInWindow = nil }
        func move(to point: NSPoint) throws {
            pointer = point
            root.debugEdgePointer(root.convert(point, from: nil))
            let type: NSEvent.EventType = .mouseMoved
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: controller.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
            sidebar.mouseMoved(with: event)
            // What AppKit's tracking areas do as the pointer moves, which a test's events don't reach.
            sidebar.refreshHover()
            root.followPointer(at: ProcessInfo.processInfo.systemUptime + 5)
        }
        func press(_ type: NSEvent.EventType, at point: NSPoint) throws {
            let up = type == .leftMouseUp || type == .rightMouseUp
            controller.window?.sendEvent(try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                        windowNumber: controller.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: up ? 0 : 1)))
        }
        func button(_ down: Bool) { SidebarView.pressedButtons = { down ? 1 : 0 }; root.debugButtonDown = down }
        defer { button(false) }
        func center(_ view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }
        func click(_ point: NSPoint, middle: Bool = false) throws {
            let window = try #require(controller.window)
            for down in [true, false] {
                let type: NSEvent.EventType = middle ? (down ? .otherMouseDown : .otherMouseUp) : (down ? .leftMouseDown : .leftMouseUp)
                let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: down ? 1 : 0))
                if middle, let cg = event.cgEvent {
                    cg.setIntegerValueField(.mouseEventButtonNumber, value: 2)
                    window.sendEvent(NSEvent(cgEvent: cg) ?? event)
                } else {
                    window.sendEvent(event)
                }
            }
        }
        /// What shows in the column, scrolled into sight: its rows and tiles, in window terms.
        func items() -> [NSView] {
            let rows = sidebar.list.subviews.filter { ($0 is TabRowView || $0 is NewTabRowView) && !$0.isHiddenOrHasHiddenAncestor && $0.frame.height > 0 }
            let tiles = sidebar.favorites.subviews.filter { $0 is FavoriteTile && !$0.isHiddenOrHasHiddenAncestor && $0.frame.height > 0 }
            return (rows + tiles).filter { $0.convert($0.visibleRect, to: nil).contains(center($0)) }
        }
        func somewhere(in view: NSView) -> NSPoint {
            let frame = view.convert(view.visibleRect, to: nil)
            let x = sidebar.isWidened ? CGFloat.random(in: frame.minX + 4...max(frame.minX + 5, frame.maxX - 4), using: &random) : frame.midX
            return NSPoint(x: x, y: CGFloat.random(in: frame.minY + 2...max(frame.minY + 3, frame.maxY - 2), using: &random))
        }
        func pageAway() -> NSPoint {
            NSPoint(x: onRight ? CGFloat.random(in: 80...500, using: &random) : CGFloat.random(in: 500...920, using: &random), y: CGFloat.random(in: 60...660, using: &random))
        }

        /// Settled: what was handed to the main queue run, a look at the pointer, then the edge where it was going.
        func settle(_ wait: TimeInterval = 0.03) async throws {
            try await Task.sleep(for: .seconds(wait))
            root.followPointer(at: ProcessInfo.processInfo.systemUptime + 5)
            root.debugFinishTravel()
            root.layoutSubtreeIfNeeded()
            sidebar.layoutSubtreeIfNeeded()
        }

        func check(_ step: Int, _ what: String) {
            let tag = "seed \(seed) step \(step) \(what)"
            let inside = root.isFolded && (root.isSidebarFloatingVisible ? root.sidebarContainer.frame : root.columnFrame).contains(root.convert(pointer, from: nil))
            #expect(root.columnState == .rest || root.columnState == .widened, "\(tag): \(root.columnState)")
            #expect(!sidebar.isCarrying, "\(tag): still carried")
            if root.isFolded, !root.isImmersive {
                #expect(root.isSidebarFloatingVisible == sidebar.isWidened, "\(tag): widened \(sidebar.isWidened) out \(root.isSidebarFloatingVisible)")
                if root.isSidebarFloatingVisible { #expect(inside || root.debugIsHeld, "\(tag): out with the pointer away and nothing holding it") }
            }
            if root.isFolded, !sidebar.isWidened {
                // A compact row, like a favorite, shows its own close button under the pointer.
                let names = sidebar.debugNameExtents.filter { part in
                    let view = part.view
                    if view is SlimScroller || view.isHiddenOrHasHiddenAncestor { return false }
                    if (view.superview as? FavoriteTile)?.isHovered == true { return false }
                    if (view.superview as? SidebarRowView)?.isLeaving == true { return false }
                    if sidebar.showsCompactTitles, let row = view.superview as? TabRowView,
                       row.compactTitle, row.isHovered, view === row.closeButton, row.bounds.contains(view.frame) { return false }
                    return true
                }
                #expect(names.isEmpty, "\(tag): names at rest \(names.map { "\(type(of: $0.view)) \($0.frame)" })")
                let masks = (root.paneCards as [NSView] + [root.sidebarContainer]).filter { $0.layer?.mask?.name == BrowserRootView.cutKey }
                #expect(masks.isEmpty, "\(tag): cut left at rest")
                #expect(root.sidebarContainer.frame == root.columnFrame || !root.isFolded, "\(tag): \(root.sidebarContainer.frame)")
            }
            // The edge's own line only out over the empty card, and never at rest.
            let line = root.debugWidenedLine
            if !sidebar.isWidened || !root.isFolded { #expect(line.isHidden, "\(tag): the edge's line left") }
            else if root.paneCards.filter({ !$0.isHidden }).count == 1 { #expect(line.debugPieces.isEmpty != root.card.showsFrame, "\(tag): line \(line.debugPieces.count), surface \(root.card.showsFrame)") }
            // Exactly the page you're on drawn selected: its row or tile, and nothing else.
            let selected = manager.selectedTab
            for case let row as TabRowView in sidebar.list.subviews where !row.isHiddenOrHasHiddenAncestor && row.superview != nil && !row.isLeaving {
                let own = row.pages.contains { $0 === selected }
                #expect(row.isSelected == own, "\(tag): row \(row.tab?.title ?? row.title.stringValue) selected \(row.isSelected), on \(selected?.title ?? "-"), row's space \(row.tab?.spaceID == manager.currentSpaceID), pages \(row.pages.map(\.title)), frame \(row.frame) alpha \(row.alphaValue)")
            }
            for case let tile as FavoriteTile in sidebar.favorites.subviews where !tile.isHiddenOrHasHiddenAncestor {
                let ids = ([tile.bookmark] + tile.partners).compactMap { $0?.id }
                let own = selected?.bookmarkID.map(ids.contains) ?? false
                #expect(tile.isSelected == own, "\(tag): tile \(tile.bookmark?.title ?? "") selected \(tile.isSelected)")
                #expect(tile.lookBlend == nil, "\(tag): tile \(tile.bookmark?.title ?? "") left blended")
            }
            // At most one thing hovered, and only under the pointer.
            var hovered: [InteractiveView] = []
            func walk(_ view: NSView) {
                if let control = view as? InteractiveView, control.isHovered, !control.isHiddenOrHasHiddenAncestor,
                   (control as? SidebarRowView)?.isLeaving != true { hovered.append(control) }
                view.subviews.forEach(walk)
            }
            walk(sidebar)
            let hoveredRows = !root.isFolded ? [] : hovered.filter { $0 is SidebarRowView || $0 is FavoriteTile || $0 is FoldedControlRow || $0 is IconButton && $0.superview === sidebar }
            #expect(hoveredRows.count <= 1, "\(tag): hovered \(hoveredRows.map { type(of: $0) })")
            for view in hoveredRows {
                #expect(view.convert(view.bounds, to: nil).contains(pointer), "\(tag): \(type(of: view)) hovered away from the pointer \(pointer), at \(view.convert(view.bounds, to: nil)), widened \(sidebar.isWidened), folded \(root.isFolded), menu \(MenuPanel.current != nil), panel \(controller.hasFloatingPanel), peek \(controller.folderPeek.isOpen), card \(controller.previews.isShowing)")
            }
            if controller.previews.isShowing { #expect(!hoveredRows.isEmpty, "\(tag): a card with nothing hovered") }
        }

        var done = 0
        for step in 0..<Self.steps {
            let roll = Int.random(in: 0..<122, using: &random)
            var what = ""
            let from = manager.currentSpaceID
            switch roll {
            case 0..<30:
                // The pointer onto the column, along it, or off it.
                let shown = items()
                if Bool.random(using: &random), let target = shown.randomElement(using: &random) {
                    what = "onto \(type(of: target))"
                    try move(to: somewhere(in: target))
                } else {
                    what = "away"
                    try move(to: pageAway())
                }
            case 30..<45:
                guard let target = items().randomElement(using: &random) else { continue }
                what = "click \(type(of: target))"
                try move(to: somewhere(in: target))
                try click(pointer)
            case 45..<50:
                guard let target = items().filter({ $0 is TabRowView }).randomElement(using: &random) else { continue }
                what = "middle-click"
                try move(to: somewhere(in: target))
                try click(pointer, middle: true)
            case 50..<54:
                guard sidebar.isWidened, let row = items().compactMap({ $0 as? TabRowView }).randomElement(using: &random), !row.closeButton.isHidden else { continue }
                what = "×"
                try click(row.closeButton.convert(NSPoint(x: row.closeButton.bounds.midX, y: row.closeButton.bounds.midY), to: nil))
            case 54..<62:
                let open = manager.currentTabs
                guard let tab = open.randomElement(using: &random) else { continue }
                what = "select \(tab.title)"
                manager.select(tab)
            case 62..<68:
                let open = manager.currentTabs.filter { manager.split(for: $0) == nil }
                if open.count >= 2, Bool.random(using: &random) {
                    what = "split"
                    manager.makeSplit(open[0], with: open[1])
                } else if let split = manager.currentTabs.first(where: { manager.split(for: $0) != nil }) {
                    what = "unsplit"
                    manager.unsplit(split)
                }
            case 68..<72:
                what = "new tab"
                tabs.append(manager.newTab(url: URL(string: "about:blank"), spaceID: manager.currentSpaceID, title: "New \(step)"))
            case 72..<77:
                guard let target = items().randomElement(using: &random) else { continue }
                if sidebar.isWidened, Bool.random(using: &random) {
                    // A favorite carried out over the page and let go there.
                    what = "carry"
                    button(true)
                    sidebar.favorites.debugCarry(true)
                    try move(to: pageAway())
                    try await settle()
                    #expect(root.isSidebarFloatingVisible, "seed \(seed) step \(step): out while carried")
                    // The button up is the end of it, heard or not.
                    button(false)
                    if Bool.random(using: &random) { sidebar.favorites.debugCarry(false) }
                } else {
                    what = "menu"
                    _ = MenuPanel.show([.item(MenuPanel.Item(title: "Item") {})], from: target)
                    try move(to: pageAway())
                    try await settle()
                    MenuPanel.current?.close(animated: false)
                }
            case 77..<79:
                // The widened address edited in place, then the bar gone as a pick or Esc leaves it.
                guard sidebar.isWidened else { continue }
                what = "address"
                controller.sidebarOpenCommandBar()
                try move(to: pageAway())
                try await settle()
                controller.commandBar.dismiss(restoringFocus: Bool.random(using: &random))
            case 79..<82:
                what = "key"
                controller.window?.resignKey()
                NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: controller.window)
                pump()
                controller.window?.makeKey()
                NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: controller.window)
            case 82..<86:
                what = "space"
                manager.switchToSpace(manager.currentSpaceID == space ? other : space)
            case 86..<92:
                let form = BrowserRootView.SidebarForm.allCases.randomElement(using: &random) ?? .folded
                what = "form \(form)"
                controller.chooseSidebarForm({ let item = NSMenuItem(); item.tag = form.rawValue; return item }())
            case 92..<96:
                what = "⌃S"
                controller.toggleBrowserSidebar(nil)
            case 96..<100:
                let form: BrowserRootView.SidebarForm = Bool.random(using: &random) ? .folded : .hidden
                what = "closed \(form)"
                BrowserRootView.chooseClosedForm(form)
            case 100..<105:
                // The edge dragged about, folding and hiding on the way, the form changed under it now and then, its
                // release lost half the time.
                let handle = root.resizeHandle, start = center(handle), content = try #require(controller.window?.contentView)
                guard !handle.isHidden, content.hitTest(content.superview?.convert(start, from: nil) ?? start) === handle else { continue }
                what = "edge"
                button(true)
                try press(.leftMouseDown, at: start)
                for _ in 0..<Int.random(in: 1...4, using: &random) {
                    let reach: CGFloat = [6 as CGFloat, Tokens.Sidebar.foldedWidth, Tokens.Metric.sidebarMinWidth - 10, Tokens.Metric.sidebarWidth + 30].randomElement(using: &random) ?? 6
                    pointer = NSPoint(x: onRight ? root.bounds.width - reach : reach, y: start.y)
                    root.debugEdgePointer(root.convert(pointer, from: nil))
                    try press(.leftMouseDragged, at: pointer)
                    root.followPointer()
                    what += " \(Int(reach))"
                }
                if Int.random(in: 0..<3, using: &random) == 0 {
                    let form = BrowserRootView.SidebarForm.allCases.randomElement(using: &random) ?? .folded
                    root.setSidebarForm(form, animated: Bool.random(using: &random))
                    what += " to \(form)"
                }
                if Bool.random(using: &random) { try press(.leftMouseUp, at: pointer) } else { what += ", release lost" }
                button(false)
            case 105..<110:
                // A row or tile dropped on another's middle: a split where one can be.
                let shown = items().filter { !($0 is NewTabRowView) }
                guard let from = shown.randomElement(using: &random), let onto = shown.filter({ $0 !== from }).randomElement(using: &random) else { continue }
                what = "drop \(type(of: from)) on \(type(of: onto))"
                try move(to: center(from))
                let start = center(from), finger = TouchCarry()
                TouchCarry.starting = finger
                button(true)
                try press(.leftMouseDown, at: start)
                try press(.leftMouseDragged, at: NSPoint(x: start.x, y: start.y - 3))
                try press(.leftMouseDragged, at: NSPoint(x: start.x, y: start.y - 9))
                TouchCarry.starting = nil
                pointer = center(onto)
                root.debugEdgePointer(root.convert(pointer, from: nil))
                if finger.isAttached {
                    finger.move(to: pointer)
                    try await Task.sleep(for: .milliseconds(110))
                    if Int.random(in: 0..<5, using: &random) == 0 { finger.cancel() } else { finger.release(at: pointer) }
                } else { what += ", not picked up" }
                button(false)
                try press(.leftMouseUp, at: pointer)
            case 113..<122:
                // A button beside the lights, clicked or right-clicked, its menu's release heard or not.
                let buttons = [sidebar.backButton, sidebar.forwardButton, sidebar.reloadButton, sidebar.sidebarButton]
                guard sidebar.isWidened, sidebar.holdsAddress, let button = buttons.randomElement(using: &random) else { continue }
                #expect(!button.isHiddenOrHasHiddenAncestor && button.frame.width == Tokens.Sidebar.button, "seed \(seed) step \(step): widened without \(button.toolTip ?? "")")
                what = "top \(button.toolTip ?? "")"
                try move(to: somewhere(in: button))
                if Bool.random(using: &random) {
                    let clicks = button.onClick
                    var count = 0
                    if button !== sidebar.sidebarButton { button.onClick = { _ in count += 1 } }
                    try click(pointer)
                    if button !== sidebar.sidebarButton {
                        button.onClick = clicks
                        #expect(count == (button.isEnabled ? 1 : 0), "seed \(seed) step \(step) \(what): \(count) clicks")
                    } else {
                        what = "⌃S by the toggle"
                    }
                } else {
                    what += ", menu"
                    try press(.rightMouseDown, at: pointer)
                    if Bool.random(using: &random) { try press(.rightMouseUp, at: pointer) }
                    try move(to: pageAway())
                    MenuPanel.current?.close(animated: false)
                }
            case 110:
                // Out of sight with the pointer gone: the column goes back by its own watch alone.
                what = "out of sight"
                controller.window?.orderOut(nil)
                pointer = pageAway()
                root.debugEdgePointer(root.convert(pointer, from: nil))
                NotificationCenter.default.post(name: NSWindow.didChangeOcclusionStateNotification, object: controller.window)
                try await Task.sleep(for: .seconds(0.9))
                #expect(!root.isFolded || !root.isSidebarFloatingVisible || root.debugIsHeld, "seed \(seed) step \(step): out of sight and out")
                controller.window?.orderFrontRegardless()
            default:
                // A foot button's menu whose release never came.
                guard sidebar.isWidened, let row = sidebar.debugControlRows.filter({ !$0.isHidden }).randomElement(using: &random) else { continue }
                what = "button menu, release lost"
                try move(to: somewhere(in: row))
                try press(.rightMouseDown, at: pointer)
                MenuPanel.current?.close(animated: false)
            }
            if !root.isFolded, Int.random(in: 0..<3, using: &random) == 0 {
                controller.chooseSidebarForm({ let item = NSMenuItem(); item.tag = BrowserRootView.SidebarForm.folded.rawValue; return item }())
                what += ", folded again"
            }
            // A space switch or a form change slides for a moment: past it, as a person sees it settle.
            let slides = manager.currentSpaceID != from || what.hasPrefix("space") || what.hasPrefix("form") || what.hasPrefix("⌃S") || what.hasPrefix("closed") || what.hasPrefix("edge") || what.hasPrefix("drop") || what.contains("folded again")
            try await settle(slides ? 0.6 : 0.03)
            check(step, what)
            done += 1
        }
        print("ZZ: fuzz seed \(seed) \(done) steps")
    }
}
