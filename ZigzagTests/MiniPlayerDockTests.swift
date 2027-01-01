import AppKit
import Testing
import WebKit
@testable import Zigzag

/// The mini player docked in the sidebar (#711): the same card above its tab's now-playing row, floating again
/// whenever there's no sidebar to sit in. The video in these is a muted canvas stream.
@MainActor
@Suite(.serialized)
struct MiniPlayerDockTests {
    typealias Session = LongVideoSessionTests.Session

    private func wait(_ what: String, seconds: Double = 4, until done: () -> Bool) async throws {
        let start = Date()
        while !done() {
            if Date().timeIntervalSince(start) > seconds { Issue.record("timed out: \(what)"); return }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// A window whose mini player holds a playing video, its tab left for another; the player's choices are put back after.
    private func withPlayer(docked: Bool, _ body: (Session, MiniPlayer, Tab) async throws -> Void) async throws {
        try await beforeLeaving(docked: docked) { session, player, other in
            session.manager.select(other)
            // Showing, its page in the card.
            try await wait("the mini player takes the video") { player.holds(session.tab) && player.debugShowsLive && !player.debugCardHidden }
            try await body(session, player, other)
        }
    }

    /// The same, its tab still in front, with motion as chosen.
    private func beforeLeaving(docked: Bool, reduceMotion: Bool = true, _ body: (Session, MiniPlayer, Tab) async throws -> Void) async throws {
        let defaults = UserDefaults.standard
        let keys = ["MiniPlayerDocked", "MiniPlayerPlace", "MiniPlayerSize", "MiniPlayerScreen"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let onRight = BrowserRootView.sidebarOnRight
        defer {
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
            if BrowserRootView.sidebarOnRight != onRight { BrowserRootView.sidebarOnRight = onRight }
        }
        keys.forEach(defaults.removeObject)
        if onRight { BrowserRootView.sidebarOnRight = false }
        MiniPlayer.docks = docked
        Tokens.Motion.debugReduceMotion = reduceMotion
        defer { Tokens.Motion.debugReduceMotion = false }
        setenv("ZIGZAG_MINI_ANY", "1", 1)
        defer { unsetenv("ZIGZAG_MINI_ANY") }
        let session = try await Session()
        defer { session.close() }
        let other = session.manager.newTab(url: URL(string: "about:blank")!, spaceID: Library.shared.spaces[0].id, select: false)
        session.manager.select(session.tab)
        // Let startup styles settle before tests measure the page, then check playback before switching.
        try await Task.sleep(for: .milliseconds(500))
        try await wait("the page reports a playing video") { PageVideos.shared.playing(in: session.webView, any: true) != nil }
        try await body(session, session.controller.miniPlayer, other)
    }

    /// Whether the page is back in one of the window's page cards.
    private func inPageCard(_ view: NSView) -> Bool {
        var current = view.superview
        while let here = current {
            if here is PageCardView { return true }
            current = here.superview
        }
        return false
    }

    /// A color in the middle of a picture, 0 to 1.
    private func middle(of image: CGImage) -> (red: CGFloat, green: CGFloat, blue: CGFloat) {
        let rep = NSBitmapImageRep(cgImage: image)
        let color = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.deviceRGB)
        return (color?.redComponent ?? 0, color?.greenComponent ?? 0, color?.blueComponent ?? 0)
    }

    private func row(for tab: Tab, in sidebar: SidebarView) -> NowPlayingView? {
        sidebar.nowPlayingCards.first { $0.tab === tab && !$0.isLeaving }
    }

    /// The sidebar's place on screen, as the card's own places are told.
    private func place(of sidebar: SidebarView) throws -> NSRect {
        let window = try #require(sidebar.window)
        return MiniPlayer.global(window.convertToScreen(sidebar.convert(sidebar.bounds, to: nil)))
    }

    // MARK: The keyboard

    /// The card with the keyboard goes by itself, its tab closed, while its window is out of sight: the window stays
    /// there. A window in sight gets the keyboard back (#1033).
    @Test func aCardGoingNeverBringsBackAWindowOutOfSight() async throws {
        for inSight in [false, true] {
            try await withPlayer(docked: false) { session, player, _ in
                let window = try #require(session.controller.window)
                if inSight { window.orderFront(nil) } else { window.orderOut(nil) }
                player.debugHasKeyboardInFront = true
                session.manager.close(session.tab)
                try await wait("the card goes") { !player.isShowing }
                #expect(window.isVisible == inSight)
                #expect((StayBehind.madeKey === window) == inSight)
            }
        }
    }

    // MARK: Arithmetic

    @Test func itDocksOnlyInASidebarShownInItsWindow() {
        #expect(MiniPlayerLayout.docks(chosen: true, sidebarShown: true, windowShowing: true, tabOnScreen: false))
        // Floating is the choice.
        #expect(!MiniPlayerLayout.docks(chosen: false, sidebarShown: true, windowShowing: true, tabOnScreen: false))
        // The sidebar hidden, or out over the page while hidden.
        #expect(!MiniPlayerLayout.docks(chosen: true, sidebarShown: false, windowShowing: true, tabOnScreen: false))
        // The window in the Dock or on another desktop.
        #expect(!MiniPlayerLayout.docks(chosen: true, sidebarShown: true, windowShowing: false, tabOnScreen: false))
        // Taken as you left Zigzag, its tab still on screen.
        #expect(!MiniPlayerLayout.docks(chosen: true, sidebarShown: true, windowShowing: true, tabOnScreen: true))
        #expect(MiniPlayerLayout.dockControl(docked: false, folded: false) == .dock)
        #expect(MiniPlayerLayout.dockControl(docked: true, folded: false) == .undock)
        #expect(MiniPlayerLayout.dockControl(docked: true, folded: true) == .show)
    }

    @Test func aVideoOfAnotherShapeShowsWhole() {
        let slot = MiniPlayerLayout.dockSize(width: 228)
        #expect(slot == CGSize(width: 228, height: 128))
        // 16:9 fills it.
        #expect(MiniPlayerLayout.dockedCard(aspect: 16 / 9, in: slot) == CGRect(origin: .zero, size: slot))
        // So does the card of any other shape, its buttons where they always are; the picture is whole in its middle.
        for aspect in [9.0 / 16, 4.0 / 3, 2.4] {
            #expect(MiniPlayerLayout.dockedCard(aspect: aspect, in: slot) == CGRect(origin: .zero, size: slot))
        }
        let fitted = MiniPlayerLayout.placement(fitting: CGRect(x: 100, y: 50, width: 360, height: 640), in: CGSize(width: 200, height: 128))
        #expect(fitted.scale == 0.2)
        let seen = fitted.visible(in: CGSize(width: 200, height: 128))
        #expect(seen.minY == 50 && seen.height == 640 && seen.midX == 280 && seen.width == 1000)
        let letterbox = MiniPlayerLayout.placement(fitting: CGRect(x: 0, y: 0, width: 480, height: 200), in: slot)
        #expect(letterbox.scale == 0.475 && letterbox.visible(in: slot).midY == 100)
        // 16:9 in a 16:9 card: fitting it is filling it.
        let whole = CGRect(x: 8, y: 8, width: 640, height: 360)
        #expect(MiniPlayerLayout.placement(fitting: whole, in: CGSize(width: 320, height: 180)) == MiniPlayerLayout.placement(showing: whole, in: CGSize(width: 320, height: 180)))
        // The narrowest sidebar: still wider than its buttons need.
        let narrow = MiniPlayerLayout.dockSize(width: Tokens.Metric.sidebarMinWidth - Tokens.Sidebar.edge * 2)
        #expect(narrow.width == 204 && narrow.width >= MiniPlayerLayout.smallestCard.width)
        // Its five buttons' middle row fits a card that wide.
        for sizes in [MiniPlayerView.Sizes.floating, .docked(width: 200)] {
            let side = sizes.center
            let row = MiniPlayerLayout.centerRow(width: 200, side: side, least: side + Tokens.Space.x2, inset: sizes.inset, seekable: true, tracks: false)
            #expect(row.gap * 2 + side <= 200 - sizes.inset * 2)
        }
    }

    // MARK: In the sidebar

    /// A window with a bare card docked above a tab's now-playing row: no page, nothing playing.
    private func docked(height: CGFloat, width: CGFloat? = nil, onRight: Bool = false, aspect: CGFloat = 16 / 9,
                        _ body: (BrowserWindowController, MiniPlayerView, NowPlayingView) throws -> Void) throws {
        let side = BrowserRootView.sidebarOnRight
        defer { if BrowserRootView.sidebarOnRight != side { BrowserRootView.sidebarOnRight = side } }
        if side != onRight { BrowserRootView.sidebarOnRight = onRight }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let first = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "Notes")
        let playing = manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: "A video")
        manager.select(first)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: height), sidebarWidth: width)
        defer { controller.window?.close() }
        controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: height)
        controller.root.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        sidebar.setNowPlaying([(tab: playing, paused: false)], dock: (tab: playing, control: .undock))
        let card = MiniPlayerView()
        sidebar.playerDock.tab = playing
        sidebar.playerDock.aspect = aspect
        sidebar.playerDock.adopt(card)
        sidebar.dockChanged(animated: false)
        sidebar.layoutSubtreeIfNeeded()
        try body(controller, card, try #require(row(for: playing, in: sidebar)))
    }

    @Test func theDockedControlsGrowWithTheCard() {
        let narrowest = Tokens.Metric.sidebarMinWidth - Tokens.Sidebar.edge * 2
        let floating = MiniPlayerView.Sizes.floating
        // Their smallest in the narrowest sidebar, a weight heavier so the skips' rings don't go faint.
        let small = MiniPlayerView.Sizes.docked(width: narrowest)
        #expect(small.topGlyph == 10 && small.center == 32 && small.playGlyph == 18 && small.skipGlyph == 15 && small.line == 3)
        #expect(small.weight.rawValue > floating.weight.rawValue)
        // The floating card's from its usual width on, its top row still the row's buttons.
        for width in [MiniPlayerView.Sizes.floatingWidth, Tokens.Metric.sidebarMaxWidth - Tokens.Sidebar.edge * 2] {
            let big = MiniPlayerView.Sizes.docked(width: width)
            #expect(big.topGlyph == floating.topGlyph && big.center == floating.center && big.playGlyph == floating.playGlyph)
            #expect(big.skipGlyph == floating.skipGlyph && big.trackGlyph == floating.trackGlyph && big.line == floating.line)
            #expect(big.weight == floating.weight && big.top == Tokens.Sidebar.rowButton && big.inset == SidebarRowView.buttonEdge)
        }
        // Growing all the way, never shrinking.
        var last = small
        for width in stride(from: narrowest, through: 400, by: 4) {
            let sizes = MiniPlayerView.Sizes.docked(width: width)
            #expect(sizes.center >= last.center && sizes.playGlyph >= last.playGlyph && sizes.topGlyph >= last.topGlyph)
            last = sizes
        }
    }

    @Test func theVideoFollowsTheSidebarsWidthOnEitherSide() throws {
        for onRight in [false, true] {
            for width: CGFloat in [240, 320] {
                try docked(height: 760, width: width, onRight: onRight) { controller, card, row in
                    let sidebar = controller.sidebar, dock = sidebar.playerDock
                    #expect(controller.root.sidebarOnRight == onRight)
                    #expect(sidebar.dockShows && !dock.isHidden && dock.alphaValue == 1)
                    // As wide as its row, 16:9, right above it.
                    #expect(dock.frame.minX == row.frame.minX && dock.frame.width == row.frame.width, "\(dock.frame) over \(row.frame)")
                    #expect(dock.frame.width == sidebar.bounds.width - Tokens.Sidebar.edge * 2 && abs(sidebar.bounds.width - width) <= 16)
                    #expect(dock.frame.height == round(dock.frame.width * 9 / 16))
                    #expect(row.frame.minY - dock.frame.maxY == Tokens.Sidebar.rowGap)
                    // The card fills the slot, with the rows' corners.
                    #expect(card.isDocked && card.frame == dock.bounds)
                    #expect(dock.layer?.cornerRadius == Tokens.Sidebar.rowRadius && row.layer?.cornerRadius == Tokens.Sidebar.rowRadius)
                    // The tab list ends above it.
                    let list = try #require(sidebar.list.enclosingScrollView)
                    #expect(list.frame.maxY <= dock.frame.minY)
                    // All of it is inside the sidebar, on its side of the window.
                    let inRoot = controller.root.convert(dock.bounds, from: dock)
                    let page = controller.root.cardFrame
                    #expect(onRight ? inRoot.minX >= page.maxX : inRoot.maxX <= page.minX, "\(inRoot) beside \(page)")
                }
            }
        }
        // Made wider with the video in it: the video follows.
        try docked(height: 760, width: 240) { controller, card, row in
            controller.root.sidebarWidth = 300
            controller.root.needsLayout = true
            controller.root.layoutSubtreeIfNeeded()
            controller.sidebar.layoutSubtreeIfNeeded()
            let dock = controller.sidebar.playerDock
            #expect(abs(controller.sidebar.bounds.width - 300) <= 16)
            #expect(dock.frame.width == controller.sidebar.bounds.width - Tokens.Sidebar.edge * 2 && dock.frame.height == round(dock.frame.width * 9 / 16))
            #expect(card.frame == dock.bounds && dock.frame.width == row.frame.width)
        }
        // An upright video: a square card, the picture whole in its middle.
        try docked(height: 760, width: 240, aspect: 9.0 / 16) { controller, card, row in
            let dock = controller.sidebar.playerDock
            #expect(dock.frame.height == dock.frame.width)
            #expect(card.frame == dock.bounds && row.frame.minY - dock.frame.maxY == Tokens.Sidebar.rowGap)
        }
    }

    @Test func theCardTakesThePicturesShapeFromWideToSquare() {
        let width: CGFloat = 228
        // Its own shape between 16:9 and square; wider is 16:9, taller is square.
        for (aspect, height) in [(16.0 / 9, 128.0), (2.4, 128), (4.0 / 3, 171), (1, 228), (9.0 / 16, 228), (0.3, 228)] {
            #expect(MiniPlayerLayout.dockSize(width: width, aspect: aspect) == CGSize(width: width, height: height), "\(aspect)")
        }
        // Unknown: 16:9.
        #expect(MiniPlayerLayout.dockSize(width: width, aspect: .nan).height == 128 && MiniPlayerLayout.dockSize(width: width, aspect: 0).height == 128)
        // Short of room, as tall as fits, never shorter than 16:9.
        let least: CGFloat = 190
        #expect(MiniPlayerLayout.dockSlot(width: width, aspect: 1, room: least + 2 + 300, gap: 2, least: least).height == 228)
        #expect(MiniPlayerLayout.dockSlot(width: width, aspect: 1, room: least + 2 + 160, gap: 2, least: least).height == 160)
        #expect(MiniPlayerLayout.dockSlot(width: width, aspect: 1, room: least + 2 + 100, gap: 2, least: least).height == 128)
        // A picture of another shape: whole in the middle, on whole pixels inside; one off by a rounding fills it.
        let square = CGSize(width: 228, height: 228)
        #expect(MiniPlayerLayout.fittedPicture(aspect: 9.0 / 16, in: square) == CGRect(x: 50, y: 0, width: 128, height: 228))
        #expect(MiniPlayerLayout.fittedPicture(aspect: 2.4, in: CGSize(width: 228, height: 128)) == CGRect(x: 0, y: 16.5, width: 228, height: 95))
        #expect(MiniPlayerLayout.fittedPicture(aspect: 16.0 / 9, in: CGSize(width: 228, height: 128)) == CGRect(x: 0, y: 0, width: 228, height: 128))
        let odd = MiniPlayerLayout.fittedPicture(aspect: 9.0 / 16, in: CGSize(width: 204, height: 204))
        #expect(odd.minX * 2 == (odd.minX * 2).rounded() && odd.maxX * 2 == (odd.maxX * 2).rounded() && abs(odd.midX - 102) <= 0.25)
    }

    @Test func aTallerPictureResizesTheCardInPlace() throws {
        try docked(height: 900, width: 240) { controller, card, row in
            let sidebar = controller.sidebar, dock = sidebar.playerDock
            let list = try #require(sidebar.list.enclosingScrollView)
            let rowFrame = row.frame
            #expect(dock.frame.height == round(dock.frame.width * 9 / 16))
            for (aspect, height) in [(9.0 / 16, dock.frame.width), (4.0 / 3, round(dock.frame.width * 3 / 4)), (2.4, round(dock.frame.width * 9 / 16)), (1, dock.frame.width)] {
                dock.aspect = aspect
                sidebar.dockChanged(animated: false)
                sidebar.layoutSubtreeIfNeeded()
                // Taller or shorter upward from its row, which stays where it was.
                #expect(dock.frame.height == height && card.frame == dock.bounds, "\(aspect): \(dock.frame)")
                #expect(row.frame == rowFrame && row.frame.minY - dock.frame.maxY == Tokens.Sidebar.rowGap, "\(aspect)")
                #expect(list.frame.maxY <= dock.frame.minY && row.isCaption, "\(aspect)")
            }
        }
    }

    @Test func aShortSidebarFallsBackTowardWideBeforeFolding() throws {
        let rows = Tokens.Sidebar.rowHeight * 6 + Tokens.Sidebar.rowGap * 5
        var tried: [CGFloat: (shows: Bool, height: CGFloat, width: CGFloat)] = [:]
        for height in stride(from: CGFloat(380), through: 900, by: 20) {
            try docked(height: height, width: 240, aspect: 9.0 / 16) { controller, _, _ in
                let sidebar = controller.sidebar, dock = sidebar.playerDock
                let list = try #require(sidebar.list.enclosingScrollView)
                tried[height] = (sidebar.dockShows, dock.frame.height, dock.frame.width)
                if sidebar.dockShows { #expect(list.frame.height >= rows, "\(height): the list keeps its rows") }
            }
        }
        let shown = tried.filter { $0.value.shows }
        let widest = try #require(shown.values.first?.width).rounded() * 9 / 16
        // Where 16:9 fits and square doesn't, the card shows between them; with more room, square.
        #expect(!tried.filter { !$0.value.shows }.isEmpty, "some window is too short")
        #expect(shown.values.contains { $0.height > round(widest) && $0.height < $0.width }, "\(tried)")
        #expect(shown.values.allSatisfy { $0.height >= round(widest) && $0.height <= $0.width }, "\(tried)")
        #expect(tried[900]?.height == tried[900]?.width)
        // The first that shows is at its shortest.
        let first = try #require(shown.keys.min())
        #expect(tried[first]?.height ?? 0 < tried[first]?.width ?? 0)
    }

    @Test func theDockedVideosRowIsItsCaption() throws {
        try docked(height: 760) { controller, card, row in
            let sidebar = controller.sidebar, dock = sidebar.playerDock
            // Docked and showing: the volume alone, under the card on its edges.
            #expect(row.isCaption && row.playButton.isHidden && row.hideButton.isHidden && row.dockButton.isHidden && !row.muteButton.isHidden)
            #expect(row.frame.minX == dock.frame.minX && row.frame.maxX == dock.frame.maxX)
            // Its title runs up to the volume.
            #expect(row.debugTitle.frame.maxX <= row.muteButton.frame.minX)
            // A click on it goes to the tab, as the row's does.
            var shown: Tab?
            sidebar.onNowPlayingShow = { shown = $0 }
            #expect(row.accessibilityPerformPress())
            #expect(shown === dock.tab)
            // Folded by minimize: the full row again, with Show Video.
            dock.isFolded = true
            sidebar.setNowPlaying([(tab: try #require(dock.tab), paused: false)], dock: (tab: try #require(dock.tab), control: .show))
            sidebar.dockChanged(animated: false)
            sidebar.layoutSubtreeIfNeeded()
            #expect(!row.isCaption && !row.playButton.isHidden && !row.hideButton.isHidden && !row.dockButton.isHidden && !row.muteButton.isHidden)
            dock.isFolded = false
            sidebar.dockChanged(animated: false)
            sidebar.layoutSubtreeIfNeeded()
            #expect(row.isCaption)
            // Closed or undocked: the dock empties, and the row is a full row again.
            card.dismiss()
            sidebar.layoutSubtreeIfNeeded()
            #expect(dock.card == nil && !row.isCaption && !row.playButton.isHidden && !row.hideButton.isHidden)
        }
        try docked(height: 760) { controller, _, row in
            controller.sidebar.playerDock.release()
            controller.sidebar.layoutSubtreeIfNeeded()
            #expect(!row.isCaption && !row.playButton.isHidden && !row.hideButton.isHidden)
        }
    }

    @Test func anotherTabsMediaKeepsAFullRow() throws {
        try docked(height: 900) { controller, _, row in
            let sidebar = controller.sidebar
            let docked = try #require(sidebar.playerDock.tab)
            let manager = controller.tabManager
            let music = manager.newTab(url: URL(string: "about:blank"), spaceID: Library.shared.spaces[0].id, select: false, title: "Music")
            sidebar.setNowPlaying([(tab: music, paused: false), (tab: docked, paused: false)], dock: (tab: docked, control: .undock))
            sidebar.layoutSubtreeIfNeeded()
            let other = try #require(self.row(for: music, in: sidebar))
            #expect(row.isCaption && !other.isCaption)
            #expect(!other.playButton.isHidden && !other.hideButton.isHidden && !other.muteButton.isHidden)
        }
    }

    /// The sidebar's own part of it: with no room for the slot it shows none (the mini player floats the video then).
    @Test func aSidebarTooShortShowsNoSlot() throws {
        let rows = Tokens.Sidebar.rowHeight * 6 + Tokens.Sidebar.rowGap * 5
        #expect(MiniPlayerLayout.dockShows(folded: false, room: rows + 132, slot: 132, least: rows))
        #expect(!MiniPlayerLayout.dockShows(folded: false, room: rows + 131, slot: 132, least: rows))
        #expect(!MiniPlayerLayout.dockShows(folded: true, room: 2000, slot: 132, least: rows))
        try docked(height: 380) { controller, card, row in
            let sidebar = controller.sidebar, dock = sidebar.playerDock
            let list = try #require(sidebar.list.enclosingScrollView)
            // Folded: still in the window, out of sight, and the list keeps its room down to the row.
            #expect(!sidebar.dockShows && card.isDocked && card.window === controller.window)
            #expect(dock.alphaValue == 0 && dock.frame.height <= 1 && !dock.isHidden)
            #expect(dock.hitTest(NSPoint(x: dock.frame.midX, y: dock.frame.midY)) == nil)
            // The list glides up as the row comes.
            let end = Date().addingTimeInterval(5)
            while row.frame.minY - list.frame.maxY != Tokens.Space.x1, Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
            #expect(row.frame.minY - list.frame.maxY == Tokens.Space.x1)
            // Room again: it shows.
            controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: 760)
            controller.root.layoutSubtreeIfNeeded()
            sidebar.layoutSubtreeIfNeeded()
            #expect(sidebar.dockShows && dock.alphaValue == 1 && dock.frame.height == round(dock.frame.width * 9 / 16))
            #expect(list.frame.height >= rows)
            // And short again: folded.
            controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: 380)
            controller.root.layoutSubtreeIfNeeded()
            sidebar.layoutSubtreeIfNeeded()
            #expect(!sidebar.dockShows && dock.frame.height <= 1)
        }
    }

    @Test func aClosingCardLeavesTheNextOneDocked() throws {
        try docked(height: 760) { controller, closing, row in
            let dock = controller.sidebar.playerDock
            let tab = try #require(dock.tab)
            // The next video docks while the first still fades in the slot.
            let next = MiniPlayerView()
            dock.adopt(next)
            dock.tab = tab
            #expect(dock.card === next && closing.superview === dock)
            closing.dismiss()
            #expect(dock.card === next && next.superview === dock && next.isDocked && closing.superview == nil)
            #expect(dock.tab === tab && dock.isWanted)
            controller.sidebar.layoutSubtreeIfNeeded()
            #expect(controller.sidebar.dockShows && next.frame == dock.bounds && row.frame.minY - dock.frame.maxY == Tokens.Sidebar.rowGap)
            // Its own going empties the slot.
            next.dismiss()
            #expect(dock.card == nil && !dock.isWanted)
        }
    }

    @Test func aFoldedVideoIsNotUnderThePointer() throws {
        // Folded by minimize, and with no room: the same.
        for (height, folded) in [(760.0, true), (380.0, false)] {
            try docked(height: height) { controller, card, row in
                let sidebar = controller.sidebar, dock = sidebar.playerDock
                dock.isFolded = folded
                sidebar.dockChanged(animated: false)
                sidebar.layoutSubtreeIfNeeded()
                #expect(!sidebar.dockShows && !dock.isShown)
                // The card keeps its size out of sight, over where rows are; nothing of it takes a press there.
                let over = NSPoint(x: dock.frame.midX, y: dock.frame.minY - 40)
                #expect(dock.convert(card.frame, to: sidebar).contains(over))
                let hit = sidebar.hitTest(sidebar.convert(over, to: sidebar.superview))
                #expect(hit != nil && hit?.isDescendant(of: dock) == false, "\(String(describing: hit))")
                #expect(card.hitTest(NSPoint(x: card.frame.midX, y: card.frame.midY)) == nil)
                #expect(dock.hitTest(NSPoint(x: dock.frame.midX, y: dock.frame.midY)) == nil)
            }
        }
        // Showing, it takes the pointer.
        try docked(height: 760) { controller, card, _ in
            #expect(controller.sidebar.playerDock.isShown)
            #expect(card.hitTest(NSPoint(x: card.frame.midX, y: card.frame.midY)) === card)
        }
    }

    @Test func theDockedVideosRowAlwaysShows() throws {
        let ids = (0..<5).map { _ in UUID() }
        func tab(_ id: UUID, selected: Bool = false) -> NowPlayingChoice.Candidate {
            .init(id: id, page: "https://video.example/watch", sounding: !selected, isInView: selected)
        }
        var choice = NowPlayingChoice()
        let all = [tab(ids[4], selected: true)] + ids.prefix(4).reversed().map { tab($0) }
        // Four play, the first of them the oldest: past the three newest.
        #expect(choice.pick(from: all) == [ids[3], ids[2], ids[1]])
        // Its video docked, its row takes the oldest shown one's place.
        #expect(choice.pick(from: all, keeping: ids[0]) == [ids[3], ids[2], ids[0]])
        // Hidden earlier, it shows while docked, and is hidden again once it floats.
        choice.hide(ids[3], page: "https://video.example/watch")
        #expect(choice.pick(from: all) == [ids[2], ids[1], ids[0]])
        #expect(choice.pick(from: all, keeping: ids[3]) == [ids[3], ids[2], ids[1]])
        #expect(choice.pick(from: all) == [ids[2], ids[1], ids[0]])
        // The tab on screen has no row, docked or not.
        #expect(choice.pick(from: all, keeping: ids[4]) == [ids[2], ids[1], ids[0]])
    }

    // MARK: With a video

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func dockingMovesTheSamePlayerIntoTheSidebar() async throws {
        try await withPlayer(docked: false) { session, player, _ in
            let sidebar = session.controller.sidebar, tab = session.tab
            let card = try #require(player.card)
            let webView = try #require(tab.webView)
            #expect(!player.isDocked && !card.isDocked && card.window is MiniPlayerPanel)
            try await wait("the row shows its dock button") { row(for: tab, in: sidebar)?.dockControl == .dock }
            let button = try #require(row(for: tab, in: sidebar)?.dockButton)
            #expect(!button.isHidden && button.toolTip == "Dock in Sidebar")
            try await wait("the video plays in the card") { player.isPlaying(tab) }

            let pageSize = webView.frame.size
            sidebar.onNowPlayingDock?(tab)
            try await wait("the card is in the sidebar") { card.isDocked }
            sidebar.layoutSubtreeIfNeeded()
            let dock = sidebar.playerDock
            // The same player, card and page, still playing.
            #expect(player.card === card && player.holds(tab) && player.isDocked && player.isPlaying(tab))
            #expect(webView.isDescendant(of: card) && card.superview === dock && card.window === session.controller.window)
            #expect(tab.isInMiniPlayer && MiniPlayer.docks)
            // The page keeps its own size in the slot: it's scaled, never laid out again.
            #expect(webView.frame.size == pageSize, "\(webView.frame.size) was \(pageSize)")
            // Above its row, as wide, 16:9, and off the page.
            let playing = try #require(row(for: tab, in: sidebar))
            #expect(sidebar.dockShows && dock.frame.width == playing.frame.width && dock.frame.height == round(dock.frame.width * 9 / 16))
            #expect(playing.frame.minY - dock.frame.maxY == Tokens.Sidebar.rowGap)
            #expect(!session.controller.root.cardFrame.intersects(session.controller.root.convert(dock.bounds, from: dock)))
            #expect(playing.dockControl == .undock && playing.dockButton.toolTip == "Undock from Sidebar")
            // Its panel is put away, and the page keeps the keyboard.
            #expect(NSApp.windows.filter { $0 is MiniPlayerPanel && $0.isVisible }.isEmpty)
            #expect(!card.acceptsFirstResponder)

            // Its controls are the floating card's: pause from it, then close.
            card.debugPress("play")
            try await wait("its play button pauses") { !player.isPlaying(tab) }
            #expect(playing.isPaused || !player.isPlaying(tab))
            card.debugPress("close")
            #expect(!player.isShowing && !player.isDocked && player.card == nil)
            try await wait("the dock is emptied") { dock.card == nil }
            sidebar.layoutSubtreeIfNeeded()
            #expect(!sidebar.dockShows && dock.isHidden)
            #expect(!tab.isInMiniPlayer)
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theRowIsTheCaptionOnlyWhileItsVideoIsDocked() async throws {
        for leave in ["undock", "close", "tab"] {
            try await withPlayer(docked: false) { session, player, _ in
                let sidebar = session.controller.sidebar, tab = session.tab
                try await wait("\(leave): the row shows") { row(for: tab, in: sidebar) != nil }
                // Floating: the full row.
                sidebar.layoutSubtreeIfNeeded()
                #expect(row(for: tab, in: sidebar)?.isCaption == false, "\(leave)")
                sidebar.onNowPlayingDock?(tab)
                try await wait("\(leave): the card is in the sidebar") { player.card?.isDocked == true }
                sidebar.layoutSubtreeIfNeeded()
                let caption = try #require(row(for: tab, in: sidebar))
                #expect(caption.isCaption && caption.playButton.isHidden && caption.hideButton.isHidden && !caption.muteButton.isHidden, "\(leave)")
                switch leave {
                case "undock": sidebar.onNowPlayingDock?(tab)
                case "close": player.card?.debugPress("close")
                default: session.manager.close(tab)
                }
                try await wait("\(leave): the dock is emptied") { sidebar.playerDock.card == nil }
                sidebar.layoutSubtreeIfNeeded()
                // Its row, while it's there, is a full row again; no other row is a caption.
                if leave == "undock" { #expect(row(for: tab, in: sidebar)?.isCaption == false, "\(leave)") }
                #expect(sidebar.nowPlayingCards.filter { !$0.isLeaving }.allSatisfy { !$0.isCaption }, "\(leave)")
                if leave == "tab" { try await wait("the closed tab's row goes") { row(for: tab, in: sidebar) == nil } }
            }
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func undockingFloatsTheSamePlayerAgain() async throws {
        try await withPlayer(docked: false) { session, player, _ in
            let sidebar = session.controller.sidebar, tab = session.tab
            let card = try #require(player.card)
            try await wait("the card rests") { !card.isSettling }
            let floating = card.globalFrame
            sidebar.onNowPlayingDock?(tab)
            try await wait("the card is in the sidebar") { card.isDocked }
            #expect(player.dockControl(for: tab) == .undock)

            sidebar.onNowPlayingDock?(tab)
            try await wait("the card floats") { !card.isDocked && !card.isSettling }
            #expect(player.card === card && player.holds(tab) && !player.isDocked && !MiniPlayer.docks)
            #expect(card.window is MiniPlayerPanel && card.window?.isVisible == true)
            #expect(tab.webView?.isDescendant(of: card) == true)
            // Where and as big as it last floated.
            #expect(card.globalFrame == floating, "\(card.globalFrame) was \(floating)")
            sidebar.layoutSubtreeIfNeeded()
            #expect(!sidebar.dockShows && sidebar.playerDock.card == nil && sidebar.playerDock.isHidden)
            try await wait("the row offers the dock again") { row(for: tab, in: sidebar)?.dockControl == .dock }
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theCardsOwnButtonDocksAndFloatsIt() async throws {
        try await withPlayer(docked: false) { session, player, _ in
            let controller = session.controller, sidebar = controller.sidebar
            let card = try #require(player.card)
            let button = card.debugDockButton
            try await wait("the card rests") { !card.isSettling }
            player.place()
            card.layoutSubtreeIfNeeded()
            #expect(card.dockControl == .dock && !button.isHidden)
            #expect(button.toolTip == "Dock in Sidebar" && button.accessibilityLabel() == "Dock in Sidebar" && button.symbol == SidebarView.toggleSymbol(onRight: BrowserRootView.sidebarOnRight))
            card.debugPress("dock")
            try await wait("the card is in the sidebar") { card.isDocked }
            #expect(player.isDocked && MiniPlayer.docks && player.card === card)
            #expect(card.dockControl == .undock && button.toolTip == "Undock from Sidebar")
            card.debugPress("dock")
            try await wait("the card floats") { !card.isDocked && !card.isSettling }
            #expect(!player.isDocked && !MiniPlayer.docks && card.window is MiniPlayerPanel && card.dockControl == .dock)

            // The sidebar on the right: its glyph shows that side.
            BrowserRootView.sidebarOnRight = true
            player.place()
            card.layoutSubtreeIfNeeded()
            #expect(button.symbol == "sidebar.right")
            BrowserRootView.sidebarOnRight = false

            // The sidebar hidden: no button, and nothing to press.
            controller.toggleBrowserSidebar(nil)
            controller.root.layoutSubtreeIfNeeded()
            player.place()
            #expect(card.dockControl == nil && button.isHidden)
            card.debugPress("dock")
            #expect(!player.isDocked && !MiniPlayer.docks)
            controller.toggleBrowserSidebar(nil)
            controller.root.layoutSubtreeIfNeeded()
            player.place()
            #expect(card.dockControl == .dock)

            // A window too short to show the docked video: none either.
            let frame = try #require(controller.window?.frame)
            controller.window?.setFrame(NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: 380), display: true)
            controller.root.layoutSubtreeIfNeeded()
            player.place()
            #expect(!sidebar.dockFits && card.dockControl == nil && button.isHidden)
            controller.window?.setFrame(frame, display: true)
            controller.root.layoutSubtreeIfNeeded()
            player.place()
            #expect(card.dockControl == .dock)
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aCardGoneOnItsWayIntoTheDockLeavesNoSlot() async throws {
        for leave in ["close", "minimize", "tab"] {
            try await withPlayer(docked: false) { session, player, _ in
                let sidebar = session.controller.sidebar, tab = session.tab
                let card = try #require(player.card)
                try await wait("the card rests") { !card.isSettling }
                // Gliding, not landed: the glide runs only with motion on.
                Tokens.Motion.debugReduceMotion = false
                sidebar.onNowPlayingDock?(tab)
                try #require(player.isDocked && !card.isDocked && sidebar.playerDock.isWanted, "\(leave): the card glides")
                switch leave {
                case "close": card.debugPress("close")
                case "minimize": card.debugPress("minimize")
                default: session.manager.select(tab)
                }
                #expect(!player.isShowing && !player.isDocked, "\(leave)")
                try await Task.sleep(for: .milliseconds(600))
                sidebar.layoutSubtreeIfNeeded()
                let dock = sidebar.playerDock
                #expect(!dock.isWanted && !dock.isReserved && dock.card == nil && dock.isHidden && !sidebar.dockShows, "\(leave): no slot left")
                #expect(dock.hitTest(NSPoint(x: dock.frame.midX, y: dock.frame.midY)) == nil, "\(leave)")
                #expect(!card.isDocked, "\(leave): the card never lands")
            }
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func draggingOverTheSidebarNeverChangesTheChoice() async throws {
        try await withPlayer(docked: false) { session, player, other in
            let sidebar = session.controller.sidebar, tab = session.tab
            let card = try #require(player.card)
            try await wait("the card rests") { !card.isSettling }
            let over = try place(of: sidebar)
            // Dragged across the sidebar and let go on it: it stays floating, and floating stays the choice.
            card.debugDrop(at: NSPoint(x: over.midX, y: over.midY))
            try await wait("the card rests") { !card.isSettling }
            try await Task.sleep(for: .milliseconds(300))
            sidebar.layoutSubtreeIfNeeded()
            #expect(!player.isDocked && !card.isDocked && !MiniPlayer.docks && player.card === card && player.holds(tab))
            #expect(card.window is MiniPlayerPanel && card.window?.isVisible == true && !sidebar.playerDock.isWanted)
            // The next video floats too.
            session.manager.select(tab)
            try await wait("back in its page") { !player.isShowing }
            try await Task.sleep(for: .milliseconds(300))
            session.manager.select(other)
            try await wait("it follows again") { player.holds(tab) && !player.debugCardHidden }
            #expect(!player.isDocked && !MiniPlayer.docks && player.card?.window is MiniPlayerPanel)
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aDoubleClickOnTheDockButtonPressesItOnce() async throws {
        try await withPlayer(docked: false) { _, player, _ in
            let card = try #require(player.card)
            try await wait("the card rests") { !card.isSettling }
            player.place()
            let button = card.debugDockButton
            for count in [1, 2] {
                let event = try #require(NSEvent.mouseEvent(with: .leftMouseUp, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                            windowNumber: 0, context: nil, eventNumber: 0, clickCount: count, pressure: 1))
                button.onClick?(event)
            }
            try await wait("the card is in the sidebar") { card.isDocked }
            try await Task.sleep(for: .milliseconds(300))
            #expect(MiniPlayer.docks && player.isDocked && card.isDocked)
        }
    }

    /// The dock button answers a key and VoiceOver as it does a click, and the docked card's menu is the sidebar's own,
    /// an icon on every item; the floating card keeps the Mac's.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theDockButtonTakesAKeyAndTheDockedMenuIsTheSidebars() async throws {
        try await withPlayer(docked: false) { session, player, _ in
            let card = try #require(player.card)
            try await wait("the card rests") { !card.isSettling }
            player.place()
            let floating = try #require(card.onMenu?())
            #expect(floating.items.allSatisfy { $0.image == nil })
            let key = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                    windowNumber: 0, context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
            card.debugDockButton.onClick?(key)
            try await wait("the card is in the sidebar") { card.isDocked }
            let docked = try #require(card.onMenu?())
            #expect(docked.items.map(\.title).count == floating.items.count)
            #expect(docked.items.allSatisfy { $0.isSeparatorItem || $0.image != nil })
            defer { MenuPanel.current?.close(animated: false) }
            let middle = card.convert(NSPoint(x: card.bounds.midX, y: card.bounds.midY), to: nil)
            let press = try #require(NSEvent.mouseEvent(with: .rightMouseDown, location: middle, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: session.controller.window?.windowNumber ?? 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            #expect(card.menu(for: press) == nil)
            card.rightMouseDown(with: press)
            #expect(MenuPanel.current?.itemTitles == docked.items.filter { !$0.isSeparatorItem }.map(\.title))
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aSidebarHiddenOrTooShortFloatsTheVideoAndDocksWhenItCan() async throws {
        // In the Sidebar chosen, in a window too short to show the docked video.
        try await beforeLeaving(docked: true) { session, player, other in
            let controller = session.controller, sidebar = controller.sidebar, tab = session.tab
            let frame = try #require(controller.window?.frame)
            let short = NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: 380)
            controller.window?.setFrame(short, display: true)
            controller.root.layoutSubtreeIfNeeded()
            sidebar.layoutSubtreeIfNeeded()
            try #require(!sidebar.dockFits, "the sidebar is \(sidebar.bounds.height) high")
            session.manager.select(other)
            try await wait("the video follows") { player.holds(tab) && !player.debugCardHidden }
            let card = try #require(player.card)
            try await Task.sleep(for: .milliseconds(300))
            sidebar.layoutSubtreeIfNeeded()
            // It floats, in sight, never folded into its row; In the Sidebar stays the choice.
            #expect(!player.isDocked && !card.isDocked && !player.isFolded && card.window is MiniPlayerPanel && card.window?.isVisible == true)
            #expect(cardShows(player) && MiniPlayer.docks && !sidebar.playerDock.isWanted)
            #expect(player.dockControl(for: tab) == nil && card.debugDockButton.isHidden)
            // Tall enough again: the same card docks.
            controller.window?.setFrame(frame, display: true)
            controller.root.layoutSubtreeIfNeeded()
            try await wait("it docks once the sidebar can show it") { card.isDocked }
            sidebar.layoutSubtreeIfNeeded()
            #expect(player.card === card && player.isDocked && sidebar.dockShows && player.holds(tab))
            // Short again: it floats again.
            controller.window?.setFrame(short, display: true)
            controller.root.layoutSubtreeIfNeeded()
            try await wait("it floats while the sidebar is too short") { !card.isDocked && card.window is MiniPlayerPanel }
            #expect(player.card === card && !player.isDocked && MiniPlayer.docks && card.window?.isVisible == true)
        }
        // The same with the sidebar hidden as you leave.
        try await beforeLeaving(docked: true) { session, player, other in
            let controller = session.controller, sidebar = controller.sidebar, tab = session.tab
            controller.toggleBrowserSidebar(nil)
            controller.root.layoutSubtreeIfNeeded()
            try #require(!controller.root.chromeSidebarShown)
            session.manager.select(other)
            try await wait("the video follows") { player.holds(tab) && !player.debugCardHidden }
            let card = try #require(player.card)
            #expect(!player.isDocked && !card.isDocked && card.window is MiniPlayerPanel && card.window?.isVisible == true && MiniPlayer.docks)
            controller.toggleBrowserSidebar(nil)
            controller.root.layoutSubtreeIfNeeded()
            try await wait("it docks once the sidebar is back") { card.isDocked }
            sidebar.layoutSubtreeIfNeeded()
            #expect(player.card === card && player.isDocked && sidebar.dockShows)
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func everyWindowFollowsTheSameChoice() async throws {
        for docked in [true, false] {
            try await beforeLeaving(docked: docked) { session, player, other in
                let second = try await Session()
                defer { second.controller.miniPlayer.close(); second.close() }
                let elsewhere = second.manager.newTab(url: URL(string: "about:blank")!, spaceID: Library.shared.spaces[0].id, select: false)
                second.manager.select(second.tab)
                try await Task.sleep(for: .milliseconds(500))
                let another = second.controller.miniPlayer
                session.manager.select(other)
                second.manager.select(elsewhere)
                try await wait("\(docked): both windows' videos follow") {
                    player.holds(session.tab) && another.holds(second.tab) && !player.debugCardHidden && !another.debugCardHidden
                }
                #expect(player.isDocked == docked && another.isDocked == docked, "\(docked)")
                #expect(player.card?.isDocked == docked && another.card?.isDocked == docked, "\(docked)")
                // Chosen on one window's row, the other window's video goes there too.
                session.controller.sidebar.onNowPlayingDock?(session.tab)
                try await wait("\(docked): both go where the button says") {
                    player.card?.isDocked == !docked && another.card?.isDocked == !docked
                }
                #expect(MiniPlayer.docks == !docked)
            }
        }
    }

    /// Picked with other tabs and moved to another window, the tab brings its video along into that window's player.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theVideoGoesAlongWhenItsTabMovesWithOthers() async throws {
        for docked in [false, true] {
            try await withPlayer(docked: docked) { session, player, other in
                let space = Library.shared.spaces[0].id, blank = URL(string: "about:blank")!
                let first = session.manager.newTab(url: blank, spaceID: space, select: false)
                // One stays, so the window it leaves stays too.
                _ = session.manager.newTab(url: blank, spaceID: space, select: false)
                let manager = TabManager(spaceID: space)
                let target = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
                defer { target.miniPlayer.close(); target.window?.close(); manager.invalidate() }
                target.window?.orderBack(nil)
                session.controller.move([first, session.tab, other], to: target, at: 0)
                #expect(manager.selectedTab === first && !player.isShowing, "\(docked)")
                // Back to the page you were on first, then the video's.
                #expect(manager.recentTabs.map(\.id) == [first.id, other.id, session.tab.id], "\(docked)")
                let there = target.miniPlayer
                try await wait("\(docked): the video goes along") {
                    there.holds(session.tab) && there.debugShowsLive && !there.debugCardHidden && there.isDocked == docked
                }
                let plays = (try? await session.webView.callAsyncJavaScript("return !document.getElementById('v').paused", contentWorld: .page)) as? Bool
                #expect(plays == true && !player.isShowing, "\(docked)")
            }
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func movingAGroupCarriesItsPlayerAndUndoBringsItBack() async throws {
        try await withPlayer(docked: true) { session, player, _ in
            let space = session.manager.currentSpaceID
            let first = session.manager.newTab(url: URL(string: "about:blank"), spaceID: space, select: false)
            session.manager.move(first, to: 0)
            let group = try #require(session.manager.makeGroup(with: [first, session.tab], name: "Video"))
            let manager = TabManager(spaceID: space)
            let target = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
            defer { target.miniPlayer.close(); target.window?.close(); manager.invalidate() }
            target.window?.orderBack(nil)
            let drop = SidebarDrop(section: .tabs, index: 0, folder: nil, place: .gap(above: nil, below: nil, depth: 0))
            target.takeGroup(group, from: session.controller, to: drop, at: .zero)
            #expect(manager.selectedTab === first)
            try await wait("the group's player follows it") {
                target.miniPlayer.holds(session.tab) && target.miniPlayer.debugShowsLive && !player.isShowing
            }
            target.sidebarUndo.undo()
            try await wait("the group's player comes back") {
                player.holds(session.tab) && player.debugShowsLive && !target.miniPlayer.isShowing
            }
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aPlayerMinimizedOrClosedEarlierComesBack() async throws {
        for docked in [false, true] {
            try await withPlayer(docked: docked) { session, player, other in
                let tab = session.tab, manager = session.manager, sidebar = session.controller.sidebar
                // Minimized: gone, or folded into its row, until you go back to the tab.
                player.card?.debugPress("minimize")
                #expect(docked ? player.isFolded : !player.isShowing)
                manager.select(tab)
                try await wait("\(docked): back in its page") { !player.isShowing && inPageCard(session.webView) }
                try await Task.sleep(for: .milliseconds(300))
                manager.select(other)
                try await wait("\(docked): minimized earlier, it comes back") { player.holds(tab) && !player.debugCardHidden && cardShows(player) }
                #expect(!player.isFolded && player.isDocked == docked, "\(docked)")
                // Docked, before its page is in, it shows over the rows where it will sit.
                if docked, !player.debugShowsLive, let card = player.card {
                    #expect(card.isDocked && sidebar.convert(card.bounds, from: card) == sidebar.dockCardFrame, "\(docked): at its place before the take")
                }
                // Its page in, the rows make room for it.
                try await wait("\(docked): its page is in the card") { player.debugShowsLive }
                sidebar.layoutSubtreeIfNeeded()
                #expect(!player.isFolded && player.isDocked == docked && cardShows(player) && (!docked || (sidebar.dockShows && !sidebar.playerDock.isOverlay)), "\(docked)")
                // Closed: its video stops, and stays in its page while it's paused.
                player.card?.debugPress("close")
                #expect(!player.isShowing)
                manager.select(tab)
                try await wait("\(docked): the page says it's paused") {
                    PageVideos.shared.frames(in: session.webView).first(where: \.isMain)?.videos.first?.isPlaying == false
                }
                manager.select(other)
                try await Task.sleep(for: .milliseconds(1300))
                #expect(!player.isShowing, "\(docked): paused, it stays in its page")
                // Played again: it follows again, where the choice says.
                manager.select(tab)
                _ = try await session.webView.callAsyncJavaScript("document.getElementById('v').play(); return true", contentWorld: .page)
                try await wait("\(docked): the page says it plays") {
                    PageVideos.shared.frames(in: session.webView).first(where: \.isMain)?.videos.first?.isPlaying == true
                }
                manager.select(other)
                try await wait("\(docked): closed earlier then played again, it comes back") {
                    player.holds(tab) && !player.debugCardHidden && player.isDocked == docked && !player.isFolded && cardShows(player)
                }
                #expect(player.isDocked == docked && !player.isFolded && cardShows(player), "\(docked)")
            }
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aSecondTabsVideoTakesThePlayerAndTheFirstStops() async throws {
        try await withPlayer(docked: false) { session, player, other in
            let first = session.tab, manager = session.manager
            let address = try #require(session.webView.url)
            let second = manager.newTab(url: address, spaceID: Library.shared.spaces[0].id, select: true)
            try await Session.waitUntilLoaded(second)
            let page = try #require(second.webView)
            try await wait("the second page plays", seconds: 8) {
                PageVideos.shared.frames(in: page).first(where: \.isMain)?.videos.first?.isPlaying == true
            }
            // On the second tab, the first's video is still the one in the player.
            #expect(player.holds(first))
            let old = try #require(player.card)
            // A quick look elsewhere and back from the second tab leaves the first's card and video alone.
            manager.select(other)
            try await Task.sleep(for: .milliseconds(150))
            #expect(player.holds(first) && player.card === old)
            manager.select(second)
            try await Task.sleep(for: .milliseconds(600))
            let playsOn = (try? await session.webView.callAsyncJavaScript("return !document.getElementById('v').paused", contentWorld: .page)) as? Bool
            let kept = player.holds(first) && player.card === old && old.window != nil
            #expect(kept, "a quick return replaced the first video's card")
            #expect(playsOn == true, "a quick return stopped the first video")
            // Away for good, the second takes the player once you've stayed away.
            let left = Date()
            manager.select(other)
            try await wait("the second takes the player") { player.holds(second) && !player.debugCardHidden }
            #expect(Date().timeIntervalSince(left) >= MiniPlayer.stayDelay - 0.02)
            #expect(!player.holds(first) && player.card !== old)
            // The first's video stops and its card goes: one player, one video playing.
            var paused = false
            for _ in 0..<100 where !paused {
                paused = (try? await session.webView.callAsyncJavaScript("return document.getElementById('v').paused", contentWorld: .page)) as? Bool ?? false
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(paused, "the first video is paused")
            try await wait("the first card goes") { old.window == nil }
            #expect(!first.isInMiniPlayer && NSApp.windows.filter { $0 is MiniPlayerPanel && $0.isVisible }.count == 1)
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theRowOffersTheVideoWheneverThePlayerIsntShowingIt() async throws {
        for docked in [false, true] {
            try await withPlayer(docked: docked) { session, player, _ in
                let tab = session.tab, controller = session.controller, sidebar = controller.sidebar
                // Either the player shows the video, or its row can: never neither, never both.
                @MainActor func reachable(_ what: String) {
                    sidebar.layoutSubtreeIfNeeded()
                    let showing = player.holds(tab) && !player.isFolded && cardShows(player) && (!player.isDocked || sidebar.dockShows)
                    let offered = player.dockControl(for: tab) == .show
                    #expect(showing != offered, "\(docked) \(what): showing \(showing), Show Video \(offered)")
                }
                reachable("followed")
                player.card?.debugPress("minimize")
                try await wait("\(docked): Show Video is offered") { player.dockControl(for: tab) == .show }
                try await Task.sleep(for: .milliseconds(400))
                reachable("minimized")
                player.pressDockControl(for: tab)
                try await wait("\(docked): shown again") { player.holds(tab) && !player.isFolded && !player.debugCardHidden }
                reachable("shown again")
                // A window too short for the docked video.
                let frame = try #require(controller.window?.frame)
                controller.window?.setFrame(NSRect(x: frame.minX, y: frame.minY, width: frame.width, height: 380), display: true)
                controller.root.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(400))
                reachable("a short window")
                controller.window?.setFrame(frame, display: true)
                controller.root.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(400))
                reachable("tall again")
                // The sidebar hidden.
                controller.toggleBrowserSidebar(nil)
                controller.root.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(400))
                reachable("the sidebar hidden")
                controller.toggleBrowserSidebar(nil)
                controller.root.layoutSubtreeIfNeeded()
                try await Task.sleep(for: .milliseconds(400))
                reachable("the sidebar back")
            }
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theChoiceIsKept() async throws {
        let defaults = UserDefaults.standard
        let saved = defaults.object(forKey: "MiniPlayerDocked")
        defer { defaults.set(saved, forKey: "MiniPlayerDocked") }
        defaults.removeObject(forKey: "MiniPlayerDocked")
        // It starts floating.
        #expect(!MiniPlayer.docks)
        MiniPlayer.docks = true
        #expect(defaults.bool(forKey: "MiniPlayerDocked") && MiniPlayer.docks)
        // The next video goes straight into the sidebar, its panel never shown.
        try await withPlayer(docked: true) { session, player, other in
            let card = try #require(player.card)
            #expect(player.isDocked && card.isDocked && card.superview === session.controller.sidebar.playerDock)
            #expect(NSApp.windows.filter { $0 is MiniPlayerPanel && $0.isVisible }.isEmpty)
            // Back on its tab the page takes the video back; left again, it docks again.
            session.manager.select(session.tab)
            #expect(!player.isShowing && !player.isDocked && session.controller.sidebar.playerDock.card == nil)
            #expect(session.tab.webView?.isDescendant(of: session.controller.root) == true)
            try await Task.sleep(for: .milliseconds(800))
            session.manager.select(other)
            try await wait("the mini player takes the video again") { player.holds(session.tab) }
            #expect(player.isDocked && player.card?.isDocked == true && MiniPlayer.docks)
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func itFloatsWhileTheSidebarIsHiddenAndComesBack() async throws {
        try await withPlayer(docked: true) { session, player, _ in
            let controller = session.controller, sidebar = controller.sidebar, tab = session.tab
            let card = try #require(player.card)
            #expect(card.isDocked)
            // Hidden: the same card floats, and docked stays the choice.
            controller.toggleBrowserSidebar(nil)
            controller.root.layoutSubtreeIfNeeded()
            try await wait("the card floats") { !card.isDocked }
            #expect(!controller.root.chromeSidebarShown)
            #expect(player.card === card && player.holds(tab) && !player.isDocked && MiniPlayer.docks)
            #expect(card.window is MiniPlayerPanel && tab.webView?.isDescendant(of: card) == true)
            #expect(player.dockControl(for: tab) == nil)
            // Out over the page while hidden: still floating, and its row has no dock button.
            controller.root.holdReveal = true
            controller.root.reveal(true)
            controller.root.layoutSubtreeIfNeeded()
            player.place()
            #expect(controller.root.isSidebarFloatingVisible && !card.isDocked && !player.isDocked)
            #expect(row(for: tab, in: sidebar)?.dockControl == nil)
            controller.root.holdReveal = false
            controller.root.reveal(false)
            // Shown again: back above its row.
            controller.toggleBrowserSidebar(nil)
            controller.root.layoutSubtreeIfNeeded()
            try await wait("the card is back in the sidebar") { card.isDocked }
            #expect(controller.root.chromeSidebarShown && player.isDocked && player.card === card && player.holds(tab))
            sidebar.layoutSubtreeIfNeeded()
            #expect(sidebar.dockShows && row(for: tab, in: sidebar)?.dockControl == .undock)
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func itMovesAsideForTheSidebarOutOverThePage() async throws {
        try await withPlayer(docked: false) { session, player, _ in
            let controller = session.controller, root = controller.root
            let card = try #require(player.card)
            let window = try #require(root.window)
            controller.toggleBrowserSidebar(nil)
            root.layoutSubtreeIfNeeded()
            #expect(!root.chromeSidebarShown)
            // In the page's bottom left, where the sidebar comes out.
            MiniPlayer.place = .corner(.bottomLeft)
            player.place()
            let home = card.globalFrame
            controller.root.holdReveal = true
            defer { controller.root.holdReveal = false }
            root.reveal(true)
            root.layoutSubtreeIfNeeded()
            let sidebar = MiniPlayer.global(window.convertToScreen(root.convert(root.sidebarContainer.frame, to: nil)))
            try await wait("the card moves past the sidebar") { card.globalFrame.minX == sidebar.maxX + MiniPlayerLayout.margin }
            player.place()
            #expect(!card.globalFrame.intersects(sidebar) && card.globalFrame.minY == home.minY)
            #expect(MiniPlayer.place == .corner(.bottomLeft) && !player.isDocked)
            // The sidebar back: where it was.
            controller.root.holdReveal = false
            root.reveal(false)
            root.layoutSubtreeIfNeeded()
            try await wait("the card is back") { card.globalFrame == home }
            #expect(MiniPlayer.place == .corner(.bottomLeft))
            // Out of the sidebar's way already: it stays put.
            try await wait("the card comes to rest") { !card.isSettling }
            MiniPlayer.place = .corner(.bottomRight)
            player.place()
            let clear = card.globalFrame
            #expect(clear != home)
            controller.root.holdReveal = true
            root.reveal(true)
            root.layoutSubtreeIfNeeded()
            player.place()
            #expect(card.globalFrame == clear)
            controller.root.holdReveal = false
            root.reveal(false)
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func draggedOverTheSidebarOutOverThePageItStays() async throws {
        try await withPlayer(docked: false) { session, player, _ in
            let controller = session.controller, root = controller.root
            let card = try #require(player.card)
            let window = try #require(root.window)
            controller.toggleBrowserSidebar(nil)
            root.layoutSubtreeIfNeeded()
            MiniPlayer.place = .corner(.bottomLeft)
            player.place()
            root.holdReveal = true
            defer { root.holdReveal = false }
            root.reveal(true)
            root.layoutSubtreeIfNeeded()
            let sidebar = MiniPlayer.global(window.convertToScreen(root.convert(root.sidebarContainer.frame, to: nil)))
            try await wait("the card moves past the sidebar") { !card.globalFrame.intersects(sidebar) }
            // Put back over the sidebar while it's out: it stays there, and there after the sidebar goes.
            card.debugDrag(dx: sidebar.minX + 20 - card.globalFrame.minX, dy: 0)
            try await wait("the card comes to rest") { !card.isSettling }
            let put = card.globalFrame
            #expect(put.intersects(sidebar))
            player.place()
            #expect(card.globalFrame == put)
            root.holdReveal = false
            root.reveal(false)
            root.layoutSubtreeIfNeeded()
            player.place()
            #expect(card.globalFrame == put)
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func minimizeFoldsTheDockedVideoIntoItsRow() async throws {
        try await withPlayer(docked: true) { session, player, _ in
            let controller = session.controller, sidebar = controller.sidebar, tab = session.tab
            let card = try #require(player.card)
            let webView = try #require(tab.webView)
            sidebar.layoutSubtreeIfNeeded()
            #expect(card.isDocked && sidebar.dockShows)
            try await wait("the video plays in the card") { player.isPlaying(tab) }

            card.debugPress("minimize")
            sidebar.layoutSubtreeIfNeeded()
            // Still the player's, still in the window and playing; only out of sight.
            #expect(player.isFolded && player.isDocked && player.holds(tab) && player.card === card)
            #expect(!sidebar.dockShows && sidebar.playerDock.alphaValue == 0 && sidebar.playerDock.frame.height <= 1)
            #expect(webView.isDescendant(of: card) && webView.window === controller.window && tab.isInMiniPlayer)
            #expect(row(for: tab, in: sidebar)?.dockControl == .show)
            #expect(row(for: tab, in: sidebar)?.dockButton.toolTip == "Show Video")
            try await Task.sleep(for: .milliseconds(600))
            #expect(player.isPlaying(tab) && player.holds(tab))

            sidebar.onNowPlayingDock?(tab)
            sidebar.layoutSubtreeIfNeeded()
            #expect(!player.isFolded && sidebar.dockShows && sidebar.playerDock.alphaValue == 1)
            #expect(row(for: tab, in: sidebar)?.dockControl == .undock)

            // The row's × takes the video away with the row; it plays on in its tab, out of sight.
            controller.hideNowPlaying(tab)
            #expect(!player.isShowing && !player.isDocked && player.card == nil)
            #expect(tab.isInMiniPlayer && webView.window === controller.window)
            try await wait("the row and the dock go") { row(for: tab, in: sidebar) == nil && sidebar.playerDock.card == nil }
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aFoldedVideoStaysFoldedWithoutASidebar() async throws {
        try await withPlayer(docked: true) { session, player, _ in
            let controller = session.controller, sidebar = controller.sidebar, tab = session.tab
            let card = try #require(player.card)
            let webView = try #require(tab.webView)
            try await wait("the video plays in the card") { player.isPlaying(tab) }
            card.debugPress("minimize")
            #expect(player.isFolded && card.isDocked)
            // The pointer counts as on the card for hover previews only while it shows.
            player.debugPointerOnCard = true
            #expect(!player.isUnderPointer)

            // The sidebar hidden: it stays folded in the window, never floating, and plays on.
            controller.toggleBrowserSidebar(nil)
            controller.root.layoutSubtreeIfNeeded()
            player.place()
            try await Task.sleep(for: .milliseconds(700))
            #expect(!controller.root.chromeSidebarShown)
            #expect(player.isDocked && player.isFolded && card.isDocked && player.card === card && player.holds(tab))
            #expect(NSApp.windows.filter { $0 is MiniPlayerPanel && $0.isVisible }.isEmpty)
            #expect(webView.isDescendant(of: card) && webView.window === controller.window && !card.isHiddenOrHasHiddenAncestor)
            #expect(player.isPlaying(tab) && MiniPlayer.docks && !player.isUnderPointer)

            // Back: still folded into its row.
            controller.toggleBrowserSidebar(nil)
            controller.root.layoutSubtreeIfNeeded()
            player.place()
            sidebar.layoutSubtreeIfNeeded()
            #expect(player.isDocked && player.isFolded && card.isDocked && !sidebar.dockShows)
            try await wait("the row offers the video again") { row(for: tab, in: sidebar)?.dockControl == .show }
            sidebar.onNowPlayingDock?(tab)
            sidebar.layoutSubtreeIfNeeded()
            #expect(!player.isFolded && sidebar.dockShows && player.isUnderPointer)
            player.debugPointerOnCard = false
        }
    }

    // MARK: Before the page is in

    /// A video half off the top of its page: the card has the video's own shape from its first frame, the part in
    /// view where it lies in it, and nothing changes size as the page comes in and scrolls it into view.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aHalfScrolledVideoKeepsItsShapeThroughTheTake() async throws {
        for docked in [false, true] {
            try await autoplaying(Self.tallPlayer) { controller, manager, tab, other in
                let player = controller.miniPlayer
                let webView = try #require(tab.webView)
                MiniPlayer.docks = docked
                try await wait("its sound reaches the tab") { tab.isPlayingAudio }
                _ = try await webView.callAsyncJavaScript("scrollTo(0, 140); return true", contentWorld: .page)
                try await wait("the page reports its scroll") { PageVideos.shared.followed(in: webView, leavingPage: false)?.video.rect.minY ?? 0 < -100 }
                var part: CGRect?
                player.debugRevealed = { part = player.card?.debugStill?.part }
                defer { player.debugRevealed = nil }
                var frames: [NSRect] = [], sizes: [CGSize] = []
                let left = Date()
                manager.select(other)
                while Date().timeIntervalSince(left) < 1.3 {
                    if let card = player.card, !player.debugCardHidden { frames.append(card.globalFrame); sizes.append(card.bounds.size) }
                    try await Task.sleep(for: .milliseconds(8))
                }
                let first = try #require(frames.first, "\(docked): the card never showed"), size = try #require(sizes.first)
                // 16:9 from the start, never the strip in view.
                #expect(abs(size.width / size.height - 16.0 / 9) < 0.03, "\(docked): the card is \(size)")
                #expect(frames.allSatisfy { $0 == first } && sizes.allSatisfy { $0 == size }, "\(docked): the card changed: \(Set(frames.map(NSStringFromRect)))")
                // The still is the part in view, in its place: the lower three fifths.
                let shown = try #require(part, "\(docked): no still")
                #expect(abs(shown.minY - 140.0 / 360) < 0.03 && abs(shown.maxY - 1) < 0.01 && shown.minX == 0 && abs(shown.width - 1) < 0.01, "\(docked): the still shows \(shown)")
                #expect(player.holds(tab) && player.debugShowsLive && player.isDocked == docked)
            }
        }
    }

    /// The page scrolled just before you leave, before it has said so: the still is of the video where it is now.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aStillOfAPageScrolledSinceIsOfTheVideo() async throws {
        try await autoplaying(Self.tallPlayer) { controller, manager, tab, other in
            let player = controller.miniPlayer
            let webView = try #require(tab.webView)
            try await wait("its sound reaches the tab") { tab.isPlayingAudio }
            try await Task.sleep(for: .milliseconds(300))
            var still: (part: CGRect, low: (red: CGFloat, green: CGFloat, blue: CGFloat))?
            player.debugRevealed = {
                guard let shown = player.card?.debugStill else { return }
                let rep = NSBitmapImageRep(cgImage: shown.image)
                let color = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh - 3)?.usingColorSpace(.deviceRGB)
                still = (shown.part, (color?.redComponent ?? 1, color?.greenComponent ?? 1, color?.blueComponent ?? 1))
            }
            defer { player.debugRevealed = nil }
            _ = try await webView.callAsyncJavaScript("scrollTo(0, 100); return true", contentWorld: .page)
            // What the page last said is from before the scroll.
            let stale = PageVideos.shared.followed(in: webView, leavingPage: false)?.video.rect.minY == 0
            manager.select(other)
            try await wait("the card shows") { player.holds(tab) && !player.debugCardHidden }
            guard stale else { print("MiniPlayerDockTests: the page had already reported its scroll"); return }
            let shown = try #require(still, "no still")
            // The part still in view, and the video to its last row: never the page under it.
            #expect(abs(shown.part.minY - 100.0 / 360) < 0.03, "the still shows \(shown.part)")
            #expect(min(shown.low.red, shown.low.green, shown.low.blue) < 0.9, "the still's last row is the page: \(shown.low)")
        }
    }

    /// Paused a moment before the switch, before the page has said so: no card stays.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aVideoPausedJustBeforeTheSwitchLeavesNoCard() async throws {
        for docked in [false, true] {
            try await autoplaying { controller, manager, tab, other in
                let player = controller.miniPlayer
                let webView = try #require(tab.webView)
                MiniPlayer.docks = docked
                try await wait("its sound reaches the tab") { tab.isPlayingAudio }
                var taken = 0
                player.debugTaken = { taken += 1 }
                defer { player.debugTaken = nil }
                _ = try await webView.callAsyncJavaScript("document.getElementById('v').pause(); return true", contentWorld: .page)
                let stale = PageVideos.shared.followed(in: webView, leavingPage: false) != nil
                manager.select(other)
                try await Task.sleep(for: .milliseconds(700))
                if !stale { print("MiniPlayerDockTests: the page had already reported its pause") }
                #expect(!player.isShowing && player.card == nil && taken == 0, "\(docked): a card stayed for a paused video")
                #expect(NSApp.windows.filter { $0 is MiniPlayerPanel && $0.isVisible }.isEmpty && !controller.sidebar.playerDock.isWanted, "\(docked)")
            }
        }
    }

    /// The page goes somewhere else before the card has taken it: the card goes, never stuck on its still.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aPageGoneBeforeTheTakeTakesItsCardAway() async throws {
        try await autoplaying { controller, manager, tab, other in
            let player = controller.miniPlayer
            let webView = try #require(tab.webView)
            try await wait("its sound reaches the tab") { tab.isPlayingAudio }
            var taken = 0
            player.debugTaken = { taken += 1 }
            defer { player.debugTaken = nil }
            manager.select(other)
            try await wait("the card shows", seconds: 0.25) { player.holds(tab) && !player.debugCardHidden }
            let card = try #require(player.card)
            webView.load(URLRequest(url: URL(string: "about:blank")!))
            try await wait("the card goes", seconds: 1) { !player.isShowing && card.window == nil }
            #expect(player.card == nil && taken == 0)
            #expect(NSApp.windows.filter { $0 is MiniPlayerPanel && $0.isVisible }.isEmpty)
        }
    }

    /// Pause pressed on the card in its first moments: its page comes in at once, and the card shows the pause. Its
    /// close stops the video and goes, as ever.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aPressBeforeThePageIsInBringsItIn() async throws {
        try await beforeLeaving(docked: false) { session, player, other in
            let tab = session.tab, manager = session.manager
            var taken = 0
            player.debugTaken = { taken += 1 }
            defer { player.debugTaken = nil }
            manager.select(other)
            try await wait("the card shows", seconds: 0.25) { player.holds(tab) && !player.debugCardHidden }
            let card = try #require(player.card)
            try #require(!player.isLive, "its page was in already")
            card.debugPress("play")
            #expect(player.isLive && taken == 1, "the press didn't bring the page in")
            try await wait("the card shows the pause") { !card.isPlaying && !player.isPlaying(tab) }
            let paused = (try? await session.webView.callAsyncJavaScript("return document.getElementById('v').paused", contentWorld: .page)) as? Bool
            #expect(paused == true && player.holds(tab) && player.card === card)
            // Close in the first moments: the video stops, the card goes, and the page was never taken.
            manager.select(tab)
            _ = try await session.webView.callAsyncJavaScript("document.getElementById('v').play(); return true", contentWorld: .page)
            try await wait("the page says it plays") { PageVideos.shared.frames(in: session.webView).first(where: \.isMain)?.videos.first?.isPlaying == true }
            try await Task.sleep(for: .milliseconds(300))
            manager.select(other)
            try await wait("the card shows again", seconds: 0.25) { player.holds(tab) && !player.debugCardHidden }
            try #require(!player.isLive)
            player.card?.debugPress("close")
            #expect(!player.isShowing && taken == 1)
            try await Task.sleep(for: .milliseconds(400))
            let stopped = (try? await session.webView.callAsyncJavaScript("return document.getElementById('v').paused", contentWorld: .page)) as? Bool
            #expect(stopped == true && taken == 1)
        }
    }

    /// No still in time: the dark card with the site's name shows, a still that comes late is left out, and the dark
    /// card fades from over the video rather than cutting to it.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theDarkCardFadesToTheVideoAndALateStillIsLeftOut() async throws {
        MiniPlayer.debugStillDelay = 0.16
        defer { MiniPlayer.debugStillDelay = 0 }
        try await autoplaying { controller, manager, tab, other in
            let player = controller.miniPlayer
            try await wait("its sound reaches the tab") { tab.isPlayingAudio }
            let left = Date()
            manager.select(other)
            try await wait("the card shows", seconds: 0.25) { player.holds(tab) && !player.debugCardHidden }
            let card = try #require(player.card)
            #expect(card.debugStill == nil && card.debugPlaceholderShows)
            // The still comes now, late: the dark card stays as it is.
            while Date().timeIntervalSince(left) < 0.27 { try await Task.sleep(for: .milliseconds(8)) }
            #expect(card.debugStill == nil && (card.debugPlaceholderShows || player.debugShowsLive))
            try await wait("its page shows", seconds: 2) { player.debugShowsLive }
            try await wait("the dark card is gone") { !card.debugPlaceholderShows }
            #expect(card.debugStill == nil)
        }
        // The card's own part: the dark card is still there the moment the picture comes, and goes in its fade.
        let window = NSWindow(contentRect: NSRect(x: -6000, y: 200, width: 380, height: 240), styleMask: [.borderless], backing: .buffered, defer: false)
        defer { window.close() }
        window.isReleasedWhenClosed = false
        let card = MiniPlayerView(frame: NSRect(x: 30, y: 30, width: 320, height: 180))
        window.contentView?.addSubview(card)
        card.showsPicture = false
        #expect(card.debugPlaceholderShows)
        card.fadesToPicture = true
        card.showsPicture = true
        card.fadesToPicture = false
        #expect(card.debugPlaceholderShows, "the dark card cut to the picture")
        try await wait("the dark card fades away") { !card.debugPlaceholderShows }
    }

    /// A still WebKit hands back after its card has gone (you came back, closed the card, closed the tab) is left
    /// alone, never used on a card that's gone or the next one.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aStillForACardThatsGoneIsLeftAlone() async throws {
        MiniPlayer.debugStillDelay = 0.05
        defer { MiniPlayer.debugStillDelay = 0 }
        try await autoplaying { controller, manager, tab, other in
            let player = controller.miniPlayer
            try await wait("its sound reaches the tab") { tab.isPlayingAudio }
            var inFlight = 0
            for round in 0..<50 {
                let asked = player.debugStillsAsked, used = player.debugStillsUsed, dropped = player.debugStillsDropped
                manager.select(other)
                try await wait("a still is asked for (\(round))", seconds: 2) { player.debugStillsAsked > asked || !player.holds(tab) }
                guard player.debugStillsAsked > asked else {
                    // A card can go live without a still. Start the next switch on the video tab.
                    manager.select(tab)
                    continue
                }
                inFlight += 1
                // Gone while WebKit is still making it.
                if round.isMultiple(of: 2) { manager.select(tab) } else { player.close(); manager.select(tab) }
                #expect(player.card == nil)
                try await wait("the still comes (\(round))", seconds: 2) { player.debugStillsUsed + player.debugStillsDropped > used + dropped }
                #expect(player.debugStillsUsed == used && player.debugStillsDropped == dropped + 1, "a still was used on a card that had gone")
                // Closing the card paused it. Wait for playback before trusting a cached report.
                _ = try await tab.webView?.callAsyncJavaScript("await document.getElementById('v').play(); return true", contentWorld: .page)
                try await wait("the video plays again (\(round))") {
                    tab.webView.flatMap { PageVideos.shared.frames(in: $0).first(where: \.isMain)?.videos.first }?.isPlaying == true
                }
            }
            #expect(inFlight >= 25, "too few stills were in flight: \(inFlight)")
            // Its tab closed while the still is being made.
            let asked = player.debugStillsAsked, dropped = player.debugStillsDropped
            manager.select(other)
            try await wait("a still is asked for", seconds: 2) { player.debugStillsAsked > asked || !player.holds(tab) }
            manager.close(tab)
            try await wait("the still comes", seconds: 2) { player.debugStillsDropped > dropped || player.debugStillsAsked == asked }
            #expect(player.card == nil || !player.holds(tab))
        }
    }

    /// WebKit gives a closing page's pending stills back at once, with no picture, from inside its own work: the
    /// player looks at it a turn later, and only for the card up then.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aStillGivenBackAtOnceWithNoPictureIsHarmless() async throws {
        try await autoplaying { controller, manager, tab, other in
            let player = controller.miniPlayer
            try await wait("its sound reaches the tab") { tab.isPlayingAudio }
            manager.select(other)
            try await wait("the card shows", seconds: 2) { player.holds(tab) && !player.debugCardHidden }
            let card = try #require(player.card)
            let still = card.debugStill?.image
            let handler = player.debugStillHandler()
            let used = player.debugStillsUsed, dropped = player.debugStillsDropped
            // Called from inside, as WebKit does: nothing is touched then.
            handler(nil, nil)
            #expect(player.debugStillsUsed == used && player.debugStillsDropped == dropped)
            try await wait("it's looked at a turn later") { player.debugStillsUsed == used + 1 }
            #expect(player.card === card && card.debugStill?.image === still)
            // The card gone, then the page closing: given back after, at once, it's left alone.
            let late = player.debugStillHandler()
            player.close()
            late(nil, nil)
            manager.close(tab)
            late(nil, nil)
            try await wait("both are left alone") { player.debugStillsDropped == dropped + 2 }
            #expect(player.debugStillsUsed == used + 1 && player.card == nil)
        }
    }

    /// A sidebar at the edge of having room: a video neither goes back and forth as the window is nudged, nor
    /// with rows of other tabs' sound coming and going.
    @Test func aSidebarAtItsEdgeKeepsToOnePlace() throws {
        #expect(MiniPlayerLayout.dockFits(spare: 0, fitted: nil) && !MiniPlayerLayout.dockFits(spare: -1, fitted: nil))
        #expect(MiniPlayerLayout.dockFits(spare: 0, fitted: true) && !MiniPlayerLayout.dockFits(spare: -1, fitted: true))
        #expect(!MiniPlayerLayout.dockFits(spare: MiniPlayerLayout.dockSlack - 1, fitted: false) && MiniPlayerLayout.dockFits(spare: MiniPlayerLayout.dockSlack, fitted: false))
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tabs = ["Notes", "A video", "Music", "A call"].map { manager.newTab(url: URL(string: "about:blank"), spaceID: space, title: $0) }
        manager.select(tabs[0])
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
        defer { controller.window?.close() }
        let sidebar = controller.sidebar
        func fits(_ height: CGFloat) -> Bool {
            controller.root.frame = NSRect(x: 0, y: 0, width: 1100, height: height)
            controller.root.layoutSubtreeIfNeeded()
            sidebar.layoutSubtreeIfNeeded()
            return sidebar.dockFits
        }
        sidebar.setNowPlaying([(tab: tabs[1], paused: false)])
        try #require(fits(760))
        // Shorter by two points at a time until it no longer fits.
        var edge: CGFloat = 760
        while edge > 300, fits(edge) { edge -= 2 }
        try #require(edge > 300 && !sidebar.dockFits)
        // Nudged around the edge: it stays without room, changing place at most once.
        var changes = 0, last = sidebar.dockFits
        for nudge in [2, 0, 4, -2, 6, 0, 10, 2, 16, 0] as [CGFloat] {
            let now = fits(edge + nudge)
            if now != last { changes += 1; last = now }
        }
        #expect(changes <= 1 && !last, "it changed place \(changes) times")
        // Clear room: it fits, and goes on fitting down to the edge.
        #expect(fits(edge + MiniPlayerLayout.dockSlack + 4))
        #expect(fits(edge + 2) && !fits(edge))
        // Other tabs' rows coming and going don't decide it.
        _ = fits(edge + MiniPlayerLayout.dockSlack + 4)
        sidebar.setNowPlaying(tabs.dropFirst().map { (tab: $0, paused: false) })
        #expect(fits(edge + MiniPlayerLayout.dockSlack + 4) && fits(edge + 2))
        sidebar.setNowPlaying([])
        #expect(fits(edge + 2) && !fits(edge))
    }

    // MARK: Settings

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theSettingIsTheSameChoiceAsTheDockButton() async throws {
        try await withPlayer(docked: false) { session, player, _ in
            let settings = SettingsView(pane: .tabs)
            settings.layoutSubtreeIfNeeded()
            let place = settings.debugMiniPlayerPlace
            #expect(place.selectedIndex == 0 && place.options.map(\.title) == ["Floating", "In the Sidebar"])
            // In the Sidebar here: the video in the player moves there at once.
            place.selectedIndex = 1
            place.onSelect?(1)
            try await wait("docked from Settings") { player.card?.isDocked == true }
            #expect(MiniPlayer.docks)
            // Floated from the card: Settings says so.
            player.card?.debugPress("dock")
            try await wait("floating from the card") { player.card?.isDocked == false && player.card?.isSettling == false }
            #expect(!MiniPlayer.docks && place.selectedIndex == 0)
            // Docked from its row: the same.
            session.controller.sidebar.onNowPlayingDock?(session.tab)
            try await wait("docked from the row") { player.card?.isDocked == true }
            #expect(place.selectedIndex == 1)
            // Floating here: it floats.
            place.selectedIndex = 0
            place.onSelect?(0)
            try await wait("floating from Settings") { player.card?.isDocked == false }
        }
    }

    // MARK: Leaving the tab the first time

    /// A page whose player you press play on while it's small, which the page then lays out at full size with no
    /// event a video sends: what the page last said is behind it as you leave.
    private static let growingPlayer = """
    <!doctype html><title>Grows - Tube</title><style>body{margin:0} #box{width:300px;height:170px}
    video{display:block;width:100%;height:100%;object-fit:cover}</style>
    <div id='box'><video id='v' playsinline></video></div>
    <script>
    const c = document.createElement('canvas'); c.width = 640; c.height = 360;
    const g = c.getContext('2d'); let f = 0;
    setInterval(() => { g.fillStyle = `hsl(${f++ % 360},60%,50%)`; g.fillRect(0, 0, 640, 360); }, 33);
    \(SilentSound.script)
    const v = document.getElementById('v');
    v.addEventListener('pointerdown', () => {
      if (location.search.includes('nav')) history.pushState({}, '', '/watch?v=2');
      v.srcObject = voiced(c.captureStream(30)); v.play();
      setTimeout(() => { document.getElementById('box').style.cssText = 'width:640px;height:360px'; }, 400);
    });
    </script>
    """

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theFirstLeaveTakesAVideoYouStarted() async throws {
        let defaults = UserDefaults.standard
        let keys = ["MiniPlayerDocked", "MiniPlayerPlace", "MiniPlayerSize", "MiniPlayerScreen"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let follows = PictureInPicture.followsTabs
        defer {
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
            PictureInPicture.followsTabs = follows
        }
        PictureInPicture.followsTabs = true
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let html = Self.growingPlayer
        let server = try LocalPageServer { _, _ in .html(html) }
        let address = try await server.start()
        defer { server.stop() }
        for (docked, navigates) in [(false, false), (true, false), (false, true), (true, true)] {
            let name = "\(docked ? "docked" : "floating")\(navigates ? " after an in-page navigation" : "")"
            keys.forEach(defaults.removeObject)
            MiniPlayer.docks = docked
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            let tab = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: true)
            let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
            controller.window?.orderBack(nil)
            try await Session.waitUntilLoaded(tab)
            tab.load(address.appendingPathComponent(navigates ? "watch?nav=1" : "watch"))
            try await Session.waitUntilLoaded(tab)
            try await Task.sleep(for: .milliseconds(400))
            let webView = try #require(tab.webView)
            let window = try #require(controller.window)
            // A real press on the video, as the pointer makes it.
            let inView = NSPoint(x: 150, y: webView.isFlipped ? 85 : webView.bounds.height - 85)
            let point = webView.convert(inView, to: nil)
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                     windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
                if type == .leftMouseDown { webView.mouseDown(with: event) } else { webView.mouseUp(with: event) }
            }
            try await wait("\(name): it plays, started by you") {
                PageVideos.shared.frames(in: webView).first(where: \.isMain)?.videos.first.map { $0.isPlaying && $0.isStartedByUser } == true
            }
            print("MiniPlayerDockTests first leave \(name): pressed at \(point), said \(String(describing: PageVideos.shared.frames(in: webView).first(where: \.isMain)?.videos.first))")
            // Laid out at full size since: what the page said is behind.
            try await Task.sleep(for: .milliseconds(700))
            let said = PageVideos.shared.frames(in: webView).first(where: \.isMain)?.videos.first
            print("MiniPlayerDockTests first leave \(name): last said \(String(describing: said?.rect))")
            // What the page last said, taken as it is, wouldn't take it: the player was small then.
            #expect(said?.rect.width == 300 && PageVideos.shared.followed(in: webView, leavingPage: false) == nil, "\(name): \(String(describing: said))")
            let other = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: false)
            manager.select(other)
            try await wait("\(name): the first leave takes the video") { controller.miniPlayer.holds(tab) }
            #expect(controller.miniPlayer.holds(tab), "\(name)")
            if docked { try await wait("\(name): docked") { controller.miniPlayer.card?.isDocked == true } }
            controller.miniPlayer.close()
            controller.window?.close()
            manager.invalidate()
        }
    }

    /// A player at its full size from the start, which you press play on.
    private static let fullPlayer = """
    <!doctype html><title>Full - Tube</title><style>body{margin:0} video{display:block;width:640px;height:360px;object-fit:cover}</style>
    <video id='v' playsinline></video>
    <script>
    const c = document.createElement('canvas'); c.width = 640; c.height = 360;
    const g = c.getContext('2d'); let f = 0;
    setInterval(() => { g.fillStyle = `hsl(${f++ % 360},60%,50%)`; g.fillRect(0, 0, 640, 360); }, 33);
    const v = document.getElementById('v');
    \(SilentSound.script)
    v.addEventListener('pointerdown', () => { v.srcObject = voiced(c.captureStream(30)); v.play(); });
    </script>
    """

    /// A window on `html`, its video pressed with a real click; the choices are put back after.
    private func pressedPlayer(_ html: String, docked: Bool, _ body: (BrowserWindowController, TabManager, Tab, WKWebView) async throws -> Void) async throws {
        let defaults = UserDefaults.standard
        let keys = ["MiniPlayerDocked", "MiniPlayerPlace", "MiniPlayerSize", "MiniPlayerScreen"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let follows = PictureInPicture.followsTabs
        defer {
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
            PictureInPicture.followsTabs = follows
            MiniPlayer.debugSecondLookDelay = 0
        }
        keys.forEach(defaults.removeObject)
        PictureInPicture.followsTabs = true
        MiniPlayer.docks = docked
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let server = try LocalPageServer { _, _ in .html(html) }
        let address = try await server.start()
        defer { server.stop() }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: true)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
        defer { controller.miniPlayer.close(); controller.window?.close() }
        controller.window?.orderBack(nil)
        try await Session.waitUntilLoaded(tab)
        tab.load(address.appendingPathComponent("watch"))
        try await Session.waitUntilLoaded(tab)
        try await Task.sleep(for: .milliseconds(400))
        let webView = try #require(tab.webView)
        let window = try #require(controller.window)
        let point = webView.convert(NSPoint(x: 150, y: webView.isFlipped ? 85 : webView.bounds.height - 85), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
            if type == .leftMouseDown { webView.mouseDown(with: event) } else { webView.mouseUp(with: event) }
        }
        try await body(controller, manager, tab, webView)
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() }, arguments: [false, true])
    func leavingRightAfterPressingPlayTakesTheVideo(beforeFirstReport: Bool) async throws {
        for docked in [false, true] {
            try await pressedPlayer(Self.fullPlayer, docked: docked) { controller, manager, tab, webView in
                // Switch in the same turn as Play, before even a paused-player report is available.
                if beforeFirstReport {
                    PageVideos.shared.forget(webView)
                    #expect(PageVideos.shared.frames(in: webView).isEmpty)
                }
                let other = manager.newTab(url: URL(string: "about:blank")!, spaceID: Library.shared.spaces[0].id, select: false)
                manager.select(other)
                if beforeFirstReport && docked {
                    // The first look must not release the page parked by the second one.
                    manager.select(tab)
                    manager.select(other)
                }
                try await wait("\(docked): the video follows") { controller.miniPlayer.holds(tab) }
                if docked { try await wait("docked") { controller.miniPlayer.card?.isDocked == true } }
            }
        }
    }

    @Test func clearingImmediatelyAfterSwitchingStillAsksTheDraft() async throws {
        let draft = """
        <!doctype html><p>Draft</p>
        <script>addEventListener('beforeunload', e => { e.preventDefault(); e.returnValue = ''; });</script>
        """
        try await pressedPlayer(draft, docked: false) { controller, manager, tab, webView in
            PageVideos.shared.forget(webView)
            let other = manager.newTab(url: URL(string: "about:blank")!, spaceID: tab.spaceID, select: false)
            manager.select(other)
            try #require(tab.isCheckingForVideo)
            controller.listClearTabs()
            defer { if PageDialogSheet.isUp(on: webView) { PageDialogSheet.debugCancel() } }
            try await wait("Clear asks the draft") { PageDialogSheet.isUp(on: webView) && manager.selectedTab === tab }
            PageDialogSheet.debugCancel()
            try await wait("Stay keeps the draft") { !PageDialogSheet.isUp(on: webView) }
            #expect(!tab.isClosed && !other.isClosed)
        }
    }

    @Test func leavingAfterClickingAnOrdinaryPageDoesNotPollIt() async throws {
        try await pressedPlayer("<!doctype html><p>Plain page</p>", docked: false) { controller, manager, tab, webView in
            _ = try await webView.callAsyncJavaScript("""
                const report = window.__zigzagVideos.report;
                window.probes = 0;
                window.__zigzagVideos.report = (...args) => { window.probes++; return report(...args); };
                return true;
                """, arguments: [:], in: nil, contentWorld: .defaultClient)
            PageVideos.shared.forget(webView)
            let other = manager.newTab(url: URL(string: "about:blank")!, spaceID: Library.shared.spaces[0].id, select: false)
            manager.select(other)
            #expect(tab.isKeptForSound)
            #expect(manager.tabsToClear(in: tab.spaceID).tabs.contains { $0 === tab })
            try await wait("the empty page is released") { !tab.isKeptForSound }
            let probes: Any? = try await webView.callAsyncJavaScript("return window.probes", arguments: [:], in: nil, contentWorld: .defaultClient)
            let count = try #require(probes as? Int)
            #expect(count == 1)
            #expect(PageVideos.shared.reportedAt(in: webView) == nil)
            #expect(!controller.miniPlayer.holds(tab))
        }
    }

    // MARK: Leaving, however the video started

    private static let canvasStream = """
    const c = document.createElement('canvas'); c.width = 640; c.height = 360;
    const g = c.getContext('2d'); let f = 0;
    setInterval(() => { g.fillStyle = `hsl(${f++ % 360},60%,50%)`; g.fillRect(0, 0, 640, 360); }, 33);
    \(SilentSound.script)
    """
    private static let playerStyle = "<style>body{margin:0} video,#thumb{display:block;width:640px;height:360px;object-fit:cover}</style>"

    /// A watch page whose video plays by itself with its sound on, as one opened from a link does.
    private static let autoplayingPlayer = """
    <!doctype html><title>Plays - Tube</title>\(playerStyle)<video id='v' playsinline></video>
    <script>\(canvasStream)
    const v = document.getElementById('v'); v.srcObject = voiced(c.captureStream(30)); v.play();
    </script>
    """

    /// The same, its player a web component with the video in a tree of its own.
    private static let componentPlayer = """
    <!doctype html><title>Plays - Tube</title><style>body{margin:0}</style><x-player id='player'></x-player>
    <script>\(canvasStream)
    const root = document.getElementById('player').attachShadow({ mode: 'open' });
    root.innerHTML = "<video playsinline style='display:block;width:640px;height:360px;object-fit:cover'></video>";
    const v = root.firstChild; v.srcObject = voiced(c.captureStream(30)); v.play();
    </script>
    """

    /// A home page whose thumbnail, a link, puts the player in its place at another address of the page's own.
    private static let thumbnailPage = """
    <!doctype html><title>Home - Tube</title>\(playerStyle)<a id='thumb' href='/watch?v=1' style='background:#345'></a>
    <script>\(canvasStream)
    const thumb = document.getElementById('thumb');
    thumb.addEventListener('click', (e) => {
      e.preventDefault(); history.pushState({}, '', '/watch?v=1');
      const v = document.createElement('video'); v.playsInline = true; thumb.replaceWith(v);
      v.srcObject = voiced(c.captureStream(30)); v.play();
    });
    </script>
    """

    /// Thirty seconds of one color, with a sound track of silence.
    private static let shortClip = "AAAAIGZ0eXBpc29tAAACAGlzb21pc28yYXZjMW1wNDEAAAovbW9vdgAAAGxtdmhkAAAAAAAAAAAAAAAAAAAfQAADqYAAAQAAAQAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAwAAAv10cmFrAAAAXHRraGQAAAADAAAAAAAAAAAAAAABAAAAAAADqYAAAAAAAAAAAAAAAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAIAAAABIAAAAAAAkZWR0cwAAABxlbHN0AAAAAAAAAAEAA6mAAAAAAAABAAAAAAJ1bWRpYQAAACBtZGhkAAAAAAAAAAAAAAAAAABAAAAHgABVxAAAAAAALWhkbHIAAAAAAAAAAHZpZGUAAAAAAAAAAAAAAABWaWRlb0hhbmRsZXIAAAACIG1pbmYAAAAUdm1oZAAAAAEAAAAAAAAAAAAAACRkaW5mAAAAHGRyZWYAAAAAAAAAAQAAAAx1cmwgAAAAAQAAAeBzdGJsAAAAvHN0c2QAAAAAAAAAAQAAAKxhdmMxAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAIAASABIAAAASAAAAAAAAAABFExhdmM2My4xLjEwMiBsaWJ4MjY0AAAAAAAAAAAAAAAAGP//AAAAMmF2Y0MBQsAL/+EAGWdCwAumEQgv5cBEAAADAAQAAAMACDxQqEYBAAZoyEIPLIAAAAAQcGFzcAAAAAEAAAABAAAAFGJ0cnQAAAAAAAABCwAAAAAAAAAYc3R0cwAAAAAAAAABAAAAHgAAQAAAAAAUc3RzcwAAAAAAAAABAAAAAQAAAChzdHNjAAAAAAAAAAIAAAABAAAAFAAAAAEAAAACAAAAAQAAAAEAAACMc3RzegAAAAAAAAAAAAAAHgAAAq0AAAALAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAACwAAAAsAAAALAAAACwAAADxzdGNvAAAAAAAAAAsAAAziAAAQZAAAEI8AABC2AAAQ4QAAEQwAABE3AAARYgAAEYkAABG0AAAR3wAABl10cmFrAAAAXHRraGQAAAADAAAAAAAAAAAAAAACAAAAAAADqYAAAAAAAAAAAAAAAAEBAAAAAAEAAAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAABAAAAAAAAAAAAAAAAAAAAkZWR0cwAAABxlbHN0AAAAAAAAAAEAA6mAAAAEAAABAAAAAAXVbWRpYQAAACBtZGhkAAAAAAAAAAAAAAAAAAAfQAADrYBVxAAAAAAALWhkbHIAAAAAAAAAAHNvdW4AAAAAAAAAAAAAAABTb3VuZEhhbmRsZXIAAAAFgG1pbmYAAAAQc21oZAAAAAAAAAAAAAAAJGRpbmYAAAAcZHJlZgAAAAAAAAABAAAADHVybCAAAAABAAAFRHN0YmwAAAB+c3RzZAAAAAAAAAABAAAAbm1wNGEAAAAAAAAAAQAAAAAAAAAAAAEAEAAAAAAfQAAAAAAANmVzZHMAAAAAA4CAgCUAAgAEgICAF0AVAAAAAAAfQAAAAP4FgICABRWIVuUABoCAgAECAAAAFGJ0cnQAAAAAAAAfQAAAAP4AAAAgc3R0cwAAAAAAAAACAAAA6wAABAAAAAABAAABgAAAAGRzdHNjAAAAAAAAAAcAAAABAAAAnQAAAAEAAAACAAAAAQAAAAEAAAADAAAACAAAAAEAAAAEAAAABwAAAAEAAAAFAAAACAAAAAEAAAAJAAAABwAAAAEAAAAKAAAACAAAAAEAAAPEc3RzegAAAAAAAAAAAAAA7AAAABMAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAABAAAAAQAAAAEAAAAQHN0Y28AAAAAAAAADAAACl8AABBgAAAQbwAAEJoAABDBAAAQ7AAAERcAABFCAAARbQAAEZQAABG/AAAR6gAAABpzZ3BkAQAAAHJvbGwAAAACAAAAAf//AAAAHHNiZ3AAAAAAcm9sbAAAAAEAAADsAAAAAQAAAGF1ZHRhAAAAWW1ldGEAAAAAAAAAIWhkbHIAAAAAAAAAAG1kaXJhcHBsAAAAAAAAAAAAAAAALGlsc3QAAAAkqXRvbwAAABxkYXRhAAAAAQAAAABMYXZmNjMuMS4xMDIAAAAIZnJlZQAAB7NtZGF03ABMYXZjNjMuMS4xMDIAAjBADgEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwAAAnIGBf//btxF6b3m2Ui3lizYINkj7u94MjY0IC0gY29yZSAxNjUgcjMyMjIgYjM1NjA1YSAtIEguMjY0L01QRUctNCBBVkMgY29kZWMgLSBDb3B5bGVmdCAyMDAzLTIwMjUgLSBodHRwOi8vd3d3LnZpZGVvbGFuLm9yZy94MjY0Lmh0bWwgLSBvcHRpb25zOiBjYWJhYz0wIHJlZj0xNiBkZWJsb2NrPTE6MDowIGFuYWx5c2U9MHgxOjB4MTMxIG1lPXVtaCBzdWJtZT0xMCBwc3k9MSBwc3lfcmQ9MS4wMDowLjAwIG1peGVkX3JlZj0xIG1lX3JhbmdlPTI0IGNocm9tYV9tZT0xIHRyZWxsaXM9MiA4eDhkY3Q9MCBjcW09MCBkZWFkem9uZT0yMSwxMSBmYXN0X3Bza2lwPTEgY2hyb21hX3FwX29mZnNldD0tMiB0aHJlYWRzPTIgbG9va2FoZWFkX3RocmVhZHM9MSBzbGljZWRfdGhyZWFkcz0wIG5yPTAgZGVjaW1hdGU9MSBpbnRlcmxhY2VkPTAgYmx1cmF5X2NvbXBhdD0wIGNvbnN0cmFpbmVkX2ludHJhPTAgYmZyYW1lcz0wIHdlaWdodHA9MCBrZXlpbnQ9MjUwIGtleWludF9taW49MSBzY2VuZWN1dD00MCBpbnRyYV9yZWZyZXNoPTAgcmNfbG9va2FoZWFkPTYwIHJjPWNyZiBtYnRyZWU9MSBjcmY9MjMuMCBxY29tcD0wLjYwIHFwbWluPTAgcXBtYXg9NjkgcXBzdGVwPTQgaXBfcmF0aW89MS40MCBhcT0xOjEuMDAAgAAAADNliIIC/iMUAAWE44AAnDRwABKHk5OTk5OTk666666666666666666666666666666668AAAAAHQZocBfwUwAAAAAdBmioBfwUwAAAAB0GaOwF/BTAAAAAHQZpJAF/BTAAAAAdBmllAX8FMAAAAB0GaaYBfwUwAAAAHQZp5wF/BTAAAAAdBmoiAF/BTAAAAB0GamJAX8FMAAAAHQZqooBfwUwAAAAdBmriwF/BTAAAAB0GayMAX8FMAAAAHQZrY0BfwUwAAAAdBmujgF/BTAAAAB0Ga+PAX8FMAAAAHQZsAC/gpgAAAAAdBmxAL+CmAAAAAB0GbIAv4KYAAAAAHQZswC/gpgAEYIAcAAAAHQZtAC/gpgAEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHAAAAB0GbUAv4KYABGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHAAAAB0GbYAv4KYABGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwAAAAdBm3AL+CmAARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcAAAAHQZuAC/gpgAEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHAAAAB0GbkAv4KYABGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwAAAAdBm6AL+CmAARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwAAAAdBm7AL+CmAARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcAAAAHQZvAC3gpgAEYIAcBGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHAAAAB0Gb0Ar4KYABGCAHARggBwEYIAcBGCAHARggBwEYIAcBGCAHARggBw=="
    /// A watch page playing that clip by itself.
    private static let shortPlayer = """
    <!doctype html><title>Short - Tube</title>\(playerStyle)<video id='v' playsinline></video>
    <script>
    const bytes = Uint8Array.from(atob('\(shortClip)'), (ch) => ch.charCodeAt(0));
    const v = document.getElementById('v'); v.src = URL.createObjectURL(new Blob([bytes], { type: 'video/mp4' })); v.play();
    </script>
    """

    private enum Start { case byItself, pressed }

    /// Loads `html` afresh `times` times, floating and docked in turn, leaves its tab `after` the page says its video
    /// plays, and expects the video in the player each time. `oldRule`: whether the rule before #711 took it.
    private func firstLeaves(_ name: String, _ html: String, start: Start, after: Duration = .milliseconds(300), times: Int = 20, oldRule: Bool,
                             _ check: (PageVideo) -> Bool = { _ in true }) async throws {
        let defaults = UserDefaults.standard
        let keys = ["MiniPlayerDocked", "MiniPlayerPlace", "MiniPlayerSize", "MiniPlayerScreen"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let follows = PictureInPicture.followsTabs
        defer {
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
            PictureInPicture.followsTabs = follows
        }
        keys.forEach(defaults.removeObject)
        PictureInPicture.followsTabs = true
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let server = try LocalPageServer { _, _ in .html(html) }
        let address = try await server.start()
        defer { server.stop() }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: true)
        let other = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: false)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
        defer { controller.miniPlayer.close(); controller.window?.close() }
        controller.window?.orderBack(nil)
        let player = controller.miniPlayer
        try await Session.waitUntilLoaded(tab)
        let window = try #require(controller.window)
        var visibleAfter: [Double] = [], shownAfter: [Double] = [], holds: [Double] = [], starts: [Double] = []
        defer { player.debugRevealed = nil }
        for round in 0..<times {
            let docked = round.isMultiple(of: 2)
            let what = "\(name) \(round) \(docked ? "docked" : "floating")"
            MiniPlayer.docks = docked
            tab.load(address.appendingPathComponent("page\(round)"))
            try await Session.waitUntilLoaded(tab)
            let webView = try #require(tab.webView)
            func said() -> PageVideo? { PageVideos.shared.frames(in: webView).first(where: \.isMain)?.videos.first }
            if start == .pressed {
                try await Task.sleep(for: .milliseconds(300))
                let point = webView.convert(NSPoint(x: 150, y: webView.isFlipped ? 85 : webView.bounds.height - 85), to: nil)
                for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                    guard let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                         windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1) else { continue }
                    if type == .leftMouseDown { webView.mouseDown(with: event) } else { webView.mouseUp(with: event) }
                }
            }
            try await wait("\(what): the page says it plays", seconds: 8) { said().map { $0.isPlaying && !$0.isMuted && check($0) } == true }
            try await Task.sleep(for: after)
            let video = try #require(said(), "\(what)")
            #expect(video.isWatched() == oldRule, "\(what): \(video)")
            let own = MainThreadTime()
            defer { own.stop() }
            var shown: TimeInterval?, ownAtShown = 0.0, still = false
            player.debugRevealed = { shown = CACurrentMediaTime(); ownAtShown = own.now; still = player.card?.debugStill != nil }
            let heard = tab.isPlayingAudio, looks = player.debugSecondLooks
            let watch = MainThreadWatch()
            watch.start()
            let left = CACurrentMediaTime(), ownAtLeft = own.now
            manager.select(other)
            let switched = CACurrentMediaTime() - left
            // The callback records the reveal request. Sample the presentation layer separately,
            // including on machines that can't run the canvas test with animations enabled.
            while CACurrentMediaTime() - left - switched < 1 {
                if shown != nil, player.holds(tab), (player.card?.layer?.presentation()?.opacity ?? 0) > 0 { break }
                try await Task.sleep(for: .milliseconds(8))
            }
            let visible = CACurrentMediaTime() - left - switched
            let held = await watch.stop()
            #expect(visible < 0.1, "\(what): first visible frame \(Int(visible * 1000)) ms after the switch")
            visibleAfter.append(visible)
            let took = shown.map { $0 - left } ?? 9
            let afterSwitch = max(0, took - switched)
            shownAfter.append(took)
            let how = "the tab \(heard ? "heard" : "not heard yet") as you left, \(player.debugSecondLooks > looks ? "the page asked again" : "shown at once"), \(still ? "a still" : "no still") in its first frame"
            holds.append(held)
            starts.append(player.debugStartCPU)
            // Wall time outside main-thread CPU includes asynchronous work and scheduling delays.
            let kept = shown.map { _ in took - (ownAtShown - ownAtLeft) } ?? 0
            let detail = "\(how); the switch took \(Int(switched * 1000)) ms, reveal took another \(Int(afterSwitch * 1000)) ms, the main thread was held \(Int(held * 1000)) ms at most, outside main-thread CPU time \(Int(kept * 1000)) ms"
            if took >= 0.1 { print("MiniPlayerDockTests first leave \(what): reveal requested after \(Int(took * 1000)) ms, \(detail)") }
            // The spec starts at switch completion. Keep the stricter end-to-end budget below.
            #expect(afterSwitch < 0.1, "\(what): \(detail)")
            // Keep the separate end-to-end limit for switches without long holds or waits.
            #expect(took < 0.1 || held - player.debugStartTime > 0.05 || kept > 0.05, "\(what): reveal requested after \(Int(took * 1000)) ms (\(detail), the player's own start \(Int(player.debugStartTime * 1000)) ms)")
            // The player's own start in the main thread's own time; its wall time only as a hang guard.
            #expect(player.debugStartCPU < 0.03, "\(what): the player held the switch \(Int(player.debugStartCPU * 1000)) ms of the main thread")
            #expect(player.debugStartTime < 0.25, "\(what): the player held the switch \(Int(player.debugStartTime * 1000)) ms")
            #expect(player.isDocked == docked && player.card?.isDocked == docked && cardShows(player), "\(what)")
            let card = try #require(player.card)
            #expect(card.debugFirstWindow === card.window, "\(what): the card went through another window")
            #expect(player.card?.debugStill != nil || player.debugShowsLive || player.card?.debugPlaceholderShows == true, "\(what): the card showed with nothing in it")
            #expect(player.holds(tab) && manager.selectedTab === other, "\(what)")
            // Its page goes into the card once you've stayed away.
            try await wait("\(what): its page is in the card", seconds: 2) { player.debugShowsLive }
            #expect(player.card.map { webView.isDescendant(of: $0) } == true, "\(what)")
            // Back on its tab, the video is in its page again.
            manager.select(tab)
            try await wait("\(what): back in its page") { !player.holds(tab) && !player.isShowing && inPageCard(webView) }
        }
        // A video you can hear makes the test host the Mac's Now Playing app while it plays.
        _ = try? await tab.webView?.callAsyncJavaScript("document.querySelectorAll('video').forEach((v) => v.pause()); return true", contentWorld: .page)
        let sorted = shownAfter.sorted()
        print("MiniPlayerDockTests first leave \(name): first visible frame after switch \(visibleAfter.sorted().map { Int($0 * 1000) }) ms, reveal requested from selection start after \(sorted.map { Int($0 * 1000) }) ms, median \(Int((sorted.isEmpty ? 0 : sorted[sorted.count / 2]) * 1000)) ms; the main thread held \(Int((holds.max() ?? 0) * 1000)) ms at most; starts \(starts.sorted().map { Int($0 * 1000) }) ms of CPU")
        // Over the rounds, with no excuse: the reveal typically requested within a tenth of a second, and the player's
        // start within a frame of the main thread's own time, floating and docked alike.
        if times >= 5 {
            #expect(sorted[sorted.count / 2] < 0.1, "\(name): reveal requested after \(Int(sorted[sorted.count / 2] * 1000)) ms, the median")
            let start = starts.sorted()[starts.count / 2]
            #expect(start < 1.0 / 60, "\(name): the player's start took \(Int(start * 1000)) ms of the main thread, the median")
        }
    }

    /// (a) A watch page opened from a link plays by itself; you leave a moment later.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aVideoThatStartedByItselfFollowsTheFirstTime() async throws {
        try await firstLeaves("by itself", Self.autoplayingPlayer, start: .byItself, oldRule: false) { !$0.isStartedByUser }
    }

    /// (b) The same, heard for more than ten seconds first.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aVideoHeardAWhileFollows() async throws {
        try await firstLeaves("heard a while", Self.autoplayingPlayer, start: .byItself, after: .seconds(MiniPlayerLayout.heardLong + 1), times: 1, oldRule: true) { !$0.isStartedByUser }
    }

    /// (c) A thumbnail pressed on a home page: the page puts its player there itself.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aVideoOpenedFromAThumbnailFollowsTheFirstTime() async throws {
        try await firstLeaves("thumbnail", Self.thumbnailPage, start: .pressed, oldRule: false) { !$0.isStartedByUser }
    }

    /// (d) Play pressed on a paused video.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aVideoYouPressedPlayOnFollowsTheFirstTime() async throws {
        try await firstLeaves("pressed", Self.fullPlayer, start: .pressed, oldRule: true) { $0.isStartedByUser }
    }

    /// (e) A thirty-second video playing by itself.
    @Test func aShortVideoFollowsTheFirstTime() async throws {
        try await firstLeaves("short", Self.shortPlayer, start: .byItself, oldRule: false) { !$0.isStartedByUser && $0.duration == 30 }
    }

    /// A window on the page that plays by itself, with another tab to leave for.
    /// The page that plays by itself, with a long page under its video to scroll.
    private static let tallPlayer = autoplayingPlayer + "<div style='height:3000px'></div>"

    private func autoplaying(_ html: String = MiniPlayerDockTests.autoplayingPlayer, _ body: (BrowserWindowController, TabManager, Tab, Tab) async throws -> Void) async throws {
        let defaults = UserDefaults.standard
        let keys = ["MiniPlayerDocked", "MiniPlayerPlace", "MiniPlayerSize", "MiniPlayerScreen"]
        let saved = keys.map { defaults.object(forKey: $0) }
        let follows = PictureInPicture.followsTabs
        defer {
            for (key, value) in zip(keys, saved) { defaults.set(value, forKey: key) }
            PictureInPicture.followsTabs = follows
        }
        keys.forEach(defaults.removeObject)
        PictureInPicture.followsTabs = true
        Tokens.Motion.debugReduceMotion = true
        defer { Tokens.Motion.debugReduceMotion = false }
        let server = try LocalPageServer { _, _ in .html(html) }
        let address = try await server.start()
        defer { server.stop() }
        let space = Library.shared.spaces[0].id
        let manager = TabManager(spaceID: space)
        defer { manager.invalidate() }
        let tab = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: true)
        let other = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: false)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 200, width: 1100, height: 760))
        defer { controller.miniPlayer.close(); controller.window?.close() }
        controller.window?.orderBack(nil)
        try await Session.waitUntilLoaded(tab)
        tab.load(address.appendingPathComponent("watch"))
        try await Session.waitUntilLoaded(tab)
        try await wait("the page says it plays", seconds: 8) {
            tab.webView.flatMap { PageVideos.shared.frames(in: $0).first(where: \.isMain)?.videos.first }.map { $0.isPlaying && !$0.isMuted } == true
        }
        try await body(controller, manager, tab, other)
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aMutedTabOrTheSettingOffKeepsItsVideo() async throws {
        try await autoplaying { controller, manager, tab, other in
            let player = controller.miniPlayer
            tab.setMuted(true)
            #expect(tab.isMuted)
            manager.select(other)
            try await Task.sleep(for: .milliseconds(1400))
            #expect(!player.isShowing)
            // Unmuted, it follows the next time.
            manager.select(tab)
            tab.setMuted(false)
            try await Task.sleep(for: .milliseconds(300))
            manager.select(other)
            try await wait("unmuted, it follows") { player.holds(tab) }
            manager.select(tab)
            try await wait("back in its page") { !player.isShowing }
            PictureInPicture.followsTabs = false
            manager.select(other)
            try await Task.sleep(for: .milliseconds(1400))
            #expect(!player.isShowing)
        }
    }

    /// A video in a web component: found as the tab is heard, it follows, and minimized its row has Show Video (#1057).
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aVideoInAWebComponentFollowsAndHasShowVideo() async throws {
        try await autoplaying(Self.componentPlayer) { controller, manager, tab, other in
            let player = controller.miniPlayer
            manager.select(other)
            try await wait("the video follows") { player.holds(tab) && player.debugShowsLive }
            player.minimize()
            try await wait("its row offers Show Video") { player.dockControl(for: tab) == .show }
            player.pressDockControl(for: tab)
            try await wait("the video is in the player") { player.holds(tab) }
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aPageAnsweringLateTakesNothing() async throws {
        try await pressedPlayer(Self.growingPlayer, docked: false) { controller, manager, tab, webView in
            try await wait("it plays, started by you") {
                PageVideos.shared.frames(in: webView).first(where: \.isMain)?.videos.first.map { $0.isPlaying && $0.isStartedByUser } == true
            }
            try await Task.sleep(for: .milliseconds(700))
            // The page answers well after a second: nothing turns up.
            MiniPlayer.debugSecondLookDelay = 1.2
            let other = manager.newTab(url: URL(string: "about:blank")!, spaceID: Library.shared.spaces[0].id, select: false)
            manager.select(other)
            try await Task.sleep(for: .milliseconds(2000))
            #expect(!controller.miniPlayer.holds(tab) && !controller.miniPlayer.isShowing)
            #expect(NSApp.windows.filter { $0 is MiniPlayerPanel && $0.isVisible }.isEmpty)
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func showVideoWorksWithTheSettingOff() async throws {
        let follows = PictureInPicture.followsTabs
        defer { PictureInPicture.followsTabs = follows }
        try await withPlayer(docked: false) { _, player, _ in
            let tab = try #require(player.tab)
            player.minimize()
            PictureInPicture.followsTabs = false
            try await wait("Show Video is offered") { player.dockControl(for: tab) == .show }
            player.pressDockControl(for: tab)
            try await wait("the video is in the player") { player.holds(tab) }
            #expect(!PictureInPicture.followsTabs)
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aClosedTabLeavesNoShowVideoBehind() async throws {
        try await withPlayer(docked: false) { session, player, _ in
            let tab = session.tab
            player.minimize()
            player.debugShowableChanged(tab)
            #expect(player.debugShowable.contains(tab.id))
            session.manager.close(tab)
            try await wait("its id goes") { !player.debugShowable.contains(tab.id) }
        }
    }

    /// A page whose video plays by itself, with the same page in a frame under it, whose video plays once `goOn()` is called.
    private static let twoFramePlayer = """
    <!doctype html><title>Plays - Tube</title>\(playerStyle)<video id='v' playsinline></video>
    <script>\(canvasStream)
    const v = document.getElementById('v');
    const start = () => { v.srcObject = voiced(c.captureStream(30)); v.play(); };
    if (window === top) {
      const next = document.createElement('iframe'); next.src = '/next';
      next.style.cssText = 'display:block;border:0;width:640px;height:360px'; document.body.append(next);
      window.goOn = () => { v.pause(); next.contentWindow.postMessage('start', '*'); };
      window.again = () => v.play();
      start();
    } else { addEventListener('message', start); }
    </script>
    """

    /// The page's own video stops in the card and one in a frame plays: the card goes on with that one, its time
    /// moving (#1057).
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aVideoInAnotherFrameTakesOverWithItsTimeMoving() async throws {
        try await autoplaying(Self.twoFramePlayer) { controller, manager, tab, other in
            let player = controller.miniPlayer
            let webView = try #require(tab.webView)
            manager.select(other)
            try await wait("the video follows") { player.holds(tab) && player.debugShowsLive }
            _ = try await webView.callAsyncJavaScript("goOn(); return true", arguments: [:], in: nil, contentWorld: .page)
            try await wait("the frame's video plays on, its time moving", seconds: 10) {
                player.holds(tab) && PageVideos.shared.frames(in: webView).contains { frame in
                    !frame.isMain && frame.videos.contains { $0.isPlaying && $0.time > 2 }
                }
            }

            // The page's own video plays again beside it. The card stays with the frame's, so the page has nothing to
            // tell four times a second any more: its time stands where it was as it began.
            _ = try await webView.callAsyncJavaScript("again(); return true", arguments: [:], in: nil, contentWorld: .page)
            try await wait("the page says its video plays") { mainFrames(in: webView).contains { $0.videos.contains(where: \.isPlaying) } }
            try await Task.sleep(for: .milliseconds(400))
            let began = mainFrames(in: webView).first?.videos.first?.time ?? 0
            try await Task.sleep(for: .milliseconds(1500))
            let now = mainFrames(in: webView).first?.videos.first?.time ?? 0
            #expect(player.holds(tab) && now - began < 0.6, "it still reports: \(began) to \(now)")
        }
    }

    /// The pages listed for a web view: one, unless one that's gone is still there.
    private func mainFrames(in webView: WKWebView) -> [PageVideos.Frame] {
        PageVideos.shared.frames(in: webView).filter(\.isMain)
    }

    /// The page's process ends while its video is in the card and the page loads again: the card lets go of the video
    /// that's gone, and only the new page's videos are listed (#1057).
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aPageThatStoppedLeavesNoVideoBehind() async throws {
        try await withPlayer(docked: false) { session, player, _ in
            let webView = session.webView
            let stopped = Set(mainFrames(in: webView).map(\.id))
            #expect(stopped.count == 1)
            webView.perform(NSSelectorFromString("_killWebContentProcessAndResetState"))
            try await wait("the page is loaded again", seconds: 15) {
                mainFrames(in: webView).contains { !stopped.contains($0.id) && !$0.videos.isEmpty }
            }
            let now = mainFrames(in: webView)
            #expect(now.count == 1 && stopped.isDisjoint(with: now.map(\.id)))
            try await wait("the card goes with the video it showed", seconds: 8) { !player.isShowing }
        }
    }

    /// The same, the page playing by itself as it loads again: the card goes on with the new page's video, its time
    /// moving, or went before that one played. It never stays with its time standing still (#1057).
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aPageThatPlaysAgainAfterItStoppedNeverStandsStill() async throws {
        try await autoplaying { controller, manager, tab, other in
            let player = controller.miniPlayer
            let webView = try #require(tab.webView)
            manager.select(other)
            try await wait("the video follows") { player.holds(tab) && player.debugShowsLive }
            let stopped = Set(mainFrames(in: webView).map(\.id))
            webView.perform(NSSelectorFromString("_killWebContentProcessAndResetState"))
            try await wait("the new page's video plays on in the card, or the card went", seconds: 15) {
                !player.isShowing || mainFrames(in: webView).contains { frame in
                    !stopped.contains(frame.id) && frame.videos.contains { $0.isPlaying && $0.time > 2 }
                }
            }
        }
    }

    // MARK: Before the docked card shows

    /// Docked straight in as you leave, held before it shows.
    private func hiddenDocked(_ body: (Session, MiniPlayer, MiniPlayerView) async throws -> Void) async throws {
        try await beforeLeaving(docked: true, reduceMotion: false) { session, player, other in
            player.debugRevealHeld = true
            defer { player.debugRevealHeld = false }
            session.manager.select(other)
            try await wait("docked") { player.card?.isDocked == true }
            let card = try #require(player.card)
            #expect(player.debugCardHidden && card.layer?.opacity == 0)
            try await body(session, player, card)
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aDockedCardNotYetShownTakesNoClicks() async throws {
        try await hiddenDocked { session, _, card in
            let sidebar = session.controller.sidebar
            session.controller.sidebar.layoutSubtreeIfNeeded()
            let middle = NSPoint(x: card.frame.midX, y: card.frame.midY)
            #expect(card.hitTest(middle) == nil)
            let inSidebar = sidebar.convert(middle, from: card.superview)
            let hit = sidebar.hitTest(sidebar.convert(inSidebar, to: sidebar.superview))
            #expect(hit?.isDescendant(of: sidebar.playerDock) != true, "\(String(describing: hit))")
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aDockedCardNotYetShownFadesInWhereItFloatsOrGoesUnseen() async throws {
        let docks = MiniPlayer.docks
        defer { MiniPlayer.docks = docks }
        for how in ["undock", "sidebar", "floating", "close"] {
            try await hiddenDocked { session, player, card in
                let controller = session.controller, tab = session.tab
                switch how {
                case "undock": controller.sidebar.onNowPlayingDock?(tab)
                case "sidebar": controller.toggleBrowserSidebar(nil); controller.root.layoutSubtreeIfNeeded(); player.place()
                case "floating": MiniPlayer.docks = false
                default: card.debugPress("close")
                }
                if how == "close" {
                    player.debugReveal()
                    // Going, it never shows at all.
                    #expect(card.layer?.opacity == 0, "\(how)")
                    return
                }
                try await wait("\(how): it floats") { !card.isDocked }
                // Still unseen until it has its picture; then fading in where it floats, never popping in at full.
                #expect(player.debugCardHidden && card.layer?.opacity == 0, "\(how)")
                player.debugReveal()
                #expect(!player.debugCardHidden && card.layer?.opacity == 1 && card.window is MiniPlayerPanel && card.window?.isVisible == true, "\(how)")
                #expect(card.layer?.animation(forKey: "presence.opacity") != nil, "\(how): no fade")
                if how == "sidebar" { controller.toggleBrowserSidebar(nil) }
            }
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aFoldedVideoStaysFoldedWhenFloatingIsChosenInAnotherWindow() async throws {
        let docks = MiniPlayer.docks
        defer { MiniPlayer.docks = docks }
        try await withPlayer(docked: true) { session, player, _ in
            let sidebar = session.controller.sidebar, tab = session.tab
            let card = try #require(player.card)
            card.debugPress("minimize")
            #expect(player.isFolded && player.isDocked)
            // Another window, and Floating chosen in Settings there.
            let space = Library.shared.spaces[0].id
            let manager = TabManager(spaceID: space)
            defer { manager.invalidate() }
            _ = manager.newTab(url: URL(string: "about:blank")!, spaceID: space, select: true)
            let elsewhere = BrowserWindowController(tabManager: manager, frame: NSRect(x: -6000, y: 1000, width: 900, height: 600))
            defer { elsewhere.window?.close() }
            let settings = SettingsView(pane: .tabs)
            settings.layoutSubtreeIfNeeded()
            settings.debugMiniPlayerPlace.onSelect?(0)
            try await Task.sleep(for: .milliseconds(500))
            player.place()
            // This window's folded video stays out of sight.
            #expect(player.isFolded && player.isDocked && card.isDocked)
            #expect(NSApp.windows.filter { $0 is MiniPlayerPanel && $0.isVisible }.isEmpty)
            // Shown again: it takes the choice and floats.
            sidebar.onNowPlayingDock?(tab)
            try await wait("it floats") { !card.isDocked && card.window is MiniPlayerPanel }
            #expect(!player.isFolded && !player.isDocked && player.holds(tab))
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aRowWhoseVideoIsntShownOffersShowVideo() async throws {
        try await withPlayer(docked: false) { session, player, _ in
            let sidebar = session.controller.sidebar, tab = session.tab
            // Put away: the video plays on in its tab, and its row (one you can hear has one) is the way back.
            player.minimize()
            #expect(!player.holds(tab))
            try await wait("Show Video is offered") { player.dockControl(for: tab) == .show }
            sidebar.setNowPlaying([(tab: tab, paused: false)], showable: [tab.id])
            sidebar.layoutSubtreeIfNeeded()
            let shown = try #require(row(for: tab, in: sidebar))
            #expect(shown.dockControl == .show && !shown.dockButton.isHidden && shown.dockButton.toolTip == "Show Video" && !shown.isCaption)
            sidebar.onNowPlayingDock?(tab)
            try await wait("the video is in the player again") { player.holds(tab) }
            #expect(player.dockControl(for: tab) == .dock)
        }
    }

    /// A real click, through the window, at a point in it; `count` 2 is the second click of a double-click.
    private func click(at point: NSPoint, in window: NSWindow, count: Int = 1) throws {
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = try #require(NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1))
            window.sendEvent(event)
        }
    }

    /// How far a button's glyph, as drawn, sits from the middle of the button, in points.
    private func inkOffset(of button: IconButton) throws -> CGSize {
        button.layoutSubtreeIfNeeded()
        button.displayIfNeeded()
        let scale = 4, size = button.bounds.size
        let w = Int(size.width) * scale, h = Int(size.height) * scale
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                                isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep)).cgContext
        context.scaleBy(x: CGFloat(scale), y: CGFloat(scale))
        // The glyph alone, without the button's wash.
        for view in button.subviews { view.layer.map { layer in context.saveGState(); context.translateBy(x: view.frame.minX, y: view.frame.minY); layer.render(in: context); context.restoreGState() } }
        var minX = w, maxX = -1, minY = h, maxY = -1
        for y in 0..<h { for x in 0..<w where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.2 {
            minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
        } }
        try #require(maxX >= 0, "no glyph drawn")
        return CGSize(width: (CGFloat(minX + maxX + 1) / 2 - CGFloat(w) / 2) / CGFloat(scale), height: (CGFloat(minY + maxY + 1) / 2 - CGFloat(h) / 2) / CGFloat(scale))
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aClickOnShowVideoShowsItAndStaysOnYourTab() async throws {
        for docked in [false, true] {
            try await autoplaying { controller, manager, tab, other in
                let player = controller.miniPlayer, sidebar = controller.sidebar
                MiniPlayer.docks = docked
                // Heard, with the setting off: it stays in its tab, which gets a row.
                PictureInPicture.followsTabs = false
                tab.debugShowSound(playing: true, muted: false)
                manager.select(other)
                try await wait("\(docked): its row offers Show Video") { row(for: tab, in: sidebar)?.dockControl == .show }
                sidebar.layoutSubtreeIfNeeded()
                let shown = try #require(row(for: tab, in: sidebar))
                let button = shown.dockButton
                #expect(!button.isHidden && !player.isShowing)
                // It says where the video goes, and what it does.
                #expect(button.symbol == (docked ? SidebarView.toggleSymbol(onRight: BrowserRootView.sidebarOnRight) : "pip"), "\(docked): \(button.symbol)")
                #expect(button.toolTip == "Show Video" && button.accessibilityLabel() == "Show Video")
                // In its slot as play and mute are in theirs, its glyph in the middle.
                #expect(button.frame.size == shown.playButton.frame.size && button.frame.minY == shown.playButton.frame.minY)
                #expect(button.frame.maxX == shown.playButton.frame.minX - NowPlayingView.buttonGap)
                for (name, each) in [("dock", button), ("play", shown.playButton), ("mute", shown.muteButton)] {
                    let off = try inkOffset(of: each)
                    print("MiniPlayerDockTests row glyph \(docked ? "docked" : "floating") \(name) \(each.symbol): off center by \(off)")
                    #expect(abs(off.width) <= 0.5 && abs(off.height) <= 0.5, "\(name) \(each.symbol): \(off)")
                }
                // The click lands on the button, not on the row under it.
                let window = try #require(shown.window)
                let point = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: nil)
                let hit = window.contentView?.superview?.hitTest(point)
                #expect(hit === button, "\(String(describing: hit))")
                try click(at: point, in: window)
                try await wait("\(docked): the video is in the player") { player.holds(tab) }
                #expect(manager.selectedTab === other)
                if docked {
                    try await wait("docked") { player.card?.isDocked == true && !player.debugCardHidden }
                    sidebar.layoutSubtreeIfNeeded()
                    // The row is the caption now: where the button was is the row itself.
                    #expect(shown.isCaption && window.contentView?.superview?.hitTest(point) === shown)
                }
                // A double-click's second click changes nothing, nor does one more where the button no longer is.
                try click(at: point, in: window, count: 2)
                if docked { try click(at: point, in: window) }
                try await Task.sleep(for: .milliseconds(200))
                #expect(manager.selectedTab === other && player.holds(tab), "\(docked)")
                #expect(MiniPlayer.docks == docked && player.card?.isDocked == docked, "\(docked)")
                if docked {
                    // Half a second on, whatever the Mac's double-click speed, the caption goes to its tab as it did.
                    try await Task.sleep(for: .seconds(NowPlayingView.strayTime))
                    try click(at: point, in: window)
                    #expect(manager.selectedTab === tab)
                } else {
                    // A third quick click is a press of its own: the button says Dock in Sidebar now, and docks.
                    try click(at: point, in: window, count: 3)
                    try await wait("the third click docks") { MiniPlayer.docks && player.card?.isDocked == true }
                }
            }
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aClickElsewhereOnTheRowStillGoesToItsTab() async throws {
        try await autoplaying { controller, manager, tab, other in
            let player = controller.miniPlayer, sidebar = controller.sidebar
            MiniPlayer.docks = true
            PictureInPicture.followsTabs = false
            tab.debugShowSound(playing: true, muted: false)
            manager.select(other)
            try await wait("its row offers Show Video") { row(for: tab, in: sidebar)?.dockControl == .show }
            sidebar.layoutSubtreeIfNeeded()
            let shown = try #require(row(for: tab, in: sidebar))
            let window = try #require(shown.window)
            try click(at: shown.dockButton.convert(NSPoint(x: shown.dockButton.bounds.midX, y: shown.dockButton.bounds.midY), to: nil), in: window)
            try await wait("the video is in the player") { player.holds(tab) }
            // Right after, on its title: that's a click on the row, and goes to the tab.
            try click(at: shown.convert(NSPoint(x: 40, y: shown.bounds.midY), to: nil), in: window)
            #expect(manager.selectedTab === tab)
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func showVideosGlyphFollowsTheSidebarAndItsSide() async throws {
        let onRight = BrowserRootView.sidebarOnRight
        defer { if BrowserRootView.sidebarOnRight != onRight { BrowserRootView.sidebarOnRight = onRight } }
        try await autoplaying { controller, manager, tab, other in
            let sidebar = controller.sidebar
            MiniPlayer.docks = true
            PictureInPicture.followsTabs = false
            tab.debugShowSound(playing: true, muted: false)
            manager.select(other)
            try await wait("its row offers Show Video") { row(for: tab, in: sidebar)?.dockControl == .show }
            @MainActor func symbol() -> String? {
                sidebar.layoutSubtreeIfNeeded()
                return row(for: tab, in: sidebar)?.dockButton.symbol
            }
            let side = controller.root.sidebarOnRight
            try await wait("the sidebar's glyph") { symbol() == SidebarView.toggleSymbol(onRight: side) }
            // No card is up. The sidebar hidden, the video would float; shown again, it would dock.
            controller.root.setSidebarVisible(false, animated: false)
            try await wait("picture in picture's glyph with the sidebar hidden") { symbol() == "pip" }
            controller.root.setSidebarVisible(true, animated: false)
            try await wait("the sidebar's glyph again") { symbol() == SidebarView.toggleSymbol(onRight: side) }
            // On the other side, the sidebar's glyph for that side.
            BrowserRootView.sidebarOnRight = !side
            try await wait("the other side's glyph") { symbol() == SidebarView.toggleSymbol(onRight: !side) }
            BrowserRootView.sidebarOnRight = side
            try await wait("the first side's glyph") { symbol() == SidebarView.toggleSymbol(onRight: side) }
            // Floating chosen: picture in picture's.
            MiniPlayer.docks = false
            try await wait("picture in picture's glyph when floating is chosen") { symbol() == "pip" }
        }
    }

    /// Whether a card shows anywhere: a floating panel on screen, or a card in the window that isn't see-through.
    private func cardShows(_ player: MiniPlayer) -> Bool {
        if NSApp.windows.contains(where: { $0 is MiniPlayerPanel && $0.isVisible && $0.alphaValue > 0 }) { return true }
        guard let card = player.card, card.window != nil else { return false }
        return (card.layer?.presentation()?.opacity ?? card.layer?.opacity ?? 0) > 0
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func aQuickOutAndBackLeavesNoCardAndAnUntouchedPage() async throws {
        var floatingPlaces = Set<String>(), floatingHeights = [CGFloat]()
        for docked in [false, true] {
            try await autoplaying { controller, manager, tab, other in
                let player = controller.miniPlayer, sidebar = controller.sidebar
                let webView = try #require(tab.webView)
                MiniPlayer.docks = docked
                // With motion, as you'd see it.
                Tokens.Motion.debugReduceMotion = false
                try await wait("its sound reaches the tab") { tab.isPlayingAudio }
                @MainActor func page() async throws -> [Double] {
                    let got = try await webView.callAsyncJavaScript(
                        "const v = document.getElementById('v'); const r = v.getBoundingClientRect(); return [innerWidth, innerHeight, scrollX, scrollY, r.left, r.top, r.width, r.height, v.paused ? 1 : 0, document.querySelectorAll('[data-zigzag-mini]').length]",
                        arguments: [:], in: nil, contentWorld: .page)
                    return (got as? [NSNumber])?.map(\.doubleValue) ?? []
                }
                let before = try await page()
                var taken = 0
                player.debugTaken = { taken += 1 }
                defer { player.debugTaken = nil }
                let list = try #require(sidebar.list.enclosingScrollView)
                var slotOpened = false, places = Set<String>(), heights = [CGFloat]()
                // Looked at every frame: whether room was ever made for the video, and where the list and rows lie.
                @MainActor func look() {
                    if sidebar.dockOpen { slotOpened = true }
                    places.insert("list \(NSStringFromPoint(list.frame.origin)) \(list.frame.width)")
                    heights.append(list.frame.height)
                    for (i, row) in sidebar.nowPlayingCards.enumerated() where !row.isLeaving { places.insert("row \(i) \(NSStringFromRect(row.frame))") }
                }
                for round in 0..<5 {
                    // ⌘T then ⌘W: away for 150 ms, then back.
                    let left = Date()
                    manager.select(other)
                    var card: MiniPlayerView?, shown = false
                    while Date().timeIntervalSince(left) < 0.15 {
                        card = card ?? player.card
                        if cardShows(player) { shown = true }
                        look()
                        try await Task.sleep(for: .milliseconds(8))
                    }
                    #expect(shown && player.holds(tab), "\(docked) \(round): the card came at once")
                    manager.select(tab)
                    // The player lets go at once; the card goes in its short fade, never in one frame.
                    #expect(!player.isShowing && !player.holds(tab) && player.card == nil, "\(docked) \(round)")
                    #expect(card?.isGoing == true && card?.window != nil, "\(docked) \(round): the card went without its fade")
                    #expect(inPageCard(webView), "\(docked) \(round): the page is back in its place")
                    while Date().timeIntervalSince(left) < 0.65 { look(); try await Task.sleep(for: .milliseconds(8)) }
                    sidebar.layoutSubtreeIfNeeded()
                    #expect(card?.window == nil && !sidebar.playerDock.isWanted && !sidebar.dockShows, "\(docked) \(round): something was left behind")
                    #expect(NSApp.windows.filter { $0 is MiniPlayerPanel && $0.isVisible }.isEmpty, "\(docked) \(round)")
                    #expect(manager.selectedTab === tab && !tab.isInMiniPlayer, "\(docked) \(round)")
                }
                // The page was never taken: its video still plays in it, the page as it was and nothing marked in it.
                #expect(taken == 0, "\(docked): the page was taken \(taken) times")
                // No room was ever made in the sidebar, and docked, nothing lay anywhere it doesn't lie floating.
                #expect(!slotOpened, "\(docked): the sidebar made room for the video")
                // The list glides as the row below it comes and goes: only how far counts.
                let least = try #require(heights.min()), most = try #require(heights.max())
                if docked {
                    #expect(places.isSubset(of: floatingPlaces), "\(docked): moved to \(places.subtracting(floatingPlaces).sorted())")
                    let floating = (try #require(floatingHeights.first), try #require(floatingHeights.last))
                    #expect(least >= floating.0 && most <= floating.1, "\(docked): \(least) to \(most), floating \(floating)")
                } else {
                    floatingPlaces = places
                    floatingHeights = [least, most]
                }
                let after = try await page()
                #expect(after == before && after.count == 10 && after[8] == 0 && after[9] == 0, "\(docked): \(before) → \(after)")
                // Away for good, it follows, and its page goes into the card once you've stayed away.
                let left = Date()
                manager.select(other)
                try await wait("it follows once you stay away", seconds: 1) { player.holds(tab) }
                try await wait("its page goes into the card", seconds: 2) { taken == 1 }
                #expect(Date().timeIntervalSince(left) >= MiniPlayer.stayDelay - 0.02)
            }
        }
    }

    /// From the switch, looked at every frame: the card is on screen within a tenth of a second, at the place and
    /// size it keeps, with a picture in it, and its page takes over under the still with nothing moving.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theCardShowsAtOnceWithAPictureAndItsPageTakesOverInPlace() async throws {
        var starts: [Double] = []
        for docked in [false, true] {
            try await beforeLeaving(docked: docked, reduceMotion: false) { session, player, other in
                let tab = session.tab, sidebar = session.controller.sidebar
                sidebar.layoutSubtreeIfNeeded()
                struct First { var at: TimeInterval; var own: Double; var frame: NSRect; var still: (red: CGFloat, green: CGFloat, blue: CGFloat)?; var docked: Bool }
                var first: First?
                let own = MainThreadTime()
                defer { own.stop() }
                player.debugRevealed = {
                    guard let card = player.card else { return }
                    first = First(at: CACurrentMediaTime(), own: own.now, frame: card.globalFrame, still: card.debugStill.map { self.middle(of: $0.image) }, docked: card.isDocked)
                }
                defer { player.debugRevealed = nil }
                struct Sample { var at: Double; var frame: NSRect; var size: CGSize; var opacity: Float; var still: Bool; var live: Bool; var showsLive: Bool }
                var samples: [Sample] = []
                let watch = MainThreadWatch()
                watch.start()
                let left = CACurrentMediaTime(), ownAtLeft = own.now
                session.manager.select(other)
                let switched = CACurrentMediaTime() - left
                var held = 0.0, watching = true
                while CACurrentMediaTime() - left < 1.2 {
                    if watching, CACurrentMediaTime() - left > 0.15 {
                        watching = false
                        held = await watch.stop()
                    }
                    if let card = player.card, !player.debugCardHidden {
                        samples.append(Sample(at: CACurrentMediaTime() - left, frame: card.globalFrame, size: card.bounds.size,
                                              opacity: card.layer?.presentation()?.opacity ?? 0,
                                              still: card.debugStill != nil, live: player.isLive, showsLive: player.debugShowsLive))
                    }
                    try await Task.sleep(for: .milliseconds(8))
                }
                let shown = try #require(first, "\(docked): the card never showed")
                let last = try #require(samples.last)
                let after = shown.at - left
                // The reveal callback schedules the animation. Check the first nontransparent frame separately.
                let visible = try #require(samples.first { $0.opacity > 0 })
                let visibleDelay = visible.at - switched
                #expect(visibleDelay < 0.1, "\(docked): first visible frame \(Int(visibleDelay * 1000)) ms after the switch")
                let solid = samples.first { $0.opacity > 0.99 }?.at ?? 9
                let took = samples.first { $0.live }?.at ?? 9, handed = samples.first { $0.showsLive }?.at ?? 9
                print("MiniPlayerDockTests at once \(docked ? "docked" : "floating"): switch \(Int(switched * 1000)) ms, the main thread held \(Int(held * 1000)) ms at most, start \(Int(player.debugStartTime * 1000)) ms (CPU \(Int(player.debugStartCPU * 1000)) ms), fade scheduled after \(Int(after * 1000)) ms, visible \(Int(visibleDelay * 1000)) ms after switch, solid after \(Int(solid * 1000)) ms, page taken at \(Int(took * 1000)) ms, live at \(Int(handed * 1000)) ms, still \(String(describing: shown.still)), frame \(shown.frame)")
                // The end-to-end budget also includes time spent selecting the tab.
                let kept = after - (shown.own - ownAtLeft)
                let busy = held - player.debugStartTime > 0.05 || kept > 0.05
                // The player's own start in the main thread's own time; its wall time only as a hang guard.
                #expect(player.debugStartCPU < 0.03, "\(docked): the player held the switch \(Int(player.debugStartCPU * 1000)) ms of the main thread")
                #expect(player.debugStartTime < 0.25, "\(docked): the player held the switch \(Int(player.debugStartTime * 1000)) ms")
                let afterSwitch = max(0, after - switched)
                #expect(afterSwitch < 0.1, "\(docked): reveal requested \(Int(afterSwitch * 1000)) ms after the switch")
                #expect(after < 0.1 || busy, "\(docked): reveal requested after \(Int(after * 1000)) ms, the main thread held \(Int(held * 1000)) ms, outside main-thread CPU time \(Int(kept * 1000)) ms")
                #expect(shown.docked == docked && player.isDocked == docked, "\(docked)")
                #expect(solid - after <= 0.2, "\(docked): solid \(Int((solid - after) * 1000)) ms after it showed")
                // A picture from its first frame: a still of the video, which is never black.
                // Missing only where none could be made, or it came late on a Mac held busy from outside.
                let late = busy && (player.debugStillTook ?? 0) > MiniPlayer.stillWait
                #expect(shown.still != nil || player.debugStillTook == nil || late, "\(docked): no still in its first frame (it took \(String(describing: player.debugStillTook)))")
                if let still = shown.still { #expect(still.red + still.green + still.blue > 0.3, "\(docked): the still is empty: \(still)") }
                // At its place and size from its first frame to its last, through the handover.
                #expect(shown.frame == last.frame, "\(docked): it showed at \(shown.frame) and ended at \(last.frame)")
                for sample in samples {
                    #expect(sample.frame == last.frame && sample.size == last.size, "\(docked) at \(Int(sample.at * 1000)) ms: \(sample.frame), ends at \(last.frame)")
                    // Always a picture: the still, or its page.
                    if shown.still != nil { #expect(sample.still || sample.showsLive, "\(docked) at \(Int(sample.at * 1000)) ms: no picture") }
                }
                // Its page comes once you've stayed away, and shows in the end.
                #expect(took >= MiniPlayer.stayDelay - 0.02 && last.live && last.showsLive && !last.still, "\(docked): taken at \(took)")
                #expect(player.holds(tab) && player.card.map { session.webView.isDescendant(of: $0) } == true)
                // Each start well within a few frames of the main thread's own time; the best of them, below, within one.
                #expect(player.debugStartCPU < 3.0 / 60, "\(docked): showing took \(player.debugStartCPU) s of the main thread")
                starts.append(player.debugStartCPU)
            }
        }
        // Within a frame of the main thread's own time: the quicker of the two starts, as a CPU shared with other
        // test processes only slows one (the median over twenty is in `firstLeaves`).
        #expect((starts.min() ?? 1) < 1.0 / 60, "showing took \(starts) s of the main thread")
    }

    /// Back on the tab the moment its video is taken, while the page is still being told: the page is left as it was,
    /// with no timer of the player's running in it.
    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func comingBackAsTheVideoIsTakenLeavesNoTimerInThePage() async throws {
        for docked in [false, true] {
            try await beforeLeaving(docked: docked) { session, player, other in
                let tab = session.tab
                // Once there and back as usual first: what a page keeps from then on isn't counted.
                session.manager.select(other)
                try await wait("\(docked): the mini player takes the video", seconds: 2) { player.holds(tab) }
                try await Task.sleep(for: .milliseconds(500))
                session.manager.select(tab)
                try await wait("\(docked): back in its page") { !player.isShowing }
                try await Task.sleep(for: .milliseconds(500))
                let before = await session.counts()
                var taken = 0
                // Back on the next turn of the main thread after the card takes its page.
                player.debugTaken = { [weak tab, manager = session.manager] in
                    taken += 1
                    DispatchQueue.main.async { MainActor.assumeIsolated { if let tab { manager.select(tab) } } }
                }
                defer { player.debugTaken = nil }
                for round in 0..<6 {
                    session.manager.select(other)
                    try await wait("\(docked) \(round): the mini player takes the video", seconds: 2) { taken == round + 1 }
                    try await wait("\(docked) \(round): back in its page") { session.manager.selectedTab === tab && !player.holds(tab) && !player.isShowing }
                    try await Task.sleep(for: .milliseconds(150))
                }
                try await Task.sleep(for: .milliseconds(700))
                let after = await session.counts()
                print("MiniPlayerDockTests back as it is taken \(docked): \(before) → \(after)")
                #expect(after.page["zigzag"] == before.page["zigzag"], "\(docked): \(before.page) → \(after.page)")
                #expect(after.marked == 0 && after.styles == before.styles, "\(docked)")
            }
        }
    }

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func theEdgeSidebarsRowShowsTheVideoToo() async throws {
        try await autoplaying { controller, manager, tab, other in
            let player = controller.miniPlayer
            PictureInPicture.followsTabs = false
            tab.debugShowSound(playing: true, muted: false)
            manager.select(other)
            try await wait("its row offers Show Video") { row(for: tab, in: controller.sidebar)?.dockControl == .show }
            _ = controller.prepareEdgeSidebar()
            defer { controller.discardEdgeSidebar() }
            let mirror = try #require(controller.edgeSidebar)
            let shown = try #require(row(for: tab, in: mirror))
            #expect(shown.dockControl == .show && !shown.dockButton.isHidden && shown.dockButton.toolTip == "Show Video")
            #expect(shown.dockButton.accessibilityPerformPress())
            try await wait("the video is in the player") { player.holds(tab) }
            #expect(manager.selectedTab === other)
            // In the player, the edge's row has no button: docking is the window's sidebar's.
            #expect(row(for: tab, in: mirror)?.dockControl == nil)
        }
    }

    // MARK: Docking, frame by frame

    @Test(.enabled("Needs a page canvas that draws") { await MiniPlayerPageTests.canvasDraws() })
    func dockingIsOneCleanMotion() async throws {
        try await beforeLeaving(docked: true, reduceMotion: false) { session, player, other in
            let controller = session.controller, sidebar = controller.sidebar, tab = session.tab
            let layer = try #require(controller.window?.contentView?.layer)
            sidebar.layoutSubtreeIfNeeded()
            let list = try #require(sidebar.list.enclosingScrollView)
            // The window's clock held, and stepped a frame at a time.
            let base = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
            layer.timeOffset = base
            defer { layer.speed = 1; layer.beginTime = 0; layer.timeOffset = 0 }
            let listBefore = list.frame.maxY
            print("MiniPlayerDockTests docking: the list ended at \(listBefore) before")
            let began = CACurrentMediaTime()
            session.manager.select(other)
            sidebar.layoutSubtreeIfNeeded()
            let switchTime = CACurrentMediaTime() - began
            struct Sample { var dock: CGRect?; var shown: Float; var row: CGRect?; var rowAlpha: Float; var caption: Bool?; var listBottom: CGFloat; var panel: Bool }
            var samples: [Sample] = []
            @MainActor func shown(_ view: NSView?) -> (CGRect?, Float) {
                guard let view, let layer = view.layer else { return (nil, 0) }
                let p = layer.presentation() ?? layer
                return (p.frame, p.opacity * Float(view.alphaValue))
            }
            for step in 0..<48 {
                layer.timeOffset = base + Double(step) / 60
                CATransaction.flush()
                // The main queue's own work (the page's answers, timers) runs between frames.
                try await Task.sleep(for: .milliseconds(16))
                let dock = sidebar.playerDock
                let (dockFrame, dockAlpha) = shown(dock)
                let cardAlpha = shown(player.card).1
                let playing = row(for: tab, in: sidebar)
                let (rowFrame, rowAlpha) = shown(playing)
                let listFrame = (list.layer?.presentation() ?? list.layer)?.frame ?? list.frame
                if step % 6 == 0, let card = player.card {
                    print("MiniPlayerDockTests docking step \(step): card model \(card.layer?.opacity ?? -1) keys \(card.layer?.animationKeys() ?? []) docked \(card.isDocked) dock alpha \(dock.alphaValue) local \(card.layer.map { $0.convertTime(CACurrentMediaTime(), from: nil) } ?? 0)")
                }
                samples.append(Sample(dock: dock.isHidden ? nil : dockFrame, shown: player.card?.isDocked == true ? dockAlpha * cardAlpha : 0,
                                      row: rowFrame, rowAlpha: rowAlpha, caption: playing?.isCaption, listBottom: listFrame.maxY,
                                      panel: NSApp.windows.contains { $0 is MiniPlayerPanel && $0.isVisible }))
            }
            layer.speed = 1
            try await Task.sleep(for: .milliseconds(400))
            let last = try #require(samples.last)
            let finalDock = try #require(last.dock), finalRow = try #require(last.row)
            print("MiniPlayerDockTests docking: switch \(Int(switchTime * 1000)) ms, start \(Int(player.debugStartTime * 1000)) ms, its own CPU \(Int(player.debugStartCPU * 1000)) ms")
            for (i, s) in samples.enumerated() {
                print("MiniPlayerDockTests docking frame \(i): card \(String(format: "%.2f", s.shown)) dock \(s.dock.map(NSStringFromRect) ?? "-") row \(s.row.map(NSStringFromRect) ?? "-") \(String(format: "%.2f", s.rowAlpha)) caption \(s.caption.map(String.init) ?? "-") list \(s.listBottom) panel \(s.panel)")
            }
            #expect(last.shown > 0.99 && last.caption == true)
            for (i, s) in samples.enumerated() {
                // Never floating on the way.
                #expect(!s.panel, "frame \(i): the floating player showed")
                // Seen at all, the card is where it ends, at its size.
                if s.shown > 0.01, let dock = s.dock {
                    #expect(abs(dock.minX - finalDock.minX) < 0.5 && abs(dock.minY - finalDock.minY) < 0.5 && abs(dock.width - finalDock.width) < 0.5
                            && abs(dock.height - finalDock.height) < 0.5, "frame \(i): card at \(dock), ends at \(finalDock)")
                }
                // The row, from its first frame, is the caption where it ends.
                if let caption = s.caption {
                    #expect(caption, "frame \(i): the row showed its full controls")
                    if s.rowAlpha > 0.01, let row = s.row { #expect(abs(row.minY - finalRow.minY) < 0.5 && abs(row.height - finalRow.height) < 0.5, "frame \(i): row at \(row)") }
                }
                // The list makes room once, never giving it back on the way.
                if i > 0 { #expect(s.listBottom <= samples[i - 1].listBottom + 0.5, "frame \(i): the list grew back") }
            }
            #expect(samples.contains { $0.shown > 0.01 && $0.shown < 0.99 }, "the card fades in rather than popping")
            // On screen within eight frames of the switch, and solid within twelve more.
            let firstShown = samples.firstIndex { $0.shown > 0.01 } ?? 99, solid = samples.firstIndex { $0.shown > 0.99 } ?? 99
            #expect(firstShown <= 8 && solid - firstShown <= 12, "the card showed at frame \(firstShown), solid at \(solid)")
            // Within a few frames of the main thread's own time, which a CPU shared with other test processes stretches
            // too: within one frame is judged over twenty starts in `firstLeaves`, half of them docked.
            #expect(player.debugStartCPU < 3.0 / 60, "docking took \(player.debugStartCPU) s of the main thread")
        }
    }
}
