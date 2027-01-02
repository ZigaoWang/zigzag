import AppKit
import JavaScriptCore
import Testing
import WebKit
@testable import Zigzag

/// The address bar above the page (Settings › Appearance): where the bar, its buttons and the page go, with the
/// sidebar shown or hidden, framed or borderless.
@MainActor
struct TopBarTests {
    let window = NSRect(x: 0, y: 0, width: 1280, height: 800)
    let bar = TopBarView.height
    let inset = Tokens.Metric.cardInset

    @Test func barSitsOnTheTrafficLightsLine() {
        #expect(bar / 2 == Tokens.Sidebar.lightsCenter)
        let frames = TopBarView.frames(width: 1000, buttons: 3, trafficLightsWidth: 0, trailingInset: 6)
        for rect in frames.buttons + [frames.address] { #expect(rect.midY == Tokens.Sidebar.lightsCenter) }
        #expect(frames.address.height == Tokens.Sidebar.addressHeight)
    }

    /// Settings › Appearance › Top bar size (#495): Compact follows the controls through the bar, the sidebar's
    /// top row, split strips, Autohide and the bookmarks row, and still fits the address at every sidebar size.
    @Test func compactTopBarCentersItsControlsAndEveryRowFollows() throws {
        let key = TopBarView.sizeKey, saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        }
        // The sidebar's top row, its toggle and the page under the bar keep the bar's middle line.
        let sidebar = SidebarView()
        let root = BrowserRootView(sidebar: sidebar)
        root.frame = window
        sidebar.holdsAddress = false
        root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.layoutSubtreeIfNeeded()
        UserDefaults.standard.set("standard", forKey: key)
        #expect(TopBarView.size == .full)
        let full = TopBarView.height
        #expect(root.topBar.frame.height == full)
        TopBarView.size = .compact
        #expect(TopBarView.isCompact && UserDefaults.standard.string(forKey: key) == TopBarSize.compact.rawValue)
        let height = TopBarView.height
        #expect(height < Tokens.Sidebar.lightsCenter * 2 || (NSScreen.screens.map(\.safeAreaInsets.top).max() ?? 0) > 0)
        #expect(height >= Tokens.Sidebar.addressHeight && height >= Tokens.Sidebar.button)
        let frames = TopBarView.frames(width: 1000, buttons: 3, sidebarButton: true, trafficLightsWidth: 52, trailingInset: inset)
        #expect(frames.address.height <= height)
        for rect in frames.buttons + [frames.address] + [frames.sidebarButton].compactMap({ $0 }) { #expect(rect.midY == TopBarView.midY) }
        // The open window follows at once: its bar, page, sidebar row and toggle.
        #expect(root.topBar.frame.height == height && root.cardFrame.minY == root.topBar.frame.maxY)
        let line = root.topBar.frame.minY + TopBarView.midY
        let toggle = sidebar.sidebarButton.convert(sidebar.sidebarButton.bounds, to: root)
        #expect(abs(toggle.midY - line) <= 0.5 && abs(sidebar.trafficLightCenterY - line) <= 0.5)
        // A split's strips in the bar are the bar's height, with their controls on its line.
        let strips = TopBarView.stripFrames(panes: [0...499, 500...999], trafficLightsWidth: 0, leadingInset: 0, inset: 0)
        #expect(strips.allSatisfy { $0.frame.height == height && $0.frame.midY == TopBarView.midY })
        // Autohide travels the whole bar and the bookmarks row under it.
        #expect(root.autohideTravel(at: 0) == root.topBarFrame.maxY)
        root.showsBookmarksBar = true
        root.layoutSubtreeIfNeeded()
        #expect(root.bookmarksBar.rowCenter == BookmarksBarView.chipHeight / 2)
        #expect(root.autohideTravel(at: 0) == root.topBarFrame.maxY + BookmarksBarView.chipHeight)
        #expect(root.bookmarksBar.frame.height == BookmarksBarView.chipHeight)
        #expect(abs(root.bookmarksBar.frame.minY - root.topBar.frame.maxY) < 0.5)
        #expect(root.cardFrame.minY == root.bookmarksBar.frame.maxY)
        // At a tall Sidebar size the address grows too, and either size of bar makes room for it.
        let defaults = UserDefaults.standard
        let savedSize = defaults.object(forKey: "SidebarSize"), savedPercent = defaults.object(forKey: "SidebarSizePercent")
        defer {
            Tokens.Sidebar.size = .medium
            Tokens.Sidebar.customScale = 1
            if let savedSize { defaults.set(savedSize, forKey: "SidebarSize") } else { defaults.removeObject(forKey: "SidebarSize") }
            if let savedPercent { defaults.set(savedPercent, forKey: "SidebarSizePercent") } else { defaults.removeObject(forKey: "SidebarSizePercent") }
            NotificationCenter.default.post(name: Tokens.Sidebar.sizeChanged, object: nil)
        }
        Tokens.Sidebar.size = .custom
        Tokens.Sidebar.customScale = 1.5
        #expect(TopBarView.height >= Tokens.Sidebar.addressHeight)
        #expect(TopBarView.fullHeight >= Tokens.Sidebar.addressHeight)
        #expect(TopBarView.compactHeight >= Tokens.Sidebar.addressHeight)
    }

    /// The owner's review of #1090: hide the Compact bar in one window, switch to Full while another window is
    /// open, and the hidden bar must follow the new travel rather than leaving the difference showing at the top.
    @Test func aHiddenBarStaysHiddenWhenAnotherWindowGrowsItsTravel() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        try withTopBarSize(.compact) {
            let (hiddenWindow, hiddenManager, _) = autohideWindow("grow-hidden")
            let (otherWindow, otherManager, _) = autohideWindow("grow-other")
            defer {
                hiddenWindow.window?.close()
                otherWindow.window?.close()
                hiddenManager.invalidate()
                otherManager.invalidate()
            }
            let hidden = hiddenWindow.root
            let other = otherWindow.root
            hidden.setBarPutAway(true, animated: false)
            hidden.layoutSubtreeIfNeeded()
            let compact = hidden.maxBarOffset
            try #require(hidden.barPutAway)
            #expect(!other.barPutAway && other.barOnScreen && other.barOffset == 0)

            TopBarView.size = .full
            hidden.layoutSubtreeIfNeeded()
            other.layoutSubtreeIfNeeded()
            let full = hidden.maxBarOffset
            try #require(full > compact)
            #expect(hidden.barOffset == full)
            #expect(hidden.barPutAway && !hidden.barOnScreen)
            #expect(abs(hidden.topBar.frame.maxY) <= 0.01)
            #expect(!other.barPutAway && other.barOnScreen && other.barOffset == 0)
            #expect(other.topBar.frame.height == other.topBarGeometry.height)
            #expect(other.topBar.frame.minY >= 0)
        }
    }

    /// Compact follows the address's height, so Settings › Sidebar › Sidebar size changes the travel without a
    /// Top bar size notification; a hidden bar must follow that too.
    @Test func aHiddenBarFollowsACompactHeightThatChangesWithTheSidebarSize() throws {
        let defaults = UserDefaults.standard
        let savedSize = defaults.object(forKey: "SidebarSize"), savedPercent = defaults.object(forKey: "SidebarSizePercent")
        defer {
            Tokens.Sidebar.size = .medium
            Tokens.Sidebar.customScale = 1
            if let savedSize { defaults.set(savedSize, forKey: "SidebarSize") } else { defaults.removeObject(forKey: "SidebarSize") }
            if let savedPercent { defaults.set(savedPercent, forKey: "SidebarSizePercent") } else { defaults.removeObject(forKey: "SidebarSizePercent") }
            NotificationCenter.default.post(name: Tokens.Sidebar.sizeChanged, object: nil)
        }
        try withTopBarSize(.compact) {
            Tokens.Sidebar.size = .medium
            let root = BrowserRootView(sidebar: SidebarView())
            autohideBar(of: root)
            root.setBarPutAway(true, animated: false)
            root.layoutSubtreeIfNeeded()
            let before = root.maxBarOffset

            Tokens.Sidebar.customScale = 1.2
            Tokens.Sidebar.size = .custom
            root.layoutSubtreeIfNeeded()
            let after = root.maxBarOffset
            try #require(after > before)
            #expect(root.barOffset == after)
            #expect(root.barPutAway && !root.barOnScreen)
            #expect(abs(root.topBar.frame.maxY) <= 0.01)
        }
    }

    /// A bar part way out keeps its offset when the travel changes; one near the old travel is pulled into a
    /// shorter travel rather than leaving a sliver.
    @Test func aPartlyOutBarKeepsItsPlaceWhenTheTravelChanges() throws {
        try withTopBarSize(.full) {
            let root = BrowserRootView(sidebar: SidebarView())
            autohideBar(of: root)
            let full = root.maxBarOffset
            let part = (full / 2).rounded()
            root.setBarOffset(part, animated: false)
            root.layoutSubtreeIfNeeded()

            TopBarView.size = .compact
            root.layoutSubtreeIfNeeded()
            try #require(part < root.maxBarOffset)
            #expect(root.barOffset == part)
            #expect(!root.barPutAway)

            TopBarView.size = .full
            root.layoutSubtreeIfNeeded()
            root.setBarOffset(root.maxBarOffset - 2, animated: false)
            root.layoutSubtreeIfNeeded()
            TopBarView.size = .compact
            root.layoutSubtreeIfNeeded()
            #expect(root.barOffset == root.maxBarOffset)
            #expect(root.barPutAway)
        }
    }

    /// #495's Compact height measures its own window's display and chrome, not every screen attached to the Mac, and
    /// leaves a draggable strip with a wide address and split panes.
    @Test func topBarGeometryFollowsWindowChromeAndLeavesGrabRoom() throws {
        let key = TopBarView.sizeKey, saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        }
        UserDefaults.standard.removeObject(forKey: key)
        TopBarView.size = .compact
        let bare = TopBarView.geometry(size: .compact, screenInset: 0, chromeInset: 0)
        let notch = TopBarView.geometry(size: .compact, screenInset: 38, chromeInset: 0)
        let chrome = TopBarView.geometry(size: .compact, screenInset: 0, chromeInset: 40)
        #expect(bare.height == max(36, Tokens.Sidebar.addressHeight + 4))
        #expect(notch.height == max(bare.height, 38))
        #expect(chrome.height == max(bare.height, 40))
        #expect(bare.midY == bare.height / 2)
        let full = TopBarView.geometry(size: .full, screenInset: 38, chromeInset: 40)
        #expect(full.height == max(Tokens.Sidebar.lightsCenter * 2, Tokens.Sidebar.addressHeight + 6, 40))
        #expect(TopBarView.geometry(for: nil).height == bare.height)

        let wide = AddressOptions.isWide
        defer { AddressOptions.isWide = wide }
        AddressOptions.isWide = true
        let sidebar = SidebarView()
        let root = BrowserRootView(sidebar: sidebar)
        root.frame = window
        sidebar.holdsAddress = false
        root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.layoutSubtreeIfNeeded()
        let barHeight = root.topBarGeometry.height
        #expect(root.topBar.frame.height == barHeight)
        let top = root.topBar
        #expect(top.hitTest(NSPoint(x: top.frame.midX, y: top.frame.minY + 1)) === top)
        #expect(top.hitTest(NSPoint(x: top.frame.midX, y: top.frame.maxY - 1)) === top.grip)
        #expect(top.hitTest(NSPoint(x: top.frame.midX + TopBarGripView.hitWidth / 2 + 1, y: top.frame.maxY - 1)) === top)

        let (split, _) = splitRoot()
        let strip = split.card.header
        split.layoutSubtreeIfNeeded()
        #expect(split.topBarGeometry.height == barHeight)
        #expect(strip.isInBar && strip.frame.height == barHeight && strip.mouseDownCanMoveWindow)
        #expect(strip.hitTest(NSPoint(x: strip.frame.midX, y: strip.frame.minY + 1)) === strip)
    }

    @Test func topBarSizeSnapsAtTheMidpointAndClamps() {
        let geometry = TopBarView.geometry(size: .full, screenInset: 0, chromeInset: 0)
        #expect(geometry.height(for: .full) == geometry.fullHeight)
        #expect(geometry.height(for: .compact) == geometry.compactHeight)
        #expect(geometry.with(height: 0).height == geometry.compactHeight)
        #expect(geometry.with(height: 10_000).height == geometry.fullHeight)
        let mid = (geometry.fullHeight + geometry.compactHeight) / 2
        #expect(TopBarSize.nearest(to: mid, in: geometry) == .full)
        #expect(TopBarSize.nearest(to: mid - 0.5, in: geometry) == .compact)
        #expect(TopBarSize.nearest(to: mid + 0.5, in: geometry) == .full)
        #expect(TopBarSize.nearest(to: geometry.compactHeight, in: geometry) == .compact)
        #expect(TopBarSize.nearest(to: geometry.fullHeight, in: geometry) == .full)
    }

    @Test func topBarGripSitsInsideTheBottomMargin() {
        let key = TopBarView.sizeKey, saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        }
        for size in TopBarSize.allCases {
            TopBarView.size = size
            let height = TopBarView.geometry(size: size, screenInset: 0, chromeInset: 0).height
            let bar = TopBarView(frame: NSRect(x: 0, y: 0, width: 1000, height: height))
            let sidebar = SidebarView()
            sidebar.holdsAddress = false
            bar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
            bar.layoutSubtreeIfNeeded()
            let grip = bar.grip
            #expect(abs(grip.frame.midX - 500) < 0.5)
            #expect(grip.frame.maxY == height)
            #expect(grip.frame.minY >= sidebar.address.frame.maxY)
            for button in sidebar.addressButtons { #expect(grip.frame.minY >= button.frame.maxY) }
            #expect(!grip.isHidden)
            let hitPoint = bar.convert(NSPoint(x: grip.frame.midX, y: grip.frame.midY), to: nil)
            #expect(bar.hitTest(hitPoint) === grip)
        }
        // A tall Sidebar size leaves only a 2 pt strip, still inside the margin.
        #expect(TopBarGripView.stripHeight(barHeight: Tokens.Sidebar.addressHeight + 4) == 2)
    }

    @Test func topBarGripStaysOnTopInSplitView() {
        let (root, _) = splitRoot()
        root.layoutSubtreeIfNeeded()
        let grip = root.topBar.grip
        for strip in [root.card.header, root.secondCard.header] {
            let gripIndex = root.topBar.subviews.firstIndex(of: grip)
            let stripIndex = root.topBar.subviews.firstIndex(of: strip)
            #expect(gripIndex != nil && stripIndex != nil && gripIndex! > stripIndex!)
        }
        let point = root.topBar.convert(NSPoint(x: grip.frame.midX, y: grip.frame.midY), to: nil)
        #expect(root.hitTest(point) === grip)
    }

    @Test func draggingTheGripFollowsThePointerWithoutSaving() {
        let key = TopBarView.sizeKey, saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        }
        UserDefaults.standard.set(TopBarSize.full.rawValue, forKey: key)
        NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        let (root, _) = gripRoot()
        let bar = root.topBar.frame
        let geometry = root.topBarGeometry
        let drag = (geometry.fullHeight - geometry.compactHeight) * 0.75
        root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
        root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY - drag))
        #expect(root.topBar.frame.height == geometry.fullHeight - drag)
        #expect(root.cardFrame.minY == root.topBar.frame.maxY)
        #expect(!root.topBar.grip.targetBadge.isHidden)
        #expect(root.topBar.grip.targetLabel.stringValue == "Compact")
        #expect(UserDefaults.standard.string(forKey: key) == TopBarSize.full.rawValue)
        // The pointer clamps to the presets, and no height is saved until release. Past Full with the
        // bookmarks bar hidden the cue offers the bar (#1093); the preview still clamps at Full.
        root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + 100))
        #expect(root.topBar.frame.height == geometry.fullHeight)
        #expect(root.topBar.grip.targetSize == .full && root.topBar.grip.offersBookmarksBar)
        #expect(root.topBar.grip.targetLabel.stringValue == "Show bookmarks bar")
        #expect(UserDefaults.standard.string(forKey: key) == TopBarSize.full.rawValue)
        root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY - geometry.fullHeight + geometry.compactHeight - 1))
        #expect(root.topBar.frame.height == geometry.compactHeight)
        #expect(root.topBar.grip.targetLabel.stringValue == "Compact")
        #expect(UserDefaults.standard.string(forKey: key) == TopBarSize.full.rawValue)
    }

    @Test func releasingTheGripSnapsAndSavesTheNearerPreset() {
        let key = TopBarView.sizeKey, saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        }
        UserDefaults.standard.set(TopBarSize.full.rawValue, forKey: key)
        NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        let (root, _) = gripRoot()
        let bar = root.topBar.frame
        let geometry = root.topBarGeometry
        let drag = (geometry.fullHeight - geometry.compactHeight) * 0.75
        root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
        root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY - drag))
        root.endTopBarResize()
        #expect(root.topBar.frame.height == geometry.compactHeight)
        #expect(root.topBarGeometry.height == geometry.compactHeight)
        #expect(TopBarView.size == .compact)
        #expect(UserDefaults.standard.string(forKey: key) == TopBarSize.compact.rawValue)
        #expect(root.topBar.grip.targetBadge.isHidden)
        #expect(root.topBar.grip.targetLabel.stringValue.isEmpty)
        #expect(!root.topBar.grip.isDragging)
        #expect(root.cardFrame.minY == root.topBar.frame.maxY)
    }

    @Test func theGripSnapsAtTheReleasePointAfterAReversal() throws {
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        try withTopBarSize(.compact) {
            let (root, _) = gripRoot()
            let window = NSWindow(contentRect: root.bounds.offsetBy(dx: -6000, dy: 200), styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = root
            defer { window.close() }
            root.layoutSubtreeIfNeeded()
            let grip = root.topBar.grip, geometry = root.topBarGeometry
            let start = grip.convert(NSPoint(x: grip.bounds.midX, y: grip.bounds.midY), to: root)
            let travel = geometry.fullHeight - geometry.compactHeight
            @MainActor func event(_ type: NSEvent.EventType, at fraction: CGFloat) throws -> NSEvent {
                let point = NSPoint(x: start.x, y: start.y + travel * fraction)
                return try #require(NSEvent.mouseEvent(with: type, location: root.convert(point, to: nil), modifierFlags: [],
                                                       timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                       context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            }
            grip.mouseDown(with: try event(.leftMouseDown, at: 0))
            grip.mouseDragged(with: try event(.leftMouseDragged, at: 0.75))
            try #require(grip.targetSize == .full)
            // The pointer crosses back over the midpoint without another drag event.
            grip.mouseUp(with: try event(.leftMouseUp, at: 0.25))
            #expect(root.topBar.frame.height == geometry.compactHeight)
            #expect(TopBarView.size == .compact)
            #expect(UserDefaults.standard.string(forKey: TopBarView.sizeKey) == TopBarSize.compact.rawValue)
        }
    }

    @Test func grabbingTheGripDuringASettleTakesOverAtTheShownHeight() throws {
        let motion = Tokens.Motion.debugAnimationsOn
        defer { Tokens.Motion.debugAnimationsOn = motion }
        Tokens.Motion.debugAnimationsOn = true
        try withTopBarSize(.full) {
            UserDefaults.standard.set(TopBarSize.full.rawValue, forKey: TopBarView.sizeKey)
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
            let (root, _) = gripRoot()
            let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 1280, height: 800),
                                  styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = root
            defer { window.close() }
            root.layoutSubtreeIfNeeded()
            let grip = root.topBar.grip, geometry = root.topBarGeometry
            @MainActor func event(_ type: NSEvent.EventType, at point: NSPoint) throws -> NSEvent {
                try #require(NSEvent.mouseEvent(with: type, location: root.convert(point, to: nil), modifierFlags: [],
                                                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            }
            // Drag down from Full and release: it starts settling toward Compact.
            let bar = root.topBar.frame
            let drag = (geometry.fullHeight - geometry.compactHeight) * 0.75
            let releaseHeight = geometry.fullHeight - drag
            grip.mouseDown(with: try event(.leftMouseDown, at: NSPoint(x: bar.midX, y: bar.maxY)))
            grip.mouseDragged(with: try event(.leftMouseDragged, at: NSPoint(x: bar.midX, y: bar.maxY - drag)))
            #expect(abs(root.topBar.frame.height - releaseHeight) < 0.01)
            grip.mouseUp(with: try event(.leftMouseUp, at: NSPoint(x: bar.midX, y: bar.maxY - drag)))
            #expect(root.debugIsSettlingTopBar && grip.targetSize == .compact)
            // Halfway through the snap, the bar is between the two sizes.
            let settle = TopBarSettle.duration(reduceMotion: false)
            let base = CACurrentMediaTime()
            root.debugAdvanceTopBarSettle(to: base)
            root.debugAdvanceTopBarSettle(to: base + settle * 0.5)
            let shown = root.topBar.frame.height
            #expect(shown > geometry.compactHeight && shown < releaseHeight, "shown \(shown)")
            #expect(abs(root.topBarGeometry.height - shown) < 0.01)
            // Pressing the grip again cancels the snap where the bar is shown, with no jump.
            let regrab = NSPoint(x: root.topBar.frame.midX, y: root.topBar.frame.maxY)
            grip.mouseDown(with: try event(.leftMouseDown, at: regrab))
            #expect(!root.debugIsSettlingTopBar)
            #expect(abs(root.topBar.frame.height - shown) < 0.01)
            #expect(grip.isDragging && grip.targetSize == TopBarSize.nearest(to: shown, in: geometry))
            // Drag it taller, toward Full: it follows the pointer from there.
            let secondHeight = geometry.compactHeight + (geometry.fullHeight - geometry.compactHeight) * 0.75
            let reach = NSPoint(x: regrab.x, y: regrab.y + secondHeight - shown)
            grip.mouseDragged(with: try event(.leftMouseDragged, at: reach))
            #expect(abs(root.topBar.frame.height - secondHeight) < 0.01)
            #expect(grip.targetSize == .full)
            // Releasing snaps to Full and leaves no settle behind.
            grip.mouseUp(with: try event(.leftMouseUp, at: reach))
            #expect(root.debugIsSettlingTopBar && grip.isDragging && grip.targetSize == .full)
            // At this uptime, subtracting the start from the deadline rounds just below the duration.
            let start = 3600.0
            let deadline = start + settle
            root.debugAdvanceTopBarSettle(to: start)
            root.debugAdvanceTopBarSettle(to: deadline.nextDown)
            #expect(root.debugIsSettlingTopBar)
            root.debugAdvanceTopBarSettle(to: deadline)
            #expect(!root.debugIsSettlingTopBar)
            #expect(!grip.isDragging && grip.targetSize == nil && grip.targetBadge.isHidden)
            #expect(TopBarView.size == .full)
            #expect(UserDefaults.standard.string(forKey: TopBarView.sizeKey) == TopBarSize.full.rawValue)
            #expect(root.topBar.frame.height == geometry.fullHeight && root.topBarGeometry.height == geometry.fullHeight)
            #expect(root.cardFrame.minY == root.topBar.frame.maxY)
        }
    }

    @Test func closingTheWindowFinishesTheTopBarSnap() throws {
        let before = Library.shared.snapshot, motion = Tokens.Motion.debugAnimationsOn
        defer {
            Tokens.Motion.debugAnimationsOn = motion
            Library.shared.restore(before)
        }
        Tokens.Motion.debugAnimationsOn = true
        try withTopBarSize(.compact) {
            let (controller, manager, _) = autohideWindow("close-during-snap")
            defer { manager.invalidate() }
            let root = controller.root
            root.resetTopBarSize()
            #expect(root.debugIsSettlingTopBar && TopBarView.size == .compact)
            controller.window?.close()
            try #require(controller.windowClosed)
            #expect(!root.debugIsSettlingTopBar)
            #expect(TopBarView.size == .full)
        }
    }

    @Test func aDragInOneWindowMovesEveryWindowsBar() throws {
        try withTopBarSize(.full) {
            let (a, _) = gripRoot()
            let (b, _) = gripRoot()
            #expect(a.topBar.frame.height == TopBarView.fullHeight)
            #expect(b.topBar.frame.height == TopBarView.fullHeight)
            let bar = a.topBar.frame
            let geometry = a.topBarGeometry
            let drag = (geometry.fullHeight - geometry.compactHeight) * 0.75
            a.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
            a.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY - drag))
            #expect(a.topBar.frame.height < geometry.fullHeight)
            #expect(b.topBar.frame.height == geometry.fullHeight)
            a.endTopBarResize()
            #expect(a.topBar.frame.height == geometry.compactHeight)
            #expect(b.topBar.frame.height == geometry.compactHeight)
            #expect(TopBarView.size == .compact)
        }
    }

    @Test func doubleClickingTheGripResetsToFull() throws {
        try withTopBarSize(.compact) {
            let (root, _) = gripRoot()
            let geometry = root.topBarGeometry
            #expect(root.topBar.frame.height == geometry.compactHeight)
            let event = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: NSPoint(x: 1, y: 1), modifierFlags: [],
                                                         timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0,
                                                         context: nil, eventNumber: 0, clickCount: 2, pressure: 1))
            root.topBar.grip.mouseDown(with: event)
            #expect(root.topBar.frame.height == geometry.fullHeight)
            #expect(TopBarView.size == .full)
            #expect(UserDefaults.standard.string(forKey: TopBarView.sizeKey) == TopBarSize.full.rawValue)
        }
    }

    @Test func draggingInSplitViewResizesTheRowAndItsStrips() throws {
        try withTopBarSize(.full) {
            let (root, _) = splitRoot()
            let bar = root.topBar.frame
            let geometry = root.topBarGeometry
            let drag = (geometry.fullHeight - geometry.compactHeight) * 0.75
            root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
            root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY - drag))
            let rowHeight = root.topBar.frame.height
            #expect(rowHeight == geometry.fullHeight - drag)
            for card in [root.card, root.secondCard] {
                #expect(card.header.isInBar)
                #expect(card.header.frame.height == rowHeight)
            }
            root.endTopBarResize()
            #expect(root.topBar.frame.height == geometry.compactHeight)
            for card in [root.card, root.secondCard] {
                #expect(card.header.isInBar && card.header.frame.height == geometry.compactHeight)
            }
            #expect(TopBarView.size == .compact)
        }
    }

    @Test func settlingFollowsTheCurveAndSkipsItWithReduceMotion() {
        #expect(TopBarSettle.duration(reduceMotion: true) == 0)
        #expect(TopBarSettle.duration(reduceMotion: false) == Tokens.Motion.Role.state.duration(reduceMotion: false))
        #expect(TopBarSettle.height(from: 36, to: 44, progress: 0) == 36)
        #expect(TopBarSettle.height(from: 36, to: 44, progress: 0.5) == 40)
        #expect(TopBarSettle.height(from: 36, to: 44, progress: 1) == 44)
        #expect(TopBarSettle.height(from: 36, to: 44, progress: -1) == 36)
        #expect(TopBarSettle.height(from: 36, to: 44, progress: 2) == 44)
    }

    @Test func theGripHidesWhenTheBarHasOneHeight() {
        let (root, _) = gripRoot()
        let two = TopBarGeometry(size: .full, fullHeight: 44, compactHeight: 36, height: 44)
        let one = TopBarGeometry(size: .full, fullHeight: 44, compactHeight: 44, height: 44)
        root.refreshTopBarGrip(geometry: two)
        #expect(!root.topBar.grip.isHidden)
        root.refreshTopBarGrip(geometry: one)
        #expect(root.topBar.grip.isHidden)
    }

    @Test func theGripHidesWithTheBarAutohideAndTheFloatingSidebar() throws {
        let shortSaved = UserDefaults.standard.object(forKey: BrowserRootView.shortFloatingKey)
        defer {
            if let shortSaved { UserDefaults.standard.set(shortSaved, forKey: BrowserRootView.shortFloatingKey) }
            else { UserDefaults.standard.removeObject(forKey: BrowserRootView.shortFloatingKey) }
            NotificationCenter.default.post(name: BrowserRootView.shortFloatingChanged, object: nil)
        }
        BrowserRootView.shortFloatingSidebar = false
        try withTopBarSize(.full) {
            let (root, _) = gripRoot()
            root.showsTopBar = false
            root.layoutSubtreeIfNeeded()
            #expect(root.topBar.grip.isHidden)
            root.showsTopBar = true
            root.layoutSubtreeIfNeeded()
            #expect(!root.topBar.grip.isHidden)
            root.autohidesBar = true
            root.barHoldsAddress = true
            root.layoutSubtreeIfNeeded()
            root.setBarOffset(root.maxBarOffset, animated: false)
            root.layoutSubtreeIfNeeded()
            #expect(root.barPutAway && root.topBar.grip.isHidden)
            root.setBarPutAway(false, animated: false)
            root.layoutSubtreeIfNeeded()
            #expect(!root.topBar.grip.isHidden)

            // A floating sidebar covers the centered grip only when it actually reaches it.
            root.autohidesBar = false
            root.layoutSubtreeIfNeeded()
            root.setSidebarVisible(false, animated: false)
            root.holdReveal = true
            root.reveal(true)
            root.layoutSubtreeIfNeeded()
            #expect(!root.topBar.grip.isHidden)
            root.frame = NSRect(x: 0, y: 0, width: 400, height: 600)
            root.layoutSubtreeIfNeeded()
            #expect(root.isSidebarFloatingVisible)
            #expect(root.topBar.grip.isHidden)
            root.holdReveal = false
            root.reveal(false)
            root.layoutSubtreeIfNeeded()
            #expect(!root.isSidebarFloatingVisible)
            #expect(!root.topBar.grip.isHidden)

            // The Whole Screen shows the grip with its bar.
            root.isImmersive = true
            root.layoutSubtreeIfNeeded()
            #expect(root.topBar.grip.isHidden)
            root.debugRevealTopBar(true)
            root.layoutSubtreeIfNeeded()
            #expect(!root.topBar.grip.isHidden)
            root.debugRevealTopBar(false)
            root.layoutSubtreeIfNeeded()
            #expect(root.topBar.grip.isHidden)
        }

        // A split pane's own Autohide offset hides the shared grip.
        let (split, _) = splitRoot()
        split.barHoldsAddress = true
        split.autohidesBar = true
        split.layoutSubtreeIfNeeded()
        #expect(!split.topBar.grip.isHidden)
        split.setBarOffset(10, animated: false)
        split.layoutSubtreeIfNeeded()
        #expect(split.topBar.grip.isHidden)
        split.setBarOffset(0, animated: false)
        split.setAutohideOffset(10, at: 0)
        split.layoutSubtreeIfNeeded()
        #expect(split.topBar.grip.isHidden)
        split.setBarOffset(0, animated: false)
        split.layoutSubtreeIfNeeded()
        #expect(!split.topBar.grip.isHidden)
    }

    @Test func topBarGripIsThereInEveryWindowShape() throws {
        for borderless in [false, true] {
            try withBorderless(borderless) {
                let (root, _) = gripRoot()
                for visible in [true, false] {
                    for onRight in [false, true] {
                        root.setSidebarVisible(visible, animated: false)
                        root.setSidebarOnRight(onRight, animated: false)
                        root.layoutSubtreeIfNeeded()
                        let grip = root.topBar.grip
                        #expect(!grip.isHidden, "borderless \(borderless), visible \(visible), right \(onRight)")
                        let point = root.topBar.convert(NSPoint(x: grip.frame.midX, y: grip.frame.midY), to: nil)
                        #expect(root.hitTest(point) === grip, "borderless \(borderless), visible \(visible), right \(onRight)")
                    }
                }
            }
        }
    }

    @Test func theGripIsASliderBetweenTwoSizes() throws {
        #expect(TopBarSize.full.title == "Full")
        #expect(TopBarSize.compact.title == "Compact")
        try withTopBarSize(.compact) {
            // A grip made while Compact is already Compact and reads it, with no layout involved.
            let grip = TopBarGripView(frame: NSRect(x: 0, y: 0, width: TopBarGripView.hitWidth, height: 3))
            #expect(grip.accessibilityRole() == .slider)
            #expect(grip.accessibilityLabel() == "Top bar size")
            #expect(grip.toolTip == "Drag to resize the top bar. Double-click for Full.")
            #expect(grip.currentSize == .compact)
            #expect(grip.accessibilityValue() as? String == "Compact")

            // VoiceOver steps the same path as Settings: the setting, its file, every window and their layout.
            let (a, _) = gripRoot()
            let (b, _) = gripRoot()
            let geometry = a.topBarGeometry
            #expect(a.topBar.grip.accessibilityPerformIncrement())
            #expect(TopBarView.size == .full)
            #expect(UserDefaults.standard.string(forKey: TopBarView.sizeKey) == TopBarSize.full.rawValue)
            #expect(a.topBar.grip.currentSize == .full)
            #expect(a.topBar.grip.accessibilityValue() as? String == "Full")
            #expect(!a.topBar.grip.accessibilityPerformIncrement())
            #expect(a.topBar.frame.height == geometry.fullHeight)
            #expect(b.topBar.frame.height == geometry.fullHeight)
            #expect(a.cardFrame.minY == a.topBar.frame.maxY && b.cardFrame.minY == b.topBar.frame.maxY)
            #expect(a.topBar.grip.accessibilityPerformDecrement())
            #expect(TopBarView.size == .compact)
            #expect(UserDefaults.standard.string(forKey: TopBarView.sizeKey) == TopBarSize.compact.rawValue)
            #expect(a.topBar.grip.currentSize == .compact)
            #expect(a.topBar.grip.accessibilityValue() as? String == "Compact")
            #expect(!a.topBar.grip.accessibilityPerformDecrement())
            #expect(a.topBar.frame.height == geometry.compactHeight)
            #expect(b.topBar.frame.height == geometry.compactHeight)
            #expect(a.cardFrame.minY == a.topBar.frame.maxY && b.cardFrame.minY == b.topBar.frame.maxY)
        }
    }

    /// Pulling the grip past Full while the bar is hidden offers it and reveals it at Full on release (#1093).
    @Test func pullingTheGripPastFullOffersAndShowsTheBookmarksBar() async throws {
        await BookmarkStoreTests.loaded()
        let restore = BookmarksBarTests.preparePull(place: .always, size: .compact)
        defer { restore() }
        let (controller, done) = BookmarkStoreTests.window()
        defer { done() }
        controller.placeAddress()
        let root = controller.root
        root.layoutSubtreeIfNeeded()
        let geometry = root.topBarGeometry
        #expect(abs(root.topBar.frame.height - geometry.compactHeight) < 0.5)
        #expect(!root.showsBookmarksBar && root.bookmarksBar.isHidden)
        #expect(!root.topBar.grip.isHidden)
        let bar = root.topBar.frame
        root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
        let drag = geometry.fullHeight + BrowserRootView.bookmarksPullThreshold + 2 - geometry.compactHeight
        root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + drag))
        root.layoutSubtreeIfNeeded()
        // The bar stops at Full; the pointer overshoot drives the cue, not a free height.
        #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)
        #expect(root.topBar.previewHeight == geometry.fullHeight)
        #expect(root.topBar.grip.isDragging && root.topBar.grip.offersBookmarksBar)
        #expect(root.topBar.grip.targetLabel.stringValue == "Show bookmarks bar")
        #expect(!root.topBar.grip.targetBadge.isHidden)
        // Nothing is saved while dragging.
        #expect(TopBarView.size == .compact && UserDefaults.standard.string(forKey: TopBarView.sizeKey) == TopBarSize.compact.rawValue)
        #expect(!BookmarksBar.isShown && !root.showsBookmarksBar)
        root.endTopBarResize()
        root.layoutSubtreeIfNeeded()
        #expect(root.showsBookmarksBar && !root.bookmarksBar.isHidden)
        #expect(TopBarView.size == .full && UserDefaults.standard.string(forKey: TopBarView.sizeKey) == TopBarSize.full.rawValue)
        #expect(root.topBar.previewHeight == nil && !root.topBar.grip.isDragging)
        #expect(root.topBar.grip.targetSize == nil && !root.topBar.grip.offersBookmarksBar)
        #expect(root.topBar.grip.targetLabel.stringValue.isEmpty && root.topBar.grip.targetBadge.isHidden)
        #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)
        #expect(root.bookmarksBar.frame.height == BookmarksBarView.chipHeight)
        #expect(abs(root.bookmarksBar.frame.minY - root.topBar.frame.maxY) < 0.5)
        #expect(root.cardFrame.minY == root.bookmarksBar.frame.maxY)
    }

    /// Pulling past Full and back above the threshold before release cancels the offer and snaps as usual.
    @Test func pullingPastFullAndBackCancelsTheOffer() {
        withPull(size: .full, bookmarks: false) {
            let (root, _) = gripRoot()
            root.showsBookmarksBar = false
            root.layoutSubtreeIfNeeded()
            let geometry = root.topBarGeometry, bar = root.topBar.frame
            let gap = geometry.fullHeight - geometry.compactHeight
            let back = gap * 0.25
            root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
            root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + geometry.fullHeight + BrowserRootView.bookmarksPullThreshold + 4))
            #expect(root.topBar.grip.targetLabel.stringValue == "Show bookmarks bar")
            root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY - back))
            root.layoutSubtreeIfNeeded()
            #expect(root.topBar.grip.targetSize == .full && !root.topBar.grip.offersBookmarksBar)
            #expect(root.topBar.grip.targetLabel.stringValue == "Full")
            #expect(abs(root.topBar.frame.height - (geometry.fullHeight - back)) < 0.5)
            root.endTopBarResize()
            root.layoutSubtreeIfNeeded()
            #expect(!BookmarksBar.isShown && !root.showsBookmarksBar && root.bookmarksBar.isHidden)
            #expect(TopBarView.size == .full && root.topBar.previewHeight == nil)
            #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)
            #expect(root.topBar.grip.targetLabel.stringValue.isEmpty && root.topBar.grip.targetBadge.isHidden)
        }
    }

    /// Releasing below the threshold from Compact cancels the offer and snaps to the nearer preset (Full).
    @Test func releasingBelowTheThresholdCancelsAndSnapsToTheNearestHeight() {
        withPull(size: .compact, bookmarks: false) {
            let (root, _) = gripRoot()
            root.showsBookmarksBar = false
            root.layoutSubtreeIfNeeded()
            let geometry = root.topBarGeometry, bar = root.topBar.frame
            let start = geometry.compactHeight
            let raw = geometry.fullHeight + BrowserRootView.bookmarksPullThreshold - 1
            root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
            // Just above Compact the preview clamps without offering either action.
            root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY - 1))
            root.layoutSubtreeIfNeeded()
            #expect(abs(root.topBar.frame.height - geometry.compactHeight) < 0.5)
            #expect(root.topBar.grip.targetSize == .compact && !root.topBar.grip.offersBookmarksBar)
            #expect(root.topBar.grip.targetLabel.stringValue == "Compact")
            root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + raw - start))
            root.layoutSubtreeIfNeeded()
            #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)
            #expect(root.topBar.grip.targetSize == .full && !root.topBar.grip.offersBookmarksBar)
            #expect(root.topBar.grip.targetLabel.stringValue == "Full")
            #expect(root.topBar.grip.targetBadge.isHidden == false)
            #expect(!BookmarksBar.isShown && !root.showsBookmarksBar)
            root.endTopBarResize()
            root.layoutSubtreeIfNeeded()
            #expect(TopBarView.size == .full)
            #expect(!BookmarksBar.isShown && !root.showsBookmarksBar && root.bookmarksBar.isHidden)
            #expect(root.topBar.previewHeight == nil && root.topBar.grip.targetLabel.stringValue.isEmpty)
        }
    }

    /// With the bookmarks bar already shown, the drag stops at Full and offers no toggle.
    @Test func draggingPastFullWithBookmarksShownStopsAtFull() {
        withPull(size: .full, bookmarks: true) {
            let (root, _) = gripRoot()
            root.showsBookmarksBar = true
            root.layoutSubtreeIfNeeded()
            #expect(!root.bookmarksBar.isHidden && root.bookmarksBar.frame.height == BookmarksBarView.chipHeight)
            let geometry = root.topBarGeometry, bar = root.topBar.frame
            root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
            root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + BrowserRootView.bookmarksPullThreshold + 20))
            root.layoutSubtreeIfNeeded()
            #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)
            #expect(root.topBar.grip.targetSize == .full && !root.topBar.grip.offersBookmarksBar)
            #expect(root.topBar.grip.targetLabel.stringValue == "Full")
            #expect(!root.topBar.grip.targetBadge.isHidden)
            root.endTopBarResize()
            root.layoutSubtreeIfNeeded()
            #expect(BookmarksBar.isShown && root.showsBookmarksBar && !root.bookmarksBar.isHidden)
            #expect(TopBarView.size == .full && root.topBar.previewHeight == nil)
            #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)
            #expect(root.bookmarksBar.frame.height == BookmarksBarView.chipHeight)
            #expect(root.cardFrame.minY == root.bookmarksBar.frame.maxY)
        }
    }

    /// In a split, a release past Full reveals the shared row under the full bar; both panes start under it.
    @Test func pullingPastFullInSplitShowsTheSharedRow() {
        withPull(size: .full, bookmarks: false) {
            let (root, _) = splitRoot()
            root.showsBookmarksBar = false
            root.layoutSubtreeIfNeeded()
            let geometry = root.topBarGeometry, bar = root.topBar.frame
            root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
            root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + BrowserRootView.bookmarksPullThreshold + 2))
            #expect(root.topBar.grip.targetLabel.stringValue == "Show bookmarks bar")
            root.endTopBarResize()
            root.layoutSubtreeIfNeeded()
            #expect(root.showsBookmarksBar && !root.bookmarksBar.isHidden)
            #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)
            #expect(root.bookmarksBar.frame.height == BookmarksBarView.chipHeight)
            #expect(abs(root.bookmarksBar.frame.minY - root.topBar.frame.maxY) < 0.5)
            for card in [root.card, root.secondCard] { #expect(card.pageFrame.minY == root.bookmarksBar.frame.maxY) }
        }
    }

    /// Framed or borderless, sidebar on either side and shown or hidden, the pull reveals the same intrinsic row
    /// under the full bar with the page starting where the row ends.
    @Test func pullingPastFullShowsTheBarInEveryLayout() {
        for borderless in [true, false] {
            withBorderless(borderless) {
                for onRight in [false, true] {
                    for visible in [true, false] {
                        withPull(size: .full, bookmarks: false) {
                            let (root, _) = gripRoot()
                            root.showsBookmarksBar = false
                            root.setSidebarOnRight(onRight, animated: false)
                            root.setSidebarVisible(visible, animated: false)
                            root.layoutSubtreeIfNeeded()
                            let bar = root.topBar.frame
                            root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
                            root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + BrowserRootView.bookmarksPullThreshold + 2))
                            root.endTopBarResize()
                            root.layoutSubtreeIfNeeded()
                            #expect(root.showsBookmarksBar && !root.bookmarksBar.isHidden, "borderless \(borderless), right \(onRight), visible \(visible)")
                            #expect(root.bookmarksBar.frame.height == BookmarksBarView.chipHeight)
                            #expect(abs(root.bookmarksBar.frame.minY - root.topBar.frame.maxY) < 0.5)
                            #expect(root.cardFrame.minY == root.bookmarksBar.frame.maxY)
                        }
                    }
                }
            }
        }
    }

    /// With Autohide at rest, a pull reveals the row and leaves the bar on screen at Full.
    @Test func pullingTheGripPastFullWithAutohideShowsTheBarWithoutPuttingItAway() async throws {
        await BookmarkStoreTests.loaded()
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let restore = BookmarksBarTests.preparePull(place: .autohide, size: .full)
        defer { restore() }
        let (controller, manager, _) = topBarWindow("pull-bookmarks")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        try #require(root.autohidesBar && root.topBar.holdsAddress && !root.topBar.grip.isHidden)
        try #require(!root.showsBookmarksBar && root.bookmarksBar.isHidden)
        let geometry = root.topBarGeometry, bar = root.topBar.frame
        root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
        root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + BrowserRootView.bookmarksPullThreshold + 2))
        #expect(root.topBar.grip.targetLabel.stringValue == "Show bookmarks bar")
        root.endTopBarResize()
        root.layoutSubtreeIfNeeded()
        #expect(root.showsBookmarksBar && !root.bookmarksBar.isHidden)
        #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)
        #expect(root.bookmarksBar.frame.height == BookmarksBarView.chipHeight)
        #expect(root.barOffset == 0 && !root.barPutAway && root.barOnScreen)
        #expect(root.cardFrame.minY == root.bookmarksBar.frame.maxY)
    }

    /// The Whole Screen's revealed bar still drags between sizes but never offers a row it cannot show.
    @Test func theWholeScreenDoesNotOfferTheBookmarksBarOnAPull() {
        withPull(size: .compact, bookmarks: false) {
            let (root, _) = gripRoot()
            root.showsBookmarksBar = false
            root.isImmersive = true
            root.debugRevealTopBar(true)
            root.layoutSubtreeIfNeeded()
            #expect(root.chromeBarShown && !root.topBar.grip.isHidden)
            let geometry = root.topBarGeometry, bar = root.topBar.frame
            root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
            root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + (geometry.fullHeight - geometry.compactHeight) + BrowserRootView.bookmarksPullThreshold + 2))
            root.layoutSubtreeIfNeeded()
            #expect(root.topBar.grip.targetSize == .full && !root.topBar.grip.offersBookmarksBar)
            #expect(root.topBar.grip.targetLabel.stringValue == "Full")
            root.endTopBarResize()
            root.layoutSubtreeIfNeeded()
            #expect(!BookmarksBar.isShown && !root.showsBookmarksBar)
            #expect(TopBarView.size == .full && root.topBar.previewHeight == nil)
            #expect(root.bookmarksBar.isHidden)
        }
    }

    /// Reduce Motion changes transitions, not the pull result: the row appears at its height and the bar is Full.
    @Test func pullingTheGripPastFullWithReduceMotionShowsTheBarAtFull() {
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        withPull(size: .compact, bookmarks: false) {
            let (root, _) = gripRoot()
            root.showsBookmarksBar = false
            root.layoutSubtreeIfNeeded()
            let geometry = root.topBarGeometry, bar = root.topBar.frame
            root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
            root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + (geometry.fullHeight - geometry.compactHeight) + BrowserRootView.bookmarksPullThreshold + 2))
            root.endTopBarResize()
            root.layoutSubtreeIfNeeded()
            #expect(root.showsBookmarksBar && !root.bookmarksBar.isHidden)
            #expect(TopBarView.size == .full && root.topBar.previewHeight == nil)
            #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)
            #expect(root.bookmarksBar.frame.height == BookmarksBarView.chipHeight)
            #expect(root.cardFrame.minY == root.bookmarksBar.frame.maxY)
        }
    }

    @Test func collapsedBarKeepsPlacementAndLayoutLikeNoBar() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        withAddressPlace(.always) {
            for borderless in [false, true] {
                withBorderless(borderless) {
                    for onRight in [false, true] {
                        let (controller, manager, _) = topBarWindow("collapse-layout-\(borderless)-\(onRight)")
                        defer { controller.window?.close(); manager.invalidate() }
                        let root = controller.root, window = controller.browserWindow
                        root.setSidebarOnRight(onRight, animated: false)
                        root.setSidebarVisible(true, animated: false)
                        root.setSidebarForm(.full, animated: false)
                        root.layoutSubtreeIfNeeded()
                        BrowserRootView.topBarCollapsed = true
                        root.layoutSubtreeIfNeeded()
                        #expect(root.isTopBarCollapsed)
                        #expect(!root.showsTopBar && root.topBar.isHidden)
                        #expect(!root.barHoldsAddress && !root.autohidesBar)
                        #expect(root.sidebarContainer.sidebar.holdsAddress && !root.topBar.holdsAddress)
                        #expect(root.sidebarVisible && root.sidebarForm == .full && root.sidebarOnRight == onRight)
                        #expect(root.cardFrame.minY == (borderless ? 0 : Tokens.Metric.cardInset))
                        #expect(root.topBar.grip.isHidden)
                        controller.layoutTrafficLights()
                        #expect(!window.trafficLightsHidden)
                        #expect(controller.root.topBar.trafficLightsWidth == 0 || onRight)
                        #expect(BrowserRootView.addressBarPlace == .always)
                    }
                }
            }
        }
    }

    @Test func collapsingIsOfferedOnlyWithTheBarInUse() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        withAddressPlace(.off) {
            let (controller, manager, _) = topBarWindow("off-no-grip")
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            #expect(!root.barHoldsAddress && !root.showsTopBar)
            #expect(root.topBar.grip.isHidden && !root.canCollapseTopBar)
            // Setting the shared flag while Off is ignored/cleared and offers nothing.
            BrowserRootView.topBarCollapsed = true
            controller.placeAddress()
            #expect(!BrowserRootView.topBarCollapsed && !root.isTopBarCollapsed)
            // Off with a tools-only bar (top bar shown but not holding the address) still has no grip.
            let stale = BrowserRootView.addressBarPlace
            defer { BrowserRootView.addressBarPlace = stale }
            let sidebar = SidebarView()
            let synthetic = BrowserRootView(sidebar: sidebar)
            synthetic.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
            synthetic.showsTopBar = true
            synthetic.barHoldsAddress = false
            synthetic.refreshTopBarGrip()
            #expect(!synthetic.topBar.holdsAddress && synthetic.topBar.grip.isHidden)
        }
    }

    @Test func fullScreenLeavesNoCustomCollapsedState() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        withAddressPlace(.always) {
            let (controller, manager, tab) = topBarWindow("fullscreen-collapse")
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            BrowserRootView.topBarCollapsed = true
            root.layoutSubtreeIfNeeded()
            #expect(root.isTopBarCollapsed && root.topBar.isHidden)
            // macOS full screen suspends the custom collapsed state: the bar follows the stored Always placement.
            root.debugFullScreen = true
            controller.placeAddress()
            root.layoutSubtreeIfNeeded()
            #expect(!root.isTopBarCollapsed)
            #expect(root.showsTopBar && root.barHoldsAddress && !root.topBar.isHidden && !root.sidebarContainer.sidebar.holdsAddress)
            #expect(BrowserRootView.topBarCollapsed)
            // The Whole Screen also suspends it, and shows the bar when revealed.
            controller.debugWholeScreen(tab)
            root.debugRevealTopBar(true)
            root.layoutSubtreeIfNeeded()
            #expect(root.isImmersive && !root.isTopBarCollapsed)
            #expect(!root.topBar.isHidden && root.barHoldsAddress)
            controller.debugWholeScreen(nil)
            root.debugRevealTopBar(false)
            root.debugFullScreen = nil
            controller.placeAddress()
            root.layoutSubtreeIfNeeded()
            // Back windowed, the collapsed state resumes.
            #expect(root.isTopBarCollapsed && root.topBar.isHidden && root.sidebarContainer.sidebar.holdsAddress && !root.barHoldsAddress)
        }
    }

    @Test func settingsAddressPlaceRestoresAndClearsTheCollapsedBar() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        try withAddressPlace(.always) {
            let (controller, manager, _) = topBarWindow("settings-collapse")
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            let settingsWindow = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 960, height: 640), styleMask: [.borderless], backing: .buffered, defer: false)
            settingsWindow.isReleasedWhenClosed = false
            defer { settingsWindow.close() }
            let settings = SettingsView(pane: .appearance)
            settings.frame = NSRect(x: 0, y: 0, width: 960, height: 640)
            settingsWindow.contentView?.addSubview(settings)
            settings.layoutSubtreeIfNeeded()
            let bar = settings.debugAddressBarToggle, hide = settings.debugAddressHideToggle
            #expect(bar.isOn && !hide.isOn)
            BrowserRootView.topBarCollapsed = true
            root.layoutSubtreeIfNeeded()
            #expect(root.isTopBarCollapsed && BrowserRootView.addressBarPlace == .always)
            #expect(bar.isOn && !hide.isOn)
            try withTopBarSize(.compact) {
                #expect(BrowserRootView.topBarCollapsed && root.isTopBarCollapsed && !root.showsTopBar)
            }

            // Changing Hide automatically brings the bar back in the new placement.
            try #require(hide.accessibilityPerformPress())
            root.layoutSubtreeIfNeeded()
            #expect(BrowserRootView.addressBarPlace == .autohide && !BrowserRootView.topBarCollapsed)
            #expect(root.autohidesBar && root.showsTopBar && bar.isOn && hide.isOn)
            BrowserRootView.topBarCollapsed = true
            try #require(hide.accessibilityPerformPress())
            root.layoutSubtreeIfNeeded()
            #expect(BrowserRootView.addressBarPlace == .always && !BrowserRootView.topBarCollapsed)
            #expect(root.showsTopBar && root.barHoldsAddress && !root.sidebarContainer.sidebar.holdsAddress)
            #expect(!root.autohidesBar && bar.isOn && !hide.isOn)

            // Switching the bar off clears collapse and moves the address into the sidebar.
            BrowserRootView.topBarCollapsed = true
            try #require(bar.accessibilityPerformPress())
            root.layoutSubtreeIfNeeded()
            #expect(BrowserRootView.addressBarPlace == .off && !BrowserRootView.topBarCollapsed)
            #expect(!root.showsTopBar && root.sidebarContainer.sidebar.holdsAddress && !root.canCollapseTopBar)
            #expect(!bar.isOn && !hide.isOn)
            try #require(bar.accessibilityPerformPress())
            #expect(BrowserRootView.addressBarPlace == .always && root.showsTopBar && !root.autohidesBar)
        }
    }

    @Test func releasingTheGripBackAtCompactCancelsHideInBothWindows() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        try withAddressPlace(.always) {
            try withTopBarSize(.compact) {
                let (a, managerA, _) = topBarWindow("hide-reversal-a")
                let (b, managerB, _) = topBarWindow("hide-reversal-b")
                defer { a.window?.close(); b.window?.close(); managerA.invalidate(); managerB.invalidate() }
                let root = a.root, grip = root.topBar.grip
                let window = try #require(a.window)
                let start = grip.convert(NSPoint(x: grip.bounds.midX, y: grip.bounds.midY), to: root)
                @MainActor func event(_ type: NSEvent.EventType, dy: CGFloat) throws -> NSEvent {
                    let point = NSPoint(x: start.x, y: start.y + dy)
                    return try #require(NSEvent.mouseEvent(with: type, location: root.convert(point, to: nil), modifierFlags: [],
                                                           timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                           context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                }
                grip.mouseDown(with: try event(.leftMouseDown, dy: 0))
                grip.mouseDragged(with: try event(.leftMouseDragged, dy: -TopBarCollapseDrag.threshold - 1))
                try #require(grip.targetCollapsed)
                grip.mouseUp(with: try event(.leftMouseUp, dy: 0))
                #expect(!BrowserRootView.topBarCollapsed && !grip.targetCollapsed && !grip.isDragging)
                #expect(root.barHoldsAddress && b.root.barHoldsAddress)
                #expect(!root.topBar.isHidden && !b.root.topBar.isHidden)
                #expect(TopBarView.size == .compact && BrowserRootView.addressBarPlace == .always)
            }
        }
    }

    @Test func draggingAboveCompactCollapsesOnlyPastTheThreshold() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let (controller, manager, _) = topBarWindow("collapse-threshold")
                defer { controller.window?.close(); manager.invalidate() }
                let root = controller.root
                let geometry = root.topBarGeometry
                let gap = geometry.fullHeight - geometry.compactHeight
                #expect(gap >= 0 && geometry.canResize)
                let bar = root.topBar.frame
                let start = NSPoint(x: bar.midX, y: bar.maxY)
                let compactDelta = geometry.compactHeight - geometry.fullHeight

                // Up to Compact (no overshoot): snaps to Compact, not collapsed.
                root.beginTopBarResize(at: start)
                root.resizeTopBar(to: NSPoint(x: start.x, y: start.y + compactDelta))
                root.layoutSubtreeIfNeeded()
                #expect(!root.topBar.grip.targetCollapsed)
                #expect(root.topBar.grip.targetSize == .compact)
                #expect(root.topBar.grip.targetLabel.stringValue == "Compact")
                #expect(abs(root.topBar.frame.height - geometry.compactHeight) < 0.5)
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(!BrowserRootView.topBarCollapsed && root.showsTopBar)
                #expect(TopBarView.size == .compact)
                #expect(UserDefaults.standard.string(forKey: TopBarView.sizeKey) == TopBarSize.compact.rawValue)

                // Above Compact but short of the threshold: still Compact, not collapsed.
                TopBarView.size = .full
                root.layoutSubtreeIfNeeded()
                let barAgain = root.topBar.frame
                let startAgain = NSPoint(x: barAgain.midX, y: barAgain.maxY)
                root.beginTopBarResize(at: startAgain)
                root.resizeTopBar(to: NSPoint(x: startAgain.x, y: startAgain.y + compactDelta - (TopBarCollapseDrag.threshold - 1)))
                root.layoutSubtreeIfNeeded()
                #expect(!root.topBar.grip.targetCollapsed && root.topBar.grip.targetSize == .compact)
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(!BrowserRootView.topBarCollapsed && TopBarView.size == .compact)

                // Past the threshold: preview stays at Compact, badge says Hide; dragging back cancels.
                TopBarView.size = .full
                root.layoutSubtreeIfNeeded()
                let barThird = root.topBar.frame
                let startThird = NSPoint(x: barThird.midX, y: barThird.maxY)
                root.beginTopBarResize(at: startThird)
                root.resizeTopBar(to: NSPoint(x: startThird.x, y: startThird.y + compactDelta - TopBarCollapseDrag.threshold - 1))
                root.layoutSubtreeIfNeeded()
                #expect(root.topBar.grip.targetCollapsed)
                #expect(root.topBar.grip.targetSize == .compact)
                #expect(!root.topBar.grip.targetBadge.isHidden)
                #expect(root.topBar.grip.targetLabel.stringValue == "Hide")
                #expect(abs(root.topBar.frame.height - geometry.compactHeight) < 0.5)
                #expect(TopBarView.size == .full)
                #expect(UserDefaults.standard.string(forKey: TopBarView.sizeKey) == TopBarSize.full.rawValue)
                root.resizeTopBar(to: NSPoint(x: startThird.x, y: startThird.y + compactDelta + 2))
                root.layoutSubtreeIfNeeded()
                #expect(!root.topBar.grip.targetCollapsed)
                #expect(root.topBar.grip.targetLabel.stringValue == "Compact")
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(!BrowserRootView.topBarCollapsed && root.showsTopBar)

                // Past the threshold and released: collapses completely and moves the address to the sidebar.
                TopBarView.size = .full
                root.layoutSubtreeIfNeeded()
                let barFourth = root.topBar.frame
                let startFourth = NSPoint(x: barFourth.midX, y: barFourth.maxY)
                root.beginTopBarResize(at: startFourth)
                root.resizeTopBar(to: NSPoint(x: startFourth.x, y: startFourth.y + compactDelta - TopBarCollapseDrag.threshold - 2))
                root.layoutSubtreeIfNeeded()
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(BrowserRootView.topBarCollapsed && root.isTopBarCollapsed)
                #expect(!root.showsTopBar && root.topBar.isHidden)
                #expect(root.sidebarContainer.sidebar.holdsAddress && !root.barHoldsAddress)
                #expect(!root.topBar.grip.isDragging && root.topBar.grip.targetSize == nil && !root.topBar.grip.targetCollapsed)
                #expect(root.topBar.grip.targetBadge.isHidden && root.topBar.grip.targetLabel.stringValue.isEmpty)
                #expect(TopBarView.size == .full)
                #expect(BrowserRootView.addressBarPlace == .always)

                // Full-screen drag has no custom collapse target: it clamps and snaps Compact.
                BrowserRootView.topBarCollapsed = false
                root.debugFullScreen = true
                controller.placeAddress()
                root.layoutSubtreeIfNeeded()
                let fsBar = root.topBar.frame
                let fsStart = NSPoint(x: fsBar.midX, y: fsBar.maxY)
                root.beginTopBarResize(at: fsStart)
                root.resizeTopBar(to: NSPoint(x: fsStart.x, y: fsStart.y + compactDelta - TopBarCollapseDrag.threshold - 4))
                root.layoutSubtreeIfNeeded()
                #expect(!root.topBar.grip.targetCollapsed && root.topBar.grip.targetSize == .compact)
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(!BrowserRootView.topBarCollapsed && root.showsTopBar)
                #expect(TopBarView.size == .compact)
                root.debugFullScreen = nil
                controller.placeAddress()
            }
        }
    }

    @Test func pullingACollapsedBarDownEntersAtCompactAndSnaps() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let (controller, manager, _) = topBarWindow("pullout-snap")
                defer { controller.window?.close(); manager.invalidate() }
                let root = controller.root
                let geometry = root.topBarGeometry
                let gap = geometry.fullHeight - geometry.compactHeight
                BrowserRootView.topBarCollapsed = true
                root.layoutSubtreeIfNeeded()
                let start = NSPoint(x: 450, y: 10)

                // Below the pull-out threshold, release leaves it collapsed.
                root.beginCollapsedTopBarResize(at: start)
                root.resizeTopBar(to: NSPoint(x: start.x, y: start.y + TopBarCollapseDrag.threshold - 1))
                root.layoutSubtreeIfNeeded()
                #expect(root.topBar.isHidden && !root.isRevealingCollapsedTopBar)
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(BrowserRootView.topBarCollapsed && root.topBar.isHidden && root.sidebarContainer.sidebar.holdsAddress)
                #expect(TopBarView.size == .full)

                // At the threshold it enters at Compact; preview grows toward Full while dragging.
                root.beginCollapsedTopBarResize(at: start)
                root.resizeTopBar(to: NSPoint(x: start.x, y: start.y + TopBarCollapseDrag.threshold))
                root.layoutSubtreeIfNeeded()
                #expect(root.isRevealingCollapsedTopBar)
                #expect(!root.topBar.isHidden && root.barHoldsAddress && !root.sidebarContainer.sidebar.holdsAddress)
                #expect(abs(root.topBar.frame.height - geometry.compactHeight) < 0.5)
                #expect(root.topBar.previewHeight == geometry.compactHeight)
                #expect(root.topBar.grip.isDragging && root.topBar.grip.targetSize == .compact)
                #expect(root.topBar.grip.targetLabel.stringValue == "Compact")
                #expect(BrowserRootView.topBarCollapsed, "other windows stay collapsed until release")
                #expect(TopBarView.size == .full)
                root.resizeTopBar(to: NSPoint(x: start.x, y: start.y + TopBarCollapseDrag.threshold + gap * 0.75))
                root.layoutSubtreeIfNeeded()
                #expect(abs(root.topBar.frame.height - (geometry.compactHeight + gap * 0.75)) < 0.5)
                #expect(root.topBar.grip.targetSize == .full)
                #expect(root.topBar.grip.targetLabel.stringValue == "Full")
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(!BrowserRootView.topBarCollapsed && !root.isRevealingCollapsedTopBar && !root.isTopBarCollapsed)
                #expect(!root.topBar.isHidden && root.barHoldsAddress && !root.sidebarContainer.sidebar.holdsAddress)
                #expect(root.topBar.previewHeight == nil && !root.topBar.grip.isDragging)
                #expect(TopBarView.size == .full)
                #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)

                // Releasing right at Compact persists Compact, still expanded.
                BrowserRootView.topBarCollapsed = true
                root.layoutSubtreeIfNeeded()
                root.beginCollapsedTopBarResize(at: start)
                root.resizeTopBar(to: NSPoint(x: start.x, y: start.y + TopBarCollapseDrag.threshold))
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(!BrowserRootView.topBarCollapsed && root.showsTopBar)
                #expect(TopBarView.size == .compact)
                #expect(abs(root.topBar.frame.height - geometry.compactHeight) < 0.5)
                #expect(BrowserRootView.addressBarPlace == .always)
            }
        }
    }

    @Test func pullOutRestoresAlwaysAndAutohideWithoutLocking() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let (controller, manager, _) = topBarWindow("pullout-placement")
                defer { controller.window?.close(); manager.invalidate() }
                let root = controller.root
                let geometry = root.topBarGeometry
                let gap = geometry.fullHeight - geometry.compactHeight
                // Normal Always resize between Compact and Full leaves it Always.
                let bar = root.topBar.frame
                root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
                root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY - gap * 0.75))
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(BrowserRootView.addressBarPlace == .always && !root.autohidesBar)
                #expect(TopBarView.size == .compact)
                // Collapse and pull out in Always: comes back locked open.
                let start = NSPoint(x: 450, y: 10)
                BrowserRootView.topBarCollapsed = true
                root.layoutSubtreeIfNeeded()
                root.beginCollapsedTopBarResize(at: start)
                root.resizeTopBar(to: NSPoint(x: start.x, y: start.y + TopBarCollapseDrag.threshold + gap))
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(BrowserRootView.addressBarPlace == .always && !root.autohidesBar)
                #expect(root.showsTopBar && root.barOnScreen && root.barOffset == 0)
                root.setBarPutAway(true, animated: false)
                #expect(!root.barPutAway && root.barOnScreen, "Always stays open")
                // Switch to Hide automatically, collapse, pull out: normal hide/return comes back.
                BrowserRootView.addressBarPlace = .autohide
                root.layoutSubtreeIfNeeded()
                #expect(BrowserRootView.addressBarPlace == .autohide && root.autohidesBar)
                BrowserRootView.topBarCollapsed = true
                root.layoutSubtreeIfNeeded()
                #expect(root.isTopBarCollapsed && root.topBar.isHidden)
                root.beginCollapsedTopBarResize(at: start)
                root.resizeTopBar(to: NSPoint(x: start.x, y: start.y + TopBarCollapseDrag.threshold))
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(BrowserRootView.addressBarPlace == .autohide && root.autohidesBar)
                #expect(root.showsTopBar && root.barOnScreen && root.barOffset == 0)
                #expect(TopBarView.size == .compact)
                root.setBarPutAway(true, animated: false)
                root.layoutSubtreeIfNeeded()
                #expect(root.barPutAway && !root.barOnScreen)
                root.setBarPutAway(false, animated: false)
                root.layoutSubtreeIfNeeded()
                #expect(!root.barPutAway && root.barOnScreen)
            }
        }
    }

    @Test func overDraggingPastFullDoesNotLatchOrChangePlace() throws {
        let restore = BookmarksBarTests.showing(false)
        defer { restore() }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        try withAddressPlace(.autohide) {
            try withTopBarSize(.full) {
                let (controller, manager, _) = topBarWindow("overdrag-full")
                defer { controller.window?.close(); manager.invalidate() }
                let root = controller.root
                let geometry = root.topBarGeometry
                let gap = geometry.fullHeight - geometry.compactHeight
                let start = NSPoint(x: 450, y: 10)
                BrowserRootView.topBarCollapsed = true
                root.layoutSubtreeIfNeeded()
                root.beginCollapsedTopBarResize(at: start)
                root.resizeTopBar(to: NSPoint(x: start.x, y: start.y + TopBarCollapseDrag.threshold + gap + BrowserRootView.bookmarksPullThreshold + 1))
                root.layoutSubtreeIfNeeded()
                #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)
                #expect(TopBarView.size == .full)
                #expect(root.topBar.grip.offersBookmarksBar && !BookmarksBar.isShown)
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(BookmarksBar.isShown)
                #expect(BrowserRootView.addressBarPlace == .autohide && root.autohidesBar)
                #expect(root.showsTopBar && root.barOnScreen && !root.isTopBarCollapsed)
                #expect(TopBarView.size == .full)
                root.setBarPutAway(true, animated: false)
                #expect(root.barPutAway, "over-drag did not latch the Autohide bar open")
                root.setBarPutAway(false, animated: false)
                // Expanded Always drag past Full clamps and leaves Always/locked open unchanged (no latch state).
                BrowserRootView.addressBarPlace = .always
                root.layoutSubtreeIfNeeded()
                let bar = root.topBar.frame
                root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
                root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + gap * 4))
                root.layoutSubtreeIfNeeded()
                #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)
                #expect(root.topBar.previewHeight == geometry.fullHeight)
                #expect(root.topBar.grip.targetSize == .full && !root.topBar.grip.targetCollapsed)
                #expect(!BrowserRootView.topBarCollapsed && !root.isTopBarCollapsed)
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(BrowserRootView.addressBarPlace == .always && !root.autohidesBar && !BrowserRootView.topBarCollapsed)
                #expect(TopBarView.size == .full && root.showsTopBar)
                root.setBarPutAway(true, animated: false)
                #expect(!root.barPutAway && root.barOnScreen)
            }
        }
    }

    @Test func collapsingAndPullingOutInOneWindowMovesEveryWindow() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let (a, managerA, _) = topBarWindow("multi-a")
                let (b, managerB, _) = topBarWindow("multi-b")
                defer { a.window?.close(); b.window?.close(); managerA.invalidate(); managerB.invalidate() }
                let rootA = a.root, rootB = b.root, geometry = rootA.topBarGeometry
                let gap = geometry.fullHeight - geometry.compactHeight
                let bar = rootA.topBar.frame
                rootA.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
                rootA.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + (geometry.compactHeight - geometry.fullHeight) - TopBarCollapseDrag.threshold - 1))
                rootA.endTopBarResize()
                rootA.layoutSubtreeIfNeeded(); rootB.layoutSubtreeIfNeeded()
                #expect(rootA.isTopBarCollapsed && rootB.isTopBarCollapsed)
                #expect(rootB.topBar.isHidden && rootB.sidebarContainer.sidebar.holdsAddress)
                // Pulling out in A previews only A; B stays collapsed until release.
                let start = NSPoint(x: 450, y: 10)
                rootA.beginCollapsedTopBarResize(at: start)
                rootA.resizeTopBar(to: NSPoint(x: start.x, y: start.y + TopBarCollapseDrag.threshold + gap * 0.75))
                rootA.layoutSubtreeIfNeeded(); rootB.layoutSubtreeIfNeeded()
                #expect(rootA.isRevealingCollapsedTopBar && !rootA.topBar.isHidden)
                #expect(rootB.isTopBarCollapsed && rootB.topBar.isHidden && BrowserRootView.topBarCollapsed)
                rootA.endTopBarResize()
                rootA.layoutSubtreeIfNeeded(); rootB.layoutSubtreeIfNeeded()
                #expect(!BrowserRootView.topBarCollapsed && !rootA.isTopBarCollapsed && !rootB.isTopBarCollapsed)
                #expect(!rootA.topBar.isHidden && !rootB.topBar.isHidden)
                #expect(rootB.barHoldsAddress && !rootB.sidebarContainer.sidebar.holdsAddress)
                #expect(abs(rootB.topBar.frame.height - geometry.fullHeight) < 0.5)
                #expect(TopBarView.size == .full)
            }
        }
    }

    @Test func collapsedBarInSplitReturnsStripsAndPullingThemBack() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let space = Library.shared.spaces[0].id
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let tabs = (0..<2).map { Tab(url: URL(string: "https://example.com/split-collapse/\($0)")!, title: "\($0)", spaceID: space) }
                manager.adopt(tabs, in: space)
                manager.makeSplit(tabs[0], with: tabs[1])
                manager.select(tabs[0])
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
                defer { controller.window?.close() }
                let root = controller.root, window = controller.browserWindow
                root.setSidebarVisible(true, animated: false)
                controller.placeAddress()
                root.layoutSubtreeIfNeeded()
                let geometry = root.topBarGeometry
                let gap = geometry.fullHeight - geometry.compactHeight
                #expect(root.tiles != nil && root.barHoldsAddress)
                let bar = root.topBar.frame
                root.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
                root.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + (geometry.compactHeight - geometry.fullHeight) - TopBarCollapseDrag.threshold - 1))
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(root.isTopBarCollapsed && root.topBar.isHidden && root.sidebarContainer.sidebar.holdsAddress)
                #expect(!root.stripsInBar)
                for card in root.paneCards where card.showsHeader {
                    #expect(card.header.isDescendant(of: card) && !card.header.isInBar && !card.header.isHidden)
                }
                controller.layoutTrafficLights()
                #expect(!window.trafficLightsHidden)
                let start = NSPoint(x: 450, y: 10)
                root.beginCollapsedTopBarResize(at: start)
                root.resizeTopBar(to: NSPoint(x: start.x, y: start.y + TopBarCollapseDrag.threshold + gap))
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(!root.isTopBarCollapsed && root.showsTopBar && root.barHoldsAddress && !root.sidebarContainer.sidebar.holdsAddress)
                #expect(root.stripsInBar)
                for card in root.paneCards where card.showsHeader {
                    #expect(card.header.superview === root.topBar && card.header.isInBar && !card.header.isHidden)
                }
                controller.layoutTrafficLights()
                #expect(!window.trafficLightsHidden)
            }
        }
    }

    @Test func pullOutDraggingBackAboveThresholdSnapsToCompact() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let (controller, manager, _) = topBarWindow("pullout-back")
                defer { controller.window?.close(); manager.invalidate() }
                let root = controller.root
                let geometry = root.topBarGeometry
                let gap = geometry.fullHeight - geometry.compactHeight
                BrowserRootView.topBarCollapsed = true
                root.layoutSubtreeIfNeeded()
                let start = NSPoint(x: 450, y: 10)
                root.beginCollapsedTopBarResize(at: start)
                root.resizeTopBar(to: NSPoint(x: start.x, y: start.y + TopBarCollapseDrag.threshold + gap))
                root.layoutSubtreeIfNeeded()
                #expect(root.isRevealingCollapsedTopBar && root.barHoldsAddress)
                #expect(abs(root.topBar.frame.height - geometry.fullHeight) < 0.5)
                #expect(root.topBar.grip.targetSize == .full)
                // Moving back above the threshold after entry keeps the bar entered and pins its preview at Compact.
                root.resizeTopBar(to: NSPoint(x: start.x, y: start.y + TopBarCollapseDrag.threshold - 2))
                root.layoutSubtreeIfNeeded()
                #expect(root.isRevealingCollapsedTopBar && !root.topBar.isHidden && root.barHoldsAddress)
                #expect(!root.sidebarContainer.sidebar.holdsAddress)
                #expect(root.topBar.previewHeight == geometry.compactHeight)
                #expect(abs(root.topBar.frame.height - geometry.compactHeight) < 0.5)
                #expect(root.topBar.grip.isDragging && root.topBar.grip.targetSize == .compact)
                #expect(!root.topBar.grip.targetCollapsed && root.topBar.grip.targetLabel.stringValue == "Compact")
                #expect(BrowserRootView.topBarCollapsed && TopBarView.size == .full)
                root.endTopBarResize()
                root.layoutSubtreeIfNeeded()
                #expect(!BrowserRootView.topBarCollapsed && !root.isRevealingCollapsedTopBar && !root.isTopBarCollapsed)
                #expect(root.showsTopBar && root.barHoldsAddress && !root.sidebarContainer.sidebar.holdsAddress)
                #expect(root.topBar.previewHeight == nil && !root.topBar.grip.isDragging)
                #expect(TopBarView.size == .compact)
                #expect(abs(root.topBar.frame.height - geometry.compactHeight) < 0.5)
                #expect(BrowserRootView.addressBarPlace == .always)
            }
        }
    }

    @Test func pullingCollapsedBarBackToPressPointCancelsInEveryWindow() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let (a, managerA, _) = topBarWindow("pullout-cancel-a")
                let (b, managerB, _) = topBarWindow("pullout-cancel-b")
                defer { a.window?.close(); b.window?.close(); managerA.invalidate(); managerB.invalidate() }
                let rootA = a.root, rootB = b.root, geometry = rootA.topBarGeometry
                let gap = geometry.fullHeight - geometry.compactHeight
                let savedPlace = BrowserRootView.addressBarPlace
                let savedSize = TopBarView.size
                let savedSizeValue = UserDefaults.standard.string(forKey: TopBarView.sizeKey)
                #expect(savedPlace == .always && savedSize == .full)
                let bar = rootA.topBar.frame
                rootA.beginTopBarResize(at: NSPoint(x: bar.midX, y: bar.maxY))
                rootA.resizeTopBar(to: NSPoint(x: bar.midX, y: bar.maxY + (geometry.compactHeight - geometry.fullHeight) - TopBarCollapseDrag.threshold - 1))
                rootA.endTopBarResize()
                rootA.layoutSubtreeIfNeeded(); rootB.layoutSubtreeIfNeeded()
                #expect(rootA.isTopBarCollapsed && rootB.isTopBarCollapsed)
                let start = NSPoint(x: 450, y: 10)
                rootA.beginCollapsedTopBarResize(at: start)
                rootA.resizeTopBar(to: NSPoint(x: start.x, y: start.y + TopBarCollapseDrag.threshold + gap * 0.75))
                rootA.layoutSubtreeIfNeeded(); rootB.layoutSubtreeIfNeeded()
                #expect(rootA.isRevealingCollapsedTopBar && !rootA.topBar.isHidden)
                #expect(rootB.isTopBarCollapsed && rootB.topBar.isHidden)
                // Dragging back up to the original press point before releasing cancels the pull-out.
                rootA.resizeTopBar(to: start)
                rootA.layoutSubtreeIfNeeded(); rootB.layoutSubtreeIfNeeded()
                #expect(!rootA.isRevealingCollapsedTopBar && rootA.isTopBarCollapsed && rootA.topBar.isHidden)
                #expect(!rootA.barHoldsAddress && rootA.sidebarContainer.sidebar.holdsAddress)
                #expect(rootA.topBar.previewHeight == nil && !rootA.topBar.grip.isDragging)
                #expect(rootB.isTopBarCollapsed && rootB.topBar.isHidden)
                rootA.endTopBarResize()
                rootA.layoutSubtreeIfNeeded(); rootB.layoutSubtreeIfNeeded()
                #expect(BrowserRootView.topBarCollapsed && rootA.isTopBarCollapsed && rootB.isTopBarCollapsed)
                #expect(rootA.topBar.isHidden && rootB.topBar.isHidden)
                #expect(!rootA.barHoldsAddress && !rootB.barHoldsAddress)
                #expect(rootA.sidebarContainer.sidebar.holdsAddress && rootB.sidebarContainer.sidebar.holdsAddress)
                #expect(rootA.topBar.previewHeight == nil && !rootA.topBar.grip.isDragging)
                #expect(TopBarView.size == savedSize && UserDefaults.standard.string(forKey: TopBarView.sizeKey) == savedSizeValue)
                #expect(BrowserRootView.addressBarPlace == savedPlace && !rootA.autohidesBar)

                // The return to the press point can also arrive only on mouse-up.
                rootA.beginCollapsedTopBarResize(at: start)
                rootA.resizeTopBar(to: NSPoint(x: start.x, y: start.y + TopBarCollapseDrag.threshold))
                try #require(rootA.isRevealingCollapsedTopBar)
                rootA.endTopBarResize(at: start)
                #expect(rootA.isTopBarCollapsed && rootB.isTopBarCollapsed)
                #expect(rootA.topBar.isHidden && rootB.topBar.isHidden)
                #expect(TopBarView.size == savedSize && BrowserRootView.addressBarPlace == savedPlace)
            }
        }
    }

    @Test func collapsingShowsOneToastWithUndo() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let (a, managerA, _) = topBarWindow("toast-a")
                let (b, managerB, _) = topBarWindow("toast-b")
                defer {
                    Toast.hide(in: a)
                    Toast.hide(in: b)
                    a.window?.close()
                    b.window?.close()
                    managerA.invalidate()
                    managerB.invalidate()
                }
                #expect(toast(in: a) == nil && toast(in: b) == nil)
                #expect(Toast.owner(in: a) == nil && Toast.owner(in: b) == nil)
                var heard: [String] = []
                let listening = Announcement.debugPosted.observe { heard.append($0) }
                defer { listening.cancel() }

                collapseTopBar(of: a)
                a.root.layoutSubtreeIfNeeded()
                b.root.layoutSubtreeIfNeeded()
                #expect(BrowserRootView.topBarCollapsed && a.root.isTopBarCollapsed && b.root.isTopBarCollapsed)
                #expect(BrowserRootView.addressBarPlace == .always)
                #expect(UserDefaults.standard.string(forKey: "addressBarPlace") == "always")
                #expect(UserDefaults.standard.bool(forKey: "addressAbovePage"))
                #expect(TopBarView.size == .full)

                let shown = try #require(toast(in: a))
                #expect(toast(in: b) == nil)
                #expect(shown.label.stringValue == "Top bar hidden. Drag down from the top to bring it back.")
                #expect(shown.actionButton.title == "Undo")
                #expect(!shown.actionButton.isHidden && shown.secondaryButton.isHidden && shown.secondaryButton.onClick == nil)
                #expect(!shown.closeButton.isHidden)
                #expect(Toast.owner(in: a) === a)
                let words = "Top bar hidden. Drag down from the top to bring it back."
                #expect(heard.filter { $0 == words }.count == 1)

                a.placeAddress()
                let (c, managerC, _) = topBarWindow("toast-c")
                defer { Toast.hide(in: c); c.window?.close(); managerC.invalidate() }
                c.root.layoutSubtreeIfNeeded()
                #expect(c.root.isTopBarCollapsed && toast(in: c) == nil && Toast.owner(in: c) == nil)
                #expect(heard.filter { $0 == words }.count == 1)
            }
        }
    }

    @Test func undoRestoresThePreviousPlacement() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        let key = TopBarView.sizeKey, savedSize = UserDefaults.standard.object(forKey: key)
        defer {
            if let savedSize { UserDefaults.standard.set(savedSize, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        }
        TopBarView.size = .full
        let beforePlace = BrowserRootView.addressBarPlace
        let beforeCollapsed = BrowserRootView.topBarCollapsed
        defer {
            BrowserRootView.addressBarPlace = beforePlace
            BrowserRootView.topBarCollapsed = beforeCollapsed
        }
        let settingsWindow = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 960, height: 640),
                                      styleMask: [.borderless], backing: .buffered, defer: false)
        settingsWindow.isReleasedWhenClosed = false
        defer { settingsWindow.close() }
        let settings = SettingsView(pane: .appearance)
        settings.frame = NSRect(x: 0, y: 0, width: 960, height: 640)
        settingsWindow.contentView?.addSubview(settings)
        settings.layoutSubtreeIfNeeded()
        let bar = settings.debugAddressBarToggle, hide = settings.debugAddressHideToggle
        let defaults = UserDefaults.standard
        for place in [AddressBarPlace.always, .autohide] {
            BrowserRootView.addressBarPlace = place
            settings.layoutSubtreeIfNeeded()
            #expect(bar.isOn && hide.isOn == (place == .autohide))
            let syncedBefore = SyncPreferences.read(from: defaults, profiles: [])
            #expect(SyncPreferences.owner("addressBarPlace").carried && SyncPreferences.owner("addressAbovePage").carried)
            #expect(syncedBefore["addressBarPlace"] == .string(place.rawValue) && syncedBefore["addressAbovePage"] == .bool(true))
            do {
                let (controller, manager, _) = topBarWindow("undo-\(place.rawValue)")
                let (other, otherManager, _) = topBarWindow("undo-other-\(place.rawValue)")
                defer {
                    Toast.hide(in: controller)
                    Toast.hide(in: other)
                    controller.window?.close()
                    other.window?.close()
                    manager.invalidate()
                    otherManager.invalidate()
                }
                let root = controller.root, otherRoot = other.root
                otherRoot.layoutSubtreeIfNeeded()
                #expect(otherRoot.showsTopBar && otherRoot.barHoldsAddress)
                var heard: [String] = []
                let listening = Announcement.debugPosted.observe { heard.append($0) }
                defer { listening.cancel() }

                collapseTopBar(of: controller)
                root.layoutSubtreeIfNeeded()
                otherRoot.layoutSubtreeIfNeeded()
                #expect(otherRoot.isTopBarCollapsed && !otherRoot.showsTopBar && otherRoot.sidebarContainer.sidebar.holdsAddress)
                let shown = try #require(toast(in: controller))
                #expect(shown.secondaryButton.isHidden && shown.secondaryButton.onClick == nil)
                try await Task.sleep(for: .milliseconds(600))
                if place == .always {
                    let access = InteractiveView.debugKeyboardAccess
                    InteractiveView.debugKeyboardAccess = true
                    defer { InteractiveView.debugKeyboardAccess = access }
                    let window = try #require(controller.window)
                    try #require(shown.actionButton.canBecomeKeyView && window.makeFirstResponder(shown.actionButton))
                    let space = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                                                            context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
                    shown.actionButton.keyDown(with: space)
                } else {
                    #expect(shown.actionButton.accessibilityPerformPress())
                }
                root.layoutSubtreeIfNeeded()
                otherRoot.layoutSubtreeIfNeeded()
                settings.layoutSubtreeIfNeeded()

                #expect(!BrowserRootView.topBarCollapsed && !root.isTopBarCollapsed && !otherRoot.isTopBarCollapsed)
                #expect(root.showsTopBar && root.barHoldsAddress && !root.sidebarContainer.sidebar.holdsAddress)
                #expect(otherRoot.showsTopBar && otherRoot.barHoldsAddress && !otherRoot.sidebarContainer.sidebar.holdsAddress)
                #expect(root.autohidesBar == (place == .autohide))
                #expect(otherRoot.autohidesBar == (place == .autohide))
                #expect(BrowserRootView.addressBarPlace == place)
                #expect(defaults.string(forKey: "addressBarPlace") == place.rawValue)
                #expect(defaults.bool(forKey: "addressAbovePage"))
                let syncedAfter = SyncPreferences.read(from: defaults, profiles: [])
                #expect(syncedAfter["addressBarPlace"] == syncedBefore["addressBarPlace"])
                #expect(syncedAfter["addressAbovePage"] == syncedBefore["addressAbovePage"])
                #expect(bar.isOn && hide.isOn == (place == .autohide))
                #expect(Toast.owner(in: controller) == nil && toast(in: controller) == nil)
                #expect(heard.contains("Top bar restored"))
            }
        }
    }

    @Test func restoringTheBarFromAnotherWindowDismissesUndo() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        try withAddressPlace(.autohide) {
            try withTopBarSize(.compact) {
                let (a, managerA, _) = topBarWindow("toast-restore-a")
                let (b, managerB, _) = topBarWindow("toast-restore-b")
                defer { a.window?.close(); b.window?.close(); managerA.invalidate(); managerB.invalidate() }
                collapseTopBar(of: a)
                try #require(toast(in: a) != nil)
                b.restoreTopBar(nil)
                #expect(toast(in: a) == nil && !BrowserRootView.topBarCollapsed)
                #expect(a.root.barOnScreen && b.root.barOnScreen)
                collapseTopBar(of: a)
                try #require(toast(in: a) != nil)
                let button = try #require(b.root.accessibilityChildren()?.compactMap { $0 as? TopBarPeekElement }.first)
                #expect(button.accessibilityPerformPress())
                #expect(toast(in: a) == nil && !BrowserRootView.topBarCollapsed)
                #expect(a.root.barOnScreen && b.root.barOnScreen)
                #expect(TopBarView.size == .compact && BrowserRootView.addressBarPlace == .autohide)
            }
        }
    }

    @Test func dismissingTheToastLeavesCollapseAndStoredPlacement() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let (controller, manager, _) = topBarWindow("dismiss-toast")
                defer { Toast.hide(in: controller); controller.window?.close(); manager.invalidate() }
                let root = controller.root
                collapseTopBar(of: controller)
                let shown = try #require(toast(in: controller))
                #expect(shown.secondaryButton.isHidden && shown.secondaryButton.onClick == nil)
                shown.closeButton.onClick?(NSEvent())
                root.layoutSubtreeIfNeeded()

                #expect(BrowserRootView.topBarCollapsed && root.isTopBarCollapsed && !root.showsTopBar)
                #expect(BrowserRootView.addressBarPlace == .always)
                #expect(UserDefaults.standard.string(forKey: "addressBarPlace") == "always")
                #expect(UserDefaults.standard.bool(forKey: "addressAbovePage"))
                #expect(root.sidebarContainer.sidebar.holdsAddress)
                #expect(toast(in: controller) == nil)
                // The transient collapse is still recoverable through the top-edge peek.
                root.updateTopBarPeek(at: topBarPeekPoint(root))
                #expect(!root.topBarPeek.isHidden)
            }
        }
    }

    @Test func topBarPeekGeometryIsCenteredBelowTheTopEdge() {
        #expect(TopBarPeek.topInset >= 4 && TopBarPeek.topInset <= 6)
        let bounds = NSRect(x: 0, y: 0, width: 900, height: 600)
        let bar = NSRect(x: 240, y: 0, width: 660, height: 44)
        let frame = TopBarPeek.frame(in: bounds, bar: bar)
        #expect(frame.width == TopBarPeek.hitWidth && frame.width <= 44)
        #expect(frame.height <= 14)
        #expect(frame.minY == bounds.minY + TopBarPeek.topInset)
        #expect(abs(frame.midX - bar.midX) < 0.5)
        #expect(frame.maxX < bounds.maxX - 10)
        let hover = TopBarPeek.hoverFrame(in: bounds, bar: bar)
        #expect(hover.minY == bounds.minY)
        #expect(hover.width <= TopBarPeek.hoverWidth && hover.width < bounds.width / 4)
        #expect(hover.contains(NSPoint(x: frame.midX, y: bounds.minY + 1)))
        #expect(hover.contains(NSPoint(x: frame.midX, y: frame.midY)))
        #expect(!hover.contains(NSPoint(x: frame.midX, y: frame.maxY + 10)))
        #expect(!hover.contains(NSPoint(x: frame.minX - 32, y: frame.midY)))
        let narrow = TopBarPeek.frame(in: NSRect(x: 0, y: 0, width: 100, height: 100),
                                      bar: NSRect(x: -50, y: 0, width: 200, height: 44))
        #expect(narrow.minX >= 0 && narrow.maxX <= 100)
        let view: InteractiveView = TopBarPeekView(frame: NSRect(x: 0, y: 0, width: TopBarPeek.hitWidth, height: TopBarPeek.hitHeight))
        #expect(view.isFlipped && !view.mouseDownCanMoveWindow)
    }

    @Test func topBarPeekIsOfferedOnlyForCollapsedInUseWindows() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let collapsed = BrowserRootView.topBarCollapsed
        defer { BrowserRootView.topBarCollapsed = collapsed }
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let (controller, manager, tab) = topBarWindow("peek-gate")
                defer { controller.window?.close(); manager.invalidate() }
                let root = controller.root
                let point = topBarPeekPoint(root)
                #expect(!root.canShowTopBarPeek)
                root.updateTopBarPeek(at: point)
                #expect(root.topBarPeek.isHidden)

                BrowserRootView.topBarCollapsed = true
                root.layoutSubtreeIfNeeded()
                #expect(root.canShowTopBarPeek)
                root.updateTopBarPeek(at: point)
                #expect(!root.topBarPeek.isHidden)

                root.debugFullScreen = true
                controller.placeAddress()
                root.layoutSubtreeIfNeeded()
                #expect(!root.canShowTopBarPeek && root.topBarPeek.isHidden)
                root.updateTopBarPeek(at: point)
                #expect(root.topBarPeek.isHidden)
                root.debugFullScreen = nil
                controller.placeAddress()
                root.layoutSubtreeIfNeeded()
                #expect(root.canShowTopBarPeek)

                controller.debugWholeScreen(tab)
                root.layoutSubtreeIfNeeded()
                #expect(!root.canShowTopBarPeek && root.topBarPeek.isHidden)
                root.updateTopBarPeek(at: point)
                #expect(root.topBarPeek.isHidden)
                controller.debugWholeScreen(nil)
                root.layoutSubtreeIfNeeded()
                #expect(root.canShowTopBarPeek)

                BrowserRootView.addressBarPlace = .off
                root.layoutSubtreeIfNeeded()
                #expect(!root.canShowTopBarPeek)
                root.updateTopBarPeek(at: point)
                #expect(root.topBarPeek.isHidden)

                BrowserRootView.addressBarPlace = .autohide
                BrowserRootView.topBarCollapsed = true
                root.layoutSubtreeIfNeeded()
                #expect(root.canShowTopBarPeek)
                root.updateTopBarPeek(at: point)
                #expect(!root.topBarPeek.isHidden)
            }
        }
    }

    @Test func topBarPeekIsOnlySmallCenteredOverlay() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let collapsed = BrowserRootView.topBarCollapsed
        defer { BrowserRootView.topBarCollapsed = collapsed }
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                for borderless in [false, true] {
                    withBorderless(borderless) {
                        for onRight in [false, true] {
                            let (controller, manager, _) = topBarWindow("peek-overlay-\(onRight)-\(borderless)")
                            defer { controller.window?.close(); manager.invalidate() }
                            let root = controller.root
                            root.setSidebarVisible(true, animated: false)
                            root.setSidebarOnRight(onRight, animated: false)
                            BrowserRootView.topBarCollapsed = true
                            root.layoutSubtreeIfNeeded()
                            let page = root.cardFrame, barFrame = root.topBar.frame
                            let frame = topBarPeekFrame(root)
                            let hover = TopBarPeek.hoverFrame(in: root.bounds, bar: root.topBarFrame)
                            #expect(frame.width <= TopBarPeek.hitWidth && frame.height <= TopBarPeek.hitHeight)
                            #expect(frame.minY >= 4 && frame.minY <= 6)
                            #expect(abs(frame.midX - root.topBarFrame.midX) < 0.5)
                            #expect(frame.maxX < root.bounds.maxX - 20)
                            #expect(hover.width <= TopBarPeek.hoverWidth && hover.width < root.bounds.width / 4)
                            #expect(root.topBarPeek.isHidden)
                            root.updateTopBarPeek(at: NSPoint(x: frame.midX, y: 2))
                            #expect(!root.topBarPeek.isHidden)
                            root.layoutSubtreeIfNeeded()
                            #expect(root.cardFrame == page && root.topBar.frame == barFrame)
                            #expect(!root.showsTopBar && root.topBar.isHidden && root.topBar.previewHeight == nil)
                            #expect(root.sidebarContainer.sidebar.holdsAddress && !root.barHoldsAddress)
                            // Root points are flipped content coordinates; hitTest expects superview (`NSThemeFrame`) terms.
                            #expect(topBarPeekHit(root, at: NSPoint(x: frame.midX, y: frame.midY)) === root.topBarPeek)
                            #expect(topBarPeekHit(root, at: NSPoint(x: frame.midX, y: 1)) !== root.topBarPeek)
                            #expect(topBarPeekHit(root, at: NSPoint(x: frame.minX - 10, y: frame.midY)) !== root.topBarPeek)
                        }
                    }
                }
            }
        }
    }

    @Test func topBarPeekRetractsWhenThePointerLeaves() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let collapsed = BrowserRootView.topBarCollapsed
        defer { BrowserRootView.topBarCollapsed = collapsed }
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let (controller, manager, _) = topBarWindow("peek-leave")
                defer { controller.window?.close(); manager.invalidate() }
                let root = controller.root
                BrowserRootView.topBarCollapsed = true
                root.layoutSubtreeIfNeeded()
                let frame = topBarPeekFrame(root), point = topBarPeekPoint(root)
                root.updateTopBarPeek(at: point)
                #expect(!root.topBarPeek.isHidden)
                root.updateTopBarPeek(at: NSPoint(x: frame.midX, y: frame.maxY + 10))
                #expect(root.topBarPeek.isHidden)
                root.updateTopBarPeek(at: point)
                #expect(!root.topBarPeek.isHidden)
                root.updateTopBarPeek(at: nil)
                #expect(root.topBarPeek.isHidden)
                root.updateTopBarPeek(at: point)
                root.hideTopBarPeek()
                #expect(root.topBarPeek.isHidden)
                root.updateTopBarPeek(at: point)
                controller.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: controller.window))
                #expect(root.topBarPeek.isHidden)
            }
        }
    }

    @Test func topBarPeekIsShownInEveryCollapsedWindow() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let collapsed = BrowserRootView.topBarCollapsed
        defer { BrowserRootView.topBarCollapsed = collapsed }
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let (a, managerA, _) = topBarWindow("peek-a")
                let (b, managerB, _) = topBarWindow("peek-b")
                defer { a.window?.close(); b.window?.close(); managerA.invalidate(); managerB.invalidate() }
                BrowserRootView.topBarCollapsed = true
                a.root.layoutSubtreeIfNeeded(); b.root.layoutSubtreeIfNeeded()
                #expect(a.root.canShowTopBarPeek && b.root.canShowTopBarPeek)
                a.root.updateTopBarPeek(at: topBarPeekPoint(a.root))
                #expect(!a.root.topBarPeek.isHidden && b.root.topBarPeek.isHidden)
                b.root.updateTopBarPeek(at: topBarPeekPoint(b.root))
                #expect(!b.root.topBarPeek.isHidden)
                BrowserRootView.topBarCollapsed = false
                a.root.layoutSubtreeIfNeeded(); b.root.layoutSubtreeIfNeeded()
                #expect(a.root.topBarPeek.isHidden && b.root.topBarPeek.isHidden)
                #expect(!a.root.canShowTopBarPeek && !b.root.canShowTopBarPeek)
            }
        }
    }

    @Test func topBarPeekPullsTheCollapsedBarBackOut() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let collapse = BrowserRootView.topBarCollapsed
        defer { BrowserRootView.topBarCollapsed = collapse }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let (controller, manager, _) = topBarWindow("peek-pull")
                let window = controller.browserWindow
                window.alphaValue = 0
                window.orderFrontRegardless()
                defer { window.orderOut(nil); window.close(); manager.invalidate() }
                let root = controller.root
                for place in [AddressBarPlace.always, .autohide] {
                    BrowserRootView.addressBarPlace = place
                    root.layoutSubtreeIfNeeded()
                    BrowserRootView.topBarCollapsed = true
                    root.layoutSubtreeIfNeeded()
                    #expect(root.isTopBarCollapsed)
                    let frame = topBarPeekFrame(root)
                    root.updateTopBarPeek(at: NSPoint(x: frame.midX, y: 2))
                    #expect(!root.topBarPeek.isHidden)
                    @MainActor func at(_ y: CGFloat) -> NSPoint {
                        root.convert(NSPoint(x: frame.midX, y: y), to: nil)
                    }
                    @MainActor func event(_ type: NSEvent.EventType, _ y: CGFloat) throws -> NSEvent {
                        try #require(NSEvent.mouseEvent(
                            with: type, location: at(y), modifierFlags: [],
                            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                            context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
                    }
                    let down = try event(.leftMouseDown, frame.midY)
                    #expect(window.debugTitlebarTarget(at: down.locationInWindow) === root.topBarPeek)
                    window.sendEvent(down)
                    #expect(root.topBarPeek.isHidden)
                    window.sendEvent(try event(.leftMouseDragged, frame.midY + TopBarCollapseDrag.threshold + 1))
                    root.layoutSubtreeIfNeeded()
                    #expect(root.isRevealingCollapsedTopBar)
                    // A reversal reaching the press point only at mouse-up cancels the pull.
                    let saved = TopBarView.size
                    window.sendEvent(try event(.leftMouseUp, frame.midY))
                    #expect(root.isTopBarCollapsed && !root.isRevealingCollapsedTopBar)
                    #expect(TopBarView.size == saved && BrowserRootView.addressBarPlace == place)
                    root.updateTopBarPeek(at: NSPoint(x: frame.midX, y: 2))
                    window.sendEvent(try event(.leftMouseDown, frame.midY))
                    window.sendEvent(try event(.leftMouseDragged, frame.midY + TopBarCollapseDrag.threshold + 1))
                    window.sendEvent(try event(.leftMouseUp, frame.midY + TopBarCollapseDrag.threshold + 1))
                    root.layoutSubtreeIfNeeded()
                    #expect(!BrowserRootView.topBarCollapsed && !root.isTopBarCollapsed)
                    #expect(root.showsTopBar && root.barHoldsAddress && !root.sidebarContainer.sidebar.holdsAddress)
                    #expect(root.autohidesBar == (place == .autohide))
                    #expect(root.topBarPeek.isHidden)
                }
            }
        }
    }

    @Test func topBarPeekInSplitViewPullsBackThePanesStrips() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let collapse = BrowserRootView.topBarCollapsed
        defer { BrowserRootView.topBarCollapsed = collapse }
        let savedSize = TopBarView.size
        defer { TopBarView.size = savedSize } // pull-out may settle Compact and write TopBarSize
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let space = Library.shared.spaces[0].id
                let manager = TabManager(spaceID: space)
                defer { manager.invalidate() }
                let tabs = (0..<2).map {
                    Tab(url: URL(string: "https://example.com/split-peek/\($0)")!, title: "\($0)", spaceID: space)
                }
                manager.adopt(tabs, in: space)
                manager.makeSplit(tabs[0], with: tabs[1])
                manager.select(tabs[0])
                let controller = BrowserWindowController(
                    tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
                defer { controller.window?.close() }
                let root = controller.root
                root.setSidebarVisible(true, animated: false)
                controller.placeAddress()
                root.layoutSubtreeIfNeeded()
                BrowserRootView.topBarCollapsed = true
                root.layoutSubtreeIfNeeded()
                #expect(root.isTopBarCollapsed && root.topBar.isHidden)
                #expect(root.tiles != nil && !root.barHoldsAddress)
                let frame = topBarPeekFrame(root)
                root.updateTopBarPeek(at: NSPoint(x: frame.midX, y: 2))
                #expect(!root.topBarPeek.isHidden)
                let start = root.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
                root.topBarPeek.onBegin?(start)
                let dragged = root.convert(
                    NSPoint(x: frame.midX, y: frame.midY + TopBarCollapseDrag.threshold + 1), to: nil)
                root.topBarPeek.onDrag?(dragged)
                root.topBarPeek.onEnd?(dragged)
                root.layoutSubtreeIfNeeded()
                #expect(!root.isTopBarCollapsed && root.showsTopBar && root.barHoldsAddress
                    && !root.sidebarContainer.sidebar.holdsAddress)
                #expect(root.stripsInBar)
                for card in root.paneCards where card.showsHeader {
                    #expect(card.header.superview === root.topBar && card.header.isInBar && !card.header.isHidden)
                }
                #expect(root.topBarPeek.isHidden)
            }
        }
    }

    @Test func topBarPeekStaysClearOfTrafficLights() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let collapse = BrowserRootView.topBarCollapsed
        defer { BrowserRootView.topBarCollapsed = collapse }
        try withAddressPlace(.always) {
            try withTopBarSize(.full) {
                let (controller, manager, _) = topBarWindow("peek-lights")
                defer { controller.window?.close(); manager.invalidate() }
                let root = controller.root, window = controller.browserWindow
                root.setSidebarVisible(true, animated: false)
                BrowserRootView.topBarCollapsed = true
                root.layoutSubtreeIfNeeded()
                controller.layoutTrafficLights()
                #expect(!window.trafficLightsHidden)
                let peek = root.topBarPeek.convert(root.topBarPeek.bounds, to: nil)
                for type in [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton] {
                    let button = try #require(window.standardWindowButton(type))
                    #expect(!button.isHidden)
                    let frame = button.convert(button.bounds, to: nil)
                    #expect(!peek.intersects(frame))
                }
                root.updateTopBarPeek(at: topBarPeekPoint(root))
                #expect(!root.topBarPeek.isHidden)
                controller.layoutTrafficLights()
                #expect(!window.trafficLightsHidden)
            }
        }
    }

    /// VoiceOver's press on the collapsed bar's peek brings the saved bar back without a drag, in Always and in
    /// Autohide (after a scroll put the bar away), keeping the chosen size and placement.
    @Test func topBarPeekAccessibilityPressRestoresTheBar() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let collapse = BrowserRootView.topBarCollapsed
        defer { BrowserRootView.topBarCollapsed = collapse }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        let label = String(localized: "Show top bar", comment: "Accessibility label and tooltip for the top-edge grip that pulls a collapsed top bar back down.")
        for place in [AddressBarPlace.always, .autohide] {
            for size in [TopBarSize.full, .compact] {
                try withAddressPlace(place) {
                    try withTopBarSize(size) {
                        let (controller, manager, tab) = topBarWindow("peek-press-\(place.rawValue)-\(size.rawValue)")
                        defer { controller.window?.close(); manager.invalidate() }
                        let root = controller.root
                        if place == .autohide {
                            controller.debugPointerInWindow = NSPoint(x: 450, y: 300)
                            defer { controller.debugPointerInWindow = nil }
                            controller.pageScrolled(to: 100, trusted: false, editing: false, tab: tab)
                            controller.pageScrolled(to: 500, by: 400, trusted: true, editing: false, tab: tab)
                            root.layoutSubtreeIfNeeded()
                            #expect(root.barPutAway && !root.barOnScreen)
                        }
                        BrowserRootView.topBarCollapsed = true
                        root.layoutSubtreeIfNeeded()
                        #expect(root.isTopBarCollapsed && root.topBar.isHidden && root.topBarPeek.isHidden)
                        let peek = root.topBarPeek
                        #expect(peek.isAccessibilityElement() && peek.accessibilityRole() == .button)
                        #expect(peek.accessibilityLabel() == label && peek.accessibilityHelp() == label)
                        #expect(peek.accessibilityPerformPress())
                        root.layoutSubtreeIfNeeded()
                        #expect(!BrowserRootView.topBarCollapsed && !root.isTopBarCollapsed)
                        #expect(root.showsTopBar && root.barOnScreen && root.barOffset == 0)
                        #expect(BrowserRootView.addressBarPlace == place && root.autohidesBar == (place == .autohide))
                        #expect(TopBarView.size == size)
                        #expect(abs(root.topBar.frame.height - root.topBarGeometry.height(for: size)) < 0.5)
                        #expect(root.topBarPeek.isHidden)
                        // Restored as normal Autohide or Always, not latched by the press.
                        root.setBarPutAway(true, animated: false)
                        root.layoutSubtreeIfNeeded()
                        #expect(root.barPutAway == (place == .autohide))
                        if place == .autohide {
                            #expect(!root.barOnScreen)
                            root.setBarPutAway(false, animated: false)
                            root.layoutSubtreeIfNeeded()
                            #expect(root.barOnScreen)
                        }
                    }
                }
            }
        }
    }

    /// A collapsed bar's peek is reachable without hovering: VoiceOver gets its Show top bar button while the visual
    /// peek is hidden, and View › Show Top Bar restores the saved bar in Always and in Autohide.
    @Test func topBarPeekIsReachableWithoutHovering() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let collapse = BrowserRootView.topBarCollapsed
        defer { BrowserRootView.topBarCollapsed = collapse }
        let reduce = Tokens.Motion.debugReduceMotion
        defer { Tokens.Motion.debugReduceMotion = reduce }
        Tokens.Motion.debugReduceMotion = true
        let main = MainMenu.build()
        func find(_ menu: NSMenu) -> NSMenuItem? {
            for item in menu.items {
                if item.action == #selector(BrowserWindowController.restoreTopBar(_:)) { return item }
                if let sub = item.submenu, let found = find(sub) { return found }
            }
            return nil
        }
        let item = try #require(find(main))
        #expect(item.title == "Show Top Bar")
        #expect(item.action == #selector(BrowserWindowController.restoreTopBar(_:)))
        for place in [AddressBarPlace.always, .autohide] {
            try withAddressPlace(place) {
                try withTopBarSize(.compact) {
                    let (controller, manager, _) = topBarWindow("peek-route-\(place.rawValue)")
                    defer { controller.window?.close(); manager.invalidate() }
                    let root = controller.root
                    // Both presets clear the same chrome. Restoring by height would save Full.
                    let content = try #require(controller.window?.contentView)
                    content.additionalSafeAreaInsets = NSEdgeInsets(top: 52, left: 0, bottom: 0, right: 0)
                    content.layoutSubtreeIfNeeded()
                    try #require(root.topBarGeometry.compactHeight == root.topBarGeometry.fullHeight)
                    #expect(!controller.validateMenuItem(item))
                    #expect(!(root.accessibilityChildren() ?? []).contains { $0 is TopBarPeekElement })
                    BrowserRootView.topBarCollapsed = true
                    root.layoutSubtreeIfNeeded()
                    #expect(root.topBarPeek.isHidden)
                    #expect(controller.validateMenuItem(item))
                    let element = try #require((root.accessibilityChildren() ?? []).compactMap { $0 as? TopBarPeekElement }.first)
                    let label = TopBarPeek.label
                    #expect(element.accessibilityRole() == .button)
                    #expect(element.accessibilityLabel() == label && element.accessibilityHelp() == label)
                    #expect(element.accessibilityFrame().width > 0 && element.accessibilityFrame().height > 0)
                    #expect(element.accessibilityPerformPress())
                    root.layoutSubtreeIfNeeded()
                    #expect(!BrowserRootView.topBarCollapsed && root.showsTopBar && root.barOnScreen)
                    #expect(TopBarView.size == .compact)
                    #expect(UserDefaults.standard.string(forKey: TopBarView.sizeKey) == TopBarSize.compact.rawValue)
                    #expect(BrowserRootView.addressBarPlace == place && root.autohidesBar == (place == .autohide))
                    // The menu command is the keyboard and menu route to the same restore.
                    BrowserRootView.topBarCollapsed = true
                    root.layoutSubtreeIfNeeded()
                    #expect(controller.validateMenuItem(item))
                    let action = try #require(item.action)
                    _ = controller.perform(action, with: item)
                    root.layoutSubtreeIfNeeded()
                    #expect(!BrowserRootView.topBarCollapsed && root.showsTopBar && root.barOnScreen)
                    #expect(TopBarView.size == .compact)
                    #expect(UserDefaults.standard.string(forKey: TopBarView.sizeKey) == TopBarSize.compact.rawValue)
                    #expect(BrowserRootView.addressBarPlace == place && root.autohidesBar == (place == .autohide))
                }
            }
        }
    }

    @Test func buttonsThenTheAddressToThePagesEdge() {
        let frames = TopBarView.frames(width: 1000, buttons: 3, trafficLightsWidth: 0, trailingInset: inset)
        #expect(frames.buttons.count == 3)
        #expect(frames.buttons[0].minX == Tokens.Sidebar.edge)
        #expect(frames.buttons[1].minX == frames.buttons[0].maxX && frames.buttons[2].minX == frames.buttons[1].maxX)
        #expect(frames.address.minX > frames.buttons[2].maxX)
        #expect(frames.address.maxX == 1000 - inset)
    }

    @Test func withTheLightsTheButtonsStartAfterThem() {
        let lights: CGFloat = 52
        let frames = TopBarView.frames(width: 1000, buttons: 3, trafficLightsWidth: lights, trailingInset: 6)
        #expect(frames.buttons[0].minX > Tokens.Sidebar.lightsX + lights)
        // Same room as the sidebar's toggle after them: under a full gap away.
        #expect(frames.buttons[0].minX < Tokens.Sidebar.lightsX + lights + Tokens.Sidebar.lightsGap)
    }

    @Test func withTheSidebarHiddenItsToggleComesFirstAfterTheLights() throws {
        let lights: CGFloat = 52
        let frames = TopBarView.frames(width: 1000, buttons: 3, sidebarButton: true, trafficLightsWidth: lights, trailingInset: 6)
        let toggle = try #require(frames.sidebarButton)
        // Spaced from the lights exactly as the sidebar's own toggle is in its top row.
        let ink = Tokens.Symbol.inkSize("sidebar.left", size: Tokens.Sidebar.glyph).width
        let b = Tokens.Sidebar.button
        #expect(toggle.minX == round(Tokens.Sidebar.lightsX + lights + Tokens.Sidebar.lightsGap - (b - ink) / 2))
        #expect(toggle.midY == Tokens.Sidebar.lightsCenter && toggle.width == b && toggle.height == b)
        #expect(frames.buttons[0].minX == toggle.maxX)
        // Without the lights (full screen), it starts the row.
        let fullScreen = TopBarView.frames(width: 1000, buttons: 3, sidebarButton: true, trafficLightsWidth: 0, leadingInset: inset, trailingInset: inset)
        #expect(fullScreen.sidebarButton?.minX == inset)
        // With the sidebar shown, the sidebar keeps its own: none here.
        #expect(TopBarView.frames(width: 1000, buttons: 3, trafficLightsWidth: 0, trailingInset: 6).sidebarButton == nil)
    }

    @Test func theSidebarsToggleIsInTheBarOnlyWhileTheSidebarIsHidden() {
        let topBar = TopBarView()
        #expect(topBar.sidebarButton.superview === topBar && topBar.sidebarButton.isHidden)
        topBar.showsSidebarButton = true
        #expect(!topBar.sidebarButton.isHidden)
        topBar.showsSidebarButton = false
        #expect(topBar.sidebarButton.isHidden)
    }

    @Test func theControlsRunFromThePagesLeftEdgeToItsRight() {
        let shown = BrowserRootView.topBarFrame(in: window, sidebarVisible: true, sidebarWidth: 240)
        // Framed: the back button's edge on the page's left edge, the address's end on its right.
        let framed = BrowserRootView.pageArea(in: window, sidebarVisible: true, sidebarWidth: 240, edgeToEdge: false, borderless: false, topBar: true)
        var ends = TopBarView.insets(bar: shown, page: framed, window: window)
        var frames = TopBarView.frames(width: shown.width, buttons: 3, trafficLightsWidth: 0, leadingInset: ends.leading, trailingInset: ends.trailing)
        #expect(shown.minX + frames.buttons[0].minX == framed.minX)
        #expect(shown.minX + frames.address.maxX == framed.maxX)
        // The bar as the top of the page's card: the address ends an inset before the card's right edge, never on it.
        ends = TopBarView.insets(bar: shown, page: framed, window: window, onCard: true)
        frames = TopBarView.frames(width: shown.width, buttons: 3, trafficLightsWidth: 0, leadingInset: ends.leading, trailingInset: ends.trailing)
        #expect(shown.minX + frames.buttons[0].minX == framed.minX)
        #expect(shown.minX + frames.address.maxX == framed.maxX - Tokens.Sidebar.edge)
        // Borderless, the page meets the window: the same inset in from both of its edges, clear of the window's.
        let borderless = BrowserRootView.pageArea(in: window, sidebarVisible: true, sidebarWidth: 240, edgeToEdge: false, borderless: true, topBar: true)
        ends = TopBarView.insets(bar: shown, page: borderless, window: window)
        frames = TopBarView.frames(width: shown.width, buttons: 3, trafficLightsWidth: 0, leadingInset: ends.leading, trailingInset: ends.trailing)
        let lead = shown.minX + frames.buttons[0].minX - borderless.minX, trail = borderless.maxX - (shown.minX + frames.address.maxX)
        #expect(lead == trail && lead == Tokens.Sidebar.edge)
        // The sidebar hidden, framed: the same rule with the page a frame's inset in on both sides.
        let hiddenBar = BrowserRootView.topBarFrame(in: window, sidebarVisible: false, sidebarWidth: 240)
        let hidden = BrowserRootView.pageArea(in: window, sidebarVisible: false, sidebarWidth: 240, edgeToEdge: false, borderless: false, topBar: true)
        ends = TopBarView.insets(bar: hiddenBar, page: hidden, window: window)
        #expect(ends.leading == hidden.minX && hiddenBar.maxX - ends.trailing == hidden.maxX)
        ends = TopBarView.insets(bar: hiddenBar, page: hidden, window: window, onCard: true)
        #expect(hiddenBar.maxX - ends.trailing == hidden.maxX - Tokens.Sidebar.edge)
        // Borderless, on the card or not, it's the same inset from the window's edge.
        #expect(TopBarView.insets(bar: shown, page: borderless, window: window, onCard: true).trailing == Tokens.Sidebar.edge)
    }

    /// Where a control gliding to its place (`Motion.glide`) is shown starting from, in its superview's terms; its
    /// own frame when it isn't gliding.
    private func glideStart(_ view: NSView) -> NSRect {
        var start = view.frame
        if let move = view.layer?.animation(forKey: "glide") as? CABasicAnimation, let from = (move.fromValue as? NSValue)?.caTransform3DValue {
            start.origin.x += from.m41
            start.origin.y += from.m42
        }
        if let grow = view.layer?.animation(forKey: "glideSize") as? CABasicAnimation, let from = grow.fromValue as? NSValue {
            start.size = from.sizeValue
        }
        return start
    }

    @Test func heldOverBothPlacesTheRowIsWhereTheBarWillBe() {
        // Full screen, framed: the sidebar comes back and the frame with it, so the bar moves the inset down. While
        // it's held over both places its row is already at the lower one: the controls glide down with the page,
        // and nothing drops when the bar takes its own frame at the end.
        let parent = NSView(frame: window)
        parent.wantsLayer = true
        let topBar = TopBarView(frame: NSRect(x: 0, y: 0, width: 1280, height: bar))
        parent.addSubview(topBar)
        let buttons = (0..<3).map { _ in NSView() }, address = NSView()
        (buttons + [address]).forEach { $0.wantsLayer = true }
        topBar.hold(buttons: buttons, address: address)
        topBar.layoutSubtreeIfNeeded()
        let before = topBar.controlPositions
        topBar.frame = NSRect(x: 0, y: 0, width: 1280, height: bar + inset)
        topBar.rowTop = inset
        topBar.slideControls(from: before, curve: Tokens.Motion.edgeSlide)
        // In their new places at once, the inset lower, and shown starting from where they were.
        let held = buttons[0].frame.minY
        #expect(held == before[ObjectIdentifier(buttons[0])]!.minY + inset)
        if !Tokens.Motion.reduceMotion {
            for view in buttons + [address] { #expect(glideStart(view) == before[ObjectIdentifier(view)]) }
        }
        // The bar in its own frame, the inset down: the same place in the window.
        topBar.frame = NSRect(x: 0, y: inset, width: 1280, height: bar)
        topBar.rowTop = 0
        topBar.layoutSubtreeIfNeeded()
        #expect(topBar.frame.minY + buttons[0].frame.minY == held)
    }

    @Test func theHeldToggleStaysWhereTheSidebarsLands() {
        // Full screen, framed: the sidebar comes back and the bar's row moves down with the frame. The toggle held
        // for the sidebar's own keeps to where that one lands in the window, not to the row.
        let topBar = TopBarView(frame: NSRect(x: 0, y: 0, width: 1280, height: bar + inset))
        topBar.rowTop = inset
        topBar.heldSidebarButtonOrigin = NSPoint(x: 6, y: 9)
        topBar.layoutSubtreeIfNeeded()
        #expect(!topBar.sidebarButton.isHidden && topBar.sidebarButton.frame.origin == NSPoint(x: 6, y: 9))
        // The bar in its own frame, the inset down: the same place in the window.
        topBar.frame = NSRect(x: 240, y: inset, width: 1040, height: bar)
        topBar.rowTop = 0
        topBar.layoutSubtreeIfNeeded()
        #expect(topBar.sidebarButton.frame.offsetBy(dx: 240, dy: inset).origin == NSPoint(x: 6, y: 9))
        topBar.heldSidebarButtonOrigin = nil
        #expect(topBar.sidebarButton.isHidden)
    }

    @Test func asTheSidebarGoesTheControlsStartWhereTheyWere() {
        // The sidebar hides: the bar holds still over the whole width, and its controls start from where they were.
        let parent = NSView(frame: window)
        parent.wantsLayer = true
        let topBar = TopBarView(frame: NSRect(x: 240, y: 0, width: 1040, height: bar))
        parent.addSubview(topBar)
        let buttons = (0..<3).map { _ in NSView() }, address = NSView()
        (buttons + [address]).forEach { $0.wantsLayer = true }
        topBar.hold(buttons: buttons, address: address)
        topBar.layoutSubtreeIfNeeded()
        let before = topBar.controlPositions
        #expect(before[ObjectIdentifier(buttons[0])]?.minX == 240 + Tokens.Sidebar.edge)
        topBar.frame = NSRect(x: 0, y: 0, width: 1280, height: bar)
        topBar.trafficLightsWidth = 52
        topBar.showsSidebarButton = true
        topBar.slideControls(from: before, curve: Tokens.Motion.edgeSlide)
        // Each is in its new place at once, so layout and clicks see the truth, and is shown gliding there from
        // where it was: the address from its old width too.
        let frames = TopBarView.frames(width: 1280, buttons: 3, sidebarButton: true, trafficLightsWidth: 52, trailingInset: Tokens.Sidebar.edge)
        #expect(buttons.map(\.frame) == frames.buttons && address.frame == frames.address)
        if !Tokens.Motion.reduceMotion {
            for view in buttons + [address] {
                #expect(glideStart(view).offsetBy(dx: topBar.frame.minX, dy: 0) == before[ObjectIdentifier(view)])
            }
        }
        // The toggle, new, appears where it goes and stays there: by the lights, as in the sidebar.
        #expect(!topBar.sidebarButton.isHidden && topBar.sidebarButton.frame == frames.sidebarButton)
        #expect(topBar.sidebarButton.layer?.animation(forKey: "glide") == nil)
        // Layout in the middle of it changes nothing.
        topBar.layoutSubtreeIfNeeded()
        #expect(buttons.map(\.frame) == frames.buttons)
    }

    @Test func theSiteIsInAPillOverThePagesMiddleWithTheButtonsAtTheEnd() throws {
        // #275: address buttons trailing, pill sized to the site and centered over the page, like a split pane's strip.
        let frames = TopBarView.frames(width: 1000, buttons: 3, trafficLightsWidth: 0, trailingInset: inset,
                                       addressWidth: 54, pill: 120, pillCenter: 480)
        let pill = try #require(frames.pill)
        #expect(frames.address.maxX == 1000 - inset && frames.address.width == 54)
        #expect(pill.width == 120 && pill.midX == 480)
        #expect(pill.height == Tokens.Pane.addressHeight && pill.midY == Tokens.Sidebar.lightsCenter)
        #expect(pill.minX > frames.buttons[2].maxX && pill.maxX < frames.address.minX)
        #expect(pill == PaneHeaderView.pillFrame(center: 480, room: frames.buttons[2].maxX + Tokens.Space.x2...frames.address.minX - Tokens.Space.x2,
                                                 fitting: 120, overCard: false, midY: Tokens.Sidebar.lightsCenter))
        // On the card: field width, like a pane over its card.
        let onCard = TopBarView.frames(width: 1000, buttons: 3, trafficLightsWidth: 0, trailingInset: inset,
                                       addressWidth: 54, pill: 120, pillCenter: 480, onCard: true)
        #expect(onCard.pill?.width == PaneHeaderView.addressMaxWidth && onCard.pill?.midX == 480)
        // Centered near the buttons: nudged clear instead of cut.
        let nudged = try #require(TopBarView.frames(width: 1000, buttons: 3, trafficLightsWidth: 0, trailingInset: inset,
                                                    addressWidth: 54, pill: 300, pillCenter: 900).pill)
        #expect(nudged.width == 300 && nudged.maxX == frames.address.minX - Tokens.Space.x2)
    }

    @Test func theBarKeepsTheAddressesButtonsAndTheSidebarGetsItsFieldBack() {
        let sidebar = SidebarView()
        let root = BrowserRootView(sidebar: sidebar)
        root.frame = window
        sidebar.holdsAddress = false
        root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
        root.showsTopBar = true
        root.topBar.showPage(url: URL(string: "https://fontsinuse.com"), notSecure: false)
        root.layoutSubtreeIfNeeded()
        let bar = root.topBar, address = sidebar.address
        #expect(address.buttonsOnly && address.frame.width == address.buttonsWidth)
        #expect(!bar.pill.isHidden && bar.pill.frame.width == bar.pill.fittingWidth)
        // Centered over the page.
        #expect(abs(bar.frame.minX + bar.pill.frame.midX - root.cardFrame.midX) <= 0.5)
        // Site Controls is the address's own button, last, at the page's right edge.
        #expect(address.siteControlsButton.superview === address && !address.siteControlsButton.isHidden)
        #expect(address.frame.maxX == bar.bounds.width - bar.trailingInset)
        #expect(address.siteControlsButton.frame.maxX == address.bounds.width)
        // Back in the sidebar: the field again.
        sidebar.holdsAddress = true
        #expect(!address.buttonsOnly)
        root.layoutSubtreeIfNeeded()
        #expect(bar.pill.isHidden)
    }

    /// In a small window the extension buttons give way before the site does, and come back with the room.
    @Test func extensionButtonsLeaveTheSiteItsRoom() throws {
        let sidebar = SidebarView()
        let root = BrowserRootView(sidebar: sidebar)
        root.frame = NSRect(x: 0, y: 0, width: 1000, height: 600)
        sidebar.holdsAddress = false
        let bar = root.topBar, address = sidebar.address
        bar.hold(buttons: sidebar.addressButtons, address: address)
        root.showsTopBar = true
        bar.showPage(url: URL(string: "https://fontsinuse.com"), notSecure: false)
        address.setReader(available: true, active: false)
        address.setSaved(false, canSave: true)
        func pin(_ id: String) -> AddressView.Pin { AddressView.Pin(id: id, image: nil, label: id, action: { _ in }, menu: { nil }) }
        address.setPins([pin("c"), pin("d"), pin("e")], hidden: [pin("a"), pin("b")], animated: false)
        func showing() -> Int { ["c", "d", "e"].filter { address.pinButton(for: $0)?.isHidden == false }.count }
        root.layoutSubtreeIfNeeded()
        #expect(showing() == 3 && bar.pill.frame.width == bar.pill.fittingWidth)
        for width in stride(from: 640.0, through: 560, by: -10) {
            root.frame.size.width = width
            root.layoutSubtreeIfNeeded()
            #expect(!bar.pill.isHidden && bar.pill.frame.width >= Tokens.Pane.addressMinWidth, "\(width): \(bar.pill.frame.width)")
            #expect(bar.pill.frame.maxX <= address.frame.minX && address.frame.width == address.buttonsWidth)
        }
        root.frame.size.width = 1000
        root.layoutSubtreeIfNeeded()
        #expect(showing() == 3)
    }

    @Test func narrowBarNeverGivesTheAddressANegativeWidth() {
        let frames = TopBarView.frames(width: 40, buttons: 3, trafficLightsWidth: 52, trailingInset: 6)
        #expect(frames.address.width == 0)
    }

    @Test func barStartsAtThePageBesideTheSidebarAndAtTheWindowWithoutIt() {
        let shown = BrowserRootView.topBarFrame(in: window, sidebarVisible: true, sidebarWidth: 240)
        #expect(shown == NSRect(x: 240, y: 0, width: 1040, height: bar))
        let hidden = BrowserRootView.topBarFrame(in: window, sidebarVisible: false, sidebarWidth: 240)
        #expect(hidden == NSRect(x: 0, y: 0, width: 1280, height: bar))
    }

    @Test func framedTheBarIsTheTopOfThePagesCard() {
        // Its buttons and address sit in the card's middle: the bar starts the inset down, the page right under it.
        let barFrame = BrowserRootView.topBarFrame(in: window, sidebarVisible: true, sidebarWidth: 240, inset: inset)
        #expect(barFrame == NSRect(x: 240, y: inset, width: 1040, height: bar))
        #expect(BrowserRootView.pageArea(in: window, sidebarVisible: true, sidebarWidth: 240, edgeToEdge: false, borderless: false, topBar: true, barInset: inset).minY
                == barFrame.maxY)
    }

    @Test func thePagesColorTurnsTheBarsIconsToMatch() {
        let topBar = TopBarView()
        topBar.pageColor = .black
        #expect(topBar.appearance?.name == .darkAqua)
        topBar.pageColor = .white
        #expect(topBar.appearance?.name == .aqua)
        topBar.pageColor = nil
        #expect(topBar.appearance == nil)
    }

    /// A private window on a Mac in light mode: its address field is a dark window's, not its space's light one.
    @Test func aPrivateWindowsAddressFieldIsDark() async throws {
        func field(isPrivate: Bool, dark: Bool) async throws -> CGColor {
            let (controller, done) = BookmarkStoreTests.window(isPrivate: isPrivate)
            defer { done() }
            if !isPrivate { controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua) }
            controller.root.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(100))
            return try #require(controller.sidebar.address.layer?.backgroundColor)
        }
        let isPrivate = try await field(isPrivate: true, dark: true), dark = try await field(isPrivate: false, dark: true)
        let light = try await field(isPrivate: false, dark: false)
        #expect(CALayer.sameColor(isPrivate, dark), "\(isPrivate), a dark window's is \(dark)")
        #expect(!CALayer.sameColor(dark, light))
    }

    /// A page not drawn yet has WebKit's blank under it, white or dark with its window: a private window's is dark on
    /// a light Mac, and the address was black on it.
    @Test(arguments: [false, true]) func anUndrawnPagesBarReadsInItsWindowsLook(isDark: Bool) throws {
        let look = try #require(NSAppearance(named: isDark ? .darkAqua : .aqua))
        let blank = NSColor(name: nil) { $0.isDark ? .black : .white }
        let topBar = TopBarView(), bookmarks = BookmarksBarView()
        topBar.look = look
        bookmarks.look = look
        topBar.pageColor = blank
        bookmarks.ground = blank
        #expect(topBar.effectiveAppearance.isDark == isDark && bookmarks.effectiveAppearance.isDark == isDark)
        // And as the window changes under it.
        let other = try #require(NSAppearance(named: isDark ? .aqua : .darkAqua))
        topBar.look = other
        bookmarks.look = other
        #expect(topBar.effectiveAppearance.isDark == !isDark && bookmarks.effectiveAppearance.isDark == !isDark)
    }

    @Test func thePagesColorTakesTheNeutralFills() {
        let topBar = TopBarView()
        let back = SidebarView.chromeButton("chevron.left", toolTip: "")
        let address = AddressView()
        topBar.hold(buttons: [back], address: address)
        topBar.pageColor = .white
        #expect(back.isOnPage && address.isOnPage && topBar.sidebarButton.isOnPage)
        topBar.pageColor = nil
        #expect(!back.isOnPage && !address.isOnPage)
        // Light or dark controls, whichever contrasts more: a mid gray keeps dark ones.
        #expect(PageBar.isDark(.black) && !PageBar.isDark(.white))
        #expect(PageBar.isDark(NSColor(srgbRed: 0.05, green: 0.07, blue: 0.09, alpha: 1)))
        #expect(PageBar.isDark(NSColor(srgbRed: 0.18, green: 0.44, blue: 0.31, alpha: 1)))
        #expect(!PageBar.isDark(NSColor(srgbRed: 0.54, green: 0.56, blue: 0.6, alpha: 1)))
    }

    @Test func underThePagesColorTheCardReachesUpUnderTheBar() {
        let sidebar = SidebarView()
        let root = BrowserRootView(sidebar: sidebar)
        root.frame = window
        sidebar.holdsAddress = false
        root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
        root.showsTopBar = true
        root.layoutSubtreeIfNeeded()
        let page = root.cardFrame
        #expect(root.card.frame == page && root.card.band == 0)

        root.paintTopBar(.black)
        root.layoutSubtreeIfNeeded()
        // One card: its top is the bar's, in the page's color, and the page itself stays where it was.
        #expect(root.card.frame.minY == root.topBar.frame.minY && root.card.frame.maxY == page.maxY)
        #expect(root.card.frame.minX == page.minX && root.card.frame.width == page.width)
        #expect(root.card.band == page.minY - root.topBar.frame.minY)
        #expect(root.topBar.pageColor == .black)
        #expect(root.cardFrame == page && root.card.pageFrame == page)

        // Two panes have two colors: the plain bar.
        root.splitRatio = 0.5
        root.layoutSubtreeIfNeeded()
        #expect(root.card.band == 0 && root.topBar.pageColor == nil)
        root.splitRatio = nil
        root.layoutSubtreeIfNeeded()
        #expect(root.card.band > 0)

        // No color, or the setting off: as before.
        root.paintTopBar(nil)
        root.layoutSubtreeIfNeeded()
        #expect(root.card.frame == page && root.card.band == 0)
        root.paintTopBar(.white)
        root.showsTopBar = false
        root.layoutSubtreeIfNeeded()
        #expect(root.card.band == 0 && root.topBar.pageColor == nil)
    }

    @Test func underABarOnThePagesCardTheGlassStaysBesideTheSidebar() {
        let sidebar = SidebarView()
        let root = BrowserRootView(sidebar: sidebar)
        root.frame = window
        sidebar.holdsAddress = false
        root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
        root.layoutSubtreeIfNeeded()
        let withoutBar = root.glassFrame
        #expect(withoutBar.width < window.width / 2)

        // The bar in the page's color is the card's top: no glass behind the page or the bar.
        root.showsTopBar = true
        root.paintTopBar(.black)
        root.layoutSubtreeIfNeeded()
        #expect(root.glassFrame == withoutBar)
        #expect(!root.glassFrame.contains(NSPoint(x: root.card.frame.midX, y: root.topBar.frame.midY)))

        // A bar on the frame, or a see-through color, still has glass under it.
        root.paintTopBar(nil)
        root.layoutSubtreeIfNeeded()
        #expect(root.glassFrame.contains(root.topBar.frame))
        root.paintTopBar(NSColor.black.withAlphaComponent(0.5))
        root.layoutSubtreeIfNeeded()
        #expect(root.glassFrame.contains(root.topBar.frame))
    }

    @Test func offTheLayoutIsUnchanged() {
        #expect(BrowserRootView.pageArea(in: window, sidebarVisible: true, sidebarWidth: 240, edgeToEdge: false, borderless: true, topBar: false)
                == NSRect(x: 240, y: 0, width: 1040, height: 800))
        #expect(BrowserRootView.pageArea(in: window, sidebarVisible: true, sidebarWidth: 240, edgeToEdge: false, borderless: false, topBar: false)
                == NSRect(x: 240, y: inset, width: 1040 - inset, height: 800 - inset * 2))
        #expect(BrowserRootView.pageArea(in: window, sidebarVisible: false, sidebarWidth: 240, edgeToEdge: true, borderless: true, topBar: false) == window)
    }

    @Test func pageStartsUnderTheBar() {
        // Borderless beside the sidebar: flush under the bar, to the window's other edges.
        #expect(BrowserRootView.pageArea(in: window, sidebarVisible: true, sidebarWidth: 240, edgeToEdge: false, borderless: true, topBar: true)
                == NSRect(x: 240, y: bar, width: 1040, height: 800 - bar))
        // Framed: the bar stands in for the gap above; the sides and bottom keep theirs.
        #expect(BrowserRootView.pageArea(in: window, sidebarVisible: true, sidebarWidth: 240, edgeToEdge: false, borderless: false, topBar: true)
                == NSRect(x: 240, y: bar, width: 1040 - inset, height: 800 - bar - inset))
        #expect(BrowserRootView.pageArea(in: window, sidebarVisible: false, sidebarWidth: 240, edgeToEdge: false, borderless: false, topBar: true)
                == NSRect(x: inset, y: bar, width: 1280 - inset * 2, height: 800 - bar - inset))
        // Edge to edge: everything under the bar.
        #expect(BrowserRootView.pageArea(in: window, sidebarVisible: false, sidebarWidth: 240, edgeToEdge: true, borderless: true, topBar: true)
                == NSRect(x: 0, y: bar, width: 1280, height: 800 - bar))
    }

    @Test func theAddressMovesBetweenTheSidebarAndTheBar() {
        let sidebar = SidebarView()
        let root = BrowserRootView(sidebar: sidebar)
        root.frame = window
        root.layoutSubtreeIfNeeded()
        #expect(sidebar.address.superview?.superview === sidebar)

        sidebar.holdsAddress = false
        root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
        root.showsTopBar = true
        root.layoutSubtreeIfNeeded()
        #expect(sidebar.address.superview === root.topBar)
        #expect(sidebar.addressButtons.allSatisfy { $0.superview === root.topBar })
        #expect(!root.topBar.isHidden)
        #expect(root.topBar.frame.minX == root.sidebarWidth)
        #expect(root.card.frame.minY == root.topBar.frame.maxY)
        // The favorites start where the page does: as far under the top row as the page.
        #expect(sidebar.favoritesScroll.frame.minY + FavoriteTile.badgeOverhang == root.card.frame.minY)
        // The back button starts and the address ends the same inset in from the page's edges.
        let address = sidebar.address.convert(sidebar.address.bounds, to: root)
        let back = sidebar.backButton.convert(sidebar.backButton.bounds, to: root)
        #expect(back.minX - root.cardFrame.minX == root.cardFrame.maxX - address.maxX)
        #expect(address.maxX == root.bounds.maxX - max(Tokens.Sidebar.edge, root.bounds.maxX - root.cardFrame.maxX))
        // All of the top row on one line, the bar's middle: the sidebar's toggle (and the lights) too.
        let line = root.topBar.frame.minY + Tokens.Sidebar.lightsCenter
        let toggle = sidebar.sidebarButton.convert(sidebar.sidebarButton.bounds, to: root)
        #expect(back.midY == line && address.midY == line && toggle.midY == line)
        #expect(sidebar.trafficLightCenterY == line)

        sidebar.holdsAddress = true
        root.showsTopBar = false
        root.layoutSubtreeIfNeeded()
        // The field in the sidebar's clip, which keeps it to the sidebar as it slides with a space (#649).
        #expect(sidebar.address.superview?.superview === sidebar)
        #expect(sidebar.addressButtons.allSatisfy { $0.superview === sidebar })
        #expect(root.topBar.isHidden)
        #expect(sidebar.address.frame.minY == Tokens.Sidebar.addressTop)
    }

    // MARK: Split view (#97)

    @Test func inSplitViewEachPanesStripIsTheBarOverItsPane() throws {
        let lights: CGFloat = 52
        let panes: [ClosedRange<CGFloat>] = [0...639, 640...1280]
        let strips = TopBarView.stripFrames(panes: panes, sidebarButton: true, trafficLightsWidth: lights,
                                            leadingInset: 0, inset: Tokens.Sidebar.edge)
        #expect(strips.count == 2)
        // The bar's height, on the lights' line.
        for strip in strips { #expect(strip.frame.minY == 0 && strip.frame.height == bar && strip.frame.midY == Tokens.Sidebar.lightsCenter) }
        // The first starts after the lights and the sidebar's toggle, where the bar's own back button would be.
        let own = TopBarView.frames(width: 1280, buttons: 3, sidebarButton: true, trafficLightsWidth: lights, trailingInset: Tokens.Sidebar.edge)
        let toggle = try #require(own.sidebarButton)
        #expect(strips[0].frame.minX == toggle.maxX && strips[0].frame.minX == own.buttons[0].minX)
        #expect(strips[0].frame.maxX == 639 - Tokens.Sidebar.edge)
        // The second keeps the inset from its pane's edges, the window's edge included.
        #expect(strips[1].frame.minX == 640 + Tokens.Sidebar.edge && strips[1].frame.maxX == 1280 - Tokens.Sidebar.edge)
        // Each address centers over its pane's middle, not the strip's.
        #expect(strips[0].frame.minX + strips[0].addressCenter == 319.5)
        #expect(strips[1].frame.minX + strips[1].addressCenter == 960)
        // With the sidebar shown there's nothing at the row's leading end: the first starts at its pane, framed.
        let framed = TopBarView.stripFrames(panes: [0...500, 508...1032], trafficLightsWidth: 0, leadingInset: 0, inset: 0)
        #expect(framed[0].frame.minX == 0 && framed[1].frame.minX == 508 && framed[1].frame.maxX == 1032)
    }

    private func gripRoot(width: CGFloat = 1280) -> (BrowserRootView, SidebarView) {
        let sidebar = SidebarView()
        let root = BrowserRootView(sidebar: sidebar)
        root.frame = NSRect(x: 0, y: 0, width: width, height: 800)
        sidebar.holdsAddress = false
        root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.layoutSubtreeIfNeeded()
        return (root, sidebar)
    }

    private func splitRoot(vertical: Bool = false) -> (BrowserRootView, SidebarView) {
        let sidebar = SidebarView()
        let root = BrowserRootView(sidebar: sidebar)
        root.frame = window
        sidebar.holdsAddress = false
        root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
        root.showsTopBar = true
        root.splitRatio = 0.5
        root.splitVertical = vertical
        root.card.showsHeader = true
        root.secondCard.showsHeader = true
        root.layoutSubtreeIfNeeded()
        return (root, sidebar)
    }

    @Test func inSplitViewThePanesStripsTakeTheBarsRow() {
        let (root, sidebar) = splitRoot()
        let panes = root.paneFrames
        #expect(root.stripsInBar)
        // The bar's own back, forward, reload and address step aside: one set of controls per page.
        #expect(sidebar.addressButtons.allSatisfy(\.isHidden) && sidebar.address.isHidden)
        for (card, pane) in [(root.card, panes.left), (root.secondCard, panes.right!)] {
            let strip = card.header
            #expect(strip.superview === root.topBar && strip.isInBar && !strip.isHidden)
            let frame = strip.convert(strip.bounds, to: root)
            // In the bar's row, over its own pane, on the lights' line.
            #expect(frame.minY == root.topBar.frame.minY && frame.height == bar)
            #expect(frame.midY == root.topBar.frame.minY + Tokens.Sidebar.lightsCenter)
            #expect(frame.minX >= pane.minX && frame.maxX <= pane.maxX)
            // The page starts right under the bar, with no strip of its own: the row the bar gave up.
            #expect(card.frame.minY == root.topBar.frame.maxY && card.pageFrame.minY == root.topBar.frame.maxY)
        }
        // A click on a strip picks its pane.
        #expect(root.paneTargets.left.minY == root.topBar.frame.minY && root.paneTargets.right?.minY == root.topBar.frame.minY)
    }

    @Test func aZoomedPaneTakesItsStripWithIt() {
        let (root, _) = splitRoot()
        root.setZoomedPane(0, animated: false)
        root.layoutSubtreeIfNeeded()
        // Enlarged over the rest, its strip is on its card, at its top, not left behind in the bar.
        let strip = root.card.header
        #expect(strip.isDescendant(of: root.card) && !strip.isHidden && !strip.isInBar)
        #expect(root.card.frame == root.zoomFrame)
        // The other pane's strip stays up in the bar.
        #expect(root.secondCard.header.superview === root.topBar && root.stripsInBar)
        // Back in its place, its strip goes up again.
        root.setZoomedPane(nil, animated: false)
        root.layoutSubtreeIfNeeded()
        #expect(root.card.header.superview === root.topBar && root.card.header.isInBar)
    }

    @Test func stackedOnlyTheTopPanesStripGoesUp() {
        let (root, sidebar) = splitRoot(vertical: true)
        #expect(root.card.header.superview === root.topBar)
        // The bottom pane has no row above it: it keeps its strip on its card.
        #expect(root.secondCard.header.superview !== root.topBar && root.secondCard.header.isDescendant(of: root.secondCard))
        #expect(!root.secondCard.header.isHidden && !root.secondCard.header.isInBar)
        #expect(sidebar.address.isHidden)
        #expect(root.paneTargets.right == root.paneFrames.right)
    }

    @Test func stackedTheZoomedTopPaneLeavesTheBarsControlsAside() {
        let (root, sidebar) = splitRoot(vertical: true)
        root.setZoomedPane(0, animated: false)
        root.layoutSubtreeIfNeeded()
        // The top pane took the only strip in the bar with it; the bar's own controls stay out all the same.
        #expect(root.card.header.isDescendant(of: root.card) && !root.card.header.isInBar)
        #expect(sidebar.addressButtons.allSatisfy(\.isHidden) && sidebar.address.isHidden)
        #expect(root.stripsInBar)
        root.setZoomedPane(nil, animated: false)
        root.layoutSubtreeIfNeeded()
        #expect(root.card.header.superview === root.topBar && sidebar.address.isHidden)
    }

    @Test func fadingPanesAndStripsPassTheNextClickThrough() {
        let (root, _) = splitRoot()
        let host = NSWindow(contentRect: root.bounds, styleMask: [.borderless], backing: .buffered, defer: false)
        host.contentView = root
        defer { host.contentView = nil }
        let card = root.secondCard
        let strip = card.header
        let stripPoint = NSPoint(x: strip.frame.midX, y: strip.frame.midY)
        let cardPoint = NSPoint(x: card.frame.midX, y: card.frame.midY)
        #expect(strip.hitTest(stripPoint) != nil)
        #expect(card.hitTest(cardPoint) != nil)
        root.setTiles(nil, animated: true)
        root.layoutSubtreeIfNeeded()
        #expect(card.hitTest(cardPoint) == nil)
        #expect(strip.superview !== root.topBar || strip.hitTest(stripPoint) == nil)
    }

    @Test func outOfSplitOrWithTheBarOffTheStripsGoBack() {
        var (root, sidebar) = splitRoot()
        root.splitRatio = nil
        root.card.showsHeader = false
        root.secondCard.showsHeader = false
        root.layoutSubtreeIfNeeded()
        #expect(!root.stripsInBar)
        #expect(root.card.header.isDescendant(of: root.card) && root.card.header.isHidden && !root.card.header.isInBar)
        #expect(sidebar.addressButtons.allSatisfy { !$0.isHidden && $0.alphaValue == 1 } && !sidebar.address.isHidden)
        #expect(root.card.header.alphaValue == 1)

        // The setting turned off while split: the strips go back on their cards, and the sidebar's controls show again.
        (root, sidebar) = splitRoot()
        sidebar.holdsAddress = true
        root.showsTopBar = false
        root.layoutSubtreeIfNeeded()
        for card in [root.card, root.secondCard] {
            #expect(card.header.isDescendant(of: card) && !card.header.isHidden && !card.header.isInBar)
            #expect(card.header.frame.height == PaneHeaderView.height)
        }
        #expect(sidebar.address.superview?.superview === sidebar && !sidebar.address.isHidden)
        #expect(sidebar.addressButtons.allSatisfy { !$0.isHidden })
        // And on again.
        sidebar.holdsAddress = false
        root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
        root.showsTopBar = true
        root.layoutSubtreeIfNeeded()
        #expect(root.card.header.superview === root.topBar && sidebar.address.isHidden)
    }

    @Test func theStripOfThePaneYoureNotInDimsInTheBarToo() {
        let (root, _) = splitRoot()
        root.secondCard.isUnfocusedPane = true
        #expect(root.secondCard.header.alphaValue == Tokens.Color.unfocusedPaneAlpha && root.card.header.alphaValue == 1)
    }

    @Test func withTheSidebarHiddenTheFirstStripStartsAfterTheLightsAndToggle() {
        let (root, _) = splitRoot()
        root.setSidebarVisible(false, animated: false)
        root.topBar.trafficLightsWidth = 52
        root.topBar.showsSidebarButton = true
        root.layoutSubtreeIfNeeded()
        let strip = root.card.header.convert(root.card.header.bounds, to: root)
        let toggle = root.topBar.sidebarButton.convert(root.topBar.sidebarButton.bounds, to: root)
        #expect(strip.minX == toggle.maxX && toggle.minX > Tokens.Sidebar.lightsX + 52)
        #expect(root.card.frame.minX == 0 && root.card.frame.minY == root.topBar.frame.maxY)
    }

    private func withAddressPlace(_ place: AddressBarPlace, collapsed: Bool = false, _ body: () throws -> Void) rethrows {
        let beforePlace = BrowserRootView.addressBarPlace
        let beforeCollapsed = BrowserRootView.topBarCollapsed
        defer {
            if BrowserRootView.addressBarPlace != beforePlace { BrowserRootView.addressBarPlace = beforePlace }
            if BrowserRootView.topBarCollapsed != beforeCollapsed { BrowserRootView.topBarCollapsed = beforeCollapsed }
        }
        BrowserRootView.addressBarPlace = place
        BrowserRootView.topBarCollapsed = collapsed
        try body()
    }

    private func topBarWindow(_ path: String) -> (BrowserWindowController, TabManager, Tab) {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = Tab(url: URL(string: "https://example.com/\(path)")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        controller.root.layoutSubtreeIfNeeded()
        return (controller, manager, tab)
    }

    /// Runs `body` with Borderless page set to `borderless` for this process only (the arguments domain, never saved),
    /// then as it was.
    private func withBorderless(_ borderless: Bool, _ body: () throws -> Void) rethrows {
        let defaults = UserDefaults.standard
        let before = defaults.volatileDomain(forName: UserDefaults.argumentDomain)
        var arguments = before
        arguments["borderlessPage"] = borderless
        defaults.setVolatileDomain(arguments, forName: UserDefaults.argumentDomain)
        defer { defaults.setVolatileDomain(before, forName: UserDefaults.argumentDomain) }
        try body()
    }

    /// Runs `body` with Top bar size set to `size`, then puts the setting back and tells every window.
    private func withTopBarSize(_ size: TopBarSize, _ body: () throws -> Void) throws {
        let key = TopBarView.sizeKey, saved = UserDefaults.standard.object(forKey: key)
        defer {
            if let saved { UserDefaults.standard.set(saved, forKey: key) } else { UserDefaults.standard.removeObject(forKey: key) }
            NotificationCenter.default.post(name: TopBarView.sizeChanged, object: nil)
        }
        TopBarView.size = size
        try body()
    }

    private func withPull(size: TopBarSize, bookmarks: Bool, _ body: () -> Void) {
        let restore = BookmarksBarTests.showing(bookmarks)
        defer { restore() }
        BookmarksBarTests.withTopBarSize(size, body)
    }

    private func toast(in controller: BrowserWindowController) -> ToastView? {
        controller.root.overlay.subviews.compactMap { $0 as? ToastView }.last { !$0.dismissing }
    }

    private func collapseTopBar(of controller: BrowserWindowController) {
        let root = controller.root
        root.layoutSubtreeIfNeeded()
        let geometry = root.topBarGeometry
        let bar = root.topBar.frame
        let start = NSPoint(x: bar.midX, y: bar.maxY)
        root.beginTopBarResize(at: start)
        root.resizeTopBar(to: NSPoint(x: start.x, y: start.y + (geometry.compactHeight - geometry.fullHeight) - TopBarCollapseDrag.threshold - 1))
        root.endTopBarResize()
        root.layoutSubtreeIfNeeded()
    }

    private func topBarPeekFrame(_ root: BrowserRootView) -> NSRect {
        TopBarPeek.frame(in: root.bounds, bar: root.topBarFrame)
    }

    private func topBarPeekPoint(_ root: BrowserRootView) -> NSPoint {
        let frame = topBarPeekFrame(root)
        return NSPoint(x: frame.midX, y: frame.minY + 1)
    }

    /// `NSView.hitTest(_:)` takes a point in the receiver's superview coordinates. `BrowserRootView` is the flipped
    /// content view (y down from its top); its superview (`NSThemeFrame`) is not flipped. Convert root -> window terms,
    /// then window -> superview terms. `debugTitlebarTarget(at:)` and `NSEvent.locationInWindow` take window terms.
    private func topBarPeekHit(_ root: BrowserRootView, at point: NSPoint) -> NSView? {
        let inWindow = root.convert(point, to: nil)
        return root.hitTest(root.superview?.convert(inWindow, from: nil) ?? inWindow)
    }

    /// Framed, each pane whose strip is up in the bar is one card with it: the card reaches up to the bar's top, its
    /// page starts under the bar, and the gap between the panes stays open up to the window's top.
    @Test func framedEachPaneInTheBarIsOneCardWithItsStrip() {
        withBorderless(false) {
            let (root, _) = splitRoot()
            let barTop = root.topBarFrame.minY
            #expect(barTop == inset)
            let panes = root.tileFrames
            for (card, pane) in zip([root.card, root.secondCard], panes) {
                #expect(card.frame == NSRect(x: pane.minX, y: barTop, width: pane.width, height: pane.maxY - barTop))
                #expect(card.pageFrame == pane && card.band == pane.minY - barTop)
                #expect(card.header.isInBar && card.header.isOnCard)
            }
            #expect(root.secondCard.frame.minX - root.card.frame.maxX == root.paneGap)
            // The bar has no color of its own across the gap.
            #expect(root.topBar.pageColor == nil)
        }
    }

    @Test func framedStackedOnlyTheTopPaneJoinsTheBar() {
        withBorderless(false) {
            let (root, _) = splitRoot(vertical: true)
            let panes = root.tileFrames
            #expect(root.card.frame.minY == root.topBarFrame.minY && root.card.pageFrame == panes[0])
            #expect(root.secondCard.frame == panes[1] && root.secondCard.band == 0)
            #expect(!root.secondCard.header.isOnCard)
        }
    }

    @Test func allFourPaneStripsCanLiftTheirPage() {
        for borderless in [false, true] {
            withBorderless(borderless) {
                let (root, _) = splitRoot()
                root.thirdCard.showsHeader = true
                root.fourthCard.showsHeader = true
                root.setTiles(TileShape(regions: [.topLeft, .topRight, .bottomLeft, .bottomRight]), animated: false)
                root.layoutSubtreeIfNeeded()
                let tab = Tab(url: URL(string: "https://example.com"), spaceID: UUID())
                for (index, card) in root.paneCards.enumerated() {
                    let strip = card.header
                    strip.show(tab)
                    strip.onDrag = { _, _, _ in true }
                    strip.layoutSubtreeIfNeeded()
                    #expect(strip.isInBar == (index < 2))
                    let point = NSPoint(x: strip.bounds.midX, y: strip.bounds.maxY - 2)
                    #expect(strip.takesTouchDrag(at: point))
                    #expect(!strip.windowGuard.isHidden && strip.windowGuard.frame.contains(point))
                    #expect(!strip.takesTouchDrag(at: NSPoint(x: strip.back.frame.midX, y: strip.back.frame.midY)))
                    if strip.isInBar {
                        #expect(!strip.takesTouchDrag(at: NSPoint(x: point.x, y: 2)))
                    }
                }
            }
        }
    }

    @Test func framedTheTopRowOfFourJoinsTheBar() {
        withBorderless(false) {
            let (root, _) = splitRoot()
            root.thirdCard.showsHeader = true
            root.fourthCard.showsHeader = true
            root.setTiles(TileShape(regions: [.topLeft, .topRight, .bottomLeft, .bottomRight]), animated: false)
            root.layoutSubtreeIfNeeded()
            let panes = root.tileFrames, barTop = root.topBarFrame.minY
            for i in 0..<2 { #expect(root.paneCards[i].frame.minY == barTop && root.paneCards[i].pageFrame == panes[i]) }
            for i in 2..<4 { #expect(root.paneCards[i].frame == panes[i] && root.paneCards[i].band == 0) }
        }
    }

    @Test func framedAZoomedPaneLeavesTheBarAndComesBack() {
        withBorderless(false) {
            let (root, _) = splitRoot()
            root.setZoomedPane(1, animated: false)
            root.layoutSubtreeIfNeeded()
            #expect(root.secondCard.frame == root.zoomFrame && root.secondCard.band == 0)
            #expect(root.card.frame.minY == root.topBarFrame.minY)
            root.setZoomedPane(nil, animated: false)
            root.layoutSubtreeIfNeeded()
            #expect(root.secondCard.frame.minY == root.topBarFrame.minY && root.secondCard.pageFrame == root.tileFrames[1])
        }
    }

    @Test func framedTheSidebarHiddenOrOnTheRightKeepsThePanesJoined() {
        withBorderless(false) {
            let (root, _) = splitRoot()
            for (visible, onRight) in [(false, false), (true, true), (false, true)] {
                root.setSidebarVisible(visible, animated: false)
                root.setSidebarOnRight(onRight, animated: false)
                root.layoutSubtreeIfNeeded()
                for (card, pane) in zip([root.card, root.secondCard], root.tileFrames) {
                    #expect(card.frame.minY == root.topBarFrame.minY && card.pageFrame == pane, "visible \(visible), right \(onRight)")
                }
            }
        }
    }

    @Test func splitAutohideMovesOnlyItsOwnPane() {
        withBorderless(false) {
            let (root, _) = splitRoot()
            root.autohidesBar = true
            root.barHoldsAddress = true
            root.layoutSubtreeIfNeeded()
            let panes = root.tileFrames, barTop = root.topBarFrame.minY
            let other = (frame: root.secondCard.frame, band: root.secondCard.band, page: root.secondCard.pageFrame)
            let travel = root.autohideTravel(at: 0)
            #expect(travel == root.topBarFrame.maxY)
            let half = travel / 2
            root.setAutohideOffset(half, at: 0)
            root.layoutSubtreeIfNeeded()
            #expect(root.autohideOffset(at: 0) == half)
            #expect(root.autohideOffset(at: 1) == 0)
            #expect(!root.barPutAway && root.barOnScreen)
            // The other pane keeps its strip and its page exactly as they were.
            #expect(root.secondCard.frame == other.frame)
            #expect(root.secondCard.band == other.band && root.secondCard.pageFrame == other.page)
            // This pane's card still reaches the bar's top, its page rises under it, and its strip rides up.
            #expect(root.card.frame.minY == barTop)
            #expect(root.card.band == panes[0].minY - barTop - min(half, bar))
            #expect(root.card.pageFrame.minY == panes[0].minY - min(half, bar))
            #expect(root.card.header.isInBar && !root.card.header.isHidden)
            #expect(root.topBar.stripOffsets == [half, 0])
            #expect(root.card.header.convert(root.card.header.bounds, to: root).minY == root.topBar.frame.minY - half)
        }
    }

    @Test func aSplitBarFullyAwayStaysAwayWithoutTakingTheOtherWithIt() {
        withBorderless(false) {
            let (root, _) = splitRoot()
            root.autohidesBar = true
            root.barHoldsAddress = true
            root.layoutSubtreeIfNeeded()
            let other = root.secondCard.frame
            root.setAutohideOffset(root.autohideTravel(at: 0), at: 0)
            root.layoutSubtreeIfNeeded()
            #expect(root.autohideOffset(at: 0) == root.autohideTravel(at: 0))
            #expect(root.autohideOffset(at: 1) == 0)
            #expect(!root.barPutAway && root.barOnScreen)
            #expect(root.secondCard.frame == other)
            #expect(root.card.pageFrame.minY == root.topBarFrame.minY)
            // Fully out, its strip is above the window, not handed back to the card beneath it.
            #expect(root.card.header.isInBar)
            #expect(root.card.header.convert(root.card.header.bounds, to: root).maxY <= 0)
            // Only when every pane's own bar is away is the row put away.
            root.setAutohideOffset(root.autohideTravel(at: 1), at: 1)
            root.layoutSubtreeIfNeeded()
            #expect(root.barPutAway && !root.barOnScreen)
            #expect(root.secondCard.header.isInBar)
            for i in 0..<2 { #expect(root.paneCards[i].pageFrame.minY == root.topBarFrame.minY) }
            // The bar back: each pane has its own again.
            root.setBarPutAway(false, animated: false)
            root.layoutSubtreeIfNeeded()
            #expect(!root.barPutAway && root.barOnScreen)
            for i in 0..<2 { #expect(root.paneCards[i].pageFrame == root.tileFrames[i]) }
        }
    }

    /// The owner's review asked for individual split panes: growing the bar moves a fully hidden pane's strip to
    /// the new travel while the visible pane stays, and shrinking keeps every hidden pane fully away.
    @Test func eachSplitPanesHiddenBarStaysHiddenWhenTheTravelGrows() throws {
        try withTopBarSize(.compact) {
            let (root, _) = splitRoot()
            root.autohidesBar = true
            root.barHoldsAddress = true
            root.layoutSubtreeIfNeeded()
            let compact = root.autohideTravel(at: 0)
            root.setAutohideOffset(compact, at: 0)
            root.layoutSubtreeIfNeeded()
            #expect(root.autohideOffset(at: 0) == compact && root.autohideOffset(at: 1) == 0)

            TopBarView.size = .full
            root.layoutSubtreeIfNeeded()
            let full = root.autohideTravel(at: 0)
            try #require(full > compact)
            #expect(root.autohideOffset(at: 0) == full)
            #expect(root.autohideOffset(at: 1) == 0)
            #expect(!root.barPutAway)
            #expect(abs(root.card.header.convert(root.card.header.bounds, to: root).maxY) <= 0.01)

            root.setAutohideOffset(full, at: 1)
            root.layoutSubtreeIfNeeded()
            #expect(root.barPutAway && !root.barOnScreen)

            TopBarView.size = .compact
            root.layoutSubtreeIfNeeded()
            for index in 0..<2 {
                #expect(root.autohideOffset(at: index) == root.autohideTravel(at: index))
            }
            #expect(root.barPutAway && !root.barOnScreen)
        }
    }

    /// The shared Bookmarks row takes every pane's travel to zero and gives it back; a visible bar must not be
    /// put away from stale bookkeeping when it returns.
    @Test func aVisibleSplitBarStaysVisibleWhenItsTravelComesBack() {
        let (root, _) = splitRoot()
        root.autohidesBar = true
        root.barHoldsAddress = true
        root.layoutSubtreeIfNeeded()
        let travel = root.autohideTravel(at: 0)
        root.setAutohideOffset(travel, at: 0)
        root.showsBookmarksBar = true
        root.layoutSubtreeIfNeeded()
        #expect(root.autohideTravel(at: 0) == 0 && root.autohideOffset(at: 0) == 0)
        root.showsBookmarksBar = false
        root.layoutSubtreeIfNeeded()
        #expect(root.autohideTravel(at: 0) == travel)
        #expect(root.autohideOffset(at: 0) == 0)
        #expect(!root.barPutAway)
    }

    /// Hide one address strip in a side-by-side split, show the Bookmarks Bar, then scroll
    /// the same page. It used to slide under the bookmarks while the other page stayed put.
    @Test(arguments: [TopBarSize.full, .compact], [false, true])
    func splitPagesStayBelowSharedBookmarks(size: TopBarSize, borderless: Bool) throws {
        try withTopBarSize(size) {
            try withBorderless(borderless) {
                let before = Library.shared.snapshot
                defer { Library.shared.restore(before) }
                let (controller, manager, tab) = autohideWindow("split-bookmarks")
                defer { controller.window?.close(); manager.invalidate() }
                let other = Tab(url: URL(string: "https://example.com/other")!, title: "B", spaceID: tab.spaceID)
                manager.adopt([other], in: tab.spaceID)
                manager.makeSplit(tab, with: other)
                manager.select(tab)
                let root = controller.root
                root.setTiles(try #require(manager.split(for: tab)?.shape), animated: false)
                root.showsBookmarksBar = false
                autohideBar(of: root)
                controller.debugPointerInWindow = NSPoint(x: 450, y: 300)
                controller.pageScrolled(to: 100, trusted: false, editing: false, tab: tab)
                let travel = root.autohideTravel(at: 0)
                try #require(travel > 0)
                root.setAutohideOffset(travel, at: 0)
                root.showsBookmarksBar = true
                #expect(root.bookmarksBarFrame.height == BookmarksBarView.chipHeight)
                #expect(root.maxBarOffset == root.topBarFrame.maxY + BookmarksBarView.chipHeight)
                controller.debugScrollsBack.removeAll()
                controller.pageScrolled(to: 200, trusted: true, editing: false, tab: tab)
                root.layoutSubtreeIfNeeded()
                #expect(root.bookmarksBar.frame.height == BookmarksBarView.chipHeight)
                controller.pageScrolled(to: 300, trusted: true, editing: false, tab: tab)
                #expect(controller.debugScrollsBack.isEmpty)
                #expect(root.barOnScreen && !root.barPutAway)
                #expect(root.bookmarksBar.frame.minY == root.topBar.frame.maxY)
                for i in 0..<2 {
                    #expect(root.autohideOffset(at: i) == 0 && root.autohideTravel(at: i) == 0)
                    #expect(root.paneCards[i].pageFrame.minY == root.bookmarksBar.frame.maxY)
                }

                root.showsBookmarksBar = false
                root.layoutSubtreeIfNeeded()
                #expect(root.autohideOffset(at: 0) == 0 && root.autohideTravel(at: 0) == travel)
                controller.pageScrolled(to: 310, trusted: true, editing: false, tab: tab)
                #expect(root.autohideOffset(at: 0) == 10 && root.autohideOffset(at: 1) == 0)
                #expect(controller.debugScrollsBack == [-10])
            }
        }
    }

    @Test func sharedBookmarksLeaveTheLowerPaneFreeToScroll() {
        let (root, _) = splitRoot(vertical: true)
        root.autohidesBar = true
        root.barHoldsAddress = true
        root.showsBookmarksBar = true
        root.layoutSubtreeIfNeeded()
        root.setAutohideOffset(10, at: 1)
        #expect(root.autohideOffset(at: 1) == 10)
        #expect(root.secondCard.pageTop == PaneHeaderView.height - 10)
        #expect(root.card.pageFrame.minY == root.bookmarksBar.frame.maxY)
    }

    @Test func aStackedPaneKeepsItsBarOnItsOwnCardWhenThatBarGoes() {
        withBorderless(false) {
            let (root, _) = splitRoot(vertical: true)
            root.autohidesBar = true
            root.barHoldsAddress = true
            root.layoutSubtreeIfNeeded()
            let top = (frame: root.card.frame, band: root.card.band)
            let lower = root.secondCard.frame
            #expect(!root.secondCard.header.isInBar)
            #expect(root.secondCard.pageTop == PaneHeaderView.height)
            #expect(root.autohideTravel(at: 1) == PaneHeaderView.height)
            root.setAutohideOffset(10, at: 1)
            root.layoutSubtreeIfNeeded()
            #expect(root.autohideOffset(at: 1) == 10)
            #expect(root.autohideOffset(at: 0) == 0)
            // The card stays where it is; its strip slides up inside it and the page grows into the room.
            #expect(root.secondCard.frame == lower)
            #expect(root.secondCard.pageTop == PaneHeaderView.height - 10)
            #expect(root.secondCard.header.frame.minY == root.secondCard.bounds.height - PaneHeaderView.height + 10)
            #expect(root.card.frame == top.frame && root.card.band == top.band)
        }
    }

    /// The scroll report knows which pane its page is in: a split's other bar stays exactly where it was.
    @Test func aSplitScrollHidesOnlyItsOwnBar() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = [Tab(url: URL(string: "https://example.com/autohide/0")!, title: "A", spaceID: space),
                    Tab(url: URL(string: "https://example.com/autohide/1")!, title: "B", spaceID: space)]
        manager.adopt(tabs, in: space)
        manager.makeSplit(tabs[0], with: tabs[1])
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.autohidesBar = true
        root.setTiles(manager.split(for: tabs[0])?.shape, animated: false)
        root.layoutSubtreeIfNeeded()
        let other = root.secondCard.frame

        // The page's first report sets its place; the next one scrolls it far down.
        controller.pageScrolled(to: 0, trusted: true, editing: false, inPane: 0, tab: tabs[0])
        controller.pageScrolled(to: 500, trusted: true, editing: false, inPane: 0, tab: tabs[0])
        #expect(root.autohideOffset(at: 0) > 0)
        #expect(root.autohideOffset(at: 1) == 0)
        #expect(root.secondCard.frame == other)

        // The other pane scrolls: its own bar goes, and the first pane's is left where it was.
        let first = root.autohideOffset(at: 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false, inPane: 1, tab: tabs[1])
        controller.pageScrolled(to: 500, trusted: true, editing: false, inPane: 1, tab: tabs[1])
        #expect(root.autohideOffset(at: 1) > 0)
        #expect(root.autohideOffset(at: 0) == first)
    }

    /// A page's scroll bar is one gesture from press to release: once that drag has taken the bar fully out, dragging
    /// the same bar back up leaves it out. A fresh drag is a new gesture and brings it back.
    @Test func aScrollBarDragThatClosedTheBarDoesNotReopenIt() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/autohide/scrollbar")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.autohidesBar = true
        root.layoutSubtreeIfNeeded()
        let travel = root.autohideTravel(at: 0)
        #expect(travel > 0)

        // The drag starts at the top, then takes the bar all the way out.
        controller.pageScrolled(to: 0, trusted: true, editing: false, dragging: true, inPane: 0, tab: tab)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false, dragging: true, inPane: 0, tab: tab)
        #expect(root.autohideOffset(at: 0) == travel)

        // The same drag comes back up: the bar stays out.
        controller.pageScrolled(to: travel, trusted: true, editing: false, dragging: true, inPane: 0, tab: tab)
        #expect(root.autohideOffset(at: 0) == travel)

        // The drag ends; a fresh drag is a new gesture, and the same upward travel now brings it back.
        controller.scrollBarDragEnded(inPane: 0, tab: tab)
        controller.pageScrolled(to: travel - 4, trusted: true, editing: false, inPane: 0, tab: tab)
        #expect(root.autohideOffset(at: 0) == travel, "the release itself does not unlock the bar")
        controller.pageScrolled(to: travel - 4, trusted: true, editing: false, dragging: true, inPane: 0, tab: tab)
        controller.pageScrolled(to: travel - 16, trusted: true, editing: false, dragging: true, inPane: 0, tab: tab)
        #expect(root.autohideOffset(at: 0) == travel - 12)
    }

    /// The bar comes back whole, not just its controls: the page card reaches up under it again, in the page's color,
    /// and the bar itself is there. Both a jump and the pointer's animated reveal end in that state.
    @Test func theBarComesBackWholeAfterAHide() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/autohide/whole")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.autohidesBar = true
        root.paintTopBar(.systemRed)
        root.layoutSubtreeIfNeeded()
        let openFrame = root.card.frame
        let openBand = root.card.band
        let openBar = root.topBar.frame
        #expect(openBand > 0 && root.topBar.pageColor == .systemRed)

        root.setBarPutAway(true, animated: false)
        root.layoutSubtreeIfNeeded()
        #expect(root.card.band == 0)

        root.setBarPutAway(false, animated: false)
        root.layoutSubtreeIfNeeded()
        #expect(root.card.frame == openFrame)
        #expect(root.card.band == openBand)
        #expect(root.topBar.frame == openBar && !root.topBar.isHidden)
        #expect(root.topBar.pageColor == .systemRed)

        // And the reveal the pointer asks for, which animates, leaves the same state behind.
        root.setBarPutAway(true, animated: false)
        root.setBarPutAway(false, animated: true)
        root.layoutSubtreeIfNeeded()
        #expect(root.card.band == openBand)
        #expect(root.topBar.frame == openBar && !root.topBar.isHidden)
        #expect(root.topBar.pageColor == .systemRed)
    }

    /// The page's reports are coalesced to one per display frame, keeping the last place and any real gesture.
    @Test func theScrollScriptKeepsOneReportPerFrame() {
        let script = ScrollMessages.script.source
        #expect(script.contains("requestAnimationFrame"))
        #expect(script.contains("pending = next"))
        #expect(script.contains("pending = null"))
    }

    /// A window with one page and an Autohide bar, for the scroll rules.
    private func autohideWindow(_ path: String) -> (BrowserWindowController, TabManager, Tab) {
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        let tab = Tab(url: URL(string: "https://example.com/\(path)")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        autohideBar(of: controller.root)
        return (controller, manager, tab)
    }

    private func autohideBar(of root: BrowserRootView) {
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.autohidesBar = true
        root.layoutSubtreeIfNeeded()
    }

    /// New Split View's strips need the bar that Autohide took out; closed again, it's out as it was (#1055).
    @Test func newSplitViewLeavesAnAutohideBarAsItWas() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("new-split")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        root.setAutohideOffset(root.maxBarOffset, at: 0)
        let out = root.barOffset, page = root.cardFrame
        #expect(out > 0)
        controller.newSplitView(nil)
        #expect(root.emptyPane == 1 && root.autohideOffset(at: 0) == 0 && root.autohideOffset(at: 1) == 0)
        controller.commandBar.debugEscape()
        #expect(root.tiles == nil && root.barOffset == out && root.cardFrame == page)
    }

    @Test(arguments: [false, true]) func aScrollEndingDuringNewSplitViewLetsTheBarSettle(lift: Bool) throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("new-split-scroll")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let part = root.autohideTravel(at: 0) / 4
        controller.noteScrollGesture(try fingers(1), inPane: 0)
        root.setAutohideOffset(part, at: 0)
        controller.newSplitView(nil)
        #expect(root.emptyPane == 1)
        if lift { controller.noteScrollGesture(try fingers(4), inPane: 1) }
        controller.commandBar.debugEscape()
        #expect(root.barOffset == part)
        controller.settleAutohide()
        #expect(root.barOffset == (lift ? 0 : part))
    }

    /// The bar's travel takes its part of the scroll: the page scrolls back by it, and that scroll back is not the
    /// person's, so the page's own movement is what moves the bar.
    @Test func thePagesOwnMovementMovesTheBar() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("own-movement")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: 10, by: 10, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == 10)
        // The scroll back to the top that the travel took: no movement of the person's, and not a trip to the top.
        controller.pageScrolled(to: 0, by: 0, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == 10)
        controller.pageScrolled(to: 10, by: 10, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == 20)
    }

    /// The pointer at the window's top brings the bar back; lower down it leaves it away.
    @Test func thePointerAtTheTopBringsTheBarBack() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("pointer-top")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let travel = root.autohideTravel(at: 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false)
        controller.pointerMoved(to: NSPoint(x: 450, y: 40))
        #expect(root.autohideOffset(at: 0) == travel)
        controller.pointerMoved(to: NSPoint(x: 450, y: 2))
        #expect(root.autohideOffset(at: 0) == 0)
    }

    @Test func theTopEdgeKeepsTheFramedBarThroughMomentum() throws {
        try withBorderless(false) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let (controller, manager, _) = autohideWindow("framed-edge")
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            let travel = root.autohideTravel(at: 0)
            let edge = NSPoint(x: root.topBarFrame.midX, y: 2)
            let page = NSPoint(x: edge.x, y: root.topBarFrame.maxY + 1)
            try #require(root.topBarFrame.minY > edge.y)
            controller.debugPointerInWindow = root.convert(page, to: nil)
            controller.pageScrolled(to: 0, trusted: true, editing: false)
            controller.pageScrolled(to: travel * 2, trusted: true, editing: false)
            try #require(root.autohideOffset(at: 0) == travel)
            controller.debugPointerInWindow = root.convert(edge, to: nil)
            controller.pointerMoved(to: edge)
            try #require(root.autohideOffset(at: 0) == 0)
            controller.noteScrollGesture(try fingers(0, momentum: 2), inPane: 0)
            controller.pageScrolled(to: travel * 3, trusted: true, editing: false)
            #expect(root.autohideOffset(at: 0) == 0)
            controller.debugPointerInWindow = root.convert(page, to: nil)
            controller.pageScrolled(to: travel * 4, trusted: true, editing: false)
            #expect(root.autohideOffset(at: 0) == travel)
        }
    }

    /// The root view's own mouse-move handling also brings the bar back, without the window's event monitor.
    @Test func theRootViewsPointerMoveBringsTheBarBack() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("root-pointer-top")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let travel = root.autohideTravel(at: 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == travel)
        let location = root.convert(NSPoint(x: 450, y: 2), to: nil)
        let event = try #require(NSEvent.mouseEvent(with: .mouseMoved, location: location, modifierFlags: [],
                                                    timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: controller.window?.windowNumber ?? 0,
                                                    context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
        root.mouseMoved(with: event)
        #expect(root.autohideOffset(at: 0) == 0)
    }

    /// Another tab is shown with its bar there, whatever the last one's scroll did.
    @Test func switchingTabsBringsTheBarBack() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, tab) = autohideWindow("switch-a")
        defer { controller.window?.close(); manager.invalidate() }
        let other = Tab(url: URL(string: "https://example.com/switch-b")!, title: "B", spaceID: tab.spaceID)
        manager.adopt([other], in: tab.spaceID)
        manager.select(tab)
        let root = controller.root
        let travel = root.autohideTravel(at: 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false, tab: tab)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false, tab: tab)
        #expect(root.autohideOffset(at: 0) == travel)
        manager.select(other)
        #expect(root.autohideOffset(at: 0) == 0)
    }

    /// A bar left part way out when the scroll stops goes to the nearer end; a finger still on the trackpad keeps it.
    @Test func aBarLeftPartWayOutSettles() throws {
        #expect(BrowserWindowController.settledOffset(10, travel: 50) == 0)
        #expect(BrowserWindowController.settledOffset(25, travel: 50) == 50)
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("settle")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let travel = root.autohideTravel(at: 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: travel / 4, trusted: true, editing: false)
        controller.settleAutohide()
        #expect(root.autohideOffset(at: 0) == 0)
        controller.pageScrolled(to: travel, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == travel * 3 / 4)
        // Fingers still down: it stays where they left it.
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0))
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: 1)
        controller.noteScrollGesture(try #require(NSEvent(cgEvent: cg)), inPane: 0)
        controller.settleAutohide()
        #expect(root.autohideOffset(at: 0) == travel * 3 / 4)
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: 4)
        controller.noteScrollGesture(try #require(NSEvent(cgEvent: cg)), inPane: 0)
        controller.settleAutohide()
        #expect(root.autohideOffset(at: 0) == travel)
    }

    /// The trackpad's word that fingers started (1), moved (2), lifted (4) or rest on it before they move (128).
    private func fingers(_ phase: Int64, momentum: Int64 = 0) throws -> NSEvent {
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 0, wheel2: 0, wheel3: 0))
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        return try #require(NSEvent(cgEvent: cg))
    }

    @Test func aScrollBarReleaseSettlesWithoutAnotherScroll() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, tab) = autohideWindow("drag-release")
        defer { controller.window?.close(); manager.invalidate() }
        let page = try await loadRows(in: tab)
        controller.debugPointerInWindow = NSPoint(x: 450, y: 100)
        controller.pageScrolled(to: 0, trusted: false, editing: false, tab: tab)
        controller.pageScrolled(to: 8, trusted: true, editing: false, dragging: true, tab: tab)
        controller.settleAutohide()
        let root = controller.root
        try #require(root.autohideOffset(at: 0) == 8)
        _ = try await page.callAsyncJavaScript("""
            window.webkit.messageHandlers.\(ScrollMessages.messageName).postMessage({dragEnded: true});
            """, arguments: [:], in: nil, contentWorld: .defaultClient)
        for _ in 0..<100 where root.autohideOffset(at: 0) != 0 { try await Task.sleep(for: .milliseconds(10)) }
        #expect(root.autohideOffset(at: 0) == 0)
    }

    @Test func theFirstScrollReportKeepsTheTrackpadGesture() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, tab) = autohideWindow("first-gesture")
        defer { controller.window?.close(); manager.invalidate() }
        let page = try await loadRows(in: tab)
        controller.debugPointerInWindow = NSPoint(x: 450, y: 100)
        controller.noteScrollGesture(try fingers(1), inPane: 0)
        // No change event before the pause. The first two reports arrive while the fingers rest.
        _ = try await page.callAsyncJavaScript("""
            const handler = window.webkit.messageHandlers.\(ScrollMessages.messageName);
            handler.postMessage({y: 0, dy: 0, trusted: true});
            handler.postMessage({y: 8, dy: 8, trusted: true});
            """, arguments: [:], in: nil, contentWorld: .defaultClient)
        let root = controller.root
        for _ in 0..<100 where root.autohideOffset(at: 0) == 0 { try await Task.sleep(for: .milliseconds(10)) }
        try #require(root.autohideOffset(at: 0) == 8)
        controller.settleAutohide()
        #expect(root.autohideOffset(at: 0) == 8)
        controller.noteScrollGesture(try fingers(4), inPane: 0)
        controller.settleAutohide()
        #expect(root.autohideOffset(at: 0) == 0)
    }

    @Test func momentumKeepsTheBarFromSettlingBetweenPageReports() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, tab) = autohideWindow("momentum")
        defer { controller.window?.close(); manager.invalidate() }
        // Committing a new document brings the bar back. Start the gesture on a loaded page.
        let page = try await loadRows(in: tab)
        try #require(try await page.evaluateJavaScript("!!document.getElementById('r399')") as? Bool == true)
        let root = controller.root
        controller.debugPointerInWindow = NSPoint(x: 450, y: 100)
        let travel = root.autohideTravel(at: 0)
        let part = travel * 3 / 4
        controller.noteScrollGesture(try fingers(1), inPane: 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: part, trusted: true, editing: false)
        try #require(root.autohideOffset(at: 0) == part)
        controller.noteScrollGesture(try fingers(4), inPane: 0)
        let glide = try fingers(0, momentum: 2)
        try #require(glide.momentumPhase == .changed)
        for _ in 0..<8 {
            controller.noteScrollGesture(glide, inPane: 0)
            try await Task.sleep(for: .seconds(BrowserWindowController.autohideSettleDelay / 5))
        }
        #expect(root.autohideOffset(at: 0) == part)
        // No final event reaches the window when the pointer moves away.
        for _ in 0..<100 where root.autohideOffset(at: 0) != travel { try await Task.sleep(for: .milliseconds(10)) }
        #expect(root.autohideOffset(at: 0) == travel)
    }

    /// Fingers put down to stop a gliding page, without moving, hold the bar as moving ones do (#1059).
    @Test func fingersThatOnlyRestHoldTheBar() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("rest")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let part = root.autohideTravel(at: 0) * 3 / 4
        controller.debugPointerInWindow = NSPoint(x: 450, y: 100)
        for phase: Int64 in [1, 4] { controller.noteScrollGesture(try fingers(phase), inPane: 0) }
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: part, trusted: true, editing: false)
        controller.noteScrollGesture(try fingers(128), inPane: 0)
        controller.settleAutohide()
        #expect(root.autohideOffset(at: 0) == part, "they rest on the trackpad")
        controller.noteScrollGesture(try fingers(8), inPane: 0)
        controller.settleAutohide()
        #expect(root.autohideOffset(at: 0) == root.autohideTravel(at: 0), "lifted without a scroll")
    }

    @Test func aShortReversalLeavesTheBarHidden() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, tab) = autohideWindow("reread")
        defer { controller.window?.close(); manager.invalidate() }
        controller.debugPointerInWindow = NSPoint(x: 450, y: 100)
        let root = controller.root
        let travel = root.autohideTravel(at: 0)
        func scroll(_ y: CGFloat) {
            controller.pageScrolled(to: y, trusted: true, editing: false, tab: tab)
        }
        scroll(0)
        scroll(300)
        try #require(root.autohideOffset(at: 0) == travel)
        controller.debugScrollsBack.removeAll()
        try controller.noteScrollGesture(fingers(1), inPane: 0)
        scroll(282)
        try controller.noteScrollGesture(fingers(4), inPane: 0)
        try controller.noteScrollGesture(fingers(1), inPane: 0)
        scroll(268)
        scroll(258)
        #expect(root.autohideOffset(at: 0) == travel)
        #expect(controller.debugScrollsBack.isEmpty)
        scroll(257.5)
        #expect(root.autohideOffset(at: 0) == travel - 0.5)
        scroll(250)
        #expect(root.autohideOffset(at: 0) == travel - 8)
        try controller.noteScrollGesture(fingers(4), inPane: 0)

        root.setAutohideOffset(travel, at: 0)
        try controller.noteScrollGesture(fingers(1), inPane: 0)
        scroll(219)
        #expect(root.autohideOffset(at: 0) == travel - 7)
        try controller.noteScrollGesture(fingers(4), inPane: 0)

        root.setAutohideOffset(travel, at: 0)
        let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 12, wheel2: 0, wheel3: 0))
        wheel.timestamp = 0
        controller.noteScrollGesture(try #require(NSEvent(cgEvent: wheel)), inPane: 0)
        scroll(207)
        #expect(root.autohideOffset(at: 0) == travel)
        controller.pageScrolled(to: 203, trusted: true, editing: false, key: true, tab: tab)
        #expect(root.autohideOffset(at: 0) == travel - 4)

        root.setAutohideOffset(travel, at: 0)
        controller.pageScrolled(to: 5, trusted: false, editing: false, tab: tab)
        try controller.noteScrollGesture(fingers(1), inPane: 0)
        scroll(0)
        #expect(root.autohideOffset(at: 0) == 0)
    }

    /// With the pointer resting near the window's top, the bar follows a scroll up as anywhere else, comes in under
    /// the pointer, isn't taken from under it, and left part way there slides all the way in.
    @Test(arguments: [false, true])
    func aPartShownBarUnderThePointerComesAllTheWayIn(bookmarks: Bool) throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("pointer-band")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        root.showsBookmarksBar = bookmarks
        root.layoutSubtreeIfNeeded()
        let travel = root.autohideTravel(at: 0), bottom = travel * 4
        func point(_ y: CGFloat) -> NSPoint { root.convert(NSPoint(x: 450, y: y), to: nil) }
        // Gone with the pointer lower down, which then goes to where the bar was.
        controller.debugPointerInWindow = point(travel * 3)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: bottom, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == travel)
        controller.debugPointerInWindow = point(travel - 10)
        controller.noteScrollGesture(try fingers(1), inPane: 0)
        let start = bottom - BrowserWindowController.autohideRevealDistance
        controller.pageScrolled(to: start, trusted: true, editing: false)
        controller.pageScrolled(to: start - 4, trusted: true, editing: false)
        controller.pageScrolled(to: start - 8, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == travel - 8, "the pointer is on the page, not on the bar")
        // Down to the pointer and past it.
        controller.pageScrolled(to: start - travel + 6, trusted: true, editing: false)
        controller.pageScrolled(to: start - travel + 4, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == 4)
        controller.pageScrolled(to: bottom, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == 4, "a scroll down doesn't take it from under the pointer")

        // Mostly out, with the pointer on the slice that shows.
        root.setAutohideOffset(travel * 0.6, at: 0)
        controller.debugPointerInWindow = point(travel / 4)
        controller.settleAutohide()
        #expect(root.autohideOffset(at: 0) == travel * 0.6, "fingers still down")
        controller.noteScrollGesture(try fingers(4), inPane: 0)
        controller.settleAutohide()
        #expect(root.autohideOffset(at: 0) == 0)

        // The page's very top brings it back under the pointer too.
        root.setAutohideOffset(travel * 0.6, at: 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == 0)
    }

    /// In a split the pointer is on a pane's bar only where that bar is drawn now.
    @Test func thePointerIsOnWhatShowsOfAPanesBar() {
        withBorderless(false) {
            let (row, _) = splitRoot()
            row.autohidesBar = true
            row.barHoldsAddress = true
            row.layoutSubtreeIfNeeded()
            let half = row.autohideTravel(at: 0) / 2, places = row.tileFrames.map(\.midX)
            row.setAutohideOffset(half, at: 0)
            #expect(row.autohideBarContains(NSPoint(x: places[0], y: half - 4), at: 0))
            #expect(!row.autohideBarContains(NSPoint(x: places[0], y: half + 4), at: 0))
            #expect(row.autohideBarContains(NSPoint(x: places[1], y: half + 4), at: 1))
            // Stacked, the lower pane's strip goes up past its card's top, out of sight.
            let (stacked, _) = splitRoot(vertical: true)
            stacked.autohidesBar = true
            stacked.barHoldsAddress = true
            stacked.layoutSubtreeIfNeeded()
            stacked.setAutohideOffset(10, at: 1)
            let top = stacked.secondCard.frame.minY, x = stacked.secondCard.frame.midX
            #expect(stacked.autohideBarContains(NSPoint(x: x, y: top + 4), at: 1))
            #expect(!stacked.autohideBarContains(NSPoint(x: x, y: top - 4), at: 1))
        }
    }

    /// A tall page of 10px rows in an Autohide window.
    private func loadRows(in tab: Tab) async throws -> WKWebView {
        let webView = try #require(tab.webView)
        let rows = (0..<400).map { "<div id='r\($0)' style='height:10px'></div>" }.joined()
        webView.loadHTMLString("<style>body{margin:0}</style>\(rows)", baseURL: URL(string: "https://rows.example/"))
        for _ in 0..<250 {
            try await Task.sleep(for: .milliseconds(20))
            if (try? await webView.evaluateJavaScript("!!document.getElementById('r399')")) as? Bool == true { break }
        }
        try await Task.sleep(for: .milliseconds(100))
        return webView
    }

    /// Where on the page the pointer is: the page's scroll plus the pointer's distance below the page's top.
    private func pageY(at point: NSPoint, in webView: WKWebView) async throws -> CGFloat {
        let scroll = try #require(try await webView.evaluateJavaScript("scrollY") as? Double)
        return CGFloat(scroll) + webView.convert(webView.bounds, to: nil).maxY - point.y
    }

    /// The page hands eight CSS pixels to the bar. At double zoom the bar travels sixteen points,
    /// and WebKit should give back exactly those eight pixels (#1059).
    @Test func aZoomedPageAndItsBarShareOneScroll() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, tab) = autohideWindow("zoomed-scroll")
        defer { controller.window?.close(); manager.invalidate() }
        let webView = try await loadRows(in: tab)
        webView.pageZoom = 2
        controller.debugPointerInWindow = NSPoint(x: 450, y: 300)
        controller.pageScrolled(to: 400, trusted: false, editing: false, tab: tab)
        controller.debugScrollsBack.removeAll()
        _ = try await webView.callAsyncJavaScript("""
            window.scrollTo(0, 208);
            window.webkit.messageHandlers.\(ScrollMessages.messageName).postMessage({y: window.scrollY, dy: 8, trusted: true});
            """, arguments: [:], in: nil, contentWorld: .defaultClient)
        for _ in 0..<100 where controller.debugScrollsBack.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(controller.debugScrollsBack == [-16])
        let scroll = try #require(try await webView.evaluateJavaScript("scrollY") as? Double)
        #expect(abs(scroll - 200) <= 0.5)
    }

    /// A bar settling, coming back for the pointer or for ⌘L scrolls the page by as much: the content stays put.
    @Test func aBarMovingOnItsOwnKeepsThePageUnderThePointer() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, tab) = autohideWindow("keeps-content")
        defer { controller.commandBar.dismiss(); controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let webView = try await loadRows(in: tab)
        let travel = root.autohideTravel(at: 0)
        _ = try await webView.evaluateJavaScript("scrollTo(0, 300)")
        controller.pageScrolled(to: 300, trusted: false, editing: false, tab: tab)
        root.setAutohideOffset(travel * 3 / 4, at: 0)
        let frame = webView.convert(webView.bounds, to: nil)
        let point = NSPoint(x: frame.midX, y: frame.midY)
        var was = try await pageY(at: point, in: webView)
        controller.settleAutohide()
        #expect(root.autohideOffset(at: 0) == travel)
        var now = try await pageY(at: point, in: webView)
        #expect(abs(now - was) <= 1, "settling: \(was) then \(now)")
        controller.pageScrolled(to: try #require(try await webView.evaluateJavaScript("scrollY") as? Double), trusted: false, editing: false, tab: tab)
        was = now
        controller.pointerMoved(to: NSPoint(x: 450, y: 2))
        #expect(root.autohideOffset(at: 0) == 0)
        now = try await pageY(at: point, in: webView)
        #expect(abs(now - was) <= 1, "the pointer's reveal: \(was) then \(now)")
        root.setAutohideOffset(travel, at: 0)
        controller.pageScrolled(to: try #require(try await webView.evaluateJavaScript("scrollY") as? Double), trusted: false, editing: false, tab: tab)
        was = try await pageY(at: point, in: webView)
        controller.openLocation(nil)
        #expect(root.autohideOffset(at: 0) == 0)
        now = try await pageY(at: point, in: webView)
        #expect(abs(now - was) <= 1, "⌘L: \(was) then \(now)")
    }

    /// At its end the page has just enough to scroll: the bar's room comes out of the scroll once, both ways (#1059).
    @Test func theContentStaysPutAtThePagesEnd() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, tab) = autohideWindow("page-end")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let webView = try await loadRows(in: tab)
        let travel = root.autohideTravel(at: 0), step = (travel / 2).rounded()
        let frame = webView.convert(webView.bounds, to: nil)
        let point = NSPoint(x: frame.midX, y: frame.midY)
        controller.debugPointerInWindow = point
        // Read once the page has the size the bar left it.
        func content() async throws -> CGFloat {
            for _ in 0..<250 {
                if let height = try await webView.evaluateJavaScript("innerHeight") as? Double, abs(height - webView.bounds.height) < 1 { break }
                try await Task.sleep(for: .milliseconds(20))
            }
            return try await pageY(at: point, in: webView)
        }
        _ = try await webView.evaluateJavaScript("scrollTo(0, 99999)")
        let end = try #require(try await webView.evaluateJavaScript("scrollY") as? Double)
        controller.pageScrolled(to: end - step, trusted: false, editing: false, tab: tab)
        controller.noteScrollGesture(try fingers(1), inPane: 0)
        var was = try await content()
        controller.pageScrolled(to: end, trusted: true, editing: false, tab: tab)
        #expect(root.autohideOffset(at: 0) == step)
        var now = try await content()
        #expect(abs(now - was) <= 1, "going out: \(was) then \(now)")

        root.setAutohideOffset(travel, at: 0)
        _ = try await content()
        _ = try await webView.evaluateJavaScript("scrollTo(0, 99999)")
        controller.pageScrolled(to: try #require(try await webView.evaluateJavaScript("scrollY") as? Double), trusted: false, editing: false, tab: tab)
        was = try await content()
        controller.pointerMoved(to: NSPoint(x: 450, y: 2))
        #expect(root.autohideOffset(at: 0) == 0)
        now = try await content()
        #expect(abs(now - was) <= 1, "coming in: \(was) then \(now)")
    }

    /// How far below its place, on screen, a view's slide has it start: 0 with none.
    private func slideStart(_ view: NSView) -> CGFloat {
        guard let layer = view.layer, let slide = layer.animation(forKey: "glide") as? CABasicAnimation,
              let from = (slide.fromValue as? NSValue)?.caTransform3DValue else { return 0 }
        return view.superview?.isFlipped == true ? from.m42 : -from.m42
    }

    /// The same for the page, which rides on a view of its card.
    private func pageSlideStart(_ root: BrowserRootView, _ tab: Tab) -> CGFloat? {
        guard let webView = tab.webView else { return nil }
        return root.card.debugSurface.subviews.first { webView.isDescendant(of: $0) }.map { slideStart($0) }
    }

    /// With the page at its top the bar comes in over nothing: the page slides down from where it was, no lower first
    /// (#1059).
    @Test func thePageSlidesDownWithTheBarAtItsTop() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before); Tokens.Motion.debugAnimationsOn = false }
        let (controller, manager, tab) = autohideWindow("slide-down")
        defer { controller.window?.close(); manager.invalidate() }
        Tokens.Motion.debugAnimationsOn = true
        let root = controller.root, travel = root.autohideTravel(at: 0)
        root.paintTopBar(.systemRed)
        controller.pageScrolled(to: 0, trusted: false, editing: false, tab: tab)
        root.setAutohideOffset(travel, at: 0)
        func top() -> CGFloat { root.card.frame.minY + root.card.band }
        let was = top()
        let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: 4, wheel2: 0, wheel3: 0))
        controller.noteScrollGesture(try #require(NSEvent(cgEvent: cg)), inPane: 0)
        #expect(root.autohideOffset(at: 0) == 0 && top() > was)
        #expect(pageSlideStart(root, tab) == was - top(), "it starts where it was")
    }

    /// A swipe that took the bar away and comes back to the very top slides it in with the page; a scroll up longer
    /// than what's left of the bar just brings it with it (#1059).
    @Test func theBarSlidesInAtTheVeryTop() {
        withBorderless(true) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before); Tokens.Motion.debugAnimationsOn = false }
            let (controller, manager, tab) = autohideWindow("slides-in")
            defer { controller.window?.close(); manager.invalidate() }
            Tokens.Motion.debugAnimationsOn = true
            controller.debugPointerInWindow = NSPoint(x: 450, y: 100)
            let root = controller.root, travel = root.autohideTravel(at: 0)
            root.paintTopBar(.systemRed)
            root.setAutohideOffset(travel / 4, at: 0)
            controller.pageScrolled(to: travel, trusted: false, editing: false)
            controller.pageScrolled(to: 0, trusted: true, editing: false)
            #expect(root.autohideOffset(at: 0) == 0)
            #expect(slideStart(root.topBar) == 0, "the scroll was longer than what was left")

            controller.pageScrolled(to: travel * 2, trusted: true, editing: false)
            controller.pageScrolled(to: 4, trusted: true, editing: false)
            #expect(root.autohideOffset(at: 0) == travel, "the same swipe leaves it away")
            controller.pageScrolled(to: 0, trusted: true, editing: false)
            #expect(root.autohideOffset(at: 0) == 0)
            #expect(slideStart(root.topBar) == -travel)
            #expect(pageSlideStart(root, tab) == -travel)
        }
    }

    /// The bar slides as the page does, from where it was to its place: a scroll that catches it on the way moves its
    /// place, and what's left of both slides stays the same (#1059).
    @Test func aScrollThatCatchesASlidingBarKeepsItOnThePage() {
        withBorderless(true) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before); Tokens.Motion.debugAnimationsOn = false }
            let (controller, manager, tab) = autohideWindow("caught")
            defer { controller.window?.close(); manager.invalidate() }
            Tokens.Motion.debugAnimationsOn = true
            let root = controller.root, travel = root.autohideTravel(at: 0)
            root.paintTopBar(.systemRed)
            root.setAutohideOffset(travel, at: 0)
            root.setBarOffset(0, animated: true)
            #expect(slideStart(root.topBar) == -travel)
            #expect(pageSlideStart(root, tab) == -travel)
            // The fingers take both 10 points up while they slide.
            root.setAutohideOffset(10, at: 0)
            #expect(root.topBar.frame.minY == root.topBarFrame.minY - 10)
            #expect(slideStart(root.topBar) == -travel)
            #expect(pageSlideStart(root, tab) == -travel)
        }
    }

    /// A page pulled past its top and springing back takes the bar along; the page isn't laid out for it, and a new
    /// page, a split or Autohide turned off finds the bar in its place (#1059).
    @Test func theBarBouncesWithThePage() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, tab) = autohideWindow("bounce")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root, webView = try #require(tab.webView)
        webView.pageZoom = 0.9
        root.paintTopBar(.black)
        root.layoutSubtreeIfNeeded()
        let fill = root.card.debugPulledBand
        #expect(fill.isHidden)
        let page = webView.convert(webView.bounds, to: nil), place = root.topBarFrame.minY
        controller.pageBounced(by: 12)
        #expect(root.topBar.frame.minY == place + 12 && root.barTop == place + 12)
        #expect(root.topBar.rowTop == 0, "its buttons go with it")
        #expect(webView.convert(webView.bounds, to: nil) == page && root.autohideOffset(at: 0) == 0)
        root.needsLayout = true
        root.layoutSubtreeIfNeeded()
        #expect(root.topBar.frame.minY == place + 12, "a layout on the way leaves it there")
        for pull in [12, TopBarView.height + 10, 3.5] {
            controller.pageBounced(by: pull)
            #expect(!fill.isHidden && fill.color == root.card.debugGroundColor)
            #expect(fill.frame.height == pull && fill.frame.width == root.card.bounds.width)
            #expect(fill.frame.maxY == root.card.bounds.height - root.card.band)
            #expect(fill.hitTest(.zero) == nil)
            #expect(webView.convert(webView.bounds, to: nil) == page)
        }
        controller.pageBounced(by: 0)
        #expect(fill.isHidden)
        #expect(root.topBar.frame.minY == place)
        root.setAutohideOffset(root.autohideTravel(at: 0), at: 0)
        controller.pageBounced(by: 12)
        #expect(root.barBounce == 0, "a bar that's away stays away")
        root.setAutohideOffset(0, at: 0)

        controller.pageBounced(by: 12)
        tab.changed.send(.document)
        #expect(root.topBar.frame.minY == place, "a new page")
        controller.pageBounced(by: 12)
        root.autohidesBar = false
        #expect(root.topBar.frame.minY == place, "Autohide turned off")
        controller.pageBounced(by: 12)
        #expect(root.topBar.frame.minY == place, "a bar that's always there stays")
        root.autohidesBar = true
        controller.pageBounced(by: 12)
        let other = Tab(url: URL(string: "https://example.com/bounce/other")!, title: "B", spaceID: tab.spaceID)
        manager.adopt([other], in: tab.spaceID)
        manager.makeSplit(tab, with: other)
        manager.select(tab)
        root.setTiles(manager.split(for: tab)?.shape, animated: false)
        #expect(root.barBounce == 0, "a split")
        controller.pageBounced(by: 12)
        #expect(root.barBounce == 0)
    }

    /// The Bookmarks Bar's row, between the bar and the page, slides with them (#1059) and leaves the window with the
    /// bar's whole travel (#1100).
    @Test(arguments: [TopBarSize.full, .compact])
    func theBookmarksBarSlidesWithTheBar(size: TopBarSize) throws {
        try withTopBarSize(size) {
            withBorderless(true) {
                let before = Library.shared.snapshot
                defer { Library.shared.restore(before); Tokens.Motion.debugAnimationsOn = false }
                let (controller, manager, tab) = autohideWindow("row")
                defer { controller.window?.close(); manager.invalidate() }
                let root = controller.root
                root.showsBookmarksBar = true
                root.paintTopBar(.systemRed)
                root.layoutSubtreeIfNeeded()
                let travel = root.autohideTravel(at: 0), row = root.bookmarksBar.frame
                #expect(root.bookmarksBar.rowCenter == BookmarksBarView.chipHeight / 2)
                #expect(row.height == BookmarksBarView.chipHeight)
                #expect(travel == root.topBarFrame.maxY + BookmarksBarView.chipHeight)
                Tokens.Motion.debugAnimationsOn = true
                root.setBarOffset(travel, animated: true)
                #expect(root.bookmarksBar.frame == row.offsetBy(dx: 0, dy: -travel))
                #expect(root.bookmarksBar.frame.maxY <= root.bounds.minY + 0.5)
                #expect(slideStart(root.bookmarksBar) == travel && slideStart(root.topBar) == travel)
                #expect(pageSlideStart(root, tab) == travel)
            }
        }
    }

    /// With the Bookmarks Bar on, its row leaves the window with an Autohide bar in a framed window, with the sidebar
    /// on either side, and edge to edge; the page has the frame's room while both are away and both come back (#1100).
    @Test(arguments: [
        (TopBarSize.full, false, false), (.full, true, false), (.full, false, true), (.full, true, true),
        (.compact, false, false), (.compact, true, false), (.compact, false, true), (.compact, true, true),
    ])
    func theBookmarksRowLeavesTheWindowWithTheBar(size: TopBarSize, onRight: Bool, edgeToEdge: Bool) throws {
        try withTopBarSize(size) {
            withBorderless(edgeToEdge) {
                let before = Library.shared.snapshot
                defer { Library.shared.restore(before) }
                let (controller, manager, _) = autohideWindow("row-away")
                defer { controller.window?.close(); manager.invalidate() }
                let root = controller.root
                root.setSidebarVisible(!edgeToEdge, animated: false)
                root.setSidebarOnRight(onRight, animated: false)
                root.showsBookmarksBar = true
                root.layoutSubtreeIfNeeded()
                let inset = edgeToEdge ? 0 : Tokens.Metric.cardInset
                let shown = root.cardFrame, rowHeight = BookmarksBarView.chipHeight
                #expect(root.bookmarksBar.rowCenter == BookmarksBarView.chipHeight / 2)
                #expect(rowHeight == Tokens.Sidebar.button)
                #expect(root.bookmarksBar.frame.height == rowHeight)
                #expect(root.autohideTravel(at: 0) == root.topBarFrame.maxY + rowHeight)
                #expect(root.bookmarksBar.frame.minY == root.topBar.frame.maxY)
                #expect(root.bookmarksBar.frame.minX == root.cardFrame.minX && root.bookmarksBar.frame.width == root.cardFrame.width)
                #expect(shown.minY == inset + root.topBarGeometry.height + rowHeight)
                // The bar alone, its foot at the window's top, still leaves the row in sight.
                root.setBarOffset(root.topBarFrame.maxY, animated: false)
                root.layoutSubtreeIfNeeded()
                #expect(!root.barPutAway)
                #expect(!root.bookmarksBar.frame.intersection(root.bounds).isEmpty)
                // Its whole travel takes the row out and gives the page the frame's room.
                root.setBarOffset(root.maxBarOffset, animated: false)
                root.layoutSubtreeIfNeeded()
                #expect(root.barOffset == root.maxBarOffset && root.barPutAway && !root.barOnScreen)
                #expect(root.topBar.frame.maxY <= root.bounds.minY + 0.5)
                #expect(root.bookmarksBar.frame.maxY <= root.bounds.minY + 0.5)
                #expect(root.bookmarksBar.frame.intersection(root.bounds).height <= 0.5)
                #expect(root.bookmarksBar.frame.minX == root.cardFrame.minX && root.bookmarksBar.frame.width == root.cardFrame.width)
                #expect(root.cardFrame.minY == inset && root.card.pageFrame.minY == root.cardFrame.minY)
                #expect(root.cardFrame.height == shown.height + root.topBarGeometry.height + rowHeight)
                // Back together, exactly where they were.
                root.setBarOffset(0, animated: false)
                root.layoutSubtreeIfNeeded()
                #expect(root.bookmarksBar.frame.minY == root.topBar.frame.maxY)
                #expect(root.cardFrame.minY == root.bookmarksBar.frame.maxY)
                #expect(root.cardFrame == shown)
            }
        }
    }

    /// The Bookmarks Bar's row slides back in with the bar, from fully away to its place (#1100).
    @Test(arguments: [TopBarSize.full, .compact])
    func theBookmarksRowSlidesBackInWithTheBar(size: TopBarSize) throws {
        try withTopBarSize(size) {
            withBorderless(true) {
                let before = Library.shared.snapshot
                defer { Library.shared.restore(before); Tokens.Motion.debugAnimationsOn = false }
                let (controller, manager, tab) = autohideWindow("row-back")
                defer { controller.window?.close(); manager.invalidate() }
                let root = controller.root
                root.showsBookmarksBar = true
                root.paintTopBar(.systemRed)
                root.layoutSubtreeIfNeeded()
                let travel = root.autohideTravel(at: 0), row = root.bookmarksBar.frame
                #expect(root.bookmarksBar.rowCenter == BookmarksBarView.chipHeight / 2)
                #expect(travel == root.topBarFrame.maxY + BookmarksBarView.chipHeight)
                #expect(row.height == BookmarksBarView.chipHeight)
                root.setBarOffset(travel, animated: false)
                #expect(root.bookmarksBar.frame.maxY <= root.bounds.minY + 0.5)
                Tokens.Motion.debugAnimationsOn = true
                root.setBarOffset(0, animated: true)
                #expect(root.bookmarksBar.frame == row)
                #expect(slideStart(root.bookmarksBar) == -travel && slideStart(root.topBar) == -travel)
                #expect(pageSlideStart(root, tab) == -travel)
            }
        }
    }

    /// Reduced Motion puts the bar and the Bookmarks Bar's row away and back at once (#1100).
    @Test(arguments: [TopBarSize.full, .compact])
    func theBookmarksRowLeavesAndReturnsWithReducedMotion(size: TopBarSize) throws {
        try withTopBarSize(size) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before); Tokens.Motion.debugReduceMotion = false }
            let (controller, manager, _) = autohideWindow("row-reduce-motion")
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            root.showsBookmarksBar = true
            root.layoutSubtreeIfNeeded()
            let shownTop = root.topBar.frame, shownRow = root.bookmarksBar.frame, travel = root.autohideTravel(at: 0)
            #expect(root.bookmarksBar.rowCenter == BookmarksBarView.chipHeight / 2)
            #expect(travel == root.topBarFrame.maxY + BookmarksBarView.chipHeight)
            #expect(shownRow.height == BookmarksBarView.chipHeight)
            Tokens.Motion.debugReduceMotion = true
            root.setBarOffset(travel, animated: true)
            #expect(root.barOffset == travel)
            #expect(root.topBar.frame.maxY <= root.bounds.minY + 0.5)
            #expect(root.bookmarksBar.frame.maxY <= root.bounds.minY + 0.5)
            #expect(root.bookmarksBar.frame.intersection(root.bounds).height <= 0.5)
            root.setBarOffset(0, animated: true)
            #expect(root.barOffset == 0)
            #expect(root.topBar.frame == shownTop)
            #expect(root.bookmarksBar.frame == shownRow)
            #expect(root.bookmarksBar.frame.minY == root.topBar.frame.maxY)
            #expect(root.cardFrame.minY == root.bookmarksBar.frame.maxY)
        }
    }

    /// The page takes the Bookmarks Bar's row room as the row leaves and gives it back as it returns, so the content
    /// moves once each way (#1100).
    @Test(arguments: [TopBarSize.full, .compact])
    func thePageTakesTheBookmarksRowsRoomWithoutAJump(size: TopBarSize) throws {
        try withTopBarSize(size) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let (controller, manager, tab) = autohideWindow("row-room")
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            root.showsBookmarksBar = true
            root.layoutSubtreeIfNeeded()
            #expect(tab.webView != nil)
            let travel = root.autohideTravel(at: 0), shown = root.cardFrame
            #expect(root.bookmarksBar.rowCenter == BookmarksBarView.chipHeight / 2)
            #expect(travel == root.topBarFrame.maxY + BookmarksBarView.chipHeight)
            controller.pageScrolled(to: 300, trusted: false, editing: false, tab: tab)
            controller.debugPointerInWindow = NSPoint(x: 450, y: 100)
            controller.noteScrollGesture(try fingers(1), inPane: 0)
            controller.debugScrollsBack.removeAll()
            controller.pageScrolled(to: 300, by: travel, trusted: true, editing: false, tab: tab)
            #expect(root.autohideOffset(at: 0) == travel)
            #expect(controller.debugScrollsBack.reduce(0, +) == root.cardFrame.minY - shown.minY)
            // Back up: the page gives the row's room back, again with one compensation.
            let away = root.cardFrame.minY
            controller.noteScrollGesture(try fingers(1), inPane: 0)
            controller.debugScrollsBack.removeAll()
            controller.pageScrolled(
                to: 300, by: -travel - BrowserWindowController.autohideRevealDistance,
                trusted: true, editing: false, tab: tab)
            #expect(root.autohideOffset(at: 0) == 0)
            #expect(controller.debugScrollsBack.reduce(0, +) == root.cardFrame.minY - away)
            #expect(root.cardFrame == shown)
        }
    }

    /// Turning the Bookmarks Bar on while the bar is away keeps both away; turning it off leaves the bar away (#1100).
    @Test(arguments: [TopBarSize.full, .compact])
    func showingTheBookmarksRowWhileTheBarIsAwayKeepsBothAway(size: TopBarSize) throws {
        try withTopBarSize(size) {
            withBorderless(false) {
                let before = Library.shared.snapshot
                defer { Library.shared.restore(before) }
                let (controller, manager, _) = autohideWindow("row-toggle-away")
                defer { controller.window?.close(); manager.invalidate() }
                let root = controller.root
                root.setBarOffset(root.autohideTravel(at: 0), animated: false)
                root.layoutSubtreeIfNeeded()
                #expect(root.barPutAway)
                #expect(root.barOffset == root.topBarFrame.maxY)
                root.showsBookmarksBar = true
                root.layoutSubtreeIfNeeded()
                let row = BookmarksBarView.chipHeight
                #expect(root.bookmarksBar.rowCenter == BookmarksBarView.chipHeight / 2)
                #expect(root.barPutAway)
                #expect(root.maxBarOffset == root.topBarFrame.maxY + row)
                #expect(root.barOffset == root.maxBarOffset)
                #expect(root.bookmarksBar.frame.maxY <= root.bounds.minY + 0.5)
                #expect(root.cardFrame.minY == Tokens.Metric.cardInset)
                root.showsBookmarksBar = false
                root.layoutSubtreeIfNeeded()
                #expect(root.barPutAway)
                #expect(root.maxBarOffset == root.topBarFrame.maxY)
                #expect(root.barOffset == root.maxBarOffset)
                #expect(root.topBar.frame.maxY <= root.bounds.minY + 0.5)
            }
        }
    }

    @Test func aScrollImmediatelyAfterShowingBookmarksKeepsItsOffset() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("row-toggle-scroll")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let partial = root.maxBarOffset + 4
        root.showsBookmarksBar = true
        root.setBarOffset(partial, animated: false)
        #expect(root.barOffset == partial)
        #expect(!root.barPutAway)
    }

    /// A finger where the bar and the Bookmarks Bar's row went brings them back (#1100).
    @Test(arguments: [TopBarSize.full, .compact])
    func aFingerWhereTheBarAndRowWentBringsItBack(size: TopBarSize) throws {
        try withTopBarSize(size) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let (controller, manager, _) = autohideWindow("row-touch-reveal")
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            root.showsBookmarksBar = true
            root.layoutSubtreeIfNeeded()
            let travel = root.autohideTravel(at: 0)
            #expect(root.bookmarksBar.rowCenter == BookmarksBarView.chipHeight / 2)
            #expect(travel == root.topBarFrame.maxY + BookmarksBarView.chipHeight)
            root.setBarOffset(travel, animated: false)
            let whereRowWas = NSPoint(x: 450, y: travel - 4)
            #expect(root.isWhereBarWent(whereRowWas))
            root.fingerLanded(at: whereRowWas)
            #expect(root.barOffset == 0)
        }
    }

    /// A bar that slides on its own gives its page the new size once: every size is a layout of the website (#1059).
    @Test func aSlidingBarSizesItsPageOnce() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before); Tokens.Motion.debugAnimationsOn = false }
        let (controller, manager, tab) = autohideWindow("sized-once")
        defer { controller.window?.close(); manager.invalidate() }
        Tokens.Motion.debugAnimationsOn = true
        let root = controller.root, webView = try #require(tab.webView)
        root.paintTopBar(.systemRed)
        root.layoutSubtreeIfNeeded()
        var heights: [CGFloat] = [], last = webView.frame.height
        webView.postsFrameChangedNotifications = true
        let watch = NotificationCenter.default.addObserver(forName: NSView.frameDidChangeNotification, object: webView, queue: nil) { _ in
            MainActor.assumeIsolated {
                if webView.frame.height != last { last = webView.frame.height; heights.append(last) }
            }
        }
        defer { NotificationCenter.default.removeObserver(watch) }
        root.setBarOffset(root.autohideTravel(at: 0), animated: true)
        #expect(heights.count == 1, "\(heights)")
        root.setBarOffset(0, animated: true)
        #expect(heights.count == 2, "\(heights)")
    }

    /// A developer viewport is centered in the room left by the bar. Measure the WebKit view
    /// itself so a shared mistake in layout and compensation cannot make this check pass.
    @Test(arguments: [
        (TopBarSize.full, false, false), (.full, true, false), (.full, false, true), (.full, true, true),
        (.compact, false, false), (.compact, true, false), (.compact, false, true), (.compact, true, true),
    ])
    func openLocationKeepsACenteredPageStill(size: TopBarSize, borderless: Bool, bookmarks: Bool) throws {
        try withTopBarSize(size) {
            try withBorderless(borderless) {
                let before = Library.shared.snapshot
                defer { Library.shared.restore(before); Tokens.Motion.debugAnimationsOn = false }
                let (controller, manager, tab) = autohideWindow("centered-location")
                defer { controller.commandBar.dismiss(); controller.window?.close(); manager.invalidate() }
                let root = controller.root, webView = try #require(tab.webView)
                controller.debugPointerInWindow = NSPoint(x: 450, y: 300)
                root.showsBookmarksBar = bookmarks
                root.card.pageSize = CGSize(width: 320, height: 201)
                root.layoutSubtreeIfNeeded()
                let shownCard = root.cardFrame
                if bookmarks {
                    #expect(root.bookmarksBar.rowCenter == BookmarksBarView.chipHeight / 2)
                    #expect(root.bookmarksBar.frame.height == BookmarksBarView.chipHeight)
                }
                controller.pageScrolled(to: 300, trusted: false, editing: false, tab: tab)
                func top() -> CGFloat { webView.convert(webView.bounds, to: root).minY }
                let shown = top()
                controller.pageScrolled(to: 420, by: 120, trusted: true, editing: false, tab: tab)
                let hidden = top()
                #expect(root.autohideOffset(at: 0) == root.autohideTravel(at: 0))
                let cardHeightChange = root.cardFrame.height - shownCard.height
                let half = cardHeightChange / 2
                #expect(cardHeightChange > 0)
                #expect(shown > hidden)
                #expect(abs((shown - hidden) - half) <= 1, "centered page moves half the card's change: \(shown - hidden) vs \(half)")
                #expect(controller.debugScrollsBack.reduce(0, +) == hidden - shown)

                controller.debugScrollsBack.removeAll()
                Tokens.Motion.debugAnimationsOn = true
                controller.openLocation(nil)
                #expect(top() == shown)
                #expect(controller.debugScrollsBack.reduce(0, +) == shown - hidden)
                #expect(pageSlideStart(root, tab) == 0)
            }
        }
    }

    /// Framed, the bar goes further than the page: up out of the window, past the card's top. The page scrolls back by
    /// its own move, not the bar's, so the content follows the fingers to the bar's last point too (#1059).
    @Test(arguments: [false, true]) func thePageScrollsBackByItsOwnMove(split: Bool) throws {
        try withBorderless(false) {
            let before = Library.shared.snapshot
            defer { Library.shared.restore(before) }
            let (controller, manager, tab) = autohideWindow("own-move")
            defer { controller.window?.close(); manager.invalidate() }
            let root = controller.root
            if split {
                let other = Tab(url: URL(string: "https://example.com/own-move/other")!, title: "B", spaceID: tab.spaceID)
                manager.adopt([other], in: tab.spaceID)
                manager.makeSplit(tab, with: other)
                manager.select(tab)
                root.setTiles(manager.split(for: tab)?.shape, animated: false)
                root.showsTopBar = true
                root.barHoldsAddress = true
                root.autohidesBar = true
                root.layoutSubtreeIfNeeded()
            }
            #expect((root.tiles != nil) == split && tab.webView != nil)
            let travel = root.autohideTravel(at: 0)
            #expect(travel == TopBarView.height + inset)
            func top() -> CGFloat { root.card.frame.minY + root.card.band }
            controller.pageScrolled(to: 300, trusted: false, editing: false, tab: tab)
            controller.debugPointerInWindow = NSPoint(x: 450, y: 100)
            for way: CGFloat in [1, -1] {
                controller.noteScrollGesture(try fingers(1), inPane: 0)
                if way < 0 {
                    controller.pageScrolled(to: 300, by: -BrowserWindowController.autohideRevealDistance,
                                            trusted: true, editing: false, tab: tab)
                    #expect(root.autohideOffset(at: 0) == travel)
                }
                for step in 1...4 {
                    let was = top()
                    controller.debugScrollsBack.removeAll()
                    controller.pageScrolled(to: 300, by: way * travel / 4, trusted: true, editing: false, tab: tab)
                    #expect(controller.debugScrollsBack.reduce(0, +) == top() - was, "\(way) \(step): the content moves once")
                }
                #expect(root.autohideOffset(at: 0) == (way > 0 ? travel : 0))
            }
            // Half-point reports still move the bar. Their compensation must add up too.
            controller.debugScrollsBack.removeAll()
            for _ in 0..<10 {
                controller.pageScrolled(to: 300, by: 0.5, trusted: true, editing: false, tab: tab)
            }
            #expect(root.autohideOffset(at: 0) == 5)
            #expect(controller.debugScrollsBack.reduce(0, +) == -5)
            controller.pageScrolled(to: 300, by: -4.5, trusted: true, editing: false, tab: tab)
            controller.noteScrollGesture(try fingers(4), inPane: 0)
            controller.settleAutohide()
            #expect(root.autohideOffset(at: 0) == 0)
            #expect(controller.debugScrollsBack.reduce(0, +) == 0)
            // Sliding on its own.
            controller.noteScrollGesture(try fingers(4), inPane: 0)
            root.setAutohideOffset(travel * 3 / 4, at: 0)
            let was = top()
            controller.debugScrollsBack.removeAll()
            controller.settleAutohide()
            #expect(root.autohideOffset(at: 0) == travel)
            #expect(controller.debugScrollsBack.reduce(0, +) == top() - was)
        }
    }

    /// At the page's top the bar's move takes the content with it; the page is given a move where the pointer is.
    @Test func aPageMovedUnderAStillPointerHearsWhereItIs() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, tab) = autohideWindow("hover-follows")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let webView = try await loadRows(in: tab)
        let travel = root.autohideTravel(at: 0)
        controller.pageScrolled(to: 0, trusted: false, editing: false, tab: tab)
        root.setAutohideOffset(travel * 3 / 4, at: 0)
        let frame = webView.convert(webView.bounds, to: nil)
        let point = NSPoint(x: frame.midX, y: frame.midY)
        controller.debugPointerInWindow = point
        let was = try await pageY(at: point, in: webView)
        controller.settleAutohide()
        let now = try await pageY(at: point, in: webView)
        #expect(abs(now - was - travel / 4) <= 1, "nothing to scroll back at the top: the content moves")
        for _ in 0..<100 where controller.debugPageMoves.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(controller.debugPageMoves.count == 1)
        #expect(controller.debugPageMoves.first?.page === webView && controller.debugPageMoves.first?.at == point)
        // Holding a button suppresses hover even when the pointer is over the page.
        controller.debugPageMoves.removeAll()
        controller.debugPointerPressed = true
        controller.refreshPageHover()
        #expect(controller.debugPageMoves.isEmpty)
        controller.debugPointerPressed = false
        controller.refreshPageHover()
        #expect(controller.debugPageMoves.count == 1)
        // Over the sidebar, not the page: the page isn't given one.
        controller.debugPageMoves.removeAll()
        controller.debugPointerInWindow = NSPoint(x: frame.minX - 20, y: frame.midY)
        controller.refreshPageHover()
        #expect(controller.debugPageMoves.isEmpty)
        // A bar the pointer brings back, the page's place under it kept: it's given one there too.
        controller.debugPointerInWindow = point
        controller.pageScrolled(to: 200, trusted: false, editing: false, tab: tab)
        _ = try await webView.evaluateJavaScript("scrollTo(0, 200)")
        controller.pointerMoved(to: NSPoint(x: 450, y: 2))
        for _ in 0..<100 where controller.debugPageMoves.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        #expect(controller.debugPageMoves.first?.page === webView && controller.debugPageMoves.first?.at == point)
    }

    /// The Whole Screen owns the bar: Autohide stands down while it lasts, with the bar's offset gone.
    @Test func theWholeScreenSuppressesAutohide() {
        let before = Library.shared.snapshot
        let place = BrowserRootView.addressBarPlace
        defer { Library.shared.restore(before); BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .autohide
        let (controller, manager, tab) = autohideWindow("immersive")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        controller.placeAddress()
        let travel = root.autohideTravel(at: 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false, tab: tab)
        controller.pageScrolled(to: travel / 2, trusted: true, editing: false, tab: tab)
        #expect(root.autohideOffset(at: 0) == travel / 2)
        root.isImmersive = true
        controller.placeAddress()
        #expect(!root.autohidesBar && root.autohideOffset(at: 0) == 0)
        controller.pageScrolled(to: travel * 3, trusted: true, editing: false, tab: tab)
        controller.pointerMoved(to: NSPoint(x: 450, y: 2))
        controller.settleAutohide()
        #expect(root.autohideOffset(at: 0) == 0, "no follow while the page has the screen")
    }

    /// Leaving The Whole Screen gives Autohide back from a clean start: the bar there, the next scroll down its own.
    @Test func leavingTheWholeScreenRestoresAutohide() {
        let before = Library.shared.snapshot
        let place = BrowserRootView.addressBarPlace
        defer { Library.shared.restore(before); BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .autohide
        let (controller, manager, tab) = autohideWindow("leave-immersive")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        controller.placeAddress()
        let travel = root.autohideTravel(at: 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false, tab: tab)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false, tab: tab)
        #expect(root.autohideOffset(at: 0) == travel)
        root.isImmersive = true
        controller.placeAddress()
        controller.pageScrolled(to: travel * 5, trusted: true, editing: false, tab: tab)
        root.isImmersive = false
        controller.placeAddress()
        #expect(root.autohidesBar && root.autohideOffset(at: 0) == 0)
        // The first report after is only a starting place; the next one moves the bar from there, unlocked.
        controller.pageScrolled(to: travel * 5, trusted: true, editing: false, tab: tab)
        #expect(root.autohideOffset(at: 0) == 0)
        controller.pageScrolled(to: travel * 5 + 10, trusted: true, editing: false, tab: tab)
        #expect(root.autohideOffset(at: 0) == 10)
    }

    /// Only the shown page reports its scrolls, and only with Autohide on; the page script sends nothing otherwise.
    @Test func scrollReportsOnlyWithAutohide() throws {
        let before = Library.shared.snapshot
        let place = BrowserRootView.addressBarPlace
        defer { Library.shared.restore(before); BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .always
        let (controller, manager, tab) = autohideWindow("reports")
        defer { controller.window?.close(); manager.invalidate() }
        controller.placeAddress()
        #expect(controller.debugScrollReporters.isEmpty)
        BrowserRootView.addressBarPlace = .autohide
        controller.placeAddress()
        if let webView = tab.webView { #expect(controller.debugScrollReporters == [webView]) }
        BrowserRootView.addressBarPlace = .off
        controller.placeAddress()
        #expect(controller.debugScrollReporters.isEmpty)

        // The script itself, run against a stand-in page: silent until the window turns it on.
        let context = try #require(JSContext())
        context.evaluateScript("""
        var handlers = {}, posted = [], frames = [];
        var window = this;
        var document = { documentElement: { clientWidth: 800 }, activeElement: null };
        document.scrollingElement = document.documentElement;
        window.scrollY = 0;
        window.addEventListener = function (type, f) { handlers[type] = f; };
        window.removeEventListener = function (type, f) { if (handlers[type] === f) delete handlers[type]; };
        var requestAnimationFrame = function (f) { frames.push(f); return frames.length; };
        var flush = function () { var q = frames; frames = []; q.forEach(function (f) { f(); }); };
        window.webkit = { messageHandlers: { \(ScrollMessages.messageName): { postMessage: function (m) { posted.push(m); } } } };
        """)
        context.evaluateScript(ScrollMessages.script.source)
        #expect(context.evaluateScript("Object.keys(handlers).length").toInt32() == 0, "no listeners until Autohide is on")
        #expect(context.evaluateScript("posted.length").toInt32() == 0)
        context.evaluateScript("window.__zigzagAutohide = true; window.scrollY = 60; handlers.scroll({ target: document }); flush();")
        #expect(context.evaluateScript("posted.length").toInt32() == 1)
        #expect(context.evaluateScript("posted[0].dy").toInt32() == 0, "turned on, the first report is a starting place")
        context.evaluateScript("window.scrollY = 75; handlers.scroll({ target: document }); flush();")
        #expect(context.evaluateScript("posted[1].dy").toInt32() == 15)
        // Pulled past its top, the page is at its top for the bar's travel, and says how far past it is.
        context.evaluateScript("window.scrollY = -9; handlers.scroll({ target: document }); flush();")
        #expect(context.evaluateScript("posted[2].over").toInt32() == 9 && context.evaluateScript("posted[2].y").toInt32() == 0)
        #expect(context.evaluateScript("posted[1].over").toInt32() == 0)
        // Release after the last frame, or outside the window before it. An element losing
        // focus within the page is neither, and navigation drops any outstanding movement.
        context.evaluateScript("""
        function drag() {
            posted = [];
            handlers.mousedown({ isTrusted: true, target: document.documentElement });
            window.scrollY += 20;
            handlers.scroll({ target: document });
        }
        drag(); flush(); handlers.blur({ isTrusted: true, target: document.documentElement });
        """)
        #expect(context.evaluateScript("posted.length === 1 && posted[0].dragging").toBool())
        context.evaluateScript("handlers.mouseup({ isTrusted: true }); flush()")
        #expect(context.evaluateScript("posted.length === 2 && posted[1].dragEnded").toBool())
        context.evaluateScript("drag(); handlers.blur({ isTrusted: true, target: window }); flush()")
        #expect(context.evaluateScript("posted.length === 2 && posted[0].dragging && posted[1].dragEnded").toBool())
        context.evaluateScript("drag(); handlers.pagehide(); flush()")
        #expect(context.evaluateScript("posted.length").toInt32() == 0)
        context.evaluateScript("window.__zigzagAutohide = false")
        #expect(context.evaluateScript("Object.keys(handlers).length").toInt32() == 0, "off again, the listeners go")

        // The window may turn reports on as the page commits, before this document's script has run: that setting is
        // kept, and the listeners are on without another word from the controller.
        let early = try #require(JSContext())
        early.evaluateScript("""
        var handlers = {}, posted = [], frames = [];
        var window = this;
        var document = { documentElement: { clientWidth: 800 }, activeElement: null };
        document.scrollingElement = document.documentElement;
        window.scrollY = 0;
        window.addEventListener = function (type, f) { handlers[type] = f; };
        window.removeEventListener = function (type, f) { if (handlers[type] === f) delete handlers[type]; };
        var requestAnimationFrame = function (f) { frames.push(f); return frames.length; };
        var flush = function () { var q = frames; frames = []; q.forEach(function (f) { f(); }); };
        window.webkit = { messageHandlers: { \(ScrollMessages.messageName): { postMessage: function (m) { posted.push(m); } } } };
        window.__zigzagAutohide = true;
        """)
        early.evaluateScript(ScrollMessages.script.source)
        #expect(early.evaluateScript("Object.keys(handlers).length").toInt32() > 0, "reports already on keep their listeners")
        early.evaluateScript("window.scrollY = 60; handlers.scroll({ target: document }); flush();")
        #expect(early.evaluateScript("posted.length").toInt32() == 1)
    }

    /// ⌘L brings the bar back to edit the address there, and the next scroll down can take it again.
    @Test func openLocationBringsTheBarBack() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("open-location")
        defer { controller.commandBar.dismiss(); controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let travel = root.autohideTravel(at: 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == travel)
        controller.openLocation(nil)
        #expect(root.autohideOffset(at: 0) == 0)
        // While the address is being edited the bar stays.
        controller.pageScrolled(to: travel * 3, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == 0)
        controller.commandBar.dismiss()
        controller.pageScrolled(to: travel * 3 + 10, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == 10)
    }

    /// From Passwords or Import, ⌘L goes to the browser window and brings its bar back too. Again, the address being
    /// edited there stays.
    @Test func openLocationFromAnotherWindowBringsTheBarBack() throws {
        let windows = WindowManager.shared
        let controller = windows.newWindow(url: URL(string: "http://127.0.0.1:9/"), showCommandBar: false, placement: .behind)
        windows.debugTarget = controller
        // Away from the pointer, which holds the bar out.
        controller.window?.setFrameOrigin(NSPoint(x: -6000, y: 200))
        defer {
            controller.commandBar.dismiss()
            windows.debugTarget = nil
            controller.window?.close()
            windows.forgetClosedForTesting()
        }
        let root = controller.root, app = try #require(NSApp.delegate as? AppDelegate)
        autohideBar(of: root)
        let travel = root.autohideTravel(at: 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == travel)
        app.openLocation(nil)
        #expect(root.autohideOffset(at: 0) == 0)
        #expect(controller.commandBar.isVisible && controller.commandBar.mode == .editCurrent)
        app.openLocation(nil)
        #expect(controller.commandBar.isVisible)
    }

    /// With the page already at its top, a scroll up has nothing to report: the wheel itself brings the bar back.
    @Test func aScrollUpAtThePagesTopBringsTheBarBack() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("top-wheel")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let travel = root.autohideTravel(at: 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == travel)
        // The page takes itself to the top: the bar stays away.
        controller.pageScrolled(to: 0, trusted: false, editing: false)
        #expect(root.autohideOffset(at: 0) == travel)
        func wheel(_ dy: Int32) throws -> NSEvent {
            let cg = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: dy, wheel2: 0, wheel3: 0))
            return try #require(NSEvent(cgEvent: cg))
        }
        controller.noteScrollGesture(try wheel(-4), inPane: 0)
        #expect(root.autohideOffset(at: 0) == travel, "a scroll down there leaves it")
        controller.noteScrollGesture(try wheel(4), inPane: 0)
        #expect(root.autohideOffset(at: 0) == 0)
    }

    /// In full screen the pointer at the screen's top brings down the menu bar only; the address bar does not follow.
    @Test func fullScreenGivesTheScreenTopToTheMenuBar() {
        for height: CGFloat in [32, 52] {
            let bar = NSRect(x: 220, y: 0, width: 800, height: height)
            func reveals(_ x: CGFloat, _ y: CGFloat) -> Bool {
                BrowserWindowController.inFullScreenRevealBand(NSPoint(x: x, y: y), bar: bar)
            }
            #expect(!reveals(400, 0))
            #expect(!reveals(400, height - 1))
            #expect(!reveals(100, height + 2))
            #expect(reveals(400, height + 2))
            #expect(!reveals(400, height + 12))
        }
    }

    /// Full screen: an Autohide bar that was away returns with AppKit's title bar and traffic lights, and goes away
    /// with them again when they do (#1083).
    @Test func fullScreenTitlebarBringsAutohideBarWithIt() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("fullscreen-titlebar")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let travel = root.autohideTravel(at: 0)
        #expect(travel > 0)
        root.setAutohideOffset(travel, at: 0)
        #expect(root.barPutAway && !root.barOnScreen)
        controller.fullScreenTitlebarVisibilityChanged(true)
        #expect(root.autohideOffset(at: 0) == 0)
        #expect(root.barOnScreen)
        controller.fullScreenTitlebarVisibilityChanged(false)
        #expect(root.autohideOffset(at: 0) == travel)
        #expect(root.barPutAway && !root.barOnScreen)
    }

    @Test func aFailedFullScreenExitRestoresTheBarWhenTheLightsLeave() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("fullscreen-titlebar-exit")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root, window = controller.browserWindow
        let travel = root.autohideTravel(at: 0)
        root.setAutohideOffset(travel, at: 0)
        try #require(root.barPutAway)
        window.fullScreenPhase = .fullScreen
        controller.fullScreenTitlebarVisibilityChanged(true)
        try #require(root.autohideOffset(at: 0) == 0)

        controller.windowWillExitFullScreen(Notification(name: NSWindow.willExitFullScreenNotification, object: window))
        // AppKit can move the lights offscreen before it knows whether the exit will finish.
        window.titlebarVisibilityChanged(true)
        window.titlebarVisibilityChanged(false)
        #expect(root.autohideOffset(at: 0) == 0)
        controller.windowDidFailToExitFullScreen(window)
        #expect(root.autohideOffset(at: 0) == travel)
    }

    @Test(arguments: [false, true])
    func onlyActualScrollingKeepsTheBarAfterATemporaryReveal(moved: Bool) {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("fullscreen-titlebar-scroll")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        controller.debugPointerInWindow = NSPoint(x: 450, y: 100)
        controller.pageScrolled(to: 500, trusted: false, editing: false)
        let travel = root.autohideTravel(at: 0)
        root.setAutohideOffset(travel, at: 0)
        controller.fullScreenTitlebarVisibilityChanged(true)
        // The browser compensates for the bar's height. WebKit reports a new y but no page movement.
        let delta: CGFloat = moved ? -20 : 0
        controller.pageScrolled(to: 500 - travel + delta, by: delta, trusted: true, editing: false)
        controller.fullScreenTitlebarVisibilityChanged(false)
        #expect(root.autohideOffset(at: 0) == (moved ? 0 : travel))
    }

    @Test func swappingPanesDuringATitlebarRevealDoesNotHideTheOtherPagesBar() throws {
        let before = Library.shared.snapshot
        let place = BrowserRootView.addressBarPlace
        defer { Library.shared.restore(before); BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .autohide
        let (controller, manager, tab) = autohideWindow("titlebar-swap")
        defer { controller.window?.close(); manager.invalidate() }
        let other = Tab(url: URL(string: "https://example.com/other")!, title: "B", spaceID: tab.spaceID)
        manager.adopt([other], in: tab.spaceID)
        manager.makeSplit(tab, with: other)
        manager.select(tab)
        let root = controller.root
        try #require(controller.paneIndex(of: tab) == 0 && root.autohidePaneCount == 2)
        root.setAutohideOffset(root.autohideTravel(at: 0), at: 0)
        try #require(root.autohideOffset(at: 0) > 0)
        controller.fullScreenTitlebarVisibilityChanged(true)
        try #require(root.autohideOffset(at: 0) == 0)
        manager.swapSplit(for: tab)
        try #require(controller.paneIndex(of: other) == 0)
        controller.fullScreenTitlebarVisibilityChanged(false)
        #expect(root.autohideOffset(at: 0) == 0)
    }

    @Test func partiallyHiddenBarsSettleWhenTheFullScreenTitlebarLeaves() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("fullscreen-titlebar-partial")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let travel = root.autohideTravel(at: 0)
        for (offset, target) in [(travel / 4, CGFloat.zero), (travel * 3 / 4, travel)] {
            root.setAutohideOffset(offset, at: 0)
            controller.fullScreenTitlebarVisibilityChanged(true)
            controller.settleAutohide()
            controller.fullScreenTitlebarVisibilityChanged(false)
            #expect(root.autohideOffset(at: 0) == target)
        }
    }

    @Test func aClickInTheTemporarilyRevealedAddressOpensTheCommandBar() throws {
        let before = Library.shared.snapshot, place = BrowserRootView.addressBarPlace
        defer { Library.shared.restore(before); BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .autohide
        let (controller, manager, _) = autohideWindow("fullscreen-titlebar-click")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root, window = controller.browserWindow
        controller.placeAddress()
        root.setAutohideOffset(root.autohideTravel(at: 0), at: 0)
        try #require(root.barPutAway && !controller.commandBar.isVisible)
        controller.fullScreenTitlebarVisibilityChanged(true)
        root.layoutSubtreeIfNeeded()
        try #require(root.topBar.holdsAddress)
        let address = root.topBar.pill
        let point = address.convert(NSPoint(x: address.bounds.midX, y: address.bounds.midY), to: nil)
        try #require(window.debugTitlebarTarget(at: point) === address)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                       windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                                                       pressure: type == .leftMouseDown ? 1 : 0))
            window.sendEvent(event)
        }
        #expect(controller.commandBar.isVisible && controller.commandBar.mode == .editCurrent)
        controller.fullScreenTitlebarVisibilityChanged(false)
        #expect(root.barOnScreen)
        controller.commandBar.dismiss(restoringFocus: false)
    }

    @Test func aTemporaryTitlebarRevealWaitsForTheCommandBarToClose() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("fullscreen-titlebar-held")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let travel = root.autohideTravel(at: 0)
        root.setAutohideOffset(travel, at: 0)
        controller.fullScreenTitlebarVisibilityChanged(true)
        controller.commandBar.show(mode: .newTab)
        try #require(controller.commandBar.isVisible)
        controller.fullScreenTitlebarVisibilityChanged(false)
        #expect(root.autohideOffset(at: 0) == 0)
        controller.commandBar.dismiss(restoringFocus: false)
        controller.commandBarDidHide()
        #expect(root.autohideOffset(at: 0) == travel)
    }

    /// A full-screen Autohide bar the person brought back stays after AppKit's title bar goes away (#1083).
    @Test func userRevealedAutohideBarStaysAfterFullScreenTitlebarLeaves() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (controller, manager, _) = autohideWindow("fullscreen-titlebar-user")
        defer { controller.window?.close(); manager.invalidate() }
        let root = controller.root
        let travel = root.autohideTravel(at: 0)
        root.setAutohideOffset(travel, at: 0)
        controller.fullScreenTitlebarVisibilityChanged(true)
        #expect(root.autohideOffset(at: 0) == 0)
        // The person asks for the bar (⌘L, a finger or the pointer): it's theirs to keep after the title bar goes.
        controller.revealAutohide()
        controller.fullScreenTitlebarVisibilityChanged(false)
        #expect(root.autohideOffset(at: 0) == 0)
    }

    /// A finger where the bar went brings it back and does nothing else; one in the page, or on the bar, is theirs.
    @Test func aFingerWhereTheBarWentBringsItBack() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/touch-reveal")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.autohidesBar = true
        root.layoutSubtreeIfNeeded()
        let travel = root.autohideTravel(at: 0)
        #expect(travel > 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == travel)
        root.fingerLanded(at: NSPoint(x: 450, y: 300))
        #expect(root.autohideOffset(at: 0) == travel, "a finger in the page is the page's")
        root.fingerLanded(at: NSPoint(x: 450, y: travel - 4))
        #expect(root.autohideOffset(at: 0) == 0, "a finger where the bar was brings it back")
        // Partly out, a finger on what's left of the bar is the bar's.
        root.setBarOffset(travel / 2, animated: false)
        #expect(!root.isWhereBarWent(NSPoint(x: 450, y: travel / 2 - 4)))
        #expect(root.isWhereBarWent(NSPoint(x: 450, y: travel - 4)))
    }

    /// Typing in a field holds the bar where it is, including away; it must not pop back to the top on every report.
    @Test func typingInAFieldHoldsTheBarWhereItIs() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/editing")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.autohidesBar = true
        root.layoutSubtreeIfNeeded()
        let travel = root.autohideTravel(at: 0)
        #expect(travel > 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == travel)
        controller.pageScrolled(to: travel * 2.5, trusted: true, editing: true)
        #expect(root.autohideOffset(at: 0) == travel, "editing must hold it away, not pop it back")
        controller.pageScrolled(to: 0, trusted: true, editing: true)
        #expect(root.autohideOffset(at: 0) == travel, "editing holds it even at the page's top")
    }

    /// A new main-frame document starts with the bar down; a navigation change such as an SPA's pushState must not
    /// pop it back mid-scroll.
    @Test func aNewDocumentResetsTheBarButANavigationChangeDoesNot() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/document")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.autohidesBar = true
        root.layoutSubtreeIfNeeded()
        let travel = root.autohideTravel(at: 0)
        #expect(travel > 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == travel)
        tab.changed.send(.navigation)
        #expect(root.autohideOffset(at: 0) == travel, "a navigation change is not a new page")
        tab.changed.send(.document)
        #expect(root.autohideOffset(at: 0) == 0, "a new document starts with the bar down")
    }

    /// In a split, a page that loads in the pane you aren't in has its bar back; the page you're in keeps its own as
    /// it was.
    @Test(arguments: [false, true]) func aNewDocumentInTheOtherPaneBringsItsBarBack(preview: Bool) {
        let before = Library.shared.snapshot
        let place = BrowserRootView.addressBarPlace
        defer { Library.shared.restore(before); BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .autohide
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = (0..<2).map { Tab(url: URL(string: "https://example.com/other-pane/\($0)")!, title: "\($0)", spaceID: space) }
        manager.adopt(tabs, in: space)
        manager.makeSplit(tabs[0], with: tabs[1])
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let root = controller.root
        controller.placeAddress()
        controller.debugPointerInWindow = NSPoint(x: 450, y: 100)
        #expect(root.tiles != nil && root.autohidesBar)
        for i in 0..<2 {
            controller.pageScrolled(to: 0, trusted: true, editing: false, inPane: i, tab: tabs[i])
            controller.pageScrolled(to: 500, trusted: true, editing: false, inPane: i, tab: tabs[i])
            #expect(root.autohideOffset(at: i) > 0)
        }
        let own = root.autohideOffset(at: 0)
        tabs[1].changed.send(.navigation)
        #expect(root.autohideOffset(at: 1) > 0, "a navigation change is not a new page")
        if preview {
            controller.newSplitView(nil)
            #expect(root.emptyPane != nil)
        }
        tabs[1].changed.send(.document)
        if preview { controller.commandBar.debugEscape() }
        #expect(root.autohideOffset(at: 1) == 0, "the page that loaded has its bar back")
        #expect(root.autohideOffset(at: 0) == own, "the page you're in keeps its own")
    }

    /// A trackpad scroll can close the bar and lock it, but the next key scroll is a new gesture: an arrow or space
    /// back up the page brings it back.
    @Test func aKeyScrollAfterATrackpadCloseBringsTheBarBack() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/key-reveal")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.autohidesBar = true
        root.layoutSubtreeIfNeeded()
        let travel = root.autohideTravel(at: 0)
        #expect(travel > 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == travel)
        controller.pageScrolled(to: travel, trusted: true, editing: false, key: true)
        #expect(root.autohideOffset(at: 0) < travel, "a key scroll is a new gesture")
    }

    /// The page's very top always puts the bar back, even after a scroll down locked it away; an untrusted report
    /// from the page's own script still does not move it.
    @Test func theVeryTopAlwaysBringsTheBarBack() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/top-reveal")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.autohidesBar = true
        root.layoutSubtreeIfNeeded()
        let travel = root.autohideTravel(at: 0)
        #expect(travel > 0)
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        controller.pageScrolled(to: travel * 2, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == travel)
        controller.pageScrolled(to: 0, trusted: false, editing: false)
        #expect(root.autohideOffset(at: 0) == travel, "the page's own scroll to the top is not the person's")
        controller.pageScrolled(to: travel, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == travel, "the same gesture leaves it away")
        controller.pageScrolled(to: 0, trusted: true, editing: false)
        #expect(root.autohideOffset(at: 0) == 0, "the top always brings the bar back")
    }

    /// With the sidebar docked on the left, the window buttons stay in its row for the whole travel.
    @Test func aDockedSidebarKeepsTheLightsInItsRowWhileTheBarTravels() {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/docked-lights")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.autohidesBar = true
        root.setSidebarVisible(true, animated: false)
        root.setSidebarOnRight(false, animated: false)
        root.layoutSubtreeIfNeeded()
        controller.layoutTrafficLights()
        func lightTopLeft() -> NSPoint? {
            guard let window = controller.window, let close = window.standardWindowButton(.closeButton) else { return nil }
            let r = close.convert(close.bounds, to: nil)
            return NSPoint(x: r.minX, y: (window.contentView?.frame.height ?? 0) - r.maxY)
        }
        let docked = lightTopLeft()
        let travel = root.autohideTravel(at: 0)
        #expect(travel > 0)
        for offset in [travel / 2, travel] {
            root.setBarOffset(offset, animated: false)
            root.layoutSubtreeIfNeeded()
            controller.layoutTrafficLights()
            #expect(lightTopLeft() == docked, "offset \(offset)")
        }
    }

    /// With the sidebar hidden, the window buttons ride in the bar as it travels and go with it.
    @Test(arguments: [BrowserRootView.SidebarForm.hidden, .folded])
    func theLightsGoWithAnAutohideBar(_ form: BrowserRootView.SidebarForm) {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/hidden-lights")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        guard let window = controller.window as? BrowserWindow else { Issue.record("no window"); return }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        root.showsTopBar = true
        root.barHoldsAddress = true
        root.autohidesBar = true
        root.setSidebarForm(form, animated: false)
        root.layoutSubtreeIfNeeded()
        controller.layoutTrafficLights()
        #expect(!window.trafficLightsHidden)
        let shown = window.trafficLightOrigin?.y ?? 0
        let travel = root.autohideTravel(at: 0)
        root.setBarOffset(travel / 2, animated: false)
        controller.layoutTrafficLights()
        #expect(!window.trafficLightsHidden)
        #expect(abs((window.trafficLightOrigin?.y ?? 0) - (shown - travel / 2)) < 0.5, "they ride up with the bar")
        root.setBarOffset(travel, animated: false)
        controller.layoutTrafficLights()
        #expect(window.trafficLightsHidden && window.trafficLightsColumn == nil, "nothing over the page or the column's tiles while the bar is away")
        root.setBarOffset(0, animated: false)
        controller.layoutTrafficLights()
        #expect(!window.trafficLightsHidden && window.trafficLightOrigin?.y == shown)
    }

    /// A page that gives no color of its own (`underPageBackgroundColor` clear) still has a bar: its band is the
    /// card's ground, never a hole where the page would show through behind the controls. Before the page shows, the
    /// card's own ground is there (#1029), card and bar one in it, the page unseen.
    @Test func aClearPageColorLeavesTheBarItsSurface() async throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "about:blank")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        withBorderless(false) {
            root.showsTopBar = true
            root.setSidebarVisible(true, animated: false)
            root.paintTopBar(root.card.pageColor)
            root.layoutSubtreeIfNeeded()
            #expect(!tab.pageShows && tab.webView?.alphaValue == 0 && PageSurfaceTests.isSolid(root.card, for: tab))
            for dark in [false, true] {
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                #expect(PageSurfaceTests.hex(root.topBar.pageColor, dark: dark) == PageSurfaceTests.hex(root.card.debugGroundColor, dark: dark), "the bar isn't the card's ground")
                #expect(root.topBar.effectiveAppearance.isDark == dark, "the bar's ink is \(dark ? "dark on dark" : "light on light")")
            }
            controller.window?.appearance = nil
            #expect(root.card.band > 0, "the card doesn't reach up under the bar")
        }
        let start = Date()
        while !tab.pageShows, Date().timeIntervalSince(start) < 5 { try await Task.sleep(for: .milliseconds(20)) }
        try #require(tab.pageShows && !root.card.showsFrame && !root.card.showsSurface)
        tab.webView?.underPageBackgroundColor = .clear
        withBorderless(false) {
            root.showsTopBar = true
            root.barHoldsAddress = true
            root.setSidebarVisible(true, animated: false)
            root.paintTopBar(root.card.pageColor)
            root.layoutSubtreeIfNeeded()
            #expect(root.card.band > 0)
            let shown = root.card.debugSurface.layer?.backgroundColor
            #expect((shown?.alpha ?? 0) > 0.99, "the bar's band must not be see-through")
            #expect(root.topBar.pageColor?.alphaComponent ?? 0 > 0.99)
            // From light to dark it's another color, so what's drawn on the bar changes with it.
            let looks = [false, true].map { dark -> NSColor? in
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                return root.topBar.pageColor
            }
            controller.window?.appearance = nil
            #expect(looks[0] != nil && looks[0] != looks[1])
        }
        withBorderless(true) {
            root.setSidebarVisible(false, animated: false)
            root.paintTopBar(.clear)
            root.layoutSubtreeIfNeeded()
            let ground = root.card.debugSurface.layer?.backgroundColor
            #expect((ground?.alpha ?? 0) > 0.99, "the page's card must still have a ground")
        }
    }

    /// Borderless, the panes meet the bar in a straight line as ever, and the strips keep the bar's ink.
    @Test func borderlessThePanesStartUnderTheBar() {
        withBorderless(true) {
            let (root, _) = splitRoot()
            for (card, pane) in zip([root.card, root.secondCard], root.tileFrames) {
                #expect(card.frame == pane && card.band == 0 && !card.header.isOnCard)
            }
        }
    }

    /// With the address above the page, the pin star sits inside the URL pill's end (#437). The pill shows it
    /// itself, even when the field handed it over hidden, and gives the address its room back when there is
    /// nothing to pin (#444).
    @Test func thePillShowsTheStarItselfAndHidesItWithNothingToPin() {
        let pill = PaneAddressView()
        pill.hasSiteControls = false
        pill.text = "example.com"
        let star = PaneHeaderView.button("star", toolTip: "Pin Page")
        // Straight from a field that never drew it: the star's own hidden flag is still true.
        star.isHidden = true
        pill.pin = star
        pill.frame = NSRect(x: 0, y: 0, width: 220, height: Tokens.Pane.addressHeight)
        pill.layoutSubtreeIfNeeded()
        // The pill's rule, not the leftover flag, decides.
        #expect(star.superview === pill && !star.isHidden)
        #expect(star.frame.maxX <= pill.bounds.maxX - PaneAddressView.buttonInset + 0.5)
        #expect(abs(star.frame.midY - pill.bounds.midY) <= 0.5)
        // The pill's rounded end, and the field's rim pressing it too.
        #expect(star.radius == Tokens.Radius.control - PaneAddressView.buttonInset)
        #expect(star.pressOutset.top == PaneAddressView.buttonInset)
        #expect(star.pressOutset.bottom == PaneAddressView.buttonInset)
        #expect(star.pressOutset.left == 1 && star.pressOutset.right == PaneAddressView.buttonInset)
        let withStar = pill.fittingWidth
        // A new tab has nothing to pin: the star goes, and the address takes exactly its room back.
        pill.showsPin = false
        pill.layoutSubtreeIfNeeded()
        #expect(star.isHidden)
        #expect(abs(withStar - pill.fittingWidth - PaneAddressView.buttonRoom) < 0.5)
        // And it comes back when there is a page to pin again.
        pill.showsPin = true
        pill.layoutSubtreeIfNeeded()
        #expect(!star.isHidden)
        #expect(abs(pill.fittingWidth - withStar) < 0.5)
    }

    /// The address gives the star up when the pill takes it, and takes it back after.
    @Test func theAddressGivesTheStarToThePillAndBack() {
        let address = AddressView()
        address.frame = NSRect(x: 0, y: 0, width: 400, height: Tokens.Sidebar.addressHeight)
        address.setSaved(false, canSave: true)
        address.layoutSubtreeIfNeeded()
        let wide = address.buttonsWidth
        address.starInPill = true
        #expect(address.saveButton.superview == nil)
        #expect(address.buttonsWidth < wide)
        // The pill left it hidden; back in the field, on a page that can be pinned, it draws again.
        address.saveButton.isHidden = true
        address.starInPill = false
        address.layoutSubtreeIfNeeded()
        #expect(address.saveButton.superview === address)
        #expect(!address.saveButton.isHidden)
        #expect(address.buttonsWidth == wide)
        // With nothing to pin, it stays out of the field (#442).
        address.starInPill = true
        address.setSaved(false, canSave: false)
        address.saveButton.isHidden = false
        address.starInPill = false
        address.layoutSubtreeIfNeeded()
        #expect(address.saveButton.isHidden)
        #expect(address.buttonsWidth < wide)
    }

    // MARK: Autohide (#359)

    @Test func autohideIsBoundToThePagesPosition() {
        let travel = TopBarView.height + inset
        // The bar is the page's top edge: from the page's first point it travels with the page, so half the travel is
        // half the bar out. There is no dead zone to scroll through first.
        let half = AddressBarAutohide.step(offset: 0, pageDelta: travel / 2, travel: travel, locked: false)
        #expect(half.offset == travel / 2 && !half.locked)
        // Fully out and no further; reaching the end locks.
        let away = AddressBarAutohide.step(offset: 0, pageDelta: travel * 2, travel: travel, locked: false)
        #expect(away.offset == travel && away.locked)
        #expect(AddressBarAutohide.step(offset: travel, pageDelta: 50, travel: travel, locked: false).offset == travel)
        // A gesture that only opened it can bring it back at the same speed.
        #expect(AddressBarAutohide.step(offset: 20, pageDelta: -12, travel: travel, locked: false).offset == 8)
        #expect(AddressBarAutohide.step(offset: 20, pageDelta: -50, travel: travel, locked: false).offset == 0)
        // A rubber-band above the top never puts it above its place.
        #expect(AddressBarAutohide.step(offset: 0, pageDelta: -20, travel: travel, locked: false).offset == 0)
    }

    @Test func aGestureThatClosedTheBarDoesNotReopenIt() {
        let travel = TopBarView.height + inset
        let closed = AddressBarAutohide.step(offset: 0, pageDelta: travel * 2, travel: travel, locked: false)
        #expect(closed.offset == travel && closed.locked)
        // The same gesture leaves it out on the way back, however far the page comes up.
        let stillOut = AddressBarAutohide.step(offset: closed.offset, pageDelta: -travel, travel: travel,
                                               locked: closed.locked)
        #expect(stillOut.offset == travel && stillOut.locked)
        // A new gesture unlocks it: the next upward travel brings it back at the same speed.
        let reopened = AddressBarAutohide.step(offset: travel, pageDelta: -12, travel: travel, locked: false)
        #expect(reopened.offset == travel - 12 && !reopened.locked)
    }

    @Test func autohidePutsTheBarAwayAndTakesItsRoomOutOfThePage() {
        withBorderless(false) {
            let sidebar = SidebarView()
            let root = BrowserRootView(sidebar: sidebar)
            root.frame = window
            sidebar.holdsAddress = false
            root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
            root.barHoldsAddress = true
            root.autohidesBar = true
            root.showsTopBar = true
            root.layoutSubtreeIfNeeded()
            let shownPage = root.cardFrame
            let shownFavorites = sidebar.favorites.frame.minY
            #expect(root.barOnScreen && root.topBar.frame.minY == inset)

            root.setBarPutAway(true, animated: false)
            root.layoutSubtreeIfNeeded()
            #expect(root.barPutAway && !root.barOnScreen)
            // The bar sits just above the window; the page takes the row it had.
            #expect(root.topBar.frame.maxY == 0)
            // Its controls travel with it: the URL pill and the buttons don't stay over the page.
            #expect(root.topBar.convert(root.topBar.pill.frame, to: root).maxY <= 0)
            #expect(root.topBar.convert(sidebar.addressButtons[0].frame, to: root).maxY <= 0)
            #expect(root.cardFrame.minY == inset && root.cardFrame.height == shownPage.height + bar)
            // The sidebar's rows stay where they were: its top row is not under the pointer's reach any more than before.
            #expect(sidebar.favorites.frame.minY == shownFavorites)

            root.setBarPutAway(false, animated: false)
            root.layoutSubtreeIfNeeded()
            #expect(root.barOnScreen && root.cardFrame == shownPage)
            #expect(sidebar.favorites.frame.minY == shownFavorites)
        }
    }

    @Test func turningAutohideOffBringsTheBarBack() {
        withBorderless(false) {
            let sidebar = SidebarView()
            let root = BrowserRootView(sidebar: sidebar)
            root.frame = window
            sidebar.holdsAddress = false
            root.topBar.hold(buttons: sidebar.addressButtons, address: sidebar.address)
            root.barHoldsAddress = true
            root.autohidesBar = true
            root.showsTopBar = true
            root.layoutSubtreeIfNeeded()
            root.setBarPutAway(true, animated: false)
            #expect(root.barPutAway)
            // The setting goes back to Off or Always while the bar is away: the bar comes back with it.
            root.autohidesBar = false
            root.layoutSubtreeIfNeeded()
            #expect(!root.barPutAway && root.barOnScreen)
            #expect(root.topBar.frame.minY == inset)
            // The same when the address goes back to the sidebar first, as the setting changes it.
            root.autohidesBar = true
            root.setBarPutAway(true, animated: false)
            root.barHoldsAddress = false
            root.autohidesBar = false
            root.layoutSubtreeIfNeeded()
            #expect(!root.barPutAway)
        }
    }

    @Test func autohideIsOnlyForABarThatHoldsTheAddress() {
        let sidebar = SidebarView()
        let root = BrowserRootView(sidebar: sidebar)
        root.frame = window
        root.autohidesBar = true
        root.barHoldsAddress = false
        root.showsTopBar = true
        root.layoutSubtreeIfNeeded()
        root.setBarPutAway(true, animated: false)
        #expect(!root.barPutAway)
        root.barHoldsAddress = true
        root.autohidesBar = false
        root.setBarPutAway(true, animated: false)
        #expect(!root.barPutAway)
    }

    @Test func theThreeAddressBarChoicesPlaceTheBar() {
        let before = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = before }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/places")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 900, height: 600))
        defer { controller.window?.close() }
        let root = controller.root
        BrowserRootView.addressBarPlace = .off
        controller.placeAddress()
        #expect(!root.barHoldsAddress && !root.autohidesBar && !root.showsTopBar)
        BrowserRootView.addressBarPlace = .autohide
        controller.placeAddress()
        #expect(root.barHoldsAddress && root.autohidesBar && root.showsTopBar)
        BrowserRootView.addressBarPlace = .always
        controller.placeAddress()
        #expect(root.barHoldsAddress && !root.autohidesBar && root.showsTopBar)
    }

    /// ⌘L edits the address where it shows: in the bar, in the sidebar, or with neither, where the bar's address
    /// would be; never the movable bar ⌘T opens (#733).
    @Test func commandLEditsTheAddressWhereItShows() throws {
        let before = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = before }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/where")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 700))
        defer { controller.commandBar.dismiss(restoringFocus: false); controller.window?.close() }
        let root = controller.root
        let bar = controller.commandBar
        func edit() -> NSRect {
            root.layoutSubtreeIfNeeded()
            controller.openLocation(nil)
            #expect(bar.isVisible && bar.mode == .editCurrent)
            return bar.panelView.frame
        }
        func frame(_ view: NSView) -> NSRect { view.convert(view.bounds, to: root.overlay) }

        BrowserRootView.addressBarPlace = .always
        controller.placeAddress()
        var panel = edit()
        #expect(panel.minY == frame(root.topBar.pill).minY)
        bar.dismiss(restoringFocus: false)

        BrowserRootView.addressBarPlace = .off
        controller.placeAddress()
        panel = edit()
        let address = frame(controller.sidebar.address)
        #expect(panel.origin == address.origin)
        bar.dismiss(restoringFocus: false)

        root.setSidebarVisible(false, animated: false)
        panel = edit()
        let page = root.cardFrame
        #expect(panel.minY == round(root.topBarFrame.minY + TopBarView.height / 2 - Tokens.Sidebar.addressHeight / 2))
        #expect(panel.width == Tokens.Metric.commandBarWidth)
        #expect(abs(panel.midX - page.midX) <= 1)
        let field = try #require(controller.window?.firstResponder as? NSTextView)
        #expect(field.string == tab.url?.absoluteString)
        #expect(field.selectedRange == NSRange(location: 0, length: (field.string as NSString).length))
        bar.dismiss(restoringFocus: false)
        // ⌘T stays the bar over the page.
        controller.newTab(nil)
        #expect(bar.panelView.frame.minY > panel.maxY)
    }

    @Test func theOldSwitchIsAlwaysAndStillWrittenForAnOlderZigzag() throws {
        let name = "TopBarTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removeScratchSuite(name) }
        #expect(BrowserRootView.addressBarPlace(in: defaults) == .off)
        defaults.set(true, forKey: "addressAbovePage")
        #expect(BrowserRootView.addressBarPlace(in: defaults) == .always)
        BrowserRootView.setAddressBarPlace(.autohide, in: defaults)
        #expect(BrowserRootView.addressBarPlace(in: defaults) == .autohide)
        #expect(defaults.bool(forKey: "addressAbovePage"))
        BrowserRootView.setAddressBarPlace(.off, in: defaults)
        #expect(defaults.object(forKey: "addressAbovePage") as? Bool == false)
    }
}

/// The bar above the page after light turns to dark and back with its window open: drawn as a window opened in the
/// new look draws it, the Mac's switch and a space's own alike.
@MainActor @Suite(.serialized)
struct TopBarAppearanceTests {
    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    /// Waits off the main queue, so what the app sends there on a change (`DarkPages` on the Mac's) runs as it would.
    private func pump(_ seconds: TimeInterval) async { try? await Task.sleep(for: .seconds(seconds)) }

    private func render(_ view: NSView) throws -> NSBitmapImageRep {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        let layer = try #require(view.layer)
        let size = view.bounds.size
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * 2), pixelsHigh: Int(size.height * 2),
                                                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        context.scaleBy(x: 2, y: 2)
        if layer.contentsAreFlipped() || view.isFlipped {
            context.translateBy(x: 0, y: size.height)
            context.scaleBy(x: 1, y: -1)
        }
        layer.render(in: context)
        return rep
    }

    private func save(_ rep: NSBitmapImageRep, _ name: String) throws {
        let png = try #require(rep.representation(using: .png, properties: [:]))
        try FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        try png.write(to: Self.shots.appendingPathComponent("topbar-look-\(name).png"))
    }

    /// The rows of the bar and just under it where `a` and `b` differ, as the 2x pixel box they differ in.
    private func difference(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, rows: Int) -> (minX: Int, maxX: Int, minY: Int, maxY: Int)? {
        var box: (minX: Int, maxX: Int, minY: Int, maxY: Int)?
        for y in 0..<min(rows, a.pixelsHigh, b.pixelsHigh) { for x in 0..<min(a.pixelsWide, b.pixelsWide) {
            guard let p = a.colorAt(x: x, y: y), let q = b.colorAt(x: x, y: y) else { continue }
            let d = abs(p.redComponent - q.redComponent) + abs(p.greenComponent - q.greenComponent) + abs(p.blueComponent - q.blueComponent)
            guard d > 0.06 else { continue }
            if let s = box { box = (min(s.minX, x), max(s.maxX, x), min(s.minY, y), max(s.maxY, y)) } else { box = (x, x, y, y) }
        } }
        return box
    }

    /// Each layer's fill and edge colors, by its place in the tree, where they differ from `other`'s.
    private func staleLayers(_ layer: CALayer, _ other: CALayer, path: String = "") -> [String] {
        func hex(_ c: CGColor?) -> String {
            guard let c, let s = NSColor(cgColor: c)?.usingColorSpace(.deviceRGB) else { return "-" }
            return String(format: "%.2f,%.2f,%.2f,%.2f", s.redComponent, s.greenComponent, s.blueComponent, s.alphaComponent)
        }
        let name = path + "/" + (layer.delegate.map { "\(type(of: $0))" } ?? "\(type(of: layer))")
        var found: [String] = []
        if !layer.isHidden, layer.frame == other.frame {
            if hex(layer.backgroundColor) != hex(other.backgroundColor) { found.append("\(name) fill \(hex(layer.backgroundColor)) vs \(hex(other.backgroundColor)) \(layer.frame)") }
            if layer.borderWidth > 0, hex(layer.borderColor) != hex(other.borderColor) { found.append("\(name) edge \(hex(layer.borderColor)) vs \(hex(other.borderColor))") }
        }
        let mine = layer.sublayers ?? [], theirs = other.sublayers ?? []
        guard mine.count == theirs.count else { return found }
        for (a, b) in zip(mine, theirs) { found += staleLayers(a, b, path: name) }
        return found
    }

    private func window(_ manager: TabManager) -> BrowserWindowController {
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 720))
        controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: 720)
        controller.root.layoutSubtreeIfNeeded()
        return controller
    }

    /// Opens a window, turns its look with `turn`, and checks its bar against a window opened after.
    private func check(_ name: String, space: UUID, sidebarShown: Bool, turn: (BrowserWindowController) -> Void) async throws {
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        manager.select(manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Page"))
        let turned = window(manager)
        defer { turned.window?.close() }
        if !sidebarShown { turned.toggleBrowserSidebar(nil) }
        await pump(0.6)
        let content = try #require(turned.window?.contentView)
        try save(try render(content), "\(name)-before")
        turn(turned)
        await pump(1.0)
        let after = try render(content)
        try save(after, "\(name)-after")

        let freshManager = TabManager(spaceID: space)
        defer { freshManager.invalidate() }
        freshManager.select(freshManager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Page"))
        let fresh = window(freshManager)
        defer { fresh.window?.close() }
        if !sidebarShown { fresh.toggleBrowserSidebar(nil) }
        await pump(1.0)
        let freshContent = try #require(fresh.window?.contentView)
        let expected = try render(freshContent)
        try save(expected, "\(name)-fresh")

        let rows = Int((TopBarView.height + 12) * 2)
        let box = difference(after, expected, rows: rows)
        let stale = staleLayers(try #require(content.layer), try #require(freshContent.layer))
        #expect(box == nil, "\(name): bar differs from a fresh window in \(String(describing: box)); stale layers: \(stale)")
        if box != nil { print("TopBarAppearanceTests \(name) stale:\n" + stale.joined(separator: "\n")) }
    }

    @Test func theMacTurningDarkRepaintsTheBar() async throws {
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        let look = NSApp.appearance
        defer { NSApp.appearance = look }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        Library.shared.setBrightness(nil, for: space)
        for layout in [AddressBarPlace.always, .off] {
            BrowserRootView.addressBarPlace = layout
            for shown in [true, false] {
                for (from, to) in [(NSAppearance.Name.aqua, NSAppearance.Name.darkAqua), (.darkAqua, .aqua)] {
                    NSApp.appearance = NSAppearance(named: from)
                    #expect(Library.shared.spaces[0].readableAppearance == nil, "the space doesn't follow the Mac")
                    let name = "mac-\(layout == .always ? "topbar" : "sidebar")-\(shown ? "shown" : "hidden")-\(to == .darkAqua ? "dark" : "light")"
                    try await check(name, space: space, sidebarShown: shown, turn: { _ in NSApp.appearance = NSAppearance(named: to) })
                }
            }
        }
    }

    @Test func aSpaceTurningDarkRepaintsTheBar() async throws {
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        BrowserRootView.addressBarPlace = .always
        for shown in [true, false] {
            for (from, to) in [(0.2, 0.8), (0.8, 0.2)] {
                Library.shared.setBrightness(from, for: space)
                let name = "space-topbar-\(shown ? "shown" : "hidden")-\(to > 0.5 ? "dark" : "light")"
                try await check(name, space: space, sidebarShown: shown, turn: { _ in Library.shared.setBrightness(to, for: space) })
            }
        }
    }
}
