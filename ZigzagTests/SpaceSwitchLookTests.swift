import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Switching spaces: the window takes the new space's color as the switch happens, before its page comes in, and
/// mid-swipe the color follows the fingers from one space's to the next.
@MainActor
struct SpaceSwitchLookTests {
    @Test(arguments: [false, true])
    func aCardApproachingFromAcrossTheWindowKeepsItsShadow(_ onRight: Bool) throws {
        let root = BrowserRootView(sidebar: SidebarView())
        root.frame = NSRect(x: 0, y: 0, width: 1000, height: 640)
        root.restoreSidebar(shown: true, folded: false)
        root.setSidebarOnRight(onRight, animated: false)
        root.layoutSubtreeIfNeeded()
        root.appearance = NSAppearance(named: onRight ? .darkAqua : .aqua)
        var space = SpaceInfo(name: "Across", color: .sage)
        space.appearance = onRight ? "light" : "dark"
        let tab = Tab(url: nil, title: "Page", spaceID: space.id)
        let side: CGFloat = onRight ? 1 : -1
        root.slidePages(share: 0.9, side: -side, incoming: tab, of: space)
        let picture = try #require(root.swipeIncoming.layer)
        #expect(picture.mask != nil)
        root.slidePages(share: 0.9, side: side, incoming: tab, of: space)
        #expect(picture.mask == nil)
        let incoming = root.swipeIncoming
        #expect(incoming.worn.shadowColor == incoming.cgColor(root.card.isAttached ? Tokens.Color.sheetContact : Tokens.Color.cardShadow))
        #expect(incoming.worn.ambientColor == incoming.cgColor(Tokens.Color.sheetShadow))
        root.landPages(side: side, leaving: nil, of: space, like: nil, arrived: tab)
        #expect(picture.mask == nil)
    }

    @Test(arguments: [false, true])
    func aLandingKeepsTheWidenedSidebarClearWhileThePageLoads(_ onRight: Bool) async throws {
        let root = BrowserRootView(sidebar: SidebarView())
        root.frame = NSRect(x: 0, y: 0, width: 1000, height: 640)
        // Restoring a folded window can seed the preference for all subsequent windows.
        let defaults = BrowserRootView.defaults, key = SidebarClosedForm.defaultsKey
        let saved = defaults.object(forKey: key)
        defer { defaults.set(saved, forKey: key) }
        root.restoreSidebar(shown: true, folded: true)
        root.setSidebarOnRight(onRight, animated: false)
        root.layoutSubtreeIfNeeded()
        root.reveal(true)
        root.debugFinishTravel()
        try #require(root.columnState == .widened)
        let space = Library.shared.spaces[0]
        let tab = Tab(url: URL(string: "https://example.test/wake")!, title: "Sleeping", spaceID: space.id)
        tab.debugUseSnapshot(pagePicture(root.card.frame.size))
        root.slidePages(share: 0.7, side: -1, incoming: tab, of: space)
        root.landPages(side: -1, leaving: nil, of: space, like: nil, arrived: tab)
        for _ in 0..<100 where root.debugPagesSliding { try await Task.sleep(for: .milliseconds(15)) }
        try #require(!root.debugPagesSliding && root.debugPagesMoving && !root.swipeIncoming.isHidden)
        let edge = onRight ? root.floatingFrame.minX : root.floatingFrame.maxX
        for view in [root.swipeIncoming, root.card] as [NSView] {
            let mask = try #require(view.layer?.mask as? CAShapeLayer)
            let kept = root.convert(try #require(mask.path).boundingBox, from: view)
            #expect(abs((onRight ? kept.maxX : kept.minX) - edge) < 0.5)
        }
        root.reveal(false)
        root.debugFinishTravel()
        #expect(root.swipeIncoming.layer?.mask == nil && root.card.layer?.mask == nil)
    }

    private func rgba(_ color: NSColor, in appearance: NSAppearance) -> [CGFloat] {
        var c = color
        appearance.performAsCurrentDrawingAppearance { c = color.usingColorSpace(.sRGB) ?? color }
        return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent]
    }

    private func rgba(_ color: CGColor?) -> [CGFloat] {
        let c = color.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) } ?? .clear
        return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent]
    }

    private func close(_ a: [CGFloat], _ b: [CGFloat]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) < 0.01 } }

    /// A space key answers the pointer as the toolbar's buttons do: the hover and pressed washes, and a press around
    /// its middle, never a move down.
    @Test func aSpaceKeyHoversAndPressesInPlace() {
        let key = SpaceDotView(spaceID: UUID())
        key.frame = NSRect(x: 0, y: 0, width: Tokens.Sidebar.button, height: Tokens.Sidebar.button)
        key.icon = "🔥"
        let light = NSAppearance(named: .aqua)!
        key.appearance = light
        #expect(key.pressScales && !key.pressSinks)
        #expect(key.layer?.backgroundColor == nil || rgba(key.layer?.backgroundColor)[3] == 0)
        key.isHovered = true
        #expect(close(rgba(key.layer?.backgroundColor), rgba(Tokens.Chrome.buttonWash(pressed: false), in: light)))
        key.isPressed = true
        #expect(close(rgba(key.layer?.backgroundColor), rgba(Tokens.Chrome.buttonWash(pressed: true), in: light)))
        let layer = key.layer!
        // Scaled around its middle: the middle stays where it was.
        let t = layer.transform
        let center = CGPoint(x: key.bounds.midX, y: key.bounds.midY)
        let anchor = CGPoint(x: layer.anchorPoint.x * key.bounds.width, y: layer.anchorPoint.y * key.bounds.height)
        let moved = CGPoint(x: anchor.x + (center.x - anchor.x) * t.m11 + t.m41, y: anchor.y + (center.y - anchor.y) * t.m22 + t.m42)
        #expect(abs(moved.x - center.x) < 0.01 && abs(moved.y - center.y) < 0.01, "\(moved)")
        key.isPressed = false
        key.isHovered = false
    }

    /// Symbols and emoji alike: one square, one size, ink in the middle. Measured at 2x, where a screen is Retina.
    @Test(.enabled(if: NSScreen.screens.contains { $0.backingScaleFactor >= 2 }, "Needs a Retina screen: a 1x screen draws the marks at 1x"))
    func spaceIconsShareOneCenterAndSize() {
        let side: CGFloat = 18
        for icon in ["flame.fill", "book.fill", "star.fill", "heart.fill", "music.note", "🔥", "🍎", "📚"] {
            let image = IconChoice.mark(icon, side: side)
            #expect(image.size == NSSize(width: side, height: side))
            let key = "test mark \(icon)"
            let ink = Tokens.Symbol.inkOffset(of: image, key: key, scale: 2)
            #expect(abs(ink.width) <= 0.5 && abs(ink.height) <= 0.5, "\(icon) \(ink)")
            let size = Tokens.Symbol.inkSize(of: image, key: key, scale: 2)
            #expect(max(size.width, size.height) <= side, "\(icon) \(size)")
            #expect(abs((size.width * size.height).squareRoot() - IconChoice.markInk * side) <= 1.5, "\(icon) \(size)")
        }
    }

    /// Tall and wide ink come out alike, never longer than the square.
    @Test func markScaleEvensOutTallAndWide() {
        let side: CGFloat = 18, target = IconChoice.markInk * side
        for ink in [CGSize(width: 12, height: 16), CGSize(width: 16, height: 12), CGSize(width: 14, height: 14)] {
            let k = IconChoice.markScale(ink: ink, side: side)
            #expect(abs((ink.width * k * ink.height * k).squareRoot() - target) < 0.001)
        }
        #expect(IconChoice.markScale(ink: CGSize(width: 6, height: 24), side: side) == 0.75)
        #expect(IconChoice.markScale(ink: .zero, side: side) == 1)
    }

    /// An icon's key draws no dot under it.
    @Test func aSpaceKeyWithAnIconHidesItsDot() {
        let key = SpaceDotView(spaceID: UUID())
        key.frame = NSRect(x: 0, y: 0, width: Tokens.Sidebar.button, height: Tokens.Sidebar.button)
        key.icon = "star.fill"
        key.layout()
        let dots = key.layer?.sublayers?.filter { !($0 is CATextLayer) && $0.delegate == nil && $0.frame.height == 2 } ?? []
        #expect(dots.allSatisfy { $0.opacity == 0 })
    }

    /// Part way in OKLab, so lightness runs evenly from one to the other.
    @Test func mixGoesPartWayInLightAndDark() {
        let red = NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)
        let blue = NSColor(srgbRed: 0, green: 0, blue: 1, alpha: 0.5)
        let mixed = SpaceInfo.mix(red, blue, by: 0.25)
        for name in [NSAppearance.Name.aqua, .darkAqua] {
            #expect(close(rgba(mixed, in: NSAppearance(named: name)!), [0.776, 0.286, 0.427, 0.875]))
        }
        #expect(SpaceInfo.mix(red, blue, by: 0) === red)
        #expect(SpaceInfo.mix(red, blue, by: 1.5) === blue)
    }

    @Test func aSwitchSaysTheSpaceBeforeThePage() {
        let first = Library.shared.spaces[0].id
        let added = Library.shared.addSpace(name: "Look test")
        defer { Library.shared.removeSpace(added.id) }
        let manager = TabManager(spaceID: first)
        let tab = manager.newTab(url: nil, spaceID: added.id, select: false)
        defer { tab.close(); manager.invalidate() }
        // The window paints the space's look on `.space` and shows the page on `.selection`.
        var seen: [(TabManager.Change, UUID)] = []
        let token = manager.changed.observe { seen.append(($0, manager.currentSpaceID)) }
        manager.switchToSpace(added.id)
        _ = token
        let space = seen.firstIndex { $0.0 == .space }
        let page = seen.firstIndex { $0.0 == .selection }
        #expect(space != nil)
        #expect(page != nil)
        if let space, let page { #expect(space < page) }
        // The look painted is the new space's.
        #expect(space.map { seen[$0].1 } == added.id)
    }

    @Test func theFrameBlendsTowardTheSpaceComingIn() {
        let a = SpaceInfo(name: "A", color: .sky), b = SpaceInfo(name: "B", color: .sage, grain: 1)
        let frame = SpaceFrameView()
        frame.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        frame.paint(a, isPrivate: false, animated: false)
        let appearance = frame.effectiveAppearance
        #expect(close(rgba(frame.layer?.backgroundColor), rgba(a.frameColor, in: appearance)))
        for share in [0.25, 0.5, 0.9] as [CGFloat] {
            let (color, _) = frame.paint(a, toward: b, share: share)
            let expected = rgba(SpaceInfo.mix(a.frameColor, b.frameColor, by: share), in: appearance)
            #expect(close(rgba(frame.layer?.backgroundColor), expected), "at \(share)")
            #expect(close(rgba(color, in: appearance), expected))
        }
        // None of the way is the space's own.
        frame.paint(a, toward: b, share: 0)
        #expect(close(rgba(frame.layer?.backgroundColor), rgba(a.frameColor, in: appearance)))
    }

    /// Between a light and a dark see-through space the dark glass fades in over the light one, and the light one is
    /// gone from under it by the time it's whole. Where a swipe ends is then one glass alone, the same glass as resting
    /// there, so nothing is swapped after landing or as the next swipe starts (#649).
    @Test func aSwipeBetweenLightAndDarkGlassEndsOnTheRestingGlass() {
        var light = SpaceInfo(name: "Light", color: .sky), dark = SpaceInfo(name: "Dark", color: .sage)
        light.translucency = 0.6; light.appearance = "light"
        dark.translucency = 0.6; dark.appearance = "dark"
        let frame = SpaceFrameView()
        frame.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        // In a window, which carries each space's light or dark; how much of each glass shows once it's in sight.
        let window = NSWindow(contentRect: frame.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = frame
        func glass() -> [CGFloat] {
            let state = frame.debugGlass
            return [state["lightUnder"] as? CGFloat ?? -1, state["darkOver"] as? CGFloat ?? -1]
        }
        func same(_ a: [CGFloat], _ b: [CGFloat]) -> Bool { zip(a, b).allSatisfy { abs($0 - $1) < 0.001 } }
        frame.paint(light, isPrivate: false, animated: false)
        if NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency {
            for share: CGFloat in [0, 0.5, 1] {
                frame.paint(light, toward: dark, share: share)
                #expect(window.isOpaque)
                #expect(frame.debugGlass["wanted"] as? Bool == false)
            }
            return
        }
        let lightAtRest = glass()
        #expect(same(lightAtRest, [1, 0]))
        frame.paint(light, toward: dark, share: 0.5)
        #expect(same(glass(), [1, 0.5]))
        frame.paint(light, toward: dark, share: 0.9)
        #expect(same(glass(), [0.5, 0.9]))
        frame.paint(light, toward: dark, share: 1)
        let landed = glass()
        frame.paint(dark, isPrivate: false, animated: false)
        let darkAtRest = glass()
        #expect(same(darkAtRest, [0, 1]))
        #expect(same(landed, darkAtRest))
        // And setting off from the dark space starts on the glass it rested on.
        frame.paint(dark, toward: light, share: 0)
        #expect(same(glass(), darkAtRest))
        frame.paint(dark, toward: light, share: 1)
        #expect(same(glass(), lightAtRest))
        // The light glass stays whole under the dark one until that nearly covers it: two half-faded show the desktop sharp.
        #expect(SpaceFrameView.lightGlassAlpha(under: 0) == 1)
        #expect(SpaceFrameView.lightGlassAlpha(under: 0.8) == 1)
        #expect(SpaceFrameView.lightGlassAlpha(under: 1) == 0)
    }

    /// A dark see-through space rests on the glass on top alone, so that glass covers whatever the one under it would
    /// as the window or the sidebar changes size: left at its old size, the new part showed the desktop sharp (#649).
    @Test func theDarkGlassFollowsTheWindowAsItChangesSize() throws {
        var light = SpaceInfo(name: "Light", color: .sky), dark = SpaceInfo(name: "Dark", color: .sage)
        light.translucency = 0.6; light.appearance = "light"
        dark.translucency = 0.6; dark.appearance = "dark"
        let frame = SpaceFrameView()
        frame.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
        let window = NSWindow(contentRect: frame.frame, styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        window.contentView = frame
        // Made ready from a light space, as a window does for its neighbors: out of sight nothing else makes the dark glass.
        frame.paint(light, isPrivate: false, animated: false)
        frame.prepareGlass(for: dark)
        frame.paint(dark, isPrivate: false, animated: false)
        let state = frame.debugGlass
        let under = (state["clear"] as? Bool == true) ? "clearFrame" : "frostedFrame"
        let solid = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency
        if !solid {
            try #require(state["clear"] as? Bool == true || state["frosted"] as? Bool == true)
            #expect(state["darkFrame"] as? String == state[under] as? String)
        }
        for size in [NSSize(width: 640, height: 480), NSSize(width: 320, height: 240)] {
            window.setContentSize(size)
            frame.frame = NSRect(origin: .zero, size: size)
            frame.refreshGlassFrame()
            let now = frame.debugGlass
            if solid {
                #expect(window.isOpaque)
                #expect(now["wanted"] as? Bool == false)
                continue
            }
            #expect(now[under] as? String == NSStringFromRect(frame.glassFrame))
            #expect(now["darkFrame"] as? String == now[under] as? String)
        }
    }

    /// After a swipe lands, the picture of the page stays over it until the page has drawn. A tab that slept makes its
    /// web view again, and that page hasn't drawn until WebKit says so: taking the picture away sooner showed the page
    /// blank for a moment after landing (#649). A page Zigzag draws itself has nothing to wait for.
    @Test func aPageHasDrawnOnlyOnceWebKitSaysSo() {
        let space = SpaceInfo(name: "A", color: .sky)
        let tab = Tab(url: nil, title: "Page", spaceID: space.id)
        #expect(!tab.hasDrawnPage)
        #expect(!tab.drawsItself)
        let webView = tab.ensureWebView()
        #expect(!tab.hasDrawnPage)
        // Another page's drawing isn't this one's.
        tab.webView(WKWebView(), renderingProgressDidChange: SwipeNavigator.paintEvents)
        #expect(!tab.hasDrawnPage)
        // Something that isn't a first draw.
        tab.webView(webView, renderingProgressDidChange: 1 << 0)
        #expect(!tab.hasDrawnPage)
        tab.webView(webView, renderingProgressDidChange: 1 << 1)
        #expect(tab.hasDrawnPage)
    }

    /// The picture waits over a page that hasn't drawn, but only while that page is the one shown: choosing another
    /// tab meanwhile ends the wait, so the picture never sits over a different page, taking its clicks (#649).
    @Test func thePictureStopsWaitingWhenAnotherTabIsChosen() async throws {
        let space = try #require(Library.shared.spaces.first)
        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        let arrived = Tab(url: nil, title: "Arrived", spaceID: space.id), other = Tab(url: nil, title: "Other", spaceID: space.id)
        manager.adopt([arrived, other], in: space.id)
        manager.select(arrived)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        try #require(!arrived.hasDrawnPage && !arrived.drawsItself)
        var done = false
        controller.root.whenDrawn(arrived) { done = true }
        try await Task.sleep(for: .milliseconds(150))
        #expect(!done)
        manager.select(other)
        try await Task.sleep(for: .milliseconds(150))
        #expect(done)
    }

    private func scroll(_ dx: Double, phase: Int64) -> NSEvent? {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(dx), wheel3: 0) else { return nil }
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
        cg.timestamp = CGEventTimestamp(DispatchTime.now().uptimeNanoseconds)
        return NSEvent(cgEvent: cg)
    }

    @Test func aSwipeBlendsWithTheFingersAndCallingItOffGoesBack() throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let added = Library.shared.addSpace(name: "Swipe test")
        defer { Library.shared.removeSpace(added.id) }
        let spaces = Library.shared.spaces
        let here = try #require(spaces.firstIndex { $0.id == added.id }).advanced(by: -1)
        let sidebar = SidebarView(frame: NSRect(x: 0, y: 0, width: 260, height: 700))
        sidebar.currentSpaceID = spaces[here].id
        sidebar.onSwipeSpace = { _ in false }
        var looks: [(UUID?, CGFloat)] = []
        sidebar.onSwipeLook = { id, share, _ in looks.append((id, share)) }
        for (dx, phase) in [(0.0, Int64(1)), (-20, 2), (-40, 2)] {
            _ = sidebar.handleSwipe(try #require(scroll(dx, phase: phase)))
        }
        // Fingers moving left pull in the next space, the color as far along as the list.
        let pulled = try #require(looks.last)
        #expect(pulled.0 == added.id)
        #expect(abs(pulled.1 - 60 / sidebar.bounds.width) < 0.01)
        #expect(looks.map(\.1) == looks.map(\.1).sorted())
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 8)))
        let back = try #require(looks.last)
        #expect(back.0 == nil)
        #expect(back.1 == 0)
    }

    /// The floating sidebar's tint starts with the window wash, before the switch, or back toward home on cancel.
    @Test(arguments: [false, true])
    func theFloatingSidebarFollowsTheWashAtLift(cancelled: Bool) throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let here = Library.shared.addSpace(name: "Here", color: .ink)
        let there = Library.shared.addSpace(name: "There", color: .sky)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
        defer { controller.window?.close() }
        let root = controller.root, sidebar = controller.sidebar
        root.setSidebarVisible(false, animated: false)
        root.layoutSubtreeIfNeeded()
        root.reveal(true)
        root.layoutSubtreeIfNeeded()
        try #require(root.sidebarContainer.isFloating)
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        try pull(sidebar, from: 0, to: cancelled ? 0.25 : 0.6)
        let held = rgba(root.sidebarContainer.tint, in: sidebar.effectiveAppearance)
        var wash: CAKeyframeAnimation?, tint: CAKeyframeAnimation?
        func readLanding() {
            wash = root.layer?.animation(forKey: "swipeLandingbackgroundColor") as? CAKeyframeAnimation
            tint = sidebar.layer?.sublayers?.compactMap {
                $0.animation(forKey: "swipeLandingbackgroundColor") as? CAKeyframeAnimation
            }.first
        }
        let swipe = sidebar.onSwipeSpace
        defer { sidebar.onSwipeSpace = swipe }
        sidebar.onSwipeSpace = { direction in
            readLanding()
            return swipe?(direction) ?? false
        }
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: cancelled ? 8 : 4)))
        if cancelled { readLanding() }
        #expect(manager.currentSpaceID == (cancelled ? here.id : there.id))
        let windowWash = try #require(wash), floatingTint = try #require(tint)
        #expect(windowWash.beginTime == floatingTint.beginTime)
        #expect(windowWash.duration == floatingTint.duration)
        let frames = try #require(floatingTint.values as? [CGColor])
        try #require(frames.count > 2)
        let first = rgba(frames.first), last = rgba(frames.last)
        #expect(close(Array(first.prefix(3)), Array(held.prefix(3))))
        #expect(cancelled ? first[2] > last[2] : first[2] < last[2])
    }

    /// Fingers that pull the next space all the way over, hold, and lift: the controls are already in its look, and
    /// keep it while the switch that lift starts gives the window that look. Handed back as the fingers lifted, they
    /// showed in the look of the space being left for the frames the switch took (#649).
    @Test func liftingAfterHoldingASwipeAllTheWayKeepsTheControlsInTheNewLook() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let added = Library.shared.addSpace(name: "Swipe hold test")
        defer { Library.shared.removeSpace(added.id) }
        let spaces = Library.shared.spaces
        let here = try #require(spaces.firstIndex { $0.id == added.id }).advanced(by: -1)
        let sidebar = SidebarView(frame: NSRect(x: 0, y: 0, width: 260, height: 700))
        let window = NSWindow(contentRect: sidebar.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = sidebar
        sidebar.currentSpaceID = spaces[here].id
        var duringSwitch: CGFloat??
        sidebar.onSwipeSpace = { _ in
            duringSwitch = sidebar.debugChromeBlendShare
            return true
        }
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        for _ in 0..<14 { _ = sidebar.handleSwipe(try #require(scroll(-20, phase: 2))) }
        #expect(sidebar.debugChromeBlendShare == 1)
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        // While the switch does its work the controls still show the look of the space coming in.
        #expect(duringSwitch == .some(.some(1)))
        #expect(sidebar.debugChromeBlendShare == 1)
        // Once it has, they're the window's own again.
        for _ in 0..<3 { await Task.yield(); try await Task.sleep(for: .milliseconds(20)) }
        #expect(sidebar.debugChromeBlendShare == nil)
    }

    /// A sidebar in the last of more spaces than its row shows, the row scrolled back to the first.
    private func crowdedRow() throws -> (sidebar: SidebarView, spaces: [SpaceInfo], row: NSView, strip: NSView) {
        for i in 1...14 { _ = Library.shared.addSpace(name: "Row \(i)") }
        let spaces = Library.shared.yourSpaces
        let sidebar = SidebarView(frame: NSRect(x: 0, y: 0, width: 240, height: 600))
        sidebar.listedSpaces = { spaces }
        sidebar.reloadSpaces(current: spaces[spaces.count - 1].id)
        sidebar.layoutSubtreeIfNeeded()
        let row = try #require(sidebar.dot(for: spaces[0].id)?.superview), strip = try #require(row.superview)
        try #require(row.frame.minX < 0, "the space you're in is in sight")
        strip.scrollWheel(with: try #require(scroll(1000, phase: 2)))
        try #require(row.frame.minX == 0)
        return (sidebar, spaces, row, strip)
    }

    /// A row of spaces you scrolled stays where you put it as pages load and play, until you go to another space or
    /// the sidebar's width changes (#1057).
    @Test func aScrolledRowOfSpacesStaysPut() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (sidebar, spaces, row, strip) = try crowdedRow()
        // What a tab's new address or sound does to the sidebar.
        sidebar.setNowPlaying([])
        sidebar.layoutSubtreeIfNeeded()
        #expect(row.frame.minX == 0)
        sidebar.reloadSpaces(current: spaces[spaces.count - 2].id)
        #expect(row.frame.minX < 0, "another space comes into sight")
        strip.scrollWheel(with: try #require(scroll(1000, phase: 2)))
        try #require(row.frame.minX == 0)
        sidebar.frame.size.width = 230
        sidebar.needsLayout = true
        sidebar.layoutSubtreeIfNeeded()
        #expect(row.frame.minX < 0, "at another width the space you're in comes into sight")
    }

    /// Something carried over + or Downloads never goes to a space whose key has scrolled under them (#1057).
    @Test func aSpaceScrolledOutOfSightTakesNoDrop() throws {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let (sidebar, spaces, row, strip) = try crowdedRow()
        let window = NSWindow(contentRect: sidebar.frame, styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = sidebar
        sidebar.layoutSubtreeIfNeeded()
        try #require(row.frame.minX == 0)
        func middle(_ view: NSView) -> NSPoint { view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil) }
        let keys = spaces.compactMap { sidebar.dot(for: $0.id) as? SpaceDotView }
        let end = strip.convert(strip.bounds, to: nil).maxX
        let first = try #require(keys.first), past = try #require(keys.first { middle($0).x > end })
        #expect(sidebar.spaceDot(at: middle(first)) == first.spaceID && first.isDropTarget)
        #expect(sidebar.spaceDot(at: middle(past)) == nil && !past.isDropTarget && !first.isDropTarget)
    }

    /// OKLab lightness of an opaque color.
    private func lightness(_ c: [CGFloat]) -> Double {
        OKLab.lab(r: OKLab.decode(c[0]), g: OKLab.decode(c[1]), b: OKLab.decode(c[2])).l
    }

    /// The fields showing `title` under `view`.
    private func fields(_ title: String, in view: NSView) -> [NSTextField] {
        func all(_ v: NSView) -> [NSView] { [v] + v.subviews.flatMap(all) }
        return all(view).compactMap { $0 as? NSTextField }.filter { $0.stringValue == title && !$0.isHiddenOrHasHiddenAncestor }
    }

    /// Whether each title is drawn in its theme's row ink as `look` resolves it: that space's light or dark and ink.
    private func inked(_ fields: [NSTextField], as look: NSAppearance) -> Bool {
        !fields.isEmpty && fields.allSatisfy { field in
            close(rgba(field.textColor ?? .clear, in: field.effectiveAppearance), rgba(Brand.Theme.for(field).rowInk, in: look))
        }
    }

    /// The window as its layers draw now, slides included, to build/test-logs/shots.
    private func shot(_ controller: BrowserWindowController, _ name: String) {
        let root = controller.root
        root.layoutSubtreeIfNeeded()
        root.displayIfNeeded()
        CATransaction.flush()
        guard let layer = root.layer?.presentation() ?? root.layer else { return }
        let scale: CGFloat = 2
        let size = root.bounds.size
        guard let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        context.scaleBy(x: scale, y: scale)
        if root.isFlipped { context.translateBy(x: 0, y: size.height); context.scaleBy(x: 1, y: -1) }
        layer.render(in: context)
        guard let image = context.makeImage() else { return }
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/test-logs/shots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
            .write(to: dir.appendingPathComponent("spaceswipe2-\(name).png"))
    }

    /// A page's picture: a dark bar over white, with lines of text.
    private func pagePicture(_ size: NSSize) -> NSImage {
        NSImage(size: size, flipped: true) { rect in
            NSColor.white.setFill()
            rect.fill()
            NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1).setFill()
            NSRect(x: 0, y: 0, width: rect.width, height: 56).fill()
            NSColor(white: 0.82, alpha: 1).setFill()
            for i in 0..<12 { NSRect(x: 40, y: 100 + CGFloat(i) * 36, width: rect.width * (i % 3 == 2 ? 0.4 : 0.7), height: 14).fill() }
            return true
        }
    }

    /// Fingers moving left, a step at a time, until the list has gone `to` of the sidebar's width from `from`.
    private func pull(_ sidebar: SidebarView, from: CGFloat, to: CGFloat) throws {
        var travelled = from * sidebar.bounds.width
        while travelled < to * sidebar.bounds.width {
            let step = min(20, to * sidebar.bounds.width - travelled)
            _ = sidebar.handleSwipe(try #require(scroll(-Double(step), phase: 2)))
            travelled += step
        }
    }

    /// A pointer coming onto `view`, as AppKit tells it.
    private func entered(_ view: NSView) throws -> NSEvent {
        let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        return try #require(NSEvent.enterExitEvent(with: .mouseEntered, location: point, modifierFlags: [], timestamp: 0,
                                                   windowNumber: view.window?.windowNumber ?? 0, context: nil, eventNumber: 0,
                                                   trackingNumber: 0, userData: nil))
    }

    /// A press while a switch still slides the lists lands on a row of the space you went to, whichever list brings it
    /// in, never on the one sliding away over it.
    @Test func aPressMidSwitchLandsInTheSpaceYouWentTo() async throws {
        let spaces = ["One", "Two", "Three"].map { Library.shared.addSpace(name: $0, color: .sky) }
        defer { spaces.forEach { Library.shared.removeSpace($0.id) }; HoverHold.release() }
        let manager = TabManager(spaceID: spaces[0].id)
        defer { manager.invalidate() }
        let tabs = spaces.map { Tab(url: nil, title: $0.name, spaceID: $0.id) }
        let others = spaces.map { Tab(url: nil, title: "Beside \($0.name)", spaceID: $0.id) }
        for (tab, other) in zip(tabs, others) { manager.adopt([tab, other], in: tab.spaceID) }
        for tab in tabs.reversed() { manager.select(tab) }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        for index in [1, 2, 1, 0] {
            manager.switchToSpace(spaces[index].id)
            try #require(sidebar.debugIsHandingOff)
            sidebar.layoutSubtreeIfNeeded()
            let row = try #require(sidebar.debugShownPane?.row(for: tabs[index]))
            let middle = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: sidebar.superview)
            let hit = sidebar.hitTest(middle)
            #expect(hit?.isDescendant(of: row) == true, "to \(spaces[index].name): \(String(describing: hit))")
            // Another tab chosen meanwhile is the lit one as the list lands.
            manager.select(others[index])
            for _ in 0..<250 where sidebar.debugIsHandingOff { try await Task.sleep(for: .milliseconds(20)) }
            try #require(!sidebar.debugIsHandingOff)
            let lit = [others[index], tabs[index]].map { (sidebar.list.row(for: $0) as? SidebarRowView)?.isSelected }
            #expect(lit == [true, false], "\(lit)")
            manager.select(tabs[index])
        }
    }

    /// A row picked up while the lists still slide is carried in the sidebar's own list, where it can be dropped: the
    /// switch lands first.
    @Test func aRowPickedUpMidSwitchIsCarried() throws {
        let spaces = ["One", "Two"].map { Library.shared.addSpace(name: $0, color: .sky) }
        defer { spaces.forEach { Library.shared.removeSpace($0.id) }; HoverHold.release() }
        let manager = TabManager(spaceID: spaces[0].id)
        defer { manager.invalidate() }
        for space in spaces {
            manager.adopt(["A", "B", "C"].map { Tab(url: nil, title: "\($0) in \(space.name)", spaceID: space.id) }, in: space.id)
        }
        let picked = manager.tabs(in: spaces[1].id)[0], names = manager.tabs(in: spaces[1].id).map(\.id)
        manager.select(picked)
        manager.switchToSpace(spaces[0].id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window), sidebar = controller.sidebar
        positionTabDropWindow(window)
        manager.switchToSpace(spaces[1].id)
        try #require(sidebar.debugIsHandingOff)
        sidebar.layoutSubtreeIfNeeded()
        let row = try #require(sidebar.debugShownPane?.row(for: picked) as? InteractiveView)
        let finger = TouchCarry()
        TouchCarry.starting = finger
        defer { TouchCarry.starting = nil; finger.cancel() }
        let point = row.convert(NSPoint(x: row.bounds.midX, y: row.bounds.midY), to: nil)
        let down = try #require(NSEvent.mouseEvent(with: .leftMouseDown, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                   windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        #expect(row.onDragStart?(down) == true)
        #expect(!sidebar.debugIsHandingOff && sidebar.list.isDragging)
        let last = try #require(sidebar.list.row(for: manager.tabs(in: spaces[1].id)[2]))
        let end = last.convert(NSPoint(x: last.bounds.midX, y: last.isFlipped ? last.bounds.maxY - 1 : 1), to: nil)
        try #require(SidebarListView.list(at: window.convertPoint(toScreen: end))?.1 === sidebar.list)
        finger.move(to: end)
        finger.release(at: end)
        #expect(manager.tabs(in: spaces[1].id).map(\.id) == [names[1], names[2], names[0]])
        #expect(manager.currentSpaceID == spaces[1].id)
    }

    /// A private window switches to no space, so a sideways swipe on its sidebar pulls none in.
    @Test func aSwipeInAPrivateWindowPullsNothingIn() throws {
        let spaces = ["One", "Two", "Three"].map { Library.shared.addSpace(name: $0, color: .sky) }
        defer { spaces.forEach { Library.shared.removeSpace($0.id) }; HoverHold.release() }
        let manager = TabManager(spaceID: spaces[1].id, isPrivate: true)
        defer { manager.invalidate() }
        manager.adopt([Tab(url: nil, title: "Private", spaceID: spaces[1].id)], in: spaces[1].id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        try pull(sidebar, from: 0, to: 0.5)
        #expect(sidebar.debugShownPane == nil && sidebar.debugChromeBlendShare == nil)
        #expect(controller.root.debugSwipeIncoming == nil)
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        #expect(manager.currentSpaceID == spaces[1].id)
    }

    /// Switched by key with the fingers still down mid-swipe: the buttons are in the window's own look at once.
    @Test func aSwitchByKeyMidSwipeEndsTheBlend() throws {
        let previous = Tokens.Motion.debugAnimationsOn
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = previous }
        let spaces = ["Day", "Night"].map { Library.shared.addSpace(name: $0, color: .sky) }
        let third = Library.shared.addSpace(name: "Black", color: .ink)
        defer { (spaces + [third]).forEach { Library.shared.removeSpace($0.id) }; HoverHold.release() }
        let manager = TabManager(spaceID: spaces[1].id)
        defer { manager.invalidate() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        try pull(sidebar, from: 0, to: 0.5)
        try #require(sidebar.debugChromeBlendShare != nil)
        manager.switchToSpace(spaces[0].id)
        #expect(sidebar.debugChromeBlendShare == nil && sidebar.reloadButton.inkShown == nil)
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        #expect(sidebar.debugChromeBlendShare == nil && manager.currentSpaceID == spaces[0].id)
    }

    /// More rows than fit fade at the list's foot, and don't once scrolled to the end.
    @Test func theListFadesAtItsFootWhileMoreRunOnUnderIt() throws {
        let space = Library.shared.addSpace(name: "Long", color: .sky)
        defer { Library.shared.removeSpace(space.id) }
        let manager = TabManager(spaceID: space.id)
        defer { manager.invalidate() }
        manager.adopt((0..<40).map { Tab(url: nil, title: "Tab \($0)", spaceID: space.id) }, in: space.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let scroll = try #require(controller.sidebar.list.enclosingScrollView)
        func foot() throws -> CGFloat {
            let mask = try #require(scroll.layer?.mask as? CAGradientLayer)
            return try #require(mask.colors?.last.map { ($0 as! CGColor).alpha })
        }
        #expect(try foot() == 0)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: controller.sidebar.list.frame.height - scroll.contentView.bounds.height))
        scroll.reflectScrolledClipView(scroll.contentView)
        #expect(try foot() == 1)
    }

    /// From an empty light space to a black one with tabs, as the owner swiped: each list on its own color all the way,
    /// the black space's page sliding in with the fingers, its titles drawn the moment it lands, and no row lighting up
    /// or opening a preview while the list moves under a still pointer.
    @Test func aSwipeSlidesTheNextSpacesPageIn() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        var fun = Library.shared.addSpace(name: "Fun", color: .sky)
        let school = Library.shared.addSpace(name: "School", color: .ink)
        defer { Library.shared.removeSpace(fun.id); Library.shared.removeSpace(school.id); HoverHold.release() }
        fun.brightness = 0.12
        Library.shared.setLook(fun)
        fun = try #require(Library.shared.space(fun.id))
        let funLook = fun.windowAppearance, schoolLook = school.windowAppearance
        try #require(!funLook.isDark && schoolLook.isDark)
        let manager = TabManager(spaceID: fun.id)
        defer { manager.invalidate() }
        let github = Tab(url: nil, title: "ZigaoWang/zigzag", spaceID: school.id)
        let other = Tab(url: nil, title: "FreeToken", spaceID: school.id)
        manager.adopt([other, github], in: school.id)
        manager.select(github)
        manager.switchToSpace(fun.id)
        try #require(manager.currentSpaceID == fun.id && manager.selectedTab(in: school.id) === github)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let root = controller.root, sidebar = controller.sidebar
        try #require(sidebar.bounds.width > 0 && root.isEmpty)
        let page = root.card.frame, step = page.width + Tokens.Metric.cardInset
        github.debugUseSnapshot(pagePicture(page.size))

        shot(controller, "000")
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        try pull(sidebar, from: 0, to: 0.5)
        sidebar.layoutSubtreeIfNeeded()
        let pane = try #require(sidebar.debugShownPane)
        // Each list in its own ink from the first frame, over the window's one blending color.
        #expect(inked(fields("FreeToken", in: pane), as: schoolLook))
        // School's selected tab comes in beside the empty page, half of the way.
        let incoming = try #require(root.debugSwipeIncoming, "no page coming in")
        #expect(incoming.tab == github.id)
        #expect(abs(incoming.frame.minX - (page.minX + step / 2)) < 1, "\(incoming.frame) for \(page)")
        // The empty page has no card to slide: it stays, its wordmark fading.
        #expect(abs(root.debugPageSlide) < 0.5)
        // Rows sliding under the pointer don't light up.
        let row = try #require(allViews(pane).compactMap { $0 as? TabRowView }.first)
        row.mouseEntered(with: try entered(row))
        #expect(!row.isHovered)
        // Both lists are drawn only inside the sidebar, whatever part of them is out: off the window's edge or under the page.
        let column = sidebar.bounds
        for shown in [pane, sidebar.list] {
            let clip = try #require(sidebar.debugListClip(of: shown))
            #expect(clip.column.minX >= column.minX - 0.5 && clip.column.maxX <= column.maxX + 0.5, "\(clip) for \(column)")
        }
        // Halfway in, the buttons' ink is halfway from Fun's to School's, as the color under them is; School's own
        // address comes in with its list, in School's look (#649).
        for button in [sidebar.sidebarButton, sidebar.backButton, sidebar.forwardButton, sidebar.reloadButton, sidebar.downloadsButton, sidebar.newSpaceButton] {
            let shown = try #require(button.inkShown, "\(button.toolTip ?? "")")
            let from = rgba(button.tint, in: funLook), to = rgba(button.tint, in: schoolLook), now = rgba(shown, in: funLook)
            #expect(zip(zip(from, to), now).allSatisfy { abs(($0.0 + $0.1) / 2 - $1) < 0.08 }, "\(button.toolTip ?? ""): \(now) between \(from) and \(to)")
        }
        #expect(sidebar.debugAddressView(of: school.id)?.effectiveAppearance.isDark == true)
        #expect(sidebar.address.effectiveAppearance.isDark == false)
        shot(controller, "050")

        try pull(sidebar, from: 0.5, to: 0.8)
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        #expect(manager.currentSpaceID == school.id)
        // The settling frame: School's titles in its ink on its color, and its page's picture still showing.
        sidebar.layoutSubtreeIfNeeded()
        let arriving = try #require(sidebar.debugShownPane)
        #expect(inked(fields("FreeToken", in: arriving), as: schoolLook))
        #expect(root.debugSwipeIncoming?.tab == github.id)
        // The downloads circle takes the new ink with its arrow, in the same frame: the arrow's ink as far along as
        // the one over it shows, on the render server as the landing runs.
        let circle = sidebar.downloadsCircle
        #expect(circle.animation(forKey: "strokeColor") == nil)
        CATransaction.flush()
        try await Task.sleep(for: .milliseconds(40))
        let glyphs = sidebar.downloadsButton.inkLayers.map { ($0.presentation() ?? $0).opacity }
        let share = glyphs.count == 2 && glyphs[0] > 0 ? CGFloat(glyphs[1] / glyphs[0]) : 1
        let tint = sidebar.downloadsButton.tint
        let ink = rgba(tint.resolved(in: funLook).mixed(share, with: tint.resolved(in: schoolLook)), in: sidebar.effectiveAppearance)
        let drawn = rgba((circle.presentation() ?? circle).strokeColor)
        #expect(zip(drawn, ink).allSatisfy { abs($0 - $1) < 0.03 }, "circle \(drawn) for \(ink) at \(share)")
        shot(controller, "release")

        try await Task.sleep(for: .seconds(2.8))
        sidebar.layoutSubtreeIfNeeded()
        #expect(sidebar.debugShownPane == nil)
        #expect(inked(fields("FreeToken", in: sidebar.list), as: schoolLook))
        #expect(root.debugSwipeIncoming == nil && abs(root.debugPageSlide) < 0.5)
        shot(controller, "settled")
        #expect([sidebar.sidebarButton, sidebar.backButton, sidebar.forwardButton, sidebar.reloadButton, sidebar.downloadsButton].allSatisfy { $0.appearance == nil })
        // Still no hover until the pointer moves; then it's back.
        let settled = try #require(sidebar.list.row(for: other) as? TabRowView)
        settled.mouseEntered(with: try entered(settled))
        #expect(!settled.isHovered)
        let moved = try #require(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: .zero, mouseButton: .left))
        moved.setIntegerValueField(.mouseEventDeltaX, value: 3)
        // The pointer is on the row already, so AppKit sends it no mouseEntered: the first move lights it.
        controller.window?.orderFrontRegardless()
        let pointer = settled.convert(NSPoint(x: settled.bounds.midX, y: settled.bounds.midY), to: nil)
        let active = SidebarView.appIsActive, landed = TouchPress.landedAt
        InteractiveView.debugPointerInWindow = { pointer }
        InteractiveView.heldButtons = { 0 }
        SidebarView.appIsActive = { true }
        TouchPress.landedAt = nil
        defer {
            InteractiveView.debugPointerInWindow = nil
            InteractiveView.heldButtons = { NSEvent.pressedMouseButtons }
            SidebarView.appIsActive = active
            TouchPress.landedAt = landed
        }
        HoverHold.pointer(try #require(NSEvent(cgEvent: moved)))
        #expect(settled.isHovered)
        #expect(!settled.closeButton.isHidden)
    }

    /// The pages a space swipe slides, the one coming in and the one leaving, wear the page card's corners (its radius
    /// and continuous curve), edge and shadows on every frame, clipped to them: light and dark, the sidebar docked left
    /// or right or hidden, and in a split.
    @Test func theSlidingPagesLookLikeThePageCardEveryFrame() throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let here = Library.shared.addSpace(name: "Here", color: .sky)
        let there = Library.shared.addSpace(name: "There", color: .ink)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id) }
        let wasOnRight = BrowserRootView.sidebarOnRight
        defer { BrowserRootView.sidebarOnRight = wasOnRight }
        for dark in [false, true] {
            for layout in ["left", "right", "hidden", "split"] {
                BrowserRootView.sidebarOnRight = layout == "right"
                let manager = TabManager(spaceID: here.id)
                defer { manager.invalidate() }
                let leaving = Tab(url: nil, title: "Leaving", spaceID: here.id), beside = Tab(url: nil, title: "Beside", spaceID: here.id)
                let coming = Tab(url: nil, title: "Coming", spaceID: there.id)
                manager.adopt([leaving, beside], in: here.id)
                manager.adopt([coming], in: there.id)
                manager.select(leaving)
                if layout == "split" { manager.makeSplit(leaving, with: beside) }
                let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
                defer { controller.window?.close() }
                controller.window?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                let root = controller.root
                if layout == "hidden" { root.setSidebarVisible(false, animated: false) }
                controller.window?.contentView?.layoutSubtreeIfNeeded()
                root.layoutSubtreeIfNeeded()
                // Opened a moment ago: the split's own move in is done before any swipe.
                RunLoop.current.run(until: Date().addingTimeInterval(Tokens.Motion.swipeSettle.duration + 0.2))
                let page = root.card.frame
                for tab in [leaving, beside, coming] { tab.debugUseSnapshot(pagePicture(page.size)) }
                let label = "\(dark ? "dark" : "light") \(layout)"
                if layout == "split" { #expect(root.paneCards.filter { !$0.isHidden }.count == 2, "\(label): two panes") }
                let space = try #require(Library.shared.space(there.id)), old = try #require(Library.shared.space(here.id))
                // The window stays in the test's appearance. Each picture must match a live card
                // in its own space, including when the other space is light and this one is dark.
                func restingCard(in space: SpaceInfo) -> PageCardView.Look {
                    let card = PageCardView()
                    card.appearance = space.windowAppearance
                    card.isAttached = root.card.isAttached
                    return card.look
                }
                let entering = restingCard(in: space), departing = restingCard(in: old)
                var misses: [String] = []
                func check(_ view: SwipePageView, _ frame: String) {
                    guard !view.isHidden, view.superview != nil else { return }
                    let card = root.card.look, shape = view.debugShape, worn = view.worn
                    if abs(shape.radius - card.radius) > 0.01 { misses.append("\(frame): radius \(shape.radius) for \(card.radius)") }
                    if !shape.continuous || !shape.clips { misses.append("\(frame): curve \(shape.continuous) clips \(shape.clips)") }
                    if layout != "split", shape.corners != card.corners { misses.append("\(frame): corners \(shape.corners.rawValue) for \(card.corners.rawValue)") }
                    if shape.edge != card.edgeWidth || worn.edgeColor != card.edgeColor || worn.edgeOpacity != card.edgeOpacity { misses.append("\(frame): edge") }
                    let resting = view === root.swipeIncoming ? entering : departing
                    if worn.shadowColor != resting.shadowColor || worn.ambientColor != resting.ambientColor { misses.append("\(frame): shadow color") }
                    if worn.shadowOpacity != card.shadowOpacity || worn.shadowRadius != card.shadowRadius
                        || worn.shadowOffset != card.shadowOffset || worn.ambientOpacity != card.ambientOpacity { misses.append("\(frame): shadow") }
                }
                for step in 0...20 {
                    root.slidePages(share: CGFloat(step) / 20 * 0.8, side: -1, incoming: coming, of: space)
                    CATransaction.flush()
                    check(root.swipeIncoming, "\(label) step \(step)")
                    // The live panes slide whole: each at its own size, its strip inside it.
                    for card in root.paneCards where !card.isHidden {
                        let shown = card.layer?.presentation()?.bounds ?? card.bounds
                        if abs(shown.width - card.bounds.width) > 0.5 { misses.append("\(label) step \(step): pane drawn \(shown.width) of \(card.bounds.width)") }
                        if !card.header.isHidden, card.header.superview != nil, !card.bounds.contains(card.convert(card.header.bounds, from: card.header).insetBy(dx: 0.5, dy: 0.5)) {
                            misses.append("\(label) step \(step): strip out of its pane")
                        }
                    }
                    if step == 10 { shot(controller, "slide-\(dark ? "dark" : "light")-\(layout)") }
                }
                root.landPages(side: -1, leaving: leaving, of: old, like: nil, arrived: coming)
                CATransaction.flush()
                let landed = Date()
                var sawLeaving = false
                while Date().timeIntervalSince(landed) < Tokens.Motion.swipeSettle.duration + 0.1 {
                    check(root.swipeIncoming, "\(label) landing")
                    if !root.swipeLeaving.isHidden { sawLeaving = true }
                    check(root.swipeLeaving, "\(label) leaving")
                    RunLoop.current.run(until: Date().addingTimeInterval(1.0 / 60))
                }
                #expect(sawLeaving, "\(label): the page leaving slid out")
                #expect(misses.isEmpty, "\(label): \(misses)")
            }
        }
    }

    /// Every view under `view`.
    private func allViews(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(allViews) }

    private func accent(of id: UUID, in look: NSAppearance) -> [CGFloat] { rgba(Brand.Theme.of(Library.shared.space(id)).accent, in: look) }

    /// Between two pinned pages the star stays filled, in the color of the space whose page it's for: the one switched
    /// to, and in the field a swipe brings in, the one coming.
    @Test func aPinnedPagesStarTakesItsSpacesColor() throws {
        let library = Library.shared, before = library.snapshot
        defer { library.restore(before); HoverHold.release() }
        let green = library.addSpace(name: "Green", color: .fern).id, red = library.addSpace(name: "Red", color: .red).id
        let manager = TabManager(spaceID: green)
        defer { manager.invalidate() }
        let tabs = try [green, red].map { space in
            let url = try #require(URL(string: "http://127.0.0.1:9/star/\(space)"))
            let tab = Tab(url: url, title: "Pinned", spaceID: space)
            manager.adoptBookmarkTab(tab, bookmarkID: try #require(library.addBookmark(url: url, title: "Pinned", to: space)).id)
            return tab
        }
        tabs.reversed().forEach { manager.select($0) }
        try #require(manager.currentSpaceID == green)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar, look = try #require(NSAppearance(named: .aqua))
        func star(_ field: AddressView) -> [CGFloat] { rgba(field.saveButton.tint, in: look) }
        try #require(!close(accent(of: green, in: look), accent(of: red, in: look)))
        #expect(sidebar.address.isSaved && close(star(sidebar.address), accent(of: green, in: look)))
        if !Tokens.Motion.reduceMotion {
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
            try pull(sidebar, from: 0, to: 0.5)
            sidebar.layoutSubtreeIfNeeded()
            let coming = try #require(sidebar.debugAddressView(of: red))
            #expect(coming.isSaved && close(star(coming), accent(of: red, in: look)))
            #expect(close(star(sidebar.address), accent(of: green, in: look)))
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 8)))
        }
        manager.switchToSpace(red)
        #expect(sidebar.address.isSaved && close(star(sidebar.address), accent(of: red, in: look)))
        // Its tab picked from elsewhere (tab search, the tab switcher) goes to the other space too.
        manager.select(tabs[0])
        #expect(sidebar.address.isSaved && close(star(sidebar.address), accent(of: green, in: look)))
    }

    /// The space's color changed: the star, and the translate button at work, follow it.
    @Test func theAddressFollowsItsSpacesNewColor() throws {
        let library = Library.shared, before = library.snapshot
        defer { library.restore(before) }
        var space = library.addSpace(name: "Red", color: .red)
        let look = try #require(NSAppearance(named: .aqua))
        let field = AddressView()
        field.setSaved(true, canSave: true)
        field.setTranslation(available: true, translated: false, translating: true)
        field.space = space.id
        let red = accent(of: space.id, in: look)
        #expect(close(rgba(field.saveButton.tint, in: look), red) && close(rgba(field.translateButton.tint, in: look), red))
        space.hue = 0.55
        library.setLook(space)
        Brand.themeChanged.send(())
        let blue = accent(of: space.id, in: look)
        try #require(!close(red, blue))
        #expect(close(rgba(field.saveButton.tint, in: look), blue) && close(rgba(field.translateButton.tint, in: look), blue))
    }

    /// Swiping from a light space to a dark one, each list keeps its own space's light or dark and inks the whole way,
    /// so no title ever goes dark on black, and the window's color runs from one to the other with the fingers.
    @Test func aSwipeDrawsEachSpaceInItsOwnColors() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        var day = Library.shared.addSpace(name: "Day", color: .sky)
        let night = Library.shared.addSpace(name: "Night", color: .ink)
        defer { Library.shared.removeSpace(day.id); Library.shared.removeSpace(night.id) }
        // Pale blue, day and night alike.
        day.brightness = 0.12
        Library.shared.setLook(day)
        day = try #require(Library.shared.space(day.id))
        let dayLook = day.windowAppearance, nightLook = night.windowAppearance
        try #require(!dayLook.isDark && nightLook.isDark)
        let manager = TabManager(spaceID: day.id)
        defer { manager.invalidate() }
        // The tab checked isn't the one picked, so its title sits on the frame, not on the picked tab's card.
        let dayTab = Tab(url: nil, title: "Day tab", spaceID: day.id), picked = Tab(url: nil, title: "Picked", spaceID: day.id)
        let nightTab = Tab(url: nil, title: "Night tab", spaceID: night.id)
        manager.adopt([dayTab, picked], in: day.id)
        manager.adopt([nightTab], in: night.id)
        manager.select(nightTab)
        manager.select(picked)
        defer { HoverHold.release() }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        let width = sidebar.bounds.width
        try #require(width > 0)

        let dayFrame = rgba(day.inOwnLook(day.frameColor), in: dayLook), nightFrame = rgba(night.inOwnLook(night.frameColor), in: nightLook)
        let nightInk = rgba(Brand.Theme.of(night).rowInk, in: nightLook)
        #expect(Brand.contrast(NSColor(srgbRed: nightInk[0], green: nightInk[1], blue: nightInk[2], alpha: 1),
                               NSColor(srgbRed: nightFrame[0], green: nightFrame[1], blue: nightFrame[2], alpha: 1)) >= 4.5)

        func check(_ share: CGFloat) throws {
            sidebar.layoutSubtreeIfNeeded()
            #expect(inked(fields("Day tab", in: sidebar.list), as: dayLook), "day titles at \(share)")
            let back = rgba(controller.root.layer?.backgroundColor)
            if share == 0 {
                #expect(close(back, dayFrame), "at 0: \(back)")
                return
            }
            let pane = try #require(sidebar.debugShownPane, "no list pulled in at \(share)")
            #expect(pane.effectiveAppearance.isDark)
            let pulled = fields("Night tab", in: pane)
            #expect(pulled.allSatisfy { Brand.Theme.for($0) == Brand.Theme.of(night) })
            #expect(inked(pulled, as: nightLook), "night titles at \(share)")
            #expect(controller.root.debugSwipeIncoming?.tab == nightTab.id, "night's page at \(share)")
            if share >= 1 {
                #expect(close(back, nightFrame), "at 1: \(back)")
            } else {
                let l = lightness(back)
                #expect(l < lightness(dayFrame) && l > lightness(nightFrame), "at \(share): \(back)")
            }
        }

        try check(0)
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        var travelled: CGFloat = 0
        for (share, name) in [(0.3, "030"), (0.7, "070"), (1.0, "100")] as [(CGFloat, String)] {
            while travelled < share * width {
                let step = min(20, share * width - travelled)
                _ = sidebar.handleSwipe(try #require(scroll(-Double(step), phase: 2)))
                travelled += step
            }
            try check(share)
        }
        // Lifted: the window takes the dark space, and the light list leaving keeps its own look on the way out.
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        #expect(manager.currentSpaceID == night.id)
        #expect(controller.window?.effectiveAppearance.isDark == true && !sidebar.list.effectiveAppearance.isDark)
        // The settling frame: both lists already in their own ink.
        sidebar.layoutSubtreeIfNeeded()
        #expect(inked(fields("Night tab", in: try #require(sidebar.debugShownPane)), as: nightLook))
        #expect(inked(fields("Day tab", in: sidebar.list), as: dayLook))
        try await Task.sleep(for: .seconds(2.8))
        sidebar.layoutSubtreeIfNeeded()
        #expect(sidebar.debugShownPane == nil && sidebar.list.effectiveAppearance.isDark)
        #expect(inked(fields("Night tab", in: sidebar.list), as: nightLook))
        #expect(controller.root.debugSwipeIncoming == nil)
    }

    @Test func theDebugFlickSpeedsUpLiftsAndCoasts() {
        let steps = DebugBridge.flick(width: 260, seconds: 0.4)
        #expect(steps.first?.phase == 1)
        #expect(abs((steps.last?.time ?? 0) - 0.4) < 0.03)
        let fingers = steps.filter { $0.phase == 2 }
        // Ease-in: each step at least as far as the one before.
        #expect(zip(fingers, fingers.dropFirst()).allSatisfy { $1.dx >= $0.dx })
        #expect(abs(fingers.map(\.dx).reduce(0, +) - 260 * 0.42) < 0.5)
        #expect(steps.contains { $0.phase == 4 })
        let coast = steps.filter { $0.momentum != 0 }
        #expect(coast.first?.momentum == 1 && coast.last?.momentum == 3)
        #expect(zip(coast, coast.dropFirst()).allSatisfy { $1.dx <= $0.dx })
    }

    /// A navigation finishing mid-swipe discards the picture under test. Load loopback pages
    /// before setting up the pictures, independent of DNS and the Mac's proxy.
    private func waitForSplitPages(_ tabs: [Tab]) async throws {
        let start = Date()
        while !tabs.allSatisfy({ $0.hasLoadedOnce && $0.pageShows && $0.webView?.isLoading == false }) {
            try #require(Date().timeIntervalSince(start) < 10, "Split pages did not finish loading")
            try await Task.sleep(for: .milliseconds(20))
        }
        for tab in tabs { try #require(!tab.showsErrorPage, "Page failed: \(tab.title)") }
    }

    /// Swiping into a space whose tab is in a split, the page coming in is that split: each pane's own picture where the
    /// pane sits once landed, side by side, on every frame of the swipe and its landing, never one pane stretched over
    /// both.
    @Test func aSwipeIntoASplitShowsBothPanes() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let home = Library.shared.addSpace(name: "Home", color: .sky)
        let work = Library.shared.addSpace(name: "Work", color: .ink)
        defer { Library.shared.removeSpace(home.id); Library.shared.removeSpace(work.id); HoverHold.release() }
        let manager = TabManager(spaceID: home.id)
        defer { manager.invalidate() }
        let alone = Tab(url: nil, title: "Alone", spaceID: home.id)
        manager.adopt([alone], in: home.id)
        manager.select(alone)
        // With addresses, as any page with a picture has: a picture is drawn only for the address it's of.
        let server = try LocalPageServer { _, _ in .html("<title>Split</title><p>Page</p>") }
        defer { server.stop() }
        let site = try await server.start()
        let left = Tab(url: site.appendingPathComponent("gui"), title: "gui", spaceID: work.id)
        let right = Tab(url: site.appendingPathComponent("ug"), title: "ug", spaceID: work.id)
        manager.adopt([left, right], in: work.id)
        manager.select(left)
        manager.makeSplit(left, with: right)
        manager.select(right)
        manager.switchToSpace(home.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let root = controller.root, sidebar = controller.sidebar
        let size = root.card.frame.size
        try await waitForSplitPages([left, right])
        for tab in [alone, left, right] { tab.debugUseSnapshot(pagePicture(size)) }
        try await Task.sleep(for: .milliseconds(600))

        /// Where each tab's picture is drawn in the page coming in, in its own terms.
        func shown() -> [UUID: NSRect] {
            var found: [UUID: NSRect] = [:]
            guard let top = root.swipeIncoming.layer, !root.swipeIncoming.isHidden else { return found }
            // The panes are views: their layers join the picture's as the frame goes to the screen.
            CATransaction.flush()
            func walk(_ layer: CALayer) {
                if let contents = layer.contents as AnyObject?, !layer.isHidden, layer.opacity > 0 {
                    for tab in [left, right] where contents === tab.snapshot || contents === tab.readySnapshot.map({ $0 as AnyObject }) {
                        found[tab.id] = layer.convert(layer.bounds, to: top)
                    }
                }
                layer.sublayers?.forEach(walk)
            }
            walk(top)
            return found
        }
        var frames: [(String, [UUID: NSRect], NSSize)] = []
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        var at: CGFloat = 0
        for share in [0.15, 0.3, 0.5, 0.7, 0.9] as [CGFloat] {
            try pull(sidebar, from: at, to: share)
            at = share
            root.layoutSubtreeIfNeeded()
            frames.append(("\(Int(share * 100))%", shown(), root.swipeIncoming.bounds.size))
        }
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        root.layoutSubtreeIfNeeded()
        frames.append(("lift", shown(), root.swipeIncoming.bounds.size))
        try await Task.sleep(for: .milliseconds(60))
        frames.append(("landing", shown(), root.swipeIncoming.bounds.size))
        try await Task.sleep(for: .seconds(2.5))
        #expect(manager.currentSpaceID == work.id)
        // The split as it sits once landed, from the page area's left edge.
        let panes = root.paneCards.filter { !$0.isHidden }
        try #require(panes.count == 2)
        let area = panes.reduce(panes[0].frame) { $0.union($1.frame) }
        let landed = [left.id: panes[0].frame, right.id: panes[1].frame].mapValues { NSRect(x: $0.minX - area.minX, y: 0, width: $0.width, height: 0) }
        for (name, seen, view) in frames {
            for tab in [left, right] {
                let want = try #require(landed[tab.id])
                guard let got = seen[tab.id] else { Issue.record("\(name): no picture of \(tab.title)"); continue }
                #expect(abs(got.minX - want.minX) < 1.5 && abs(got.width - want.width) < 1.5, "\(name) \(tab.title): \(got) for \(want)")
                #expect(got.height > view.height * 0.8, "\(name) \(tab.title): \(got) in \(view)")
            }
        }
    }

    /// A split shown after one page at the same size has each pane where it sits at once, before any layout: the
    /// landing goes to the screen before the window lays out again.
    @Test func aSplitAfterOnePagePlacesItsPanesWithoutALayout() throws {
        let space = Library.shared.addSpace(name: "Work", color: .ink)
        defer { Library.shared.removeSpace(space.id) }
        let alone = Tab(url: nil, title: "Alone", spaceID: space.id)
        let left = Tab(url: nil, title: "Left", spaceID: space.id), right = Tab(url: nil, title: "Right", spaceID: space.id)
        let size = NSSize(width: 800, height: 600)
        for tab in [alone, left, right] { tab.debugUseSnapshot(pagePicture(size)) }
        let page = SwipePageView(frame: NSRect(origin: .zero, size: size))
        page.show(alone, of: space)
        #expect(page.debugPanes.frames.isEmpty)
        let frames = [NSRect(x: 0, y: 0, width: 396, height: 600), NSRect(x: 404, y: 0, width: 396, height: 600)]
        let shape = TileShape(regions: [.left, .right])
        let strip = PageCardView.Strip(), bar = PaneHeaderView.height
        /// Each pane's strip and page where they're drawn right now, and its strip's buttons, with no layout first.
        func placed() -> [(strip: NSRect?, page: NSRect, buttons: [String])] {
            zip(page.debugPaneParts, page.debugStrips).map { part, header in
                (part.strip.map { page.convert($0, from: nil) }, page.convert(part.page, from: nil), reading(of: header, laysOut: false))
            }
        }
        func check(_ frames: [NSRect], _ name: String) {
            let now = placed()
            #expect(now.count == frames.count, "\(name)")
            for (pane, frame) in zip(now, frames) {
                #expect(pane.strip == NSRect(x: frame.minX, y: 0, width: frame.width, height: bar), "\(name): strip \(String(describing: pane.strip)) in \(frame)")
                #expect(pane.page == NSRect(x: frame.minX, y: bar, width: frame.width, height: frame.height - bar), "\(name): page \(pane.page) in \(frame)")
            }
            // The strips' own buttons are where a layout puts them.
            let buttons = now.map(\.buttons)
            page.layoutSubtreeIfNeeded()
            #expect(buttons == page.debugStrips.map { reading(of: $0) }, "\(name): \(buttons)")
            #expect(page.debugStrips.allSatisfy { $0.closeTab.frame.width > 0 && $0.closeTab.frame.maxX > $0.bounds.width - 40 }, "\(name)")
        }
        page.show(left, of: space, panes: [SwipePane(tab: left, frame: frames[0], strip: strip, shape: shape), SwipePane(tab: right, frame: frames[1], strip: strip, shape: shape)])
        #expect(page.debugPanes.frames == frames)
        #expect(page.debugPanes.shadow == frames[0].union(frames[1]))
        check(frames, "first shown")
        let other = [NSRect(x: 0, y: 0, width: 500, height: 600), NSRect(x: 508, y: 0, width: 292, height: 600)]
        page.show(left, of: space, panes: [SwipePane(tab: left, frame: other[0], strip: strip, shape: shape), SwipePane(tab: right, frame: other[1], strip: strip, shape: shape)])
        #expect(page.debugPanes.frames == other)
        check(other, "other frames")
        page.show(alone, of: space)
        #expect(page.debugPanes.frames.isEmpty && page.debugPanes.shadow == page.bounds)
        // Back to a split after one page, as leaving a split after leaving a page alone.
        page.show(left, of: space, panes: [SwipePane(tab: right, frame: frames[0], strip: strip, shape: shape), SwipePane(tab: left, frame: frames[1], strip: strip, shape: shape)])
        check(frames, "after one page")
    }

    /// Hidden, a swipe's picture lets go of its pages: a page closed after the swipe is gone, and its strip no longer
    /// watches it. Shown or put away, the picture never keeps a page alive.
    @Test func aSwipesPictureKeepsNoPageAlive() throws {
        let space = Library.shared.addSpace(name: "Work", color: .ink)
        defer { Library.shared.removeSpace(space.id) }
        let page = SwipePageView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        weak var gone: Tab?
        weak var other: Tab?
        do {
            let left = Tab(url: URL(string: "https://left.invalid/"), title: "Left", spaceID: space.id)
            let right = Tab(url: URL(string: "https://right.invalid/"), title: "Right", spaceID: space.id)
            for tab in [left, right] { tab.debugUseSnapshot(pagePicture(NSSize(width: 396, height: 570))) }
            gone = left
            other = right
            let shape = TileShape(regions: [.left, .right]), strip = PageCardView.Strip()
            page.isHidden = false
            page.show(left, of: space, panes: [SwipePane(tab: left, frame: NSRect(x: 0, y: 0, width: 396, height: 600), strip: strip, shape: shape),
                                               SwipePane(tab: right, frame: NSRect(x: 404, y: 0, width: 396, height: 600), strip: strip, shape: shape)])
            #expect(page.debugStrips.map { $0.tab?.id } == [left.id, right.id])
            page.isHidden = true
            #expect(page.debugStrips.allSatisfy { $0.tab == nil }, "the strips watch nothing once the picture is put away")
        }
        #expect(gone == nil && other == nil)
    }

    /// The buttons in a swipe's picture of a strip are a picture: the pointer over one lights nothing.
    @Test func aPicturedStripsButtonsDoNotHover() throws {
        let strip = PaneHeaderView(frame: NSRect(x: 0, y: 0, width: 500, height: PaneHeaderView.height))
        strip.layoutSubtreeIfNeeded()
        strip.back.mouseEntered(with: try entered(strip.back))
        #expect(strip.back.isHovered)
        strip.makePicture()
        #expect(!strip.back.isHovered)
        for button in [strip.back, strip.reload, strip.closeTab, strip.address.siteControls] {
            button.mouseEntered(with: try entered(button))
            #expect(!button.isHovered)
        }
        strip.address.mouseEntered(with: try entered(strip.address))
        #expect(!strip.address.isHovered)
    }

    /// A page's picture starts under what its card has above the page: the band behind the bar and a file's bar, and
    /// in a split the pane's strip too.
    @Test func aPagesPictureStartsUnderItsBandAndFileBar() throws {
        let space = Library.shared.addSpace(name: "Work", color: .ink)
        defer { Library.shared.removeSpace(space.id) }
        let alone = Tab(url: nil, title: "Alone", spaceID: space.id), beside = Tab(url: nil, title: "Beside", spaceID: space.id)
        let size = NSSize(width: 800, height: 600)
        for tab in [alone, beside] { tab.debugUseSnapshot(pagePicture(size)) }
        let page = SwipePageView(frame: NSRect(origin: .zero, size: size))
        page.show(alone, of: space)
        #expect(page.convert(page.debugPage, from: nil) == page.bounds)
        page.show(alone, of: space, band: 52, under: 44)
        #expect(page.convert(page.debugPage, from: nil) == NSRect(x: 0, y: 96, width: 800, height: 504))
        page.show(alone, of: space)
        #expect(page.convert(page.debugPage, from: nil) == page.bounds)
        let shape = TileShape(regions: [.left, .right]), strip = PaneHeaderView.height
        let frames = [NSRect(x: 0, y: 0, width: 396, height: 600), NSRect(x: 404, y: 0, width: 396, height: 600)]
        page.show(alone, of: space, panes: [SwipePane(tab: alone, frame: frames[0], band: 20, strip: PageCardView.Strip(), shape: shape, under: 44),
                                            SwipePane(tab: beside, frame: frames[1], strip: PageCardView.Strip(floats: true), focused: false, shape: shape)])
        page.layoutSubtreeIfNeeded()
        let parts = page.debugPaneParts.map { (strip: $0.strip.map { page.convert($0, from: nil) }, page: page.convert($0.page, from: nil)) }
        try #require(parts.count == 2)
        #expect(parts[0].strip == NSRect(x: 0, y: 20, width: 396, height: strip))
        #expect(parts[0].page == NSRect(x: 0, y: 20 + strip + 44, width: 396, height: 600 - 20 - strip - 44))
        // A strip away until the pointer brings it takes no room and isn't drawn.
        #expect(parts[1].strip == nil)
        #expect(parts[1].page == frames[1])
    }

    // MARK: A split's strips in a swipe

    /// A page's picture all in magenta, a color no card or strip has.
    private func markedPicture(_ size: NSSize) -> NSImage {
        let context = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        // Pixels, as a picture from WebKit or disk is: made ready off the main thread.
        let data = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        let image = NSImage(data: data)!
        image.size = size
        return image
    }

    /// A pane as drawn, in the window: its card, its strip while one shows (and how strong) and its page.
    private struct PaneParts {
        var card: NSRect
        var strip: NSRect?
        var stripAlpha: CGFloat
        var page: NSRect

        /// What differs from `other` by more than half a point.
        func differences(from other: PaneParts) -> [String] {
            func far(_ a: NSRect, _ b: NSRect) -> Bool {
                abs(a.minX - b.minX) > 0.5 || abs(a.minY - b.minY) > 0.5 || abs(a.maxX - b.maxX) > 0.5 || abs(a.maxY - b.maxY) > 0.5
            }
            var found: [String] = []
            if far(card, other.card) { found.append("card \(card) for \(other.card)") }
            if far(page, other.page) { found.append("page \(page) for \(other.page)") }
            switch (strip, other.strip) {
            case (nil, nil): break
            case let (a?, b?):
                if far(a, b) { found.append("strip \(a) for \(b)") }
                if abs(stripAlpha - other.stripAlpha) > 0.01 { found.append("strip at \(stripAlpha) for \(other.stripAlpha)") }
            default: found.append("strip \(String(describing: strip)) for \(String(describing: other.strip))")
            }
            return found
        }
    }

    /// The live panes as they sit now, by the tab each shows.
    private func liveParts(_ root: BrowserRootView) -> [UUID: PaneParts] {
        var found: [UUID: PaneParts] = [:]
        for card in root.paneCards where !card.isHidden {
            guard let tab = card.header.tab else { continue }
            let top = card.pageTop
            let page = NSRect(x: card.frame.minX, y: card.frame.minY + top, width: card.frame.width, height: card.frame.height - top)
            let shows = card.strip != nil && !card.header.isHidden && card.debugStripAlpha > 0
            found[tab.id] = PaneParts(card: card.convert(card.bounds, to: nil), strip: shows ? card.header.convert(card.header.bounds, to: nil) : nil,
                                      stripAlpha: card.debugStripAlpha, page: root.convert(page, to: nil))
        }
        return found
    }

    /// The panes a swipe's picture draws now; none while it's hidden or shows one page.
    /// `laysOut` off reads them as they are, with no layout first: what a frame flushed right now would draw.
    private func pictured(_ view: SwipePageView, laysOut: Bool = true) -> [UUID: PaneParts]? {
        guard !view.isHidden, view.superview != nil, view.showsSplit else { return nil }
        if laysOut { view.layoutSubtreeIfNeeded() }
        return Dictionary(uniqueKeysWithValues: view.debugPaneParts.map { ($0.tab, PaneParts(card: $0.card, strip: $0.strip, stripAlpha: $0.stripAlpha, page: $0.page)) })
    }

    /// What a strip shows: its address, and each button's place, state and symbol.
    private func reading(of strip: PaneHeaderView, laysOut: Bool = true) -> [String] {
        if laysOut { strip.layoutSubtreeIfNeeded() }
        let buttons: [(String, IconButton)] = [("back", strip.back), ("forward", strip.forward), ("reload", strip.reload), ("zoom", strip.zoom), ("swap", strip.swap),
                                               ("orientation", strip.orientation), ("reset", strip.resetLayout), ("separate", strip.close), ("more", strip.more),
                                               ("close", strip.closeTab)]
        var lines = buttons.map { name, button in
            button.isHidden ? "\(name) hidden" : "\(name) \(button.frame) \(name == "reload" ? "" : button.symbol) \(name == "back" || name == "forward" ? "\(button.isEnabled)" : "")"
        }
        lines.append("address \(strip.address.isHidden ? "hidden" : "\(strip.address.frame)") \(strip.address.text)")
        lines.append("ink \(strip.appearance?.name.rawValue ?? "inherited")")
        return lines
    }

    /// `view`'s own layers as they draw now, read a point at a time from its top left.
    private func pixels(of view: NSView) throws -> (NSPoint) -> [CGFloat] {
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        CATransaction.flush()
        let size = view.bounds.size, layer = try #require(view.layer)
        let context = try #require(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        if view.isFlipped { context.translateBy(x: 0, y: size.height); context.scaleBy(x: 1, y: -1) }
        layer.render(in: context)
        let image = try #require(context.makeImage())
        let bitmap = NSBitmapImageRep(cgImage: image)
        return { point in
            guard let color = bitmap.colorAt(x: Int(point.x), y: Int(point.y))?.usingColorSpace(.sRGB) else { return [] }
            return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
        }
    }

    private func isMagenta(_ c: [CGFloat]) -> Bool { c.count == 4 && c[0] > 0.8 && c[1] < 0.5 && c[2] > 0.8 }

    /// A window on Home, one page, beside Work, whose tab is a split laid out as `layout` ("side", "stacked", "three",
    /// "four"), its second page the one in focus. `dark`: Work is the dark space, else Home is.
    /// `pages`: where the split's pages are, for real ones; else addresses that never answer.
    private func besideASplit(_ layout: String, dark: Bool = true, pages: [URL]? = nil, homePage: URL? = nil,
                              _ body: @MainActor (BrowserWindowController, _ home: SpaceInfo, _ work: SpaceInfo, _ alone: Tab, _ panes: [Tab]) async throws -> Void) async throws {
        let home = Library.shared.addSpace(name: "Home", color: dark ? .sky : .ink)
        let work = Library.shared.addSpace(name: "Work", color: dark ? .ink : .sky)
        defer { Library.shared.removeSpace(home.id); Library.shared.removeSpace(work.id); HoverHold.release() }
        let manager = TabManager(spaceID: home.id)
        defer { manager.invalidate() }
        let alone = Tab(url: homePage ?? URL(string: "https://alone.invalid/"), title: "Alone", spaceID: home.id)
        manager.adopt([alone], in: home.id)
        manager.select(alone)
        let count = layout == "three" ? 3 : layout == "four" ? 4 : 2
        let panes = (0..<count).map { Tab(url: pages?[$0] ?? URL(string: "https://pane-\($0).invalid/docs/page"), title: "Pane \($0)", spaceID: work.id) }
        manager.adopt(panes, in: work.id)
        manager.select(panes[0])
        manager.makeSplit(panes[0], with: panes[1], vertical: layout == "stacked")
        for (tab, region) in zip(panes.dropFirst(2), [TileRegion.bottomRight, .bottomLeft]) {
            let placed = try #require(TileShape.placing(region, beside: manager.split(for: panes[0])?.shape.regions ?? []))
            manager.tile(tab, beside: panes[0], .place(region: region, regions: placed))
        }
        try #require(manager.split(for: panes[0])?.count == count)
        manager.select(panes[1])
        manager.switchToSpace(home.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        try await body(controller, try #require(Library.shared.space(home.id)), try #require(Library.shared.space(work.id)), alone, panes)
    }

    /// Runs `body` with Show bars above split pages `on`, then puts the setting back.
    private func withStrips(_ on: Bool, _ body: @MainActor () async throws -> Void) async throws {
        let saved = UserDefaults.standard.object(forKey: "ShowsPaneStrips")
        defer {
            UserDefaults.standard.set(saved, forKey: "ShowsPaneStrips")
            NotificationCenter.default.post(name: PaneStrips.changed, object: nil)
        }
        PaneStrips.shown = on
        try await body()
    }

    /// Swiping into a split and back out of it, every frame of the drag and the landing draws each pane as it rests:
    /// its strip where the card has it and reading as it does (none with the bars turned off), and the page's picture
    /// under it at the page's own frame. So nothing appears, moves or changes size as the fingers lift or the landing
    /// ends. Side by side, stacked and three pages, the bars on and off.
    @Test func aSwipeDrawsASplitsStripsAsTheyRest() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        // Localhost shows developer tools on the single page. The incoming split
        // must drop that toolbar and show each strip inside its own card.
        let place = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = place }
        BrowserRootView.addressBarPlace = .off
        let server = try LocalPageServer { _, _ in .html("<title>Split</title><p>Page</p>") }
        defer { server.stop() }
        let site = try await server.start()
        let pages = (0..<3).map { site.appendingPathComponent("pane-\($0)") }
        for strips in [true, false] {
            for (layout, dark) in ["side", "stacked", "three"].flatMap({ layout in [true, false].map { (layout, $0) } }) {
                try await withStrips(strips) {
                    try await besideASplit(layout, dark: dark, pages: pages, homePage: site.appendingPathComponent("alone")) { controller, _, work, alone, panes in
                        let label = "\(layout), \(dark ? "dark" : "light"), bars \(strips ? "on" : "off")"
                        let root = controller.root, sidebar = controller.sidebar, manager = controller.tabManager
                        let size = root.card.frame.size
                        try await waitForSplitPages([alone] + panes)
                        for tab in [alone] + panes {
                            tab.debugUseSnapshot(markedPicture(size))
                            tab.prepareReadySnapshot()
                        }
                        try await Task.sleep(for: .milliseconds(600))
                        try #require(([alone] + panes).allSatisfy { $0.readySnapshot != nil }, "\(label): every page's picture is ready")
                        let width = sidebar.bounds.width

                        // Into the split: its picture comes in.
                        var coming: [(String, [UUID: PaneParts])] = []
                        var readings: [UUID: [String]] = [:]
                        var stripPixels: [(UUID, [CGFloat], [CGFloat])] = []
                        @MainActor func see(_ name: String) { if let parts = pictured(root.swipeIncoming) { coming.append((name, parts)) } }
                        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
                        for step in 1...30 {
                            _ = sidebar.handleSwipe(try #require(scroll(-Double(width) * 0.03, phase: 2)))
                            see("drag \(step)")
                            guard step == 15 else { continue }
                            #expect(coming.count == 15, "\(label): the split's picture shows from the first move")
                            let read = try pixels(of: root.swipeIncoming)
                            let inPicture = { (rect: NSRect) in root.swipeIncoming.convert(rect, from: nil) }
                            for (strip, part) in zip(root.swipeIncoming.debugStrips, root.swipeIncoming.debugPaneParts) {
                                readings[part.tab] = reading(of: strip)
                                // Just under the card's top, a third of the way along: clear of buttons and address.
                                let card = inPicture(part.card), page = inPicture(part.page)
                                stripPixels.append((part.tab, read(NSPoint(x: card.minX + card.width * 0.3, y: card.minY + 3)),
                                                    read(NSPoint(x: page.minX + page.width * 0.3, y: page.minY + 3))))
                            }
                        }
                        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
                        see("lift")
                        let lifted = Date()
                        // Every frame the test host gets until the picture is put away, however long a busy Mac takes.
                        while !root.swipeIncoming.isHidden, Date().timeIntervalSince(lifted) < 30 {
                            try await Task.sleep(for: .milliseconds(16))
                            see("landing \(Int(Date().timeIntervalSince(lifted) * 1000)) ms")
                        }
                        try await Task.sleep(for: .milliseconds(500))
                        #expect(manager.currentSpaceID == work.id, "\(label)")
                        #expect(root.swipeIncoming.isHidden, "\(label): the picture is gone once landed")
                        // Every move's frame and the lift's are of the picture, whatever came after.
                        #expect(coming.count > 30 && coming[30].0 == "lift", "\(label): \(coming.count) frames of the picture")
                        root.layoutSubtreeIfNeeded()
                        let landed = liveParts(root)
                        try #require(landed.count == panes.count, "\(label): \(landed.count) panes landed")
                        // The bars on, each strip is on its card and its page starts under it; off, none shows.
                        for tab in panes {
                            let part = try #require(landed[tab.id])
                            #expect((part.strip != nil) == strips, "\(label) \(tab.title): live strip \(String(describing: part.strip))")
                            #expect(abs(part.card.height - part.page.height - (strips ? PaneHeaderView.height : 0)) < 0.5, "\(label) \(tab.title)")
                            #expect(abs(part.stripAlpha - (!strips ? 0 : tab === panes[1] ? 1 : Tokens.Color.unfocusedPaneAlpha)) < 0.01, "\(label) \(tab.title)")
                        }
                        var misses: [String] = []
                        for (name, parts) in coming {
                            for tab in panes {
                                guard let got = parts[tab.id], let want = landed[tab.id] else { misses.append("\(name) \(tab.title): not drawn"); continue }
                                misses += got.differences(from: want).map { "\(name) \(tab.title): \($0)" }
                            }
                        }
                        #expect(misses.isEmpty, "\(label), coming in: \(misses.prefix(6)) of \(misses.count)")
                        // The strips read as the live ones do.
                        for card in root.paneCards where !card.isHidden && strips {
                            guard let tab = card.header.tab else { continue }
                            #expect(readings[tab.id] == reading(of: card.header), "\(label) \(tab.title): \(readings[tab.id] ?? []) for \(reading(of: card.header))")
                        }
                        // On: the strip's room is the card's ground, and the page's picture starts under it. Off: the
                        // picture runs up to the card's top.
                        #expect(stripPixels.count == panes.count, "\(label)")
                        for (id, atTop, underStrip) in stripPixels {
                            #expect(isMagenta(atTop) == !strips, "\(label) \(id): the card's top is \(atTop)")
                            #expect(isMagenta(underStrip), "\(label) \(id): the page's top is \(underStrip)")
                        }

                        // Back out of it: the live split slides with the fingers, then its picture goes on out.
                        let before = landed
                        var going: [(String, [UUID: PaneParts])] = []
                        var slid: [String] = []
                        @MainActor func seeLeaving(_ name: String, laysOut: Bool = true) {
                            if let parts = pictured(root.swipeLeaving, laysOut: laysOut) { going.append((name, parts)) }
                        }
                        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
                        for step in 1...30 {
                            _ = sidebar.handleSwipe(try #require(scroll(Double(width) * 0.03, phase: 2)))
                            let now = liveParts(root)
                            for tab in panes {
                                guard let got = now[tab.id], let want = before[tab.id] else { slid.append("drag \(step) \(tab.title): gone"); continue }
                                slid += got.differences(from: want).map { "drag \(step) \(tab.title): \($0)" }
                            }
                        }
                        #expect(slid.isEmpty, "\(label), going out live: \(slid.prefix(6)) of \(slid.count)")
                        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
                        seeLeaving("lift", laysOut: false)
                        let left = Date()
                        while !root.swipeLeaving.isHidden, Date().timeIntervalSince(left) < 30 {
                            try await Task.sleep(for: .milliseconds(16))
                            seeLeaving("landing \(Int(Date().timeIntervalSince(left) * 1000)) ms")
                        }
                        try await Task.sleep(for: .milliseconds(500))
                        #expect(manager.currentSpaceID != work.id, "\(label)")
                        // The lift's frame is the split's picture: the one frame there always is.
                        #expect(going.first?.0 == "lift", "\(label): \(going.map(\.0).prefix(3)) of the split going out")
                        misses = []
                        for (name, parts) in going {
                            for tab in panes {
                                guard let got = parts[tab.id], let want = before[tab.id] else { misses.append("\(name) \(tab.title): not drawn"); continue }
                                misses += got.differences(from: want).map { "\(name) \(tab.title): \($0)" }
                            }
                        }
                        #expect(misses.isEmpty, "\(label), going out: \(misses.prefix(6)) of \(misses.count)")
                    }
                }
            }
        }
    }

    /// The tab overview draws a split's card as its panes rest in the window, scaled to the card: each strip where its
    /// card has it, as strong (none with the bars off), and each page under it, within a point. The strips are
    /// pictures: nothing on the card answers the pointer but the card. Side by side and stacked, light and dark, the
    /// bars on and off; shots to build/test-logs/shots.
    @Test func theOverviewDrawsASplitsStripsAsTheyRest() async throws {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        for strips in [true, false] {
            for (layout, dark) in ["side", "stacked"].flatMap({ layout in [true, false].map { (layout, $0) } }) {
                try await withStrips(strips) {
                    try await besideASplit(layout, dark: dark) { controller, _, work, _, panes in
                        let label = "\(layout), \(dark ? "dark" : "light"), bars \(strips ? "on" : "off")"
                        let root = controller.root, manager = controller.tabManager
                        for tab in panes {
                            tab.debugUseSnapshot(markedPicture(root.card.frame.size))
                            tab.prepareReadySnapshot()
                        }
                        manager.switchToSpace(work.id)
                        manager.select(panes[1])
                        try await Task.sleep(for: .milliseconds(400))
                        root.layoutSubtreeIfNeeded()
                        let live = liveParts(root)
                        try #require(live.count == 2, "\(label): \(live.count) live panes")
                        controller.desk.show()
                        try await Task.sleep(for: .milliseconds(1200))
                        let content = try #require(controller.window?.contentView)
                        content.layoutSubtreeIfNeeded()
                        let card = try #require(all(content).compactMap { $0 as? TabThumbnailView }.first { $0.pages.count == 2 && $0.window != nil }, "\(label)")
                        let parts = card.debugRestingParts
                        try #require(parts.count == 2, "\(label): \(parts.count) panes on the card")
                        // The page area onto the card's picture.
                        let area = root.convert(root.cardFrame, to: nil), clip = card.imageClip.convert(card.imageClip.bounds, to: nil)
                        let sx = clip.width / area.width, sy = clip.height / area.height
                        func onCard(_ r: NSRect) -> NSRect {
                            NSRect(x: clip.minX + (r.minX - area.minX) * sx, y: clip.minY + (r.minY - area.minY) * sy, width: r.width * sx, height: r.height * sy)
                        }
                        func far(_ a: NSRect, _ b: NSRect) -> Bool {
                            abs(a.minX - b.minX) > 1 || abs(a.minY - b.minY) > 1 || abs(a.maxX - b.maxX) > 1 || abs(a.maxY - b.maxY) > 1
                        }
                        for ((tab, part), drawn) in zip(zip(card.pages, parts), card.picture.debugParts) {
                            let want = try #require(live[tab.id], "\(label) \(tab.title)")
                            let cardWant = onCard(want.card.intersection(area)), pageWant = onCard(want.page.intersection(area))
                            #expect(!far(part.card, cardWant), "\(label) \(tab.title): card \(part.card) for \(cardWant)")
                            #expect(!far(part.page, pageWant), "\(label) \(tab.title): page \(part.page) for \(pageWant)")
                            #expect((part.strip != nil) == (want.strip != nil), "\(label) \(tab.title): strip \(String(describing: part.strip)) for \(String(describing: want.strip))")
                            #expect((part.strip != nil) == strips, "\(label) \(tab.title)")
                            if let got = part.strip, let strip = want.strip {
                                #expect(!far(got, onCard(strip)), "\(label) \(tab.title): strip \(got) for \(onCard(strip))")
                                #expect(abs(CGFloat(drawn.stripLayer?.opacity ?? 0) - want.stripAlpha) < 0.01, "\(label) \(tab.title): strip at \(drawn.stripLayer?.opacity ?? 0)")
                                #expect(drawn.stripLayer?.contents != nil, "\(label) \(tab.title): the strip is drawn")
                                // Only the card answers there: the strip is a picture.
                                let point = try #require(card.superview).convert(NSPoint(x: got.midX, y: got.midY), from: nil)
                                #expect(card.hitTest(point) === card, "\(label) \(tab.title): \(String(describing: card.hitTest(point)))")
                            }
                        }
                        #expect(!all(card).contains { $0 is PaneHeaderView }, "\(label): no live strip on the card")
                        for painter in all(root).compactMap({ $0 as? StripPainter }) {
                            #expect(painter.hitTest(NSPoint(x: painter.frame.midX, y: painter.frame.midY)) == nil)
                            #expect(painter.accessibilityChildren()?.isEmpty == true)
                            #expect(!painter.frame.intersects(root.bounds), "\(label): the painter is out of sight")
                        }
                        try ContentPolishShots.save(content, "overview-split-\(layout)-bars-\(strips ? "on" : "off")", dark: dark)
                        try ContentPolishShots.save(card, "overview-split-card-\(layout)-bars-\(strips ? "on" : "off")", dark: dark, scale: 4)
                        controller.desk.hide(openingTab: nil)
                        try await Task.sleep(for: .milliseconds(500))
                    }
                }
            }
        }
    }

    /// The same with the window laid out other ways: the sidebar hidden, the address above the page (the top panes'
    /// strips are up in the bar, their cards reaching up behind it), four pages, and the page framed. The picture's
    /// cards, strips and pages are where the live ones are once the space has switched.
    @Test func aSplitsPictureMatchesItsCardsInEveryWindowLayout() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let place = BrowserRootView.addressBarPlace, borderless = BrowserRootView.isBorderless
        defer { BrowserRootView.addressBarPlace = place; BrowserRootView.isBorderless = borderless }
        for strips in [true, false] {
            for (window, layout) in [("hidden", "side"), ("above", "side"), ("above", "stacked"), ("above framed", "three"), ("framed", "four"), ("docked", "four")] {
                BrowserRootView.addressBarPlace = window.hasPrefix("above") ? .always : .off
                BrowserRootView.isBorderless = !window.hasSuffix("framed")
                try await withStrips(strips) {
                    try await besideASplit(layout) { controller, home, work, alone, panes in
                        let label = "\(window) \(layout), bars \(strips ? "on" : "off")"
                        let root = controller.root, manager = controller.tabManager
                        controller.placeAddress()
                        if window == "hidden" { root.setSidebarVisible(false, animated: false) }
                        root.layoutSubtreeIfNeeded()
                        try await Task.sleep(for: .milliseconds(400))
                        let pair = try #require(manager.split(for: panes[0]))
                        let split = (panes: pair.ids.compactMap { manager.tab(with: $0) }, shape: pair.shape)
                        var coming: [(String, [UUID: PaneParts])] = []
                        for step in 1...10 {
                            root.slidePages(share: CGFloat(step) / 10 * 0.9, side: -1, incoming: panes[1], split: split, of: work)
                            if let parts = pictured(root.swipeIncoming) { coming.append(("drag \(step)", parts)) }
                        }
                        #expect(coming.count == 10, "\(label)")
                        root.restPages()
                        manager.switchToSpace(work.id)
                        try await Task.sleep(for: .milliseconds(900))
                        root.layoutSubtreeIfNeeded()
                        let landed = liveParts(root)
                        try #require(landed.count == panes.count, "\(label): \(landed.count) panes")
                        var misses: [String] = []
                        for (name, parts) in coming {
                            for tab in panes {
                                guard let got = parts[tab.id], let want = landed[tab.id] else { misses.append("\(name) \(tab.title): not drawn"); continue }
                                misses += got.differences(from: want).map { "\(name) \(tab.title): \($0)" }
                            }
                        }
                        #expect(misses.isEmpty, "\(label), coming in: \(misses.prefix(6)) of \(misses.count)")

                        // Going out: the picture that takes over from the live split at the lift. The page coming in
                        // is one card: its picture where its page rests, under the bar its card reaches behind.
                        root.slidePages(share: 0.6, side: 1, incoming: alone, of: home)
                        let one = PaneParts(card: root.swipeIncoming.convert(root.swipeIncoming.bounds, to: nil), strip: nil, stripAlpha: 0, page: root.swipeIncoming.debugPage)
                        root.landPages(side: 1, leaving: panes[1], split: split, of: work, like: nil, arrived: alone, early: true, arrivingEmpty: false)
                        let going = try #require(pictured(root.swipeLeaving), "\(label)")
                        misses = []
                        for tab in panes {
                            guard let got = going[tab.id], let want = landed[tab.id] else { misses.append("\(tab.title): not drawn"); continue }
                            misses += got.differences(from: want).map { "\(tab.title): \($0)" }
                        }
                        #expect(misses.isEmpty, "\(label), going out: \(misses)")
                        manager.switchToSpace(home.id)
                        try await Task.sleep(for: .milliseconds(900))
                        root.layoutSubtreeIfNeeded()
                        let card = root.card, top = card.pageTop
                        let page = NSRect(x: card.frame.minX, y: card.frame.minY + top, width: card.frame.width, height: card.frame.height - top)
                        let rested = PaneParts(card: card.convert(card.bounds, to: nil), strip: nil, stripAlpha: 0, page: root.convert(page, to: nil))
                        #expect(one.differences(from: rested).isEmpty, "\(label), one page: \(one) for \(rested)")
                    }
                }
            }
        }
    }

    /// A page's picture in pixels: a colored bar over white, with lines of text.
    private func bitmapPicture(_ size: NSSize, bar: NSColor) -> NSImage {
        let context = CGContext(data: nil, width: Int(size.width * 2), height: Int(size.height * 2), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
        let width = CGFloat(context.width), height = CGFloat(context.height)
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(bar.cgColor)
        context.fill(CGRect(x: 0, y: height - 112, width: width, height: 112))
        context.setFillColor(CGColor(gray: 0.82, alpha: 1))
        for i in 0..<12 { context.fill(CGRect(x: 80, y: height - 200 - CGFloat(i) * 72 - 28, width: width * (i % 3 == 2 ? 0.4 : 0.7), height: 28)) }
        let data = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        let image = NSImage(data: data)!
        image.size = size
        return image
    }

    /// Pictures of a swipe into a split and back out, the bars on and off, into a light space and a dark one: mid-drag,
    /// as the fingers lift, and settled. For looking at; `aSwipeDrawsASplitsStripsAsTheyRest` holds the places.
    @Test func shotsOfASplitsStripsMidSwipe() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        for strips in [true, false] {
            for (dark, layout) in [(false, "side"), (true, "side"), (true, "three"), (false, "stacked")] {
                try await withStrips(strips) {
                    try await besideASplit(layout, dark: dark) { controller, _, _, alone, panes in
                        let name = "\(strips ? "on" : "off")-\(dark ? "dark" : "light")-\(layout)"
                        let root = controller.root, sidebar = controller.sidebar, manager = controller.tabManager
                        let pair = try #require(manager.split(for: panes[0]))
                        let ids = pair.ids, frames = pair.shape.frames(in: root.cardFrame, gap: root.paneGap)
                        let bars = [NSColor.systemIndigo, .systemTeal, .systemOrange, .systemPink]
                        alone.debugUseSnapshot(bitmapPicture(root.card.frame.size, bar: NSColor(srgbRed: 0.08, green: 0.09, blue: 0.11, alpha: 1)))
                        for (i, tab) in panes.enumerated() {
                            let frame = frames[ids.firstIndex(of: tab.id) ?? 0]
                            tab.debugUseSnapshot(bitmapPicture(NSSize(width: frame.width, height: frame.height - (strips ? PaneHeaderView.height : 0)), bar: bars[i]))
                        }
                        for tab in [alone] + panes { tab.prepareReadySnapshot() }
                        try await Task.sleep(for: .milliseconds(600))
                        let width = Double(sidebar.bounds.width)
                        @MainActor func drag(_ direction: Double, steps: Int) throws {
                            for _ in 0..<steps { _ = sidebar.handleSwipe(try #require(scroll(-width * 0.03 * direction, phase: 2))) }
                        }
                        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
                        try drag(1, steps: 16)
                        shot(controller, "strips-\(name)-1-in-mid")
                        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
                        shot(controller, "strips-\(name)-2-in-lift")
                        try await Task.sleep(for: .milliseconds(120))
                        shot(controller, "strips-\(name)-3-in-landing")
                        try await Task.sleep(for: .seconds(3))
                        shot(controller, "strips-\(name)-4-settled")
                        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
                        try drag(-1, steps: 16)
                        shot(controller, "strips-\(name)-5-out-mid")
                        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
                        shot(controller, "strips-\(name)-6-out-lift")
                        try await Task.sleep(for: .milliseconds(120))
                        shot(controller, "strips-\(name)-7-out-landing")
                        try await Task.sleep(for: .seconds(1.5))
                    }
                }
            }
        }
    }

    /// Leaving a split, the picture that takes over at the lift is whole when that frame goes to the screen, with no
    /// layout in between: each pane's strip and page in place and the strip's buttons and address laid out. Also after
    /// the picture last showed one page, and with its panes at other frames than last time.
    @Test func aSplitGoingOutIsWholeAsTheFingersLift() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        try await withStrips(true) {
            try await besideASplit("side") { controller, home, work, alone, panes in
                let root = controller.root, manager = controller.tabManager
                // Out of the page alone first: the picture going out has shown one page.
                root.slidePages(share: 0.5, side: -1, incoming: panes[1], split: nil, of: work)
                root.landPages(side: -1, leaving: alone, of: home, like: nil, arrived: panes[1], early: true, arrivingEmpty: false)
                manager.switchToSpace(work.id)
                try await Task.sleep(for: .seconds(1.5))
                root.layoutSubtreeIfNeeded()
                for ratio in [0.5, 0.3] as [CGFloat] {
                    root.splitRatio = ratio
                    root.layoutSubtreeIfNeeded()
                    let pair = try #require(manager.split(for: panes[0]))
                    var shape = pair.shape
                    shape.column = ratio
                    let split = (panes: pair.ids.compactMap { manager.tab(with: $0) }, shape: try #require(root.tiles == shape ? shape : root.tiles))
                    let live = liveParts(root)
                    var readings: [UUID: [String]] = [:]
                    for card in root.paneCards where !card.isHidden { if let tab = card.header.tab { readings[tab.id] = reading(of: card.header) } }
                    try #require(live.count == 2 && readings.count == 2)
                    // The calls the lift makes, up to where its frame is flushed.
                    root.slidePages(share: 0.5, side: 1, incoming: alone, of: home)
                    root.landPages(side: 1, leaving: panes[1], split: split, of: work, like: nil, arrived: alone, early: true, arrivingEmpty: false)
                    let going = try #require(pictured(root.swipeLeaving, laysOut: false), "at \(ratio)")
                    for tab in panes {
                        let got = try #require(going[tab.id]), want = try #require(live[tab.id])
                        #expect(got.differences(from: want).isEmpty, "at \(ratio), \(tab.title): \(got.differences(from: want))")
                    }
                    for (strip, part) in zip(root.swipeLeaving.debugStrips, root.swipeLeaving.debugPaneParts) {
                        #expect(reading(of: strip, laysOut: false) == readings[part.tab], "at \(ratio): \(reading(of: strip, laysOut: false)) for \(readings[part.tab] ?? [])")
                    }
                    try await Task.sleep(for: .seconds(1.2))
                }
            }
        }
    }

    /// A pane's card ground, its strip's ground and its strip's ink, as colors.
    private struct StripColors {
        var card: [CGFloat], strip: [CGFloat], ink: [CGFloat]
    }

    private func same(_ a: StripColors, _ b: StripColors) -> Bool { close(a.card, b.card) && close(a.strip, b.strip) && close(a.ink, b.ink) }

    private func colors(card: CGColor?, of strip: PaneHeaderView, in look: NSAppearance) -> StripColors {
        StripColors(card: rgba(card), strip: rgba(strip.ground ?? Tokens.Color.cardBackground, in: look), ink: rgba(NSColor.labelColor, in: strip.effectiveAppearance))
    }

    /// Mid-swipe, each pane's card ground, strip ground and strip ink are what the live strip shows on the first frame
    /// after the lift: for a page never loaded since launch (its card in the space's color, #1029), one loaded,
    /// a dark site, and one asleep (its picture on the color it had), into a light space and a dark one whatever the
    /// Mac's own look.
    @Test func aPicturedStripsColorsAreTheLiveStripsAtTheLift() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let server = try ColorPageServer()
        defer { server.listener.cancel() }
        let address = try await server.start()
        let pages = ["101214", "e8eef5", "1a8080"].map { address.appendingPathComponent($0) }
        for dark in [true, false] {
            for visited in [false, true] {
                try await withStrips(true) {
                    try await besideASplit("three", dark: dark, pages: pages) { controller, home, work, _, panes in
                        let label = "\(dark ? "dark" : "light") space, \(visited ? "loaded, a dark site and one asleep" : "never loaded")"
                        let root = controller.root, manager = controller.tabManager
                        var kept: [CGFloat]?
                        if visited {
                            manager.switchToSpace(work.id)
                            let start = Date()
                            while !panes.allSatisfy({ $0.pageShows && $0.webView?.isLoading == false }), Date().timeIntervalSince(start) < 10 {
                                try await Task.sleep(for: .milliseconds(20))
                            }
                            try await Task.sleep(for: .milliseconds(600))
                            manager.switchToSpace(home.id)
                            try await Task.sleep(for: .milliseconds(800))
                            try #require(panes[2].pictured != nil, "\(label): pictured as it was left")
                            kept = panes[2].pageColor.map { rgba($0, in: work.windowAppearance) }
                            panes[2].debugSleepNow()
                            try #require(panes[2].webView == nil, "\(label): the page went to sleep")
                        }
                        let pair = try #require(manager.split(for: panes[0]))
                        let split = (panes: pair.ids.compactMap { manager.tab(with: $0) }, shape: pair.shape)
                        root.slidePages(share: 0.5, side: -1, incoming: panes[1], split: split, of: work)
                        let look = root.swipeIncoming.effectiveAppearance
                        #expect(look.isDark == dark, "\(label)")
                        var drawn: [UUID: StripColors] = [:]
                        for ((strip, part), ground) in zip(zip(root.swipeIncoming.debugStrips, root.swipeIncoming.debugPaneParts), root.swipeIncoming.debugGrounds) {
                            drawn[part.tab] = colors(card: ground, of: strip, in: look)
                        }
                        try #require(drawn.count == 3, "\(label)")
                        // Never loaded, each card is solid in the space's color: no white card slides in.
                        if !visited {
                            let ground = rgba(LoadingCardView.ground(of: Library.shared.space(work.id), isPrivate: false), in: look)
                            #expect(ground[3] == 1 && (dark || ground != rgba(Tokens.Color.cardBackground, in: look)), "\(label): \(ground)")
                            #expect(drawn.values.allSatisfy { close($0.card, ground) }, "\(label): \(drawn.values.map(\.card)) for \(ground)")
                        }
                        if let kept, let asleep = drawn[panes[2].id] { #expect(close(asleep.card, kept), "\(label): asleep on \(asleep.card), was \(kept)") }
                        // The ink reads on its ground: light on a dark one, dark on a light one.
                        for (id, pane) in drawn {
                            let groundIsDark = pane.strip[0] + pane.strip[1] + pane.strip[2] < 1.5, inkIsLight = pane.ink[0] + pane.ink[1] + pane.ink[2] > 1.5
                            #expect(groundIsDark == inkIsLight, "\(label) \(id): ink \(pane.ink) on \(pane.strip)")
                        }
                        // The lift: the space switches, and the live strips are read on that frame.
                        root.restPages()
                        manager.switchToSpace(work.id)
                        root.layoutSubtreeIfNeeded()
                        var seen = 0
                        for card in root.paneCards where !card.isHidden {
                            guard let tab = card.header.tab, let was = drawn[tab.id] else { continue }
                            let live = colors(card: card.debugSurface.layer?.backgroundColor, of: card.header, in: card.effectiveAppearance)
                            #expect(same(was, live), "\(label) \(tab.title): drawn \(was), live \(live)")
                            seen += 1
                        }
                        #expect(seen == 3, "\(label)")
                    }
                }
            }
        }
    }

    // MARK: A split's seam

    /// `view` as it's drawn this frame, in the root's terms: its frame moved by its slide, and how strong it is.
    private func drawn(_ view: NSView, in root: NSView) -> (rect: NSRect, opacity: Float)? {
        guard !view.isHiddenOrHasHiddenAncestor, view.window != nil, let layer = view.layer, let parent = view.superview else { return nil }
        let shown = layer.presentation() ?? layer
        var rect = root.convert(view.frame, from: parent)
        // A view inside a sliding one moves with it.
        var moved: NSView? = view
        while let current = moved, current !== root {
            let now = current.layer?.presentation() ?? current.layer
            rect.origin.x += (now?.value(forKeyPath: "transform.translation.x") as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
            moved = current.superview
        }
        var opacity = shown.opacity
        var up = parent
        while up !== root, let layer = up.layer { opacity *= (layer.presentation() ?? layer).opacity; guard let next = up.superview else { break }; up = next }
        return (rect, opacity)
    }

    /// One frame of a swipe: every pane drawn (a picture's and the live ones) and one page's whole cards.
    private struct SeamFrame {
        var name: String
        /// The split's panes as its picture draws them, by tab; none while no picture of it shows.
        var pictured: [UUID: NSRect]
        /// Everything else that draws a card's ground: the live cards, and a picture's one page.
        var cards: [(name: String, rect: NSRect)]
        var live: [UUID: NSRect]
        /// The pixel in the middle of each seam the frame's split has, by the panes either side.
        var pixels: [String: [CGFloat]]
    }

    /// The seams of a split drawn as `panes`: the room between two panes side by side or one above the other.
    private func seams(_ panes: [UUID: NSRect], order: [UUID]) -> [String: NSRect] {
        var found: [String: NSRect] = [:]
        for (i, a) in order.enumerated() {
            for b in order.dropFirst(i + 1) {
                guard let first = panes[a], let second = panes[b] else { continue }
                let left = first.minX < second.minX ? first : second, right = first.minX < second.minX ? second : first
                let low = first.minY < second.minY ? first : second, high = first.minY < second.minY ? second : first
                let top = max(first.minY, second.minY), bottom = min(first.maxY, second.maxY)
                let leading = max(first.minX, second.minX), trailing = min(first.maxX, second.maxX)
                if right.minX >= left.maxX - 0.5, right.minX - left.maxX < 40, bottom > top {
                    found["\(i)|\(order.firstIndex(of: b) ?? 0) column"] = NSRect(x: left.maxX, y: top, width: right.minX - left.maxX, height: bottom - top)
                } else if high.minY >= low.maxY - 0.5, high.minY - low.maxY < 40, trailing > leading {
                    found["\(i)|\(order.firstIndex(of: b) ?? 0) row"] = NSRect(x: leading, y: low.maxY, width: trailing - leading, height: high.minY - low.maxY)
                }
            }
        }
        return found
    }

    /// The window as its layers draw this frame, a point at a time from the root's top left.
    private func framePixels(_ root: NSView) -> ((NSPoint) -> [CGFloat])? {
        guard let layer = root.layer?.presentation() ?? root.layer else { return nil }
        let size = root.bounds.size
        guard let context = CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        if root.isFlipped { context.translateBy(x: 0, y: size.height); context.scaleBy(x: 1, y: -1) }
        layer.render(in: context)
        guard let image = context.makeImage() else { return nil }
        let bitmap = NSBitmapImageRep(cgImage: image)
        return { point in
            guard let color = bitmap.colorAt(x: Int(point.x), y: Int(point.y))?.usingColorSpace(.sRGB) else { return [] }
            return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
        }
    }

    /// Swiping into a split and back out, the seam between its panes is there on every frame, from the first move
    /// through the lift and the landing: as wide as when settled, nothing of a card or a page's picture drawn in it,
    /// and the window showing through. Side by side, stacked and three pages; no layout is asked for before a frame
    /// is read.
    @Test func aSplitsSeamShowsTheWindowThroughEveryFrame() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        for layout in ["side", "stacked", "three"] {
            try await withStrips(true) {
                try await besideASplit(layout) { controller, _, work, alone, panes in
                    let root = controller.root, sidebar = controller.sidebar, manager = controller.tabManager
                    // Every page loaded and pictured, in a color no window ground has.
                    manager.switchToSpace(work.id)
                    try await Task.sleep(for: .seconds(1.5))
                    manager.switchToSpace(alone.spaceID)
                    try await Task.sleep(for: .seconds(1))
                    let size = root.card.frame.size
                    for tab in [alone] + panes {
                        tab.debugUseSnapshot(markedPicture(size))
                        tab.prepareReadySnapshot()
                    }
                    try await Task.sleep(for: .milliseconds(600))
                    let order = panes.map(\.id), width = Double(sidebar.bounds.width)
                    let column = root.convert(root.bounds, to: nil).width
                    @MainActor func look(_ name: String) -> SeamFrame {
                        CATransaction.flush()
                        var frame = SeamFrame(name: name, pictured: [:], cards: [], live: [:], pixels: [:])
                        for (which, view) in [("coming", root.swipeIncoming), ("going", root.swipeLeaving)] {
                            guard !view.isHidden, view.superview != nil, let whole = drawn(view, in: root), whole.opacity > 0.01 else { continue }
                            if view.showsSplit {
                                for part in view.debugPaneParts {
                                    var rect = root.convert(part.card, from: nil)
                                    rect.origin.x += whole.rect.minX - view.frame.minX
                                    frame.pictured[part.tab] = rect
                                }
                            } else if view.shownTab != nil {
                                frame.cards.append(("\(which) page", whole.rect))
                            }
                        }
                        for (i, card) in root.paneCards.enumerated() {
                            guard let now = drawn(card, in: root), now.opacity > 0.01 else { continue }
                            // Where it's drawn, part way through a move of its own too.
                            var rect = now.rect
                            if let shown = card.layer?.presentation() { rect.size = shown.bounds.size }
                            frame.cards.append(("live \(i)", rect))
                            if let tab = card.header.tab { frame.live[tab.id] = rect }
                        }
                        let split = frame.pictured.isEmpty ? frame.live : frame.pictured
                        if let read = framePixels(root) {
                            for (name, seam) in seams(split, order: order) where seam.midX > root.sidebarContainer.frame.maxX + 2 && seam.midX < column - 2 {
                                frame.pixels[name] = read(NSPoint(x: seam.midX, y: seam.midY))
                            }
                        }
                        return frame
                    }
                    var frames: [SeamFrame] = []
                    for direction in [1.0, -1.0] {
                        let way = direction > 0 ? "in" : "out"
                        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
                        for step in 1...16 {
                            _ = sidebar.handleSwipe(try #require(scroll(-width * 0.03 * direction, phase: 2)))
                            frames.append(look("\(way) drag \(step)"))
                        }
                        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
                        frames.append(look("\(way) lift"))
                        let lifted = Date()
                        // Every frame the test host gets until both pictures are put away, however long that takes.
                        while !(root.swipeIncoming.isHidden && root.swipeLeaving.isHidden), Date().timeIntervalSince(lifted) < 30 {
                            try await Task.sleep(for: .milliseconds(8))
                            frames.append(look("\(way) landing \(Int(Date().timeIntervalSince(lifted) * 1000)) ms"))
                        }
                        try await Task.sleep(for: .milliseconds(500))
                        frames.append(look("\(way) settled"))
                        if direction > 0 { #expect(manager.currentSpaceID == work.id, "\(layout)") }
                    }
                    // The seams as they rest, from the frames where the split was settled on screen.
                    let rested = try #require(frames.first { $0.name == "in settled" && $0.pictured.isEmpty && $0.live.count == panes.count }, "\(layout): the split settled")
                    let resting = seams(rested.live, order: order)
                    #expect(resting.count == (layout == "three" ? 3 : 1) || resting.count == 2, "\(layout): \(resting)")
                    var misses: [String] = []
                    for frame in frames {
                        let split = frame.pictured.isEmpty ? frame.live : frame.pictured
                        guard split.count == panes.count else { continue }
                        let now = seams(split, order: order)
                        for (name, rest) in resting {
                            guard let seam = now[name] else { misses.append("\(frame.name): no seam \(name)"); continue }
                            if abs(seam.width - rest.width) > 0.5 || abs(seam.height - rest.height) > 0.5 || abs(seam.minY - rest.minY) > 0.5 {
                                misses.append("\(frame.name): seam \(name) \(seam) for \(rest)")
                            }
                            // Nothing else that draws a card lies in it.
                            let inside = seam.insetBy(dx: seam.width > 1 ? 0.5 : 0, dy: seam.height > 1 ? 0.5 : 0)
                            for card in frame.cards where card.rect.intersects(inside) && !(frame.pictured.isEmpty && split.values.contains(card.rect)) {
                                misses.append("\(frame.name): \(card.name) \(card.rect) lies in seam \(name) \(seam)")
                            }
                            if let pixel = frame.pixels[name], pixel.count == 4 {
                                if isMagenta(pixel) || pixel[0...2].allSatisfy({ $0 > 0.97 }) { misses.append("\(frame.name): seam \(name) is \(pixel)") }
                            }
                        }
                    }
                    #expect(frames.contains { !$0.pixels.isEmpty && !$0.pictured.isEmpty }, "\(layout): the seam was read in the picture")
                    #expect(misses.isEmpty, "\(layout): \(misses.prefix(8)) of \(misses.count)")
                }
            }
        }
    }

    // MARK: The landing's last frame is the window at rest


    /// Landed on an empty space, nothing of the swipe stays on the page column: a new tab and the sidebar going and
    /// coming back find the page whole in its column, neither held nor masked.
    @Test func landingOnAnEmptySpaceLeavesThePageColumnWhole() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let here = Library.shared.addSpace(name: "Pages", color: .sky)
        let empty = Library.shared.addSpace(name: "Empty", color: .ink)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(empty.id) }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        let page = Tab(url: nil, title: "Page", spaceID: here.id)
        manager.adopt([page], in: here.id)
        manager.select(page)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let root = controller.root, sidebar = controller.sidebar
        page.debugUseSnapshot(pagePicture(root.card.frame.size))
        try await Task.sleep(for: .seconds(1))
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        try pull(sidebar, from: 0, to: 0.6)
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        try #require(manager.currentSpaceID == empty.id)
        try await Task.sleep(for: .seconds(2.5))
        #expect(root.debugPageHolds.isEmpty, "landed: \(root.debugPageHolds)")
        let opened = Tab(url: nil, title: "Opened", spaceID: empty.id)
        manager.adopt([opened], in: empty.id)
        manager.select(opened)
        try await Task.sleep(for: .seconds(0.6))
        _ = try picture(controller, at: nil, "empty-new-tab")
        root.setSidebarVisible(false, animated: false)
        try await Task.sleep(for: .seconds(0.6))
        root.setSidebarVisible(true, animated: false)
        try await Task.sleep(for: .seconds(0.6))
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        #expect(root.debugPageHolds.isEmpty, "after a new tab and the sidebar: \(root.debugPageHolds)")
        #expect(abs(root.debugPageSlide) < 0.5)
        #expect(root.card.layer?.mask == nil || root.card.layer?.mask?.name == nil, "\(String(describing: root.card.layer?.mask?.name))")
    }

    /// The field a swipe shows for a space in a profile you haven't opened carries no extension buttons, and drawing
    /// it ahead or pulling it in never brings up that profile's extensions.
    @Test func aNeighborInAnUnopenedProfileLeavesItsExtensionsDown() throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let library = Library.shared
        let info = library.addProfile(name: "Swipe neighbor profile")
        let here = library.addSpace(name: "Here", color: .sky)
        let there = library.addSpace(name: "There", color: .ink, profile: info.id)
        defer {
            library.removeSpace(here.id)
            library.removeSpace(there.id)
            _ = library.removeProfile(info.id)
            library.finishedRemovingProfile(info.id)
        }
        let profile = Profiles.shared.profile(info.id)
        try #require(profile.startedExtensions == nil)
        // Started on the space listed just before it.
        let listed = library.yourSpaces.map(\.id)
        let start = try #require(listed.firstIndex(of: there.id).flatMap { $0 > 0 ? listed[$0 - 1] : nil })
        let manager = TabManager(spaceID: start)
        defer { manager.invalidate() }
        let page = Tab(url: nil, title: "There", spaceID: there.id)
        manager.adopt([page], in: there.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        // Still: the spaces either side drawn ahead.
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        try #require(manager.currentSpaceID == start)
        #expect(profile.startedExtensions == nil)
        // Pulled halfway in, its field showing, then let go back.
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        try pull(sidebar, from: 0, to: 0.5)
        sidebar.layoutSubtreeIfNeeded()
        #expect(sidebar.debugAddressView(of: there.id) != nil)
        #expect(profile.startedExtensions == nil)
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 8)))
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        #expect(profile.startedExtensions == nil)
    }

    /// A landing's slide ends at rest: on its last frame the list is within a ten-thousandth of a point of where it
    /// stays, slow or thrown, near or far. macOS's settling time left it up to a fifth of a point short, and the rows'
    /// text moved a pixel as it ended.
    @Test func aLandingSlideEndsAtRest() {
        guard !Tokens.Motion.reduceMotion else { return }
        for offset: CGFloat in [-340, -260, 120, 40] {
            for velocity: CGFloat in [0, 900, -1600] {
                let settle = Tokens.Motion.settling(Tokens.Motion.swipeSettle, offset: offset, velocity: velocity)
                let left = abs((1 - settle.progress(settle.duration - 0.0001)) * offset)
                #expect(left <= 0.0002, "\(offset) at \(velocity): \(left) left")
            }
        }
    }

    /// The window's layers as they draw at media time `time`, the whole window at 2x: its animations held at that
    /// moment while it's drawn. Written to build/test-logs/shots as `name`.
    private func picture(_ controller: BrowserWindowController, at time: CFTimeInterval?, _ name: String,
                         reading read: () -> Void = {}) throws -> NSBitmapImageRep {
        let root = controller.root
        let layer = try #require(root.layer)
        if let time {
            let local = layer.convertTime(time, from: nil)
            layer.speed = 0
            layer.timeOffset = local
        }
        CATransaction.flush()
        defer {
            if time != nil {
                layer.speed = 1
                layer.timeOffset = 0
                CATransaction.flush()
            }
        }
        read()
        let shown = layer.presentation() ?? layer
        let scale: CGFloat = 2, size = root.bounds.size
        let context = try #require(CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8,
                                             bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                             bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.scaleBy(x: scale, y: scale)
        if root.isFlipped { context.translateBy(x: 0, y: size.height); context.scaleBy(x: 1, y: -1) }
        shown.render(in: context)
        let rep = NSBitmapImageRep(cgImage: try #require(context.makeImage()))
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("build/test-logs/shots")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("landpolish-\(name).png"))
        return rep
    }

    /// Where two pictures differ by more than a step of 1 in 255 on any channel: the 16-point cells, top-left origin,
    /// and a picture of the differences (red) written beside the shots.
    private func differences(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep, _ name: String, tolerance: Int = 1) -> [String] {
        guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh, let pa = a.bitmapData, let pb = b.bitmapData else { return ["sizes differ"] }
        let w = a.pixelsWide, h = a.pixelsHigh
        var cells: [String: Int] = [:]
        var marked = [UInt8](repeating: 0, count: w * h * 4)
        for y in 0..<h {
            for x in 0..<w {
                let i = y * a.bytesPerRow + x * 4, j = y * b.bytesPerRow + x * 4
                var far = false
                for c in 0..<4 where abs(Int(pa[i + c]) - Int(pb[j + c])) > tolerance { far = true }
                let o = (y * w + x) * 4
                if far {
                    marked[o] = 255; marked[o + 3] = 255
                    cells["\(x / 32 * 16),\(y / 32 * 16)", default: 0] += 1
                } else {
                    marked[o] = pa[i] / 3; marked[o + 1] = pa[i + 1] / 3; marked[o + 2] = pa[i + 2] / 3; marked[o + 3] = 255
                }
            }
        }
        if let provider = CGDataProvider(data: Data(marked) as CFData),
           let image = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue), provider: provider, decode: nil,
                               shouldInterpolate: false, intent: .defaultIntent) {
            let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("build/test-logs/shots")
            try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("landpolish-\(name)-diff.png"))
        }
        return cells.sorted { $0.value > $1.value }.map { "\($0.key): \($0.value)" }
    }

    /// The window's glass as it shows: each glass view, how much of it shows, its look, kind and place; and whether the
    /// window is see-through. The parts a picture of the layers can't draw.
    private func glassState(_ controller: BrowserWindowController) -> [String] {
        guard let window = controller.window, let top = window.contentView else { return [] }
        var lines = ["window opaque \(window.isOpaque) appearance \(window.appearance?.name.rawValue ?? "nil")"]
        for view in allViews(top) {
            let kind = String(describing: type(of: view))
            guard view is NSVisualEffectView || kind.contains("GlassEffect") else { continue }
            let layer = view.layer
            let opacity = (layer?.presentation() ?? layer).map { String(format: "%.3f", $0.opacity) } ?? "-"
            var line = "\(kind) hidden \(view.isHiddenOrHasHiddenAncestor) alpha \(String(format: "%.3f", view.alphaValue)) shown \(opacity)"
                + " look \(view.appearance?.name.rawValue ?? "nil")/\(view.effectiveAppearance.isDark ? "dark" : "light") at \(view.convert(view.bounds, to: nil))"
            if let frosted = view as? NSVisualEffectView { line += " material \(frosted.material.rawValue) state \(frosted.state.rawValue)" }
            if #available(macOS 26.0, *), let glass = view as? NSGlassEffectView {
                line += " style \(glass.style.rawValue) radius \(glass.cornerRadius) tint \(glass.tintColor.map { "\($0)" } ?? "nil")"
            }
            lines.append(line)
        }
        return lines
    }

    /// The field showing `space`'s page carries its accessories, whole and still: the stand-in extension's button and
    /// Reader, neither on its way in.
    private func accessoriesWhole(_ sidebar: SidebarView, of space: UUID, _ when: String) -> [String] {
        guard let field = sidebar.debugAddressView(of: space) else { return ["\(when): no field shows the space"] }
        var misses: [String] = []
        for (name, button) in [("key", field.pinButton(for: "test.key")), ("reader", field.readerButton)] {
            guard let button, !button.isHidden, button.superview === field else { misses.append("\(when): \(name) not in the field"); continue }
            let layer = button.layer, shown = layer?.presentation() ?? layer
            if (shown?.opacity ?? 0) < 0.999 { misses.append("\(when): \(name) at opacity \(shown?.opacity ?? 0)") }
            if let t = shown?.transform, !CATransform3DIsIdentity(t), abs(t.m11 - 1) > 0.001 { misses.append("\(when): \(name) scaled \(t.m11)") }
            if layer?.animation(forKey: "presence.opacity") != nil { misses.append("\(when): \(name) fading in") }
            if button.frame.width < 1 { misses.append("\(when): \(name) has no room") }
        }
        return misses
    }

    /// A swipe's landing ends on the window at rest, to the pixel: the last frame of the landing and the window
    /// settled after it draw the same, over the whole window, and the glass under it shows the same. The field of
    /// the space landed on has its extension's button and Reader on every frame, as the one at rest does: they came
    /// a moment after the landing, popping in. From a dark space to a light see-through one, and between two light
    /// see-through ones.
    @Test(arguments: ["dark-to-glass", "glass-to-glass"])
    func theLandingsLastFrameIsTheWindowAtRest(_ label: String) async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        var here = label == "dark-to-glass" ? Library.shared.addSpace(name: "School", color: .ink) : Library.shared.addSpace(name: "Glass", color: .slate)
        var fun = Library.shared.addSpace(name: "Fun", color: .sky)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(fun.id); HoverHold.release() }
        if label == "glass-to-glass" { here.translucency = 0.6; here.appearance = "light"; Library.shared.setLook(here) }
        fun.translucency = 0.6; fun.appearance = "light"
        Library.shared.setLook(fun)
        here = try #require(Library.shared.space(here.id))
        fun = try #require(Library.shared.space(fun.id))
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        let leaving = Tab(url: nil, title: "Leaving", spaceID: here.id)
        let settings = Tab(url: nil, title: "Settings", spaceID: fun.id)
        manager.adopt([leaving], in: here.id)
        manager.adopt([settings], in: fun.id)
        manager.switchToSpace(fun.id)
        manager.select(settings)
        manager.switchToSpace(here.id)
        manager.select(leaving)
        // Favorites over the lists, their tiles in each space's look.
        let favorites = ["One", "Two"].map {
            Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/land/\($0)")!, title: $0, in: manager.profile.id)
        }
        defer { Library.shared.removeBookmarks(favorites.map(\.id)) }
        // An extension's button by the address on the page landed on, and Reader there; neither on the page left.
        let key = Tokens.Symbol.image("key.fill", size: Tokens.Sidebar.addressIcon)
        BrowserWindowController.debugAddressPins = { tab in
            tab === settings ? [AddressView.Pin(id: "test.key", image: key, label: "Key", badge: "", action: { _ in }, menu: { nil })] : []
        }
        defer { BrowserWindowController.debugAddressPins = nil }
        settings.debugSetArticle(true)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
        defer { controller.window?.close() }
        let root = controller.root, sidebar = controller.sidebar
        // Room for the page's name and its buttons, as a wide sidebar has.
        root.sidebarWidth = 340
        root.needsLayout = true
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        // Pictures of the pages as they draw live: nothing over the card's own ground, as these pages have no content.
        for tab in [leaving, settings] {
            tab.debugUseSnapshot(NSImage(size: root.card.frame.size, flipped: true) { _ in true })
        }
        try await Task.sleep(for: .seconds(1))
        try #require(manager.currentSpaceID == here.id && sidebar.address.pinButton(for: "test.key") == nil)

        var misses: [String] = []
        // Every frame the switch puts on screen.
        controller.debugBeforeSpaceFlush = { misses += self.accessoriesWhole(sidebar, of: fun.id, "switch flush") }
        defer { controller.debugBeforeSpaceFlush = nil }
        var settle: (began: CFTimeInterval, duration: TimeInterval)?
        let swipe = sidebar.onSwipeSpace
        sidebar.onSwipeSpace = { direction in
            settle = sidebar.landingSettle.map { ($0.began, $0.duration) }
            return swipe?(direction) ?? false
        }
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        try pull(sidebar, from: 0, to: 0.6)
        sidebar.layoutSubtreeIfNeeded()
        misses += accessoriesWhole(sidebar, of: fun.id, "mid-swipe")
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        try #require(manager.currentSpaceID == fun.id)
        let landing = try #require(settle, "the lift didn't land")
        let end = landing.began + landing.duration
        misses += accessoriesWhole(sidebar, of: fun.id, "lift")
        // Along the landing, a few frames, then its last.
        for share in [0.25, 0.5] {
            try await Task.sleep(for: .seconds(max(0, landing.began + landing.duration * share - CACurrentMediaTime())))
            sidebar.layoutSubtreeIfNeeded()
            misses += accessoriesWhole(sidebar, of: fun.id, "landing \(share)")
        }
        // Its last frame, drawn with the clock held there: everything the landing does on the main thread is set by
        // past halfway, so this needn't wake just before the end.
        // Once the pages rest, the landing's main-thread work is done; its last sliver runs on the render server.
        try await Task.sleep(for: .seconds(max(0, landing.began + landing.duration * 0.6 - CACurrentMediaTime())))
        while root.debugPagesSliding, CACurrentMediaTime() < end { try await Task.sleep(for: .milliseconds(4)) }
        try #require(!root.debugPagesSliding && CACurrentMediaTime() < end - 0.005, "the main thread woke after the landing's end")
        sidebar.layoutSubtreeIfNeeded()
        var lastX: CGFloat?
        var lastGlass: [String] = []
        let last = try picture(controller, at: end - 0.001, "\(label)-last") {
            lastX = sidebar.debugListX(of: fun.id)
            lastGlass = glassState(controller)
        }
        let after = try picture(controller, at: end + 0.0005, "\(label)-after")
        misses += accessoriesWhole(sidebar, of: fun.id, "past halfway")
        try await Task.sleep(for: .seconds(max(0, landing.began + landing.duration * 0.75 - CACurrentMediaTime())))
        sidebar.layoutSubtreeIfNeeded()
        misses += accessoriesWhole(sidebar, of: fun.id, "landing 0.75")

        try await Task.sleep(for: .seconds(2.5))
        sidebar.layoutSubtreeIfNeeded()
        let rest = try picture(controller, at: nil, "\(label)-settled")
        let restGlass = glassState(controller)
        misses += accessoriesWhole(sidebar, of: fun.id, "settled")
        #expect(misses.isEmpty, "\(label): \(misses)")
        // 2 in 255: a pixel on the card's rounded corner rounds that far apart between the picture and the card.
        let apart = differences(last, rest, label, tolerance: 2)
        let afterApart = differences(after, rest, "\(label)-after", tolerance: 2)
        #expect(apart.isEmpty, "\(label): \(apart.count) cells differ, most at \(apart.prefix(12)); the list at \(lastX ?? -1); just after the end \(afterApart.count) cells, \(afterApart.prefix(8))")
        #expect(lastGlass == restGlass, "\(label): glass \(zip(lastGlass, restGlass).filter { $0 != $1 }) of \(lastGlass.count)/\(restGlass.count)")
    }
}
