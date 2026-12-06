import AppKit
import Testing
import WebKit
@testable import Zigzag

/// Switching spaces: the window takes the new space's color as the switch happens, before its page comes in, and
/// mid-swipe the color follows the fingers from one space's to the next.
@MainActor
struct SpaceSwitchLookTests {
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
        try #require(state["clear"] as? Bool == true || state["frosted"] as? Bool == true)
        #expect(state["darkFrame"] as? String == state[under] as? String)
        for size in [NSSize(width: 640, height: 480), NSSize(width: 320, height: 240)] {
            window.setContentSize(size)
            frame.frame = NSRect(origin: .zero, size: size)
            frame.refreshGlassFrame()
            let now = frame.debugGlass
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
        let settled = try #require(allViews(sidebar.list).compactMap { $0 as? TabRowView }.first)
        settled.mouseEntered(with: try entered(settled))
        #expect(!settled.isHovered)
        let moved = try #require(CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: .zero, mouseButton: .left))
        moved.setIntegerValueField(.mouseEventDeltaX, value: 3)
        HoverHold.pointer(try #require(NSEvent(cgEvent: moved)))
        settled.mouseEntered(with: try entered(settled))
        #expect(settled.isHovered)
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
                var misses: [String] = []
                func check(_ view: SwipePageView, _ frame: String) {
                    guard !view.isHidden, view.superview != nil else { return }
                    let card = root.card.look, shape = view.debugShape, worn = view.worn
                    if abs(shape.radius - card.radius) > 0.01 { misses.append("\(frame): radius \(shape.radius) for \(card.radius)") }
                    if !shape.continuous || !shape.clips { misses.append("\(frame): curve \(shape.continuous) clips \(shape.clips)") }
                    if layout != "split", shape.corners != card.corners { misses.append("\(frame): corners \(shape.corners.rawValue) for \(card.corners.rawValue)") }
                    if shape.edge != card.edgeWidth || worn.edgeColor != card.edgeColor || worn.edgeOpacity != card.edgeOpacity { misses.append("\(frame): edge") }
                    if worn.shadowOpacity != card.shadowOpacity || worn.shadowRadius != card.shadowRadius || worn.shadowColor != card.shadowColor
                        || worn.shadowOffset != card.shadowOffset || worn.ambientOpacity != card.ambientOpacity { misses.append("\(frame): shadow") }
                }
                let space = try #require(Library.shared.space(there.id)), old = try #require(Library.shared.space(here.id))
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
        let left = Tab(url: nil, title: "gui", spaceID: work.id), right = Tab(url: nil, title: "ug", spaceID: work.id)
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
        for tab in [alone, left, right] { tab.debugUseSnapshot(pagePicture(size)) }
        try await Task.sleep(for: .milliseconds(600))

        /// Where each tab's picture is drawn in the page coming in, in its own terms.
        func shown() -> [UUID: NSRect] {
            var found: [UUID: NSRect] = [:]
            guard let top = root.swipeIncoming.layer, !root.swipeIncoming.isHidden else { return found }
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
        page.show(left, of: space, panes: [(left, frames[0]), (right, frames[1])])
        #expect(page.debugPanes.frames == frames)
        #expect(page.debugPanes.shadow == frames[0].union(frames[1]))
        let other = [NSRect(x: 0, y: 0, width: 500, height: 600), NSRect(x: 508, y: 0, width: 292, height: 600)]
        page.show(left, of: space, panes: [(left, other[0]), (right, other[1])])
        #expect(page.debugPanes.frames == other)
        page.show(alone, of: space)
        #expect(page.debugPanes.frames.isEmpty && page.debugPanes.shadow == page.bounds)
    }
}
