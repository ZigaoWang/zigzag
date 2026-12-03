import AppKit
import Testing
@testable import Zigzag

/// A space swipe frame by frame as the window server draws it, written to build/test-logs/shots: the window is one
/// surface whose color blends from one space's to the next, with no strip or line anywhere across it; the lists slide
/// inside their column; a page slides as a card, and an empty space's wordmark fades where it is (#649).
@MainActor
@Suite(.serialized)
struct SpaceSwipeShots {
    private static var shots: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("build/test-logs/shots")
    }

    /// The window as the window server has it, through `screencapture`, which draws what's moving, masked or glass.
    private func capture(_ window: NSWindow, _ name: String) -> NSBitmapImageRep? {
        CATransaction.flush()
        RunLoop.current.run(until: Date().addingTimeInterval(1.0 / 30))
        try? FileManager.default.createDirectory(at: Self.shots, withIntermediateDirectories: true)
        let url = Self.shots.appendingPathComponent("swipe-\(name).png")
        try? FileManager.default.removeItem(at: url)
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-x", "-o", "-l", "\(window.windowNumber)", url.path]
        try? task.run()
        task.waitUntilExit()
        guard let data = try? Data(contentsOf: url) else { return nil }
        return NSBitmapImageRep(data: data)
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
    static func differ(_ a: NSBitmapImageRep, _ b: NSBitmapImageRep) -> Double {
        guard a.pixelsWide == b.pixelsWide, a.pixelsHigh == b.pixelsHigh else { return 1 }
        var off = 0, total = 0
        for y in stride(from: 0, to: a.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: a.pixelsWide, by: 2) {
                guard let p = a.colorAt(x: x, y: y), let q = b.colorAt(x: x, y: y) else { continue }
                total += 1
                let d = max(abs(p.redComponent - q.redComponent), abs(p.greenComponent - q.greenComponent),
                            abs(p.blueComponent - q.blueComponent), abs(p.alphaComponent - q.alphaComponent))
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
            let rep = capture(window, "\(label)-\(frame)")
            // A see-through window's own pixels carry its grain at a thin alpha: pictured, but not read row by row.
            guard !glassy else { return rep }
            guard let rep else { misses.append("\(frame): no capture"); return nil }
            let width = window.frame.width
            let allowed = edges(root, width: width)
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

    /// Back and forth over halfway, nothing in the sidebar's buttons and address jumps: each frame differs from the
    /// one before by no more than the fingers' step brings, and the same place looks the same either way (#649).
    /// Across halfway the buttons' ink turns over a moment of its own, recorded by `inkTurnsOverAMoment`.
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
            // Held there: the buttons' ink turns at halfway over a moment of its own, which `inkTurnsOverAMoment` records.
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            let rep = try #require(capture(window, "\(label)-cross-\(n)-\(Int(share * 100))"))
            frames.append((share, rep))
        }
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        // The rows of buttons and the address above the lists, and the row of buttons and dots under them.
        let scale = CGFloat(frames[0].1.pixelsWide) / window.frame.width
        let bands = [(0, 76), (Int(window.frame.height) - 36, Int(window.frame.height))].map { ($0.0, $0.1) }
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
        for i in 1..<frames.count where (frames[i - 1].0 < 0.5) == (frames[i].0 < 0.5) {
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
    static var screenRequests: URL { shots.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("screen-requests") }
    static var screenHelperRunning: Bool {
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

    /// On the screen itself, every corner of the window stays as round as at rest through a swipe: outside the
    /// window's corner, only what's behind it shows (#649).
    @Test(arguments: [7, 8, 6])
    func cornersStayRoundOnScreen(_ index: Int) async throws {
        // Only with the capture helper beside it (it has the screen recording the test host doesn't).
        guard !Tokens.Motion.reduceMotion, Self.screenHelperRunning else { return }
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
        let around = window.frame.insetBy(dx: -30, dy: -30)
        let behind = try await Self.screen([backdrop], around: around, name: "\(label)-behind")
        // The helper really sees the screen: the backdrop's lines are there.
        #expect(Set((0..<40).compactMap { behind.colorAt(x: 10, y: $0 * 4)?.redComponent }.map { $0 > 0.5 }).count == 2, "the capture is blank")
        let radius = PageCardView.attachedRadius(in: window)
        var misses: [String] = []
        @discardableResult
        func corners(_ frame: String) async throws -> NSBitmapImageRep {
            CATransaction.flush()
            try await Task.sleep(for: .milliseconds(60))
            let rep = try await Self.screen([window, backdrop], around: around, name: "\(label)-\(frame)")
            let scale = CGFloat(rep.pixelsWide) / around.width
            // Each corner's middle, in points from the capture's top left.
            let inset: CGFloat = 30
            let w = window.frame.width, h = window.frame.height
            let middles = [("top left", inset + radius, inset + radius, -1.0, -1.0), ("top right", inset + w - radius, inset + radius, 1.0, -1.0),
                           ("bottom left", inset + radius, inset + h - radius, -1.0, 1.0), ("bottom right", inset + w - radius, inset + h - radius, 1.0, 1.0)]
            for (name, cx, cy, sx, sy) in middles {
                var off = 0
                for dy in stride(from: CGFloat(0), through: radius, by: 0.5) {
                    for dx in stride(from: CGFloat(0), through: radius, by: 0.5) where (dx * dx + dy * dy).squareRoot() > radius + 2 {
                        let x = Int((cx + sx * dx) * scale), y = Int((cy + sy * dy) * scale)
                        guard let p = rep.colorAt(x: x, y: y), let q = behind.colorAt(x: x, y: y) else { continue }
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
            return rep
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
        let differ = Self.differ(held, settled)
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
    @Test(arguments: 0..<6)
    func theGlassBlendsWithTheFingers(_ index: Int) async throws {
        // Only with the capture helper beside it (it has the screen recording the test host doesn't).
        guard !Tokens.Motion.reduceMotion, Self.screenHelperRunning else { return }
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

    /// Every frame the window server shows of `windows` around `rect` for `seconds`, from the capture helper's
    /// recording, started before `during` runs: what a release looks like frame by frame.
    static func record(_ windows: [NSWindow], around rect: NSRect, seconds: Double, name: String,
                       during: () async throws -> Void) async throws -> [NSBitmapImageRep] {
        let main = try #require(NSScreen.screens.first)
        let out = shots.appendingPathComponent("rec-\(name)")
        try? FileManager.default.createDirectory(at: shots, withIntermediateDirectories: true)
        for suffix in [".started", ".done"] { try? FileManager.default.removeItem(atPath: out.path + suffix) }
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
    @Test(arguments: 0..<5)
    func lettingGoNeverFlashes(_ index: Int) async throws {
        guard !Tokens.Motion.reduceMotion, Self.screenHelperRunning else { return }
        let (label, a, b) = Self.releases[index]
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
        // Held at 70%, the address and its buttons already show what the switch lands on: where their marks are
        // against their own ground (the window's color, still blending there) is where they are once it lands.
        if let held = frames.first, let settled = frames.last {
            func marks(_ rep: NSBitmapImageRep) -> [Bool] {
                let scale = CGFloat(rep.pixelsWide) / column.width
                var values: [CGFloat] = []
                // Inside the address's own field, against the field: its text and marks.
                for py in stride(from: Int(46 * scale), to: Int(70 * scale), by: 1) {
                    for px in stride(from: Int(12 * scale), to: Int((column.width - 12) * scale), by: 1) {
                        guard let c = rep.colorAt(x: px, y: py) else { values.append(0); continue }
                        values.append((c.redComponent + c.greenComponent + c.blueComponent) / 3)
                    }
                }
                let ground = values.sorted()[values.count / 2]
                // Half way to its strongest mark, so text on a lighter or darker ground counts the same.
                let strongest = values.map { abs($0 - ground) }.max() ?? 0
                return values.map { abs($0 - ground) > max(0.08, strongest / 2) }
            }
            let a = marks(held), b = marks(settled)
            let differ = Double(zip(a, b).filter { $0 != $1 }.count) / Double(max(1, a.filter { $0 }.count))
            #expect(differ < 0.2, "\(label): the address held at 70% differs from where it lands in \(Int(differ * 100))% of its marks")
        }
    }

    /// Where the buttons' ink turns from one space's to the other's, it turns over a moment, never in one frame:
    /// to dark ink right as the cross-fade starts, to light ink as it ends.
    @Test(arguments: [(0, 0.35, 0.38), (1, 0.62, 0.66)])
    func inkTurnsOverAMoment(_ index: Int, _ from: Double, _ to: Double) async throws {
        guard !Tokens.Motion.reduceMotion, Self.screenHelperRunning else { return }
        let (label, a, b) = Self.releases[index]
        let here = try make(a), there = try make(b)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for space in [here, there] {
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
        window.orderFront(nil)
        backdrop.order(.below, relativeTo: window.windowNumber)
        StayBehind.reveal(backdrop)
        StayBehind.reveal(window)
        window.contentView?.layoutSubtreeIfNeeded()
        let sidebar = controller.sidebar
        try await Task.sleep(for: .seconds(1.5))
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        try pull(sidebar, from: 0, to: CGFloat(from))
        sidebar.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(400))
        let column = sidebar.convert(sidebar.bounds, to: nil)
        let rect = NSRect(x: window.frame.minX + column.minX, y: window.frame.minY + column.minY, width: column.width, height: column.height)
        let frames = try await Self.record([window, backdrop], around: rect, seconds: 0.8, name: "\(label)-ink") {
            try pull(sidebar, from: CGFloat(from), to: CGFloat(to))
        }
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        try await Task.sleep(for: .seconds(1))
        #expect(frames.count > 6, "\(label): only \(frames.count) frames")
        // The row of buttons right of the window's own, frame to frame: the biggest change of any point.
        func apart(_ x: NSBitmapImageRep, _ y: NSBitmapImageRep) -> CGFloat {
            let scale = CGFloat(x.pixelsWide) / column.width
            var most: CGFloat = 0
            for py in stride(from: 0, to: Int(34 * scale), by: 1) {
                for px in stride(from: Int(80 * scale), to: x.pixelsWide, by: 1) {
                    guard let p = x.colorAt(x: px, y: py), let q = y.colorAt(x: px, y: py) else { continue }
                    most = max(most, abs(p.redComponent - q.redComponent), abs(p.greenComponent - q.greenComponent), abs(p.blueComponent - q.blueComponent))
                }
            }
            return most
        }
        guard let first = frames.first, let last = frames.last else { return }
        let whole = apart(first, last)
        #expect(whole > 0.3, "\(label): the ink didn't turn (\(whole))")
        let steps = zip(frames, frames.dropFirst()).map { apart($0, $1) }
        #expect((steps.max() ?? 0) < whole * 0.6, "\(label): turned in one frame, \(steps.map { String(format: "%.2f", $0) })")
    }

    /// Through the middle of a swipe the sidebar's controls are always there: their glyphs, the address's field and
    /// text, the dots, as strong as at either end at every step (never faded out to cross over), changing with the
    /// fingers a little at a time, and held at the end as they are once landed.
    @Test(arguments: 0..<5)
    func theControlsNeverFadeAway(_ index: Int) async throws {
        guard !Tokens.Motion.reduceMotion, Self.screenHelperRunning else { return }
        let (label, a, b) = Self.releases[index]
        let here = try make(a), there = try make(b)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
        let manager = TabManager(spaceID: here.id)
        defer { manager.invalidate() }
        for (n, space) in [here, there].enumerated() {
            let tab = Tab(url: URL(string: "https://\(["first", "second"][n]).invalid/"), title: "Page \(n)", spaceID: space.id)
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
        // The buttons: the row above the address (past the window's own traffic lights), the address's own, and the
        // row under the lists.
        let w = column.width, h = column.height
        let bands: [(String, NSRect)] = [("top", NSRect(x: 80, y: 0, width: w - 80, height: 34)), ("address", NSRect(x: w - 70, y: 40, width: 70, height: 40)),
                                         ("bottom", NSRect(x: 0, y: h - 36, width: w, height: 36))]
        // A band's shades, a point apart, and the shade of its ground (its middle shade).
        func shades(_ rep: NSBitmapImageRep, _ band: NSRect) -> (values: [CGFloat], ground: CGFloat) {
            let scale = CGFloat(rep.pixelsWide) / column.width
            var values: [CGFloat] = []
            for y in stride(from: band.minY, to: band.maxY, by: 1) {
                for x in stride(from: band.minX, to: band.maxX, by: 1) {
                    let c = rep.colorAt(x: Int(x * scale), y: min(rep.pixelsHigh - 1, Int(y * scale)))
                    values.append(c.map { ($0.redComponent + $0.greenComponent + $0.blueComponent) / 3 } ?? 0)
                }
            }
            return (values, values.sorted()[values.count / 2])
        }
        let width = sidebar.bounds.width
        var at: CGFloat = 0
        func go(_ share: CGFloat) throws {
            while abs(share * width - at) > 0.5 {
                let step = max(-20, min(20, share * width - at))
                _ = sidebar.handleSwipe(try #require(scroll(-Double(step), phase: 2)))
                at += step
            }
            sidebar.layoutSubtreeIfNeeded()
        }
        let rest = try await Self.screen([window, backdrop], around: rect, name: "\(label)-fade-rest")
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        let path: [CGFloat] = [0.3, 0.35, 0.4, 0.45, 0.5, 0.55, 0.6, 0.65, 0.7, 0.6, 0.5, 0.4, 0.5, 0.6, 0.7, 0.95]
        var frames: [(CGFloat, NSBitmapImageRep)] = []
        for (n, share) in path.enumerated() {
            try go(share)
            CATransaction.flush()
            try await Task.sleep(for: .milliseconds(250))
            frames.append((share, try await Self.screen([window, backdrop], around: rect, name: String(format: "%@-fade-%02d-%03d", label, n, Int(share * 100)))))
        }
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        try await Task.sleep(for: .seconds(1.5))
        let landed = try await Self.screen([window, backdrop], around: rect, name: "\(label)-fade-landed")
        // Where both ends draw a glyph, each held frame shows one as strongly against its own ground as the weaker of
        // the two inks would there: never a mix of the two, which is the ground's own shade halfway and vanishes.
        var misses: [String] = []
        for (name, band) in bands {
            let before = shades(rest, band), after = shades(landed, band)
            var glyph = zip(before.values, after.values).map { abs($0 - before.ground) > 0.15 && abs($1 - after.ground) > 0.15 }
            // A row marked most of the way across is the backdrop's stripes showing through clear glass, not a glyph.
            let across = Array(stride(from: band.minX, to: band.maxX, by: 1)).count
            for start in stride(from: 0, to: glyph.count, by: across) where glyph[start..<min(glyph.count, start + across)].filter({ $0 }).count > across * 2 / 5 {
                for i in start..<min(glyph.count, start + across) { glyph[i] = false }
            }
            let inkBefore = zip(before.values, glyph).filter(\.1).map(\.0).sorted(), inkAfter = zip(after.values, glyph).filter(\.1).map(\.0).sorted()
            guard !inkBefore.isEmpty, !inkAfter.isEmpty else { continue }
            let old = inkBefore[inkBefore.count / 2], new = inkAfter[inkAfter.count / 2]
            for (share, frame) in frames {
                let now = shades(frame, band)
                let seen = zip(now.values, glyph).filter(\.1).map { abs($0.0 - now.ground) }.sorted()
                let shown = seen[seen.count / 2]
                let expected = min(abs(old - now.ground), abs(new - now.ground))
                if shown < expected * 0.8 - 0.02 {
                    misses.append(String(format: "%@ at %.2f: glyphs %.3f from their ground, under 80%% of %.3f", name, share, shown, expected))
                }
            }
        }
        #expect(misses.isEmpty, "\(label): \(misses)")
    }

    /// Past halfway the address shows the page of the space coming in, and only then; called off, the window's own
    /// page again. The page and the selection don't change until the switch.
    @Test func theAddressFollowsTheSwipe() throws {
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
        func shown() -> String { sidebar.address.accessibilityLabel() ?? "" }
        let selected = manager.selectedTab
        #expect(shown().contains("here"))
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        try pull(sidebar, from: 0, to: 0.4)
        #expect(shown().contains("here"), "before halfway: \(shown())")
        try pull(sidebar, from: 0.4, to: 0.7)
        #expect(shown().contains("there"), "past halfway: \(shown())")
        #expect(manager.selectedTab === selected && manager.currentSpaceID == here.id)
        // Back under halfway and let go there: called off, the window's own page again.
        var at = 0.7 * sidebar.bounds.width
        while at > 20 {
            _ = sidebar.handleSwipe(try #require(scroll(20, phase: 2)))
            at -= 20
        }
        #expect(shown().contains("here"), "back under halfway: \(shown())")
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        #expect(manager.currentSpaceID == here.id && shown().contains("here"), "called off: \(shown())")
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 1)))
        try pull(sidebar, from: 0, to: 0.7)
        _ = sidebar.handleSwipe(try #require(scroll(0, phase: 4)))
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        #expect(manager.currentSpaceID == there.id)
        #expect(shown().contains("there"), "landed: \(shown())")
    }

    /// Frame pacing seen by the main thread: a display link's ticks while a swipe runs.
    final class Ticks: NSObject {
        var times: [CFTimeInterval] = []
        @objc func tick(_ link: CADisplayLink) { times.append(link.timestamp) }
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
    @Test(arguments: ProcessInfo.processInfo.environment["ZZ_ONE"].flatMap(Int.init).map { [$0] } ?? [7, 6, 1, 2, 9])
    func aSwipeKeepsUpWithTheFingers(_ index: Int) async throws {
        guard !Tokens.Motion.reduceMotion else { return }
        let (label, a, b) = index == 9 ? ("tabs-split", Self.cases[6].1, Self.cases[6].2) : Self.cases[index]
        let here = try make(a), there = try make(b)
        defer { Library.shared.removeSpace(here.id); Library.shared.removeSpace(there.id); HoverHold.release() }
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
        let line = "\(label): cold \(cold.line); warm \(back.line); warm \(again.line)"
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
