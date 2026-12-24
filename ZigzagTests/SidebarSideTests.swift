import AppKit
import Testing
@testable import Zigzag

/// Sidebar on the right (#166): every frame is the left layout's mirror image, the traffic lights ride in the
/// sidebar's top row as on the left, and the edges that resize and reveal the sidebar are on its side.
@MainActor
struct SidebarSideTests {
    let window = NSRect(x: 0, y: 0, width: 1280, height: 800)
    let width: CGFloat = 240
    let inset = Tokens.Metric.cardInset

    private func mirror(_ rect: NSRect) -> NSRect { BrowserRootView.mirrored(rect, in: window, if: true) }

    @Test func mirroringTurnsAFrameOverTheWindowsMiddle() {
        let rect = NSRect(x: 10, y: 20, width: 100, height: 50)
        #expect(BrowserRootView.mirrored(rect, in: window, if: false) == rect)
        #expect(mirror(rect) == NSRect(x: 1170, y: 20, width: 100, height: 50))
        #expect(mirror(mirror(rect)) == rect)
    }

    @Test func theDockedSidebarRunsDownTheRightEdge() {
        let left = BrowserRootView.sidebarFrame(in: window, width: width, visible: true, revealed: false, onRight: false)
        let right = BrowserRootView.sidebarFrame(in: window, width: width, visible: true, revealed: false, onRight: true)
        #expect(left == NSRect(x: 0, y: 0, width: width, height: 800))
        #expect(right == NSRect(x: 1040, y: 0, width: width, height: 800))
    }

    @Test func hiddenItWaitsPastTheRightEdgeAndSlidesOutAnInsetIn() {
        let hidden = BrowserRootView.sidebarFrame(in: window, width: width, visible: false, revealed: false, onRight: true)
        let revealed = BrowserRootView.sidebarFrame(in: window, width: width, visible: false, revealed: true, onRight: true)
        #expect(hidden.minX > window.maxX)
        #expect(revealed.maxX == window.maxX - inset)
        #expect(revealed.minY == inset && revealed.height == 800 - inset * 2)
    }

    @Test func thePageSitsLeftOfTheSidebarRunningToTheTop() {
        for borderless in [false, true] {
            let left = BrowserRootView.pageArea(in: window, sidebarVisible: true, sidebarWidth: width, edgeToEdge: false, borderless: borderless, topBar: false)
            let right = BrowserRootView.pageArea(in: window, sidebarVisible: true, sidebarWidth: width, edgeToEdge: false, borderless: borderless, topBar: false,
                                                 onRight: true)
            // The left layout's mirror image, top included: no strip above it for the traffic lights, which are in
            // the sidebar.
            #expect(right == mirror(left))
            #expect(right.maxX == window.maxX - width)
            #expect(right.minY == left.minY)
        }
    }

    /// A narrow window narrows the sidebar so the page keeps its room; wider again, the chosen width comes back.
    @Test func aNarrowWindowNarrowsTheSidebarUntilItWidens() {
        #expect(BrowserRootView.widestSidebar(in: Tokens.Metric.windowMinSize.width) == Tokens.Metric.sidebarMinWidth)
        #expect(BrowserRootView.widestSidebar(in: 700) == 700 - Tokens.Metric.pageMinWidth)
        #expect(BrowserRootView.widestSidebar(in: 1280) == Tokens.Metric.sidebarMaxWidth)
        let manager = TabManager(spaceID: Library.shared.spaces[0].id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1280, height: 800))
        defer { controller.window?.close() }
        let root = controller.root
        let chosen = root.preferredSidebarWidth
        defer { root.sidebarWidth = chosen }
        root.sidebarWidth = Tokens.Metric.sidebarMaxWidth
        root.frame.size.width = 640
        #expect(root.sidebarWidth == 640 - Tokens.Metric.pageMinWidth)
        #expect(root.preferredSidebarWidth == Tokens.Metric.sidebarMaxWidth)
        root.frame.size.width = 1280
        #expect(root.sidebarWidth == Tokens.Metric.sidebarMaxWidth)
    }

    @Test func hiddenOrUnderTheBarThePageIsTheSameOnEitherSide() {
        for edgeToEdge in [false, true] {
            let left = BrowserRootView.pageArea(in: window, sidebarVisible: false, sidebarWidth: width, edgeToEdge: edgeToEdge, borderless: true, topBar: false)
            let right = BrowserRootView.pageArea(in: window, sidebarVisible: false, sidebarWidth: width, edgeToEdge: edgeToEdge, borderless: true, topBar: false, onRight: true)
            #expect(left == right)
        }
        // The page under the bar above it as on the left.
        let left = BrowserRootView.pageArea(in: window, sidebarVisible: true, sidebarWidth: width, edgeToEdge: false, borderless: true, topBar: true)
        let right = BrowserRootView.pageArea(in: window, sidebarVisible: true, sidebarWidth: width, edgeToEdge: false, borderless: true, topBar: true,
                                             onRight: true)
        #expect(right == mirror(left))
    }

    @Test func theBarAboveThePageRunsFromTheWindowsLeftEdgeToTheSidebar() {
        let bar = BrowserRootView.topBarFrame(in: window, sidebarVisible: true, sidebarWidth: width, onRight: true)
        #expect(bar.minX == 0 && bar.maxX == window.maxX - width && bar.height == TopBarView.height)
        let hidden = BrowserRootView.topBarFrame(in: window, sidebarVisible: false, sidebarWidth: width, onRight: true)
        #expect(hidden == BrowserRootView.topBarFrame(in: window, sidebarVisible: false, sidebarWidth: width))
    }

    @Test func theBarsControlsKeepClearOfTheWindowsLeftEdge() {
        let bar = BrowserRootView.topBarFrame(in: window, sidebarVisible: true, sidebarWidth: width, onRight: true)
        let page = BrowserRootView.pageArea(in: window, sidebarVisible: true, sidebarWidth: width, edgeToEdge: false, borderless: true, topBar: true, onRight: true)
        // Borderless, the page meets the window's left edge: the controls start an edge in from it, as they end an
        // edge in from the right one with the sidebar on the left.
        #expect(TopBarView.edgeInset(page: page, window: window) == Tokens.Sidebar.edge)
        let ends = TopBarView.insets(bar: bar, page: page, window: window)
        #expect(ends.leading == Tokens.Sidebar.edge)
    }

    @Test func theResizeHandleIsOnTheSidebarsEdgeByThePage() {
        let left = BrowserRootView.resizeHandleFrame(in: window, sidebarWidth: width, onRight: false)
        let right = BrowserRootView.resizeHandleFrame(in: window, sidebarWidth: width, onRight: true)
        #expect(left.minX < width && left.maxX > width)
        #expect(right.minX < window.maxX - width && right.maxX > window.maxX - width && right.height == window.height)
    }

    @Test func draggingTheEdgeMeasuresFromTheSidebarsSide() {
        #expect(BrowserRootView.reach(of: 300, in: window, onRight: false) == 300)
        #expect(BrowserRootView.reach(of: 980, in: window, onRight: true) == 300)
    }

    @Test func aHiddenSidebarComesOutAtItsOwnEdge() {
        let middle = window.midY
        func zone(onRight: Bool) -> SidebarEdgeZone {
            let out = BrowserRootView.sidebarFrame(in: window, width: width, visible: false, revealed: true, onRight: onRight)
            return SidebarEdgeZone(bounds: window, sidebar: out, onRight: onRight)
        }
        #expect(zone(onRight: false).opens(at: NSPoint(x: 2, y: middle)))
        #expect(!zone(onRight: false).opens(at: NSPoint(x: 1278, y: middle)))
        #expect(zone(onRight: true).opens(at: NSPoint(x: 1278, y: middle)))
        #expect(!zone(onRight: true).opens(at: NSPoint(x: 2, y: middle)))
        #expect(!zone(onRight: true).opens(at: NSPoint(x: 640, y: middle)))
    }

    @Test func theMiniPlayerFirstGoesToTheCornerAwayFromTheSidebar() {
        #expect(MiniPlayerLayout.firstCorner(sidebarOnRight: false) == .bottomRight)
        #expect(MiniPlayerLayout.firstCorner(sidebarOnRight: true) == .bottomLeft)
    }

    @Test func theSettingIsOffUntilTurnedOn() {
        let key = "sidebarOnRight"
        let saved = UserDefaults.standard.object(forKey: key) as? Bool
        defer {
            // Back as it was, windows included.
            BrowserRootView.sidebarOnRight = saved ?? false
            if saved == nil { UserDefaults.standard.removeObject(forKey: key) }
        }
        UserDefaults.standard.removeObject(forKey: key)
        #expect(!BrowserRootView.sidebarOnRight)
        nonisolated final class Count: @unchecked Sendable { var heard = 0 }
        let count = Count()
        let token = NotificationCenter.default.addObserver(forName: BrowserRootView.sidebarSideChanged, object: nil, queue: nil) { _ in count.heard += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        BrowserRootView.sidebarOnRight = true
        #expect(BrowserRootView.sidebarOnRight && count.heard == 1)
    }

    @Test func theBarsShowSidebarButtonSitsAtItsTrailingEndOnTheRight() throws {
        let lights: CGFloat = 52, b = Tokens.Sidebar.button, edge = Tokens.Sidebar.edge
        for (lightsWidth, lead, trail) in [(lights, CGFloat(0), edge), (0, inset, inset)] {
            let left = TopBarView.frames(width: 1280, buttons: 3, sidebarButton: true, trafficLightsWidth: lightsWidth,
                                         leadingInset: lead, trailingInset: trail)
            let right = TopBarView.frames(width: 1280, buttons: 3, sidebarButton: true, onRight: true, trafficLightsWidth: lightsWidth,
                                          leadingInset: lead, trailingInset: trail)
            let leftToggle = try #require(left.sidebarButton), rightToggle = try #require(right.sidebarButton)
            // On the left it leads the row; on the right it ends it, an edge in from the window's, on the same line.
            #expect(left.buttons[0].minX == leftToggle.maxX)
            #expect(rightToggle.maxX == 1280 - edge && rightToggle.width == b && rightToggle.midY == leftToggle.midY)
            #expect(right.address.maxX <= 1280 - trail)
            // Back, forward and reload take the toggle's place after the lights, as with no toggle at all.
            let none = TopBarView.frames(width: 1280, buttons: 3, trafficLightsWidth: lightsWidth, leadingInset: lead, trailingInset: trail)
            #expect(right.buttons == none.buttons)
            // The address keeps the same gap before the toggle as after the buttons.
            #expect(right.address.minX == none.address.minX)
            #expect(rightToggle.minX - right.address.maxX == right.address.minX - right.buttons[2].maxX)
        }
        // Without a toggle, the side changes nothing.
        let shown = TopBarView.frames(width: 1280, buttons: 3, onRight: true, trafficLightsWidth: lights, trailingInset: edge)
        #expect(shown == TopBarView.frames(width: 1280, buttons: 3, trafficLightsWidth: lights, trailingInset: edge))
    }

    @Test func inSplitViewTheLastStripEndsBeforeTheToggleOnTheRight() throws {
        let lights: CGFloat = 52, edge = Tokens.Sidebar.edge
        let panes: [ClosedRange<CGFloat>] = [0...639, 640...1280]
        let strips = TopBarView.stripFrames(panes: panes, sidebarButton: true, onRight: true, width: 1280, trafficLightsWidth: lights,
                                            leadingInset: 0, inset: edge)
        let own = TopBarView.frames(width: 1280, buttons: 3, sidebarButton: true, onRight: true, trafficLightsWidth: lights, trailingInset: edge)
        let toggle = try #require(own.sidebarButton)
        // The first starts where the bar's own back button is, right after the lights; the last ends at the toggle.
        #expect(strips[0].frame.minX == own.buttons[0].minX && strips[0].frame.maxX == 639 - edge)
        #expect(strips[1].frame.minX == 640 + edge && strips[1].frame.maxX == toggle.minX)
        #expect(strips[1].frame.minX + strips[1].addressCenter == 960)
    }

    @Test func theTogglesGlyphShowsThePanelOnTheSidebarsSide() {
        #expect(SidebarView.toggleSymbol(onRight: false) == "sidebar.left")
        #expect(SidebarView.toggleSymbol(onRight: true) == "sidebar.right")
        let topBar = TopBarView()
        #expect(topBar.sidebarButton.symbol == "sidebar.left")
        topBar.sidebarOnRight = true
        #expect(topBar.sidebarButton.symbol == "sidebar.right")
        topBar.sidebarOnRight = false
        #expect(topBar.sidebarButton.symbol == "sidebar.left")
    }

    @Test func withTheBarHoldingTheLightsTheRightSidebarsTopRowIsTheLeftOnesMirrorImage() {
        let b = SidebarView.toolbarButton
        let left = SidebarView.topRowFrames(width: width, trafficLightsWidth: 0, onRight: false)
        let right = SidebarView.topRowFrames(width: width, trafficLightsWidth: 0, onRight: true, mirrored: true)
        func flipped(_ rect: NSRect) -> CGFloat { width - rect.maxX }
        // The toggle at the outer end, as far in as it is from the left edge on the left.
        #expect(flipped(right.toggle) == left.toggle.minX)
        // Back, forward and reload toward the page, in reading order, a button apart, back where reload is on the
        // left, mirrored; and reload on the left centered over the address field's Site Controls button.
        #expect(right.buttons[1].minX == right.buttons[0].maxX && right.buttons[2].minX == right.buttons[1].maxX)
        #expect(right.buttons[0].minX == width - left.buttons[2].maxX)
        let controlsMid = width - Tokens.Sidebar.edge - AddressView.siteControlsCenterFromEnd
        #expect(abs(left.buttons[2].midX - controlsMid) <= 0.5)
        #expect(right.buttons[2].maxX < right.toggle.minX && right.toggle.width == b)
    }

    /// Without the bar above the page, a sidebar on the right has the left one's top row, traffic lights and all, as
    /// Arc's does: the lights, the toggle after them, back, forward and reload at the trailing end; in full screen
    /// (no lights) the toggle starts the row as on the left.
    @Test func withoutTheBarTheRightSidebarsTopRowIsTheLeftOnes() {
        for lights: CGFloat in [52, 0] {
            let left = SidebarView.topRowFrames(width: width, trafficLightsWidth: lights, onRight: false)
            let right = SidebarView.topRowFrames(width: width, trafficLightsWidth: lights, onRight: true)
            #expect(right.toggle == left.toggle && right.buttons == left.buttons)
        }
        let lit = SidebarView.topRowFrames(width: width, trafficLightsWidth: 52, onRight: true)
        #expect(lit.toggle.minX > Tokens.Sidebar.lightsX + 52 && lit.buttons[0].minX > lit.toggle.maxX)
    }

    @Test func theToggleStaysPutAsARightSidebarComesAndGoes() throws {
        // Hidden, the bar spans the window and keeps the toggle at its end; docked, the sidebar's own is there too.
        let row = SidebarView.topRowFrames(width: width, trafficLightsWidth: 0, onRight: true, mirrored: true)
        let docked = BrowserRootView.sidebarFrame(in: window, width: width, visible: true, revealed: false, onRight: true)
        for (lead, trail) in [(CGFloat(14), CGFloat(14)), (6, 6), (inset, inset)] {
            let bar = TopBarView.frames(width: window.width, buttons: 3, sidebarButton: true, onRight: true, trafficLightsWidth: 52,
                                        leadingInset: lead, trailingInset: trail)
            let toggle = try #require(bar.sidebarButton)
            #expect(toggle.minX == docked.minX + row.toggle.minX && toggle.width == row.toggle.width)
        }
    }

    @Test func theSidebarsToggleGlyphFollowsItsSide() {
        let sidebar = SidebarView()
        #expect(sidebar.sidebarButton.symbol == "sidebar.left")
        sidebar.isOnRight = true
        #expect(sidebar.sidebarButton.symbol == "sidebar.right")
        sidebar.isOnRight = false
        #expect(sidebar.sidebarButton.symbol == "sidebar.left")
    }

    /// Settings › Sidebar › Sidebar position (#360): Left and Right in Zigzag's own menu, on the same preference.
    @Test func sidebarPositionIsALeftRightMenuOnTheSamePreference() throws {
        #expect(SettingsView.sidebarSides == [false, true])
        let settings = SettingsView(pane: .sidebar)
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let row = try #require(all(settings).compactMap { $0 as? FormRow }.first { $0.titleText == String(localized: "Sidebar position") })
        let menu = try #require(all(row).compactMap { $0 as? DropdownButton }.first)
        #expect(menu.options.map(\.title) == [String(localized: "Left"), String(localized: "Right")])
        #expect(SettingsView.sidebarSides[menu.selectedIndex] == BrowserRootView.sidebarOnRight)
        #expect(!all(row).contains { $0 is Toggle })
    }

    /// The space's name and the Tabs label have their first letter's ink, not their box, on the icon column.
    @Test func theSpaceNamesInkMeetsTheIconColumn() throws {
        let font = SpaceHeaderView.nameFont
        #expect(SpaceHeaderView.inkBearing(of: "", font: font) == 0)
        let bearing = SpaceHeaderView.inkBearing(of: "Personal", font: font)
        #expect(bearing > 0 && bearing < 4)
        let header = SpaceHeaderView(frame: NSRect(x: 0, y: 0, width: width - Tokens.Sidebar.edge * 2, height: SpaceHeaderView.rowHeight))
        header.name = "Personal"
        header.layoutSubtreeIfNeeded()
        #expect(abs(header.label.frame.minX + Label.inset + bearing - SidebarRowView.inset) < 0.01)
    }

    /// The profile's name at the end of the space's line is a link to Settings › Profiles; the rest of the line
    /// isn't, and with no name nothing is (#578).
    @Test func theProfilesNameOpensProfiles() throws {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 80), styleMask: [.borderless], backing: .buffered, defer: true)
        let header = SpaceHeaderView(frame: NSRect(x: 0, y: 0, width: width - Tokens.Sidebar.edge * 2, height: SpaceHeaderView.rowHeight))
        window.contentView?.addSubview(header)
        header.name = "School"
        header.profileName = "Work"
        header.layoutSubtreeIfNeeded()
        let frame = try #require(header.debugProfileFrame)
        #expect(header.isOnProfile(header.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)))
        #expect(!header.isOnProfile(header.convert(NSPoint(x: header.label.frame.midX, y: header.label.frame.midY), to: nil)))
        header.profileName = nil
        header.layoutSubtreeIfNeeded()
        #expect(!header.isOnProfile(header.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)))
        _ = window
    }

    /// The window opens Settings on Profiles for it.
    @Test func theWindowOpensSettingsOnProfiles() throws {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: nil, title: "Tab", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.listShowProfiles()
        #expect(manager.selectedTab?.url == SettingsPage.url(for: .profiles))
    }

    /// The fold chevron's ink centers on the name's capitals, measured in a render, at both name sizes (#578).
    /// Layout snaps to the screen's pixels, so it's measured where a screen is Retina, as the drawing at 2x below is.
    @Test(.enabled(if: NSScreen.screens.contains { $0.backingScaleFactor >= 2 }, "Needs a Retina screen: a 1x screen snaps the layout to whole points"))
    func theFoldChevronCentersOnTheNamesCaps() throws {
        let large = SpaceHeaderView.isLarge
        defer { SpaceHeaderView.isLarge = large }
        for isLarge in [true, false] {
            SpaceHeaderView.isLarge = isLarge
            let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: width, height: 80), styleMask: [.borderless], backing: .buffered, defer: true)
            window.appearance = NSAppearance(named: .aqua)
            let header = SpaceHeaderView(frame: NSRect(x: 0, y: 0, width: width - Tokens.Sidebar.edge * 2, height: SpaceHeaderView.rowHeight))
            window.contentView?.addSubview(header)
            header.name = "School"
            header.canCollapse = true
            header.isCollapsed = true
            header.layoutSubtreeIfNeeded()
            let chevron = header.debugChevronFrame
            // Drawn at 2x, as on a Retina display.
            let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(header.bounds.width * 2), pixelsHigh: Int(header.bounds.height * 2),
                                                    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                    bytesPerRow: 0, bitsPerPixel: 0))
            rep.size = header.bounds.size
            header.cacheDisplay(in: header.bounds, to: rep)
            let scale = CGFloat(rep.pixelsHigh) / header.bounds.height
            // The chevron's ink: the rows with any dark pixel between its frame's sides.
            var top = -1, bottom = -1
            for y in 0..<rep.pixelsHigh {
                var inked = false
                for x in Int(chevron.minX * scale)..<Int(chevron.maxX * scale) where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.3 { inked = true; break }
                if inked { if top < 0 { top = y }; bottom = y }
            }
            #expect(top >= 0)
            let ink = (CGFloat(top) + CGFloat(bottom + 1)) / 2 / scale
            let span = header.label.capsSpan
            let caps = header.label.frame.minY + (span.top + span.bottom) / 2
            let capsFromTop = header.isFlipped ? caps : header.bounds.height - (header.label.frame.maxY - (span.top + span.bottom) / 2)
            #expect(abs(ink - capsFromTop) <= 0.5, "large=\(isLarge): chevron ink \(ink), caps \(capsFromTop)")
            _ = window
        }
    }
}

/// The space name stays at the top while scrolling, as in Arc.
struct PinnedSpaceNameTests {
    @Test func atTheTopTheNameIsTheFirstRow() {
        #expect(SidebarListView.pinnedHeaderOffset(scrolled: 0) == 0)
        // Overscrolled past the top, it moves with the rows.
        #expect(SidebarListView.pinnedHeaderOffset(scrolled: -40) == 0)
    }

    @Test func scrolledTheNameStaysAtTheTop() {
        #expect(SidebarListView.pinnedHeaderOffset(scrolled: 1) == 1)
        #expect(SidebarListView.pinnedHeaderOffset(scrolled: 320) == 320)
    }
}

/// Row titles never shift or truncate when the hover button appears; the button covers the faded end.
@MainActor struct RowHoverTests {
    private func row(pinned: Bool, away: Bool) -> (TabRowView, Tab) {
        let tab = Tab(url: URL(string: "https://video.example.com/watch")!, title: "A very long page title that runs past the row's end", spaceID: UUID())
        let row = TabRowView(frame: NSRect(x: 0, y: 0, width: 220, height: Tokens.Sidebar.rowHeight))
        row.isBookmark = pinned
        row.configure(tab: tab)
        if away {
            row.pinName = "A pinned page with a long name of its own"
            row.isAway = true
        }
        return (row, tab)
    }

    private func frames(_ row: TabRowView) -> [NSRect] {
        row.layout()
        return row.subviews.compactMap { $0 as? Label }.filter { !$0.isHidden }.map(\.frame)
    }

    @Test func aMovedOnPinnedRowShowsItsOwnIconUntilThePagesIsKnown() {
        let tab = Tab(url: URL(string: "https://no-icon-yet.example.com/watch")!, title: "Video", spaceID: UUID())
        let row = TabRowView(frame: NSRect(x: 0, y: 0, width: 220, height: Tokens.Sidebar.rowHeight))
        row.isBookmark = true
        row.bookmarkIcon = IconChoice.pageIcon("star")
        row.isAway = true
        row.configure(tab: tab)
        // The page has no icon yet: the pinned page's, never the globe.
        #expect(row.icon.image === row.bookmarkIcon)
        _ = tab
    }

    @Test func aTabsTitleStaysPutUnderThePointer() {
        let (row, tab) = row(pinned: false, away: false)
        let rest = frames(row)
        row.isHovered = true
        #expect(!row.closeButton.isHidden)
        #expect(frames(row) == rest)
        _ = tab
    }

    @Test func aMovedOnPinnedRowStaysPutUnderThePointer() {
        let (row, tab) = row(pinned: true, away: true)
        let rest = frames(row)
        row.isHovered = true
        #expect(frames(row) == rest)
        _ = tab
    }

    /// The slash of a moved-on row: the one mark in it drawn as a stroke.
    private func slash(_ row: TabRowView) -> NSView? {
        row.subviews.first { $0.layer?.sublayers?.contains { $0 is CAShapeLayer } == true }
    }

    /// Between the pinned page's name and the page's own, in the sidebar and in the folded one widened on the right,
    /// where the row is its mirror image.
    @Test(arguments: [false, true])
    func aMovedOnPinnedRowsSlashStandsBetweenItsNames(_ onRight: Bool) throws {
        let (row, tab) = row(pinned: true, away: true)
        row.iconTrailing = onRight
        let names = frames(row).sorted { $0.minX < $1.minX }
        try #require(names.count == 2)
        let mark = try #require(slash(row))
        #expect(!mark.isHidden)
        #expect(names[0].maxX <= mark.frame.minX && mark.frame.maxX <= names[1].minX, "\(mark.frame) between \(names)")
        _ = tab
    }

    /// Folded to icons and out again, the row has its slash back.
    @Test func aMovedOnPinnedRowHasItsSlashAgainAfterFolding() throws {
        let (row, tab) = row(pinned: true, away: true)
        let names = frames(row), mark = try #require(slash(row)), place = mark.frame
        row.iconOnly = true
        #expect(frames(row).isEmpty && mark.isHidden, "its icon alone")
        row.iconOnly = false
        #expect(frames(row) == names && !mark.isHidden && mark.frame == place)
        _ = tab
    }

    /// A folder's or group's name too long for its row fades out at its own end, before the chevron, as a tab's title
    /// does; one that fits is whole.
    @Test func aLongFolderNameFadesBeforeItsChevron() throws {
        let row = FolderRowView(frame: NSRect(x: 0, y: 0, width: 220, height: Tokens.Sidebar.rowHeight))
        row.configure(name: "Recipes to try when everyone is over for the weekend", open: true, count: 3)
        row.layout()
        let fade = try #require(row.title.layer?.mask as? CAGradientLayer)
        #expect(fade.frame.width == row.title.frame.width, "\(fade.frame) \(row.title.frame)")
        row.configure(name: "Recipes", open: true, count: 3)
        row.layout()
        #expect(row.title.layer?.mask == nil)
    }

    @Test func theTabYouAreOnKeepsRoomForItsCloseButton() {
        let (row, tab) = row(pinned: false, away: false)
        row.isSelected = true
        #expect(!row.closeButton.isHidden)
        // The title ends before the always-visible close button.
        let title = frames(row).first { $0.minX > 0 }
        #expect((title?.maxX ?? .infinity) <= row.closeButton.frame.minX)
        _ = tab
    }
}
