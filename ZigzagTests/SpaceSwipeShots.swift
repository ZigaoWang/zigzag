import AppKit
import Testing
@testable import Zigzag

/// A space swipe frame by frame as the window server draws it, written to build/test-logs/shots: the window is one
/// surface whose color blends from one space's to the next, with no strip or line anywhere across it; the lists slide
/// inside their column; a page slides as a card, and an empty space's wordmark fades where it is (#649).
@MainActor
@Suite(.serialized)
struct SpaceSwipeShots {
    static var shotsFolder: URL { shots }
    nonisolated private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    /// Give the window server one frame to draw before freezing the animation.
    private func capture(_ window: NSWindow, _ name: String, read: () -> Void = {}) -> NSBitmapImageRep? {
        CATransaction.flush()
        RunLoop.current.run(until: Date().addingTimeInterval(1.0 / 30))
        return Self.picture(window, "swipe-" + name, read: read)
    }

    /// Read geometry and pixels from the same frame. Asking WindowServer here keeps the capture
    /// in the process that owns the window, including on a fresh test Mac.
    static func picture(_ window: NSWindow, _ name: String, read: () -> Void = {}) -> NSBitmapImageRep? {
        try? FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        let url = shots.appendingPathComponent(name + ".png")
        try? FileManager.default.removeItem(at: url)
        let layer = window.contentView?.layer
        let clock = layer.map { ($0.speed, $0.timeOffset) }
        if let layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.timeOffset = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
            CATransaction.commit()
        }
        CATransaction.flush()
        // The still frame on screen; no run loop from here, so nothing of the app's moves it before the picture.
        Thread.sleep(forTimeInterval: 1.0 / 30)
        let picture = try? SidebarIconsShots.picture(of: [window], options: .boundsIgnoreFraming)
        read()
        if let layer, let clock {
            // Back on the real clock, as if it had never stood still.
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.speed = clock.0
            layer.timeOffset = clock.1
            CATransaction.commit()
        }
        try? picture?.representation(using: .png, properties: [:])?.write(to: url)
        return picture
    }

    private func scroll(_ dx: Double, phase: Int64) -> NSEvent? {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(dx), wheel3: 0) else { return nil }
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
        cg.timestamp = CGEventTimestamp(DispatchTime.now().uptimeNanoseconds)
        return NSEvent(cgEvent: cg)
    }

    private func pull(_ sidebar: SidebarView, from: CGFloat, to: CGFloat) throws {
        var travelled = from * sidebar.bounds.width
        while travelled < to * sidebar.bounds.width - 0.5 {
            let step = min(20, to * sidebar.bounds.width - travelled)
            _ = sidebar.handleSwipe(try #require(scroll(-Double(step), phase: 2)))
            travelled += step
        }
    }

    /// The colors along a row `y` points from the window's top, a point apart.
    private func row(_ rep: NSBitmapImageRep, in window: NSWindow, y: CGFloat) -> [[CGFloat]] {
        let scale = CGFloat(rep.pixelsWide) / window.frame.width
        return stride(from: CGFloat(0), to: window.frame.width, by: 1).map { x in
            guard let c = rep.colorAt(x: Int(x * scale), y: Int(y * scale)) else { return [0, 0, 0, 0] }
            return [c.redComponent, c.greenComponent, c.blueComponent, c.alphaComponent]
        }
    }

    /// Where a row may change sharply: the edges of the page cards on screen, and the window's own edges.
    private func edges(_ root: BrowserRootView, width: CGFloat) -> [ClosedRange<CGFloat>] {
        var cards: [NSRect] = []
        if !root.isEmpty { cards.append(root.card.frame.offsetBy(dx: root.debugPageSlide, dy: 0)) }
        if let coming = root.debugSwipeIncoming, coming.tab != nil { cards.append(coming.frame) }
        if let going = root.debugSwipeLeaving, going.tab != nil { cards.append(going.frame) }
        // A card part way out of the page's column ends where the column does.
        let column = root.sidebarContainer.frame.maxX
        let cut: [ClosedRange<CGFloat>] = cards.contains { $0.minX < column } ? [(column - 4)...(column + 4)] : []
        // A card moving fast moves on between the picture and reading where it is: a little room either side.
        return [0...4, (width - 4)...width] + cut + cards.flatMap { [($0.minX - 8)...($0.minX + 8), ($0.maxX - 8)...($0.maxX + 8)] }
    }

    /// The share of pixels that differ visibly between two pictures of the same size.
    static func differ(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep,
                       shadows: (inset: Int, a: NSBitmapImageRep, b: NSBitmapImageRep)? = nil) -> Double {
        guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh else { return 1 }
        var off = 0, total = 0
        for y in stride(from: 0, to: a.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: a.pixelsWide, by: 2) {
                guard let p = a.colorAt(x: x, y: y), let q = b.colorAt(x: x, y: y) else { continue }
                total += 1
                var red = p.redComponent - q.redComponent, green = p.greenComponent - q.greenComponent, blue = p.blueComponent - q.blueComponent
                // Keep the entire window unchanged. In the padding, subtract just the change in its native shadow.
                if let shadows, min(x, y, a.pixelsWide - 1 - x, a.pixelsHigh - 1 - y) < shadows.inset {
                    guard let u = shadows.a.colorAt(x: x, y: y), let v = shadows.b.colorAt(x: x, y: y) else { return 1 }
                    red -= u.redComponent - v.redComponent
                    green -= u.greenComponent - v.greenComponent
                    blue -= u.blueComponent - v.blueComponent
                }
                let d = max(abs(red), abs(green), abs(blue), abs(p.alphaComponent - q.alphaComponent))
                if d > 0.03 { off += 1 }
            }
        }
        return total > 0 ? Double(off) / Double(total) : 1
    }

    /// A window of sharp black and white lines just under `window`, covering it, for its glass to show.
    static func backdrop(under window: NSWindow) -> NSWindow {
        let backdrop = NSWindow(contentRect: window.frame.insetBy(dx: -40, dy: -40), styleMask: .borderless, backing: .buffered, defer: false)
        backdrop.isReleasedWhenClosed = false
        backdrop.contentView = BackdropView()
        backdrop.level = window.level
        backdrop.order(.below, relativeTo: window.windowNumber)
        return backdrop
    }

    private final class BackdropView: NSView {
        override func draw(_ dirtyRect: NSRect) {
            // Light, as most of what's behind a window is, so a shadow shows; sharp dark lines, so a blur does.
            NSColor(white: 0.94, alpha: 1).setFill()
            bounds.fill()
            NSColor(white: 0.1, alpha: 1).setFill()
            for y in stride(from: CGFloat(0), to: bounds.height, by: 24) {
                for x in stride(from: CGFloat(0), to: bounds.width, by: 60) { NSRect(x: x, y: y, width: 40, height: 3).fill() }
            }
        }
    }

    private struct Side {
        var name: String
        var clear: Bool
        var color: SpaceColor
        var light: Bool
        var tabs: Bool
        var tweak: (inout SpaceInfo) -> Void = { _ in }
    }

    /// A light solid green with a page, and a dark space showing the desktop through it all with grain and a page.
    private static let green = Side(name: "Green", clear: false, color: .sage, light: true, tabs: true) {
        $0.brightness = 0.465; $0.appearance = "light"
    }
    private static let darkGlass = Side(name: "Dark", clear: true, color: .peach, light: false, tabs: true) {
        $0.translucency = 1; $0.grain = 0.35; $0.appearance = "dark"; $0.tint = 0.07
    }

    private static let cases: [(String, Side, Side)] = [
        ("empty-empty", Side(name: "Fun", clear: false, color: .sky, light: true, tabs: false), Side(name: "School", clear: false, color: .ink, light: false, tabs: false)),
        ("empty-tabs", Side(name: "Fun", clear: false, color: .sky, light: true, tabs: false), Side(name: "School", clear: false, color: .ink, light: false, tabs: true)),
        ("tabs-empty", Side(name: "Fun", clear: false, color: .sky, light: true, tabs: true), Side(name: "School", clear: false, color: .ink, light: false, tabs: false)),
        ("clear-solid", Side(name: "Glass", clear: true, color: .slate, light: true, tabs: false), Side(name: "School", clear: false, color: .ink, light: false, tabs: false)),
        ("solid-clear", Side(name: "Fun", clear: false, color: .sky, light: true, tabs: false), Side(name: "Glass", clear: true, color: .slate, light: true, tabs: false)),
        ("clear-clear", Side(name: "Glass", clear: true, color: .slate, light: true, tabs: false), Side(name: "Sea", clear: true, color: .sky, light: true, tabs: false)),
        ("tabs-tabs", Side(name: "Fun", clear: false, color: .sky, light: true, tabs: true), Side(name: "School", clear: false, color: .ink, light: false, tabs: true)),
        ("green-glass", green, darkGlass),
        ("glass-green", darkGlass, green),
    ]

    /// The same swipes with favorites above the lists: one you're on, one open behind it, two closed (#682).
    private static let favoriteCases: [(String, Side, Side)] = [
        ("fav-light-dark", Side(name: "Fun", clear: false, color: .sky, light: true, tabs: true), Side(name: "School", clear: false, color: .ink, light: false, tabs: true)),
        ("fav-dark-light", Side(name: "School", clear: false, color: .ink, light: false, tabs: true), Side(name: "Fun", clear: false, color: .sky, light: true, tabs: true)),
        ("fav-green-glass", green, darkGlass),
        ("fav-glass-green", darkGlass, green),
        ("fav-glass-glass", Side(name: "Glass", clear: true, color: .slate, light: true, tabs: true), darkGlass),
    ]

    private func make(_ side: Side) throws -> SpaceInfo {
        var space = Library.shared.addSpace(name: side.name, color: side.color)
        if side.clear { space.translucency = 0.6 }
        if side.light, !side.clear { space.brightness = 0.12 }
        side.tweak(&space)
        Library.shared.setLook(space)
        return try #require(Library.shared.space(space.id))
    }

    @Test(arguments: 0..<14)
    func aSwipeIsOneSurface(_ index: Int) throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let favored = index >= Self.cases.count
        let (label, a, b) = favored ? Self.favoriteCases[index - Self.cases.count] : Self.cases[index]
        let here = try make(a), there = try make(b)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (side, space) in [(a, here), (b, there)] where side.tabs {
            let tab = Tab(url: nil, title: "Page", spaceID: space.id)
            manager.adopt([tab], in: space.id)
            manager.select(tab)
        }
        var favorites: [Bookmark] = []
        defer { Library.shared.removeBookmarks(favorites.map(\.id)) }
        if favored {
            favorites = ["One", "Two", "Three", "Four"].map {
                Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/swipe/\($0)")!, title: $0, in: manager.profile.id)
            }
            // The next space on the second, open behind the first here, which you're on; the last two closed.
            manager.switchToSpace(there.id)
            manager.openBookmark(favorites[1])
            manager.switchToSpace(here.id)
            manager.openBookmark(favorites[0])
        }
        manager.switchToSpace(here.id)
        // A see-through window would show what's behind it, which may be yours: those stay off every screen and are
        // checked by what the frame draws rather than by a picture. Solid ones are pictured where the window server
        // draws them, clear to anyone looking (the test host's windows are).
        let glassy = a.clear || b.clear
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        // A see-through window shows what's behind it: our own backdrop of sharp lines, never anything of yours.
        let backdrop = Self.backdrop(under: window)
        defer { backdrop.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        let root = controller.root, sidebar = controller.sidebar
        for space in [here, there] {
            if let tab = manager.selectedTab(in: space.id) {
                tab.debugUseSnapshot(NSImage(size: root.card.frame.size, flipped: true) { rect in NSColor.white.setFill(); rect.fill(); return true })
            }
        }
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        try #require(root.isEmpty == !a.tabs)
        if favored { #expect(sidebar.favorites.debugTiles().map(\.0) == ["fav:One", "fav:Two", "fav:Three", "fav:Four"], "\(sidebar.favorites.debugTiles())") }
        let column = sidebar.bounds
        var misses: [String] = []

        /// The frame now: no sharp change along two rows clear of the lists' rows and the wordmark, except at a card's
        /// edge; the lists inside their column; an empty page's wordmark where it lives, whole.
        @discardableResult
        func check(_ frame: String) -> NSBitmapImageRep? {
            CATransaction.flush()
            RunLoop.current.run(until: Date().addingTimeInterval(1.0 / 30))
            structure(frame)
            // Off every screen, a see-through window has nothing behind it: its picture is only what it draws.
            let width = window.frame.width
            var allowed: [ClosedRange<CGFloat>] = []
            // Where the cards are in the picture, read while it's taken: a card read after it would have moved on.
            let rep = capture(window, "\(label)-\(frame)") { allowed = edges(root, width: width) }
            // A see-through window's own pixels carry its grain at a thin alpha: pictured, but not read row by row.
            guard !glassy else { return rep }
            guard let rep else { misses.append("\(frame): no capture"); return nil }
            pixels(rep, width: width, allowed: allowed, frame)
            return rep
        }

        func pixels(_ rep: NSBitmapImageRep, width: CGFloat, allowed: [ClosedRange<CGFloat>], _ frame: String) {
            for y in [window.frame.height * 0.3, window.frame.height * 0.8] {
                let colors = row(rep, in: window, y: y)
                for x in 1..<colors.count where !allowed.contains(where: { $0.contains(CGFloat(x)) }) {
                    let step = zip(colors[x], colors[x - 1]).map { abs($0 - $1) }.max() ?? 0
                    if step > 0.045 {
                        misses.append("\(frame) y \(Int(y)) x \(x): \(colors[x - 1].map { Int($0 * 255) }) → \(colors[x].map { Int($0 * 255) })")
                        break
                    }
                }
            }
        }

        /// What the frame draws: one wash over the whole window, over glass that covers all of it whenever any of it
        /// shows through, and never a see-through window without the glass under it.
        func structure(_ frame: String) {
            let wash = root.debugDrawnWash, glass = root.debugGlass
            let wanted = glass["wanted"] as? Bool ?? false
            let washAlpha = CGFloat(wash.opacity) * (wash.wash.map { $0.alpha }.min() ?? 0)
            let baseAlpha = wash.base?.alpha ?? 0
            if !wanted, max(washAlpha, baseAlpha) < 0.99 {
                misses.append("\(frame): see-through with no glass, wash \(washAlpha) base \(baseAlpha)")
            }
            // At rest a page meeting the window covers all but the sidebar, so the glass is only there; while pages
            // slide, the frame shows between and beside them, so the glass is under all of it.
            // The glass is drawn behind the window, unrounded by it: it keeps the window's own corners.
            if wanted, let radius = glass["radius"] as? CGFloat, abs(radius - PageCardView.attachedRadius(in: window)) > 0.5 {
                misses.append("\(frame): glass corners \(radius), the window's \(PageCardView.attachedRadius(in: window))")
            }
            if wanted, root.debugPagesMoving || root.isEmpty {
                let shown = (glass["clear"] as? Bool ?? false) ? glass["clearFrame"] as? String : glass["frostedFrame"] as? String
                if shown != NSStringFromRect(root.bounds) { misses.append("\(frame): glass under \(shown ?? "-") of \(NSStringFromRect(root.bounds))") }
            }
            for shown in [sidebar.list, sidebar.debugShownPane].compactMap({ $0 }) {
                // Wholly out of its column, nothing of it is drawn.
                if let clip = sidebar.debugListClip(of: shown), !clip.column.isNull, !clip.column.isEmpty,
                   clip.column.minX < column.minX - 0.5 || clip.column.maxX > column.maxX + 0.5 {
                    misses.append("\(frame): a list drawn past its column, \(clip.column)")
                }
            }
            if root.isEmpty, abs(root.debugPageSlide) > 0.5 { misses.append("\(frame): the empty page moved \(root.debugPageSlide)") }
            // An empty space's wordmark lies under every card: a page slides over it, never under it.
            let order = { (view: NSView) in root.subviews.firstIndex(of: view) ?? -1 }
            let lowestCard = root.paneCards.filter { !$0.isHidden }.map(order).min() ?? Int.max
            for page in [root.swipeIncoming, root.swipeLeaving] where !page.isHidden && page.superview === root && page.shownTab == nil {
                if order(page) > lowestCard { misses.append("\(frame): an empty page's wordmark over a card") }
            }
            for page in [root.debugSwipeIncoming, root.debugSwipeLeaving].compactMap({ $0 }) where page.tab == nil {
                if abs(page.frame.minX - root.card.frame.minX) > 0.5 { misses.append("\(frame): an empty page's wordmark moved to \(page.frame.minX)") }
            }
        }

        check("000")
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        var at: CGFloat = 0
        for share in [0.1, 0.3, 0.5, 0.7, 0.9] as [CGFloat] {
            try pull(sidebar, from: at, to: share)
            at = share
            sidebar.layoutSubtreeIfNeeded()
            check(String(format: "%03d", Int(share * 100)))
        }
        // All the way over with the fingers still down: the window is already the next space's, as it settles.
        try pull(sidebar, from: at, to: 1)
        sidebar.layoutSubtreeIfNeeded()
        check("100")
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        let held = check("100h")
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        #expect(manager.currentSpaceID == there.id, "\(label): landed")
        let landed = Date()
        for name in ["l005", "l015", "l030", "l060", "l120", "l250"] {
            RunLoop.current.run(until: landed.addingTimeInterval(Double(name.dropFirst())! / 100))
            check(name)
        }
        RunLoop.current.run(until: landed.addingTimeInterval(1.5))
        if let held, let settled = check("settled") {
            let differ = Self.differ(held, settled)
            // Only the window's own buttons, which take the new light or dark as it lands, and the live page's ground.
            if differ > 0.004 { misses.append("held at the end differs from settled in \(Int(differ * 1000))‰ of the pixels") }
        }

        // Called off halfway from here back toward the first space: it goes back with no jump either.
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        var back: CGFloat = 0
        while back < 0.3 * sidebar.bounds.width {
            _ = sidebar.handleSwipe(try #require(scroll(20, phase: 2)))
            back += 20
        }
        check("c030")
        // Still a moment, so letting go isn't a flick.
        RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        let called = Date()
        // A moment after letting go the color is still on its way back, not already there.
        RunLoop.current.run(until: called.addingTimeInterval(0.06))
        CATransaction.flush()
        let drawn = root.debugDrawnWash
        let model = (root.layer?.backgroundColor, (root.debugWash))
        let sameBase = CALayer.sameColor(drawn.base, model.0)
        let sameWash = drawn.wash.count == model.1.count && zip(drawn.wash, model.1).allSatisfy { CALayer.sameColor($0, $1) }
        if sameBase && sameWash { misses.append("called off: the color jumped straight back") }
        for name in ["c005", "c015", "c030", "c060", "c120"] {
            RunLoop.current.run(until: called.addingTimeInterval(Double(name.dropFirst())! / 100))
            check("off-\(name)")
        }
        #expect(manager.currentSpaceID == there.id, "\(label): called off")
        #expect(misses.isEmpty, "\(label): \(misses)")
    }

    /// Back and forth over halfway, nothing in the sidebar's row of buttons or its bottom bar jumps: each frame differs
    /// from the one before by no more than the fingers' step brings, and the same place looks the same either way
    /// (#649). The address slides with its space, as the rows do, so it's not among them.
    @Test(arguments: [6, 7])
    func crossingHalfwayNeverJumps(_ index: Int) throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let (label, a, b) = Self.cases[index]
        let here = try make(a), there = try make(b)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (side, space) in [(a, here), (b, there)] where side.tabs {
            let tab = Tab(url: nil, title: "Page", spaceID: space.id)
            manager.adopt([tab], in: space.id)
            manager.select(tab)
        }
        manager.switchToSpace(here.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        let backdrop = Self.backdrop(under: window)
        defer { backdrop.close() }
        window.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        let width = sidebar.bounds.width
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        var at: CGFloat = 0
        func go(_ share: CGFloat) throws {
            while abs(share * width - at) > 0.5 {
                let step = max(-20, min(20, share * width - at))
                _ = sidebar.handleSwipe(try #require(scroll(-Double(step), phase: 2)))
                at += step
            }
            sidebar.layoutSubtreeIfNeeded()
        }
        let path: [CGFloat] = [0.4, 0.45, 0.5, 0.55, 0.6, 0.55, 0.5, 0.45, 0.4, 0.45, 0.5, 0.55, 0.6]
        var frames: [(CGFloat, NSBitmapImageRep)] = []
        for (n, share) in path.enumerated() {
            try go(share)
            let rep = try #require(capture(window, "\(label)-cross-\(n)-\(Int(share * 100))"))
            frames.append((share, rep))
        }
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        // The row of buttons above the lists, and the row of buttons and dots under them.
        let scale = CGFloat(frames[0].1.pixelsWide) / window.frame.width
        let bands = [(0, 36), (Int(window.frame.height) - 36, Int(window.frame.height))].map { ($0.0, $0.1) }
        func jump(_ x: NSBitmapImageRep, _ y: NSBitmapImageRep) -> CGFloat {
            var most: CGFloat = 0
            for (top, bottom) in bands {
                for py in stride(from: Int(CGFloat(top) * scale), to: Int(CGFloat(bottom) * scale), by: 2) {
                    for px in stride(from: 0, to: Int(width * scale), by: 2) {
                        // Weighed by how much of each pixel is drawn: a clear one's color means nothing.
                        guard let p = x.colorAt(x: px, y: py), let q = y.colorAt(x: px, y: py) else { continue }
                        let (pa, qa) = (p.alphaComponent, q.alphaComponent)
                        most = max(most, abs(p.redComponent * pa - q.redComponent * qa), abs(p.greenComponent * pa - q.greenComponent * qa),
                                   abs(p.blueComponent * pa - q.blueComponent * qa), abs(pa - qa))
                    }
                }
            }
            return most
        }
        for i in 1..<frames.count {
            let step = jump(frames[i - 1].1, frames[i].1)
            #expect(step < 0.25, "\(label): \(frames[i - 1].0) → \(frames[i].0) jumps \(step)")
        }
        // The same share looks the same going either way.
        for (i, j) in [(1, 7), (2, 6), (3, 5), (2, 10), (4, 12)] {
            #expect(jump(frames[i].1, frames[j].1) < 0.08, "\(label): \(frames[i].0) differs going back")
        }
    }

    /// Where a capture helper running with screen recording waits for requests: the test host has none of its own.
    /// `scripts`-free on purpose: it's a tool for looking, run by hand beside the test.
    nonisolated static var screenRequests: URL { shots.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("screen-requests") }
    nonisolated private static var testDisplay: Bool {
        StayBehind.showsWindows && ProcessInfo.processInfo.environment["ZZ_TEST_DISPLAY"] == "1"
    }

    nonisolated static var canCaptureWindows: Bool {
        if testDisplay { return true }
        guard StayBehind.showsWindows else { return false }
        let alive = screenRequests.appendingPathComponent("watcher.alive")
        guard let date = (try? FileManager.default.attributesOfItem(atPath: alive.path))?[.modificationDate] as? Date else { return false }
        return Date().timeIntervalSince(date) < 3
    }

    /// `rect` of the screen as the window server composites it, with only `windows` in it: glass and all, and nothing
    /// of anyone else's.
    static func screen(_ windows: [NSWindow], around rect: NSRect, name: String) async throws -> NSBitmapImageRep {
        let main = try #require(NSScreen.screens.first)
        let out = shots.appendingPathComponent("screen-\(name).png")
        try? FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: out)
        if testDisplay {
            let bounds = CGRect(x: rect.minX, y: main.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
            let image = try SidebarIconsShots.picture(ids: windows.map(\.windowNumber), in: bounds)
            try #require(PageScreenshot.png(image, scale: main.backingScaleFactor)).write(to: out)
            return NSBitmapImageRep(cgImage: image)
        }
        let request: [String: Any] = ["ids": windows.map(\.windowNumber), "rect": [rect.minX, main.frame.maxY - rect.maxY, rect.width, rect.height],
                                      "out": out.path, "scale": main.backingScaleFactor]
        try JSONSerialization.data(withJSONObject: request).write(to: screenRequests.appendingPathComponent("\(name).req"))
        let asked = Date()
        while !FileManager.default.fileExists(atPath: out.path) {
            if let error = try? String(contentsOfFile: out.path + ".err", encoding: .utf8) { Issue.record("\(name): \(error)"); break }
            if Date().timeIntervalSince(asked) > 10 { Issue.record("\(name): no capture"); break }
            try await Task.sleep(for: .milliseconds(10))
        }
        return try #require(NSBitmapImageRep(data: Data(contentsOf: out)))
    }

    /// WindowServer changes the shadow with the window's appearance. Draw that frame's shadow alone over the
    /// backdrop so a square of glass or page outside the corner still fails, even at rest.
    private func shadowedBackdrop(_ backdrop: CGImage, under window: NSWindow, around rect: NSRect) throws -> NSBitmapImageRep {
        let main = try #require(NSScreen.screens.first)
        let bounds = CGRect(x: rect.minX, y: main.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
        let shadow = try SidebarIconsShots.picture(ids: [window.windowNumber], in: bounds, options: .onlyShadows)
        try #require(shadow.width == backdrop.width && shadow.height == backdrop.height)
        let context = try #require(CGContext(data: nil, width: backdrop.width, height: backdrop.height, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: backdrop.colorSpace ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let area = CGRect(x: 0, y: 0, width: backdrop.width, height: backdrop.height)
        context.draw(backdrop, in: area)
        context.draw(shadow, in: area)
        return NSBitmapImageRep(cgImage: try #require(context.makeImage()))
    }

    /// On screen, every corner stays as round as at rest through a swipe (#649).
    @Test(.enabled(if: SpaceSwipeShots.canCaptureWindows, "Needs ZZ_SHOW_TEST_WINDOWS=1 and a dedicated test display or capture helper"), arguments: [7, 8, 6])
    func cornersStayRoundOnScreen(_ index: Int) async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let (label, a, b) = Self.cases[index]
        let here = try make(a), there = try make(b)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (side, space) in [(a, here), (b, there)] where side.tabs {
            let tab = Tab(url: nil, title: "Page", spaceID: space.id)
            manager.adopt([tab], in: space.id)
            manager.select(tab)
        }
        manager.switchToSpace(here.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 80, y: 120, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        let backdrop = Self.backdrop(under: window)
        defer { backdrop.close() }
        // On screen for real, under whatever app is in front, for the window server to composite with its glass.
        window.orderFront(nil)
        backdrop.order(.below, relativeTo: window.windowNumber)
        StayBehind.reveal(backdrop)
        StayBehind.reveal(window)
        window.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        try await Task.sleep(for: .seconds(1.5))
        let inset: CGFloat = 30
        let around = window.frame.insetBy(dx: -inset, dy: -inset)
        let behind = try await Self.screen([backdrop], around: around, name: "\(label)-behind")
        let background = try #require(behind.cgImage)
        // Check the capture: the backdrop's lines are there.
        #expect(Set((0..<40).compactMap { behind.colorAt(x: 10, y: $0 * 4)?.redComponent }.map { $0 > 0.5 }).count == 2, "the capture is blank")
        let radius = PageCardView.attachedRadius(in: window)
        var misses: [String] = []
        @discardableResult
        func corners(_ frame: String) async throws -> (image: NSBitmapImageRep, reference: NSBitmapImageRep) {
            CATransaction.flush()
            try await Task.sleep(for: .milliseconds(60))
            let rep = try await Self.screen([window, backdrop], around: around, name: "\(label)-\(frame)")
            let reference = try shadowedBackdrop(background, under: window, around: around)
            try #require(rep.pixelsWide == reference.pixelsWide && rep.pixelsHigh == reference.pixelsHigh)
            let scale = CGFloat(rep.pixelsWide) / around.width
            // Each corner's middle, in points from the capture's top left.
            let w = window.frame.width, h = window.frame.height
            let middles = [("top left", inset + radius, inset + radius, -1.0, -1.0), ("top right", inset + w - radius, inset + radius, 1.0, -1.0),
                           ("bottom left", inset + radius, inset + h - radius, -1.0, 1.0), ("bottom right", inset + w - radius, inset + h - radius, 1.0, 1.0)]
            for (name, cx, cy, sx, sy) in middles {
                var off = 0
                for dy in stride(from: CGFloat(0), through: radius, by: 0.5) {
                    for dx in stride(from: CGFloat(0), through: radius, by: 0.5) where (dx * dx + dy * dy).squareRoot() > radius + 2 {
                        let x = Int((cx + sx * dx) * scale), y = Int((cy + sy * dy) * scale)
                        guard let p = rep.colorAt(x: x, y: y), let q = reference.colorAt(x: x, y: y) else { off += 1; continue }
                        let d = max(abs(p.redComponent - q.redComponent), abs(p.greenComponent - q.greenComponent), abs(p.blueComponent - q.blueComponent))
                        if d > 0.12 { off += 1 }
                    }
                }
                if off > 0 { misses.append("\(frame) \(name): \(off) points drawn past the corner") }
            }
            // Where the page meets the sidebar, its corners stay round as at rest: just inside them, the window's own
            // color shows, as just beside them in the sidebar, never a page cut square.
            let page = controller.root.convert(controller.root.card.frame, to: nil)
            let edge = controller.root.convert(controller.root.sidebarContainer.frame, to: nil).maxX
            for (name, y) in [("page top", inset + h - page.maxY + 1.5), ("page bottom", inset + h - page.minY - 1.5)] {
                guard let inside = rep.colorAt(x: Int((inset + edge + 1.5) * scale), y: Int(y * scale)),
                      let beside = rep.colorAt(x: Int((inset + edge - 4) * scale), y: Int(y * scale)) else { continue }
                let d = max(abs(inside.redComponent - beside.redComponent), abs(inside.greenComponent - beside.greenComponent), abs(inside.blueComponent - beside.blueComponent))
                if d > 0.12 { misses.append("\(frame) \(name): a square corner where the page meets the sidebar") }
            }
            return (rep, reference)
        }
        try await corners("rest")
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        var at: CGFloat = 0
        for share in [0.3, 0.5, 0.7, 1.0] as [CGFloat] {
            try pull(sidebar, from: at, to: share)
            at = share
            sidebar.layoutSubtreeIfNeeded()
            try await corners(String(format: "%03d", Int(share * 100)))
        }
        try await Task.sleep(for: .milliseconds(400))
        let held = try await corners("held")
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        try await Task.sleep(for: .seconds(1.5))
        let settled = try await corners("settled")
        // On screen, glass and all, letting go at the end changes next to nothing: the window's buttons, the page.
        let padding = Int(inset * CGFloat(held.image.pixelsWide) / around.width)
        let differ = Self.differ(held.image, settled.image, shadows: (padding, held.reference, settled.reference))
        if differ > 0.01 { misses.append("held at the end differs on screen from settled in \(Int(differ * 1000))‰ of the pixels") }
        #expect(misses.isEmpty, "\(label): \(misses)")
    }

    /// See-through spaces in each light and dark, and solid ones, with no page over the window's middle.
    private static let glassBlends: [(String, Side, Side)] = {
        let dark = Side(name: "Dark", clear: true, color: .peach, light: false, tabs: false) { $0.translucency = 1; $0.appearance = "dark"; $0.tint = 0.07 }
        let light = Side(name: "Light", clear: true, color: .sky, light: true, tabs: false) { $0.translucency = 1; $0.appearance = "light"; $0.tint = 0.07 }
        let solidLight = Side(name: "Green", clear: false, color: .sage, light: true, tabs: false) { $0.brightness = 0.465; $0.appearance = "light" }
        let solidDark = Side(name: "Ink", clear: false, color: .ink, light: false, tabs: false) { $0.appearance = "dark" }
        return [("glass-dark-light", dark, light), ("glass-light-dark", light, dark), ("glass-dark-solid", dark, solidLight),
                ("solid-glass-dark", solidLight, dark), ("glass-light-solid", light, solidDark), ("solid-glass-light", solidDark, light)]
    }()

    /// On screen, glass and all, the window's surface blends from one space's to the next with the fingers in every
    /// combination of glass, solid, light and dark: no frame jumps more than its step of the swipe brings, the same
    /// place looks the same coming back over halfway, and letting go carries on smoothly to where it lands. The glass
    /// is drawn in one light or dark at a time, so turning it at once showed as the whole window going from dark gray
    /// to light gray in one frame mid-swipe.
    @Test(.enabled(if: SpaceSwipeShots.canCaptureWindows, "Needs ZZ_SHOW_TEST_WINDOWS=1 and a dedicated test display or capture helper"), arguments: 0..<6)
    func theGlassBlendsWithTheFingers(_ index: Int) async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let (label, a, b) = Self.glassBlends[index]
        let here = try make(a), there = try make(b)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        manager.switchToSpace(here.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 80, y: 120, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        let backdrop = Self.backdrop(under: window)
        defer { backdrop.close() }
        window.orderFront(nil)
        backdrop.order(.below, relativeTo: window.windowNumber)
        StayBehind.reveal(backdrop)
        StayBehind.reveal(window)
        window.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        try await Task.sleep(for: .seconds(1.5))
        let around = window.frame
        // Two patches of bare window: low in the sidebar, under its rows, and a corner of the empty page.
        let patches = [NSRect(x: 30, y: 430, width: 150, height: 150), NSRect(x: 850, y: 470, width: 160, height: 150)]
        func surface(_ name: String) async throws -> [CGFloat] {
            CATransaction.flush()
            try await Task.sleep(for: .milliseconds(50))
            let rep = try await Self.screen([window, backdrop], around: around, name: "\(label)-\(name)")
            let scale = CGFloat(rep.pixelsWide) / around.width
            return patches.flatMap { patch -> [CGFloat] in
                var sum: [CGFloat] = [0, 0, 0], n: CGFloat = 0
                for y in stride(from: patch.minY, to: patch.maxY, by: 3) {
                    for x in stride(from: patch.minX, to: patch.maxX, by: 3) {
                        guard let c = rep.colorAt(x: Int(x * scale), y: Int(y * scale))?.usingColorSpace(.sRGB) else { continue }
                        sum[0] += c.redComponent; sum[1] += c.greenComponent; sum[2] += c.blueComponent; n += 1
                    }
                }
                return sum.map { $0 / max(n, 1) }
            }
        }
        func apart(_ x: [CGFloat], _ y: [CGFloat]) -> CGFloat { zip(x, y).map { abs($0 - $1) }.max() ?? 0 }
        let width = sidebar.bounds.width
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        var at: CGFloat = 0
        func go(_ share: CGFloat) throws {
            while abs(share * width - at) > 0.5 {
                let step = max(-20, min(20, share * width - at))
                _ = sidebar.handleSwipe(try #require(scroll(-Double(step), phase: 2)))
                at += step
            }
            sidebar.layoutSubtreeIfNeeded()
        }
        let path: [CGFloat] = [0, 0.1, 0.2, 0.3, 0.4, 0.45, 0.5, 0.55, 0.6, 0.7, 0.8, 0.9, 0.95, 0.8, 0.6, 0.55, 0.5, 0.45, 0.4, 0.5, 0.6]
        var frames: [(CGFloat, [CGFloat])] = []
        for (n, share) in path.enumerated() {
            try go(share)
            frames.append((share, try await surface(String(format: "%02d-%03d", n, Int(share * 100)))))
        }
        var misses: [String] = []
        let range = max(apart(frames[0].1, frames[12].1), 0.02)
        for i in 1..<frames.count {
            let step = apart(frames[i - 1].1, frames[i].1), allowed = range * abs(frames[i].0 - frames[i - 1].0) * 2.5 + 0.025
            if step > allowed { misses.append(String(format: "%.2f → %.2f moves %.3f (allowed %.3f of %.3f)", frames[i - 1].0, frames[i].0, step, allowed, range)) }
        }
        for (i, j) in [(8, 14), (7, 15), (6, 16), (5, 17), (4, 18), (6, 19), (8, 20)] {
            let off = apart(frames[i].1, frames[j].1)
            if off > 0.03 { misses.append(String(format: "%.2f differs coming back by %.3f", frames[i].0, off)) }
        }
        // Let go near the end: it lands on the next space, each frame on from the one before, ending as the held end
        // did. (Let go earlier, the landing runs faster than pictures can be taken of it.)
        try go(0.95)
        let held = try await surface("held")
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        var landing: [[CGFloat]] = [held]
        for n in 0..<8 { landing.append(try await surface("land-\(n)")) }
        try await Task.sleep(for: .seconds(1))
        landing.append(try await surface("settled"))
        for i in 1..<landing.count {
            let step = apart(landing[i - 1], landing[i])
            if step > range * 0.15 + 0.025 { misses.append(String(format: "landing frame %d jumps %.3f", i, step)) }
        }
        let end = apart(landing.last!, frames[12].1)
        if end > range * 0.1 + 0.03 { misses.append(String(format: "settled differs from the held end by %.3f", end)) }
        #expect(misses.isEmpty, "\(label) (range \(range)): \(misses)")
    }

    /// Capture on the display's own cadence, even while the main thread is handling the gesture.
    nonisolated private final class Recorder: NSObject {
        typealias Frames = AsyncThrowingStream<(Double, CGImage), Error>
        let windows: [Int]
        let rect: CGRect
        let output: Frames.Continuation

        init(windows: [Int], rect: CGRect, output: Frames.Continuation) {
            self.windows = windows
            self.rect = rect
            self.output = output
        }

        @objc func tick(_ link: CADisplayLink) {
            guard !Thread.current.isCancelled else { return }
            do {
                let time = CACurrentMediaTime()
                let image = try SidebarIconsShots.picture(ids: windows, in: rect, options: .nominalResolution)
                output.yield((time, image))
            } catch {
                output.finish(throwing: error)
            }
        }
    }

    private static func captureFrames(_ windows: [NSWindow], in rect: CGRect, seconds: Double,
                                      during: () async throws -> Void) async throws -> [(Double, CGImage)] {
        let (stream, output) = Recorder.Frames.makeStream()
        let recorder = Recorder(windows: windows.map(\.windowNumber), rect: rect, output: output)
        let screen = try #require(windows.first?.screen)
        // Created on the main thread for this screen, then used only by the recording thread.
        nonisolated(unsafe) let link = screen.displayLink(target: recorder, selector: #selector(Recorder.tick(_:)))
        let thread = Thread {
            link.add(to: .current, forMode: .default)
            defer {
                link.invalidate()
                output.finish()
            }
            let deadline = Date().addingTimeInterval(seconds + 10)
            while !Thread.current.isCancelled && Date() < deadline {
                autoreleasepool { _ = RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(0.1)) }
            }
        }
        thread.qualityOfService = .userInitiated
        thread.start()
        defer { thread.cancel() }
        var frames: [(Double, CGImage)] = []
        var end: Double?
        for try await (time, image) in stream {
            frames.append((time, image))
            let first = frames[0].0
            if let end {
                if time >= end { return frames }
            } else if time - first >= 0.15 {
                try await during()
                end = max(first + seconds, CACurrentMediaTime() + 0.5)
            }
        }
        try Task.checkCancellation()
        Issue.record("The test display stopped recording during the swipe after \(frames.count) frames.")
        return []
    }

    /// Write only after the gesture. The release checks compare these capture times with the finger lift.
    @concurrent nonisolated private static func save(_ frames: [(Double, CGImage)], to out: URL) async throws {
        var first: Data?
        var changed = false
        for (index, frame) in frames.enumerated() {
            try autoreleasepool {
                let file = URL(fileURLWithPath: String(format: "%@-%03d.png", out.path, index))
                let data = try #require(PageScreenshot.png(frame.1, scale: 1))
                if index == 0 { first = data } else if !changed { changed = data != first }
                try data.write(to: file)
            }
        }
        #expect(changed, "\(out.lastPathComponent): the capture never changed during the swipe")
        // A previous recording on a faster display can have more frames.
        for i in frames.count... {
            let file = String(format: "%@-%03d.png", out.path, i)
            guard FileManager.default.fileExists(atPath: file) else { break }
            try FileManager.default.removeItem(atPath: file)
        }
        let times = frames.map { String($0.0) }.joined(separator: " ")
        try times.write(to: out.appendingPathExtension("done"), atomically: true, encoding: .utf8)
    }

    /// WindowServer frames before, during and after a swipe, from just the browser and its backdrop.
    static func record(_ windows: [NSWindow], around rect: NSRect, seconds: Double, name: String,
                       during: () async throws -> Void) async throws -> [NSBitmapImageRep] {
        let main = try #require(NSScreen.screens.first)
        let out = shots.appendingPathComponent("rec-\(name)")
        try? FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        for suffix in [".started", ".done"] { try? FileManager.default.removeItem(atPath: out.path + suffix) }
        if testDisplay {
            let bounds = CGRect(x: rect.minX, y: main.frame.maxY - rect.maxY, width: rect.width, height: rect.height)
            let frames = try await captureFrames(windows, in: bounds, seconds: seconds, during: during)
            guard !frames.isEmpty else { return [] }
            try await save(frames, to: out)
            return frames.map { NSBitmapImageRep(cgImage: $0.1) }
        }
        let request: [String: Any] = ["ids": windows.map(\.windowNumber), "rect": [rect.minX, main.frame.maxY - rect.maxY, rect.width, rect.height],
                                      "out": out.path, "scale": 1.0, "record": seconds]
        try JSONSerialization.data(withJSONObject: request).write(to: screenRequests.appendingPathComponent("rec-\(name).req"))
        let asked = Date()
        while !FileManager.default.fileExists(atPath: out.path + ".started") {
            if Date().timeIntervalSince(asked) > 10 { Issue.record("\(name): the recording didn't start"); return [] }
            try await Task.sleep(for: .milliseconds(10))
        }
        try await Task.sleep(for: .milliseconds(150))
        try await during()
        while !FileManager.default.fileExists(atPath: out.path + ".done") {
            if Date().timeIntervalSince(asked) > seconds + 30 { Issue.record("\(name): the recording didn't finish"); return [] }
            try await Task.sleep(for: .milliseconds(50))
        }
        var frames: [NSBitmapImageRep] = []
        for i in 0... {
            let file = String(format: "%@-%03d.png", out.path, i)
            guard let data = FileManager.default.contents(atPath: file), let rep = NSBitmapImageRep(data: data) else { break }
            frames.append(rep)
        }
        return frames
    }

    private static let releases: [(String, Side, Side)] = {
        let dark = Side(name: "Dark", clear: true, color: .slate, light: false, tabs: true) { $0.translucency = 1; $0.appearance = "dark" }
        let light = Side(name: "Light", clear: true, color: .slate, light: true, tabs: true) { $0.translucency = 1; $0.appearance = "light" }
        let solid = Side(name: "Green", clear: false, color: .sage, light: true, tabs: true) { $0.brightness = 0.465; $0.appearance = "light" }
        let ink = Side(name: "Ink", clear: false, color: .ink, light: false, tabs: true) { $0.appearance = "dark" }
        return [("dark-light", dark, light), ("light-dark", light, dark), ("dark-solid", dark, solid), ("solid-dark", solid, dark), ("solid-ink", solid, ink)]
    }()

    /// Letting go of a swipe, nothing in the sidebar shows for a single frame: no button, icon or row is drawn one
    /// way for one frame and another before and after it. Recorded on screen, every frame, from just before the
    /// fingers lift until the switch has landed.
    @Test(.enabled(if: SpaceSwipeShots.canCaptureWindows, "Needs ZZ_SHOW_TEST_WINDOWS=1 and a dedicated test display or capture helper"), arguments: 0..<5)
    func lettingGoNeverFlashes(_ index: Int) async throws {
        try await checkRelease(index, widened: false)
    }

    @Test(.enabled(if: SpaceSwipeShots.canCaptureWindows, "Needs a dedicated test display or capture helper"), arguments: 0..<5)
    func releasingOverTheWidenedSidebarNeverFlashes(_ index: Int) async throws {
        try await checkRelease(index, widened: true)
    }

    private func checkRelease(_ index: Int, widened: Bool) async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let (name, a, b) = Self.releases[index]
        // Restoring a folded window can seed the preference for all subsequent windows.
        let defaults = BrowserRootView.defaults, key = SidebarClosedForm.defaultsKey
        let saved = defaults.object(forKey: key)
        defer { defaults.set(saved, forKey: key) }
        let label = widened ? "widened-\(name)" : name
        let here = try make(a), there = try make(b)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (n, space) in [here, there].enumerated() {
            // Each space on a page of its own, so the address changes with the space.
            let tabs = (0..<3).map { Tab(url: URL(string: "https://\(["first", "second"][n])-\($0).invalid/"), title: "Page \(n)-\($0)", spaceID: space.id) }
            manager.adopt(tabs, in: space.id)
            manager.select(tabs[0])
        }
        manager.switchToSpace(here.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 80, y: 120, width: 1100, height: 700),
                                                 sidebarVisible: true, sidebarFolded: widened)
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        let backdrop = Self.backdrop(under: window)
        defer { backdrop.close() }
        window.orderFront(nil)
        backdrop.order(.below, relativeTo: window.windowNumber)
        StayBehind.reveal(backdrop)
        StayBehind.reveal(window)
        window.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        let root = controller.root
        if widened {
            root.debugEdgePointer(NSPoint(x: root.sidebarOnRight ? root.bounds.maxX - 20 : 20, y: root.bounds.midY))
            root.reveal(true)
        }
        defer { if widened { root.debugEdgePointer(nil) } }
        try await Task.sleep(for: .seconds(1.5))
        if widened { try #require(root.columnState == .widened) }
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        try pull(sidebar, from: 0, to: 0.7)
        sidebar.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(300))
        let column = sidebar.convert(sidebar.bounds, to: nil)
        // The sidebar's column, in screen points.
        let rect = NSRect(x: window.frame.minX + column.minX, y: window.frame.minY + column.minY, width: column.width, height: column.height)
        let frames = try await Self.record([window, backdrop], around: rect, seconds: 1.2, name: label) {
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        }
        #expect(manager.currentSpaceID == there.id, "\(label): didn't land")
        if widened { #expect(root.columnState == .widened) }
        #expect(frames.count > 12, "\(label): only \(frames.count) frames")
        // How far apart two frames are in a band of the column: the mean of each 8-point cell's biggest change.
        let bands: [(String, ClosedRange<CGFloat>)] = [("buttons", 0...80), ("list", 80...(column.height - 40)), ("dots", (column.height - 40)...column.height)]
        func apart(_ x: NSBitmapImageRep, _ y: NSBitmapImageRep, _ band: ClosedRange<CGFloat>) -> CGFloat {
            let scale = CGFloat(x.pixelsWide) / column.width
            var most: CGFloat = 0
            for py in stride(from: Int(band.lowerBound * scale), to: min(x.pixelsHigh, Int(band.upperBound * scale)), by: 2) {
                for px in stride(from: 0, to: x.pixelsWide, by: 2) {
                    guard let p = x.colorAt(x: px, y: py), let q = y.colorAt(x: px, y: py) else { continue }
                    most = max(most, abs(p.redComponent - q.redComponent), abs(p.greenComponent - q.greenComponent), abs(p.blueComponent - q.blueComponent))
                }
            }
            return most
        }
        var flashes: [String] = []
        if frames.count > 2 {
            for i in 1..<(frames.count - 1) {
                for (name, band) in bands {
                    // Drawn one way for this frame alone: far from the frames either side, which are close to each other.
                    let before = apart(frames[i - 1], frames[i], band), after = apart(frames[i], frames[i + 1], band)
                    let across = apart(frames[i - 1], frames[i + 1], band)
                    let flash = min(before, after) - across
                    if flash > 0.2 { flashes.append(String(format: "%@ frame %d: %.2f (%.2f, %.2f, across %.2f)", name, i, flash, before, after, across)) }
                }
            }
        }
        #expect(flashes.isEmpty, "\(label): \(flashes)")
    }

    /// A quick flick lands everything together: the buttons, the address and the dots reach their new look no later
    /// than the lists settle, nothing changes after, and no frame stands out from those either side. Recorded on
    /// screen, every frame, from a flick of real scroll events a few milliseconds apart.
    @Test(.enabled(if: SpaceSwipeShots.canCaptureWindows, "Needs ZZ_SHOW_TEST_WINDOWS=1 and a dedicated test display or capture helper"), arguments: [0, 1, 4])
    func aFlickLandsAllAtOnce(_ index: Int) async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let (label, a, b) = Self.releases[index]
        let here = try make(a), there = try make(b)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (n, space) in [here, there].enumerated() {
            // Pages that don't load, so only the flick changes the sidebar: no spinner, no stop turning to reload.
            let tab = Tab(url: nil, title: "Page \(n)", spaceID: space.id)
            manager.adopt([tab], in: space.id)
            manager.select(tab)
        }
        manager.switchToSpace(here.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 80, y: 120, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        let backdrop = Self.backdrop(under: window)
        defer { backdrop.close() }
        window.orderFront(nil)
        backdrop.order(.below, relativeTo: window.windowNumber)
        StayBehind.reveal(backdrop)
        StayBehind.reveal(window)
        window.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        try await Task.sleep(for: .seconds(1.5))
        let column = sidebar.convert(sidebar.bounds, to: nil)
        let rect = NSRect(x: window.frame.minX + column.minX, y: window.frame.minY + column.minY, width: column.width, height: column.height)
        let width = sidebar.bounds.width
        let frames = try await Self.record([window, backdrop], around: rect, seconds: 1.0, name: "\(label)-flick") {
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
            // Across the sidebar in about 50 ms, an event every 8: about four widths a second.
            for _ in 0..<6 {
                _ = sidebar.handleSwipe(try #require(scroll(-Double(width * 0.09), phase: 2)))
                try await Task.sleep(for: .milliseconds(8))
            }
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        }
        #expect(manager.currentSpaceID == there.id, "\(label): didn't land")
        #expect(frames.count > 12, "\(label): only \(frames.count) frames")
        guard frames.count > 2 else { return }
        func apart(_ x: NSBitmapImageRep, _ y: NSBitmapImageRep, _ rows: ClosedRange<CGFloat>, from left: CGFloat = 0) -> CGFloat {
            let scale = CGFloat(x.pixelsWide) / column.width
            var most: CGFloat = 0
            for py in stride(from: Int(rows.lowerBound * scale), to: min(x.pixelsHigh, Int(rows.upperBound * scale)), by: 2) {
                for px in stride(from: Int(left * scale), to: x.pixelsWide, by: 2) {
                    guard let p = x.colorAt(x: px, y: py), let q = y.colorAt(x: px, y: py) else { continue }
                    most = max(most, abs(p.redComponent - q.redComponent), abs(p.greenComponent - q.greenComponent), abs(p.blueComponent - q.blueComponent))
                }
            }
            return most
        }
        let list: ClosedRange<CGFloat> = 90...(column.height - 50)
        let controls: [(String, ClosedRange<CGFloat>, CGFloat)] = [("buttons", 0...34, 80), ("address", 40...80, 0), ("dots", (column.height - 40)...column.height, 0)]
        // The last frame the lists still move in, and the last each control still changes in.
        func last(_ rows: ClosedRange<CGFloat>, from left: CGFloat = 0) -> Int {
            (1..<frames.count).last { apart(frames[$0 - 1], frames[$0], rows, from: left) > 0.04 } ?? 0
        }
        let settled = last(list)
        var late: [String] = [], flashes: [String] = []
        for (name, rows, left) in controls {
            let done = last(rows, from: left)
            func arrives(_ rows: ClosedRange<CGFloat>, from left: CGFloat = 0, within share: CGFloat) -> Int {
                let off = frames.map { apart($0, frames[frames.count - 1], rows, from: left) }
                let most = off.max() ?? 0
                return (0..<frames.count).first { i in off[i...].allSatisfy { $0 <= most * share } } ?? 0
            }
            // All but there (within a tenth of the way) by the time the lists are.
            let there = arrives(rows, from: left, within: 0.1), listsThere = arrives(list, within: 0.1)
            if there > listsThere + 1 { late.append("\(name) gets there at frame \(there), the lists at \(listsThere)") }
            if done > settled + 1 { late.append("\(name) changes at frame \(done), the lists settle at \(settled)") }
            for i in 1..<(frames.count - 1) {
                let before = apart(frames[i - 1], frames[i], rows, from: left), after = apart(frames[i], frames[i + 1], rows, from: left)
                let across = apart(frames[i - 1], frames[i + 1], rows, from: left)
                let flash = min(before, after) - across
                if flash > 0.2 { flashes.append(String(format: "%@ frame %d: %.2f", name, i, flash)) }
            }
        }
        #expect(late.isEmpty, "\(label): \(late)")
        #expect(flashes.isEmpty, "\(label): \(flashes)")
    }

    /// The address belongs to its space, as the rows do: mid-swipe each space's field shows its own page and is drawn
    /// where its list is, the one coming in beside the one going out; called off, only the window's own again; landed,
    /// the new space's, with nothing changing in the tabs until then.
    @Test func theAddressSlidesWithItsSpace() throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let here = try make(Self.releases[0].1), there = try make(Self.releases[0].2)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (name, space) in [("here", here), ("there", there)] {
            let tab = Tab(url: URL(string: "https://\(name).invalid/"), title: name, spaceID: space.id)
            manager.adopt([tab], in: space.id)
            manager.select(tab)
        }
        manager.switchToSpace(here.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        let selected = manager.selectedTab
        func check(_ when: String) {
            for (name, space) in [("here", here), ("there", there)] {
                guard let field = sidebar.debugAddress(of: space.id) else { Issue.record("\(when): no field shows \(name)"); continue }
                #expect(field.text.contains(name), "\(when): \(name)'s field shows \(field.text)")
                if let list = sidebar.debugListX(of: space.id) {
                    #expect(abs(list - field.x) < 1, "\(when): \(name)'s field at \(field.x), its list at \(list)")
                }
            }
        }
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        var done: CGFloat = 0
        for share: CGFloat in [0.2, 0.5, 0.8, 0.98] {
            try pull(sidebar, from: done, to: share)
            done = share
            check("at \(share)")
        }
        #expect(manager.selectedTab === selected && manager.currentSpaceID == here.id)
        // Back and let go near where it started: called off.
        var at = 0.98 * sidebar.bounds.width
        while at > 20 {
            _ = sidebar.handleSwipe(try #require(scroll(20, phase: 2)))
            at -= 20
        }
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        #expect(manager.currentSpaceID == here.id)
        #expect(sidebar.debugAddress(of: here.id)?.text.contains("here") == true)
        // The other field, if it's still there, is out of sight with its list, a whole sidebar over.
        #expect(sidebar.debugAddress(of: there.id).map { abs($0.x) >= sidebar.bounds.width - 1 } ?? true, "called off, the other field still shows")
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        try pull(sidebar, from: 0, to: 0.7)
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        check("landing")
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        #expect(manager.currentSpaceID == there.id)
        #expect(sidebar.debugAddress(of: there.id).map { $0.text.contains("there") && abs($0.x) < 0.5 } == true, "landed")
        #expect(sidebar.debugAddress(of: here.id).map { abs($0.x) >= sidebar.bounds.width - 1 } ?? true, "landed, the old field still shows")
    }

    /// With the bar above the page, a tabbed space's card slides in under the bar, as an empty space's page does: back,
    /// forward, the address and the extensions stay over it mid-swipe and as it lands (#731).
    @Test(arguments: [AddressBarPlace.always, .autohide])
    func theBarAboveThePageStaysOverTheCards(_ place: AddressBarPlace) throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let was = BrowserRootView.addressBarPlace
        defer { BrowserRootView.addressBarPlace = was }
        BrowserRootView.addressBarPlace = place
        let here = try make(Self.releases[0].1), there = try make(Self.releases[0].2)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (name, space) in [("here", here), ("there", there)] {
            let tab = Tab(url: URL(string: "https://\(name).invalid/"), title: name, spaceID: space.id)
            manager.adopt([tab], in: space.id)
            manager.select(tab)
        }
        manager.switchToSpace(here.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
        defer { controller.window?.close() }
        controller.placeAddress()
        controller.window?.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar, root = controller.root
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        try #require(!root.topBar.isHidden, "\(place): no bar above the page")
        func check(_ when: String) {
            let order = { (view: NSView) in root.subviews.firstIndex(of: view) ?? -1 }
            let bar = order(root.topBar)
            for page in [root.swipeIncoming, root.swipeLeaving] where !page.isHidden {
                #expect(page.superview === root && order(page) < bar, "\(place) \(when): a card over the bar")
                #expect(order(page) > order(root.card), "\(place) \(when): a card under the live page")
            }
        }
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        var done: CGFloat = 0
        for share: CGFloat in [0.2, 0.5, 0.8] {
            try pull(sidebar, from: done, to: share)
            done = share
            #expect(!root.swipeIncoming.isHidden && root.swipeIncoming.shownTab != nil, "\(place) at \(share): no card coming in")
            check("at \(share)")
        }
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        check("landing")
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        #expect(manager.currentSpaceID == there.id)
    }

    /// On every frame from the fingers lifting till well after the lists settle, each field shows its own space's page
    /// and the field at rest is the page of the space you're in, with its back and forward: a slow swipe, a quick
    /// flick and one called off. The sidebar's own field never shows the page of the space that's leaving.
    @Test func noFrameShowsAnotherSpacesAddress() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let here = try make(Self.releases[0].1), there = try make(Self.releases[0].2)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (name, space) in [("here", here), ("there", there)] {
            let tab = Tab(url: URL(string: "https://\(name).invalid/"), title: name, spaceID: space.id)
            manager.adopt([tab], in: space.id)
            manager.select(tab)
        }
        manager.switchToSpace(here.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 80, y: 120, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        window.orderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        try await Task.sleep(for: .seconds(1))
        let width = Double(sidebar.bounds.width)
        let names = [here.id: "here", there.id: "there"]
        var misses: [String] = []
        final class Looks: NSObject {
            var look: () -> Void = {}
            @objc func tick(_ link: CADisplayLink) { look() }
        }
        let looks = Looks()
        let link = try #require(window.contentView).displayLink(target: looks, selector: #selector(Looks.tick(_:)))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        func swipe(_ label: String, _ shares: [Double], direction: Double, lands: UUID) async throws {
            var frames = 0
            looks.look = {}
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
            var last = 0.0
            for share in shares {
                try await Task.sleep(for: .milliseconds(8))
                let to = share * width * direction
                _ = sidebar.handleSwipe(try #require(scroll(-(to - last), phase: 2)))
                last = to
            }
            try await Task.sleep(for: .milliseconds(8))
            // Each time the switch puts what it has on screen, before the window tells the bar the new page.
            controller.debugBeforeSpaceFlush = {
                for (space, name) in names {
                    guard let field = sidebar.debugAddress(of: space) else { continue }
                    if !field.text.contains(name) { misses.append("\(label) as the switch shows: \(name)'s field shows \(field.text)") }
                }
            }
            // From the frame the fingers lift on.
            looks.look = {
                frames += 1
                for (space, name) in names {
                    guard let field = sidebar.debugAddress(of: space) else { continue }
                    if !field.text.contains(name) { misses.append("\(label) frame \(frames): \(name)'s field shows \(field.text)") }
                }
                // The field at rest is the space you're in.
                if let current = sidebar.currentSpaceID, let field = sidebar.debugAddress(of: current), abs(field.x) < 0.5,
                   let name = names[current], !field.text.contains(name) {
                    misses.append("\(label) frame \(frames): the field at rest shows \(field.text) in \(name)")
                }
            }
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
            try await Task.sleep(for: .seconds(1.8))
            looks.look = {}
            #expect(manager.currentSpaceID == lands, "\(label)")
            let tab = try #require(manager.selectedTab)
            #expect(sidebar.debugAddress(of: lands).map { $0.text.contains(names[lands] ?? "?") && abs($0.x) < 0.5 } == true, "\(label): settled")
            #expect(sidebar.backButton.isEnabled == tab.canGoBackOrReturn && sidebar.forwardButton.isEnabled == tab.canGoForward, "\(label): buttons")
            #expect(frames > 60, "\(label): only \(frames) frames looked at")
        }
        try await swipe("slow", (1...80).map { 0.8 * Double($0) / 80 }, direction: 1, lands: there.id)
        try await swipe("flick", (1...6).map { 0.6 * Double($0) / 6 }, direction: -1, lands: here.id)
        try await swipe("called off", (1...20).map { 0.2 * Double($0) / 20 }, direction: 1, lands: here.id)
        #expect(misses.isEmpty, "\(misses.prefix(8))")
    }

    /// The frames the screen shows while a swipe runs and lands, as the app's display link sees them: every one on
    /// time, slow fingers and a quick flick alike, with the window on screen.
    @Test(arguments: [0, 1, 4])
    func aSwipeKeepsTheFrameRate(_ index: Int) async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let (label, a, b) = Self.releases[index]
        let here = try make(a), there = try make(b)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (n, space) in [here, there].enumerated() {
            let tabs = (0..<6).map { Tab(url: URL(string: "https://\(["first", "second"][n])-\($0).invalid/"), title: "Page \(n)-\($0)", spaceID: space.id) }
            manager.adopt(tabs, in: space.id)
            manager.select(tabs[0])
        }
        manager.switchToSpace(here.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 80, y: 120, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        window.orderFront(nil)
        StayBehind.reveal(window)
        window.contentView?.layoutSubtreeIfNeeded()
        let size = controller.root.card.frame.size
        for space in [here, there] { for tab in manager.tabs(in: space.id) { tab.debugUseSnapshot(Self.pagePicture(size)) } }
        let sidebar = controller.sidebar
        try await Task.sleep(for: .seconds(1.5))
        let width = Double(sidebar.bounds.width)
        let ticks = Ticks()
        let link = try #require(window.contentView).displayLink(target: ticks, selector: #selector(Ticks.tick(_:)))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        try await Task.sleep(for: .milliseconds(100))
        var moves: [Double] = [], work: [Double] = []
        // Events every 8 ms, as a trackpad sends them: `shares` of the sidebar's width, then the fingers lift.
        func swipe(_ shares: [Double], direction: Double) async throws -> (began: CFTimeInterval, lifted: CFTimeInterval, ended: CFTimeInterval) {
            let began = CACurrentMediaTime()
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
            var last = 0.0
            for share in shares {
                try await Task.sleep(for: .milliseconds(8))
                let to = share * width * direction
                let event = try #require(scroll(-(to - last), phase: 2))
                let start = CACurrentMediaTime(), cpu = Ticks.mainCPU()
                _ = sidebar.handleSwipe(event)
                moves.append((CACurrentMediaTime() - start) * 1000)
                work.append((Ticks.mainCPU() - cpu) * 1000)
                last = to
            }
            try await Task.sleep(for: .milliseconds(8))
            let lifted = CACurrentMediaTime()
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
            // Until it has landed and settled.
            try await Task.sleep(for: .milliseconds(700))
            return (began, lifted, CACurrentMediaTime())
        }
        // The test host's own pace, with nothing moving, to judge the rest by.
        let idleBegan = CACurrentMediaTime()
        for _ in 0..<96 { try await Task.sleep(for: .milliseconds(8)) }
        let idleEnded = CACurrentMediaTime()
        let idle = (began: idleBegan, lifted: idleEnded, ended: idleEnded)
        // Slow fingers over 0.8 s, then a flick back across in 50 ms.
        let slow = try await swipe((1...96).map { 0.9 * Double($0) / 96 }, direction: 1)
        let flick = try await swipe((1...6).map { 0.6 * Double($0) / 6 }, direction: -1)
        var report: [String] = [], misses: [String] = []
        let frame = ticks.frame * 1000
        for (name, span) in [("idle", idle), ("slow", slow), ("flick", flick)] {
            for (part, from, to) in [("moving", span.began, span.lifted), ("landing", span.lifted, span.ended)] where to > from {
                let seen = zip(ticks.times, ticks.cpu).filter { $0.0 >= from && $0.0 <= to }
                let times = seen.map(\.0)
                let pairs = zip(times, times.dropFirst()).map { ($0, ($1 - $0) * 1000) }
                // The main thread's own work between two frames: a frame missed while it worked, the app's doing.
                let busy = zip(seen, seen.dropFirst()).map { ($1.1 - $0.1) * 1000 }
                let gaps = pairs.map(\.1).sorted()
                guard !gaps.isEmpty else { Issue.record("\(label) \(name) \(part): no frames"); continue }
                let late = pairs.filter { $0.1 > frame * 1.5 }
                report.append(String(format: "%@ %@ %@: %d frames, p50 %.1f, p95 %.1f, max %.1f ms, %d over 1.5×", label, name, part, gaps.count,
                                     gaps[gaps.count / 2], gaps[Int(Double(gaps.count) * 0.95)], gaps.last ?? 0, late.count))
                // Never a stall, moving or landing: a frame missed now and then the test host misses on its own too
                // (`idle`), and more with other tests running beside it. A long gap the main thread spent working is
                // the app's; one it spent waiting for a busy Mac's CPU is the test host's. A page coming back into the
                // window used to hold a landing for a quarter second (`BrowserWindowController.prepareMove`): a hang
                // fails either way.
                guard name != "idle" else { continue }
                let stalls = zip(pairs, busy).filter { pair, work in (pair.1 > frame * 3.5 && work > frame * 3) || pair.1 > 150 }
                if !stalls.isEmpty {
                    misses.append("\(name) \(part): \(stalls.map { pair, work in String(format: "%.0f ms (%.0f busy) at %.0f", pair.1, work, (pair.0 - span.began) * 1000) })")
                }
            }
        }
        let sortedMoves = moves.sorted()
        report.append(String(format: "%@ per move %.2f/%.2f/%.1f ms", label, sortedMoves[sortedMoves.count / 2], sortedMoves[Int(Double(sortedMoves.count) * 0.95)], sortedMoves.last ?? 0))
        let sortedWork = work.sorted()
        let p90 = sortedWork[Int(Double(sortedWork.count) * 0.9)]
        report.append(String(format: "%@ per move CPU %.2f/%.2f/%.1f ms", label, sortedWork[sortedWork.count / 2], p90, sortedWork.last ?? 0))
        print("FRAMES " + report.joined(separator: "; "))
        // Every move well inside a frame of the main thread's own time; it takes about a millisecond.
        if p90 > frame * 0.5 { misses.append(String(format: "moves take %.1f ms of CPU at p90", p90)) }
        #expect(misses.isEmpty, "\(label): \(misses)")
    }

    /// Frame pacing seen by the main thread: a display link's ticks while a swipe runs.
    final class Ticks: NSObject {
        var times: [CFTimeInterval] = []
        /// The main thread's CPU time at each frame.
        var cpu: [CFTimeInterval] = []
        /// How long a frame is on this display.
        var frame: CFTimeInterval = 1.0 / 120
        @objc func tick(_ link: CADisplayLink) {
            times.append(link.timestamp)
            cpu.append(Self.mainCPU())
            if link.duration > 0 { frame = link.duration }
        }
        /// The CPU time this thread has had, in seconds: called on the main thread, the main thread's own work.
        static func mainCPU() -> CFTimeInterval { Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)) / 1e9 }
    }

    /// A page's picture as one read from disk is: pixels, at the screen's scale, not yet made ready to draw.
    static func pagePicture(_ size: NSSize) -> NSImage {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let context = CGContext(data: nil, width: Int(size.width * scale), height: Int(size.height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
        context.setFillColor(NSColor.white.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.setFillColor(NSColor.systemBlue.cgColor)
        context.fill(CGRect(x: 80, y: 80, width: context.width / 2, height: 120))
        let data = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
        return NSImage(data: data)!
    }

    /// Runs the run loop till `time`, in media time.
    static func spin(until time: CFTimeInterval) {
        while CACurrentMediaTime() < time { RunLoop.current.run(until: Date().addingTimeInterval(0.001)) }
    }

    /// One swipe's times on the main thread, in milliseconds.
    struct SwipeTimes {
        var first: Double, median: Double, p95: Double, most: Double, release: Double, toMotion: Double
        var line: String { String(format: "first %.1f, per move %.2f/%.2f/%.1f, release %.1f, to motion %.1f", first, median, p95, most, release, toMotion) }
    }

    /// A swipe fed as the trackpad sends it, an event every 120th of a second, then let go: each event's work on the
    /// main thread, layout and commit included, stays far under a frame, and the landing sets off the moment the
    /// fingers lift. Three swipes, the first after the window opens, the others after a second's rest (#649, #650).
    @Test(arguments: ProcessInfo.processInfo.environment["ZZ_ONE"].flatMap(Int.init).map { [$0] } ?? [7, 6, 1, 2, 9, 10])
    func aSwipeKeepsUpWithTheFingers(_ index: Int) async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        // Other windows in this test process also draw ahead. Measure only this case.
        SwipeAhead.steps = 0
        SwipeAhead.longestStep = 0
        SwipeAhead.longestAt = ""

        // The last from one empty page to another with Search on the empty page on, twelve favorites under it (#1035).
        let searches = index == 10
        let (label, a, b) = index == 9 ? ("tabs-split", Self.cases[6].1, Self.cases[6].2) : searches ? ("search-search", Self.cases[0].1, Self.cases[0].2) : Self.cases[index]
        let here = try make(a), there = try make(b)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let showedSearch = EmptyPageOptions.showsSearch
        if searches { EmptyPageOptions.showsSearch = true }
        defer { if searches { EmptyPageOptions.showsSearch = showedSearch } }
        let kept = searches ? (0..<12).map { Library.shared.addFavorite(url: URL(string: "http://127.0.0.1:9/\($0)")!, title: "Favorite \($0)", icon: nil, in: Library.shared.profileID(ofSpace: here.id)) } : []
        defer { kept.forEach { Library.shared.removeBookmark($0.id) } }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (side, space) in [(a, here), (b, there)] where side.tabs {
            let tab = Tab(url: nil, title: "Page", spaceID: space.id)
            manager.adopt([tab], in: space.id)
            manager.select(tab)
            if index == 9, space.id == there.id {
                let other = Tab(url: nil, title: "Other", spaceID: space.id)
                manager.adopt([other], in: space.id)
                manager.makeSplit(tab, with: other)
            }
        }
        manager.switchToSpace(here.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 80, y: 120, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        window.orderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        // Pages with pictures the size of the page, as a real page has.
        let size = controller.root.card.frame.size
        for space in [here, there] {
            for tab in manager.tabs(in: space.id) {
                tab.debugUseSnapshot(Self.pagePicture(size))
            }
        }
        let sidebar = controller.sidebar
        // At rest the main queue runs, as the app's does: what's put off till then (the swap after a switch, the
        // neighbors filled ahead, pictures made ready) happens there, not in the next swipe.
        try await Task.sleep(for: .seconds(1.5))
        // What the window's layers hold drawn, at rest before the first swipe.
        func drawn(_ layer: CALayer) -> Double {
            let own = layer.contents == nil ? 0 : Double(layer.bounds.width * layer.bounds.height * layer.contentsScale * layer.contentsScale * 4)
            return own + (layer.sublayers ?? []).reduce(0) { $0 + drawn($1) }
        }
        let drawnMB = (window.contentView?.superview?.layer).map(drawn).map { $0 / 1_048_576 } ?? 0
        // The main thread's own time, so other test processes taking its CPU don't count against the swipe.
        let clock = MainThreadTime()
        defer { clock.stop() }
        func swipe(_ direction: Double) throws -> SwipeTimes {
            var costs: [Double] = []
            func send(_ dx: Double, phase: Int64) throws {
                let event = try #require(scroll(dx, phase: phase))
                let start = clock.now
                _ = sidebar.handleSwipe(event)
                window.contentView?.layoutSubtreeIfNeeded()
                CATransaction.flush()
                costs.append((clock.now - start) * 1000)
            }
            let begun = CACurrentMediaTime()
            try send(0, phase: 1)
            // Across, back over halfway and across again, as unsure fingers do: 1.4 s of events.
            let width = Double(sidebar.bounds.width)
            let steps = 168
            var last = 0.0
            for i in 1...steps {
                let t = Double(i) / Double(steps)
                let share = t < 0.5 ? 0.9 * t * 2 : t < 0.75 ? 0.9 - 0.5 * (t - 0.5) * 4 : 0.4 + 0.55 * (t - 0.75) * 4
                let to = share * width * direction
                try send(-(to - last), phase: 2)
                last = to
                let due = begun + Double(i) / 120
                Self.spin(until: due)
            }
            let lifted = CACurrentMediaTime()
            try send(0, phase: 4)
            // When the list coming in started moving, on the render server's clock.
            // The later of the list coming in and the page, each on the render server's clock.
            let list = sidebar.debugLandingBegan, page = controller.root.debugPageLandingBegan
            let motion = list.flatMap { list in page.map { (max(list, $0) - lifted) * 1000 } } ?? -1
            let following = costs.dropFirst(4).dropLast().sorted()
            let times = SwipeTimes(first: costs.prefix(4).max() ?? 0, median: following[following.count / 2],
                                   p95: following[Int(Double(following.count) * 0.95)], most: following.last ?? 0,
                                   release: costs.last ?? 0, toMotion: motion)
            return times
        }
        let cold = try swipe(1)
        try await Task.sleep(for: .seconds(1.2))
        let back = try swipe(-1)
        try await Task.sleep(for: .seconds(1.2))
        let again = try swipe(1)
        try await Task.sleep(for: .seconds(1.2))
        let line = String(format: "drawn %.1f MB; ", drawnMB) + "\(label): cold \(cold.line); warm \(back.line); warm \(again.line); drawn ahead in \(SwipeAhead.steps) steps, longest \(String(format: "%.1f", SwipeAhead.longestStep * 1000)) ms at \(SwipeAhead.longestAt)"
        // What's drawn ahead while the window is still never holds the main thread for long at a time.
        #expect(SwipeAhead.longestStep < 0.008, "\(line)")
        print("SWIPE PACING " + line)
        try? line.write(to: Self.shots.deletingLastPathComponent().appendingPathComponent("pacing-\(label).txt"), atomically: true, encoding: .utf8)
        #expect(manager.currentSpaceID == there.id, "\(label): landed")
        for times in [cold, back, again] {
            #expect(times.p95 < 4, "\(line)")
            // The landing sets off at once, whatever the switch has to do after.
            #expect(times.toMotion >= 0 && times.toMotion < 8, "\(line)")
        }
    }

    /// A trackpad event as macOS sends it: `phase` 1 began, 2 changed, 4 ended, 128 may begin; `momentum` 1 began,
    /// 2 continuing, 3 ended, with no phase.
    private func gesture(_ dx: Double, phase: Int64 = 0, momentum: Int64 = 0) -> NSEvent? {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(dx), wheel3: 0) else { return nil }
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: dx)
        cg.timestamp = CGEventTimestamp(DispatchTime.now().uptimeNanoseconds)
        return NSEvent(cgEvent: cg)
    }

    /// Swipes in a row, as quick fingers make them, each starting while the last is still landing: every one moves a
    /// space, the way it goes, picked up from wherever the window is, with no jump; at the first or last space a swipe
    /// gives a little and comes back, and nothing is left stuck (#650).
    @Test func swipesInARowEachMoveASpace() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let colors: [SpaceColor] = [.sky, .ink, .sage, .peach]
        var spaces: [SpaceInfo] = []
        for (i, color) in colors.enumerated() {
            var space = Library.shared.addSpace(name: "Run \(i)", color: color)
            space.brightness = 0.3 + 0.15 * Double(i)
            Library.shared.setLook(space)
            spaces.append(try #require(Library.shared.space(space.id)))
        }
        defer { spaces.forEach { Library.shared.removeSpace($0.id) }; HoverHold.release() }
        let manager = TabManager(spaceID: spaces[0].id)
        defer { manager.invalidate() }
        for space in spaces {
            let tab = Tab(url: nil, title: space.name, spaceID: space.id)
            manager.adopt([tab], in: space.id)
            manager.select(tab)
        }
        manager.switchToSpace(spaces[0].id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 80, y: 120, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        window.orderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        let size = controller.root.card.frame.size
        for space in spaces { manager.selectedTab(in: space.id)?.debugUseSnapshot(Self.pagePicture(size)) }
        let sidebar = controller.sidebar, root = controller.root
        try await Task.sleep(for: .seconds(1.5))
        let width = Double(sidebar.bounds.width)
        // Where each space's list and page are drawn, every few milliseconds: none may leap between two looks.
        var lastList: [UUID: CGFloat] = [:], lastPage: [UUID: CGFloat] = [:]
        var jumps: [String] = []
        var lastLook = CACurrentMediaTime()
        func look(_ when: String) {
            CATransaction.flush()
            // A look long after the last (the main thread busy with a switch) can't tell a jump from fast motion.
            let now = CACurrentMediaTime(), judged = now - lastLook < 0.03
            lastLook = now
            for space in spaces {
                // Its page: the live one while its space is the one in front and no picture shows it.
                let tab = try? #require(manager.selectedTab(in: space.id))
                let page = tab.flatMap { root.debugPageX(of: $0.id) } ?? (manager.currentSpaceID == space.id ? root.debugPageSlide : nil)
                if let list = sidebar.debugListX(of: space.id) {
                    if judged, let before = lastList[space.id], abs(list - before) > width * 0.45 { jumps.append("\(when): \(space.name) list \(Int(before)) → \(Int(list))") }
                    lastList[space.id] = list
                } else { lastList[space.id] = nil }
                if let page {
                    if judged, let before = lastPage[space.id], abs(page - before) > Double(root.card.frame.width) * 0.45 { jumps.append("\(when): \(space.name) page \(Int(before)) → \(Int(page))") }
                    lastPage[space.id] = page
                } else { lastPage[space.id] = nil }
            }
        }
        // Waits as the app does between events, the main queue running, looking every few milliseconds.
        func wait(_ seconds: Double, _ when: String) async throws {
            let until = CACurrentMediaTime() + seconds
            while CACurrentMediaTime() < until {
                try await Task.sleep(for: .milliseconds(6))
                look(when)
            }
        }
        /// A quick flick: fingers down, a few fast moves, lifted, then the glide macOS sends after, cut short when
        /// `cut` (the next flick's fingers come down).
        func flick(_ direction: Double, moves: Int = 5, step: Double = 45, glide: Int = 6, _ name: String) async throws {
            _ = sidebar.handleSwipe(try #require(gesture(0, phase: 128)))
            _ = sidebar.handleSwipe(try #require(gesture(0, phase: 1)))
            for i in 0..<moves {
                _ = sidebar.handleSwipe(try #require(gesture(-step * direction, phase: 2)))
                try await wait(0.008, "\(name) move \(i)")
            }
            _ = sidebar.handleSwipe(try #require(gesture(0, phase: 4)))
            look("\(name) lift")
            for i in 0..<glide {
                _ = sidebar.handleSwipe(try #require(gesture(-20 * direction, momentum: i == 0 ? 1 : 2)))
                try await wait(0.008, "\(name) glide \(i)")
            }
            _ = sidebar.handleSwipe(try #require(gesture(0, momentum: 3)))
        }
        let index = { spaces.firstIndex { $0.id == manager.currentSpaceID } ?? -1 }

        // Three flicks to the right, each while the last lands: three spaces along.
        for n in 0..<3 {
            try await flick(1, "right \(n)")
            try await wait(0.03, "right \(n) after")
        }
        try await wait(1.2, "settling")
        #expect(index() == 3, "three flicks in a row went \(index()) spaces")
        // At the last space another flick gives a little and comes back.
        try await flick(1, "past the last")
        try await wait(1.2, "back from the end")
        #expect(index() == 3)
        // One way and straight back the other while it lands: where it started.
        try await flick(-1, "left")
        try await wait(0.03, "left after")
        try await flick(1, "back right")
        try await wait(1.2, "settling again")
        #expect(index() == 3, "a flick back mid-landing came home")
        // Short quick flicks, the next one's fingers down the moment the glide starts: one space each.
        for n in 0..<3 {
            try await flick(-1, moves: 3, step: 30, glide: 1, "short \(n)")
        }
        // Long enough for the last page to have drawn, which the picture over it waits for (two seconds at most).
        try await wait(2.5, "after short flicks")
        #expect(index() == 0, "three short flicks went to \(index())")
        let home = try #require(manager.selectedTab(in: spaces[0].id))
        #expect(abs(sidebar.debugListX(of: spaces[0].id) ?? 99) < 0.5 && abs(root.debugPageSlide) < 0.5 && root.debugPageX(of: home.id) == nil,
                "rests home")
        #expect(sidebar.debugSwipeState == "idle" || sidebar.debugSwipeState == "finished", "left \(sidebar.debugSwipeState)")
        #expect(jumps.isEmpty, "\(jumps)")
    }
}

/// Letting go of a space swipe, the window goes straight from the last swipe frame into the landing or the spring
/// back: no frame between shows either space at rest, the page or the empty page alone, or anything the frames either
/// side don't. Recorded on screen, every frame, the whole window.
@MainActor
@Suite(.serialized)
struct SpaceSwipeReleaseFrames {
    private struct Case {
        var name: String
        var fromPage: Bool
        var toPage: Bool
        var share: Double
        var steps: Int = 24
        var floating = false
        /// A live page (Settings) rather than a picture, and the empty card's own page served before the swipe.
        var live = false
        /// The whole gesture as a trackpad flick sends it, 120 events a second with its glide (`DebugBridge.flick`).
        var trackpad = false
        var lands: Bool { share >= 0.5 || steps <= 6 || trackpad }
    }

    private static let cases: [Case] = [
        Case(name: "page-empty", fromPage: true, toPage: false, share: 0.7),
        Case(name: "empty-page", fromPage: false, toPage: true, share: 0.7),
        Case(name: "page-page", fromPage: true, toPage: true, share: 0.7),
        Case(name: "empty-empty", fromPage: false, toPage: false, share: 0.7),
        Case(name: "page-empty-off", fromPage: true, toPage: false, share: 0.25),
        Case(name: "empty-page-off", fromPage: false, toPage: true, share: 0.25),
        Case(name: "page-empty-flick", fromPage: true, toPage: false, share: 0.45, steps: 5),
        Case(name: "empty-page-flick", fromPage: false, toPage: true, share: 0.45, steps: 5),
        Case(name: "page-empty-floating", fromPage: true, toPage: false, share: 0.7, floating: true),
        Case(name: "empty-page-floating", fromPage: false, toPage: true, share: 0.7, floating: true),
        Case(name: "page-empty-off-floating", fromPage: true, toPage: false, share: 0.25, floating: true),
        Case(name: "live-page-empty", fromPage: true, toPage: false, share: 0.7, live: true),
        Case(name: "live-empty-page", fromPage: false, toPage: true, share: 0.7, live: true),
        Case(name: "live-page-empty-flick", fromPage: true, toPage: false, share: 0.45, steps: 5, live: true),
        Case(name: "live-empty-page-flick", fromPage: false, toPage: true, share: 0.45, steps: 5, live: true),
        Case(name: "live-page-empty-floating", fromPage: true, toPage: false, share: 0.7, floating: true, live: true),
        Case(name: "live-page-empty-off", fromPage: true, toPage: false, share: 0.25, live: true),
        Case(name: "live-empty-page-off", fromPage: false, toPage: true, share: 0.25, live: true),
        Case(name: "tp-page-empty", fromPage: true, toPage: false, share: 0, trackpad: true),
        Case(name: "tp-empty-page", fromPage: false, toPage: true, share: 0, trackpad: true),
        Case(name: "tp-live-page-empty", fromPage: true, toPage: false, share: 0, live: true, trackpad: true),
        Case(name: "tp-live-empty-page", fromPage: false, toPage: true, share: 0, live: true, trackpad: true),
        Case(name: "tp-live-page-empty-floating", fromPage: true, toPage: false, share: 0, floating: true, live: true, trackpad: true),
        Case(name: "tp-live-page-page", fromPage: true, toPage: true, share: 0, live: true, trackpad: true),
    ]

    /// Where the gesture is: a point on screen, top-left origin, as a trackpad's events carry it.
    private static var at = CGPoint.zero

    private func gesture(_ dx: Double, phase: Int64 = 0, momentum: Int64 = 0) -> NSEvent? {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(dx.rounded()), wheel3: 0) else { return nil }
        cg.location = Self.at
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventMomentumPhase, value: momentum)
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
        cg.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: dx)
        cg.timestamp = CGEventTimestamp(DispatchTime.now().uptimeNanoseconds)
        return NSEvent(cgEvent: cg)
    }

    /// Each frame participates in several comparisons. Read its colors once and keep
    /// only the three samples surrounding the frame being checked.
    private static func sample(_ image: NSBitmapImageRep) throws -> [SIMD3<Double>] {
        try autoreleasepool {
            var pixels: [SIMD3<Double>] = []
            pixels.reserveCapacity(((image.pixelsWide + 2) / 3) * ((image.pixelsHigh + 2) / 3))
            for y in stride(from: 0, to: image.pixelsHigh, by: 3) {
                for x in stride(from: 0, to: image.pixelsWide, by: 3) {
                    guard let p = image.colorAt(x: x, y: y) else { throw CocoaError(.fileReadCorruptFile) }
                    pixels.append(SIMD3(p.redComponent, p.greenComponent, p.blueComponent))
                }
            }
            return pixels
        }
    }

    /// The share of sampled pixels that differ visibly between two frames.
    private static func apart(_ a: [SIMD3<Double>], _ b: [SIMD3<Double>]) -> Double {
        guard !a.isEmpty, a.count == b.count else { return 1 }
        var off = 0
        for i in a.indices {
            let d = a[i] - b[i]
            if max(abs(d.x), abs(d.y), abs(d.z)) > 0.1 { off += 1 }
        }
        return Double(off) / Double(a.count)
    }

    @Test(.enabled(if: SpaceSwipeShots.canCaptureWindows, "Needs ZZ_SHOW_TEST_WINDOWS=1 and a dedicated test display or capture helper"), arguments: ProcessInfo.processInfo.environment["ZZ_ONE"].flatMap(Int.init).map { [$0] } ?? Array(0..<24))
    func lettingGoDrawsNoFrameBetween(_ index: Int) async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let test = Self.cases[index]
        var school = Library.shared.addSpace(name: "School", color: .ink)
        school.appearance = "dark"
        Library.shared.setLook(school)
        var fun = Library.shared.addSpace(name: "Fun", color: .sky)
        fun.translucency = 1
        fun.appearance = "light"
        Library.shared.setLook(fun)
        let here = try #require(Library.shared.space(school.id)), there = try #require(Library.shared.space(fun.id))
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (page, space) in [(test.fromPage, here), (test.toPage, there)] where page {
            if test.live {
                manager.select(manager.newTab(url: SettingsPage.url(for: .appearance), spaceID: space.id))
                continue
            }
            let tabs = (0..<3).map { Tab(url: nil, title: "\(space.name) \($0)", spaceID: space.id) }
            manager.adopt(tabs, in: space.id)
            manager.select(tabs[0])
        }
        // Live: the empty space shown first, so its served page is there from before, as after using the window.
        manager.switchToSpace(test.live && test.fromPage ? there.id : here.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 80, y: 120, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        let backdrop = SpaceSwipeShots.backdrop(under: window)
        defer { backdrop.close() }
        window.orderFront(nil)
        backdrop.order(.below, relativeTo: window.windowNumber)
        StayBehind.reveal(backdrop)
        StayBehind.reveal(window)
        let root = controller.root, sidebar = controller.sidebar
        if test.floating {
            root.setSidebarVisible(false, animated: false)
            root.layoutSubtreeIfNeeded()
            root.reveal(true)
            root.debugEdgePointer(NSPoint(x: root.sidebarContainer.frame.midX, y: root.sidebarContainer.frame.midY))
        }
        defer { if test.floating { root.debugEdgePointer(nil) } }
        window.contentView?.layoutSubtreeIfNeeded()
        let size = root.card.frame.size
        if test.live {
            try await Task.sleep(for: .seconds(1.5))
            if test.fromPage { manager.switchToSpace(here.id) } else { manager.switchToSpace(there.id); try await Task.sleep(for: .seconds(1.5)); manager.switchToSpace(here.id) }
        } else {
            for space in [here, there] { manager.selectedTab(in: space.id)?.debugUseSnapshot(SpaceSwipeShots.pagePicture(size)) }
        }
        try await Task.sleep(for: .seconds(1.5))
        #expect(root.isEmpty == !test.fromPage)
        let width = Double(sidebar.bounds.width)
        // Over the middle of the sidebar, and through the window's own event handling, as the trackpad's events go.
        let middle = window.convertPoint(toScreen: sidebar.convert(NSPoint(x: sidebar.bounds.midX, y: sidebar.bounds.midY), to: nil))
        Self.at = CGPoint(x: middle.x, y: (NSScreen.screens.first?.frame.height ?? 0) - middle.y)
        let send = { (event: NSEvent?) throws in window.sendEvent(try #require(event)) }
        // Fingers down and across to `share`, as the trackpad sends them.
        try send(gesture(0, phase: 128))
        if !test.trackpad { try send(gesture(0, phase: 1)) }
        let step = test.share * width / Double(test.steps)
        // A slow pull is held before letting go; a flick lets go as it moves.
        let slow = test.steps > 6 && !test.trackpad
        let pull = { (count: Int) async throws in
            for _ in 0..<count {
                try send(self.gesture(-step, phase: 2))
                try await Task.sleep(for: .milliseconds(8))
            }
        }
        if slow { try await pull(test.steps); try await Task.sleep(for: .milliseconds(300)) }
        // What the window was asked to draw on each display frame, beside the recording.
        final class Ticks: NSObject {
            var look: () -> Void = {}
            @objc func tick(_ link: CADisplayLink) { look() }
        }
        var log: [String] = []
        let ticks = Ticks()
        ticks.look = {
            let wash = root.debugDrawnWash, glass = root.debugGlass
            let first = wash.wash.first.flatMap { NSColor(cgColor: $0)?.usingColorSpace(.sRGB) }
            log.append(String(format: "%.4f space=%@ wash=%.2f/%.2f op=%.2f glass=%@/%@ dark=%d stacked=%@ over=%@ in=%@ out=%@",
                              CACurrentMediaTime(), manager.currentSpaceID == here.id ? "here" : "there",
                              first?.brightnessComponent ?? -1, first?.alphaComponent ?? -1, wash.opacity,
                              "\(glass["clear"] ?? "")", "\(glass["clearAlpha"] ?? "")", window.effectiveAppearance.isDark ? 1 : 0,
                              "\(glass["stacked"] ?? "")", "\(glass["darkOver"] ?? "")",
                              root.debugSwipeIncoming.map { "\($0.tab == nil ? "empty" : "page")@\(Int($0.frame.minX))" } ?? "-",
                              root.debugSwipeLeaving.map { "\($0.tab == nil ? "empty" : "page")@\(Int($0.frame.minX))" } ?? "-"))
        }
        var lifted = 0.0
        let link = window.contentView!.displayLink(target: ticks, selector: #selector(Ticks.tick(_:)))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        let frames = try await SpaceSwipeShots.record([window, backdrop], around: window.frame, seconds: 1.4, name: "release-\(test.name)") {
            if test.trackpad {
                let start = CACurrentMediaTime()
                for event in DebugBridge.flick(width: width, seconds: 0.4) {
                    while CACurrentMediaTime() < start + event.time { try await Task.sleep(for: .milliseconds(1)) }
                    if event.phase == 4 { lifted = CACurrentMediaTime() }
                    try send(self.gesture(-event.dx, phase: event.phase, momentum: event.momentum))
                }
                return
            }
            if !slow { try await pull(test.steps) }
            lifted = CACurrentMediaTime()
            try send(self.gesture(0, phase: 4))
            // The glide macOS sends after the fingers lift.
            for i in 0..<8 {
                try await Task.sleep(for: .milliseconds(8))
                try send(self.gesture(-step / 2, momentum: i == 0 ? 1 : 2))
            }
            try send(self.gesture(0, momentum: 3))
        }
        try await Task.sleep(for: .seconds(2.5))
        #expect(manager.currentSpaceID == (test.lands ? there.id : here.id), "\(test.name): landed on the wrong space")
        #expect(frames.count > 12, "\(test.name): only \(frames.count) frames")
        guard frames.count > 2 else { return }
        // From the frame the fingers lift on: the recording's times are the same clock as the app's.
        log.append(String(format: "%.4f lift", lifted))
        let times = ((try? String(contentsOf: SpaceSwipeShots.shotsFolder.appendingPathComponent("rec-release-\(test.name).done"), encoding: .utf8)) ?? "")
            .split(separator: " ").compactMap { Double($0) }
        let liftFrame = min(frames.count - 2, times.count == frames.count ? max(1, (times.firstIndex { $0 >= lifted } ?? frames.count) - 1) : 1)
        var flashes: [String] = [], trace: [String] = []
        try #require(frames.allSatisfy { $0.pixelsWide == frames[0].pixelsWide && $0.pixelsHigh == frames[0].pixelsHigh })
        var previous = try Self.sample(frames[liftFrame - 1]), current = try Self.sample(frames[liftFrame])
        for i in liftFrame..<(frames.count - 1) {
            // Drawn one way for this frame alone: far from the frames either side, which are close to each other.
            let next = try Self.sample(frames[i + 1])
            let before = Self.apart(previous, current), after = Self.apart(current, next)
            let across = Self.apart(previous, next)
            previous = current
            current = next
            let flash = min(before, after) - across
            trace.append(String(format: "%d: %.3f %.3f %.3f", i, before, after, across))
            if flash > 0.04 { flashes.append(String(format: "frame %d: %.3f (%.3f, %.3f, across %.3f)", i, flash, before, after, across)) }
        }
        // The window's own color, in the sidebar's column below its rows: it moves on every frame from the first to the
        // last it changes in. Held still for frames and then moving on is the switch's work showing through as a lurch.
        let column = sidebar.convert(sidebar.bounds, to: nil)
        let wash = NSRect(x: column.minX + column.width * 0.25, y: window.frame.height - column.minY - column.height * 0.3,
                          width: column.width * 0.5, height: column.height * 0.15)
        let shades = frames.map { Self.shade($0, in: wash) }
        trace.append("shades " + shades.map { String(format: "%.1f", $0) }.joined(separator: " "))
        // And the page's right side, where the empty page or the page shows: neither shows one look for a single frame.
        let card = root.card.convert(root.card.bounds, to: nil)
        let side = NSRect(x: card.maxX - card.width * 0.2, y: window.frame.height - card.maxY + card.height * 0.6,
                          width: card.width * 0.15, height: card.height * 0.25)
        let pages = frames.map { Self.shade($0, in: side) }
        trace.append("pages " + pages.map { String(format: "%.1f", $0) }.joined(separator: " "))
        for (name, values) in [("color", shades), ("page", pages)] where values.count > 2 {
            for i in liftFrame..<(values.count - 1) {
                let flash = min(abs(values[i] - values[i - 1]), abs(values[i] - values[i + 1])) - abs(values[i + 1] - values[i - 1])
                if flash > 12 { flashes.append(String(format: "the %@ showed %.0f for frame %d alone, between %.0f and %.0f", name, values[i], i, values[i - 1], values[i + 1])) }
            }
        }
        let moving = shades.indices.dropFirst(liftFrame).filter { abs(shades[$0] - shades[$0 - 1]) > 0.5 }
        if let first = moving.first, let last = moving.last {
            if first == last { flashes.append("the color changed in just one frame (\(first))") }
            var still = 0
            for i in (first...last).dropFirst() {
                if abs(shades[i] - shades[i - 1]) <= 0.5 { still += 1; continue }
                if still >= 2, abs(shades[i] - shades[i - 1]) > 4 {
                    flashes.append(String(format: "the color held %d frames, then jumped %.0f at frame %d", still, shades[i] - shades[i - 1], i))
                }
                still = 0
            }
        }
        try? trace.joined(separator: "\n").write(to: SpaceSwipeShots.shotsFolder.appendingPathComponent("release-\(test.name).txt"), atomically: true, encoding: .utf8)
        try? log.joined(separator: "\n").write(to: SpaceSwipeShots.shotsFolder.appendingPathComponent("release-\(test.name).log"), atomically: true, encoding: .utf8)
        #expect(flashes.isEmpty, "\(test.name): \(flashes)")
    }

    /// The mean brightness, 0 to 255, of `rect` (window points, top-left origin) in a frame.
    private static func shade(_ rep: NSBitmapImageRep, in rect: NSRect) -> Double {
        var total = 0.0, count = 0
        for y in stride(from: Int(rect.minY), to: Int(rect.maxY), by: 2) {
            for x in stride(from: Int(rect.minX), to: Int(rect.maxX), by: 2) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                total += (0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent) * 255
                count += 1
            }
        }
        return count > 0 ? total / Double(count) : 0
    }
}

/// Where every wordmark an empty page shows is placed, read from the views at each step of a swipe, a click and a
/// resize: the live one, the swipe's pictures and the served page all sit on the same pixels, every frame.
@MainActor
@Suite(.serialized)
struct WordmarkPlaceTests {
    private func scroll(_ dx: Double, phase: Int64) -> NSEvent? {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(dx), wheel3: 0) else { return nil }
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
        cg.timestamp = CGEventTimestamp(DispatchTime.now().uptimeNanoseconds)
        return NSEvent(cgEvent: cg)
    }

    private static func slid(_ view: NSView) -> CGFloat {
        guard let layer = view.layer else { return 0 }
        return ((layer.presentation() ?? layer).value(forKeyPath: "transform.translation.x") as? NSNumber).map { CGFloat($0.doubleValue) } ?? 0
    }

    private static func opacity(_ view: NSView) -> Float {
        guard let layer = view.layer else { return Float(view.alphaValue) }
        return (layer.presentation() ?? layer).opacity * Float(view.alphaValue)
    }

    /// Each wordmark showing now, in window points, as it's drawn.
    private func marks(_ root: BrowserRootView) -> [(String, NSRect)] {
        var shown: [(String, NSRect)] = []
        let hint = root.emptyHint
        if !hint.isHidden, hint.superview != nil, root.isEmpty, Self.opacity(hint) > 0 {
            shown.append(("live", root.convert(hint.frame, to: nil).offsetBy(dx: Self.slid(hint), dy: 0)))
        }
        for (name, page) in [("incoming", root.swipeIncoming), ("leaving", root.swipeLeaving)]
        where !page.isHidden && page.superview != nil && page.shownTab == nil && Self.opacity(page) > 0 {
            if let frame = page.debugMarkFrame { shown.append((name, frame.offsetBy(dx: Self.slid(page), dy: 0))) }
        }
        return shown
    }

    @Test func everyWordmarkSitsOnTheSamePixels() async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let here = Library.shared.addSpace(name: "Mark One", color: .ink), there = Library.shared.addSpace(name: "Mark Two", color: .ink)
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate(); Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        manager.switchToSpace(here.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 60, y: 80, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window), root = controller.root, sidebar = controller.sidebar
        window.orderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1))
        try #require(root.isEmpty)
        var misses: [String] = []
        var home = NSRect.zero
        func settle() async throws {
            try await Task.sleep(for: .seconds(1.5))
            window.contentView?.layoutSubtreeIfNeeded()
            home = root.convert(root.emptyHint.frame, to: nil)
        }
        func check(_ name: String) {
            for (which, frame) in marks(root) where frame != home {
                misses.append("\(name): the \(which) wordmark at \(NSStringFromRect(frame)), not \(NSStringFromRect(home))")
            }
        }
        func swipe(_ name: String, sign: Double, to share: CGFloat, release: Bool = true) async throws {
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
            var travelled: CGFloat = 0
            while travelled < share * sidebar.bounds.width - 0.5 {
                let step = min(20, share * sidebar.bounds.width - travelled)
                _ = sidebar.handleSwipe(try #require(scroll(sign * Double(step), phase: 2)))
                travelled += step
                check("\(name) at \(Int(travelled))")
                try await Task.sleep(for: .seconds(1.0 / 60))
                check("\(name) drawn at \(Int(travelled))")
            }
            guard release else { return }
            try await Task.sleep(for: .seconds(0.1))
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
            // As the fingers lift: what the switch has put on screen before the window lays out again.
            check("\(name) lifted")
            let lifted = Date()
            for ms in [8, 16, 33, 60, 120, 250, 500, 1000] {
                try await Task.sleep(for: .seconds(max(0, Double(ms) / 1000 - Date().timeIntervalSince(lifted))))
                check("\(name) +\(ms) ms")
            }
        }
        controller.debugBeforeSpaceFlush = { check("switch flush") }
        defer { controller.debugBeforeSpaceFlush = nil }

        try await settle()
        try await swipe("over", sign: -1, to: 0.8)
        #expect(manager.currentSpaceID == there.id)
        // The window made wider: the pictures the next swipe shows were laid out for the old size.
        window.setFrame(NSRect(x: 60, y: 80, width: 1400, height: 700), display: true)
        try await settle()
        try await swipe("back after a resize", sign: 1, to: 0.8)
        #expect(manager.currentSpaceID == here.id)
        window.setFrame(NSRect(x: 60, y: 80, width: 1200, height: 700), display: true)
        try await settle()
        try await swipe("called off", sign: -1, to: 0.3)
        try await settle()
        manager.switchToSpace(there.id)
        check("clicked")
        let clicked = Date()
        for ms in [8, 16, 33, 60, 120, 250, 500] {
            try await Task.sleep(for: .seconds(max(0, Double(ms) / 1000 - Date().timeIntervalSince(clicked))))
            check("clicked +\(ms) ms")
        }
        #expect(misses.isEmpty, "\(misses)")
    }

    /// A switch made some other way while the fingers are still swiping (a click, a shortcut) ends the swipe: no
    /// picture of a space stays over the page, and a resize after it leaves the wordmark in the middle.
    @Test(arguments: [false, true])
    func aSwitchMidSwipeLeavesNoPictureBehind(_ toTabs: Bool) async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let here = Library.shared.addSpace(name: "Mark One", color: .ink), there = Library.shared.addSpace(name: "Mark Two", color: .ink)
        let third = Library.shared.addSpace(name: "Mark Three", color: .ink)
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate(); [here, there, third].forEach { Library.shared.removeSpace($0.id) }; HoverHold.release() }
        if toTabs {
            let tab = Tab(url: nil, title: "Page", spaceID: there.id)
            manager.adopt([tab], in: there.id)
            manager.select(tab)
        }
        manager.switchToSpace(here.id)
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 60, y: 80, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window), root = controller.root, sidebar = controller.sidebar
        window.orderFront(nil)
        window.contentView?.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1))
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        for _ in 0..<6 { _ = sidebar.handleSwipe(try #require(scroll(-20, phase: 2))) }
        try await Task.sleep(for: .seconds(0.1))
        try #require(root.debugSwipeIncoming != nil)
        manager.switchToSpace(third.id)
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        try await Task.sleep(for: .seconds(1.5))
        window.setFrame(NSRect(x: 60, y: 80, width: 1400, height: 700), display: true)
        try await Task.sleep(for: .seconds(4))
        window.contentView?.layoutSubtreeIfNeeded()
        #expect(manager.currentSpaceID == third.id)
        #expect(root.debugSwipeIncoming == nil, "\(String(describing: root.debugSwipeIncoming))")
        #expect(root.debugSwipeLeaving == nil)
        #expect(!root.pagesSlid && !root.debugPagesMoving)
        let home = root.convert(root.emptyHint.frame, to: nil)
        for (which, frame) in marks(root) { #expect(frame == home, "\(which) at \(NSStringFromRect(frame)), not \(NSStringFromRect(home))") }
    }
}

/// Letting go of a space swipe hands its pictures over to the live window with no step: the sidebar's surface and an
/// empty space's wordmark show the same brightness and alpha on every frame of the hand-over as once settled (#736).
@MainActor
@Suite(.serialized)
struct SpaceSwipeHandOver {
    private func scroll(_ dx: Double, phase: Int64) -> NSEvent? {
        guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2, wheel1: 0, wheel2: Int32(dx), wheel3: 0) else { return nil }
        cg.setIntegerValueField(.scrollWheelEventScrollPhase, value: phase)
        cg.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        cg.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: dx)
        cg.timestamp = CGEventTimestamp(DispatchTime.now().uptimeNanoseconds)
        return NSEvent(cgEvent: cg)
    }

    /// Mean luminance and alpha, 0 to 255, of `rect` (window points, top-left origin).
    static func measure(_ rep: NSBitmapImageRep, in rect: NSRect, window: NSWindow) -> (luma: Double, alpha: Double) {
        let scale = CGFloat(rep.pixelsWide) / window.frame.width
        var luma = 0.0, alpha = 0.0, count = 0
        for y in stride(from: Int(rect.minY * scale), to: Int(rect.maxY * scale), by: 1) {
            for x in stride(from: Int(rect.minX * scale), to: Int(rect.maxX * scale), by: 1) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { continue }
                luma += (0.299 * c.redComponent + 0.587 * c.greenComponent + 0.114 * c.blueComponent) * 255
                alpha += c.alphaComponent * 255
                count += 1
            }
        }
        return count > 0 ? (luma / Double(count), alpha / Double(count)) : (0, 0)
    }

    private struct Case {
        var name: String
        var from: SpaceColor
        var fromLight: Bool
        var fromTabs: Bool
        var to: SpaceColor
        var toLight: Bool
        var toTabs: Bool
        var clear = false
    }

    private static let cases: [Case] = [
        Case(name: "light-empty-to-navy-empty", from: .sky, fromLight: true, fromTabs: false, to: .navy, toLight: false, toTabs: false),
        Case(name: "light-tabs-to-navy-tabs", from: .sky, fromLight: true, fromTabs: true, to: .navy, toLight: false, toTabs: true),
        Case(name: "navy-tabs-to-light-empty", from: .navy, fromLight: false, fromTabs: true, to: .sky, toLight: true, toTabs: false),
        Case(name: "glass-empty-to-navy-glass-empty", from: .slate, fromLight: true, fromTabs: false, to: .navy, toLight: false, toTabs: false, clear: true),
    ]

    /// Each effect view the window's glass and the sidebar are drawn with, as the window server is asked to draw it:
    /// which view, where in the window, its kind and look, how strong it and everything above it are.
    static func glassLook(_ root: BrowserRootView) -> [String] {
        let views = root.debugGlassViews + root.sidebarContainer.debugEffectViews
        var lines = views.map { name, view -> String in
            var chain: [String] = [], above: [String] = []
            var parent = view.superview
            while let shown = parent {
                chain.append("\(ObjectIdentifier(shown).hashValue)")
                let strength = (shown.layer?.presentation() ?? shown.layer)?.opacity ?? 1
                if shown.alphaValue != 1 || strength != 1 { above.append("\(type(of: shown)) \(shown.alphaValue)/\(strength)") }
                parent = shown.superview
            }
            var kind = ""
            if let frosted = view as? NSVisualEffectView {
                kind = "material \(frosted.material.rawValue) state \(frosted.state.rawValue) blending \(frosted.blendingMode.rawValue) emphasized \(frosted.isEmphasized)"
            } else if #available(macOS 26.0, *), let glass = view as? NSGlassEffectView {
                kind = "style \(glass.style.rawValue) radius \(glass.cornerRadius) tinted \(glass.tintColor != nil)"
            }
            let layer = view.layer
            let strength = (layer?.presentation() ?? layer)?.opacity ?? 1
            return "\(name) \(ObjectIdentifier(view).hashValue) in \(chain.joined(separator: "/")) at \(NSStringFromRect(view.frame)) hidden \(view.isHidden) "
                + "alpha \(view.alphaValue)/\(strength) look \(view.appearance?.name.rawValue ?? "-") \(kind) rasterized \(layer?.shouldRasterize ?? false) "
                + "animating \(layer?.animationKeys() ?? []) above \(above)"
        }
        lines.append("window opaque \(root.window?.isOpaque ?? true) background \(root.window?.backgroundColor.description ?? "-") wash \(root.debugDrawnWash.opacity)")
        return lines
    }

    /// Between two dark see-through spaces, as Zigzag's own are set up: the glass is the same live effect views, of the
    /// same kind and look, in the same place and at full strength, from before the fingers go down until long after
    /// they lift; nothing is swapped, moved, resized, faded or tinted on the way (#736).
    @Test(arguments: [(true, true), (true, false), (false, true)])
    func theGlassStaysOneLiveSurfaceThroughASwipe(_ tabs: (from: Bool, to: Bool)) async throws {
        guard !Tokens.Motion.reduceMotion, SpaceInfo.hasClearGlass else { return }
        func make(_ name: String, hue: Double, translucency: Double) throws -> SpaceInfo {
            var space = Library.shared.addSpace(name: name, color: .graphite)
            space.appearance = "dark"
            space.hue = hue
            space.brightness = 1
            space.translucency = translucency
            Library.shared.setLook(space)
            return try #require(Library.shared.space(space.id))
        }
        let here = try make("Blue", hue: 0.65, translucency: 1), there = try make("Pink", hue: 0.9, translucency: 0.5)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (has, space) in [(tabs.from, here), (tabs.to, there)] where has {
            let tab = Tab(url: nil, title: "Page", spaceID: space.id)
            manager.adopt([tab], in: space.id)
            manager.select(tab)
        }
        manager.switchToSpace(here.id)
        SpaceFrameView.debugGlassSeen = true
        defer { SpaceFrameView.debugGlassSeen = false }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        window.contentView?.layoutSubtreeIfNeeded()
        let root = controller.root, sidebar = controller.sidebar
        try await Task.sleep(for: .seconds(1.5))
        var looks: [(String, [String])] = [("before", Self.glassLook(root))]
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        var travelled: CGFloat = 0
        while travelled < 0.7 * sidebar.bounds.width {
            _ = sidebar.handleSwipe(try #require(scroll(-20, phase: 2)))
            travelled += 20
            if looks.count == 1 { looks.append(("first move", Self.glassLook(root))) }
        }
        sidebar.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(0.3))
        looks.append(("held", Self.glassLook(root)))
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        looks.append(("lifted", Self.glassLook(root)))
        let lifted = Date()
        for ms in [50.0, 150, 250, 300, 350, 450, 700, 1500] {
            try await Task.sleep(for: .seconds(max(0, ms / 1000 - Date().timeIntervalSince(lifted))))
            looks.append(("\(Int(ms)) ms", Self.glassLook(root)))
        }
        #expect(manager.currentSpaceID == there.id)
        let rest = looks[looks.count - 1].1
        for (when, look) in looks where look != rest {
            let changed = zip(look, rest).filter { $0 != $1 }.map { "\($0.0)\n  settled: \($0.1)" }
            Issue.record("\(when): \(changed.joined(separator: "\n"))")
        }
        for line in rest where line.contains("hidden false") {
            #expect(line.contains("above []"), "\(line)")
            #expect(!line.contains("rasterized true"), "\(line)")
        }
    }

    @Test(arguments: ProcessInfo.processInfo.environment["ZZ_ONE"].flatMap(Int.init).map { [$0] } ?? Array(0..<4))
    func lettingGoHandsOverWithNoStep(_ index: Int) async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let test = Self.cases[index]
        func make(_ name: String, _ color: SpaceColor, light: Bool) throws -> SpaceInfo {
            var space = Library.shared.addSpace(name: name, color: color)
            space.appearance = light ? "light" : "dark"
            if light { space.brightness = 0.12 }
            if test.clear { space.translucency = 0.6 }
            Library.shared.setLook(space)
            return try #require(Library.shared.space(space.id))
        }
        let here = try make("Fun", test.from, light: test.fromLight), there = try make("School", test.to, light: test.toLight)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (tabs, space) in [(test.fromTabs, here), (test.toTabs, there)] where tabs {
            let tab = Tab(url: nil, title: "Page", spaceID: space.id)
            manager.adopt([tab], in: space.id)
            manager.select(tab)
        }
        manager.switchToSpace(here.id)
        // Its glass on as in use, though the window is out of sight.
        SpaceFrameView.debugGlassSeen = true
        defer { SpaceFrameView.debugGlassSeen = false }
        let controller = BrowserWindowController(tabManager: manager, frame: NSRect(x: 0, y: 0, width: 1100, height: 700))
        defer { controller.window?.close() }
        let window = try #require(controller.window)
        if StayBehind.showsWindows {
            window.orderFront(nil)
            StayBehind.reveal(window)
        }
        window.contentView?.layoutSubtreeIfNeeded()
        let root = controller.root, sidebar = controller.sidebar
        for space in [here, there] {
            manager.selectedTab(in: space.id)?.debugUseSnapshot(SpaceSwipeShots.pagePicture(root.card.frame.size))
        }
        try await Task.sleep(for: .seconds(1.5))
        // In window points from the top: the sidebar's surface below its rows, the column's edge beside it where a
        // page's shadow would fall, and the empty card's wordmark.
        let column = sidebar.convert(sidebar.bounds, to: nil), gap = max(4, root.convert(root.card.frame, to: nil).minX - column.maxX)
        let top = { (rect: NSRect) in NSRect(x: rect.minX, y: window.frame.height - rect.maxY, width: rect.width, height: rect.height) }
        let regions: [(String, NSRect)] = [
            ("sidebar", top(NSRect(x: column.minX + column.width * 0.15, y: column.minY + column.height * 0.2, width: column.width * 0.7, height: column.height * 0.25))),
            ("sidebar's edge", top(NSRect(x: column.maxX, y: column.minY + column.height * 0.2, width: gap, height: column.height * 0.6))),
        ] + (test.toTabs ? [] : [("wordmark", top(root.convert(root.emptyHint.frame, to: nil)))])

        /// Swipes from `here` to `there`, lets go, and pictures the window `ms` after the fingers lift.
        func landed(at ms: Double) async throws -> (NSBitmapImageRep?, String) {
            manager.switchToSpace(here.id)
            try await Task.sleep(for: .seconds(1.2))
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
            var travelled: CGFloat = 0
            while travelled < 0.7 * sidebar.bounds.width {
                _ = sidebar.handleSwipe(try #require(scroll(-20, phase: 2)))
                travelled += 20
            }
            sidebar.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .seconds(0.3))
            _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
            let lifted = Date()
            try await Task.sleep(for: .seconds(max(0, ms / 1000 - Date().timeIntervalSince(lifted))))
            let state = "sliding \(root.debugPagesSliding), incoming \(root.debugSwipeIncoming == nil ? "gone" : "shown"), leaving \(root.debugSwipeLeaving == nil ? "gone" : "shown")"
            return (SpaceSwipeShots.picture(window, "handover-\(test.name)-\(ms >= 1500 ? "settled" : String(Int(ms)))"), state)
        }

        let rest = try #require(try await landed(at: 1500).0)
        #expect(manager.currentSpaceID == there.id)
        let settled = regions.map { Self.measure(rest, in: $0.1, window: window) }
        var trace = ["settled " + zip(regions, settled).map { String(format: "%@ %.2f/%.2f", $0.0, $1.luma, $1.alpha) }.joined(separator: ", ")]
        var steps: [String] = []
        // From once the window's color has settled, through the pictures handing over to the live window, to rest.
        for ms in [240.0, 260, 270, 280, 290, 300, 310, 320, 340, 360, 400, 450] {
            let (rep, state) = try await landed(at: ms)
            guard let rep else { steps.append("\(Int(ms)) ms: no picture"); continue }
            var line = String(format: "%3.0f ms", ms)
            for ((name, rect), still) in zip(regions, settled) {
                let now = Self.measure(rep, in: rect, window: window)
                line += String(format: ", %@ %.2f/%.2f", name, now.luma, now.alpha)
                if abs(now.luma - still.luma) > 1 || abs(now.alpha - still.alpha) > 1 {
                    steps.append(String(format: "%.0f ms: the %@ %.2f/%.2f, settled %.2f/%.2f", ms, name, now.luma, now.alpha, still.luma, still.alpha))
                }
            }
            trace.append(line + " (\(state))")
        }
        try? trace.joined(separator: "\n").write(to: SpaceSwipeShots.shotsFolder.appendingPathComponent("handover-\(test.name).txt"), atomically: true, encoding: .utf8)
        #expect(steps.isEmpty, "\(test.name): \(steps)\n\(trace.joined(separator: "\n"))")
    }
}
