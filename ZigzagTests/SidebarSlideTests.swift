import AppKit
import Testing
@testable import Zigzag

/// The hidden sidebar sliding out at the window's edge and back: its curve, Reduce Motion's fade, and the glass and
/// color it floats in, which match the docked sidebar's.
@MainActor
struct SidebarSlideTests {
    private func points(_ timing: CAMediaTimingFunction) -> (CGPoint, CGPoint) {
        var c1: [Float] = [0, 0], c2: [Float] = [0, 0]
        timing.getControlPoint(at: 1, values: &c1)
        timing.getControlPoint(at: 2, values: &c2)
        return (CGPoint(x: CGFloat(c1[0]), y: CGFloat(c1[1])), CGPoint(x: CGFloat(c2[0]), y: CGFloat(c2[1])))
    }

    @Test func itSlidesOnTheDrawerCurve() {
        let (c1, c2) = points(Tokens.Motion.edgeSlide.timing)
        #expect(abs(c1.x - 0.32) < 0.001 && abs(c1.y - 0.72) < 0.001)
        #expect(abs(c2.x) < 0.001 && abs(c2.y - 1) < 0.001)
        #expect(Tokens.Motion.edgeTuck.timing === Tokens.Motion.edgeSlide.timing)
        #expect(Tokens.Motion.edgeSlide.bounce == nil)
    }

    @Test func itStartsGentlerThanTheHouseEaseOut() {
        // How many times its average speed each starts at: the house ease-out covered half the sidebar's width in
        // the first frame or two.
        let (drawer, _) = points(Tokens.Motion.drawer)
        let (house, _) = points(Tokens.Motion.easeOut)
        #expect(drawer.y / drawer.x < 2.5)
        #expect(house.y / house.x > 4)
    }

    @Test func goingBackIsQuickerThanComingOutAndBothStayUnderTheCeiling() {
        #expect(Tokens.Motion.edgeTuck.duration < Tokens.Motion.edgeSlide.duration)
        #expect(Tokens.Motion.edgeSlide.duration <= Tokens.Motion.large)
        #expect(Tokens.Motion.edgeSlide.duration == Tokens.Motion.drawerIn)
    }

    @Test func whatTravelsRidesTheDrawerCurveAndTheRestTheHouseEaseOut() {
        #expect(Tokens.Motion.snappy.timing === Tokens.Motion.drawer)
        #expect(Tokens.Motion.gentle.timing === Tokens.Motion.drawer)
        #expect(Tokens.Motion.spaceSwitch.timing === Tokens.Motion.drawer)
        #expect(Tokens.Motion.feedback.timing === Tokens.Motion.easeOut)
        #expect(Tokens.Motion.change.timing === Tokens.Motion.easeOut)
        #expect(Tokens.Motion.entering.timing === Tokens.Motion.easeOut)
    }

    @Test func reduceMotionFadesInWhereItLands() throws {
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 240, height: 600))
        view.wantsLayer = true
        BrowserRootView.crossfadeReveal(view, show: true, from: -300)
        let group = try #require(view.layer?.animation(forKey: BrowserRootView.revealFadeKey) as? CAAnimationGroup)
        let parts = group.animations as? [CABasicAnimation] ?? []
        #expect(parts.map(\.keyPath) == ["opacity"])
        #expect(parts.first?.fromValue as? Float == 0)
        #expect(parts.first?.toValue as? Float == 1)
        #expect(group.duration == Tokens.Motion.crossfade * Tokens.Motion.debugSlowdown)
        #expect(view.layer?.opacity == 1)
    }

    @Test func reduceMotionFadesOutWhereItWasWithoutTraveling() throws {
        let view = NSView(frame: NSRect(x: -300, y: 0, width: 240, height: 600))
        view.wantsLayer = true
        BrowserRootView.crossfadeReveal(view, show: false, from: 308)
        let group = try #require(view.layer?.animation(forKey: BrowserRootView.revealFadeKey) as? CAAnimationGroup)
        let parts = group.animations as? [CABasicAnimation] ?? []
        let fade = try #require(parts.first { $0.keyPath == "opacity" })
        let stay = try #require(parts.first { $0.keyPath == "transform.translation.x" })
        #expect(fade.fromValue as? Float == 1 && fade.toValue as? Float == 0)
        #expect(stay.fromValue as? CGFloat == 308 && stay.toValue as? CGFloat == 308)
        // Its own opacity stays whole, for the next time it comes out.
        #expect(view.layer?.opacity == 1)
    }

    @Test func overGlassTheColorLiesAtTheCoverHoweverThinTheSpace() {
        let cover = Tokens.Frame.floatingCoverDark
        #expect(SidebarContainer.floatingAlpha(of: 1, cover: cover) == cover)
        // A see-through space's wash, thin over the desktop, is as thick as a solid one's over the page.
        #expect(SidebarContainer.floatingAlpha(of: 0.55, cover: cover) == cover)
        #expect(SidebarContainer.floatingAlpha(of: 0, cover: cover) == 0)
    }

    @Test func itFloatsInTheWindowsOwnKindOfGlass() {
        let clear = WindowGlass(isClear: true, tint: .systemBlue)
        let frosted = WindowGlass(isClear: false, tint: nil)
        #expect(SidebarContainer.usesLiquidGlass(isGlass: true, windowGlass: clear, hasClearGlass: true))
        // A solid space has no window glass: the frosting, never Liquid Glass, which would hold the window to 80 frames
        // a second on a ProMotion display even while the sidebar is tucked away (#394).
        #expect(!SidebarContainer.usesLiquidGlass(isGlass: true, windowGlass: nil, hasClearGlass: true))
        #expect(!SidebarContainer.usesLiquidGlass(isGlass: true, windowGlass: frosted, hasClearGlass: true))
        #expect(!SidebarContainer.usesLiquidGlass(isGlass: true, windowGlass: clear, hasClearGlass: false))
        #expect(!SidebarContainer.usesLiquidGlass(isGlass: false, windowGlass: clear, hasClearGlass: true))
    }

    @Test func onlyClearGlassMakesTheWindowSeeThrough() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        let frame = SpaceFrameView()
        window.contentView = frame
        var space = SpaceInfo(name: "See-through", color: .sky)
        space.translucency = 0.6
        let showsDesktop = SpaceFrameView.frameColors(of: space, isPrivate: false).clear
        space.clearGlass = false
        frame.paint(space, isPrivate: false, animated: false)
        #expect(window.isOpaque)
        space.clearGlass = nil
        frame.paint(space, isPrivate: false, animated: false)
        #expect(window.isOpaque == !(showsDesktop && space.usesClearGlass))
        space.translucency = nil
        frame.paint(space, isPrivate: false, animated: false)
        #expect(window.isOpaque)
    }

    /// Transparency at the most on clear glass shows the desktop blurred: the window is see-through, the glass is
    /// Liquid Glass's regular style, which blurs (the clear style left other windows' text sharp), with no tint of its
    /// own, and the only color over it is the space's thin wash, a deep navy at night included.
    @Test func theMostTransparentClearSpaceShowsTheDesktop() throws {
        for (depth, appearance) in [(0.93, NSAppearance.Name.darkAqua), (0.1, .aqua)] {
            let window = NSWindow(contentRect: NSRect(x: -6000, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            defer { window.close() }
            window.appearance = NSAppearance(named: appearance)
            let frame = SpaceFrameView()
            window.contentView = frame
            var space = SpaceInfo(name: "Max", color: .navy)
            space.hue = 0.62
            space.brightness = depth
            space.translucency = 1
            frame.paint(space, isPrivate: false, animated: false)
            // Frosted in Low Power Mode, solid with Reduce Transparency, frosted before macOS 26.
            guard SpaceFrameView.frameColors(of: space, isPrivate: false).clear, space.usesClearGlass else { continue }
            #expect(!window.isOpaque)
            let glass = try #require(frame.debugLiquidGlass)
            #expect(glass.regularStyle && !glass.tinted)
            #expect(frame.layer?.backgroundColor.map { $0.alpha } ?? 0 == 0)
            let wash = frame.debugWash
            #expect(!wash.isEmpty)
            for color in wash { #expect(color.alpha <= 0.26, "the wash covers \(color.alpha)") }
            space.translucency = 0.5
            frame.paint(space, isPrivate: false, animated: false)
            // Half way, more of the color covers it.
            #expect(frame.debugWash.allSatisfy { $0.alpha > 0.5 && $0.alpha < 0.7 })
        }
    }

    @Test func theEditorSaysWhenClearShowsAsFrosted() {
        #expect(SpaceLookEditor.glassNote(lowPowerMode: false) == nil)
        #expect(SpaceLookEditor.glassNote(lowPowerMode: true) != nil)
    }

    /// Only Low Power Mode frosts clear glass: on battery alone it stays clear, as macOS's own see-through sidebars do.
    @Test func onlyLowPowerModeFrostsTheGlass() {
        guard ProcessInfo.processInfo.environment["ZIGZAG_IGNORE_POWER"] != "1" else { return }
        #expect(PowerSaving.isOn == ProcessInfo.processInfo.isLowPowerModeEnabled)
        var space = SpaceInfo(name: "Clear", color: .slate)
        space.translucency = 1
        #expect(space.usesClearGlass == (SpaceInfo.hasClearGlass && !ProcessInfo.processInfo.isLowPowerModeEnabled))
    }

    @Test func theWindowKeepsTheGlassItShows() {
        let frame = SpaceFrameView()
        frame.setGlass(true, clear: true, tint: .systemPink)
        #expect(frame.windowGlass == WindowGlass(isClear: SpaceInfo.hasClearGlass, tint: SpaceInfo.hasClearGlass ? .systemPink : nil))
        frame.setGlass(true, clear: false, tint: .systemPink)
        #expect(frame.windowGlass == WindowGlass(isClear: false, tint: nil))
        frame.setGlass(false)
        #expect(frame.windowGlass == nil)
    }

    /// A browser window with one page open, laid out at 1200 × 700 with the bar above the page.
    private func inWindow(_ body: (BrowserWindowController) throws -> Void) rethrows {
        let before = Library.shared.snapshot
        defer { Library.shared.restore(before) }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = Tab(url: URL(string: "https://example.com/idle-glass")!, title: "A", spaceID: space)
        manager.adopt([tab], in: space)
        manager.select(tab)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1200, height: 700))
        defer { controller.window?.close() }
        let root = controller.root
        root.frame = NSRect(x: 0, y: 0, width: 1200, height: 700)
        root.showsTopBar = true
        root.setSidebarVisible(true, animated: false)
        root.layoutSubtreeIfNeeded()
        try body(controller)
    }

    /// A see-through window is never wholly clear: with a shadow, a wholly clear window made the window server redraw
    /// it every frame while nothing in it moved. Its background stays too faint to see.
    @Test func aSeeThroughWindowIsNeverWhollyClear() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered, defer: false)
        let frame = SpaceFrameView()
        window.contentView = frame
        var space = SpaceInfo(name: "See-through", color: .sky)
        space.translucency = 0.6
        let faint = NSWindow.seeThroughBackground.alphaComponent
        #expect(faint > 0 && faint <= 1.0 / 255 + 0.0001)
        frame.paint(space, isPrivate: false, animated: false)
        // In Low Power Mode or before macOS 26 the glass is frosted and the window opaque.
        if !window.isOpaque {
            #expect(window.hasShadow)
            #expect(window.backgroundColor.alphaComponent == faint)
        }
        let panel = MiniPlayerPanel()
        panel.take(MiniPlayerView())
        defer { panel.close() }
        #expect(panel.hasShadow && !panel.isOpaque)
        // No window of Zigzag's casts a shadow around a wholly clear background, and one without a shadow stays clear.
        let blank = EdgeBlankPage()
        defer { blank.window.close() }
        // AppKit's own (a tooltip's, a popover's left by another test) aren't Zigzag's.
        for shown in NSApp.windows + [window, panel, blank.window]
        where !shown.isOpaque && shown.hasShadow && !"\(type(of: shown))".hasPrefix("_NS") {
            #expect(shown.backgroundColor.alphaComponent > 0, "\(type(of: shown))")
        }
        panel.setSeeThrough(shadow: false)
        #expect(!panel.hasShadow && panel.backgroundColor.alphaComponent == 0)
    }

    /// A window that sits still gives the window server nothing to redraw: no animation that never ends, and no layer
    /// asking for HDR, which an HDR display composites the whole window in.
    @Test func anIdleWindowHasNoEndlessAnimationsAndNoHDR() throws {
        try inWindow { controller in
            guard let window = controller.window else { return }
            SettingsPage.open(in: controller)
            controller.root.layoutSubtreeIfNeeded()
            #expect(IdleWork.animations(in: window, longerThan: 1).isEmpty, "hidden layers included")
            #expect(IdleWork.extendedRangeLayers(in: window).isEmpty)
        }
    }

    /// A library change that leaves the space as it was (sync, a favicon, another space) fades nothing: a fade from
    /// the window's color to the same color had the window server redraw the whole window for nothing.
    @Test func aLibraryChangeThatKeepsTheSpaceFadesNothing() throws {
        try inWindow { controller in
            guard let window = controller.window, let top = window.contentView?.superview?.layer else { return }
            SettingsPage.open(in: controller)
            controller.root.layoutSubtreeIfNeeded()
            func animations(_ layer: CALayer) -> [String] {
                (layer.animationKeys() ?? []).map { "\(layer.delegate.map { "\(type(of: $0))" } ?? "layer") \($0)" } + (layer.sublayers ?? []).flatMap(animations)
            }
            func stop(_ layer: CALayer) { layer.removeAllAnimations(); (layer.sublayers ?? []).forEach(stop) }
            stop(top)
            Library.shared.changed.send()
            #expect(animations(top).isEmpty)
            // The power source reporting with nothing changed for the glass is the same.
            NotificationCenter.default.post(name: PowerSaving.changed, object: nil)
            #expect(animations(top).isEmpty)
        }
    }

    @Test func aLayerKeepsItsColorWithoutAFade() {
        let layer = CALayer()
        layer.set(backgroundColor: NSColor.red.cgColor, animated: false)
        // The same color from another color space is the same color.
        layer.set(backgroundColor: NSColor.red.usingColorSpace(.displayP3)?.cgColor, animated: true)
        #expect(layer.animationKeys() == nil)
        #expect(CALayer.sameColor(nil, NSColor.clear.cgColor))
        layer.set(backgroundColor: NSColor.blue.cgColor, animated: true)
        #expect(layer.animationKeys() == ["backgroundColor"])
    }

    /// The tab list glides as a row of favorites comes or goes above it, or a row or card under it; another space's
    /// tiles are in place at once.
    @Test func theListGlidesAsRowsAroundItComeAndGo() throws {
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = false }
        try inWindow { controller in
            let library = Library.shared, sidebar = controller.sidebar, space = controller.tabManager.currentSpaceID
            let scroll = try #require(sidebar.list.enclosingScrollView)
            func settle() { RunLoop.main.run(until: Date() + 0.4); sidebar.layoutSubtreeIfNeeded() }
            /// Whether `change` moved the list, and whether it glided there, another layout right after it or not.
            @MainActor func moved(_ change: () -> Void) -> (moved: Bool, glided: Bool) {
                settle()
                let before = scroll.frame
                change()
                sidebar.needsLayout = true
                sidebar.layoutSubtreeIfNeeded()
                let atOnce = scroll.frame
                settle()
                return (scroll.frame != before, scroll.frame != before && atOnce == before)
            }
            let first = moved {
                if let page = library.addBookmark(url: URL(string: "https://example.com/tile")!, title: "Tile", to: space) {
                    library.makeFavorite(page.id, in: library.profileID(ofSpace: space))
                }
                controller.reloadPinnedTiles()
            }
            #expect(first.moved && first.glided, "the first row")
            let tab = try #require(controller.tabManager.selectedTab)
            let playing = moved { sidebar.setNowPlaying([(tab: tab, paused: false)]) }
            #expect(playing.moved && playing.glided, "a playing row")
            #expect(!moved { sidebar.setNowPlaying([(tab: tab, paused: true)]) }.moved, "the same row")
            let card = moved { sidebar.setUpdateCard(.ready(version: "9.9")) }
            #expect(card.moved && card.glided, "the update card")
            let other = library.addSpace(name: "Tiles").id
            let elsewhere = moved { sidebar.tilesReloaded(for: other) }
            #expect(!elsewhere.glided)
        }
    }

    /// What hangs from the sidebar goes as it folds or hides, and as it comes back whole; opened from the stand-in
    /// button with the sidebar hidden, Downloads stays.
    @Test func whatHangsFromTheSidebarGoesWithIt() throws {
        try inWindow { controller in
            let root = controller.root, sidebar = controller.sidebar
            defer { DownloadsPanel.closeCurrent(); MiniListPanel.closeCurrent(); SpaceEditorPanel.current?.close(); IconPickerPanel.current?.close() }
            /// One on its way out is no longer open, though it's still on screen.
            @MainActor func downloads() -> Bool { root.overlay.subviews.contains { ($0 as? DownloadsPanelView)?.dismissing == false } }
            for form in [BrowserRootView.SidebarForm.folded, .hidden] {
                root.setSidebarForm(.full, animated: false)
                DownloadsPanel.show(from: sidebar.downloadsAnchor, in: controller)
                try #require(downloads(), "\(form)")
                root.setSidebarForm(form, animated: false)
                #expect(!downloads(), "\(form)")
                root.setSidebarForm(.full, animated: false)
                SpaceEditorPanel.toggle(spaceID: controller.tabManager.currentSpaceID, in: controller)
                try #require(SpaceEditorPanel.current != nil)
                root.setSidebarForm(form, animated: false)
                #expect(SpaceEditorPanel.current == nil, "\(form)")
            }
            root.setSidebarForm(.hidden, animated: false)
            let standIn = NSView(frame: NSRect(x: 8, y: 8, width: 24, height: 24))
            root.overlay.addSubview(standIn)
            DownloadsPanel.show(from: standIn, in: controller)
            root.setSidebarForm(.full, animated: false)
            #expect(downloads())
        }
    }

    /// The icons beside a row go when the space changes or what they're for is closed or removed.
    @Test func theIconPanelGoesWithItsRow() throws {
        try inWindow { controller in
            let manager = controller.tabManager, library = Library.shared
            defer { IconPickerPanel.current?.close() }
            let space = manager.currentSpaceID, other = library.addSpace(name: "Icons").id
            let tab = try #require(manager.selectedTab)
            let extra = Tab(url: URL(string: "https://example.com/icons")!, title: "B", spaceID: space)
            manager.adopt([extra], in: space)
            controller.sidebar.list.reload(animated: false)
            controller.chooseIcon(for: extra)
            try #require(IconPickerPanel.current != nil)
            manager.close([extra])
            #expect(IconPickerPanel.current == nil)
            controller.sidebar.list.reload(animated: false)
            controller.chooseIcon(for: tab)
            try #require(IconPickerPanel.current != nil)
            manager.switchToSpace(other)
            #expect(IconPickerPanel.current == nil)
        }
    }

    /// The update card's bar slides only while it shows, waiting for a size; hidden, as it is in every window until
    /// an update downloads, it holds still.
    @Test func theUpdateBarSlidesOnlyWhileItShows() {
        let previous = Tokens.Motion.debugAnimationsOn
        Tokens.Motion.debugAnimationsOn = true
        defer { Tokens.Motion.debugAnimationsOn = previous }
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 0, width: 300, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let bar = UpdateBar(frame: NSRect(x: 0, y: 0, width: 200, height: UpdateBar.height))
        bar.isHidden = true
        window.contentView?.addSubview(bar)
        bar.share = nil
        #expect(!bar.isSliding)
        bar.isHidden = false
        #expect(bar.isSliding)
        bar.share = 0.5
        #expect(!bar.isSliding)
        bar.share = nil
        #expect(bar.isSliding)
        window.contentView?.isHidden = true
        #expect(!bar.isSliding, "a hidden card hides its bar")
        window.contentView?.isHidden = false
        bar.removeFromSuperview()
        #expect(!bar.isSliding)
    }

    /// With Reduce Motion, a bar with no size to fill to stands still and dimmed, and fills as usual once it has one.
    @Test func theUpdateBarStandsStillWithReduceMotion() throws {
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 0, width: 300, height: 40), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let bar = UpdateBar(frame: NSRect(x: 0, y: 0, width: 200, height: UpdateBar.height))
        window.contentView?.addSubview(bar)
        bar.share = nil
        let fill = try #require(bar.layer?.sublayers?.first?.sublayers?.first)
        #expect(!bar.isSliding && fill.frame.width == 200 && fill.opacity == 0.5)
        bar.share = 0.25
        #expect(fill.frame.width == 50 && fill.opacity == 1)
    }
}
