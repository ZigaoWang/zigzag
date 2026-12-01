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
        return [0...4, (width - 4)...width] + cut + cards.flatMap { [($0.minX - 4)...($0.minX + 4), ($0.maxX - 4)...($0.maxX + 4)] }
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
            NSColor(white: 0.08, alpha: 1).setFill()
            bounds.fill()
            NSColor.white.setFill()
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

    private func make(_ side: Side) throws -> SpaceInfo {
        var space = Library.shared.addSpace(name: side.name, color: side.color)
        if side.clear { space.translucency = 0.6 }
        if side.light, !side.clear { space.brightness = 0.12 }
        side.tweak(&space)
        Library.shared.setLook(space)
        return try #require(Library.shared.space(space.id))
    }

    @Test(arguments: 0..<9)
    func aSwipeIsOneSurface(_ index: Int) throws {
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
        for i in 1..<frames.count {
            let step = jump(frames[i - 1].1, frames[i].1)
            #expect(step < 0.25, "\(label): \(frames[i - 1].0) → \(frames[i].0) jumps \(step)")
        }
        // The same share looks the same going either way.
        for (i, j) in [(1, 7), (2, 6), (3, 5), (2, 10), (4, 12)] {
            #expect(jump(frames[i].1, frames[j].1) < 0.08, "\(label): \(frames[i].0) differs going back")
        }
    }
}
